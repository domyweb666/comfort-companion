import assert from "node:assert/strict";
import { test } from "node:test";
import { TurnParser } from "../supabase/functions/companion/lib/turn-parser.ts";
import { SAMPLE_TURN } from "../supabase/functions/companion/lib/fake.ts";

const value = { ...SAMPLE_TURN, reply: '他說"好"\\\n😀{}[],: 🌥️\t完' };
const plain = JSON.stringify(value);
const escaped = plain.replace(/[^\x00-\x7f]/g, (c) => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0"));

for (const [name, json] of [["plain", plain], ["escaped", escaped], ["indented", JSON.stringify(value, null, 2)]]) {
  test(`parser: ${name}, every split point`, () => {
    for (let i = 0; i <= json.length; i++) {
      const p = new TurnParser();
      const a = p.push(json.slice(0, i));
      const b = p.push(json.slice(i));
      assert.ok(a.isWellFormed() && b.isWellFormed(), `half a character at ${i}`);
      assert.equal(a + b, value.reply, `split at ${i}`);
      assert.ok(p.complete);
      const { ["\u0000after_reply"]: _, ...fields } = p.fields;
      assert.deepEqual(fields, value);
    }
  });
}

test("parser: one character at a time", () => {
  const p = new TurnParser();
  assert.equal([...Array(escaped.length)].map((_, i) => p.push(escaped[i])).join(""), value.reply);
  assert.ok(p.complete);
});

test("parser: every cut-off keeps the reply so far and is never complete", () => {
  for (let i = 0; i < escaped.length; i++) {
    const p = new TurnParser();
    p.push(escaped.slice(0, i));
    assert.ok(!p.complete);
    assert.ok(value.reply.startsWith(p.reply) && p.reply.isWellFormed());
  }
});

test("parser: risk and stance are readable before the reply", () => {
  const p = new TurnParser();
  p.push(plain.slice(0, plain.indexOf('"reply"')));
  assert.equal(p.fields.risk_level, 0);
  assert.equal(p.fields.stance, "listen");
});

test("parser: bad escapes, half pairs, junk and no JSON at all", () => {
  const run = (s: string) => {
    const p = new TurnParser();
    p.push(s);
    return p;
  };
  assert.equal(run('{"reply":"a\\u12zb"}').reply, "azb");
  assert.equal(run('{"reply":"a\\ud83db"}').reply, "ab");
  assert.ok(!run('{"reply":"a\\x"}').complete);
  assert.ok(!run('{"reply":"a" junk}').complete);
  assert.equal(run('```json\n{"reply":"好"}\n```').reply, "好");
  assert.equal(run("plain words").reply, "");
});
