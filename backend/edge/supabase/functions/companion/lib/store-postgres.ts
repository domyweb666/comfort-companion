import type { ClaimResult, Store } from "./store.ts";

/** Calls the functions in supabase/migrations through Supabase's REST API. */
export class PostgresStore implements Store {
  private readonly base: string;
  private readonly key: string;
  private readonly fetcher: typeof fetch;

  constructor(url: string, key: string, fetcher: typeof fetch = fetch) {
    this.base = `${url.replace(/\/+$/, "")}/rest/v1/rpc/`;
    this.key = key;
    this.fetcher = fetcher;
  }

  private async call(name: string, args: Record<string, unknown>): Promise<unknown> {
    const headers: Record<string, string> = { "Content-Type": "application/json", apikey: this.key };
    // Only the older service role key is a JWT. Newer secret keys go in the apikey header alone.
    if (this.key.startsWith("eyJ")) headers.Authorization = `Bearer ${this.key}`;
    const call = this.fetcher;
    const res = await call(this.base + name, {
      method: "POST",
      headers,
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(5000),
    });
    if (!res.ok) {
      await res.body?.cancel().catch(() => {});
      throw new Error("store");
    }
    const text = await res.text();
    return text ? JSON.parse(text) : null;
  }

  async addChallenge(device: string, challengeHash: string, expiresAt: number): Promise<void> {
    await this.call("companion_add_challenge", {
      p_device: device, p_challenge: challengeHash, p_expires: new Date(expiresAt).toISOString(),
    });
  }

  async takeChallenge(device: string, challengeHash: string): Promise<boolean> {
    return await this.call("companion_take_challenge", { p_device: device, p_challenge: challengeHash }) === true;
  }

  async addKey(device: string, keyId: string, publicKey: string): Promise<boolean> {
    return await this.call("companion_add_key", { p_device: device, p_key: keyId, p_public_key: publicKey }) === true;
  }

  async getKey(device: string, keyId: string): Promise<string | null> {
    const key = await this.call("companion_get_key", { p_device: device, p_key: keyId });
    return typeof key === "string" ? key : null;
  }

  async advanceCounter(device: string, keyId: string, counter: number): Promise<boolean> {
    return await this.call("companion_advance_counter", {
      p_device: device, p_key: keyId, p_counter: counter,
    }) === true;
  }

  async claim(device: string, requestId: string, day: string, limit: number): Promise<ClaimResult> {
    const result = await this.call("companion_claim", {
      p_device: device, p_request: requestId, p_day: day, p_limit: limit,
    });
    if (result === "ok" || result === "replay" || result === "limit") return result;
    throw new Error("store");
  }

  async refund(device: string, requestId: string, day: string): Promise<void> {
    await this.call("companion_refund", { p_device: device, p_request: requestId, p_day: day });
  }
}
