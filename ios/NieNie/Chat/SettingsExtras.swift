import MessageUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// 設定頁後來補的幾樣：存出來和放回來、使用說明、新功能、開源授權、刪除前的說明頁、最下面的頁尾。
// 字和規則在 Companion/AboutRules.swift（不靠畫面，ios/check/AboutCheck.swift 測得到）；SettingsView（CompanionPages.swift）只放掛點

/// 存一份出來、放回來。日記本頁和設定頁用同一份
enum DiaryCarry {
    static let section: String = "資料"
    static let saveOut: String = "存一份出來"
    /// 分享畫面上那個檔案的名字
    static let fileTitle: String = "雲朵日記"
    static let foot: String = "存出來的是一個文字檔，裡面有日記、牠回的話、你們後來聊的和心情，沒有照片。換手機、或想自己留一份的時候用。"
    static let footEmpty: String = "還沒有日記，所以現在沒有東西可以存。之前存出來的那一份可以從這裡放回來。"
    static let lockedRow: String = "解鎖之後才能存出來、放回來"

    /// 全部日記加後來聊的話。按了分享才真的寫成檔案（DiaryFile）
    @MainActor static func file(_ model: CompanionModel) -> DiaryFile { DiaryFile(notes: model.diaries, talks: model.talks()) }
}

/// 選之前存出來的那個檔案、放回日記本。said 收到的是要跳給人看的那一句
struct DiaryImporter: ViewModifier {
    @ObservedObject var model: CompanionModel
    @Binding var picking: Bool
    var said: (String) -> Void

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $picking, allowedContentTypes: [UTType.plainText]) { (r: Result<URL, Error>) in
            if let line = bringBack(r) { said(line) }
        }
    }

    /// 選好檔案：讀進來、放回日記本。檔案在 App 外面，要先跟系統借讀的權限。回 nil 是按了取消
    private func bringBack(_ r: Result<URL, Error>) -> String? {
        guard case .success(let url) = r else { return nil }
        let scoped: Bool = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return DiaryText.cantRead }
        // 檔案最後面可能有心情打卡那一段：先拆開，日記照舊讀（舊的匯出檔沒有那一段，整份都是日記）
        let cut = MoodRules.split(text)
        let got = model.importDiaries(cut.diary)
        let moods: Int = model.locked ? 0 : MoodBook.shared.bringBack(cut.moods)
        return MoodText.broughtBack(DiaryText.broughtBack(added: got.added, total: got.total), diaries: got.total, moods: cut.moods.count, added: moods)
    }
}

/// 設定的「資料」那一區：存一份出來、放回來。鎖著的時候兩樣都不給，跟日記本頁一樣要先解鎖
struct SettingsDataSection: View {
    @ObservedObject var model: CompanionModel
    @Binding var picking: Bool

    var body: some View {
        Section {
            if model.locked {
                Button(DiaryCarry.lockedRow) { Task { await model.unlock() } }
            } else {
                ShareLink(item: DiaryCarry.file(model), preview: SharePreview(DiaryCarry.fileTitle)) { Text(DiaryCarry.saveOut) }
                    .disabled(model.diaries.isEmpty)
                Button(DiaryText.bringBack) { picking = true }
            }
        } header: { Text(DiaryCarry.section) } footer: { Text(foot) }
    }

    private var foot: String {
        if model.locked { return DiaryText.locked }
        return model.diaries.isEmpty ? DiaryCarry.footEmpty : DiaryCarry.foot
    }
}

/// 設定的「說明」那一區：三列各開一頁，再加意見回饋和其他 App
struct SettingsAboutSection: View {
    var body: some View {
        Section(AboutText.section) {
            NavigationLink(AboutText.help) { HelpPage() }
            NavigationLink(AboutText.news) { WhatsNewPage() }
            NavigationLink(AboutText.credits) { CreditsPage() }
            if let to = FeedbackRow.address { FeedbackRow(to: to) }
            NavigationLink(FamilyRules.title) { FamilyPage() }
        }
    }
}

/// 意見回饋：跳系統的寫信畫面。手機沒設定信箱帳號就交給別的寄信 App，都沒有就講信箱是哪個
struct FeedbackRow: View {
    let to: String
    @Environment(\.openURL) private var openURL
    @State private var writing: Bool = false
    @State private var noMail: Bool = false

    static var address: String? { FeedbackRules.address(Bundle.main.infoDictionary?["FeedbackEmail"] as? String) }

    var body: some View {
        Button(FeedbackRules.title) { start() }
            .sheet(isPresented: $writing) { MailSheet(to: to) { writing = false }.ignoresSafeArea() }
            .alert(FeedbackRules.noMail(to), isPresented: $noMail) { Button("好") {} }
    }

