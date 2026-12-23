// Reads only what the App Attest chain check needs. Not a general X.509 library.
import { equal, toHex } from "./bytes.ts";
import { type Curve, type Hash, verifyEcdsa } from "./ecdsa.ts";

export type Der = { tag: number; body: Uint8Array; raw: Uint8Array };

export function readDer(data: Uint8Array, at = 0): Der {
  const tag = data[at];
  let length = data[at + 1];
  let start = at + 2;
  if (tag === undefined || length === undefined || (tag & 31) === 31) throw new Error("der: bad header");
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count < 1 || count > 3 || start + count > data.length) throw new Error("der: bad length");
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + data[start + i];
    start += count;
  }
  if (start + length > data.length) throw new Error("der: cut short");
  return { tag, body: data.subarray(start, start + length), raw: data.subarray(at, start + length) };
}

export function children(node: Der): Der[] {
  const out: Der[] = [];
  for (let at = 0; at < node.body.length;) {
    const child = readDer(node.body, at);
    out.push(child);
    at += child.raw.length;
  }
  return out;
}

// Object identifiers as the hex of their DER body.
const ECDSA_SHA256 = "2a8648ce3d040302";
const ECDSA_SHA384 = "2a8648ce3d040303";
const EC_PUBLIC_KEY = "2a8648ce3d0201";
const CURVES: Record<string, Curve> = { "2a8648ce3d030107": "P-256", "2b81040022": "P-384" };
const BASIC_CONSTRAINTS = "551d13";
const KEY_USAGE = "551d0f";

export type Certificate = {
  tbs: Uint8Array;
  issuer: Uint8Array;
  subject: Uint8Array;
  notBefore: number;
  notAfter: number;
  curve: Curve;
  point: Uint8Array;
  hash: Hash;
  signature: Uint8Array;
  canSign: boolean;
  extensions: Map<string, Uint8Array>;
};

function readTime(node: Der): number {
  const text = new TextDecoder().decode(node.body);
  const m = /^(\d{2}|\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text);
  if (!m || m[1].length !== (node.tag === 0x17 ? 2 : 4)) throw new Error("x509: bad time");
  const short = Number(m[1]);
  const year = m[1].length === 4 ? short : short < 50 ? 2000 + short : 1900 + short;
  return Date.UTC(year, Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]));
}

export function parseCertificate(der: Uint8Array): Certificate {
  const outer = readDer(der);
  if (outer.raw.length !== der.length) throw new Error("x509: extra bytes");
  const [tbs, algorithm, signature] = children(outer);
  const fields = children(tbs);
  if (fields[0].tag !== 0xa0) throw new Error("x509: not version 3");
  const [, , innerAlgorithm, issuer, validity, subject, spki] = fields;
  if (!equal(algorithm.raw, innerAlgorithm.raw)) throw new Error("x509: algorithms differ");

  const algorithmId = toHex(children(algorithm)[0].body);
  const hash = algorithmId === ECDSA_SHA256 ? "SHA-256" : algorithmId === ECDSA_SHA384 ? "SHA-384" : null;
  const [keyAlgorithm, keyBits] = children(spki);
  const [keyType, keyCurve] = children(keyAlgorithm);
  const curve = CURVES[toHex(keyCurve.body)];
  if (!hash || toHex(keyType.body) !== EC_PUBLIC_KEY || !curve) throw new Error("x509: unsupported algorithm");
  if (keyBits.tag !== 3 || keyBits.body[0] !== 0 || signature.tag !== 3 || signature.body[0] !== 0) {
    throw new Error("x509: bad bit string");
  }

  const extensions = new Map<string, Uint8Array>();
  const wrapper = fields.find((f) => f.tag === 0xa3);
  for (const ext of wrapper ? children(children(wrapper)[0]) : []) {
    const parts = children(ext);
    const id = toHex(parts[0].body);
    if (extensions.has(id)) throw new Error("x509: repeated extension");
    extensions.set(id, parts[parts.length - 1].body);
  }
  const constraints = extensions.get(BASIC_CONSTRAINTS);
  const isCa = !!constraints && children(readDer(constraints)).some((c) => c.tag === 1 && c.body[0] === 0xff);
  const usage = extensions.get(KEY_USAGE);
  const maySignCertificates = !usage || (readDer(usage).body[1] & 0x04) !== 0;

  const [notBefore, notAfter] = children(validity).map(readTime);
  return {
    tbs: tbs.raw, issuer: issuer.raw, subject: subject.raw, notBefore, notAfter, curve,
    point: keyBits.body.subarray(1), hash, signature: signature.body.subarray(1),
    canSign: isCa && maySignCertificates, extensions,
  };
}

/** Checks the chain from the leaf up to a pinned root. Returns the leaf. */
export async function verifyChain(chain: Uint8Array[], rootDer: Uint8Array, now: number): Promise<Certificate> {
  if (chain.length !== 2) throw new Error("x509: expected a leaf and one intermediate");
  const certificates = [...chain, rootDer].map(parseCertificate);
  for (let i = 0; i < certificates.length; i++) {
    const cert = certificates[i];
    if (now < cert.notBefore || now > cert.notAfter) throw new Error("x509: outside its dates");
    if (i === certificates.length - 1) break; // The root is trusted because it is pinned.
    const issuer = certificates[i + 1];
    if (!issuer.canSign || !equal(cert.issuer, issuer.subject)) throw new Error("x509: wrong issuer");
    if (!await verifyEcdsa(issuer.curve, cert.hash, issuer.point, cert.signature, cert.tbs)) {
      throw new Error("x509: bad signature");
    }
  }
  return certificates[0];
}
