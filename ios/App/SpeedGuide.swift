import Foundation

// 과속 안내 엔진 (v1.0 — 도로 경로 기준) — Foundation만 써서 앱과 시뮬레이션(리눅스)에서 같은 코드로 돌아감.
//
// 예전(v0.4~0.9)에는 '내 진행 방향 기준 직선 앞쪽·옆 거리'로 카메라가 내 길에 있는지 추측했음.
// 굽은 길·옆 평행 도로·터널 위아래 도로·구간 경로에서 규칙끼리 부딪혀 계속 어긋남.
// 이제는 자료를 만들 때 지도 도로망에서 카메라마다 '그 카메라로 들어오는 실제 도로 경로'(접근 경로, 방향 포함)와
// 구간단속 '시점→종점 경로'를 만들어 두고, 엔진은
//   - 내 위치가 그 경로 위(몇 m 안)이고 진행 방향이 경로 방향과 같을 때만 그 카메라를 잡고
//   - 남은 거리는 그 경로를 따라 잰 도로 거리로 셈
//   - 터널 안(위치 추정 중)에서는 땅 아래 조각만, 땅 위에서는 땅 위 조각만 새로 잡음
// 구간단속은 시점→종점 경로 위에서 어디까지 왔는지로 남은 거리를 세고, 경로를 벗어나면 끝냄.
// 과속: 지금 속도 ≥ 제한+1 (해제는 제한+0.5 아래), 구간은 평균(200m 이상 달린 뒤) 또는 종점 근처 지금 속도.

/// 접근 경로 조각 — 카메라를 원점으로 한 평면 좌표(m, 동·북). a→b 가 진행 방향.
public struct CorrSeg {
    public let ax: Float, ay: Float, bx: Float, by: Float
    public let d1: Float, d2: Float           // a, b에서 카메라까지 남은 도로 거리 (지난 뒤는 음수)
    public let under: Bool                    // 터널·지하차도
    public init(ax: Float, ay: Float, bx: Float, by: Float, d1: Float, d2: Float, under: Bool) {
        self.ax = ax; self.ay = ay; self.bx = bx; self.by = by; self.d1 = d1; self.d2 = d2; self.under = under
    }
}

/// 구간단속 시점→종점 도로 경로
public final class SectionPath {
    public let lat: [Double], lon: [Double], cum: [Double]
    public var length: Double { cum.last ?? 0 }
    public init(lat: [Double], lon: [Double], cum: [Double]) { self.lat = lat; self.lon = lon; self.cum = cum }

