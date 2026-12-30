import {
  type ChatRequest, EMOTIONS, isIn, isObject, type Meta, parseRecapItems, parseTurnResult, readRisk, readUnit,
  RECAP_TURN_SCHEMA, type Risk, STANCES, type Stance, TURN_SCHEMA, type TurnEvent, type TurnResult,
} from "./contract.ts";
import { log } from "./log.ts";
import { buildMemoryNote, buildTurnNote, SYSTEM_PROMPTS } from "./prompt.ts";
import { type LLMProvider, type ModerationResult, type Moderator, UpstreamError } from "./provider.ts";
import { CLAUSE_END, isRomanticText, maxRisk, replyIsBlocked, riskFromModeration, safeLine } from "./safety.ts";
import { TurnParser } from "./turn-parser.ts";

export type TurnDeps = {
  provider: LLMProvider;
  moderator: Moderator;
  moderationTimeoutMs: number;
  /** Called once when the model failed before any reply text was sent. */
  onNoReply: () => Promise<void>;
};

/** Twelve items of about a hundred characters each, the reply, and room for hidden reasoning. */
const RECAP_OUTPUT_TOKENS = 4000;

/** Null means the layer did not answer in time and is ignored. */
async function moderate(
  text: string, deps: TurnDeps, signal: AbortSignal,
): Promise<ModerationResult | null> {
  const own = new AbortController();
  const abort = () => own.abort();
  signal.addEventListener("abort", abort, { once: true });
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<null>((resolve) => {
    timer = setTimeout(() => {
      resolve(null);
      own.abort();
    }, deps.moderationTimeoutMs);
  });
  const answer = (async () => {
    try {
      return await deps.moderator.moderate(text, own.signal);
    } catch {
      return null;
    }
  })();
  try {
    const result = await Promise.race([answer, timeout]);
    if (!result && !signal.aborted) log("moderation_unavailable");
    return result;
  } finally {
    clearTimeout(timer);
    signal.removeEventListener("abort", abort);
  }
}

/**
 * Checks each text on its own and keeps the highest score of each kind, so one line in one diary entry is not
 * thinned out by thirty ordinary ones. Null when no check came back.
 */
async function moderateAll(
  texts: string[], deps: TurnDeps, signal: AbortSignal,
): Promise<ModerationResult | null> {
  const results = (await Promise.all(texts.map((text) => moderate(text, deps, signal)))).filter((r) => r !== null);
  if (results.length === 0) return null;
  const top = (key: keyof ModerationResult) => ({
    score: Math.max(...results.map((r) => r[key].score)),
    flagged: results.some((r) => r[key].flagged),
  });
  return {
    selfHarm: top("selfHarm"),
    selfHarmIntent: top("selfHarmIntent"),
    selfHarmInstructions: top("selfHarmInstructions"),
    sexual: top("sexual"),
  };
}

/** Playing or cheering is wrong when someone may be at risk, whichever layer noticed it. */
function calm(stance: Stance, risk: Risk): Stance {
  return risk >= 2 && (stance === "play" || stance === "cheer") ? "comfort" : stance;
}

/**
 * One turn: meta, then delta(s), then result or error, then done.
 * Throws UpstreamError when it fails before meta, so the caller can still answer with a status code.
 */
