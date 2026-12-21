import SwiftUI
import UIKit
import CoreMotion
import AVFoundation

// 물방울 바깥 세상 (v1.0.28) — 설계 docs/droplet.md 0-2장
//   Ambience: 밤(해 높이, 폰 안에서 계산)과 비(Open-Meteo 지금 날씨, 대략 위치로)
//   MotionFeed: 연결 없을 때(집) 폰 기울기·흔들림
//   SoundFeed: 연결 없을 때 소리 크기 (설정에서 켤 때만, 마이크)
// 모두 '필요할 때만' 켜짐: 물방울 화면이 want()를 부르는 동안만 돌고, 2초 안 부르면 저절로 멈춤

// MARK: 밤과 비

final class Ambience {
    static let shared = Ambience()
    /// 설정 '물방울 비 효과 (날씨)'. 끄면 날씨를 묻지 않고 비도 안 옴
    static let weatherKey = "dropWeather"

    /// 0 낮 ~ 1 밤 (해 높이 4도 → −6도 사이에서 부드럽게)
    private(set) var night = 0.0
    /// 0 비 없음 ~ 1 큰비
    private(set) var rain = 0.0
    private var nightAt = Date.distantPast
    private var fetchAt = Date.distantPast
    private var busy = false

    /// 대략 위치 (소수 둘째 자리 0.05도 단위, 약 5km). 마지막 값을 기억해 앱을 다시 켜도 밤 계산에 씀
    static var coarse: (lat: Double, lon: Double)? {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "coarseLat") != nil else { return nil }
            return (d.double(forKey: "coarseLat"), d.double(forKey: "coarseLon"))
        }
        set {
            guard let v = newValue else { return }
            let lat = (v.lat * 20).rounded() / 20, lon = (v.lon * 20).rounded() / 20
            if let o = coarse, o.lat == lat, o.lon == lon { return }
            UserDefaults.standard.set(lat, forKey: "coarseLat")
            UserDefaults.standard.set(lon, forKey: "coarseLon")
        }
    }

    /// 물방울 화면이 그릴 때마다 부름. 밤은 1분마다 다시 계산, 비는 15분마다 다시 물음
    func want(_ now: Date = Date()) {
        if now.timeIntervalSince(nightAt) > 60 {
            nightAt = now
            let p: (lat: Double, lon: Double) = Ambience.coarse ?? (lat: 37.55, lon: 127.0)   // 위치를 모르면 서울
            let el = Sun.elevation(lat: p.lat, lon: p.lon, at: now)
            let u = max(0, min(1, (4 - el) / 10))
            night = u * u * (3 - 2 * u)
        }
        let on = UserDefaults.standard.object(forKey: Ambience.weatherKey) as? Bool ?? true
        guard on else { rain = 0; return }
        guard !busy, now.timeIntervalSince(fetchAt) > 15 * 60, let p = Ambience.coarse else { return }
        fetchAt = now
        busy = true
        fetch(p.lat, p.lon)
    }

    private func fetch(_ lat: Double, _ lon: Double) {
        let s = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&current=precipitation,weather_code", lat, lon)
        guard let url = URL(string: s) else { busy = false; return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("HeadupKeyfob", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var v: Double?
            if let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let c = j["current"] as? [String: Any] {
                let code = (c["weather_code"] as? NSNumber)?.intValue ?? -1
                let mm = (c["precipitation"] as? NSNumber)?.doubleValue ?? 0
                v = Ambience.rainLevel(code: code, mm: mm)
            }
            DispatchQueue.main.async {
                self.busy = false
                if let v {
                    if v != self.rain { DriveLog.shared.log("날씨 비 \(String(format: "%.2f", v)) (물방울 효과)") }
                    self.rain = v
                } else {
                    self.fetchAt = Date().addingTimeInterval(-12 * 60)   // 실패하면 3분 뒤 다시
                }
            }
        }.resume()
    }

    /// 날씨 번호(WMO) → 비 세기. 눈·우박만 오면 0 (물방울에 안 붙임)
    static func rainLevel(code: Int, mm: Double) -> Double {
        var v: Double
        switch code {
        case 51, 56: v = 0.25            // 이슬비 약함
        case 53: v = 0.35
        case 55, 57: v = 0.45
        case 61, 66: v = 0.45            // 비 약함
        case 63: v = 0.7
        case 65, 67: v = 1
        case 80: v = 0.5                 // 소나기
        case 81: v = 0.75
        case 82: v = 1
        case 95, 96, 99: v = 1           // 뇌우
        case 71...77, 85, 86: return 0   // 눈
        default: v = 0
        }
        if mm > 0.05 { v = max(v, min(1, 0.3 + mm * 0.25)) }
        return v
    }
}