    /// 경로 위 가장 가까운 곳: 경로 거리, 떨어진 거리, 조각 번호, 조각 방향. near 근처 window 조각만 봄(없으면 전부)
    func locate(_ a: Double, _ b: Double, near: Int?, window: Int = 80) -> (s: Double, off: Double, idx: Int, heading: Double)? {
        guard lat.count >= 2 else { return nil }
        let lo = near.map { max(0, $0 - window) } ?? 0
        let hi = near.map { min(lat.count - 2, $0 + window) } ?? lat.count - 2
        guard lo <= hi else { return nil }
        let mx = 111_320 * cos(a * .pi / 180)
        var best: (s: Double, off: Double, idx: Int, heading: Double)? = nil
        for i in lo...hi {
            let ax = (lon[i] - b) * mx, ay = (lat[i] - a) * 110_540
            let bx = (lon[i + 1] - b) * mx, by = (lat[i + 1] - a) * 110_540
            let dx = bx - ax, dy = by - ay, L2 = dx * dx + dy * dy
            let t = L2 == 0 ? 0 : max(0, min(1, -(ax * dx + ay * dy) / L2))
            let off = hypot(ax + t * dx, ay + t * dy)
            if best == nil || off < best!.off {
                let h = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                best = (cum[i] + t * (cum[i + 1] - cum[i]), off, i, h)
            }
        }
        return best
    }
}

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
    public let bearing: Double?      // 대표 도로 방향 (기록용)
    public let oneway: Bool          // 방향 하나만 앎
    public let under: Bool           // 카메라가 터널·지하차도 안
    public let zone: Bool            // 보호구역
    public let mobile: Bool          // 이동식 단속함
    public let segs: [CorrSeg]       // 접근 경로
    public let path: SectionPath?    // 구간 시점이면 시점→종점 경로

    public init(lat: Double, lon: Double, limit: Int, highway: Bool, sectionStart: Bool = false, sectionEnd: Bool = false,
                length: Double = 0, endLat: Double = 0, endLon: Double = 0, bearing: Double? = nil, oneway: Bool = false,
                under: Bool = false, zone: Bool = false, mobile: Bool = false, segs: [CorrSeg] = [], path: SectionPath? = nil) {
        self.lat = lat; self.lon = lon; self.limit = limit; self.highway = highway
        self.sectionStart = sectionStart; self.sectionEnd = sectionEnd
        self.length = length; self.endLat = endLat; self.endLon = endLon
        self.bearing = bearing; self.oneway = oneway; self.under = under; self.zone = zone; self.mobile = mobile
        self.segs = segs; self.path = path
    }
    public static func == (a: GuideCamera, b: GuideCamera) -> Bool {
        a.lat == b.lat && a.lon == b.lon && a.limit == b.limit && a.sectionStart == b.sectionStart && a.sectionEnd == b.sectionEnd
    }

    public var lead: Double { highway ? 500 : 300 }
    var hasEnd: Bool { endLat != 0 && endLon != 0 }

    /// 내 위치가 접근 경로 위 어디인지: 남은 도로 거리, 경로에서 떨어진 거리, 진행 방향 차이, 땅 아래 조각인지
    struct Hit { let remain: Double; let off: Double; let hdiff: Double; let under: Bool }
    func match(_ a: Double, _ b: Double, course: Double?) -> Hit? {
        let mx = 111_320 * cos(lat * .pi / 180)
        let x = Float((b - lon) * mx), y = Float((a - lat) * 110_540)
        var best: Hit? = nil, bestScore = Float.greatestFiniteMagnitude
        for s in segs {
            let dx = s.bx - s.ax, dy = s.by - s.ay, L2 = dx * dx + dy * dy
            var t = L2 == 0 ? 0 : ((x - s.ax) * dx + (y - s.ay) * dy) / L2
            t = max(0, min(1, t))
            let off = hypot(x - (s.ax + t * dx), y - (s.ay + t * dy))
            if off > 80 { continue }
            var hd: Float = 0
            if let c = course, L2 > 0.25 {
                let h = atan2(dx, dy) * 180 / .pi
                var d = abs(Float(c) - h).truncatingRemainder(dividingBy: 360); if d > 180 { d = 360 - d }
                hd = d
            }
            // 양방향 도로는 같은 자리에 두 방향 조각이 겹침 → 방향이 맞는 쪽이 이기게
            let score = off + hd * 0.5
            if score < bestScore {
                bestScore = score
                best = Hit(remain: Double(s.d1 + t * (s.d2 - s.d1)), off: Double(off), hdiff: Double(hd), under: s.under)
            }
        }
        return best
    }
}

public protocol GuideCameraSource {
    func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera]
}

public enum GuideCard: Equatable {
    case none
    case spot(limit: Int, meters: Double, sectionStart: Bool, mobile: Bool)   // mobile: 이동식 단속함 (비어 있을 수 있음)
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
    static let behind = -3.0            // 카메라를 이만큼 지나면 끝
    static let goodAccuracy = 75.0      // 이보다 나쁜 위치는 버리고 추정
    static let minSearchSpeed = 12.0    // km/h 이하에서는 새 카메라를 잡지 않음 (방향이 흔들림)
    static let searchAccuracy = 30.0
    static let maxHeading = 35.0        // 새로 잡을 때 진행 방향 ↔ 경로 방향 차이
    static func searchTol(_ acc: Double?, underground: Bool) -> Double {
        underground ? 45 : 8 + min(acc ?? 10, 25) * 0.5          // ±8m → 12m, ±15m → 15.5m, ±25m 이상 → 20.5m
    }

    private let source: GuideCameraSource

    // 위치(최근 GPS 또는 추정)
    private var lat: Double?, lon: Double?
    private var course: Double?
    private var lastT: Double?
    private var lastFixT = -1e9
    private var lastGoodFixT = -1e9
    private var underground = false
    private var outliers = 0

