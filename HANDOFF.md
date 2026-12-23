# 給 Claude Code 的交接：情感陪伴 app（雲朵外觀）

> 交接日期：2026-12-22。目前進度見下一節。
> 完整規格在 `docs/SPEC.md`（從 Claude Doc「史萊姆情感陪伴 App 規格（改寫版）」匯出）。規格跟這份交接衝突時，以多米最新的話為準，其次是這份交接。

## 目前進度（2026-12-23 深夜，分支 `cloud-ios`）

- 12-23 這天在 `diary` 分支加了寫日記、Face ID 鎖、「剛剛有被聽懂嗎？」，後端的提示詞照一份回話研究改過。做了什麼、什麼沒驗、下一步，都在下面「日記、上鎖、回話規則」那一節。
- `diary` 分支已經併進 `cloud-ios` 並推上去（`5846a05`）。這批 Swift（聊天那批加日記那批）到現在還沒有任何一次被 Xcode 編過。
- 雲朵外觀：網頁版（`prototype/web/`，多米看過說可以）和 iPhone 版（`ios/`）都做好。底是 nienie-slime `fun-v2.68` 的 `5ff4c12`，複製過來改，捏捏那邊沒動，也還沒拆 `SlimeKit`。
- 手感數字沒有改。養成（餓、髒、生病）、通知、計步在 iPhone 版拿掉。
- 雲端編譯與模擬器截圖：run 51229065240 通過（推 `cloud-ios` 且動到 `ios/` 就會跑，截圖在 artifact `cloud-shots`）。`ios.yml` 沒有簽名和 TestFlight 步驟。現在的 `ios.yml` 排兩個工作，`macos-26`（模擬器編譯、截圖、Release 編譯，截圖 artifact `cloud-shots`）和 `macos-15-intel`（只有模擬器編譯和截圖，artifact `cloud-shots-intel`）。
- App 名稱「雲朵」、Bundle ID `org.domyweb.comfortcompanion` 都是暫用。
- 沒驗過：真機的手感、流暢度、觸覺、聲音。亂捏 6 顆種子，雲朵抖動平均 1.86、原本那團 0.74，樣本太少，要再量。
- 沒做：聲音調乾、`maxPull` 盲比、拆 SlimeKit。
- 上 TestFlight 前要有：多米在 App Store Connect 建好這個 App、這個 repo 設好四個 secret（名稱同捏捏）、把捏捏 `ios.yml` 的 testflight job 搬過來。
- 捏捏也有同一個繪圖問題：Metal 皮上面多疊一層平塗凹痕貼圖（`SlimeView.swift`，這裡用 `flatMarks` 修掉），捏捏還沒修。
- 這個 repo 2026-12-23 起是公開的，不要提交任何金鑰或個人資料。

### P0 的聊天、安全、記憶、後端（2026-12-23）

**接手先做這個**（2026-12-23 22:40 寫）

聊天、安全、記憶、日記、上鎖的程式都推上 `cloud-ios` 了，但 **iPhone 版一次都沒編過，畫面也沒有人看過**。

**機器為什麼排不到**：兩個原因都有。一是 GitHub 一個帳號同時只能跑 5 個 macOS 工作，`domyweb666` 底下的 Cabbage-Bookkeeping、Radish-Travel、buzz-wire、shuji 同一天也在推；二是 macOS 機器本身不夠，12-23 晚上全帳號只有 1 個 macOS 工作在跑，還是有 6 個在排，而且不是先來先跑。那些 repo 的工作是別的對話在用的，不要去取消（Radish-Travel 同一個 commit 的 5 輪是帶不同參數的 5 批 UI 測試，不是重複）。

