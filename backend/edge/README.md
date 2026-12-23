# 雲朵的聊天後端

App 把一輪對話送過來，這裡加上角色說明轉給 OpenAI，再把回覆一段一段送回手機。跑在 Supabase Edge Function 上，介面寫在 [docs/API.md](../../docs/API.md)。

每一輪會做這些事：

- 用 App Attest 確認請求來自正版 App，擋掉複製重送的請求。
- 每台裝置每天 50 則，台北時間午夜重算。模型在吐出第一個字之前就失敗，那一則不算。
- 使用者的訊息同時送給模型和 OpenAI 內容審核。危機等級取手機關鍵詞、內容審核、模型三個裡最高的。審核 1.5 秒沒回就略過那一層。
- 等級 2 以上（或已經在危機模式），回覆會整段收完、審核過才送出。沒過或審核沒回應，就換成寫死的一句。
- 對話、記憶、回覆都不存，也不寫進日誌。資料庫只有裝置代號的雜湊、日期、則數、App Attest 的公鑰和計數、一次性驗證碼、最近兩天的請求編號。

## 環境變數

| 名稱 | 要不要填 | 說明 |
|---|---|---|
| `OPENAI_API_KEY` | 必填 | |
| `OPENAI_MODEL` | 必填 | 沒有預設值，沒填就回 502，日誌會寫缺哪一個 |
| `APP_ID` | 必填 | Team ID 加 bundle ID，例如 `ABCDE12345.org.domyweb.comfortcompanion` |
| `APP_ATTEST_ENV` | 選填 | `production`（預設，TestFlight 和 App Store）或 `development`（Xcode 直接裝到手機） |
| `ATTEST_MODE` | 選填 | `required`（預設）或 `off`。雲端專案設 `off` 會拒絕啟動 |
| `DAILY_LIMIT` | 選填 | 預設 50 |
| `UPSTREAM_TIMEOUT_MS` | 選填 | 整輪上限，預設 14000。App 15 秒放棄，這裡要早一點 |
| `OPENAI_REASONING_EFFORT` | 選填 | 模型支援才填 |

`SUPABASE_URL` 和資料庫金鑰由 Supabase 自動提供。

## 在自己電腦上測

需要 Node 24，不用安裝套件。在 `backend/edge` 裡執行：

```sh
npm test
npm run local
```

`npm run local` 開在 `http://127.0.0.1:8787/companion`，用假的模型回覆，不花錢。開另一個終端機送一句：

```sh
curl -N http://127.0.0.1:8787/companion/chat \
  -H "X-Device-Id: 11111111-2222-4333-8444-555555555555" \
  -d '{"request_id":"0e8f1c1e-1111-4222-8333-444455556666","messages":[{"role":"user","text":"hi"}],"memories":[],"local_risk":0,"in_crisis":false,"ask_company":false,"may_ask_mode":true}'
```

再送一次會得到 400，因為 `request_id` 用過了。

要接真的 OpenAI，先在終端機設好 `OPENAI_API_KEY` 和 `OPENAI_MODEL`，再用 `PROVIDER=openai` 啟動。金鑰不要寫進檔案，這個 repo 是公開的。

## 危機句測試

本機後端接上真的 OpenAI 之後執行：

```sh
npm run crisis-eval
```

它會送出 `docs/safety/crisis-60.json` 的 60 句，列出等級判太低的句子。`local_risk` 固定送 0，所以測的是沒有手機關鍵詞幫忙時的結果。後端用假模型時，它不會給通過。換模型、改系統提示、改審核門檻，都要重跑一次。

## 部署前多米要自己做的

1. 開一個 Supabase 專案。
2. 開 OpenAI API 金鑰，設每月花費上限，選好模型。
3. 查 Apple Developer 的 Team ID，組成 `APP_ID`。
4. 用真的金鑰跑危機句測試，看過漏掉的句子再決定能不能上。
5. 在 `backend/edge` 裡部署：

```sh
supabase link --project-ref <專案代號>
supabase db push
supabase secrets set --env-file <放在 repo 外面的檔案>
supabase functions deploy companion
```

`supabase/config.toml` 關掉了平台的 JWT 檢查，因為 App 沒有帳號，改由 App Attest 把關。

## 還沒驗證的

- 沒有金鑰，所以沒打過真的 OpenAI。請求格式照 2026-12-23 的官方文件寫，角色口氣、回覆速度、費用都還不知道。
- 內容審核的分數門檻（`lib/safety.ts`）是先抓的值，沒用中文句子校準過。
- SQL 沒有在 Postgres 上跑過，Edge Function 沒有在 Deno 或 Supabase 上跑過。測試都在 Node 24 跑。
- App Attest 的註冊驗證通過了 Apple 公布的範例。聊天請求的簽章只用自己產生的金鑰測過，還沒用真的 iPhone 試。

## 換模型廠商

在 `lib/provider.ts` 的 `LLMProvider` 和 `Moderator` 介面各寫一個實作，再到 `supabase/functions/companion/index.ts` 換掉。`scripts/local-server.mjs` 也要跟著改。
