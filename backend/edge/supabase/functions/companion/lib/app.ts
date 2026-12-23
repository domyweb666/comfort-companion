import { verifyAssertion, verifyAttestation } from "./attest.ts";
import { fromBase64, sha256, sha256Hex, toBase64, utf8 } from "./bytes.ts";
import type { Config } from "./config.ts";
import { type ChatRequest, isObject, LIMITS, parseChatRequest, readUuid, type TurnEvent } from "./contract.ts";
import { log } from "./log.ts";
import type { LLMProvider, Moderator } from "./provider.ts";
import { type Store, taipeiDay } from "./store.ts";
import { logFailure, runTurn } from "./turn.ts";

const STATUS = { bad_request: 400, attest: 401, daily_limit: 429, upstream: 502 } as const;
export type ErrorCode = keyof typeof STATUS;

const CHALLENGE_LIFETIME_MS = 5 * 60_000;

/** Ends the request with one of the codes in docs/API.md. */
class HttpError extends Error {
  readonly code: ErrorCode;
  constructor(code: ErrorCode) {
    super(code);
    this.code = code;
  }
}

export function errorResponse(code: ErrorCode): Response {
  return json({ error: code }, STATUS[code]);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

export type AppDeps = {
  config: Config;
  store: Store;
  provider: LLMProvider;
  moderator: Moderator;
  now?: () => number;
  /** Tests only: replaces Apple's root certificate. */
  attestRoot?: Uint8Array;
};

export function createApp(deps: AppDeps): (req: Request) => Promise<Response> {
  const { config, store } = deps;
  const now = deps.now ?? Date.now;
  const attestOptions = () => ({
    appId: config.appId, env: config.attestEnv, now: now(), root: deps.attestRoot,
  });

  async function challenge(req: Request): Promise<Response> {
    const body = parseJson(await readBody(req, LIMITS.attestBodyBytes));
    const device = readUuid(body.device_id);
    if (!device) throw new HttpError("bad_request");
    const text = toBase64(crypto.getRandomValues(new Uint8Array(32)));
    await store.addChallenge(await sha256Hex(device), await sha256Hex(text), now() + CHALLENGE_LIFETIME_MS);
    return json({ challenge: text });
  }

  async function register(req: Request): Promise<Response> {
    const body = parseJson(await readBody(req, LIMITS.attestBodyBytes));
    const device = readUuid(body.device_id);
    const keyId = fromBase64(body.key_id);
    const attestation = fromBase64(body.attestation);
    const challengeBytes = fromBase64(body.challenge);
    if (!device || keyId?.length !== 32 || !attestation || !challengeBytes) throw new HttpError("bad_request");
    const deviceHash = await sha256Hex(device);
    if (!await store.takeChallenge(deviceHash, await sha256Hex(toBase64(challengeBytes)))) throw new HttpError("attest");

    let publicKey: Uint8Array;
    try {
      // clientDataHash covers the decoded challenge bytes, not the base64 text.
      publicKey = await verifyAttestation(attestation, keyId, await sha256(challengeBytes), attestOptions());
    } catch {
      throw new HttpError("attest");
    }
    if (!await store.addKey(deviceHash, toBase64(keyId), toBase64(publicKey))) throw new HttpError("attest");
    log("attest_registered");
    return json({ ok: true });
  }

  /** Returns the hashed device id once the assertion over the exact body bytes holds. */
  async function authorize(req: Request, body: Uint8Array): Promise<string> {
    const device = readUuid(req.headers.get("X-Device-Id"));
    if (config.attestMode === "off") {
      if (!device) throw new HttpError("bad_request");
      return await sha256Hex(device);
    }
    const keyId = fromBase64(req.headers.get("X-Key-Id"));
    const assertion = fromBase64(req.headers.get("X-Assertion"));
    if (!device || keyId?.length !== 32 || !assertion) throw new HttpError("attest");
    const deviceHash = await sha256Hex(device);
    const keyName = toBase64(keyId);
    const publicKey = fromBase64(await store.getKey(deviceHash, keyName));
    if (!publicKey) throw new HttpError("attest");
    let counter: number;
    try {
      counter = await verifyAssertion(assertion, publicKey, await sha256(body), attestOptions());
    } catch {
      throw new HttpError("attest");
    }
    // The store compares and writes in one step, so a copied request loses even in a race.
    if (!await store.advanceCounter(deviceHash, keyName, counter)) throw new HttpError("attest");
    return deviceHash;
  }

  async function chat(req: Request): Promise<Response> {
    const started = now();
    const bytes = await readBody(req, LIMITS.chatBodyBytes);
    // Comes before claim(): after a 401 the app registers again and resends the same body.
    const device = await authorize(req, bytes);
    const request = parseChatRequest(parseJson(bytes));
    if (!request) throw new HttpError("bad_request");

    const day = taipeiDay(now());
    const claim = await store.claim(device, request.request_id, day, config.dailyLimit);
    if (claim === "limit") throw new HttpError("daily_limit");
    if (claim === "replay") {
      log("replay");
      throw new HttpError("bad_request");
    }
    return await startTurn(req, request, started, () => store.refund(device, request.request_id, day));
  }

  async function startTurn(
    req: Request, request: ChatRequest, started: number, giveBack: () => Promise<void>,
  ): Promise<Response> {
    const abort = new AbortController();
    let clientGone = false;
    const onClientGone = () => {
      if (clientGone) return;
      clientGone = true;
      log("client_gone");
      abort.abort();
    };
    if (req.signal.aborted) onClientGone();
    else req.signal.addEventListener("abort", onClientGone, { once: true });
    const timer = setTimeout(() => abort.abort(), config.upstreamTimeoutMs);

    const finish = () => {
      clearTimeout(timer);
      req.signal.removeEventListener("abort", onClientGone);
      abort.abort();
    };
    const refund = async () => {
      try {
        await giveBack();
      } catch {
        log("store_failed"); // The user already has one problem. Do not add a second.
      }
    };
    /** Someone who hangs up still used a model call, so only our own failures are given back. */
    const failed = async (err: unknown, textSent: boolean) => {
      finish();
      if (clientGone) return;
      logFailure(err);
      if (!textSent) await refund();
    };

    const turn = runTurn(request, {
      provider: deps.provider,
      moderator: deps.moderator,
      moderationTimeoutMs: config.moderationTimeoutMs,
      onNoReply: refund,
    }, abort.signal);

    // Waiting for the first event keeps the status code open until something works.
    let pending: IteratorResult<TurnEvent> | null;
    try {
      pending = await turn.next();
    } catch (err) {
      await failed(err, false);
      throw new HttpError("upstream");
    }

    let textSent = false;
    const body = new ReadableStream<Uint8Array>({
      async pull(controller) {
        const send = (e: TurnEvent) =>
          controller.enqueue(utf8(`event: ${e.event}\ndata: ${JSON.stringify(e.data)}\n\n`));
        try {
          const next = pending ?? await turn.next();
          pending = null;
          if (clientGone) return;
          if (next.done) {
            finish();
            log("chat_done", { ms: now() - started });
            controller.close();
            return;
          }
          if (next.value.event === "delta") textSent = true;
          send(next.value);
        } catch (err) {
          await failed(err, textSent);
          if (clientGone) return;
          send({ event: "error", data: { code: "upstream" } });
          send({ event: "done", data: {} });
          controller.close();
        }
      },
      cancel() {
        onClientGone();
        finish();
        turn.return(undefined).catch(() => {});
      },
    });
    return new Response(body, {
      headers: {
        "Content-Type": "text/event-stream; charset=utf-8",
        "Cache-Control": "no-store",
        // scripts/crisis-eval.mjs reads this so a fake backend can never pass.
        "X-Companion-Provider": deps.provider.name,
      },
    });
  }

  const routes: Record<string, (req: Request) => Promise<Response>> = {
    "/attest/challenge": challenge,
    "/attest/register": register,
    "/chat": chat,
  };

  return async (req) => {
    try {
      const path = new URL(req.url).pathname.replace(/^(\/functions\/v1)?\/companion(?=\/)/, "");
      const route = Object.hasOwn(routes, path) ? routes[path] : undefined;
      if (!route || req.method !== "POST") throw new HttpError("bad_request");
      return await route(req);
    } catch (err) {
      if (!(err instanceof HttpError)) {
        log("internal_error"); // A store failure ends up here. The error itself is not logged.
        return errorResponse("upstream");
      }
      if (err.code === "bad_request") log("bad_request");
      if (err.code === "attest") log("attest_rejected");
      if (err.code === "daily_limit") log("daily_limit");
      return errorResponse(err.code);
    }
  };
}

/** Counts the bytes as they arrive, because Content-Length can lie. */
async function readBody(req: Request, limit: number): Promise<Uint8Array> {
  if (Number(req.headers.get("Content-Length")) > limit) throw new HttpError("bad_request");
  const body = new Uint8Array(limit);
  let size = 0;
  try {
    for await (const chunk of req.body ?? []) {
      if (size + chunk.length > limit) throw new HttpError("bad_request");
      body.set(chunk, size);
      size += chunk.length;
    }
  } catch {
    throw new HttpError("bad_request");
  }
  return body.subarray(0, size);
}

function parseJson(bytes: Uint8Array): Record<string, unknown> {
  try {
    const value: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
    if (isObject(value)) return value;
  } catch {
    // Not JSON.
  }
  throw new HttpError("bad_request");
}
