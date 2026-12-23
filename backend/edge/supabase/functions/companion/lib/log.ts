// The only place that writes to the console.
// Never pass message text, memories, replies, ids, or an upstream error body.
// The field names are a closed set, so a new kind of value needs a change here.
type Fields = Partial<{
  code: string;
  setting: string;
  status: number;
  ms: number;
  input_tokens: number;
  output_tokens: number;
}>;

export type LogEvent =
  | "config_error"
  | "bad_request"
  | "attest_rejected"
  | "attest_registered"
  | "daily_limit"
  | "replay"
  | "moderation_unavailable"
  | "reply_replaced"
  | "reply_broken"
  | "upstream_failed"
  | "store_failed"
  | "internal_error"
  | "client_gone"
  | "model_usage"
  | "chat_done";

export function log(event: LogEvent, fields: Fields = {}): void {
  console.log(JSON.stringify({ event, ...fields }));
}
