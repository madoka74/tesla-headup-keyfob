import SwiftUI
import UIKit

/// 화면이 보는 차 상태 (항상 메인 스레드에서 바뀜)
final class CarStore: ObservableObject {
    // 연결
    @Published var link: LinkState = .off
    // 문: 0 운전석 1 조수석 2 뒤 왼쪽 3 뒤 오른쪽 / 값: 0 닫힘 1 열림 2 덜 닫힘 3 모름 5 여는 중 6 닫는 중
    @Published var doors: [Int] = [3, 3, 3, 3]
    @Published var trunk = 3
    @Published var frunk = 3
    @Published var pendingDoors: Set<Int> = []
    @Published var pendingTrunk = false
    @Published var pendingFrunk = false
    // 공기압 (psi, 없으면 nil) FL FR RL RR
    @Published var tires: [Double?] = [nil, nil, nil, nil]
    // 음악
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: UIImage?
    @Published var mediaPlaying = false       // 차에서 지금 재생 중 (가로 화면은 이때만 자켓을 덮어 보여 줌)
    @Published var pendingMedia = false
    // 실내 (인포테인먼트가 깨어 있을 때만 값이 옴, 오래되면 모름)
    @Published var insideC: Double?
    @Published var outsideC: Double?
    @Published var windowsOpen: Bool?
    @Published var campOn: Bool?
    @Published var pendingWindows = false
    @Published var pendingCamp = false
    // 속도·카메라
    @Published var speedKmh: Double?          // 지금 속도 (차 값 우선, 없으면 GPS)
    @Published var guide: GuideCard = .none   // 과속 안내 카드 (일반 카메라 / 구간단속)
    @Published var guideEstimated = false     // 위치 없이 추정 중(터널)
    @Published var speeding = false
    @Published var operable = false           // 문·트렁크·프렁크 버튼 활성
    // 카드
    @Published var showSettings = false
    // 설정
    @Published var vin: String = UserDefaults.standard.string(forKey: "vin") ?? ""
    @Published var theme: Theme = Theme.stored(UserDefaults.standard.string(forKey: "theme")) {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }

    private let tesla = TeslaLink()
    private let cameras = CameraWatcher()
    private var carKmh: Double?, carAt = Date.distantPast
    private var shift = ""
    private var shiftAt = Date.distantPast
    private var lastShift = ""                 // 마지막으로 알게 된 기어 (P/R/N/D)
    private var lastShiftAt = Date.distantPast
    private var enableSince: Date?             // 켜질 조건이 처음 맞은 때 (1.5초 이어져야 켬)
    private var gpsKmh: Double?, gpsAt = Date.distantPast
    private var mediaAt = Date.distantPast, cabinAt = Date.distantPast
    private var active = false
    private var tick: Timer?

    var cameraCount: Int { cameras.cameraCount }

