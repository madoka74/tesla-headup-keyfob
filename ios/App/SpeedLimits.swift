import Foundation
import CoreLocation

/// 앱에 담긴 제한속도 자료(speedlimits.bin) — tools/build_speedlimits.py 형식
final class SpeedLimitIndex {
    private let data: Data
    private let cells: Int
    private let segBase: Int

    init?() {
        guard let url = Bundle.main.url(forResource: "speedlimits", withExtension: "bin"),
              let d = try? Data(contentsOf: url, options: .alwaysMapped),
              d.count >= 8, d.prefix(4) == Data("SPL1".utf8) else { return nil }
        data = d
        cells = Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        segBase = 8 + 12 * cells
    }

    /// 자료 출처·날짜 (설정 화면 표시용)
    static var info: [String: Any] {
        guard let url = Bundle.main.url(forResource: "speedlimits", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return j
    }

    private func u32(_ o: Int) -> UInt32 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } }
    private func i16(_ o: Int) -> Int16 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: Int16.self) } }
    private func u8(_ o: Int) -> UInt8 { data[data.startIndex + o] }

    private func cell(_ key: UInt32) -> (Int, Int)? {
        var lo = 0, hi = cells - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let k = u32(8 + 12 * mid)
            if k == key { return (Int(u32(8 + 12 * mid + 4)), Int(u32(8 + 12 * mid + 8))) }
            if k < key { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }

    /// 위치·진행 방향(도, 없으면 nil)에 맞는 도로의 제한속도(km/h)
    func limit(lat: Double, lon: Double, course: Double?) -> Int? {
        let ky = Int(floor(lat * 100)) - 3300
        let kx = Int(floor(lon * 100)) - 12400
        let mx = 111_320 * cos(lat * .pi / 180)
        let my = 110_540.0
        var best: (score: Double, speed: Int)?
        for dy in -1...1 {
            for dx in -1...1 {
                let cy = ky + dy, cx = kx + dx
                guard cy >= 0, cx >= 0, cx < 1000 else { continue }
                guard let (off, n) = cell(UInt32(cy * 1000 + cx)) else { continue }
                let olat = Double(cy + 3300) / 100, olon = Double(cx + 12400) / 100
                for i in 0..<n {
                    let o = segBase + (off + i) * 10
                    let la1 = olat + Double(i16(o)) * 1e-6, lo1 = olon + Double(i16(o + 2)) * 1e-6
                    let la2 = olat + Double(i16(o + 4)) * 1e-6, lo2 = olon + Double(i16(o + 6)) * 1e-6
                    let spd = Int(u8(o + 8)), twoWay = (u8(o + 9) & 1) == 1
                    // 현재 위치를 원점으로 한 평면 좌표(m)
                    let x1 = (lo1 - lon) * mx, y1 = (la1 - lat) * my
                    let x2 = (lo2 - lon) * mx, y2 = (la2 - lat) * my
                    let vx = x2 - x1, vy = y2 - y1
                    let len2 = vx * vx + vy * vy
                    var t = len2 > 0 ? -(x1 * vx + y1 * vy) / len2 : 0
                    t = min(1, max(0, t))
                    let dist = hypot(x1 + vx * t, y1 + vy * t)
                    guard dist <= 30 else { continue }
                    var diff = 0.0
                    if let c = course, len2 > 0 {
                        let b = atan2(vx, vy) * 180 / .pi
                        diff = abs((b - c).truncatingRemainder(dividingBy: 360))
                        if diff > 180 { diff = 360 - diff }
                        if twoWay { diff = min(diff, 180 - diff) }
                        guard diff <= 45 else { continue }
                    }
                    let score = dist + diff * 0.3
                    if best == nil || score < best!.score { best = (score, spd) }
                }
            }
        }
        return best?.speed
    }
}

/// 위치로 제한속도 찾기 + GPS 속도(차 속도를 못 받을 때 대신 씀)
final class SpeedWatcher: NSObject, CLLocationManagerDelegate {
    private let lm = CLLocationManager()
    private let index = SpeedLimitIndex()
    private let work = DispatchQueue(label: "speed.match")
    var onUpdate: ((_ limit: Int?, _ gpsKmh: Double?) -> Void)?
    private var limit: Int?
    private var lastMatch = Date.distantPast

    var hasData: Bool { index != nil }

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        lm.activityType = .automotiveNavigation
        lm.distanceFilter = kCLDistanceFilterNone
        lm.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        guard index != nil else { return }
        if lm.authorizationStatus == .notDetermined { lm.requestWhenInUseAuthorization() }
        lm.startUpdatingLocation()
    }

    func stop() { lm.stopUpdatingLocation() }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways { m.startUpdatingLocation() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last, let index else { return }
        let gps: Double? = loc.speed >= 0 ? loc.speed * 3.6 : nil
        let good = loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 40
        let course: Double? = (loc.course >= 0 && loc.speed > 3) ? loc.course : nil
        work.async {
            if good, let v = index.limit(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, course: course) {
                self.limit = v
                self.lastMatch = Date()
            } else if good && Date().timeIntervalSince(self.lastMatch) > 30 {
                // 30초 넘게 맞는 도로가 없으면 제한속도 모름 (터널처럼 위치가 안 잡힐 때는 이전 값 유지)
                self.limit = nil
            }
            let l = self.limit
            DispatchQueue.main.async { self.onUpdate?(l, good ? gps : nil) }
        }
    }
}
