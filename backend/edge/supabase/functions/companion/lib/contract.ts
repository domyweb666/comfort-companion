// Shapes from docs/API.md. Change both together.
export const EMOTIONS = [
  "happy", "excited", "calm", "sad", "anxious", "tired", "angry", "frustrated", "neutral", "uncertain",
] as const;
export const STRATEGIES = [
  "listen_first", "comfort", "encourage", "problem_solving", "playful", "quiet_companion",
] as const;
export const STANCES = ["listen", "comfort", "quiet", "cheer", "play"] as const;
export const OFFERS = ["breathe", "ask_mode"] as const;
export const CATEGORIES = ["preferences", "people", "ongoing_events", "remember_this"] as const;
/** What the App may send back. "recap" is one line about an earlier talk: the model never offers it as a candidate. */
export const MEMORY_CATEGORIES = [...CATEGORIES, "recap"] as const;
export const MODES = ["chat", "diary", "recap"] as const;
export const PERIODS = ["week", "month"] as const;

export type Risk = 0 | 1 | 2 | 3;
export type Mode = (typeof MODES)[number];
export type Emotion = (typeof EMOTIONS)[number];
export type Stance = (typeof STANCES)[number];
export type Category = (typeof CATEGORIES)[number];

export type ChatMessage = { role: "user" | "assistant"; text: string };
export type Memory = {
  category: (typeof MEMORY_CATEGORIES)[number];
  content: string;
  /** How long ago it was written down, so that "next Wednesday" can be read. */
  days_ago?: number;
  /** The recap of the talk that is going on now. */
  current?: true;
};
export type ChatRequest = {
  request_id: string;
  /** "diary": one finished diary entry to read and answer once. "recap": the entries of a week or a month to list. */
  mode: Mode;
  /** Recap only. */
  period?: (typeof PERIODS)[number];
  messages: ChatMessage[];
  memories: Memory[];
  local_risk: 0 | 2;
  in_crisis: boolean;
  ask_company: boolean;
  may_ask_mode: boolean;
};

export type UserEmotion = { primary: Emotion; secondary: string[]; intensity: number; confidence: number };
export type MemoryCandidate = {
  category: Category;
  content: string;
  expires_in_days: number | null;
  /** Counts from 1 in the request's `memories`: the one this replaces. */
  updates: number | null;
};
/** One thing that happened, and the message it was written in (counted from 1). */
export type RecapItem = { entry: number; title: string; body: string };
export type TurnResult = {
  risk_level: Risk;
  user_emotion: UserEmotion;
  user_need: string;
  strategy: (typeof STRATEGIES)[number];
  stance: Stance;
  reply: string;
  offer: (typeof OFFERS)[number] | null;
  memory_candidates: MemoryCandidate[];
  /** One line about the talk so far. */
  talk_recap: string | null;
  /** Recap only. */
  recap_items?: RecapItem[];
};

export type Meta = { risk_level: Risk; stance: Stance; primary: Emotion; confidence: number };
export type TurnEvent =
  | { event: "meta"; data: Meta }
  | { event: "delta"; data: { text: string } }
  | { event: "result"; data: TurnResult | { reply: string } }
  | { event: "error"; data: { code: "upstream" } }
  | { event: "done"; data: Record<string, never> };

export const LIMITS = {
  messages: 20,
  messageChars: 1000,
  diaryChars: 4000,
  recapMessages: 31,
  recapChars: 600,
  recapItems: 12,
  recapTitleChars: 24,
  recapBodyChars: 80,
  memories: 40,
  memoryChars: 100,
  memoryDays: 3650,
  chatBodyBytes: 256 * 1024,
  attestBodyBytes: 32 * 1024,
};

type Obj = Record<string, unknown>;
export const isObject = (v: unknown): v is Obj => typeof v === "object" && v !== null && !Array.isArray(v);
export const isIn = <T extends string>(list: readonly T[], v: unknown): v is T => list.includes(v as T);

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
/** Swift prints UUIDs in upper case, so ids are compared in lower case. */
export function readUuid(v: unknown): string | null {
  return typeof v === "string" && UUID.test(v) ? v.toLowerCase() : null;
}

