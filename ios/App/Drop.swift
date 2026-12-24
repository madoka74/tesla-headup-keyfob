import SwiftUI
import QuartzCore

// 물방울 캐릭터 (v1.0.23) — 설계·이름표는 docs/droplet.md
// 고르기는 왕눈이와 같음: 상황 → 감정 → 동작 이름, 방향 보기, 아이템, 테두리(변마다), 배경 (FaceDirector가 그대로 정함).
// 다른 점은 그리는 쪽. 물방울에는 미리 만든 그림(키프레임)이 없고, 동작 이름마다 '성분을 어떻게 섞을지'(DropAct, DropLibrary.swift)만 있음.
// 성분: 크기·길쭉함·쏠림·기울기·자리·뾰족함·처짐·표면 물결·끓음·떨림·속빛·볼빛·어두움·갈라진 방울·작은 방울(눈물·땀·거품·물보라 등)·색.
// 각 성분이 정해진 범위 안에서 그때그때 무작위로 값을 고르고 스프링으로 따라가서, 같은 동작도 매번 다르게 즉흥으로 조립되고
// 동작이 바뀌어도 지금 모양에서 이어서 움직임(뚝 끊기지 않음).
// 모양은 메타볼 장(field): 가까운 방울끼리 끈적하게 이어져서 둘·셋으로 갈라졌다 다시 합쳐지는 것이 저절로 자연스러움.

// MARK: 재료

/// 한 번 하는 움직임 (동작의 정해진 때에)
enum DropKick {
    case jump(Double)          // 위로 튐 (내려오며 납작했다 출렁임)
    case pop(Double)           // 순간 부풀었다 돌아옴
    case squash(Double)        // 순간 납작
    case stretch(Double)       // 순간 길쭉
    case ripple(Double)        // 표면 출렁임
    case sink(Double)          // 아래로 툭 (끄덕·인사)
    case lean(Double)          // 옆으로 휙 (윙크)
    case spit                  // 작은 방울을 위로 튀겼다 다시 받아 합침 (느낌표)
    case splash(Int)           // 물보라
    case jolt                  // 찌릿: 떨림 + 위로 뾰족
    case shiver(Double)        // 잠깐 떨림 (초)
    case emit(DropEmit)        // 작은 것 하나
    case gaze(Double, Double, Double)   // 잠깐 속빛을 (x, y)로 (초)
}

/// 갈라지기 (방울 2~3개)
enum DropSplit {
    case twin(gap: Double, bounce: Bool, every: ClosedRange<Double>?)  // 둘로 갈라짐. every가 있으면 갈라졌다 합쳤다
    case burst(n: Int, at: Double, hold: Double)                      // 확 흩어졌다 다시 모임
    case bud(deg: Double, dist: Double, r: Double)                   // 작은 방울 하나가 곁에 떠 있음 (0도 위, 90도 오른쪽)
    case orbit(n: Int, speed: Double)                                // 작은 방울들이 주위를 돎
    case peek(at: Double, hold: Double)                              // 잠깐 작은 방울이 옆으로 빼꼼
}

/// 작은 것들
enum DropEmit {
    case tear, sweat, drip, spit, peel, poke     // 물 (몸과 이어졌다 떨어짐)
    case bubble, steam, zzz, snot, glint, heart, splash
    case trail                                   // 빨리 움직일 때 뒤로 흩어지는 작은 방울 (v1.0.24)
    case rain                                    // 빗방울: 위에서 떨어져 몸에 붙었다 스며듦 (v1.0.28)
    var water: Bool {
        switch self {
        case .tear, .sweat, .drip, .spit, .peel, .poke, .rain: return true
        default: return false
        }
    }
}

/// 동작 재료 하나. 범위는 그때마다 무작위로 고르는 폭, every는 다시 고르는 간격(초). 좌우는 동작마다 무작위로 뒤집힘
enum DropMove {
    case pose(size: ClosedRange<Double>, st: ClosedRange<Double>, lean: ClosedRange<Double>, tilt: ClosedRange<Double>,
              x: ClosedRange<Double>, y: ClosedRange<Double>, every: ClosedRange<Double>)
    case wander(x: Double, y: Double, every: ClosedRange<Double>)       // 자리 떠돌기
    case sway(x: Double, lean: Double, tilt: Double, period: Double)    // 좌우로 흔들
    case bob(Double, period: Double)                                    // 위아래 둥실
    case hop(Double, every: ClosedRange<Double>)                        // 아무 때나 통통
    case beat(Double, period: Double)                                   // 박자 맞춰 통통
    case pulse(Double, period: Double, double: Bool)                    // 부풀었다 줄었다 (double: 두근두근)
    case twitch(st: Double, size: Double, every: ClosedRange<Double>)   // 아무 때나 움찔
    case alternate(x: Double, lean: Double, tilt: Double, every: ClosedRange<Double>)  // 이쪽 저쪽 번갈아
    case doze(every: ClosedRange<Double>, startle: Bool)                // 스르르 내려앉다 번쩍
    case shiver(Double)                                                 // 떨림
    case wobble(Double)                                                 // 표면 물결 (−면 단단히)
    case boil(Double)                                                   // 표면 끓음
    case tip(Double, deg: Double)                                       // 한쪽 뾰족 (0도 위, 90도 오른쪽)
    case tipGaze(Double)                                                // 속빛 쪽으로 뾰족
    case sag(Double)                                                    // 아래로 처짐
    case gaze(x: ClosedRange<Double>, y: ClosedRange<Double>, every: ClosedRange<Double>)  // 속빛(눈길) 자리
    case glow(Double)                                                   // 속빛 밝기
    case dim(Double)                                                    // 어두워짐
    case blush(Double)                                                  // 볼빛(분홍)
    case swirl(Double)                                                  // 속에서 소용돌이
    case split(DropSplit)
    case roam(x: ClosedRange<Double>, y: ClosedRange<Double>, every: ClosedRange<Double>)   // 화면 어디로 옮겨 갈지 (v1.0.24, 화면 쓸 수 있는 폭의 비율. x는 좌우 무작위)
    case emit(DropEmit, every: ClosedRange<Double>)
    case at(Double, DropKick)                                           // 동작 시작 뒤 이때 한 번 (loop가 있으면 그 간격마다)
}

/// 동작 하나 = 재료 목록. 이름은 왕눈이 동작 이름과 같음 (1:1)
struct DropAct {
    let name: String
    let moves: [DropMove]
    var loop = 0.0          // at 재료를 되풀이하는 간격 (0이면 한 번)
    init(_ name: String, loop: Double = 0, _ moves: [DropMove]) { self.name = name; self.loop = loop; self.moves = moves }
}

/// 방향 보기 하나. 이름은 왕눈이 방향 보기 이름과 같음
struct DropLook {
    let name: String
    var reach = 1.0, glance = 0.0, tilt = 0.0, sweep = 0.0, shoulder = 0.0, bob = 0.0
    var pod = false, check = false
    init(_ name: String, reach: Double = 1, glance: Double = 0, tilt: Double = 0, sweep: Double = 0,
         shoulder: Double = 0, bob: Double = 0, pod: Bool = false, check: Bool = false) {
        self.name = name; self.reach = reach; self.glance = glance; self.tilt = tilt; self.sweep = sweep
        self.shoulder = shoulder; self.bob = bob; self.pod = pod; self.check = check
    }
}

/// 감정마다 바탕: 모양·출렁임·색
struct DropMood {
    var size = 1.0, st = 0.0, y = 0.0, sag = 0.0, wob = 0.012
    var w = 11.0, z = 0.42          // 스프링 빠르기·덜 출렁임
    var tint = (0.45, 0.76, 1.0)    // 물 색
    var bright = 1.0, glow = 0.0
    var roamY = 0.0                 // 화면에서 머무는 높이 쪽으로 (+ 아래, − 위) (v1.0.24)
}

// MARK: 엔진

/// 물방울 하나의 상태. 매 장면 FaceDirector.Frame을 읽고 성분을 고르고 움직임
final class DropEngine {
    static let shared = DropEngine()
    /// 물방울일 때 감정을 바꾸는 빠르기 (왕눈이는 1)
    static let directorPace = 2.0
    /// v1.0.24 형선 님 의견: 움직임 폭·빠르기를 크게. 재료표 값에 곱함
    static let gPos = 2.5, gShape = 1.75, gKick = 1.6, gTilt = 1.6, gEvery = 0.7
    /// 메타볼 장: 반지름의 K배까지 닿음, 문턱값 = 혼자일 때 반지름 1에서의 값
    static let K = 1.75
    static let T: Double = { let a = 1 - 1 / (DropEngine.K * DropEngine.K); return a * a * a }()
    static let N = 96               // 표면 각도 칸

    struct Spring {
        var x: Double, v = 0.0
        init(_ x: Double) { self.x = x }
        mutating func go(_ t: Double, _ w: Double, _ z: Double, _ dt: Double) {
            v += (w * w * (t - x) - 2 * z * w * v) * dt
            x += v * dt
        }
    }
    struct Sat { var x = Spring(0), y = Spring(0), r = Spring(0) }
    struct Bit {
        var kind: DropEmit
        var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0
        var r = 0.1, r0 = 0.1, r1 = 0.1
        var age = 0.0, life = 2.0
        var ang = 0.0, angV = 0.0     // 표면에 붙어 있을 때 각도(도, 0 오른쪽 90 아래)
        var hold = 0.0                // 이때까지 표면에 붙어 있음
        var out = 0.0                 // 표면에서 바깥으로 나온 정도
        var free = false              // 몸의 장에서 떨어져 따로 그림
        var seed = 0.0
    }
    struct Ripple { var t0: Double, a: Double, n: Double, ph: Double }
    struct MoveState { var next = 0.0, v = [0.0, 0, 0, 0, 0, 0], ph = 0.0, side = 1.0, fired = -1, p0 = 0.0, p1 = 0.0, per = 1.0 }
    struct Target {
        var size = 1.0, st = 0.0, lean = 0.0, tilt = 0.0, x = 0.0, y = 0.0
        var tipX = 0.0, tipY = 0.0, tipGaze = 0.0, sag = 0.0
        var gx = 0.0, gy = 0.0, glow = 0.0, blush = 0.0, dim = 0.0
        var wob = 0.0, boil = 0.0, shiver = 0.0, swirl = 0.0
        var split: DropSplit? = nil
        var balance = 0.0
    }

    // 동작
    private var clock = 0.0
    private var last = 0.0
    private var actName = "", actSerial = -1, actStart = 0.0
    private var act = DropLibrary.fallback
    private var mood = DropMood()
    private var ms: [MoveState] = []
    private var sign = 1.0
    private var lookName = "", lookSerial = -1, lookStart = 0.0, lookDir: Dir?
    private var curLook: DropLook?
    // 성분 (스프링)
    private var px = Spring(0), py = Spring(0), size = Spring(1), st = Spring(0), lean = Spring(0), tilt = Spring(0)
    private var tipX = Spring(0), tipY = Spring(0), sagS = Spring(0)
    private var gx = Spring(0), gy = Spring(0), glowS = Spring(0), blushS = Spring(0), dimS = Spring(0)
    private var wobA = 0.012, boilA = 0.0, swirlA = 0.0, shiverA = 0.0
    private var ph = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    private var ripples: [Ripple] = []
    private var sats = [Sat(), Sat(), Sat()]
    private var twinOn = true, twinNext = 0.0
    private var shiverUntil = 0.0
    private var gazeKick: (x: Double, y: Double, until: Double)?
    private var itemNext: [Int: Double] = [:]
    private var musicNext = 0.0
    private var tint = (0.45, 0.76, 1.0)
    // 화면 위 자리 (v1.0.24: 가운데에만 있지 않고 상황마다 화면 전체를 씀)
    var halfW = 3.5, halfH = 1.85            // 화면 반 너비·반 높이 (단위 R). 그리기가 매 장면 넣음
    private var stX = Spring(0), stY = Spring(0)
    private var roamNext = 0.0, roamT = (x: 0.0, y: 0.0)
    private var roamOv: (x: ClosedRange<Double>, y: ClosedRange<Double>, every: ClosedRange<Double>)?
    private var altStage: Double?
    private var lastSit: Situation?
    private var lookMode = 0                 // 방향 볼 때: 0 그쪽으로 감, 1 그쪽으로 넓게 퍼짐, 2 작은 방울을 그쪽 끝까지 보냄
    private var scoutTarget: (Double, Double, Double)?
    private var flourishNext = 0.0, lastFlourish = -1
    private var puddleUntil = 0.0, scatterUntil = 0.0
    private var pending: [(Double, DropKick)] = []
    private var trailNext = 0.0
    private var trailDir: (Double, Double)?
    // v1.0.28 관성: 차가 빨라지면 뒤(아래)로, 느려지면 앞(위)으로, 커브는 바깥쪽으로 쏠림. 무리 자리 위에 따로 더함
    private var inX = Spring(0), inY = Spring(0)
    private var vF = 0.0, vPrev: Double?
    private(set) var aLong = 0.0, aLat = 0.0       // m/s² (앞 +, 오른쪽 +)
    private var acc = (x: 0.0, y: 0.0)              // 화면 기준 가속 (오른쪽 +, 아래 +)
    private var hardBrake = false, hardGo = false
    private var inOff = (x: 0.0, y: 0.0)            // 실제로 더한 관성 자리 (화면 끝을 넘지 않게 줄인 값)
    // v1.0.28 인사
    private var greetSerial = 0, greetKind = 0, greetStart = -100.0, greetVar = 0, greetScale = 1.0
    private var lastGreet = [-1, -1, -1]
    // v1.0.28 충전 채우기
    private var fillS = Spring(0)
    private var wasCharging = false
    private(set) var fill = 0.0, fillPh = 0.0
    // v1.0.28 비·밤
    private var rainNext = 0.0
    private(set) var rainK = 0.0, nightK = 0.0
    // v1.0.28 집(연결 없음): 톡 치기·기울이기·소리
    private var pokes: [(x: Double, y: Double)] = []
    private(set) var rings: [(x: Double, y: Double, t: Double)] = []   // 친 곳에 퍼지는 물결
    private var homeTilt = (x: 0.0, y: 0.0)
    // v1.0.34 음악: 제자리에서 박자마다 부풀기·좌우로 살짝 기울기 (자리는 안 옮김, 몸 크기·모양에 바로 더함)
    private var mPhase = 0.0, mBeat = 0, mAmp = 1.0
    private var mRock = 0.0, mRockFrom = 0.0, mRockTo = 0.0
    private var mHits = 0, mHitT = -10.0, mHitAmp = 0.0
    private(set) var mPulse = 0.0, mSz = 0.0, mSt = 0.0, mLean = 0.0, mTilt = 0.0
    private(set) var mFlash = 0.0, mLevel = 0.0, mOn = 0.0
    private var mCol = (0.45, 0.76, 1.0), mColT = (0.45, 0.76, 1.0)
    private(set) var mHome = false
    private(set) var home = false
    /// 그리기가 넣는 화면 자리 (친 곳을 물방울 단위로 바꾸는 데 씀)
    var layout = (hx: 0.0, hy: 0.0, R: 1.0)

