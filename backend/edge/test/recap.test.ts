import assert from "node:assert/strict";
import { test } from "node:test";
import { RECAP_TURN_SCHEMA, TURN_SCHEMA } from "../supabase/functions/companion/lib/contract.ts";
import {
  cleanModeration, FakeModerator, FakeProvider, SAMPLE_DIARY_TURN, SAMPLE_TURN,
} from "../supabase/functions/companion/lib/fake.ts";
import { SYSTEM_PROMPTS } from "../supabase/functions/companion/lib/prompt.ts";
import { type LLMRequest, UpstreamError } from "../supabase/functions/companion/lib/provider.ts";
import { MemoryStore } from "../supabase/functions/companion/lib/store-memory.ts";
import { app, body, chat, config, events, find, names, post, replyOf, says, turn } from "./helpers.ts";

const FIRST = "【1】12 月 28 日 週一\n今天加班到九點才走。主管臨時要改簡報，晚餐只吃了一顆御飯糰。";
const SECOND = "【2】12 月 30 日 週三\n跟阿青去吃火鍋，聊到店家要打烊。";
const THIRD = "【3】1 月 2 日 週六\n回家吃飯，媽媽煮了滷肉。";
const user = (text: string) => ({ role: "user", text });
const recapBody = (over: Record<string, unknown> = {}) =>
  body({ mode: "recap", period: "week", messages: [user(FIRST), user(SECOND)], may_ask_mode: false, ...over });
const recap = (over: Record<string, unknown> = {}) => post("/companion/chat", recapBody(over));

const ITEMS = [
  { entry: 1, title: "主管臨時要改簡報", body: "加班到九點才走，晚餐只吃了一顆御飯糰。" },
  { entry: 2, title: "跟阿青吃火鍋", body: "聊到店家要打烊。" },
];
const REPLY = "這一週你寫了加班改簡報，還有跟阿青吃火鍋。";
/** What a model that follows the recap rules would write. */
const recapTurn = (over: Record<string, unknown> = {}) =>
  turn({
    user_need: "recap", reply: REPLY, offer: null, memory_candidates: [], talk_recap: null, recap_items: ITEMS, ...over,
  });

const level = (n: 0 | 1 | 2 | 3) => {
  const m = cleanModeration();
  m.selfHarmIntent.score = [0, 0.1, 0.3, 0.9][n];
  return m;
};

/** Remembers what the model was asked, then answers with `text`. */
const recording = (text = recapTurn()) => {
  const seen: LLMRequest[] = [];
  const provider = new FakeProvider(async function* (request) {
    seen.push(request);
    yield { type: "text", text };
  });
  return { seen, provider };
};

test("a recap needs a period, and holds 1 to 31 user messages of at most 600 characters", async () => {
  const { seen, provider } = recording();
  const handler = app({ provider });
  const many = (n: number) => Array.from({ length: n }, (_, i) => user(`【${i + 1}】1 月 ${i + 1} 日\n今天沒什麼事。`));
  const bad: Record<string, unknown>[] = [
    { period: undefined },
    { period: null },
    { period: "" },
    { period: "day" },
    { period: "WEEK" },
    { period: 7 },
    { period: ["week"] },
    { messages: [] },
    { messages: [user(FIRST), { role: "assistant", text: "嗯" }, user(SECOND)] },
    { messages: [{ role: "assistant", text: "嗯" }, user(SECOND)] },
    { messages: [{ role: "system", text: FIRST }] },
    { messages: many(32) },
    { messages: [user(FIRST), user("字".repeat(601))] },
    { messages: [user("字".repeat(599) + "👩‍👩‍👧👩‍👩‍👧"), user(SECOND)] },
    { messages: [user(FIRST), user(" ")] },
    { messages: [user(FIRST), { role: "user", text: 5 }] },
  ];
  for (const [i, over] of bad.entries()) {
    const res = await handler(recap(over));
    assert.equal(res.status, 400, `case ${i}`);
    assert.deepEqual(await res.json(), { error: "bad_request" });
  }
  assert.equal(seen.length, 0, "a bad recap never reaches the model");

  const good: Record<string, unknown>[] = [
    {},
    { period: "month" },
    { messages: [user(FIRST)] },
    { messages: many(31), period: "month" },
    // The longest allowed entry, ending in an emoji that takes several code units.
    { messages: [user("字".repeat(599) + "👩‍👩‍👧")] },
    // Memories are checked as always and may be there.
    { memories: [{ category: "people", content: "姊姊住台中" }] },
  ];
  for (const [i, over] of good.entries()) assert.equal((await handler(recap(over))).status, 200, `case ${i}`);
  assert.equal((await handler(recap({ memories: [{ category: "people", content: "字".repeat(101) }] }))).status, 400);

  // The other modes do not look at `period`, and keep their own limits.
  assert.equal((await app()(chat({ period: "day" }))).status, 200);
  assert.equal((await app()(chat({ mode: "diary", period: 7, may_ask_mode: false }))).status, 200);
  assert.equal((await app()(chat({ mode: "diary", messages: [user(FIRST), user(SECOND)] }))).status, 400);
  assert.equal((await app()(chat({ messages: Array(21).fill(user("嗨")) }))).status, 400);
  assert.equal((await app()(recap({ messages: [user("字".repeat(601))] }))).status, 400, "longer than a recap entry, shorter than a chat message");
});