**第一輪的結果**：run 51317770829 等了 2 小時 46 分才排到 `macos-15-intel`，編譯失敗，原因是那台的 Xcode 26.3 沒裝 Metal 工具（`cannot execute tool 'metal' due to missing Metal Toolchain`），`.metal` 檔編不了。紀錄裡沒有任何 Swift 的錯誤，但這不代表 Swift 編得過。現在的 `ios.yml` 會在缺的時候自己跑 `xcodebuild -downloadComponent MetalToolchain`。

**人工審過兩次**：聊天那批兩個子代理逐行讀過，日記那批另一個子代理逐行讀過，都沒找到確定會編不過的地方，靠型別推斷的幾處已經改成寫明。還留著、報錯時先看的：`Companion/CompanionModel.swift:119`（三元運算裡包閉包再比 `== true`）、`:34`、`:44`（屬性初始值呼叫 `@MainActor` 的 static）。

1. 看 run 51355473820（commit `5846a05`，兩個工作）。指令：`gh run view 51355473820 -R domyweb666/comfort-companion --json jobs`。失敗的紀錄用 `gh api repos/domyweb666/comfort-companion/actions/jobs/<job id>/logs` 抓，grep `error:`。
2. 沒排到或被取消：`gh run rerun 51355473820 --failed` 重送（這個流程檔不在 `main`，`gh workflow run` 不能用）。推送會動到 `ios/`（`ios/check/` 除外）或 `ios.yml` 時，會把排隊中的那一輪踢掉，所以小修先存著一起推。只想跑 Linux 檢查就推 `diary` 分支，`checks.yml` 在那個分支也會跑，不會動到 iOS 的排隊。
3. 編譯錯：第一次編譯，預期會有。新寫的 SwiftUI、SwiftData、DeviceCheck 都沒有編譯器看過：`Companion/CompanionModel.swift`、`CompanionStore.swift`、`EdgeBackend.swift`、`Chat/` 兩個檔、`UI/ContentView.swift`、`App/NieNieApp.swift`。
4. 編過之後下載截圖：`gh run download <run> -n cloud-shots`，每張親眼看。`cloud-shots` 是 `ios.yml` 併成一個工作之後的名稱；還是三個工作的舊 run，artifact 叫 `cloud-shots-macos-15-intel` 和 `cloud-shots-macos-26`。要確認的：
   - 抽屜拉起來時雲朵完整露出來，沒被抽屜或上方按鈕擋住（位置數字在 `ContentView` 的 `drawerTop`、`sillAt`，是照舊截圖估的）
   - 收起時下面兩排按鈕沒有壓到窗台
   - 收起時下排現在是三顆：「跟牠說說話…」「寫日記」「一起呼吸」。三顆的字排不下時，「寫日記」會換成一個鉛筆圖示，這是寫好的行為
   - `level2`、`crisis`、`crisisoffline` 有專線卡片；`crisis` 第一句是寫死的開頭
   - `breathe` 三張看得出大小變化；`sad` 有靠過來和淡藍色
   - `consent`、`intro`、`settings`、`memorypage`、`timeout` 的字沒被切掉。`consent` 多了日記那一句；`settings` 的「聊天和日記」那一段多了「日記本」。「用 Face ID 鎖住聊天和日記」的開關和「有被聽懂：有 0、不太有 0、略過 0」那一行在「隱私和說明」，位置比較下面，這張截圖可能拍不到
   - `diary`：寫日記頁是 sheet，上面留一小條。標題是當天日期（像「12 月 23 日 週三」），輸入框裡有兩段草稿，「收起來就好」「給牠看」並排沒被切，下面有「不留，丟掉」。模擬器是新裝的，所以這張也會有第一次那行小字
   - `diaryfirst`：輸入框是空的，看得到淡色的「今天發生了什麼？你感覺到什麼？腦中冒出什麼話？」，上面有小字「寫完當下可能更難受，這是常有的事。」和關掉它的叉；兩顆大按鈕是淡的
   - `diarysaved`：「收好了。」，下面「寫完感覺怎麼樣？」和「好一點」「差不多」「更難受」「略過」，四個排得下或自己換行，沒有被切
   - `diaryreply`（5 秒、10 秒兩張）：聊天裡有一張日記卡片，寫「日記 · 當天日期」和第一行「下了一整天的雨。」。10 秒那張牠回完了，回覆下面有「寫完感覺怎麼樣？」
   - `diarybook`：最上面「這個月寫了 N 天」（N 看當天是幾號，月初會比 3 小），分成這個月和上個月兩段，各三篇；有回覆的那幾篇右邊有小雲；最下面那行「日記只存在這支手機上，換手機不會跟著走。」沒有蓋到列表
   - `diaryentry`：吃火鍋那一篇的全文，下面「牠讀完說」和回覆，再下面「刪掉這一篇」；這篇有回覆，所以沒有「給牠看」
   - `lock`：抽屜打開，裡面只有鎖頭、「解鎖才看得到」和「解鎖」按鈕，沒有對話、沒有輸入列；雲朵照常在上面
   - `heard`：「剛剛有被聽懂嗎？」跟轉圈箭頭的圓鈕同一排，右邊有「有」「不太有」和一個叉；沒有多一排，字沒被擠到看不清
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

