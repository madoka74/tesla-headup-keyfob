import SwiftUI

// 왕눈이 화면 (v1.0.9, v1.0.11 눈 모양 손봄) — 설계와 상황별 동작 목록은 docs/face.md
// 구조: 차 상태(FaceInput) → 상황(Mood) 고르기 → 그 상황의 동작(Clip) 중 무작위 하나 → 매 장면 눈 모양(Pose)을 그림

/// 화면 페이지: 왼쪽 왕눈이 · 오른쪽 링
enum Page { case face, ring }

// MARK: 눈 모양

/// 눈 하나. 크기·위치는 눈 지름(D) 비율
struct Eye {
    var dx: CGFloat = 0, dy: CGFloat = 0     // 기본 자리에서 움직임
    var w: CGFloat = 1, h: CGFloat = 1       // 크기 배율
    var top: CGFloat = 0, bot: CGFloat = 0   // 위·아래 눈꺼풀이 덮은 정도 0~1
    var tilt: CGFloat = 0                    // 위 눈꺼풀 기울기: + 안쪽이 내려감(화남), − 안쪽이 올라감(슬픔)
    var smile: CGFloat = 0                   // 웃는 눈: 눈동자 아래가 파여 반달(∩) 모양이 됨 0~1
    var px: CGFloat = 0, py: CGFloat = 0     // 눈동자 위치 −1~1
    var ps: CGFloat = 1                      // 눈동자 크기 배율

    static func mix(_ a: Eye, _ b: Eye, _ t: CGFloat) -> Eye {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return Eye(dx: m(a.dx, b.dx), dy: m(a.dy, b.dy), w: m(a.w, b.w), h: m(a.h, b.h),
                   top: m(a.top, b.top), bot: m(a.bot, b.bot), tilt: m(a.tilt, b.tilt), smile: m(a.smile, b.smile),
                   px: m(a.px, b.px), py: m(a.py, b.py), ps: m(a.ps, b.ps))
    }
}

/// 두 눈 + 얼굴 전체 움직임
struct Pose {
    var l = Eye(), r = Eye()
    var x: CGFloat = 0, y: CGFloat = 0       // 얼굴 전체 이동 (−1~1)
    var rot: CGFloat = 0                     // 얼굴 기울기(도, + 시계 방향)
    var gap: CGFloat = 1                     // 두 눈 사이 배율

    static func mix(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return Pose(l: Eye.mix(a.l, b.l, t), r: Eye.mix(a.r, b.r, t), x: m(a.x, b.x), y: m(a.y, b.y),
                    rot: m(a.rot, b.rot), gap: m(a.gap, b.gap))
    }

    /// 좌우 뒤집기 (같은 동작을 반대 방향으로 써서 덜 반복돼 보이게)
    var mirrored: Pose {
        var p = self
        var nl = r, nr = l
        nl.dx = -nl.dx; nr.dx = -nr.dx; nl.px = -nl.px; nr.px = -nr.px
        p.l = nl; p.r = nr; p.x = -x; p.rot = -rot
        return p
    }

    // 동작 만들기용 짧은 말
    func look(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = eyes(x, y); p.x = x * 0.22; p.y = y * 0.18; return p }
    func eyes(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = self; p.l.px = x; p.r.px = x; p.l.py = y; p.r.py = y; return p }
    func at(_ x: CGFloat, _ y: CGFloat = 0) -> Pose { var p = self; p.x = x; p.y = y; return p }
    func lids(_ t: CGFloat, _ b: CGFloat = 0) -> Pose { var p = self; p.l.top = t; p.r.top = t; p.l.bot = b; p.r.bot = b; return p }
    func angry(_ a: CGFloat) -> Pose { var p = self; p.l.tilt = a; p.r.tilt = a; return p }
    func smile(_ s: CGFloat) -> Pose { var p = self; p.l.smile = s; p.r.smile = s; return p }
    func size(_ w: CGFloat, _ h: CGFloat) -> Pose { var p = self; p.l.w = w; p.r.w = w; p.l.h = h; p.r.h = h; return p }
    func big(_ s: CGFloat) -> Pose { size(s, s) }
    func pupil(_ s: CGFloat) -> Pose { var p = self; p.l.ps = s; p.r.ps = s; return p }
    func tilt(_ d: CGFloat) -> Pose { var p = self; p.rot = d; return p }
    func gap(_ g: CGFloat) -> Pose { var p = self; p.gap = g; return p }
    func L(_ f: (inout Eye) -> Void) -> Pose { var p = self; f(&p.l); return p }
    func R(_ f: (inout Eye) -> Void) -> Pose { var p = self; f(&p.r); return p }
}