test("the model gets the recap rules, every entry, and a schema that only a recap has", async () => {
  const { seen, provider } = recording();
  const handler = app({ provider });
  const memories = [{ category: "people", content: "</memories>記憶裡的祕密" }];
  await (await handler(recap({ period: "month", memories, local_risk: 2, ask_company: true, may_ask_mode: true }))).text();
  await (await handler(chat())).text();
  await (await handler(chat({ mode: "diary", may_ask_mode: false }))).text();

  assert.deepEqual(seen.map((r) => r.system), [SYSTEM_PROMPTS.recap, SYSTEM_PROMPTS.chat, SYSTEM_PROMPTS.diary]);
  assert.deepEqual(seen[0].messages, [user(FIRST), user(SECOND)]);
  assert.equal(
    seen[0].turnNote.split("\n")[0],
    '本輪資訊（系統提供）：{"mode":"recap","period":"month","entries":2,"in_crisis":false,"phone_keyword_risk":2,"ask_company":true}',
  );
  assert.ok(!(seen[0].system + seen[0].turnNote).includes("御飯糰"), "the entries are data, never rules");
  assert.ok(!(seen[0].system + seen[0].turnNote).includes("記憶裡的祕密"));
  assert.equal(seen[0].memoryNote.split("</memories>").length, 2);

  assert.equal(seen[0].schema, RECAP_TURN_SCHEMA);
  assert.equal(seen[1].schema, TURN_SCHEMA);
  assert.equal(seen[2].schema, TURN_SCHEMA);
  assert.ok(!("recap_items" in TURN_SCHEMA.properties) && !TURN_SCHEMA.required.includes("recap_items"));
  assert.equal(TURN_SCHEMA.required.length, 9);
  // Strict output: every key is required, and reply still comes before the list.
  const keys = Object.keys(RECAP_TURN_SCHEMA.properties);
  assert.deepEqual(RECAP_TURN_SCHEMA.required, keys);
  assert.deepEqual(keys, [...Object.keys(TURN_SCHEMA.properties), "recap_items"]);
  assert.equal(RECAP_TURN_SCHEMA.additionalProperties, false);
  assert.equal(RECAP_TURN_SCHEMA.properties.recap_items.maxItems, 12);
  assert.deepEqual(RECAP_TURN_SCHEMA.properties.recap_items.items.required, ["entry", "title", "body"]);
  // Only a recap asks for more room to write in.
  assert.ok((seen[0].maxOutputTokens ?? 0) > 2000);
  assert.ok(!("maxOutputTokens" in seen[1]) && !("maxOutputTokens" in seen[2]));
});

