import type { ClaimResult, Store } from "./store.ts";

/** For tests and the local server. Each method runs without a pause, so it is atomic. */
export class MemoryStore implements Store {
  private readonly now: () => number;
  private readonly challenges = new Map<string, number>();
  private readonly keys = new Map<string, { device: string; publicKey: string; counter: number }>();
  private readonly usage = new Map<string, number>();
  private readonly requests = new Set<string>();

  constructor(now: () => number = Date.now) {
    this.now = now;
  }

  async addChallenge(device: string, challengeHash: string, expiresAt: number): Promise<void> {
    for (const [key, expires] of this.challenges) if (expires <= this.now()) this.challenges.delete(key);
    this.challenges.set(`${device} ${challengeHash}`, expiresAt);
  }

  async takeChallenge(device: string, challengeHash: string): Promise<boolean> {
    const key = `${device} ${challengeHash}`;
    const expires = this.challenges.get(key);
    this.challenges.delete(key);
    return expires !== undefined && expires > this.now();
  }

  async addKey(device: string, keyId: string, publicKey: string): Promise<boolean> {
    const existing = this.keys.get(keyId);
    if (existing) return existing.device === device;
    this.keys.set(keyId, { device, publicKey, counter: 0 });
    return true;
  }

  async getKey(device: string, keyId: string): Promise<string | null> {
    const key = this.keys.get(keyId);
    return key?.device === device ? key.publicKey : null;
  }

  async advanceCounter(device: string, keyId: string, counter: number): Promise<boolean> {
    const key = this.keys.get(keyId);
    if (key?.device !== device || counter <= key.counter) return false;
    key.counter = counter;
    return true;
  }

  async claim(device: string, requestId: string, day: string, limit: number): Promise<ClaimResult> {
    const request = `${device} ${requestId}`;
    if (this.requests.has(request)) return "replay";
    const used = this.usage.get(`${device} ${day}`) ?? 0;
    if (used >= limit) return "limit";
    this.requests.add(request);
    this.usage.set(`${device} ${day}`, used + 1);
    return "ok";
  }

  async refund(device: string, requestId: string, day: string): Promise<void> {
    if (!this.requests.delete(`${device} ${requestId}`)) return;
    const key = `${device} ${day}`;
    this.usage.set(key, Math.max(0, (this.usage.get(key) ?? 0) - 1));
  }
}
