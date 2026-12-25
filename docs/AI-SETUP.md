# 把雲朵接上真的 AI

程式都寫好了：後端在 `backend/edge/`，App 只差填一個網址。下面第 1 到 5 步要登入你的帳號、碰到金鑰和錢，得你自己做。做完跟 Claude 說「部署」，第 6 步之後它來跑。

金鑰不要貼到對話裡，也不要放進這個資料夾。這個 repo 是公開的。

## 1. OpenAI：開金鑰、設花費上限、選模型

打開 https://platform.openai.com ，用你的帳號登入。要先綁信用卡、儲值，API 才能用，這跟 ChatGPT 的月費是分開算的。

- 開一把 API key，名字取 `cloud-companion`。金鑰只顯示一次，先貼到記事本，第 4 步會用。
- 在帳單那一頁設每月花費上限。先設 10 美元，夠測試用，超過就自動停。
- 選一個模型，記下它的 API 名稱。建議先用官方價格頁上最新的 mini 那一級：每一則要送七千字左右的角色說明，大模型會貴很多，也比較慢。Claude 查到的價格都來自第三方網站，彼此對不上，所以名稱和價格以 https://openai.com/api/pricing 為準。

內容審核那一層用的是 OpenAI 的 moderation，不另外收費。

## 2. Supabase：開一個專案

打開 https://supabase.com ，註冊或登入，按 New project。

- 名字：`cloud-companion`
- 資料庫密碼：讓它自己產生，存起來，平常用不到
- 地區：選東京或新加坡，離台灣近
- 方案：免費的就夠

建好之後，網址列會是 `supabase.com/dashboard/project/<一串英文字>`，那一串就是專案代號，第 6 步要給 Claude。它不是金鑰，可以貼在對話裡。

## 3. Apple：幫這個 App 打開 App Attest

後端靠 App Attest 確認請求真的來自你的 App，不然別人拿到網址就能花你的錢。

打開 https://developer.apple.com/account/resources/identifiers/list ，點 `org.domyweb.comfortcompanion`，在功能清單裡勾 App Attest，按 Save。

這一步有沒有必要，Claude 沒辦法在模擬器上確認（模擬器沒有 App Attest），先勾起來最保險。

## 4. 做一個放金鑰的檔案

在桌面（或任何不在這個資料夾裡的地方）用記事本新增一個檔案，存成 `cloud-secrets.env`，內容三行：

```
OPENAI_API_KEY=第 1 步的金鑰
OPENAI_MODEL=第 1 步選的模型名稱
APP_ID=你的TeamID.org.domyweb.comfortcompanion
```

Team ID 是 https://developer.apple.com/account 會員資格那一頁的 10 個字，跟上傳 TestFlight 時用的同一個。等號兩邊不要有空格，也不要加引號。

## 5. 裝 Supabase 的工具並登入

在終端機跑這兩行。第二行會開瀏覽器請你按同意。

```powershell
npm install -g supabase
```

```powershell
supabase login
```

## 6. 跟 Claude 說「部署」

把專案代號和 `cloud-secrets.env` 放在哪裡告訴它。它會照這個順序做，中間停一次等你決定：

1. 在這台電腦上用你的金鑰跑三種危機句測試（聊天、日記、長日記），各 60 句。這會花到一點 OpenAI 的錢。
2. 把漏判的句子列給你看。**你看過、說可以，它才往下。**
3. 把後端部署到 Supabase：建資料表、存金鑰、上架 function。
4. 把後端網址填進 `ios/project.yml`，推上去編譯。
5. 你說「上傳」，它才傳新版到 TestFlight。

## 接上之後要看的

- 每一則花多少錢、等幾秒才開始回。
- 牠的口氣對不對。用你自己會說的 20 句話試。
- `docs/TEST-LIST.md` 最後那一段「接上真的 AI 才測得到」的步驟。
- 每台手機每天 50 則，超過牠會說明天再聊。要改跟 Claude 說。

## 上架前還要補的

App Store Connect 的「App 隱私」要照實填：日記和聊天的字會送到 OpenAI。TestFlight 內部測試不用填，公開上架才要。
