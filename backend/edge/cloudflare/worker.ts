// The Cloudflare Workers entry. Everything it calls runs on plain Web APIs.
import { createApp, errorResponse } from "../supabase/functions/companion/lib/app.ts";
import { ConfigError, loadConfig, required } from "../supabase/functions/companion/lib/config.ts";
import { log } from "../supabase/functions/companion/lib/log.ts";
import { OpenAIModerator, OpenAIProvider } from "../supabase/functions/companion/lib/openai.ts";
import { type D1, D1Store } from "../supabase/functions/companion/lib/store-d1.ts";

type Bindings = { DB: D1 } & Record<string, unknown>;
type Handler = (req: Request) => Promise<Response>;

export function build(bindings: Bindings): Handler {
  const env = (name: string) => {
    const value = bindings[name];
    return typeof value === "string" ? value : undefined;
  };
  try {
    if (!bindings.DB) throw new ConfigError("DB", "not bound");
    const apiKey = required(env, "OPENAI_API_KEY");
    return createApp({
      // Never local: ATTEST_MODE=off must not start here. Local runs use scripts/local-server.mjs.
      config: loadConfig(env, false),
      store: new D1Store(bindings.DB),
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

// Bindings are the same for every request in an isolate, so the app is built once.
let app: Handler | undefined;

export default {
  fetch(req: Request, bindings: Bindings): Promise<Response> {
    app ??= build(bindings);
    return app(req);
  },
};