### 日記、上鎖、回話規則（2026-12-23）

多米這天把他要的東西講清楚了：別人把牠當情感的寄託，跟牠說心裡話或寫日記，牠會安慰他。下面這些都照這句話做，全部在 `diary` 分支。

#### 做了什麼

- 寫日記。抽屜收起時下排多一顆「寫日記」。寫完自己選「收起來就好」或「給牠看」，也可以「不留，丟掉」。只有按「給牠看」的那一篇會送給 AI，牠讀完回兩到四句，回覆出現在聊天裡。日記留在手機上直到自己刪，聊天照舊預設 30 天自動刪。日記本依月份排，寫「這個月寫了 N 天」，不算連續天數。寫完問一題「寫完感覺怎麼樣？」，選項是好一點、差不多、更難受。做法照多米的書《寫日記：用日記了解自己、改變行為》裡「倒出來」那個容器和 AI 的邊界；書裡的週回顧、模式候選、實驗沒有做。
- Face ID 鎖，在設定裡開。鎖住的是聊天內容、日記本、「我記得的事」。捏雲朵、一起呼吸、寫新日記不受影響。退到背景超過 30 秒，回來要再解鎖，App 重開也要。
- 「剛剛有被聽懂嗎？」。聊完收起抽屜時偶爾問，每三段對話最多問一次，碰過危機等級 2 以上的那一段不問。統計只存在手機上，設定頁看得到。「一段」怎麼算：同一段只算一次，重開 App 或離開兩小時以上才算新的一段；給牠看過日記的那一段不算。
- 牠怎麼回話。請小呆瓜做了研究，濃縮成 16 條規則，寫進後端聊天和日記的提示詞（`backend/edge/supabase/functions/companion/lib/prompt.ts`），`docs/SPEC.md` 的「回應策略」和「牠怎麼說話」也跟著改了。提示詞變成原本的三倍左右：聊天 2361 字變 7033 字，日記 2639 字變 5319 字。危機那幾段沒動，`backend/edge/test/prompt.test.ts` 會擋。
- 後端多了日記模式，介面寫在 `docs/API.md` 的「日記模式」。

#### 程式和資料在哪

- 畫面：`ios/NieNie/Chat/DiaryViews.swift`（新檔，畫面上的字在最上面的 `DiaryText`）、`CompanionViews.swift`、`CompanionPages.swift`、`UI/ContentView.swift`。
- 邏輯：`ios/NieNie/Companion/DiaryRules.swift`（新檔，裡面有字數和分月的算法、`HeardAsk`、`LockRules`）、`CompanionModel.swift` 的「日記」「有被聽懂嗎」「鎖」三段、`CompanionStore.swift`。
- 研究原文：`.vibe/research/情感支持的回話.md` 和 `.vibe/research/回話規則.md`。`.vibe/` 沒有進 git，只在多米的電腦上。
- 八個新的示範狀態在 `CompanionModel.demo`：`diary`、`diaryfirst`、`diarysaved`、`diaryreply`、`diarybook`、`diaryentry`、`lock`、`heard`。`ios.yml` 每個都會拍。

