import Foundation
import CoreLocation

struct SpeedCamera: Equatable {
    let lat: Double
    let lon: Double
    let limit: Int
    let highway: Bool
    let sectionStart: Bool
    let sectionEnd: Bool
    let length: Double          // 구간단속 길이(m), 없으면 0

    /// 알려 주기 시작하는 거리: 고속도로 500m, 일반도로 300m
    var lead: Double { highway ? 500 : 300 }
}

/// 앱에 담긴 과속 카메라 자료(cameras.bin) — tools/build_cameras.py 형식
final class CameraIndex {
    private let data: Data
    let count: Int

    init?() {
        guard let url = Bundle.main.url(forResource: "cameras", withExtension: "bin"),
              let d = try? Data(contentsOf: url, options: .alwaysMapped),
              d.count >= 8, d.prefix(4) == Data("CAM1".utf8) else { return nil }
        data = d
        count = Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard d.count >= 8 + count * 12 else { return nil }
    }

    static var info: [String: Any] {
        guard let url = Bundle.main.url(forResource: "cameras", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return j
    }

    private func latE6(_ i: Int) -> Int32 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8 + i * 12, as: Int32.self) } }

    private func camera(_ i: Int) -> SpeedCamera {
        let o = 8 + i * 12
        return data.withUnsafeBytes { p in
            let la = p.loadUnaligned(fromByteOffset: o, as: Int32.self)
            let lo = p.loadUnaligned(fromByteOffset: o + 4, as: Int32.self)
            let lim = p.loadUnaligned(fromByteOffset: o + 8, as: UInt8.self)
            let fl = p.loadUnaligned(fromByteOffset: o + 9, as: UInt8.self)
            let len = p.loadUnaligned(fromByteOffset: o + 10, as: UInt16.self)
            return SpeedCamera(lat: Double(la) / 1e6, lon: Double(lo) / 1e6, limit: Int(lim),
                               highway: fl & 1 != 0, sectionStart: fl & 2 != 0, sectionEnd: fl & 4 != 0,
                               length: Double(len))
        }
    }

    /// 위도 ±dLat, 경도 ±dLon 안의 카메라
    func near(lat: Double, lon: Double, dLat: Double, dLon: Double) -> [SpeedCamera] {
        let lo = Int32((lat - dLat) * 1e6), hi = Int32((lat + dLat) * 1e6)
        var a = 0, b = count
        while a < b { let m = (a + b) / 2; if latE6(m) < lo { a = m + 1 } else { b = m } }
        var out: [SpeedCamera] = []
        var i = a
        while i < count && latE6(i) <= hi {
            let c = camera(i)
            if abs(c.lon - lon) <= dLon { out.append(c) }
            i += 1
        }
        return out
    }
}

/// 위치·진행 방향으로 앞쪽 과속 카메라를 찾음. GPS 속도도 함께 알려 줌(차 속도를 못 받을 때 대신 씀).
final class CameraWatcher: NSObject, CLLocationManagerDelegate {
    private let lm = CLLocationManager()
    private let index = CameraIndex()
    private let work = DispatchQueue(label: "camera.match")

    /// (단속 중인 제한속도 또는 nil, GPS 속도 km/h 또는 nil)
    var onUpdate: ((_ limit: Int?, _ gpsKmh: Double?) -> Void)?

    // work 큐에서만 씀
    private var target: SpeedCamera?       // 다가가는 카메라
    private var sectionLimit: Int?         // 구간단속 중이면 제한속도
    private var sectionLeft: Double = 0    // 구간단속 남은 거리(m)
    private var last: CLLocation?

    var hasData: Bool { index != nil }
    var cameraCount: Int { index?.count ?? 0 }

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        lm.activityType = .automotiveNavigation
        lm.distanceFilter = kCLDistanceFilterNone
        lm.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        if lm.authorizationStatus == .notDetermined { lm.requestWhenInUseAuthorization() }
        lm.startUpdatingLocation()
    }

    func stop() { lm.stopUpdatingLocation() }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways { m.startUpdatingLocation() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        let good = loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 50
        let gps: Double? = (good && loc.speed >= 0) ? loc.speed * 3.6 : nil
        work.async {
            if good { self.step(loc) }
            let l = self.sectionLimit ?? self.target?.limit
            DispatchQueue.main.async { self.onUpdate?(l, gps) }
        }
    }

    // MARK: 판단 (터널처럼 위치가 안 잡히면 호출되지 않으므로 상태가 그대로 유지됨)

    private static func dist(_ a: CLLocationCoordinate2D, _ lat: Double, _ lon: Double) -> (d: Double, bearing: Double) {
        let mx = 111_320 * cos(a.latitude * .pi / 180)
        let x = (lon - a.longitude) * mx, y = (lat - a.latitude) * 110_540
        return (hypot(x, y), atan2(x, y) * 180 / .pi)
    }

    private static func angle(_ a: Double, _ b: Double) -> Double {
        var d = abs((a - b).truncatingRemainder(dividingBy: 360))
        if d > 180 { d = 360 - d }
        return d
    }

    private func step(_ loc: CLLocation) {
        let moved = last.map { loc.distance(from: $0) } ?? 0
        last = loc
        guard let index else { return }
        let here = loc.coordinate
        let course: Double? = (loc.course >= 0 && loc.speed > 2) ? loc.course : nil

        // 구간단속 중
        if sectionLimit != nil {
            sectionLeft -= moved
            if sectionLeft <= 0 { sectionLimit = nil }
        }

        // 다가가던 카메라를 지났는지
        if let t = target {
            let (d, b) = Self.dist(here, t.lat, t.lon)
            let behind = course.map { Self.angle($0, b) > 100 } ?? false
            if (behind && d < 200) || d > t.lead + 200 {
                target = nil
                if t.sectionStart && t.length > 0 && (behind && d < 200) {
                    sectionLimit = t.limit
                    sectionLeft = t.length + 150
                }
                if t.sectionEnd { sectionLimit = nil }
            }
        }

        // 앞쪽 카메라 찾기 (진행 방향 ±25°, 옆으로 35m 이내, 알림 거리 안)
        guard target == nil, let c = course else { return }
        let dLon = 0.006 / max(0.3, cos(here.latitude * .pi / 180))
        var best: (d: Double, cam: SpeedCamera)?
        for cam in index.near(lat: here.latitude, lon: here.longitude, dLat: 0.0055, dLon: dLon) {
            let (d, b) = Self.dist(here, cam.lat, cam.lon)
            guard d <= cam.lead, d > 15 else { continue }
            let diff = Self.angle(c, b)
            guard diff <= 25, d * sin(diff * .pi / 180) <= 35 else { continue }
            if best == nil || d < best!.d { best = (d, cam) }
        }
        if let b = best { target = b.cam }
    }
}
