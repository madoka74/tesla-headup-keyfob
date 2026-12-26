import SwiftUI

// 왕눈이 화면 (v1.0.9, v1.0.17 새로 만듦, v1.0.21 요소별로 나눠 조합) — 설계·요소 목록·상황 표는 docs/face.md
// v1.0.21 구조: 상황마다 동작을 통째로 만들어 두지 않고, 따로 만든 요소를 그때그때 섞어 씀
//   1) 감정(가운데 기본 동작, 감정마다 여러 개) — 상황마다 감정 후보가 여럿이고 그중 무작위
//   2) 방향 보기(위·아래·왼쪽·오른쪽·뒤, 방향마다 여러 개) — 방향 신호가 있으면 감정보다 먼저. 방향끼리는 같은 순위, 여럿이면 번갈아 봄
//   3) 아이템(커피·선글라스·이어폰·음표·하트·타이머·돋보기·달·바람·색종이) — 상황마다 후보에서 무작위로 덮어 그림
//   4) 테두리(위·아래·왼쪽·오른쪽 따로) — 변마다 순위가 높은 빛: 없음 < 파랑 = 초록 < 노랑 < 빨강, 깜빡임 3단계
//   5) 배경 — 속도 6단계 바람선, 문·창문 열린 쪽 옆바람, 잠들면 별
// 테마: 지금은 '왕눈이' 하나 (FaceTheme). 다른 테마는 그리는 쪽(FaceDraw)과 요소 목록을 바꿔 끼우면 됨

/// 화면 페이지: 왼쪽 왕눈이 · 오른쪽 링
enum Page { case face, ring }

// MARK: 얼굴 모양

/// 눈 하나. 크기·위치는 눈 지름(D) 비율
struct Eye {
    var dx: CGFloat = 0, dy: CGFloat = 0     // 기본 자리에서 움직임
    var w: CGFloat = 1, h: CGFloat = 1       // 크기 배율
    var top: CGFloat = 0, bot: CGFloat = 0   // 위·아래 눈꺼풀이 덮은 정도 0~1
    var tilt: CGFloat = 0                    // 위 눈꺼풀 기울기: + 안쪽이 내려감(화남), − 안쪽이 올라감(슬픔)
    var smile: CGFloat = 0                   // 밝은 눈: 눈동자가 살짝 올라가고 반짝이가 커짐 0~1 (v1.0.21: 눈 아래를 반달로 파던 것 뺌)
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

    /// 방향 보기(look 동작)를 감정 모양 위에 얹음 (v1.0.21). k 0~1: 0이면 감정 그대로, 1이면 눈길·얼굴 자리·기울기는 방향 동작을 따름.
    /// 감정에서 그대로 가져오는 것: 눈꺼풀·기울기(화남·슬픔)·눈썹·크기·눈동자 크기·입·볼. 감은 눈(∩, > <)은 보는 동안 뜨고, 눈꺼풀은 0.4까지만
    func blend(look g: Pose, _ k: CGFloat) -> Pose {
        guard k > 0.001 else { return self }
        func mx(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * k }
        func eye(_ e0: Eye, _ ge: Eye) -> Eye {
            var e = e0
            e.px = mx(e.px, ge.px); e.py = mx(e.py, ge.py)
            e.dx += ge.dx * k; e.dy += ge.dy * k
            e.w *= mx(1, ge.w); e.h *= mx(1, ge.h); e.ps *= mx(1, ge.ps)
            e.arc *= 1 - k; e.sq *= 1 - k
            e.top = mx(e.top, min(e.top, 0.4))
            return e
        }
        var p = self
        p.l = eye(l, g.l); p.r = eye(r, g.r)
        p.x = mx(x, g.x); p.y = mx(y, g.y)
        p.rot = rot * (1 - 0.6 * k) + g.rot * k
        p.gap *= mx(1, g.gap)
        p.m.x = mx(m.x, g.m.x)
        return p
    }
}

/// 얼굴에 덧그리는 것. 감정 표시(물음표·땀·눈물 등)는 감정 동작이, 아이템(커피·선글라스 등)은 상황 후보에서 따로 고름 (v1.0.21)
/// 고정된 상황 아이콘·차 부품은 안 씀 (v1.0.17)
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
    static let starEye = FX(rawValue: 1 << 14)    // 별 눈동자 (v1.0.21: 색 없이 검정)
    static let spiral = FX(rawValue: 1 << 15)     // 빙글 눈동자
    static let cup = FX(rawValue: 1 << 16)        // 김 나는 컵
    static let shades = FX(rawValue: 1 << 17)     // 선글라스
    static let phones = FX(rawValue: 1 << 18)     // 이어폰 (v1.0.22, 예전 헤드폰)
    static let glass = FX(rawValue: 1 << 19)      // 돋보기
    static let moon = FX(rawValue: 1 << 20)       // 초승달 (잠) v1.0.19
    static let confetti = FX(rawValue: 1 << 21)   // 색종이 (신남·출발)
    static let clock = FX(rawValue: 1 << 22)      // 째깍이는 작은 시계 (기다림)
    static let wind = FX(rawValue: 1 << 23)       // 바람 줄기 (아이템)
}

// MARK: 동작

/// 동작 하나: 시각(초)별 얼굴 모양. 사이는 부드럽게 이어짐
struct Clip {
    let name: String
    let keys: [(t: Double, p: Pose)]
    var loop = true
    var blink = true                 // 저절로 깜빡임
    var fx: FX = []
    var shake: CGFloat = 0           // 떨림
    var mirror = true                // 좌우 뒤집어 써도 됨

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
    func shake(_ a: CGFloat) -> Clip { var c = self; c.shake = a; return c }
    func fixed() -> Clip { var c = self; c.mirror = false; return c }

    private init(name: String, keys: [(t: Double, p: Pose)], from o: Clip) {
        self.name = name; self.keys = keys
        loop = o.loop; blink = o.blink; fx = o.fx; shake = o.shake; mirror = o.mirror
    }
}

