import assert from "node:assert/strict";
import { createHash, generateKeyPairSync, type KeyObject, sign } from "node:crypto";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { verifyAttestation } from "../supabase/functions/companion/lib/attest.ts";
import { verifyEcdsa } from "../supabase/functions/companion/lib/ecdsa.ts";
import { MemoryStore } from "../supabase/functions/companion/lib/store-memory.ts";
import { app, body, config, DEVICE, post } from "./helpers.ts";

const sha = (data: Uint8Array | string) => createHash("sha256").update(data).digest();
const APP_ID = config().appId;

// ---- A small certificate authority and a pretend phone.
const der = (tag: number, ...parts: Uint8Array[]): Buffer => {
  const content = Buffer.concat(parts);
  const n = content.length;
  const length = n < 128 ? [n] : n < 256 ? [0x81, n] : [0x82, n >> 8, n & 255];
  return Buffer.concat([Buffer.from([tag, ...length]), content]);
};
const hex = (s: string) => Buffer.from(s, "hex");
const oid = (s: string) => der(6, hex(s));
const ECDSA_256 = der(0x30, oid("2a8648ce3d040302"));
const name = (s: string) => der(0x30, der(0x31, der(0x30, oid("550403"), der(12, Buffer.from(s)))));
const spkiOf = (key: KeyObject) => key.export({ type: "spki", format: "der" });
const pair = (namedCurve: string) => generateKeyPairSync("ec", { namedCurve });

function certificate(o: { subject: string; issuer: string; key: KeyObject; signer: KeyObject; ca: boolean; nonce?: Buffer; until?: string }) {
  const extensions = [
    der(0x30, oid("551d13"), der(1, Buffer.from([255])), der(4, der(0x30, ...(o.ca ? [der(1, Buffer.from([255]))] : [])))),
  ];
  if (o.nonce) extensions.push(der(0x30, oid("2a864886f763640802"), der(4, der(0x30, der(0xa1, der(4, o.nonce))))));
  const tbs = der(
    0x30, der(0xa0, der(2, Buffer.from([2]))), der(2, Buffer.from([1])), ECDSA_256, name(o.issuer),
    der(0x30, der(0x17, Buffer.from("200101000000Z")), der(0x17, Buffer.from(o.until ?? "450101000000Z"))),
    name(o.subject), spkiOf(o.key), der(0xa3, der(0x30, ...extensions)),
  );
  return der(0x30, tbs, ECDSA_256, der(3, Buffer.from([0]), sign("sha256", tbs, o.signer)));
}

const cborHead = (major: number, n: number) =>
  Buffer.from(n < 24 ? [(major << 5) | n] : n < 256 ? [(major << 5) | 24, n] : [(major << 5) | 25, n >> 8, n & 255]);
const cbor = (v: any): Buffer => {
  if (typeof v === "number") return cborHead(v < 0 ? 1 : 0, v < 0 ? -1 - v : v);
  if (typeof v === "string") return Buffer.concat([cborHead(3, Buffer.byteLength(v)), Buffer.from(v)]);
  if (v instanceof Uint8Array) return Buffer.concat([cborHead(2, v.length), v]);
  if (Array.isArray(v)) return Buffer.concat([cborHead(4, v.length), ...v.map(cbor)]);
  const entries = v instanceof Map ? [...v] : Object.entries(v);
  return Buffer.concat([cborHead(5, entries.length), ...entries.flatMap(([k, x]) => [cbor(k), cbor(x)])]);
};

const rootKeys = pair("P-384");
const middleKeys = pair("P-384");
const ROOT = certificate({ subject: "root", issuer: "root", key: rootKeys.publicKey, signer: rootKeys.privateKey, ca: true });
const MIDDLE = certificate({ subject: "middle", issuer: "root", key: middleKeys.publicKey, signer: rootKeys.privateKey, ca: true });

class Phone {
  keys = pair("P-256");
  point = spkiOf(this.keys.publicKey).subarray(-65);
  keyId = sha(this.point);
  counter = 0;

