// 과속 안내 시뮬레이션 — 앱과 같은 SpeedGuide.swift를 그대로 컴파일해 여러 상황을 돌려 봄
// 실행: swiftc -O ios/App/SpeedGuide.swift sim/main.swift -o simrun && ./simrun [cameras.bin]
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

func cam(_ p: (Double, Double), limit: Int, hw: Bool = false, start: Bool = false, end: Bool = false,
         length: Double = 0, endAt: (Double, Double)? = nil) -> GuideCamera {
    let (la, lo) = toLL(p.0, p.1)
    let e = endAt.map { toLL($0.0, $0.1) }
    return GuideCamera(lat: la, lon: lo, limit: limit, highway: hw, sectionStart: start, sectionEnd: end,
                       length: length, endLat: e?.0 ?? 0, endLon: e?.1 ?? 0)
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

func run(_ d: Drive, _ src: GuideCameraSource) -> [Sample] {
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
    switch c { case .spot(_, let m, _): return m; case .section(_, _, let m): return m; default: return nil }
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
    case .spot(let l, let m, let st): d["kind"] = "spot"; d["limit"] = l; d["meters"] = m; d["sectionStart"] = st
    case .section(let l, let a, let m): d["kind"] = "section"; d["limit"] = l; d["avg"] = a.map { Int($0.rounded()) } as Any; d["meters"] = m as Any
    case .none: d["kind"] = "none"
    }
    snapshots.append(d)
}

let straight = Road(parts: [(3000, 0)])
func constant(_ k: Double) -> (Double) -> Double { { _ in k } }

