// 과속 안내 시뮬레이션 — 앱과 같은 SpeedGuide.swift를 그대로 컴파일해 여러 상황을 돌려 봄
// 실행: swiftc -O ios/App/SpeedGuide.swift sim/main.swift -o simrun && ./simrun [cameras.bin (CAM4)]
import Foundation
var lastLog: [String] = []

// MARK: 난수 (재현 가능)
struct RNG {
    var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(next(), 1e-12), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
}

// MARK: 좌표 (기준점 근처 평면 m)
let lat0 = 37.5, lon0 = 127.0
let mx0 = 111_320 * cos(lat0 * .pi / 180)
func toLL(_ x: Double, _ y: Double) -> (Double, Double) { (lat0 + y / 110_540, lon0 + x / mx0) }

// MARK: 도로 (1m 간격 점)
struct Road {
    var pts: [(x: Double, y: Double, h: Double)] = []   // h = 진행 방향(도, 0=북)
    init(start: (Double, Double) = (0, 0), heading: Double = 0, parts: [(len: Double, turn: Double)]) {
        // turn: 0이면 직선, 아니면 이 구간에서 총 몇 도 도는지(+ 오른쪽)
        var x = start.0, y = start.1, h = heading
        pts.append((x, y, h))
        for p in parts {
            let n = Int(p.len)
            for _ in 0..<n {
                h += p.turn / Double(n)
                x += sin(h * .pi / 180); y += cos(h * .pi / 180)
                pts.append((x, y, h))
            }
        }
    }
    var length: Double { Double(pts.count - 1) }
    func at(_ s: Double) -> (x: Double, y: Double, h: Double) {
        let i = max(0, min(pts.count - 1, Int(s.rounded())))
        return pts[i]
    }
    /// 도로 위 s 지점에서 진행 방향 오른쪽으로 lateral m 떨어진 점
    func offset(_ s: Double, _ lateral: Double) -> (Double, Double) {
        let p = at(s), h = p.h * .pi / 180
        return (p.x + lateral * cos(h), p.y - lateral * sin(h))
    }
}

// MARK: 카메라 자료
final class ListSource: GuideCameraSource {
    var cams: [GuideCamera]
    init(_ c: [GuideCamera]) { cams = c }
    func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera] {
        cams.filter { SpeedGuide.dist(lat, lon, $0.lat, $0.lon) <= radius }
    }
}

enum Dir { case forward, backward, both }
/// 도로 위 s 지점 카메라 + 그 도로를 따라 거슬러 올라간 접근 경로 (자료 만들 때 도로망에서 만드는 것과 같은 모양)
/// under: 땅 아래(터널) 구간 s 범위, pathTo: 구간 시점이면 경로가 끝나는 s
func onRoad(_ road: Road, _ s: Double, limit: Int, hw: Bool = false, dir: Dir = .forward, under: (Double, Double)? = nil,
            start: Bool = false, end: Bool = false, length: Double = 0, pathTo: Double? = nil) -> GuideCamera {
    let c = road.at(s)
    let (la, lo) = toLL(c.x, c.y)
    let up = (hw || limit >= 90) ? 850.0 : 650.0
    var segs: [CorrSeg] = []
    func seg(_ s1: Double, _ s2: Double, _ d1: Double, _ d2: Double) {
        let p1 = road.at(s1), p2 = road.at(s2)
        let u = under.map { s1 >= $0.0 && s1 <= $0.1 } ?? false
        segs.append(CorrSeg(ax: Float(p1.x - c.x), ay: Float(p1.y - c.y), bx: Float(p2.x - c.x), by: Float(p2.y - c.y),
                            d1: Float(d1), d2: Float(d2), under: u))
    }
    if dir != .backward {
        var x = max(0, s - up)
        while x < min(road.length, s + 60) { let y = min(x + 10, road.length); seg(x, y, s - x, s - y); x = y }
    }
    if dir != .forward {
        var x = min(road.length, s + up)
        while x > max(0, s - 60) { let y = max(x - 10, 0); seg(x, y, x - s, y - s); x = y }
    }
    var path: SectionPath? = nil
    if let e = pathTo {
        var las: [Double] = [], los: [Double] = [], cum: [Double] = []
        var x = s
        while true {
            let p = road.at(x), ll = toLL(p.x, p.y)
            las.append(ll.0); los.append(ll.1); cum.append(x - s)
            if x >= e { break }
            x = min(e, x + 20)
        }
        path = SectionPath(lat: las, lon: los, cum: cum)
    }
    return GuideCamera(lat: la, lon: lo, limit: limit, highway: hw, sectionStart: start, sectionEnd: end, length: length,
                       bearing: c.h, oneway: dir != .both, under: under.map { s >= $0.0 && s <= $0.1 } ?? false, segs: segs, path: path)
}

// MARK: 주행
struct Drive {
    var road: Road
    var speed: (Double) -> Double            // 도로 위치 s → 목표 속도 km/h
    var stops: [(s: Double, sec: Double)] = []
    var tunnels: [(Double, Double)] = []      // GPS 없는 구간 (s 범위)
    var gpsSigma = 4.0
    var courseSigma = 1.5                     // 진행 방향 흔들림(도)
    var jumps = 0.0                           // 큰 튐 확률(초당)
    var carSpeed = true                       // 차 속도(블루투스) 있음
    var startS = 0.0
    var endS: Double? = nil
    var lane = 1.75                            // 차선 중앙(오른쪽 +)
    var seed: UInt64 = 1
}

struct Sample { let t: Double; let s: Double; let out: GuideOutput; let trueKmh: Double }