    // 다가가는 카메라
    private var target: GuideCamera?
    private var targetDist = 0.0
    private var targetMiss = 0
    private var recent: [(cam: GuideCamera, t: Double)] = []
    private var votes: [String: Int] = [:]

    // 구간단속
    private struct Section {
        let cam: GuideCamera
        let path: SectionPath
        let startT: Double
        var traveled: Double             // 속도로 적분한 거리 (평균용)
        var along: Double                // 경로 위 위치
        var idx: Int?                    // 경로 조각 번호 (이어서 찾기)
        var off = 0                      // 경로에서 벗어난 연속 횟수
    }
    private var section: Section?

    /// 앱이 잠깐 화면에서 내려가도(다른 앱 보기 등) 구간을 잃지 않게 남기는 값
    public struct SectionMemo: Codable, Equatable {
        public let lat: Double, lon: Double, limit: Int      // 구간 시점 카메라
        public let elapsed: Double                           // 시점부터 지난 시간(초)
        public let traveled: Double, along: Double           // 달린 거리, 경로 위 위치(m)
    }
    private var pending: (memo: SectionMemo, gap: Double, asked: Double?)?

    private var speeding = false
    public var log: ((String) -> Void)?

    public init(source: GuideCameraSource) { self.source = source }

    public func debugState(t: Double) -> String {
        func cam(_ c: GuideCamera) -> String {
            String(format: "%.6f,%.6f 제한%d%@%@%@%@ 조각%d", c.lat, c.lon, c.limit, c.highway ? " 고속" : "",
                   c.sectionStart ? " 시점" : "", c.sectionEnd ? " 종점" : "", c.under ? " 땅아래" : "", c.segs.count)
        }
        var out = "엔진: 위치 " + (lat.map { String(format: "%.6f,%.6f", $0, lon ?? 0) } ?? "없음")
        out += " 방향 " + (course.map { String(format: "%.0f", $0) } ?? "없음")
        out += String(format: " 마지막GPS %.0f초 전%@", t - lastFixT, underground ? " 터널" : "")
        out += " | 대상 " + (target.map { cam($0) + String(format: " 남은%.0f", targetDist) } ?? "없음")
        if let s = section { out += String(format: " | 구간 경로%.0f 위치%.0f 달린%.0f 벗어남%d ", s.path.length, s.along, s.traveled, s.off) + cam(s.cam) }
        out += " | 최근 지난 " + recent.map { String(format: "%@(%.0f초 전)", cam($0.cam), t - $0.t) }.joined(separator: ", ")
        if let a = lat, let b = lon {
            // 근처 카메라가 경로 위 어디로 보이는지 (놓친 이유 보기)
            let near = source.cameras(lat: a, lon: b, radius: 700).compactMap { c -> String? in
                guard let h = c.match(a, b, course: course) else { return nil }
                return String(format: "%d@남은%.0f/떨어짐%.0f/방향%.0f%@", c.limit, h.remain, h.off, h.hdiff, h.under ? "/아래" : "")
            }
            out += " | 경로 위 " + near.prefix(8).joined(separator: " ")
        }
        out += " | 세는 중 " + votes.map { "\($0.key) \($0.value)회" }.joined(separator: ", ")
        return out
    }

    /// 지금 구간 (없으면 nil) — 앱이 내려갈 때 저장
    public func sectionMemo() -> SectionMemo? {
        guard let s = section, let t = lastT else { return nil }
        return SectionMemo(lat: s.cam.lat, lon: s.cam.lon, limit: s.cam.limit, elapsed: t - s.startT, traveled: s.traveled, along: s.along)
    }

    /// 앱이 다시 올라왔을 때: gap초 전에 저장한 구간을 이어 감. 실제로 그 구간 경로 위에 있는지는 다음 위치에서 확인
    public func resume(_ m: SectionMemo, gap: Double) {
        guard gap >= 0, gap < 1800 else { return }
        pending = (m, gap, nil)
    }

    /// 저장한 구간을 이어 갈지 아직 정하지 않음
    public var resuming: Bool { pending != nil }

