import Foundation

// 과속 안내 엔진 — Foundation만 써서 앱과 시뮬레이션(리눅스)에서 같은 코드로 돌아감.
//
// 일반 카메라
//  - 진행 방향 앞, 고속도로 500m·일반도로 300m 안에 들어오면 카드(제한속도·현재 속도·남은 거리)
//  - 앞쪽 판정: 진행 방향과 카메라 방향 차이 30° 이내, 옆으로 왼쪽 15m·오른쪽 40m 이내
//    (반대 차로 카메라는 보통 왼쪽 멀리 있음 — 한국은 우측 통행)
//  - 지나침: 카메라가 진행 방향 뒤로 15m 넘게 가거나, 위치가 없을 때는 추측 항법 거리로 판단
//  - 과속: 지금 속도 ≥ 제한+1 (해제는 제한+0.5 아래)
// 구간단속
//  - 시점 카메라까지는 일반 카메라처럼 안내('구간 시작' 표시)
//  - 시점을 지나면 구간 카드: 제한속도·현재 속도·구간 평균 속도·남은 거리
//    평균 = 시점 통과 후 달린 거리 ÷ 걸린 시간 (거리는 속도 적분 — 터널에서도 이어짐)
//    남은 거리 = max(구간 길이 − 달린 거리, 종점까지 직선거리)
//  - 과속: 평균 ≥ 제한+1(200m 이상 달린 뒤), 또는 종점이 알림 거리 안일 때 지금 속도 ≥ 제한+1
//  - 끝: 종점 카메라 통과, 또는 종점에서 800m 넘게 멀어짐(중간에 나감), 또는 길이+여유를 넘음
// 위치가 끊기면(터널) 마지막 진행 방향으로 속도 × 시간만큼 위치를 추정해 계속 판단

public struct GuideCamera: Equatable {
    public let lat: Double
    public let lon: Double
    public let limit: Int
    public let highway: Bool
    public let sectionStart: Bool
    public let sectionEnd: Bool
    public let length: Double        // 구간 길이(m), 모르면 0
    public let endLat: Double        // 짝지은 종점, 모르면 0
    public let endLon: Double

    public init(lat: Double, lon: Double, limit: Int, highway: Bool, sectionStart: Bool = false, sectionEnd: Bool = false,
                length: Double = 0, endLat: Double = 0, endLon: Double = 0) {
        self.lat = lat; self.lon = lon; self.limit = limit; self.highway = highway
        self.sectionStart = sectionStart; self.sectionEnd = sectionEnd
        self.length = length; self.endLat = endLat; self.endLon = endLon
    }
    public var lead: Double { highway ? 500 : 300 }
    var hasEnd: Bool { endLat != 0 && endLon != 0 }
}

public protocol GuideCameraSource {
    func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera]
}

public enum GuideCard: Equatable {
    case none
    case spot(limit: Int, meters: Double, sectionStart: Bool)
    case section(limit: Int, avg: Double?, meters: Double?)
}

public struct GuideOutput: Equatable {
    public var card: GuideCard
    public var speed: Double?          // km/h
    public var speeding: Bool
    public var deadReckoning: Bool     // 위치 없이 추정 중
}

public final class SpeedGuide {
    // 조정값
    static let maxAngle = 30.0
    static let maxLeft = 15.0, maxRight = 40.0
    static let behind = -15.0
    static let goodAccuracy = 50.0
    static let minSearchSpeed = 8.0     // km/h 이하에서는 진행 방향을 믿지 않음

    private let source: GuideCameraSource

    // 위치(최근 GPS 또는 추정)
    private var lat: Double?, lon: Double?
    private var course: Double?
    private var lastT: Double?
    private var lastFixT = -1e9

    // 다가가는 카메라
    private var target: GuideCamera?
    private var targetDist = 0.0           // 앞으로 남은 거리(m)
    private var recent: [(cam: GuideCamera, t: Double)] = []

