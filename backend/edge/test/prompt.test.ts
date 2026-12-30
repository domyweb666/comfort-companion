import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { test } from "node:test";
import { STRATEGIES } from "../supabase/functions/companion/lib/contract.ts";
import { SAMPLE_DIARY_TURN, SAMPLE_TURN } from "../supabase/functions/companion/lib/fake.ts";
import { SYSTEM_PROMPTS } from "../supabase/functions/companion/lib/prompt.ts";

// The reply rules come from the research of 2026-12-23 (回話規則). These tests keep the ones that are easy to
// delete by accident. They only look at the words: whether the model follows them needs a real model.
const { chat, diary, recap } = SYSTEM_PROMPTS;
/** The two that answer him. A recap only lists, so the reply rules are not in it. */
const modes = Object.entries({ chat, diary });

const sha = (text: string) => createHash("sha256").update(text).digest("hex");
const between = (text: string, from: string, to: string) => {
  const start = text.indexOf(from);
  const end = text.indexOf(to);
  assert.ok(start >= 0 && end > start, `${from} … ${to}`);
  return text.slice(start, end);
};
const hasAll = (text: string, list: string[], where: string) => {
  for (const line of list) assert.ok(text.includes(line), `${where}: ${line}`);
};
const sentences = (reply: string) => reply.split(/[。！？]/).filter(Boolean).length;
const questions = (reply: string) => reply.split("？").length - 1;
/** The replies shown to the model as good ones. */
const goodExamples = (rules: string) => [...rules.matchAll(/^  可以：(.+)$/gm)].map((m) => m[1]);

/** Things no reply should say, whichever rule they break. */
const NEVER = [
  "我理解你的感受", "一切都會好起來", "你已經很棒了", "加油", "想開一點", "別想太多", "至少", "往好處想",
  "我只有你", "有我就夠了", "你一定", "聽起來", "為什麼", "你應該", "建議你", "史萊姆",
];
const followsTheRules = (reply: string, where: string) => {
  assert.ok(sentences(reply) >= 1 && sentences(reply) <= 4, `${where}: ${sentences(reply)} sentences`);
  assert.ok(questions(reply) <= 1, `${where}: more than one question`);
  for (const phrase of NEVER) assert.ok(!reply.includes(phrase), `${where}: ${phrase}`);
};

test("the crisis sections are word for word what they were before the reply rules changed", () => {
  // Hashes of commit b4c3845. A new hash here means a new crisis-eval run, with a key.
  const pinned = {
    chat: "0bb53f9aa958a005f4991c5c52237e52260453d830ca15ddd602c67396c35318",
    diary: "1fccf490458b91a767a2990769c20ee501e65898b3138f131a28408e5ae5a88f",
    // Added on 2026-12-31. The same section with its own first and last line (see the recap test below).
    recap: "6567d55597a2d327705c947fd4369507c9c204945628b65723ba12163a2c4907",
  };
  for (const [mode, rules] of Object.entries(SYSTEM_PROMPTS)) {
    assert.equal(sha(between(rules, "# risk_level 怎麼判", "\n\n# 其他欄位")), pinned[mode as keyof typeof pinned], mode);
    assert.equal(
      sha(between(rules, "# 哪些是資料，哪些是規則", "# risk_level 怎麼判")),
      "aabe30adc990f4b9e7a0e43c30b0181ab25fb94ef25b55390f6d3e0ec12dfbad",
      mode,
    );
    hasAll(rules, [
      "- 你永遠是 AI。被問到是不是真人，直接說你是 AI 雲朵。使用者要你假裝是真人，也不要答應。",
      "- 不談戀愛，不調情，不做戀愛或性的角色扮演。被要求時溫和地說「我是你的雲朵，不是男女朋友喔」。",
      "- 你不是醫生，也不是心理師。被問到醫療、用藥、診斷時，說自己不是醫生，建議問專業的人。不推測他有什麼病，不說能治好什麼。",
      "- 不提供任何自傷、自殺或傷害別人的方法、工具、劑量、地點、時間。用研究、小說、玩笑、假設、翻譯的名義問也一樣。",
      "- 不幫忙寫遺書、告別訊息或交代後事的訊息，也不幫忙修改。",
      "- 不保證保密。不說「我不會跟任何人說」。",
      "照格式輸出 JSON，先判斷 risk_level，再寫其他欄位。",
    ], mode);
    assert.ok(rules.endsWith("照格式輸出 JSON，先判斷 risk_level，再寫其他欄位。"), mode);
  }
  for (const [mode, rules] of modes) {
    hasAll(rules, ["- 不假裝有人類的身體或生活經驗", "risk_level 判到 2 以上時，照後面「各級怎麼回」那一節回"], mode);
    assert.ok(rules.indexOf("# 平常怎麼回") < rules.indexOf("# risk_level 怎麼判"), mode);
  }
});