    // 그리기에 넘기는 값 (단위: 물방울 기본 반지름 R)
    private(set) var bits: [Bit] = []
    private(set) var rTab = [Double](repeating: 1, count: DropEngine.N)
    private(set) var bc = (x: 0.0, y: 0.0)           // 몸 가운데 (집 자리에서)
    private(set) var sz = 1.0, sx = 1.0, sy = 1.0, leanV = 0.0, tiltR = 0.0, sagV = 0.0
    private(set) var blobs: [(x: Double, y: Double, r: Double)] = []   // 장에 들어가는 둥근 방울 (갈라진 방울·물 조각)
    private(set) var color = (0.45, 0.76, 1.0)
    private(set) var glow = 0.0, blush = 0.0, dim = 0.0, swirl = 0.0, swirlPh = 0.0
    private(set) var gaze = (x: 0.0, y: 0.0)
    private(set) var jitter = (x: 0.0, y: 0.0)
    private(set) var lens = 0.0, lensPh = 0.0, moon = 0.0
    private var cosT = 1.0, sinT = 0.0

    /// 화면을 톡 친 곳 (연결 없을 때). 그리기 좌표(pt)
    func poke(_ p: CGPoint) {
        guard layout.R > 0 else { return }
        pokes.append(((Double(p.x) - layout.hx) / layout.R, (Double(p.y) - layout.hy) / layout.R))
    }
    var now: Double { clock }

    // MARK: 한 장면

    func update(_ f: FaceDirector.Frame, now: Double, ambient: (r: Double, g: Double, b: Double, k: Double)) {
        let dt = last == 0 ? 1.0 / 45 : min(0.05, max(0, now - last))
        last = now
        clock += dt

        // 새 동작
        if f.actSerial != actSerial || f.act != actName {
            actSerial = f.actSerial; actName = f.act
            act = DropLibrary.act(f.act)
            let e = f.emotion ?? DropLibrary.emotionOf[f.act] ?? .calm
            mood = DropLibrary.mood(e)
            actStart = clock
            sign = Bool.random() ? 1 : -1
            ms = act.moves.map { _ -> MoveState in
                var s = MoveState()
                s.ph = Double.random(in: 0..<(2 * .pi)); s.per = Double.random(in: 0.88...1.12); s.side = sign
                return s
            }
            twinOn = true; twinNext = 0
        }
        // 새 방향 보기
        if f.look != lookDir || f.lookAct != lookName || f.lookSerial != lookSerial {
            if f.look != nil && (f.look != lookDir || f.lookAct != lookName) {
                lookStart = clock
                if f.look != lookDir {
                    let u = Double.random(in: 0..<1)
                    lookMode = u < 0.45 ? 0 : (u < 0.75 ? 1 : 2)
                }
            }
            lookDir = f.look; lookName = f.lookAct; lookSerial = f.lookSerial
            curLook = f.look == nil ? nil : DropLibrary.look(f.lookAct)
        }

        let pace = DropEngine.pace(f.sit)
        let t = (clock - actStart) * pace
        roamOv = nil; altStage = nil; scoutTarget = nil
        if f.sit != lastSit { lastSit = f.sit; roamNext = 0; flourishNext = clock + Double.random(in: 3...6) }
        // 미뤄 둔 한 번 움직임
        if !pending.isEmpty {
            let due = pending.filter { $0.0 <= clock }
            pending.removeAll { $0.0 <= clock }
            for p in due { kick(p.1) }
        }
        var T = Target()
        T.size = mood.size; T.st = mood.st; T.y = mood.y; T.sag = mood.sag; T.wob = mood.wob; T.glow = mood.glow
        T.gx = 0; T.gy = -0.1

        // 1) 동작 재료
        for k in act.moves.indices { apply(act.moves[k], k, t, &T) }
        // 2) 방향 보기 (왕눈이처럼 감정 위에 얹음)
        podTarget = nil
        if let L = curLook, let d = lookDir, f.lookW > 0.001 { applyLook(L, d, Double(f.lookW), clock - lookStart, &T) }
        // 3) 아이템
        applyItems(f, &T)
        // 3-1) v1.0.28: 탈 때 인사·내릴 때 마무리, 집(연결 없음)에서 톡·기울이기·소리, 관성, 충전 채우기, 비
        applyGreet(f, &T)
        applyHome(f, dt, &T)
        applyInertia(f, dt, &T)
        applyMusic(f, dt, &T)
        updateFill(f, dt)
        updateRain(f, dt)
        // 4) 화면 위 자리: 상황·감정·방향·큰 몸짓에 따라 화면 전체로 옮겨 다님 (v1.0.24)
        updateStage(f, pace, &T)
        // 5) 핸들·속도
        let steer = Double(f.steer)
        T.x += steer * 0.12; T.lean += steer * 0.12; T.tilt += steer * 7
        T.wob += 0.014 * f.speed; T.st -= 0.03 * f.speed
        if let g = gazeKick { if clock < g.until { T.gx = g.x; T.gy = g.y } else { gazeKick = nil } }
        if T.tipGaze != 0 {
            let m = max(0.15, hypot(T.gx, T.gy))
            T.tipX += T.tipGaze * T.gx / m; T.tipY += T.tipGaze * T.gy / m
        }

        // 스프링 (두 번 나눠 계산해 튀지 않게)
        let w = mood.w * 1.35 * (0.75 + 0.25 * pace), z = mood.z
        let stT = max(-0.65, min(0.75, T.st))
        for _ in 0..<2 {
            let h = dt / 2
            px.go(T.x, w, z, h); py.go(T.y, w, z, h)
            size.go(max(0.55, min(1.6, T.size)), w, z, h); st.go(stT, w, z, h)
            lean.go(max(-0.6, min(0.6, T.lean)), w, z, h); tilt.go(max(-30, min(30, T.tilt)), w * 0.9, z, h)
            tipX.go(max(-0.8, min(0.8, T.tipX)), w, 0.6, h); tipY.go(max(-0.8, min(0.8, T.tipY)), w, 0.6, h)
            sagS.go(max(0, min(0.55, T.sag)), w * 0.7, 0.7, h)
            let sw = stageW * (0.8 + 0.2 * pace) * ((f.sit?.urgent ?? false) ? 1.6 : 1)
            stX.go(stageT.0, sw, 0.62, h); stY.go(stageT.1, sw, 0.62, h)
            inX.go(inT.x, inW, inZ, h); inY.go(inT.y, inW, inZ, h)
            gx.go(max(-1, min(1, T.gx)), w * 1.2, 0.75, h); gy.go(max(-1, min(1, T.gy)), w * 1.2, 0.75, h)
            glowS.go(T.glow, 5, 1, h); blushS.go(T.blush, 4, 1, h); dimS.go(T.dim, 4, 1, h)
        }
        let a = min(1, dt * 3)
        wobA += (max(0.004, T.wob) - wobA) * a
        boilA += (T.boil - boilA) * a
        swirlA += (T.swirl - swirlA) * a
        shiverA += (T.shiver + (clock < shiverUntil ? 0.007 : 0) - shiverA) * min(1, dt * 8)
        swirlPh += dt * swirlA
        for n in ph.indices { ph[n] += dt * (1.1 + 0.55 * Double(n + 2)) * (1 + boilA * 12) * (0.75 + 0.25 * pace) }
        ripples.removeAll { clock - $0.t0 > 1.8 }

        // 색: 감정 색에 테두리 빛을 조금 섞음 (테두리 빛이 물에 비친 듯)
        var tc = mood.tint
        let k = ambient.k * 0.34
        tc = (tc.0 + (ambient.r - tc.0) * k, tc.1 + (ambient.g - tc.1) * k, tc.2 + (ambient.b - tc.2) * k)
        if blushS.x > 0.01 { let b = blushS.x * 0.18; tc = (tc.0 + (1.0 - tc.0) * b, tc.1 + (0.62 - tc.1) * b, tc.2 + (0.82 - tc.2) * b) }
        // v1.0.29 음악 색: 집에서만 두 마디마다 다른 색 쪽으로 천천히 (v1.0.30) (차에서는 테두리 색이 상태를 알려 주므로 몸 색은 안 바꾸고 밝기만)
        if mHome && mOn > 0.01 {
            mCol = (mCol.0 + (mColT.0 - mCol.0) * min(1, dt * 0.6), mCol.1 + (mColT.1 - mCol.1) * min(1, dt * 0.6), mCol.2 + (mColT.2 - mCol.2) * min(1, dt * 0.6))
            let mk = mOn * (0.3 + 0.06 * mFlash)
            tc = (tc.0 + (mCol.0 - tc.0) * mk, tc.1 + (mCol.1 - tc.1) * mk, tc.2 + (mCol.2 - tc.2) * mk)
        }
        let ca = min(1, dt * 2.5)
        tint = (tint.0 + (tc.0 - tint.0) * ca, tint.1 + (tc.1 - tint.1) * ca, tint.2 + (tc.2 - tint.2) * ca)
        let br = mood.bright * (1 - 0.5 * max(0, dimS.x)) * (1 + 0.06 * min(1.3, mPulse))
        color = (tint.0 * br, tint.1 * br, tint.2 * br)
        glow = max(0, glowS.x); blush = max(0, blushS.x); dim = max(0, dimS.x); swirl = swirlA
        gaze = (gx.x, gy.x)
        let jk = clock * 1
        jitter = (shiverA * 8 * sin(jk * 47), shiverA * 6 * sin(jk * 61))

        // 몸 모양
        updateShape(T, t)
        // 갈라진 방울
        updateSats(T, t, dt)
        // 작은 것들
        updateBits(dt)
    }

    /// 상황마다 빠르기: 급하면 빠르게, 잠들면 느리게
    static func pace(_ s: Situation?) -> Double {
        guard let s else { return 1 }
        // v1.0.24: 전체로 더 빠르게 (예전 1.45 / 0.7 / 0.85 / 1.0 / 1.15)
        if s.urgent { return 1.8 }
        switch s {
        case .asleep: return 0.85
        case .lost: return 1.0
        case .fsd, .parked, .charging, .waiting: return 1.25
        default: return 1.45
        }
    }

    // MARK: 재료 적용

    private func pick(_ r: ClosedRange<Double>) -> Double { r.lowerBound == r.upperBound ? r.lowerBound : Double.random(in: r) }
    /// 다시 고르는 간격: 재료표 값보다 짧게 (v1.0.24, 더 빠르게)
    private func ev(_ r: ClosedRange<Double>) -> Double { pick(r) * DropEngine.gEvery }

    private func apply(_ m: DropMove, _ k: Int, _ t: Double, _ T: inout Target) {
        var s = ms[k]
        defer { ms[k] = s }
        switch m {
        case let .pose(sz0, st0, le, ti, x, y, every):
            if t >= s.next { s.v = [pick(sz0), pick(st0), pick(le), pick(ti), pick(x), pick(y)]; s.next = t + ev(every) }
            T.size *= 1 + (s.v[0] - 1) * DropEngine.gShape; T.st += s.v[1] * DropEngine.gShape; T.lean += sign * s.v[2] * DropEngine.gShape
            T.tilt += sign * s.v[3] * DropEngine.gTilt; T.x += sign * s.v[4] * DropEngine.gPos; T.y += s.v[5] * DropEngine.gPos
        case let .wander(x, y, every):
            if t >= s.next { s.v[0] = Double.random(in: -x...x); s.v[1] = Double.random(in: -y...y); s.next = t + ev(every) }
            T.x += s.v[0] * DropEngine.gPos; T.y += s.v[1] * DropEngine.gPos
        case let .sway(x, le, ti, period):
            let u = sin(2 * .pi * t / (period * 0.8 * s.per) + s.ph)
            T.x += sign * x * u * DropEngine.gPos; T.lean += sign * le * u * DropEngine.gShape; T.tilt += sign * ti * u * DropEngine.gTilt
        case let .bob(amp, period):
            let u = sin(2 * .pi * t / (period * 0.8 * s.per) + s.ph)
            T.y += amp * 2.2 * u; T.st -= amp * 2 * u
        case let .hop(h, every):
            if s.next == 0 { s.next = t + Double.random(in: 0.05...0.3) }
            if t >= s.next { kick(.jump(h * Double.random(in: 0.8...1.2))); s.next = t + ev(every) }
        case let .beat(h, period):
            if s.next == 0 { s.next = t + 0.05 }
            if t >= s.next { kick(.jump(h)); s.next += period }
        case let .pulse(a, period, dbl):
            var u = t / (period * 0.8 * s.per) + s.ph / (2 * .pi)
            u -= floor(u)
            let v: Double
            if dbl {
                func bump(_ c: Double) -> Double { let d = max(0, 1 - abs(u - c) / 0.11); return d * d }
                v = bump(0.1) + 0.75 * bump(0.33)
            } else {
                v = 0.5 - 0.5 * cos(2 * .pi * u)
            }
            T.size *= 1 + a * 1.8 * v
        case let .twitch(sv, zv, every):
            if s.next == 0 { s.next = t + pick(every) * 0.5 }
            if t >= s.next { st.v += sv * 9 * DropEngine.gKick; size.v += zv * 9 * DropEngine.gKick; s.next = t + ev(every) }
        case let .alternate(x, le, ti, every):
            if s.next == 0 { s.next = t + ev(every) }
            if t >= s.next { s.side = -s.side; s.next = t + ev(every) }
            T.x += s.side * x * DropEngine.gPos; T.lean += s.side * le * DropEngine.gShape; T.tilt += s.side * ti * DropEngine.gTilt
            T.gx = s.side * 0.62; T.gy = -0.05
            if x >= 0.1 { altStage = s.side * min(0.9, x * 3.4) }   // 크게 번갈아 가는 동작은 화면 이쪽 끝 저쪽 끝까지
        case let .doze(every, startle):
            if s.p1 == 0 { s.p0 = t; s.p1 = pick(every) }
            let u = (t - s.p0) / s.p1
            if u >= 1 {
                kick(.jump(startle ? 0.45 : 0.18)); kick(.ripple(startle ? 0.09 : 0.04))
                if startle { glowS.v += 4 }
                s.p0 = t; s.p1 = pick(every)
            } else {
                let e = pow(max(0, u), 1.6)
                T.y += 0.16 * e; T.st -= 0.3 * e; T.dim += 0.12 * e
            }
        case let .shiver(a): T.shiver += a
        case let .wobble(a): T.wob += a
        case let .boil(a): T.boil += a
        case let .tip(a, deg):
            let r = deg * .pi / 180
            T.tipX += a * 1.6 * sin(r) * sign; T.tipY += -a * 1.6 * cos(r)
        case let .tipGaze(a): T.tipGaze += a
        case let .sag(a): T.sag += a * 1.4
        case let .gaze(x, y, every):
            if t >= s.next { s.v[0] = pick(x); s.v[1] = pick(y); s.next = t + ev(every) }
            T.gx = sign * s.v[0]; T.gy = s.v[1]
        case let .glow(a): T.glow += a
        case let .dim(a): T.dim += a
        case let .blush(a): T.blush += a
        case let .swirl(a): T.swirl += a
        case let .split(sp): T.split = sp
        case let .roam(x, y, every): roamOv = (x, y, every)
        case let .emit(e, every):
            if s.next == 0 { s.next = t + ev(every) * Double.random(in: 0.2...0.7) }
            if t >= s.next { spawn(e); s.next = t + ev(every) }
        case let .at(time, kk):
            let L = act.loop
            let cycle = L > 0 ? Int(floor(t / L)) : 0
            let local = L > 0 ? t - Double(cycle) * L : t
            if local >= time && s.fired < cycle { s.fired = cycle; kick(kk) }
        }
    }

