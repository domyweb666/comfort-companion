# 把雲朵裝到手機上（TestFlight）

上傳的流程寫好了。下面第 1 到 3 步要登入你的帳號或碰到金鑰，得你自己做。做完跟 Claude 說「上傳」，第 4 步它來跑。

這裡只用 TestFlight 的內部測試，不公開，也不用等蘋果審核。

## 1. 登記 Bundle ID

打開 https://developer.apple.com/account/resources/identifiers/list ，按加號，選 App IDs，再選 App。

- Description：Comfort Companion
- Bundle ID 選 Explicit，填 `org.domyweb.comfortcompanion`
- 下面的功能都不用勾

這個 ID 傳過一次就不能改了，使用者看不到它。

## 2. 建 App

打開 https://appstoreconnect.apple.com/apps ，按加號，選「新的 App」。

- 平台：iOS
- 名稱：裡面要有「雲朵」兩個字，例如「雲朵 陪你說說話」。被別人用掉就在後面換幾個字。正式名字還沒定沒關係，上架前可以改。上傳時會檢查這兩個字，因為捏捏那次把 build 傳進茄記，就是沒檢查名字。
- 主要語言：繁體中文
- Bundle ID：選剛剛登記的那一個
- SKU：`comfortcompanion`
- 使用者存取權限：完整

## 3. 設四個 secret

打開 https://github.com/domyweb666/comfort-companion/settings/secrets/actions ，按 New repository secret，一個一個加。四個值跟捏捏史萊姆用的一樣，但 GitHub 存進去就看不到了，要從原本的地方再拿一次。

| 名稱 | 去哪裡拿 |
| --- | --- |
| `APPLE_TEAM_ID` | https://developer.apple.com/account 的會員資格，10 個字 |
| `ASC_ISSUER_ID` | App Store Connect 的「使用者與存取權限」，「整合」，「App Store Connect API」，「團隊金鑰」上面那一串，36 個字 |
| `ASC_KEY_ID` | 同一頁，金鑰那一列，10 個字 |
| `ASC_PRIVATE_KEY` | 那把金鑰的 `.p8` 檔，用記事本打開，全部貼進去，BEGIN 和 END 那兩行也要 |

`.p8` 只能下載一次。找不到捏捏那時候的檔案，就在同一頁新增一把團隊金鑰，存取權限選「管理」。新的這把有自己的 Key ID，要跟它的 `.p8` 一起用。舊的先不要撤銷，捏捏還在用。

金鑰不要貼到對話裡，也不要放進這個資料夾。

## 4. 上傳

跟 Claude 說「上傳」。它會推一個 `testflight-1` 這樣的標籤，開始打包、簽名、上傳。哪個值貼錯，紀錄裡會寫是哪一個。

## 5. 裝到手機

傳完等蘋果處理，好了會寄信給你。到 App Store Connect 打開雲朵，點 TestFlight，在「內部測試」加一個群組，把你自己加進去。手機裝蘋果的 TestFlight App，用同一個 Apple 帳號登入，就看得到雲朵。

裝好以後照 `docs/TEST-LIST.md` 從手感開始測。這一版還沒接 AI，回覆是固定的幾句。