    private func start() {
        if MFMailComposeViewController.canSendMail() { writing = true; return }
        guard let u = FeedbackRules.mailto(to, info: SettingsFooter.info) else { noMail = true; return }
        openURL(u) { (ok: Bool) in if !ok { noMail = true } }
    }
}

/// 系統的寫信畫面
struct MailSheet: UIViewControllerRepresentable {
    let to: String
    let done: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail: MFMailComposeViewController = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([to])
        mail.setSubject(FeedbackRules.subject)
        mail.setMessageBody(FeedbackRules.body(SettingsFooter.info), isHTML: false)
        return mail
    }

    func updateUIViewController(_ mail: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) { done() }
    }
}

/// 同一家做的其他 App，點了開 App Store
struct FamilyPage: View {
    var body: some View {
        List {
            ForEach(FamilyRules.apps, id: \.store) { (a: FamilyRules.App) in
                if let u = URL(string: a.address) {
                    Link(destination: u) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).foregroundStyle(Palette.ink)
                                Text(a.line).font(.soft(.caption)).foregroundStyle(Palette.inkSoft)
                            }
                            Spacer()
                            Text(FamilyRules.get)
                        }
                    }
                }
            }
        }
        .font(.soft(.body)).navigationTitle(FamilyRules.title)
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())
    }
}

enum AboutText {
    static let section: String = "說明"
    static let help: String = "使用說明"
    static let news: String = "新功能"
    static let credits: String = "開源授權"
    static let copyAction: String = "複製版本資訊"
}

struct HelpPage: View {
    var body: some View {
        List {
            ForEach(HelpText.parts, id: \.title) { (p: HelpText.Part) in
                Section(p.title) { Text(p.lines.joined(separator: "\n\n")) }
            }
        }
        .font(.soft(.callout)).navigationTitle(AboutText.help)
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
    }
}

/// 每一版改了什麼，最新的在最上面
struct WhatsNewPage: View {
    var body: some View {
        let list: [WhatsNew.Release] = WhatsNew.sorted(WhatsNew.all)
        return List {
            ForEach(list.indices, id: \.self) { (i: Int) in
                Section(WhatsNew.title(list[i])) {
                    ForEach(list[i].points, id: \.self) { (s: String) in Text(s) }
                }
            }
        }
        .font(.soft(.callout)).navigationTitle(AboutText.news)
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())
    }
}

/// App 裡包的、別人做的東西和它們的授權
struct CreditsPage: View {
    /// 思源宋體的授權全文，跟字型一起包在 App 裡（Resources/fonts/OFL.txt）
    private static let ofl: String = {
        let url: URL? = Bundle.main.url(forResource: "OFL", withExtension: "txt") ?? Bundle.main.url(forResource: "OFL", withExtension: "txt", subdirectory: "fonts")
        guard let u = url, let text = try? String(contentsOf: u, encoding: .utf8) else { return CreditText.fontMissing }
        return text
    }()

    var body: some View {
        List {
            Section(CreditText.fontName) {
                Text(CreditText.fontBy)
                Text(CreditText.fontUse)
                Text(CreditsPage.ofl).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
            Section(CreditText.soundHead) {
                Text(CreditText.soundUse)
                ForEach(CreditText.sounds, id: \.id) { (s: CreditText.Sound) in Text(CreditText.soundLine(s)) }
                Text(CreditText.cc0)
            }
            Section(CreditText.madeHead) {
                ForEach(CreditText.made, id: \.self) { (s: String) in Text(s) }
            }
        }
        .font(.soft(.callout)).navigationTitle(AboutText.credits)
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())
    }
}

/// 「刪除全部資料」點進來的那一頁。第一段先講會刪掉什麼、勸人先存一份；最下面那顆按了還會再問一次，那一次才真的刪
struct WipePage: View {
    @ObservedObject var model: CompanionModel
    /// 真的刪。回 false 是沒刪乾淨
    var wipe: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var asking: Bool = false
    @State private var done: String?
    /// 刪成了：按「好」之後退回設定。沒刪乾淨就留在這一頁，可以再按一次
    @State private var gone: Bool = false

    var body: some View {
        List {
            Section {
                ForEach(WipeText.gone, id: \.self) { (s: String) in Text(s) }
            } header: { Text(WipeText.goneHead) } footer: { Text(WipeText.goneFoot) }
            Section {
                if model.locked {
                    Button(DiaryCarry.lockedRow) { Task { await model.unlock() } }
                } else {
                    ShareLink(item: DiaryCarry.file(model), preview: SharePreview(DiaryCarry.fileTitle)) { Text(WipeText.saveFirst) }
                        .disabled(model.diaries.isEmpty)
                }
            } header: { Text(WipeText.saveHead) } footer: { Text(model.diaries.isEmpty && !model.locked ? WipeText.saveNone : WipeText.saveFoot) }
            Section {
                Button(WipeText.go, role: .destructive) { asking = true }
            }
        }
        .font(.soft(.body)).navigationTitle(WipeText.title)
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())
        .confirmationDialog(WipeText.ask, isPresented: $asking, titleVisibility: .visible) {
            Button(WipeText.yes, role: .destructive) {
                let ok: Bool = wipe()
                gone = ok
                done = ok ? WipeText.ok : WipeText.failed
            }
            Button("取消", role: .cancel) {}
        }
        .alert(done ?? "", isPresented: Binding(get: { done != nil }, set: { if !$0 { done = nil } })) {
            Button("好") { if gone { dismiss() } }
        }
    }
}