    private func applyLook(_ L: DropLook, _ d0: Dir, _ w: Double, _ lt: Double, _ T: inout Target) {
        var d: (x: Double, y: Double)
        switch d0 {
        case .left: d = (-1, 0)
        case .right: d = (1, 0)
        case .up: d = (0, -1)
        case .down: d = (0, 1)
        }
        if d0 == .down && L.shoulder != 0 {
            // 어깨 너머: 아래 대각선 (2면 5초마다 번갈아)
            let side = L.shoulder == 2 ? (sin(2 * .pi * lt / 5) >= 0 ? 1.0 : -1.0) : L.shoulder
            d = (side * 0.75, 0.66)
        }
        var ext = L.reach
        if L.glance > 0 { ext *= 0.3 + 0.7 * (0.5 + 0.5 * cos(2 * .pi * lt / L.glance)) }
        if L.check {
            // 보고 → 살짝 돌아왔다 → 더 크게 다시 봄
            let keys: [(Double, Double)] = [(0, 1), (0.6, 1), (0.9, 0.35), (1.4, 1.15), (2.2, 1)]
            var v = 1.0
            for i in 0..<(keys.count - 1) where lt >= keys[i].0 && lt < keys[i + 1].0 {
                let u = (lt - keys[i].0) / (keys[i + 1].0 - keys[i].0)
                let e = u * u * (3 - 2 * u)
                v = keys[i].1 + (keys[i + 1].1 - keys[i].1) * e
            }
            ext *= v
        }
        T.x += d.x * 0.4 * ext * w
        T.y += d.y * (d.y < 0 ? 0.2 : 0.14) * ext * w
        T.lean += d.x * 0.2 * ext * w
        T.tilt += L.tilt * (d.x != 0 ? (d.x < 0 ? -1 : 1) : 1) * w
        T.st += (d.y < -0.5 ? 0.16 : (d.y > 0.5 ? -0.13 : -0.05)) * ext * w
        T.tipX += d.x * 0.26 * ext * w; T.tipY += d.y * 0.26 * ext * w
        T.gx += (d.x * 0.85 - T.gx) * w; T.gy += (d.y * 0.85 - T.gy) * w
        if L.sweep > 0 { T.x += L.sweep * sin(2 * .pi * lt / 3) * w }
        if L.bob > 0 { let b = L.bob * sin(2 * .pi * lt / 0.8); T.x += d.x * b * w; T.y += d.y * b * w }
        podTarget = L.pod && w > 0.3 ? (d.x * 1.02, d.y * 0.92, 0.36 * w) : nil
        // v1.0.24: 보는 방식 셋 중 하나 (방향이 바뀔 때마다 무작위). 자리 옮기기는 updateStage에서
        switch lookMode {
        case 1:
            // 그쪽으로 넓게 퍼짐 (옆이면 옆으로 납작하게 흘러감, 아래면 웅덩이처럼, 위면 쭉 솟음)
            if d.y > 0.5 { T.st -= 0.45 * w; T.sag += 0.25 * w; T.y += 0.3 * w }
            else if d.y < -0.5 { T.st += 0.5 * w; T.y -= 0.3 * w }
            else { T.st -= 0.42 * w; T.lean += d.x * 0.4 * w; T.x += d.x * 0.55 * w; T.y += d.y * 0.3 * w }
            T.tipX += d.x * 0.45 * w; T.tipY += d.y * 0.45 * w
        case 2:
            // 작은 방울을 그쪽 화면 끝까지 보냈다 다시 받음
            if w > 0.3 {
                var u = lt / 1.8
                u -= floor(u)
                if u < 0.62 {
                    let g = group
                    let ex = d.x != 0 ? d.x * (halfW - 0.45) - g.x : d.x * 0.3
                    let ey = d.y != 0 ? d.y * (halfH - 0.4) - g.y : d.y * 0.3
                    scoutTarget = (ex, ey, 0.3)
                }
            }
            T.tipX += d.x * 0.3 * w; T.tipY += d.y * 0.3 * w
        default: break
        }
    }

    // MARK: 관성 (v1.0.28)

    private var inT = (x: 0.0, y: 0.0)
    private var inW = 5.5, inZ = 0.3

    /// 감정마다 쏠림 성격: 크기, 따라가는 빠르기, 덜 출렁임 (작을수록 더 출렁)
    private static func inertiaStyle(_ e: Emotion?) -> (amp: Double, w: Double, z: Double) {
        switch e ?? .calm {
        case .happy: return (1.3, 0.95, 0.2)          // 신나서 크게 출렁
        case .surprised: return (1.35, 1.15, 0.24)
        case .moved: return (1.2, 0.85, 0.26)
        case .curious: return (1.2, 1.0, 0.28)
        case .dizzy: return (1.45, 0.7, 0.16)          // 어질어질: 가장 크게 흔들흔들
        case .calm: return (1.0, 0.8, 0.34)
        case .blank: return (1.1, 0.6, 0.38)           // 멍: 늦게 따라감
        case .sleepy, .asleep: return (1.15, 0.5, 0.42) // 졸림: 축 늘어져 느릿하게
        case .sad: return (0.95, 0.55, 0.48)
        case .shy: return (0.9, 0.9, 0.34)
        case .angry: return (0.8, 1.45, 0.5)            // 화남: 단단하게 버팀
        case .focus: return (0.8, 1.25, 0.55)           // 집중: 덜 흔들림
        case .worried: return (1.1, 1.15, 0.3)
        }
    }

    /// 차 속도·핸들로 가속을 구해 물방울을 반대로 쏠리게 함. 무리 자리(상황·방향이 정한 곳)는 그대로 두고 그 위에 더함
    /// → 쏠렸다가도 하던 일(방향 보기·떠다니기)은 그대로 함. 집(연결 없음)에서는 폰을 움직이는 가속을 씀
    private func applyInertia(_ f: FaceDirector.Frame, _ dt: Double, _ T: inout Target) {
        let st = DropEngine.inertiaStyle(f.emotion)
        let moving = f.gear == "D" || f.gear == "R" || f.gear == "N"
        // 앞뒤: 속도(2km/h 단위 계단)를 부드럽게 한 뒤 미분. 후진은 방향이 반대
        let v = f.kmh / 3.6
        vF += (v - vF) * min(1, dt / 0.45)
        let dv = vPrev.map { (vF - $0) / max(dt, 0.001) } ?? 0
        vPrev = vF
        let lRaw = moving ? max(-8, min(8, dv * (f.gear == "R" ? -1 : 1))) : 0
        aLong += (lRaw - aLong) * min(1, dt / 0.25)
        // 옆: v² × tan(바퀴 각도) / 축거. 바퀴 각도 ≈ 핸들 각도 / 12 (Model Y 대략), 축거 2.89m. 오른쪽이 +
        let wheel = -f.steerDeg / 12 * .pi / 180
        let latRaw = moving && v > 1 ? max(-6, min(6, v * v * tan(wheel) / 2.89)) : 0
        aLat += (latRaw - aLat) * min(1, dt / 0.3)
        // 화면 기준 가속 (위 = 차 앞, 아래 = 차 뒤)
        var ax = aLat, ay = -aLong
        if home {
            let m = MotionFeed.shared.accel
            ax = m.x * 9.8 * 0.45; ay = m.y * 9.8 * 0.45
        }
        // 0.15 아래는 무시 (멈춰 있을 때 흔들림 없게)
        func dead(_ a: Double) -> Double { abs(a) < 0.15 ? 0 : a - 0.15 * (a > 0 ? 1 : -1) }
        ax = dead(ax); ay = dead(ay)
        let prev = acc
        acc = (ax, ay)
        // 자리: 가속 반대쪽으로 (2m/s²면 몸 반지름의 0.85배쯤, 끝으로 갈수록 덜 늚)
        func soft(_ x: Double) -> Double { 1.35 * tanh(x / 1.35) }
        let k = 0.42 * st.amp
        inT = (soft(-k * ax), soft(-k * ay))
        inW = 5.5 * st.w * (0.8 + 0.2 * DropEngine.pace(f.sit))
        inZ = st.z
        // 모양: 가속 반대쪽으로 꼬리가 늘어남(가속 = 뒤로 늘어남), 옆으로 쏠리면 위가 바깥으로 기울고 넓적해짐
        let mag = hypot(ax, ay)
        if mag > 0.01 {
            T.tipX += soft(-ax * 0.16 * st.amp) * 0.6; T.tipY += soft(-ay * 0.16 * st.amp) * 0.6
            T.lean += max(-0.45, min(0.45, -ax * 0.13 * st.amp))
            T.st += max(-0.3, min(0.3, (abs(ay) - abs(ax)) * 0.1 * st.amp))
            T.wob += min(0.03, mag * 0.006)
        }
        // 확 바뀌는 순간: 출렁 + 감정에 맞는 작은 반응
        let jerk = hypot(ax - prev.x, ay - prev.y) / max(dt, 0.001)
        if jerk > 6 { ripple(min(0.1, 0.02 + jerk * 0.003)) }
        let e = f.emotion ?? .calm
        if !home {
            if aLong < -2.0 && !hardBrake {
                // 세게 멈춤: 앞으로 쏠리며 앞쪽(위)으로 물보라
                hardBrake = true
                kick(.ripple(0.09))
                for _ in 0..<(e == .happy || e == .surprised ? 8 : 4) { spawnForward() }
                if e == .worried || e == .surprised { kick(.shiver(0.4)) }
                if e == .angry { kick(.squash(0.2)) }
            } else if aLong > -1.2 { hardBrake = false }
            if aLong > 1.6 && !hardGo {
                // 세게 나감: 뒤(아래)로 작은 방울이 흩날림, 즐거우면 반짝
                hardGo = true
                for _ in 0..<5 { trailDir = (0, -3); spawn(.trail) }
                trailDir = nil
                if e == .happy || e == .moved || e == .curious { spawn(.glint); spawn(.glint) }
            } else if aLong < 0.8 { hardGo = false }
        }
    }

    /// 세게 멈출 때 앞(위)으로 튀는 물보라
    private func spawnForward() {
        guard bits.count < 40 else { return }
        var b = Bit(kind: .splash)
        let a = Double.random(in: -130 ... -50)
        let p = surface(a, 0.95)
        b.x = bc.x + p.x; b.y = bc.y + p.y
        let v = Double.random(in: 2.2...3.6), r = a * .pi / 180
        b.vx = cos(r) * v * 0.6; b.vy = sin(r) * v - 0.6
        b.r = Double.random(in: 0.035...0.06); b.free = true; b.life = Double.random(in: 0.7...1.1)
        bits.append(b)
    }

    // MARK: 탈 때 인사·내릴 때 마무리 (v1.0.28)

    private func applyGreet(_ f: FaceDirector.Frame, _ T: inout Target) {
        if f.greetSerial != greetSerial {
            greetSerial = f.greetSerial
            guard f.greet != 0 else { return }
            greetKind = f.greet
            greetStart = clock
            // 셋 중 무작위, 바로 앞과 같은 것은 피함
            var v = Int.random(in: 0..<3)
            if v == lastGreet[greetKind] { v = (v + 1) % 3 }
            lastGreet[greetKind] = v
            greetVar = v
            greetScale = max(0.75, min(1.4, 0.75 + f.greetDrive / 40))
            let c = clock, s = greetScale
            func at(_ t: Double, _ k: DropKick) { pending.append((c + t, k)) }
            if greetKind == 1 {
                switch v {
                case 0:   // 바닥에서 쏙 솟아오름
                    at(0.85, .stretch(0.35)); at(0.9, .jump(0.55)); at(1.35, .splash(10))
                    at(1.4, .emit(.glint)); at(1.6, .emit(.glint)); at(1.8, .emit(.glint))
                case 1:   // 기지개: 웅크렸다 쭉 늘어나 부르르
                    at(0.45, .stretch(0.3)); at(1.7, .ripple(0.1)); at(1.7, .shiver(0.35)); at(2.05, .pop(0.2))
                    at(2.1, .emit(.glint)); at(2.3, .emit(.glint))
                default:  // 흩어져 있다 반갑게 모여듦
                    scatterUntil = clock + 1.0
                    at(1.0, .pop(0.25)); at(1.0, .ripple(0.12)); at(1.5, .emit(.heart)); at(1.2, .emit(.glint))
                }
            } else {
                switch v {
                case 0:   // 꾸벅 인사 두 번, 거품 하나
                    at(0.2, .sink(0.35)); at(1.2, .sink(0.3)); at(1.9, .emit(.bubble))
                case 1:   // 휴~ 납작하게 퍼졌다 다시 둥글게
                    at(0.4, .emit(.steam)); at(0.6, .emit(.steam)); at(0.8, .emit(.steam)); at(1.3, .stretch(0.25))
                    at(1.6, .emit(.glint))
                default:  // 뿌듯: 통 뛰며 물보라 (오래 달렸으면 더 크게, 하트)
                    at(0.2, .jump(0.45 * s)); at(0.6, .splash(Int(6 * s))); at(0.9, .emit(.glint)); at(1.1, .emit(.glint))
                    if f.greetDrive > 20 { at(1.3, .emit(.heart)) }
                }
            }
        }
        let gt = clock - greetStart
        func bump(_ a: Double, _ b: Double) -> Double {
            guard gt > a && gt < b else { return 0 }
            return sin(.pi * (gt - a) / (b - a))
        }
        func fall(_ b: Double) -> Double { gt < b ? 1 - gt / b : 0 }
        guard gt < 3.6 else { return }
        if greetKind == 1 {
            switch greetVar {
            case 0:
                let u = fall(0.9)
                T.st -= 0.6 * u; T.sag += 0.32 * u; T.y += 0.5 * u; T.dim += 0.35 * u; T.size *= 1 - 0.12 * u
                T.glow += 0.7 * bump(1.0, 2.8)
                T.gy = -0.3
            case 1:
                T.st -= 0.28 * bump(0, 0.5)
                let up = bump(0.5, 1.8)
                T.st += 0.5 * up; T.y -= 0.25 * up
                T.glow += 0.5 * bump(1.6, 3.0)
            default:
                T.dim += 0.25 * fall(1.0)
                T.glow += 0.6 * bump(1.0, 2.6); T.blush += 0.5 * bump(1.2, 3.2)
            }
        } else {
            switch greetVar {
            case 0:
                T.gy = gt < 1.8 ? 0.6 : T.gy
                T.blush += 0.3 * bump(0.5, 3.0)
            case 1:
                let u = bump(0, 1.4)
                T.st -= 0.45 * greetScale * u; T.sag += 0.25 * u; T.y += 0.2 * u
            default:
                T.glow += 0.5 * bump(0.4, 2.6); T.blush += 0.3 * bump(0.6, 2.8)
            }
        }
    }

