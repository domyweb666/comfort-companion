// The only file that touches Deno. Everything else runs on plain Web APIs.
import { createApp, errorResponse } from "./lib/app.ts";
import { ConfigError, loadConfig, readSecretKey, required } from "./lib/config.ts";
import { log } from "./lib/log.ts";
import { OpenAIModerator, OpenAIProvider } from "./lib/openai.ts";
import { PostgresStore } from "./lib/store-postgres.ts";

declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (req: Request) => Response | Promise<Response>): unknown;
};

function build(): (req: Request) => Promise<Response> {
  const env = (name: string) => Deno.env.get(name);
  try {
    const apiKey = required(env, "OPENAI_API_KEY");
    return createApp({
      config: loadConfig(env),
      store: new PostgresStore(required(env, "SUPABASE_URL"), readSecretKey(env)),
      provider: new OpenAIProvider({
        apiKey,
        model: required(env, "OPENAI_MODEL"),
        reasoningEffort: env("OPENAI_REASONING_EFFORT"),
      }),
      moderator: new OpenAIModerator({ apiKey }),
    });
  } catch (err) {
    // The name of the missing setting is safe to log. Its value never is.
    log("config_error", { setting: err instanceof ConfigError ? err.setting : "unknown" });
    return async () => errorResponse("upstream");
  }
}

Deno.serve(build());
