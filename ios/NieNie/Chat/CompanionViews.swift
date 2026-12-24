import SwiftUI

extension Font {
    /// 聊天和說明的字跟著系統字級放大
    static func soft(_ style: Font.TextStyle, _ weight: Font.Weight = .medium) -> Font { .system(style, design: .rounded).weight(weight) }
}
extension Palette {
    static let paper = Color(red: 0xFB / 255, green: 0xF7 / 255, blue: 0xF1 / 255)
    static let mine = Color(red: 0xDC / 255, green: 0xE8 / 255, blue: 0xD6 / 255)
    static let care = Color(red: 0xFB / 255, green: 0xE6 / 255, blue: 0xDF / 255)
}

/// 收起來時的下面那一條：輸入列、「寫日記」和「一起呼吸」。三顆排同一排，高度跟原本一樣
struct DockBar: View {
    @ObservedObject var model: CompanionModel
    var talk: () -> Void
    var diary: () -> Void
    var body: some View {
        // 螢幕窄或字放大、三顆的字排不下時，「寫日記」換成一個圖示
        ViewThatFits(in: .horizontal) {
            row(words: true)
            row(words: false)
        }
    }
    private func row(words: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: talk) {
                Text("跟牠說說話…").font(.soft(.body)).foregroundStyle(Palette.inkSoft).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).frame(minHeight: 50)
            }
            .buttonStyle(ChipStyle())
            Button(action: diary) {
                if words {
                    Text("寫日記").font(.soft(.body, .bold)).lineLimit(1).padding(.horizontal, 14).frame(minHeight: 50)
                } else {
                    Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .bold)).frame(width: 50, height: 50)
                }
            }
            .buttonStyle(ChipStyle(circle: !words))
            .accessibilityLabel("寫日記")
            Button { model.startBreathing() } label: {
                Text("一起呼吸").font(.soft(.body, .bold)).lineLimit(1).padding(.horizontal, 16).frame(minHeight: 50)
            }
            .buttonStyle(ChipStyle())
        }
    }
}

