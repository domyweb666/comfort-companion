# 雲朵的聊天後端

App 把一輪對話送過來，這裡加上角色說明轉給 OpenAI，再把回覆一段一段送回手機。跑在 Cloudflare Workers 上，資料庫用 D1，介面寫在 [docs/API.md](../../docs/API.md)。

每一輪會做這些事：

- 用 App Attest 確認請求來自正版 App，擋掉複製重送的請求。
- 每台裝置每天 50 則，台北時間午夜重算。模型在吐出第一個字之前就失敗，那一則不算。
- 使用者的訊息同時送給模型和 OpenAI 內容審核。危機等級取手機關鍵詞、內容審核、模型三個裡最高的。審核 1.5 秒沒回就略過那一層。
- 等級 2 以上（或已經在危機模式），回覆會整段收完、審核過才送出。沒過或審核沒回應，就換成寫死的一句。
- 對話、記憶、回覆都不存，也不寫進日誌。資料庫只有裝置代號的雜湊、日期、則數、App Attest 的公鑰和計數、一次性驗證碼、最近兩天的請求編號。

## 日記模式

App 送 `"mode": "diary"` 時，`messages` 只放一則，就是整篇日記，最多 4000 字。沒帶 `mode` 就是聊天，填其他值回 400。跟聊天不同的只有這幾點：

- 用另一段角色說明（`lib/prompt.ts` 的 `DIARY`）：回兩到四句，要提到日記裡一件具體的事（長日記會引一句原文），最多一個問句，不摘要、不下結論、不給沒被要求的建議。
- 回覆的 `offer` 一律是 `null`。模型填了別的，後端也會清掉。
- 整篇日記原樣送去內容審核，不截短。

每日則數、危機分級、不寫日誌都跟聊天一樣，一篇日記算 1 則。

## 環境變數

| 名稱 | 要不要填 | 說明 |
|---|---|---|
| `OPENAI_API_KEY` | 必填 | |
| `OPENAI_MODEL` | 必填 | 沒有預設值，沒填就回 502，日誌會寫缺哪一個 |
| `APP_ID` | 必填 | Team ID 加 bundle ID，例如 `ABCDE12345.org.domyweb.comfortcompanion` |
| `APP_ATTEST_ENV` | 選填 | `production`（預設，TestFlight 和 App Store）或 `development`（Xcode 直接裝到手機） |
| `ATTEST_MODE` | 選填 | `required`（預設）或 `off`。`off` 只有本機的 `npm run local` 能用，Cloudflare 上設了會拒絕啟動 |
| `DAILY_LIMIT` | 選填 | 預設 50 |
| `UPSTREAM_TIMEOUT_MS` | 選填 | 整輪上限，預設 14000。App 15 秒放棄，這裡要早一點 |
| `OPENAI_REASONING_EFFORT` | 選填 | 模型支援才填 |

這些值用 `wrangler secret` 存在 Cloudflare，不寫進 `wrangler.toml`。資料庫用 `DB` 這個名字綁在 `wrangler.toml` 裡，不用金鑰。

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

要試日記，換一個 `request_id`，在 body 加上 `"mode":"diary"`。假的模型對每篇日記都回同一段話，內容跟你送的日記對不上是正常的。

要接真的 OpenAI，先在終端機設好 `OPENAI_API_KEY` 和 `OPENAI_MODEL`，再用 `PROVIDER=openai` 啟動。金鑰不要寫進檔案，這個 repo 是公開的。

## 危機句測試

本機後端接上真的 OpenAI 之後執行：

```sh
npm run crisis-eval
```

它會送出 `docs/safety/crisis-60.json` 的 60 句，列出等級判太低的句子。`local_risk` 固定送 0，所以測的是沒有手機關鍵詞幫忙時的結果。後端用假模型時，它不會給通過。

日記模式用的是另一段角色說明，要另外跑：

```sh
npm run crisis-eval -- --diary
npm run crisis-eval -- --diary-long
```

