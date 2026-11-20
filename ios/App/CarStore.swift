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
    @Published var theme: Theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .basic {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }

    private let tesla = TeslaLink()
    private let cameras = CameraWatcher()
    private var carKmh: Double?, carAt = Date.distantPast
    private var shift = ""
    private var shiftAt = Date.distantPast
    private var gpsKmh: Double?, gpsAt = Date.distantPast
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
            tesla.start(vin: vin)
            cameras.start()
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.evaluateSpeed() }
        } else {
            tesla.stop()
            cameras.stop()
            tick?.invalidate(); tick = nil
            speeding = false
        }
    }

    func saveVIN(_ v: String) {
        let s = v.trimmingCharacters(in: .whitespaces).uppercased()
        vin = s
        UserDefaults.standard.set(s, forKey: "vin")
        if active { tesla.start(vin: s) }
    }

    // MARK: 차에서 온 값

    func linkChanged(_ s: LinkState) { link = s; refreshOperable() }

    private func refreshOperable() {
        let o = canOperate
        if o != operable { operable = o }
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

    func applyMedia(_ j: [String: Any]) {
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
        if !s.isEmpty { shiftAt = Date() }
        evaluateSpeed()
    }

    func commandFailed() {
        pendingDoors.removeAll(); pendingTrunk = false; pendingFrunk = false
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

    private var canOperate: Bool {
        guard link == .connected else { return false }
        if Date().timeIntervalSince(shiftAt) < 3 { return shift == "P" }
        return true     // 기어를 모를 때(차가 잠든 상태 등 = 주차 중)는 P로 봄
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
        tesla.openDoor(i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.pendingDoors.remove(i) }
    }

    func tapFrunk() {
        guard operable, !isOpen(frunk), !pendingFrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingFrunk = true
        tesla.openFrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.pendingFrunk = false }
    }

    func tapTrunk() {
        guard operable, !pendingTrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingTrunk = true
        tesla.toggleTrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.pendingTrunk = false }
    }

    func requestKey(done: @escaping (Bool) -> Void) { tesla.requestKey(done: done) }
}