    // 구간단속
    private struct Section {
        let cam: GuideCamera
        let startT: Double
        var traveled: Double
        var minEnd: Double
    }
    private var section: Section?

    private var speeding = false

    public init(source: GuideCameraSource) { self.source = source }

    public func reset() {
        lat = nil; lon = nil; course = nil; lastT = nil; target = nil; section = nil; speeding = false; recent = []
    }

    /// t: 초, 위치는 정확도 좋은 GPS가 있을 때만, course: 도(0=북), speed: km/h(차 값 우선, 없으면 GPS)
    public func update(t: Double, lat fixLat: Double?, lon fixLon: Double?, accuracy: Double?,
                       course fixCourse: Double?, speed: Double?) -> GuideOutput {
        let dt = lastT.map { min(max(t - $0, 0), 3) } ?? 0
        lastT = t
        let v = speed ?? 0
        let moved = v / 3.6 * dt

        // 1) 위치: GPS가 좋으면 그것, 아니면 마지막 방향으로 추정
        var fix = false
        if let a = fixLat, let b = fixLon, let acc = accuracy, acc <= Self.goodAccuracy {
            lat = a; lon = b; fix = true; lastFixT = t
            if let c = fixCourse, v >= Self.minSearchSpeed { course = c }
        } else if let a = lat, let b = lon, let c = course, moved > 0 {
            let p = Self.move(a, b, c, moved)
            lat = p.0; lon = p.1
        }

        // 2) 구간 진행 거리
        if section != nil { section!.traveled += moved }

        // 3) 다가가는 카메라 갱신·지나침 판정
        if let tg = target {
            if let a = lat, let b = lon, let c = course {
                let g = Self.geo(a, b, c, tg.lat, tg.lon)
                targetDist = g.along
                if g.along < Self.behind { pass(tg, t: t) }
                else if g.dist > tg.lead + 250 { target = nil }               // 다른 길로 감
                else if abs(g.lateral) > 120 && g.dist < 300 { target = nil }  // 옆길로 크게 벗어남
            } else {
                targetDist -= moved
                if targetDist < Self.behind { pass(tg, t: t) }
            }
        }

        // 4) 구간 끝 판정 (종점 카메라를 못 잡는 경우 대비)
        if var s = section {
            var end = false
            if s.cam.hasEnd, let a = lat, let b = lon {
                let d = Self.dist(a, b, s.cam.endLat, s.cam.endLon)
                s.minEnd = min(s.minEnd, d)
                if d > s.minEnd + 800 { end = true }                     // 중간에 나감
                if s.minEnd < 80 && d > s.minEnd + 60 && target == nil { end = true }   // 종점 근처를 지나 멀어짐
            }
            let cap = (s.cam.length > 0 ? s.cam.length : (s.cam.hasEnd ? Self.dist(s.cam.lat, s.cam.lon, s.cam.endLat, s.cam.endLon) * 1.3 : 20_000))
            if s.traveled > max(cap, s.cam.length) * 1.15 + 500 { end = true }
            section = end ? nil : s
        }

        // 5) 새 카메라 찾기 (진행 방향이 있을 때만)
        if target == nil, let a = lat, let b = lon, let c = course, v >= Self.minSearchSpeed || !fix {
            recent.removeAll { t - $0.t > 120 }
            var best: (GuideCamera, Double)?
            for cam in source.cameras(lat: a, lon: b, radius: 560) {
                if recent.contains(where: { Self.same($0.cam, cam) }) { continue }
                if section != nil && cam.sectionStart && Self.same(cam, section!.cam) { continue }
                let g = Self.geo(a, b, c, cam.lat, cam.lon)
                guard g.along > 20, g.along <= cam.lead, g.angle <= Self.maxAngle,
                      g.lateral >= -Self.maxLeft, g.lateral <= Self.maxRight else { continue }
                if best == nil || g.along < best!.1 { best = (cam, g.along) }
            }
            if let (cam, d) = best { target = cam; targetDist = d }
        }

        // 6) 카드·과속
        var card = GuideCard.none
        var over = false
        let up = Double(1), down = 0.5
        func exceeds(_ x: Double?, _ lim: Int) -> Bool {
            guard let x else { return false }
            return speeding ? x >= Double(lim) + down : x >= Double(lim) + up
        }
        if let s = section {
            let elapsed = t - s.startT
            let avg: Double? = (s.traveled >= 200 && elapsed >= 10) ? s.traveled / elapsed * 3.6 : nil
            var remain: Double? = nil
            if s.cam.length > 0 { remain = max(0, s.cam.length - s.traveled) }
            if s.cam.hasEnd, let a = lat, let b = lon {
                let d = Self.dist(a, b, s.cam.endLat, s.cam.endLon)
                remain = max(remain ?? 0, d)
            }
            if let tg = target, tg.sectionEnd { remain = max(0, targetDist) }
            card = .section(limit: s.cam.limit, avg: avg, meters: remain)
            let nearEnd = (remain ?? .infinity) <= s.cam.lead
            over = exceeds(avg, s.cam.limit) || (nearEnd && exceeds(speed, s.cam.limit))
            if let tg = target, !tg.sectionEnd, targetDist <= tg.lead { over = over || exceeds(speed, tg.limit) }
        } else if let tg = target, targetDist <= tg.lead {
            card = .spot(limit: tg.limit, meters: max(0, targetDist), sectionStart: tg.sectionStart)
            over = exceeds(speed, tg.limit)
        }
        speeding = over
        return GuideOutput(card: card, speed: speed, speeding: over, deadReckoning: t - lastFixT > 2.5)
    }

