import SwiftUI

// 왕눈이 화면 (v1.0.9, v1.0.17 새로 만듦) — 설계와 상황별 동작 목록은 docs/face.md
// 구조: 차 상태(FaceInput) → 상황(Mood) 고르기 → 그 상황의 동작(Clip) 중 무작위 하나 → 매 장면 얼굴 모양(Pose)을 그림
// v1.0.17: 상황 색은 눈 둘레가 아니라 화면 테두리(Mood.border)로만 냄
// v1.0.19: XiaoMu 로봇 얼굴처럼 다시 눈·눈동자 중심. 큰 흰 눈, 큰 검은 눈동자에 반짝이 점 셋, 손 없음,
//          입은 꼭 필요할 때만(평소 안 보임), 눈썹은 가끔, 어울리는 소품(커피·헤드폰·음표·돋보기 등)은 떠다니며 씀

/// 화면 페이지: 왼쪽 왕눈이 · 오른쪽 링
enum Page { case face, ring }

// MARK: 얼굴 모양

/// 눈 하나. 크기·위치는 눈 지름(D) 비율
struct Eye {
    var dx: CGFloat = 0, dy: CGFloat = 0     // 기본 자리에서 움직임
    var w: CGFloat = 1, h: CGFloat = 1       // 크기 배율
    var top: CGFloat = 0, bot: CGFloat = 0   // 위·아래 눈꺼풀이 덮은 정도 0~1
    var tilt: CGFloat = 0                    // 위 눈꺼풀 기울기: + 안쪽이 내려감(화남), − 안쪽이 올라감(슬픔)
    var smile: CGFloat = 0                   // 웃는 눈: 흰 눈 아래가 둥글게 파여 눈 전체가 반달(∩) 모양이 됨 0~1 (v1.0.19)
    var px: CGFloat = 0, py: CGFloat = 0     // 눈동자 위치 −1~1
    var ps: CGFloat = 1                      // 눈동자 크기 배율
    var arc: CGFloat = 0                     // 감은 웃음 눈 (∩ 선) 0~1 (v1.0.17)
    var sq: CGFloat = 0                      // 질끈 감은 눈 (> < 선) 0~1
    var brow: CGFloat = 0                    // 눈썹 보임 0~1
    var bt: CGFloat = 0                      // 눈썹 기울기: + 안쪽이 내려감(화남), − 안쪽이 올라감(걱정)
    var by: CGFloat = 0                      // 눈썹 올라감

    static func mix(_ a: Eye, _ b: Eye, _ t: CGFloat) -> Eye {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return Eye(dx: m(a.dx, b.dx), dy: m(a.dy, b.dy), w: m(a.w, b.w), h: m(a.h, b.h),
                   top: m(a.top, b.top), bot: m(a.bot, b.bot), tilt: m(a.tilt, b.tilt), smile: m(a.smile, b.smile),
                   px: m(a.px, b.px), py: m(a.py, b.py), ps: m(a.ps, b.ps), arc: m(a.arc, b.arc), sq: m(a.sq, b.sq),
                   brow: m(a.brow, b.brow), bt: m(a.bt, b.bt), by: m(a.by, b.by))
    }
}

/// 입 (v1.0.17). 크기·위치는 눈 지름(D) 비율. v1.0.19: 평소엔 안 보이고(a 0) mouth()·oh() 등을 쓴 장면에서만 나옴
struct Mouth {
    var a: CGFloat = 0                       // 보임 0~1
    var w: CGFloat = 1                       // 너비 배율
    var curve: CGFloat = 0.35                // + 웃음, − 시무룩
    var open: CGFloat = 0                    // 벌림
    var round: CGFloat = 0                   // 둥근 입(오)
    var teeth: CGFloat = 0, tongue: CGFloat = 0, wave: CGFloat = 0
    var x: CGFloat = 0, y: CGFloat = 0

    static func mix(_ a: Mouth, _ b: Mouth, _ t: CGFloat) -> Mouth {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return Mouth(a: m(a.a, b.a), w: m(a.w, b.w), curve: m(a.curve, b.curve), open: m(a.open, b.open), round: m(a.round, b.round),
                     teeth: m(a.teeth, b.teeth), tongue: m(a.tongue, b.tongue), wave: m(a.wave, b.wave), x: m(a.x, b.x), y: m(a.y, b.y))
    }
}

/// 얼굴 전체
struct Pose {
    var l = Eye(), r = Eye()
    var x: CGFloat = 0, y: CGFloat = 0       // 얼굴 전체 이동 (−1~1)
    var rot: CGFloat = 0                     // 얼굴 기울기(도, + 시계 방향)
    var gap: CGFloat = 1                     // 두 눈 사이 배율
    var m = Mouth()
    var cheek: CGFloat = 0                   // 볼 빨개짐

    static func mix(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return Pose(l: Eye.mix(a.l, b.l, t), r: Eye.mix(a.r, b.r, t), x: m(a.x, b.x), y: m(a.y, b.y),
                    rot: m(a.rot, b.rot), gap: m(a.gap, b.gap), m: Mouth.mix(a.m, b.m, t), cheek: m(a.cheek, b.cheek))
    }

    /// 좌우 뒤집기 (같은 동작을 반대 방향으로 써서 덜 반복돼 보이게)
    var mirrored: Pose {
        var p = self
        var nl = r, nr = l
        nl.dx = -nl.dx; nr.dx = -nr.dx; nl.px = -nl.px; nr.px = -nr.px
        p.l = nl; p.r = nr; p.x = -x; p.rot = -rot
        p.m.x = -m.x
        return p
    }

    // 동작 만들기용 짧은 말 — 눈
    func look(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = eyes(x, y); p.x = x * 0.22; p.y = y * 0.18; return p }
    func eyes(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = self; p.l.px = x; p.r.px = x; p.l.py = y; p.r.py = y; return p }
    func at(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = self; p.x = x; p.y = y; return p }
    /// 지금 자리에서 조금 더 움직임 (back 같은 자세를 유지한 채 통통 튈 때)
    func nudge(_ x: CGFloat, _ y: CGFloat) -> Pose { var p = self; p.x += x; p.y += y; return p }
    func lids(_ t: CGFloat, _ b: CGFloat = 0) -> Pose { var p = self; p.l.top = t; p.r.top = t; p.l.bot = b; p.r.bot = b; return p }
    func lidL(_ t: CGFloat) -> Pose { var p = self; p.l.top = t; return p }
    func lidR(_ t: CGFloat) -> Pose { var p = self; p.r.top = t; return p }
    func angry(_ a: CGFloat) -> Pose { var p = self; p.l.tilt = a; p.r.tilt = a; return p }
    func smile(_ s: CGFloat) -> Pose { var p = self; p.l.smile = s; p.r.smile = s; return p }
    func size(_ w: CGFloat, _ h: CGFloat) -> Pose { var p = self; p.l.w = w; p.r.w = w; p.l.h = h; p.r.h = h; return p }
    func big(_ s: CGFloat) -> Pose { size(s, s) }
    func pupil(_ s: CGFloat) -> Pose { var p = self; p.l.ps = s; p.r.ps = s; return p }
    func tilt(_ d: CGFloat) -> Pose { var p = self; p.rot = d; return p }
    func gap(_ g: CGFloat) -> Pose { var p = self; p.gap = g; return p }
    func arc(_ v: CGFloat) -> Pose { var p = self; p.l.arc = v; p.r.arc = v; return p }
    func sq(_ v: CGFloat) -> Pose { var p = self; p.l.sq = v; p.r.sq = v; return p }
    func brows(_ t: CGFloat, _ up: CGFloat = 0) -> Pose {
        var p = self; p.l.brow = 1; p.r.brow = 1; p.l.bt = t; p.r.bt = t; p.l.by = up; p.r.by = up; return p
    }
    func blush(_ v: CGFloat) -> Pose { var p = self; p.cheek = v; return p }
    func L(_ f: (inout Eye) -> Void) -> Pose { var p = self; f(&p.l); return p }
    func R(_ f: (inout Eye) -> Void) -> Pose { var p = self; f(&p.r); return p }
    /// 고개를 k쪽(−1 왼쪽, 1 오른쪽)으로 돌려 어깨 너머 뒤를 봄: 얼굴이 그쪽으로 가고 먼 눈이 작아짐 (후진)
    func back(_ k: CGFloat) -> Pose {
        var p = self
        p.x = 0.42 * k; p.rot = 9 * k; p.gap = 0.82
        p.l.px = k; p.r.px = k; p.l.py = -0.15; p.r.py = -0.15; p.l.dx = 0.06 * k; p.r.dx = 0.06 * k
        if k > 0 { p.r.w = 0.84; p.r.h = 0.92 } else { p.l.w = 0.84; p.l.h = 0.92 }
        p.m.x = 0.22 * k
        return p
    }