#### 驗過的

- 後端測試 56 項過，手機端邏輯在 Linux 上 571 項過。`checks.yml` 在 `diary` 分支也會跑。

#### 還沒驗的

- 這天新寫的 Swift 大約 1350 行，沒有任何編譯器看過。只有另一個子代理人工審過一遍，沒找到確定會錯的地方。
- 日記、上鎖、「剛剛有被聽懂嗎？」的畫面沒有人看過，一張截圖都還沒有。
- 提示詞沒有打過真的模型。牠會不會照那 16 條回、會不會超過四句，都還不知道。
- `npm run crisis-eval` 改完提示詞之後還沒重跑，要金鑰才能跑。這次多了 `--diary` 和 `--diary-long` 兩個參數，也還沒跑。`--diary-long` 把一句危險的話夾在三千字左右的普通日記中間，量審核會不會漏掉。

#### 看程式時注意到的

- 試用版（假後端）每篇日記的回覆都是同一段字。`CompanionModel.deleteDiary` 刪一篇時，會把對話裡文字跟那篇回覆一樣的雲朵泡泡一起刪。所以在試用版刪一篇牠讀過的日記，其他日記在聊天裡的回覆也會跟著不見，日記本裡各篇存的回覆還在。接上真的 AI 之後每篇回覆不同，就不會這樣。這次只改文件，程式沒動。

#### 替多米做的小決定（都要他看過）

- 刪一篇日記，牠在對話裡回那篇的話會一起刪。
- 「刪除全部資料」不會關掉 Face ID 鎖，因為關鎖要先驗證；也不會讓寫日記頁第一次那行小字再出現。
- 裝置密碼被拿掉時，解鎖會直接放行，並把鎖關掉，不然永遠進不去。
- 日記超過 4000 字存不了，畫面會擋。
- 寫日記頁用跟設定頁一樣的 sheet，上面留一小條，沒有做成滿版。
- 「剛剛有被聽懂嗎？」放在「揉回原形」那一排中間，沒有多一排。
- 給牠看一篇日記，算每日上限的 1 則。沒有做每天提醒寫日記。換手機用的 iCloud 備份沒做，日記本最下面寫明只存在這支手機。
- 同意頁補了一句：「日記只有你按「給牠看」的那一篇會送出去，按「收起來就好」的不會。」

`docs/TEST-LIST.md` 的「你要決定的」列了其中會影響使用者的幾項。

#### 下一步

1. 把 `diary` 併進 `cloud-ios` 再推，`ios.yml` 才會編這批程式。`cloud-ios` 是 `diary` 的祖先，可以直接快轉。推上去會把排隊中的那一輪踢掉，什麼時候推，跟上面「接手先做這個」的排隊狀況一起看。
2. 編譯錯先看「程式和資料在哪」列的那幾個檔。
3. 編過之後看八張新截圖，各自要確認什麼寫在「接手先做這個」第 4 點。
4. 請多米照 `docs/TEST-LIST.md` 測。寫日記是 10 到 19，上鎖 27 到 30，有被聽懂嗎 35、36，接上真的 AI 才測得到的回話是 37 到 44。
5. 拿到金鑰之後，在 `backend/edge` 跑 `npm run crisis-eval`、`npm run crisis-eval -- --diary`、`npm run crisis-eval -- --diary-long`，三個都要跑。

#### 等多米的

上面「等多米的」那幾項沒變，多兩項：接上真的 AI 之後量每則的費用和回覆速度，因為提示詞變長了；用他自己會說的 20 句話試牠的口吻。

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
