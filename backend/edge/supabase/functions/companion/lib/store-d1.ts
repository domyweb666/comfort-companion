import type { ClaimResult, Store } from "./store.ts";

/** The part of Cloudflare D1 used here. Tests stand in for it with node:sqlite. */
export interface D1Statement {
  bind(...values: unknown[]): D1Statement;
  run(): Promise<{ meta: { changes: number } }>;
  first<T = Record<string, unknown>>(): Promise<T | null>;
}
export interface D1 {
  prepare(sql: string): D1Statement;
  /** All statements or none. */
  batch(statements: D1Statement[]): Promise<unknown[]>;
}

const DAY_MS = 86_400_000;

/**
 * Tables are in cloudflare/migrations. Every decision is a single statement that compares
 * and writes at once, so two copies of a request cannot both pass.
 */
export class D1Store implements Store {
  private readonly db: D1;
  private readonly now: () => number;

  constructor(db: D1, now: () => number = Date.now) {
    this.db = db;
    this.now = now;
  }

  private async changed(sql: string, ...values: unknown[]): Promise<boolean> {
    return (await this.db.prepare(sql).bind(...values).run()).meta.changes > 0;
  }

  async addChallenge(device: string, challengeHash: string, expiresAt: number): Promise<void> {
    await this.db.batch([
      this.db.prepare("delete from companion_challenges where expires_at <= ?").bind(this.now()),
      this.db.prepare("insert or replace into companion_challenges (device, challenge, expires_at) values (?, ?, ?)")
        .bind(device, challengeHash, expiresAt),
    ]);
  }

  async takeChallenge(device: string, challengeHash: string): Promise<boolean> {
    const taken = await this.db
      .prepare("delete from companion_challenges where device = ? and challenge = ? returning expires_at")
      .bind(device, challengeHash).first<{ expires_at: number }>();
    return taken !== null && taken.expires_at > this.now();
  }

  async addKey(device: string, keyId: string, publicKey: string): Promise<boolean> {
    await this.db.prepare("insert or ignore into companion_keys (key_id, device, public_key) values (?, ?, ?)")
      .bind(keyId, device, publicKey).run();
    const owner = await this.db.prepare("select 1 as mine from companion_keys where key_id = ? and device = ?")
      .bind(keyId, device).first();
    return owner !== null;
  }

  async getKey(device: string, keyId: string): Promise<string | null> {
    const row = await this.db.prepare("select public_key from companion_keys where key_id = ? and device = ?")
      .bind(keyId, device).first<{ public_key: string }>();
    return row?.public_key ?? null;
  }

  async advanceCounter(device: string, keyId: string, counter: number): Promise<boolean> {
    return await this.changed(
      "update companion_keys set counter = ? where key_id = ? and device = ? and counter < ?",
      counter, keyId, device, counter,
    );
  }

  async claim(device: string, requestId: string, day: string, limit: number): Promise<ClaimResult> {
    const now = this.now();
    const weekAgo = new Date(Date.parse(`${day}T00:00:00Z`) - 7 * DAY_MS).toISOString().slice(0, 10);
    await this.db.batch([
      this.db.prepare("delete from companion_requests where created_at < ?").bind(now - 2 * DAY_MS),
      this.db.prepare("delete from companion_usage where day < ?").bind(weekAgo),
    ]);

    const fresh = await this.changed(
      "insert or ignore into companion_requests (device, request_id, created_at) values (?, ?, ?)",
      device, requestId, now,
    );
    if (!fresh) return "replay";

    const release = () =>
      this.db.prepare("delete from companion_requests where device = ? and request_id = ?")
        .bind(device, requestId).run();
    let counted: boolean;
    try {
      counted = limit > 0 && await this.changed(
        `insert into companion_usage (device, day, count) values (?, ?, 1)
         on conflict (device, day) do update set count = count + 1 where count < ?`,
        device, day, limit,
      );
    } catch (err) {
      await release().catch(() => {}); // Otherwise the app's retry would look like a replay.
      throw err;
    }
    if (!counted) {
      await release();
      return "limit";
    }
    return "ok";
  }

  async refund(device: string, requestId: string, day: string): Promise<void> {
    const held = await this.changed(
      "delete from companion_requests where device = ? and request_id = ?", device, requestId,
    );
    if (!held) return;
    await this.db.prepare("update companion_usage set count = count - 1 where device = ? and day = ? and count > 0")
      .bind(device, day).run();
  }
}
