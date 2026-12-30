import ImageIO
import PhotosUI
import SwiftUI
import UIKit

// 寫字頁多出來的三樣的畫面：一篇一張照片、單篇頁日期下面那一行（地點和步數）、設定裡的三個開關。
// 算的和碰檔案的在 Companion/DiaryInput.swift，定位和計步在 Companion/DayContext.swift。
// 照片、地點、步數都只留在手機上，不會送給 AI

/// 這幾個畫面上給人看的字
enum InputText {
    static let addPhoto: String = "加一張照片"
    static let changePhoto: String = "換一張照片"
    static let dropPhoto: String = "拿掉照片"
    /// 縮圖旁邊那一行。小鎖就在下面，要講清楚照片跟「牠會讀這篇」沒有關係
    static let photoStays: String = "照片只留在手機上，牠看不到"
    static let photoLoading: String = "照片放進來中…"
    static let photoFailed: String = "這張照片放不進來，換一張試試。"
    static let hasPhoto: String = "有照片"
    static let askDrop: String = "拿掉這張照片？日記的字還在，照片救不回來。"
    /// 日記本最下面：存出來的那一份沒有照片
    static let exportNoPhoto: String = "存出來的那一份只有字，照片不會跟著走。"

    static let section: String = "寫日記的時候"
    static let prompts: String = "紙空著時給我一句題目"
    static let place: String = "記下我大概在哪裡"
    static let steps: String = "記下那天走了幾步"
    static let sectionFoot: String = "地點只記到「台北市大安區」這麼粗，步數是那天走到存檔那一刻的數字。兩樣都只存在這支手機上，不會給牠看。"
    static let placeDenied: String = "定位沒有打開。到 iPhone 的「設定」裡讓雲朵日記用位置，再回來開。"
    static let stepsDenied: String = "「動作與健身」沒有打開。到 iPhone 的「設定」裡允許，再回來開。"
    static let stepsNone: String = "這支手機數不了步數。"
}

/// 把選到的照片縮小、讀回來
enum PhotoImage {
    /// 縮到長邊最多 side 像素。不把原圖整張解開（原圖可能幾千萬像素），方向會轉正
    static func scaled(_ data: Data, side: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
    /// 要存進手機的版本：長邊 1600 的 JPEG。重新畫過一次，原圖裡的拍攝地點這類資訊不會跟進來
    static func shrink(_ data: Data) -> Data? {
        scaled(data, side: PhotoRules.longSide)?.jpegData(compressionQuality: CGFloat(PhotoRules.quality))
    }
}

/// 寫字頁上還沒存的那一張。選了就縮小存成檔案（PhotoFiles 的 draft），App 被收掉再打開還在；日記存成了才改名成那一篇的
@MainActor final class DraftPhoto: ObservableObject {
    /// PhotosPicker 選到的。系統的選照片畫面在 App 外面跑，不需要相簿權限
    @Published var picked: PhotosPickerItem? { didSet { if let p = picked { load(p) } } }
    @Published private(set) var thumb: UIImage?
    @Published private(set) var busy: Bool = false
    @Published var failed: Bool = false

    /// 縮圖的邊長（像素）
    private static let thumbSide: Int = 240

    /// 寫字頁每打開一次就建一個：上次選了還沒存的那一張拿回來
    init() {
        if let d = CompanionStore.photos()?.draft() { thumb = PhotoImage.scaled(d, side: Self.thumbSide) }
    }

    func remove() {
        CompanionStore.photos()?.dropDraft()
        thumb = nil
        picked = nil
        busy = false
    }

    /// 日記存成了：這一張變成那一篇的。沒有照片回 false
    func keep(as id: UUID) -> Bool {
        guard thumb != nil, let files = CompanionStore.photos() else { return false }
        let ok: Bool = files.keepDraft(as: id)
        thumb = nil
        picked = nil
        return ok
    }

