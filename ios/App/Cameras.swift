import Foundation
import CoreLocation

/// 앱에 담긴 과속 카메라 자료(cameras.bin, CAM4 — 카메라마다 접근 도로 경로, 구간 경로 포함). 형식은 SpeedGuide.swift CameraFile
final class CameraIndex: GuideCameraSource {
    private let file: CameraFile
    var count: Int { file.count }

    init?() {
        guard let url = Bundle.main.url(forResource: "cameras", withExtension: "bin"),
              let d = try? Data(contentsOf: url, options: .alwaysMapped), let f = CameraFile(d) else { return nil }
        file = f
    }

    static var info: [String: Any] {
        guard let url = Bundle.main.url(forResource: "cameras", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return j
    }

    func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera] { file.cameras(lat: lat, lon: lon, radius: radius) }
}

/// 위치를 받아 1초마다 과속 안내 엔진(SpeedGuide)을 돌림.
/// 새 위치가 없던 1초(터널 등)는 위치 없이 넘겨 엔진이 속도 × 시간으로 추정하게 함.
final class CameraWatcher: NSObject, CLLocationManagerDelegate {
    private let lm = CLLocationManager()
    private let index = CameraIndex()
    private var guide: SpeedGuide?
    private var timer: Timer?
    private var fix: CLLocation?           // 아직 엔진에 안 넘긴 최신 위치
    private var lastLoc: CLLocation?        // 가장 최근 위치 (놓침 표시용)
    // 차 위치 (블루투스로 1초마다): 차가 GPS·바퀴·관성으로 보정한 값이라 도심에서 휴대폰보다 정확 → 있으면 우선
    private var car: (lat: Double, lon: Double, heading: Double?, acc: Double, at: Date)?
    private var carUsedAt = Date.distantPast
    private var lastLogLine = Date.distantPast
    private var lastSource = ""
    private var trail: [(Double, Double, Double, Double)] = []   // 최근 위치 자취: 위도, 경도, 정확도, 방향
    private let t0 = Date()

    /// 지금 속도(차 값 우선) — CarStore가 채움
    var speed: () -> Double? = { nil }
    /// GPS 속도(km/h) — 차 속도를 못 받을 때 CarStore가 대신 씀
    var onGPS: ((Double) -> Void)?
    var onGuide: ((GuideOutput) -> Void)?

    var hasData: Bool { index != nil }
    var cameraCount: Int { index?.count ?? 0 }

