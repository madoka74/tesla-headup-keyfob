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
    // v1.0.33: 설정 '비·눈 효과 (날씨)'(dropWeather)는 없앰 — 날씨는 늘 반영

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
        // v1.0.33: 날씨 설정을 없애고 늘 켬 (예전에 꺼 둔 값이 남아 있어도 무시)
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

    /// 날씨 번호(WMO) → 비 세기. v1.0.31부터 눈도 비와 같게 (안개는 0)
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
        // v1.0.31: 눈도 비와 똑같이 (형선 님 말씀, 안개는 안 넣음)
        case 77: v = 0.3                 // 싸락눈
        case 71: v = 0.45                // 눈 약함
        case 73: v = 0.7
        case 75: v = 1
        case 85: v = 0.5                 // 소낙눈
        case 86: v = 1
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

// MARK: 소리·음악 (설정에서 켠 경우만) — v1.0.29: 박자 잡기, 소리 크기 자동 맞춤, 차에서도

/// 마이크 소리에서 크기·낮은 소리(베이스)·소리가 확 커진 순간·박자(간격과 위치)를 뽑음.
/// v1.0.28은 소리 전체 크기만 보고(고정 범위 −58~−16dB) 크기가 확 늘 때만 통 뛰어서, 압축된 음악은 크기가 거의 안 변하고
/// (모의 곡으로 계산해 보니 0~1 값이 ±0.01~0.03만 움직임) 통 뛰는 것도 박자와 안 맞았음 → 아래로 바꿈
///  1) 크기는 최근 소리의 바닥·꼭대기에 맞춰 0~1로 늘림 (작게 들려도 크게 움직임)
///  2) 낮은 소리(150Hz 아래, 킥·베이스)가 커지는 순간을 따로 봄
///  3) 6초 동안의 '커지는 순간' 흐름에서 되풀이 간격(70~180BPM)을 찾고 박자 위치까지 맞춰, 박자 시계를 앞으로 돌림
///     → 물방울은 소리가 늦게 와도(마이크 묶음 약 0.1초) 예측한 박자에 맞춰 움직임
final class SoundFeed {
    static let shared = SoundFeed()
    /// 설정 '소리·음악에 반응 (마이크)'. 처음엔 꺼져 있음
    static let key = "dropSound"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: SoundFeed.key) }
    static var granted: Bool { AVAudioApplication.shared.recordPermission == .granted }

    /// 0~1 소리 크기 (최근 범위에 맞춤)
    private(set) var level = 0.0
    /// 0~1 낮은 소리 크기
    private(set) var bass = 0.0
    /// 소리가 확 커진 순간마다 1씩 늚 (박자를 못 잡았을 때 씀)
    private(set) var hits = 0
    private(set) var hitSize = 0.0
    /// 박자 간격(초). 0이면 아직 못 잡음
    private(set) var period = 0.0
    private(set) var bpm = 0.0
    private var anchor = 0.0             // 박자 하나의 시각 (CACurrentMediaTime 기준)
    private var pend = 0.0, missN = 0     // 한 번 잡힌 빠르기(확인 기다림), 약하게 잡힌 횟수
    private var lastWant = Date.distantPast
    private var engine: AVAudioEngine?
    private var analyzer: BeatAnalyzer?

    /// 지금 박자 안에서 어디쯤인지 0~1 (0 = 박자 순간). 박자를 못 잡았으면 nil
    func phase(at t: Double) -> Double? {
        guard period > 0 else { return nil }
        var u = (t - anchor) / period
        u -= floor(u)
        return u
    }

    func want() {
        lastWant = Date()
        guard engine == nil, SoundFeed.enabled, SoundFeed.granted, UIApplication.shared.applicationState == .active else { return }
        DispatchQueue.main.async { self.start() }
    }

    private func start() {
        guard engine == nil else { return }
        let s = AVAudioSession.sharedInstance()
        do {
            // 다른 앱 음악을 끊지 않게 섞어 듣기. 블루투스는 A2DP(음악용)만 — 통화용(HFP)으로 바뀌지 않게
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try s.setActive(true)
        } catch { return }
        let e = AVAudioEngine()
        let input = e.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0 else { try? s.setActive(false, options: .notifyOthersOnDeactivation); return }
        let an = BeatAnalyzer(sampleRate: fmt.sampleRate)
        analyzer = an
        an.post = { [weak self] r in DispatchQueue.main.async { self?.take(r) } }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, when in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            guard n > 0 else { return }
            // 이 묶음 첫 소리의 시각 (화면 시계와 같은 기준)
            let t0 = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : CACurrentMediaTime() - Double(n) / fmt.sampleRate
            an.feed(ch, n, t0: t0)
        }
        do { try e.start() } catch {
            input.removeTap(onBus: 0)
            analyzer = nil
            try? s.setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        engine = e
        DriveLog.shared.log("물방울 소리 반응 켬 (마이크)")
    }

    private func take(_ r: BeatAnalyzer.Result) {
        if Date().timeIntervalSince(lastWant) > 2 || UIApplication.shared.applicationState != .active { stop(); return }
        level += (r.level - level) * (r.level > level ? 0.6 : 0.25)
        bass += (r.bass - bass) * (r.bass > bass ? 0.7 : 0.3)
        if r.hits > 0 { hits += r.hits; hitSize = r.hitSize }
        guard let tp = r.tempo else { return }
        // 박자: 비슷한 빠르기가 두 번 이어서 잡혀야 믿음(말소리·도로 소음은 되풀이가 약해 안 잡힘), 두 번 이어서 약하면 놓음
        // v1.0.34: 세 갈래로 나눠 모의 곡에서 도로 소음 믿음이 0.04~0.09, 말소리 0.14~0.23이라 기준을 0.3 → 0.25, 놓는 기준 0.22 → 0.18
        if tp.conf >= 0.25 {
            missN = 0
            let cand = 60 / tp.period
            if period > 0 && abs(tp.period - period) / period < 0.06 {
                period += (tp.period - period) * 0.25
                var err = (tp.anchor - anchor).truncatingRemainder(dividingBy: period)
                if err > period / 2 { err -= period } else if err < -period / 2 { err += period }
                anchor += err * 0.35
                // v1.0.34: 기준 박자를 최근 박자로 옮겨 둠 (오래된 박자에서 간격 오차가 쌓여 수십 ms 어긋나던 것)
                anchor += ((tp.anchor - anchor) / period).rounded() * period
            } else if pend > 0 && abs(cand - pend) / pend < 0.06 {
                period = tp.period; anchor = tp.anchor; pend = 0
            } else {
                pend = cand
            }
        } else if tp.conf < 0.18 {
            missN += 1
            if missN >= 2 { period = 0; pend = 0 }
        }
        let was = bpm
        bpm = period > 0 ? 60 / period : 0
        // v1.0.35: 폰·차에서 박자를 실제로 잡는지 기록으로 볼 수 있게 (잡을 때·놓칠 때만)
        if was == 0 && bpm > 0 { DriveLog.shared.log(String(format: "물방울 박자 잡음 %.0fBPM", bpm)) }
        if was > 0 && bpm == 0 { DriveLog.shared.log("물방울 박자 놓침") }
    }

    func stop() {
        guard let e = engine else { return }
        e.inputNode.removeTap(onBus: 0)
        e.stop()
        engine = nil
        analyzer = nil
        level = 0; bass = 0; period = 0; bpm = 0; pend = 0; missN = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DriveLog.shared.log("물방울 소리 반응 끔")
    }
}

