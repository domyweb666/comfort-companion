import SwiftUI
import UIKit

/// 日記本的顏色和字。只有日記相關的畫面用：主畫面那本書、寫字頁、跟牠聊、日記本、單篇。設計稿 2026-12-28
enum Ink {
    static let paper = Color(uiColor: UIColor(hex: 0xF3F4F8))
    static let ink = Color(uiColor: UIColor(hex: 0x1E2440))
    static let soft = Color(uiColor: UIColor(hex: 0x565D7C))
    static let line = Color(uiColor: UIColor(hex: 0xD5D9E6))
    /// 按鈕和輸入列的框，比 line 深，看得出來可以按
    static let edge = Color(uiColor: UIColor(hex: 0x8C93AE))
    static let cover = Color(uiColor: UIColor(hex: 0x1B2242))
    static let coverBack = Color(uiColor: UIColor(hex: 0x39436F))
    /// 封面上燙銀的線和字
    static let foil = Color(uiColor: UIColor(hex: 0xCDD4EA))
    static let rose = Color(uiColor: UIColor(hex: 0xD9858F))
    static let mine = Color(uiColor: UIColor(hex: 0xDDE2F1))
    static let danger = Color(uiColor: UIColor(hex: 0xA8323E))
}

extension Font {
    /// 思源宋體（Resources/fonts，ios/tools/make_fonts.py 切的）。跟著系統字級放大
    static func serif(_ size: CGFloat, bold: Bool = false, _ style: Font.TextStyle = .body) -> Font {
        .custom(bold ? "NotoSerifTC-SemiBold" : "NotoSerifTC-Regular", size: size, relativeTo: style)
    }
    /// 不跟著系統字級放大的：畫在書上的字
    static func serifFixed(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "NotoSerifTC-SemiBold" : "NotoSerifTC-Regular", fixedSize: size)
    }
}

/// 日期的寫法：台北時區，跟 DiaryRules 一樣
enum DiaryDate {
    private static let months: [String] = ["一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
    private static let days: [String] = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
    private static func parts(_ d: Date) -> DateComponents {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        return c.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: d)
    }
    static func day(_ d: Date) -> String { "\(parts(d).day ?? 1)" }
    static func month(_ d: Date) -> String { monthName(parts(d).month ?? 1) }
    static func monthName(_ m: Int) -> String { months[max(1, min(12, m)) - 1] }
    static func weekday(_ d: Date) -> String { days[max(1, min(7, parts(d).weekday ?? 1)) - 1] }
    /// 「晚上 9:41」
    static func time(_ d: Date) -> String {
        let p = parts(d)
        let h: Int = p.hour ?? 0, m: Int = p.minute ?? 0
        let name: String
        switch h {
        case 0..<5: name = "凌晨"
        case 5..<11: name = "早上"
        case 11..<13: name = "中午"
        case 13..<18: name = "下午"
        default: name = "晚上"
        }
        let h12: Int = h == 0 ? 12 : (h > 12 ? h - 12 : h)
        return "\(name) \(h12):" + (m < 10 ? "0\(m)" : "\(m)")
    }
    /// 「十二月 28 日」
    static func title(_ d: Date) -> String { "\(month(d)) \(day(d)) 日" }
}

/// 紙的左上角那一塊：大大的幾號、月份、星期和時間
struct DateBlock: View {
    let date: Date
    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            Text(DiaryDate.day(date)).font(.serifFixed(68)).kerning(-2)
                .frame(height: 58)   // 字型上下留白很多，照數字看得到的高度算
            VStack(alignment: .leading, spacing: 2) {
                Text(DiaryDate.month(date)).font(.serifFixed(18, bold: true))
                Text(DiaryDate.weekday(date) + "　" + DiaryDate.time(date)).font(.system(size: 13)).foregroundStyle(Ink.soft)
            }
        }
        .foregroundStyle(Ink.ink)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DiaryRules.dayText(date) + " " + DiaryRules.timeText(date))
    }
}

/// 垂在紙上緣的書籤：標成好時刻。點了就標，不問原因
struct Ribbon: View {
    let on: Bool
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            VStack(spacing: 4) {
                RibbonShape().fill(on ? Ink.rose : Color.clear)
                    .overlay(RibbonShape().stroke(on ? Ink.rose : Ink.edge, lineWidth: 1.5))
                    .frame(width: 20, height: on ? 74 : 66)
                Text(DiaryText.good).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.soft)
            }
            .frame(width: 52, alignment: .top).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DiaryText.good)
        .accessibilityValue(on ? "已標記" : "沒有標記")
        .accessibilityHint("點兩下切換")
    }
}