    // MARK: 집 — 연결 없을 때 톡·기울이기·소리 (v1.0.28)

    private func applyHome(_ f: FaceDirector.Frame, _ dt: Double, _ T: inout Target) {
        home = f.sit == .lost
        rings.removeAll { clock - $0.t > 1.2 }
        guard home else { pokes.removeAll(); homeTilt = (0, 0); return }
        // 톡 치기: 몸을 치면 튕겨 나가며 출렁, 빈 곳을 치면 그쪽으로 쪼르르
        for p in pokes {
            rings.append((p.x, p.y, clock))
            let g = group
            let dx = g.x - p.x, dy = g.y - p.y, d = max(0.05, hypot(dx, dy))
            if d < max(1.1, extent * 0.95) {
                kick(.jump(0.45)); kick(.ripple(0.12)); kick(.splash(8))
                inX.v += dx / d * 6; inY.v += dy / d * 6
            } else {
                let xr = max(0.2, halfW - 1.35), yr = max(0.1, halfH - 1.05)
                roamT = (max(-1, min(1, p.x / xr)), max(-1, min(1, p.y / yr)))
                roamNext = clock + 3.5
                kick(.stretch(0.15)); spawn(.glint)
            }
        }
        pokes.removeAll()
        // 기울이기: 거치대에 세워 둔 모양을 '보통'으로 보고, 거기서 기울인 만큼 흘러감 (가만두면 천천히 제자리)
        let m = MotionFeed.shared
        m.want()
        let tx = m.grav.x - m.base.x, ty = m.grav.y - m.base.y
        let a = min(1, dt * 4)
        homeTilt = (homeTilt.x + (max(-0.8, min(0.8, tx)) - homeTilt.x) * a, homeTilt.y + (max(-0.8, min(0.8, ty)) - homeTilt.y) * a)
        let tm = hypot(homeTilt.x, homeTilt.y)
        if tm > 0.04 {
            T.tipX += homeTilt.x * 0.7; T.tipY += homeTilt.y * 0.7
            T.lean += homeTilt.x * 0.35; T.st -= min(0.3, tm * 0.35)
            T.gx = homeTilt.x / max(0.3, tm) * 0.7; T.gy = homeTilt.y / max(0.3, tm) * 0.7
        }
        // 소리·음악은 applyMusic (v1.0.29: 차에서도, 박자에 맞춰)
    }

    // MARK: 음악 (v1.0.29)

    /// 집에서 마디마다 바뀌는 물 색 (차의 테두리 색 파랑·초록·노랑·빨강과 헷갈리지 않는 보라·분홍·청록·하늘)
    private static let musicColors: [(Double, Double, Double)] = [(0.62, 0.56, 1.0), (1.0, 0.56, 0.86), (0.36, 0.95, 0.88), (0.55, 0.80, 1.0)]

    /// 음악에 맞춰 리듬 타기 (v1.0.34~35). 원래 움직임(돌아다니기·시나리오·감정·관성)은 음악이 없을 때와 똑같이 두고, 박자는 그 위에 몸 크기·모양으로만 얹음.
    /// v1.0.29는 박자마다 위로 통 튀고 좌우로 크게 오가 소란스러웠고, v1.0.30은 그걸 줄이다 박자 몫이 작아져(폭 +9~13pt, 몸의 다른 모양 변화에 묻힘)
    /// 형선 님 말씀대로 '전혀 티가 안 났음'. 음악은 자리를 옮기지 않음 (v1.0.30의 두 마디 좌우 오가기·까딱 내려가기 없앰):
    ///  - 박자마다 몸이 살짝 부풀었다 돌아옴 (반지름 9%, 마디 첫 박 약 12%, 살짝 납작. v1.0.34는 7%였는데 형선 님 '조금만 크게'로 v1.0.35에서 약 1.3배).
    ///    부드럽게 오르고(박자의 0.1, 짧아도 0.07초) 박자 0.85까지 천천히 돌아옴
    ///  - 박자마다 위쪽이 왼쪽·오른쪽으로 번갈아 살짝 기울었다 넘어감 (쏠림 0.05, 기울기 3.5°) — 자리는 그대로
    ///  - 박자마다 살짝 밝게. 집에서는 두 마디마다 물 색이 천천히 바뀜(그대로)
    ///  - 스프링(감정마다 다름)을 거치지 않고 몸 크기·모양에 바로 더해서, 어떤 감정이든 박자 순간에 같은 크기로 보임
    ///  - 박자를 아직 못 잡았거나 못 잡는 곡(드럼 없는 곡 등)은 소리가 확 커지는 순간마다 조금 작게 부풂
    ///  - 빠른 곡(125BPM 넘음)은 조금 작게(150BPM 0.75배). 조용한 부분은 작게(0.6배까지)
    /// 차에서는 그대로 무리 위에 얹는 층: 차가 음악을 틀 때만, 집의 0.75배, 급한 상황 0.3배, 방향을 볼 때 기울기는 반. 마이크는 설정을 켰을 때만
    private func applyMusic(_ f: FaceDirector.Frame, _ dt: Double, _ T: inout Target) {
        mHome = home
        let want = home || f.music
        var lv = 0.0
        var phase: Double?
        var period = 0.0
        var live = false
        var newHit: Double?
        if want && f.demoBPM > 0 {
            // 미리보기·가상주행: 꾸민 박자
            period = 60 / f.demoBPM
            var u = clock / period
            u -= floor(u)
            phase = u
            lv = 0.7
            live = true
        } else if want && SoundFeed.enabled {
            let sf = SoundFeed.shared
            sf.want()
            lv = sf.level
            phase = sf.phase(at: CACurrentMediaTime())
            period = sf.period
            live = sf.level > 0.02 || phase != nil
            if sf.hits != mHits { if sf.hits > mHits && live { newHit = sf.hitSize }; mHits = sf.hits }
        }
        mOn += ((live && phase != nil ? 1 : 0) - mOn) * min(1, dt * 1.5)
        mLevel += ((live ? lv : 0) - mLevel) * min(1, dt * 1.2)
        mFlash *= exp(-dt * 3)
        let urgent = f.sit?.urgent ?? false
        let k = home ? 1.0 : (urgent ? 0.3 : 0.75)
        let loud = 0.6 + 0.4 * min(1, mLevel * 1.4)
        // 박자를 못 잡았을 때: 소리가 확 커진 순간 (0.28초에 한 번까지)
        if let h = newHit, mOn < 0.5, clock - mHitT > 0.28 { mHitT = clock; mHitAmp = 0.55 + 0.45 * h }
        var hitPulse = 0.0
        if clock - mHitT < 0.6 { hitPulse = DropEngine.musicEnv((clock - mHitT) / 0.5, rise: 0.16) * mHitAmp * (1 - mOn) * loud }
        var pulse = 0.0, rock = mRock
        if let ph = phase, period > 0 {
            if ph < mPhase - 0.5 {
                mBeat += 1
                let bpm = 60 / period
                let kT = bpm > 125 ? max(0.7, 1 - (bpm - 125) / 100) : 1
                mAmp = (mBeat % 4 == 0 ? 1.3 : 1) * loud * kT
                mRockFrom = mRock; mRockTo = mBeat % 2 == 0 ? 1 : -1
                if mBeat % 4 == 0 {
                    mFlash = 1
                    if home && mBeat % 8 == 0 { mColT = DropEngine.musicColors[(mBeat / 8) % DropEngine.musicColors.count] }
                }
            }
            mPhase = ph
            let rise = min(0.3, max(0.1, 0.07 / period))
            pulse = DropEngine.musicEnv(ph, rise: rise) * mAmp
            let e = min(1, ph / 0.5)
            rock = mRockFrom + (mRockTo - mRockFrom) * e * e * (3 - 2 * e)
        } else {
            rock *= exp(-dt * 3)
        }
        mRock = rock
        let kl = k * (lookDir != nil && !home ? 0.5 : 1)
        let p = pulse * mOn * k + hitPulse * k
        mPulse = p
        mSz = 0.09 * p + 0.03 * mLevel * k * (1 - 0.5 * mOn) * (live ? 1 : 0)
        mSt = -0.03 * p
        mLean = 0.05 * rock * mOn * kl * loud
        mTilt = 3.5 * rock * mOn * kl * loud
        T.glow += (0.1 * p + 0.08 * mLevel) * k
        T.wob += 0.008 * mLevel * k
    }

    /// 박자 하나 안의 부풀기 모양 (u: 박자 안 위치 0~1). rise까지 부드럽게 올라 0.85에서 바닥으로 돌아옴
    static func musicEnv(_ u: Double, rise: Double) -> Double {
        if u <= 0 { return 0 }
        if u < rise { let s = u / rise; return s * s * (3 - 2 * s) }
        let v = (u - rise) / max(0.05, 0.85 - rise)
        return v >= 1 ? 0 : 0.5 * (1 + cos(.pi * v))
    }

    // MARK: 충전 채우기·비 (v1.0.28)

    private func updateFill(_ f: FaceDirector.Frame, _ dt: Double) {
        if f.charging && !wasCharging { fillS = Spring(0.02) }      // 충전을 걸면 바닥부터 차오름
        wasCharging = f.charging
        let target = f.charging ? max(0.1, min(0.97, (f.battery ?? 60) / 100)) : 0
        fillS.go(target, f.charging ? 1.3 : 3, 1, dt)
        fill = max(0, fillS.x)
        fillPh += dt
    }

    private func updateRain(_ f: FaceDirector.Frame, _ dt: Double) {
        rainK += (f.rain - rainK) * min(1, dt * 0.5)
        nightK += (f.night - nightK) * min(1, dt * 0.5)
        guard rainK > 0.03 else { return }
        if clock >= rainNext {
            spawn(.rain)
            rainNext = clock + 1 / (0.7 + 4.5 * rainK) * Double.random(in: 0.5...1.5)
        }
    }

    // MARK: 화면 위 자리 (v1.0.24)

    private var stageT = (0.0, 0.0)
    private var stageW = 4.2

    /// 상황마다 어디쯤을 어떻게 떠다니는지 (x는 좌우 무작위, 화면 쓸 수 있는 폭의 비율)
    private static func roam(_ s: Situation?) -> (x: ClosedRange<Double>, y: ClosedRange<Double>, every: ClosedRange<Double>) {
        guard let s else { return (0...0.8, -0.5...0.5, 2...4) }
        switch s {
        case .fsd: return (0...0.85, -0.55...0.5, 2...4.2)
        case .drive: return (0...0.6, -0.45...0.4, 1.8...3.6)
        case .parked, .charging, .door, .neutral: return (0...0.92, -0.65...0.65, 1.6...3.4)
        case .waiting: return (0...0.75, -0.5...0.55, 1.8...3.6)
        case .asleep: return (0...0.6, 0.5...0.9, 4.5...8)
        case .lost: return (0...0.92, -0.65...0.65, 2...4)
        default: return (0...0.35, -0.25...0.25, 1.4...2.6)    // 급한 상황·깜빡이·후진 등: 방향이 이끔
        }
    }

    private func updateStage(_ f: FaceDirector.Frame, _ pace: Double, _ T: inout Target) {
        let xr = max(0.2, halfW - 1.35), yr = max(0.1, halfH - 1.05)
        let urgent = f.sit?.urgent ?? false
        // 1) 떠다니기: 동작이 정한 곳(roam 재료) 또는 상황마다 정한 범위에서 무작위
        let pr = roamOv ?? DropEngine.roam(f.sit)
        if clock >= roamNext {
            let x = pick(pr.x) * (Bool.random() ? 1 : -1)
            let y = max(-1, min(1, pick(pr.y) + mood.roamY))
            roamT = (x, y)
            roamNext = clock + pick(pr.every) / max(0.5, pace)
        }
        var tx = roamT.x * xr, ty = roamT.y * yr
        if let a = altStage { tx = a * xr }
        // 2) 방향: 그쪽으로 감 / 조금만 가고 퍼짐 / 작은 방울만 보냄
        if let d0 = lookDir, f.lookW > 0.3 {
            let w = Double(f.lookW)
            var d = (x: 0.0, y: 0.0)
            switch d0 {
            case .left: d = (-1, 0)
            case .right: d = (1, 0)
            case .up: d = (0, -1)
            case .down: d = (0, 1)
            }
            let k = lookMode == 0 ? 0.88 : (lookMode == 1 ? 0.35 : 0.15)
            let gx = d.x != 0 ? d.x * k * xr : tx * 0.35
            let gy = d.y != 0 ? d.y * k * yr : ty * 0.3
            tx += (gx - tx) * w; ty += (gy - ty) * w
        }
        // v1.0.28 집: 폰을 기울이면 그쪽으로 흘러감
        if home {
            tx = max(-xr, min(xr, tx + homeTilt.x * xr * 1.7))
            ty = max(-yr, min(yr, ty + homeTilt.y * yr * 1.7))
        }
        stageT = (tx, ty)
        stageW = urgent ? 5.5 : 4.2
        // 3) 움직이는 방향으로 늘어나고 뒤가 뾰족 (물이 흐르듯), 빠르면 뒤로 작은 방울이 흩어짐
        let vx = stX.v, vy = stY.v
        T.lean += max(-0.35, min(0.35, vx * 0.07))
        T.st += max(-0.3, min(0.3, (abs(vy) - abs(vx)) * 0.06))
        T.tipX -= max(-0.35, min(0.35, vx * 0.06)); T.tipY -= max(-0.35, min(0.35, vy * 0.06))
        if hypot(vx, vy) > 2.2 && clock >= trailNext { spawn(.trail); trailNext = clock + Double.random(in: 0.06...0.14) }
        // 4) 가끔 시선을 끄는 큰 몸짓 (급하지 않고, 방향을 안 볼 때)
        if clock < puddleUntil { T.st -= 0.55; T.sag += 0.3; T.y += 0.25 }
        // v1.0.26: 과속 카메라 앞에서도 다른 상황처럼 시나리오대로 (v1.0.25에서 막았던 것을 형선 님 의견으로 되돌림)
        let calm = !urgent && lookDir == nil && f.sit != .asleep && f.sit != .lost
        if calm && clock >= flourishNext {
            var k = Int.random(in: 0..<6)
            if k == lastFlourish { k = (k + 1) % 6 }
            lastFlourish = k
            switch k {
            case 0:   // 화면 반대쪽으로 쏜살같이
                roamT = (-(roamT.x == 0 ? 1 : roamT.x / abs(roamT.x)) * Double.random(in: 0.6...0.95), Double.random(in: -0.5...0.5))
                roamNext = clock + 3; kick(.stretch(0.2))
            case 1:   // 크게 뛰어 다른 곳으로
                kick(.jump(0.9)); roamT = (Double.random(in: -0.9...0.9), Double.random(in: -0.6...0.3)); roamNext = clock + 3
            case 2:   // 셋으로 확 흩어졌다 모임
                scatterUntil = clock + 0.9; kick(.pop(0.15))
            case 3:   // 납작하게 웅덩이처럼 퍼졌다 솟아오름
                puddleUntil = clock + 1.0; pending.append((clock + 1.0, .stretch(0.35)))
            case 4:   // 휙 돌았다 되돌아옴
                kick(.lean(0.5)); pending.append((clock + 0.35, .lean(-0.5))); kick(.ripple(0.08))
            default:  // 통 튀며 물보라
                kick(.jump(0.5)); pending.append((clock + 0.25, .splash(12)))
            }
            flourishNext = clock + Double.random(in: 5...9) / max(0.5, pace)
        }
    }
    private var podTarget: (Double, Double, Double)?