// MARK: 차 상태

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
    var winL = false, winR = false   // v1.0.21: 운전석 쪽(앞·뒤) 창문 열림, 조수석 쪽 창문 열림 → 그쪽에서 바람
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
    // v1.0.28: 물방울만 씀 (왕눈이는 안 읽음)
    var battery: Double?         // 배터리 % (충전 때 물이 차오르는 높이)
    var rain = 0.0               // 비 0~1 (Ambience)
    var night = 0.0              // 밤 0~1 (Ambience)
    var demoGreet = 0            // 미리보기용: 1 탈 때 인사, 2 내릴 때 마무리를 몇 초마다 되풀이
    var demoMotion = false       // 미리보기용: 속도·핸들을 시간에 따라 바꿔 관성을 보여 줌 (FacePreview가 씀)
    var demoBPM = 0.0            // 미리보기·가상주행용: 마이크 대신 이 빠르기의 꾸민 음악 박자 (v1.0.29)
}

extension FaceInput {
    init(_ s: CarStore, leftInset: CGFloat) {
        gear = s.gear
        kmh = s.speedKmh ?? 0
        fsd = s.fsd; hazard = s.hazard; blind = s.blind; turn = s.turn
        camera = s.guide != .none; speeding = s.speeding
        switch s.guide {
        case .spot(let l, _, _, _): over = kmh - Double(l)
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
        if let w = s.windows4, w.count == 4 { winL = w[0] || w[2]; winR = w[1] || w[3] }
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
        battery = s.batteryLevel
        rain = Ambience.shared.rain
        night = Ambience.shared.night
    }
}

// MARK: 상황 → 장면 (v1.0.21)

/// 지금 가장 급한 상황 하나 (위에 있을수록 먼저). 감정·아이템 후보만 정함 (FaceLibrary.cast).
/// 방향·테두리·배경은 상황 하나가 아니라 켜진 신호 전부를 겹쳐서 정함 (FaceScene.of)
enum Situation: String {
    case lost = "연결 없음", blindTurn = "사각지대 쪽 깜빡이", blind = "사각지대", attention = "전방 주시 경고"
    case speedingStrong = "과속 많이", speedingMild = "과속 조금", hazard = "비상등", camera = "과속 카메라 앞"
    case turn = "깜빡이", belt = "벨트 풂", reverse = "후진", waiting = "신호 대기", fsd = "FSD 주행", drive = "직접 운전"
    case neutral = "중립", door = "문 열림", charging = "충전 중", asleep = "잠듦", parked = "주차"

    /// 급한 상황: 동작이 빨리 바뀜
    var urgent: Bool {
        switch self {
        case .blindTurn, .blind, .attention, .speedingStrong, .speedingMild, .hazard: return true
        default: return false
        }
    }
    /// 같은 상황에서 감정 동작을 바꾸는 간격(초)
    var swap: ClosedRange<Double> {
        switch self {
        case .fsd: return 12...25
        case .drive: return 10...18
        case .waiting, .parked, .neutral, .charging, .door: return 8...15
        case .asleep, .lost: return 10...20
        default: return 4...8
        }
    }
}

/// 눈이 볼 방향. 방향끼리는 같은 순위라 여럿이면 번갈아 봄 [기본 < 위 = 아래 = 왼쪽 = 오른쪽 = 뒤]
enum Dir: Int, CaseIterable {
    case up, down, left, right       // v1.0.22: '뒤'는 '아래'에 합침 (화면 아래 = 차 뒤쪽: 후진·뒷문·트렁크)
    var name: String { ["위", "아래", "왼쪽", "오른쪽"][rawValue] }
}

/// 화면 테두리의 변
struct Sides: OptionSet {
    let rawValue: Int
    static let left = Sides(rawValue: 1), right = Sides(rawValue: 2), top = Sides(rawValue: 4), bottom = Sides(rawValue: 8)
    static let all: Sides = [.left, .right, .top, .bottom]
}

/// 테두리 색. 순위: 없음 < 파랑(FSD) = 초록(충전) < 노랑(주의) < 빨강(경고)
enum Tone: Int {
    case blue, green, yellow, red
    var rank: Int { self == .blue || self == .green ? 1 : (self == .yellow ? 2 : 3) }
    var color: Color {
        switch self {
        case .blue: return FaceLibrary.blue
        case .green: return FaceLibrary.green
        case .yellow: return FaceLibrary.yellow
        case .red: return FaceLibrary.red
        }
    }
}

/// 한 변의 빛: 색과 깜빡임 단계. 1 느린 숨쉬기(4초), 2 보통 깜빡임(1.4초), 3 빠른 깜빡임(0.45초).
/// 모든 변이 같은 시계를 써서 박자가 맞음. 두께는 늘 같고 밝기만 바뀜
struct Glow: Equatable {
    var tone: Tone
    var level: Int

    /// 같은 변에 둘이 겹치면: 색 순위가 높은 쪽, 같으면 더 빠른 쪽
    func beats(_ o: Glow?) -> Bool {
        guard let o else { return true }
        return tone.rank != o.tone.rank ? tone.rank > o.tone.rank : level > o.level
    }

    func alpha(_ now: Double) -> Double { Glow.wave(level, now) }

    static func wave(_ lv: Int, _ now: Double) -> Double {
        let period: Double, low: Double, high: Double
        switch lv {
        case ...1: period = 4; low = 0.3; high = 0.7
        case 2: period = 1.4; low = 0.06; high = 0.9
        default: period = 0.45; low = 0.1; high = 1
        }
        let u = now.truncatingRemainder(dividingBy: period) / period
        var v = 0.5 - 0.5 * cos(2 * .pi * u)
        if lv >= 2 { v = min(1, max(0, (v - 0.25) / 0.5)); v = v * v * (3 - 2 * v) }   // 켜짐·꺼짐이 또렷하게
        return low + (high - low) * v
    }
}

/// 네 변의 빛
struct Glows: Equatable {
    var left: Glow?, right: Glow?, top: Glow?, bottom: Glow?

