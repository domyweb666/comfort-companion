import SwiftUI

/// 牠讀完之後：雲朵在上面，下面一張紙，牠回的話在最前面，想聊就接著聊。聊的話跟著這一篇日記存。
/// 存好了但沒送出去的也停在這裡（這篇讓人擔心要放專線，或牠剛好在回別的話）
struct DiaryTalkView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    var show: (UUID) -> Void
    var close: () -> Void
    var listening: (Bool) -> Void = { _ in }

    @StateObject private var voice = Dictation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var line: String = ""
    @FocusState private var typing: Bool

    private var note: DiaryNote? { model.diaries.first(where: { $0.id == id }) }
    private var worried: Bool { (note?.level ?? 0) >= 2 }
    /// 牠回過了，才能接著聊
    private var talking: Bool { note?.reply != nil }
    private var ready: Bool { model.canSay(id) && !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.safety.showCard || (worried && !talking) {
                CrisisCard(compact: typing, close: cardClose, tight: true).padding(.horizontal, 16).padding(.top, 10)
            }
            if model.locked {
                LockedView(model: model)
            } else {
                messages
                if talking {
                    if model.talkCount(id) == 0 && model.canSay(id) && !model.safety.showCard && line.isEmpty { openers }
                    inputRow
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16).fill(Ink.paper)
                .shadow(color: .black.opacity(0.4), radius: 25, y: -6).ignoresSafeArea()
        }
        .alert(voice.problem?.text ?? "", isPresented: Binding(get: { voice.problem != nil }, set: { if !$0 { voice.problem = nil } })) { Button("好") {} }
        .onAppear {
            let text: Binding<String> = $line
            voice.read = { text.wrappedValue }
            voice.write = { (t: String) in text.wrappedValue = t }
            voice.listening = listening
        }
        .onDisappear { voice.stop() }
        .onChange(of: line) { _, t in voice.edited(t); model.typed(t) }
    }

    /// 危機模式裡卡片收不掉，所以不給關閉鈕
    private var cardClose: (() -> Void)? {
        if model.safety.inCrisis || !model.safety.showCard { return nil }
        let hide: () -> Void = { model.hideCard() }
        return hide
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(DiaryDate.title(note?.at ?? Date())).font(.serif(17, bold: true)).foregroundStyle(Ink.ink)
                    if talking { Text(DiaryText.talkHint).font(.soft(.footnote)).foregroundStyle(Ink.soft) }
                }
                .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)   // 鍵盤開著、高度不夠時不要把日期壓小
                Spacer(minLength: 0)
                Button { voice.stop(); endTyping(); close() } label: {
                    Text(DiaryText.done).font(.serif(16, bold: true)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge)
                        .lineLimit(1).fixedSize().frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 12).padding(.bottom, 10)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
        .padding(.horizontal, 24)
    }

    private var messages: some View {
        ScrollViewReader { (proxy: ScrollViewProxy) in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.reading(id) == .none {
                        Text(DiaryText.saved).font(.serif(20, bold: true)).foregroundStyle(Ink.ink)
                        if worried { Text(CrisisText.checkIn).font(.serif(18)).foregroundStyle(Ink.ink) }
                    }
                    // 讓人擔心、沒送出去的那一篇，不在這裡催他給牠看
                    if !(worried && model.reading(id) == .none) { ReplyPart(model: model, id: id, show: show) }
                    ForEach(model.talk(id)) { b in TalkLine(b: b, model: model) }
                    if model.isAnswering(id) && model.phase == .waiting {
                        Text("⋯").font(.serif(20, bold: true)).foregroundStyle(Ink.soft).accessibilityLabel("牠在想")
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { if model.talkCount(id) > 0 { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: model.talk(id)) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.phase) { _, _ in if model.talkCount(id) > 0 { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: typing) { _, on in
                guard on else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
    }

    /// 不知道怎麼開口的時候，點一句就送出去
    private var openers: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DiaryText.openers, id: \.self) { (t: String) in
                    Button { _ = model.say(t, about: id) } label: {
                        Text(t).font(.soft(.subheadline)).foregroundStyle(Ink.ink).fixedSize()
                            .padding(.horizontal, 13).frame(minHeight: 44)
                            .overlay(Capsule().stroke(Ink.edge, lineWidth: 1.5)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 1)
        }
        .padding(.bottom, 10)
    }

    private var inputRow: some View {
        VStack(spacing: 6) {
            if voice.on { VoiceLine(live: voice.live) }
            if model.quotaLeft <= 10 {
                Text(model.quotaLeft > 0 ? "今天還可以說 \(model.quotaLeft) 句" : "今天的則數用完了，明天再聊").font(.soft(.caption)).foregroundStyle(Ink.soft)
            }
            HStack(alignment: .bottom, spacing: 10) {
                MicButton(on: voice.on, reduceMotion: reduceMotion) { voice.toggle() }
                TextField(DiaryText.say, text: $line, axis: .vertical)
                    .font(.serif(17)).foregroundStyle(Ink.ink).tint(Ink.ink).lineLimit(1...4).focused($typing)
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white).overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.edge, lineWidth: 1.5)))
                    .accessibilityLabel("跟牠說")
                if model.isAnswering(id) {
                    Button { model.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 16, weight: .bold)).frame(width: 50, height: 50) }
                        .buttonStyle(CoverButton()).accessibilityLabel("停止")
                } else {
                    Button { send() } label: { Image(systemName: "arrow.up").font(.system(size: 19, weight: .semibold)).frame(width: 50, height: 50) }
                        .buttonStyle(CoverButton()).disabled(!ready).accessibilityLabel("送出")
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
    }

    private func send() {
        let text: String = line
        guard ready else { return }
        voice.stop()
        if model.say(text, about: id) { line = "" }
    }
}

/// 聊的一句。單篇那一頁攤開來看的時候也用
struct TalkLine: View {
    let b: CompanionModel.Bubble
    @ObservedObject var model: CompanionModel
    var body: some View {
        switch b.role {
        case .user:
            VStack(alignment: .trailing, spacing: 2) {
                Text(b.text).font(.serif(17)).lineSpacing(4).foregroundStyle(Ink.ink).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 3, topTrailingRadius: 14).fill(Ink.mine))
                if b.failed {
                    Button { model.retry(b.id) } label: {
                        Label("再送一次", systemImage: "arrow.clockwise").font(.soft(.footnote)).foregroundStyle(Ink.ink).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(model.phase != .idle)
                }
            }
            .padding(.leading, 40).frame(maxWidth: .infinity, alignment: .trailing)
        case .cloud:
            Text(b.text).font(.serif(18)).lineSpacing(5).foregroundStyle(Ink.ink).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 16).frame(maxWidth: .infinity, alignment: .leading)
        case .note:
            Text(b.text).font(.soft(.footnote)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