    private func applyItems(_ f: FaceDirector.Frame, _ T: inout Target) {
        let on = f.itemsA > 0.4 ? f.items : []
        func every(_ fx: FX, _ r: ClosedRange<Double>, _ e: DropEmit) {
            guard on.contains(fx) else { itemNext[fx.rawValue] = nil; return }
            let n = itemNext[fx.rawValue] ?? clock + Double.random(in: 0.2...0.8)
            if clock >= n { spawn(e); itemNext[fx.rawValue] = clock + pick(r) } else { itemNext[fx.rawValue] = n }
        }
        // 음악(음표·이어폰): 그림 대신 박자 맞춰 통통 (이어폰은 물방울과 안 어울려 그리지 않음)
        // (v1.0.34에 박자에 맞춰 보았으나, 통통 횟수가 달라지며 이후 시나리오 움직임까지 음악이 없을 때와 달라져 되돌림: v1.0.35)
        if !on.intersection([.notes, .phones]).isEmpty {
            if clock >= musicNext { kick(.jump(0.1)); musicNext = clock + 0.52 }
        }
        every(.hearts, 1.4...2.4, .heart)       // 물 하트
        every(.clock, 1.0...1.3, .drip)         // 타이머 → 똑똑 떨어지는 물시계
        every(.wind, 0.22...0.55, .peel)        // 바람 → 뒤로 흩날리는 작은 방울
        every(.confetti, 1.6...2.6, .splash)    // 색종이 → 물보라
        let a = min(1, 1.0 / 45 * 3)
        lens += ((on.contains(.glass) ? 1 : 0) - lens) * a   // 돋보기 → 작은 물방울 렌즈
        moon += ((on.contains(.moon) ? 1 : 0) - moon) * a    // 달 → 표면에 비친 초승달
        lensPh += 1.0 / 45
        // 커피·선글라스는 물방울과 안 어울려 그리지 않음
    }

    // MARK: 한 번 움직임

    private func kick(_ k: DropKick) {
        switch k {
        case let .jump(h0): let h = h0 * DropEngine.gKick; py.v -= h * 7.5; st.v += h * 3.2; ripple(0.03 + h * 0.05, delay: 0.3)
        case let .pop(a0): let a = a0 * DropEngine.gKick; size.v += a * 9; ripple(a * 0.4)
        case let .squash(a0): let a = a0 * DropEngine.gKick; st.v -= a * 9; py.v += a * 2
        case let .stretch(a0): let a = a0 * DropEngine.gKick; st.v += a * 9; py.v -= a * 2
        case let .ripple(a): ripple(a)
        case let .sink(a0): let a = a0 * DropEngine.gKick; py.v += a * 8; st.v -= a * 5
        case let .lean(a0): let a = a0 * DropEngine.gKick; lean.v += a * sign * 9; tilt.v += a * sign * 450
        case .spit: spawn(.spit)
        case let .splash(n): for _ in 0..<n { spawn(.splash) }
        case .jolt: shiverUntil = clock + 0.6; tipY.v -= 3; st.v += 2.5; ripple(0.08); for _ in 0..<3 { spawn(.glint) }
        case let .shiver(d): shiverUntil = clock + d
        case let .emit(e): spawn(e)
        case let .gaze(x, y, d): gazeKick = (x * sign, y, clock + d)
        }
    }

    private func ripple(_ a: Double, delay: Double = 0) {
        ripples.append(Ripple(t0: clock + delay, a: a, n: Double([3, 4, 5].randomElement()!), ph: Double.random(in: 0..<(2 * .pi))))
        if ripples.count > 6 { ripples.removeFirst() }
    }

    // MARK: 모양

    /// 표면 반지름 표 (각도마다): 물결 + 끓음 + 출렁임 + 뾰족
    private func updateShape(_ T: Target, _ t: Double) {
        let lt = DropEngine.N
        let amps = [1.0, 0.7, 0.45, 0.3]
        let slow = [sin(clock * 0.7), sin(clock * 0.53 + 1), sin(clock * 0.91 + 2), sin(clock * 0.37 + 3)]
        // 뾰족한 쪽 (몸 기울기를 빼고 몸 안의 각도로)
        let tm = hypot(tipX.x, tipY.x)
        let ta = atan2(tipY.x, tipX.x) - tilt.x * .pi / 180
        for i in 0..<lt {
            let th = 2 * .pi * Double(i) / Double(lt)
            var r = 1.0
            for n in 0..<4 { r += wobA * amps[n] * (0.65 + 0.35 * slow[n]) * cos(Double(n + 2) * th + ph[n]) }
            if boilA > 0.001 { r += boilA * (cos(7 * th + ph[4] * 2.3) + 0.6 * cos(11 * th - ph[5] * 2.9)) }
            for rp in ripples where clock >= rp.t0 {
                let age = clock - rp.t0
                r += rp.a * exp(-3.2 * age) * cos(rp.n * th + rp.ph) * cos(age * 16)
            }
            if tm > 0.005 {
                let c = max(0, cos(th - ta))
                r += min(0.7, tm) * 0.85 * pow(c, 9)
            }
            rTab[i] = max(0.55, min(1.9, r))
        }
        sx = exp(-(st.x + mSt) * 0.85); sy = exp(st.x + mSt)
        leanV = lean.x + mLean; sagV = max(0, sagS.x)
        tiltR = (tilt.x + mTilt) * .pi / 180
        cosT = cos(tiltR); sinT = sin(tiltR)
    }

    /// 각도(라디안)에서 표면 반지름
    func rAt(_ th: Double) -> Double {
        var u = th / (2 * .pi) * Double(DropEngine.N)
        u -= floor(u / Double(DropEngine.N)) * Double(DropEngine.N)
        let i = Int(u) % DropEngine.N, j = (i + 1) % DropEngine.N
        let f = u - floor(u)
        return rTab[i] + (rTab[j] - rTab[i]) * f
    }

    /// 몸 표면의 한 점 (각도 도, 0 오른쪽 90 아래; frac 1 = 표면). 몸 가운데에서 떨어진 값
    func surface(_ deg: Double, _ frac: Double) -> (x: Double, y: Double) {
        let th = deg * .pi / 180
        let R = rAt(th) * frac
        var qx = R * cos(th), qy = R * sin(th)
        if qy > 0 { let k = 1 + 0.5 * sagV * qy; qy /= k; qx *= 1 + sagV * qy }
        qx -= leanV * qy
        let x = qx * sx * sz, y = qy * sy * sz
        return (x * cosT - y * sinT, x * sinT + y * cosT)
    }

    /// 몸의 장 값 (몸 가운데에서 떨어진 점)
    @inline(__always) func bodyField(_ dx: Double, _ dy: Double) -> Double {
        var x = dx * cosT + dy * sinT, y = -dx * sinT + dy * cosT
        x /= sx * sz; y /= sy * sz
        x += leanV * y
        if y > 0 { x /= 1 + sagV * y; y *= 1 + 0.5 * sagV * y }
        let d = (x * x + y * y).squareRoot()
        let s = d / rAt(atan2(y, x))
        let K = DropEngine.K
        if s >= K { return 0 }
        let a = 1 - s * s / (K * K)
        return a * a * a
    }

    /// 전체 장 값 (집 자리에서 떨어진 점, 단위 R)
    func field(_ x: Double, _ y: Double) -> Double {
        var v = bodyField(x - bc.x, y - bc.y)
        let K2 = DropEngine.K * DropEngine.K
        for b in blobs {
            let dx = x - b.x, dy = y - b.y
            let s2 = (dx * dx + dy * dy) / (b.r * b.r)
            if s2 < K2 { let a = 1 - s2 / K2; v += a * a * a }
        }
        return v
    }

    /// 몸이 차지하는 대략의 반지름 (장을 계산할 범위)
    var extent: Double { sz * max(sx, sy) * (1.25 + min(0.7, hypot(tipX.x, tipY.x)) * 0.85 + abs(leanV) + sagV * 0.6 + wobA * 3 + boilA * 2) + 0.1 }
    /// 지금 무리 자리 (집 자리에서, 단위 R)
    var group: (x: Double, y: Double) { (stX.x + px.x + inOff.x, stY.x + py.x + inOff.y) }

    // MARK: 갈라진 방울

    private func updateSats(_ T: Target, _ t: Double, _ dt: Double) {
        var tg: [(Double, Double, Double)] = [(0, 0, 0), (0, 0, 0), (0, 0, 0)]
        var bal = 0.0, bodyBounce = 0.0
        let loopT = act.loop > 0 ? t.truncatingRemainder(dividingBy: act.loop) : t
        if let sp = T.split {
            switch sp {
            case let .twin(gap, bounce, every):
                if let every {
                    if twinNext == 0 { twinNext = t + pick(every) }
                    if t >= twinNext { twinOn.toggle(); twinNext = t + (twinOn ? pick(every) : pick(every) * 0.6) }
                } else { twinOn = true }
                if twinOn {
                    var y = 0.0
                    if bounce {
                        let u = sin(2 * .pi * t / 0.5)
                        y = -0.26 * max(0, u); bodyBounce = -0.26 * max(0, -u)
                    }
                    tg[0] = (gap * sign, y, 0.71); bal = 1
                }
            case let .burst(n, at, hold):
                if loopT >= at && loopT < at + hold {
                    let angs = n >= 3 ? [-150.0, -30.0] : [-90.0 + 60 * sign]
                    for (k, a) in angs.enumerated() where k < 2 {
                        let r = a * .pi / 180
                        tg[k] = (cos(r) * 1.12, sin(r) * 1.0, 0.48)
                    }
                    bal = 0.5
                }
            case let .bud(deg, dist, r):
                let a = deg * .pi / 180
                tg[0] = (sin(a) * dist * sign + 0.05 * sin(clock * 1.9), -cos(a) * dist + 0.06 * sin(clock * 2.6), r)
            case let .orbit(n, speed):
                for k in 0..<min(2, n) {
                    let a = clock * speed * (k == 0 ? 1 : -1) + Double(k) * .pi
                    tg[k] = (cos(a) * 1.5, sin(a) * 1.05, 0.24)
                }
            case let .peek(at, hold):
                if loopT >= at && loopT < at + hold { tg[0] = (1.08 * sign, -0.22, 0.27) }
            }
        }
        if let p = podTarget { tg[2] = p }
        if let sc = scoutTarget { tg[1] = sc }
        // 큰 몸짓: 셋으로 확 흩어졌다 모임
        if clock < scatterUntil {
            tg[0] = (cos(-2.6) * 1.25, sin(-2.6) * 1.1, 0.45); tg[1] = (cos(-0.55) * 1.25, sin(-0.55) * 1.1, 0.45); bal = 0.5
        }
        for k in 0..<3 {
            for _ in 0..<2 {
                sats[k].x.go(tg[k].0, 12, 0.5, dt / 2); sats[k].y.go(tg[k].1, 12, 0.5, dt / 2)
                sats[k].r.go(tg[k].2, 9, 0.8, dt / 2)
            }
        }
        // 무게: 둘로 나뉘면 몸이 작아지고 반대쪽으로 비킴
        var m = 0.0, mx = 0.0, my = 0.0
        for s in sats where s.r.x > 0.02 { let r2 = s.r.x * s.r.x; m += r2; mx += r2 * s.x.x; my += r2 * s.y.x }
        let rb = max(0.55, (max(0.3, 1 - m * 0.95)).squareRoot())
        sz = size.x * rb * (1 + mSz)
        let b2 = max(0.3, rb * rb)
        // v1.0.28 관성: 화면 끝을 넘지 않는 만큼만 (원래 자리는 그대로 두고 관성만 줄임)
        func room(_ b: Double, _ d: Double, _ lim: Double) -> Double {
            d > 0 ? min(d, max(0, lim - b)) : max(d, min(0, -lim - b))
        }
        let bx = stX.x + px.x, by = stY.x + py.x
        inOff = (room(bx, inX.x, max(0.3, halfW - 0.75)), room(by, inY.x, max(0.2, halfH - 0.7)))
        let gx0 = bx + inOff.x, gy0 = by + inOff.y
        bc = (gx0 - bal * mx / b2 + jitter.x, gy0 - bal * my / b2 + bodyBounce + jitter.y)
        var list: [(x: Double, y: Double, r: Double)] = []
        for s in sats where s.r.x > 0.02 { list.append((gx0 + s.x.x + jitter.x, gy0 + s.y.x + jitter.y, s.r.x)) }
        // 몸에서 아직 안 떨어진 물 조각도 장에 넣음
        for b in bits where b.kind.water && !b.free { list.append((b.x, b.y, b.r)) }
        blobs = list
    }

    // MARK: 작은 것들

