import SwiftUI
import WidgetKit

// 桌面和鎖定畫面的小工具：一朵麻糬雲、一句「寫今天的日記」，點了打開 App 直接到寫字頁（WriteLink.url，App 那邊在 ContentView.openFromLink 接）。
//
// 上面永遠只有這張圖和這句字。日記內容、心情、寫了幾篇、連續幾天都不放：鎖定畫面上誰都看得到。
// 所以它不讀 App 的任何資料，也沒有 App Group；之後要加會動的內容，先想清楚這件事。
// 麻糬的圖是 NieNie/Assets.xcassets/CoverMochi.imageset 複製過來的（ios/tools/make_mochi.py 畫的），那邊重畫了這裡要再複製一次

/// 畫面不會變，時間軸只有一格
struct WriteEntry: TimelineEntry {
    let date: Date
}

struct WriteProvider: TimelineProvider {
    func placeholder(in context: Context) -> WriteEntry { WriteEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (WriteEntry) -> Void) {
        completion(WriteEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WriteEntry>) -> Void) {
        completion(Timeline(entries: [WriteEntry(date: Date())], policy: .never))
    }
}

enum WidgetWords {
    static let line: String = "寫今天的日記"
    static let name: String = "雲朵日記"
}

struct WriteWidgetView: View {
    @Environment(\.widgetFamily) private var family: WidgetFamily

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: small
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetWords.line)
    }

    /// 桌面的底：跟 App 主畫面同一片夜空（SpaceArt 的 top、mid、bottom）
    private var sky: LinearGradient {
        let top = Color(red: 0x08 / 255.0, green: 0x0A / 255.0, blue: 0x0D / 255.0)
        let mid = Color(red: 0x15 / 255.0, green: 0x1B / 255.0, blue: 0x2C / 255.0)
        let low = Color(red: 0x3B / 255.0, green: 0x3C / 255.0, blue: 0x58 / 255.0)
        return LinearGradient(colors: [top, mid, low], startPoint: .top, endPoint: .bottom)
    }

    private var mochi: some View {
        Image(decorative: "Mochi").resizable().scaledToFit()
    }

    private var small: some View {
        VStack(spacing: 8) {
            mochi.frame(maxWidth: 104)
            Text(WidgetWords.line)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) { sky }
    }

    private var medium: some View {
        HStack(spacing: 18) {
            mochi.frame(maxWidth: 124)
            VStack(alignment: .leading, spacing: 6) {
                Text(WidgetWords.line)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(WidgetWords.name)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) { sky }
    }

    /// 鎖定畫面的圓：只有那朵雲
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            mochi.padding(9)
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    /// 鎖定畫面的長條：雲加那一句
    private var rectangular: some View {
        HStack(spacing: 8) {
            mochi.frame(width: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(WidgetWords.name).font(.headline).widgetAccentable().lineLimit(1)
                Text(WidgetWords.line).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .containerBackground(for: .widget) { Color.clear }
    }
}

@main
struct WriteWidget: Widget {
    /// 改了這個字，已經放在桌面上的那些會變成空白，要重新放一次
    static let kind: String = "WriteDiary"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WriteWidget.kind, provider: WriteProvider()) { (_: WriteEntry) in
            WriteWidgetView().widgetURL(WriteLink.url)
        }
        .configurationDisplayName(WidgetWords.line)
        .description("點一下，直接翻到今天那一頁。上面不會出現你寫的任何東西。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