    private func pass(_ cam: GuideCamera, t: Double) {
        recent.append((cam, t))
        target = nil
        if cam.sectionEnd && section != nil { section = nil; return }
        if cam.sectionStart {
            let d0 = cam.hasEnd ? Self.dist(cam.lat, cam.lon, cam.endLat, cam.endLon) : .infinity
            section = Section(cam: cam, startT: t, traveled: max(0, -targetDist), minEnd: d0)
        }
    }

    // MARK: 계산

    static func same(_ a: GuideCamera, _ b: GuideCamera) -> Bool {
        abs(a.lat - b.lat) < 1e-6 && abs(a.lon - b.lon) < 1e-6
    }

    static func dist(_ a1: Double, _ o1: Double, _ a2: Double, _ o2: Double) -> Double {
        let mx = 111_320 * cos(a1 * .pi / 180)
        return hypot((o2 - o1) * mx, (a2 - a1) * 110_540)
    }

    /// 진행 방향 기준: 거리, 앞쪽 거리(along), 옆 거리(오른쪽 +), 방향 차이(도)
    static func geo(_ a: Double, _ o: Double, _ course: Double, _ ta: Double, _ to: Double)
        -> (dist: Double, along: Double, lateral: Double, angle: Double) {
        let mx = 111_320 * cos(a * .pi / 180)
        let x = (to - o) * mx, y = (ta - a) * 110_540
        let c = course * .pi / 180
        let fx = sin(c), fy = cos(c)            // 진행 방향 단위벡터 (동, 북)
        let along = x * fx + y * fy
        let lateral = x * fy - y * fx           // 오른쪽이 +
        let d = hypot(x, y)
        let ang = d > 0 ? abs(atan2(lateral, along)) * 180 / .pi : 0
        return (d, along, lateral, ang)
    }

    static func move(_ a: Double, _ o: Double, _ course: Double, _ m: Double) -> (Double, Double) {
        let c = course * .pi / 180
        let mx = 111_320 * cos(a * .pi / 180)
        return (a + m * cos(c) / 110_540, o + m * sin(c) / mx)
    }
}