/// 마이크 묶음을 받는 쪽에서만 씀 (오디오 스레드 하나). 결과는 post로 넘김
/// v1.0.34: 낮은(150Hz 아래)·가운데(150~2500Hz)·높은(2500Hz 위) 세 갈래로 나눠 각각 '소리가 커지는 순간'의 흐름을 모으고,
/// 갈래마다 되풀이(자기 상관)가 얼마나 또렷한지에 따라 무게를 줘 합침. 그래서 폰 스피커(낮은 소리가 거의 없음)나
/// 차 안 도로 소음(낮은 소리를 덮음)에서도 박자가 또렷한 갈래(스네어·하이햇·기타·피아노)로 박자를 잡음.
/// v1.0.29~33은 낮은 소리 + 전체의 반만 봐서, 모의 곡에 차 도로 소음을 섞으면 어떤 곡도 박자를 못 잡았음(docs/droplet.md 0-7)
final class BeatAnalyzer {
    struct Result {
        var level = 0.0, bass = 0.0, hits = 0, hitSize = 0.0
        var tempo: (period: Double, conf: Double, anchor: Double)?
    }
    var post: ((Result) -> Void)?
    private let sr: Double
    private let hop = 512
    private let aL: Float, aH: Float
    // 거름 상태: 낮은(150Hz 아래 두 번), 가운데(150Hz 위 두 번 → 2500Hz 아래 한 번), 높은(2500Hz 위 두 번)
    private var l1: Float = 0, l2: Float = 0
    private var h1: Float = 0, h2: Float = 0, m1: Float = 0
    private var g1: Float = 0, g2: Float = 0
    private var eAll: Float = 0, eL: Float = 0, eM: Float = 0, eH: Float = 0, n = 0
    private var prev: [Double]?
    private var envs: [[Double]] = [[], [], []], tim: [Double] = []
    private var floorDB = -60.0, ceilDB = -30.0
    private var lastHit = -9.0
    private var hitEnv: [Double] = []
    private var count = 0

