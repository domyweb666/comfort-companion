// The Cloudflare store, run against real SQLite (node:sqlite) with the migration file itself.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { build } from "../cloudflare/worker.ts";
import { type D1, type D1Statement, D1Store } from "../supabase/functions/companion/lib/store-d1.ts";

const SCHEMA = readFileSync(new URL("../cloudflare/migrations/0001_companion.sql", import.meta.url), "utf8");

class FakeD1 implements D1 {
  readonly db = new DatabaseSync(":memory:");
  failOn: string | null = null;
  constructor() {
    this.db.exec(SCHEMA);
  }
  prepare(sql: string): D1Statement {
    const self = this;
    let values: unknown[] = [];
    const check = () => {
      if (self.failOn && sql.includes(self.failOn)) throw new Error("d1");
    };
    const statement: D1Statement = {
      bind(...v: unknown[]) {
        values = v;
        return statement;
      },
      async run() {
        check();
        const r = self.db.prepare(sql).run(...(values as never[]));
        return { meta: { changes: Number(r.changes) } };
      },
      async first<T>() {
        check();
        return (self.db.prepare(sql).get(...(values as never[])) as T | undefined) ?? null;
      },
    };
    return statement;
  }
  async batch(statements: D1Statement[]): Promise<unknown[]> {
    this.db.exec("begin");
    try {
      const out = [];
      for (const s of statements) out.push(await s.run());
      this.db.exec("commit");
      return out;
    } catch (err) {
      this.db.exec("rollback");
      throw err;
    }
  }
  count(table: string): number {
    return Number((this.db.prepare(`select count(*) as n from ${table}`).get() as { n: number }).n);
  }
}

const A = "a".repeat(64);
const B = "b".repeat(64);
const C1 = "1".repeat(64);
const KEY = "k".repeat(44);
const PUB = "p".repeat(88);
const DAY = "2026-12-25";

function setup(start = Date.parse("2026-12-25T04:00:00Z")) {
  const clock = { now: start };
  const db = new FakeD1();
  return { clock, db, store: new D1Store(db, () => clock.now) };
}

test("d1: a challenge works once, and only before it expires", async () => {
  const { clock, db, store } = setup();
  await store.addChallenge(A, C1, clock.now + 1000);
  assert.equal(await store.takeChallenge(B, C1), false, "another device cannot take it");
  assert.equal(await store.takeChallenge(A, C1), true);
  assert.equal(await store.takeChallenge(A, C1), false, "second use");

  await store.addChallenge(A, C1, clock.now + 1000);
  clock.now += 1000;
  assert.equal(await store.takeChallenge(A, C1), false, "expired");

  await store.addChallenge(A, C1, clock.now + 1000);
  clock.now += 5000;
  await store.addChallenge(B, C1, clock.now + 1000);
  assert.equal(db.count("companion_challenges"), 1, "adding one drops the expired ones");
});

test("d1: a key belongs to the first device, and its counter only goes up", async () => {
  const { store } = setup();
  assert.equal(await store.getKey(A, KEY), null);
  assert.equal(await store.addKey(A, KEY, PUB), true);
  assert.equal(await store.addKey(A, KEY, PUB), true, "same device again is fine");
  assert.equal(await store.addKey(B, KEY, PUB), false, "taken by another device");
  assert.equal(await store.getKey(A, KEY), PUB);
  assert.equal(await store.getKey(B, KEY), null);

  assert.equal(await store.advanceCounter(A, KEY, 1), true);
  assert.equal(await store.advanceCounter(A, KEY, 1), false, "a copied request");
  assert.equal(await store.advanceCounter(A, KEY, 0), false);
  assert.equal(await store.advanceCounter(B, KEY, 9), false, "wrong device");
  assert.equal(await store.advanceCounter(A, KEY, 5), true);
  assert.equal(await store.addKey(A, KEY, PUB), true);
  assert.equal(await store.advanceCounter(A, KEY, 5), false, "registering again did not reset the counter");
});

test("d1: claim counts to the limit, rejects a repeat, and refund gives one back", async () => {
  const { db, store } = setup();
  assert.equal(await store.claim(A, "r1", DAY, 2), "ok");
  assert.equal(await store.claim(A, "r1", DAY, 2), "replay");
  assert.equal(await store.claim(A, "r2", DAY, 2), "ok");
  assert.equal(await store.claim(A, "r3", DAY, 2), "limit");
  assert.equal(await store.claim(A, "r3", DAY, 2), "limit", "a refused id is not held as a replay");
  assert.equal(await store.claim(B, "r1", DAY, 2), "ok", "another device has its own count and ids");

  await store.refund(A, "r2", DAY);
  await store.refund(A, "r2", DAY); // Twice gives back once.
  await store.refund(A, "never-sent", DAY);
  assert.equal(await store.claim(A, "r2", DAY, 2), "ok", "the id is free again");
  assert.equal(await store.claim(A, "r4", DAY, 2), "limit");
  assert.equal(await store.claim(A, "r5", "2026-12-26", 2), "ok", "a new day starts at zero");
  assert.equal(await store.claim(A, "r6", DAY, 0), "limit");
  assert.equal(db.count("companion_requests"), 4);
});

test("d1: old rows are cleared, and a failed count does not leave the id held", async () => {
  const { clock, db, store } = setup();
  assert.equal(await store.claim(A, "old", DAY, 5), "ok");
  clock.now += 9 * 86_400_000;
  assert.equal(await store.claim(A, "new", "2027-01-03", 5), "ok");
  assert.equal(db.count("companion_requests"), 1);
  assert.equal(db.count("companion_usage"), 1);

  db.failOn = "insert into companion_usage";
  await assert.rejects(store.claim(A, "broken", "2027-01-03", 5));
  db.failOn = null;
  assert.equal(await store.claim(A, "broken", "2027-01-03", 5), "ok", "the retry is not a replay");
});

test("worker: a missing setting answers 502 and ATTEST_MODE=off never starts", async () => {
  const db = new FakeD1();
  const post = (bindings: Record<string, unknown>) =>
    build(bindings as never)(new Request("https://x.workers.dev/companion/attest/challenge", {
      method: "POST", body: JSON.stringify({ device_id: "11111111-2222-4333-8444-555555555555" }),
    }));
  const full = { DB: db, OPENAI_API_KEY: "k", OPENAI_MODEL: "m", APP_ID: "ABCDE12345.org.example.app" };
  assert.equal((await post({ ...full, OPENAI_API_KEY: undefined })).status, 502);
  assert.equal((await post({ ...full, DB: undefined })).status, 502);
  assert.equal((await post({ ...full, ATTEST_MODE: "off" })).status, 502);
  const ok = await post(full);
  assert.equal(ok.status, 200);
  assert.equal(typeof (await ok.json()).challenge, "string");
  assert.equal(db.count("companion_challenges"), 1);
});
