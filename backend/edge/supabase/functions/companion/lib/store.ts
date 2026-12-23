/** Everything the backend remembers. There is no place for message content here on purpose. */
export type ClaimResult = "ok" | "replay" | "limit";

export interface Store {
  /** Remembers a one-time challenge. Drops expired ones. */
  addChallenge(device: string, challengeHash: string, expiresAt: number): Promise<void>;
  /** True once per challenge, and only before it expires. */
  takeChallenge(device: string, challengeHash: string): Promise<boolean>;
  /** False when the key already belongs to another device. An existing counter is never reset. */
  addKey(device: string, keyId: string, publicKey: string): Promise<boolean>;
  getKey(device: string, keyId: string): Promise<string | null>;
  /** Stores the counter only if it is higher than the stored one. */
  advanceCounter(device: string, keyId: string, counter: number): Promise<boolean>;
  /** In one step: rejects a repeated request id, then counts one message against the day's limit. */
  claim(device: string, requestId: string, day: string, limit: number): Promise<ClaimResult>;
  /** Gives one message back and frees its request id, so the app may send it again. */
  refund(device: string, requestId: string, day: string): Promise<void>;
}

/** The calendar date in Taipei, which has no daylight saving. */
export function taipeiDay(now: number): string {
  return new Date(now + 8 * 3600_000).toISOString().slice(0, 10);
}
