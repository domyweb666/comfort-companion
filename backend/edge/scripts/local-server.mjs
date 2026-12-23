// Local only. Answers with the fake provider unless PROVIDER=openai is set.
// Usage: node scripts/local-server.mjs   (PORT, default 8787)
import { createServer } from "node:http";
import { Readable } from "node:stream";
import { createApp } from "../supabase/functions/companion/lib/app.ts";
import { loadConfig, required } from "../supabase/functions/companion/lib/config.ts";
import { FakeModerator, FakeProvider } from "../supabase/functions/companion/lib/fake.ts";
import { OpenAIModerator, OpenAIProvider } from "../supabase/functions/companion/lib/openai.ts";
import { MemoryStore } from "../supabase/functions/companion/lib/store-memory.ts";

const env = (name) => (name === "ATTEST_MODE" ? process.env[name] ?? "off" : process.env[name]);
const kind = process.env.PROVIDER ?? "fake";
if (kind !== "fake" && kind !== "openai") throw new Error("PROVIDER must be fake or openai");

const apiKey = kind === "openai" ? required(env, "OPENAI_API_KEY") : "";
const app = createApp({
  config: loadConfig(env),
  store: new MemoryStore(),
  provider: kind === "openai"
    ? new OpenAIProvider({
      apiKey, model: required(env, "OPENAI_MODEL"), reasoningEffort: env("OPENAI_REASONING_EFFORT"),
    })
    : new FakeProvider(),
  moderator: kind === "openai" ? new OpenAIModerator({ apiKey }) : new FakeModerator(),
});

const server = createServer(async (req, res) => {
  const gone = new AbortController();
  res.on("close", () => gone.abort());
  const hasBody = req.method !== "GET" && req.method !== "HEAD";
  const response = await app(
    new Request(`http://localhost${req.url}`, {
      method: req.method,
      headers: req.headers,
      body: hasBody ? Readable.toWeb(req) : undefined,
      duplex: "half",
      signal: gone.signal,
    }),
  );
  res.writeHead(response.status, Object.fromEntries(response.headers));
  try {
    for await (const chunk of response.body) res.write(chunk);
  } catch {
    // The client hung up.
  }
  res.end();
});

const port = Number(process.env.PORT ?? 8787);
server.listen(port, "127.0.0.1", () => {
  console.log(`http://127.0.0.1:${port}/companion  provider=${kind}`);
});