/// 聊天抽屜。上緣固定，鍵盤出來時只有下緣往上，雲朵不會被蓋住
struct ChatDrawer: View {
    @ObservedObject var model: CompanionModel
    var reduceMotion: Bool
    /// 「寫完感覺怎麼樣？」按過略過的那幾篇。放在外面，抽屜收起再打開不會又問一次
    @Binding var skipped: Set<UUID>
    var openDiary: (UUID) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            handle
            if model.safety.showCard {
                // tight：抽屜裡卡片上下收緊一點，下面的對話清單多 14pt 高
                CrisisCard(compact: focused, close: cardClose, tight: true)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if model.locked {
                // 鎖著：對話內容和輸入列都收起來，專線卡片留著
                LockedView(model: model)
            } else {
                list
                if let o = model.offer { offerRow(o) }
                inputRow
            }
        }
        .background(Palette.paper.clipShape(UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)).shadow(color: .black.opacity(0.10), radius: 10, y: -2).ignoresSafeArea(edges: .bottom))
    }

    /// 危機模式裡卡片收不掉，所以不給關閉鈕
    private var cardClose: (() -> Void)? {
        if model.safety.inCrisis { return nil }
        let hide: () -> Void = { model.hideCard() }
        return hide
    }

    private var handle: some View {
        ZStack {
            Capsule().fill(Palette.inkSoft.opacity(0.35)).frame(width: 40, height: 5)
            HStack {
                if model.backend.isFake { Text("試用版：回覆是固定的").font(.soft(.caption2)).foregroundStyle(Palette.inkSoft) }
                Spacer()
                Button { close() } label: { Image(systemName: "chevron.down").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink).frame(width: 44, height: 40) }
                    .accessibilityLabel("收起聊天")
            }
            .padding(.leading, 18).padding(.trailing, 8)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 40 { close() } })
    }
    private func close() { focused = false; model.open = false }

    /// 日記的回覆下面要放什麼：還沒答就問「寫完感覺怎麼樣？」，答了更難受就留一行字
    private struct FeltSpot {
        let bubble: UUID    // 放在哪一則下面
        let diary: UUID
        let worse: Bool
    }
    /// 只看最後一篇日記，而且後面還沒有接著聊別的；牠回完才出現。碰到危機等級 2 以上的那篇不問
    private var feltSpot: FeltSpot? {
        guard model.phase == .idle else { return nil }
        let all: [CompanionModel.Bubble] = model.bubbles
        guard let i = all.lastIndex(where: { $0.role == .user }), let d = all[i].diary else { return nil }
        guard let note = model.diaries.first(where: { $0.id == d }), note.reply != nil, note.level < 2 else { return nil }
        var spot: UUID? = nil
        var k: Int = i + 1
        while k < all.count {
            if all[k].role == .cloud { spot = all[k].id }
            k += 1
        }
        guard let s = spot else { return nil }
        guard let felt = note.after else {
            if skipped.contains(d) { return nil }
            return FeltSpot(bubble: s, diary: d, worse: false)
        }
        if felt < 0 { return FeltSpot(bubble: s, diary: d, worse: true) }
        return nil
    }
    @ViewBuilder private func feltView(_ s: FeltSpot) -> some View {
        if s.worse {
            Text(DiaryText.feltWorse).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        } else {
            DiaryFeltRow(pick: { (v: Int) in model.feltAfter(s.diary, v) }, skip: { _ = skipped.insert(s.diary) })
                .padding(.top, 2)
        }
    }

    /// 對話清單上緣淡出的高度；清單最上面也留這麼多，沒捲動時第一則不會被淡到
    private static let topFade: CGFloat = 20
    /// 專線卡片開著時清單很短，捲到底之後最新那則回覆的第一行（危機的固定開頭）剛好落在最上面：
    /// 淡出縮到很短，那一行才不會被淡掉（2026-12-24 截圖 crisisoffline3 看到的）
    private static let topFadeCard: CGFloat = 6
    private var list: some View {
        let spot: FeltSpot? = feltSpot
        let fade: CGFloat = model.safety.showCard ? ChatDrawer.topFadeCard : ChatDrawer.topFade
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.bubbles) { b in
                        BubbleView(b: b, model: model, openDiary: openDiary).id(b.id)
                        if let s = spot, s.bubble == b.id { feltView(s) }
                    }
                    if model.phase == .waiting { waiting }
                    if model.fresh && model.phase == .idle && !model.safety.inCrisis { quick }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 14).padding(.top, fade).padding(.bottom, 6)
            }
            // 上緣淡出：捲到底時最上面那一則如果只露出一截，是慢慢淡掉，不是被上面的專線卡片切一刀
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.black.opacity(0), Color.black], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                    Color.black
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.bubbles) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.phase) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.diaries) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: focused) { _, _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }
    private var waiting: some View {
        HStack { Text("⋯").font(.soft(.title3, .bold)).foregroundStyle(Palette.inkSoft).padding(.horizontal, 14).padding(.vertical, 4).background(Capsule().fill(.white)); Spacer() }
            .accessibilityLabel("牠在想")
    }
    private var quick: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(CompanionModel.Quick.allCases) { q in
                Button { model.pick(q) } label: { Text(q.rawValue).font(.soft(.subheadline, .bold)).padding(.horizontal, 14).frame(minHeight: 40) }
                    .buttonStyle(ChipStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }

    @ViewBuilder private func offerRow(_ o: TurnResult.Offer) -> some View {
        HStack(spacing: 8) {
            switch o {
            case .breathe:
                Button { focused = false; model.startBreathing() } label: { Text("跟牠一起呼吸一下").font(.soft(.subheadline, .bold)).padding(.horizontal, 14).frame(minHeight: 40) }.buttonStyle(ChipStyle())
            case .askMode:
                Button { model.chooseMode(advice: false) } label: { Text("先聽我說").font(.soft(.subheadline, .bold)).padding(.horizontal, 14).frame(minHeight: 40) }.buttonStyle(ChipStyle())
                Button { model.chooseMode(advice: true) } label: { Text("陪我想辦法").font(.soft(.subheadline, .bold)).padding(.horizontal, 14).frame(minHeight: 40) }.buttonStyle(ChipStyle())
            }
            Spacer()
            Button { model.dismissOffer() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.inkSoft).frame(width: 44, height: 40) }.accessibilityLabel("不用")
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.bottom, 4)
    }

    private var inputRow: some View {
        VStack(spacing: 4) {
            if model.quotaLeft <= 10 { Text(model.quotaLeft > 0 ? "今天還可以說 \(model.quotaLeft) 句" : "今天的則數用完了，明天再聊").font(.soft(.caption)).foregroundStyle(Palette.inkSoft) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("跟牠說說話…", text: $model.draft, axis: .vertical)
                    .font(.soft(.body)).lineLimit(1...4).focused($focused)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 22).fill(.white).overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.ink, lineWidth: 2)))
                    .onChange(of: model.draft) { _, t in model.typed(t) }
                if model.phase == .idle {
                    Button { model.sendDraft() } label: { Image(systemName: "arrow.up").font(.system(size: 18, weight: .heavy)).frame(width: 46, height: 46) }
                        .buttonStyle(ChipStyle(circle: true)).disabled(!model.canSend).opacity(model.canSend ? 1 : 0.45).accessibilityLabel("送出")
                } else {
                    Button { model.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 16, weight: .heavy)).frame(width: 46, height: 46) }
                        .buttonStyle(ChipStyle(circle: true)).accessibilityLabel("停止")
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
    }
}