    init() {
        tesla.store = self
        cameras.speed = { [weak self] in self?.currentSpeed() }
        cameras.onGPS = { [weak self] g in
            guard let self else { return }
            self.gpsKmh = g; self.gpsAt = Date()
            self.evaluateSpeed()
        }
        cameras.onGuide = { [weak self] o in
            guard let self else { return }
            if o.card != self.guide { self.guide = o.card }
            if o.deadReckoning != self.guideEstimated { self.guideEstimated = o.deadReckoning }
            if o.speeding != self.speeding { self.speeding = o.speeding }
        }
    }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        UIApplication.shared.isIdleTimerDisabled = on   // 계기판처럼 화면이 꺼지지 않게
        if on {
            DriveLog.shared.begin(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            tesla.start(vin: vin)
            cameras.start()
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.evaluateSpeed(); self?.expireStale() }
        } else {
            tesla.stop()
            cameras.stop()
            tick?.invalidate(); tick = nil
            speeding = false
            DriveLog.shared.end()
        }
    }

    func saveVIN(_ v: String) {
        let s = v.trimmingCharacters(in: .whitespaces).uppercased()
        vin = s
        UserDefaults.standard.set(s, forKey: "vin")
        if active { tesla.start(vin: s) }
    }

    // MARK: 차에서 온 값

    func linkChanged(_ s: LinkState) {
        if s != link { DriveLog.shared.log("연결 \(s)") }
        link = s; refreshOperable()
    }

    /// 끄는 건 바로, 켜는 건 조건이 1.5초 이어질 때 (잠깐 튀는 값으로 깜빡이지 않게)
    private func refreshOperable() {
        let (want, why) = canOperate
        var o = operable
        if !want { o = false; enableSince = nil }
        else if !operable {
            if enableSince == nil { enableSince = Date() }
            if Date().timeIntervalSince(enableSince!) >= 1.5 { o = true }
        }
        if o != operable {
            operable = o
            DriveLog.shared.log("버튼 " + (o ? "켬" : "끔") + " — " + why)
        }
    }

    func applyBody(_ j: [String: Any]) {
        if let d = j["doors"] as? [Int], d.count == 4, d != doors { doors = d }
        if let t = j["trunk"] as? Int, t != trunk { trunk = t }
        if let f = j["frunk"] as? Int, f != frunk { frunk = f }
        for i in pendingDoors where isOpen(doors[i]) { pendingDoors.remove(i) }
        if pendingFrunk && isOpen(frunk) { pendingFrunk = false }
    }

    func applyTires(_ j: [String: Any]) {
        if let b = j["bar"] as? [Double], b.count == 4 {
            tires = b.map { $0 > 0.3 ? $0 * 14.5038 : nil }
        }
    }

    /// 차 값이 오래되면(차가 잠듦·연결 끊김) 모름으로 — 틀린 상태를 보여 주지 않게
    private func expireStale() {
        let now = Date()
        if now.timeIntervalSince(mediaAt) > 12, mediaPlaying { mediaPlaying = false }
        if now.timeIntervalSince(cabinAt) > 20 {
            if insideC != nil { insideC = nil }
            if outsideC != nil { outsideC = nil }
            if windowsOpen != nil { windowsOpen = nil }
            if campOn != nil { campOn = nil }
        }
    }

    func applyCabin(_ j: [String: Any]) {
        cabinAt = Date()
        let i = j["in"] as? Double, o = j["out"] as? Double
        if i.map({ ($0 * 2).rounded() }) != insideC.map({ ($0 * 2).rounded() }) { insideC = i }
        if o.map({ ($0 * 2).rounded() }) != outsideC.map({ ($0 * 2).rounded() }) { outsideC = o }
        if let w = j["windows"] as? Bool {
            if w != windowsOpen { DriveLog.shared.log("창문 " + (w ? "열림" : "닫힘")); windowsOpen = w }
            if pendingWindows && w == winTarget { pendingWindows = false }
        }
        if let c = j["camp"] as? Bool {
            if c != campOn { DriveLog.shared.log("캠핑 모드 " + (c ? "켜짐" : "꺼짐")); campOn = c }
            if pendingCamp && c == campTarget { pendingCamp = false }
        }
    }
    private var winTarget = false, campTarget = false

    // 실내 버튼 상태 — 창문·캠핑은 P에서만(차가 주행 중엔 거절), 음악은 연결돼 있고 인포테인먼트가 응답할 때
    var mediaState: PartState {
        if pendingMedia { return .busy }
        guard link == .connected, Date().timeIntervalSince(mediaAt) < 12 else { return .disabled }
        return mediaPlaying ? .open : .enabled
    }
    var windowState: PartState {
        if pendingWindows { return .busy }
        guard operable, link == .connected, let w = windowsOpen else { return .disabled }
        return w ? .open : .enabled
    }
    var campState: PartState {
        if pendingCamp { return .busy }
        guard operable, link == .connected, let c = campOn else { return .disabled }
        return c ? .open : .enabled
    }

    func tapMedia() {
        guard mediaState == .enabled || mediaState == .open else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingMedia = true
        let target = !mediaPlaying
        DriveLog.shared.log("명령 음악 " + (target ? "재생" : "멈춤"))
        tesla.toggleMedia()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.pendingMedia = false }
        mediaTarget = target
    }
    private var mediaTarget = false

    func tapWindows() {
        guard let w = windowsOpen, windowState == .enabled || windowState == .open else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingWindows = true; winTarget = !w
        DriveLog.shared.log("명령 창문 " + (w ? "닫기" : "환기"))
        if w { tesla.closeWindows() } else { tesla.ventWindows() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.pendingWindows = false }
    }

    func tapCamp() {
        guard let c = campOn, campState == .enabled || campState == .open else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingCamp = true; campTarget = !c
        DriveLog.shared.log("명령 캠핑 모드 " + (c ? "끄기" : "켜기"))
        tesla.setCamp(!c)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in self?.pendingCamp = false }
    }

    func applyMedia(_ j: [String: Any]) {
        mediaAt = Date()
        let playing = (j["playing"] as? Bool) ?? false
        if playing != mediaPlaying { mediaPlaying = playing }
        if pendingMedia && playing == mediaTarget { pendingMedia = false }
        let t = (j["title"] as? String) ?? ""
        var a = (j["artist"] as? String) ?? ""
        let al = (j["album"] as? String) ?? ""
        let st = (j["station"] as? String) ?? ""
        if a.isEmpty && !st.isEmpty { a = st }
        guard t != title || a != artist || al != album else { return }
        title = t; artist = a; album = al
        Artwork.fetch(title: t, artist: a, album: al) { [weak self] img in
            guard let self, self.title == t, self.artist == a else { return }
            withAnimation(.easeInOut(duration: 0.4)) { self.artwork = img }
        }
    }

    func applyDrive(kmh: Double, shift s: String) {
        if kmh >= 0 { carKmh = kmh; carAt = Date() }
        shift = s
        if !s.isEmpty {
            shiftAt = Date()
            if s != lastShift { DriveLog.shared.log("기어 \(s)") }
            lastShift = s; lastShiftAt = Date()
        }
        evaluateSpeed()
    }

    func commandFailed(_ why: String = "") {
        DriveLog.shared.log("명령 실패 " + why)
        pendingDoors.removeAll(); pendingTrunk = false; pendingFrunk = false
        pendingMedia = false; pendingWindows = false; pendingCamp = false
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    /// 속도는 차 값(블루투스)을 먼저, 3초 넘게 못 받으면 GPS 값으로.
    private func currentSpeed() -> Double? {
        let now = Date()
        return now.timeIntervalSince(carAt) < 3 ? carKmh : (now.timeIntervalSince(gpsAt) < 3 ? gpsKmh : nil)
    }

    /// 과속 판단은 과속 안내 엔진(SpeedGuide)이 1초마다 함 — 여기서는 표시 속도만 갱신
    private func evaluateSpeed() {
        let v = currentSpeed()
        if v.map({ ($0 * 2).rounded() }) != speedKmh.map({ ($0 * 2).rounded() }) { speedKmh = v }
        refreshOperable()
    }

    // MARK: 버튼 (문·트렁크·프렁크는 연결돼 있고 P일 때만 — 차가 P가 아니면 열기 명령을 받지 않음)

    /// 판단 순서:
    /// 1) 키 미등록·VIN 없음·블루투스 꺼짐 → 끔 (연결 중·찾는 중은 켤 수 있음 — 누르면 연결될 때까지 기다렸다 보냄)
    /// 2) 움직이는 중(차 속도 3km/h 초과 또는 GPS 6km/h 초과) → 끔
    /// 3) 기어를 5초 안에 받았으면 그대로 (P만 켬)
    /// 4) 기어가 끊겼어도 마지막 기어가 P가 아니고 3분이 안 지났으면 → 끔 (주행 중 상태 읽기가 잠깐 늦는 경우)
    /// 5) 그 밖(차가 잠들어 기어를 안 줌 = 주차) → 켬
    private var canOperate: (Bool, String) {
        switch link {
        case .off, .noVIN, .unpaired: return (false, "연결 \(link)")
        default: break
        }
        let now = Date()
        if now.timeIntervalSince(carAt) < 3, let k = carKmh, k > 3 { return (false, "차 속도 \(Int(k))") }
        if now.timeIntervalSince(gpsAt) < 3, let g = gpsKmh, g > 6 { return (false, "GPS 속도 \(Int(g))") }
        if now.timeIntervalSince(shiftAt) < 5 { return (shift == "P", "기어 \(shift)") }
        if !lastShift.isEmpty && lastShift != "P" && now.timeIntervalSince(lastShiftAt) < 180 {
            return (false, "마지막 기어 \(lastShift) \(Int(now.timeIntervalSince(lastShiftAt)))초 전")
        }
        return (true, "기어 모름(주차로 봄) 마지막 \(lastShift.isEmpty ? "-" : lastShift)")
    }

    func isOpen(_ s: Int) -> Bool { s == 1 || s == 2 || s == 5 }

    // 버튼 상태 (모든 테마 공통 규칙)
    func doorState(_ i: Int) -> PartState {
        if isOpen(doors[i]) { return .open }
        if pendingDoors.contains(i) { return .busy }
        return operable ? .enabled : .disabled
    }
    var frunkState: PartState {
        if isOpen(frunk) { return .open }
        if pendingFrunk { return .busy }
        return operable ? .enabled : .disabled
    }
    var trunkState: PartState {
        if pendingTrunk { return .busy }
        if isOpen(trunk) { return .open }
        return operable ? .enabled : .disabled
    }
    /// 공기압 정수(psi)와 색 (38 이하 빨강, 가장 높은 타이어보다 2 이상 낮으면 노랑)
    var psi: [Int?] { tires.map { $0.map { Int($0.rounded()) } } }
    func tireTint(_ i: Int) -> Color {
        let all = psi
        guard let v = all[i] else { return Color(white: 0.92) }
        if v <= 38 { return Palette.red }
        if (all.compactMap { $0 }.max() ?? v) - v >= 2 { return Palette.amber }
        return Color(white: 0.92)
    }

    func tapDoor(_ i: Int) {
        guard operable, !isOpen(doors[i]), !pendingDoors.contains(i) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingDoors.insert(i)
        DriveLog.shared.log("명령 문\(i)")
        tesla.openDoor(i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.pendingDoors.remove(i) }
    }

    func tapFrunk() {
        guard operable, !isOpen(frunk), !pendingFrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingFrunk = true
        DriveLog.shared.log("명령 프렁크")
        tesla.openFrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.pendingFrunk = false }
    }

    func tapTrunk() {
        guard operable, !pendingTrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingTrunk = true
        DriveLog.shared.log("명령 트렁크")
        tesla.toggleTrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { [weak self] in self?.pendingTrunk = false }
    }

    func requestKey(done: @escaping (Bool) -> Void) { tesla.requestKey(done: done) }
}