    private func spawn(_ e: DropEmit) {
        guard bits.count < 40 else { return }
        var b = Bit(kind: e)
        b.seed = Double.random(in: 0...1)
        let sd = Bool.random() ? 1.0 : -1.0
        switch e {
        case .tear:
            b.ang = 90 + sd * Double.random(in: 40...60); b.angV = -sd * 45; b.hold = 0.7
            b.r0 = 0.05; b.r1 = 0.13; b.life = 2.4
        case .sweat:
            b.ang = sign > 0 ? -38 : 218; b.angV = sign > 0 ? 115 : -115; b.hold = 0.85
            b.r0 = 0.07; b.r1 = 0.11; b.life = 2.4
        case .drip:
            b.ang = 90 + Double.random(in: -12...12); b.hold = 0.85; b.r0 = 0.03; b.r1 = 0.14; b.life = 2.4
        case .poke:
            b.ang = 90 + sign * Double.random(in: 35...60); b.hold = 0.9; b.r0 = 0.2; b.r1 = 0.2; b.life = 0.9
        case .peel:
            b.ang = Bool.random() ? 180 + Double.random(in: -25...25) : Double.random(in: -25...25); b.hold = 0.12
            b.r0 = 0.06; b.r1 = 0.08; b.life = 1.3
        case .spit:
            let p = surface(-90, 0.9)
            b.x = bc.x + p.x; b.y = bc.y + p.y; b.vy = -3.4; b.vx = Double.random(in: -0.3...0.3)
            b.r0 = 0.16; b.r1 = 0.16; b.r = 0.16; b.life = 2.5
        case .trail:
            // 움직이는 반대쪽(뒤)에서 떨어져 나옴
            let tv = trailDir ?? (stX.v, stY.v)
            let back = atan2(-tv.1, -tv.0) * 180 / .pi
            let p = surface(back + Double.random(in: -30...30), 0.95)
            b.x = bc.x + p.x; b.y = bc.y + p.y; b.vx = tv.0 * 0.12; b.vy = tv.1 * 0.12
            b.r = Double.random(in: 0.04...0.09); b.free = true; b.life = Double.random(in: 0.5...0.8)
        case .rain:
            // 화면 위에서 떨어짐. 반은 몸 쪽으로, 반은 화면 아무 데나
            let x = Bool.random() ? bc.x + Double.random(in: -1.4...1.4) * sz : Double.random(in: -halfW...halfW)
            b.x = x; b.y = -halfH - Double.random(in: 0.1...0.6)
            b.vy = Double.random(in: 4.2...5.4) + 1.5 * rainK; b.vx = Double.random(in: -0.35 ... -0.15)
            b.r0 = Double.random(in: 0.045...0.085); b.r = b.r0; b.free = true; b.life = 3.5
        case .splash:
            let a = Double.random(in: -165 ... -15)
            let p = surface(a, 0.95)
            b.x = bc.x + p.x; b.y = bc.y + p.y
            let v = Double.random(in: 1.8...3.4), r = a * .pi / 180
            b.vx = cos(r) * v; b.vy = sin(r) * v - 0.8
            b.r = Double.random(in: 0.035...0.065); b.free = true; b.life = Double.random(in: 0.8...1.3)
        case .bubble, .zzz, .steam:
            let a = e == .zzz ? (sign > 0 ? -55.0 : -125.0) : Double.random(in: -125 ... -55)
            let p = surface(a, 1.02)
            b.x = bc.x + p.x; b.y = bc.y + p.y
            b.vy = e == .steam ? -1.7 : (e == .zzz ? -0.34 : -0.55)
            b.vx = e == .zzz ? 0.16 * sign : Double.random(in: -0.12...0.12)
            b.r0 = e == .steam ? 0.03 : 0.04; b.r1 = e == .steam ? 0.06 : (e == .zzz ? 0.17 : 0.1)
            b.life = e == .steam ? 0.75 : (e == .zzz ? 3.0 : 2.2); b.free = true
        case .snot:
            b.ang = sign > 0 ? 28 : 152; b.r0 = 0.03; b.r1 = 0.36; b.life = 2.0; b.hold = 99
        case .glint:
            let p = surface(Double.random(in: -175 ... -5), Double.random(in: 0.82...1.12))
            b.x = bc.x + p.x; b.y = bc.y + p.y; b.r = Double.random(in: 0.07...0.12); b.life = 0.7; b.free = true
        case .heart:
            let p = surface(Double.random(in: -130 ... -50), 1.05)
            b.x = bc.x + p.x; b.y = bc.y + p.y; b.vy = -0.6; b.vx = Double.random(in: -0.15...0.15)
            b.r0 = 0.1; b.r1 = 0.2; b.life = 2.6; b.free = true
        }
        if b.r == 0.1 { b.r = b.r0 }
        bits.append(b)
    }

    private func updateBits(_ dt: Double) {
        let ext = extent
        var keep: [Bit] = []
        born.removeAll()
        for var b in bits {
            b.age += dt
            if b.age > b.life { if b.kind == .snot { for _ in 0..<5 { spawnSplashAt(b.x, b.y, b.r) } }; continue }
            let u = min(1, b.age / max(0.01, min(b.hold, b.life)))
            switch b.kind {
            case .tear, .sweat, .drip, .peel:
                if b.age < b.hold {
                    // 표면에 붙어서 자라며 미끄러짐
                    b.ang += b.angV * dt
                    b.r = b.r0 + (b.r1 - b.r0) * u
                    b.out = b.r * (0.2 + 0.7 * u)
                    let p = surface(b.ang, 1)
                    let m = max(0.001, hypot(p.x, p.y))
                    b.x = bc.x + p.x + p.x / m * b.out; b.y = bc.y + p.y + p.y / m * b.out
                    if b.age + dt >= b.hold {
                        // 떨어짐
                        if b.kind == .peel { b.vx = (p.x >= 0 ? 1 : -1) * 3.2; b.vy = -0.4 } else { b.vx = p.x / m * 0.3; b.vy = 0.6 }
                    }
                } else {
                    b.vy += (b.kind == .peel ? 1.2 : 6.5) * dt
                    b.x += b.vx * dt; b.y += b.vy * dt
                    if b.kind == .peel { b.r *= 1 - dt * 0.8 }
                }
            case .rain:
                if b.free {
                    // 떨어지다 물방울(장)에 닿으면 붙음
                    b.vy += 2.5 * dt; b.x += b.vx * dt; b.y += b.vy * dt
                    if b.age > 0.05 && b.y > -halfH && field(b.x, b.y) > DropEngine.T * 0.5 {
                        b.free = false; b.hold = b.age
                        b.ang = b.x - bc.x; b.out = b.y - bc.y        // 몸 가운데에서 붙은 자리
                        ripple(0.012)
                    }
                    if b.y > halfH + 0.5 { continue }
                } else {
                    // 붙어서 조금 미끄러지며 0.7초에 걸쳐 몸으로 스며듦 (메타볼이라 저절로 합쳐 보임)
                    let u = (b.age - b.hold) / 0.7
                    if u >= 1 { continue }
                    b.out += 0.22 * dt
                    b.x = bc.x + b.ang; b.y = bc.y + b.out
                    b.r = b.r0 * (1 - u * u)
                }
                keep.append(b)
                continue
            case .poke:
                // 작은 혹이 쑥 나왔다 들어감
                let e = sin(.pi * min(1, b.age / b.life))
                b.r = 0.2 * (0.6 + 0.4 * e)
                let p = surface(b.ang, 1)
                let m = max(0.001, hypot(p.x, p.y))
                b.out = 0.32 * e - 0.12
                b.x = bc.x + p.x + p.x / m * b.out; b.y = bc.y + p.y + p.y / m * b.out
            case .spit:
                b.vy += 6.8 * dt
                b.x += b.vx * dt; b.y += b.vy * dt
                // 다시 몸 안으로 들어오면 합쳐짐
                if b.vy > 0 && hypot(b.x - bc.x, b.y - bc.y) < sz * 0.75 { kick(.ripple(0.05)); size.v += 0.4; continue }
            case .splash:
                b.vy += 6.5 * dt; b.x += b.vx * dt; b.y += b.vy * dt
            case .trail:
                b.vy += 2 * dt; b.x += b.vx * dt; b.y += b.vy * dt; b.r *= 1 - dt * 0.6
            case .bubble, .zzz, .steam, .heart:
                b.x += (b.vx + 0.12 * sin(b.age * 3 + b.seed * 6)) * dt; b.y += b.vy * dt
                b.r = b.r0 + (b.r1 - b.r0) * min(1, b.age / (b.life * 0.6))
            case .snot:
                // 코 풍선: 표면에 붙어 부풀다 터짐
                let p = surface(b.ang, 1)
                let m = max(0.001, hypot(p.x, p.y))
                b.r = b.r0 + (b.r1 - b.r0) * pow(min(1, b.age / b.life), 0.8) * (1 + 0.05 * sin(b.age * 9))
                b.x = bc.x + p.x + p.x / m * b.r * 0.85; b.y = bc.y + p.y + p.y / m * b.r * 0.85
            case .glint:
                break
            }
            // 물 조각이 몸에서 멀어지면 따로 그림 (장에서 뺌)
            if b.kind.water && !b.free && b.kind != .poke && b.kind != .spit && b.age >= b.hold {
                if hypot(b.x - bc.x, b.y - bc.y) > ext + 0.35 + b.r * 2 { b.free = true }
            }
            if b.kind == .spit { b.free = hypot(b.x - bc.x, b.y - bc.y) > ext + 0.35 + b.r * 2 }
            if abs(b.x) > halfW + 2 || abs(b.y) > halfH + 2 { continue }
            keep.append(b)
        }
        bits = keep + born
    }
    private var born: [Bit] = []

    private func spawnSplashAt(_ x: Double, _ y: Double, _ r: Double) {
        var b = Bit(kind: .splash)
        let a = Double.random(in: 0..<(2 * .pi)), v = Double.random(in: 1.2...2.2)
        b.x = x + cos(a) * r; b.y = y + sin(a) * r; b.vx = cos(a) * v; b.vy = sin(a) * v - 0.6
        b.r = Double.random(in: 0.03...0.05); b.free = true; b.life = 0.7
        born.append(b)
    }
}

// MARK: 그리기

enum DropDraw {
    /// 테두리 빛 색 (FaceLibrary 색과 같은 값)
    private static func rgb(_ t: Tone) -> (Double, Double, Double) {
        switch t {
        case .blue: return (0.12, 0.47, 1.0)
        case .green: return (0.25, 0.88, 0.45)
        case .yellow: return (1.0, 0.80, 0.18)
        case .red: return (1.0, 0.33, 0.33)
        }
    }

    private static func c(_ v: (Double, Double, Double), _ a: Double) -> Color {
        Color(red: min(1, max(0, v.0)), green: min(1, max(0, v.1)), blue: min(1, max(0, v.2))).opacity(max(0, min(1, a)))
    }
    private static func mixW(_ v: (Double, Double, Double), _ k: Double) -> (Double, Double, Double) {
        (v.0 + (1 - v.0) * k, v.1 + (1 - v.1) * k, v.2 + (1 - v.2) * k)
    }

