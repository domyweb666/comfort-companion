# 給 Claude Code 的交接：情感陪伴 app（雲朵外觀）

> 交接日期：2026-12-22。目前進度見下一節。
> 完整規格在 `docs/SPEC.md`（從 Claude Doc「史萊姆情感陪伴 App 規格（改寫版）」匯出）。規格跟這份交接衝突時，以多米最新的話為準，其次是這份交接。

## 目前進度（2026-12-23，分支 `cloud-ios`）

- 雲朵外觀：網頁版（`prototype/web/`，多米看過說可以）和 iPhone 版（`ios/`）都做好。底是 nienie-slime `fun-v2.68` 的 `5ff4c12`，複製過來改，捏捏那邊沒動，也還沒拆 `SlimeKit`。
- 手感數字沒有改。養成（餓、髒、生病）、通知、計步在 iPhone 版拿掉。
- 雲端編譯與模擬器截圖：run 51229065240 通過（推 `cloud-ios` 且動到 `ios/` 就會跑，截圖在 artifact `cloud-shots`）。`ios.yml` 沒有簽名和 TestFlight 步驟。
- App 名稱「雲朵」、Bundle ID `org.domyweb.comfortcompanion` 都是暫用。
- 沒驗過：真機的手感、流暢度、觸覺、聲音。亂捏 6 顆種子，雲朵抖動平均 1.86、原本那團 0.74，樣本太少，要再量。
- 沒做：聲音調乾、`maxPull` 盲比、拆 SlimeKit。
- 上 TestFlight 前要有：多米在 App Store Connect 建好這個 App、這個 repo 設好四個 secret（名稱同捏捏）、把捏捏 `ios.yml` 的 testflight job 搬過來。
- 捏捏也有同一個繪圖問題：Metal 皮上面多疊一層平塗凹痕貼圖（`SlimeView.swift`，這裡用 `flatMarks` 修掉），捏捏還沒修。
- 這個 repo 2026-12-23 起是公開的，不要提交任何金鑰或個人資料。

### P0 的聊天、安全、記憶、後端（2026-12-23）

**接手先做這個**（2026-12-23 19:15 寫）

App 的程式都寫完推上 `cloud-ios` 了，但 **iPhone 版一次都沒編譯過，畫面也沒有人看過**。run 51242591617、51255176025、51292418715 的截圖工作都沒排到就被取消，最久等了 3 小時 31 分。

**排不到的原因（2026-12-23 20:30 查到，之前寫的「arm64 機器沒容量」是錯的）**：GitHub 一個帳號同時只能跑 5 個 macOS 工作，`domyweb666` 底下的 Cabbage-Bookkeeping、Radish-Travel、buzz-wire 同一天也在推，名額一直是滿的。換 Intel 機器沒有用，算的是同一個名額。查法：對這幾個 repo 跑 `gh run list -R domyweb666/<repo>`，數 `in_progress` 的 macOS 工作。這一輪開了 3 個 macOS 工作，下次要推 `ios.yml` 時併成 1 個（模擬器編譯、截圖、Release 編譯放同一個工作，跑 `macos-26`），少佔兩個名額。

**排隊時先人工審過一遍（2026-12-23）**：兩個子代理各自逐行讀完 `Companion/` 九個檔、`Chat/` 兩個檔、`UI/ContentView.swift`、`App/NieNieApp.swift`，對過型別定義和 Apple API 簽名，沒有找到確定會編不過的地方。有四處靠型別推斷才會過，編譯器真的報錯時先看這裡：
- `UI/ContentView.swift:146`、`:150`：`CGFloat` 乘 `Double`（`drawerTop`、`sillAt` 在 `:138`）。改法：`:138` 宣告成 `CGFloat`。
- `Chat/CompanionViews.swift:42`：三元運算一邊 `nil` 一邊閉包。改法：閉包包成 `Optional({ ... })`。
- `Companion/CompanionModel.swift:159`：`.init(...)` 要穿過三元運算推型別。改法：寫明 `ChatRequest.Memory(...)`。
- `Companion/EdgeBackend.swift:103`：三元兩邊是不同的錯誤型別。改法：拆成 `if`／`else`。

這四處沒有先改，因為推 `ios/` 會把排隊中的那一輪踢掉重排。