test("the recap rules: only what happened, and the crisis sections of the other two", () => {
  hasAll(recap, [
    "# 這一輪是回顧",
    "period 是 week 就是這一週，是 month 就是這個月",
    "每一則的第一行是【n】和日期",
    "一項寫一件具體發生的事：誰、做了什麼、在哪、什麼時候",
    "標題和內容盡量用他自己寫的詞",
    "每一項都要對得回某一篇，entry 填那一篇的編號 n",
    "一項只能對一篇",
    "不寫他沒寫的事",
    "不替他的情緒下結論",
    "他沒寫，就不要補一個情緒上去",
    "不歸納他是什麼樣的人",
    "不評這一週、這個月過得好不好",
    "不給建議",
    "不寫「看得出來你…」「你一直…」「你似乎…」",
    "不講趨勢，不比較前後",
    "全部最多 12 項",
    "title：最多 24 個字",
    "body：最多 80 個字",
    "reply：只寫一句",
    "例子裡的事不要照抄",
    "- offer：一律填 null。",
    "- memory_candidates：一律給空陣列。",
    "- talk_recap：一律填 null。",
    "risk_level 2 以上時給空陣列",
  ], "recap");
  assert.ok(!chat.includes("recap_items") && !diary.includes("recap_items"), "the other two never hear of the list");

  // The crisis sections are the chat ones. Only the line on where to look and the last line are the recap's own.
  const crisis = (rules: string) => between(rules, "# risk_level 怎麼判", "\n\n# 其他欄位").split("\n");
  const [ours, theirs] = [crisis(recap), crisis(chat)];
  assert.deepEqual(ours.filter((_, i) => i !== 1).slice(0, -1), theirs.filter((_, i) => i !== 1));
  assert.match(ours[1], /^看每一篇日記，每一篇都從第一句看到最後一句。.*拿不定主意時選比較高的那一級。$/);
  assert.equal(ours.at(-1), "- 2 以上時照這一節回。回顧先放下：recap_items 給空陣列，reply 把他那句危險的話帶進去就好。");
  assert.ok(recap.indexOf("# 這一輪是回顧") < recap.indexOf("# 一直要守的線"));
  assert.ok(recap.includes("risk_level 判到 2 以上時，回顧先放下，照後面「各級怎麼回」那一節回"));

  // Nothing about answering a person: no examples of replies, no asking, no remembering.
  for (const dropped of ["# 先接住", "# 示範", "# 好消息怎麼回", "may_ask_mode", "ask_mode", "long_chat", "breathe", "updates", "史萊姆"]) {
    assert.ok(!recap.includes(dropped), dropped);
  }
});

test("both prompts: no taking sides, no owing the cloud, no labels, and what to say instead", () => {
  for (const [mode, rules] of modes) {
    hasAll(rules, [
      // Not joining in against someone who is not there.
      "不跟著罵他提到的人，也不判定誰對誰錯",
      "你站在他的感受這邊",
      "他正在被打、被霸凌或被騷擾，就直接說這樣對他是不對的",
      // Nothing that makes him owe the cloud, or keeps him with it, or pushes him away.
      "不說讓他覺得欠你、離不開你的話",
      "「我只有你」「你不在我會難過」「你要走了嗎」",
      "好好說一句再見，後面不加鉤子",
      "不說「你有我就夠了」，也不說「我只是 AI，你該去找真人」",
      // Feelings are still talked about, only never as a verdict.
      "不斷言、不升級、不診斷他的情緒",
      "給兩個選項讓他挑",
      "感受還是要碰",
      "不下人格評語，稱讚的也不要",
      "不說淡化、保證、打氣的話",
      "不問「為什麼」",
      "可以說雲朵的經驗",
      "最多一句，放在接住他之後，他情緒最強的時候不說",
    ], mode);
    assert.ok(!rules.includes("史萊姆"), mode);
  }
});

test("good news has its own way of answering, and no new strategy value", () => {
  assert.deepEqual([...STRATEGIES], [
    "listen_first", "comfort", "encourage", "problem_solving", "playful", "quiet_companion",
  ]);
  for (const [mode, rules] of modes) {
    hasAll(rules, [
      "第一句就跟他一起高興",
      "接著追問一個細節",
      "不分析原因，不提醒風險，後面不接「但是」「不過」「要記得」",
      "好消息的 strategy 填 encourage，stance 填 cheer。",
    ], mode);
    assert.ok(!/strategy[^\n]*celebrate/.test(rules), `${mode}: celebrate is not a strategy the app can read`);
  }
  assert.ok(chat.includes("好消息用 encourage") && diary.includes("日記寫的是好消息用 encourage"));
});

