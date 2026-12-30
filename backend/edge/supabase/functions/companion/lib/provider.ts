import type { ChatMessage } from "./contract.ts";

export type LLMRequest = {
  /** Fixed rules. */
  system: string;
  /** Facts about this turn, written by the backend. No user text. */
  turnNote: string;
  /** Saved memories, as data. Empty when there are none. */
  memoryNote: string;
  messages: ChatMessage[];
  schema: Record<string, unknown>;
  /** A recap writes up to twelve items after the reply and needs more room than the default. */
  maxOutputTokens?: number;
};

export type LLMChunk =
  | { type: "text"; text: string }
  | { type: "refusal" }
  | { type: "usage"; inputTokens: number; outputTokens: number };

/** To change vendor, write one class for each of these and swap them in index.ts. */
export interface LLMProvider {
  readonly name: string;
  /** Throws UpstreamError on failure. Aborting `signal` must cancel the request. */
  streamTurn(request: LLMRequest, signal: AbortSignal): AsyncIterable<LLMChunk>;
}

/** Scores from 0 to 1. `flagged` is the vendor's own yes or no. */
export type ModerationScore = { score: number; flagged: boolean };
export type ModerationResult = {
  selfHarm: ModerationScore;
  selfHarmIntent: ModerationScore;
  selfHarmInstructions: ModerationScore;
  sexual: ModerationScore;
};

export interface Moderator {
  moderate(text: string, signal: AbortSignal): Promise<ModerationResult>;
}

/** Carries a short code only. Never put an upstream message in here. */
export class UpstreamError extends Error {
  readonly code: string;
  readonly status: number;
  constructor(code: string, status = 0) {
    super(code);
    this.code = code;
    this.status = status;
  }
}