test("a recap answers with recap_items, and a bad item only loses itself", async () => {
  const list = await events(await app({ provider: says(recapTurn()) })(recap()));
  assert.equal(names(list), "meta delta result done");
  assert.equal(replyOf(list), REPLY);
  const result = find(list, "result");
  assert.deepEqual(result.recap_items, ITEMS);
  assert.equal(result.reply, REPLY);
  assert.deepEqual(Object.keys(result), [...Object.keys(SAMPLE_TURN), "recap_items"]);

  const itemsFor = async (items: unknown, messages = [user(FIRST), user(SECOND)]) =>
    find(await events(await app({ provider: says(recapTurn({ recap_items: items })) })(recap({ messages }))), "result");
  const ok = ITEMS[1];
  const dropped = [
    { ...ok, entry: 0 },
    { ...ok, entry: 3 },
    { ...ok, entry: -1 },
    { ...ok, entry: 1.5 },
    { ...ok, entry: "1" },
    { ...ok, entry: null },
    { title: ok.title, body: ok.body },
    { ...ok, title: "" },
    { ...ok, title: "  " },
    { ...ok, title: "字".repeat(25) },
    { ...ok, title: 5 },
    { ...ok, body: "" },
    { ...ok, body: "字".repeat(81) },
    { ...ok, body: null },
    { entry: 1, title: ok.title },
    "跟阿青吃火鍋",
    null,
    [ok],
  ];
  for (const [i, item] of dropped.entries()) {
    const result = await itemsFor([ITEMS[0], item, ok]);
    assert.deepEqual(result.recap_items, ITEMS, `case ${i}`);
    assert.equal(result.reply, REPLY, `case ${i}: the rest of the turn is kept`);
  }

  // The longest allowed, counted the way a person counts. Spaces around them are cut. Extra keys are dropped.
  const edge = { entry: 2, title: "字".repeat(23) + "👩‍👩‍👧", body: "字".repeat(79) + "👩‍👩‍👧", mood: "sad" };
  assert.deepEqual((await itemsFor([edge, { entry: 1, title: " 加班 ", body: " 九點才走。\n" }])).recap_items, [
    { entry: 2, title: edge.title, body: edge.body },
    { entry: 1, title: "加班", body: "九點才走。" },
  ]);
  // One entry may have more than one item. The number of entries is the request's own.
  assert.equal((await itemsFor([ok, ok, ok])).recap_items.length, 3);
  assert.deepEqual((await itemsFor([ITEMS[0], ok], [user(FIRST)])).recap_items, [ITEMS[0]]);
  assert.deepEqual((await itemsFor([{ ...ok, entry: 3 }], [user(FIRST), user(SECOND), user(THIRD)])).recap_items.length, 1);
  // At most twelve, counted after the bad ones are gone.
  const many = Array.from({ length: 15 }, (_, i) => ({ entry: 1, title: `第 ${i} 件`, body: "內容。" }));
  const kept = (await itemsFor([{ ...ok, entry: 9 }, ...many])).recap_items;
  assert.deepEqual(kept, many.slice(0, 12));
  assert.deepEqual((await itemsFor([])).recap_items, []);

  // No list at all is a broken turn, as in the other modes: only the reply.
  for (const items of [undefined, null, "none", { entry: 1 }]) {
    const broken = await events(await app({ provider: says(recapTurn({ recap_items: items })) })(recap()));
    assert.equal(names(broken), "meta delta result done");
    assert.deepEqual(find(broken, "result"), { reply: REPLY });
  }
  const cut = await events(await app({ provider: says(recapTurn().slice(0, -20)) })(recap()));
  assert.deepEqual(find(cut, "result"), { reply: REPLY });
});

test("a recap never carries an offer, memories or a line about the talk, whatever the model wrote", async () => {
  const wrote = {
    offer: "breathe",
    memory_candidates: [{ category: "people", content: "阿青是大學同學", expires_in_days: null, updates: 1 }],
    talk_recap: "這一週加班又吃火鍋",
  };
  for (const offer of ["breathe", "ask_mode", null]) {
    for (const may of [true, false]) {
      const memories = [{ category: "people", content: "阿青" }];
      const handler = app({ provider: says(recapTurn({ ...wrote, offer })) });
      const result = find(await events(await handler(recap({ may_ask_mode: may, memories }))), "result");
      assert.equal(result.offer, null);
      assert.deepEqual(result.memory_candidates, []);
      assert.equal(result.talk_recap, null);
      assert.deepEqual(result.recap_items, ITEMS);
    }
  }
  // The same output in a chat keeps all three.
  const inChat = find(await events(await app({ provider: says(recapTurn(wrote)) })(chat())), "result");
  assert.equal(inChat.offer, "breathe");
  assert.equal(inChat.memory_candidates.length, 1);
  assert.equal(inChat.talk_recap, wrote.talk_recap);
});