// ───────── 일반 카메라 ─────────
do {   // 1 일반도로 60, 50km/h
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(50), startS: 900, endS: 1800), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1500 - $0.first.s } ?? -1
    let overs = r.filter { $0.out.speeding }.count
    check("01 일반도로 접근(60, 50km/h)", first > 270 && first <= 305 && overs == 0 && (sp.map { $0.last.s > 1484 && $0.last.s < 1520 } ?? false),
          "카드 시작 \(Int(first))m 전, 과속 \(overs)초, 카드 끝 \(Int((sp?.last.s ?? 0) - 1500))m 지나서")
    snap("일반 카메라 접근", r.first { if case .spot(_, let m, _) = $0.out.card { return m < 260 }; return false })
}
do {   // 2 과속
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(72), startS: 900, endS: 1800), ListSource([c]))
    let during = r.filter { isSpot($0.out.card) }
    let overs = during.filter { $0.out.speeding }.count
    let after = r.filter { $0.s > 1560 && $0.out.speeding }.count
    check("02 일반도로 과속(60, 72km/h)", overs >= during.count - 2 && after == 0, "카드 \(during.count)초 중 과속 \(overs)초, 지난 뒤 과속 \(after)초")
    snap("일반 카메라 과속", during.dropFirst(5).first)
}
for cs in [1.5, 3.0] {   // 3 고속도로 500m (20회) — 방향 흔들림 보통 1.5° / 나쁨 3°
    let c = cam(straight.offset(2000, 7), limit: 100, hw: true)
    var firsts: [Int] = []; var keep: Sample? = nil
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(108), courseSigma: cs, startS: 1000, endS: 2300, seed: UInt64(seed)), ListSource([c]))
        firsts.append(Int(cardSpan(r, isSpot).map { 2000 - $0.first.s } ?? -1))
        if seed == 1 && cs == 1.5 { keep = r.first { if case .spot(_, let m, _) = $0.out.card { return m < 420 }; return false } }
    }
    firsts.sort()
    let name = "03 고속도로 500m 전 (100, 108km/h) 20회, 방향 흔들림 \(cs)°"
    check(name, cs > 2 || firsts.first! >= 420, "카드 시작 거리 최소 \(firsts.first!)m · 중간 \(firsts[10])m · 최대 \(firsts.last!)m" + (cs > 2 ? " (참고용)" : ""))
    if keep != nil { snap("고속도로 카메라 과속", keep) }
}
for cs in [1.5, 3.0] {   // 4 반대 차로 카메라 (왼쪽 22m) 20회
    let c = cam(straight.offset(2000, -60), limit: 100, hw: true)
    var hits = 0, secs = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(100), courseSigma: cs, startS: 1200, endS: 2300, seed: UInt64(seed)), ListSource([c]))
        let n = r.filter { isSpot($0.out.card) }.count
        if n > 0 { hits += 1; secs += n }
    }
    check("04 멀리 떨어진 반대편 도로 카메라(왼쪽 60m) 20회, 방향 흔들림 \(cs)°", cs > 2 || hits <= 1,
          "잘못 뜬 횟수 \(hits)/20, 떴을 때 평균 \(secs / max(hits, 1))초 뒤 사라짐" + (cs > 2 ? " (참고용)" : ""))
}
for (lat, name) in [(-22.0, "왼쪽 22m"), (30.0, "오른쪽 30m")] {   // 4b (도로에 못 맞춘 카메라; 오른쪽 한도 38m) 좌표가 길 건너·길가 건물 쪽으로 어긋난 카메라 (주소 기준 좌표)
    let c = cam(straight.offset(1500, lat), limit: 60)
    var ok = 0, minD = 9999
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(60), gpsSigma: 8, startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if let sp = cardSpan(r, isSpot) { ok += 1; minD = min(minD, Int(1500 - sp.first.s)) }
    }
    check("04b 좌표가 \(name) 어긋난 카메라 20회 (GPS σ8m)", ok == 20 && minD >= 200, "감지 \(ok)/20, 가장 늦게 뜬 거리 \(minD)m 전")
}
do {   // 4c 옆길 스쿨존 카메라 (실제 기록: 오른쪽 64m에 있던 30 카메라가 떠서 과속 깜빡임)
    let c = cam(straight.offset(1500, 64), limit: 30)
    var hits = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(50), startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if cardSpan(r, isSpot) != nil { hits += 1 }
    }
    check("04c 옆길 카메라(오른쪽 64m) 20회", hits == 0, "잘못 뜬 횟수 \(hits)/20")
}
do {   // 5 옆 평행 도로(오른쪽 60m) 카메라
    let c = cam(straight.offset(1500, 100), limit: 50)
    let r = run(Drive(road: straight, speed: constant(60), startS: 1000, endS: 1800), ListSource([c]))
    check("05 옆 평행 도로(오른쪽 100m) 카메라 무시", cardSpan(r, isSpot) == nil, "카드 \(r.filter { isSpot($0.out.card) }.count)초")
}
do {   // 6 카메라 지나 30m 뒤 신호 대기 40초 (방향 엉망) → 다시 안 뜸
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(55), stops: [(1530, 40)], startS: 1000, endS: 1800), ListSource([c]))
    let again = r.filter { $0.s > 1520 && isSpot($0.out.card) }.count
    check("06 지난 뒤 정지 — 다시 안 뜸", again == 0, "지난 뒤 카드 \(again)초")
}
do {   // 7 카메라 120m 전 신호 정지 30초 → 카드 유지·거리 유지
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(55), stops: [(1380, 30)], startS: 1000, endS: 1700), ListSource([c]))
    let stopped = r.filter { $0.trueKmh < 1 && $0.s > 1370 && $0.s < 1390 }
    let ok = stopped.allSatisfy { isSpot($0.out.card) && abs((meters($0.out.card) ?? 0) - 120) < 25 }
    check("07 카메라 앞 정지 — 카드·거리 유지", ok && !stopped.isEmpty, "정지 \(stopped.count)초, 거리 \(stopped.compactMap { meters($0.out.card) }.map { Int($0) }.prefix(3))…")
    snap("카메라 앞 정지 (속도 0)", stopped.dropFirst(5).first)
}
do {   // 8 곡선 도로(반경 약 400m)로 접근
    let curve = Road(parts: [(800, 0), (700, 100), (800, 0)])
    let c = cam(curve.offset(1300, 6), limit: 60)
    let r = run(Drive(road: curve, speed: constant(55), startS: 600, endS: 1600), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1300 - $0.first.s } ?? -1
    check("08 곡선 도로(반경 400m) 접근 (늦어도 120m 전)", first >= 120, "카드 시작 \(Int(first))m 전 (도로 거리)")
}
do {   // 8b 같은 곡선 + 도로 방향을 아는 일방 카메라 (v0.9.1 실차: 굽은 길에서 방향 35° 넘어 늦게 뜸)
    let curve = Road(parts: [(800, 0), (700, 100), (800, 0)])
    let p0 = curve.offset(1300, 6), (la, lo) = toLL(p0.0, p0.1)
    let c = GuideCamera(lat: la, lon: lo, limit: 60, highway: false, bearing: curve.at(1300).h, oneway: true)
    let r = run(Drive(road: curve, speed: constant(55), startS: 600, endS: 1600), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1300 - $0.first.s } ?? -1
    check("08b 곡선 도로 + 도로 방향 아는 카메라 (늦어도 200m 전)", first >= 200, "카드 시작 \(Int(first))m 전 (도로 거리)")
    // 반대 방향 일방 카메라는 곡선에서도 안 뜸
    let c2 = GuideCamera(lat: la, lon: lo, limit: 60, highway: false, bearing: (curve.at(1300).h + 180).truncatingRemainder(dividingBy: 360), oneway: true)
    let r2 = run(Drive(road: curve, speed: constant(55), startS: 600, endS: 1600), ListSource([c2]))
    check("08c 곡선 도로 반대 방향 일방 카메라 → 안 뜸", cardSpan(r2, isSpot) == nil, "카드 \(cardSpan(r2, isSpot) == nil ? "없음" : "뜸")")
}
do {   // 9 터널 안 카메라 (GPS 없음 700m, 카메라 터널 중간)
    let c = cam(straight.offset(1600, 4), limit: 80)
    let r = run(Drive(road: straight, speed: constant(85), tunnels: [(1300, 2000)], startS: 800, endS: 2200), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    let first = sp.map { 1600 - $0.first.s } ?? -1
    let lastPass = sp.map { $0.last.s - 1600 } ?? -999
    let err = r.filter { isSpot($0.out.card) }.map { abs((meters($0.out.card) ?? 0) - (1600 - $0.s)) }.max() ?? 999
    check("09 터널 안 카메라 (추측 항법)", first > 250 && first <= 305 && lastPass > -5 && lastPass < 40 && err < 25,
          "카드 시작 \(Int(first))m 전, 끝 \(Int(lastPass))m 지나서, 거리 오차 최대 \(Int(err))m, 과속 \(r.filter { $0.out.speeding }.count)초")
    snap("터널 안 카메라 (위치 추정)", r.first { $0.out.deadReckoning && isSpot($0.out.card) && $0.out.speeding })
}
do {   // 10 연속 카메라 200m 간격
    let c1 = cam(straight.offset(1500, 6), limit: 60), c2 = cam(straight.offset(1700, 6), limit: 50)
    let r = run(Drive(road: straight, speed: constant(48), startS: 1000, endS: 1900), ListSource([c1, c2]))
    let second = r.first { if case .spot(let l, _, _) = $0.out.card { return l == 50 }; return false }
    let gap = r.filter { $0.s > 1505 && $0.s < 1700 && !isSpot($0.out.card) }.count
    check("10 연속 카메라 200m 간격", second != nil && gap <= 1, "두 번째 카드 \(second.map { Int(1700 - $0.s) } ?? -1)m 전부터, 사이 빈 시간 \(gap)초")
}
do {   // 10b 일반 50 바로 25m 뒤 30 (실제 서운로 앞) → 처음부터 30 카드
    let c1 = cam(straight.offset(1500, 6), limit: 50), c2 = cam(straight.offset(1525, 6), limit: 30)
    let r = run(Drive(road: straight, speed: constant(45), startS: 1000, endS: 1600), ListSource([c1, c2]))
    let first30 = r.first { if case .spot(let l, _, _) = $0.out.card { return l == 30 }; return false }
    let any50 = r.contains { if case .spot(let l, _, _) = $0.out.card { return l == 50 }; return false }
    check("10b 50 바로 뒤 30 → 30을 먼저", first30.map { 1525 - $0.s > 150 } ?? false && !any50,
          "30 카드 \(first30.map { Int(1525 - $0.s) } ?? -1)m 전부터, 50 카드 \(any50 ? "보임" : "안 보임")")
}
do {   // 11 접근 중 다른 길로 빠짐 (카메라 250m 전에서 30° 갈라짐)
    let road = Road(parts: [(1250, 0), (150, 35), (800, 0)])
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: road, speed: constant(60), startS: 900, endS: 2000), ListSource([c]))
    let lastCard = r.last { isSpot($0.out.card) }
    let lingering = r.filter { $0.s > 1420 && isSpot($0.out.card) }.count
    check("11 다른 길로 빠짐 → 카드 사라짐", lingering <= 3, "갈라진 뒤 카드 \(lingering)초 (마지막 s=\(Int(lastCard?.s ?? 0)))")
}
do {   // 12 카메라 250m 전에서 U턴
    let road = Road(parts: [(1250, 0), (31, 180), (1200, 0)])
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: road, speed: { s in (s > 1230 && s < 1300) ? 20 : 50 }, startS: 900, endS: 1900), ListSource([c]))
    let after = r.filter { $0.s > 1300 && isSpot($0.out.card) }.count
    check("12 U턴 → 카드 사라짐", after <= 2, "U턴 뒤 카드 \(after)초")
}
do {   // 13 GPS 나쁨 (σ 15m + 가끔 튐) 도심
    let c = cam(straight.offset(1500, 6), limit: 50)
    let other = cam(straight.offset(1500, -65), limit: 50)
    var ok = 0, falseHits = 0, falseSec = 0
    for seed in 1...20 {
        let r = run(Drive(road: straight, speed: constant(45), gpsSigma: 15, jumps: 0.05, startS: 1000, endS: 1700, seed: UInt64(seed)), ListSource([c]))
        if let sp = cardSpan(r, isSpot), 1500 - sp.first.s > 200 { ok += 1 }
        let r2 = run(Drive(road: straight, speed: constant(45), gpsSigma: 15, jumps: 0.05, startS: 1000, endS: 1700, seed: UInt64(seed + 100)), ListSource([other]))
        if cardSpan(r2, isSpot) != nil { falseHits += 1 }
        falseSec += r2.filter { isSpot($0.out.card) }.count
    }
    check("13 GPS 나쁨 20회 (σ15m·튐 5%)", ok >= 19 && falseHits <= 5, "제 카메라 감지 \(ok)/20, 반대편(65m 왼쪽) 오감지 \(falseHits)/20, 오감지 카드 평균 \(falseSec / max(falseHits, 1))초")
}
do {   // 14 차 속도 없음 (GPS 속도만)
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(66), carSpeed: false, startS: 1000, endS: 1700), ListSource([c]))
    let during = r.filter { isSpot($0.out.card) }
    check("14 차 연결 없음 (GPS 속도)", !during.isEmpty && during.filter { $0.out.speeding }.count >= during.count - 3,
          "카드 \(during.count)초, 과속 \(during.filter { $0.out.speeding }.count)초")
}
do {   // 15 카메라 200m 앞에 서 있다가 출발
    let c = cam(straight.offset(1500, 6), limit: 60)
    let r = run(Drive(road: straight, speed: constant(50), startS: 1300, endS: 1700), ListSource([c]))
    let sp = cardSpan(r, isSpot)
    check("15 카메라 200m 앞에서 출발", sp != nil && 1500 - sp!.first.s > 130, "카드 시작 \(Int(1500 - (sp?.first.s ?? 1500)))m 전")
}