    init(sampleRate: Double) {
        sr = sampleRate
        aL = Float(exp(-2 * Double.pi * 150 / sampleRate))
        aH = Float(exp(-2 * Double.pi * 2500 / sampleRate))
    }

    func feed(_ p: UnsafePointer<Float>, _ len: Int, t0: Double) {
        var r = Result()
        var got = false
        for j in 0..<len {
            let v = p[j]
            // 낮은
            l1 = aL * l1 + (1 - aL) * v
            l2 = aL * l2 + (1 - aL) * l1
            // 가운데: 150Hz 아래를 두 번 빼고 2500Hz 아래만
            h1 = aL * h1 + (1 - aL) * v
            let hp1 = v - h1
            h2 = aL * h2 + (1 - aL) * hp1
            let hp2 = hp1 - h2
            m1 = aH * m1 + (1 - aH) * hp2
            // 높은: 2500Hz 아래를 두 번 뺌
            g1 = aH * g1 + (1 - aH) * v
            let q1 = v - g1
            g2 = aH * g2 + (1 - aH) * q1
            let q2 = q1 - g2
            eAll += v * v; eL += l2 * l2; eM += m1 * m1; eH += q2 * q2; n += 1
            if n == hop {
                process(t0 + Double(j + 1) / sr, &r)
                got = true
                n = 0; eAll = 0; eL = 0; eM = 0; eH = 0
            }
        }
        if got { post?(r) }
    }

    private func db(_ e: Float) -> Double { 10 * log10(Double(e) / Double(hop) + 1e-12) }

    private func process(_ t: Double, _ r: inout Result) {
        let dA = db(eAll)
        let d = [db(eL), db(eM), db(eH)]
        // 커지는 순간만 (줄어드는 건 안 셈), 갈래마다
        var fl = [0.0, 0.0, 0.0]
        if let p = prev { for b in 0..<3 { fl[b] = max(0, d[b] - p[b]) } }
        prev = d
        for b in 0..<3 { envs[b].append(fl[b]) }
        tim.append(t)
        if tim.count > 600 { for b in 0..<3 { envs[b].removeFirst() }; tim.removeFirst() }
        // 자동 크기: 꼭대기는 바로 따라 오르고 초당 2dB씩 내려옴, 바닥은 바로 내려가고 초당 1dB씩 오름 (범위는 15dB 이상)
        let hs = Double(hop) / sr
        if dA > ceilDB { ceilDB = dA } else { ceilDB -= 2 * hs }
        if dA < floorDB { floorDB = dA } else { floorDB += 1 * hs }
        floorDB = min(floorDB, ceilDB - 15)
        r.level = max(0, min(1, (dA - floorDB) / (ceilDB - floorDB)))
        r.bass = max(0, min(1, (d[0] - floorDB + 6) / (ceilDB - floorDB)))
        // 소리가 확 커진 순간 (박자를 못 잡을 때 씀): 세 갈래 합이 최근 1초 평균 + 표준편차 1.6배 넘게
        let f = fl[0] + fl[1] + 0.6 * fl[2]
        hitEnv.append(f)
        let k = Int(1 / hs)
        if hitEnv.count > k { hitEnv.removeFirst(hitEnv.count - k) }
        if hitEnv.count > 10 {
            var m = 0.0, q = 0.0
            for x in hitEnv { m += x; q += x * x }
            m /= Double(hitEnv.count); let sd = (max(0, q / Double(hitEnv.count) - m * m)).squareRoot()
            if f > m + 1.6 * sd + 0.5 && t - lastHit > 0.18 {
                lastHit = t
                r.hits += 1
                r.hitSize = min(1, (f - m) / (4 * sd + 1))
            }
        }
        count += 1
        if count % 48 == 0 && tim.count >= 280 { r.tempo = tempo(hs) }
    }

