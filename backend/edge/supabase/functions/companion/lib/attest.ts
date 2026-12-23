// Steps from Apple's "Validating apps that connect to your server", read on 2026-12-23:
// https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server
import { type Bytes, concat, equal, fromBase64, sha256, utf8 } from "./bytes.ts";
import { type CborValue, decodeCbor, decodeCborPrefix } from "./cbor.ts";
import { verifyEcdsa } from "./ecdsa.ts";
import { children, readDer, verifyChain } from "./x509.ts";

/** Apple App Attestation Root CA, valid to 2045-03-15. https://www.apple.com/certificateauthority/ */
const APPLE_ROOT = fromBase64(
  "MIICITCCAaegAwIBAgIQC/O+DvHN0uD7jG5yH2IXmDAKBggqhkjOPQQDAzBSMSYwJAYDVQQDDB1BcHBsZSBBcHAgQXR0ZXN0YXRp" +
    "b24gUm9vdCBDQTETMBEGA1UECgwKQXBwbGUgSW5jLjETMBEGA1UECAwKQ2FsaWZvcm5pYTAeFw0yMDAzMTgxODMyNTNaFw00NTAz" +
    "MTUwMDAwMDBaMFIxJjAkBgNVBAMMHUFwcGxlIEFwcCBBdHRlc3RhdGlvbiBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJbmMuMRMw" +
    "EQYDVQQIDApDYWxpZm9ybmlhMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAERTHhmLW07ATaFQIEVwTtT4dyctdhNbJhFs/Ii2FdCgAH" +
    "GbpphY3+d8qjuDngIN3WVhQUBHAoMeQ/cLiP1sOUtgjqK9auYen1mMEvRq9Sk3Jm5X8U62H+xTD3FE9TgS41o0IwQDAPBgNVHRMB" +
    "Af8EBTADAQH/MB0GA1UdDgQWBBSskRBTM72+aEH/pwyp5frq5eWKoTAOBgNVHQ8BAf8EBAMCAQYwCgYIKoZIzj0EAwMDaAAwZQIw" +
    "QgFGnByvsiVbpTKwSga0kP0e8EeDS4+sQmTvb7vn53O5+FRXgeLhpJ06ysC5PrOyAjEAp5U4xDgEgllF7En3VcE3iexZZtKeYnpq" +
    "tijVoyFraWVIyd/dganmrduC1bmTBGwD",
)!;

const NONCE_EXTENSION = "2a864886f763640802"; // 1.2.840.113635.100.8.2

export type AttestEnv = "production" | "development";

const AAGUID: Record<AttestEnv, Uint8Array> = {
  production: concat(utf8("appattest"), new Uint8Array(7)),
  development: utf8("appattestdevelop"),
};

/**
 * Launch categories Apple reports on newer systems: 2 TestFlight, 3 development signing,
 * 4 App Store, 5 enterprise or ad hoc.
 */
const CATEGORIES: Record<AttestEnv, number[]> = { production: [2, 4], development: [2, 3, 4, 5] };

type Options = {
  appId: string;
  env: AttestEnv;
  now?: number;
  /** Tests only. */
  root?: Uint8Array;
  allowedCategories?: number[];
};

function check(ok: boolean, what: string): asserts ok {
  if (!ok) throw new Error(`attest: ${what}`);
}

function field(value: CborValue, key: string): CborValue | undefined {
  check(value instanceof Map, "not a map");
  return value.get(key);
}

function bytesField(value: CborValue, key: string): Uint8Array {
  const v = field(value, key);
  check(v instanceof Uint8Array, `no ${key}`);
  return v;
}

/**
 * Older systems send no extensions. When they are there, they are checked.
 * Apple's own sample leaves the "extensions present" flag off, so the bytes decide.
 */
function checkExtensions(rest: Uint8Array, options: Options): void {
  if (rest.length === 0) return;
  const extensions = decodeCbor(rest);
  const category = field(extensions, "apple_validation_category_01");
  if (category !== undefined) {
    // A little-endian UInt32 in a byte string.
    const n = category instanceof Uint8Array
      ? category.reduce((sum, b, i) => sum + b * 256 ** i, 0)
      : category;
    check((options.allowedCategories ?? CATEGORIES[options.env]).includes(n as number), "launch category");
  }
  const version = field(extensions, "apple_bundle_version_01");
  check(version === undefined || (typeof version === "string" && version !== ""), "bundle version");
}

/** Verifies an attestation and returns the public key to store (0x04-prefixed point). */
export async function verifyAttestation(
  attestation: Uint8Array, keyId: Uint8Array, clientDataHash: Uint8Array, options: Options,
): Promise<Bytes> {
  const object = decodeCbor(attestation);
  check(field(object, "fmt") === "apple-appattest", "format");
  const statement = field(object, "attStmt");
  check(statement instanceof Map, "statement");
  const x5c = statement.get("x5c");
  check(Array.isArray(x5c) && x5c.every((c) => c instanceof Uint8Array), "certificates");
  const authData = bytesField(object, "authData");
  check(authData.length > 87, "authenticator data length");

  const leaf = await verifyChain(x5c as Uint8Array[], options.root ?? APPLE_ROOT, options.now ?? Date.now());

  const nonce = await sha256(concat(authData, clientDataHash));
  const extension = leaf.extensions.get(NONCE_EXTENSION);
  check(!!extension, "nonce extension");
  // SEQUENCE { [1] { OCTET STRING } }
  const octets = children(children(readDer(extension))[0])[0];
  check(octets.tag === 4 && equal(octets.body, nonce), "nonce");

  check(leaf.curve === "P-256" && equal(await sha256(leaf.point), keyId), "key id");
  check(equal(authData.subarray(0, 32), await sha256(utf8(options.appId))), "app id");
  check(readCounter(authData) === 0, "counter");
  check(equal(authData.subarray(37, 53), AAGUID[options.env]), "environment");
  check(authData[53] === 0 && authData[54] === 32 && equal(authData.subarray(55, 87), keyId), "credential id");
  const publicKey = decodeCborPrefix(authData.subarray(87));
  checkExtensions(authData.subarray(87 + publicKey.end), options);
  return new Uint8Array(leaf.point);
}

/** Verifies an assertion and returns its counter. The caller must check that the counter went up. */
export async function verifyAssertion(
  assertion: Uint8Array, publicKey: Uint8Array, clientDataHash: Uint8Array, options: Options,
): Promise<number> {
  const object = decodeCbor(assertion);
  const signature = bytesField(object, "signature");
  const authData = bytesField(object, "authenticatorData");
  check(authData.length >= 37, "authenticator data length");
  const nonce = await sha256(concat(authData, clientDataHash));
  check(await verifyEcdsa("P-256", "SHA-256", publicKey, signature, nonce), "signature");
  check(equal(authData.subarray(0, 32), await sha256(utf8(options.appId))), "app id");
  checkExtensions(authData.subarray(37), options);
  return readCounter(authData);
}

function readCounter(authData: Uint8Array): number {
  return new DataView(authData.buffer, authData.byteOffset).getUint32(33);
}