    private func tryResume(t: Double, accuracy: Double?) {
        guard let p = pending else { return }
        let since = t - (p.asked ?? t)
        if p.asked == nil { pending?.asked = t }
        guard section == nil, since < 30 else { pending = nil; return }
        guard let a = lat, let b = lon, let c = course, (accuracy ?? 99) <= Self.searchAccuracy else { return }
        let m = p.memo, gap = p.gap + since
        guard let cam = source.cameras(lat: m.lat, lon: m.lon, radius: 60).first(where: {
                  $0.sectionStart && $0.limit == m.limit && $0.path != nil && Self.dist($0.lat, $0.lon, m.lat, m.lon) < 5 }),
              let path = cam.path, let loc = path.locate(a, b, near: nil) else { pending = nil; return }
        let hd = abs((c - loc.heading + 540).truncatingRemainder(dividingBy: 360) - 180)
        // 경로 위·같은 방향이고, 그동안 갈 수 있는 거리(시속 200km 아래)만큼 앞으로 간 곳이어야 함
        let went = loc.s - m.along
        guard loc.off <= 30 + min(accuracy ?? 10, 40), hd <= 60, went > -60, went <= gap * 55 + 60 else {
            if since >= 3 { pending = nil; log?("구간 이어 가기 안 함: 그 길 위가 아님") }
            return
        }
        pending = nil
        section = Section(cam: cam, path: path, startT: t - m.elapsed - gap, traveled: m.traveled + max(0, went), along: loc.s, idx: loc.idx)
        recent.append((cam, t))
        log?("구간 이어 감: 제한 \(cam.limit) 남은 \(Int(path.length - loc.s))m")
    }

    public func reset() {
        pending = nil
        lat = nil; lon = nil; course = nil; lastT = nil; lastFixT = -1e9; lastGoodFixT = -1e9; target = nil; section = nil
        speeding = false; recent = []; votes = [:]; targetMiss = 0; underground = false
    }