enum WipeText {
    static let title: String = "刪除全部資料"
    static let goneHead: String = "會刪掉的"
    static let gone: [String] = [
        "全部的日記，還有日記裡的照片",
        "牠回的話，和你們後來聊的",
        "心情打卡",
        "牠記得的事，和牠整理過的回顧",
        "每天的提醒，和設定裡的開關",
    ]
    static let goneFoot: String = "這些會從這支手機刪掉，救不回來。每天的則數不會重算。Face ID 鎖有開的話會留著。"
    static let saveHead: String = "刪之前"
    static let saveFirst: String = "先存一份出來"
    static let saveFoot: String = "建議先存一份。存出來的文字檔有日記、牠回的話、你們聊的和心情，之後可以從設定的「資料」放回來。照片和牠記得的事不在檔案裡。"
    static let saveNone: String = "現在沒有日記可以存。"
    static let go: String = "我要全部刪掉"
    /// 第二次問的那一句，跟原本那個確認框一樣
    static let ask: String = "全部刪掉？日記、聊過的話和記憶都救不回來。"
    static let yes: String = "全部刪除"
    static let ok: String = "刪好了。"
    static let failed: String = "沒有刪乾淨，請再按一次。"
}

/// 設定頁最下面：雲朵、版本、Made by、網站和社群連結。長按複製版本資訊（版本、iOS、機型、語言），裡面沒有日記的任何東西
struct SettingsFooter: View {
    @State private var copied: Bool = false

    private static func plist(_ key: String) -> String? { Bundle.main.infoDictionary?[key] as? String }
    private static var line: String { AboutRules.versionLine(version: plist("CFBundleShortVersionString"), build: plist("CFBundleVersion")) }
    static var info: String {
        AboutRules.info(version: plist("CFBundleShortVersionString"), build: plist("CFBundleVersion"), os: UIDevice.current.systemVersion,
                        machine: SlimeController.machine, language: Locale.preferredLanguages.first)
    }

    var body: some View {
        VStack(spacing: 4) {
            top
            HStack(spacing: 16) {
                ForEach(FamilyRules.places, id: \.name) { (p: FamilyRules.Place) in
                    if let u = URL(string: p.address) {
                        Link(destination: u) { icon(p).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.borderless)   // 同一列裡有三顆，不加這個點哪裡都算同一顆
                            .accessibilityLabel(p.name)
                    }
                }
            }
        }
        .foregroundStyle(Palette.inkSoft)
        .frame(maxWidth: .infinity).padding(.vertical, 12)
    }

    @ViewBuilder private func icon(_ p: FamilyRules.Place) -> some View {
        if let name = p.icon {
            Image(name).renderingMode(.template).resizable().scaledToFit().frame(width: 26, height: 26).foregroundStyle(Palette.inkSoft)
        } else {
            Image(systemName: "globe").font(.title2).foregroundStyle(Palette.inkSoft)
        }
    }

    /// 雲和版本那幾行。長按只認這一塊，不會跟下面的連結搶
    private var top: some View {
        VStack(spacing: 8) {
            // 白色的雲放在紙色的底上看不清楚，墊一塊日記本封面的顏色
            Image("CoverMochi").resizable().scaledToFit().frame(width: 62, height: 48)
                .frame(width: 84, height: 84)
                .background(RoundedRectangle(cornerRadius: 20).fill(Ink.cover))
                .accessibilityHidden(true)
            Text(SettingsFooter.line).font(.soft(.subheadline)).foregroundStyle(Palette.inkSoft)
            Text(FamilyRules.madeBy).font(.soft(.caption)).foregroundStyle(Palette.inkSoft)
            // 平常是空的一行，位置先留著，複製完跳字的時候上面兩樣不會跟著動
            Text(copied ? AboutRules.copied : " ").font(.soft(.caption)).foregroundStyle(Palette.inkSoft)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onLongPressGesture { copy() }
        .accessibilityElement(children: .combine)
        .accessibilityHint(AboutRules.copyHint)
        .accessibilityAction(named: Text(AboutText.copyAction)) { copy() }
    }

    private func copy() {
        UIPasteboard.general.string = SettingsFooter.info
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { copied = false }
    }
}