1. 看 run 51317770829（commit `00b6492`，三個工作：`macos-15-intel` 截圖、`macos-15-intel` Release、`macos-26` 截圖）。指令：`gh run view 51317770829 --json jobs`。
2. 沒排到或被取消：`gh run rerun 51317770829 --failed` 重送（這個流程檔不在 `main`，`gh workflow run` 不能用）。推送會動到 `ios/`（`ios/check/` 除外）或 `ios.yml` 時，會把排隊中的那一輪踢掉，所以小修先存著一起推。
3. 編譯錯：第一次編譯，預期會有。新寫的 SwiftUI、SwiftData、DeviceCheck 都沒有編譯器看過：`Companion/CompanionModel.swift`、`CompanionStore.swift`、`EdgeBackend.swift`、`Chat/` 兩個檔、`UI/ContentView.swift`、`App/NieNieApp.swift`。
4. 編過之後下載截圖：`gh run download <run> -n cloud-shots-macos-15-intel`，每張親眼看。要確認的：
   - 抽屜拉起來時雲朵完整露出來，沒被抽屜或上方按鈕擋住（位置數字在 `ContentView` 的 `drawerTop`、`sillAt`，是照舊截圖估的）
   - 收起時下面兩排按鈕沒有壓到窗台
   - `level2`、`crisis`、`crisisoffline` 有專線卡片；`crisis` 第一句是寫死的開頭
   - `breathe` 三張看得出大小變化；`sad` 有靠過來和淡藍色
   - `consent`、`intro`、`settings`、`memorypage`、`timeout` 的字沒被切掉
   - Intel 機器的模擬器畫 Metal 可能不正常。雲朵畫壞時，先跟 `macos-26` 的截圖比，再決定是不是程式的問題
   - 鍵盤開著的畫面沒有截圖，要另外補或留給真機
5. 看完把這一段改成結果，再請多米照 `docs/TEST-LIST.md` 測。

**等多米的**：正式名字、年齡分級、收費；OpenAI 金鑰和模型、Supabase 專案；App Store Connect 的 App 和四個 secret。部署後端、上 TestFlight 都要先問他。

**已經過的**

- 聊天邏輯 526 項、後端 41 項測試。在 `checks.yml`，跑 Linux，幾分鐘有結果（run 51293211249）。
- 手感：同一顆種子、同一組假手指，跟 `9b89d7c` 比 400 行，一字不差。比對時關掉 `rubVary`，因為它用沒固定種子的亂數（`SlimeRig` 的 `rubvS`）：開著時從放手那一刻開始不同，關掉就完全一樣。`rubVary` 開著的情況沒有比過。
- 一起呼吸：身體寬多 14%、高多 16%。

**其他要知道的**

- **App 預設接假後端**（固定回覆，不連網路）。要接真的：把網址填進 `ios/project.yml` 的 `CompanionBackendURL`。介面約定在 `docs/API.md`，App 和後端都照它。
- 邏輯在 `ios/NieNie/Companion/`，畫面在 `ios/NieNie/Chat/`。身體接點只有 `SlimeRig` 的 `mind` 和 `mindStep`；`CompanionMind` 沒在演時每個倍數都是 1。
- 危機固定句和專線只寫在 `Companion/CrisisText.swift`。60 句在 `docs/safety/crisis-60.json`。只看手機關鍵詞抓到危機 20 句裡的 17 句，口語會多問 3 句；完整三層要有金鑰才能測（`backend/edge` 的 `npm run crisis-eval`）。
- 1995 的「24 小時」只在中研院的整理頁看到，生命線總會網站沒寫。上架前打電話確認一次。
- 後端在 `backend/edge/`，還沒部署、沒接過真的 OpenAI、SQL 沒在 Postgres 跑過。部署前的事寫在它的 README。
- 沒有照規格做的：設定裡的「互動靈敏度」（會動到手感數字）；聊天時雲朵往上移，大小沒縮。
- App Attest 只能在真機驗，模擬器沒有。上架前要在 Apple Developer 確認這個 App ID 有開 App Attest。
- 多米親手測的清單：`docs/TEST-LIST.md`。
- 截圖用啟動參數 `-cloudDemo 名字`，名字在 `CompanionModel.demo`。

## 先讀這段

- 用繁體中文跟多米溝通。
- 多米的工作方式：一次把功能做完、做到位，再整體交給他測；不要每做一小步就停下來問。同一時間只做一個 app。做完送 TestFlight，回報 build 號。
- 多米用 Windows、沒有 Mac：iOS 建置全靠 GitHub Actions 的 macOS runner，照捏捏史萊姆 repo 的流程做。
- 開工前先讀 `docs/SPEC.md`，再讀捏捏史萊姆 repo 的 README、`CLAUDE.md`、`docs/handoff/HANDOFF.md`、`.vibe/`、`.uiux/04-手感/`。

## 這是什麼

一款 iOS 情感陪伴 app：一隻會聽你說話的雲朵。可以捏牠，也可以跟牠說說話；牠不追著問你今天好不好，你想說的時候牠在。
角色的身體、物理、大腦、聲音、觸覺全部沿用多米的另一個 app「捏捏史萊姆」（repo `domyweb666/nienie-slime`），只把外觀換成雲朵，再加上 AI 文字聊天與安全流程。

## 已經定案的