    mutating func add(_ s: Sides, _ tone: Tone, _ level: Int) {
        let g = Glow(tone: tone, level: level)
        if s.contains(.left), g.beats(left) { left = g }
        if s.contains(.right), g.beats(right) { right = g }
        if s.contains(.top), g.beats(top) { top = g }
        if s.contains(.bottom), g.beats(bottom) { bottom = g }
    }
    var isEmpty: Bool { left == nil && right == nil && top == nil && bottom == nil }
}

/// 배경
struct Backdrop: Equatable {
    var step = 0                   // 바람선: 0 없음(10km/h 이하), 1 11~30, 2 31~50, 3 51~70, 4 71~90, 5 91~110, 6 110 넘음
    var windL = false, windR = false   // 옆바람: 그쪽 문(주차 중)이나 창문이 열림
    var stars = false              // 잠들면 별

    static func step(_ kmh: Double) -> Int { kmh <= 10 ? 0 : min(6, Int(ceil((kmh - 10) / 20))) }
}

/// 한 장면에 필요한 것: 상황(감정·아이템 후보), 볼 방향들, 테두리, 배경
struct FaceScene {
    var sit: Situation
    var dirs: [Dir] = []
    var glows = Glows()
    var bg = Backdrop()

    static func of(_ i: FaceInput, waiting: Bool) -> FaceScene {
        var s = FaceScene(sit: .parked)
        s.bg.step = Backdrop.step(i.kmh)
        guard i.connected else { s.sit = .lost; return s }
        let moving = i.gear == "D" || i.gear == "R" || i.gear == "N" || i.kmh > 3
        var g = Glows()
        var d: [Dir] = []
        func look(_ x: Dir) { if !d.contains(x) { d.append(x) } }
        func dir(_ v: Int) -> Dir { v < 0 ? .left : .right }
        func side(_ v: Int) -> Sides { v < 0 ? .left : .right }

        // 바탕 (1단계 느린 숨쉬기). 모든 신호를 변마다 겹침: 한 변에 둘이면 순위 높은 색(Glow.beats)
        // v1.0.22: FSD는 P만 아니면 늘 (자동 주차 후진에서도 파랑이 남고 아래만 빨강). 전엔 D일 때만이라 후진에서 사라졌음
        if i.fsd && i.gear != "P" && !i.gear.isEmpty { g.add(.all, .blue, 1) }
        if i.charging { g.add(.all, .green, 1) }
        if i.gear == "R" { g.add(.bottom, .red, 1); look(.down) }
        let door = moving ? 0 : (i.door ?? 0)
        if door & 1 != 0 { g.add(.left, .yellow, 1); look(.left) }
        if door & 2 != 0 { g.add(.right, .yellow, 1); look(.right) }
        if door & 16 != 0 { g.add(.top, .yellow, 1); look(.up) }
        if door & (4 | 8 | 32) != 0 { g.add(.bottom, .yellow, 1); look(.down) }
        // 주의·경고 (2단계 보통, 3단계 빠름)
        let beltOff = i.belt == false && moving
        if i.camera && !i.speeding { g.add(.all, .yellow, 2) }
        if i.speeding { g.add(.all, .red, i.over >= 10 ? 3 : 2) }
        if i.hazard { g.add(.all, .red, 3) }
        if beltOff { g.add(.all, .yellow, 2); look(.down) }      // 벨트 자리를 몰라 전체 (TITA 한 비트)
        if i.attention { g.add(.top, .yellow, 2); look(.up) }
        let turn = moving && !i.hazard ? i.turn : 0
        let blinds: [Int] = i.blind == 2 ? [-1, 1] : (i.blind != 0 ? [i.blind] : [])
        if turn != 0 { g.add(side(turn), .yellow, 2); look(dir(turn)) }
        for b in blinds { g.add(side(b), .red, b == turn ? 3 : 2); look(dir(b)) }   // 깜빡이 쪽 사각지대는 빨강 빠르게
        s.glows = g
        s.dirs = d

        s.bg.windL = i.winL || door & (1 | 4) != 0
        s.bg.windR = i.winR || door & (2 | 8) != 0

        let base: Situation
        switch i.gear {
        case "R": base = .reverse
        case "D": base = waiting ? .waiting : (i.fsd ? .fsd : .drive)
        case "N": base = .neutral
        default:
            if door != 0 { base = .door }
            else if i.charging { base = .charging }
            else if i.locked == true || i.asleep { base = .asleep }
            else { base = .parked }
        }
        if turn != 0 && blinds.contains(turn) { s.sit = .blindTurn }
        else if !blinds.isEmpty { s.sit = .blind }
        else if i.attention { s.sit = .attention }
        else if i.speeding { s.sit = i.over >= 10 ? .speedingStrong : .speedingMild }
        else if i.hazard { s.sit = .hazard }
        else if i.camera { s.sit = .camera }
        else if turn != 0 { s.sit = .turn }
        else if beltOff { s.sit = .belt }
        else { s.sit = base }
        s.bg.stars = s.sit == .asleep
        return s
    }
}

// MARK: 고르고 겹치기

final class FaceDirector {
    static let shared = FaceDirector()

    struct Frame {
        var pose = Pose()
        var marks: FX = []                    // 감정 동작이 가진 표시 (물음표·땀·눈물·색종이 등)
        var items: FX = []                    // 아이템 (커피·선글라스 등)
        var itemsA = 1.0                      // 아이템이 나타난 정도 0~1
        var oldItems: FX = []                 // 사라지는 중인 아이템
        var oldA = 0.0
        var blink: CGFloat = 0                // 0~1 감김
        var glows = Glows()
        var bg = Backdrop()
        var speed = 0.0                       // 바람선 세기 0~1 (속도 단계/6을 부드럽게 따라감)
        var flow = 0.0                        // 바람선 흐름 (시간에 따라 쌓여 빨라져도 끊기지 않음)
        var inset: CGFloat = 0
        var label = ""                        // 미리보기용: 상황 · 감정 · 동작 · 방향
        // v1.0.23: 물방울 테마가 같은 고르기를 이름으로 읽음 (왕눈이는 안 씀)
        var sit: Situation? = nil
        var emotion: Emotion? = nil
        var act = ""                          // 지금 감정 동작 이름
        var actSerial = 0                     // 새 동작이 시작될 때마다 늘어남
        var look: Dir? = nil                  // 지금 보는 방향 (방향 신호가 없으면 nil)
        var lookAct = ""                      // 방향 보기 동작 이름
        var lookSerial = 0
        var lookW: CGFloat = 0                // 방향 보기 섞임 0~1
        var steer: CGFloat = 0                // 핸들: −1 왼쪽 ~ 1 오른쪽 (D, 3km/h 넘을 때)
        // v1.0.28: 물방울 관성·날씨·인사·충전 채우기용 (왕눈이는 안 씀)
        var kmh = 0.0
        var gear = ""
        var steerDeg = 0.0                    // 핸들 각도 그대로 (도, 음수 = 오른쪽)
        var charging = false
        var battery: Double?
        var rain = 0.0, night = 0.0
        var greet = 0                         // 1 탈 때 인사, 2 내릴 때 마무리
        var greetSerial = 0                   // 새 인사마다 늘어남
        var greetDrive = 0.0                  // 마무리 때: 방금 끝난 주행 시간(분)
        var music = false                     // v1.0.29: 차가 음악을 트는 중 (차에서는 이때만 음악에 반응)
        var demoBPM = 0.0
    }

