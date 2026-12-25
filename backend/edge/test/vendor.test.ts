import assert from "node:assert/strict";
import { test } from "node:test";
import { ConfigError, loadConfig, readSecretKey } from "../supabase/functions/companion/lib/config.ts";
import { TURN_SCHEMA } from "../supabase/functions/companion/lib/contract.ts";
import { OpenAIModerator, OpenAIProvider } from "../supabase/functions/companion/lib/openai.ts";
import type { LLMChunk } from "../supabase/functions/companion/lib/provider.ts";
import { PostgresStore } from "../supabase/functions/companion/lib/store-postgres.ts";

const request = {
  system: "RULES", turnNote: "NOTE", memoryNote: "MEM", messages: [{ role: "user" as const, text: "嗨" }], schema: TURN_SCHEMA,
};
const bytes = (text: string, size: number) => new ReadableStream<Uint8Array>({
  start(c) {
    const all = new TextEncoder().encode(text);
    for (let i = 0; i < all.length; i += size) c.enqueue(all.slice(i, i + size));
    c.close();
  },
});
const sse = (...list: object[]) => list.map((e: any) => `event: ${e.type}\r\ndata: ${JSON.stringify(e)}\r\n\r\n`).join("");
const usage = { input_tokens: 5, output_tokens: 7 };

async function run(text: string, status = 200) {
  const calls: { url: string; body: any; auth: string }[] = [];
  const provider = new OpenAIProvider({
    apiKey: "k", model: "m",
    fetch: (async (url: string, init: any) => {
      calls.push({ url, body: JSON.parse(init.body), auth: init.headers.Authorization });
      return new Response(bytes(text, 1), { status });
    }) as unknown as typeof fetch,
  });
  const chunks: LLMChunk[] = [];
  let error: any;
  try {
    for await (const c of provider.streamTurn(request, new AbortController().signal)) chunks.push(c);
  } catch (err) { error = err; }
  return { calls, chunks, error };
}

test("openai: request shape, and text split inside a character", async () => {
  const { calls, chunks, error } = await run(sse(
    { type: "response.created" }, { type: "response.output_text.delta", delta: "雲朵" },
    { type: "response.output_text.delta", delta: "😀" }, { type: "response.completed", response: { usage } },
  ));
  assert.equal(error, undefined);
  assert.deepEqual(chunks, [
    { type: "text", text: "雲朵" }, { type: "text", text: "😀" }, { type: "usage", inputTokens: 5, outputTokens: 7 },
  ]);
  const { url, body, auth } = calls[0];
  assert.equal(url, "https://api.openai.com/v1/responses");
  assert.equal(auth, "Bearer k");
  assert.equal(body.model, "m");
  assert.equal(body.store, false);
  assert.equal(body.stream, true);
  assert.equal(body.text.format.type, "json_schema");
  assert.equal(body.text.format.strict, true);
  assert.deepEqual(body.input.map((i: any) => i.role), ["developer", "user", "user"]);
  const order = Object.keys(body.text.format.schema.properties);
  assert.equal(order[0], "risk_level");
  assert.ok(order.indexOf("stance") < order.indexOf("reply"));
});

test("openai: every kind of failure is a bare code", async () => {
  const code = async (text: string, status?: number) => (await run(text, status)).error?.code;
  assert.equal(await code("SECRET", 500), "http");
  assert.equal(await code(sse({ type: "response.failed", response: { error: { message: "SECRET" } } })), "response_failed");
  assert.equal(await code(sse({ type: "error", message: "SECRET" })), "stream_error");
  assert.equal(await code(sse({ type: "response.output_text.delta", delta: "a" })), "stream_cut");
  assert.equal(await code(sse({ type: "response.incomplete", response: { usage } })), undefined);
  assert.deepEqual((await run(sse({ type: "response.refusal.delta", delta: "no" }))).chunks, [{ type: "refusal" }]);
});

test("openai: moderation scores, and a missing category is an error", async () => {
  const names = ["self-harm", "self-harm/intent", "self-harm/instructions", "sexual", "sexual/minors"];
  const answer = (keys: string[]) => new OpenAIModerator({
    apiKey: "k",
    fetch: (async () => Response.json({ results: [{
      categories: Object.fromEntries(keys.map((k) => [k, k === "sexual/minors"])),
      category_scores: Object.fromEntries(keys.map((k, i) => [k, i / 10])),
    }] })) as unknown as typeof fetch,
  }).moderate("x", new AbortController().signal);
  const m = await answer(names);
  assert.deepEqual(m.selfHarmIntent, { score: 0.1, flagged: false });
  assert.deepEqual(m.sexual, { score: 0.4, flagged: true });
  await assert.rejects(answer(names.slice(1)));
});

test("postgres store: names, headers and answers", async () => {
  const calls: { url: string; init: any }[] = [];
  const store = (key: string, answer: unknown, status = 200) => new PostgresStore("http://db/", key, (async (url: string, init: any) => {
    calls.push({ url, init });
    return new Response(answer === undefined ? null : JSON.stringify(answer), { status });
  }) as unknown as typeof fetch);
  assert.equal(await store("sb_secret_x", "limit").claim("d", "r", "2026-12-23", 50), "limit");
  assert.equal(calls[0].url, "http://db/rest/v1/rpc/companion_claim");
  assert.equal(calls[0].init.headers.apikey, "sb_secret_x");
  assert.equal(calls[0].init.headers.Authorization, undefined);
  await store("eyJx", undefined).refund("d", "r", "2026-12-23");
  assert.equal(calls[1].init.headers.Authorization, "Bearer eyJx");
  await assert.rejects(store("k", "?").claim("d", "r", "2026-12-23", 50));
  await assert.rejects(store("k", "ok", 500).claim("d", "r", "2026-12-23", 50));
});

test("config fails clearly", () => {
  const load = (values: Record<string, string>) => loadConfig((n) => values[n]);
  const APP_ID = "ABCDE12345.org.example.app";
  assert.equal(load({ APP_ID }).attestMode, "required");
  assert.equal(load({ APP_ID }).dailyLimit, 50);
  assert.throws(() => load({}), ConfigError);
  assert.throws(() => load({ APP_ID, DAILY_LIMIT: "0" }), ConfigError);
  assert.throws(() => load({ ATTEST_MODE: "off", SUPABASE_URL: "https://abc.supabase.co" }), ConfigError);
  assert.equal(load({ ATTEST_MODE: "off", SUPABASE_URL: "http://kong:8000" }).attestMode, "off");
  // Cloudflare has no SUPABASE_URL to look at, so its entry says it is never local.
  assert.throws(() => loadConfig((n) => ({ ATTEST_MODE: "off" } as Record<string, string>)[n], false), ConfigError);
  assert.equal(readSecretKey((n) => n === "SUPABASE_SECRET_KEYS" ? '{"default":"s"}' : undefined), "s");
});