private struct BubbleView: View {
    let b: CompanionModel.Bubble
    @ObservedObject var model: CompanionModel
    var openDiary: (UUID) -> Void
    var body: some View {
        switch b.role {
        case .user:
            VStack(alignment: .trailing, spacing: 2) {
                if let d = b.diary {
                    // 日記那一則畫成卡片，點了開那一篇
                    HStack { Spacer(minLength: 48); DiaryCard(model: model, id: d, fallback: b.text, at: b.at, open: openDiary) }
                } else {
                    HStack { Spacer(minLength: 48); text.background(RoundedRectangle(cornerRadius: 18).fill(Palette.mine)) }
                }
                if b.failed {
                    Button { model.retry(b.id) } label: { Label("再送一次", systemImage: "arrow.clockwise").font(.soft(.footnote, .bold)).foregroundStyle(Palette.ink).frame(minHeight: 44) }
                        .disabled(model.phase != .idle)
                }
            }
        case .cloud:
            VStack(alignment: .leading, spacing: 2) {
                HStack { text.background(RoundedRectangle(cornerRadius: 18).fill(.white)); Spacer(minLength: 48) }
                if let m = b.memory, model.canAnswer(b) {
                    HStack(spacing: 16) {
                        small("繼續記", label: "繼續記這件事") { model.keepOngoing(m) }
                        small("忘掉", label: "忘掉這件事") { model.forget(m) }
                    }
                    .padding(.horizontal, 4)
                }
            }
        case .note:
            HStack(spacing: 8) {
                Text(b.text).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                if let a = b.action { actionButton(a) }
            }
            .frame(maxWidth: .infinity, alignment: b.memory == nil ? .center : .leading)
        }
    }
    @ViewBuilder private func actionButton(_ a: CompanionModel.Bubble.Action) -> some View {
        switch a {
        case .forget:
            small("不要記", label: "不要記這件事") { if let m = b.memory { model.forget(m) } }
        case .undo(let old):
            small("改回去", label: "改回去，原本是\(old.content)") { model.undoUpdate(b.id) }
        }
    }
    /// 訊息旁邊的小字按鈕，按得到的範圍至少 44pt。label：旁白念的，開頭跟看到的字一樣
    private func small(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.soft(.footnote, .bold)).foregroundStyle(Palette.ink).fixedSize()
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
    private var text: some View {
        Text(b.text).font(.soft(.body)).foregroundStyle(Palette.ink).textSelection(.enabled).padding(.horizontal, 14).padding(.vertical, 10)
    }
}