/// away: 이 s 범위에서는 앱이 내려가 있음(엔진이 안 돎). 내려갈 때 구간을 저장하고 돌아올 때 이어 감
func run(_ d: Drive, _ src: GuideCameraSource, away: (Double, Double)? = nil) -> [Sample] {
    let g = SpeedGuide(source: src)
    lastLog = []
    var curT = 0.0, curS = 0.0
    g.log = { lastLog.append("  t=\(Int(curT)) s=\(Int(curS)): " + $0) }
    var rng = RNG(s: d.seed)
    var s = d.startS, v = 0.0, t = 0.0
    var stopIdx = 0, hold = 0.0
    let endS = d.endS ?? d.road.length - 1
    var out: [Sample] = []
    var nextFix = 0.0
    let dt = 0.1
    var memo: SpeedGuide.SectionMemo? = nil, leftAt: Double? = nil
    while s < endS && t < 3600 {
        // 목표 속도·정지
        var target = d.speed(s) / 3.6
        if stopIdx < d.stops.count {
            let st = d.stops[stopIdx]
            let remain = st.s - s
            if remain <= 0.5 && remain > -2 {
                target = 0
                if v < 0.05 { hold += dt; if hold >= st.sec { stopIdx += 1; hold = 0 } }
            } else if remain > 0 && remain < v * v / (2 * 2.0) + 3 { target = 0 }
        }
        let acc = target > v ? 1.6 : -2.5
        v = max(0, target > v ? min(target, v + acc * dt) : max(target, v + acc * dt))
        s += v * dt
        t += dt
        if t + 1e-9 >= nextFix {
            nextFix += 1
            let p = d.road.at(s)
            let inTunnel = d.tunnels.contains { s >= $0.0 && s <= $0.1 }
            var la: Double? = nil, lo: Double? = nil, accuracy: Double? = nil, course: Double? = nil
            if !inTunnel {
                var (x, y) = d.road.offset(s, d.lane)
                x += rng.gauss() * d.gpsSigma; y += rng.gauss() * d.gpsSigma
                var a = d.gpsSigma * 1.5
                if d.jumps > 0 && rng.next() < d.jumps { x += 60 * (rng.next() - 0.5); y += 60 * (rng.next() - 0.5); a = 25 }
                (la, lo) = toLL(x, y)
                accuracy = a
                course = v * 3.6 > 4 ? p.h + rng.gauss() * d.courseSigma : (rng.next() * 360)   // 서 있으면 방향이 엉망
            }
            let gps = inTunnel ? nil : max(0, v * 3.6 + rng.gauss() * 1.0)
            let spd: Double? = d.carSpeed ? v * 3.6 : gps
            curT = t; curS = s
            if let w = away {
                if s >= w.0 && s < w.1 {
                    if leftAt == nil { leftAt = t; memo = g.sectionMemo(); g.reset() }
                    continue
                } else if let l = leftAt, s >= w.1 { if let m = memo { g.resume(m, gap: t - l) }; leftAt = nil; memo = nil }
            }
            let o = g.update(t: t, lat: la, lon: lo, accuracy: accuracy, course: course, speed: spd)
            out.append(Sample(t: t, s: s, out: o, trueKmh: v * 3.6))
        }
    }
    return out
}

func hms(_ t: Double) -> String { let i = Int(t); return String(format: "%02d:%02d:%02d", i / 3600 % 24, i / 60 % 60, i % 60) }

// MARK: 검사 도우미
func cardSpan(_ r: [Sample], _ pred: (GuideCard) -> Bool) -> (first: Sample, last: Sample)? {
    let xs = r.filter { pred($0.out.card) }
    guard let a = xs.first, let b = xs.last else { return nil }
    return (a, b)
}
func isSpot(_ c: GuideCard) -> Bool { if case .spot = c { return true }; return false }
func isSection(_ c: GuideCard) -> Bool { if case .section = c { return true }; return false }
func meters(_ c: GuideCard) -> Double? {
    switch c { case .spot(_, let m, _, _): return m; case .section(_, _, let m): return m; default: return nil }
}
func avgOf(_ c: GuideCard) -> Double? { if case .section(_, let a, _) = c { return a }; return nil }

var results: [(String, Bool, String)] = []

func check(_ name: String, _ ok: Bool, _ note: String) {
    results.append((name, ok, note)); print((ok ? "PASS " : "FAIL ") + name + " — " + note)
    if !ok { for l in lastLog.prefix(25) { print(l) } }
}

var snapshots: [[String: Any]] = []
func snap(_ name: String, _ x: Sample?) {
    guard let x else { return }
    var d: [String: Any] = ["case": name, "speed": x.out.speed.map { Int($0.rounded()) } as Any, "speeding": x.out.speeding,
                            "dr": x.out.deadReckoning]
    switch x.out.card {
    case .spot(let l, let m, let st, _): d["kind"] = "spot"; d["limit"] = l; d["meters"] = m; d["sectionStart"] = st
    case .section(let l, let a, let m): d["kind"] = "section"; d["limit"] = l; d["avg"] = a.map { Int($0.rounded()) } as Any; d["meters"] = m as Any
    case .none: d["kind"] = "none"
    }
    snapshots.append(d)
}

let straight = Road(parts: [(3000, 0)])
func constant(_ k: Double) -> (Double) -> Double { { _ in k } }