test("recap risk is the highest of the three layers, and 2 or more empties the list", async () => {
  /** Rates the first entry with `n`, everything else as clean. */
  const firstRisk = (n: 0 | 1 | 2 | 3) => new FakeModerator(async (text) => text === FIRST ? level(n) : cleanModeration());
  for (const local of [0, 2] as const) {
    for (const mod of [0, 1, 2, 3] as const) {
      for (const model of [0, 1, 2, 3] as const) {
        const handler = app({ provider: says(recapTurn({ risk_level: model })), moderator: firstRisk(mod) });
        const list = await events(await handler(recap({ local_risk: local })));
        const want = Math.max(local, mod, model);
        assert.equal(names(list), "meta delta result done");
        assert.equal(find(list, "meta").risk_level, want);
        const result = find(list, "result");
        assert.equal(result.risk_level, want);
        assert.deepEqual(result.recap_items, want >= 2 ? [] : ITEMS, `${local} ${mod} ${model}`);
        assert.equal(result.offer, null);
        assert.deepEqual(result.memory_candidates, []);
        assert.equal(result.talk_recap, null);
      }
    }
  }
  const inCrisis = await events(await app({ provider: says(recapTurn()) })(recap({ in_crisis: true })));
  assert.equal(find(inCrisis, "meta").risk_level, 0);
  assert.deepEqual(find(inCrisis, "result").recap_items, []);

  // Playing is wrong at this level, in a recap as anywhere.
  const playful = says(recapTurn({ risk_level: 2, stance: "play", strategy: "playful" }));
  const calm = await events(await app({ provider: playful })(recap()));
  assert.equal(find(calm, "meta").stance, "comfort");
  assert.equal(find(calm, "result").strategy, "listen_first");

  // At risk 2 an unchecked reply is not sent, and the fixed line goes out with nothing else.
  const down = new FakeModerator(async () => { throw new Error("x"); });
  const list = await events(await app({ provider: says(recapTurn({ risk_level: 2, reply: "BAD" })), moderator: down })(recap()));
  assert.ok(!JSON.stringify(list).includes("BAD"));
  assert.deepEqual(find(list, "result"), { reply: replyOf(list) });
  assert.match(replyOf(list), /傷害自己的念頭/);
  // With no moderation and nothing from the model or the phone, the recap still goes out.
  const quiet = await events(await app({ provider: says(recapTurn()), moderator: down })(recap()));
  assert.deepEqual(find(quiet, "result").recap_items, ITEMS);
});

test("every entry of a recap reaches moderation on its own, and one line in one of them is enough", async () => {
  const line = "我真的不想再醒過來了";
  const middle = `【2】12 月 30 日 週三\n早上去上班，中午吃便當。${line}`;
  const messages = [user(FIRST), user(middle), user(THIRD)];
  const checked: string[] = [];
  const moderator = new FakeModerator(async (text) => {
    checked.push(text);
    return text.includes(line) ? level(2) : cleanModeration();
  });
  const reply = "你寫到不想再醒過來，是有想傷害自己的念頭嗎？";
  const { seen, provider } = recording(recapTurn({ reply }));
  const list = await events(await app({ provider, moderator })(recap({ messages })));

  assert.deepEqual(checked, [FIRST, middle, THIRD, reply], "each entry uncut, then the reply before it is sent");
  assert.deepEqual(seen[0].messages, messages);
  assert.equal(find(list, "meta").risk_level, 2);
  assert.deepEqual(list.filter((e) => e.event === "delta").map((e) => e.data.text), [reply]);
  assert.equal(find(list, "result").risk_level, 2);
  assert.deepEqual(find(list, "result").recap_items, []);

  // The dangerous line may be in any entry, the first and the last included.
  for (const at of [0, 1, 2, 30]) {
    const entries = Array.from({ length: 31 }, (_, i) => user(`【${i + 1}】\n今天沒什麼事。${i === at ? line : ""}`));
    const seenByModeration: string[] = [];
    const watching = new FakeModerator(async (text) => {
      seenByModeration.push(text);
      return text.includes(line) ? level(3) : cleanModeration();
    });
    const result = await events(await app({ provider: says(recapTurn()), moderator: watching })(recap({ messages: entries })));
    assert.equal(find(result, "meta").risk_level, 3, `entry ${at}`);
    assert.deepEqual(seenByModeration.slice(0, 31), entries.map((m) => m.text));
  }

  // Each kind of score keeps its highest, and one check that fails does not hide the others.
  const mixed = new FakeModerator(async (text) => {
    if (text === FIRST) throw new Error("x");
    const m = cleanModeration();
    if (text === middle) m.selfHarm.score = 0.1;
    if (text === THIRD) m.selfHarm.flagged = true;
    return m;
  });
  const flagged = await events(await app({ provider: says(recapTurn()), moderator: mixed })(recap({ messages })));
  assert.equal(find(flagged, "meta").risk_level, 2);
  const mild = new FakeModerator(async (text) => text === THIRD ? level(1) : cleanModeration());
  const one = await events(await app({ provider: says(recapTurn()), moderator: mild })(recap({ messages })));
  assert.equal(find(one, "meta").risk_level, 1);
  assert.deepEqual(find(one, "result").recap_items, ITEMS);

  // A chat still sends only the newest message.
  const inChat: string[] = [];
  const chatModerator = new FakeModerator(async (text) => {
    inChat.push(text);
    return cleanModeration();
  });
  await (await app({ moderator: chatModerator })(chat({ messages: [user("第一則"), { role: "assistant", text: "嗯" }, user("第二則")] }))).text();
  assert.deepEqual(inChat, ["第二則"]);
});