struct RibbonShape: Shape {
    func path(in r: CGRect) -> Path {
        let notch: CGFloat = r.width * 0.46
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - notch))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// 封面上那朵雲的外框（設計稿的 150×104）
struct FoilCloud: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x / 150 * r.width, y: r.minY + y / 104 * r.height) }
        func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ e: CGFloat, _ f: CGFloat) {
            p.addCurve(to: at(e, f), control1: at(a, b), control2: at(c, d))
        }
        p.move(to: at(26, 92))
        curve(8, 92, 3, 76, 12, 66); curve(17, 60, 25, 58, 27, 50); curve(29, 36, 42, 31, 53, 32)
        curve(58, 14, 74, 5, 88, 11); curve(100, 16, 103, 28, 107, 35); curve(122, 35, 130, 45, 131, 57)
        curve(146, 63, 151, 78, 142, 87); curve(135, 94, 118, 91, 104, 90); curve(78, 88, 50, 95, 26, 92)
        p.closeSubpath()
        // 眼睛和嘴
        p.move(to: at(64, 60)); p.addLine(to: at(64, 66))
        p.move(to: at(92, 59)); p.addLine(to: at(92, 65))
        p.move(to: at(75, 68)); p.addQuadCurve(to: at(83, 68), control: at(79, 72))
        return p
    }
}