    // 입
    func mouth(_ curve: CGFloat, _ open: CGFloat = 0, w: CGFloat = 1) -> Pose {
        var p = self; p.m = Mouth(a: 1, w: w, curve: curve, open: open, x: m.x, y: m.y); return p
    }
    func oh(_ s: CGFloat) -> Pose { var p = mouth(0, s, w: 0.5); p.m.round = 1; return p }
    func grin(_ s: CGFloat = 1) -> Pose { var p = mouth(0.15, 0.45 * s, w: 1.15); p.m.teeth = 1; return p }
    func laugh(_ s: CGFloat = 1) -> Pose { var p = mouth(1, s, w: 1.1); p.m.tongue = 1; return p }
    func wavy(_ w: CGFloat = 1.1) -> Pose { var p = mouth(0, 0, w: w); p.m.wave = 1; return p }
    func tongue(_ v: CGFloat) -> Pose { var p = self; p.m.tongue = v; return p }
    func mouthAt(_ x: CGFloat, _ y: CGFloat) -> Pose { var p = self; p.m.x = x; p.m.y = y; return p }
}

/// 얼굴에 덧그리는 것 (떠다니는 것·쓰는 소품). 고정된 상황 아이콘은 안 씀 (v1.0.17)
struct FX: OptionSet {
    let rawValue: Int
    static let question = FX(rawValue: 1 << 0)    // 물음표
    static let exclaim = FX(rawValue: 1 << 1)     // 느낌표
    static let zzz = FX(rawValue: 1 << 2)         // 잠
    static let notes = FX(rawValue: 1 << 3)       // 음표
    static let sweat = FX(rawValue: 1 << 4)       // 땀방울
    static let sparkle = FX(rawValue: 1 << 5)     // 반짝이
    static let hearts = FX(rawValue: 1 << 6)
    static let shine = FX(rawValue: 1 << 7)       // 눈동자 안 반짝임
    static let roll = FX(rawValue: 1 << 8)        // 두 눈동자가 서로 다른 방향으로 빙글빙글
    static let dozeZ = FX(rawValue: 1 << 9)       // 눈이 거의 감겼을 때만 z가 떠오름 (하품)
    static let tears = FX(rawValue: 1 << 10)      // 눈물
    static let anger = FX(rawValue: 1 << 11)      // 화남 표시
    static let steam = FX(rawValue: 1 << 12)      // 머리 위 김
    static let snot = FX(rawValue: 1 << 13)       // 코 풍선
    static let starEye = FX(rawValue: 1 << 14)    // 별 눈동자
    static let spiral = FX(rawValue: 1 << 15)     // 빙글 눈동자
    static let cup = FX(rawValue: 1 << 16)        // 김 나는 컵
    static let shades = FX(rawValue: 1 << 17)     // 선글라스
    static let phones = FX(rawValue: 1 << 18)     // 헤드폰
    static let glass = FX(rawValue: 1 << 19)      // 돋보기
    static let moon = FX(rawValue: 1 << 20)       // 초승달 (잠) v1.0.19
    static let confetti = FX(rawValue: 1 << 21)   // 색종이 (신남·출발)
    static let clock = FX(rawValue: 1 << 22)      // 째깍이는 작은 시계 (기다림)
    static let wind = FX(rawValue: 1 << 23)       // 바람 줄기 (문 열림)
}

// MARK: 동작

/// 동작 하나: 시각(초)별 얼굴 모양. 사이는 부드럽게 이어짐
struct Clip {
    let name: String
    let keys: [(t: Double, p: Pose)]
    var loop = true
    var blink = true                 // 저절로 깜빡임
    var fx: FX = []
    var tint: Color?                 // 눈동자 색 (없으면 검정) — 표정의 일부
    var shake: CGFloat = 0           // 떨림
    var mirror = true                // 좌우 뒤집어 써도 됨
    var music = false                // 음악 재생 중에만

    init(_ name: String, _ k: [(Double, Pose)]) {
        self.name = name
        var keys = k.map { (t: $0.0, p: $0.1) }
        if keys.count == 1 { keys.append((t: 1, p: keys[0].p)) }
        // 되풀이 동작은 끝에서 처음 모양으로 부드럽게 돌아감
        if let last = keys.last, let first = keys.first, keys.count > 1 { keys.append((t: last.t + 0.8, p: first.p)) }
        self.keys = keys
    }

    var length: Double { keys.last?.t ?? 1 }

    func pose(_ t: Double) -> Pose {
        let T = loop ? t.truncatingRemainder(dividingBy: max(0.1, length)) : min(t, length)
        var i = 0
        while i < keys.count - 2 && keys[i + 1].t <= T { i += 1 }
        let a = keys[i], b = keys[i + 1]
        let u = b.t > a.t ? max(0, min(1, (T - a.t) / (b.t - a.t))) : 1
        return Pose.mix(a.p, b.p, CGFloat(u * u * (3 - 2 * u)))
    }

    // 꾸미기
    func once() -> Clip {
        var c = self
        // 한 번만 하는 동작은 마지막 '처음으로 돌아가기' 대신 마지막 모양에서 끝
        if c.loop, c.keys.count > 2 { c = Clip(name: name, keys: Array(keys.dropLast()), from: self) }
        c.loop = false
        return c
    }
    func noBlink() -> Clip { var c = self; c.blink = false; return c }
    func fx(_ f: FX) -> Clip { var c = self; c.fx.formUnion(f); return c }
    func tint(_ col: Color) -> Clip { var c = self; c.tint = col; return c }
    func shake(_ a: CGFloat) -> Clip { var c = self; c.shake = a; return c }
    func fixed() -> Clip { var c = self; c.mirror = false; return c }
    func needsMusic() -> Clip { var c = self; c.music = true; return c }

    private init(name: String, keys: [(t: Double, p: Pose)], from o: Clip) {
        self.name = name; self.keys = keys
        loop = o.loop; blink = o.blink; fx = o.fx; tint = o.tint; shake = o.shake; mirror = o.mirror; music = o.music
    }
}

// MARK: 상황

/// 지금 차 상태 (왕눈이가 매 장면 읽음)
struct FaceInput {
    var gear = ""
    var kmh = 0.0
    var fsd = false, hazard = false
    var blind = 0                // −1 왼쪽 1 오른쪽 2 양쪽
    var turn = 0
    var camera = false, speeding = false
    var over = 0.0               // 제한속도보다 빠른 만큼(km/h)
    var door: Int?               // 주차 중 열린 곳 비트(v1.0.14, 여러 곳 함께): 0 운전석 1 조수석 2 운전석 뒤 3 조수석 뒤 4 프렁크 5 트렁크
    var locked: Bool?
    var asleep = false
    var connected = false
    var belt: Bool?
    var highBeam = false
    var music = false
    var steer = 0.0
    // v1.0.15: TITA에서 찾아 이음 (docs/tita-protocol.md 2장)
    var attention = false        // 전방 주시 경고 (신호 뒤 6초)
    var charging = false         // 충전 중 (TITA 충전 상태 3)
    var leftInset: CGFloat = 0   // 왼쪽에 과속 카드가 나와 있으면 그만큼 얼굴을 오른쪽으로
}

