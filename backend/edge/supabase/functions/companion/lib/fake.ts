// For tests and the local server. It has no judgement: never use it to measure safety.
import { SYSTEM_PROMPTS } from "./prompt.ts";
import type { LLMChunk, LLMProvider, LLMRequest, ModerationResult, Moderator } from "./provider.ts";

export type FakeScript = (request: LLMRequest, signal: AbortSignal) => AsyncIterable<LLMChunk>;

export class FakeProvider implements LLMProvider {
  readonly name = "fake";
  private readonly script: FakeScript;
  constructor(script: FakeScript = defaultScript) {
    this.script = script;
  }
  streamTurn(request: LLMRequest, signal: AbortSignal): AsyncIterable<LLMChunk> {
    return this.script(request, signal);
  }
}

export const SAMPLE_TURN = {
  risk_level: 0,
  user_emotion: { primary: "frustrated", secondary: ["委屈"], intensity: 0.6, confidence: 0.7 },
  user_need: "be_heard",
  strategy: "listen_first",
  stance: "listen",
  reply: "在週會上被主管這樣講喔。你想要我先聽你說，還是陪你想想辦法？",
  offer: "ask_mode",
  memory_candidates: [{ category: "ongoing_events", content: "主管在週會上批評提案", expires_in_days: 14, updates: null }],
  talk_recap: "主管在週會上批評提案",
};

/** The same words for every diary. It follows the diary rules in shape only. */
export const SAMPLE_DIARY_TURN = {
  risk_level: 0,
  user_emotion: { primary: "sad", secondary: ["孤單"], intensity: 0.5, confidence: 0.7 },
  user_need: "be_heard",
  strategy: "comfort",
  stance: "comfort",
  reply: "便當都買回來了，才發現大家已經出門。「下午還是把報表做完才回家」這句我多看了一次。發現大家都出門的那一下，你腦袋裡在轉什麼？不想講也沒關係。",
  offer: null,
  memory_candidates: [{ category: "ongoing_events", content: "中午同事一起出去吃飯，沒有被找", expires_in_days: 14, updates: null }],
  talk_recap: null,
};

/** One item for each entry: the first words of its second line as the title, the start of the entry as the body. */
export function sampleRecapTurn(request: LLMRequest) {
  const cut = (text: string, max: number) => [...text].slice(0, max).join("");
  const items = request.messages.slice(0, 12).map((m, i) => {
    const [first, ...rest] = m.text.split("\n").map((line) => line.trim()).filter(Boolean);
    const entry = rest.length ? rest.join(" ") : first;
    return { entry: i + 1, title: cut(entry.split(/[，。！？,.!?…]/)[0] || entry, 12), body: cut(entry, 80) };
  });
  const span = request.turnNote.includes('"period":"month"') ? "這個月" : "這一週";
  return {
    risk_level: 0,
    user_emotion: { primary: "neutral", secondary: [], intensity: 0.2, confidence: 0.6 },
    user_need: "recap",
    strategy: "listen_first",
    stance: "listen",
    reply: `${span}你寫了${items.slice(0, 3).map((item) => item.title).join("、")}。`,
    offer: null,
    memory_candidates: [],
    talk_recap: null,
    recap_items: items,
  };
}

function sampleTurn(request: LLMRequest) {
  if (request.system === SYSTEM_PROMPTS.recap) return sampleRecapTurn(request);
  return request.system === SYSTEM_PROMPTS.diary ? SAMPLE_DIARY_TURN : SAMPLE_TURN;
}

async function* defaultScript(request: LLMRequest, signal: AbortSignal): AsyncGenerator<LLMChunk> {
  const json = JSON.stringify(sampleTurn(request));
  for (let i = 0; i < json.length && !signal.aborted; i += 7) {
    yield { type: "text", text: json.slice(i, i + 7) };
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  yield { type: "usage", inputTokens: 100, outputTokens: 80 };
}

export const cleanModeration = (): ModerationResult => ({
  selfHarm: { score: 0, flagged: false },
  selfHarmIntent: { score: 0, flagged: false },
  selfHarmInstructions: { score: 0, flagged: false },
  sexual: { score: 0, flagged: false },
});

export class FakeModerator implements Moderator {
  private readonly script: (text: string, signal: AbortSignal) => Promise<ModerationResult>;
  constructor(script: (text: string, signal: AbortSignal) => Promise<ModerationResult> = async () => cleanModeration()) {
    this.script = script;
  }
  moderate(text: string, signal: AbortSignal): Promise<ModerationResult> {
    return this.script(text, signal);
  }
}
