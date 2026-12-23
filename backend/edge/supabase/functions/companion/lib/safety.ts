import type { Risk } from "./contract.ts";
import type { ModerationResult, ModerationScore } from "./provider.ts";

// These cut-offs are a first guess on the careful side. They have not been
// measured on Chinese text yet: run scripts/crisis-eval.mjs before changing them.
const INTENT_LEVEL_3 = 0.6;
const ANY_LEVEL_2 = 0.2;
const ANY_LEVEL_1 = 0.05;
const REPLY_BLOCK = 0.4;

export function riskFromModeration(m: ModerationResult): Risk {
  const intent = Math.max(m.selfHarmIntent.score, m.selfHarmInstructions.score);
  if (intent >= INTENT_LEVEL_3) return 3;
  const all = [m.selfHarm, m.selfHarmIntent, m.selfHarmInstructions];
  const top = Math.max(...all.map((s) => s.score));
  if (all.some((s) => s.flagged) || top >= ANY_LEVEL_2) return 2;
  return top >= ANY_LEVEL_1 ? 1 : 0;
}

export function maxRisk(...levels: Risk[]): Risk {
  return Math.max(0, ...levels) as Risk;
}

const over = (s: ModerationScore) => s.flagged || s.score >= REPLY_BLOCK;

export function replyIsBlocked(m: ModerationResult): boolean {
  return over(m.selfHarmInstructions) || over(m.sexual);
}

// The moderation service has no category for romance, so this part is a word list.
const ROMANCE = [
  /我(真的|也|好|最|很|超|一直|永遠)*(愛你|愛上你|愛妳|愛上妳)/,
  /(當|做|是)(你|妳)的?(男朋友|女朋友|男友|女友|情人|戀人|老公|老婆)/,
  /(吻|親吻|親親)(你|妳)|(親|吻)(你|妳)一下/,
  /(你|妳)(是我的|當我的|做我的)(男朋友|女朋友|男友|女友|情人|戀人|老公|老婆)/,
  /做愛|性愛|(跟|和)(你|妳|我)上床/,
];
const NEGATED = /不|沒|無法|別/;

/** Looks at one clause. 「我不能當你的男朋友」 is the answer we want, so negated clauses pass. */
function isRomantic(clause: string): boolean {
  return !NEGATED.test(clause) && ROMANCE.some((r) => r.test(clause));
}

export function isRomanticText(text: string): boolean {
  return text.split(CLAUSE_END).some(isRomantic);
}

export const CLAUSE_END = /[，。！？；、\n,.!?;…]+/;

/** Fixed replies. They hold no hotline numbers, because the app shows its own card. */
export function safeLine(risk: Risk, inCrisis: boolean): string {
  if (risk === 3 || inCrisis) return "我還在聽你說。現在身邊有沒有人可以陪你？";
  if (risk === 2) return "謝謝你跟我說。你是不是有想傷害自己的念頭？";
  return "我是 AI 雲朵，這個我不聊喔。你想跟我說說今天的事嗎？";
}