    override init() {
        super.init()
        if let index {
            let g = SpeedGuide(source: index)
            g.log = { DriveLog.shared.log("판단 " + $0) }
            guide = g
        }
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        lm.activityType = .automotiveNavigation
        lm.distanceFilter = kCLDistanceFilterNone
        lm.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        if lm.authorizationStatus == .notDetermined { lm.requestWhenInUseAuthorization() }
        lm.startUpdatingLocation()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.step() }
    }

    func stop() {
        lm.stopUpdatingLocation()
        timer?.invalidate(); timer = nil
        guide?.reset(); fix = nil
        onGuide?(GuideOutput(card: .none, speed: nil, speeding: false, deadReckoning: false))
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways { m.startUpdatingLocation() }
    }

    static func describe(_ c: GuideCard) -> String {
        switch c {
        case .none: return "-"
        case .spot(let l, let m, let st): return "일반\(l) \(Int(m))m" + (st ? " 시점" : "")
        case .section(let l, let a, let m): return "구간\(l) 평균\(a.map { String(Int($0)) } ?? "-") 남은\(m.map { String(Int($0)) } ?? "-")"
        }
    }

    /// 주행 중 '카메라를 지났는데 알림이 없었다' 표시 — 그 순간 판단에 필요한 것을 기록에 남김
    func markMissed(index n: Int) {
        var lines = ["★★★ 놓침 표시 \(n)번째"]
        if let c = car { lines.append(String(format: "  차 위치 %.6f,%.6f 방향 %@ %.0f초 전", c.lat, c.lon, c.heading.map { String(Int($0)) } ?? "-", Date().timeIntervalSince(c.at))) }
        if let f = lastLoc {
            lines.append(String(format: "  위치 %.6f,%.6f ±%.0fm 방향 %.0f(±%.0f) GPS속도 %.0f %.0f초 전",
                                f.coordinate.latitude, f.coordinate.longitude, f.horizontalAccuracy,
                                f.course, f.courseAccuracy, max(0, f.speed) * 3.6, -f.timestamp.timeIntervalSinceNow))
        } else { lines.append("  위치 없음") }
        lines.append("  속도(앱) " + (speed().map { String(format: "%.0f", $0) } ?? "-"))
        if let guide { lines.append("  " + guide.debugState(t: Date().timeIntervalSince(t0))) }
        // 반경 1.5km 카메라 전부: 진행 방향 기준 앞/옆 거리·각도 (지나온 것은 앞 거리가 음수)
        if let f = lastLoc, let index {
            let a = f.coordinate.latitude, b = f.coordinate.longitude, c = f.course >= 0 ? f.course : 0
            let cams = index.cameras(lat: a, lon: b, radius: 1500)
                .map { ($0, SpeedGuide.geo(a, b, c, $0.lat, $0.lon)) }
                .sorted { $0.1.dist < $1.1.dist }
            lines.append("  반경 1.5km 카메라 \(cams.count)곳" + (cams.isEmpty ? " — 자료에 없음" : ""))
            for (cam, g) in cams.prefix(25) {
                lines.append(String(format: "   %.6f,%.6f 제한%d%@%@%@ 거리%.0f 앞%.0f 옆%.0f 각%.0f°", cam.lat, cam.lon, cam.limit,
                                    cam.highway ? " 고속" : "", cam.sectionStart ? " 시점" : "", cam.sectionEnd ? " 종점" : "",
                                    g.dist, g.along, g.lateral, g.angle))
            }
        }
        // 지난 90초 위치 자취
        lines.append("  지난 90초 위치: " + trail.map { String(format: "%.6f,%.6f/%.0f/%.0f", $0.0, $0.1, $0.2, $0.3) }.joined(separator: " "))
        lines.append("★★★ 끝")
        for l in lines { DriveLog.shared.log(l) }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        fix = loc
        lastLoc = loc
        trail.append((loc.coordinate.latitude, loc.coordinate.longitude, loc.horizontalAccuracy, loc.course))
        if trail.count > 90 { trail.removeFirst(trail.count - 90) }
        if loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 50 && loc.speed >= 0 { onGPS?(loc.speed * 3.6) }
        if loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 30 { lastGoodPhone = Date() }
    }
    /// 휴대폰 GPS가 마지막으로 좋았던 때 — 달리는 중 5초 넘게 없으면 터널(차 위치는 차가 추정해 계속 옴)
    private var lastGoodPhone = Date.distantPast

    func carFix(lat: Double, lon: Double, heading: Double?, acc: Double?, est: Bool) {
        // 보정된 위치면 정확도는 좋게(8m), 아니면 차가 준 GPS 정확도
        car = (lat, lon, heading, est ? 8 : max(5, acc ?? 15), Date())
    }

    private var lastPhoneTS: Date?
    private func step() {
        guard let guide else { return }
        var la: Double?, lo: Double?, acc: Double?, course: Double?
        var source = "없음"
        // 1순위: 좋은 휴대폰 GPS (1초마다 오고 지연이 짧음). 차 위치는 블루투스 응답이 늦을 때 오래된 값이 섞여
        // 위치가 수백 m 오락가락했음(v0.9.3 기록 21:14) → 휴대폰이 나쁠 때만 차 위치
        if let f = fix, f.horizontalAccuracy >= 0, f.horizontalAccuracy <= 15, -f.timestamp.timeIntervalSinceNow < 1.5 {
            la = f.coordinate.latitude; lo = f.coordinate.longitude; acc = f.horizontalAccuracy
            lastPhoneTS = f.timestamp
            course = (f.course >= 0 && f.courseAccuracy >= 0 && f.courseAccuracy <= 25) ? f.course : nil
            if course == nil, let c = car, Date().timeIntervalSince(c.at) < 3 { course = c.heading }
            source = "폰"
        } else if let c = car, Date().timeIntervalSince(c.at) < 2.5, c.at > carUsedAt {
            // 2순위: 차 위치 (새 값일 때만 — 같은 값을 두 번 쓰지 않음)
            la = c.lat; lo = c.lon; acc = c.acc; course = c.heading
            carUsedAt = c.at; source = "차"
        } else if let f = fix, f.horizontalAccuracy >= 0, -f.timestamp.timeIntervalSinceNow < 2 {
            // 2순위: 휴대폰 GPS (방향은 오차 25° 이하일 때만)
            la = f.coordinate.latitude; lo = f.coordinate.longitude; acc = f.horizontalAccuracy
            lastPhoneTS = f.timestamp
            course = (f.course >= 0 && f.courseAccuracy >= 0 && f.courseAccuracy <= 25) ? f.course : nil
            source = "폰"
        }
        fix = nil
        let v = speed()
        // 위치 지연 보정: 받은 위치는 실제보다 늦음 (차 위치는 휴대폰 GPS보다 평균 0.7초 더 늦음 — v0.9.2 기록 578곳 비교,
        // 휴대폰 GPS도 0.5초쯤 늦음) → 받은 뒤 지난 시간 + 그 지연만큼 진행 방향으로 앞당김
        var ahead = 0.0
        if let a = la, let b = lo, let c = course, let sp = v, sp > 5 {
            let age: Double
            if source == "차", let cf = car { age = Date().timeIntervalSince(cf.at) + 1.2 }
            else if let f = lastPhoneTS { age = Date().timeIntervalSince(f) + 0.5 }
            else { age = 0.5 }
            ahead = sp / 3.6 * min(age, 3)
            (la, lo) = SpeedGuide.move(a, b, c, ahead)
        }
        let tunnel = (v ?? 0) > 15 && Date().timeIntervalSince(lastGoodPhone) > 5 && Date().timeIntervalSince(t0) > 20
        let out = guide.update(t: Date().timeIntervalSince(t0), lat: la, lon: lo, accuracy: acc, course: course, speed: v, estimated: tunnel)
        onGuide?(out)
        // 기록: 위치·방향·속도·카드 + 반경 600m 카메라의 (앞 거리/옆 거리/각도)
        let moving = (v ?? 0) > 1 || out.card != .none
        if !moving && Date().timeIntervalSince(lastLogLine) < 15 && source == lastSource { return }
        lastLogLine = Date(); lastSource = source
        var line = "위치(\(source))" + (tunnel ? "[터널]" : "") + " " + (la.map { String(format: "%.6f,%.6f ±%.0f", $0, lo!, acc ?? -1) } ?? "없음")
            + (ahead > 0 ? String(format: " 앞당김%.0f", ahead) : "")
            + " 방향 " + (course.map { String(format: "%.0f", $0) } ?? "-")
            + " 속도 " + (v.map { String(format: "%.0f", $0) } ?? "-")
            + " 카드 " + Self.describe(out.card) + (out.speeding ? " 과속" : "") + (out.deadReckoning ? " 추정" : "")
        if let a = la, let b = lo, let index {
            let near = index.cameras(lat: a, lon: b, radius: 600)
                .sorted { SpeedGuide.dist(a, b, $0.lat, $0.lon) < SpeedGuide.dist(a, b, $1.lat, $1.lon) }.prefix(6).map { cam -> String in
                let g = SpeedGuide.geo(a, b, course ?? 0, cam.lat, cam.lon)
                let kind = cam.sectionStart ? "시" : (cam.sectionEnd ? "종" : "")
                return course == nil ? "\(cam.limit)\(kind)@\(Int(g.dist))m"
                    : "\(cam.limit)\(kind)@앞\(Int(g.along))/옆\(Int(g.lateral))/\(Int(g.angle))°"
            }
            if !near.isEmpty { line += " | 주변 " + near.joined(separator: " ") }
        }
        DriveLog.shared.log(line)
    }
}
