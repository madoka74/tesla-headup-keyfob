import Foundation
import CoreLocation
import CryptoKit

/// 과속 카메라 자료(cameras.bin, CAM4 — 카메라마다 접근 도로 경로, 구간 경로 포함). 형식은 SpeedGuide.swift CameraFile
/// 앱에 든 것과 내려받은 것(CameraData) 중 새 것을 씀
final class CameraIndex: GuideCameraSource {
    private let file: CameraFile
    let info: [String: Any]
    var count: Int { file.count }

    init?() {
        guard let pick = CameraData.current(),
              let d = try? Data(contentsOf: pick.bin, options: .alwaysMapped), let f = CameraFile(d) else { return nil }
        file = f
        info = pick.info
    }

    func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera] { file.cameras(lat: lat, lon: lon, radius: radius) }
}

/// 카메라 자료 자동 갱신: GitHub 릴리스 'cameras'(매달 자동으로 새로 만듦)의 cameras.json 을 일주일에 한 번 보고,
/// 지금 쓰는 것보다 새로 만든 자료면 cameras.bin 을 내려받아 크기·해시·읽기까지 확인한 뒤 바꿔 둠
enum CameraData {
    static let remote = URL(string: "https://github.com/madoka74/tesla-headup-keyfob/releases/download/cameras/")!
    static let format = "CAM4"
    static let checkEvery: TimeInterval = 7 * 24 * 3600
    static let updated = Notification.Name("CameraDataUpdated")
    private static let lastCheckKey = "camerasLastCheck"
    private static var busy = false

    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cameras", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func json(_ url: URL?) -> [String: Any]? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// 쓸 자료: 내려받은 것이 형식이 맞고 파일 크기가 맞고 앱에 든 것보다 나중에 만든 것이면 그것, 아니면 앱에 든 것
    static func current() -> (bin: URL, info: [String: Any])? {
        var best: (bin: URL, info: [String: Any])?
        if let b = Bundle.main.url(forResource: "cameras", withExtension: "bin") {
            best = (b, json(Bundle.main.url(forResource: "cameras", withExtension: "json")) ?? [:])
        }
        let b = dir.appendingPathComponent("cameras.bin")
        if let j = json(dir.appendingPathComponent("cameras.json")), (j["format"] as? String) == format,
           let size = j["size"] as? Int,
           let real = (try? FileManager.default.attributesOfItem(atPath: b.path))?[.size] as? Int, real == size,
           (j["built"] as? String ?? "") > (best?.info["built"] as? String ?? "") {
            best = (b, j)
        }
        return best
    }

