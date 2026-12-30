import CoreLocation
import CoreMotion
import Foundation

/// 只叫一次的回呼：結果和逾時誰先到就用誰的，後到的不算。只在主執行緒上用
final class Once<T> {
    private var done: ((T) -> Void)?
    init(_ done: @escaping (T) -> Void) { self.done = done }
    func fire(_ value: T) {
        let d = done
        done = nil
        d?(value)
    }
}

/// 存日記時順手記下的兩樣：大概在哪裡、今天走了幾步。設定裡各有一個開關，預設都關（InputPrefs）。
/// 拿不到就是 nil：不擋存檔、不跳錯誤。兩樣都只存在手機上，不會送給 AI。
/// 位置只用來問 iPhone 這裡叫什麼（CLGeocoder，會把位置交給 Apple 查），查到名字就丟掉，經緯度不存。
/// 步數用 CMPedometer（手機自己數的），不碰 HealthKit。
/// 不標 @MainActor：定位的回呼靠主執行緒的 run loop 送回來，計步的回呼自己丟回主執行緒。這個物件只准在主執行緒上用
final class DayContext: NSObject, CLLocationManagerDelegate {
    static let shared = DayContext()

    /// 等定位加查地名最多這麼久（秒）、等步數最多這麼久
    static let placeWait: TimeInterval = 8
    static let stepsWait: TimeInterval = 3
    /// 設定裡第一次打開時，系統會跳出來問，要等人按完
    static let askWait: TimeInterval = 120
    /// 查到的地名這麼久以內直接再用，不重新定位
    static let fresh: TimeInterval = 600

    enum StepsAccess { case ok, denied, unavailable }

    private let manager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let geocoder = CLGeocoder()
    /// 已經在問這裡叫什麼了：定位多回報幾次也只問一次
    private var naming: Bool = false
    private var cached: (name: String, at: Date)?
    private var locating: Bool = false
    private var run: Int = 0
    private var placeWaiters: [(String?) -> Void] = []
    private var authWaiters: [(Bool) -> Void] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer   // 只要知道在哪一區，不用準
    }

    // MARK: 給外面用的

    /// 設定裡打開「記地點」：系統還沒問過就問一次。回 false 是沒給
    @MainActor func allowPlace() async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            askPlace { (ok: Bool) in c.resume(returning: ok) }
        }
    }

    /// 設定裡打開「記步數」：查一次今天的步數，系統這時候才會問。這支手機不能數步數回 unavailable
    @MainActor func allowSteps() async -> StepsAccess {
        guard CMPedometer.isStepCountingAvailable() else { return .unavailable }
        _ = await todaySteps(wait: Self.askWait)
        let s: CMAuthorizationStatus = CMPedometer.authorizationStatus()
        return (s == .denied || s == .restricted) ? .denied : .ok
    }

    /// 寫字頁一打開就先找地點，存的時候才不用等。沒開、沒給權限什麼都不做
    @MainActor func warm() {
        guard InputPrefs.placeOn, placeAllowed else { return }
        findPlace { (_: String?) in }
    }

    /// 存好一篇之後叫：要哪一樣就去拿哪一樣，拿不到的是 nil。最久等 placeWait + stepsWait 秒
    @MainActor func read(place: Bool, steps: Bool) async -> (place: String?, steps: Int?) {
        let s: Int? = steps ? await todaySteps(wait: Self.stepsWait) : nil
        let p: String? = place ? await placeName() : nil
        return (p, s)
    }

    // MARK: 地點

    private var placeAllowed: Bool {
        let s: CLAuthorizationStatus = manager.authorizationStatus
        return s == .authorizedWhenInUse || s == .authorizedAlways
    }

    private func askPlace(_ done: @escaping (Bool) -> Void) {
        if manager.authorizationStatus != .notDetermined { done(placeAllowed); return }
        authWaiters.append(done)
        manager.requestWhenInUseAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }   // 一建好就會先來一次「還沒問」
        let ok: Bool = placeAllowed
        let waiting = authWaiters
        authWaiters = []
        for w in waiting { w(ok) }
    }

    @MainActor private func placeName() async -> String? {
        await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            findPlace { (name: String?) in c.resume(returning: name) }
        }
    }

    /// done 一定會被叫一次，在主執行緒上
    private func findPlace(_ done: @escaping (String?) -> Void) {
        if let c = cached, Date().timeIntervalSince(c.at) < Self.fresh { done(c.name); return }
        guard placeAllowed else { done(nil); return }
        placeWaiters.append(done)
        guard !locating else { return }
        locating = true
        run += 1
        let mine: Int = run
        manager.requestLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.placeWait) { [weak self] in self?.placeDone(nil, run: mine) }
    }

    private func placeDone(_ name: String?, run mine: Int) {
        guard locating, mine == run else { return }
        locating = false
        naming = false
        if let n = name { cached = (n, Date()) }
        let waiting = placeWaiters
        placeWaiters = []
        for w in waiting { w(name) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard locating, !naming, let here = locations.last else { return }
        naming = true
        let mine: Int = run
        // 地名一律要繁體中文的，不跟著手機的語言變
        if geocoder.isGeocoding { geocoder.cancelGeocode() }   // 上一次等太久沒等到的，不要了
        geocoder.reverseGeocodeLocation(here, preferredLocale: Locale(identifier: "zh_TW")) { [weak self] (marks: [CLPlacemark]?, _: Error?) in
            let m: CLPlacemark? = marks?.first
            let name: String? = PlaceRules.name(admin: m?.administrativeArea, subAdmin: m?.subAdministrativeArea, locality: m?.locality)
            DispatchQueue.main.async { self?.placeDone(name, run: mine) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        placeDone(nil, run: run)
    }

    // MARK: 步數

    @MainActor private func todaySteps(wait: TimeInterval) async -> Int? {
        await withCheckedContinuation { (c: CheckedContinuation<Int?, Never>) in
            findSteps(wait: wait) { (n: Int?) in c.resume(returning: n) }
        }
    }

    /// 今天零點（手機的時區）到現在走了幾步。done 一定會被叫一次，在主執行緒上
    private func findSteps(wait: TimeInterval, _ done: @escaping (Int?) -> Void) {
        guard CMPedometer.isStepCountingAvailable() else { done(nil); return }
        let once = Once<Int?>(done)
        let now = Date()
        pedometer.queryPedometerData(from: Calendar.current.startOfDay(for: now), to: now) { (data: CMPedometerData?, _: Error?) in
            let n: Int? = data?.numberOfSteps.intValue
            DispatchQueue.main.async { once.fire(n) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { once.fire(nil) }
    }
}
