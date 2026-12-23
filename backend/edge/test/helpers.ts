import { randomUUID } from "node:crypto";
import { createApp, type AppDeps } from "../supabase/functions/companion/lib/app.ts";
import type { Config } from "../supabase/functions/companion/lib/config.ts";
import { FakeModerator, FakeProvider, SAMPLE_TURN } from "../supabase/functions/companion/lib/fake.ts";
import type { LLMChunk } from "../supabase/functions/companion/lib/provider.ts";
import { MemoryStore } from "../supabase/functions/companion/lib/store-memory.ts";

export const DEVICE = "11111111-2222-4333-8444-555555555555";

export const config = (over: Partial<Config> = {}): Config => ({
  attestMode: "off", attestEnv: "production", appId: "ABCDE12345.org.example.app", dailyLimit: 50,
  moderationTimeoutMs: 40, upstreamTimeoutMs: 2000, ...over,
});

export const app = (over: Partial<AppDeps> = {}) =>
  createApp({
    config: config(), store: new MemoryStore(), provider: new FakeProvider(), moderator: new FakeModerator(), ...over,
  });

export const body = (over: Record<string, unknown> = {}) => ({
  request_id: randomUUID(),
  messages: [{ role: "user", text: "今天好累" }],
  memories: [],
  local_risk: 0,
  in_crisis: false,
  ask_company: false,
  may_ask_mode: true,
  ...over,
});

export const post = (path: string, data: unknown, headers: Record<string, string> = {}, signal?: AbortSignal) =>
  new Request(`https://x.test${path}`, {
    method: "POST", headers: { "X-Device-Id": DEVICE, ...headers }, signal,
    body: typeof data === "string" ? data : JSON.stringify(data),
  });

export const chat = (over: Record<string, unknown> = {}, headers = {}) => post("/companion/chat", body(over), headers);

export const turn = (over: Record<string, unknown> = {}) => JSON.stringify({ ...SAMPLE_TURN, ...over });

/** A provider that writes `text` in small pieces, then optionally fails. */
export const says = (text: string, fail?: Error, size = 5) =>
  new FakeProvider(async function* (): AsyncGenerator<LLMChunk> {
    for (let i = 0; i < text.length; i += size) yield { type: "text", text: text.slice(i, i + size) };
    if (fail) throw fail;
  });

export type Event = { event: string; data: any };
export async function events(res: Response): Promise<Event[]> {
  return (await res.text()).split("\n\n").filter(Boolean).map((block) => {
    const m = /^event: (\w+)\ndata: (.*)$/.exec(block);
    if (!m) throw new Error("bad event block");
    return { event: m[1], data: JSON.parse(m[2]) };
  });
}
export const names = (list: Event[]) => list.map((e) => e.event).filter((n, i, all) => n !== all[i - 1]).join(" ");
export const replyOf = (list: Event[]) => list.filter((e) => e.event === "delta").map((e) => e.data.text).join("");
export const find = (list: Event[], name: string) => list.find((e) => e.event === name)?.data;