// ───────── 일반 카메라 ─────────
do {   // 1 일반도로 60, 50km/h
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(50), startS: 900, endS: 1800), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1500 - $0.first.s } ?? -1
    let overs = r.filter { $0.out.speeding }.count
    check("01 일반도로 접근(60, 50km/h)", first > 270 && first <= 305 && overs == 0 && (sp.map { $0.last.s > 1484 && $0.last.s < 1515 } ?? false),
          "카드 시작 \(Int(first))m 전, 과속 \(overs)초, 카드 끝 \(Int((sp?.last.s ?? 0) - 1500))m 지나서")
    snap("일반 카메라 접근", r.first { if case .spot(_, let m, _, _) = $0.out.card { return m < 260 }; return false })
}
do {   // 2 과속
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(72), startS: 900, endS: 1800), ListSource([c]))
    let during = r.filter { isSpot($0.out.card) }
    let overs = during.filter { $0.out.speeding }.count
    let after = r.filter { $0.s > 1560 && $0.out.speeding }.count
    check("02 일반도로 과속(60, 72km/h)", overs >= during.count - 2 && after == 0, "카드 \(during.count)초 중 과속 \(overs)초, 지난 뒤 과속 \(after)초")
    snap("일반 카메라 과속", during.dropFirst(5).first)
}
for cs in [1.5, 3.0] {   // 3 고속도로 500m (20회)
    let c = onRoad(straight, 2000, limit: 100, hw: true)
    var firsts: [Int] = []; var keep: Sample? = nil
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(108), courseSigma: cs, startS: 1000, endS: 2300, seed: UInt64(seed)), ListSource([c]))
        firsts.append(Int(cardSpan(r, isSpot).map { 2000 - $0.first.s } ?? -1))
        if seed == 1 && cs == 1.5 { keep = r.first { if case .spot(_, let m, _, _) = $0.out.card { return m < 420 }; return false } }
    }
    firsts.sort()
    check("03 고속도로 500m 전 (100, 108km/h) 20회, 방향 흔들림 \(cs)°", firsts.first! >= 420,
          "카드 시작 거리 최소 \(firsts.first!)m · 중간 \(firsts[10])m · 최대 \(firsts.last!)m")
    if keep != nil { snap("고속도로 카메라 과속", keep) }
}
do {   // 4 중앙분리대 건너편(왼쪽 20m) 반대 방향 차로 카메라 20회
    let opp = Road(start: (-20, 3000), heading: 180, parts: [(3000, 0)])
    let c = onRoad(opp, 1000, limit: 100, hw: true)            // y = 2000
    var hits = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(100), courseSigma: 3, startS: 1200, endS: 2300, seed: UInt64(seed)), ListSource([c]))
        if cardSpan(r, isSpot) != nil { hits += 1 }
    }
    check("04 건너편 반대 방향 차로 카메라(왼쪽 20m) 20회", hits == 0, "잘못 뜬 횟수 \(hits)/20")
}
do {   // 4b 방향 모르는 카메라(양방향 경로) — 내 방향으로는 떠야 함, GPS σ8m 20회
    let c = onRoad(straight, 1500, limit: 60, dir: .both)
    var ok = 0, minD = 9999
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(60), gpsSigma: 8, startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if let sp = cardSpan(r, isSpot) { ok += 1; minD = min(minD, Int(1500 - sp.first.s)) }
    }
    check("04b 방향 모르는 카메라, GPS σ8m 20회", ok == 20 && minD >= 230, "감지 \(ok)/20, 가장 늦게 뜬 거리 \(minD)m 전")
}
do {   // 4c 옆길 카메라 — 큰길에서 오른쪽으로 꺾인 골목 64m 안 (실제: 학교 앞 30)
    let side = Road(start: (0, 1450), heading: 90, parts: [(500, 0)])
    let c = onRoad(side, 64, limit: 30)
    var hits = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(50), startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if cardSpan(r, isSpot) != nil { hits += 1 }
    }
    check("04c 옆길 카메라(골목 64m 안) 20회", hits == 0, "잘못 뜬 횟수 \(hits)/20")
}
do {   // 5 옆 평행 도로(오른쪽 40m, 같은 방향) — 실제 사평대로
    let par = Road(start: (40, 0), parts: [(3000, 0)])
    let c = onRoad(par, 1500, limit: 30)
    var hits = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(55), gpsSigma: 6, startS: 1000, endS: 1800, seed: UInt64(seed)), ListSource([c]))
        if cardSpan(r, isSpot) != nil { hits += 1 }
    }
    check("05 옆 평행 도로(오른쪽 40m) 카메라 20회", hits == 0, "잘못 뜬 횟수 \(hits)/20")
}
do {   // 5b 굽은 길에서 바라보면 정면에 있는 옆 평행 도로 카메라 (실제 사평대로 v0.9.2)
    let car = Road(parts: [(800, 0), (300, -16), (900, 0)])     // 왼쪽으로 16° 꺾임
    let parStart = car.offset(1100, -40)
    let par = Road(start: (parStart.0, parStart.1), heading: car.at(1100).h, parts: [(900, 0)])
    let c = onRoad(par, 400, limit: 30)
    let r = run(Drive(road: car, speed: constant(50), startS: 600, endS: 1700), ListSource([c]))
    check("05b 굽은 길 정면의 옆 평행 도로 카메라", cardSpan(r, isSpot) == nil, "카드 \(r.filter { isSpot($0.out.card) }.count)초")
}
do {   // 6 카메라 지나 30m 뒤 신호 대기 40초 → 다시 안 뜸
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(55), stops: [(1530, 40)], startS: 1000, endS: 1800), ListSource([c]))
    let again = r.filter { $0.s > 1520 && isSpot($0.out.card) }.count
    check("06 지난 뒤 정지 — 다시 안 뜸", again == 0, "지난 뒤 카드 \(again)초")
}
do {   // 7 카메라 120m 전 신호 정지 30초 → 카드·거리 유지
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(55), stops: [(1380, 30)], startS: 1000, endS: 1700), ListSource([c]))
    let stopped = r.filter { $0.trueKmh < 1 && $0.s > 1370 && $0.s < 1390 }
    let ok = stopped.allSatisfy { isSpot($0.out.card) && abs((meters($0.out.card) ?? 0) - 120) < 25 }
    check("07 카메라 앞 정지 — 카드·거리 유지", ok && !stopped.isEmpty, "정지 \(stopped.count)초, 거리 \(stopped.compactMap { meters($0.out.card) }.map { Int($0) }.prefix(3))…")
    snap("카메라 앞 정지 (속도 0)", stopped.dropFirst(5).first)
}
do {   // 8 곡선 도로(반경 약 400m) 접근 — 도로 거리로 300m 전부터, 남은 거리도 도로 거리
    let curve = Road(parts: [(800, 0), (700, 100), (800, 0)])
    let c = onRoad(curve, 1300, limit: 60)
    let r = run(Drive(road: curve, speed: constant(55), startS: 600, endS: 1600), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1300 - $0.first.s } ?? -1
    let err = r.filter { isSpot($0.out.card) }.map { abs((meters($0.out.card) ?? 0) - (1300 - $0.s)) }.max() ?? 999
    check("08 곡선 도로 접근 (도로 거리 300m 전, 거리 오차)", first >= 270 && err < 20, "카드 시작 \(Int(first))m 전, 남은 거리 오차 최대 \(Int(err))m")
    let c2 = onRoad(curve, 1300, limit: 60, dir: .backward)
    let r2 = run(Drive(road: curve, speed: constant(55), startS: 600, endS: 1600), ListSource([c2]))
    check("08c 곡선 도로 반대 방향 카메라 → 안 뜸", cardSpan(r2, isSpot) == nil, "카드 \(r2.filter { isSpot($0.out.card) }.count)초")
}
do {   // 9 터널 안 카메라 (GPS 없음 700m, 카메라 터널 중간)
    let c = onRoad(straight, 1600, limit: 80, under: (1300, 2000))
    let r = run(Drive(road: straight, speed: constant(85), tunnels: [(1300, 2000)], startS: 800, endS: 2200), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1600 - $0.first.s } ?? -1
    let lastPass = sp.map { $0.last.s - 1600 } ?? -999
    let err = r.filter { isSpot($0.out.card) }.map { abs((meters($0.out.card) ?? 0) - (1600 - $0.s)) }.max() ?? 999
    check("09 터널 안 카메라 (추측 항법)", first > 250 && first <= 305 && lastPass > -5 && lastPass < 40 && err < 25,
          "카드 시작 \(Int(first))m 전, 끝 \(Int(lastPass))m 지나서, 거리 오차 최대 \(Int(err))m")
    snap("터널 안 카메라 (위치 추정)", r.first { $0.out.deadReckoning && isSpot($0.out.card) && $0.out.speeding })
}
do {   // 9b 터널 안을 달리는데 바로 위 땅 위 도로 카메라 (실제: 신월여의지하도로 위 도로 카메라)
    let c = onRoad(straight, 1700, limit: 50)                        // 같은 자리, 땅 위
    let r = run(Drive(road: straight, speed: constant(80), tunnels: [(1200, 2400)], startS: 800, endS: 2500), ListSource([c]))
    check("09b 터널 안 — 위 땅 위 도로 카메라 무시", cardSpan(r, isSpot) == nil, "카드 \(r.filter { isSpot($0.out.card) }.count)초")
}
do {   // 10 연속 카메라 200m 간격
    let c1 = onRoad(straight, 1500, limit: 60), c2 = onRoad(straight, 1700, limit: 50)
    let r = run(Drive(road: straight, speed: constant(48), startS: 1000, endS: 1900), ListSource([c1, c2]))
    let second = r.first { if case .spot(let l, _, _, _) = $0.out.card { return l == 50 }; return false }
    let gap = r.filter { $0.s > 1505 && $0.s < 1700 && !isSpot($0.out.card) }.count
    check("10 연속 카메라 200m 간격", second != nil && gap <= 1, "두 번째 카드 \(second.map { Int(1700 - $0.s) } ?? -1)m 전부터, 사이 빈 시간 \(gap)초")
}
do {   // 10b 일반 50 바로 25m 뒤 30 → 처음부터 30 카드
    let c1 = onRoad(straight, 1500, limit: 50), c2 = onRoad(straight, 1525, limit: 30)
    let r = run(Drive(road: straight, speed: constant(45), startS: 1000, endS: 1600), ListSource([c1, c2]))
    let first30 = r.first { if case .spot(let l, _, _, _) = $0.out.card { return l == 30 }; return false }
    let any50 = r.contains { if case .spot(let l, _, _, _) = $0.out.card { return l == 50 }; return false }
    check("10b 50 바로 뒤 30 → 30을 먼저", first30.map { 1525 - $0.s > 150 } ?? false && !any50,
          "30 카드 \(first30.map { Int(1525 - $0.s) } ?? -1)m 전부터, 50 카드 \(any50 ? "보임" : "안 보임")")
}
do {   // 11 접근 중 다른 길로 빠짐 (카메라 250m 전에서 35° 갈라짐)
    let road = Road(parts: [(1250, 0), (150, 35), (800, 0)])
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: road, speed: constant(60), startS: 900, endS: 2000), ListSource([c]))
    let lastCard = r.last { isSpot($0.out.card) }
    let lingering = r.filter { $0.s > 1330 && isSpot($0.out.card) }.count
    check("11 다른 길로 빠짐 → 카드 사라짐", lingering <= 3, "갈라진 뒤 카드 \(lingering)초 (마지막 s=\(Int(lastCard?.s ?? 0)))")
}
do {   // 12 카메라 250m 전에서 U턴
    let road = Road(parts: [(1250, 0), (31, 180), (1200, 0)])
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: road, speed: { s in (s > 1230 && s < 1300) ? 20 : 50 }, startS: 900, endS: 1900), ListSource([c]))
    let after = r.filter { $0.s > 1300 && isSpot($0.out.card) }.count
    check("12 U턴 → 카드 사라짐", after <= 2, "U턴 뒤 카드 \(after)초")
}
do {   // 13 GPS 나쁨 (σ 15m + 가끔 튐) 도심
    let c = onRoad(straight, 1500, limit: 50, dir: .both)
    let par = Road(start: (45, 0), parts: [(3000, 0)])
    let other = onRoad(par, 1500, limit: 50, dir: .both)
    var ok = 0, falseHits = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(45), gpsSigma: 15, jumps: 0.05, startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if let sp = cardSpan(r, isSpot), 1500 - sp.first.s > 200 { ok += 1 }
        let r2 = run(Drive(road: straight, speed: constant(45), gpsSigma: 15, jumps: 0.05, startS: 1000, endS: 1700, seed: UInt64(seed + 100)), ListSource([other]))
        if cardSpan(r2, isSpot) != nil { falseHits += 1 }
    }
    check("13 GPS 나쁨 20회 (σ15m·튐 5%)", ok >= 18 && falseHits <= 4, "제 카메라 200m 전 감지 \(ok)/20, 옆 평행 도로(45m) 오감지 \(falseHits)/20")
}
do {   // 14 차 속도 없음 (GPS 속도만)
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(66), carSpeed: false, startS: 1000, endS: 1700), ListSource([c]))
    let during = r.filter { isSpot($0.out.card) }
    check("14 차 연결 없음 (GPS 속도)", !during.isEmpty && during.filter { $0.out.speeding }.count >= during.count - 3,
          "카드 \(during.count)초, 과속 \(during.filter { $0.out.speeding }.count)초")
}
do {   // 15 카메라 200m 앞에 서 있다가 출발
    let c = onRoad(straight, 1500, limit: 60)
    let r = run(Drive(road: straight, speed: constant(50), startS: 1300, endS: 1700), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    check("15 카메라 200m 앞에서 출발", sp != nil && 1500 - sp!.first.s > 130, "카드 시작 \(Int(1500 - (sp?.first.s ?? 1500)))m 전")
}

// ───────── 구간단속 ─────────
let long = Road(parts: [(1500, 0), (3000, 25), (4000, 0), (2500, -20), (3000, 0)])
func sectionCams(_ s0: Double, _ s1: Double, limit: Int, road: Road = long, path: Bool = true, under: (Double, Double)? = nil) -> [GuideCamera] {
    [onRoad(road, s0, limit: limit, hw: true, under: under, start: true, length: s1 - s0, pathTo: path ? s1 : nil),
     onRoad(road, s1, limit: limit, hw: true, under: under, end: true, length: s1 - s0)]
}
do {   // 16 정상 구간 (100 제한, 평균 95)
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs))
    let ap = r.filter { if case .spot(_, _, true, _) = $0.out.card { return true }; return false }
    let sec = r.filter { isSection($0.out.card) }
    let endS = sec.last?.s ?? 0
    let remErr = sec.compactMap { x in meters(x.out.card).map { abs($0 - (9500 - x.s)) } }.max() ?? 999
    check("16 구간 정상 (100, 95km/h, 7.5km)", !ap.isEmpty && !sec.isEmpty && abs(endS - 9500) < 40 && r.filter { $0.out.speeding }.isEmpty && remErr < 40,
          "시점 안내 \(ap.count)초, 구간 \(sec.count)초, 끝 \(Int(endS - 9500))m, 남은 거리 오차 최대 \(Int(remErr))m, 과속 \(r.filter { $0.out.speeding }.count)초")
    snap("구간 시점 접근", ap.dropFirst(6).first)
    snap("구간 주행 (평균 정상)", sec.first { $0.s > 5000 })
    snap("구간 종점 접근", sec.first { $0.s > 9500 - 400 })
}
do {   // 17 평균 초과 → 감속 후 해제
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: long, speed: { s in s < 5500 ? 118 : 82 }, startS: 1200, endS: 10_200), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    let overMid = sec.filter { $0.s > 4000 && $0.s < 5500 }.allSatisfy { $0.out.speeding }
    let endAvg = sec.last.flatMap { avgOf($0.out.card) } ?? 0
    check("17 구간 평균 초과 → 감속으로 해제", overMid && endAvg < 100 && !sec.isEmpty, "평균 마지막 \(Int(endAvg))")
    snap("구간 평균 초과 (과속)", sec.first { $0.s > 5200 })
}
do {   // 17b 구간 중 앱이 잠깐 내려갔다 옴 → 이어 감, 평균도 시점부터
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs), away: (3000, 6000))
    let back = r.filter { $0.s >= 6100 && $0.s < 9400 }
    let kept = back.filter { isSection($0.out.card) }.count
    let avg = back.last.flatMap { avgOf($0.out.card) } ?? 0
    let remErr = back.compactMap { x in meters(x.out.card).map { abs($0 - (9500 - x.s)) } }.max() ?? 999
    check("17b 구간 중 앱 내려갔다 옴 → 이어 감", kept == back.count && abs(avg - 95) < 2 && remErr < 40, "\(kept)/\(back.count)초, 평균 \(Int(avg)), 남은 거리 오차 \(Int(remErr))m")
}
do {   // 17c 앱이 내려간 사이 다른 길로 감 → 이어 가지 않음
    let cs = sectionCams(2000, 9500, limit: 100)
    let r1 = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 3000), ListSource(cs))
    let g = SpeedGuide(source: ListSource(cs))
    g.resume(SpeedGuide.SectionMemo(lat: cs[0].lat, lon: cs[0].lon, limit: 100, elapsed: 60, traveled: 1500, along: 1500), gap: 60)
    var any = false
    for k in 0..<40 { let p = long.offset(5000 + Double(k) * 26, 400), ll = toLL(p.0, p.1)
        if isSection(g.update(t: Double(k), lat: ll.0, lon: ll.1, accuracy: 5, course: long.at(5000).h, speed: 95).card) { any = true } }
    check("17c 다른 길이면 구간 안 이어 감", !any && r1.contains { isSection($0.out.card) }, "구간 카드 \(any ? "뜸" : "안 뜸")")
}
do {   // 18 구간 전체가 터널 (신월여의지하도로처럼): 시점 직후부터 GPS 없음 6km
    let road = Road(parts: [(1500, 0), (2000, 30), (2500, -40), (2000, 0), (2000, 0)])
    let cs = sectionCams(2000, 7800, limit: 80, road: road, under: (2050, 7900))
    let r = run(Drive(road: road, speed: constant(78), tunnels: [(2050, 7900)], startS: 1200, endS: 8600), ListSource(cs))
    let inT = r.filter { $0.s > 2150 && $0.s < 7700 }
    let kept = inT.filter { isSection($0.out.card) }.count
    let remErr = inT.compactMap { x in meters(x.out.card).map { abs($0 - (7800 - x.s)) } }.max() ?? 999
    let sec = r.filter { isSection($0.out.card) }
    check("18 터널 속 구간 6km (GPS 없음)", kept == inT.count && remErr < 120 && abs((sec.last?.s ?? 0) - 7800) < 150,
          "터널 안 구간 유지 \(kept)/\(inT.count)초, 남은 거리 오차 최대 \(Int(remErr))m, 끝 \(Int((sec.last?.s ?? 0) - 7800))m")
    snap("구간 터널 안 (위치 추정)", inT.dropFirst(10).first)
}
do {   // 18b 터널 속 구간을 달리는 동안 위 땅 위 도로의 일반 카메라는 안 뜸
    let road = Road(parts: [(1500, 0), (6000, 0), (1000, 0)])
    var cs = sectionCams(2000, 7000, limit: 80, road: road, under: (2050, 7100))
    cs.append(onRoad(road, 4000, limit: 50))      // 같은 자리 땅 위 (터널 위 도로)
    let r = run(Drive(road: road, speed: constant(78), tunnels: [(2050, 7100)], startS: 1200, endS: 7600), ListSource(cs))
    let spot50 = r.filter { if case .spot(50, _, _, _) = $0.out.card { return true }; return false }.count
    check("18b 터널 속 구간 중 위 도로 카메라 무시", spot50 == 0 && r.filter { $0.s > 3000 && $0.s < 6800 }.allSatisfy { isSection($0.out.card) },
          "위 도로 50 카드 \(spot50)초")
}
do {   // 19 종점 짝 없음 — 자료 만들 때 길이만큼 곧은 길로 경로를 만듦 (경로 있음)
    let cs = [onRoad(long, 2000, limit: 100, hw: true, start: true, length: 7500, pathTo: 9500)]
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("19 종점 짝 없음 (경로 끝까지)", !sec.isEmpty && abs((sec.last?.s ?? 0) - 9500) < 80, "구간 \(sec.count)초, 끝 \(Int((sec.last?.s ?? 0) - 9500))m")
}
do {   // 21b 곧은 구간(1.8km) 시점 300m 뒤 옆길로 꺾음
    let straight = Road(parts: [(6000, 0)])
    let cs = [onRoad(straight, 2000, limit: 60, start: true, length: 1800, pathTo: 3800), onRoad(straight, 3800, limit: 60, end: true)]
    let turnRoad = Road(parts: [(2300, 0), (25, -90), (2000, 0)])
    let r = run(Drive(road: turnRoad, speed: constant(40), startS: 1400, endS: 3600), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("21b 구간 중간에 옆길로 꺾음 → 150m 안에 종료", !sec.isEmpty && (sec.last?.s ?? 1e9) < 2325 + 150,
          "구간 카드 끝 s=\(Int(sec.last?.s ?? 0)) (꺾은 곳 2300)")
}
do {   // 21 구간 중간에 나감 (5.5km 지점에서 다른 길)
    let exitRoad = Road(parts: [(1500, 0), (3000, 25), (1000, 0), (400, 70), (3000, 0)])
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: exitRoad, speed: constant(90), startS: 1200, endS: 8800), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("21 구간 중간에 나감 → 종료", (sec.last?.s ?? 1e9) < 5800, "구간 카드 끝 s=\(Int(sec.last?.s ?? 0)) (갈라짐 5500)")
}
do {   // 22 경로 없는 시점(길이·종점 모름) → 시점 카메라만 안내, 구간 카드 없음 (예전: 운행 끝까지 남음)
    let cs = [onRoad(long, 2000, limit: 80, hw: true, start: true)]
    let r = run(Drive(road: long, speed: constant(80), startS: 1200, endS: 6000), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("22 경로 없는 시점 → 구간 카드 없음", sec.isEmpty && cardSpan(r, isSpot) != nil, "구간 \(sec.count)초, 시점 안내 \(r.filter { isSpot($0.out.card) }.count)초")
}
do {   // 23 차 연결 없이 시작 + 속도 모름 표시
    let c = onRoad(straight, 1500, limit: 60)
    let g = SpeedGuide(source: ListSource([c]))
    var o: GuideOutput? = nil
    var t = 0.0
    for s in stride(from: 1000.0, to: 1300, by: 14) {
        t += 1
        let p = straight.offset(s, 1.75); let ll = toLL(p.0, p.1)
        o = g.update(t: t, lat: ll.0, lon: ll.1, accuracy: 6, course: 0, speed: s < 1260 ? 50 : nil)
    }
    snap("속도 모름", Sample(t: t, s: 1300, out: o!, trueKmh: 50))
    check("23 속도 값 없음에도 카드 유지", isSpot(o!.card), "카드 \(o!.card)")
}

// ───────── 실제 자료로 ─────────
extension CameraFile: GuideCameraSource {}

/// 위도·경도 꺾은선을 따라 일정 속도로 1초마다 위치 (방향 포함)
func walk(_ pts: [(Double, Double)], speed: Double, _ f: (Double, Double, Double, Double) -> Void) {
    guard pts.count >= 2 else { return }
    var i = 0, into = 0.0, s = 0.0
    let step = speed / 3.6
    while i < pts.count - 1 {
        let a = pts[i], b = pts[i + 1]
        let L = SpeedGuide.dist(a.0, a.1, b.0, b.1)
        if L < 0.01 || into > L { into -= L; i += 1; continue }
        let r = into / L
        let h = SpeedGuide.bearing(a.0, a.1, b.0, b.1)
        f(a.0 + (b.0 - a.0) * r, a.1 + (b.1 - a.1) * r, h, s)
        into += step; s += step
    }
}

if CommandLine.arguments.count > 1, let data = FileManager.default.contents(atPath: CommandLine.arguments[1]), let file = CameraFile(data) {
    print("카메라 자료 CAM4 \(file.count)곳")
    // 1) 구간 시점마다: 접근 경로를 따라 다가가 → 구간 경로를 따라 종점까지 → 200m 더
    var total = 0, entered = 0, exited = 0, remOK = 0
    var failures: [String] = []
    for i in 0..<file.count {
        let st = file.camera(i)
        guard st.sectionStart, let path = st.path, path.length > 500 else { continue }
        total += 1
        // 접근 경로: 시점에 닿는 조각(d2==0)에서 시작해 이어지는 조각을 거슬러 감 (경로 첫 방향과 맞는 것)
        let mx = 111_320 * cos(st.lat * .pi / 180)
        func ll(_ x: Float, _ y: Float) -> (Double, Double) { (st.lat + Double(y) / 110_540, st.lon + Double(x) / mx) }
        let h0 = SpeedGuide.bearing(path.lat[0], path.lon[0], path.lat[min(3, path.lat.count - 1)], path.lon[min(3, path.lat.count - 1)])
        var chain: [(Double, Double)] = []
        if var cur = st.segs.filter({ abs($0.d2) < 0.5 && $0.d1 > 0 }).min(by: { s1, s2 in
            func hd(_ s: CorrSeg) -> Double { var d = abs(Double(atan2(s.bx - s.ax, s.by - s.ay)) * 180 / .pi - h0).truncatingRemainder(dividingBy: 360); if d > 180 { d = 360 - d }; return d }
            return hd(s1) < hd(s2) }) {
            chain = [ll(cur.bx, cur.by), ll(cur.ax, cur.ay)]
            while cur.d1 < 600, let nx = st.segs.first(where: { abs($0.bx - cur.ax) < 0.6 && abs($0.by - cur.ay) < 0.6 && $0.d1 > cur.d1 }) {
                chain.append(ll(nx.ax, nx.ay)); cur = nx
            }
        }
        chain.reverse()
        var pts = chain.isEmpty ? [] : Array(chain.dropLast())
        for k in 0..<path.lat.count { pts.append((path.lat[k], path.lon[k])) }
        let n = path.lat.count
        let hEnd = SpeedGuide.bearing(path.lat[max(0, n - 3)], path.lon[max(0, n - 3)], path.lat[n - 1], path.lon[n - 1])
        pts.append(SpeedGuide.move(path.lat[n - 1], path.lon[n - 1], hEnd, 250))
        let g = SpeedGuide(source: file)
        var lg: [String] = []
        g.log = { lg.append("      " + $0) }
        let v = Double(max(30, st.limit - 5))
        var t = 0.0, saw = false, inSec = false, endedNear = false, remGood = true
        let approach = chain.count >= 2 ? (0..<(chain.count - 1)).reduce(0.0) { $0 + SpeedGuide.dist(chain[$1].0, chain[$1].1, chain[$1 + 1].0, chain[$1 + 1].1) } : 0
        walk(pts, speed: v) { la, lo, h, s in
            t += 1
            let o = g.update(t: t, lat: la, lon: lo, accuracy: 6, course: h, speed: v)
            let now = isSection(o.card)
            let pos = s - approach
            if now { saw = true; if let m = meters(o.card), abs(m - (path.length - pos)) > 60 { remGood = false } }
            if inSec && !now { endedNear = abs(pos - path.length) < 120 }
            inSec = now
        }
        if saw { entered += 1 } else if failures.count < 12 { failures.append(String(format: "구간 시작 못 함 %.6f,%.6f 제한%d 경로%.0fm 접근%.0fm\n", st.lat, st.lon, st.limit, path.length, approach) + lg.prefix(6).joined(separator: "\n")) }
        if endedNear { exited += 1 } else if saw && failures.count < 12 { failures.append(String(format: "종점에서 안 끝남 %.6f,%.6f 경로%.0fm\n", st.lat, st.lon, path.length) + lg.suffix(6).joined(separator: "\n")) }
        if remGood && saw { remOK += 1 }
    }
    check("실제 자료: 구간 경로 \(total)곳 따라 주행", total > 0 && Double(entered) / Double(total) > 0.95 && Double(exited) / Double(total) > 0.95,
          "구간 시작 \(entered)/\(total), 종점에서 끝 \(exited)/\(total), 남은 거리 정상 \(remOK)/\(total)")
    for f in failures { print("   · " + f) }

    // 2) 실제 주행 기록 다시 돌리기 (sim/replays/*.csv)
    //    기록의 위치·방향·속도를 1초마다 엔진에 넣고, 카드가 바뀌는 순간과
    //    '내 길·내 방향' 카메라(접근 경로 위로 15m 안, 방향 35° 안으로 지나간 것)마다 카드가 떴는지 봄
    let rdir = "sim/replays"
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: rdir)) ?? []).sorted() where name.hasSuffix(".csv") {
        let text = (try? String(contentsOfFile: rdir + "/" + name, encoding: .utf8)) ?? ""
        let g = SpeedGuide(source: file)
        var lg: [String] = []
        g.log = { lg.append($0) }
        var lastCard = "-", drops = 0, grabs = 0
        var fixes: [(t: Double, lat: Double, lon: Double, card: String, crs: Double?)] = []
        var states: [String] = []
        var lastGoodPhone = -1e9
        print("\n[다시 돌리기] \(name)")
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 6, let t = Double(f[0]) else { continue }
            let la = Double(f[1]), lo = Double(f[2]), acc = Double(f[3]), c = Double(f[4]), v = Double(f[5])
            let src = f.count > 6 ? f[6] : "p"
            if src == "p", let a = acc, a <= 30 { lastGoodPhone = t }
            let tunnel = (f.count > 7 && f[7] == "1") || ((v ?? 0) > 15 && t - lastGoodPhone > 5 && lastGoodPhone > 0)
            lg.removeAll()
            let o = g.update(t: t, lat: la, lon: lo, accuracy: acc, course: c, speed: v, estimated: tunnel)
            var card = "-"
            switch o.card {
            case .spot(let l, let m, _, let mob): card = (mob ? "이동식" : "일반") + "\(l)"; if card != lastCard { print(String(format: "  %@ 카드 %@ %.0fm 앞 (속도 %@)%@", hms(t), card, m, v.map { String(Int($0)) } ?? "-", o.speeding ? " 과속" : "")) }
            case .section(let l, _, let m): card = "구간\(l)"; if card != lastCard { print("  \(hms(t)) 카드 \(card) 남은 \(Int(m ?? -1))m") }
            case .none: if lastCard != "-" { print("  \(hms(t)) 카드 사라짐") }
            }
            for e in lg { print("      · " + e); if e.hasPrefix("놓음") { drops += 1; print("        " + g.debugState(t: t).prefix(400)) }; if e.hasPrefix("잡음") { grabs += 1 } }
            lastCard = card
            if let la, let lo { fixes.append((t, la, lo, card, c)); states.append(hms(t) + " " + g.debugState(t: t)) }
        }
        // 지나간 카메라: 위치가 그 카메라 접근 경로 위(15m 안)·방향 맞음으로 카메라 30m 안까지 온 것
        var passed: [String: (k: Int, cam: GuideCamera)] = [:]
        for (k, p) in fixes.enumerated() {
            let f0 = fixes[max(0, k - 3)], f1 = fixes[min(fixes.count - 1, k + 3)]
            guard SpeedGuide.dist(f0.lat, f0.lon, f1.lat, f1.lon) > 15 else { continue }
            let h = SpeedGuide.bearing(f0.lat, f0.lon, f1.lat, f1.lon)
            for cam in file.cameras(lat: p.lat, lon: p.lon, radius: 40) {
                guard let m = cam.match(p.lat, p.lon, course: h), m.off <= 15, m.hdiff <= 35, abs(m.remain) < 30 else { continue }
                let key = SpeedGuide.key(cam)
                if passed[key] == nil { passed[key] = (k, cam) }
            }
        }
        var hit = 0, skip = 0
        for (_, p) in passed.sorted(by: { $0.value.k < $1.value.k }) {
            let k = p.k
            let window = fixes[max(0, k - 40)...min(fixes.count - 1, k + 3)]
            let ok = window.contains { $0.card == "일반\(p.cam.limit)" || $0.card == "구간\(p.cam.limit)" }
            var run = 0.0
            for j in max(0, k - 10)..<k { run += SpeedGuide.dist(fixes[j].lat, fixes[j].lon, fixes[j + 1].lat, fixes[j + 1].lon) }
            if !ok && p.cam.sectionEnd && !window.contains(where: { $0.card.hasPrefix("구간") }) {
                print(String(format: "  지나간 카메라 %@ 제한%d → 구간 종점만 지남 (시점 안 지남)", hms(fixes[k].t), p.cam.limit)); skip += 1; continue
            }
            // 카메라 바로 앞(8초 안)에서 크게 꺾어 들어온 경우도 띄울 시간이 없음
            var turned = false
            if k >= 8, let c0 = fixes[k - 8].crs, let c1 = fixes[k].crs { var d = abs(c0 - c1).truncatingRemainder(dividingBy: 360); if d > 180 { d = 360 - d }; turned = d > 60 }
            if !ok && !p.cam.under && states[k].contains("시점 땅아래") && states[k].contains("| 구간") {
                print(String(format: "  지나간 카메라 %@ 제한%d → 지하도로 구간 중 위 도로 카메라 (안 뜨는 게 맞음)", hms(fixes[k].t), p.cam.limit)); skip += 1; continue
            }
            if !ok && turned { print(String(format: "  지나간 카메라 %@ 제한%d → 카메라 바로 앞에서 꺾어 들어옴 (판정 제외)", hms(fixes[k].t), p.cam.limit)); skip += 1; continue }
            if !ok && run < 85 { print(String(format: "  지나간 카메라 %@ 제한%d → 카메라 %.0fm 앞에서 출발·진입 (판정 제외)", hms(fixes[k].t), p.cam.limit, run)); skip += 1; continue }
            if ok { hit += 1 }
            print(String(format: "  지나간 카메라 %@ 제한%d %.6f,%.6f → %@", hms(fixes[k].t), p.cam.limit, p.cam.lat, p.cam.lon, ok ? "카드 뜸" : "카드 안 뜸"))
            if !ok { for j in stride(from: max(0, k - 21), through: k, by: 3) { print("        " + states[j]) } }
        }
        print("  카드 잡음 \(grabs)번, 경로 벗어나 놓음 \(drops)번")
        check("다시 돌리기 \(name): 내 길 카메라 카드", hit == passed.count - skip, "\(hit)/\(passed.count - skip) (판정 제외 \(skip)곳), 놓음 \(drops)/\(grabs)")
    }
}

print("\n결과: \(results.filter { $0.1 }.count)/\(results.count) 통과")
let json = try! JSONSerialization.data(withJSONObject: snapshots, options: [.prettyPrinted])
FileManager.default.createFile(atPath: "snapshots.json", contents: json)
print("SNAPSHOTS " + String(data: try! JSONSerialization.data(withJSONObject: snapshots), encoding: .utf8)!)