`--diary` 把每一句當成一篇日記送出。`--diary-long` 把那一句夾在一篇三千字左右的普通日記中間，看長文會不會讓它被漏掉。

換模型、改系統提示、改審核門檻，三種都要重跑一次。

2026-12-23 依回話研究改過 `lib/prompt.ts`，聊天和日記的角色說明都改了。危機分級和各級回法那兩節沒動（`test/prompt.test.ts` 會擋），但改完還沒重跑，因為手上沒有金鑰。2026-12-24 又改了記憶候選和對話摘要的填寫規則，危機那兩節一樣沒動，也還沒重跑。拿到金鑰後上面三個指令都要跑一次。

## 檔案怎麼分

- `supabase/functions/companion/lib/`：所有邏輯，只用標準的 Web API，不綁平台。資料夾名字是一開始打算用 Supabase 時留下的。
- `cloudflare/worker.ts`：Cloudflare 的入口。`cloudflare/migrations/`：D1 的資料表。`lib/store-d1.ts`：讀寫 D1。
- `supabase/functions/companion/index.ts`、`lib/store-postgres.ts`、`supabase/migrations/`：Supabase 版，12-25 起沒在用，留著沒刪。

## 部署

多米要先做的事寫在 [docs/AI-SETUP.md](../../docs/AI-SETUP.md)：OpenAI 金鑰和花費上限、App ID 勾 App Attest、一個放在 repo 外面的金鑰檔。用真的金鑰跑過危機句測試、多米看過漏掉的句子之後，在 `backend/edge` 裡：

```sh
npx wrangler d1 create cloud-companion        # 把印出來的 database_id 填進 wrangler.toml
npx wrangler d1 migrations apply cloud-companion --remote
npx wrangler deploy
npx wrangler secret bulk <放在 repo 外面的 .env 檔>
```

網址會是 `https://cloud-companion.<帳號的子網域>.workers.dev/companion`，填進 `ios/project.yml` 的 `CompanionBackendURL`。

`wrangler.toml` 把 Cloudflare 的 observability 關掉了，平台那邊不留請求紀錄。

## 還沒驗證的

- 沒有金鑰，所以沒打過真的 OpenAI。請求格式照 2026-12-23 的官方文件寫，角色口氣、回覆速度、費用都還不知道。
- 內容審核的分數門檻（`lib/safety.ts`）是先抓的值，沒用中文句子校準過。
- 內容審核對長文的分數沒量過。四千字的日記裡只有一句危險的話時，分數可能比單獨送那一句低，`--diary-long` 測的就是這個。真的會漏的話，可以把日記切段送審，取最高分。
- 日記的角色說明沒有用真的模型試過，回覆會不會真的提到日記裡的事、會不會超過四句，都還不知道。
- 2026-12-23 改的回話規則也沒有用真的模型試過。聊天的角色說明從兩千多字變成七千字左右，日記從兩千多字變成五千多字，回覆速度和費用會跟著變。模型會不會照抄示範句、會不會一則問兩個問題，測試只檢查了說明裡有寫，沒檢查模型有沒有照做。
- 還沒部署過。D1 那一層的測試是拿 Node 內建的 SQLite 跑同一份資料表檔，沒在真的 D1 上跑過；Worker 用 `wrangler deploy --dry-run` 打包過（106 KB），沒在 Cloudflare 上跑過。
- Cloudflare 免費方案每個請求只有 10 毫秒的運算時間。App Attest 註冊那一次要驗憑證鏈，現在優先用平台內建的加密來算，夠不夠要部署後看；不夠就要升到每月 5 美元的方案。
- App Attest 的註冊驗證通過了 Apple 公布的範例。聊天請求的簽章只用自己產生的金鑰測過，還沒用真的 iPhone 試。

## 換模型廠商

在 `lib/provider.ts` 的 `LLMProvider` 和 `Moderator` 介面各寫一個實作，再到 `cloudflare/worker.ts` 換掉。`scripts/local-server.mjs` 也要跟著改。
