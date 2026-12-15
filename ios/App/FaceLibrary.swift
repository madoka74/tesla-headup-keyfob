import SwiftUI

// 왕눈이 동작 목록 (v1.0.9, v1.0.11 손봄) — 이름·설명은 docs/face.md 3장과 같음
// v1.0.11 규칙: 위 눈꺼풀은 안 깎거나 0.28 이상 확실히, 기울기는 그때만. 웃음은 반달 눈동자(smile 0.8~1)
// 시각은 초. 되풀이 동작은 끝나면 처음 모양으로 부드럽게 돌아가 다시 시작함

enum FaceLibrary {
    static let blue = Color(red: 0.12, green: 0.47, blue: 1.0)     // FSD 파랑 (v1.0.11 더 선명하게)
    static let green = Color(red: 0.25, green: 0.88, blue: 0.45)   // 충전
    static let red = Palette.red
    static let amber = Palette.amber

    private static let o = Pose()
    /// 윙크한 모양: 왼쪽 눈만 위 눈꺼풀이 끝까지 내려와 감김, 얼굴은 그쪽으로 살짝 기울고 살짝 올라감 (뒤집으면 오른쪽 눈)
    private static let wink = Pose().tilt(-4).at(0, -0.03).L { $0.top = 1 }

    // MARK: 고르기

    static func clips(_ m: Mood, music: Bool, card: Bool = true) -> [Clip] {
        let all: [Clip]
        switch m {
        case .fsd: all = fsd
        case .drive: all = drive
        case .waiting: all = waiting
        case .turn(let s): all = turn(s)
        case .blind(let s): all = blind(s)
        case .blindTurn(let s): all = blindTurn(s)
        case .hazard: all = hazard
        case .reverse: all = reverse
        case .neutral: all = neutral
        case .parked: all = parked
        case .door(let d): all = door(d)
        case .asleep: all = asleep
        case .lost: all = lost
        case .camera: all = camera + cameraMore
        case .speeding(let strong): all = strong ? speedingStrong : speedingMild + speedingMildMore
        case .belt: all = belt
        case .attention: all = attention
        case .charging: all = charging
        }
        // 카드가 왕눈이 화면에 안 나오면 카드 쪽을 보는 동작은 빼고, 왼쪽 가장자리 빛도 화면 전체로
        let shown = card ? all : all.filter { !$0.card }.map { $0.noSide() }
        let ok = shown.filter { !$0.music || music }
        return ok.isEmpty ? shown.filter { !$0.music } : ok
    }

    static func event(_ e: FaceEvent) -> [Clip] {
        switch e {
        case .depart: return depart
        case .fsdOn: return fsdOn
        case .fsdOff: return fsdOff
        case .relief: return relief
        case .dazzle: return dazzle
        case .chargeOn: return chargeOn
        case .chargeOff: return chargeOff
        }
    }

    // MARK: FSD 주행 (가장 오래 보는 화면 — 15개, 눈 둘레 파란 빛)

