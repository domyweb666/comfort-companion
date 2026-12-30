import assert from "node:assert/strict";
import { test } from "node:test";
import { FakeProvider } from "../supabase/functions/companion/lib/fake.ts";
import { buildMemoryNote, SYSTEM_PROMPTS } from "../supabase/functions/companion/lib/prompt.ts";
import type { LLMRequest } from "../supabase/functions/companion/lib/provider.ts";
import { app, chat, events, find, says, turn } from "./helpers.ts";

const memories = [
  { category: "people", content: "姊姊住台中", days_ago: 40 },
  { category: "recap", content: "在想要不要換工作", days_ago: 0, current: true },
];
const candidate = (over: Record<string, unknown> = {}) => ({
  category: "people", content: "姊姊搬到高雄", expires_in_days: null, updates: null, ...over,
});
const resultOf = async (fields: Record<string, unknown>, request: Record<string, unknown> = {}) =>
  find(await events(await app({ provider: says(turn(fields)) })(chat({ memories, ...request }))), "result");

test("a candidate may replace a memory that was sent, and nothing else", async () => {
  const cases: [unknown, number | null][] = [
    [1, 1], [null, null], [undefined, null], [0, null], [-1, null], [1.5, null], ["1", null], [3, null],
    [2, null], // The line about a talk is not replaced this way.
  ];
  for (const [updates, want] of cases) {
    const result = await resultOf({ memory_candidates: [candidate({ updates })] });
    assert.equal(result.memory_candidates[0].updates, want, String(updates));
    assert.equal(result.memory_candidates[0].content, "姊姊搬到高雄");
  }
  const none = await resultOf({ memory_candidates: [candidate({ updates: 1 })] }, { memories: [] });
  assert.equal(none.memory_candidates[0].updates, null);
});

test("the model cannot offer a recap as a memory", async () => {
  const result = await resultOf({ memory_candidates: [candidate({ category: "recap" })] });
  assert.deepEqual(result.memory_candidates, []);
});

test("the recap line is kept for an ordinary talk only", async () => {
  assert.equal((await resultOf({ talk_recap: " 姊姊搬家的事 " })).talk_recap, "姊姊搬家的事");
  assert.equal((await resultOf({ talk_recap: "字".repeat(101) })).talk_recap, null);
  for (const bad of [null, undefined, "", "  ", 5]) {
    const result = await resultOf({ talk_recap: bad });
    assert.equal(result.talk_recap, null);
    assert.equal(result.memory_candidates.length, 1, "a bad recap does not lose the turn");
  }
  assert.equal((await resultOf({ talk_recap: "x", risk_level: 1 })).talk_recap, "x");
  assert.equal((await resultOf({ talk_recap: "x", risk_level: 2 })).talk_recap, null);
  assert.equal((await resultOf({ talk_recap: "x" }, { local_risk: 2 })).talk_recap, null);
  assert.equal((await resultOf({ talk_recap: "x" }, { in_crisis: true })).talk_recap, null);
  assert.equal((await resultOf({ talk_recap: "x" }, { mode: "diary", may_ask_mode: false })).talk_recap, null);
});

test("the model sees numbers, days and which recap is this talk's", async () => {
  let seen: LLMRequest | undefined;
  const provider = new FakeProvider(async function* (request) {
    seen = request;
    yield { type: "text", text: turn() };
  });
  await (await app({ provider })(chat({ memories }))).text();
  assert.ok(seen!.memoryNote.includes('{"n":1,"category":"people","content":"姊姊住台中","days_ago":40}'));
  assert.ok(seen!.memoryNote.includes('{"n":2,"category":"recap","content":"在想要不要換工作","days_ago":0,"current":true}'));
  assert.equal(buildMemoryNote([]), "");
});

test("both prompts explain the new fields after the pinned crisis sections", () => {
  // A recap remembers nothing, so it is told nothing about these.
  for (const mode of ["chat", "diary"] as const) {
    const rules = SYSTEM_PROMPTS[mode];
    const fields = rules.slice(rules.indexOf("# 其他欄位"));
    for (const line of [
      "updates 填那一筆的 n", "不確定是不是同一件事", "days_ago 是那一筆在幾天前記的", "- talk_recap：",
      "memory_candidates 和 talk_recap 都不寫情緒、個性判斷、健康或診斷、自傷相關的內容",
    ]) assert.ok(fields.includes(line), `${mode}: ${line}`);
  }
});
