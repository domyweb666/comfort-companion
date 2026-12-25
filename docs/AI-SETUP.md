# 把雲朵接上真的 AI

真的伺服器不在這個資料夾，在 `E:\app-servers` 的 `apps/cloud-companion`，跑在 Cloudflare 上，網址是 `https://cloud-companion.domyweb.org`。上線的步驟寫在那邊的 `docs/上線步驟.md`。

這個資料夾的 `backend/edge/` 是它的來源，現在只拿來在本機測試，不部署。

金鑰不要貼到對話裡，也不要放進這個資料夾。這個 repo 是公開的。

## 12-25 定下來的

- 回話用 Anthropic 的 Claude Sonnet 5.6，不用 OpenAI。金鑰就是你存在 Cloudflare 後台的 `ANTHROPIC_API_KEY`。
- 原本靠 OpenAI 內容審核的那一層不補。判斷危險只剩兩層：手機上的關鍵詞，和 Claude 自己的判斷。危機時牠的回覆也不會再有另一個模型先審過。

## 伺服器那邊還缺的

1. 程式改成 Anthropic 版之後，還沒部署。
2. 資料庫是空的，還沒建表。
3. 危機句測試（60 句，聊天和兩種日記）要對著部署好的伺服器跑。多米看過漏判的句子才能開放給別人。少了審核那一層，這次的結果要看得比之前仔細。
4. 在 Cloudflare 後台手動改的變數，下次部署會被 `wrangler.jsonc` 蓋掉。要改就改那個檔案。

## App 這邊

- 連伺服器的程式（`ios/NieNie/Companion/EdgeBackend.swift`）12-25 照 app-servers 的 `docs/手機要接的.md` 改好了，還沒在真機上對著伺服器試過。
- 同意頁和「你的資料去哪裡」12-25 改成寫 Anthropic，同意版本從 3 加到 4。
- `ios/project.yml` 的 `CompanionBackendURL` 12-25 晚上填了 `https://cloud-companion.domyweb.org/v1`。之後打包的版本在真手機上會連真的 AI；模擬器沒有 App Attest，一律是固定回覆。
- Apple 那邊的 App ID（`org.domyweb.comfortcompanion`）要勾 App Attest。當初登記時沒勾任何功能，不勾能不能過沒試過。

## 接上之後要看的

- 每一則花多少錢、等幾秒才開始回。
- 牠的口氣對不對。用你自己會說的 20 句話試。
- `docs/TEST-LIST.md` 最後那一段「接上真的 AI 才測得到」的步驟。

## 上架前還要補的

App Store Connect 的「App 隱私」要照實填：日記和聊天的字會送到 Anthropic。TestFlight 內部測試不用填，公開上架才要。
