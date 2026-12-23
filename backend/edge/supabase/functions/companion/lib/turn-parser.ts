/**
 * Reads the model's JSON object while it is still being written.
 * Top-level values land in `fields` once they are complete. The `reply` string
 * is decoded as it arrives and comes back from push() in pieces.
 * Chunks may be cut anywhere, including inside an escape or a surrogate pair.
 */
export class TurnParser {
  readonly fields: Record<string, unknown> = {};
  /** True once the closing brace of the object arrived and nothing was malformed. */
  complete = false;
  reply = "";

  private state: "start" | "key" | "colon" | "value" | "raw" | "reply" | "end" = "start";
  private broken = false;
  private key = "";
  private raw = "";
  private depth = 0;
  private inString = false;
  private escape = ""; // An unfinished escape, from the backslash on.
  private high = ""; // A high surrogate waiting for its other half.
  private out = "";

  push(chunk: string): string {
    this.out = "";
    for (let i = 0; i < chunk.length; i++) this.step(chunk[i]);
    this.reply += this.out;
    return this.out;
  }

  private step(c: string): void {
    switch (this.state) {
      case "start": // Anything before the object (a code fence, say) is skipped.
        if (c === "{") this.state = "key";
        return;
      case "key":
        if (this.raw) {
          this.raw += c;
          if (this.stringEnds(c)) {
            this.key = this.parse(this.raw) as string;
            this.raw = "";
            this.state = "colon";
          }
        } else if (c === '"') this.raw = c;
        else if (c === "}") this.finish();
        else if (c !== "," && !isSpace(c)) this.broken = true;
        return;
      case "colon":
        if (c === ":") this.state = "value";
        else if (!isSpace(c)) this.broken = true;
        return;
      case "value":
        if (isSpace(c)) return;
        if (this.key === "reply" && c === '"' && !("reply" in this.fields)) {
          this.state = "reply";
          return;
        }
        this.state = "raw";
        this.raw = "";
        this.depth = 0;
        this.rawStep(c);
        return;
      case "raw":
        this.rawStep(c);
        return;
      case "reply":
        this.replyStep(c);
        return;
      case "end":
        return;
    }
  }

  private rawStep(c: string): void {
    if (this.inString) {
      this.raw += c;
      if (this.stringEnds(c)) this.inString = false;
      return;
    }
    if (this.depth === 0 && (c === "," || c === "}")) {
      this.fields[this.key] = this.parse(this.raw);
      this.raw = "";
      if (c === "}") this.finish();
      else this.state = "key";
      return;
    }
    this.raw += c;
    if (c === '"') this.inString = true;
    else if (c === "{" || c === "[") this.depth++;
    else if (c === "}" || c === "]") this.depth--;
  }

  /** Tracks backslashes in a raw string. True when `c` is the closing quote. */
  private stringEnds(c: string): boolean {
    if (this.escape) {
      this.escape = "";
      return false;
    }
    if (c === "\\") this.escape = c;
    return c === '"';
  }

  private replyStep(c: string): void {
    if (this.escape) {
      this.escape += c;
      if (this.escape[1] === "u") {
        if (this.escape.length > 2 && !/[0-9a-fA-F]/.test(c)) {
          // Not a real escape. Drop it and read `c` as ordinary text.
          this.broken = true;
          this.escape = "";
          this.replyStep(c);
        } else if (this.escape.length === 6) {
          this.emit(String.fromCharCode(parseInt(this.escape.slice(2), 16)));
          this.escape = "";
        }
        return;
      }
      const plain = ESCAPES[c];
      if (plain === undefined) this.broken = true;
      this.emit(plain ?? c);
      this.escape = "";
      return;
    }
    if (c === "\\") this.escape = c;
    else if (c === '"') {
      this.high = ""; // A half pair at the end is dropped.
      this.fields.reply = this.reply + this.out;
      this.raw = "";
      this.state = "raw"; // Skips to the next comma or closing brace.
      this.key = AFTER_REPLY;
    } else this.emit(c);
  }

  private emit(unit: string): void {
    const code = unit.charCodeAt(0);
    if (code >= 0xd800 && code <= 0xdbff) this.high = unit;
    else if (code >= 0xdc00 && code <= 0xdfff) {
      if (this.high) this.out += this.high + unit;
      this.high = "";
    } else {
      this.high = "";
      this.out += unit;
    }
  }

  private parse(raw: string): unknown {
    if (this.key === AFTER_REPLY && this.state === "raw") {
      if (raw.trim()) this.broken = true;
      return undefined;
    }
    try {
      return JSON.parse(raw);
    } catch {
      this.broken = true;
      return undefined;
    }
  }

  private finish(): void {
    this.state = "end";
    this.complete = !this.broken;
  }
}

const AFTER_REPLY = "\u0000after_reply";
const ESCAPES: Record<string, string> = {
  '"': '"', "\\": "\\", "/": "/", b: "\b", f: "\f", n: "\n", r: "\r", t: "\t",
};
const isSpace = (c: string) => c === " " || c === "\n" || c === "\r" || c === "\t";