    /// t: 초, 위치는 정확도 좋은 GPS가 있을 때만, course: 도(0=북), speed: km/h
    /// estimated: 차가 위치를 추정 중이라고 알려 줌(터널 등). 안 알려 줘도 GPS가 4초 넘게 끊기면 터널로 봄
    public func update(t: Double, lat fixLat: Double?, lon fixLon: Double?, accuracy: Double?,
                       course fixCourse: Double?, speed: Double?, estimated: Bool = false) -> GuideOutput {
        let dt = lastT.map { min(max(t - $0, 0), 3) } ?? 0
        lastT = t
        let v = speed ?? 0
        let moved = v / 3.6 * dt

        // 1) 위치
        var fix = false
        // 튀는 위치 거르기: 지난 위치에서 속도만큼 간 곳과 너무 멀면(오래된 차 위치 등) 3번 이어질 때까지 버림
        var jumped = false
        // (정확도 나쁜 위치는 어차피 안 씀 — 세지 않음. 직전에 받은 좋은 위치 기준으로만; 터널 안 추정은 굽은 길에서 어긋나므로 보지 않음)
        if let a = fixLat, let b = fixLon, let acc = accuracy, acc <= Self.goodAccuracy,
           let pa = lat, let pb = lon, t - lastFixT < 3, !underground {
            let pred = course.map { Self.move(pa, pb, $0, moved) } ?? (pa, pb)
            let d = Self.dist(pred.0, pred.1, a, b)
            if d > 60 + 2 * acc + v / 3.6 * 0.5 {
                outliers += 1
                if outliers < 3 { jumped = true; log?("위치 튐 \(Int(d))m — 버림") }
            }
        }
        if !jumped, let a = fixLat, let b = fixLon, let acc = accuracy, acc <= Self.goodAccuracy {
            outliers = 0
            lat = a; lon = b; fix = true; lastFixT = t
            if acc <= Self.searchAccuracy { lastGoodFixT = t }
            if let c = fixCourse, v >= Self.minSearchSpeed {
                if let old = course, v > 15 {
                    var d = c - old; if d > 180 { d -= 360 }; if d < -180 { d += 360 }
                    course = abs(d) > 25 ? c : (old + 0.5 * d + 360).truncatingRemainder(dividingBy: 360)
                } else { course = c }
            }
        } else if let a = lat, let b = lon, let c = course, moved > 0 {
            let p = Self.move(a, b, c, moved)
            lat = p.0; lon = p.1
        }
        let wasUnder = underground
        underground = estimated || (t - lastFixT > 4 && v > 15)
        if underground != wasUnder { log?(underground ? "터널(위치 추정) 들어감" : "터널 나옴") }

        if pending != nil, fix { tryResume(t: t, accuracy: accuracy) }

        // 2) 구간: 경로 위 위치
        if var s = section {
            s.traveled += moved
            s.along += moved
            var end: String? = nil
            if let a = lat, let b = lon, fix {
                let tol = underground ? 150 : 30 + min(accuracy ?? 10, 40)
                if let loc = s.path.locate(a, b, near: s.idx) ?? s.path.locate(a, b, near: nil), loc.off <= tol {
                    // 경로 위: 위치를 경로에 맞춤. 터널 안(차가 추정한 위치)에서는 크게 건너뛰지 않게 ±30m만
                    // (v0.9.3 기록: 굽은 지하도로에서 추정 위치가 경로의 다른 곳에 붙어 900m 일찍 구간이 끝났음)
                    s.along = underground ? min(max(loc.s, s.along - 30), s.along + 30) : max(s.along - 40, loc.s)
                    s.idx = loc.idx; s.off = 0
                } else if !underground {
                    s.off += 1
                    if s.off >= 4 { end = "경로 벗어남" }
                }
            }
            if s.along > s.path.length + 5 { end = end ?? "종점 지남(경로 끝)" }
            if s.traveled > s.path.length * 1.6 + 1500 { end = end ?? "길이 초과" }
            if let e = end { log?("구간 끝: \(e) 달린 \(Int(s.traveled))"); section = nil } else { section = s }
        }

        // 3) 잡은 카메라: 경로 위 남은 거리, 지나침·벗어남
        if let tg = target {
            // 위치가 있을 때만 경로에 맞춰 봄 (위치 없이 추정한 위치는 굽은 터널에서 경로를 벗어나므로 남은 거리만 줄임)
            var on = false
            if fix, let a = lat, let b = lon, let h = tg.match(a, b, course: course) {
                let tol = underground ? 80 : 15 + min(accuracy ?? 10, 30) * 0.8
                let headOK = v < 15 || h.hdiff <= 50
                if h.off <= tol && headOK { on = true; targetDist = h.remain }
            }
            if !on {
                targetDist -= moved
                if fix && !underground { targetMiss += 1 }
            } else { targetMiss = 0 }
            if targetDist < Self.behind { pass(tg, t: t, speed: v) }
            else if targetMiss >= 2 { log?("놓음: 경로 벗어남"); target = nil; targetMiss = 0 }
        }

        // 4) 새 카메라 찾기
        if let a = lat, let b = lon, let c = course, v >= Self.minSearchSpeed,
           fix ? ((accuracy ?? 99) <= Self.searchAccuracy || underground) : (underground || t - lastGoodFixT < 6) {
            recent.removeAll { t - $0.t > 120 }
            // 땅 아래로 볼지: 위치 추정 중이거나, 지하도로 구간(시점 카메라가 땅 아래) 안을 달리는 중
            // (v0.9.3 기록: 신월여의지하도로 입구 쪽은 GPS가 아직 잡혀 위 도로 50 카메라가 떴음)
            let belowGround = underground || (section?.cam.under ?? false)
            let tol = Self.searchTol(fix ? accuracy : 25, underground: underground)
            var ok: [(GuideCamera, Double)] = []
            for cam in source.cameras(lat: a, lon: b, radius: 950) {
                if recent.contains(where: { Self.same($0.cam, cam) }) { continue }
                if let tg = target, Self.same(tg, cam) { continue }
                if let s = section, cam.sectionStart, Self.same(cam, s.cam) { continue }
                // 구간 종점은 따로 띄우지 않음: 구간 중엔 구간 카드가 경로 기준 남은 거리를 보여 주고, 시점을 안 지났으면 대상이 아님
                if cam.sectionEnd { continue }
                guard let h = cam.match(a, b, course: c),
                      h.off <= tol, h.hdiff <= Self.maxHeading,
                      h.remain > 3, h.remain <= cam.lead + 90,
                      h.under == belowGround else { continue }      // 터널 안에선 터널 조각만, 땅 위에선 땅 위 조각만
                ok.append((cam, h.remain))
            }
            var next: [String: Int] = [:]
            for (cam, _) in ok { let k = Self.key(cam); next[k] = (votes[k] ?? 0) + 1 }
            votes = next
            // 잠깐 경로에 걸쳤다 벗어나는 옆 차로·옆 도로(카드가 잠깐 떴다 사라짐)를 줄이려 3번 이어서 볼 때 잡음
            let need = !fix || underground ? 1 : 3
            let ready = ok.filter { (votes[Self.key($0.0)] ?? 0) >= need }.sorted { $0.1 < $1.1 }
            // 잡은 카메라 바로 뒤(50m 안)에 더 낮은 제한 카메라 → 그쪽으로
            if let tg = target, !tg.sectionStart, !tg.sectionEnd,
               let low = ready.filter({ !$0.0.sectionStart && !$0.0.sectionEnd && $0.0.limit < tg.limit && abs($0.1 - targetDist) < 50 })
                   .min(by: { $0.0.limit < $1.0.limit }) {
                recent.append((tg, t))
                target = low.0; targetDist = low.1; targetMiss = 0
                log?("바꿈: 바로 뒤 더 낮은 제한 \(low.0.limit) \(Int(low.1))m 앞")
            }
            if target == nil, var best = ready.first {
                let near = ready.filter { $0.1 - best.1 < 50 }
                if let st = near.first(where: { $0.0.sectionStart && $0.0.path != nil }) { best = st }
                else if let low = near.filter({ !$0.0.sectionStart && !$0.0.sectionEnd }).min(by: { $0.0.limit < $1.0.limit }),
                        low.0.limit < best.0.limit { best = low }
                target = best.0; targetDist = best.1; targetMiss = 0
                log?("잡음: 제한 \(best.0.limit) \(best.0.sectionStart ? "시점" : (best.0.sectionEnd ? "종점" : (best.0.mobile ? "이동식" : "일반"))) \(Int(best.1))m 앞")
            }
        }

        // 5) 카드·과속
        var card = GuideCard.none
        var over = false
        func exceeds(_ x: Double?, _ lim: Int) -> Bool {
            guard let x else { return false }
            return speeding ? x >= Double(lim) + 0.5 : x >= Double(lim) + 1
        }
        if let s = section {
            let elapsed = t - s.startT
            let avg: Double? = (s.traveled >= 200 && elapsed >= 10) ? s.traveled / elapsed * 3.6 : nil
            let remain = max(0, s.path.length - s.along)
            card = .section(limit: s.cam.limit, avg: avg, meters: remain)
            if let tg = target, !tg.sectionStart, !tg.sectionEnd, targetDist <= tg.lead, tg.limit < s.cam.limit {
                card = .spot(limit: tg.limit, meters: max(0, targetDist), sectionStart: false, mobile: tg.mobile)
            }
            over = exceeds(avg, s.cam.limit) || (remain <= s.cam.lead && exceeds(speed, s.cam.limit))
            if let tg = target, !tg.sectionEnd, targetDist <= tg.lead { over = over || exceeds(speed, tg.limit) }
        } else if let tg = target, targetDist <= tg.lead {
            card = .spot(limit: tg.limit, meters: max(0, targetDist), sectionStart: tg.sectionStart && tg.path != nil, mobile: tg.mobile)
            over = exceeds(speed, tg.limit)
        }
        speeding = over
        return GuideOutput(card: card, speed: speed, speeding: over, deadReckoning: t - lastFixT > 2.5)
    }