    private func load(_ item: PhotosPickerItem) {
        busy = true
        Task { @MainActor in
            var small: Data? = nil
            if let raw = try? await item.loadTransferable(type: Data.self) {
                small = await Task.detached(priority: .userInitiated) { PhotoImage.shrink(raw) }.value
            }
            // 中途又換了一張：讓後面那一張接手。中途拿掉了：不用放了
            guard picked == item else { if picked == nil { busy = false }; return }
            busy = false
            guard let d = small, let files = CompanionStore.photos(), files.saveDraft(d) else { failed = true; picked = nil; return }
            thumb = PhotoImage.scaled(d, side: Self.thumbSide)
        }
    }
}

/// 寫字頁下面那一排的照片按鈕
struct DraftPhotoButton: View {
    @ObservedObject var photo: DraftPhoto
    var body: some View {
        PhotosPicker(selection: $photo.picked, matching: .images) {
            ZStack {
                Circle().strokeBorder(Ink.ink, lineWidth: 1.5)
                Image(systemName: "photo").font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.ink)
            }
            .frame(width: 50, height: 50).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(photo.thumb == nil ? InputText.addPhoto : InputText.changePhoto)
        .alert(InputText.photoFailed, isPresented: $photo.failed) { Button("好") {} }
    }
}

/// 寫字頁上選好的那一張：縮圖、一行字、拿掉的叉叉。鎖著的時候不顯示
struct DraftPhotoChip: View {
    @ObservedObject var photo: DraftPhoto
    let locked: Bool
    var body: some View {
        // 沒有照片、鎖著的時候什麼都不放，版面跟沒有這個功能時一樣
        if !locked {
            if photo.busy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(InputText.photoLoading).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                }
                .frame(minHeight: 44).padding(.top, 6)
            } else if let img = photo.thumb {
                HStack(spacing: 10) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Ink.edge, lineWidth: 1))
                        .accessibilityHidden(true)
                    Text(InputText.photoStays).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Button { photo.remove() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Ink.soft)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(InputText.dropPhoto)
                }
                .padding(.top, 6)
            }
        }
    }
}

/// 存成之後補上照片、地點、步數。寫字頁存好一篇就叫一次
enum DiaryExtras {
    /// 寫字頁打開時：開了「記地點」就先開始找，存的時候才不用等
    @MainActor static func warm() { DayContext.shared.warm() }

    /// 照片馬上搬過去；地點和步數慢慢拿，拿到再補上，不擋存檔，拿不到就算了
    @MainActor static func attach(to id: UUID, photo: DraftPhoto, model: CompanionModel) {
        if photo.keep(as: id) { model.noteExtras(id, photo: true) }
        let wantPlace: Bool = InputPrefs.placeOn, wantSteps: Bool = InputPrefs.stepsOn
        guard wantPlace || wantSteps else { return }
        Task { @MainActor in
            let got = await DayContext.shared.read(place: wantPlace, steps: wantSteps)
            if got.place != nil || got.steps != nil { model.noteExtras(id, place: got.place, steps: got.steps) }
        }
    }
}

extension CompanionModel {
    /// 把一篇的照片拿掉。字、牠回的話都不動
    func dropPhoto(_ id: UUID) {
        CompanionStore.photos()?.remove(id)
        noteExtras(id, photo: false)
    }
}

/// 單篇那一頁，日期下面那一行小字：「台北市大安區 · 4,321 步」。沒得寫就什麼都沒有
struct EntryDayLine: View {
    let note: DiaryNote
    var body: some View {
        if let line = DayLine.text(place: note.place, steps: note.steps) {
            Text(line).font(.system(size: 13)).foregroundStyle(Ink.soft).padding(.top, 8)
        }
    }
}

/// 日記本清單那一列的小記號
struct PhotoMark: View {
    var body: some View {
        Image(systemName: "photo").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.soft)
            .accessibilityLabel(InputText.hasPhoto)
    }
}

