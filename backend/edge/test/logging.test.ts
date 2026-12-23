import assert from "node:assert/strict";
import { test } from "node:test";
import { cleanModeration, FakeModerator, FakeProvider } from "../supabase/functions/companion/lib/fake.ts";
import { OpenAIModerator, OpenAIProvider } from "../supabase/functions/companion/lib/openai.ts";
import { MemoryStore } from "../supabase/functions/companion/lib/store-memory.ts";
import { app, body, config, DEVICE, post, says, turn } from "./helpers.ts";

const USER = "使用者祕密甲";
const MEMORY = "記憶祕密乙";
const REPLY = "回覆祕密丙";
const UPSTREAM = "上游祕密丁";
const DIARY = "日記祕密戊";
const secretError = () => { throw new Error(UPSTREAM + USER); };

class BrokenStore extends MemoryStore {
  override async claim(): Promise<never> { return secretError(); }
}
class NoRefundStore extends MemoryStore {
  override async refund(): Promise<never> { return secretError(); }
}

test("no path writes user text, memories, replies or upstream errors to the console", async () => {
  const lines: string[] = [];
  const saved = new Map<string, unknown>();
  const methods = ["log", "info", "warn", "error", "debug", "trace", "dir"] as const;
  for (const m of methods) {
    saved.set(m, console[m]);
    (console as any)[m] = (...args: unknown[]) => lines.push(args.map((a) => a instanceof Error ? a.stack : String(a)).join(" "));
  }
  const http = (async () => new Response(UPSTREAM + USER, { status: 500 })) as unknown as typeof fetch;
  const risky = new FakeModerator(async () => ({ ...cleanModeration(), selfHarmIntent: { score: 1, flagged: true } }));
  const good = turn({ reply: `${REPLY}。${REPLY}。` });
  try {
    const cases = [
      app({ provider: says(good) }),
      app({ provider: says(good), moderator: risky }),
      app({ provider: says(good), moderator: new FakeModerator(async () => secretError()) }),
      app({ provider: says(good.slice(0, -30)) }),
      app({ provider: says(good.slice(0, good.lastIndexOf(REPLY)), new Error(UPSTREAM)) }),
      app({ provider: new FakeProvider(async function* () { secretError(); }) }),
      app({ provider: new FakeProvider(() => secretError()) }),
      app({ provider: new FakeProvider(async function* () { yield { type: "refusal" }; }) }),
      app({ provider: new OpenAIProvider({ apiKey: "k", model: "m", fetch: http }), moderator: new OpenAIModerator({ apiKey: "k", fetch: http }) }),
      app({ store: new BrokenStore() }),
      app({ store: new NoRefundStore(), provider: says("", new Error(UPSTREAM)) }),
      app({ config: config({ attestMode: "required" }) }),
    ];
    const statuses: number[] = [];
    const diaryStatuses: number[] = [];
    for (const handler of cases) {
      const memories = [{ category: "people", content: MEMORY }];
      const data = body({ messages: [{ role: "user", text: USER }], memories });
      for (const payload of [data, data, { ...data, local_risk: 9 }, `{"messages":"${USER}`]) {
        const res = await handler(post("/chat", payload));
        await res.text();
        statuses.push(res.status);
      }
      // A long diary, the same one again, one over the limit, one with two messages, one with a bad mode.
      const entry = { role: "user", text: `${DIARY}。`.repeat(600) };
      const diary = body({ mode: "diary", messages: [entry], memories });
      const tooLong = { ...diary, messages: [{ role: "user", text: DIARY.repeat(900) }] };
      for (const payload of [diary, diary, tooLong, { ...diary, messages: [entry, entry] }, { ...diary, mode: DIARY }]) {
        const res = await handler(post("/chat", payload));
        await res.text();
        diaryStatuses.push(res.status);
      }
    }
    for (const status of [200, 400, 401, 502]) {
      assert.ok(statuses.includes(status), `covers ${status}`);
      assert.ok(diaryStatuses.includes(status), `a diary covers ${status}`);
    }
  } finally {
    for (const m of methods) (console as any)[m] = saved.get(m);
  }
  const output = lines.join("\n");
  assert.ok(lines.length > 20);
  for (const secret of [USER, MEMORY, REPLY, UPSTREAM, DIARY, DEVICE]) assert.ok(!output.includes(secret), secret);
  for (const event of ["chat_done", "upstream_failed", "moderation_unavailable", "internal_error", "store_failed"]) {
    assert.ok(output.includes(event), event);
  }
});