    private struct Run { var clip: Clip; var start: Date; var speed: Double; var mirror: Bool }
    private struct LookRun { var dir: Dir; var clip: Clip; var start: Date; var until: Date }

    private var run: Run?
    private var sit: Situation?
    private var emotion: Emotion?
    private var emoName = ""
    private var swapAt = Date.distantPast
    private var recent: [String] = []
    private var from: Pose?
    private var fromAt = Date.distantPast
    private var fade = 0.35
    private var stoppedSince: Date?
    private var blinkAt = Date().addingTimeInterval(2)
    private var lastBase = Pose()
    private var inset: CGFloat = 0
    private var lastNow = Date()
    // 방향
    private var look: LookRun?
    private var lookFrom: Pose?
    private var lookFromAt = Date.distantPast
    private var lookW: CGFloat = 0
    private var lastDirs: [Dir] = []
    private var lastLook = Pose()
    private var lookRecent: [String] = []
    // 아이템
    private var items: FX = []
    private var itemsAt = Date.distantPast
    private var oldItems: FX = []
    private var oldAt = Date.distantPast
    // 배경
    private var speedK = 0.0
    private var flow = 0.0
    /// 감정 동작이 흐르고 바뀌는 빠르기. 왕눈이 1, 물방울 DropEngine.directorPace (v1.0.23)
    var pace = 1.0
    private var serial = 0
    private var lookSerial = 0
    // 탈 때 인사·내릴 때 마무리 (v1.0.28)
    private var greet = 0, greetSerial = 0, greetDrive = 0.0
    private var welcomeAt = Date.distantPast, wrapAt = Date.distantPast
    private var lastGreetFrame = Date()
    private var everConn = false
    private var lastConn: Bool?
    private var lostSince: Date?
    private var wasAsleep = false
    private var lastDoorDriver = false
    private var driveSec = 0.0              // 이번 주행에서 움직인 시간
    private var parkedAfterDrive: Date?     // 주행 뒤 P로 바뀐 때
    private var lastDriveAt = Date.distantPast

    func frame(_ now: Date, _ i: FaceInput) -> Frame {
        let gapSec = now.timeIntervalSince(lastNow)
        let dt = min(0.1, max(0, gapSec))
        lastNow = now
        // 신호 대기: D에서 1초 넘게 멈춤 (v1.0.16, TITA에 신호등 신호가 없어 멈춘 시간으로 봄)
        if i.gear == "D" && i.kmh < 1 { if stoppedSince == nil { stoppedSince = now } } else { stoppedSince = nil }
        let waiting = stoppedSince.map { now.timeIntervalSince($0) > 1 } ?? false
        let sc = FaceScene.of(i, waiting: waiting)
        let s = sc.sit

        // v1.0.22: 따로 끼어들던 '반응'(출발·FSD 켬/끔·안도·눈부심·충전)은 없앰. 상황이 바뀌면 아래에서 새 상황의 감정을 바로 다시 고름

        // 1) 감정 (가운데 기본 동작)
        if s != sit {
            sit = s
            recent.removeAll()
            startEmotion(sc, i, now)
        } else if let r = run {
            let t = now.timeIntervalSince(r.start) * r.speed * pace
            if !r.clip.loop && t >= r.clip.length + 0.6 {
                startEmotion(sc, i, now)
            } else if r.clip.loop && now >= swapAt {
                startEmotion(sc, i, now)
            }
        } else {
            startEmotion(sc, i, now)
        }

        let r = run!
        let t = now.timeIntervalSince(r.start) * r.speed * pace
        var p = r.clip.pose(t)
        if r.mirror { p = p.mirrored }
        if let f = from {
            let u = min(1, now.timeIntervalSince(fromAt) / fade)
            if u < 1 { p = Pose.mix(f, p, CGFloat(u * u * (3 - 2 * u))) } else { from = nil }
        }
        lastBase = p

        // 2) 방향 보기: 방향 신호가 있으면 눈길·얼굴 자리는 방향 동작을, 표정은 감정을 따름
        updateLook(sc.dirs, now)
        lookW += ((sc.dirs.isEmpty ? 0 : 1) - lookW) * CGFloat(min(1, dt * 7))
        if sc.dirs.isEmpty && lookW < 0.01 { look = nil; lookW = 0 }
        if let L = look {
            var g = L.clip.pose(now.timeIntervalSince(L.start))
            if let f = lookFrom {
                let u = min(1, now.timeIntervalSince(lookFromAt) / 0.3)
                if u < 1 { g = Pose.mix(f, g, CGFloat(u * u * (3 - 2 * u))) } else { lookFrom = nil }
            }
            lastLook = g
            p = p.blend(look: g, lookW)
        }

        // 핸들 각도: 도는 쪽으로 얼굴이 살짝 기울고 그쪽을 봄 (−364~364도, 음수 = 오른쪽)
        var steerK: CGFloat = 0
        if i.gear == "D" && i.kmh > 3 {
            let k = CGFloat(max(-1, min(1, -i.steer / 180)))
            steerK = k
            p.rot += k * 9
            p.x += k * 0.12
        }
        if r.clip.shake > 0 {
            let k = now.timeIntervalSinceReferenceDate
            p.x += r.clip.shake * CGFloat(sin(k * 47))
            p.y += r.clip.shake * 0.6 * CGFloat(sin(k * 61))
        }
        // 카드가 나오고 들어갈 때 얼굴도 부드럽게 비켜남
        inset += (i.leftInset - inset) * CGFloat(min(1, dt * 6))
        // 3) 배경 바람선: 속도 단계가 바뀌면 세기가 부드럽게 따라감
        speedK += (Double(sc.bg.step) / 6 - speedK) * min(1, dt * 1.5)
        flow += dt * (0.25 + 2.1 * speedK)

        updateGreet(i, now, dt)

        var f = Frame()
        f.pose = p
        f.marks = r.clip.fx
        f.items = items
        f.itemsA = min(1, now.timeIntervalSince(itemsAt) / 0.5)
        f.oldItems = oldItems
        f.oldA = max(0, 1 - now.timeIntervalSince(oldAt) / 0.4)
        f.blink = blink(now, r.clip.blink)
        f.glows = sc.glows
        f.bg = sc.bg
        f.speed = speedK
        f.flow = flow
        f.inset = inset
        f.label = "\(s.rawValue) · \(emoName) · \(r.clip.name)" + (look.map { sc.dirs.isEmpty ? "" : " · \($0.dir.name): \($0.clip.name)" } ?? "")
        f.sit = s
        f.emotion = emotion
        f.act = r.clip.name
        f.actSerial = serial
        f.look = sc.dirs.isEmpty ? nil : look?.dir
        f.lookAct = look?.clip.name ?? ""
        f.lookSerial = lookSerial
        f.lookW = lookW
        f.steer = steerK
        f.kmh = i.kmh
        f.gear = i.gear
        f.steerDeg = i.steer
        f.charging = i.charging
        f.battery = i.battery
        f.rain = i.rain
        f.night = i.night
        f.greet = greet
        f.greetSerial = greetSerial
        f.greetDrive = greetDrive
        f.music = i.music
        f.demoBPM = i.demoBPM
        return f
    }