    /// 앱이 켜질 때 부름. 일주일 안에 확인했으면 그냥 넘어감
    static func checkForUpdate() {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        guard !busy, Date().timeIntervalSince1970 - last > checkEvery else { return }
        busy = true
        let have = current()?.info["built"] as? String ?? ""
        var req = URLRequest(url: remote.appendingPathComponent("cameras.json"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        URLSession.shared.dataTask(with: req) { data, resp, err in
            func finish(_ msg: String, checked: Bool) {
                if checked { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey) }
                busy = false
                DriveLog.shared.log("카메라 자료 확인: " + msg)
            }
            guard let data, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return finish("받지 못함 \(err?.localizedDescription ?? String((resp as? HTTPURLResponse)?.statusCode ?? 0))", checked: false)
            }
            guard (j["format"] as? String) == format else { return finish("형식이 달라 앱 업데이트가 필요함 (\((j["format"] as? String) ?? "-"))", checked: true) }
            let built = j["built"] as? String ?? ""
            guard built > have else { return finish("최신 (\(have))", checked: true) }
            guard let size = j["size"] as? Int, let sha = j["sha256"] as? String else { return finish("크기·해시 정보 없음", checked: true) }
            let breq = URLRequest(url: remote.appendingPathComponent("cameras.bin"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
            URLSession.shared.downloadTask(with: breq) { tmp, resp2, err2 in
                guard let tmp, (resp2 as? HTTPURLResponse)?.statusCode == 200,
                      let d = try? Data(contentsOf: tmp, options: .alwaysMapped) else {
                    return finish("자료 파일 받지 못함 \(err2?.localizedDescription ?? "")", checked: false)
                }
                let hex = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
                guard d.count == size, hex == sha else { return finish("받은 파일이 맞지 않음 (크기 \(d.count)/\(size))", checked: false) }
                guard let f = CameraFile(d), f.count > 0 else { return finish("받은 파일을 읽지 못함", checked: true) }
                // bin 먼저 바꾸고 json 나중 (중간에 끊기면 크기가 안 맞아 앱에 든 자료를 씀)
                let fm = FileManager.default
                let bin = dir.appendingPathComponent("cameras.bin"), js = dir.appendingPathComponent("cameras.json")
                do {
                    try? fm.removeItem(at: js)
                    let staged = dir.appendingPathComponent("cameras.bin.new")
                    try? fm.removeItem(at: staged)
                    try fm.copyItem(at: tmp, to: staged)
                    if fm.fileExists(atPath: bin.path) { _ = try fm.replaceItemAt(bin, withItemAt: staged) } else { try fm.moveItem(at: staged, to: bin) }
                    try data.write(to: js, options: .atomic)
                } catch {
                    return finish("저장 실패 \(error.localizedDescription)", checked: false)
                }
                finish("새 자료로 바꿈 \(have) → \(built), 카메라 \(f.count)곳 (기준일 \((j["dataDate"] as? String) ?? "-"))", checked: true)
                DispatchQueue.main.async { NotificationCenter.default.post(name: updated, object: nil) }
            }.resume()
        }.resume()
    }
}

/// 위치를 받아 1초마다 과속 안내 엔진(SpeedGuide)을 돌림.
/// 새 위치가 없던 1초(터널 등)는 위치 없이 넘겨 엔진이 속도 × 시간으로 추정하게 함.
final class CameraWatcher: NSObject, CLLocationManagerDelegate {
    private let lm = CLLocationManager()
    private var index = CameraIndex()
    private var newData = false            // 새로 받은 자료가 있음 — 멈춰 있거나 다음에 켤 때 바꿈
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
        makeGuide()
        NotificationCenter.default.addObserver(forName: CameraData.updated, object: nil, queue: .main) { [weak self] _ in self?.newData = true }
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        lm.activityType = .automotiveNavigation
        lm.distanceFilter = kCLDistanceFilterNone
        lm.pausesLocationUpdatesAutomatically = false
    }

    private func makeGuide() {
        guide = nil
        if let index {
            let g = SpeedGuide(source: index)
            g.log = { DriveLog.shared.log("판단 " + $0) }
            guide = g
        }
    }

    /// 새로 받은 카메라 자료로 바꿈 (안내 중이던 카드는 처음부터 다시 판단)
    private func reloadData() {
        newData = false
        guard let i = CameraIndex() else { return }
        index = i
        makeGuide()
        DriveLog.shared.log("카메라 자료 바꿈: \(i.count)곳, 기준일 \((i.info["dataDate"] as? String) ?? "-")")
    }

    private struct SavedSection: Codable { let memo: SpeedGuide.SectionMemo; let at: Date }
    private static let memoKey = "guideSection"

    func start() {
        if newData { reloadData() }
        if lm.authorizationStatus == .notDetermined { lm.requestWhenInUseAuthorization() }
        lm.startUpdatingLocation()
        // 구간단속 중에 앱이 내려갔다 온 것이면 이어 감 (12/26 기록: 다시 열면 구간 카드가 사라졌음)
        let ud = UserDefaults.standard
        if let d = ud.data(forKey: Self.memoKey), let s = try? JSONDecoder().decode(SavedSection.self, from: d) {
            guide?.resume(s.memo, gap: Date().timeIntervalSince(s.at))
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.step() }
    }

    func stop() {
        lm.stopUpdatingLocation()
        timer?.invalidate(); timer = nil
        if let m = guide?.sectionMemo(), let d = try? JSONEncoder().encode(SavedSection(memo: m, at: Date())) {
            UserDefaults.standard.set(d, forKey: Self.memoKey)
        } else if !(guide?.resuming ?? false) {       // 이어 갈지 정하기 전에 또 내려가면 앞서 저장한 것을 그대로 둠
            UserDefaults.standard.removeObject(forKey: Self.memoKey)
        }
        guide?.reset(); fix = nil
        onGuide?(GuideOutput(card: .none, speed: nil, speeding: false, deadReckoning: false))
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways { m.startUpdatingLocation() }
    }

    static func describe(_ c: GuideCard) -> String {
        switch c {
        case .none: return "-"
        case .spot(let l, let m, let st, let mob): return (mob ? "이동식" : "일반") + "\(l) \(Int(m))m" + (st ? " 시점" : "")
        case .section(let l, let a, let m): return "구간\(l) 평균\(a.map { String(Int($0)) } ?? "-") 남은\(m.map { String(Int($0)) } ?? "-")"
        }
    }

    /// 주행 중 '카메라를 지났는데 알림이 없었다' 표시 — 그 순간 판단에 필요한 것을 기록에 남김
    func markMissed(index n: Int) {
        var lines = ["★★★ 표시 \(n)번째"]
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
                                    cam.highway ? " 고속" : "", cam.sectionStart ? " 시점" : "", cam.sectionEnd ? " 종점" : (cam.mobile ? " 이동식" : ""),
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
        // 물방울 밤·비 효과용 대략 위치 (약 5km 단위, v1.0.28)
        if loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 3000 { Ambience.coarse = (lat: loc.coordinate.latitude, lon: loc.coordinate.longitude) }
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
        if newData, (speed() ?? 0) < 3 { reloadData() }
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
                let kind = cam.sectionStart ? "시" : (cam.sectionEnd ? "종" : (cam.mobile ? "이" : ""))
                return course == nil ? "\(cam.limit)\(kind)@\(Int(g.dist))m"
                    : "\(cam.limit)\(kind)@앞\(Int(g.along))/옆\(Int(g.lateral))/\(Int(g.angle))°"
            }
            if !near.isEmpty { line += " | 주변 " + near.joined(separator: " ") }
        }
        DriveLog.shared.log(line)
    }
}