extension FaceInput {
    init(_ s: CarStore, leftInset: CGFloat) {
        gear = s.gear
        kmh = s.speedKmh ?? 0
        fsd = s.fsd; hazard = s.hazard; blind = s.blind; turn = s.turn
        camera = s.guide != .none; speeding = s.speeding
        switch s.guide {
        case .spot(let l, _, _): over = kmh - Double(l)
        case .section(let l, _, _): over = kmh - Double(l)
        case .none: over = 0
        }
        if gear == "P" || gear.isEmpty {
            var m = 0
            for k in 0..<4 where s.isOpen(s.doors[k]) { m |= 1 << k }
            if s.isOpen(s.frunk) { m |= 16 }
            if s.isOpen(s.trunk) { m |= 32 }
            if m != 0 { door = m }
        }
        locked = s.locked
        asleep = s.carAsleep == true
        connected = s.link == .connected || s.titaLink == .live
        belt = s.belt
        highBeam = s.highBeam
        music = s.mediaPlaying
        steer = s.steerDeg
        attention = s.attention
        charging = s.charging
        self.leftInset = leftInset
    }
}

/// 상황 (위에 있을수록 먼저)
enum Mood: Equatable {
    case blindTurn(Int), blind(Int), attention, speeding(Bool), hazard, camera, turn(Int), belt(Int)
    case reverse, waiting, fsd, drive, neutral, door(Int), charging, asleep, parked, lost

    /// 이벤트 동작(출발·FSD 켬 등)을 끼워도 되는 느긋한 상황
    var calm: Bool {
        switch self {
        case .reverse, .waiting, .fsd, .drive, .neutral, .door, .parked, .charging, .asleep: return true
        default: return false
        }
    }
    /// 달리는 중 (속도선·핸들 기울기)
    var driving: Bool {
        switch self {
        case .fsd, .drive, .turn, .camera, .speeding, .belt, .blind, .blindTurn, .attention: return true
        default: return false
        }
    }
    var warning: Bool {
        switch self {
        case .blindTurn, .blind, .attention, .speeding, .hazard: return true
        default: return false
        }
    }

    static func of(_ i: FaceInput, waiting: Bool) -> Mood {
        if !i.connected { return .lost }
        let moving = i.gear == "D" || i.gear == "R" || i.gear == "N" || i.kmh > 3
        if i.blind != 0 {
            if i.turn != 0 && (i.blind == 2 || i.turn == i.blind) { return .blindTurn(i.turn) }
            return .blind(i.blind == 2 ? 0 : i.blind)
        }
        if i.attention { return .attention }
        if i.speeding { return .speeding(i.over >= 10) }
        if i.hazard { return .hazard }
        if i.camera { return .camera }
        if i.turn != 0 && moving { return .turn(i.turn) }
        // 벨트: TITA 값은 '누군가 안 맴' 한 비트라 자리를 모름 → 0 (자리 비트가 생기면 1 운전석 2 조수석 4 뒷자리)
        // v1.0.20: 예전엔 5km/h 넘을 때만 → 신호 대기·출발 전(D, 0km/h)에 풀어도 안 나왔음. 이제 P가 아니면(D·R·N 또는 움직임) 바로 보임
        if i.belt == false && moving { return .belt(0) }
        switch i.gear {
        case "R": return .reverse
        case "D": return waiting ? .waiting : (i.fsd ? .fsd : .drive)
        case "N": return .neutral
        default:
            if let d = i.door { return .door(d) }
            if i.charging { return .charging }
            if i.locked == true || i.asleep { return .asleep }
            return .parked
        }
    }

    /// 화면 테두리 (v1.0.17): 색으로 상황 종류, 변으로 방향, 깜빡임 빠르기로 급한 정도.
    /// 파랑 FSD, 노랑 주의, 빨강 경고, 초록 충전. 방향이 없으면 전체(네 변 모두), 있으면 그 변들만.
    /// 문·벨트 자리: 운전석 왼쪽, 조수석 오른쪽, 뒤쪽 아래, 프렁크 위. docs/face.md '테두리' 표와 같음
    var border: Border? {
        let y = FaceLibrary.yellow, r = FaceLibrary.red
        func side(_ s: Int) -> Border.Sides { s == 0 ? [.left, .right] : (s < 0 ? .left : .right) }
        switch self {
        case .fsd: return Border(sides: .all, color: FaceLibrary.blue, period: 4, blink: false, low: 0.3, high: 0.65)
        case .charging: return Border(sides: .all, color: FaceLibrary.green, period: 3, blink: false, low: 0.3, high: 0.7)
        case .camera: return Border(sides: .all, color: y, period: 2, blink: false, low: 0.3, high: 0.75)
        case .speeding(let strong):
            return strong ? Border(sides: .all, color: r, period: 0.5, blink: true, low: 0.15, high: 1)
                          : Border(sides: .all, color: r, period: 1.6, blink: false, low: 0.3, high: 0.75)
        case .hazard: return Border(sides: .all, color: r, period: 0.74, blink: true, low: 0, high: 0.9)
        case .turn(let s): return Border(sides: side(s), color: y, period: 0.74, blink: true, low: 0, high: 0.9)
        case .blind(let s): return Border(sides: side(s), color: r, period: 0.5, blink: true, low: 0.2, high: 0.95)
        case .blindTurn(let s): return Border(sides: side(s), color: r, period: 0.3, blink: true, low: 0.2, high: 1)
        case .attention: return Border(sides: .top, color: y, period: 0.5, blink: true, low: 0.15, high: 1)
        case .reverse: return Border(sides: .bottom, color: r, period: 1.4, blink: false, low: 0.35, high: 0.85)
        case .belt(let s):
            var b: Border.Sides = []
            if s & 1 != 0 { b.insert(.left) }
            if s & 2 != 0 { b.insert(.right) }
            if s & 4 != 0 { b.insert(.bottom) }
            return Border(sides: s == 0 ? .all : b, color: y, period: 1, blink: true, low: 0.2, high: 0.9)
        case .door(let m):
            var b: Border.Sides = []
            if m & 1 != 0 { b.insert(.left) }
            if m & 2 != 0 { b.insert(.right) }
            if m & 16 != 0 { b.insert(.top) }
            if m & (4 | 8 | 32) != 0 { b.insert(.bottom) }
            return Border(sides: b, color: y, period: 2.2, blink: false, low: 0.35, high: 0.8)
        default: return nil
        }
    }
}

/// 화면 테두리 빛: 두께는 늘 같고 밝기만 바뀜
struct Border {
    struct Sides: OptionSet {
        let rawValue: Int
        static let left = Sides(rawValue: 1), right = Sides(rawValue: 2), top = Sides(rawValue: 4), bottom = Sides(rawValue: 8)
        static let all: Sides = [.left, .right, .top, .bottom]
    }
    var sides: Sides
    var color: Color
    var period: Double          // 한 번 밝아졌다 어두워지는 데 걸리는 초 (짧을수록 급함)
    var blink: Bool             // true 깜빡임(켜짐·꺼짐이 또렷), false 숨쉬듯 부드럽게
    var low: Double, high: Double

    func level(_ now: Double) -> Double {
        let u = now.truncatingRemainder(dividingBy: period) / period
        var v = 0.5 - 0.5 * cos(2 * .pi * u)
        if blink { v = min(1, max(0, (v - 0.25) / 0.5)); v = v * v * (3 - 2 * v) }
        return low + (high - low) * v
    }
}

/// 한 번만 하는 반응
enum FaceEvent { case depart, fsdOn, fsdOff, relief, dazzle, chargeOn, chargeOff }

// MARK: 고르고 이어 붙이기

final class FaceDirector {
    static let shared = FaceDirector()

    struct Frame {
        var pose: Pose
        var clip: Clip
        var t: Double              // 동작 안 시각
        var blink: CGFloat         // 0~1 감김
        var mood: Mood
        var inset: CGFloat
    }

    private struct Run { var clip: Clip; var start: Date; var speed: Double; var mirror: Bool }
    private var run: Run?
    private var mood: Mood?
    private var swapAt = Date.distantPast
    private var recent: [String] = []
    private var from: Pose?
    private var fromAt = Date.distantPast
    private var fade = 0.35
    private var pending: (FaceEvent, Date)?
    private var prev: FaceInput?
    private var stoppedSince: Date?
    private var blinkAt = Date().addingTimeInterval(2)
    private var lastPose = Pose()
    private var inset: CGFloat = 0
    private var lastNow = Date()

    /// 기어가 바뀐 순간 (페이지가 바뀌는 중이라 화면이 아직 없을 수 있어 따로 받음)
    func noteGear(from old: String, to new: String) {
        if new == "D" && old == "P" { pending = (.depart, Date()) }
    }