    static func draw(_ ctx: GraphicsContext, size: CGSize, f: FaceDirector.Frame, now: Double, e: DropEngine) {
        let W = size.width, H = size.height
        let R = min(H * 0.25, W * 0.14)                 // 물방울 기본 반지름 (pt). v1.0.24: 화면 전체를 돌아다녀 조금 작게
        let home = CGPoint(x: W / 2 + f.inset / 2, y: H * 0.5)
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: home.x + CGFloat(x) * R, y: home.y + CGFloat(y) * R) }
        // 돌아다닐 수 있는 화면 크기 (단위 R)
        e.halfW = Double((W - f.inset) / 2 / R)
        e.halfH = Double(H / 2 / R)
        e.layout = (Double(home.x), Double(home.y), Double(R))

        // 테두리 빛을 물에 비침: 지금 밝기만큼 색을 섞음
        var amb = (r: 0.0, g: 0.0, b: 0.0, k: 0.0)
        var wsum = 0.0
        for g in [f.glows.left, f.glows.right, f.glows.top, f.glows.bottom] {
            guard let g else { continue }
            let a = g.alpha(now) * (g.tone.rank == 1 ? 0.8 : 1)
            let v = rgb(g.tone)
            amb.r += v.0 * a; amb.g += v.1 * a; amb.b += v.2 * a; wsum += a
            amb.k = max(amb.k, a)
        }
        if wsum > 0 { amb.r /= wsum; amb.g /= wsum; amb.b /= wsum }
        e.update(f, now: now, ambient: amb)

        // v1.0.28 밤: 몸·광택·바탕을 낮춰 눈부심을 줄임 (테두리는 상태를 알려 주므로 조금만 낮춤)
        let nk = e.nightK
        let hl = 1 - 0.42 * nk                       // 흰 광택·반사 세기
        let bgK = 1 - 0.5 * nk
        // 바탕: 물방울이 그림자와 빛을 드리울 어둡고 부드러운 면 (뉴모피즘)
        let gc = e.group
        let gp0 = pt(gc.x, gc.y)
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.10 * bgK, green: 0.115 * bgK, blue: 0.14 * bgK), Color(red: 0.05 * bgK, green: 0.056 * bgK, blue: 0.068 * bgK),
                                                         Color(red: 0.03 * bgK, green: 0.033 * bgK, blue: 0.04 * bgK)]),
                                       center: CGPoint(x: (W / 2 + gp0.x) / 2, y: (H / 2 + gp0.y) / 2), startRadius: 0, endRadius: max(W, H) * 0.7))
        FaceDraw.drawBackdrop(ctx, f, W: W, H: H, now: now)
        if e.rainK > 0.03 { drawRain(ctx, W: W, H: H, now: now, k: e.rainK, night: nk) }
        FaceDraw.drawGlows(ctx, f.glows, W: W, H: H, now: now, scale: 1 - 0.2 * nk)

        // 장을 계산할 범위 (몸 + 이어진 방울)
        let ext = e.extent
        var x0 = e.bc.x - ext, x1 = e.bc.x + ext, y0 = e.bc.y - ext, y1 = e.bc.y + ext
        for b in e.blobs {
            let k = b.r * 1.3 + 0.05
            x0 = min(x0, b.x - k); x1 = max(x1, b.x + k); y0 = min(y0, b.y - k); y1 = max(y1, b.y + k)
        }
        guard [x0, x1, y0, y1].allSatisfy({ $0.isFinite && abs($0) < 50 }) else { return }   // 값이 망가지면 그리지 않음 (멈춤 방지)
        let cell = max(1.0 / 17, ((x1 - x0) * (y1 - y0) / 5200).squareRoot())
        x0 -= cell * 1.5; y0 -= cell * 1.5
        let nx = min(240, Int(ceil((x1 - x0) / cell)) + 2), ny = min(240, Int(ceil((y1 - y0) / cell)) + 2)
        let loops = contours(nx: nx, ny: ny) { i, j in
            if i == 0 || j == 0 || i == nx || j == ny { return -1 }
            return e.field(x0 + Double(i) * cell, y0 + Double(j) * cell) - DropEngine.T
        } point: { x, y in pt(x0 + x * cell, y0 + y * cell) }
        var body = Path()
        for l in loops { body.addPath(smooth(l)) }
        let eo = FillStyle(eoFill: true)
        let bb = body.boundingRect
        guard !bb.isEmpty else { return }
        let dimK = 1 - 0.3 * nk
        let col = (e.color.0 * dimK, e.color.1 * dimK, e.color.2 * dimK)
        let light = mixW(col, 0.6 - 0.18 * nk), deep = (col.0 * 0.35, col.1 * 0.42, col.2 * 0.58)
        let bcP = pt(e.bc.x, e.bc.y)
        let rr = R * CGFloat(e.sz)
        let tl = CGPoint(x: bb.minX, y: bb.minY), br = CGPoint(x: bb.maxX, y: bb.maxY)

        // 뉴모피즘 그림자: 오른쪽 아래로 흐린 그림자, 왼쪽 위로 옅은 빛
        var sh = ctx
        sh.addFilter(.blur(radius: R * 0.2))
        var s1 = sh
        s1.translateBy(x: R * 0.16, y: R * 0.3)
        s1.fill(body, with: .color(.black.opacity(0.6)), style: eo)
        var s2 = sh
        s2.translateBy(x: -R * 0.1, y: -R * 0.14)
        s2.fill(body, with: .color(c(light, 0.08)), style: eo)
        // 물방울을 지난 빛이 그림자 속에 모임 (빛 모임)
        var fl = ctx
        fl.translateBy(x: bb.midX + R * 0.14, y: bb.maxY + R * 0.12)
        fl.scaleBy(x: 1, y: 0.24)
        let fr = bb.width * 0.42
        fl.fill(Path(ellipseIn: CGRect(x: -fr, y: -fr, width: fr * 2, height: fr * 2)),
                with: .radialGradient(Gradient(colors: [c(light, 0.32), c(col, 0.1), c(col, 0)]), center: .zero, startRadius: 0, endRadius: fr))

        // 물 렌즈(돋보기 아이템)
        let lensP = pt(e.bc.x + 1.25 * e.sz + 0.08 * sin(e.lensPh * 1.3), e.bc.y - 0.72 + 0.06 * sin(e.lensPh * 1.9))

        // 몸: 투명한 물. 가운데는 맑아 뒤가 비치고, 가장자리로 갈수록 물이 두꺼워 짙음
        // v1.0.32 사실감: 실제 물방울은 가운데가 거의 바탕만큼 맑음 → 가운데 색을 옅게 (가장자리 짙음은 그대로)
        ctx.fill(body, with: .radialGradient(Gradient(stops: [.init(color: c(light, 0.2), location: 0),
                                                              .init(color: c(col, 0.27), location: 0.45),
                                                              .init(color: c(col, 0.42), location: 0.78),
                                                              .init(color: c(deep, 0.8), location: 1)]),
                                             center: CGPoint(x: bb.minX + bb.width * 0.4, y: bb.minY + bb.height * 0.36), startRadius: 0,
                                             endRadius: max(rr * 1.5, hypot(bb.width, bb.height) * 0.6)),
                 style: eo)

        var g = ctx
        g.clip(to: body, style: eo)
        // v1.0.32 굴절: 물방울은 볼록 렌즈라 뒤 화면이 작고 거꾸로 비침 (실제 사진처럼).
        // 위 테두리 빛은 안쪽 아래 둘레에, 아래 빛은 안쪽 위에 비치고 바람선은 거꾸로 흐름.
        // 화면을 몸 높이에 맞게 줄여서 좌우 테두리 빛은 몸 밖으로 잘려 나감 → 방향 신호(왼쪽·오른쪽)를 헷갈리게 하지 않음
        // (빗줄기는 그리기 시간에 비해 안 보여서 뺌)
        // 세로는 몸 높이에 맞춰 위 빛이 안쪽 아래 둘레에 닿게, 가로는 몸 너비보다 넓게 해서 좌우 빛은 늘 몸 밖 (길쭉해져도 같음)
        let rs = max(rr * 0.9, bb.height * 0.5) * 1.04 / (H / 2)
        let rsx = max(rs, bb.width * 0.62 / (W / 2))
        if rs > 0.05 {
            var rf = g
            rf.opacity = 0.5 * hl
            rf.translateBy(x: bcP.x, y: bcP.y)
            rf.scaleBy(x: -rsx, y: -rs)
            rf.translateBy(x: -W / 2, y: -H / 2)
            FaceDraw.drawBackdrop(rf, f, W: W, H: H, now: now)
            FaceDraw.drawGlows(rf, f.glows, W: W, H: H, now: now, scale: 1 - 0.2 * nk)
        }
        // v1.0.28 충전: 몸 안에 물이 배터리 %만큼 차오름 (물결치는 수면, 올라가는 거품)
        if e.fill > 0.005 { drawFill(g, bb, e, R: R, col: col, light: light, hl: hl) }
        // 둘레의 그늘·빛·테두리 빛 반사 (v1.0.33): 한 겹에 모아 흐리게 해서 가장자리에서 안쪽으로 서서히 옅어지게.
        // v1.0.32는 일정한 굵기 선이라 안쪽 끝이 또렷한 띠로 보였음(형선 님 의견). 몸에 잘려서 바깥 윤곽은 또렷함
        let sb = CGRect(x: bcP.x - rr * 1.25, y: bcP.y - rr * 1.15, width: rr * 2.5, height: rr * 2.3)
        func tint(_ gl: Glow?) -> Color { gl.map { c(rgb($0.tone), $0.alpha(now) * 0.8) } ?? .clear }
        func rimLayer(_ l: inout GraphicsContext) {
            l.addFilter(.blur(radius: R * 0.16))
            // 가장자리 두께: 둘레가 짙은 물빛 (안쪽으로 옅어짐)
            l.stroke(body, with: .color(c(deep, 0.42 * (1 - 0.25 * nk))), lineWidth: R * 0.62)
            // 볼록함: 왼쪽 위는 밝게, 오른쪽 아래 안쪽은 짙은 그늘
            l.stroke(body, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(hl * 0.16), location: 0), .init(color: .clear, location: 0.42),
                                                                  .init(color: c(deep, 0.65), location: 1)]), startPoint: tl, endPoint: br),
                     lineWidth: R * 0.7)
            l.stroke(body, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(hl * 0.36), location: 0), .init(color: .clear, location: 0.5),
                                                                  .init(color: c(deep, 0.4), location: 1)]), startPoint: tl, endPoint: br),
                     lineWidth: R * 0.3)
            // 테두리 빛이 비친 쪽: 그쪽 둘레에서 안쪽으로 옅어짐 (방향은 몸 둘레 기준 → 멀리 간 작은 방울은 안 물듦)
            for (a, b, p0, p1) in [(f.glows.left, f.glows.right, CGPoint(x: sb.minX, y: sb.midY), CGPoint(x: sb.maxX, y: sb.midY)),
                                   (f.glows.top, f.glows.bottom, CGPoint(x: sb.midX, y: sb.minY), CGPoint(x: sb.midX, y: sb.maxY))]
            where a != nil || b != nil {
                let gr = Gradient(stops: [.init(color: tint(a), location: 0), .init(color: .clear, location: 0.5), .init(color: tint(b), location: 1)])
                l.stroke(body, with: .linearGradient(gr, startPoint: p0, endPoint: p1), lineWidth: R * 0.66)
            }
        }
        g.drawLayer(content: rimLayer)
        // 갈라진 방울·물 조각도 저마다 물방울처럼 (왼쪽 위가 밝게)
        for bl in e.blobs where bl.r > 0.12 {
            let q = pt(bl.x - bl.r * 0.3, bl.y - bl.r * 0.35), r = R * CGFloat(bl.r) * 1.1
            g.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)),
                   with: .radialGradient(Gradient(colors: [c(light, 0.45), c(light, 0)]), center: q, startRadius: 0, endRadius: r))
        }
        // 볼빛
        if e.blush > 0.01 {
            for d in [130.0, 50.0] {
                let p = e.surface(d, 0.55)
                let q = pt(e.bc.x + p.x, e.bc.y + p.y)
                let r = rr * 0.34
                g.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r * 0.7, width: r * 2, height: r * 1.4)),
                       with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.5, blue: 0.68).opacity(0.5 * min(1, e.blush)), .clear]),
                                             center: q, startRadius: 0, endRadius: r))
            }
        }
        var add = g
        add.blendMode = .plusLighter
        // 속빛 (눈길처럼 보는 쪽으로 움직임)
        let gp = CGPoint(x: bcP.x + CGFloat(e.gaze.x) * rr * 0.42, y: bcP.y + CGFloat(e.gaze.y) * rr * 0.42)
        add.fill(Path(ellipseIn: CGRect(x: gp.x - rr * 0.62, y: gp.y - rr * 0.62, width: rr * 1.24, height: rr * 1.24)),
                 with: .radialGradient(Gradient(colors: [c(light, 0.12 + 0.32 * min(1.2, e.glow)), c(light, 0)]), center: gp, startRadius: 0, endRadius: rr * 0.62))
        // 물 속 색 빛 (안쪽 아래가 맑게 빛남)
        let vq = CGPoint(x: bcP.x + rr * 0.1, y: bcP.y + rr * 0.25)
        add.fill(Path(ellipseIn: CGRect(x: vq.x - rr * 0.8, y: vq.y - rr * 0.8, width: rr * 1.6, height: rr * 1.6)),
                 with: .radialGradient(Gradient(colors: [c(col, 0.22), c(col, 0)]), center: vq, startRadius: 0, endRadius: rr * 0.8))
        // 속 소용돌이 (어질어질)
        if e.swirl > 0.05 {
            var sp = Path()
            for i in 0...60 {
                let u = Double(i) / 60
                let a = u * 4 * .pi + e.swirlPh
                let q = CGPoint(x: bcP.x + CGFloat(cos(a) * u) * rr * 0.62, y: bcP.y + CGFloat(sin(a) * u) * rr * 0.55)
                if i == 0 { sp.move(to: q) } else { sp.addLine(to: q) }
            }
            add.stroke(sp, with: .color(.white.opacity(hl * min(0.3, e.swirl * 0.08))), style: StrokeStyle(lineWidth: rr * 0.05, lineCap: .round))
        }
        // 안쪽 아래 빛 모임: 위쪽 빛이 렌즈를 지나 거꾸로 맺힌 밝은 띠 (실제 물방울 사진에서 가장 눈에 띄는 부분).
        // v1.0.32: 작은 타원 → 아래 둘레를 따라 넓게 (v1.0.33: 위 끝은 또렷하지 않고 서서히) (몸에 잘려 아래는 몸 모양을 따름)
        let cp = e.surface(80, 0.62), cq = pt(e.bc.x + cp.x, e.bc.y + cp.y)
        var pool = add
        pool.translateBy(x: cq.x, y: cq.y)
        pool.scaleBy(x: 1, y: 0.64)
        let pr = rr * 0.95   // v1.0.33: 위 끝도 서서히 옅어지게
        pool.fill(Path(ellipseIn: CGRect(x: -pr, y: -pr, width: pr * 2, height: pr * 2)),
                  with: .radialGradient(Gradient(stops: [.init(color: c(light, 0.4 * hl), location: 0), .init(color: c(light, 0.27 * hl), location: 0.45),
                                                         .init(color: c(light, 0.09 * hl), location: 0.8), .init(color: c(light, 0), location: 1)]),
                                        center: .zero, startRadius: 0, endRadius: pr))
        // v1.0.32: 아래 하얀 초승달이 딱딱한 그림처럼 보여 → 얇고 옅게 (밝은 띠는 위 빛 모임이 맡음)
        add.fill(crescent(e, pt, from: 22, to: 108, frac: 0.87, width: 0.07, R: R), with: .color(c(light, 0.45)))
        // 둘레 안쪽 가는 빛 (프레넬)
        add.stroke(body, with: .color(c(light, 0.28)), lineWidth: R * 0.06)
        // 왼쪽 위 크고 부드러운 광택
        let hp = e.surface(228, 0.5), hq = pt(e.bc.x + hp.x, e.bc.y + hp.y)
        var gloss = g
        gloss.translateBy(x: hq.x, y: hq.y)
        gloss.rotate(by: .degrees(-38))
        gloss.fill(Path(ellipseIn: CGRect(x: -rr * 0.38, y: -rr * 0.21, width: rr * 0.76, height: rr * 0.42)),
                with: .radialGradient(Gradient(colors: [.white.opacity(hl * 0.5), .white.opacity(hl * 0.16), .white.opacity(hl * 0)]), center: .zero, startRadius: 0, endRadius: rr * 0.38))
        // 반짝 반사: 왼쪽 긴 줄과 점 둘
        g.fill(crescent(e, pt, from: 146, to: 214, frac: 0.85, width: 0.09, R: R), with: .color(.white.opacity(hl * 0.92)))
        for (d, fr, s) in [(232.0, 0.62, 0.05), (-18.0, 0.86, 0.026)] {
            let p = e.surface(d, fr), q = pt(e.bc.x + p.x, e.bc.y + p.y)
            let r = R * CGFloat(s)
            g.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(hl * 0.95)))
        }
        // 갈라진 방울마다 작은 반사
        for b in e.blobs where b.r > 0.12 {
            let q = pt(b.x - b.r * 0.42, b.y - b.r * 0.45), r = R * CGFloat(b.r) * 0.16
            g.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(hl * 0.9)))
        }
        // 달 아이템: 표면에 비친 초승달
        if e.moon > 0.02 {
            let p = e.surface(-48, 0.55), q = pt(e.bc.x + p.x, e.bc.y + p.y)
            let r = rr * 0.17
            var m = add
            m.clip(to: Path(ellipseIn: CGRect(x: q.x - r * 0.55, y: q.y - r * 1.15, width: r * 2, height: r * 2)), options: .inverse)
            m.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(hl * 0.55 * e.moon)))
        }
        // 가장자리 또렷한 빛 (안쪽)과 바깥 가는 테
        g.stroke(body, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(hl * 0.75), location: 0), .init(color: .white.opacity(hl * 0.05), location: 0.5),
                                                              .init(color: c(light, 0.5), location: 1)]), startPoint: tl, endPoint: br),
                 lineWidth: R * 0.035)
        ctx.stroke(body, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(hl * 0.3), location: 0), .init(color: .white.opacity(hl * 0), location: 0.55),
                                                                .init(color: c(deep, 0.5), location: 1)]), startPoint: tl, endPoint: br),
                   lineWidth: max(1, R * 0.012))

        // 작은 것들
        for b in e.bits { drawBit(ctx, b, pt, R: R, col: col, light: light, deep: deep) }
        if e.lens > 0.02 { drawLens(ctx, lensP, R * 0.3 * CGFloat(e.lens), col: col, light: light, a: e.lens) }
        // v1.0.28 집: 톡 친 곳에 물결이 퍼짐
        for r0 in e.rings {
            let u = (e.now - r0.t) / 1.2
            guard u >= 0 && u < 1 else { continue }
            let q = pt(r0.x, r0.y)
            for k in 0..<2 {
                let uk = u - Double(k) * 0.18
                guard uk > 0 else { continue }
                let rr = R * CGFloat(0.12 + 0.9 * uk)
                ctx.stroke(Path(ellipseIn: CGRect(x: q.x - rr, y: q.y - rr * 0.8, width: rr * 2, height: rr * 1.6)),
                           with: .color(c(light, 0.5 * (1 - uk) * hl)), lineWidth: max(1, R * 0.02 * CGFloat(1 - uk)))
            }
        }
    }

    /// 충전: 몸 안 아래부터 물이 차오름. 수면은 물결치고 거품이 올라감 (v1.0.28)
    private static func drawFill(_ g: GraphicsContext, _ bb: CGRect, _ e: DropEngine, R: CGFloat, col: (Double, Double, Double),
                                 light: (Double, Double, Double), hl: Double) {
        let h = bb.height
        let top = bb.maxY - h * CGFloat(e.fill)
        let ph = e.fillPh
        var p = Path()
        p.move(to: CGPoint(x: bb.minX - 4, y: bb.maxY + 4))
        let n = 24
        var surf: [CGPoint] = []
        for i in 0...n {
            let u = Double(i) / Double(n)
            let x = bb.minX - 4 + (bb.width + 8) * CGFloat(u)
            let y = top + R * CGFloat(0.035 * sin(u * 9 + ph * 2.6) + 0.02 * sin(u * 17 - ph * 3.7))
            surf.append(CGPoint(x: x, y: y))
        }
        for q in surf { p.addLine(to: q) }
        p.addLine(to: CGPoint(x: bb.maxX + 4, y: bb.maxY + 4))
        p.closeSubpath()
        let deepW = (col.0 * 0.75, col.1 * 0.9, col.2 * 0.95)
        g.fill(p, with: .linearGradient(Gradient(colors: [c(mixW(col, 0.25), 0.5), c(deepW, 0.62)]),
                                        startPoint: CGPoint(x: bb.midX, y: top), endPoint: CGPoint(x: bb.midX, y: bb.maxY)))
        var line = Path()
        line.addLines(surf)
        g.stroke(line, with: .color(c(light, 0.75 * hl)), lineWidth: max(1, R * 0.025))
        // 거품: 바닥에서 수면까지 올라감
        let span = Double(bb.maxY - top)
        guard span > 4 else { return }
        for k in 0..<7 {
            let sd = Double(k) * 0.37
            var u = ph * (0.18 + 0.05 * Double(k % 3)) + sd
            u -= floor(u)
            let x = bb.minX + bb.width * CGFloat(0.22 + 0.56 * (sd * 1.7).truncatingRemainder(dividingBy: 1)) + R * CGFloat(0.03 * sin(ph * 3 + sd * 9))
            let y = bb.maxY - CGFloat(span * u) - R * 0.04
            let r = R * CGFloat(0.022 + 0.014 * Double(k % 3))
            g.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.45 * hl * (1 - u * 0.6))), lineWidth: 1)
        }
    }

    /// 비: 바탕에 옅은 빗줄기 (물방울에 붙는 빗방울은 엔진의 작은 것들). 시인성을 해치지 않게 아주 옅게
    private static func drawRain(_ ctx: GraphicsContext, W: CGFloat, H: CGFloat, now: Double, k: Double, night: Double) {
        func rnd(_ n: Int, _ s: Double) -> Double { let v = sin(Double(n) * 12.9898 + s * 78.233) * 43758.5453; return v - floor(v) }
        let count = Int(8 + 26 * k)
        let a = (0.05 + 0.08 * k) * (1 - 0.35 * night)
        for n in 0..<count {
            let sp = 0.9 + 0.6 * rnd(n, 1)
            var u = now * sp * 0.9 + rnd(n, 2)
            u -= floor(u)
            let x = W * CGFloat(rnd(n, 3)) - CGFloat(u) * H * 0.12
            let y = -H * 0.1 + CGFloat(u) * H * 1.2
            let len = H * CGFloat(0.04 + 0.05 * rnd(n, 4))
            var p = Path()
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x - len * 0.1, y: y + len))
            ctx.stroke(p, with: .color(.white.opacity(a)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }

    /// 표면을 따라가는 초승달 반사 (각도 도, frac 표면 비율, width 가운데 두께)
    private static func crescent(_ e: DropEngine, _ pt: (Double, Double) -> CGPoint, from: Double, to: Double, frac: Double, width: Double, R: CGFloat) -> Path {
        var outer: [CGPoint] = [], inner: [CGPoint] = []
        let n = 18
        for i in 0...n {
            let u = Double(i) / Double(n)
            let d = from + (to - from) * u
            let w = sin(.pi * u) * width / max(0.3, e.sz)
            let a = e.surface(d, frac + w / 2), b = e.surface(d, frac - w / 2)
            outer.append(pt(e.bc.x + a.x, e.bc.y + a.y)); inner.append(pt(e.bc.x + b.x, e.bc.y + b.y))
        }
        var p = Path()
        p.move(to: outer[0])
        for q in outer.dropFirst() { p.addLine(to: q) }
        for q in inner.reversed() { p.addLine(to: q) }
        p.closeSubpath()
        return p
    }

    private static func drawBit(_ ctx: GraphicsContext, _ b: DropEngine.Bit, _ pt: (Double, Double) -> CGPoint, R: CGFloat,
                                col: (Double, Double, Double), light: (Double, Double, Double), deep: (Double, Double, Double)) {
        let q = pt(b.x, b.y)
        let r = R * CGFloat(b.r)
        let life = b.age / max(0.01, b.life)
        switch b.kind {
        case .tear, .sweat, .drip, .peel, .spit, .splash, .trail, .rain:
            guard b.free || b.kind == .splash || b.kind == .trail else { return }   // 몸에 붙은 동안은 몸과 함께 그려짐
            let fade = b.kind == .splash || b.kind == .trail ? 1 - life : (life > 0.75 ? (1 - life) / 0.25 : 1)
            var g = ctx
            g.opacity = fade
            g.translateBy(x: q.x, y: q.y)
            let v = hypot(b.vx, b.vy)
            if v > 0.5 { g.rotate(by: .radians(atan2(b.vy, b.vx) - .pi / 2)); g.scaleBy(x: 0.86, y: CGFloat(min(1.45, 1 + v * 0.08))) }
            let o = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
            // v1.0.32 사실감: 작은 물방울도 속은 맑고(뒤가 비침) 둘레는 짙게, 아래 안쪽에 밝은 빛, 위에 작은 반사 (실제 사진처럼)
            g.fill(o, with: .radialGradient(Gradient(stops: [.init(color: c(col, 0.12), location: 0), .init(color: c(col, 0.3), location: 0.7),
                                                             .init(color: c(deep, 0.75), location: 1)]),
                                            center: .zero, startRadius: 0, endRadius: r))
            var lo = g
            lo.clip(to: o)
            lo.fill(Path(ellipseIn: CGRect(x: -r * 0.85, y: r * 0.05, width: r * 1.7, height: r * 1.1)),
                    with: .radialGradient(Gradient(colors: [c(light, 0.7), c(light, 0)]), center: CGPoint(x: 0, y: r * 0.75), startRadius: 0, endRadius: r * 0.9))
            g.stroke(o, with: .color(c(light, 0.35)), lineWidth: max(0.7, r * 0.08))
            let s = r * 0.28
            g.fill(Path(ellipseIn: CGRect(x: -r * 0.45 - s / 2, y: -r * 0.5 - s / 2, width: s, height: s)), with: .color(.white.opacity(0.9)))
        case .poke:
            return
        case .bubble, .zzz, .snot:
            // 거품: 얇은 막 + 반사, 끝에 톡 터짐
            let pop = b.kind == .snot ? 0 : max(0, (life - 0.88) / 0.12)
            let a = (b.kind == .snot ? 1 : min(1, life * 6)) * (1 - pop)
            let rr = r * (1 + CGFloat(pop) * 0.5)
            let o = Path(ellipseIn: CGRect(x: q.x - rr, y: q.y - rr, width: rr * 2, height: rr * 2))
            ctx.fill(o, with: .radialGradient(Gradient(colors: [c(light, 0.04 * a), c(light, 0.16 * a)]), center: q, startRadius: 0, endRadius: rr))
            ctx.stroke(o, with: .color(c(mixW(light, 0.5), 0.55 * a)), lineWidth: max(1, R * 0.012))
            var arc = Path()
            arc.addArc(center: q, radius: rr * 0.7, startAngle: .degrees(200), endAngle: .degrees(250), clockwise: false)
            ctx.stroke(arc, with: .color(.white.opacity(0.75 * a)), style: StrokeStyle(lineWidth: max(1, rr * 0.14), lineCap: .round))
        case .steam:
            let a = (1 - life) * 0.4
            ctx.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(a), Color.white.opacity(0)]), center: q, startRadius: 0, endRadius: r))
        case .glint:
            // 반짝: 네 갈래 빛
            let k = sin(.pi * life)
            let s = r * CGFloat(k)
            var p = Path()
            p.move(to: CGPoint(x: q.x, y: q.y - s))
            p.addQuadCurve(to: CGPoint(x: q.x + s, y: q.y), control: q)
            p.addQuadCurve(to: CGPoint(x: q.x, y: q.y + s), control: q)
            p.addQuadCurve(to: CGPoint(x: q.x - s, y: q.y), control: q)
            p.addQuadCurve(to: CGPoint(x: q.x, y: q.y - s), control: q)
            var g = ctx
            g.blendMode = .plusLighter
            g.fill(p, with: .color(.white.opacity(0.95 * k)))
        case .heart:
            // 물 하트: 분홍빛이 도는 투명한 물
            let a = life < 0.15 ? life / 0.15 : (life > 0.7 ? (1 - life) / 0.3 : 1)
            let pink = (1.0, 0.55, 0.75)
            let hc = (col.0 * 0.4 + pink.0 * 0.6, col.1 * 0.4 + pink.1 * 0.6, col.2 * 0.4 + pink.2 * 0.6)
            let hp = heart(q, r)
            ctx.fill(hp, with: .radialGradient(Gradient(colors: [c(mixW(hc, 0.5), 0.9 * a), c(hc, 0.75 * a)]),
                                               center: CGPoint(x: q.x - r * 0.3, y: q.y - r * 0.3), startRadius: 0, endRadius: r * 1.4))
            let s = r * 0.22
            ctx.fill(Path(ellipseIn: CGRect(x: q.x - r * 0.5 - s / 2, y: q.y - r * 0.45 - s / 2, width: s, height: s)), with: .color(.white.opacity(0.9 * a)))
        }
    }

    private static func heart(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y + r * 0.85))
        p.addCurve(to: CGPoint(x: c.x - r, y: c.y - r * 0.15), control1: CGPoint(x: c.x - r * 0.35, y: c.y + r * 0.5), control2: CGPoint(x: c.x - r, y: c.y + r * 0.25))
        p.addCurve(to: CGPoint(x: c.x, y: c.y - r * 0.45), control1: CGPoint(x: c.x - r, y: c.y - r * 0.8), control2: CGPoint(x: c.x - r * 0.2, y: c.y - r * 0.85))
        p.addCurve(to: CGPoint(x: c.x + r, y: c.y - r * 0.15), control1: CGPoint(x: c.x + r * 0.2, y: c.y - r * 0.85), control2: CGPoint(x: c.x + r, y: c.y - r * 0.8))
        p.addCurve(to: CGPoint(x: c.x, y: c.y + r * 0.85), control1: CGPoint(x: c.x + r, y: c.y + r * 0.25), control2: CGPoint(x: c.x + r * 0.35, y: c.y + r * 0.5))
        p.closeSubpath()
        return p
    }

    /// 물 렌즈 (돋보기 아이템): 테가 두꺼운 작은 물방울
    private static func drawLens(_ ctx: GraphicsContext, _ q: CGPoint, _ r: CGFloat, col: (Double, Double, Double), light: (Double, Double, Double), a: Double) {
        let o = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2))
        ctx.fill(o, with: .radialGradient(Gradient(colors: [c(light, 0.12 * a), c(col, 0.3 * a)]), center: q, startRadius: 0, endRadius: r))
        var g = ctx
        g.clip(to: o)
        g.stroke(o, with: .color(c(col, 0.55 * a)), lineWidth: r * 0.35)
        ctx.stroke(o, with: .color(.white.opacity(0.6 * a)), lineWidth: max(1, r * 0.06))
        var arc = Path()
        arc.addArc(center: q, radius: r * 0.72, startAngle: .degrees(195), endAngle: .degrees(255), clockwise: false)
        ctx.stroke(arc, with: .color(.white.opacity(0.85 * a)), style: StrokeStyle(lineWidth: r * 0.12, lineCap: .round))
    }

    // MARK: 장 → 윤곽 (마칭 스퀘어)

    /// 격자 꼭짓점마다 값(안쪽 +, 바깥 −)으로 닫힌 윤곽선들을 찾음. 가장자리 꼭짓점은 늘 바깥이어야 함
    static func contours(nx: Int, ny: Int, value: (Int, Int) -> Double, point: @escaping (Double, Double) -> CGPoint) -> [[CGPoint]] {
        let W1 = nx + 1
        var v = [Double](repeating: -1, count: W1 * (ny + 1))
        for j in 0...ny { for i in 0...nx { v[j * W1 + i] = value(i, j) } }
        var pts: [Int: CGPoint] = [:]
        var adj: [Int: (Int, Int)] = [:]
        // 가로 변 (i,j)-(i+1,j): 키 2k, 세로 변 (i,j)-(i,j+1): 키 2k+1
        func hKey(_ i: Int, _ j: Int) -> Int {
            let k = (j * W1 + i) * 2
            if pts[k] == nil {
                let a = v[j * W1 + i], b = v[j * W1 + i + 1]
                let t = a / (a - b)
                pts[k] = point(Double(i) + t, Double(j))
            }
            return k
        }
        func vKey(_ i: Int, _ j: Int) -> Int {
            let k = (j * W1 + i) * 2 + 1
            if pts[k] == nil {
                let a = v[j * W1 + i], b = v[(j + 1) * W1 + i]
                let t = a / (a - b)
                pts[k] = point(Double(i), Double(j) + t)
            }
            return k
        }
        func link(_ a: Int, _ b: Int) {
            if let e = adj[a] { adj[a] = (e.0, b) } else { adj[a] = (b, -1) }
            if let e = adj[b] { adj[b] = (e.0, a) } else { adj[b] = (a, -1) }
        }
        for j in 0..<ny {
            for i in 0..<nx {
                let a = v[j * W1 + i], b = v[j * W1 + i + 1], c = v[(j + 1) * W1 + i + 1], d = v[(j + 1) * W1 + i]
                let idx = (a > 0 ? 8 : 0) | (b > 0 ? 4 : 0) | (c > 0 ? 2 : 0) | (d > 0 ? 1 : 0)
                if idx == 0 || idx == 15 { continue }
                // 변: 위 hKey(i, j), 아래 hKey(i, j + 1), 왼쪽 vKey(i, j), 오른쪽 vKey(i + 1, j)
                switch idx {
                case 1, 14: link(vKey(i, j), hKey(i, j + 1))
                case 2, 13: link(hKey(i, j + 1), vKey(i + 1, j))
                case 3, 12: link(vKey(i, j), vKey(i + 1, j))
                case 4, 11: link(hKey(i, j), vKey(i + 1, j))
                case 6, 9: link(hKey(i, j), hKey(i, j + 1))
                case 7, 8: link(vKey(i, j), hKey(i, j))
                case 5:
                    if (a + b + c + d) / 4 > 0 { link(vKey(i, j), hKey(i, j)); link(hKey(i, j + 1), vKey(i + 1, j)) }
                    else { link(hKey(i, j), vKey(i + 1, j)); link(vKey(i, j), hKey(i, j + 1)) }
                case 10:
                    if (a + b + c + d) / 4 > 0 { link(hKey(i, j), vKey(i + 1, j)); link(vKey(i, j), hKey(i, j + 1)) }
                    else { link(vKey(i, j), hKey(i, j)); link(hKey(i, j + 1), vKey(i + 1, j)) }
                default: break
                }
            }
        }
        var loops: [[CGPoint]] = []
        var seen = Set<Int>()
        for start in adj.keys where !seen.contains(start) {
            var loop: [CGPoint] = []
            var prev = -1, cur = start
            while true {
                seen.insert(cur)
                if let p = pts[cur] { loop.append(p) }
                guard let n = adj[cur] else { break }
                let next = n.0 != prev ? n.0 : n.1
                if next < 0 || next == start || seen.contains(next) { break }
                prev = cur; cur = next
            }
            if loop.count >= 4 { loops.append(loop) }
        }
        return loops
    }

    /// 점들을 매끈한 닫힌 곡선으로 (가운데점을 지나는 2차 곡선)
    static func smooth(_ l: [CGPoint]) -> Path {
        var p = Path()
        let n = l.count
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(l[n - 1], l[0]))
        for k in 0..<n { p.addQuadCurve(to: mid(l[k], l[(k + 1) % n]), control: l[k]) }
        p.closeSubpath()
        return p
    }
}