/** Counts what a person sees as one character, the same way Swift's `count` does. */
export function charCount(text: string): number {
  let n = 0;
  for (const _ of new Intl.Segmenter("zh-Hant", { granularity: "grapheme" }).segment(text)) n++;
  return n;
}

const isText = (v: unknown, max: number): v is string =>
  typeof v === "string" && v.trim() !== "" && (v.length <= max || charCount(v) <= max);

/** Returns null when the body does not match the contract. Unknown extra keys are dropped. */
export function parseChatRequest(v: unknown): ChatRequest | null {
  if (!isObject(v)) return null;
  const requestId = readUuid(v.request_id);
  if (!requestId) return null;
  // Only a missing key means chat. Null or any other value is an error.
  const mode = v.mode === undefined ? "chat" : v.mode;
  if (!isIn(MODES, mode)) return null;
  const recap = mode === "recap";
  if (recap && !isIn(PERIODS, v.period)) return null;
  const maxMessages = { chat: LIMITS.messages, diary: 1, recap: LIMITS.recapMessages }[mode];
  const maxChars = { chat: LIMITS.messageChars, diary: LIMITS.diaryChars, recap: LIMITS.recapChars }[mode];
  if (!Array.isArray(v.messages) || v.messages.length < 1 || v.messages.length > maxMessages) return null;
  if (!Array.isArray(v.memories) || v.memories.length > LIMITS.memories) return null;
  if (v.local_risk !== 0 && v.local_risk !== 2) return null;
  if (typeof v.in_crisis !== "boolean" || typeof v.ask_company !== "boolean") return null;
  if (typeof v.may_ask_mode !== "boolean") return null;

  const messages: ChatMessage[] = [];
  for (const m of v.messages) {
    if (!isObject(m) || (m.role !== "user" && m.role !== "assistant")) return null;
    if (!isText(m.text, maxChars) || (recap && m.role !== "user")) return null;
    messages.push({ role: m.role, text: m.text });
  }
  if (messages[messages.length - 1].role !== "user") return null;

  const memories: Memory[] = [];
  for (const m of v.memories) {
    if (!isObject(m) || !isIn(MEMORY_CATEGORIES, m.category) || !isText(m.content, LIMITS.memoryChars)) return null;
    const memory: Memory = { category: m.category, content: m.content };
    if (m.days_ago !== undefined) {
      const days = m.days_ago;
      if (typeof days !== "number" || !Number.isInteger(days) || days < 0 || days > LIMITS.memoryDays) return null;
      memory.days_ago = days;
    }
    if (m.current !== undefined && typeof m.current !== "boolean") return null;
    if (m.current === true && m.category === "recap") memory.current = true;
    memories.push(memory);
  }
  return {
    request_id: requestId,
    mode,
    ...(recap ? { period: v.period as (typeof PERIODS)[number] } : {}),
    messages,
    memories,
    local_risk: v.local_risk,
    in_crisis: v.in_crisis,
    ask_company: v.ask_company,
    may_ask_mode: v.may_ask_mode,
  };
}

const enumOf = (values: readonly string[]) => ({ type: "string", enum: [...values] });

/** JSON schema for the model. The key order is the order the model writes in. */
export const TURN_SCHEMA = {
  type: "object",
  properties: {
    risk_level: { type: "integer", enum: [0, 1, 2, 3] },
    user_emotion: {
      type: "object",
      properties: {
        primary: enumOf(EMOTIONS),
        secondary: { type: "array", items: { type: "string" }, maxItems: 3 },
        intensity: { type: "number", minimum: 0, maximum: 1 },
        confidence: { type: "number", minimum: 0, maximum: 1 },
      },
      required: ["primary", "secondary", "intensity", "confidence"],
      additionalProperties: false,
    },
    user_need: { type: "string" },
    strategy: enumOf(STRATEGIES),
    stance: enumOf(STANCES),
    reply: { type: "string" },
    offer: { type: ["string", "null"], enum: [...OFFERS, null] },
    memory_candidates: {
      type: "array",
      maxItems: 3,
      items: {
        type: "object",
        properties: {
          category: enumOf(CATEGORIES),
          content: { type: "string" },
          expires_in_days: { type: ["integer", "null"] },
          updates: { type: ["integer", "null"] },
        },
        required: ["category", "content", "expires_in_days", "updates"],
        additionalProperties: false,
      },
    },
    talk_recap: { type: ["string", "null"] },
  },
  required: [
    "risk_level", "user_emotion", "user_need", "strategy", "stance", "reply", "offer", "memory_candidates",
    "talk_recap",
  ],
  additionalProperties: false,
};

