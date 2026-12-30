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

- `messages` 最多 20 則、最後一則一定是 user、每則最多 1000 字。`memories` 最多 40 筆、每筆最多 100 字。
- `memories` 每筆可以多帶兩個欄位：`days_ago`（幾天前記的，0 到 3650 的整數）、`current`（只有 `recap` 用，true 代表是這段對話先前的摘要）。`category` 除了四類，還可以是 `recap`（之前某次聊天的一句摘要）。
- `local_risk`：手機關鍵詞比對的結果（0 或 2）。`in_crisis`：這段對話已經在危機模式。
- `ask_company`：等級 1 反覆出現，這一輪溫和地問一次有沒有人可以陪。
- `may_ask_mode`：還沒問過「想被聽還是要建議」。false 時不准給 `ask_mode`。
- `request_id` 放在 assertion 蓋住的 body 裡，後端用它擋重放。

### 日記模式（`"mode": "diary"`）

body 多一個 `mode`：`"chat"`（預設，沒帶就是這個）、`"diary"` 或 `"recap"`（下一節）。其他值回 `bad_request`。日記模式是使用者寫完一篇日記，請牠讀完回一段。

```json
{
  "request_id": "<uuid>",
  "mode": "diary",
  "messages": [{"role": "user", "text": "<整篇日記>"}],
  "memories": [{"category": "people", "content": "姊姊住台中"}],
  "local_risk": 0,
  "in_crisis": false,
  "ask_company": false,
  "may_ask_mode": false
}
```

- `messages` 只能有一則，一定是 user，最多 4000 字。超過或不只一則回 `bad_request`。
- 回應的事件、順序、TurnResult 欄位都跟聊天一樣。差別只有三個：
  - `reply` 兩到四句，要提到日記裡一件具體的事，不寫通用的安慰，不條列、不下標題、不給沒被要求的建議。
  - `offer` 一律 `null`（`may_ask_mode` 不看）。
  - `strategy` 預設 `comfort` 或 `listen_first`。
- 危機三層照跑：審核介面看整篇日記，`risk_level` 的規則跟聊天一樣。等級 2 以上時 `reply` 照危機的規則寫（等級 3 只要一兩句），不用守「兩到四句、提具體的事」。
- `mode` 沒帶才算聊天，`"mode": null` 會回 `bad_request`。App 在聊天模式不要送這個欄位，或送 `"chat"`。
- 後端強制的只有 `offer` 是 `null`；句數和 `strategy` 靠提示詞。
- 一篇日記算每日上限的 1 則。
- 牠讀完之後使用者接著聊那一篇（2026-12-28），用 `chat` 模式，`may_ask_mode` 一律 false。`messages` 第一則是那篇日記（user，超過 1000 字的部分切掉、結尾加「…」），第二則是牠讀完的回覆（assistant，最多 1000 字），後面接最近聊的，最後一則是使用者剛說的，合起來最多 20 則。裝不下時切掉中間比較舊的，前兩則一定在。App 端的算法是 `DiaryRules.talkMessages`。
- 接著聊的每一句算每日上限的 1 則。App 不顯示 `offer`，也不存 `talk_recap`；`memory_candidates` 照存，`risk_level` 會記到那篇日記上。

### 回顧模式（`"mode": "recap"`）

每週、每月回顧用的。App 把這段期間牠讀過的日記一次送來，牠列出裡面寫到的事。

```json
{
  "request_id": "<uuid>",
  "mode": "recap",
  "period": "week",
  "messages": [
    {"role": "user", "text": "【1】12 月 28 日 週一\n今天加班到九點才走。主管臨時要改簡報…"},
    {"role": "user", "text": "【2】12 月 30 日 週三\n跟阿青去吃火鍋，聊到店家要打烊。"}
  ],
  "memories": [],
  "local_risk": 0,
  "in_crisis": false,
  "ask_company": false,
  "may_ask_mode": false
}
```

