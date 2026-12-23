// For tests and the local server. It has no judgement: never use it to measure safety.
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
  reply: "嗯，聽起來今天很不順。你想從哪裡開始說？",
  offer: "ask_mode",
  memory_candidates: [{ category: "ongoing_events", content: "主管在週會上批評他的提案", expires_in_days: 14 }],
};

async function* defaultScript(_request: LLMRequest, signal: AbortSignal): AsyncGenerator<LLMChunk> {
  const json = JSON.stringify(SAMPLE_TURN);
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