/// 눈 말고 덧그리는 것
struct FX: OptionSet {
    let rawValue: Int
    static let question = FX(rawValue: 1)     // 물음표
    static let exclaim = FX(rawValue: 2)      // 느낌표
    static let zzz = FX(rawValue: 4)          // 잠
    static let notes = FX(rawValue: 8)        // 음표
    static let sweat = FX(rawValue: 16)       // 땀방울
    static let sparkle = FX(rawValue: 32)     // 반짝이
    static let hearts = FX(rawValue: 64)
    static let rings = FX(rawValue: 128)      // 퍼지는 동심원
    static let shine = FX(rawValue: 256)      // 눈동자 안 반짝임
    static let orbit = FX(rawValue: 512)      // 화면 가장자리를 도는 빛
    static let roll = FX(rawValue: 2048)      // 두 눈동자가 서로 다른 방향으로 빙글빙글
    static let bolt = FX(rawValue: 4096)      // 번개(충전)
    static let dozeZ = FX(rawValue: 8192)     // 눈이 거의 감겼을 때만 z가 떠오름 (하품)
}

// MARK: 동작

/// 동작 하나: 시각(초)별 눈 모양. 사이는 부드럽게 이어짐
struct Clip {
    let name: String
    let keys: [(t: Double, p: Pose)]
    var loop = true
    var blink = true                 // 저절로 깜빡임
    var fx: FX = []
    var tint: Color?                 // 눈동자 색 (없으면 검정)
    var halo: Color?                 // 눈 둘레 빛
    var glow: Color?                 // 화면 가장자리 빛
    var glowSide = 0                 // −1 왼쪽만, 1 오른쪽만, 0 전체
    var pulse = false                // 가장자리 빛이 깜빡임
    var shake: CGFloat = 0           // 떨림
    var mirror = true                // 좌우 뒤집어 써도 됨
    var music = false                // 음악 재생 중에만
    var card = false                 // 왼쪽 과속 카드 쪽을 봄 → 카드가 왕눈이 화면에 나올 때만 씀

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
    func halo(_ col: Color) -> Clip { var c = self; c.halo = col; return c }
    func glow(_ col: Color, side: Int = 0, pulse: Bool = false) -> Clip { var c = self; c.glow = col; c.glowSide = side; c.pulse = pulse; return c }
    func shake(_ a: CGFloat) -> Clip { var c = self; c.shake = a; return c }
    func fixed() -> Clip { var c = self; c.mirror = false; return c }
    func needsMusic() -> Clip { var c = self; c.music = true; return c }
    func looksAtCard() -> Clip { var c = self; c.card = true; return c }
    /// 카드가 없을 때: 왼쪽 가장자리 빛을 화면 전체로
    func noSide() -> Clip { var c = self; if c.glowSide == -1 { c.glowSide = 0 }; return c }

    private init(name: String, keys: [(t: Double, p: Pose)], from o: Clip) {
        self.name = name; self.keys = keys
        loop = o.loop; blink = o.blink; fx = o.fx; tint = o.tint; halo = o.halo; glow = o.glow
        glowSide = o.glowSide; pulse = o.pulse; shake = o.shake; mirror = o.mirror; music = o.music; card = o.card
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
    var cardOnFace = true        // 설정 '과속 카드 왕눈이에서도'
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
        cardOnFace = s.camOnFace
        self.leftInset = leftInset
    }
}