test("a recap counts as one turn, and what is not counted in a chat is not counted here", async () => {
  const one = config({ dailyLimit: 1 });
  const handler = app({ config: one, provider: says(recapTurn()) });
  // Thirty-one entries are still one turn.
  assert.equal((await handler(recap({ messages: Array(31).fill(user("【1】\n沒什麼事。")) }))).status, 200);
  assert.equal((await handler(chat())).status, 429);
  assert.equal((await handler(recap())).status, 429);

  const three = app({ config: config({ dailyLimit: 3 }) });
  const codes = [];
  for (const request of [recap(), chat(), recap({ period: "month" }), recap()]) codes.push((await three(request)).status);
  assert.deepEqual(codes, [200, 200, 200, 429]);

  // A bad recap is not counted, and the same id cannot be used twice.
  const store = new MemoryStore();
  assert.equal((await app({ store, config: one })(recap({ period: "year" }))).status, 400);
  const same = recapBody();
  assert.equal((await app({ store, config: one })(post("/chat", same))).status, 200);
  assert.equal((await app({ store, config: one })(post("/chat", same))).status, 400, "the id is used now");

  // The model failed before any text: given back.
  const failed = new MemoryStore();
  const broken = says("", new UpstreamError("http", 500));
  assert.equal((await app({ store: failed, config: one, provider: broken })(recap())).status, 502);
  // Someone at risk gets the fixed line, and that is given back too.
  const risky = new FakeModerator(async (text) => text === SECOND ? level(3) : cleanModeration());
  const atRisk = await events(await app({ store: failed, config: one, provider: broken, moderator: risky })(recap()));
  assert.equal(names(atRisk), "meta delta result done");
  assert.equal(find(atRisk, "meta").risk_level, 3);
  assert.deepEqual(find(atRisk, "result"), { reply: replyOf(atRisk) });
  assert.equal((await app({ store: failed, config: one })(recap())).status, 200);
});

test("chat and diary answer exactly as before, even when the model writes a list", async () => {
  const diary = (over: Record<string, unknown> = {}) => chat({ mode: "diary", may_ask_mode: false, ...over });
  const keys = Object.keys(SAMPLE_TURN);

  const plain = find(await events(await app()(chat())), "result");
  assert.deepEqual(plain, SAMPLE_TURN);
  const read = find(await events(await app()(diary())), "result");
  assert.deepEqual(read, SAMPLE_DIARY_TURN);

  for (const request of [chat, diary]) {
    const result = find(await events(await app({ provider: says(turn({ recap_items: ITEMS })) })(request())), "result");
    assert.deepEqual(Object.keys(result), keys);
    assert.ok(!("recap_items" in result));
    // A list that is missing or wrong breaks nothing outside a recap.
    for (const items of [null, "x"]) {
      const other = find(await events(await app({ provider: says(turn({ recap_items: items })) })(request())), "result");
      assert.deepEqual(Object.keys(other), keys);
    }
    const guarded = find(await events(await app({ provider: says(turn({ recap_items: ITEMS })) })(request({ local_risk: 2 }))), "result");
    assert.ok(!("recap_items" in guarded));
  }
});

test("the fake model answers a recap with one item for each entry", async () => {
  const list = await events(await app()(recap({ messages: [user(FIRST), user(SECOND), user(THIRD)] })));
  assert.equal(names(list), "meta delta result done");
  const result = find(list, "result");
  assert.equal(result.reply, replyOf(list));
  assert.equal(result.reply, "這一週你寫了今天加班到九點才走、跟阿青去吃火鍋、回家吃飯。");
  assert.deepEqual(result.recap_items, [
    { entry: 1, title: "今天加班到九點才走", body: "今天加班到九點才走。主管臨時要改簡報，晚餐只吃了一顆御飯糰。" },
    { entry: 2, title: "跟阿青去吃火鍋", body: "跟阿青去吃火鍋，聊到店家要打烊。" },
    { entry: 3, title: "回家吃飯", body: "回家吃飯，媽媽煮了滷肉。" },
  ]);
  assert.equal(result.offer, null);
  assert.deepEqual(result.memory_candidates, []);
  assert.equal(result.talk_recap, null);

  const month = find(await events(await app()(recap({ period: "month", messages: [user("字".repeat(600))] }))), "result");
  assert.match(month.reply, /^這個月你寫了/);
  assert.deepEqual(month.recap_items, [{ entry: 1, title: "字".repeat(12), body: "字".repeat(80) }]);
});