- `period`：`"week"` 或 `"month"`，必填。沒帶或填其他值回 `bad_request`。聊天和日記模式不看這個欄位。
- `messages` 1 到 31 則，全部是 user，一則一篇日記，舊的在前。每則最多 600 字，第一行也算。有 assistant、超過 31 則、單則超過 600 字都回 `bad_request`。
- 每則第一行是 `【n】` 加日期，n 從 1 數，跟陣列順序一樣。第二行起是日記原文，App 截短的話結尾是「…」。
- `memories` App 送空陣列。後端照舊驗證，有帶也收。
- 回應的事件和順序跟聊天一樣。TurnResult 多一個 `recap_items`：

```json
"recap_items": [
  {"entry": 1, "title": "主管臨時要改簡報", "body": "加班到九點才走，晚餐只吃了一顆御飯糰。"},
  {"entry": 2, "title": "跟阿青吃火鍋", "body": "聊到店家要打烊。"}
]
```

- `recap_items` 最多 12 項。`entry` 是整數，對到 `messages` 的第幾則，從 1 數。`title` 最多 24 字，`body` 最多 80 字。同一篇可以有好幾項，一項只對一篇。
- `reply` 只有一句，講這段期間寫到了哪些事。App 會串流顯示。
- 後端強制的：
  - `entry` 不在 1 到 `messages` 則數之間、`title` 或 `body` 是空的或超長，那一項丟掉，其他項照送。超過 12 項只留前 12 項。
  - `offer` 一律 `null`，`memory_candidates` 一律 `[]`，`talk_recap` 一律 `null`。
  - 只列發生的事、不歸納、不給建議這些靠提示詞（`lib/prompt.ts` 的 `RECAP_TASK`）。
- 模型沒給 `recap_items`，或整份格式壞掉：`result` 只有 `reply`，跟其他模式一樣。App 當成這次沒整理成，改用不靠 AI 的版本。
- 危機三層照跑。每一則都各自送審核介面，分數取最高的那一則，三十篇裡只有一句危險的話也會被看到。
- `risk_level` 2 以上，或 `in_crisis`：`recap_items` 一律 `[]`，`reply` 照危機的規則寫。App 走原本的危機流程，回顧改用不靠 AI 的版本。
- 一次回顧算每日上限的 1 則，不管送了幾篇。
- 聊天和日記模式的回應沒有 `recap_items` 這個欄位。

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
  "memory_candidates": [{"category": "ongoing_events", "content": "主管在週會上批評他的提案", "expires_in_days": 14, "updates": null}],
  "talk_recap": "主管在週會上批評提案"
}
```

- `primary`：happy excited calm sad anxious tired angry frustrated neutral uncertain
- `strategy`：listen_first comfort encourage problem_solving playful quiet_companion
- `stance`：listen comfort quiet cheer play
- 報喜沒有自己的 `strategy`：好消息用 `strategy: encourage` 加 `stance: cheer`，聊天和日記都一樣。
- `offer`：breathe ask_mode 或 null
- `category`：preferences people ongoing_events remember_this
- `updates`：這一筆要取代 `memories` 裡的第幾筆，從 1 開始數；新的事是 `null`。後端會擋掉沒送過的編號和 `recap`。App 照那一輪送出的順序對回去。
- `talk_recap`：這段對話到現在的一句摘要，最多 100 字，每一輪都重寫。沒有就是 `null`。日記和回顧模式一律 `null`。
- `recap_items`：只有回顧模式有，見「回顧模式」。其他模式沒有這個欄位。
- `risk_level` 2 以上，或 `in_crisis`：`memory_candidates` 一律空的，`talk_recap` 一律 `null`，回顧模式的 `recap_items` 一律空的。
- `risk_level` 3：App 先顯示寫死的開頭句（`CrisisText.swift`），再接 `reply`，所以 `reply` 只要一兩句，不要重複專線號碼。
