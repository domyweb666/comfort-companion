# 給 Claude Code 的交接：情感陪伴 app（雲朵外觀）

> 交接日期：2026-12-22。目前進度見下一節。
> 完整規格在 `docs/SPEC.md`（從 Claude Doc「史萊姆情感陪伴 App 規格（改寫版）」匯出）。規格跟這份交接衝突時，以多米最新的話為準，其次是這份交接。

## 目前進度（2026-12-24 凌晨，分支 `cloud-ios`）

- 12-23 這天在 `diary` 分支加了寫日記、Face ID 鎖、「剛剛有被聽懂嗎？」，後端的提示詞照一份回話研究改過。做了什麼、什麼沒驗、下一步，都在下面「日記、上鎖、回話規則」那一節。
- `diary` 和 `cloud-ios` 兩個分支指向同一個 commit。聊天那批加日記那批 Swift 在 12-24 凌晨第一次被 Xcode 編過，模擬器版和 Release 版都過，截圖也逐張看過了。細節在下面「接手先做這個」。
- 雲朵外觀：網頁版（`prototype/web/`，多米看過說可以）和 iPhone 版（`ios/`）都做好。底是 nienie-slime `fun-v2.68` 的 `5ff4c12`，複製過來改，捏捏那邊沒動，也還沒拆 `SlimeKit`。
- 手感數字沒有改。養成（餓、髒、生病）、通知、計步在 iPhone 版拿掉。
- 雲端編譯與模擬器截圖：推 `cloud-ios` 且動到 `ios/` 就會跑。`ios.yml` 沒有簽名和 TestFlight 步驟。它排兩個工作，`macos-26`（截圖 artifact `cloud-shots`）和 `macos-15-intel`（artifact `cloud-shots-intel`），兩台都做模擬器編譯、截圖、Release 編譯。`macos-26` 那台 12-23、12-24 連兩輪都等到被 GitHub 取消，能看的結果都來自 Intel 那台。
- App 名稱「雲朵」、Bundle ID `org.domyweb.comfortcompanion` 都是暫用。
- 沒驗過：真機的手感、流暢度、觸覺、聲音。亂捏 6 顆種子，雲朵抖動平均 1.86、原本那團 0.74，樣本太少，要再量。
- 沒做：聲音調乾、`maxPull` 盲比、拆 SlimeKit。
- 上 TestFlight 前要有：多米在 App Store Connect 建好這個 App、這個 repo 設好四個 secret（名稱同捏捏）、把捏捏 `ios.yml` 的 testflight job 搬過來。
- 捏捏也有同一個繪圖問題：Metal 皮上面多疊一層平塗凹痕貼圖（`SlimeView.swift`，這裡用 `flatMarks` 修掉），捏捏還沒修。
- 這個 repo 2026-12-23 起是公開的，不要提交任何金鑰或個人資料。

### P0 的聊天、安全、記憶、後端（2026-12-23）

**接手先做這個**（2026-12-24 凌晨寫）

iPhone 版編過了，截圖逐張看過兩輪，找到的問題都改了。最後一批修正（`f75787c`）還在等機器，是 run 51417933714。那一輪出來、確認過，就輪到多米測。Linux 檢查這個 commit 是 594 項全過，手感比對沒變。

**編譯**

- run 51355473820（`5846a05`）：Intel 那台的模擬器版第一次編過，拍到 41 張。
- run 51387702370（`b2ae14b`）：Intel 那台模擬器版、截圖、Release 版都過，拍到 45 張。Release 版是第一次編。警告只有兩個：`CompanionModel.swift:618` 的 non-Sendable 參數、`SlimeView.swift:1122` 的變數可以改成 `let`。
- `macos-26` 那台兩輪都分不到機器，等一個半小時左右被 GitHub 取消，訊息是「The job was not acquired by Runner of type hosted even after multiple attempts」。Intel 那台排一個多小時能排到，排到之後跑 50 分鐘上下。
- 機器難排有兩個原因。一是 GitHub 一個帳號同時只能跑 5 個 macOS 工作，`domyweb666` 底下的 Cabbage-Bookkeeping、Radish-Travel、buzz-wire、shuji 也在推；二是 macOS 機器本身不夠，而且不是先來先跑。那些 repo 的工作是別的對話在用的，不要去取消。
- 推送動到 `ios/`（`ios/check/` 除外）或 `ios.yml`，會把排隊中的那一輪踢掉，小修先存著一起推。只想跑 Linux 檢查就推 `diary`。`ios.yml` 不在 `main`，`gh workflow run` 不能用，重送用 `gh run rerun <run> --failed`。

