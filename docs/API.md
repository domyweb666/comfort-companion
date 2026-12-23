# App 和後端的介面

App（`ios/NieNie/Companion/`）和後端（`backend/edge/`）都照這份。改一邊要改另一邊。

## 防濫用

1. `POST /attest/challenge`，body `{"device_id":"<uuid>"}` → `{"challenge":"<base64>"}`（一次性，5 分鐘）
2. `POST /attest/register`，body `{"device_id","key_id","attestation":"<base64>","challenge":"<base64>"}` → `{"ok":true}`
   App 端註冊時 clientDataHash = SHA256(challenge 解開 base64 後的位元組)。
3. 之後每次 `/chat` 帶標頭 `X-Device-Id`、`X-Key-Id`、`X-Assertion`（base64，clientDataHash = SHA256(body 原始位元組)）。

`attest` 失敗時 App 會重新註冊一次，再送同一份 body（同一個 `request_id`），所以被 `attest` 擋下的請求不能記成用過、也不能扣則數。

後端環境變數 `ATTEST_MODE`：`required`（預設）或 `off`（只給本機測試）。

## `POST /chat`

```json
{
  "request_id": "<uuid>",
  "messages": [{"role": "user", "text": "..."}, {"role": "assistant", "text": "..."}],
  "memories": [{"category": "people", "content": "姊姊住台中"}],
  "local_risk": 0,
  "in_crisis": false,
  "ask_company": false,
  "may_ask_mode": true
}
```

- `messages` 最多 20 則、最後一則一定是 user、每則最多 1000 字。`memories` 最多 20 筆、每筆最多 100 字。
- `local_risk`：手機關鍵詞比對的結果（0 或 2）。`in_crisis`：這段對話已經在危機模式。
- `ask_company`：等級 1 反覆出現，這一輪溫和地問一次有沒有人可以陪。
- `may_ask_mode`：還沒問過「想被聽還是要建議」。false 時不准給 `ask_mode`。
- `request_id` 放在 assertion 蓋住的 body 裡，後端用它擋重放。

回應是 SSE，順序固定：

| event | data | 說明 |
|---|---|---|
| `meta` | `{"risk_level":0,"stance":"listen","primary":"sad","confidence":0.8}` | 一定在第一個 delta 之前。`risk_level` 已經取三層最高 |
| `delta` | `{"text":"嗯，"}` | `reply` 的一小段 |
| `result` | 整份 TurnResult（下面） | 格式壞掉時只有 `reply`，其他欄位可以缺 |
| `error` | `{"code":"upstream"}` | 中途失敗。之後不會再有 `result` |
| `done` | `{}` | 結束 |

還沒開始串流就失敗：HTTP 狀態碼加 `{"error":"<code>"}`。
`bad_request` 400、`attest` 401、`daily_limit` 429、`upstream` 502。

## TurnResult

模型要照這個欄位順序輸出，`risk_level` 在 `reply` 前面，App 才能在第一個字出現之前決定要不要換成危機固定句。

```json
{
  "risk_level": 0,
  "user_emotion": {"primary": "frustrated", "secondary": ["委屈"], "intensity": 0.6, "confidence": 0.7},
  "user_need": "be_heard",
  "strategy": "listen_first",
  "stance": "listen",
  "reply": "嗯，被當著大家的面這樣說，換誰都會不舒服。",
  "offer": null,
  "memory_candidates": [{"category": "ongoing_events", "content": "主管在週會上批評他的提案", "expires_in_days": 14}]
}
```

- `primary`：happy excited calm sad anxious tired angry frustrated neutral uncertain
- `strategy`：listen_first comfort encourage problem_solving playful quiet_companion
- `stance`：listen comfort quiet cheer play
- `offer`：breathe ask_mode 或 null
- `category`：preferences people ongoing_events remember_this
- `risk_level` 2 以上：`memory_candidates` 一律空的。
- `risk_level` 3：App 先顯示寫死的開頭句（`CrisisText.swift`），再接 `reply`，所以 `reply` 只要一兩句，不要重複專線號碼。