    /// 탈 때 인사·내릴 때 마무리 (v1.0.28, 물방울이 씀). 신호가 따로 없어 차 상태의 흐름으로 봄 (docs/droplet.md 0-2장)
    ///  탈 때(멈춰 있을 때만): 앱을 켜고 차와 처음 이어짐, 20초 넘게 끊겼다(앱을 닫았다 연 것 포함) 다시 이어짐,
    ///         잠듦·잠김에서 깨어남·풀림, 주차 중 운전석 문 열림. 탈 때 인사는 3분에 한 번까지
    ///  내릴 때: 1분 넘게 달린 뒤 P에서 운전석 문이 열리거나 잠김 (P로 바꾼 뒤 10분 안)
    private func updateGreet(_ i: FaceInput, _ now: Date, _ dt: Double) {
        func fire(_ k: Int) {
            greet = k; greetSerial += 1
            if k == 1 { welcomeAt = now } else { wrapAt = now }
        }
        let gap = now.timeIntervalSince(lastGreetFrame)
        lastGreetFrame = now
        if i.demoGreet != 0 {
            if now.timeIntervalSince(max(welcomeAt, wrapAt)) > 7 || greet != i.demoGreet { greetDrive = 25; fire(i.demoGreet) }
            return
        }
        let conn = i.connected
        let parked = i.gear == "P" || i.gear.isEmpty
        let still = parked && i.kmh < 3
        let asleep = i.asleep || i.locked == true
        let driverDoor = parked && (i.door ?? 0) & 1 != 0
        if gap > 20 && lastConn != nil { lostSince = now.addingTimeInterval(-gap) }   // 앱이 뒤에 있었던 동안은 끊긴 것으로 봄
        guard conn else {
            if lostSince == nil { lostSince = now }
            if lastConn == nil { lastConn = false }
            return
        }
        // 달린 시간 쌓기
        if (i.gear == "D" || i.gear == "R") && i.kmh > 3 {
            driveSec += dt
            lastDriveAt = now
            parkedAfterDrive = nil
        } else if parked && driveSec > 0 && parkedAfterDrive == nil {
            parkedAfterDrive = now
        }
        // 탈 때
        let quiet = now.timeIntervalSince(welcomeAt) > 180 && now.timeIntervalSince(wrapAt) > 20 && now.timeIntervalSince(lastDriveAt) > 20
        if still && quiet {
            let first = !everConn
            let back = lostSince.map { now.timeIntervalSince($0) > 20 } ?? false
            let woke = wasAsleep && !asleep
            let enter = driverDoor && !lastDoorDriver && driveSec == 0
            if first || back || woke || enter { fire(1) }
        }
        // 내릴 때
        if let pa = parkedAfterDrive {
            if driveSec >= 60 && now.timeIntervalSince(pa) < 600 && ((driverDoor && !lastDoorDriver) || (i.locked == true && !wasAsleep)) {
                greetDrive = driveSec / 60
                fire(2)
                driveSec = 0; parkedAfterDrive = nil
            } else if now.timeIntervalSince(pa) >= 600 {
                driveSec = 0; parkedAfterDrive = nil      // 오래 서 있다 다시 달리면 새 주행
            }
        }
        everConn = true
        lostSince = nil
        lastConn = true
        wasAsleep = asleep
        lastDoorDriver = driverDoor
    }

    /// 상황의 감정 후보 중 무작위로 하나, 그 감정의 동작 중 무작위로 하나. 아이템도 이때 다시 고름
    private func startEmotion(_ sc: FaceScene, _ i: FaceInput, _ now: Date) {
        let cast = FaceLibrary.cast(sc.sit, music: i.music)
        var es = cast.emotions
        // 바로 앞과 같은 감정은 덜 고름 (후보가 여럿일 때)
        if let e = emotion, Double.random(in: 0..<1) < 0.6 {
            let other = es.filter { $0 != e }
            if !other.isEmpty { es = other }
        }
        let e = es.randomElement() ?? .calm
        let all = FaceLibrary.emotion(e)
        let c = all.filter { !recent.contains($0.name) }.randomElement() ?? all.randomElement() ?? Clip("기본", [(0, Pose())])
        emotion = e
        emoName = e.rawValue
        start(c, now, sc.sit)
        var it: FX = []
        if let pick = cast.items.randomElement(), Double.random(in: 0..<1) < cast.chance { it = pick }
        if it != items {
            oldItems = items; oldAt = now
            items = it; itemsAt = now
        }
    }