| 項目 | 決定 | 日期 |
|---|---|---|
| 外觀 | **雲朵外觀**（規格「角色」一節最後的「雲朵外觀」） | 2026-12-21 多米 |
| 角色引擎 | 沿用捏捏的 2D 形狀匹配軟體（SwiftUI + Metal），不用 RealityKit、不做 3D | 規格建議，多米沒有反對 |
| 手感 | 手感數字一個都不改；雲朵版預設材質用麻糬（捏捏既有材質） | 規格 |

雲朵外觀要改的四件事（細節見 `docs/SPEC.md`）：
1. 形狀匹配的「原形」換成雲朵輪廓：上緣三到五個大小不同的圓鼓包、下緣圓滑偏平；捏完、拉完都彈回雲朵形。
2. 主色奶油白 `#F7F6F2`、陰影淡藍灰 `#D9DCE8`；心情色只在身體裡淡淡暈開（10% 到 20%）。
3. 描邊改細或拿掉；平塗陰影改柔和漸層；關掉果凍那幾層（折射、聚光、氣泡、第二高光）。
4. 兩顆豆豆眼加淡腮紅 `#F2C9C8` 和一條小嘴（五種嘴形：平、微笑、小圓、小波浪、閉著的弧），跟眼睛一樣用周圍粒子定位。

順手要做：偽足改成「鼓包鼓大再縮回」；聲音用偏乾的一端；拉伸上限 `maxPull` 準備 7 對 3～4 的盲比（預設先不動）。

## 還沒定的（不要替多米決定）

1. 做成新 app，還是把聊天併進捏捏史萊姆（規格建議新 app；這個 repo 就是照新 app 開的）。
2. 名字（蔬菜系列）：候選 秋葵、山藥、地瓜、南瓜。`comfort-companion` 只是暫用的 repo 名。
3. 年齡分級：規格建議 v1 先 18+、只上架台灣。
4. 收費：每日免費則數、訂閱價格。

## 從捏捏史萊姆搬什麼

- 最新 app 程式在 `domyweb666/nienie-slime` 的 `fun-v2.68` 分支（`main` 停在 11/09）。先 `git fetch --all` 確認哪個分支最新。
- 要拆成可共用模組 `SlimeKit` 的檔案（都在 `ios/NieNie/` 下）：
  - `Slime/SlimeRig.swift`（物理、表演、大腦接身體）
  - `Slime/SlimeBrain.swift`（需求、心情、記地方）
  - `Slime/FeelParams.swift`（手感參數）
  - `Slime/SlimeCanvas.swift`、`Slime/JellySkin.swift`、`Slime/SlimeView.swift`（畫法，雲朵外觀主要改這裡）
  - `Slime/SceneArt.swift`、`Slime/WindowScene.swift`、`Slime/SlimeFuzz.swift`（窗台場景、亂捏測試）
  - `Feedback/SlimeHaptics.swift`、`Feedback/SlimeAudio.swift`
  - 調節台：`UI/FeelDesk.swift`、`UI/FeelDeskModel.swift`、`UI/TunePanel.swift`
- 建置與檢查沿用：`.github/workflows/ios.yml`（macos-26、xcodegen、手動勾選送 TestFlight）、`ios/project.yml`、`tools/swift-linux-check/`（Linux 型別檢查 harness）。
- 規則：拆模組時捏捏的手感不能變。拆完先跑捏捏既有的網頁 selftest、亂捏測試、Linux 型別檢查，數字跟拆之前一樣才往下。

## P0（第一版 TestFlight）

照 `docs/SPEC.md` 的「MVP 範圍」與「開發順序」：
1. 拆 SlimeKit；2. 新 app 殼（窗台＋雲朵＋全部手感）先送一版空殼確認 TestFlight 通；3. 後端轉送（Supabase Edge Function，存金鑰、限流、平行呼叫內容審核介面、App Attest，不寫內容日誌）；4. 聊天抽屜、串流、每輪結構化回傳、五個新表演（聆聽、想一下、靠過來、一起安靜、為你開心）、等待時的前兆；5. 安全：三層危機偵測、危機模式、台灣專線卡片（1925、1995、1980、119／110）、送資料給 AI 前的同意頁；6. 簡化記憶與本機儲存（SwiftData、30 天自動刪、一鍵刪除）；7. 一起呼吸。

## 紅線

- AI 金鑰只放在後端，app 裡沒有任何金鑰。
- 不做浪漫或戀愛關係；牠永遠說自己是 AI。
- 對外文案不寫療效（紓壓、治療、降低焦慮）。
- 不數連續天數、不推播「牠想你了」、不用罪惡感留人。
- 危機回覆的開頭用寫死、檢查過的句子，不讓 AI 自由發揮；60 句危機測試集放 repo，每次改提示或換模型都要跑。