**第一輪截圖找到、第二輪確認修好的**

- 抽屜拉起來時場景上移不夠，雲朵下半身被抽屜蓋住。原因是 `.offset` 寫在 `.ignoresSafeArea()` 外面，少移了一個上方安全區的高度。現在的算法在 `ContentView` 的 `lift(_:)`，雲朵和窗台木板都完整露在抽屜上面。
- 難過和危機的時候，牠兩秒後就變回微笑。現在安慰的姿態還在就是擔心的小波浪嘴，專線卡片開著或危機模式是平嘴。
- 抽屜開著時，左上的標題壓在窗框上。現在標題會淡掉，白天場景的頂端多一條牆色的漸層，時間和電量看得清楚。
- `day`、`night`、`press`、`pull` 四組被第一次開啟的介紹頁整頁蓋住。這四組的啟動參數加了 `-companion.intro YES`，現在都拍得到場景。
- 設定頁和記憶頁的底色跟別頁不一樣、記憶頁日期沒空格；Face ID 開關、等級 3 斷線、呼吸按住的樣子沒拍到。都補了。

**第二輪確認正常的**

- 危機固定句、五支專線、卡片下面的小字，跟 `CrisisText.swift` 逐字相符。等級 3 斷線時，寫死的開頭句、一個人時那句、卡片都在。
- 寫日記五張、同意頁、介紹頁、呼吸四張（四張的字和大小都不同）。鎖住時抽屜裡只剩鎖頭、「解鎖才看得到」和「解鎖」，對話和日記看不到。
- 沒看到療效字眼、戀愛語氣、連續天數、英文占位字、方框字。

**第二輪新找到、已經改了、等下一輪截圖確認的**（`f75787c`）

- 專線卡片開著時清單很短，寫死的危機開頭第一行被清單上緣的淡出蓋成半透明。卡片開著時淡出從 20pt 縮到 6pt，卡片上下留白收緊 14pt。回覆再長一點，第一行還是會被捲出去，這個沒解。
- 使用者說被主管罵，牠還在笑。現在照每一輪 AI 回的情緒判斷：難過、焦慮、累、生氣、挫折這五種，牠聽的時候嘴是平的，接著打字、牠在想的時候也是（`CompanionMind.sober`，由 `TurnResult.heavy` 決定）。姿態還是照規格的情緒表，生氣是先聽、累是一起安靜。
- 夜晚場景左上的「雲朵」和問候是墨綠色，在紫灰的牆上看不清楚，夜晚改成白色。
- 日記本最後一列被頁尾那行字壓到，頁尾上面加了 16pt 的淡出。
- 同意頁「留在你手機上的」原本只寫對話和記憶，補上日記：「日記會留到你自己刪」。同意頁的版本號沒有往上加，已經同意過的人不會再看到一次。
- 主畫面提示的「它」改成「牠」。假後端那句「攤著就好」改成「癱著就好」。
- 呼吸多拍一張 11 秒的，想拍到吸氣中。

**看到了、沒動、要多米決定的**