    /// 갈래마다 되풀이 간격(자기 상관, 0~1로 나눔)을 구해 또렷한 갈래에 무게를 두고 합침 → 박자 간격.
    /// 120BPM 둘레를 조금 더 믿고, 반 간격도 충분히 또렷하면(180BPM까지) 그쪽을 씀. 그 간격으로 빗질해 박자 위치를 찾음
    private func tempo(_ hs: Double) -> (period: Double, conf: Double, anchor: Double)? {
        let cnt = tim.count
        let lo = Int(60 / 180 / hs), hi = Int((60 / 70 / hs).rounded(.up))
        guard hi + 1 < cnt / 2 else { return nil }
        var ns: [[Double]] = []
        var qs: [Double] = []
        var cs: [[Double]] = []
        var sds: [Double] = []
        for b in 0..<3 {
            let env = envs[b]
            var mean = 0.0
            for x in env { mean += x }
            mean /= Double(cnt)
            let e = env.map { $0 - mean }
            var r0 = 1e-9
            for x in e { r0 += x * x }
            var nb = [Double](repeating: 0, count: hi + 2)
            var q = 0.0
            for L in lo...(hi + 1) {
                var s = 0.0
                for i in L..<cnt { s += e[i] * e[i - L] }
                nb[L] = s / r0
                if L <= hi { q = max(q, nb[L]) }
            }
            ns.append(nb); qs.append(q + 1e-6); cs.append(e); sds.append((r0 / Double(cnt)).squareRoot() + 1e-9)
        }
        let qq = qs.map { $0 * $0 }
        let qsum = qq.reduce(0, +)
        let w = qq.map { $0 / qsum }
        var C = [Double](repeating: 0, count: hi + 2)
        for L in lo...(hi + 1) { for b in 0..<3 { C[L] += w[b] * ns[b][L] } }
        var best = lo, bestS = -Double.infinity
        for L in lo...hi {
            let bpm = 60 / (Double(L) * hs)
            let pw = exp(-0.5 * pow(log2(bpm / 120) / 0.9, 2))
            if C[L] * pw > bestS { bestS = C[L] * pw; best = L }
        }
        let conf = C[best]
        // 반 간격(두 배 빠르기)이 충분히 또렷하면 그쪽 (빠른 곡이 반 빠르기로 잡히지 않게)
        let h = Int((Double(best) / 2).rounded())
        if h - 1 >= lo && 60 / (Double(h) * hs) <= 180 {
            var j = h
            for c in (h - 1)...(h + 1) where c >= lo && c <= hi && C[c] > C[j] { j = c }
            if C[j] >= 0.5 * conf { best = j }
        }
        var off = 0.0
        if best > lo {
            let x = C[best - 1], y = C[best], z = C[best + 1]
            let dd = x - 2 * y + z
            if dd < 0 { off = max(-0.5, min(0.5, 0.5 * (x - z) / dd)) }
        }
        let Lf = Double(best) + off
        // 박자 위치: 갈래 흐름을 무게대로 합쳐 빗질
        var env = [Double](repeating: 0, count: cnt)
        for b in 0..<3 { let k = w[b] / sds[b]; for i in 0..<cnt { env[i] += k * envs[b][i] } }
        let last = cnt - 1
        var bp = 0, bs = -1.0
        for ph in 0..<best {
            var s = 0.0
            for k in 0..<6 {
                let i = Int((Double(last - ph) - Double(k) * Lf).rounded())
                if i >= 0 { s += env[i] }
            }
            if s > bs { bs = s; bp = ph }
        }
        return (Lf * hs, conf, tim[last - bp])
    }
}