/** The same, with the list a recap is made of at the end. Only a recap is asked for it. */
export const RECAP_TURN_SCHEMA = {
  ...TURN_SCHEMA,
  properties: {
    ...TURN_SCHEMA.properties,
    recap_items: {
      type: "array",
      maxItems: LIMITS.recapItems,
      items: {
        type: "object",
        properties: { entry: { type: "integer" }, title: { type: "string" }, body: { type: "string" } },
        required: ["entry", "title", "body"],
        additionalProperties: false,
      },
    },
  },
  required: [...TURN_SCHEMA.required, "recap_items"],
};

export const readRisk = (v: unknown): Risk | null =>
  v === 0 || v === 1 || v === 2 || v === 3 ? v : null;
export const readUnit = (v: unknown): number | null =>
  typeof v === "number" && Number.isFinite(v) ? Math.min(1, Math.max(0, v)) : null;

/**
 * Checks the model's finished output. Returns null when any field is missing or wrong, except `updates` and
 * `talk_recap`: a bad one only loses itself, not the whole turn.
 */
export function parseTurnResult(v: Obj): TurnResult | null {
  const risk = readRisk(v.risk_level);
  const e = v.user_emotion;
  if (risk === null || !isObject(e) || !isIn(EMOTIONS, e.primary) || !Array.isArray(e.secondary)) return null;
  const intensity = readUnit(e.intensity);
  const confidence = readUnit(e.confidence);
  if (intensity === null || confidence === null || !e.secondary.every((s) => typeof s === "string")) return null;
  if (typeof v.user_need !== "string" || !isIn(STRATEGIES, v.strategy) || !isIn(STANCES, v.stance)) return null;
  if (typeof v.reply !== "string" || (v.offer !== null && !isIn(OFFERS, v.offer))) return null;
  if (!Array.isArray(v.memory_candidates)) return null;

  const candidates: MemoryCandidate[] = [];
  for (const m of v.memory_candidates.slice(0, 3)) {
    if (!isObject(m) || !isIn(CATEGORIES, m.category)) continue;
    // A longer one could not be sent back in a later request, so it is not offered.
    if (!isText(m.content, LIMITS.memoryChars)) continue;
    const days = m.expires_in_days;
    const valid = typeof days === "number" && Number.isInteger(days) && days >= 1 && days <= 365;
    candidates.push({
      category: m.category,
      content: m.content,
      expires_in_days: valid ? days : m.category === "ongoing_events" ? 14 : null,
      updates: typeof m.updates === "number" && Number.isInteger(m.updates) && m.updates >= 1 ? m.updates : null,
    });
  }
  return {
    risk_level: risk,
    user_emotion: { primary: e.primary, secondary: e.secondary.slice(0, 3) as string[], intensity, confidence },
    user_need: v.user_need,
    strategy: v.strategy,
    stance: v.stance,
    reply: v.reply,
    offer: v.offer,
    memory_candidates: candidates,
    talk_recap: isText(v.talk_recap, LIMITS.memoryChars) ? v.talk_recap.trim() : null,
  };
}

/**
 * Checks the list of a recap. `entries` is how many messages the request held. Returns null when there is no
 * list at all. A bad item only loses itself.
 */
export function parseRecapItems(v: unknown, entries: number): RecapItem[] | null {
  if (!Array.isArray(v)) return null;
  const items: RecapItem[] = [];
  for (const item of v) {
    if (!isObject(item)) continue;
    const { entry } = item;
    if (typeof entry !== "number" || !Number.isInteger(entry) || entry < 1 || entry > entries) continue;
    if (!isText(item.title, LIMITS.recapTitleChars) || !isText(item.body, LIMITS.recapBodyChars)) continue;
    items.push({ entry, title: item.title.trim(), body: item.body.trim() });
  }
  return items.slice(0, LIMITS.recapItems);
}
