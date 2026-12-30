import XCTest

/// 在模擬器上真的寫日記：打字、存、把 App 關掉重開，看日記和草稿還在不在。
/// 模擬器一律用固定回覆（BackendConfig.make），不連網路、不花 AI 的錢。
/// 要從沒裝過的狀態跑（CI 每次都是新的模擬器）。做法參考大蒜日記，坑記在 docs/IDEAS-FROM-GARLIC.md
///
/// 截圖放兩份：.xcresult 裡，和 CLOUD_SHOTS_DIR 指的資料夾（xcodebuild 用 TEST_RUNNER_CLOUD_SHOTS_DIR 傳進來）
final class DiaryFlowTests: XCTestCase {
    private var app: XCUIApplication!
    private var shots: Int = 0
    private var swallowing: Bool = false

    /// FakeBackend.diaryReply。改了那邊，這裡要跟著改
    private let reply: String = "我讀完了。這篇我收好了。"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // 不開聲音：Intel 模擬器的音訊服務太慢時，系統會中止整個 App（2026-12-30）。每次重開都會帶著。
        // 所以這裡抓不到聲音造成的當機，那個看 iOS 那組截圖（開著聲音跑）
        app.launchArguments += ["-noAudio"]
    }

    override func tearDownWithError() throws {
        if app != nil { shot("end") }   // 沒過的時候，這張就是卡住的畫面
    }

    /// 英文鍵盤的模擬器打中文，有時會被判失敗。那一段先吞掉，由 write 自己檢查字有沒有進去
    override func record(_ issue: XCTIssue) {
        if swallowing { print("[DiaryFlow] typing: \(issue.compactDescription)"); return }
        super.record(issue)
    }

    func testDiariesSurviveRelaunch() throws {
        app.launch()
        press("好")   // 介紹頁
        openBook()
        XCTAssertTrue(app.staticTexts["還沒有日記。"].waitForExistence(timeout: 20), "一開始日記本不是空的，要從沒裝過的狀態跑")
        press("關閉")

        // 一、存了，但不同意給牠看：日記照樣要在
        openWriter()
        let first: String = write("下班走路回家，路上下了一點雨", or: "walked home in light rain")
        press("存起來")
        XCTAssertTrue(app.staticTexts["日記已經存好了。"].waitForExistence(timeout: 20), "第一次存，沒有出現同意頁")
        shot("consent")
        press("先不要")
        relaunch()
        openBook()
        expectOnce(first)
        shot("book-after-first")
        press("關閉")

        // 二、寫到一半 App 被關掉：草稿要在。不同意過，小鎖預設鎖著，存了只留在手機
        openWriter()
        let second: String = write("寫到一半的那一篇", or: "half written page")
        Thread.sleep(forTimeInterval: 1)
        relaunch()
        openWriter()
        XCTAssertTrue(paperHas(second), "重開之後草稿不見了，紙上是：\(paperText)")
        shot("draft-after-relaunch")
        XCTAssertTrue(button("只有你看得到").exists, "按過先不要，小鎖應該預設鎖著")
        press("存起來")
        XCTAssertTrue(button("寫今天的日記").waitForExistence(timeout: 20), "鎖著存完，應該直接回主畫面")

        // 三、打開小鎖再存，這次同意：牠要讀完、回話
        openWriter()
        XCTAssertFalse(paperHas(second), "存好的那篇還留在紙上")
        press("只有你看得到")
        XCTAssertTrue(button("牠會讀這篇").waitForExistence(timeout: 10), "小鎖沒有打開")
        let third: String = write("今天煮了湯，有一點鹹", or: "cooked salty soup")
        press("存起來")
        press("同意")
        expectReply()
        shot("reply-after-consent")
        press("收進日記本")

        // 四、同意過之後平常的寫法：存了就讀，不再問
        openWriter()
        let fourth: String = write("傍晚看到一隻橘貓", or: "saw an orange cat")
        press("存起來")
        expectReply()
        shot("reply")

        // 讀完之後接著聊：點一句開頭，再自己打一句，牠都要回
        press("聽我抱怨就好")
        XCTAssertTrue(button("停止").waitForExistence(timeout: 10), "點了開頭，沒有送出去")
        XCTAssertTrue(button("送出").waitForExistence(timeout: 30), "點了開頭，牠沒有回完")
        let box = app.textFields["跟牠說"].exists ? app.textFields["跟牠說"] : app.textViews["跟牠說"]
        XCTAssertTrue(box.waitForExistence(timeout: 10), "找不到輸入列")
        box.tap()
        Thread.sleep(forTimeInterval: 1)
        box.typeText("tired")
        press("送出")
        XCTAssertTrue(app.staticTexts["tired"].waitForExistence(timeout: 10), "打的那一句沒有出來")
        XCTAssertTrue(button("送出").waitForExistence(timeout: 30), "牠沒有回完")
        shot("talk")
        press("收進日記本")

        // 重開：四篇都在、各一篇，回覆也在
        relaunch()
        openWriter()
        XCTAssertFalse(paperHas(fourth), "存好的那篇又變回草稿")
        press("關閉")
        openBook()
        for text in [first, second, third, fourth] { expectOnce(text) }
        shot("book-all")
        rows(fourth).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[reply].waitForExistence(timeout: 20), "重開之後，牠回的話不見了")
        press("後來又聊了 4 句")
        XCTAssertTrue(app.staticTexts["tired"].waitForExistence(timeout: 10), "重開之後，聊的話不見了")
        shot("entry-after-relaunch")
    }

    /// 多米 2026-12-29：點一下不能打開，要按住。按不夠久要退回主畫面，按滿才打開
    func testTapDoesNotOpenTheDiary() throws {
        app.launch()
        if button("好").waitForExistence(timeout: 8) { press("好") }
        press("寫今天的日記")
        XCTAssertFalse(paper.waitForExistence(timeout: 5), "點一下就打開了")
        press("寫今天的日記", hold: 0.7)
        XCTAssertFalse(paper.waitForExistence(timeout: 5), "按不到一秒就打開了")
        shot("after-short-holds")
        openWriter()
    }

    /// 2026-12-27：鍵盤開著、畫面早就停了，右上角的「存起來」按下去有一次沒反應。這裡連存 12 次數它漏幾次，
    /// 同一頁的小鎖（不在導覽列上）當對照：只有「存起來」會漏是 App 的問題，兩種都漏比較像模擬器
    func testTapsAreNotDropped() throws {
        app.launch()
        if button("好").waitForExistence(timeout: 8) { press("好") }
        let locked = "只有你看得到", open = "牠會讀這篇"
        var lockTaps = 0, lockLost = 0, saveLost = 0
        for round in 1...12 {
            openWriter()
            _ = write("第\(round)次", or: "round \(round)")
            // 按兩下；最後要停在鎖著，存完才會直接回主畫面
            for k in 0..<4 where k < 2 || !button(locked).exists {
                let was: Bool = button(locked).exists
                button(was ? locked : open).tap()
                lockTaps += 1
                if !button(was ? open : locked).waitForExistence(timeout: 4) { lockLost += 1 }
            }
            button("存起來").tap()
            if !paper.waitForNonExistence(timeout: 6) {
                saveLost += 1
                shot("save-lost-\(round)")
                press("存起來")
                XCTAssertTrue(paper.waitForNonExistence(timeout: 10), "按第二次「存起來」還是沒反應")
            }
        }
        print("[DiaryFlow] 小鎖按 \(lockTaps) 次漏 \(lockLost) 次；存起來按 12 次漏 \(saveLost) 次")
        XCTAssertEqual(saveLost, 0, "「存起來」按 12 次漏了 \(saveLost) 次（小鎖 \(lockTaps) 次漏 \(lockLost) 次）")
    }

    /// 漏掉的那一次是「重開 App、草稿還在、沒有再打字就存」。那時右上角一換成「存起來」就已經能按，
    /// 剛打完字的情況是先灰的、有字才亮。testTapsAreNotDropped 量不到這一種，這裡照原樣重來 8 次
    func testDraftSaveAfterRelaunch() throws {
        app.launch()
        if button("好").waitForExistence(timeout: 8) { press("好") }
        var lost = 0
        for round in 1...8 {
            openWriter()
            _ = write("草稿第\(round)次", or: "draft \(round)")
            Thread.sleep(forTimeInterval: 1)
            relaunch()
            openWriter()
            XCTAssertFalse(paperText.isEmpty, "重開之後草稿不見了")
            button("存起來").tap()
            if !paper.waitForNonExistence(timeout: 6) {
                lost += 1
                shot("draft-save-lost-\(round)")
                press("存起來")
                XCTAssertTrue(paper.waitForNonExistence(timeout: 10), "按第二次「存起來」還是沒反應")
            }
            relaunch()   // 存完停在哪一頁看有沒有同意過，直接重開回主畫面
        }
        print("[DiaryFlow] 重開後的草稿：存起來按 8 次漏 \(lost) 次")
        XCTAssertEqual(lost, 0, "重開後的草稿，「存起來」按 8 次漏了 \(lost) 次")
    }

    // MARK: 動作

    /// 直接殺掉再開，不給 App 收尾的機會
    private func relaunch() {
        app.terminate()
        app.launch()
        XCTAssertTrue(button("寫今天的日記").waitForExistence(timeout: 60), "重開之後沒看到主畫面")
    }

    private func openWriter() {
        press("寫今天的日記", hold: 5)   // 要按住 2 秒（DiaryFlow.charge），多留一點給慢的機器
        XCTAssertTrue(paper.waitForExistence(timeout: 20), "寫日記頁沒打開")
        Thread.sleep(forTimeInterval: 1.8)   // 書翻開、鍵盤出來
    }

    private func openBook() {
        press("日記本")
        XCTAssertTrue(app.navigationBars["日記本"].waitForExistence(timeout: 20), "日記本沒打開")
    }

    /// 打一段字，回傳真的打進去的那一段。中文進不去就清掉改打英文
    private func write(_ text: String, or english: String) -> String {
        paper.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
        let tip = app.buttons["Continue"]   // 新模擬器第一次叫出鍵盤的滑行輸入說明
        if tip.exists { tip.tap() }
        swallowing = true
        paper.typeText(text)
        swallowing = false
        if paperHas(text) { return text }
        print("[DiaryFlow] 中文沒打進去，改打英文：\(english)")
        let junk: Int = paperText.count
        if junk > 0 { paper.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: junk + 2)) }
        paper.typeText(english)
        XCTAssertTrue(paperHas(english), "字沒有打進去，紙上是：\(paperText)")
        return english
    }

    private func press(_ label: String, hold: TimeInterval = 0) {
        let b = button(label)
        XCTAssertTrue(b.waitForExistence(timeout: 30), "找不到「\(label)」")
        // 兩頁換手的動畫中，按鈕在但還按不到。Intel 的機器問一次要 10 秒，20 秒只夠問兩次
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true AND isEnabled == true"), object: b)
        if XCTWaiter().wait(for: [ready], timeout: 30) == .completed {
            if hold > 0 { b.press(forDuration: hold) } else { b.tap() }
            return
        }
        // Intel 的模擬器太慢，isHittable 會一直回 false，畫面上明明沒有東西擋著（2026-12-28）。照位置真的點下去：
        // 觸控走的是跟手指一樣的路，真的被擋住的話下一步的檢查會失敗
        print("[DiaryFlow] 「\(label)」isHittable 一直是 false，照位置點：\(b.frame)，enabled \(b.isEnabled)")
        let spot = b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        if hold > 0 { spot.press(forDuration: hold) } else { spot.tap() }
    }

    // MARK: 看畫面

    private func button(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch }

    private var paper: XCUIElement { app.textViews["日記"] }
    private var paperText: String { (paper.value as? String) ?? "" }
    /// 不分大小寫：英文鍵盤會自己把第一個字母變大寫
    private func paperHas(_ text: String) -> Bool { paperText.localizedCaseInsensitiveContains(text) }

    private func rows(_ text: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
    }
    /// 日記本裡剛好一篇：不見了不行，存成兩篇也不行
    private func expectOnce(_ text: String) {
        XCTAssertTrue(rows(text).firstMatch.waitForExistence(timeout: 20), "日記本裡沒有「\(text)」")
        XCTAssertEqual(rows(text).count, 1, "「\(text)」不是剛好一篇")
    }

    private func expectReply() {
        XCTAssertTrue(app.staticTexts["牠讀完了，想聊就回牠"].waitForExistence(timeout: 60), "牠沒有讀完")
        XCTAssertTrue(app.staticTexts[reply].exists, "牠回的話不對")
    }

    private func shot(_ name: String) {
        shots += 1
        let image = XCUIScreen.main.screenshot()
        let title: String = String(format: "%02d-", shots) + name
        let a = XCTAttachment(screenshot: image)
        a.name = title
        a.lifetime = .keepAlways
        add(a)
        guard let dir = ProcessInfo.processInfo.environment["CLOUD_SHOTS_DIR"], !dir.isEmpty else { return }
        try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(title + ".png"))
    }
}
