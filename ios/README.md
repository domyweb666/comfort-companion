# 雲朵 iOS 版

從捏捏史萊姆的 iOS 版（nienie-slime，fun-v2.68，5ff4c12）複製過來，換上 `prototype/web` 那朵雲的長相。物理、觸覺、聲音、時機、材質預設的數字都沒動。

App 名稱「雲朵日記」（多米 2026-12-30 定的），Bundle ID `org.domyweb.comfortcompanion` 是暫定，改的地方在 `project.yml`。Bundle ID 不能用史萊姆那個，會上傳到史萊姆的 App 裡。

## 雲朵跟史萊姆差在哪

| 檔案 | 改了什麼 |
|---|---|
| `NieNie/Slime/CloudShape.swift` | 新檔案。靜止輪廓、鼓包、腮紅色、偽足換鼓包的倍數，數字跟網頁 `cloud.js` 一樣 |
| `NieNie/Slime/SlimeRig.swift` | 外形換成雲、鼓包綁粒子、偽足換成鼓包、選嘴形（搜「雲朵」） |
| `NieNie/Slime/JellySkin.metal`、`JellySkin.swift` | 雲朵那一段打光 |
| `NieNie/Slime/SlimeView.swift` | 嘴、腮紅、心情色混兩成 |
| `NieNie/Slime/FeelParams.swift` | 多一個角色 `cloud`：麻糬、種子 7 |
| `NieNie/App/SlimeController.swift`、`NieNie/UI/` | 打開就是雲朵，選角色那一排拿掉 |
| `NieNie/Slime/CareLayer.swift` | `enabled = false`：養成整層關著 |

計步和通知都拿掉了，App 不會跳通知或動作與健身的權限框。

## 雲端編譯

推到 `cloud-ios` 而且動到 `ios/`，GitHub Actions 會編譯兩次：模擬器版拿來截圖，實機版只確認編得過。截圖在那次執行的 Artifacts 裡，檔名 `cloud-shots`。沒有簽名，也不會上傳 TestFlight。

`check/CloudShapeCheck.swift` 也在雲端跑，比對 Swift 和網頁的輪廓數字。

截圖用的啟動參數只有開發版認得：`-cloudPose press`（按住）、`-cloudPose pull`（往上拉住）、`-cloudScene night`（夜晚）。

## 調手感

隱藏調整面板：長按左上角「雲朵日記」1.2 秒。手感調節台從那個面板裡打開（右下角的「調」2026-12-28 拿掉了）。

真機還沒試過：順不順、觸覺、聲音都要上手機才知道。
