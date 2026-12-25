export type Env = (name: string) => string | undefined;

export class ConfigError extends Error {
  readonly setting: string;
  constructor(setting: string, reason: string) {
    super(`${setting}: ${reason}`);
    this.setting = setting;
  }
}

export type Config = {
  attestMode: "required" | "off";
  attestEnv: "production" | "development";
  appId: string;
  dailyLimit: number;
  moderationTimeoutMs: number;
  upstreamTimeoutMs: number;
};

export function required(env: Env, name: string): string {
  const value = env(name)?.trim();
  if (!value) throw new ConfigError(name, "not set");
  return value;
}

function positiveInt(env: Env, name: string, fallback: number): number {
  const raw = env(name)?.trim();
  if (!raw) return fallback;
  if (!/^[1-9]\d{0,6}$/.test(raw)) throw new ConfigError(name, "must be a positive integer");
  return Number(raw);
}

function oneOf<T extends string>(env: Env, name: string, allowed: readonly T[], fallback: T): T {
  const raw = env(name)?.trim() || fallback;
  if (!allowed.includes(raw as T)) throw new ConfigError(name, `must be ${allowed.join(" or ")}`);
  return raw as T;
}

const LOCAL_HOSTS = ["localhost", "127.0.0.1", "[::1]", "kong", "host.docker.internal"];

function isLocal(env: Env): boolean {
  const url = env("SUPABASE_URL");
  if (!url) return true;
  try {
    return LOCAL_HOSTS.includes(new URL(url).hostname);
  } catch {
    return false;
  }
}

/** `local` is passed by a runtime that knows where it is. Cloudflare always passes false. */
export function loadConfig(env: Env, local: boolean = isLocal(env)): Config {
  const attestMode = oneOf(env, "ATTEST_MODE", ["required", "off"] as const, "required");
  if (attestMode === "off" && !local) {
    throw new ConfigError("ATTEST_MODE", "off is only allowed on a local machine");
  }
  const appId = attestMode === "off" ? env("APP_ID") ?? "" : required(env, "APP_ID");
  if (appId && !/^[A-Z0-9]{10}\.[A-Za-z0-9.-]+$/.test(appId)) {
    throw new ConfigError("APP_ID", "must look like TEAMID1234.com.example.app");
  }
  return {
    attestMode,
    attestEnv: oneOf(env, "APP_ATTEST_ENV", ["production", "development"] as const, "production"),
    appId,
    dailyLimit: positiveInt(env, "DAILY_LIMIT", 50),
    moderationTimeoutMs: 1500,
    upstreamTimeoutMs: positiveInt(env, "UPSTREAM_TIMEOUT_MS", 14000), // The app gives up at 15 s.
  };
}

/** Newer projects provide SUPABASE_SECRET_KEYS (a JSON dictionary), older ones the service role key. */
export function readSecretKey(env: Env): string {
  const dictionary = env("SUPABASE_SECRET_KEYS");
  if (dictionary) {
    try {
      const key = JSON.parse(dictionary).default;
      if (typeof key === "string" && key) return key;
    } catch {
      // Fall through to the older name.
    }
  }
  return required(env, "SUPABASE_SERVICE_ROLE_KEY");
}
