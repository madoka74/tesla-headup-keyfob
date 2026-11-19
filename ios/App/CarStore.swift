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
    @Published var tireWarn: [Bool] = [false, false, false, false]
    // 음악
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: UIImage?
    // 과속
    @Published var speeding = false
    // 설정
    @Published var vin: String = UserDefaults.standard.string(forKey: "vin") ?? ""

    private let tesla = TeslaLink()
    private let speed = SpeedWatcher()
    private var carKmh: Double?, carAt = Date.distantPast
    private var gpsKmh: Double?, gpsAt = Date.distantPast
    private var limit: Int?
    private var active = false
    private var tick: Timer?

    var hasSpeedData: Bool { speed.hasData }

    init() {
        tesla.store = self
        speed.onUpdate = { [weak self] l, g in
            guard let self else { return }
            self.limit = l
            if let g { self.gpsKmh = g; self.gpsAt = Date() }
            self.evaluateSpeed()
        }
    }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        UIApplication.shared.isIdleTimerDisabled = on   // 계기판처럼 화면이 꺼지지 않게
        if on {
            tesla.start(vin: vin)
            speed.start()
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.evaluateSpeed() }
        } else {
            tesla.stop()
            speed.stop()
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

    func linkChanged(_ s: LinkState) { link = s }

    func applyBody(_ j: [String: Any]) {
        if let d = j["doors"] as? [Int], d.count == 4 { doors = d }
        if let t = j["trunk"] as? Int { trunk = t }
        if let f = j["frunk"] as? Int { frunk = f }
        for i in pendingDoors where isOpen(doors[i]) { pendingDoors.remove(i) }
        if pendingFrunk && isOpen(frunk) { pendingFrunk = false }
    }

    func applyTires(_ j: [String: Any]) {
        if let b = j["bar"] as? [Double], b.count == 4 {
            tires = b.map { $0 > 0.3 ? $0 * 14.5038 : nil }
        }
        if let w = j["warn"] as? [Bool], w.count == 4 { tireWarn = w }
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

    func applyCarSpeed(_ kmh: Double) {
        if kmh >= 0 { carKmh = kmh; carAt = Date() }
        evaluateSpeed()
    }

    func commandFailed() {
        pendingDoors.removeAll(); pendingTrunk = false; pendingFrunk = false
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    /// 속도는 차 값(블루투스)을 먼저, 3초 넘게 못 받으면 GPS 값으로
    private func evaluateSpeed() {
        let now = Date()
        let v: Double? = now.timeIntervalSince(carAt) < 3 ? carKmh : (now.timeIntervalSince(gpsAt) < 3 ? gpsKmh : nil)
        guard let v, let l = limit else { if speeding { speeding = false }; return }
        let lim = Double(l)
        let next = speeding ? v >= lim + 0.5 : v >= lim + 1
        if next != speeding { speeding = next }
    }

    // MARK: 화면에서 누름

    func isOpen(_ s: Int) -> Bool { s == 1 || s == 2 || s == 5 }

    func tapDoor(_ i: Int) {
        guard link == .connected, !isOpen(doors[i]), !pendingDoors.contains(i) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingDoors.insert(i)
        tesla.openDoor(i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.pendingDoors.remove(i) }
    }

    func tapFrunk() {
        guard link == .connected, !isOpen(frunk), !pendingFrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingFrunk = true
        tesla.openFrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.pendingFrunk = false }
    }

    func tapTrunk() {
        guard link == .connected, !pendingTrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingTrunk = true
        tesla.toggleTrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.pendingTrunk = false }
    }

    func requestKey(done: @escaping (Bool) -> Void) { tesla.requestKey(done: done) }
}
