// The small part of CBOR that App Attest uses: integers, byte and text strings, arrays, maps,
// and the simple values. Fixed lengths only. Small enough that a package would be more to trust.
export type CborValue = number | string | boolean | null | Uint8Array | CborValue[] | Map<string | number, CborValue>;

const MAX_DEPTH = 8;

export function decodeCbor(data: Uint8Array): CborValue {
  const { value, end } = decodeCborPrefix(data);
  if (end !== data.length) throw new Error("cbor: extra bytes");
  return value;
}

/** Decodes one item and tells where it ended. */
export function decodeCborPrefix(data: Uint8Array): { value: CborValue; end: number } {
  let at = 0;

  const take = (n: number): Uint8Array => {
    if (n > data.length - at) throw new Error("cbor: cut short");
    at += n;
    return data.subarray(at - n, at);
  };
  const length = (info: number): number => {
    if (info < 24) return info;
    if (info > 26) throw new Error("cbor: unsupported length");
    return take(1 << (info - 24)).reduce((n, b) => n * 256 + b, 0);
  };
  const read = (depth: number): CborValue => {
    if (depth > MAX_DEPTH) throw new Error("cbor: too deep");
    const head = take(1)[0];
    const major = head >> 5;
    const info = head & 31;
    if (major === 7) {
      if (info === 20 || info === 21) return info === 21;
      if (info === 22) return null;
      throw new Error("cbor: unsupported value");
    }
    const n = length(info);
    switch (major) {
      case 0: return n;
      case 1: return -1 - n;
      case 2: return take(n);
      case 3: return new TextDecoder("utf-8", { fatal: true }).decode(take(n));
      case 4: {
        const list: CborValue[] = [];
        for (let i = 0; i < n; i++) list.push(read(depth + 1));
        return list;
      }
      case 5: {
        const map = new Map<string | number, CborValue>();
        for (let i = 0; i < n; i++) {
          const key = read(depth + 1);
          if (typeof key !== "string" && typeof key !== "number") throw new Error("cbor: bad key");
          if (map.has(key)) throw new Error("cbor: repeated key");
          map.set(key, read(depth + 1));
        }
        return map;
      }
      default: throw new Error("cbor: unsupported type");
    }
  };
  const value = read(0);
  return { value, end: at };
}