- 沒人碰的時候，雲朵會自己走到最左邊，左緣超出螢幕大約 25pt（`day-16s`、`day-28s`）。走動的邊界在 `SlimeRig.swift:4731` 和 `:4919`，中心可以走到離邊 0.9R，雲朵的半寬大約 1.2R。要修得把這個邊界對雲朵加大，動的是走動範圍，手感數字不用碰。
- 雲朵靜止時右緣壓到玻璃罐，開場常把罐子撞歪或撞下窗台。25 秒沒人碰，罐子會淡回原位。
- `CrisisText.checkIn` 寫「下面的電話現在就能打」。聊天裡專線卡片在泡泡上面，日記頁的卡片才在下面。
- 右下角的「調」按鈕是調節台。Debug 版和 TestFlight 版有，App Store 版沒有（`ContentView.swift` 的 `AppChannel.showsFeelButton`）。
- 場景是白天還是夜晚，只能在調節台手動切；問候語看手機時鐘。兩個沒有連動，所以截圖裡有白天場景配「晚上好」。
- `FeelParams.swift` 調節台的說明字還有指雲朵的「它」。
- 擔心的小波浪嘴最長會留兩分多鐘；專線卡片開著時，牠被摸也不笑；講難受的事那一輪，牠被摸也是平嘴。
- 日記的時間固定用台北時區顯示（`DiaryRules.swift:72`），問候語用手機的時區。

**下一步**

1. 看 run 51417933714（`f75787c`）：`gh run view 51417933714 -R domyweb666/comfort-companion --json jobs`。失敗的紀錄用 `gh api repos/domyweb666/comfort-companion/actions/jobs/<job id>/logs` 抓，grep `error:`。
2. 過了就下載截圖：`gh run download 51417933714 -R domyweb666/comfort-companion -n cloud-shots-intel`（`macos-26` 有跑完的話是 `cloud-shots`）。要看的：`crisis`、`crisisoffline`、`crisisoffline3` 的開頭第一行清不清楚；`chat` 兩張牠是不是平嘴、`cheer` 還是開心；`night` 兩張左上的字；`diarybook` 最後一列；`consent` 的字有沒有被切；`breathe-11s` 是不是吸氣中。
3. 請多米照 `docs/TEST-LIST.md` 測。鍵盤開著的畫面、真機的手感、Face ID 實際驗證都沒有截圖，只能在真機看。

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

- 後端測試 56 項過。手機端邏輯在 Linux 上的項數隨檢查增加，12-24 的 `f75787c` 是 594 項全過。`checks.yml` 在 `diary` 分支也會跑。

#### 還沒驗的

- 編譯和截圖 12-24 凌晨都有了，日記、上鎖、「剛剛有被聽懂嗎？」的畫面都看過，結果寫在「接手先做這個」。還沒人在真機上按過：Face ID 實際驗證、鍵盤開著時寫日記頁的版面、切換 App 時的遮蓋。
- 提示詞沒有打過真的模型。牠會不會照那 16 條回、會不會超過四句，都還不知道。
- `npm run crisis-eval` 改完提示詞之後還沒重跑，要金鑰才能跑。這次多了 `--diary` 和 `--diary-long` 兩個參數，也還沒跑。`--diary-long` 把一句危險的話夾在三千字左右的普通日記中間，量審核會不會漏掉。

#### 看程式時注意到的

- 試用版（假後端）每篇日記的回覆都是同一段字。`CompanionModel.deleteDiary` 原本用文字比對來刪回覆，在試用版刪一篇會連別篇的回覆一起刪。12-24 改成認日記的 id（`c4ab752`），只刪那一篇自己的卡片和回覆。改之前就存在手機裡、沒記 id 的舊回覆，刪日記時會留著。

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

1. 併進 `cloud-ios`、編譯、看截圖這三步 12-24 做完了。之後兩個分支一起往前推：只想跑 Linux 檢查就先推 `diary`，要編 iPhone 版再推 `cloud-ios`。
2. 請多米照 `docs/TEST-LIST.md` 測。寫日記是 10 到 19，上鎖 27 到 30，有被聽懂嗎 35、36，接上真的 AI 才測得到的回話是 37 到 44。
3. 拿到金鑰之後，在 `backend/edge` 跑 `npm run crisis-eval`、`npm run crisis-eval -- --diary`、`npm run crisis-eval -- --diary-long`，三個都要跑。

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