/// 撥號。沒有電話功能的裝置會把號碼寫出來
private struct CallButton<L: View>: View {
    let number: String
    @ViewBuilder var label: () -> L
    @Environment(\.openURL) private var openURL
    @State private var failed = false
    var body: some View {
        Button {
            guard let u = URL(string: "tel:\(number)") else { return }
            openURL(u) { ok in if !ok { failed = true } }
        } label: { label() }
        .alert(CrisisText.cannotCall(number), isPresented: $failed) { Button("好") {} }
    }
}

/// 聊天上方固定的專線卡片。鍵盤開著時縮成一排號碼
struct CrisisCard: View {
    var compact = false
    var close: (() -> Void)?
    /// 聊天抽屜裡用：上下留白和行距收緊（共少 14pt），讓下面的對話清單高一點。每顆電話按鈕的高度不變（至少 44pt）
    var tight: Bool = false
    var body: some View {
        let gap: CGFloat = tight ? 6 : 8
        let edge: CGFloat = tight ? 8 : 12
        return VStack(alignment: .leading, spacing: gap) {
            HStack {
                Text(CrisisText.cardTitle).font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink)
                Spacer()
                if let close { Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.inkSoft).frame(width: 36, height: 28) }.accessibilityLabel("收起專線卡片") }
            }
            if compact {
                HStack(spacing: 6) { ForEach(CrisisText.lines + CrisisText.urgent) { l in chip(l, name: false) } }
            } else {
                HStack(spacing: 6) { ForEach(CrisisText.lines) { l in chip(l, name: true) } }
                HStack(spacing: 6) { ForEach(CrisisText.urgent) { l in chip(l, name: true) } }
                Text(CrisisText.cardNote + CrisisText.cardHours).font(.soft(.caption)).foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, edge)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.care))
    }
    private func chip(_ l: CrisisText.Line, name: Bool) -> some View {
        CallButton(number: l.number) {
            VStack(spacing: 0) {
                Text(l.number).font(.soft(.headline, .heavy))
                if name { Text(l.name).font(.soft(.caption2)).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .foregroundStyle(Palette.ink).frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 12).fill(.white))
        }
        .accessibilityLabel("打 \(l.number)，\(l.name)，\(l.hours)")
    }
}

/// 一起呼吸：按著吸、放開吐，照自己的速度也行
struct BreatheView: View {
    @ObservedObject var model: CompanionModel
    var tap: () -> Void     // 吸氣開始時手機輕震一下
    @State private var held = false
    @State private var since = Date()
    var body: some View {
        VStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 0.25)) { c in
                Text(words(c.date.timeIntervalSince(since))).font(.soft(.title3, .bold)).foregroundStyle(Palette.ink)
                    .padding(.horizontal, 18).padding(.vertical, 9).background(Capsule().fill(.white.opacity(0.92)))
            }
            HStack(alignment: .center, spacing: 18) {
                Color.clear.frame(width: 46, height: 46)
                Text(held ? "放開" : "按住").font(.soft(.title3, .heavy)).foregroundStyle(Palette.ink)
                    .frame(width: 116, height: 116)
                    .background(Circle().fill(held ? Palette.mine : .white).overlay(Circle().stroke(Palette.ink, lineWidth: 2.5)))
                    .contentShape(Circle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in set(true) }.onEnded { _ in set(false) })
                    .accessibilityElement().accessibilityLabel(held ? "吐氣" : "吸氣").accessibilityAddTraits(.isButton)
                    .accessibilityHint("點兩下換吸氣或吐氣").accessibilityAction { set(!held) }
                Button { set(false); model.breathing = false } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 46, height: 46) }
                    .buttonStyle(ChipStyle(circle: true)).accessibilityLabel("結束一起呼吸")
            }
        }
        .onDisappear { set(false) }
        .onChange(of: model.demoHold) { (_: Bool, on: Bool) in set(on) }   // 截圖用，平常不會變
    }
    private func words(_ s: TimeInterval) -> String {
        if held { return s < CompanionMind.K.inhale ? "慢慢吸氣" : "吸飽了，放開" }
        return began && s < CompanionMind.K.exhale ? "慢慢吐氣" : "按住，跟牠一起吸氣"
    }
    @State private var began = false
    private func set(_ on: Bool) {
        guard on != held else { return }
        began = true; held = on; since = Date(); model.hold(on)
        if on { tap() }
    }
}
