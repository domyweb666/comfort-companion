import { type Bytes, sha256 } from "./bytes.ts";

export type Curve = "P-256" | "P-384";
export type Hash = "SHA-256" | "SHA-384";

/** Verifies a DER-encoded ECDSA signature. `point` is the 0x04-prefixed public key. */
export async function verifyEcdsa(
  curve: Curve, hash: Hash, point: Uint8Array, signature: Uint8Array, message: Uint8Array,
  /** Tests only: skips WebCrypto for P-384 with SHA-256, so the arithmetic below is the one checked. */
  ownMath = false,
): Promise<boolean> {
  const size = curve === "P-256" ? 32 : 48;
  const parts = readSignature(signature, size);
  if (!parts || point.length !== 1 + size * 2 || point[0] !== 4) return false;
  if (curve === "P-384" && hash === "SHA-256") {
    // Apple's intermediate key is P-384 and signs with SHA-256. Some runtimes throw
    // "Not implemented" for that pair (Supabase's did), so it is computed here when WebCrypto
    // refuses. Cloudflare Workers has it, and the free plan's CPU limit wants the native one.
    // Verification handles public values only, so timing does not matter.
    if (!ownMath) {
      try {
        return await subtleVerify(curve, hash, point, parts, message);
      } catch {
        // Fall through to our own arithmetic.
      }
    }
    return verifyP384(point, parts.r, parts.s, await sha256(message));
  }
  return await subtleVerify(curve, hash, point, parts, message);
}

async function subtleVerify(
  curve: Curve, hash: Hash, point: Uint8Array, parts: { r: Uint8Array; s: Uint8Array }, message: Uint8Array,
): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw", point as Bytes, { name: "ECDSA", namedCurve: curve }, false, ["verify"],
  );
  const raw = new Uint8Array([...parts.r, ...parts.s]);
  return await crypto.subtle.verify({ name: "ECDSA", hash }, key, raw, message as Bytes);
}

/** DER SEQUENCE { INTEGER r, INTEGER s } to two fixed-size numbers. */
function readSignature(der: Uint8Array, size: number): { r: Uint8Array; s: Uint8Array } | null {
  // Both curves keep every length below 128, so each length is one byte.
  if (der.length < 8 || der[0] !== 0x30 || der[1] !== der.length - 2) return null;
  const readInt = (at: number): { value: Uint8Array; end: number } | null => {
    if (der[at] !== 2) return null;
    const end = at + 2 + der[at + 1];
    if (der[at + 1] === 0 || end > der.length) return null;
    let bytes = der.subarray(at + 2, end);
    if (bytes[0] & 0x80) return null;
    while (bytes.length > 1 && bytes[0] === 0) bytes = bytes.subarray(1);
    if (bytes.length > size) return null;
    const value = new Uint8Array(size);
    value.set(bytes, size - bytes.length);
    return { value, end };
  };
  const r = readInt(2);
  const s = r && readInt(r.end);
  return r && s && s.end === der.length ? { r: r.value, s: s.value } : null;
}

const P = 0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeffffffff0000000000000000ffffffffn;
const N = 0xffffffffffffffffffffffffffffffffffffffffffffffffc7634d81f4372ddf581a0db248b0a77aecec196accc52973n;
const B = 0xb3312fa7e23ee7e4988e056be3f82d19181d9c6efe8141120314088f5013875ac656398d8a2ed19d2a85c8edd3ec2aefn;
const GX = 0xaa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7n;
const GY = 0x3617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5fn;

const mod = (a: bigint, m: bigint) => ((a % m) + m) % m;
const toInt = (bytes: Uint8Array) => bytes.reduce((n, b) => (n << 8n) | BigInt(b), 0n);

function inverse(a: bigint, m: bigint): bigint {
  let [r0, r1, t0, t1] = [m, mod(a, m), 0n, 1n];
  while (r1 !== 0n) {
    const q = r0 / r1;
    [r0, r1] = [r1, r0 - q * r1];
    [t0, t1] = [t1, t0 - q * t1];
  }
  return mod(t0, m);
}

// Jacobian coordinates. z = 0 is the point at infinity.
type Point = [x: bigint, y: bigint, z: bigint];

function double([x, y, z]: Point): Point {
  if (z === 0n || y === 0n) return [1n, 1n, 0n];
  const zz = mod(z * z, P);
  const yy = mod(y * y, P);
  const s = mod(4n * x * yy, P);
  const m = mod(3n * (x - zz) * (x + zz), P); // The curve's a is -3.
  const x3 = mod(m * m - 2n * s, P);
  return [x3, mod(m * (s - x3) - 8n * yy * yy, P), mod(2n * y * z, P)];
}

function add(a: Point, b: Point): Point {
  if (a[2] === 0n) return b;
  if (b[2] === 0n) return a;
  const za = mod(a[2] * a[2], P);
  const zb = mod(b[2] * b[2], P);
  const u1 = mod(a[0] * zb, P);
  const u2 = mod(b[0] * za, P);
  const s1 = mod(a[1] * b[2] * zb, P);
  const s2 = mod(b[1] * a[2] * za, P);
  if (u1 === u2) return s1 === s2 ? double(a) : [1n, 1n, 0n];
  const h = mod(u2 - u1, P);
  const r = mod(s2 - s1, P);
  const hh = mod(h * h, P);
  const hhh = mod(h * hh, P);
  const v = mod(u1 * hh, P);
  const x3 = mod(r * r - hhh - 2n * v, P);
  return [x3, mod(r * (v - x3) - s1 * hhh, P), mod(h * a[2] * b[2], P)];
}

function verifyP384(point: Uint8Array, rBytes: Uint8Array, sBytes: Uint8Array, digest: Uint8Array): boolean {
  const [r, s] = [toInt(rBytes), toInt(sBytes)];
  const [x, y] = [toInt(point.subarray(1, 49)), toInt(point.subarray(49))];
  if (r <= 0n || r >= N || s <= 0n || s >= N || x >= P || y >= P) return false;
  if (mod(y * y - (x * x * x - 3n * x + B), P) !== 0n) return false; // Not on the curve.

  const w = inverse(s, N);
  const u1 = mod(toInt(digest) * w, N);
  const u2 = mod(r * w, N);
  const g: Point = [GX, GY, 1n];
  const q: Point = [x, y, 1n];
  const both = add(g, q);
  let sum: Point = [1n, 1n, 0n];
  for (let i = 383n; i >= 0n; i--) {
    sum = double(sum);
    const pick = ((u1 >> i) & 1n) + 2n * ((u2 >> i) & 1n);
    if (pick === 1n) sum = add(sum, g);
    else if (pick === 2n) sum = add(sum, q);
    else if (pick === 3n) sum = add(sum, both);
  }
  if (sum[2] === 0n) return false;
  const zInv = inverse(sum[2], P);
  return mod(mod(sum[0] * zInv * zInv, P), N) === r;
}