    private func pass(_ cam: GuideCamera, t: Double, speed v: Double) {
        recent.append((cam, t))
        target = nil
        log?("지나침: \(cam.sectionStart ? "시점" : (cam.sectionEnd ? "종점" : (cam.mobile ? "이동식" : "일반")))")
        if section != nil && cam.sectionEnd && isOurEnd(cam) { section = nil; log?("구간 끝: 종점 통과") }
        // 같은 자리(50m 안)에 경로가 있는 구간 시점이 있고, 내가 그 경로 시작 위에 있으면 구간 시작
        guard let a = lat, let b = lon else { return }
        let cands = ([cam] + source.cameras(lat: cam.lat, lon: cam.lon, radius: 50)).filter { c in
            guard c.sectionStart, let p = c.path, let loc = p.locate(a, b, near: 0, window: 6) else { return false }
            if let s = section, Self.same(c, s.cam) { return false }
            var hd = 0.0
            if let cr = course { hd = abs(cr - loc.heading).truncatingRemainder(dividingBy: 360); if hd > 180 { hd = 360 - hd } }
            return loc.off <= 45 && hd <= 60 && loc.s < 150
        }
        guard let st = cands.first, let p = st.path else { return }
        for x in cands where !Self.same(x, cam) { recent.append((x, t)) }
        let over = max(0, -targetDist)
        let loc = p.locate(a, b, near: 0, window: 6)
        section = Section(cam: st, path: p, startT: t - over / max(v / 3.6, 1), traveled: over, along: loc?.s ?? over, idx: loc?.idx)
        log?("구간 시작: 제한 \(st.limit) 경로 \(Int(p.length))m")
    }

