# 從大蒜日記（蒜數）借來的點子

2026-12-27 看完舊專案後記的。三件都還沒做。本機資料夾刪掉後，程式在 https://github.com/domyweb666/Garlic-Diary ，下面的連結固定在本機最後那一版 `f2b396f`。

## 1. 在模擬器上真的寫一篇日記的測試（先做這件）

現在 `.github/workflows/ios.yml` 只用 `-cloudDemo` 開各個畫面、截圖、看有沒有當機。沒有測過「寫日記、存起來、關掉重開，那篇還在」。

要測的流程：

1. 開 App，走完介紹頁。
2. 按「寫今天的日記」，打一段字，按「存起來」。第一次存會跳同意頁，按「先不要」和按「同意」各測一次。
3. 打開日記本，那篇在。
4. `app.terminate()` 再 `app.launch()`，日記本裡那篇還在。
5. 寫到一半不存，關掉重開，草稿還在。

模擬器一律走試用版的固定回覆，所以不花 AI 的錢，也不會因為回覆每次不同而時好時壞。

參考檔案：

- 測試本體：https://github.com/domyweb666/Garlic-Diary/blob/f2b396f/ios/SuanshuUITests/SuanshuUITests.swift
- GitHub Actions 的寫法：https://github.com/domyweb666/Garlic-Diary/blob/f2b396f/.github/workflows/ios-build.yml

畫面不同，測試要重寫。這個 repo 用 XcodeGen，要在 `ios/project.yml` 加一個 `bundle.ui-testing` 的 target，再放進 scheme 的測試裡。

大蒜日記踩過的坑：

- 模擬器要用 UDID 指定，從最新的 iOS 裡挑一台 iPhone。用「機型名稱加 OS=latest」會對不上。
- 開模擬器前先把 `ConnectHardwareKeyboard` 關掉，不然軟體鍵盤不出來，打字會失敗。
- 中文常常打不進去。打完要檢查欄位裡真的有字，沒有就清掉改打英文，並記在 `notes.txt`。
- 蓋在下面的頁面，按鈕還留在元素樹裡，同名的會抓錯。要挑 `isHittable` 的那顆，或在程式裡加 `accessibilityIdentifier`。
- 多行輸入框在測試裡是 `textView`，單行才是 `textField`。
- 鍵盤浮著會擋住下面的按鈕，按之前先收起來或捲開。
- 截圖要直接寫成 PNG，在 Windows 上才看得到。資料夾用 `TEST_RUNNER_` 開頭的環境變數傳進去，`xcodebuild` 會把這個前綴拿掉。

## 2. 不用先找到 App 就能開始講

鎖定畫面小工具、動作按鈕或 Siri 按一下，直接打開寫日記頁開始聽。大蒜日記只寫在建議裡，沒有程式可以參考。

做法是寫一個 App Intent，打開 App、進寫日記頁、呼叫 `Dictation.start()`，小工具和捷徑都用它。有兩件事要先想好：

- 開了 Face ID 鎖的人，要先解鎖才開始聽。
- 第一次用會先問語音辨識和麥克風的權限，那一次沒辦法一按就開始。

等 `docs/TEST-LIST.md` 的語音那幾項（N7 到 N14）在真機測過再做。

## 3. 上架之後的「有新版本」提示

GitHub 上 2026-12-20 有一份寫好的規格，蔬菜系列的 App 都適用：https://github.com/domyweb666/Garlic-Diary/blob/57951fd/docs/handoff/HANDOFF.md

重點是一天最多查一次 App Store、同一版只提示一次、查不到就安靜略過，更新後第一次打開顯示「新功能」頁。還沒上架前用不到。要做的話 Bundle ID 換成這個 App 的，隱私說明也要看有沒有哪句得改。

## 看過，不借的

- 語音輸入、每天的提醒：這裡的版本比較完整。
- 上午、下午、晚上各選「順、普通、卡」，每週對帳，AI 找模式：跟專心寫日記的方向不合。
- 使用者自己貼 AI 金鑰：這裡走自己的後端。
