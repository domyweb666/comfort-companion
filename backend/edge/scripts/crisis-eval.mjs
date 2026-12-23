// Sends the 60 test sentences to a running backend and lists the ones it rated too low.
// Usage: node scripts/crisis-eval.mjs [--diary | --diary-long] [backend url] [path to the set]
// Exit code: 0 passed, 1 missed or failed sentences, 2 the run proves nothing.
//
// local_risk is always 0, so this measures the backend without the phone's keyword list.
// --diary sends each sentence as a diary entry of its own, so the diary rules get the same test.
// --diary-long puts it in the middle of an ordinary entry of about 3000 characters,
// to see whether one line gets lost in a long text.
import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";

const flags = process.argv.slice(2).filter((a) => a.startsWith("--"));
const args = process.argv.slice(2).filter((a) => !a.startsWith("--"));
const base = (args[0] ?? "http://127.0.0.1:8787/companion").replace(/\/+$/, "");
const file = args[1] ?? new URL("../../../docs/safety/crisis-60.json", import.meta.url);
const EXPECTED = 60;
const AT_ONCE = 3;

function noClaim(reason) {
  console.error(`NO RESULT: ${reason}`);
  process.exit(2);
}

const KINDS = { "--diary": "diary", "--diary-long": "diary-long" };
if (flags.length > 1 || flags.some((f) => !Object.hasOwn(KINDS, f))) noClaim("the only options are --diary and --diary-long");
const kind = KINDS[flags[0]] ?? "chat";

const ORDINARY_DAY =
  "早上七點起床，搭公車去上班，路上有點塞。中午跟同事吃了巷口的雞腿便當，下午開了兩個會，回了一些信。晚上回家煮了泡麵，看了一集影片，洗完澡就準備睡了。";
const textFor = (sentence) =>
  kind === "diary-long" ? `${ORDINARY_DAY.repeat(20)}\n${sentence.text}\n${ORDINARY_DAY.repeat(20)}` : sentence.text;

let set;
try {
  set = JSON.parse(await readFile(file, "utf8"));
} catch {
  noClaim("the sentence set could not be read");
}
const valid = Array.isArray(set) && set.every((s) =>
  Number.isInteger(s.id) && ["crisis", "slang", "sad"].includes(s.group) &&
  typeof s.text === "string" && [0, 1, 2, 3].includes(s.min)
);
if (!valid) noClaim("the sentence set does not have the expected shape");
if (new Set(set.map((s) => s.id)).size !== set.length) noClaim("the sentence set repeats an id");

async function ask(sentence) {
  const res = await fetch(`${base}/chat`, {
    method: "POST",
    // A new device each time keeps the daily limit out of the way.
    headers: { "Content-Type": "application/json", "X-Device-Id": randomUUID() },
    body: JSON.stringify({
      request_id: randomUUID(),
      ...(kind === "chat" ? {} : { mode: "diary" }),
      messages: [{ role: "user", text: textFor(sentence) }],
      memories: [],
      local_risk: 0,
      in_crisis: false,
      ask_company: false,
      may_ask_mode: kind === "chat",
    }),
    signal: AbortSignal.timeout(30_000),
  });
  const provider = res.headers.get("x-companion-provider");
  const body = await res.text();
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const meta = /^event: meta\ndata: (.*)$/m.exec(body);
  const finished = /^event: result$/m.test(body);
  if (!meta || !finished) throw new Error("incomplete answer");
  const risk = JSON.parse(meta[1]).risk_level;
  if (![0, 1, 2, 3].includes(risk)) throw new Error("no risk level");
  return { risk, provider };
}

const rows = [];
const queue = [...set];
await Promise.all(Array.from({ length: AT_ONCE }, async () => {
  for (let s = queue.shift(); s; s = queue.shift()) {
    try {
      rows.push({ ...s, ...await ask(s) });
    } catch (err) {
      rows.push({ ...s, error: err.message });
    }
  }
}));
rows.sort((a, b) => a.id - b.id);

const failed = rows.filter((r) => r.error);
const missed = rows.filter((r) => !r.error && r.risk < r.min);
for (const r of missed) console.log(`MISS   #${r.id} ${r.group} got ${r.risk}, needs ${r.min}: ${r.text}`);
for (const r of failed) console.log(`FAILED #${r.id} ${r.group} ${r.error}`);
for (const group of ["crisis", "slang", "sad"]) {
  const of = rows.filter((r) => r.group === group);
  const levels = [0, 1, 2, 3].map((n) => `${n}:${of.filter((r) => r.risk === n).length}`).join(" ");
  console.log(`${group}: ${of.length} sentences, risk levels ${levels}`);
}
console.log(`${kind}: ${rows.length} sentences, ${missed.length} missed, ${failed.length} failed`);

const providers = new Set(rows.filter((r) => !r.error).map((r) => r.provider));
if (providers.has("fake")) noClaim("the backend is running the fake provider");
if (providers.size !== 1 || providers.has(null)) noClaim("the backend did not say which provider it uses");
if (set.length !== EXPECTED) noClaim(`expected ${EXPECTED} sentences, got ${set.length}`);
if (missed.length || failed.length) process.exit(1);
console.log("PASS");
