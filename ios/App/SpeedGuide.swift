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
    /// 실제 도로(OSM)에 맞춘 카메라의 도로 방향 — 일방통행이면 진행 방향(0~359), 아니면 0~179. 모르면 nil
    public let bearing: Double?
    public let oneway: Bool
    public let grade: Bool           // 지하차도·고가 등 층이 다른 도로 위
    public let zone: Bool            // 보호구역(어린이·노인) 카메라

    public init(lat: Double, lon: Double, limit: Int, highway: Bool, sectionStart: Bool = false, sectionEnd: Bool = false,
                length: Double = 0, endLat: Double = 0, endLon: Double = 0, bearing: Double? = nil, oneway: Bool = false, grade: Bool = false, zone: Bool = false) {
        self.lat = lat; self.lon = lon; self.limit = limit; self.highway = highway
        self.sectionStart = sectionStart; self.sectionEnd = sectionEnd
        self.length = length; self.endLat = endLat; self.endLon = endLon
        self.bearing = bearing; self.oneway = oneway; self.grade = grade; self.zone = zone
    }

    /// 옆 거리 허용(왼쪽, 오른쪽 m): 도로에 맞춘 카메라는 도로 가운데 선 위 점이라 좁게, 아니면 원래 자료 기준으로
    var lateralLimits: (left: Double, right: Double) {
        // 도로에 못 맞춘 보호구역 카메라: 좌표가 학교·골목 쪽을 가리키는 경우가 많아 좁게 (v0.9.2 실차: 큰길에서 골목 30 카드)
        if bearing == nil { return zone ? (20, 25) : (SpeedGuide.maxLeft, SpeedGuide.maxRight) }
        return grade ? (12, 10) : (30, 20)     // 지하차도·고가 위 카메라는 바로 옆 땅 위 도로와 겹치므로 더 좁게
    }

    /// 진행 방향이 카메라 도로 방향과 맞는지 (도로에 맞춘 카메라만 확인 — 옆길·교차 도로·반대편 일방통행 제외)
    func headingDiff(_ course: Double) -> Double {
        guard let b = bearing else { return 0 }
        var d = abs(course - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d = 360 - d }
        if !oneway { d = min(d, 180 - d) }
        return d
    }
    /// 진행 방향이 카메라가 찍는 도로 방향과 맞는지.
    /// toward: 차에서 카메라로 가는 방향 — 굽은 길로 다가갈 땐 지금 진행 방향보다 이게 도로 방향에 가까움
    /// (v0.9.1 실차: 굽은 길에서 35°를 넘어 카드가 늦게 뜬 곳이 있었음)
    func headingFits(_ course: Double, toward: Double? = nil) -> Bool {
        let d = headingDiff(course)
        if d <= 35 { return true }
        if let tw = toward, headingDiff(tw) <= 30, d <= 65 { return true }
        return false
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
    // 공공데이터 카메라 좌표는 주소 기준으로 찍힌 것이 많아 도로 반대편·길가 건물 쪽으로 수십 m 어긋나 있음
    // → 놓치지 않는 쪽으로 넓게 받음 (반대 방향 카메라가 가끔 잠깐 뜨는 건 감수)
    // 실제 주행 기록(2026-11-23 강남)에서 지나간 카메라 10곳은 모두 경로에서 35m 안, 옆길 스쿨존 카메라는 64m 오른쪽 → 그 사이로
    static let maxLeft = 30.0, maxRight = 38.0
    static let behind = -4.0     // 카메라를 이만큼 지나면 끝 (예전 -15m — 위치 지연과 겹쳐 20~30m 늦게 사라졌음)
    static let goodAccuracy = 75.0      // 도심에서 30~65m 정확도가 흔함 — 이보다 나쁠 때만 위치 대신 추정
    static let minSearchSpeed = 12.0    // km/h 이하(주차장·골목 서행)에서는 새 카메라를 잡지 않음 — 방향이 흔들림
    static let searchAccuracy = 30.0    // 위치 정확도가 이보다 나쁘면 새 카메라를 잡지 않음

    private let source: GuideCameraSource

    // 위치(최근 GPS 또는 추정)
    private var lat: Double?, lon: Double?
    private var course: Double?
    private var lastT: Double?
    private var lastFixT = -1e9
    private var lastGoodFixT = -1e9      // 정확도 30m 이하 위치를 마지막으로 받은 때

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
        var offLine = 0                   // 곧은 구간에서 시점–종점 선 밖으로 크게 벗어난 연속 횟수
        var turnedAway = 0                // 선에서 떨어져 다른 방향으로 달린 연속 횟수
    }
    private var section: Section?

    private var speeding = false
    // 후보가 연속으로 조건을 만족한 횟수 (GPS 흔들림으로 한 번 들어온 것은 무시)
    private var votes: [String: (n: Int, lat: Double)] = [:]   // 횟수, 옆 거리 합
    private var trackLat = (n: 0, sum: 0.0)                      // 잡은 카메라의 옆 거리 (sum = 최근 값 위주 평균)
    private var misses = 0
    /// 시뮬레이션용 기록
    public var log: ((String) -> Void)?

    public init(source: GuideCameraSource) { self.source = source }

    /// 놓침 표시용: 지금 엔진이 알고 있는 것 전부 (한 줄 문자열)
    public func debugState(t: Double) -> String {
        func cam(_ c: GuideCamera) -> String {
            String(format: "%.6f,%.6f 제한%d%@%@%@ 길이%.0f", c.lat, c.lon, c.limit, c.highway ? " 고속" : "",
                   c.sectionStart ? " 시점" : "", c.sectionEnd ? " 종점" : "", c.length)
        }
        var out = "엔진: 위치 " + (lat.map { String(format: "%.6f,%.6f", $0, lon ?? 0) } ?? "없음")
        out += " 방향 " + (course.map { String(format: "%.0f", $0) } ?? "없음")
        out += String(format: " 마지막GPS %.0f초 전", t - lastFixT)
        out += " | 대상 " + (target.map { cam($0) + String(format: " 남은%.0f", targetDist) } ?? "없음")
        if let s = section { out += String(format: " | 구간 달린%.0f 종점최소%.0f ", s.traveled, s.minEnd) + cam(s.cam) }
        out += " | 최근 지난 " + recent.map { String(format: "%@(%.0f초 전)", cam($0.cam), t - $0.t) }.joined(separator: ", ")
        out += " | 세는 중 " + votes.map { "\($0.key) \($0.value.n)회 옆평균\(Int($0.value.lat))" }.joined(separator: ", ")
        return out
    }

    public func reset() {
        lat = nil; lon = nil; course = nil; lastT = nil; lastFixT = -1e9; lastGoodFixT = -1e9; target = nil; section = nil; speeding = false; recent = []
        votes = [:]; misses = 0; trackLat = (0, 0)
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
            if acc <= Self.searchAccuracy { lastGoodFixT = t }
            if let c = fixCourse, v >= Self.minSearchSpeed {
                // 방향은 흔들림이 커서(멀리 있는 카메라의 옆 거리 오차가 커짐) 부드럽게 따라감
                if let old = course, v > 15 {
                    var d = c - old; if d > 180 { d -= 360 }; if d < -180 { d += 360 }
                    course = abs(d) > 25 ? c : (old + 0.35 * d + 360).truncatingRemainder(dividingBy: 360)
                } else { course = c }
            }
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
                // 카메라와 다른 쪽으로 가고 있으면(각도 60° 넘음, 옆으로 크게 벗어남) 놓음 — 주차장에서 돌거나 다른 길로 빠질 때
                let lim = tg.lateralLimits
                let arc = Self.onArc(tg, a, b, c, g)
                let off = g.along > 10 && v >= 5 && (g.angle > 60 || (!arc && (g.lateral < -lim.left - 25 || g.lateral > lim.right + 25))
                                                       || (fixCourse != nil && !tg.headingFits(c, toward: Self.bearing(a, b, tg.lat, tg.lon))))
                misses = (fix && off) ? misses + 1 : 0
                if fix && g.along > 30 { trackLat.sum = Self.ema(trackLat.sum, arc ? 0 : max(-60, min(60, g.lateral)), n: trackLat.n); trackLat.n += 1 }
                let meanLat = trackLat.sum
                if trackLat.n >= 6 && (meanLat < -lim.left - 10 || meanLat > lim.right + 10) { misses = 2 }
                if g.along < Self.behind { pass(tg, t: t, speed: v) }
                else if g.dist > tg.lead + 250 { log?("놓음: 멀어짐"); target = nil }        // 다른 길로 감
                else if misses >= 2 { log?("놓음: 방향 벗어남 lat=\(Int(g.lateral)) ang=\(Int(g.angle))"); target = nil; misses = 0 }
            } else {
                targetDist -= moved
                if targetDist < Self.behind { pass(tg, t: t, speed: v) }
            }
        }

        // 4) 구간 끝 판정 (종점 카메라를 못 잡는 경우 대비)
        if var s = section {
            var end: String? = nil
            let d0 = s.cam.hasEnd ? Self.dist(s.cam.lat, s.cam.lon, s.cam.endLat, s.cam.endLon) : 0
            let ref = max(s.cam.length, d0)          // 구간 길이 기준
            if s.cam.hasEnd, let a = lat, let b = lon {
                let d = Self.dist(a, b, s.cam.endLat, s.cam.endLon)
                s.minEnd = min(s.minEnd, d)
                // 달린 거리 + 종점까지 직선거리가 구간 길이보다 크게 넘치면 길을 벗어난 것
                let excess = s.traveled + d - ref
                let allow = s.cam.length > 0 ? max(400, 0.12 * ref) : max(800, 0.35 * ref)
                if excess > allow { end = "길 벗어남" }
                if s.minEnd < 80 && d > s.minEnd + 60 && target == nil { end = "종점 지나 멀어짐" }
                // 시점–종점이 거의 곧은 구간이면 그 선에서 옆으로 크게 벗어났을 때 바로 끝냄
                // (구간 중간에 옆길로 꺾어 나간 경우 — 실제 주행에서 꺾은 뒤 2분 가까이 카드가 남았음)
                if d0 >= 0.85 * ref, fix {
                    let g = Self.geo(s.cam.lat, s.cam.lon, Self.bearing(s.cam.lat, s.cam.lon, s.cam.endLat, s.cam.endLon), a, b)
                    let side = abs(g.lateral)
                    s.offLine = (side > max(100, 0.06 * ref) && g.along > -50) ? s.offLine + 1 : 0
                    if s.offLine >= 3 { end = "길 벗어남(옆으로 \(Int(side))m)" }
                    // 선에서 60m 넘게 떨어진 채 선 방향과 70° 넘게 꺾여 달리면(옆길로 빠짐) 더 일찍 끝냄
                    let lineBrg = Self.bearing(s.cam.lat, s.cam.lon, s.cam.endLat, s.cam.endLon)
                    if let c = course, v >= 20 {
                        var dh = abs(c - lineBrg).truncatingRemainder(dividingBy: 360); if dh > 180 { dh = 360 - dh }
                        s.turnedAway = (dh > 70 && side > 60) ? s.turnedAway + 1 : 0
                        if s.turnedAway >= 4 { end = "길 벗어남(꺾음 \(Int(dh))°, 옆 \(Int(side))m)" }
                    }
                }
            }
            let cap = s.cam.hasEnd ? ref * 1.3 : (s.cam.length > 0 ? s.cam.length : 20_000)
            if s.traveled > cap * 1.15 + 500 { end = "길이 초과" }
            if let e = end { log?("구간 끝: \(e) 달린 \(Int(s.traveled))") }
            section = end == nil ? s : nil
        }

        // 5) 새 카메라 찾기 (진행 방향이 있을 때만). 위치가 있으면 3번(정확도 나쁘면 4번) 연속 조건을 만족해야 잡음
        // 잡은 카메라가 있어도 다음 카메라는 미리 세어 둠 (연속 카메라에서 바로 이어지게)
        if let a = lat, let b = lon, let c = course, v >= Self.minSearchSpeed,
           fix ? (accuracy ?? 99) <= Self.searchAccuracy : t - lastGoodFixT < 8 {   // 위치 없이 추정 중엔 좋은 위치를 8초 안에 받았을 때만 (주차장·지하에서 엉뚱하게 잡지 않게)
            recent.removeAll { t - $0.t > 120 }
            var ok: [(GuideCamera, Double, Double)] = []
            for cam in source.cameras(lat: a, lon: b, radius: 620) {
                if recent.contains(where: { Self.same($0.cam, cam) }) { continue }
                if let tg = target, Self.same(tg, cam) { continue }
                if let s = section, cam.sectionStart, Self.same(cam, s.cam) || Self.sameEnd(cam, s.cam) { continue }
                let g = Self.geo(a, b, c, cam.lat, cam.lon)
                // 알림 거리보다 조금 앞(90m)부터 미리 세어 두고, 카드는 알림 거리 안에서만 보임
                let lim = cam.lateralLimits
                // 구간 종점 카메라는 그 구간을 시점부터 달려 온 때만 (중간에 들어온 차는 평균 단속 대상 아님 —
                // v0.9.2 실차: 강변북로 옆길에서 시점 없이 '종점' 카드만 뜸)
                if cam.sectionEnd && !isOurEnd(cam) { continue }
                let arc = Self.onArc(cam, a, b, c, g)
                guard g.along > 5, g.along <= cam.lead + 90, arc || g.angle <= Self.maxAngle, cam.headingFits(c, toward: Self.bearing(a, b, cam.lat, cam.lon)),
                      arc || (g.lateral >= -lim.left - 8 && g.lateral <= lim.right + 8),
                      arc || Self.roadOffset(cam, a, b).map({ $0 <= max(lim.left, lim.right) + 0.08 * g.along }) ?? true else { continue }
                ok.append((cam, g.along, arc ? 0 : max(-60, min(60, g.lateral))))
            }
            var next: [String: (n: Int, lat: Double)] = [:]
            for (cam, _, l) in ok { let k = Self.key(cam); let o = votes[k] ?? (0, 0); next[k] = (o.n + 1, Self.ema(o.lat, l, n: o.n)) }
            votes = next
            // 정확도가 나쁘면 더 여러 번 보고, 옆 거리는 평균으로 판단
            let need = !fix ? 1 : ((accuracy ?? 99) > 10 ? 4 : 3)
            // 옆 거리는 여러 번 본 평균으로 판단
            let acc = fix ? min(accuracy ?? 10, 30) : 10
            let ready = ok.filter { x in
                guard let v = votes[Self.key(x.0)], v.n >= need else { return false }
                let m = v.lat
                _ = acc
                let lim = x.0.lateralLimits
                return m >= -lim.left && m <= lim.right
            }.sorted { $0.1 < $1.1 }
            // 잡은 카메라 바로 뒤(50m 안)에 더 낮은 제한 카메라가 확인되면 그쪽으로 바꿈 (50 바로 뒤 어린이 보호 30 등)
            if let tg = target, !tg.sectionStart, !tg.sectionEnd,
               let low = ready.filter({ !$0.0.sectionStart && !$0.0.sectionEnd && $0.0.limit < tg.limit && abs($0.1 - targetDist) < 50 })
                   .min(by: { $0.0.limit < $1.0.limit }) {
                recent.append((tg, t))
                let v = votes[Self.key(low.0)]!
                target = low.0; targetDist = low.1; misses = 0; trackLat = (v.n, v.lat)
                log?("바꿈: 바로 뒤 더 낮은 제한 \(low.0.limit) \(Int(low.1))m 앞")
            }
            if target == nil, var best = ready.first {
                // 같은 자리(50m 안)에 구간 시점·종점 카메라가 있으면 그쪽을 잡음
                let near = ready.filter { $0.1 - best.1 < 50 }
                if section != nil, let e = near.first(where: { $0.0.sectionEnd && self.isOurEnd($0.0) }) { best = e }
                else if let st = near.first(where: { $0.0.sectionStart && self.endAhead($0.0, a, b, c) }) { best = st }
                // 50m 안에 카메라가 여럿이면(일반 50 바로 뒤 어린이 보호 30 등) 더 낮은 제한을 먼저 보여줌 — 늦게 바뀌지 않게
                else if let low = near.filter({ !$0.0.sectionStart && !$0.0.sectionEnd }).min(by: { $0.0.limit < $1.0.limit }),
                        low.0.limit < best.0.limit { best = low }
                let v = votes[Self.key(best.0)]!
                target = best.0; targetDist = best.1; misses = 0; trackLat = (v.n, v.lat)
                log?("잡음: 제한 \(best.0.limit) \(best.0.sectionStart ? "시점" : (best.0.sectionEnd ? "종점" : "일반")) \(Int(best.1))m 앞")
            }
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
            if let tg = target, tg.sectionEnd, isOurEnd(tg) { remain = max(0, targetDist) }   // 이 구간의 종점일 때만
            card = .section(limit: s.cam.limit, avg: avg, meters: remain)
            // 구간 안에서 더 낮은 제한의 일반 카메라(어린이 보호구역 등)가 다가오면 그 카드를 보여줌
            if let tg = target, !tg.sectionStart, !tg.sectionEnd, targetDist <= tg.lead, tg.limit < s.cam.limit {
                card = .spot(limit: tg.limit, meters: max(0, targetDist), sectionStart: false)
            }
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

    private func pass(_ cam: GuideCamera, t: Double, speed v: Double) {
        recent.append((cam, t))
        target = nil
        log?("지나침: \(cam.sectionStart ? "시점" : (cam.sectionEnd ? "종점" : "일반"))")
        // 지금 구간의 종점일 때만 구간을 끝냄 (반대 방향·다른 구간 종점은 일반 카메라로 취급)
        if section != nil && cam.sectionEnd && isOurEnd(cam) { section = nil; log?("구간 끝: 종점 통과") }
        // 같은 자리(50m 안)에 진행 방향으로 이어지는 구간 시점이 있으면 구간 시작 (종점=다음 시점, 시점·종점 겹침)
        guard let a = lat, let b = lon, let c = course else { return }
        var cands = [cam] + source.cameras(lat: cam.lat, lon: cam.lon, radius: 50)
        cands = cands.filter { $0.sectionStart && endAhead($0, a, b, c) }
        if let s = section { cands = cands.filter { !Self.same($0, s.cam) && !Self.sameEnd($0, s.cam) } }
        guard let st = cands.first else { return }
        for x in cands where !Self.same(x, cam) { recent.append((x, t)) }
        let over = max(0, -targetDist)
        let d0 = st.hasEnd ? Self.dist(st.lat, st.lon, st.endLat, st.endLon) : .infinity
        // 카메라를 지난 만큼 시각도 되돌려 평균이 처음에 튀지 않게
        section = Section(cam: st, startT: t - over / max(v / 3.6, 1), traveled: over, minEnd: d0)
        log?("구간 시작: 제한 \(st.limit) 길이 \(Int(st.length)) 종점 \(st.hasEnd)")
    }

    /// 구간 종점이 진행 방향 앞쪽에 있는지 (종점 모르면 참)
    private func endAhead(_ st: GuideCamera, _ a: Double, _ b: Double, _ c: Double) -> Bool {
        guard st.hasEnd else { return true }
        let g = Self.geo(a, b, c, st.endLat, st.endLon)
        return g.along > 0 && g.angle < 60
    }
    /// 지나친 종점이 지금 구간의 종점인지
    private func isOurEnd(_ cam: GuideCamera) -> Bool {
        guard let s = section else { return false }
        if s.cam.hasEnd { return Self.dist(cam.lat, cam.lon, s.cam.endLat, s.cam.endLon) < 300 }
        return s.cam.length == 0 || s.traveled > 0.6 * s.cam.length
    }
    static func sameEnd(_ a: GuideCamera, _ b: GuideCamera) -> Bool {
        a.hasEnd && b.hasEnd && dist(a.endLat, a.endLon, b.endLat, b.endLon) < 150 && dist(a.lat, a.lon, b.lat, b.lon) < 150
    }

    /// 옆 거리 평균: 처음부터의 평균이 아니라 최근 값 위주 — 멀리서는 방향 오차로 옆 거리가 부풀어
    /// 가까이 와서 제대로 맞아도 평균이 한도를 못 내려와 끝까지 안 뜨던 문제 (v0.9.1 실차 서초 30 카메라)
    static func ema(_ old: Double, _ x: Double, n: Int) -> Double { n == 0 ? x : old * 0.6 + x * 0.4 }

    /// 차가 카메라 도로(카메라를 지나는 도로 방향 직선)에서 옆으로 떨어진 거리.
    /// 진행 방향 기준 '옆 거리'는 굽은 길로 다가갈 때 옆 도로 카메라가 정면에 있는 것처럼 보임 —
    /// v0.9.2 실차 사평대로: 40m 옆 평행 도로의 30 카메라가 멀리서 옆 거리 0~7m로 잡혀 카드가 떴다가 가까이서 사라짐.
    /// 카메라 도로 기준으로 재면 차 방향과 상관없이 87·58·48m로 계속 떨어져 있음이 보임.
    static func roadOffset(_ cam: GuideCamera, _ a: Double, _ b: Double) -> Double? {
        guard let h = cam.bearing else { return nil }
        let x = (cam.lon - b) * 111_320 * cos(a * .pi / 180), y = (cam.lat - a) * 110_540
        let r = h * .pi / 180
        return abs(x * cos(r) - y * sin(r))
    }

    /// 굽은 길: 지금 진행 방향에서 카메라 도로 방향으로 부드럽게 도는 길 위에 카메라가 있는지.
    /// 원호라면 차→카메라 방향은 두 방향의 가운데가 됨. 이때는 직선 기준 '옆 거리'가 커도 같은 길로 봄.
    /// (옆길 카메라는 도로 방향이 90° 꺾여 가운데 방향과 안 맞고, 평행한 옆 도로는 방향이 같아 가운데=진행 방향이라 안 맞음)
    static func onArc(_ cam: GuideCamera, _ a: Double, _ b: Double, _ c: Double,
                      _ g: (dist: Double, along: Double, lateral: Double, angle: Double)) -> Bool {
        guard var h1 = cam.bearing, g.along > 40, g.along < 600 else { return false }
        func sd(_ x: Double) -> Double { var d = (x + 540).truncatingRemainder(dividingBy: 360) - 180; if d < -180 { d += 360 }; return d }
        if !cam.oneway && abs(sd(h1 - c)) > 90 { h1 = (h1 + 180).truncatingRemainder(dividingBy: 360) }
        let turn = sd(h1 - c)
        guard abs(turn) >= 10, abs(turn) <= 100 else { return false }
        let chord = bearing(a, b, cam.lat, cam.lon)
        guard abs(sd(chord - (c + turn / 2))) <= 7, abs(g.lateral) <= 0.5 * g.along else { return false }
        // 원호라면 차가 카메라 도로 직선에서 떨어진 거리 = 직선거리 × sin(회전각/2). 미터로 맞는지 한 번 더 봄
        // (v0.9.2 실차 사평대로: 각도만 보면 원호처럼 보이는 옆 도로 카메라가 통과했음 — 실제 106m vs 원호면 79m)
        guard let off = roadOffset(cam, a, b) else { return false }
        let want = g.dist * sin(abs(turn) / 2 * .pi / 180)
        return abs(off - want) <= 10 + 0.03 * g.dist
    }

    static func key(_ c: GuideCamera) -> String { "\(Int(c.lat * 1e6)),\(Int(c.lon * 1e6)),\(c.limit)" }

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

    /// 한 점에서 다른 점으로 가는 방향(도, 0=북)
    static func bearing(_ a1: Double, _ o1: Double, _ a2: Double, _ o2: Double) -> Double {
        let mx = 111_320 * cos(a1 * .pi / 180)
        let b = atan2((o2 - o1) * mx, (a2 - a1) * 110_540) * 180 / .pi
        return (b + 360).truncatingRemainder(dividingBy: 360)
    }

    static func move(_ a: Double, _ o: Double, _ course: Double, _ m: Double) -> (Double, Double) {
        let c = course * .pi / 180
        let mx = 111_320 * cos(a * .pi / 180)
        return (a + m * cos(c) / 110_540, o + m * sin(c) / mx)
    }
}