    private func start(_ c: Clip, _ now: Date, _ s: Situation) {
        from = run == nil ? nil : lastBase
        fromAt = now
        fade = s.urgent ? 0.15 : 0.35
        // 같은 동작이라도 빠르기·방향을 조금씩 흔듦
        run = Run(clip: c, start: now, speed: Double.random(in: 0.88...1.12), mirror: c.mirror && Bool.random())
        recent.append(c.name)
        if recent.count > 6 { recent.removeFirst() }
        swapAt = now.addingTimeInterval(max(Double.random(in: s.swap), c.length * 1.5) / pace)
        serial += 1
    }

    /// 새로 켜진 방향을 바로 봄. 방향이 여럿이면 1.6~2.4초마다 번갈아, 하나면 5~9초마다 다른 보기 동작으로
    private func updateLook(_ dirs: [Dir], _ now: Date) {
        defer { lastDirs = dirs }
        guard !dirs.isEmpty else { return }
        if let d = dirs.last(where: { !lastDirs.contains($0) }) { startLook(d, now, dirs.count); return }
        guard let L = look, let k = dirs.firstIndex(of: L.dir) else { startLook(dirs[0], now, dirs.count); return }
        if now >= L.until { startLook(dirs[(k + 1) % dirs.count], now, dirs.count) }
    }

    private func startLook(_ d: Dir, _ now: Date, _ n: Int) {
        let all = FaceLibrary.look(d)
        guard let c = all.filter({ !lookRecent.contains($0.name) }).randomElement() ?? all.randomElement() else { return }
        lookFrom = look != nil && lookW > 0.01 ? lastLook : nil
        lookFromAt = now
        let stay = n > 1 ? Double.random(in: 1.6...2.4) : max(Double.random(in: 5...9), c.length)
        look = LookRun(dir: d, clip: c, start: now, until: now.addingTimeInterval(stay))
        lookSerial += 1
        lookRecent.append(c.name)
        if lookRecent.count > 2 { lookRecent.removeFirst() }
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

// MARK: 테마 (v1.0.21)

/// 캐릭터 테마. 설정 → '캐릭터 테마'에서 고름. v1.0.23: 물방울 더함 (Drop.swift, docs/droplet.md)
/// 상황 → 장면(감정·방향·아이템·테두리·배경) 고르기는 두 테마가 같고, 그리는 쪽만 다름
enum FaceTheme: String, CaseIterable, Identifiable {
    // v1.0.33: 형선 님 요청으로 물방울을 먼저(설정 목록 순서), 기본값도 물방울
    case droplet
    case bigEyes
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bigEyes: return "왕눈이"
        case .droplet: return "물방울"
        }
    }
    static let key = "faceTheme"
    /// 한 번도 고른 적 없는 폰의 테마 (v1.0.33: 왕눈이 → 물방울). 고른 적 있으면 저장된 것을 그대로 씀
    static let standard = FaceTheme.droplet
    /// 감정 동작이 흐르고 바뀌는 빠르기 (FaceDirector.pace)
    var pace: Double { self == .droplet ? DropEngine.directorPace : 1 }

    /// drop: 물방울은 움직임을 이어 가는 상태가 있어 화면마다 따로 씀 (실제 화면은 shared, 미리보기는 자기 것)
    func draw(_ ctx: GraphicsContext, size: CGSize, f: FaceDirector.Frame, now: Double, drop: DropEngine = .shared) {
        switch self {
        case .bigEyes: FaceDraw.draw(ctx, size: size, f: f, now: now)
        case .droplet: DropDraw.draw(ctx, size: size, f: f, now: now, e: drop)
        }
    }
}

// MARK: 화면

struct FaceView: View {
    @EnvironmentObject var store: CarStore
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.standard.rawValue
    let leftInset: CGFloat