    func frame(_ now: Date, _ i: FaceInput) -> Frame {
        let gapSec = now.timeIntervalSince(lastNow)
        let dt = min(0.1, max(0, gapSec))
        lastNow = now
        // 링 화면에 있다 돌아오면 그사이 바뀐 것은 반응하지 않음 (돌아오자마자 엉뚱한 반응 방지)
        if gapSec > 1 { prev = nil }
        // 신호 대기: D에서 1초 넘게 멈춤 (v1.0.16, TITA에 신호등 신호가 없어 멈춘 시간으로 봄)
        if i.gear == "D" && i.kmh < 1 { if stoppedSince == nil { stoppedSince = now } } else { stoppedSince = nil }
        let waiting = stoppedSince.map { now.timeIntervalSince($0) > 1 } ?? false
        let m = Mood.of(i, waiting: waiting)

        if let p = prev {
            if !p.fsd && i.fsd { pending = (.fsdOn, now) }
            else if p.fsd && !i.fsd && i.gear == "D" { pending = (.fsdOff, now) }
            if (p.camera && !i.camera && !i.speeding) || (p.speeding && !i.speeding) { pending = (.relief, now) }
            if !p.highBeam && i.highBeam { pending = (.dazzle, now) }
            if !p.charging && i.charging { pending = (.chargeOn, now) }
            else if p.charging && !i.charging { pending = (.chargeOff, now) }
        }
        prev = i
        if let pd = pending, now.timeIntervalSince(pd.1) > 4 { pending = nil }   // 오래된 반응은 버림

        if m != mood {
            mood = m
            recent.removeAll()
            if !playPending(now, i, m) { start(pick(m, i), now, m) }
        } else if let r = run {
            let t = now.timeIntervalSince(r.start) * r.speed
            if !r.clip.loop && t >= r.clip.length + 0.6 {
                if !playPending(now, i, m) { start(pick(m, i), now, m) }
            } else if r.clip.loop {
                if playPending(now, i, m) {
                } else if now >= swapAt {
                    let all = FaceLibrary.clips(m, music: i.music)
                    if all.count > 1 { start(pick(m, i), now, m) } else { swapAt = now.addingTimeInterval(10) }
                }
            }
        } else {
            start(pick(m, i), now, m)
        }

        let r = run!
        let t = now.timeIntervalSince(r.start) * r.speed
        var p = r.clip.pose(t)
        if r.mirror { p = p.mirrored }
        if let f = from {
            let u = min(1, now.timeIntervalSince(fromAt) / fade)
            if u < 1 { p = Pose.mix(f, p, CGFloat(u * u * (3 - 2 * u))) } else { from = nil }
        }
        lastPose = p
        // 핸들 각도: 도는 쪽으로 얼굴이 살짝 기울고 그쪽을 봄 (−364~364도, 음수 = 오른쪽)
        if m.driving && i.kmh > 3 {
            let s = CGFloat(max(-1, min(1, -i.steer / 180)))
            p.rot += s * 9
            p.x += s * 0.12
        }
        if r.clip.shake > 0 {
            let k = now.timeIntervalSinceReferenceDate
            p.x += r.clip.shake * CGFloat(sin(k * 47))
            p.y += r.clip.shake * 0.6 * CGFloat(sin(k * 61))
        }
        // 카드가 나오고 들어갈 때 얼굴도 부드럽게 비켜남
        inset += (i.leftInset - inset) * CGFloat(min(1, dt * 6))

        return Frame(pose: p, clip: r.clip, t: t, blink: blink(now, r.clip.blink), mood: m, inset: inset)
    }

    private func playPending(_ now: Date, _ i: FaceInput, _ m: Mood) -> Bool {
        guard let pd = pending, m.calm else { return false }
        pending = nil
        let e = pd.0
        let list = FaceLibrary.event(e).filter { !recent.contains($0.name) }
        guard let c = list.randomElement() ?? FaceLibrary.event(e).first else { return false }
        start(c, now, m)
        return true
    }

    private func pick(_ m: Mood, _ i: FaceInput) -> Clip {
        let all = FaceLibrary.clips(m, music: i.music)
        let keep = m == .fsd ? 3 : 1                  // FSD는 최근 3개, 그 밖은 바로 앞 것만 다시 안 고름
        let fresh = all.filter { !recent.suffix(min(keep, max(0, all.count - 1))).contains($0.name) }
        return (fresh.randomElement() ?? all.randomElement()) ?? Clip("기본", [(0, Pose())])
    }

    private func start(_ c: Clip, _ now: Date, _ m: Mood) {
        from = run == nil ? nil : lastPose
        fromAt = now
        fade = m.warning ? 0.15 : 0.35
        // 같은 동작이라도 빠르기·방향을 조금씩 흔듦
        run = Run(clip: c, start: now, speed: Double.random(in: 0.88...1.12), mirror: c.mirror && Bool.random())
        recent.append(c.name)
        if recent.count > 6 { recent.removeFirst() }
        let span: ClosedRange<Double>
        switch m {
        case .fsd: span = 12...25
        case .drive: span = 10...18
        case .waiting, .parked, .neutral, .charging: span = 8...15
        case .asleep, .lost: span = 10...20
        default: span = 4...8
        }
        swapAt = now.addingTimeInterval(max(Double.random(in: span), c.length * 1.5))
    }

    /// 저절로 깜빡임: 2.2~5.5초마다, 가끔 두 번
    private func blink(_ now: Date, _ on: Bool) -> CGFloat {
        guard on else { return 0 }
        let d = now.timeIntervalSince(blinkAt)
        if d < 0 { return 0 }
        let len = 0.17
        if d >= len {
            blinkAt = now.addingTimeInterval(Double.random(in: 0...1) < 0.2 ? 0.12 : Double.random(in: 2.2...5.5))
            return 0
        }
        return CGFloat(sin(.pi * d / len))
    }
}

// MARK: 화면

struct FaceView: View {
    @EnvironmentObject var store: CarStore
    let leftInset: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
            Canvas { ctx, size in
                let inp = FaceInput(store, leftInset: leftInset)
                let f = FaceDirector.shared.frame(tl.date, inp)
                FaceDraw.draw(ctx, size: size, f: f, kmh: inp.kmh, now: tl.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("왕눈이 얼굴")
    }
}

enum FaceDraw {
    static let mint = Color(red: 0.42, green: 0.93, blue: 0.84)      // 소품 (헤드폰)
    static let eyeWhite = Color(red: 0.96, green: 0.95, blue: 0.92)  // 흰 눈 (v1.0.19, 살짝 따뜻한 흰색)
    static let lip = Color(red: 1.0, green: 0.74, blue: 0.82)        // 입술 (v1.0.18 연한 핑크)
    static let mouthIn = Color(red: 0.2, green: 0.07, blue: 0.11)
    static let pink = Color(red: 1.0, green: 0.45, blue: 0.62)
    static let tongue = Color(red: 1.0, green: 0.42, blue: 0.52)
    static let sky = Color(red: 0.45, green: 0.75, blue: 1.0)        // 땀·눈물
    static let gold = Color(red: 1.0, green: 0.85, blue: 0.35)
    /// 테두리 빛 두께 (v1.0.17: 예전 가장 넓을 때의 2/3쯤, 늘 같음)
    static let band: CGFloat = 56

    static func draw(_ ctx: GraphicsContext, size: CGSize, f: FaceDirector.Frame, kmh: Double, now: Double) {
        let W = size.width, H = size.height
        let D = min(H * 0.5, W * 0.235)                // 눈 지름 (v1.0.19: 손·큰 입이 빠져 다시 키우고 가운데로)
        let c = f.clip
        let p = f.pose

        if let b = f.mood.border { drawBorder(ctx, b, W: W, H: H, now: now) }

        // 속도선: 달릴 때 화면 양쪽에서 바깥으로 흘러감, 빠를수록 길고 진함
        if f.mood.driving && kmh > 15 {
            let k = min(1, kmh / 130)
            for n in 0..<14 {
                let seed = Double(n) * 12.9898
                let fy = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1)
                let y = H * CGFloat(0.06 + 0.88 * abs(fy))
                let ph = (now * (0.5 + 1.4 * k) + Double(n) * 0.37).truncatingRemainder(dividingBy: 1)
                let len = CGFloat(24 + 120 * k)
                let left = n % 2 == 0
                let x0 = left ? W * 0.26 * CGFloat(1 - ph) : W - W * 0.26 * CGFloat(1 - ph)
                var line = Path()
                line.move(to: CGPoint(x: x0, y: y))
                line.addLine(to: CGPoint(x: left ? x0 - len : x0 + len, y: y))
                ctx.stroke(line, with: .color(.white.opacity((0.05 + 0.22 * k) * sin(.pi * ph))), lineWidth: 2)
            }
        }