  attest(challenge: Buffer, o: { appId?: string; aaguid?: string; counter?: number; category?: number; middle?: Buffer; until?: string } = {}) {
    const counter = Buffer.alloc(4);
    counter.writeUInt32BE(o.counter ?? 0);
    const cose = new Map<number, unknown>([[1, 2], [3, -7], [-1, 1], [-2, this.point.subarray(1, 33)], [-3, this.point.subarray(33)]]);
    const authData = Buffer.concat([
      sha(o.appId ?? APP_ID), Buffer.from([0x40]), counter, Buffer.from((o.aaguid ?? "appattest").padEnd(16, "\0")),
      Buffer.from([0, 32]), this.keyId, cbor(cose),
      o.category === undefined ? Buffer.alloc(0)
        : cbor({ apple_bundle_version_01: "1", apple_validation_category_01: Buffer.from([o.category, 0, 0, 0]) }),
    ]);
    const leaf = certificate({
      subject: "leaf", issuer: "middle", key: this.keys.publicKey, signer: middleKeys.privateKey, ca: false,
      nonce: sha(Buffer.concat([authData, sha(challenge)])), until: o.until,
    });
    return cbor({ fmt: "apple-appattest", attStmt: { x5c: [leaf, o.middle ?? MIDDLE], receipt: Buffer.from("r") }, authData });
  }

  headers(text: string, o: { appId?: string; counter?: number; device?: string } = {}): Record<string, string> {
    const counter = Buffer.alloc(4);
    counter.writeUInt32BE(o.counter ?? ++this.counter);
    const authenticatorData = Buffer.concat([sha(o.appId ?? APP_ID), Buffer.from([0]), counter]);
    const signature = sign("sha256", sha(Buffer.concat([authenticatorData, sha(text)])), this.keys.privateKey);
    return {
      "X-Device-Id": o.device ?? DEVICE,
      "X-Key-Id": this.keyId.toString("base64"),
      "X-Assertion": cbor({ signature, authenticatorData }).toString("base64"),
    };
  }
}

const strict = (over = {}) => app({ config: config({ attestMode: "required" }), attestRoot: ROOT, ...over });
type Handler = ReturnType<typeof strict>;

async function challengeFor(handler: Handler, device = DEVICE): Promise<string> {
  const res = await handler(post("/attest/challenge", { device_id: device }));
  assert.equal(res.status, 200);
  return (await res.json()).challenge;
}
const register = (handler: Handler, phone: Phone, challenge: string, attestation: Buffer, device = DEVICE) =>
  handler(post("/attest/register", {
    device_id: device, key_id: phone.keyId.toString("base64"), attestation: attestation.toString("base64"), challenge,
  }));
async function enroll(handler: Handler, phone = new Phone(), device = DEVICE) {
  const challenge = await challengeFor(handler, device);
  const res = await register(handler, phone, challenge, phone.attest(Buffer.from(challenge, "base64")), device);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true });
  return phone;
}

test("Apple's published sample attestation passes against the real root", async () => {
  const sample = JSON.parse(readFileSync(new URL("./apple-sample.json", import.meta.url), "utf8"));
  const options = { appId: sample.app_id, env: "production" as const, now: Date.parse("2026-04-21T12:00:00Z"), allowedCategories: [1] };
  const attestation = Buffer.from(sample.attestation, "base64");
  // The sample signed the challenge text itself, not its hash.
  const run = (over = {}) => verifyAttestation(attestation, Buffer.from(sample.key_id, "base64"), Buffer.from(sample.challenge), { ...options, ...over });
  assert.equal((await run()).length, 65);
  await assert.rejects(run({ now: Date.parse("2026-12-23T00:00:00Z") }), /dates/);
  await assert.rejects(run({ env: "development" }), /environment/);
  await assert.rejects(run({ appId: "1234567890.com.example.other" }), /app id/);
  await assert.rejects(run({ allowedCategories: undefined }), /category/);
  await assert.rejects(run({ root: ROOT }), /issuer/);
});

test("P-384 with SHA-256 agrees with Node's own crypto", async () => {
  for (let i = 0; i < 20; i++) {
    const keys = pair("P-384");
    const point = spkiOf(keys.publicKey).subarray(-97);
    const message = Buffer.from(`message ${i}`);
    const signature = sign("sha256", message, keys.privateKey);
    const bent = Buffer.from(signature);
    bent[bent.length - 1] ^= 1;
    // true: our own arithmetic, for runtimes whose WebCrypto refuses this pair. false: WebCrypto first.
    for (const ownMath of [true, false]) {
      assert.ok(await verifyEcdsa("P-384", "SHA-256", point, signature, message, ownMath));
      assert.ok(!await verifyEcdsa("P-384", "SHA-256", point, signature, Buffer.from("other"), ownMath));
      assert.ok(!await verifyEcdsa("P-384", "SHA-256", point, bent, message, ownMath));
    }
  }
});