    var body: some View {
        let theme = FaceTheme(rawValue: themeID) ?? .standard
        TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
            Canvas { ctx, size in
                if theme == .droplet { Ambience.shared.want(tl.date) }
                let inp = FaceInput(store, leftInset: leftInset)
                FaceDirector.shared.pace = theme.pace
                let f = FaceDirector.shared.frame(tl.date, inp)
                theme.draw(ctx, size: size, f: f, now: tl.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(theme == .droplet ? "물방울 캐릭터" : "왕눈이 얼굴")
    }
}

enum FaceDraw {
    static let mint = Color(red: 0.42, green: 0.93, blue: 0.84)      // 소품
    static let eyeWhite = Color(red: 0.96, green: 0.95, blue: 0.92)  // 흰 눈 (v1.0.19, 살짝 따뜻한 흰색)
    static let lip = Color(red: 1.0, green: 0.74, blue: 0.82)        // 입술 (v1.0.18 연한 핑크)
    static let mouthIn = Color(red: 0.2, green: 0.07, blue: 0.11)
    static let pink = Color(red: 1.0, green: 0.45, blue: 0.62)
    static let tongue = Color(red: 1.0, green: 0.42, blue: 0.52)
    static let sky = Color(red: 0.45, green: 0.75, blue: 1.0)        // 땀·눈물
    static let gold = Color(red: 1.0, green: 0.85, blue: 0.35)
    /// 테두리 빛 두께 (v1.0.17: 예전 가장 넓을 때의 2/3쯤, 늘 같음)
    static let band: CGFloat = 56

    static func draw(_ ctx: GraphicsContext, size: CGSize, f: FaceDirector.Frame, now: Double) {
        let W = size.width, H = size.height
        let D = min(H * 0.5, W * 0.235)                // 눈 지름 (v1.0.19: 손·큰 입이 빠져 다시 키우고 가운데로)
        let p = f.pose
        let marks = f.marks

        drawBackdrop(ctx, f, W: W, H: H, now: now)
        drawGlows(ctx, f.glows, W: W, H: H, now: now)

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
            if marks.contains(.roll) {
                // 눈동자가 각자 다른 쪽으로 빙글
                let a = now * (left ? 4.2 : -3.4) + (left ? 0 : 2.2)
                e.px = 0.75 * CGFloat(cos(a)); e.py = 0.75 * CGFloat(sin(a))
            }
            let center = CGPoint(x: left ? -sep : sep, y: 0)
            bottom = max(bottom, drawEye(g, center: center, e: e, D: D, left: left, fx: marks, now: now))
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
        // 감정 표시는 그대로, 아이템은 나타나고 사라질 때 흐려짐
        drawFX(g, fx: marks, p: p, D: D, sep: sep, now: now, shut: shut)
        let gone = f.oldItems.subtracting(f.items).subtracting(marks)
        if f.oldA > 0.01 && !gone.isEmpty { var o = g; o.opacity = f.oldA; drawFX(o, fx: gone, p: p, D: D, sep: sep, now: now, shut: shut) }
        let shown = f.items.subtracting(marks)
        if !shown.isEmpty { var o = g; o.opacity = f.itemsA; drawFX(o, fx: shown, p: p, D: D, sep: sep, now: now, shut: shut) }
    }

    /// 크기 배율을 실제보다 크게: 1에서 벗어난 만큼 2.2배 (0.6~1.34, v1.0.19: 커진 눈이 화면 밖으로 안 나가게)
    static func amp(_ v: CGFloat) -> CGFloat { max(0.6, min(1.34, 1 + (v - 1) * 2.2)) }

    // MARK: 테두리 (v1.0.21: 변마다 따로)

    /// 변마다 가장자리에서 안쪽으로 옅어지는 띠. 두께는 그대로, 밝기만 깜빡임.
    /// 옆 변도 빛나면 모서리를 대각선으로 나눠 두 색이 겹치지 않게 함
    /// scale: 밤에 물방울이 눈부심을 줄이려 조금 낮춤 (v1.0.28, 왕눈이는 늘 1)
    static func drawGlows(_ ctx: GraphicsContext, _ gs: Glows, W: CGFloat, H: CGFloat, now: Double, scale: Double = 1) {
        let w = band
        let L = gs.left != nil, R = gs.right != nil, T = gs.top != nil, B = gs.bottom != nil
        func strip(_ glow: Glow?, _ pts: [CGPoint], _ from: CGPoint, _ to: CGPoint) {
            guard let glow else { return }
            let a = glow.alpha(now) * scale
            guard a > 0.01 else { return }
            let c = glow.tone.color
            let gr = Gradient(stops: [.init(color: c.opacity(a), location: 0), .init(color: c.opacity(a * 0.55), location: 0.25),
                                      .init(color: c.opacity(a * 0.15), location: 0.6), .init(color: c.opacity(0), location: 1)])
            var path = Path()
            path.addLines(pts)
            path.closeSubpath()
            ctx.fill(path, with: .linearGradient(gr, startPoint: from, endPoint: to))
        }
        strip(gs.left, [CGPoint(x: 0, y: 0), CGPoint(x: w, y: T ? w : 0), CGPoint(x: w, y: B ? H - w : H), CGPoint(x: 0, y: H)],
              .zero, CGPoint(x: w, y: 0))
        strip(gs.right, [CGPoint(x: W, y: 0), CGPoint(x: W - w, y: T ? w : 0), CGPoint(x: W - w, y: B ? H - w : H), CGPoint(x: W, y: H)],
              CGPoint(x: W, y: 0), CGPoint(x: W - w, y: 0))
        strip(gs.top, [CGPoint(x: 0, y: 0), CGPoint(x: W, y: 0), CGPoint(x: R ? W - w : W, y: w), CGPoint(x: L ? w : 0, y: w)],
              .zero, CGPoint(x: 0, y: w))
        strip(gs.bottom, [CGPoint(x: 0, y: H), CGPoint(x: W, y: H), CGPoint(x: R ? W - w : W, y: H - w), CGPoint(x: L ? w : 0, y: H - w)],
              CGPoint(x: 0, y: H), CGPoint(x: 0, y: H - w))
    }

    // MARK: 배경 (v1.0.21)

    /// 0~1 사이 고정 난수 (n번째 선·별 자리)
    private static func rnd(_ n: Int, _ k: Double) -> Double {
        let v = sin(Double(n) * 12.9898 + k * 78.233) * 43758.5453
        return v - floor(v)
    }

    /// 바람선(속도 6단계, 빠를수록 많고 길고 빠름), 옆바람(문·창문 열린 쪽), 별(잠듦)
    static func drawBackdrop(_ ctx: GraphicsContext, _ f: FaceDirector.Frame, W: CGFloat, H: CGFloat, now: Double) {
        if f.bg.stars {
            for n in 0..<22 {
                let x = W * CGFloat(0.04 + 0.92 * rnd(n, 1)), y = H * CGFloat(0.05 + 0.9 * rnd(n, 2))
                let a = 0.12 + 0.45 * (0.5 + 0.5 * sin(now * (0.6 + rnd(n, 3)) + rnd(n, 4) * 6))
                let r = CGFloat(1 + 1.4 * rnd(n, 5))
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(a)))
            }
        }
        // 바람선: 얼굴 양옆에서 바깥으로 흘러감
        let k = f.speed
        if k > 0.01 {
            let count = 4 + 20 * k                      // 1단계 약 7개 ~ 6단계 24개
            let len = CGFloat(20 + 170 * k)
            let reach = W * CGFloat(0.24 + 0.1 * k)
            for n in 0..<24 {
                let vis = min(1, max(0, count - Double(n)))
                guard vis > 0 else { break }
                let y = H * CGFloat(0.06 + 0.88 * rnd(n, 7))
                var ph = f.flow * (0.85 + 0.3 * rnd(n, 8)) + rnd(n, 9)
                ph -= floor(ph)
                let left = n % 2 == 0
                let x0 = left ? reach * CGFloat(1 - ph) : W - reach * CGFloat(1 - ph)
                var line = Path()
                line.move(to: CGPoint(x: x0, y: y))
                line.addLine(to: CGPoint(x: left ? x0 - len : x0 + len, y: y))
                ctx.stroke(line, with: .color(.white.opacity((0.12 + 0.22 * k) * sin(.pi * ph) * vis)), lineWidth: 2)
            }
        }
        // 옆바람: 열린 쪽 가장자리에서 안쪽으로 물결치며 들어옴
        for (on, s) in [(f.bg.windL, CGFloat(1)), (f.bg.windR, CGFloat(-1))] where on {
            for n in 0..<5 {
                var u = now * 0.32 + Double(n) / 5
                u -= floor(u)
                let y = H * CGFloat(0.14 + 0.72 * rnd(n, s > 0 ? 11 : 12))
                let x0 = s > 0 ? -W * 0.1 + W * 0.42 * CGFloat(u) : W * 1.1 - W * 0.42 * CGFloat(u)
                var w = Path()
                for i in 0...18 {
                    let v = CGFloat(i) / 18
                    let pt = CGPoint(x: x0 + s * v * W * 0.13, y: y + CGFloat(sin(Double(v) * 6 + now * 4 + Double(n))) * H * 0.018)
                    if i == 0 { w.move(to: pt) } else { w.addLine(to: pt) }
                }
                ctx.stroke(w, with: .color(.white.opacity(0.28 * sin(.pi * u))), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
    }

    // MARK: 눈

    /// 눈 하나를 그리고, 입 자리를 정하려고 눈 아래 끝 y를 돌려줌.
    /// v1.0.19 XiaoMu 모양: 살짝 세로로 긴 흰 눈이 바깥으로 조금 기울고, 눈 너비의 반이 넘는 큰 검은 눈동자에 반짝이 점 셋
    private static func drawEye(_ ctx: GraphicsContext, center: CGPoint, e: Eye, D: CGFloat, left: Bool, fx: FX, now: Double) -> CGFloat {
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
            // v1.0.32: 안쪽 그리기를 따로 함수로 (한 덩어리 식이면 느린 빌드 기계에서 타입 검사 시간이 넘쳐 빌드 실패). 그리는 것은 같음
            func eyeLayer(_ g: inout GraphicsContext) {
                g.translateBy(x: 0, y: cc.y)
                g.scaleBy(x: 1, y: max(0.02, vis))
                g.translateBy(x: 0, y: -cc.y)
                g.clip(to: lid)
                g.clip(to: white)
                // 밝은 눈(smile): 눈 모양은 그대로, 눈동자가 살짝 올라가고 반짝이가 커짐 (v1.0.21: 눈 아래를 반달로 파던 것 뺌)
                let s = min(1, max(0, e.smile))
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
                // v1.0.21: 눈동자는 늘 기본 색(검정) — 별·빙글 눈동자도 색 없이
                if fx.contains(.starEye) {
                    pg.fill(star(pc, pr * 1.25, now), with: .color(.black))
                } else if fx.contains(.spiral) {
                    pg.stroke(spiral(pc, pr * 1.1, now * (left ? 5 : -5)), with: .color(.black),
                              style: StrokeStyle(lineWidth: pr * 0.22, lineCap: .round))
                } else {
                    pg.fill(Path(ellipseIn: CGRect(x: pc.x - pr, y: pc.y - pr, width: pr * 2, height: pr * 2)), with: .color(.black))
                    // 반짝이 점 셋: 위쪽 큰 점, 아래 양쪽 작은 점. shine이면 더 크고 반짝임(부탁하는 눈)
                    let big = fx.contains(.shine)
                    let tw = (big ? 1 + 0.12 * CGFloat(sin(now * 5)) : 1) * (1 + 0.25 * s)
                    let dots: [(CGFloat, CGFloat, CGFloat)] = [(-0.06, -0.24, big ? 0.3 : 0.21), (-0.42, 0.18, big ? 0.17 : 0.12), (0.3, 0.3, big ? 0.14 : 0.1)]
                    for d in dots {
                        let r = pr * d.2 * tw
                        pg.fill(Path(ellipseIn: CGRect(x: pc.x + pr * d.0 - r, y: pc.y + pr * d.1 - r, width: r * 2, height: r * 2)), with: .color(.white))
                    }
                }
            }
            ctx.drawLayer(content: eyeLayer)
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

    private static func drawFX(_ g: GraphicsContext, fx: FX, p: Pose, D: CGFloat, sep: CGFloat, now: Double, shut: Double) {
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
            // v1.0.22: 헤드폰 → 이어폰 (위 여백이 적어 헤드폰은 비율이 어색했음). 눈 바깥 옆에 무선 이어폰 한 쌍, 박자에 맞춰 살짝 들썩
            let R = sep + D * 0.64
            let bob = CGFloat(sin(now * 4.2)) * D * 0.018
            let shell = Color(red: 0.97, green: 0.97, blue: 0.98)
            let edge = Color(red: 0.62, green: 0.65, blue: 0.72)
            for s in [CGFloat(-1), 1] {
                let x = s * R, y = -D * 0.08 + bob * s
                let stem = Path(roundedRect: CGRect(x: x - D * 0.045 + s * D * 0.02, y: y, width: D * 0.09, height: D * 0.3), cornerRadius: D * 0.045)
                g.fill(stem, with: .color(shell))
                g.stroke(stem, with: .color(edge), lineWidth: D * 0.012)
                let bud = Path(ellipseIn: CGRect(x: x - D * 0.11, y: y - D * 0.1, width: D * 0.22, height: D * 0.2))
                g.fill(bud, with: .color(shell))
                g.stroke(bud, with: .color(edge), lineWidth: D * 0.012)
                // 귀에 들어가는 쪽 (눈 쪽)
                g.fill(Path(ellipseIn: CGRect(x: x - s * D * 0.07 - D * 0.04, y: y - D * 0.035, width: D * 0.08, height: D * 0.07)),
                       with: .color(Color(red: 0.25, green: 0.27, blue: 0.32)))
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