/// 해 높이 (도). 간단한 천문 식 (오차 1도 안팎이라 밤·낮 가르기에 충분)
enum Sun {
    static func elevation(lat: Double, lon: Double, at date: Date) -> Double {
        let rad = Double.pi / 180
        let n = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
        let L = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let g = (357.528 + 0.9856003 * n).truncatingRemainder(dividingBy: 360) * rad
        let lam = (L + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let eps = (23.439 - 0.0000004 * n) * rad
        let ra = atan2(cos(eps) * sin(lam), cos(lam))
        let dec = asin(sin(eps) * sin(lam))
        let gmst = (280.46061837 + 360.98564736629 * n).truncatingRemainder(dividingBy: 360)
        let ha = (gmst + lon) * rad - ra
        let el = asin(sin(lat * rad) * sin(dec) + cos(lat * rad) * cos(dec) * cos(ha))
        return el / rad
    }
}

// MARK: 폰 기울기·흔들림 (연결 없을 때)

/// 화면 내용 기준 좌표로 돌려 줌 (x 오른쪽, y 아래). 폰을 세로로 들어 내용이 돌아가 있어도 실제 방향을 따름
final class MotionFeed {
    static let shared = MotionFeed()
    private let mm = CMMotionManager()
    private var lastWant = Date.distantPast
    /// 화면 면에 비친 중력 (1 = 화면이 똑바로 서서 그쪽이 아래)
    private(set) var grav = (x: 0.0, y: 0.0)
    /// 천천히 따라가는 기준 (거치대에 세워 둔 모양을 '보통'으로 봄)
    private(set) var base = (x: 0.0, y: 0.0)
    /// 폰을 움직이는 가속 (g)
    private(set) var accel = (x: 0.0, y: 0.0)
    private(set) var live = false
    private var seeded = false

    func want() {
        lastWant = Date()
        guard !live, mm.isDeviceMotionAvailable else { return }
        live = true
        mm.deviceMotionUpdateInterval = 1.0 / 30
        mm.startDeviceMotionUpdates(to: .main) { [weak self] d, _ in
            guard let self else { return }
            if Date().timeIntervalSince(self.lastWant) > 2 { self.stop(); return }
            guard let d else { return }
            let g = self.toContent(d.gravity.x, d.gravity.y)
            self.grav = g
            if !self.seeded { self.base = g; self.seeded = true } else {
                let k = 1.0 / 30 / 7          // 기준은 7초쯤에 걸쳐 따라감
                self.base = (self.base.x + (g.x - self.base.x) * k, self.base.y + (g.y - self.base.y) * k)
            }
            let a = self.toContent(d.userAcceleration.x, d.userAcceleration.y)
            self.accel = (self.accel.x + (a.x - self.accel.x) * 0.4, self.accel.y + (a.y - self.accel.y) * 0.4)
        }
    }

    private func stop() {
        mm.stopDeviceMotionUpdates()
        live = false
        seeded = false
        grav = (0, 0); base = (0, 0); accel = (0, 0)
    }

    /// 기기 좌표(x 오른쪽, y 위, 세로 기준) → 화면 내용 좌표(x 오른쪽, y 아래)
    private func toContent(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let io = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.effectiveGeometry.interfaceOrientation ?? .landscapeRight
        switch io {
        case .landscapeLeft: return (y, x)
        case .landscapeRight: return (-y, -x)
        case .portraitUpsideDown: return (-x, y)
        default:
            // 세로: 가로 내용이 OrientationKeeper.angle만큼 돌아가 그려짐 → 거꾸로 돌려서 내용 기준으로
            let sx = x, sy = -y
            let a = OrientationKeeper.shared.angle * .pi / 180
            return (sx * cos(a) + sy * sin(a), -sx * sin(a) + sy * cos(a))
        }
    }
}

// MARK: 소리 크기 (연결 없을 때, 설정에서 켠 경우만)

final class SoundFeed {
    static let shared = SoundFeed()
    /// 설정 '물방울 소리 반응 (마이크)'. 처음엔 꺼져 있음
    static let key = "dropSound"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: SoundFeed.key) }
    static var granted: Bool { AVAudioApplication.shared.recordPermission == .granted }

    /// 0~1 소리 크기 (빨리 오르고 천천히 내림)
    private(set) var level = 0.0
    /// 소리가 확 커진 순간마다 1씩 늚 (박자·손뼉)
    private(set) var beats = 0
    private(set) var beatSize = 0.0
    private var slow = 0.0
    private var lastBeat = Date.distantPast
    private var lastWant = Date.distantPast
    private var engine: AVAudioEngine?

    func want() {
        lastWant = Date()
        guard engine == nil, SoundFeed.enabled, SoundFeed.granted, UIApplication.shared.applicationState == .active else { return }
        DispatchQueue.main.async { self.start() }
    }

    private func start() {
        guard engine == nil else { return }
        let s = AVAudioSession.sharedInstance()
        do {
            // 다른 앱 음악을 끊지 않게 섞어 듣기
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try s.setActive(true)
        } catch { return }
        let e = AVAudioEngine()
        let input = e.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0 else { try? s.setActive(false, options: .notifyOthersOnDeactivation); return }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let db = 10 * log10(Double(sum / Float(n)) + 1e-12)
            DispatchQueue.main.async { self?.feed(db) }
        }
        do { try e.start() } catch {
            input.removeTap(onBus: 0)
            try? s.setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        engine = e
        DriveLog.shared.log("물방울 소리 반응 켬 (마이크)")
    }

    private func feed(_ db: Double) {
        if Date().timeIntervalSince(lastWant) > 2 || UIApplication.shared.applicationState != .active { stop(); return }
        let v = max(0, min(1, (db + 58) / 42))       // −58dB 조용 ~ −16dB 큼
        level += (v - level) * (v > level ? 0.5 : 0.08)
        slow += (v - slow) * 0.03
        let now = Date()
        if v - slow > 0.16 && now.timeIntervalSince(lastBeat) > 0.18 {
            lastBeat = now
            beats += 1
            beatSize = min(1, (v - slow) * 2.5)
        }
    }

    func stop() {
        guard let e = engine else { return }
        e.inputNode.removeTap(onBus: 0)
        e.stop()
        engine = nil
        level = 0; slow = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DriveLog.shared.log("물방울 소리 반응 끔")
    }
}
