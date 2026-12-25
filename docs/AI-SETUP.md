# 把雲朵接上真的 AI

真的伺服器不在這個資料夾，在 `E:\\app-servers` 的 `apps/cloud-companion`，跑在 Cloudflare 上，網址是 `https://cloud-companion.domyweb.org`。上線的步驟寫在那邊的 `docs/上線步驟.md`。

這個資料夾的 `backend/edge/` 是它的來源，現在只拿來在本機測試，不部署。

金鑰不要貼到對話裡，也不要放進這個資料夾。這個 repo 是公開的。

## 伺服器那邊還缺的（2026-12-25 看到的）

1. 金鑰的名字。Cloudflare 後台現在存的是 `ANTHROPIC_API_KEY`，這台用的是 OpenAI，要的名字是 `OPENAI_API_KEY`。別的 App 用 Anthropic，只有小雲朵用 OpenAI，因為危機那一層靠 OpenAI 的內容審核。
2. `OPENAI_MODEL` 是空的，空著整台會回 502。准用的模型和價格在 app-servers 的 `apps/cloud-companion/README.md`，那邊建議從 `gpt-6.1-terra` 開始。
3. 資料庫是空的，還沒建表。
4. 危機句測試（60 句，聊天和兩種日記）還沒改成能打這台。選好模型之後一定要跑，多米看過漏判的句子才能開放。
5. 在 Cloudflare 後台手動改的變數，下次部署會被 `wrangler.jsonc` 蓋掉。要改就改那個檔案。

## App 這邊

- 連伺服器的程式（`ios/NieNie/Companion/EdgeBackend.swift`）12-25 照 app-servers 的 `docs/手機要接的.md` 改好了，還沒在真機上對著伺服器試過。
- `ios/project.yml` 的 `CompanionBackendURL` 還是空的，所以現在裝到的都是試用版。伺服器好了之後填 `https://cloud-companion.domyweb.org/v1`，再上傳一版。
- Apple 那邊的 App ID（`org.domyweb.comfortcompanion`）要勾 App Attest。當初登記時沒勾任何功能，不勾能不能過沒試過。

## 接上之後要看的

- 每一則花多少錢、等幾秒才開始回。
- 牠的口氣對不對。用你自己會說的 20 句話試。
- `docs/TEST-LIST.md` 最後那一段「接上真的 AI 才測得到」的步驟。

## 上架前還要補的

App Store Connect 的「App 隱私」要照實填：日記和聊天的字會送到 OpenAI。TestFlight 內部測試不用填，公開上架才要。