    /// 지나친(다가가는) 종점이 지금 구간의 종점인지 — 경로 끝 300m 안
    private func isOurEnd(_ cam: GuideCamera) -> Bool {
        guard let s = section, let n = s.path.lat.indices.last else { return false }
        return Self.dist(cam.lat, cam.lon, s.path.lat[n], s.path.lon[n]) < 300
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

    /// 진행 방향 기준: 거리, 앞쪽 거리(along), 옆 거리(오른쪽 +), 방향 차이(도) — 기록용
    static func geo(_ a: Double, _ o: Double, _ course: Double, _ ta: Double, _ to: Double)
        -> (dist: Double, along: Double, lateral: Double, angle: Double) {
        let mx = 111_320 * cos(a * .pi / 180)
        let x = (to - o) * mx, y = (ta - a) * 110_540
        let c = course * .pi / 180
        let fx = sin(c), fy = cos(c)
        let along = x * fx + y * fy
        let lateral = x * fy - y * fx
        let d = hypot(x, y)
        let ang = d > 0 ? abs(atan2(lateral, along)) * 180 / .pi : 0
        return (d, along, lateral, ang)
    }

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

/// cameras.bin (CAM4) 읽기 — 앱과 시뮬레이션이 같이 씀
/// 머리: 'CAM4' u32 카메라 u32 조각 u32 경로 u32 경로점
/// 카메라 32바이트: i32 위도e6, i32 경도e6 (도로에 맞춘 곳), u8 제한, u8 표시(1 고속 2 시점 4 종점 8 OSM 16 방향하나 32 땅아래 64 보호구역 128 이동식),
///                  u16 구간 길이, u32 첫 조각, u16 조각 수, u16 방향(0xFFFF 모름), i32 종점 위도e6, i32 종점 경도e6, u32 경로 번호(0xFFFFFFFF 없음)
/// 조각 13바이트: i16 ax, ay, bx, by (카메라 기준 0.25m 단위, 동·북), i16 d1, d2 (m), u8 (1 땅 아래)
/// 경로 12바이트: u32 첫 점, u32 점 수, f32 길이 / 경로점 12바이트: i32 위도e6, i32 경도e6, u32 누적 거리(0.1m)
public final class CameraFile {
    public let data: Data
    public let count: Int
    let nSegs: Int, nPaths: Int, nPts: Int
    let camOff = 20, segOff: Int, pathOff: Int, ptOff: Int

    public init?(_ d: Data) {
        guard d.count >= 20, d.prefix(4) == Data("CAM4".utf8) else { return nil }
        func u32(_ o: Int) -> Int { Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }) }
        count = u32(4); nSegs = u32(8); nPaths = u32(12); nPts = u32(16)
        segOff = 20 + count * 32
        pathOff = segOff + nSegs * 13
        ptOff = pathOff + nPaths * 12
        guard d.count >= ptOff + nPts * 12 else { return nil }
        data = d
    }