/// 單篇那一頁的照片，點了放大。這一頁鎖著時外面整頁換成 LockedView，照片跟著看不到
struct EntryPhoto: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    @State private var image: UIImage?
    @State private var big: Bool = false

    var body: some View {
        Group {
            if let img = image {
                Button { big = true } label: {
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: Ink.ink.opacity(0.14), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("這篇的照片").accessibilityHint("點兩下放大")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: id) { image = await EntryPhoto.load(id) }
        .fullScreenCover(isPresented: $big) {
            PhotoViewer(model: model, id: id, image: image) { big = false }
        }
    }

    /// 檔案讀進來、解開都不在主執行緒上做
    @MainActor static func load(_ id: UUID) async -> UIImage? {
        guard let files = CompanionStore.photos() else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let d = files.data(id) else { return nil }
            return PhotoImage.scaled(d, side: PhotoRules.longSide)
        }.value
    }
}

/// 照片放大看：兩指可以拉大，點兩下回原本大小。蓋在別的頁上面，鎖和遮罩都要自己再放一次
struct PhotoViewer: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    let image: UIImage?
    var close: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var askDrop: Bool = false

    var body: some View {
        ZStack {
            if model.locked {
                Palette.paper.ignoresSafeArea()
                LockedView(model: model)
            } else {
                Color.black.ignoresSafeArea()
                if let img = image {
                    Image(uiImage: img).resizable().scaledToFit()
                        .scaleEffect(min(5, max(1, zoom * pinch)))
                        .gesture(MagnifyGesture()
                            .onChanged { (v: MagnifyGesture.Value) in pinch = v.magnification }
                            .onEnded { (_: MagnifyGesture.Value) in zoom = min(5, max(1, zoom * pinch)); pinch = 1 })
                        .onTapGesture(count: 2) { zoom = 1; pinch = 1 }
                        .accessibilityLabel("這篇的照片")
                }
                VStack(spacing: 0) {
                    HStack {
                        Button(action: close) {
                            Image(systemName: "xmark").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.white)
                                .frame(width: 48, height: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("關閉")
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    Button { askDrop = true } label: {
                        Text(InputText.dropPhoto).font(.soft(.subheadline)).foregroundStyle(Color.white.opacity(0.85))
                            .frame(minHeight: 44).padding(.horizontal, 16).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.bottom, 8)
                }
                .padding(.horizontal, 8)
            }
        }
        .modifier(PrivacyVeil(on: model.lockOn && scenePhase != .active))
        .confirmationDialog(InputText.askDrop, isPresented: $askDrop, titleVisibility: .visible) {
            Button(InputText.dropPhoto, role: .destructive) { model.dropPhoto(id); close() }
            Button("取消", role: .cancel) {}
        }
    }
}

/// 設定裡「寫日記的時候」那一區：題目、地點、步數三個開關。地點和步數打開時系統會問一次，沒給就彈回去
struct InputSettings: View {
    @AppStorage(InputPrefs.promptsKey) private var prompts: Bool = true
    @AppStorage(InputPrefs.placeKey) private var place: Bool = false
    @AppStorage(InputPrefs.stepsKey) private var steps: Bool = false
    @State private var busy: Bool = false
    @State private var notice: String?

    var body: some View {
        Section {
            Toggle(InputText.prompts, isOn: $prompts)
            Toggle(InputText.place, isOn: Binding(get: { place }, set: { (on: Bool) in changePlace(on) })).disabled(busy)
            Toggle(InputText.steps, isOn: Binding(get: { steps }, set: { (on: Bool) in changeSteps(on) })).disabled(busy)
                .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("好") {} }
        } header: { Text(InputText.section) } footer: { Text(InputText.sectionFoot) }
    }

    private func changePlace(_ on: Bool) {
        guard on else { place = false; return }
        guard !busy else { return }
        busy = true
        place = true
        Task { @MainActor in
            let ok: Bool = await DayContext.shared.allowPlace()
            busy = false
            if !ok { place = false; notice = InputText.placeDenied }
        }
    }

    private func changeSteps(_ on: Bool) {
        guard on else { steps = false; return }
        guard !busy else { return }
        busy = true
        steps = true
        Task { @MainActor in
            let got: DayContext.StepsAccess = await DayContext.shared.allowSteps()
            busy = false
            if got == .denied { steps = false; notice = InputText.stepsDenied }
            if got == .unavailable { steps = false; notice = InputText.stepsNone }
        }
    }
}