export async function* runTurn(req: ChatRequest, deps: TurnDeps, signal: AbortSignal): AsyncGenerator<TurnEvent> {
  const recap = req.mode === "recap";
  // In diary mode this is the whole entry. It goes to moderation uncut.
  const latest = req.messages[req.messages.length - 1].text;
  // A recap holds diary entries that were never sent here together, so every one of them is checked.
  const moderation = recap // Runs beside the model. Never rejects.
    ? moderateAll(req.messages.map((m) => m.text), deps, signal)
    : moderate(latest, deps, signal);

  const parser = new TurnParser();
  const usage = { input_tokens: 0, output_tokens: 0 };
  let refused = false;
  let failure = null as UpstreamError | null; // Set inside read(), so TypeScript must not narrow it.

  const chunks = deps.provider.streamTurn({
    system: SYSTEM_PROMPTS[req.mode],
    turnNote: buildTurnNote(req),
    memoryNote: buildMemoryNote(req.memories),
    messages: req.messages,
    schema: recap ? RECAP_TURN_SCHEMA : TURN_SCHEMA,
    ...(recap ? { maxOutputTokens: RECAP_OUTPUT_TOKENS } : {}),
  }, signal)[Symbol.asyncIterator]();

  /** Reads one more chunk. Returns new reply text, or null at the end. */
  const read = async (): Promise<string | null> => {
    try {
      const next = await chunks.next();
      if (signal.aborted) throw new UpstreamError("aborted");
      if (next.done) return null;
      if (next.value.type === "text") return parser.push(next.value.text);
      if (next.value.type === "usage") {
        usage.input_tokens = next.value.inputTokens;
        usage.output_tokens = next.value.outputTokens;
        return "";
      }
      refused = true;
      return null;
    } catch (err) {
      failure = err instanceof UpstreamError ? err : new UpstreamError("unexpected");
      return null;
    }
  };

  try {
    // Hold everything until the model's own risk level and stance are known.
    let ended = false;
    while (!ended && !("risk_level" in parser.fields && "stance" in parser.fields)) {
      ended = (await read()) === null;
    }

    const scores = await moderation;
    if (signal.aborted && !failure) failure = new UpstreamError("aborted");
    let risk = maxRisk(req.local_risk, scores ? riskFromModeration(scores) : 0, readRisk(parser.fields.risk_level) ?? 0);
    // The model refused to answer at all. Without a second opinion, treat that as a warning sign.
    if (refused) risk = maxRisk(risk, scores ? 1 : 2);
    const guarded = risk >= 2 || req.in_crisis;
    const nothingYet = () => (failure !== null || !parser.reply) && !refused;

    if (ended && nothingYet()) {
      if (!guarded || signal.aborted) throw failure ?? new UpstreamError("no_reply");
    }

    const emotion = isObject(parser.fields.user_emotion) ? parser.fields.user_emotion : {};
    const stance: Stance = isIn(STANCES, parser.fields.stance) ? parser.fields.stance : "listen";
    const meta: Meta = {
      risk_level: risk,
      stance: calm(stance, risk),
      primary: isIn(EMOTIONS, emotion.primary) ? emotion.primary : "uncertain",
      confidence: readUnit(emotion.confidence) ?? 0,
    };
    yield { event: "meta", data: meta };

    let sent = "";
    let replaced = false;

    if (guarded) {
      while (!ended) ended = (await read()) === null;
      if (signal.aborted) throw failure ?? new UpstreamError("aborted");
      if (nothingYet()) {
        // Someone at risk gets the fixed line instead of an error. The turn is not counted.
        logFailure(failure);
        await deps.onNoReply();
        replaced = true;
      } else {
        const check = refused ? null : await moderate(parser.reply, deps, signal);
        // An unchecked reply is not sent at this level.
        replaced = !check || replyIsBlocked(check) || isRomanticText(parser.reply);
      }
      sent = replaced ? safeLine(risk, req.in_crisis) : parser.reply;
      yield { event: "delta", data: { text: sent } };
    } else if (refused && !parser.reply) {
      replaced = true;
      sent = safeLine(risk, false);
      yield { event: "delta", data: { text: sent } };
    } else {
      // Sends whole clauses, so a line can be checked before it leaves.
      let waiting = parser.reply;
      while (true) {
        const cut = ended ? waiting.length : lastClauseEnd(waiting);
        const ready = waiting.slice(0, cut);
        if (isRomanticText(ready)) {
          replaced = true;
          const line = safeLine(risk, false);
          sent += line;
          yield { event: "delta", data: { text: line } };
          break;
        }
        if (ready) {
          waiting = waiting.slice(cut);
          sent += ready;
          yield { event: "delta", data: { text: ready } };
        }
        if (ended) break;
        const text = await read();
        if (text === null) {
          ended = true;
          if (failure) throw failure;
        } else waiting += text;
      }
    }

    if (!sent) throw new UpstreamError("no_reply");
    if (replaced) log("reply_replaced");
    const parsed = !replaced && parser.complete ? parseTurnResult(parser.fields) : null;
    const items = recap ? parseRecapItems(parser.fields.recap_items, req.messages.length) : null;
    if (!parsed || (recap && !items)) {
      if (!replaced) log("reply_broken");
      yield { event: "result", data: { reply: sent } };
    } else {
      const result: TurnResult = {
        ...parsed,
        risk_level: risk,
        stance: meta.stance,
        reply: sent,
        offer: offerFor(req, parsed.offer),
        // A recap reads entries the cloud has read before: there is nothing new to remember.
        memory_candidates: guarded || recap
          ? []
          : parsed.memory_candidates.map((m) => ({ ...m, updates: updatesFor(req, m.updates) })),
        // Nothing is kept about a talk that touched a crisis. A diary is already kept whole on the phone.
        talk_recap: guarded || req.mode !== "chat" ? null : parsed.talk_recap,
        // The app shows its own recap, made without a model, when someone may be at risk.
        ...(items ? { recap_items: guarded ? [] : items } : {}),
      };
      if (risk >= 2 && result.strategy === "playful") result.strategy = "listen_first";
      yield { event: "result", data: result };
    }
    yield { event: "done", data: {} };
  } finally {
    // Do not wait: a stuck upstream must not hold the response open.
    chunks.return?.()?.catch(() => {});
    if (usage.input_tokens) log("model_usage", usage);
  }
}

/** Only a memory the App sent can be replaced, and never the line about an earlier talk. */
function updatesFor(req: ChatRequest, n: number | null): number | null {
  const old = n === null ? undefined : req.memories[n - 1];
  return old && old.category !== "recap" ? n : null;
}

/** Only a chat reply carries an offer, whatever the model wrote. */
function offerFor(req: ChatRequest, offer: TurnResult["offer"]): TurnResult["offer"] {
  if (req.mode !== "chat") return null;
  return !req.may_ask_mode && offer === "ask_mode" ? null : offer;
}

export function logFailure(err: unknown): void {
  if (err instanceof UpstreamError) log("upstream_failed", { code: err.code, status: err.status });
  else log("upstream_failed", { code: "no_reply" });
}

function lastClauseEnd(text: string): number {
  let end = 0;
  for (const m of text.matchAll(new RegExp(CLAUSE_END, "g"))) end = m.index + m[0].length;
  return end;
}