    public func latE6(_ i: Int) -> Int32 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: camOff + i * 32, as: Int32.self) } }
    public func lonE6(_ i: Int) -> Int32 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: camOff + i * 32 + 4, as: Int32.self) } }

    public func camera(_ i: Int) -> GuideCamera {
        data.withUnsafeBytes { p -> GuideCamera in
            let o = camOff + i * 32
            let fl = p.loadUnaligned(fromByteOffset: o + 9, as: UInt8.self)
            let s0 = Int(p.loadUnaligned(fromByteOffset: o + 12, as: UInt32.self))
            let sn = Int(p.loadUnaligned(fromByteOffset: o + 16, as: UInt16.self))
            let br = p.loadUnaligned(fromByteOffset: o + 18, as: UInt16.self)
            let pi = p.loadUnaligned(fromByteOffset: o + 28, as: UInt32.self)
            var segs: [CorrSeg] = []
            segs.reserveCapacity(sn)
            for k in 0..<sn where s0 + k < nSegs {
                let q = segOff + (s0 + k) * 13
                func h(_ x: Int) -> Float { Float(p.loadUnaligned(fromByteOffset: q + x, as: Int16.self)) }
                segs.append(CorrSeg(ax: h(0) / 4, ay: h(2) / 4, bx: h(4) / 4, by: h(6) / 4, d1: h(8), d2: h(10),
                                    under: p.loadUnaligned(fromByteOffset: q + 12, as: UInt8.self) & 1 != 0))
            }
            var path: SectionPath? = nil
            if pi != 0xFFFF_FFFF && Int(pi) < nPaths {
                let q = pathOff + Int(pi) * 12
                let a0 = Int(p.loadUnaligned(fromByteOffset: q, as: UInt32.self)), n = Int(p.loadUnaligned(fromByteOffset: q + 4, as: UInt32.self))
                var la: [Double] = [], lo: [Double] = [], cu: [Double] = []
                for k in 0..<n where a0 + k < nPts {
                    let r = ptOff + (a0 + k) * 12
                    la.append(Double(p.loadUnaligned(fromByteOffset: r, as: Int32.self)) / 1e6)
                    lo.append(Double(p.loadUnaligned(fromByteOffset: r + 4, as: Int32.self)) / 1e6)
                    cu.append(Double(p.loadUnaligned(fromByteOffset: r + 8, as: UInt32.self)) / 10)
                }
                if la.count >= 2 { path = SectionPath(lat: la, lon: lo, cum: cu) }
            }
            return GuideCamera(lat: Double(p.loadUnaligned(fromByteOffset: o, as: Int32.self)) / 1e6,
                               lon: Double(p.loadUnaligned(fromByteOffset: o + 4, as: Int32.self)) / 1e6,
                               limit: Int(p.loadUnaligned(fromByteOffset: o + 8, as: UInt8.self)),
                               highway: fl & 1 != 0, sectionStart: fl & 2 != 0, sectionEnd: fl & 4 != 0,
                               length: Double(p.loadUnaligned(fromByteOffset: o + 10, as: UInt16.self)),
                               endLat: Double(p.loadUnaligned(fromByteOffset: o + 20, as: Int32.self)) / 1e6,
                               endLon: Double(p.loadUnaligned(fromByteOffset: o + 24, as: Int32.self)) / 1e6,
                               bearing: br == 0xFFFF ? nil : Double(br), oneway: fl & 16 != 0, under: fl & 32 != 0,
                               zone: fl & 64 != 0, mobile: fl & 128 != 0, segs: segs, path: path)
        }
    }

    /// 반경 안의 카메라 (위도로 정렬돼 있어 이분 탐색)
    public func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera] {
        let dLat = radius / 110_540, dLon = radius / (111_320 * max(0.3, cos(lat * .pi / 180)))
        let lo = Int32((lat - dLat) * 1e6), hi = Int32((lat + dLat) * 1e6)
        var a = 0, b = count
        while a < b { let m = (a + b) / 2; if latE6(m) < lo { a = m + 1 } else { b = m } }
        var out: [GuideCamera] = []
        var i = a
        while i < count && latE6(i) <= hi {
            let lo2 = Double(lonE6(i)) / 1e6, la2 = Double(latE6(i)) / 1e6
            if abs(lo2 - lon) <= dLon && SpeedGuide.dist(lat, lon, la2, lo2) <= radius { out.append(camera(i)) }
            i += 1
        }
        return out
    }
}