// ───────── 구간단속 ─────────
let long = Road(parts: [(1500, 0), (3000, 25), (4000, 0), (2500, -20), (3000, 0)])
func sectionCams(_ s0: Double, _ s1: Double, limit: Int, length: Double? = nil, pairEnd: Bool = true, startTag: Bool = true) -> [GuideCamera] {
    let pS = long.offset(s0, 6), pE = long.offset(s1, 6)
    let L = length ?? (s1 - s0)
    return [cam(pS, limit: limit, hw: true, start: startTag, length: L, endAt: pairEnd ? pE : nil),
            cam(pE, limit: limit, hw: true, end: true, length: L)]
}
do {   // 16 정상 구간 (100 제한, 평균 95)
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs))
    let ap = r.filter { if case .spot(_, _, true) = $0.out.card { return true }; return false }
    let sec = r.filter { isSection($0.out.card) }
    let endS = sec.last?.s ?? 0
    let remErr = sec.compactMap { x in meters(x.out.card).map { abs($0 - (9500 - x.s)) } }.max() ?? 999
    check("16 구간 정상 (100, 95km/h, 7.5km)", !ap.isEmpty && !sec.isEmpty && abs(endS - 9500) < 40 && r.filter { $0.out.speeding }.isEmpty && remErr < 60,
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
    let endAvg = avgOf(sec.last!.out.card) ?? 0
    let lastOver = sec.last { $0.out.speeding }
    check("17 구간 평균 초과 → 감속으로 해제", overMid && endAvg < 100,
          "평균 마지막 \(Int(endAvg)), 과속 해제 지점 s=\(Int(lastOver?.s ?? 0)) (종점 9500)")
    snap("구간 평균 초과 (과속)", sec.first { $0.s > 5200 })
}
do {   // 18 구간 중간 터널 1.5km
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: long, speed: constant(98), tunnels: [(4200, 5700)], startS: 1200, endS: 10_200), ListSource(cs))
    let inT = r.filter { $0.s > 4300 && $0.s < 5600 }
    let ok = inT.allSatisfy { isSection($0.out.card) }
    let remErr = inT.compactMap { x in meters(x.out.card).map { abs($0 - (9500 - x.s)) } }.max() ?? 999
    let avgErr = inT.compactMap { avgOf($0.out.card) }.map { abs($0 - 98) }.max() ?? 999
    check("18 구간 중 터널 1.5km", ok && remErr < 80 && avgErr < 3, "터널 안 구간 유지 \(ok), 남은 거리 오차 최대 \(Int(remErr))m, 평균 오차 \(String(format: "%.1f", avgErr))")
    snap("구간 터널 안 (위치 추정)", inT.dropFirst(10).first)
}
do {   // 19 종점 짝 없음 (길이만)
    let cs = sectionCams(2000, 9500, limit: 100, pairEnd: false)
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("19 종점 짝 없음 (길이로 계산)", !sec.isEmpty && abs((sec.last?.s ?? 0) - 9500) < 60,
          "구간 \(sec.count)초, 끝 \(Int((sec.last?.s ?? 0) - 9500))m")
}
do {   // 20 길이 자료가 실제보다 짧음 (6km로 적힘, 실제 7.5km)
    let cs = sectionCams(2000, 9500, limit: 100, length: 6000)
    let r = run(Drive(road: long, speed: constant(95), startS: 1200, endS: 10_200), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    let zeroEarly = sec.filter { $0.s < 9300 && (meters($0.out.card) ?? 1) < 1 }.count
    check("20 길이 자료 짧음 → 종점까지 유지", abs((sec.last?.s ?? 0) - 9500) < 60 && zeroEarly == 0,
          "끝 \(Int((sec.last?.s ?? 0) - 9500))m, 남은 거리 0 미리 표시 \(zeroEarly)초")
}
do {   // 21b 곧은 구간(1.8km) 시점 300m 뒤 옆길로 꺾음 — 실제 양재대로 주행에서 꺾은 뒤 2분 남았던 경우
    let straight = Road(parts: [(6000, 0)])
    let pS = straight.offset(2000, 6), pE = straight.offset(3800, 6)
    let cs = [cam(pS, limit: 60, hw: false, start: true, length: 1760, endAt: pE), cam(pE, limit: 60, hw: false, end: true, length: 1760)]
    let turnRoad = Road(parts: [(2300, 0), (25, -90), (2000, 0)])
    let r = run(Drive(road: turnRoad, speed: constant(40), startS: 1400, endS: 3600), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("21b 곧은 구간 중간에 옆길로 꺾음 → 250m 안에 종료", !sec.isEmpty && (sec.last?.s ?? 1e9) < 2325 + 250,
          "구간 카드 끝 s=\(Int(sec.last?.s ?? 0)) (꺾은 곳 2300)")
}
do {   // 21 구간 중간에 나감 (4km 지점에서 다른 길)
    let exitRoad = Road(parts: [(1500, 0), (3000, 25), (1000, 0), (400, 70), (3000, 0)])
    let cs = sectionCams(2000, 9500, limit: 100)
    let r = run(Drive(road: exitRoad, speed: constant(90), startS: 1200, endS: 8800), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("21 구간 중간에 나감 → 종료", (sec.last?.s ?? 1e9) < 7400, "구간 카드 끝 s=\(Int(sec.last?.s ?? 0)) (갈라짐 5500)")
}
do {   // 22 길이·종점 모두 없음
    let cs = [cam(long.offset(2000, 6), limit: 80, hw: true, start: true)]
    let r = run(Drive(road: long, speed: constant(80), startS: 1200, endS: 6000), ListSource(cs))
    let sec = r.filter { isSection($0.out.card) }
    check("22 길이·종점 없음 → 남은 거리 '--'", !sec.isEmpty && sec.allSatisfy { meters($0.out.card) == nil },
          "구간 \(sec.count)초, 거리 표시 없음")
    snap("구간 길이 모름", sec.dropFirst(60).first)
}
do {   // 23 차 연결 없이 시작 + 속도 모름 표시
    let c = cam(straight.offset(1500, 6), limit: 60)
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

// ───────── 실제 구간단속 자료로: 시점→종점 직선 주행 ─────────
if CommandLine.arguments.count > 1, let data = FileManager.default.contents(atPath: CommandLine.arguments[1]), data.count > 8 {
    let n = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
    var all: [GuideCamera] = []
    let rec = data.prefix(4) == Data("CAM3".utf8) ? 24 : 20
    print("카메라 자료 \(String(data: data.prefix(4), encoding: .ascii) ?? "?") \(n)곳")
    for i in 0..<n {
        let o = 8 + i * rec
        all.append(data.withUnsafeBytes { p in
            let fl = p.loadUnaligned(fromByteOffset: o + 9, as: UInt8.self)
            return GuideCamera(lat: Double(p.loadUnaligned(fromByteOffset: o, as: Int32.self)) / 1e6,
                               lon: Double(p.loadUnaligned(fromByteOffset: o + 4, as: Int32.self)) / 1e6,
                               limit: Int(p.loadUnaligned(fromByteOffset: o + 8, as: UInt8.self)), highway: fl & 1 != 0,
                               sectionStart: fl & 2 != 0, sectionEnd: fl & 4 != 0,
                               length: Double(p.loadUnaligned(fromByteOffset: o + 10, as: UInt16.self)),
                               endLat: Double(p.loadUnaligned(fromByteOffset: o + 12, as: Int32.self)) / 1e6,
                               endLon: Double(p.loadUnaligned(fromByteOffset: o + 16, as: Int32.self)) / 1e6,
                               bearing: rec == 24 ? { let b = p.loadUnaligned(fromByteOffset: o + 20, as: UInt16.self); return b == 0xFFFF ? nil : Double(b) }() : nil,
                               oneway: fl & 16 != 0, grade: fl & 32 != 0, zone: fl & 64 != 0)
        })
    }
    let src = ListSource(all)
    // 위도로 빠르게 찾기
    final class Grid: GuideCameraSource {
        var cells: [Int: [GuideCamera]] = [:]
        init(_ cs: [GuideCamera]) { for c in cs { cells[Self.key(c.lat, c.lon), default: []].append(c) } }
        static func key(_ a: Double, _ o: Double) -> Int { Int(floor(a * 100)) * 100_000 + Int(floor(o * 100)) }
        func cameras(lat: Double, lon: Double, radius: Double) -> [GuideCamera] {
            var out: [GuideCamera] = []
            for dy in -1...1 { for dx in -1...1 {
                out += cells[Self.key(lat + Double(dy) * 0.01, lon + Double(dx) * 0.01)]?.filter { SpeedGuide.dist(lat, lon, $0.lat, $0.lon) <= radius } ?? []
            } }
            return out
        }
    }
    _ = src
    let grid = Grid(all)
    let starts = all.filter { $0.sectionStart && $0.endLat != 0 }
    var entered = 0, exited = 0, remOK = 0, total = 0
    var failures: [String] = []
    for s in starts {
        total += 1
        // 시점 800m 앞에서 종점 300m 뒤까지 직선으로 100km/h(또는 제한-5)
        let d = SpeedGuide.dist(s.lat, s.lon, s.endLat, s.endLon)
        let mxs = 111_320 * cos(s.lat * .pi / 180)
        let ux = (s.endLon - s.lon) * mxs / d, uy = (s.endLat - s.lat) * 110_540 / d
        let course = atan2(ux, uy) * 180 / .pi
        let g = SpeedGuide(source: grid)
        var lg: [String] = []
        g.log = { lg.append("      " + $0) }
        let v = Double(max(30, s.limit - 5))
        var t = 0.0, inSec = false, sawSec = false, endedNear = false, remGood = true
        var pos = -800.0
        var prevM: Double? = nil
        while pos < d + 300 {
            t += 1; pos += v / 3.6
            // 시점까지는 카메라가 놓인 도로 방향으로 다가가고, 시점부터 종점까지는 직선
            var ax = ux, ay = uy, crs = course
            if pos < 0, let b0 = s.bearing {
                var b = b0
                if !s.oneway { var dd = abs(b - course).truncatingRemainder(dividingBy: 360); if dd > 180 { dd = 360 - dd }; if dd > 90 { b = (b + 180).truncatingRemainder(dividingBy: 360) } }
                ax = sin(b * .pi / 180); ay = cos(b * .pi / 180); crs = b
            }
            let la = s.lat + ay * pos / 110_540, lo = s.lon + ax * pos / mxs
            let o = g.update(t: t, lat: la, lon: lo, accuracy: 6, course: crs, speed: v)
            let now = isSection(o.card)
            if now { sawSec = true; if let m = meters(o.card), pos > 0, abs(m - (s.length - pos)) > max(150, 0.06 * s.length) && abs(m - (d - pos)) > 150 { remGood = false } }
            if inSec && !now { endedNear = abs(pos - d) < 250 }
            if inSec && now, let pm = prevM, pm < 300, (meters(o.card) ?? 1e9) > pm + 500 { endedNear = abs(pos - d) < 250 }   // 이어지는 다음 구간
            prevM = now ? meters(o.card) : nil
            inSec = now
        }
        let near = grid.cameras(lat: s.lat, lon: s.lon, radius: 700).map { c in "        주변 \(Int(SpeedGuide.dist(s.lat, s.lon, c.lat, c.lon)))m 제한\(c.limit) \(c.sectionStart ? "시" : "")\(c.sectionEnd ? "종" : "")" }.joined(separator: "\n")
        let info = "구간 길이 \(Int(s.length)) 직선 \(Int(d))\n" + lg.joined(separator: "\n")
        if sawSec { entered += 1 } else if failures.count < 14 { failures.append("구간 시작 못 함 \(s.lat),\(s.lon) 제한 \(s.limit) " + info + "\n" + near) }
        if endedNear { exited += 1 } else if sawSec && failures.count < 14 { failures.append("종점 근처에서 안 끝남 \(s.lat),\(s.lon) " + info) }
        if remGood && sawSec { remOK += 1 }
    }
    check("실제 자료: 짝지어진 구간 \(total)곳 직선 주행", total > 0 && Double(entered) / Double(total) > 0.97 && Double(exited) / Double(total) > 0.9,
          "구간 시작 \(entered)/\(total), 종점에서 끝 \(exited)/\(total), 남은 거리 정상 \(remOK)/\(total)")
    for f in failures { print("   · " + f) }

    // ───────── 실제 주행 기록 다시 돌리기 (sim/replays/*.csv) ─────────
    // 기록의 위치·방향·속도를 1초마다 엔진에 그대로 넣고, 카드가 바뀌는 순간과 경로 가까이 지나간 카메라마다 카드가 떴는지 봄
    let rdir = "sim/replays"
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: rdir)) ?? []).sorted() where name.hasSuffix(".csv") {
        let text = (try? String(contentsOfFile: rdir + "/" + name, encoding: .utf8)) ?? ""
        let g = SpeedGuide(source: grid)
        var lg: [String] = []
        g.log = { lg.append($0) }
        var lastCard = "-"
        var fixes: [(t: Double, lat: Double, lon: Double, card: String)] = []
        var states: [String] = []     // fixes와 같은 순서: 그때 엔진 상태 (안 뜬 카메라 원인 보기)
        print("\n[다시 돌리기] \(name)")
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 6, let t = Double(f[0]) else { continue }
            let la = Double(f[1]), lo = Double(f[2]), acc = Double(f[3]), c = Double(f[4]), v = Double(f[5])
            lg.removeAll()
            let o = g.update(t: t, lat: la, lon: lo, accuracy: acc, course: c, speed: v)
            var card = "-"
            switch o.card {
            case .spot(let l, let m, _): card = "일반\(l)"; if card != lastCard { print(String(format: "  %@ 카드 %@ %.0fm 앞 (속도 %@)%@", hms(t), card, m, v.map { String(Int($0)) } ?? "-", o.speeding ? " 과속" : "")) }
            case .section(let l, _, _): card = "구간\(l)"; if card != lastCard { print("  \(hms(t)) 카드 \(card)") }
            case .none: if lastCard != "-" { print("  \(hms(t)) 카드 사라짐") }
            }
            for e in lg { print("      · " + e) }
            lastCard = card
            if let la, let lo { fixes.append((t, la, lo, card)); states.append(hms(t) + " " + g.debugState(t: t)) }
        }
        // 경로에서 30m 안으로 지나간 카메라 (그보다 먼 건 옆길 카메라일 수 있음) → 그 전 40초 안에 같은 제한속도 카드가 떴는지
        var passed: [String: (d: Double, k: Int, cam: GuideCamera)] = [:]
        for (k, p) in fixes.enumerated() {
            for cam in grid.cameras(lat: p.lat, lon: p.lon, radius: 30) {
                let key = SpeedGuide.key(cam)
                let d = SpeedGuide.dist(p.lat, p.lon, cam.lat, cam.lon)
                if passed[key] == nil || d < passed[key]!.d { passed[key] = (d, k, cam) }
            }
        }
        var hit = 0, opposite = 0
        for (_, p) in passed.sorted(by: { $0.value.k < $1.value.k }) {
            let k = p.k
            // 지날 때 진행 방향(앞뒤 위치로 계산)이 카메라가 찍는 방향과 다르면 반대편 차로 카메라 → 안 뜨는 게 맞음
            let f0 = fixes[max(0, k - 4)], f1 = fixes[min(fixes.count - 1, k + 4)]
            if SpeedGuide.dist(f0.lat, f0.lon, f1.lat, f1.lon) > 15 {
                let h = SpeedGuide.bearing(f0.lat, f0.lon, f1.lat, f1.lon)
                if !p.cam.headingFits(h) {
                    opposite += 1
                    print(String(format: "  지나간 카메라 %@ 제한%d 최근접 %.0fm → 반대 방향 카메라 (카메라 %.0f°, 차 %.0f°) 안 뜨는 게 맞음", hms(fixes[k].t), p.cam.limit, p.d, p.cam.bearing ?? -1, h))
                    continue
                }
            }
            let window = fixes[max(0, k - 40)...min(fixes.count - 1, k + 2)]
            let ok = window.contains { $0.card == "일반\(p.cam.limit)" || $0.card == "구간\(p.cam.limit)" }
            // 카메라 바로 앞(60m 안)에서 출발·진입한 경우는 띄울 거리가 없음 → 판정에서 뺌
            var run = 0.0
            for j in max(0, k - 20)..<k { run += SpeedGuide.dist(fixes[j].lat, fixes[j].lon, fixes[j + 1].lat, fixes[j + 1].lon) }
            // 구간 종점 카메라를 시점 없이 지난 경우(옆길·중간 진입)는 안 뜨는 게 맞음
            if !ok && p.cam.sectionEnd && !window.contains(where: { $0.card.hasPrefix("구간") }) {
                print(String(format: "  지나간 카메라 %@ 제한%d 최근접 %.0fm → 구간 종점만 지남 (시점 안 지남, 안 뜨는 게 맞음)", hms(fixes[k].t), p.cam.limit, p.d)); opposite += 1; continue
            }
            if !ok && run < 60 { print(String(format: "  지나간 카메라 %@ 제한%d 최근접 %.0fm → 카메라 %.0fm 앞에서 출발 (판정 제외)", hms(fixes[k].t), p.cam.limit, p.d, run)); opposite += 1; continue }
            if ok { hit += 1 }
            print(String(format: "  지나간 카메라 %@ 제한%d 최근접 %.0fm → %@", hms(fixes[k].t), p.cam.limit, p.d, ok ? "카드 뜸" : "카드 안 뜸"))
            if !ok { for j in stride(from: max(0, k - 24), through: k, by: 3) { print("        " + states[j]) } }
            else if var first = window.firstIndex(where: { $0.card == "일반\(p.cam.limit)" || $0.card == "구간\(p.cam.limit)" }) {
                while first > 0 && fixes[first - 1].card == fixes[first].card { first -= 1 }   // 카드가 처음 뜬 곳까지
                // 카드가 뜬 시점의 남은 거리(경로 기준 대략) — 늦게 뜬 것 찾기
                var dsum = 0.0
                for j in first..<k { dsum += SpeedGuide.dist(fixes[j].lat, fixes[j].lon, fixes[j + 1].lat, fixes[j + 1].lon) }
                if dsum < 200 { print(String(format: "        늦게 뜸: 카드 %@ 카메라까지 약 %.0fm", hms(fixes[first].t), dsum)); for j in stride(from: max(0, first - 12), through: first, by: 2) { print("        " + states[j]) } }
            }
        }
        check("다시 돌리기 \(name): 지나간 카메라 카드", hit == passed.count - opposite, "\(hit)/\(passed.count - opposite) (반대 방향·바로 앞 출발 \(opposite)곳 제외)")
    }

}

print("\n결과: \(results.filter { $0.1 }.count)/\(results.count) 통과")
let json = try! JSONSerialization.data(withJSONObject: snapshots, options: [.prettyPrinted])
FileManager.default.createFile(atPath: "snapshots.json", contents: json)
print("SNAPSHOTS " + String(data: try! JSONSerialization.data(withJSONObject: snapshots), encoding: .utf8)!)