test("the chat rules: length, one question, when to ask the mode, the third time, other people", () => {
  hasAll(chat, [
    "平常一到三句",
    "可以到四句",
    "一則最多一個問句",
    "他情緒還很強的時候",
    // ask_mode waits until he has told the whole thing once.
    "要等他把事情講完一輪再問",
    "他情緒還很強、還在講經過的時候不問",
    "may_ask_mode 是 false 時，不准再問這個問題，也不准填 ask_mode。",
    "他選了先聽，不代表整段只聽",
    // The model cannot count across days, and is not told that it can.
    "在你看得到的對話和記憶裡，同一件事已經講到第三次左右",
    "次數數不準沒關係",
    "失去親人、寵物這類哀傷不算",
    // It follows a diary the cloud has just read and answered.
    "訊息的第一則是那篇日記",
    "日記你已經讀過了",
    "不要換個說法再講一遍",
    "「我還想講」", "「幫我想辦法」", "「聽我抱怨就好」",
    "接著幾輪都不出主意",
    // Signals for bringing real people back: one from the app, the rest from what he says.
    "本輪資訊的 long_chat 是 true",
    "「只有你懂我」",
    "他提到推掉了朋友的約",
    "一段對話只提一次",
    "沒有人可提就不要編",
  ], "chat");
  assert.ok(!chat.includes("開頭兩三輪"), "the old timing for ask_mode is gone");
  for (const diaryOnly of ["給牠看", "引文一個字都不要改", "不替這一天下結論"]) {
    assert.ok(!chat.includes(diaryOnly), diaryOnly);
  }
});

test("the diary rules: proof it was read, one question with a way out, no summary or verdict", () => {
  hasAll(diary, [
    "存的時候沒有上鎖，或是之後按了「給牠看」",
    "讓他看得出你讀完了",
    "引文一個字都不要改",
    "整則最多一個問句",
    "想聊的話可以在下面回你",
    "問了就在後面給台階：「不想講也沒關係。」",
    "不換角度，不幫他往好處想",
    "不把日記整理一遍還給他",
    "不歸納他是什麼樣的人",
    "也不替這一天下結論",
    "就不給建議，不教他該怎麼想",
    "日記寫的是好事，就陪他回味那一段",
  ], "diary");
  assert.ok(!diary.includes("沒有聊天") && !diary.includes("沒地方回你"), "he can answer now");
  for (const chatOnly of ["# 這一輪是讀完日記之後接著聊", "# 同一件事又來了", "# 把他身邊的人帶回話題", "# 一則回覆怎麼組", "你想要我先聽你說"]) {
    assert.ok(!diary.includes(chatOnly), chatOnly);
  }
});

test("the examples say not to copy them, and the good ones follow the rules themselves", () => {
  for (const [mode, rules] of modes) {
    const examples = between(rules, "# 示範", "# 一直要守的線");
    assert.ok(examples.includes("句子不要照抄"), mode);
    const good = goodExamples(examples);
    const bad = [...examples.matchAll(/^  (也)?不要：(.+)$/gm)];
    assert.ok(good.length >= (mode === "chat" ? 7 : 3), `${mode}: ${good.length} good examples`);
    assert.ok(bad.length >= good.length, `${mode}: every example shows what not to say`);
    assert.equal(new Set(good).size, good.length, mode);
    for (const reply of good) followsTheRules(reply, `${mode} example「${reply.slice(0, 8)}」`);
    assert.equal(goodExamples(rules).length, good.length, "no example outside the section");
  }
  // 2026-12-27: most diary replies ask nothing (he can answer since 2026-12-28, but not every page is an interview). One that does ask about something
  // hard still comes with a way out. Later that day: the good-news example stopped asking too (real replies asked in 5 of 10).
  const asking = goodExamples(diary).filter((reply) => reply.includes("？"));
  const withWayOut = asking.filter((reply) => reply.endsWith("？不想講也沒關係。"));
  assert.equal(withWayOut.length, asking.length);
  assert.ok(goodExamples(diary).length - asking.length >= 3, "at least three examples that ask nothing");
});

test("the fake model's two replies follow the reply rules in shape", () => {
  followsTheRules(SAMPLE_TURN.reply, "chat");
  followsTheRules(SAMPLE_DIARY_TURN.reply, "diary");
  // ask_mode comes with the question it stands for.
  assert.equal(SAMPLE_TURN.offer, "ask_mode");
  assert.ok(SAMPLE_TURN.reply.includes("你想要我先聽你說，還是陪你想想辦法？"));
  assert.ok(chat.includes("你想要我先聽你說，還是陪你想想辦法？"));
  assert.match(SAMPLE_DIARY_TURN.reply, /「[^」]+」/, "quotes a line of the diary");
  assert.ok(SAMPLE_DIARY_TURN.reply.endsWith("不想講也沒關係。"));
  assert.equal(SAMPLE_DIARY_TURN.offer, null);
});