    static let fsd: [Clip] = [
        Clip("편안히 앞", [(0, o.lids(0.3)), (2.5, o.lids(0.3).eyes(0.15)), (5, o.lids(0.3).eyes(-0.12, 0.05))]),
        Clip("콧노래", [(0, o.smile(0.8).tilt(-6).at(0, -0.04)), (0.6, o.smile(0.8).tilt(6).at(0, 0.03)),
                       (1.2, o.smile(0.8).tilt(-6).at(0, -0.04)), (1.8, o.smile(0.8).tilt(6).at(0, 0.03))])
            .fx(.notes).needsMusic(),
        Clip("창밖 구경", [(0, o), (1, o.look(-0.8)), (3.5, o.look(-0.8, -0.1)), (4.5, o), (6, o.look(0.8)), (8.5, o.look(0.8, 0.1)), (9.5, o)]),
        Clip("여유 반쯤", [(0, o.lids(0.45)), (3, o.lids(0.45).eyes(0.3)), (6, o.lids(0.5).eyes(-0.2, 0.1))]),
        Clip("차선 따라가기", [(0, o.eyes(-0.3)), (1.2, o.eyes(0.3)), (2.4, o.eyes(-0.3)), (3.6, o.eyes(0.3))]),
        Clip("힐끗", [(0, o), (2, o), (2.2, o.eyes(0.95).lids(0.3)), (3, o.eyes(0.95).lids(0.3)), (3.2, o), (5, o)]),
        Clip("감탄 반짝", [(0, o), (0.4, o.big(1.12).pupil(1.4)), (3, o.big(1.1).pupil(1.4).eyes(0, -0.1)), (3.6, o)])
            .fx([.sparkle, .shine]),
        Clip("하품 기지개", [(0, o), (1, o.lids(0.55, 0.3).tilt(-6)), (2.2, o.lids(0.88, 0.35).tilt(6)), (3, o.big(1.08)), (3.6, o), (6, o)]),
        Clip("별 반짝이", [(0, o.smile(0.9).eyes(0, -0.2)), (2, o.smile(0.9).eyes(0.2, -0.3)), (4, o.smile(0.9).eyes(-0.2, -0.25))])
            .fx([.shine, .sparkle]),
        Clip("빛 따라 한 바퀴", [(0, o.eyes(0, -0.9)), (1.5, o.eyes(0.9, 0)), (3, o.eyes(0, 0.9)), (4.5, o.eyes(-0.9, 0)), (5.2, o.eyes(-0.64, -0.64))])
            .fx(.orbit).fixed(),
        Clip("졸린 척 깜짝", [(0, o), (2, o.lids(0.6)), (3.5, o.lids(0.88)), (3.75, o.big(1.15).pupil(0.8)), (4.4, o), (6, o)]).noBlink(),
        Clip("신남 바운스", [(0, o.smile(1)), (0.3, o.smile(1).big(1.08).at(0, -0.12)), (0.6, o.smile(1)), (0.9, o.smile(1).big(1.08).at(0, -0.12)),
                         (1.2, o.smile(1)), (3, o.smile(0.85))]).fx(.sparkle),
        Clip("하늘 보기", [(0, o), (1, o.look(0.1, -0.85)), (4, o.look(-0.2, -0.8)), (5, o)]),
        Clip("멍", [(0, o.pupil(0.75).gap(1.05)), (4, o.pupil(0.75).gap(1.05).eyes(0.05, 0.1))]).noBlink(),
        // v1.0.13: 한쪽 눈만 위 눈꺼풀이 끝까지 내려와 감았다 뜸. 뜬 눈과 눈동자 모양은 그대로, 저절로 깜빡임 없음
        Clip("윙크", [(0, o), (1.6, o), (1.75, wink), (2.35, wink), (2.6, o), (4, o)]).fx(.sparkle).noBlink(),
    ].map { $0.halo(blue) }

    // MARK: 직접 운전

    static let drive: [Clip] = [
        Clip("집중", [(0, o.lids(0.3).angry(0.15)), (3, o.lids(0.3).angry(0.15).eyes(0.1)), (6, o.lids(0.3).angry(0.15).eyes(-0.1))]),
        Clip("좌우 살피기", [(0, o), (1.5, o.look(-0.5)), (3, o), (4.5, o.look(0.5)), (6, o)]),
        Clip("거울 확인", [(0, o), (2.5, o), (2.8, o.eyes(0, -0.85)), (3.6, o.eyes(0, -0.85)), (3.9, o), (6, o)]),
        Clip("즐거운 드라이브", [(0, o.smile(0.8).tilt(-3)), (2, o.smile(0.8).tilt(3)), (4, o.smile(0.8).tilt(-3))]),
    ]

    // MARK: 신호 대기 (D에서 1초 넘게 멈춤, v1.0.16)

    static let waiting: [Clip] = [
        Clip("두리번", [(0, o), (1.2, o.look(-0.7)), (2.6, o.look(-0.7)), (3.2, o.look(0.7)), (4.6, o.look(0.7)), (5.4, o)]),
        Clip("심심 톡톡", [(0, o.lids(0.4).eyes(0.6, 0.3)), (0.5, o.lids(0.4).eyes(0.6, 0.3).at(0, 0.03)),
                        (1, o.lids(0.4).eyes(0.6, 0.3)), (1.5, o.lids(0.4).eyes(0.6, 0.3).at(0, 0.03))]),
        Clip("기다리며 하품", [(0, o), (1.5, o.lids(0.6, 0.3)), (2.8, o.lids(0.9, 0.4).tilt(5)), (3.6, o), (6, o.lids(0.3))]).fx(.dozeZ),
        Clip("신호 보기", [(0, o.eyes(0, -0.6)), (2, o.eyes(0.1, -0.7).big(1.04)), (4, o.eyes(-0.1, -0.6))]),
    ]