        // 얼굴 자리
        let cx = W / 2 + f.inset / 2 + p.x * W * 0.30
        let cy = H * 0.48 + p.y * H * 0.2
        var g = ctx
        g.translateBy(x: cx, y: cy)
        g.rotate(by: .degrees(Double(p.rot)))
        // 크기 변화를 동작 값보다 크게 보여 줌(v1.0.11). 커진 눈끼리 겹치지 않게 사이도 벌림
        // v1.0.19: XiaoMu처럼 두 눈 사이를 눈 너비의 반쯤 띄움
        let wmax = max(amp(p.l.w), amp(p.r.w))
        let sep = D * max(0.72 * p.gap, 0.5 * wmax + 0.18)

        var bottom: CGFloat = 0
        for left in [true, false] {
            var e = left ? p.l : p.r
            if f.blink > 0 { e.top = e.top + (1 - e.top) * f.blink * (1 - max(e.arc, e.sq)) }
            if c.fx.contains(.roll) {
                // 눈동자가 각자 다른 쪽으로 빙글
                let a = now * (left ? 4.2 : -3.4) + (left ? 0 : 2.2)
                e.px = 0.75 * CGFloat(cos(a)); e.py = 0.75 * CGFloat(sin(a))
            }
            let center = CGPoint(x: left ? -sep : sep, y: 0)
            bottom = max(bottom, drawEye(g, center: center, e: e, D: D, left: left, clip: c, now: now))
        }
        // 볼
        if p.cheek > 0.01 {
            for s in [CGFloat(-1), 1] {
                var b = g
                b.translateBy(x: s * (sep + D * 0.12), y: D * 0.5)
                b.scaleBy(x: 1, y: 0.6)
                let r = D * 0.2
                b.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                       with: .radialGradient(Gradient(colors: [pink.opacity(0.75 * Double(min(1, p.cheek))), pink.opacity(0)]),
                                             center: .zero, startRadius: 0, endRadius: r))
            }
        }
        drawMouth(g, p.m, D: D, eyeBottom: bottom, now: now)
        let shut = Double(max(0, min(1, (min(p.l.top, p.r.top) - 0.55) / 0.3)))   // 동작에서 두 눈이 감긴 정도
        drawFX(g, c: c, p: p, D: D, sep: sep, now: now, shut: shut)
    }

    /// 크기 배율을 실제보다 크게: 1에서 벗어난 만큼 2.2배 (0.6~1.34, v1.0.19: 커진 눈이 화면 밖으로 안 나가게)
    static func amp(_ v: CGFloat) -> CGFloat { max(0.6, min(1.34, 1 + (v - 1) * 2.2)) }

    // MARK: 테두리

    /// 정해진 변마다 가장자리에서 안쪽으로 옅어지는 띠. 두께는 그대로, 밝기만 깜빡임
    private static func drawBorder(_ ctx: GraphicsContext, _ b: Border, W: CGFloat, H: CGFloat, now: Double) {
        let a = b.level(now)
        guard a > 0.01 else { return }
        let stops: [Gradient.Stop] = [.init(color: b.color.opacity(a), location: 0), .init(color: b.color.opacity(a * 0.55), location: 0.25),
                                      .init(color: b.color.opacity(a * 0.15), location: 0.6), .init(color: b.color.opacity(0), location: 1)]
        let gr = Gradient(stops: stops)
        let w = band
        func strip(_ r: CGRect, _ from: CGPoint, _ to: CGPoint) {
            ctx.fill(Path(r), with: .linearGradient(gr, startPoint: from, endPoint: to))
        }
        if b.sides.contains(.left) { strip(CGRect(x: 0, y: 0, width: w, height: H), .zero, CGPoint(x: w, y: 0)) }
        if b.sides.contains(.right) { strip(CGRect(x: W - w, y: 0, width: w, height: H), CGPoint(x: W, y: 0), CGPoint(x: W - w, y: 0)) }
        if b.sides.contains(.top) { strip(CGRect(x: 0, y: 0, width: W, height: w), .zero, CGPoint(x: 0, y: w)) }
        if b.sides.contains(.bottom) { strip(CGRect(x: 0, y: H - w, width: W, height: w), CGPoint(x: 0, y: H), CGPoint(x: 0, y: H - w)) }
    }

    // MARK: 눈

    /// 눈 하나를 그리고, 입 자리를 정하려고 눈 아래 끝 y를 돌려줌.
    /// v1.0.19 XiaoMu 모양: 살짝 세로로 긴 흰 눈이 바깥으로 조금 기울고, 눈 너비의 반이 넘는 큰 검은 눈동자에 반짝이 점 셋
    private static func drawEye(_ ctx: GraphicsContext, center: CGPoint, e: Eye, D: CGFloat, left: Bool, clip c: Clip, now: Double) -> CGFloat {
        let w = D * amp(e.w), h = D * amp(e.h) * 1.06
        let cc = CGPoint(x: center.x + e.dx * D, y: center.y + e.dy * D)
        let rect = CGRect(x: cc.x - w / 2, y: cc.y - h / 2, width: w, height: h)
        let top = rect.minY + min(1, max(0, e.top)) * h
        let bot = rect.maxY - min(1, max(0, e.bot)) * h
        let tl = e.tilt * h * 0.5
        // 감기면 눈꺼풀이 내려온 모양 그대로 아래쪽 가는 조각만 남음 (다른 선으로 바꾸지 않음)
        let floorY = bot - h * 0.1
        let yL = min(left ? top - tl : top + tl, floorY)
        let yR = min(left ? top + tl : top - tl, floorY)
        let open = (bot - max(yL, yR)) / h      // 0.1 = 다 감김
        // 감은 웃음 눈·질끈 감은 눈으로 바뀔 때 (v1.0.19): 흰 눈이 흐려지지 않고 위아래로 납작해지며 감긴 뒤 선이 나타남
        let closing = min(1, max(e.arc, e.sq))
        let vis = max(0, 1 - closing / 0.55)
        let inward: CGFloat = left ? 1 : -1

        if vis > 0.01 {
            var lid = Path()
            lid.move(to: CGPoint(x: rect.minX - 8, y: yL))
            lid.addLine(to: CGPoint(x: rect.maxX + 8, y: yR))
            lid.addLine(to: CGPoint(x: rect.maxX + 8, y: bot))
            lid.addLine(to: CGPoint(x: rect.minX - 8, y: bot))
            lid.closeSubpath()
            // 흰 눈: 바깥쪽으로 6도 기운 타원
            let white = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
                .applying(CGAffineTransform(rotationAngle: -inward * 6 * .pi / 180).concatenating(CGAffineTransform(translationX: cc.x, y: cc.y)))
            ctx.drawLayer { g in
                g.translateBy(x: 0, y: cc.y)
                g.scaleBy(x: 1, y: max(0.02, vis))
                g.translateBy(x: 0, y: -cc.y)
                g.clip(to: lid)
                g.clip(to: white)
                let s = min(1, max(0, e.smile))
                if s > 0.01 {
                    // 웃는 눈 (v1.0.19): 눈 아래쪽을 둥글게 파서 흰 눈 전체가 반달(∩). 눈동자는 위로 올라감
                    let r = w * 0.62, y = cc.y + h * (1.15 - 0.55 * s)
                    g.clip(to: Path(ellipseIn: CGRect(x: cc.x - r, y: y - r, width: r * 2, height: r * 2)), options: .inverse)
                }
                g.fill(white, with: .color(eyeWhite))
                // 눈동자: 거의 감기면 흐려지며 사라짐
                let alpha = Double(min(1, max(0, (open - 0.14) / 0.16)))
                guard alpha > 0 else { return }
                let ps = max(0.35, min(1.45, 1 + (e.ps - 1) * 1.2))
                let pr = D * 0.27 * ps
                // 평소엔 살짝 안쪽 아래를 봄(XiaoMu처럼 나를 보는 눈), 끝까지 보면 눈 가장자리에 조금 걸림
                let tx = max(0, w / 2 - pr * 0.8 - D * 0.02), ty = max(0, h / 2 - pr * 0.8 - D * 0.02)
                let pc = CGPoint(x: cc.x + e.px * tx + inward * D * 0.03 * (1 - abs(e.px)),
                                 y: cc.y + e.py * ty + D * 0.03 * (1 - abs(e.py)) - s * h * 0.14)
                var pg = g
                pg.opacity = alpha
                if c.fx.contains(.starEye) {
                    pg.fill(star(pc, pr * 1.25, now), with: .color(gold))
                } else if c.fx.contains(.spiral) {
                    pg.stroke(spiral(pc, pr * 1.1, now * (left ? 5 : -5)), with: .color(c.tint ?? .black),
                              style: StrokeStyle(lineWidth: pr * 0.22, lineCap: .round))
                } else {
                    pg.fill(Path(ellipseIn: CGRect(x: pc.x - pr, y: pc.y - pr, width: pr * 2, height: pr * 2)), with: .color(c.tint ?? .black))
                    // 반짝이 점 셋: 위쪽 큰 점, 아래 양쪽 작은 점. shine이면 더 크고 반짝임(부탁하는 눈)
                    let big = c.fx.contains(.shine)
                    let tw = big ? 1 + 0.12 * CGFloat(sin(now * 5)) : 1
                    let dots: [(CGFloat, CGFloat, CGFloat)] = [(-0.06, -0.24, big ? 0.3 : 0.21), (-0.42, 0.18, big ? 0.17 : 0.12), (0.3, 0.3, big ? 0.14 : 0.1)]
                    for d in dots {
                        let r = pr * d.2 * tw
                        pg.fill(Path(ellipseIn: CGRect(x: pc.x + pr * d.0 - r, y: pc.y + pr * d.1 - r, width: r * 2, height: r * 2)), with: .color(.white))
                    }
                }
            }
        }
        let lw = D * 0.085
        let line = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
        if e.arc > 0.01 {
            // 감은 웃음 눈 ∩
            var a = Path()
            a.move(to: CGPoint(x: cc.x - w * 0.34, y: cc.y + h * 0.08))
            a.addQuadCurve(to: CGPoint(x: cc.x + w * 0.34, y: cc.y + h * 0.08), control: CGPoint(x: cc.x, y: cc.y - h * 0.36))
            ctx.stroke(a, with: .color(eyeWhite.opacity(Double(min(1, max(0, (e.arc - 0.35) / 0.45))))), style: line)
        }
        if e.sq > 0.01 {
            // 질끈 감은 눈: 안쪽을 가리키는 > <
            let k = inward
            var a = Path()
            a.move(to: CGPoint(x: cc.x - k * w * 0.26, y: cc.y - h * 0.24))
            a.addLine(to: CGPoint(x: cc.x + k * w * 0.22, y: cc.y))
            a.addLine(to: CGPoint(x: cc.x - k * w * 0.26, y: cc.y + h * 0.24))
            ctx.stroke(a, with: .color(eyeWhite.opacity(Double(min(1, max(0, (e.sq - 0.35) / 0.45))))), style: line)
        }
        if e.brow > 0.01 {
            let k = inward          // 안쪽 방향
            let bx = cc.x
            let by = rect.minY + min(1, max(0, e.top)) * h * 0.3 - D * 0.14 - e.by * D * 0.2
            let hw = w * 0.3, d = e.bt * D * 0.1
            var a = Path()
            a.move(to: CGPoint(x: bx - k * hw, y: by - d))
            a.addQuadCurve(to: CGPoint(x: bx + k * hw, y: by + d), control: CGPoint(x: bx, y: by - D * 0.05))
            ctx.stroke(a, with: .color(eyeWhite.opacity(Double(min(1, e.brow)))), style: StrokeStyle(lineWidth: D * 0.06, lineCap: .round))
        }
        return vis > 0.5 ? cc.y + h / 2 : cc.y + h * 0.2
    }

    private static func star(_ c: CGPoint, _ r: CGFloat, _ now: Double) -> Path {
        var p = Path()
        for i in 0..<10 {
            let a = -Double.pi / 2 + Double(i) * .pi / 5 + sin(now * 3) * 0.15
            let rr = i % 2 == 0 ? r : r * 0.45
            let q = CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    private static func spiral(_ c: CGPoint, _ r: CGFloat, _ rot: Double) -> Path {
        var p = Path()
        for i in 0...60 {
            let a = Double(i) / 60 * 4 * .pi, rr = r * CGFloat(i) / 60
            let q = CGPoint(x: c.x + rr * CGFloat(cos(a + rot)), y: c.y + rr * CGFloat(sin(a + rot)))
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }

    private static func heart(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x, y: y + s * 0.45))
        p.addCurve(to: CGPoint(x: x, y: y - s * 0.3), control1: CGPoint(x: x - s * 0.9, y: y - s * 0.15), control2: CGPoint(x: x - s * 0.45, y: y - s * 0.75))
        p.addCurve(to: CGPoint(x: x, y: y + s * 0.45), control1: CGPoint(x: x + s * 0.45, y: y - s * 0.75), control2: CGPoint(x: x + s * 0.9, y: y - s * 0.15))
        p.closeSubpath()
        return p
    }

    private static func drop(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x, y: y - s))
        p.addCurve(to: CGPoint(x: x + s * 0.6, y: y + s * 0.25), control1: CGPoint(x: x + s * 0.2, y: y - s * 0.5), control2: CGPoint(x: x + s * 0.65, y: y - s * 0.1))
        p.addCurve(to: CGPoint(x: x - s * 0.6, y: y + s * 0.25), control1: CGPoint(x: x + s * 0.55, y: y + s * 0.65), control2: CGPoint(x: x - s * 0.55, y: y + s * 0.65))
        p.addCurve(to: CGPoint(x: x, y: y - s), control1: CGPoint(x: x - s * 0.65, y: y - s * 0.1), control2: CGPoint(x: x - s * 0.2, y: y - s * 0.5))
        p.closeSubpath()
        return p
    }

    // MARK: 입

    /// 입 (v1.0.19): 두 눈 사이 아래에 작게. 평소엔 없고 하품·메롱·냠냠·휘파람처럼 꼭 필요할 때만 나옴
    private static func drawMouth(_ ctx: GraphicsContext, _ m: Mouth, D: CGFloat, eyeBottom: CGFloat, now: Double) {
        guard m.a > 0.01 else { return }
        let my = max(D * 0.44, eyeBottom - D * 0.1) + m.y * D
        let mx = m.x * D
        let hw = D * 0.16 * m.w
        let cy0 = my - m.curve * D * 0.05                                      // 입꼬리
        let ctl = my + m.curve * D * 0.07 * (1 - 0.5 * m.open) - m.round * m.open * D * 0.2
        let st = StrokeStyle(lineWidth: D * 0.045, lineCap: .round, lineJoin: .round)
        var outer = ctx
        outer.opacity = Double(min(1, m.a))
        outer.drawLayer { g in
            if m.open > 0.02 {
                let bctl = my + m.curve * D * 0.03 + m.open * D * 0.34
                var shape = Path()
                shape.move(to: CGPoint(x: mx - hw, y: cy0))
                shape.addQuadCurve(to: CGPoint(x: mx + hw, y: cy0), control: CGPoint(x: mx, y: ctl))
                shape.addQuadCurve(to: CGPoint(x: mx - hw, y: cy0), control: CGPoint(x: mx, y: bctl))
                shape.closeSubpath()
                g.fill(shape, with: .color(mouthIn))
                var inner = g
                inner.clip(to: shape)
                if m.tongue > 0.01 {
                    inner.fill(Path(ellipseIn: CGRect(x: mx - hw * 0.55, y: bctl * 0.5 + my * 0.5 - D * 0.015, width: hw * 1.1, height: (bctl - my) * 0.9 + D * 0.05)),
                               with: .color(tongue.opacity(Double(min(1, m.tongue)))))
                }
                if m.teeth > 0.01 {
                    let y0 = min(ctl, cy0) - D
                    inner.fill(Path(CGRect(x: mx - hw, y: y0, width: hw * 2, height: D + abs(ctl - cy0) + m.open * D * 0.09)),
                               with: .color(.white.opacity(Double(min(1, m.teeth)))))
                }
                g.stroke(shape, with: .color(lip), style: st)
            } else if m.wave > 0.01 {
                var w = Path()
                for i in 0...24 {
                    let u = CGFloat(i) / 24
                    let x = mx - hw + 2 * hw * u
                    let y = cy0 + (ctl - cy0) * (1 - (2 * u - 1) * (2 * u - 1)) + CGFloat(sin(Double(u) * .pi * 4 + now * 6)) * D * 0.02 * m.wave
                    if i == 0 { w.move(to: CGPoint(x: x, y: y)) } else { w.addLine(to: CGPoint(x: x, y: y)) }
                }
                g.stroke(w, with: .color(lip), style: st)
            } else {
                var a = Path()
                a.move(to: CGPoint(x: mx - hw, y: cy0))
                a.addQuadCurve(to: CGPoint(x: mx + hw, y: cy0), control: CGPoint(x: mx, y: ctl))
                g.stroke(a, with: .color(lip), style: st)
            }
        }
    }

    // MARK: 떠다니는 것·소품

    private static func text(_ ctx: GraphicsContext, _ s: String, _ size: CGFloat, _ col: Color, at p: CGPoint, alpha: Double = 1) {
        var g = ctx
        g.opacity = max(0, min(1, alpha))
        g.draw(Text(s).font(.system(size: size, weight: .heavy, design: .rounded)).foregroundColor(col), at: p)
    }

    private static func drawFX(_ g: GraphicsContext, c: Clip, p: Pose, D: CGFloat, sep: CGFloat, now: Double, shut: Double) {
        let fx = c.fx
        func ph(_ speed: Double, _ off: Double = 0) -> Double { (now * speed + off).truncatingRemainder(dividingBy: 1) }
        if fx.contains(.question) {
            let bob = CGFloat(sin(now * 2.4)) * D * 0.04
            text(g, "?", D * 0.5, .white, at: CGPoint(x: -sep - D * 0.68, y: -D * 0.62 + bob))
        }
        if fx.contains(.exclaim) {
            let pop = 1 + 0.12 * CGFloat(abs(sin(now * 5)))
            text(g, "!", D * 0.55 * pop, Palette.amber, at: CGPoint(x: sep + D * 0.72, y: -D * 0.6))
        }
        if fx.contains(.zzz) || (fx.contains(.dozeZ) && shut > 0) {
            let zk = fx.contains(.zzz) ? 1 : shut
            for k in 0..<3 {
                let u = ph(0.35, Double(k) / 3)
                text(g, "z", D * CGFloat(0.16 + 0.14 * u), .white,
                     at: CGPoint(x: sep + D * (0.5 + 0.5 * CGFloat(u)), y: -D * (0.35 + 0.8 * CGFloat(u))), alpha: sin(.pi * u) * zk)
            }
        }
        if fx.contains(.notes) {
            for k in 0..<2 {
                let u = ph(0.4, Double(k) / 2)
                let side: CGFloat = k == 0 ? -1 : 1
                text(g, k == 0 ? "♪" : "♫", D * 0.22, .white,
                     at: CGPoint(x: side * (sep + D * (0.6 + 0.2 * CGFloat(sin(u * 6)))), y: -D * (0.2 + 0.7 * CGFloat(u))), alpha: sin(.pi * u) * 0.9)
            }
        }
        if fx.contains(.sweat) {
            let u = ph(0.5)
            g.fill(drop(sep + D * 0.6, -D * 0.35 + D * 0.35 * CGFloat(u), D * 0.09), with: .color(sky.opacity(1 - u * 0.7)))
        }
        if fx.contains(.tears) {
            for s in [CGFloat(-1), 1] {
                for k in 0..<2 {
                    let u = ph(0.9, Double(k) * 0.5 + (s > 0 ? 0.25 : 0))
                    g.fill(drop(s * (sep - D * 0.05), D * (0.4 + 0.5 * CGFloat(u)), D * 0.06), with: .color(sky.opacity(1 - u)))
                }
            }
        }
        if fx.contains(.sparkle) {
            let spots = [CGPoint(x: -sep - D * 0.62, y: -D * 0.5), CGPoint(x: sep + D * 0.64, y: -D * 0.45),
                         CGPoint(x: -sep - D * 0.5, y: D * 0.45), CGPoint(x: sep + D * 0.55, y: D * 0.5)]
            for (k, q) in spots.enumerated() {
                let a = abs(sin(now * 3 + Double(k) * 1.3)), s = D * 0.08 * CGFloat(0.6 + 0.6 * a)
                var st = Path()
                st.move(to: CGPoint(x: q.x, y: q.y - s))
                st.addQuadCurve(to: CGPoint(x: q.x + s, y: q.y), control: q)
                st.addQuadCurve(to: CGPoint(x: q.x, y: q.y + s), control: q)
                st.addQuadCurve(to: CGPoint(x: q.x - s, y: q.y), control: q)
                st.addQuadCurve(to: CGPoint(x: q.x, y: q.y - s), control: q)
                g.fill(st, with: .color(Color(red: 1, green: 0.92, blue: 0.6).opacity(a)))
            }
        }
        if fx.contains(.hearts) {
            for k in 0..<2 {
                let u = ph(0.45, Double(k) / 2)
                g.fill(heart((k == 0 ? -1 : 1) * (sep + D * 0.55), -D * (0.3 + 0.7 * CGFloat(u)), D * 0.12),
                       with: .color(Color(red: 1, green: 0.45, blue: 0.6).opacity(sin(.pi * u))))
            }
        }
        if fx.contains(.anger) {
            let x = sep + D * 0.62, y = -D * 0.62, s = D * 0.13 * CGFloat(1 + 0.12 * abs(sin(now * 6)))
            var a = Path()
            for (qx, qy) in [(CGFloat(-1), CGFloat(-1)), (1, -1), (1, 1), (-1, 1)] {
                a.move(to: CGPoint(x: x + qx * s * 0.25, y: y + qy * s))
                a.addQuadCurve(to: CGPoint(x: x + qx * s, y: y + qy * s * 0.25), control: CGPoint(x: x + qx * s * 0.25, y: y + qy * s * 0.25))
            }
            g.stroke(a, with: .color(Palette.red), style: StrokeStyle(lineWidth: D * 0.045, lineCap: .round))
        }
        if fx.contains(.steam) {
            for s in [CGFloat(-1), 1] {
                for k in 0..<3 {
                    let u = CGFloat(ph(0.9, Double(k) / 3)), r = D * (0.05 + 0.08 * u)
                    g.fill(Path(ellipseIn: CGRect(x: s * (sep + D * 0.45 + D * 0.25 * u) - r, y: -D * (0.5 + 0.5 * u) - r, width: r * 2, height: r * 2)),
                           with: .color(.white.opacity(0.7 * Double(1 - u))))
                }
            }
        }
        if fx.contains(.snot) {
            let k = CGFloat(0.5 + 0.5 * sin(now * 1.6)), r = D * (0.05 + 0.13 * k)
            let b = Path(ellipseIn: CGRect(x: sep * 0.45 - r, y: D * 0.62 - r, width: r * 2, height: r * 2))
            g.fill(b, with: .color(sky.opacity(0.25)))
            g.stroke(b, with: .color(sky.opacity(0.8)), lineWidth: 2)
        }
        if fx.contains(.shades) {
            let y = min(p.l.dy, p.r.dy) * D - D * 0.02
            let frame = Color(red: 0.7, green: 0.75, blue: 0.8)
            for s in [CGFloat(-1), 1] {
                let w = D * 1.05, h = D * 0.52, x = s * sep
                var lens = Path()
                lens.move(to: CGPoint(x: x - w / 2, y: y - h / 2))
                lens.addLine(to: CGPoint(x: x + w / 2, y: y - h / 2))
                lens.addCurve(to: CGPoint(x: x, y: y + h / 2), control1: CGPoint(x: x + w / 2, y: y + h * 0.4), control2: CGPoint(x: x + w * 0.2, y: y + h / 2))
                lens.addCurve(to: CGPoint(x: x - w / 2, y: y - h / 2), control1: CGPoint(x: x - w * 0.2, y: y + h / 2), control2: CGPoint(x: x - w / 2, y: y + h * 0.4))
                lens.closeSubpath()
                g.fill(lens, with: .color(Color(red: 0.06, green: 0.07, blue: 0.09)))
                g.stroke(lens, with: .color(frame), lineWidth: D * 0.03)
                var hi = Path()
                hi.move(to: CGPoint(x: x - w * 0.25, y: y - h * 0.2))
                hi.addLine(to: CGPoint(x: x - w * 0.05, y: y - h * 0.35))
                g.stroke(hi, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: D * 0.035, lineCap: .round))
            }
            var br = Path()
            br.move(to: CGPoint(x: -sep + D * 0.52, y: y - D * 0.2))
            br.addQuadCurve(to: CGPoint(x: sep - D * 0.52, y: y - D * 0.2), control: CGPoint(x: 0, y: y - D * 0.3))
            g.stroke(br, with: .color(frame), style: StrokeStyle(lineWidth: D * 0.04, lineCap: .round))
        }
        if fx.contains(.phones) {
            let R = sep + D * 0.62
            var arch = Path()
            arch.move(to: CGPoint(x: -R, y: -D * 0.05))
            arch.addCurve(to: CGPoint(x: R, y: -D * 0.05), control1: CGPoint(x: -R, y: -D * 1.25), control2: CGPoint(x: R, y: -D * 1.25))
            g.stroke(arch, with: .color(Color(red: 0.75, green: 0.78, blue: 0.85)), style: StrokeStyle(lineWidth: D * 0.07, lineCap: .round))
            for s in [CGFloat(-1), 1] {
                g.fill(Path(roundedRect: CGRect(x: s * R - D * 0.13, y: -D * 0.25, width: D * 0.26, height: D * 0.5), cornerRadius: D * 0.1), with: .color(mint))
            }
        }
        if fx.contains(.cup) {
            let x = sep + D * 0.95, y = D * 0.62, w = D * 0.32, h = D * 0.34
            g.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: D * 0.06), with: .color(.white))
            var hd = Path()
            hd.addArc(center: CGPoint(x: x + w / 2, y: y), radius: h * 0.22, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            g.stroke(hd, with: .color(.white), lineWidth: D * 0.04)
            g.fill(Path(ellipseIn: CGRect(x: x - w / 2 + 3, y: y - h / 2 - h * 0.02, width: w - 6, height: h * 0.14)), with: .color(Color(red: 0.45, green: 0.28, blue: 0.18)))
            for k in 0..<2 {
                let u = ph(0.6, Double(k) / 2), sx = x + CGFloat(Double(k) - 0.5) * w * 0.4
                var s = Path()
                s.move(to: CGPoint(x: sx, y: y - h * 0.6))
                for i in 1...8 {
                    let v = CGFloat(i) / 8
                    s.addLine(to: CGPoint(x: sx + CGFloat(sin(Double(v) * 6 + now * 3)) * D * 0.025, y: y - h * 0.6 - v * D * 0.28))
                }
                g.stroke(s, with: .color(.white.opacity(0.5 * sin(.pi * u) + 0.15)), style: StrokeStyle(lineWidth: D * 0.025, lineCap: .round))
            }
        }
        if fx.contains(.glass) {
            let a = now * 1.3
            let gx = CGFloat(cos(a)) * D * 0.55, gy = CGFloat(sin(a * 1.7)) * D * 0.25 - D * 0.1
            var hd = Path()
            hd.move(to: CGPoint(x: gx + D * 0.18, y: gy + D * 0.18))
            hd.addLine(to: CGPoint(x: gx + D * 0.42, y: gy + D * 0.42))
            g.stroke(hd, with: .color(Color(red: 0.55, green: 0.4, blue: 0.3)), style: StrokeStyle(lineWidth: D * 0.08, lineCap: .round))
            let lens = Path(ellipseIn: CGRect(x: gx - D * 0.26, y: gy - D * 0.26, width: D * 0.52, height: D * 0.52))
            g.fill(lens, with: .color(sky.opacity(0.18)))
            g.stroke(lens, with: .color(Color(red: 0.85, green: 0.88, blue: 0.92)), lineWidth: D * 0.05)
        }
        if fx.contains(.moon) {
            // 초승달: 오른쪽 위에서 천천히 흔들림
            let x = sep + D * 0.9, y = -D * 0.78 + CGFloat(sin(now * 0.9)) * D * 0.04, r = D * 0.2
            g.drawLayer { l in
                l.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(gold))
                l.blendMode = .destinationOut
                l.fill(Path(ellipseIn: CGRect(x: x - r * 0.45 - r * 0.85, y: y - r * 0.3 - r * 0.85, width: r * 1.7, height: r * 1.7)), with: .color(.black))
            }
        }
        if fx.contains(.confetti) {
            // 색종이: 얼굴 위에서 빙글빙글 떨어짐
            let cols: [Color] = [gold, pink, sky, mint, Color(red: 0.75, green: 0.6, blue: 1.0)]
            for k in 0..<14 {
                let seed = Double(k) * 7.13
                let u = ph(0.32 + 0.05 * Double(k % 3), seed.truncatingRemainder(dividingBy: 1))
                let x = (CGFloat((sin(seed * 3.1) * 0.5 + 0.5)) * 2 - 1) * (sep + D * 0.9) + CGFloat(sin(now * 2 + seed)) * D * 0.08
                let y = -D * 1.05 + CGFloat(u) * D * 2.1
                var piece = g
                piece.opacity = sin(.pi * u)
                piece.translateBy(x: x, y: y)
                piece.rotate(by: .radians(now * (2 + Double(k % 4)) + seed))
                piece.scaleBy(x: CGFloat(cos(now * 3 + seed)), y: 1)
                piece.fill(Path(roundedRect: CGRect(x: -D * 0.04, y: -D * 0.025, width: D * 0.08, height: D * 0.05), cornerRadius: D * 0.01), with: .color(cols[k % cols.count]))
            }
        }
        if fx.contains(.clock) {
            // 작은 시계: 1초마다 초침이 똑딱
            let x = sep + D * 0.98, y = D * 0.42, r = D * 0.2
            let face = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            g.fill(face, with: .color(.white.opacity(0.12)))
            g.stroke(face, with: .color(.white.opacity(0.85)), lineWidth: D * 0.035)
            let tick = floor(now) + min(1, (now - floor(now)) / 0.12)
            let a = -Double.pi / 2 + tick * .pi / 6
            var hd = Path()
            hd.move(to: CGPoint(x: x, y: y))
            hd.addLine(to: CGPoint(x: x + r * 0.72 * CGFloat(cos(a)), y: y + r * 0.72 * CGFloat(sin(a))))
            hd.move(to: CGPoint(x: x, y: y))
            hd.addLine(to: CGPoint(x: x, y: y - r * 0.5))
            g.stroke(hd, with: .color(gold), style: StrokeStyle(lineWidth: D * 0.03, lineCap: .round))
        }
        if fx.contains(.wind) {
            // 바람 줄기: 옆에서 얼굴 앞을 지나감
            for k in 0..<3 {
                let u = ph(0.45, Double(k) / 3)
                let y0 = -D * 0.45 + CGFloat(k) * D * 0.45
                let x0 = -(sep + D * 1.1) + CGFloat(u) * (sep + D * 1.1) * 2
                var w = Path()
                for i in 0...16 {
                    let v = CGFloat(i) / 16
                    let pt = CGPoint(x: x0 + v * D * 0.7, y: y0 + CGFloat(sin(Double(v) * 7 + now * 5)) * D * 0.04)
                    if i == 0 { w.move(to: pt) } else { w.addLine(to: pt) }
                }
                g.stroke(w, with: .color(.white.opacity(0.45 * sin(.pi * u))), style: StrokeStyle(lineWidth: D * 0.03, lineCap: .round))
            }
        }
    }
}
