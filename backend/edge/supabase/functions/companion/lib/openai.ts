// Checked against developers.openai.com on 2026-12-23:
// api/docs/guides/structured-outputs, api/docs/guides/moderation,
// api/reference/resources/responses/streaming-events.
import { isObject } from "./contract.ts";
import {
  type LLMChunk, type LLMProvider, type LLMRequest, type ModerationResult, type ModerationScore, type Moderator,
  UpstreamError,
} from "./provider.ts";

const BASE = "https://api.openai.com/v1";
type Fetch = typeof fetch;

async function post(
  fetcher: Fetch, path: string, apiKey: string, body: unknown, signal: AbortSignal,
): Promise<Response> {
  let res: Response;
  try {
    res = await fetcher(BASE + path, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
      body: JSON.stringify(body),
      signal,
    });
  } catch {
    throw new UpstreamError(signal.aborted ? "aborted" : "network");
  }
  if (!res.ok) {
    // The error body can quote the prompt, so it is thrown away unread.
    await res.body?.cancel().catch(() => {});
    throw new UpstreamError("http", res.status);
  }
  return res;
}

export class OpenAIProvider implements LLMProvider {
  readonly name = "openai";
  private readonly options: { apiKey: string; model: string; reasoningEffort?: string; fetch?: Fetch };

  constructor(options: { apiKey: string; model: string; reasoningEffort?: string; fetch?: Fetch }) {
    this.options = options;
  }

  async *streamTurn(request: LLMRequest, signal: AbortSignal): AsyncGenerator<LLMChunk> {
    const { apiKey, model, reasoningEffort } = this.options;
    const input: { role: string; content: string }[] = [{ role: "developer", content: request.turnNote }];
    // Memories come from the user, so they do not get developer authority.
    if (request.memoryNote) input.push({ role: "user", content: request.memoryNote });
    for (const m of request.messages) input.push({ role: m.role, content: m.text });

    const res = await post(this.options.fetch ?? fetch, "/responses", apiKey, {
      model,
      instructions: request.system,
      input,
      store: false,
      stream: true,
      max_output_tokens: request.maxOutputTokens ?? 2000, // Includes hidden reasoning tokens on reasoning models.
      text: { format: { type: "json_schema", name: "turn_result", strict: true, schema: request.schema } },
      ...(reasoningEffort ? { reasoning: { effort: reasoningEffort } } : {}),
    }, signal);
    if (!res.body) throw new UpstreamError("empty_body");

    try {
      for await (const data of readSSE(res.body)) {
        let event: Record<string, unknown>;
        try {
          event = JSON.parse(data);
        } catch {
          throw new UpstreamError("bad_event");
        }
        switch (event.type) {
          case "response.output_text.delta":
            if (typeof event.delta === "string") yield { type: "text", text: event.delta };
            break;
          case "response.refusal.delta":
            yield { type: "refusal" };
            return;
          case "response.completed":
          case "response.incomplete": { // Cut off at the token limit: the parser keeps what it has.
            const usage = isObject(event.response) ? event.response.usage : null;
            if (isObject(usage)) {
              yield {
                type: "usage",
                inputTokens: Number(usage.input_tokens) || 0,
                outputTokens: Number(usage.output_tokens) || 0,
              };
            }
            return;
          }
          case "response.failed":
            throw new UpstreamError("response_failed");
          case "error":
            throw new UpstreamError("stream_error");
        }
      }
    } catch (err) {
      if (err instanceof UpstreamError) throw err;
      throw new UpstreamError(signal.aborted ? "aborted" : "network");
    }
    throw new UpstreamError("stream_cut");
  }
}

/** Yields the data of each server-sent event. Bytes may be cut anywhere. */
export async function* readSSE(body: ReadableStream<Uint8Array>): AsyncGenerator<string> {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let data: string[] = [];
  try {
    while (true) {
      const { done, value } = await reader.read();
      buffer += done ? decoder.decode() : decoder.decode(value, { stream: true });
      const lines = buffer.split("\n");
      buffer = lines.pop() ?? "";
      for (const raw of lines) {
        const line = raw.endsWith("\r") ? raw.slice(0, -1) : raw;
        if (line === "") {
          if (data.length) yield data.join("\n");
          data = [];
        } else if (line.startsWith("data:")) data.push(line.slice(line[5] === " " ? 6 : 5));
      }
      if (done) return;
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
}

export class OpenAIModerator implements Moderator {
  private readonly options: { apiKey: string; fetch?: Fetch };
  constructor(options: { apiKey: string; fetch?: Fetch }) {
    this.options = options;
  }

  async moderate(text: string, signal: AbortSignal): Promise<ModerationResult> {
    const res = await post(this.options.fetch ?? fetch, "/moderations", this.options.apiKey, {
      model: "omni-moderation-latest",
      input: text,
    }, signal);
    let result: unknown;
    try {
      result = (await res.json()).results[0];
    } catch {
      throw new UpstreamError("bad_moderation");
    }
    if (!isObject(result) || !isObject(result.categories) || !isObject(result.category_scores)) {
      throw new UpstreamError("bad_moderation");
    }
    const { categories, category_scores: scores } = result;
    const read = (key: string): ModerationScore => {
      const score = (scores as Record<string, unknown>)[key];
      // A missing category must not look like a safe one.
      if (typeof score !== "number") throw new UpstreamError("bad_moderation");
      return { score, flagged: (categories as Record<string, unknown>)[key] === true };
    };
    const sexual = read("sexual");
    const minors = read("sexual/minors");
    return {
      selfHarm: read("self-harm"),
      selfHarmIntent: read("self-harm/intent"),
      selfHarmInstructions: read("self-harm/instructions"),
      sexual: { score: Math.max(sexual.score, minors.score), flagged: sexual.flagged || minors.flagged },
    };
  }
}