/// 紙左邊靠書背的那道陰影
struct Gutter: View {
    var body: some View {
        LinearGradient(colors: [Ink.ink.opacity(0.16), Ink.ink.opacity(0)], startPoint: .leading, endPoint: .trailing)
            .frame(width: 22).frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 畫在書上的橫線（不會捲動的那種）
struct Rules: View {
    var gap: CGFloat = RuledTextView.baseLine
    var body: some View {
        Canvas { (g: inout GraphicsContext, size: CGSize) in
            var p = Path()
            var y: CGFloat = gap - 0.5
            while y < size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += gap }
            g.stroke(p, with: .color(Ink.line), lineWidth: 1)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 日記本和單篇：後面是星空，紙從導覽列下面開始
struct SkyPage: ViewModifier {
    private static var small: UIImage?
    private static func sky() -> UIImage {
        if let im = small { return im }
        let im = SpaceArt.sky(size: UIScreen.main.bounds.size)
        small = im
        return im
    }
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16).fill(Ink.paper)
                    .overlay(alignment: .leading) { Gutter() }
                    .ignoresSafeArea(edges: .bottom)
            }
            .background { Image(uiImage: SkyPage.sky()).resizable().scaledToFill().ignoresSafeArea().accessibilityHidden(true) }
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// 寫日記和聊天那兩頁的實心按鈕
struct CoverButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.white)
            .background(RoundedRectangle(cornerRadius: 8).fill(Ink.cover))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

// MARK: 有橫線的紙

/// 每一行一樣高、行跟行之間有線的 UITextView。線跟著字一起捲。
/// 用舊的排版（TextKit 1）：行高固定的時候，字跟線對得比較準
final class RuledTextView: UITextView {
    static let baseSize: CGFloat = 18
    static let baseLine: CGFloat = 38
    private let rules = RuleLines()
    private(set) var gap: CGFloat = RuledTextView.baseLine
    private let store: NSTextStorage

    /// 自己把 TextKit 1 那一串組起來。不要用 UITextView(usingTextLayoutManager: false)：它從 Objective-C 那邊生出來，
    /// 這個類別自己的欄位（rules）不會初始化，一碰就當掉（2026-12-28 模擬器上每次都當）
    init() {
        let s = NSTextStorage()
        let m = NSLayoutManager()
        let c = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        c.widthTracksTextView = true
        m.addTextContainer(c)
        s.addLayoutManager(m)
        store = s
        super.init(frame: .zero, textContainer: c)
    }
    required init?(coder: NSCoder) { fatalError("RuledTextView 只從程式裡建") }

    static func make(editable: Bool) -> RuledTextView {
        let v = RuledTextView()
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.isEditable = editable
        v.isScrollEnabled = editable
        v.keyboardDismissMode = .interactive
        v.alwaysBounceVertical = editable
        v.tintColor = UIColor(hex: 0x1E2440)
        v.rules.isUserInteractionEnabled = false
        v.rules.backgroundColor = .clear
        v.rules.contentMode = .redraw
        v.insertSubview(v.rules, at: 0)
        v.restyle()
        return v
    }

    private func attributes() -> [NSAttributedString.Key: Any] {
        let metrics = UIFontMetrics(forTextStyle: .body)
        let size: CGFloat = min(metrics.scaledValue(for: RuledTextView.baseSize), 40)
        gap = (size / RuledTextView.baseSize * RuledTextView.baseLine).rounded()
        let font: UIFont = UIFont(name: "NotoSerifTC-Regular", size: size) ?? .systemFont(ofSize: size)
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = gap
        p.maximumLineHeight = gap
        return [.font: font, .foregroundColor: UIColor(hex: 0x1E2440), .paragraphStyle: p, .baselineOffset: max(0, (gap - font.lineHeight) / 2)]
    }
    /// 字級變了、或剛做好：把現在的字照新的大小排一次
    func restyle() { put(text ?? "") }
    /// 換成這一段字（不是使用者打的）
    func put(_ s: String) {
        let a: [NSAttributedString.Key: Any] = attributes()
        attributedText = NSAttributedString(string: s, attributes: a)
        typingAttributes = a
        rules.gap = gap
        setNeedsLayout()
    }
    func scrollToEnd() { scrollRangeToVisible(NSRange(location: (text as NSString).length, length: 0)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let from: CGFloat = (contentOffset.y / gap).rounded(.down) * gap
        let to = CGRect(x: 0, y: from, width: bounds.width, height: bounds.height + gap * (isScrollEnabled ? 2 : 0))
        if rules.frame != to { rules.frame = to }
        sendSubviewToBack(rules)
    }

    final class RuleLines: UIView {
        var gap: CGFloat = RuledTextView.baseLine { didSet { if gap != oldValue { setNeedsDisplay() } } }
        override func draw(_ rect: CGRect) {
            guard let c = UIGraphicsGetCurrentContext() else { return }
            c.setFillColor(UIColor(hex: 0xD5D9E6).cgColor)
            var y: CGFloat = gap - 1
            while y < bounds.height { c.fill(CGRect(x: 0, y: y, width: bounds.width, height: 1)); y += gap }
        }
    }
}

/// 寫字的紙。寫日記頁和改日記頁共用。typing：鍵盤開著沒，兩邊都能改
struct DiaryPaper: UIViewRepresentable {
    @Binding var text: String
    @Binding var typing: Bool
    var hint: String = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: DiaryPaper
        var typeSize: DynamicTypeSize?
        init(_ p: DiaryPaper) { parent = p }
        func textViewDidChange(_ v: UITextView) { if parent.text != v.text { parent.text = v.text } }
        func textViewDidBeginEditing(_ v: UITextView) { if !parent.typing { parent.typing = true } }
        func textViewDidEndEditing(_ v: UITextView) { if parent.typing { parent.typing = false } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> RuledTextView {
        let v = RuledTextView.make(editable: true)
        v.delegate = context.coordinator
        v.accessibilityLabel = "日記"
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return v
    }

    func updateUIView(_ v: RuledTextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if v.accessibilityHint != hint { v.accessibilityHint = hint }
        // 注音還在選字的時候不能從外面換掉整段字
        if v.text != text && v.markedTextRange == nil {
            v.put(text)
            DispatchQueue.main.async { [weak v] in v?.scrollToEnd() }   // 用講的：新的字在最後面
        }
        if c.typeSize != typeSize { if c.typeSize != nil { v.restyle() }; c.typeSize = typeSize }
        guard typing != v.isFirstResponder else { return }
        let want: Bool = typing
        DispatchQueue.main.async { [weak v, weak c] in
            guard let v, let c, c.parent.typing == want, v.isFirstResponder != want else { return }
            if want { _ = v.becomeFirstResponder() } else { _ = v.resignFirstResponder() }
        }
    }
}

/// 存好的日記，一樣寫在有線的紙上。可以選字複製，不能改
struct RuledText: UIViewRepresentable {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    final class Coordinator { var typeSize: DynamicTypeSize? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> RuledTextView {
        let v = RuledTextView.make(editable: false)
        v.accessibilityLabel = "日記"
        return v
    }
    func updateUIView(_ v: RuledTextView, context: Context) {
        if v.text != text || context.coordinator.typeSize != typeSize { v.put(text) }
        context.coordinator.typeSize = typeSize
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: RuledTextView, context: Context) -> CGSize? {
        guard let w = proposal.width, w > 0, w < 10_000 else { return nil }
        let h: CGFloat = v.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        return CGSize(width: w, height: ceil(h))
    }
}

/// 收鍵盤。注音還在選的字會先落下來，之後讀草稿才是完整的
@MainActor func endTyping() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