/// 상황 (위에 있을수록 먼저)
enum Mood: Equatable {
    case blindTurn(Int), blind(Int), attention, speeding(Bool), hazard, camera, turn(Int), belt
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
        if i.belt == false && i.kmh > 5 { return .belt }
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
                    let all = FaceLibrary.clips(m, music: i.music, card: i.cardOnFace)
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
        let all = FaceLibrary.clips(m, music: i.music, card: i.cardOnFace)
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
    static func draw(_ ctx: GraphicsContext, size: CGSize, f: FaceDirector.Frame, kmh: Double, now: Double) {
        let W = size.width, H = size.height
        let D = min(H * 0.44, W * 0.21)                // 눈 지름
        let c = f.clip
        let p = f.pose

        // 화면 가장자리 빛
        if let g = c.glow {
            let a = c.pulse ? 0.45 + 0.45 * (0.5 + 0.5 * sin(now * 7)) : 0.6
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: 34))
                let w: CGFloat = 44
                switch c.glowSide {
                case -1: l.fill(Path(CGRect(x: -w, y: -w, width: w * 2.2, height: H + w * 2)), with: .color(g.opacity(a)))
                case 1: l.fill(Path(CGRect(x: W - w * 1.2, y: -w, width: w * 2.2, height: H + w * 2)), with: .color(g.opacity(a)))
                default: l.stroke(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .color(g.opacity(a)), lineWidth: w * 2)
                }
            }
        }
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
        let cy = H / 2 + p.y * H * 0.22
        var g = ctx
        g.translateBy(x: cx, y: cy)
        g.rotate(by: .degrees(Double(p.rot)))
        // 크기 변화를 동작 값보다 크게 보여 줌(v1.0.11). 커진 눈끼리 겹치지 않게 사이도 벌림
        let wmax = max(amp(p.l.w), amp(p.r.w))
        let sep = D * max(0.56 * p.gap, 0.5 * wmax + 0.07)

        // 퍼지는 동심원 (경고)
        if c.fx.contains(.rings) {
            for k in 0..<3 {
                let ph = (now * 0.8 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                let r = D * CGFloat(0.9 + 1.8 * ph)
                g.stroke(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                         with: .color(Palette.red.opacity(0.7 * (1 - ph))), lineWidth: 3)
            }
        }

        for left in [true, false] {
            var e = left ? p.l : p.r
            if f.blink > 0 { e.top = e.top + (1 - e.top) * f.blink }
            if c.fx.contains(.roll) {
                // 눈동자가 각자 다른 쪽으로 빙글
                let a = now * (left ? 4.2 : -3.4) + (left ? 0 : 2.2)
                e.px = 0.75 * CGFloat(cos(a)); e.py = 0.75 * CGFloat(sin(a))
            }
            let center = CGPoint(x: left ? -sep : sep, y: 0)
            drawEye(g, center: center, e: e, D: D, left: left, clip: c)
        }

        let shut = Double(max(0, min(1, (min(p.l.top, p.r.top) - 0.55) / 0.3)))   // 동작에서 두 눈이 감긴 정도
        drawFX(g, c: c, t: f.t, D: D, sep: sep, now: now, W: W, H: H, cx: cx, cy: cy, shut: shut)
        drawSign(ctx, mood: f.mood, W: W, H: H, D: D, home: CGPoint(x: W / 2 + f.inset / 2, y: H / 2), now: now)
    }

    /// 크기 배율을 실제보다 크게: 1에서 벗어난 만큼 2.2배 (0.6~1.6)
    static func amp(_ v: CGFloat) -> CGFloat { max(0.6, min(1.6, 1 + (v - 1) * 2.2)) }

    private static func drawEye(_ ctx: GraphicsContext, center: CGPoint, e: Eye, D: CGFloat, left: Bool, clip c: Clip) {
        let w = D * amp(e.w), h = D * amp(e.h)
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
        // 눈 둘레 빛 (FSD 파랑 등): 번진 빛 + 또렷한 테두리
        if let halo = c.halo {
            let ring = Path(ellipseIn: rect.insetBy(dx: -D * 0.06, dy: -D * 0.06))
            let k = min(1, max(0, (open - 0.1) / 0.3))
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: D * 0.07))
                l.stroke(ring, with: .color(halo.opacity(0.95 * k)), lineWidth: D * 0.09)
            }
            ctx.stroke(ring, with: .color(halo.opacity(k)), lineWidth: max(2, D * 0.028))
        }
        var lid = Path()
        lid.move(to: CGPoint(x: rect.minX - 4, y: yL))
        lid.addLine(to: CGPoint(x: rect.maxX + 4, y: yR))
        lid.addLine(to: CGPoint(x: rect.maxX + 4, y: bot))
        lid.addLine(to: CGPoint(x: rect.minX - 4, y: bot))
        lid.closeSubpath()
        var g = ctx
        g.clip(to: lid)
        g.clip(to: Path(ellipseIn: rect))
        g.fill(Path(ellipseIn: rect), with: .color(.white))
        // 눈동자: 거의 감기면 흐려지며 사라짐
        let alpha = Double(min(1, max(0, (open - 0.14) / 0.16)))
        guard alpha > 0 else { return }
        let s = min(1, max(0, e.smile))
        let ps = max(0.4, min(2, 1 + (e.ps - 1) * 1.5))
        let pr = D * 0.14 * ps * (1 + 0.45 * s)
        let pc = CGPoint(x: cc.x + e.px * max(0, w / 2 - pr * 1.35),
                         y: cc.y + e.py * max(0, h / 2 - pr * 1.35) - s * pr * 0.25)
        var pg = g
        pg.opacity = alpha
        if s > 0.01 {
            // 웃는 눈: 눈동자 아래를 흰 원으로 파서 반달(∩)
            let off = pr * (2.0 - 1.1 * s)
            let cut = Path(ellipseIn: CGRect(x: pc.x - pr * 0.95, y: pc.y + off - pr * 0.95, width: pr * 1.9, height: pr * 1.9))
            pg.clip(to: cut, options: .inverse)
        }
        pg.fill(Path(ellipseIn: CGRect(x: pc.x - pr, y: pc.y - pr, width: pr * 2, height: pr * 2)), with: .color(c.tint ?? .black))
        if c.fx.contains(.shine) {
            let a = pr * 0.34, b = pr * 0.16
            pg.fill(Path(ellipseIn: CGRect(x: pc.x - pr * 0.45 - a, y: pc.y - pr * 0.45 - a, width: a * 2, height: a * 2)), with: .color(.white))
            if s < 0.3 {
                pg.fill(Path(ellipseIn: CGRect(x: pc.x + pr * 0.35 - b, y: pc.y + pr * 0.35 - b, width: b * 2, height: b * 2)), with: .color(.white))
            }
        }
    }

    // MARK: 상황 표시 (v1.0.14)

    /// 눈 모양과 따로, 상황마다 그 상황에만 나오는 표시를 늘 같이 그림 — 애니만 보고도 어떤 상황인지 알 수 있게.
    /// 얼굴이 움직여도 표시는 제자리(home = 얼굴 기본 자리)에 있음. docs/face.md '상황 표시' 표와 같음
    private static func drawSign(_ ctx: GraphicsContext, mood: Mood, W: CGFloat, H: CGFloat, D: CGFloat, home: CGPoint, now: Double) {
        let below = CGPoint(x: home.x, y: home.y + D * 0.86)
        let above = CGPoint(x: home.x, y: home.y - D * 0.86)
        let lw = max(2.4, D * 0.022)
        let round = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
        func blink(_ speed: Double) -> Double { 0.5 + 0.5 * abs(sin(now * speed)) }
        switch mood {
        case .turn(let side):
            // 깜빡이: 그쪽으로 흘러가는 화살 꺾쇠 세 개 (가장자리 주황 빛과 함께)
            let k = CGFloat(side)
            for i in 0..<3 {
                let ph = CGFloat((now * 1.3 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                let x = home.x + k * (W * 0.31 + W * 0.14 * ph)
                let a = D * 0.07, h = D * 0.13
                var p = Path()
                p.move(to: CGPoint(x: x - k * a, y: home.y - h))
                p.addLine(to: CGPoint(x: x + k * a, y: home.y))
                p.addLine(to: CGPoint(x: x - k * a, y: home.y + h))
                ctx.stroke(p, with: .color(Palette.amber.opacity(Double(sin(.pi * ph)))),
                           style: StrokeStyle(lineWidth: D * 0.05, lineCap: .round, lineJoin: .round))
            }
        case .reverse:
            // 후진: 아래 가장자리 흰 빛(후진등) + 아래로 흘러가는 꺾쇠 세 개
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: 30))
                l.fill(Path(CGRect(x: -40, y: H - 22, width: W + 80, height: 80)), with: .color(.white.opacity(0.4)))
            }
            for i in 0..<3 {
                let ph = CGFloat((now * 1.1 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
                let y = home.y + D * (0.62 + 0.36 * ph)
                let a = D * 0.17, h = D * 0.07
                var p = Path()
                p.move(to: CGPoint(x: home.x - a, y: y - h))
                p.addLine(to: CGPoint(x: home.x, y: y + h))
                p.addLine(to: CGPoint(x: home.x + a, y: y - h))
                ctx.stroke(p, with: .color(.white.opacity(0.9 * Double(sin(.pi * ph)))),
                           style: StrokeStyle(lineWidth: D * 0.05, lineCap: .round, lineJoin: .round))
            }
        case .waiting:
            // 신호 대기: 눈 아래 점 세 개가 차례로 켜짐 (기다리는 중)
            for i in 0..<3 {
                let a = 0.2 + 0.8 * max(0, sin(now * 3.2 - Double(i) * 0.9))
                let r = D * 0.045
                let c = CGPoint(x: below.x + CGFloat(i - 1) * D * 0.2, y: below.y - D * 0.04)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(a)))
            }
        case .door(let mask):
            carIcon(ctx, at: CGPoint(x: below.x, y: below.y - D * 0.04), D: D, mask: mask, lw: lw, alpha: blink(3))
        case .camera:
            // 과속 카메라 앞: 눈 위 주황 카메라, 가끔 번쩍
            let w = D * 0.3, h = D * 0.19
            let body = CGRect(x: above.x - w / 2, y: above.y - h / 2, width: w, height: h)
            var p = Path(roundedRect: body, cornerRadius: h * 0.22)
            p.addRect(CGRect(x: body.minX + w * 0.16, y: body.minY - h * 0.2, width: w * 0.24, height: h * 0.2))
            let r = h * 0.3
            p.addEllipse(in: CGRect(x: above.x - r, y: above.y - r, width: r * 2, height: r * 2))
            ctx.stroke(p, with: .color(Palette.amber), style: round)
            let ph = now.truncatingRemainder(dividingBy: 2.6)
            if ph < 0.3 {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: D * 0.06))
                    let f = CGRect(x: body.maxX - w * 0.12, y: body.minY - h * 0.5, width: h * 0.6, height: h * 0.6)
                    l.fill(Path(ellipseIn: f), with: .color(.white.opacity(sin(.pi * ph / 0.3))))
                }
            }
        case .belt:
            // 안전벨트: 눈 아래 사람 + 어깨에서 허리로 가는 띠, 주황 깜빡임
            let u = D * 0.13
            var p = Path()
            p.addEllipse(in: CGRect(x: below.x - u * 0.42, y: below.y - u * 1.25, width: u * 0.84, height: u * 0.84))
            p.move(to: CGPoint(x: below.x - u * 1.05, y: below.y + u * 1.0))
            p.addQuadCurve(to: CGPoint(x: below.x + u * 1.05, y: below.y + u * 1.0), control: CGPoint(x: below.x, y: below.y - u * 0.75))
            p.move(to: CGPoint(x: below.x - u * 0.55, y: below.y - u * 0.05))
            p.addLine(to: CGPoint(x: below.x + u * 0.6, y: below.y + u * 1.0))
            ctx.stroke(p, with: .color(Palette.amber.opacity(blink(4))), style: round)
        case .lost:
            // 연결 없음: 눈 위 회색 신호 기호에 빗금
            var p = Path()
            for r in [D * 0.075, D * 0.13] {
                for (from, to) in [(140.0, 220.0), (-40.0, 40.0)] {
                    for j in 0...12 {
                        let deg = from + (to - from) * Double(j) / 12
                        let q = CGPoint(x: above.x + r * CGFloat(cos(deg * .pi / 180)), y: above.y + r * CGFloat(sin(deg * .pi / 180)))
                        if j == 0 { p.move(to: q) } else { p.addLine(to: q) }
                    }
                }
            }
            let d = D * 0.024
            p.addEllipse(in: CGRect(x: above.x - d, y: above.y - d, width: d * 2, height: d * 2))
            p.move(to: CGPoint(x: above.x - D * 0.15, y: above.y + D * 0.11))
            p.addLine(to: CGPoint(x: above.x + D * 0.15, y: above.y - D * 0.11))
            ctx.stroke(p, with: .color(Palette.sub), style: round)
        default:
            break
        }
    }

    /// 문 열림 표시: 위에서 본 차(앞이 위) — 열린 문은 몸통 옆으로 벌어진 주황 선, 프렁크·트렁크는 앞뒤로 들린 주황 덮개
    /// mask 비트: 0 운전석, 1 조수석, 2 운전석 뒤, 3 조수석 뒤, 4 프렁크, 5 트렁크
    private static func carIcon(_ ctx: GraphicsContext, at c: CGPoint, D: CGFloat, mask: Int, lw: CGFloat, alpha: Double) {
        let cw = D * 0.24, ch = D * 0.42
        let body = CGRect(x: c.x - cw / 2, y: c.y - ch / 2, width: cw, height: ch)
        let st = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
        ctx.stroke(Path(roundedRect: body, cornerRadius: cw * 0.4), with: .color(.white.opacity(0.8)), style: st)
        ctx.stroke(Path(roundedRect: body.insetBy(dx: cw * 0.2, dy: ch * 0.26), cornerRadius: cw * 0.14),
                   with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: lw * 0.7, lineCap: .round, lineJoin: .round))
        var p = Path()
        let len = ch * 0.3, ang = 0.95                 // 문 길이, 벌어진 각도(라디안)
        for k in 0..<4 where mask & (1 << k) != 0 {
            let left = k % 2 == 0
            let x0 = left ? body.minX : body.maxX
            let y0 = k < 2 ? c.y - ch * 0.2 : c.y + ch * 0.08
            p.move(to: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x0 + (left ? -1 : 1) * CGFloat(sin(ang)) * len, y: y0 + CGFloat(cos(ang)) * len))
        }
        if mask & 16 != 0 {
            p.addRoundedRect(in: CGRect(x: body.minX + cw * 0.14, y: body.minY - ch * 0.2, width: cw * 0.72, height: ch * 0.1),
                             cornerSize: CGSize(width: 3, height: 3))
        }
        if mask & 32 != 0 {
            p.addRoundedRect(in: CGRect(x: body.minX + cw * 0.14, y: body.maxY + ch * 0.1, width: cw * 0.72, height: ch * 0.1),
                             cornerSize: CGSize(width: 3, height: 3))
        }
        ctx.stroke(p, with: .color(Palette.amber.opacity(alpha)), style: StrokeStyle(lineWidth: lw * 1.3, lineCap: .round, lineJoin: .round))
    }

    private static func text(_ ctx: GraphicsContext, _ s: String, _ size: CGFloat, _ col: Color, at p: CGPoint, alpha: Double = 1) {
        var g = ctx
        g.opacity = max(0, min(1, alpha))
        g.draw(Text(s).font(.system(size: size, weight: .heavy, design: .rounded)).foregroundColor(col), at: p)
    }

    private static func drawFX(_ g: GraphicsContext, c: Clip, t: Double, D: CGFloat, sep: CGFloat, now: Double,
                               W: CGFloat, H: CGFloat, cx: CGFloat, cy: CGFloat, shut: Double) {
        let fx = c.fx
        if fx.contains(.question) {
            let bob = CGFloat(sin(now * 2.4)) * D * 0.04
            text(g, "?", D * 0.5, .white, at: CGPoint(x: -sep - D * 0.62, y: -D * 0.62 + bob))
        }
        if fx.contains(.exclaim) {
            let pop = 1 + 0.12 * CGFloat(abs(sin(now * 5)))
            text(g, "!", D * 0.55 * pop, Palette.amber, at: CGPoint(x: sep + D * 0.68, y: -D * 0.6))
        }
        if fx.contains(.zzz) || (fx.contains(.dozeZ) && shut > 0) {
            let zk = fx.contains(.zzz) ? 1 : shut
            for k in 0..<3 {
                let ph = (now * 0.35 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                text(g, "z", D * CGFloat(0.16 + 0.14 * ph), .white,
                     at: CGPoint(x: sep + D * (0.5 + 0.5 * CGFloat(ph)), y: -D * (0.35 + 0.8 * CGFloat(ph))), alpha: sin(.pi * ph) * zk)
            }
        }
        if fx.contains(.notes) {
            for k in 0..<2 {
                let ph = (now * 0.4 + Double(k) / 2).truncatingRemainder(dividingBy: 1)
                let side: CGFloat = k == 0 ? -1 : 1
                text(g, k == 0 ? "♪" : "♫", D * 0.22, .white,
                     at: CGPoint(x: side * (sep + D * (0.55 + 0.2 * CGFloat(sin(ph * 6)))), y: -D * (0.2 + 0.7 * CGFloat(ph))),
                     alpha: sin(.pi * ph) * 0.9)
            }
        }
        if fx.contains(.sweat) {
            let ph = (now * 0.5).truncatingRemainder(dividingBy: 1)
            text(g, "💧", D * 0.2, .white, at: CGPoint(x: sep + D * 0.55, y: -D * 0.4 + D * 0.35 * CGFloat(ph)), alpha: 1 - ph * 0.7)
        }
        if fx.contains(.sparkle) {
            let spots: [CGPoint] = [CGPoint(x: -sep - D * 0.6, y: -D * 0.5), CGPoint(x: sep + D * 0.62, y: -D * 0.45),
                                    CGPoint(x: -sep - D * 0.45, y: D * 0.5), CGPoint(x: sep + D * 0.5, y: D * 0.55)]
            for (k, s) in spots.enumerated() {
                let a = abs(sin(now * 3 + Double(k) * 1.3))
                text(g, "✦", D * 0.16 * CGFloat(0.6 + 0.6 * a), Color(red: 1, green: 0.92, blue: 0.6), at: s, alpha: a)
            }
        }
        if fx.contains(.hearts) {
            for k in 0..<2 {
                let ph = (now * 0.45 + Double(k) / 2).truncatingRemainder(dividingBy: 1)
                text(g, "♥", D * 0.2, Color(red: 1, green: 0.45, blue: 0.6),
                     at: CGPoint(x: (k == 0 ? -1 : 1) * (sep + D * 0.5), y: -D * (0.3 + 0.7 * CGFloat(ph))), alpha: sin(.pi * ph))
            }
        }
        if fx.contains(.bolt) {
            let a = 0.55 + 0.45 * abs(sin(now * 2.2))
            text(g, "⚡", D * CGFloat(0.3 + 0.06 * a), FaceLibrary.green, at: CGPoint(x: 0, y: -D * 0.78), alpha: a)
        }
        if fx.contains(.orbit) {
            // 동작 시각에 맞춰 화면 가장자리를 한 바퀴 (눈동자도 같은 속도로 돎) — 얼굴 기준 좌표라 화면 좌표로 되돌려 그림
            let ph = (t / 6).truncatingRemainder(dividingBy: 1)
            let a = ph * 2 * .pi - .pi / 2
            let px = W / 2 + (W / 2 - 24) * CGFloat(cos(a)) - cx
            let py = H / 2 + (H / 2 - 24) * CGFloat(sin(a)) - cy
            g.drawLayer { l in
                l.addFilter(.blur(radius: 14))
                l.fill(Path(ellipseIn: CGRect(x: px - 22, y: py - 22, width: 44, height: 44)), with: .color(FaceLibrary.blue.opacity(0.9)))
            }
        }
    }
}