    // MARK: 깜빡이 (−1 왼쪽, 1 오른쪽) — 그쪽 가장자리가 주황으로 깜빡임

    static func turn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("그쪽 보기", [(0, o.look(0.85 * k).tilt(4 * k)), (3, o.look(0.85 * k, 0.1).tilt(5 * k))]),
            Clip("고개 돌려 확인", [(0, o.look(0.8 * k)), (1.2, o), (2, o.look(0.9 * k).big(1.05)), (3.4, o.look(0.9 * k))]),
            Clip("깜빡이 박자", [(0, o.look(0.7 * k)), (0.37, o.look(0.7 * k).big(1.06)), (0.74, o.look(0.7 * k))]),
        ].map { $0.glow(amber, side: s, pulse: true).fixed() }
    }

    // MARK: 사각지대 (빨강, 그쪽을 봄 — 0이면 양쪽)

    static func blind(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        if s == 0 {
            return [
                Clip("양쪽 깜짝", [(0, o.big(1.15).pupil(0.7).gap(1.1)), (1.5, o.big(1.12).pupil(0.7).gap(1.1).eyes(0, 0.1))]).fx(.exclaim),
                Clip("양쪽 경계", [(0, o.angry(0.3).lids(0.3).eyes(-0.8)), (0.8, o.angry(0.3).lids(0.3).eyes(0.8))]).shake(0.01),
                Clip("움츠림", [(0, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9)), (2, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).eyes(0, 0.3))]).fx(.sweat),
            ].map { $0.tint(red).glow(red, pulse: true).fixed() }
        }
        return [
            Clip("깜짝 그쪽", [(0, o.look(0.85 * k).big(1.15).pupil(0.7)), (2, o.look(0.9 * k).big(1.12).pupil(0.7))]).fx(.exclaim),
            Clip("경계", [(0, o.look(0.8 * k).angry(0.3).lids(0.3)), (2, o.look(0.85 * k).angry(0.35).lids(0.32))]).shake(0.01),
            Clip("흘끔흘끔", [(0, o.look(0.85 * k)), (0.6, o.look(0.1 * k)), (1.2, o.look(0.85 * k)), (1.8, o.look(0.1 * k))]).fx(.sweat),
        ].map { $0.tint(red).glow(red, side: s, pulse: true).fixed() }
    }

    /// 사각지대 쪽으로 깜빡이를 켬 — 가장 센 경고
    static func blindTurn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("안 돼!", [(0, o.look(0.9 * k).big(1.22).pupil(0.6)), (1, o.look(0.9 * k).big(1.2).pupil(0.6))])
                .fx(.exclaim).shake(0.018),
            Clip("고개 저어", [(0, o.angry(0.45).lids(0.28).at(-0.12, 0)), (0.25, o.angry(0.45).lids(0.28).at(0.12, 0)),
                            (0.5, o.angry(0.45).lids(0.28).at(-0.12, 0)), (0.75, o.angry(0.45).lids(0.28).at(0.12, 0)),
                            (1.2, o.look(0.9 * k).angry(0.45).lids(0.28))]).fx(.exclaim),
        ].map { $0.tint(red).glow(red, side: s, pulse: true).fixed().noBlink() }
    }

    // MARK: 비상등

    static let hazard: [Clip] = [
        Clip("놀람 동심원", [(0, o.big(1.1)), (1.5, o.big(1.12).eyes(0, -0.1))]).fx(.rings).glow(red, pulse: true),
        // 36번: 동그란 눈, 눈동자가 따로 빙글. 동심원·테두리 빛은 35·37과 같은 것 (v1.0.13)
        Clip("티타 비상등", [(0, o)]).fx([.roll, .rings]).glow(red, pulse: true).noBlink(),
        Clip("주변 경계", [(0, o.look(-0.7)), (1, o.look(0.7)), (2, o.look(0, 0.5)), (3, o)]).fx(.rings).glow(red, pulse: true),
    ].map { $0.fixed() }

    // MARK: 후진 R

    // v1.0.14 다시 만듦: 세 동작 모두 눈이 아래(뒤)를 봄. 후진이라는 건 아래 가장자리 흰 빛 + 아래로 흐르는 꺾쇠로 늘 보여 줌(Face.drawSign)
    static let reverse: [Clip] = [
        Clip("뒤 보기", [(0, o.look(0, 0.85)), (1.6, o.look(0.18, 0.9)), (3.2, o.look(-0.18, 0.9))]),
        Clip("조심조심", [(0, o.lids(0.3).angry(-0.2).look(0, 0.75)), (0.6, o.lids(0.3).angry(-0.2).look(0, 0.9)),
                       (1.2, o.lids(0.3).angry(-0.2).look(0, 0.75)), (1.8, o.lids(0.3).angry(-0.2).look(0, 0.9))]).fx(.sweat),
        Clip("거울 보기", [(0, o.look(-0.85, 0.6)), (1.8, o.look(-0.85, 0.65)), (2.4, o.look(0.85, 0.6)), (4.2, o.look(0.85, 0.65))]),
    ]

    // MARK: 중립 N

    static let neutral: [Clip] = [
        Clip("갸웃", [(0, o.tilt(10)), (2, o.tilt(12).eyes(0.2, -0.2))]).fx(.question),
        Clip("기다림", [(0, o.lids(0.3)), (3, o.lids(0.3).eyes(0.3, 0.1)), (6, o.lids(0.35).eyes(-0.3))]),
        Clip("멀뚱", [(0, o.pupil(0.8).big(1.05)), (3, o.pupil(0.8).big(1.05).eyes(0, 0.15))]),
    ]

    // MARK: 주차 P (문 닫힘, 잠기지 않음)

    static let parked: [Clip] = [
        Clip("편안", [(0, o.smile(0.8)), (3, o.smile(0.8).eyes(0.4)), (6, o.smile(0.8).eyes(-0.4))]),
        Clip("꾸벅꾸벅", [(0, o.lids(0.5)), (2, o.lids(0.75).at(0, 0.06)), (2.3, o.lids(0.3)), (4.5, o.lids(0.65).at(0, 0.05))]).noBlink(),
        Clip("두리번", [(0, o), (1.5, o.look(-0.6, -0.2)), (3, o.look(0.6, 0.1)), (4.5, o)]),
        Clip("반가워", [(0, o.smile(1).big(1.06)), (1.5, o.smile(1).big(1.06).tilt(6)), (3, o.smile(1).big(1.06).tilt(-6))]).fx(.hearts),
        Clip("음악 감상", [(0, o.smile(0.9).eyes(-0.2, -0.25).tilt(-8)), (0.8, o.smile(0.9).eyes(0.2, -0.25).tilt(8))]).fx(.notes).needsMusic(),
    ]

    // MARK: 주차 중 문 열림 — 열린 곳을 봄. 어디가 열렸는지는 눈 아래 차 그림(Face.drawSign)이 보여 줌
    // mask 비트: 1 운전석 2 조수석 4 운전석 뒤 8 조수석 뒤 16 프렁크 32 트렁크. 여러 곳이면 차례로 봄 (v1.0.14)

    static func door(_ mask: Int) -> [Clip] {
        var spots: [(CGFloat, CGFloat)] = []
        let left = mask & 5, right = mask & 10
        if left != 0 { spots.append((-0.8, left & 1 != 0 ? -0.3 : 0.5)) }
        if right != 0 { spots.append((0.8, right & 2 != 0 ? -0.3 : 0.5)) }
        if mask & 16 != 0 { spots.append((0, -0.85)) }
        if mask & 32 != 0 { spots.append((0, 0.65)) }   // 트렁크: 눈이 아래 차 그림을 가리지 않을 만큼만
        if spots.isEmpty { spots = [(0, 0.65)] }
        let (x, y) = spots[0]
        if spots.count == 1 {
            return [
                Clip("어? 열렸네", [(0, o.look(x, y).big(1.06)), (2, o.look(x, y).big(1.06).tilt(6))]).fx(.question),
                Clip("바람 들어와", [(0, o.look(x, y).angry(-0.25).lids(0.3)), (2, o.look(x * 0.9, y).angry(-0.3).lids(0.32))]),
                Clip("왔다 갔다", [(0, o.look(x, y)), (1.4, o), (2.4, o.look(x, y)), (3.8, o)]),
            ].map { $0.fixed() }
        }
        // 여러 곳: 열린 곳을 하나씩 차례로 봄
        func tour(_ f: (Pose) -> Pose, hold: Double) -> [(Double, Pose)] {
            var k: [(Double, Pose)] = []
            var t = 0.0
            for (a, b) in spots { k.append((t, f(o.look(a, b)))); k.append((t + hold, f(o.look(a, b)))); t += hold + 0.5 }
            return k
        }
        return [
            Clip("어? 여기도", tour({ $0.big(1.06) }, hold: 1.2)).fx(.question),
            Clip("바람 들어와", tour({ $0.angry(-0.25).lids(0.3) }, hold: 1.6)),
            Clip("왔다 갔다", tour({ $0 }, hold: 0.9)),
        ].map { $0.fixed() }
    }

    // MARK: 잠김·차 잠듦

    static let asleep: [Clip] = [
        // v1.0.12: 셋이 확실히 다르게 — 52 아래로 늘어져 숨쉬며 z / 53 고개 기울여 꿈(하트) / 54 한쪽 눈만 번쩍 떠서 둘러봄
        Clip("새근새근", [(0, o.lids(1).at(0, 0.18)), (1.8, o.lids(1).at(0, 0.1).big(1.06))]).fx(.zzz),
        Clip("행복한 꿈", [(0, o.lids(1).tilt(-14).at(-0.05, -0.05)), (2.4, o.lids(1).tilt(14).at(0.05, -0.05))]).fx(.hearts),
        Clip("한쪽 실눈", [(0, o.lids(1)), (2.5, o.lids(1)), (2.9, o.lids(1).R { $0.top = 0; $0.w = 1.12; $0.h = 1.12; $0.px = -0.6 }),
                        (3.9, o.lids(1).R { $0.top = 0; $0.w = 1.12; $0.h = 1.12; $0.px = 0.6 }), (4.4, o.lids(1))]).fx(.dozeZ),
    ].map { $0.noBlink() }

    // MARK: 연결 없음 (블루투스도 TITA도 안 됨)

    static let lost: [Clip] = [
        Clip("어디 갔지?", [(0, o.look(-0.6)), (1.5, o.look(0.6)), (3, o.look(0, -0.4))]),
        Clip("갸웃 물음", [(0, o.tilt(-10).pupil(0.8)), (2, o.tilt(10).pupil(0.8))]),
        Clip("시무룩", [(0, o.angry(-0.35).lids(0.3).eyes(0, 0.4)), (3, o.angry(-0.35).lids(0.35).eyes(0.2, 0.45))]),
    ].map { $0.fx(.question) }

    // MARK: 과속 카메라 앞 (아직 안 넘음) — 주황 눈 둘레 + 눈 위 카메라 표시, 왼쪽 카드 쪽을 힐끗 (v1.0.14 왼쪽 가장자리 빛 뺌)

    static let camera: [Clip] = [
        Clip("카드 힐끗", [(0, o), (1, o.look(-0.8)), (2.5, o.look(-0.8)), (3.2, o), (5, o)]).looksAtCard(),
        Clip("조심 땀", [(0, o.lids(0.3).angry(-0.25)), (2, o.lids(0.32).angry(-0.25).eyes(0, 0.2))]).fx(.sweat),
        Clip("속도 확인", [(0, o), (1, o.eyes(0, 0.75)), (2.2, o.eyes(0, 0.75)), (2.8, o), (4.5, o)]),
    ].map { $0.halo(amber).fixed() }

    // MARK: 과속 — 조금(10km/h 미만) 2개, 많이(10 이상) 2개, 빨강 (v1.0.14 조금일 때 왼쪽 가장자리 빛 뺌, 많이는 화면 테두리 전체 그대로)

    static let speedingMild: [Clip] = [
        Clip("천천히~", [(0, o.angry(0.25).lids(0.3)), (1.2, o.angry(0.25).lids(0.3).eyes(0, 0.6)), (2.4, o.angry(0.25).lids(0.3))]),
        Clip("흘겨보기", [(0, o.lids(0.45).angry(0.35).eyes(-0.7)), (2, o.lids(0.5).angry(0.35).eyes(-0.75, 0.1))]).fx(.sweat).looksAtCard(),
    ].map { $0.tint(red).halo(red).fixed() }

    static let speedingStrong: [Clip] = [
        Clip("화났어", [(0, o.angry(0.55).lids(0.28)), (0.5, o.angry(0.6).lids(0.28).big(1.05)), (1, o.angry(0.55).lids(0.28))])
            .fx(.exclaim).shake(0.012),
        Clip("브레이크!", [(0, o.big(1.2).pupil(0.6)), (0.6, o.big(1.24).pupil(0.55).at(0, -0.04))]).shake(0.016),
    ].map { $0.tint(red).halo(red).glow(red, pulse: true).fixed().noBlink() }

    // MARK: 달리는데 안전벨트 풂

    static let belt: [Clip] = [
        Clip("벨트!", [(0, o.eyes(-0.6, 0.8).lids(0.3).angry(0.25)), (1.2, o.lids(0.3).angry(0.25)), (2, o.eyes(-0.6, 0.8).lids(0.3).angry(0.25))]).fx(.exclaim),
        Clip("부탁해요", [(0, o.angry(-0.35).lids(0.3).pupil(1.3)), (2, o.angry(-0.35).lids(0.3).pupil(1.3).eyes(-0.4, 0.5))]).fx([.sweat, .shine]),
    ].map { $0.glow(amber, pulse: true).fixed() }

    // MARK: 한 번만 하는 반응

    /// P에서 D로
    static let depart: [Clip] = [
        Clip("출발!", [(0, o), (0.3, o.big(1.15)), (0.9, o.smile(0.9)), (2.2, o.smile(0.9))]).fx(.sparkle),
        Clip("신나서 통통", [(0, o.smile(1)), (0.25, o.smile(1).big(1.08).at(0, -0.12)), (0.5, o.smile(1)), (0.75, o.smile(1).big(1.08).at(0, -0.12)), (1.6, o)]),
        Clip("앞으로 각오", [(0, o), (0.5, o.angry(0.2).lids(0.3)), (1.8, o.angry(0.2).lids(0.3).eyes(0, -0.1))]),
    ].map { $0.once() }

    static let fsdOn: [Clip] = [
        Clip("맡겨줘", [(0, o), (0.4, o.big(1.1).pupil(1.3)), (1.6, o.smile(0.9)), (2.4, o.smile(0.9))]).fx([.sparkle, .shine]),
        Clip("윙크 맡김", [(0, o), (0.35, o), (0.5, wink), (1.1, wink), (1.35, o), (2.2, o)]).noBlink(),
        Clip("파란 빛 한 바퀴", [(0, o.eyes(0, -0.9)), (1.5, o.eyes(0.9, 0)), (3, o.eyes(0, 0.9)), (4.5, o.eyes(-0.9, 0)), (5.4, o)]).fx(.orbit),
    ].map { $0.halo(blue).once().fixed() }

    static let fsdOff: [Clip] = [
        Clip("바통 넘김", [(0, o.big(1.08)), (0.6, o.at(0, 0.06)), (1, o), (1.6, o.angry(0.15).lids(0.3))]),
        Clip("어? 직접", [(0, o.big(1.15).pupil(0.8)), (1.2, o.big(1.1)), (2, o)]).fx(.exclaim),
        Clip("끄덕", [(0, o), (0.3, o.at(0, 0.08).lids(0.3)), (0.6, o), (0.9, o.at(0, 0.08).lids(0.3)), (1.4, o)]),
    ].map { $0.once() }

    /// 과속 카메라를 지났거나 과속이 풀림
    static let relief: [Clip] = [
        Clip("휴~", [(0, o.lids(0.5).angry(-0.2)), (1, o.lids(0.6).angry(-0.2).at(0, 0.05)), (2, o.smile(0.8))]).fx(.sweat),
        Clip("잘했어", [(0, o.smile(1)), (1.6, o.smile(1).big(1.06).tilt(6))]).fx(.sparkle),
        Clip("한숨 돌림", [(0, o.lids(0.8)), (0.8, o.lids(0.8)), (1.4, o.big(1.05)), (2, o)]),
    ].map { $0.once() }

    /// 상향등 켬
    static let dazzle: [Clip] = [
        Clip("눈부셔", [(0, o.lids(0.72, 0.28).angry(-0.2).pupil(0.6)), (1.5, o.lids(0.68, 0.28).angry(-0.2).pupil(0.6))]).fx(.sparkle),
        Clip("찡긋", [(0, o.smile(0.9)), (0.4, o.lids(0.85)), (1.4, o.smile(0.9)), (2, o)]),
    ].map { $0.once().noBlink() }

    // MARK: v1.0.11에 더한 것 (81번부터) — 전방 주시 경고·충전은 v1.0.15부터 TITA 신호로 실제 화면에도 나옴

    /// 전방 주시 경고 — 주황, 정면을 크게 봄
    static let attention: [Clip] = [
        Clip("앞을 봐요!", [(0, o.big(1.2).pupil(0.8)), (0.5, o.big(1.25).pupil(0.75).at(0, -0.05)), (1, o.big(1.2).pupil(0.8))])
            .fx(.exclaim).shake(0.008),
        Clip("여기요 여기", [(0, o.big(1.15)), (0.4, o.big(1.15).eyes(0, -0.7)), (0.8, o.big(1.15)), (1.2, o.big(1.15).eyes(0, -0.7))])
            .fx(.exclaim),
        Clip("톡톡 깨우기", [(0, o.big(1.1)), (0.2, o.big(1.2).at(0, -0.1)), (0.4, o.big(1.1)), (0.6, o.big(1.2).at(0, -0.1)),
                         (1.6, o.big(1.1).angry(-0.3).lids(0.3))]),
    ].map { $0.glow(amber, pulse: true).fixed().noBlink() }

    /// 충전 중 (P) — 초록, 번개
    static let charging: [Clip] = [
        Clip("냠냠 충전", [(0, o.smile(0.85).at(0, -0.03)), (0.7, o.smile(0.85).at(0, 0.03))]),
        Clip("꽉 차는 중", [(0, o.pupil(0.85).eyes(0, 0.2)), (3, o.pupil(1.35).big(1.08).eyes(0, -0.3)), (4, o.pupil(1.35).big(1.08).eyes(0, -0.3))])
            .fx(.shine),
        Clip("충전하며 꾸벅", [(0, o.lids(0.55)), (2, o.lids(0.8).at(0, 0.05)), (2.4, o.lids(0.45)), (4, o.lids(0.6))]).noBlink(),
    ].map { $0.halo(green).fx(.bolt) }

    /// 충전 시작
    static let chargeOn: [Clip] = [
        Clip("찌릿!", [(0, o), (0.2, o.big(1.25).pupil(0.7)), (1.2, o.big(1.2)), (2, o.smile(0.9))]).fx(.sparkle),
        Clip("맛있다", [(0, o), (0.5, o.smile(0.9)), (1.2, o.smile(0.9).tilt(6)), (2, o.smile(0.9).tilt(-6))]),
    ].map { $0.halo(green).fx(.bolt).once() }

    /// 충전 끝 (케이블 뺌)
    static let chargeOff: [Clip] = [
        Clip("배불러", [(0, o.smile(0.9)), (1, o.smile(1).big(1.1)), (2, o.smile(0.9))]).fx(.sparkle),
        Clip("출발 준비", [(0, o), (0.6, o.big(1.08)), (1.6, o.lids(0.3).angry(0.2))]),
    ].map { $0.once() }

    /// 과속 카메라 앞 — 카드를 안 보는 동작 하나 더 (91번)
    static let cameraMore: [Clip] = [
        Clip("숨 죽이기", [(0, o.lids(0.3).pupil(0.8)), (2, o.lids(0.3).pupil(0.8).eyes(0, 0.3))]),
    ].map { $0.halo(amber).fixed() }

    /// 과속 조금 — 카드를 안 보는 동작 하나 더 (92번)
    static let speedingMildMore: [Clip] = [
        Clip("절레절레", [(0, o.lids(0.3).angry(-0.3).at(-0.07, 0)), (0.35, o.lids(0.3).angry(-0.3).at(0.07, 0)),
                       (0.7, o.lids(0.3).angry(-0.3).at(-0.07, 0)), (1.05, o.lids(0.3).angry(-0.3).at(0.07, 0)), (2, o.lids(0.3).angry(-0.3))]),
    ].map { $0.tint(red).halo(red).fixed() }
}