test("register, then chat", async () => {
  const handler = strict();
  const phone = await enroll(handler);
  for (let i = 0; i < 2; i++) {
    const text = JSON.stringify(body());
    assert.equal((await handler(post("/chat", text, phone.headers(text)))).status, 200);
  }
});

test("a bad attestation is 401", async () => {
  const fake = pair("P-384");
  const cases = {
    "wrong app": { appId: "ABCDE12345.org.example.other" },
    "development key": { aaguid: "appattestdevelop" },
    "used key": { counter: 1 },
    "launch category": { category: 3 },
    "expired leaf": { until: "210101000000Z" },
    "self-made intermediate": {
      middle: certificate({ subject: "middle", issuer: "root", key: middleKeys.publicKey, signer: fake.privateKey, ca: true }),
    },
    "intermediate that is no authority": {
      middle: certificate({ subject: "middle", issuer: "root", key: middleKeys.publicKey, signer: rootKeys.privateKey, ca: false }),
    },
  };
  for (const [what, change] of Object.entries(cases)) {
    const handler = strict();
    const phone = new Phone();
    const challenge = await challengeFor(handler);
    const res = await register(handler, phone, challenge, phone.attest(Buffer.from(challenge, "base64"), change));
    assert.equal(res.status, 401, what);
  }
  // Signed for another challenge, and signed for the base64 text in place of the bytes.
  for (const signed of [Buffer.alloc(32), null]) {
    const handler = strict();
    const phone = new Phone();
    const challenge = await challengeFor(handler);
    assert.equal((await register(handler, phone, challenge, phone.attest(signed ?? Buffer.from(challenge)))).status, 401);
  }
});

test("a challenge works once, for one device, for five minutes", async () => {
  let time = Date.now();
  const handler = strict({ store: new MemoryStore(() => time), now: () => time });
  const phone = new Phone();
  const other = "99999999-2222-4333-8444-555555555555";
  const first = await challengeFor(handler);
  const attestation = phone.attest(Buffer.from(first, "base64"));
  assert.equal((await register(handler, phone, first, attestation, other)).status, 401);
  assert.equal((await register(handler, phone, first, attestation)).status, 200);
  assert.equal((await register(handler, phone, first, attestation)).status, 401);

  const late = await challengeFor(handler);
  time += 5 * 60_000 + 1;
  assert.equal((await register(handler, new Phone(), late, phone.attest(Buffer.from(late, "base64")))).status, 401);

  const stolen = await challengeFor(handler, other);
  assert.equal((await register(handler, phone, stolen, phone.attest(Buffer.from(stolen, "base64")), other)).status, 401);
});

test("a bad assertion is 401", async () => {
  const handler = strict();
  const phone = await enroll(handler);
  const text = JSON.stringify(body());
  const send = async (headers: Record<string, string>, data = text) => (await handler(post("/chat", data, headers))).status;
  assert.equal(await send({}), 401);
  assert.equal(await send(new Phone().headers(text)), 401);
  assert.equal(await send(phone.headers(text), text + " "), 401);
  assert.equal(await send(phone.headers(text, { appId: "ABCDE12345.org.example.other" })), 401);
  assert.equal(await send(phone.headers(text, { counter: 0 })), 401);
  assert.equal(await send(phone.headers(text, { device: "99999999-2222-4333-8444-555555555555" })), 401);
  const good = phone.headers(text, { counter: 9 });
  assert.equal(await send(good), 200);
  assert.equal(await send(good), 401, "a copied request");
  const older = JSON.stringify(body());
  assert.equal(await send(phone.headers(older, { counter: 8 }), older), 401, "an older counter");
});

test("after a 401 the app registers again and the same body goes through", async () => {
  const handler = strict({ config: config({ attestMode: "required", dailyLimit: 1 }) });
  const text = JSON.stringify(body());
  const phone = new Phone();
  assert.equal((await handler(post("/chat", text, phone.headers(text)))).status, 401);
  await enroll(handler, phone);
  assert.equal((await handler(post("/chat", text, phone.headers(text)))).status, 200, "not recorded, not counted");
  assert.equal((await handler(post("/chat", text, phone.headers(text)))).status, 400, "a signed repeat of the same id");
});

test("one copied request wins at most once in a race", async () => {
  const handler = strict();
  const phone = await enroll(handler);
  const text = JSON.stringify(body());
  const headers = phone.headers(text);
  const codes = await Promise.all(Array.from({ length: 5 }, async () => (await handler(post("/chat", text, headers))).status));
  assert.equal(codes.filter((c) => c === 200).length, 1);
});
