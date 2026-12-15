import SwiftUI

// 왕눈이 동작 목록 (v1.0.17 새로 만듦) — 이름·설명은 docs/face.md 3장과 같음
// v1.0.17: ukiie처럼 눈만이 아니라 입·눈썹·볼·손·소품까지 써서, 상황마다 한눈에 알아보게 함
// 상황 색(FSD 파랑, 주의 노랑, 경고 빨강, 충전 초록)은 눈이 아니라 화면 테두리로만 냄 (Mood.border, Face.swift)
// 고정 아이콘(카메라·차 문·벨트·번개·화살표)과 말풍선은 안 씀. 떠다니는 것(음표·하트·땀 등)은 표정만으로 부족할 때만
// 규칙: 웃는 눈은 반달 눈동자(smile) 또는 감은 웃음 눈(arc, ∩ 선). 눈 아래 반원은 안 씀
//       위 눈꺼풀은 안 깎거나 0.28 이상 확실히, 기울기는 그때만
// 손 자리: 얼굴 가운데 기준 눈 지름(D) 비율. 오른쪽 손 기준으로 적고 hand(k, …)의 k가 −1이면 왼쪽 손으로 뒤집힘
// 시각은 초. 되풀이 동작은 끝나면 처음 모양으로 부드럽게 돌아가 다시 시작함

/// 문·벨트에서 어느 자리 쪽을 볼지 (운전석 = 왼쪽, 조수석 = 오른쪽, 뒤쪽이 끼면 가운데)
enum SeatLook { case left, right, both, center, up }

enum FaceLibrary {
    static let blue = Color(red: 0.12, green: 0.47, blue: 1.0)     // FSD 파랑
    static let green = Color(red: 0.25, green: 0.88, blue: 0.45)   // 충전
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.18)   // 주의
    static let red = Palette.red                                   // 경고

    // MARK: 고르기

    static func clips(_ m: Mood, music: Bool) -> [Clip] {
        let all: [Clip]
        switch m {
        case .fsd: all = fsd
        case .drive: all = drive
        case .waiting: all = waiting
        case .turn(let s): all = turn(s)
        case .blind(let s): all = s == 0 ? blindBoth : blind(s)
        case .blindTurn(let s): all = blindTurn(s)
        case .hazard: all = hazard
        case .reverse: all = reverse
        case .neutral: all = neutral
        case .parked: all = parked
        case .door(let d): all = door(d)
        case .asleep: all = asleep
        case .lost: all = lost
        case .camera: all = camera
        case .speeding(let strong): all = strong ? speedingStrong : speedingMild
        case .belt(let seats): all = belt(seats)
        case .attention: all = attention
        case .charging: all = charging
        }
        let ok = all.filter { !$0.music || music }
        return ok.isEmpty ? all.filter { !$0.music } : ok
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

    /// 문: mask 비트 1 운전석 2 조수석 4 운전석 뒤 8 조수석 뒤 16 프렁크 32 트렁크.
    /// 뒷문·트렁크가 끼면 가운데(아래), 운전석만 왼쪽, 조수석만 오른쪽, 앞문 둘이면 번갈아, 프렁크만이면 위
    static func doorLook(_ m: Int) -> SeatLook {
        if m & (4 | 8 | 32) != 0 { return .center }
        let l = m & 1 != 0, r = m & 2 != 0
        if l && r { return .both }
        if l { return .left }
        if r { return .right }
        return .up
    }

    /// 벨트: seats 비트 1 운전석 2 조수석 4 뒷자리, 0 = 어느 자리인지 모름(지금 TITA 값은 한 비트라 늘 0)
    static func beltLook(_ s: Int) -> SeatLook {
        if s & 4 != 0 { return .center }
        if s & 3 == 3 || s == 0 { return .both }
        return s & 1 != 0 ? .left : .right
    }

    /// 그 자리 쪽을 보는 장면들. b(x, y)는 눈이 (x, y)를 볼 때 모양
    static func seat(_ s: SeatLook, _ b: (CGFloat, CGFloat) -> Pose) -> [(Double, Pose)] {
        switch s {
        case .left: return [(0, b(-0.85, 0.15)), (2.2, b(-0.9, 0.25))]
        case .right: return [(0, b(0.85, 0.15)), (2.2, b(0.9, 0.25))]
        case .both: return [(0, b(-0.85, 0.15)), (1.3, b(-0.9, 0.2)), (1.8, b(0.85, 0.15)), (3.1, b(0.9, 0.2))]
        case .center: return [(0, b(0, 0.8)), (2.2, b(0, 0.9))]
        case .up: return [(0, b(0, -0.8)), (2.2, b(0, -0.85))]
        }
    }

    /// 손을 놓을 쪽: 왼쪽 자리면 왼손, 아니면 오른손
    static func sgn(_ v: CGFloat) -> CGFloat { v < 0 ? -1 : 1 }

    // MARK: 동작 목록 (아래부터 확인용 그림 도구가 그대로 읽음 — 닫는 괄호 없이 한 줄 끝나는 꼴 유지)

    private static let o = Pose()
    /// 윙크: 왼쪽 눈만 감김, 얼굴은 살짝 기울고 올라감 (뒤집으면 오른쪽 눈)
    private static let wink = Pose().tilt(-4).at(0, -0.03).lidL(1)

    // MARK: FSD 주행 — 핸들에서 손 놓고 쉬는 모습 (테두리 전체 파랑, 느린 숨쉬기)

    static let fsd: [Clip] = [
        Clip("편안히 앞", [(0, o.lids(0.3).mouth(0.3, w: 0.8)), (2.5, o.lids(0.3).eyes(0.15).mouth(0.3, w: 0.8)), (5, o.lids(0.3).eyes(-0.12, 0.05).mouth(0.4, w: 0.8))]),
        Clip("머리 뒤로 깍지", [(0, o.lids(0.3).mouth(0.6).hands(.palm, 1.3, -0.55, -150)), (3, o.lids(0.35).mouth(0.6).tilt(-5).hands(.palm, 1.3, -0.6, -150)),
                          (6, o.lids(0.3).mouth(0.6).tilt(5).hands(.palm, 1.3, -0.55, -150))]),
        Clip("커피 한 모금", [(0, o.look(0.5, 0.3).mouth(0.3)), (1.5, o.look(0.5, 0.3).oh(0.25).mouthAt(0.15, 0)), (2.5, o.arc(1).mouth(0.7).blush(0.6)),
                         (4.5, o.arc(1).mouth(0.7).blush(0.6)), (5.3, o.mouth(0.5))]).fx(.cup),
        Clip("선글라스", [(0, o.mouth(0.5).mouthAt(0.12, 0)), (2, o.mouth(0.6).mouthAt(0.12, 0).hand(1, .thumb, 1.45, 0.45, 10)),
                      (4, o.mouth(0.6).mouthAt(0.12, 0).hand(1, .thumb, 1.45, 0.4, 10))]).fx(.shades),
        Clip("콧노래", [(0, o.smile(0.8).tilt(-6).at(0, -0.04).mouth(0.5, 0.3, w: 0.6)), (0.6, o.smile(0.8).tilt(6).at(0, 0.03).mouth(0.6, 0.05, w: 0.7)),
                       (1.2, o.smile(0.8).tilt(-6).at(0, -0.04).mouth(0.5, 0.3, w: 0.6)), (1.8, o.smile(0.8).tilt(6).at(0, 0.03).mouth(0.6, 0.05, w: 0.7))])
            .fx([.notes, .phones]).needsMusic(),
        Clip("창밖 구경", [(0, o), (1, o.look(-0.8).oh(0.25)), (3.5, o.look(-0.8, -0.1).oh(0.3)), (4.5, o), (6, o.look(0.8).oh(0.25)), (8.5, o.look(0.8, 0.1).oh(0.3)), (9.5, o)]),
        Clip("감탄 반짝", [(0, o), (0.4, o.big(1.12).oh(0.55).brows(-0.2, 0.6)), (3, o.big(1.1).oh(0.5).brows(-0.2, 0.6).eyes(0, -0.1)), (3.6, o)])
            .fx([.sparkle, .starEye]),
        Clip("하품 기지개", [(0, o), (1, o.lids(0.55, 0.3).oh(0.8).tilt(-6).hands(.palm, 1.4, -0.55, 20)), (2.2, o.sq(1).oh(1).tilt(6).hands(.palm, 1.5, -0.75, 25)),
                         (3, o.big(1.08).mouth(0.4)), (3.6, o), (6, o)]),
        Clip("신남 브이", [(0, o.arc(1).laugh(0.5)), (0.3, o.arc(1).laugh(0.6).at(0, -0.12).hand(1, .peace, 1.45, 0.3, 15)), (0.6, o.arc(1).laugh(0.5).hand(1, .peace, 1.45, 0.35, 10)),
                       (0.9, o.arc(1).laugh(0.6).at(0, -0.12).hand(1, .peace, 1.45, 0.3, 15)), (1.2, o.arc(1).laugh(0.5).hand(1, .peace, 1.45, 0.35, 10)),
                       (3, o.smile(0.85).mouth(0.7).hand(1, .peace, 1.45, 0.35, 10))]).fx(.sparkle),
        Clip("졸린 척 깜짝", [(0, o), (2, o.lids(0.6).mouth(0.1, w: 0.6)), (3.5, o.lids(0.88).mouth(0.1, 0.15, w: 0.5)), (3.75, o.big(1.15).pupil(0.8).oh(0.6).brows(-0.3, 0.8)),
                          (4.4, o.mouth(0.5)), (6, o)]).noBlink(),
        Clip("하늘 보기", [(0, o), (1, o.look(0.1, -0.85).oh(0.2)), (4, o.look(-0.2, -0.8).mouth(0.5, w: 0.6)), (5, o)]),
        Clip("멍", [(0, o.pupil(0.75).gap(1.05).mouth(0, 0.12, w: 0.4)), (4, o.pupil(0.75).gap(1.05).eyes(0.05, 0.1).mouth(0, 0.18, w: 0.4))]).noBlink(),
        Clip("메롱 윙크", [(0, o), (1.6, o), (1.75, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.6, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.85, o), (4, o)])
            .fx(.sparkle).noBlink(),
        Clip("엄지 척", [(0, o.arc(1).mouth(0.8).blush(0.8)), (0.5, o.arc(1).mouth(0.8).blush(0.8).hand(1, .thumb, 1.45, 0.35, 0)),
                       (2.5, o.arc(1).laugh(0.4).blush(0.8).hand(1, .thumb, 1.45, 0.3, -8)), (3.5, o.smile(0.8).mouth(0.6))]),
    ]

    // MARK: 직접 운전 — 테두리 없음

    static let drive: [Clip] = [
        Clip("집중", [(0, o.lids(0.3).angry(0.15).brows(0.3).mouth(0, w: 0.7)), (3, o.lids(0.3).angry(0.15).brows(0.3).eyes(0.1).mouth(0, w: 0.7)),
                    (6, o.lids(0.3).angry(0.15).brows(0.3).eyes(-0.1).mouth(0, w: 0.7))]),
        Clip("좌우 살피기", [(0, o.mouth(0.2)), (1.5, o.look(-0.5).mouth(0.1).mouthAt(-0.1, 0)), (3, o.mouth(0.2)), (4.5, o.look(0.5).mouth(0.1).mouthAt(0.1, 0)), (6, o.mouth(0.2))]),
        Clip("거울 확인", [(0, o), (2.5, o), (2.8, o.eyes(0, -0.85).oh(0.25)), (3.6, o.eyes(0, -0.85).oh(0.25)), (3.9, o), (6, o)]),
        Clip("즐거운 드라이브", [(0, o.smile(0.8).tilt(-3).laugh(0.35).blush(0.5)), (2, o.smile(0.8).tilt(3).laugh(0.3).blush(0.5)), (4, o.smile(0.8).tilt(-3).laugh(0.35).blush(0.5))]),
        Clip("휘파람", [(0, o.lids(0.3).oh(0.25).mouthAt(0.15, 0)), (2, o.lids(0.3).eyes(0.3, -0.2).oh(0.2).mouthAt(0.15, 0)), (4, o.lids(0.3).eyes(-0.2, -0.2).oh(0.25).mouthAt(0.15, 0))])
            .fx(.notes),
        Clip("힘내서 쭉", [(0, o.brows(0.45).lids(0.3).angry(0.2).grin(0.7)), (1.5, o.brows(0.5).lids(0.3).angry(0.2).grin(0.8).at(0, -0.04)),
                       (3, o.brows(0.45).lids(0.3).angry(0.2).grin(0.7))]),
    ]

    // MARK: 신호 대기 (D에서 1초 넘게 멈춤) — 테두리 없음

    static let waiting: [Clip] = [
        Clip("두리번", [(0, o.mouth(0, w: 0.7)), (1.2, o.look(-0.7).mouth(0, w: 0.7)), (2.6, o.look(-0.7).oh(0.2)), (3.2, o.look(0.7).mouth(0, w: 0.7)), (4.6, o.look(0.7).oh(0.2)), (5.4, o.mouth(0, w: 0.7))]),
        Clip("손가락 톡톡", [(0, o.lids(0.4).eyes(0.6, 0.3).mouth(-0.1, w: 0.6).hand(1, .point, 1.45, 0.55, 100)), (0.3, o.lids(0.4).eyes(0.6, 0.3).mouth(-0.1, w: 0.6).hand(1, .point, 1.45, 0.45, 80)),
                        (0.6, o.lids(0.4).eyes(0.6, 0.3).mouth(-0.1, w: 0.6).hand(1, .point, 1.45, 0.55, 100)), (0.9, o.lids(0.4).eyes(0.6, 0.3).mouth(-0.1, w: 0.6).hand(1, .point, 1.45, 0.45, 80))]),
        Clip("하품 손으로 가림", [(0, o.mouth(0.2)), (1.5, o.lids(0.6, 0.3).oh(0.8)), (2.2, o.sq(1).oh(1).hand(-1, .palm, 0.45, 0.95, -30)), (3.2, o.sq(1).oh(0.8).hand(-1, .palm, 0.45, 0.95, -30)),
                           (3.8, o.lids(0.3).mouth(0.2)), (6, o.lids(0.3).mouth(0.2))]).fx(.dozeZ),
        Clip("볼 부풀리기", [(0, o.eyes(0, -0.5).mouth(-0.1, w: 0.4).blush(1)), (1.5, o.eyes(0.3, -0.6).mouth(-0.1, w: 0.4).blush(1).big(1.05)),
                         (3, o.eyes(-0.3, -0.6).mouth(-0.1, w: 0.4).blush(1))]),
        Clip("턱 괴기", [(0, o.lids(0.45).tilt(-8).at(-0.05, 0.03).wavy(0.6).hand(-1, .fist, 0.55, 1.2, 0)), (3, o.lids(0.5).tilt(-10).at(-0.05, 0.05).wavy(0.6).eyes(0.3, 0.1).hand(-1, .fist, 0.55, 1.22, 0))]),
        Clip("박자 맞추기", [(0, o.smile(0.8).tilt(-5).mouth(0.6, 0.2, w: 0.6)), (0.5, o.smile(0.8).tilt(5).mouth(0.6, 0.05, w: 0.7)), (1, o.smile(0.8).tilt(-5).mouth(0.6, 0.2, w: 0.6))])
            .fx(.notes).needsMusic(),
    ]

    // MARK: 깜빡이 (−1 왼쪽, 1 오른쪽) — 그쪽 테두리 노랑이 깜빡이 박자로, 손가락으로 그쪽을 가리킴

    static func turn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("이쪽이야", [(0, o.look(0.85 * k).tilt(4 * k).mouth(0.4).hand(k, .point, 1.5, 0.35, 90)), (3, o.look(0.85 * k, 0.1).tilt(5 * k).mouth(0.5).hand(k, .point, 1.55, 0.35, 85))]),
            Clip("고개 돌려 확인", [(0, o.look(0.8 * k).mouth(0.2)), (1.2, o.mouth(0.2)), (2, o.look(0.9 * k).big(1.05).oh(0.3).brows(-0.2, 0.4)), (3.4, o.look(0.9 * k).mouth(0.4).hand(k, .thumb, 1.45, 0.4, 0))]),
            Clip("깜빡이 박자", [(0, o.look(0.7 * k).mouth(0.5, 0.25, w: 0.6).hand(k, .point, 1.5, 0.35, 90)), (0.37, o.look(0.7 * k).big(1.06).mouth(0.5, 0.05, w: 0.7).hand(k, .point, 1.62, 0.3, 80)),
                            (0.74, o.look(0.7 * k).mouth(0.5, 0.25, w: 0.6).hand(k, .point, 1.5, 0.35, 90))]),
        ].map { $0.fixed() }
    }

    // MARK: 사각지대 한쪽 — 그쪽 테두리 빨강 빠르게, 빨간 눈동자, 손바닥으로 '멈춰'

    static func blind(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("옆에 차!", [(0, o.look(0.85 * k).big(1.15).pupil(0.7).oh(0.6).brows(-0.3, 0.7).hand(k, .stop, 1.5, 0.3, 10 * k)),
                           (2, o.look(0.9 * k).big(1.12).pupil(0.7).oh(0.55).brows(-0.3, 0.7).hand(k, .stop, 1.55, 0.28, 10 * k))]).fx(.exclaim),
            Clip("경계", [(0, o.look(0.8 * k).angry(0.3).lids(0.3).brows(0.6).mouth(-0.6, w: 0.7)), (2, o.look(0.85 * k).angry(0.35).lids(0.32).brows(0.65).mouth(-0.7, w: 0.7))]).shake(0.01),
            Clip("흘끔흘끔", [(0, o.look(0.85 * k).wavy().brows(-0.5, 0.3)), (0.6, o.look(0.1 * k).wavy().brows(-0.5, 0.3)), (1.2, o.look(0.85 * k).wavy().brows(-0.5, 0.3)),
                          (1.8, o.look(0.1 * k).wavy().brows(-0.5, 0.3))]).fx(.sweat),
        ].map { $0.tint(red).fixed() }
    }

    /// 사각지대 양쪽 — 왼쪽·오른쪽 테두리 (전체 아님)
    static let blindBoth: [Clip] = [
        Clip("양쪽 깜짝", [(0, o.big(1.15).pupil(0.7).gap(1.1).oh(0.65).brows(-0.3, 0.7).hands(.stop, 1.5, 0.3, 10)),
                        (1.5, o.big(1.12).pupil(0.7).gap(1.1).eyes(0, 0.1).oh(0.6).brows(-0.3, 0.7).hands(.stop, 1.55, 0.28, 10))]).fx(.exclaim),
        Clip("양쪽 경계", [(0, o.angry(0.3).lids(0.3).eyes(-0.8).brows(0.6).mouth(-0.6, w: 0.7)), (0.8, o.angry(0.3).lids(0.3).eyes(0.8).brows(0.6).mouth(-0.6, w: 0.7))]).shake(0.01),
        Clip("움츠림", [(0, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).wavy(0.8).brows(-0.6, 0.2)),
                      (2, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).eyes(0, 0.3).wavy(0.8).brows(-0.6, 0.2))]).fx(.sweat),
    ].map { $0.tint(red).fixed() }

    /// 사각지대 쪽으로 깜빡이를 켬 — 가장 센 경고
    static func blindTurn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("안 돼!", [(0, o.look(0.9 * k).big(1.22).pupil(0.6).grin(1).brows(0.7).hands(.stop, 1.5, 0.3, 10)),
                          (1, o.look(0.9 * k).big(1.2).pupil(0.6).grin(1).brows(0.7).hands(.stop, 1.58, 0.26, 14))]).fx(.exclaim).shake(0.018),
            Clip("고개 저어", [(0, o.angry(0.45).lids(0.28).at(-0.12, 0).brows(0.8).mouth(-0.8, 0.2, w: 0.8)), (0.25, o.angry(0.45).lids(0.28).at(0.12, 0).brows(0.8).mouth(-0.8, 0.2, w: 0.8)),
                            (0.5, o.angry(0.45).lids(0.28).at(-0.12, 0).brows(0.8).mouth(-0.8, 0.2, w: 0.8)), (0.75, o.angry(0.45).lids(0.28).at(0.12, 0).brows(0.8).mouth(-0.8, 0.2, w: 0.8)),
                            (1.2, o.look(0.9 * k).angry(0.45).lids(0.28).brows(0.8).mouth(-0.8, 0.2, w: 0.8).hand(k, .stop, 1.5, 0.3, 10))]).fx(.exclaim),
        ].map { $0.tint(red).fixed().noBlink() }
    }

    // MARK: 비상등 — 테두리 전체 빨강이 깜빡이 박자로

    static let hazard: [Clip] = [
        Clip("깜짝 놀람", [(0, o.big(1.1).oh(0.7).brows(-0.2, 0.7)), (1.5, o.big(1.12).eyes(0, -0.1).oh(0.65).brows(-0.2, 0.7))]),
        // 티타 비상등: 동그란 눈, 눈동자가 따로 빙글 (v1.0.13부터)
        Clip("티타 비상등", [(0, o.wavy())]).fx(.roll).noBlink(),
        Clip("주변 경계", [(0, o.look(-0.7).mouth(-0.4, w: 0.7).brows(-0.4, 0.3)), (1, o.look(0.7).mouth(-0.4, w: 0.7).brows(-0.4, 0.3)), (2, o.look(0, 0.5).mouth(-0.4, w: 0.7).brows(-0.4, 0.3)), (3, o.mouth(-0.4, w: 0.7).brows(-0.4, 0.3))]),
        Clip("어질어질", [(0, o.wavy().tilt(-8)), (1, o.wavy().tilt(8)), (2, o.wavy().tilt(-8))]).fx(.spiral),
    ].map { $0.fixed() }

    // MARK: 후진 R — 아래 테두리 빨강, 고개를 돌려 어깨 너머로 뒤를 봄 (back)

    static let reverse: [Clip] = [
        Clip("어깨 너머로", [(0, o.mouth(0.1, w: 0.7)), (0.7, o.back(1).oh(0.25).hand(1, .palm, 1.25, 0.8, 70)), (2.8, o.back(1).oh(0.3).hand(1, .palm, 1.25, 0.8, 70)),
                         (3.4, o.mouth(0.1, w: 0.7)), (4.1, o.back(-1).oh(0.25)), (6.2, o.back(-1).oh(0.3)), (6.8, o.mouth(0.1, w: 0.7))]),
        Clip("오라이~", [(0, o.back(1).mouth(0.5, 0.35, w: 0.7).hand(-1, .wave, 1.35, 0.35, 0)), (0.5, o.back(1).mouth(0.5, 0.1, w: 0.7).hand(-1, .wave, 1.35, 0.3, 0)),
                         (1, o.back(1).mouth(0.5, 0.35, w: 0.7).hand(-1, .wave, 1.35, 0.35, 0)), (1.5, o.back(1).mouth(0.5, 0.1, w: 0.7).hand(-1, .wave, 1.35, 0.3, 0))]),
        Clip("조심조심", [(0, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2).wavy(0.7)), (1.2, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2).wavy(0.7).at(0.32, 0.04)),
                       (2.4, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2).wavy(0.7))]).fx(.sweat),
        Clip("뒤 화면 보기", [(0, o.look(0, 0.85).lids(0.3).brows(0.3).mouth(0, w: 0.5)), (1.5, o.look(-0.25, 0.9).lids(0.3).brows(0.3).mouth(0, w: 0.5)),
                          (3, o.look(0.25, 0.9).lids(0.3).brows(0.3).mouth(0, w: 0.5))]),
    ].map { $0.fixed() }

    // MARK: 중립 N — 테두리 없음, 어깨 으쓱 손

    static let neutral: [Clip] = [
        Clip("갸웃", [(0, o.tilt(10).mouth(-0.1, w: 0.6).mouthAt(0.1, 0).hands(.palm, 1.45, 0.45, 70)), (2, o.tilt(12).eyes(0.2, -0.2).mouth(-0.1, w: 0.6).mouthAt(0.1, 0).hands(.palm, 1.45, 0.4, 75))]).fx(.question),
        Clip("기다림", [(0, o.lids(0.3).mouth(0, w: 0.6)), (3, o.lids(0.3).eyes(0.3, 0.1).mouth(0, w: 0.6)), (6, o.lids(0.35).eyes(-0.3).mouth(0, w: 0.6))]),
        Clip("멀뚱", [(0, o.pupil(0.8).big(1.05).oh(0.25)), (3, o.pupil(0.8).big(1.05).eyes(0, 0.15).oh(0.2))]),
    ]

    // MARK: 주차 P (문 닫힘, 잠기지 않음) — 테두리 없음, 느긋한 얼굴

    static let parked: [Clip] = [
        Clip("편안", [(0, o.smile(0.8).mouth(0.6).blush(0.6)), (3, o.smile(0.8).eyes(0.4).mouth(0.6).blush(0.6)), (6, o.smile(0.8).eyes(-0.4).mouth(0.6).blush(0.6))]),
        Clip("꾸벅꾸벅", [(0, o.lids(0.5).mouth(0.1, 0.1, w: 0.5)), (2, o.lids(0.75).at(0, 0.06).mouth(0.1, 0.2, w: 0.5)), (2.3, o.lids(0.3).oh(0.3)), (4.5, o.lids(0.65).at(0, 0.05).mouth(0.1, 0.1, w: 0.5))]).noBlink(),
        Clip("두리번", [(0, o), (1.5, o.look(-0.6, -0.2).oh(0.2)), (3, o.look(0.6, 0.1).mouth(0.5)), (4.5, o)]),
        Clip("반가워", [(0, o.arc(1).laugh(0.6).blush(1).hand(1, .wave, 1.45, 0.3, 15)), (1.5, o.arc(1).laugh(0.6).blush(1).tilt(6).hand(1, .wave, 1.45, 0.3, 15)),
                      (3, o.arc(1).laugh(0.5).blush(1).tilt(-6).hand(1, .wave, 1.45, 0.3, 15))]).fx(.hearts),
        Clip("음악 감상", [(0, o.smile(0.9).eyes(-0.2, -0.25).tilt(-8).mouth(0.7)), (0.8, o.smile(0.9).eyes(0.2, -0.25).tilt(8).mouth(0.7, 0.2, w: 0.8))]).fx([.notes, .phones]).needsMusic(),
        Clip("차 한 잔", [(0, o.look(0.5, 0.3).mouth(0.4)), (1.5, o.arc(1).mouth(0.8).blush(0.8)), (4, o.arc(1).mouth(0.8).blush(0.8)), (5, o.look(0.4, 0.2).mouth(0.5))]).fx(.cup),
        Clip("기지개", [(0, o), (0.8, o.sq(1).oh(0.9).hands(.palm, 1.5, -0.6, 20)), (2.2, o.sq(1).oh(1).hands(.palm, 1.55, -0.75, 25)), (3, o.arc(1).mouth(0.7)), (4.5, o.mouth(0.5))]),
    ]

    // MARK: 주차 중 문 열림 — 열린 쪽 테두리 노랑 (운전석 왼쪽, 조수석 오른쪽, 뒷문·트렁크 아래, 프렁크 위), 눈은 그 자리 쪽 (doorLook)

    static func door(_ mask: Int) -> [Clip] {
        let s = doorLook(mask)
        return [
            Clip("어? 열렸네", seat(s) { x, y in o.look(x, y).big(1.06).oh(0.3).brows(-0.2, 0.4) }).fx(.question),
            Clip("어서 와요", seat(s) { x, y in o.look(x, y).arc(1).laugh(0.6).blush(1).hand(sgn(x), .wave, 1.45, 0.3, 15) }),
            Clip("바람 들어와", seat(s) { x, y in o.look(x, y).angry(-0.25).lids(0.3).brows(-0.5, 0.2).wavy(0.8) }).shake(0.004),
            Clip("잘 가요", seat(s) { x, y in o.look(x, y).smile(0.9).mouth(0.6).hand(sgn(x), .wave, 1.45, 0.25, 15) }),
        ].map { $0.fixed() }
    }

    // MARK: 잠김·차 잠듦 — 테두리 없음

    static let asleep: [Clip] = [
        Clip("새근새근", [(0, o.lids(1).at(0, 0.12).mouth(0.2, 0.12, w: 0.4)), (1.8, o.lids(1).at(0, 0.06).big(1.06).mouth(0.2, 0.22, w: 0.45))]).fx(.zzz),
        Clip("행복한 꿈", [(0, o.lids(1).tilt(-14).at(-0.05, -0.05).mouth(0.8).blush(0.8)), (2.4, o.lids(1).tilt(14).at(0.05, -0.05).mouth(0.8).blush(0.8))]).fx(.hearts),
        Clip("한쪽 실눈", [(0, o.lids(1).mouth(0.1, 0, w: 0.5)), (2.5, o.lids(1).mouth(0.1, 0, w: 0.5)), (2.9, o.lids(1).lidR(0).eyes(-0.6).oh(0.2)),
                        (3.9, o.lids(1).lidR(0).eyes(0.6).oh(0.2)), (4.4, o.lids(1).mouth(0.1, 0, w: 0.5))]).fx(.dozeZ),
        Clip("코 풍선", [(0, o.lids(1).at(0, 0.1).mouth(0.1, 0.15, w: 0.45)), (1.6, o.lids(1).at(0, 0.13).mouth(0.1, 0.1, w: 0.45))]).fx(.snot),
        Clip("잠꼬대", [(0, o.lids(1).mouth(0.3, 0.15, w: 0.5)), (0.4, o.lids(1).mouth(0.3, 0, w: 0.6)), (0.8, o.lids(1).mouth(0.3, 0.2, w: 0.5)), (1.2, o.lids(1).mouth(0.3, 0, w: 0.6)), (3, o.lids(1).mouth(0.5))]),
    ].map { $0.noBlink() }

    // MARK: 연결 없음 (블루투스도 TITA도 안 됨) — 테두리 없음, 돋보기로 찾음

    static let lost: [Clip] = [
        Clip("어디 갔지?", [(0, o.look(-0.6).mouth(-0.2, w: 0.6)), (1.5, o.look(0.6).mouth(-0.2, w: 0.6)), (3, o.look(0, -0.4).oh(0.25))]).fx([.question, .glass]),
        Clip("갸웃 물음", [(0, o.tilt(-10).pupil(0.8).mouth(-0.1, w: 0.6).hands(.palm, 1.45, 0.45, 70)), (2, o.tilt(10).pupil(0.8).mouth(-0.1, w: 0.6).hands(.palm, 1.45, 0.4, 75))]).fx(.question),
        Clip("시무룩", [(0, o.angry(-0.35).lids(0.3).eyes(0, 0.4).brows(-0.6).mouth(-0.6, w: 0.7)), (3, o.angry(-0.35).lids(0.35).eyes(0.2, 0.45).brows(-0.6).mouth(-0.7, w: 0.7))]).fx(.tears),
    ]

    // MARK: 과속 카메라 앞 (아직 안 넘음) — 테두리 전체 노랑 천천히. 카드는 늘 왼쪽에 나옴

    static let camera: [Clip] = [
        Clip("카드 힐끗", [(0, o.wavy(0.8)), (1, o.look(-0.8).wavy(0.8)), (2.5, o.look(-0.8).wavy(0.8)), (3.2, o.wavy(0.8)), (5, o.wavy(0.8))]),
        Clip("조심 땀", [(0, o.lids(0.3).angry(-0.25).brows(-0.5, 0.2).wavy()), (2, o.lids(0.32).angry(-0.25).eyes(0, 0.2).brows(-0.5, 0.2).wavy())]).fx(.sweat),
        Clip("속도 확인", [(0, o.mouth(0.1)), (1, o.eyes(0, 0.75).oh(0.25)), (2.2, o.eyes(0, 0.75).oh(0.25)), (2.8, o.mouth(0.1)), (4.5, o.mouth(0.1))]),
        Clip("쉿", [(0, o.look(0.6, -0.1).mouth(0, w: 0.5).hand(1, .point, 0.12, 1.05, 0)), (2, o.look(-0.5, -0.1).mouth(0, w: 0.5).hand(1, .point, 0.12, 1.05, 0))]),
        Clip("숨 죽이기", [(0, o.lids(0.3).pupil(0.8).mouth(-0.1, w: 0.4).blush(0.6)), (2, o.lids(0.3).pupil(0.8).eyes(0, 0.3).mouth(-0.1, w: 0.4).blush(0.6))]),
    ].map { $0.fixed() }

    // MARK: 과속 — 테두리 전체 빨강. 조금(10km/h 미만)은 느린 숨쉬기 + 달래는 얼굴, 많이(10 이상)는 빠른 깜빡임 + 화난 빨간 눈

    static let speedingMild: [Clip] = [
        Clip("천천히~", [(0, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).mouth(-0.2, 0.15, w: 0.6).hands(.palm, 1.5, 0.35, 180)),
                         (0.6, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).mouth(-0.2, 0.05, w: 0.6).hands(.palm, 1.5, 0.55, 180)),
                         (1.2, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).mouth(-0.2, 0.15, w: 0.6).hands(.palm, 1.5, 0.35, 180))]),
        Clip("흘겨보기", [(0, o.lids(0.45).angry(0.35).eyes(-0.7).brows(0.5).mouth(-0.4, w: 0.6).mouthAt(-0.1, 0)), (2, o.lids(0.5).angry(0.35).eyes(-0.75, 0.1).brows(0.5).mouth(-0.4, w: 0.6).mouthAt(-0.1, 0))])
            .fx(.sweat),
        Clip("절레절레", [(0, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2).mouth(-0.5, w: 0.7)), (0.35, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2).mouth(-0.5, w: 0.7)),
                       (0.7, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2).mouth(-0.5, w: 0.7)), (1.05, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2).mouth(-0.5, w: 0.7)),
                       (2, o.lids(0.3).angry(-0.3).brows(-0.5, 0.2).mouth(-0.5, w: 0.7))]),
    ].map { $0.fixed() }

    static let speedingStrong: [Clip] = [
        Clip("화났어", [(0, o.angry(0.55).lids(0.28).brows(0.9).grin(1)), (0.5, o.angry(0.6).lids(0.28).big(1.05).brows(1).grin(1)), (1, o.angry(0.55).lids(0.28).brows(0.9).grin(1))])
            .fx([.anger, .steam]).shake(0.012),
        Clip("브레이크!", [(0, o.big(1.2).pupil(0.6).oh(0.8).brows(-0.3, 0.8).hands(.stop, 1.5, 0.3, 10)), (0.6, o.big(1.24).pupil(0.55).at(0, -0.04).oh(0.85).brows(-0.3, 0.8).hands(.stop, 1.55, 0.25, 14))])
            .fx(.exclaim).shake(0.016),
    ].map { $0.tint(red).fixed().noBlink() }

    // MARK: 달리는데 안전벨트 풂 — 그 자리 테두리 노랑 (운전석 왼쪽, 조수석 오른쪽, 뒷자리 아래), 눈은 그 자리 쪽 (beltLook)

    static func belt(_ seats: Int) -> [Clip] {
        let s = beltLook(seats)
        return [
            Clip("벨트!", seat(s) { x, y in o.look(x, y).lids(0.3).angry(0.25).brows(0.5).mouth(-0.3, 0.25, w: 0.7).hand(sgn(x), .point, 1.45, 0.45, 120) }).fx(.exclaim),
            Clip("부탁해요", seat(s) { x, y in o.look(x, y).angry(-0.35).lids(0.3).pupil(1.3).brows(-0.6, 0.3).mouth(-0.2, w: 0.5).hands(.palm, 0.55, 1.15, -12) }).fx([.sweat, .shine]),
            Clip("어? 안 맸네", seat(s) { x, y in o.look(x, y).big(1.12).pupil(0.8).oh(0.45).brows(-0.3, 0.6) }).fx(.question),
        ].map { $0.fixed() }
    }

    // MARK: 전방 주시 경고 (TITA 신호 뒤 6초) — 위 테두리 노랑 빠르게, 위(앞)를 가리킴

    static let attention: [Clip] = [
        Clip("앞을 봐요!", [(0, o.big(1.2).pupil(0.8).oh(0.7).brows(-0.3, 0.8).hands(.point, 1.45, 0.3, 0)), (0.5, o.big(1.25).pupil(0.75).at(0, -0.05).oh(0.75).brows(-0.3, 0.8).hands(.point, 1.45, 0.22, 0)),
                           (1, o.big(1.2).pupil(0.8).oh(0.7).brows(-0.3, 0.8).hands(.point, 1.45, 0.3, 0))]).fx(.exclaim).shake(0.008),
        Clip("여기요 여기", [(0, o.big(1.15).mouth(0.2, 0.5).brows(-0.2, 0.6).hands(.wave, 1.45, 0.2, 10)), (0.4, o.big(1.15).eyes(0, -0.7).mouth(0.2, 0.6).brows(-0.2, 0.6).hands(.wave, 1.45, 0.15, 10)),
                          (0.8, o.big(1.15).mouth(0.2, 0.5).brows(-0.2, 0.6).hands(.wave, 1.45, 0.2, 10))]).fx(.exclaim),
        Clip("톡톡 깨우기", [(0, o.big(1.1).mouth(0, 0.3, w: 0.6)), (0.2, o.big(1.2).at(0, -0.1).oh(0.5)), (0.4, o.big(1.1).mouth(0, 0.3, w: 0.6)), (0.6, o.big(1.2).at(0, -0.1).oh(0.5)),
                          (1.6, o.big(1.1).angry(-0.3).lids(0.3).brows(-0.5, 0.3).wavy())]),
    ].map { $0.fixed().noBlink() }

    // MARK: 충전 중 (P) — 테두리 전체 초록 천천히, 밥 먹듯 냠냠

    static let charging: [Clip] = [
        Clip("냠냠 충전", [(0, o.arc(1).laugh(0.55).blush(0.8)), (0.35, o.arc(1).mouth(0.6).blush(0.8).at(0, 0.03)), (0.7, o.arc(1).laugh(0.55).blush(0.8))]),
        Clip("꽉 차는 중", [(0, o.pupil(0.85).eyes(0.5, 0).oh(0.2)), (3, o.pupil(1.35).big(1.08).eyes(0.6, -0.3).oh(0.45).brows(-0.2, 0.5)), (4, o.pupil(1.35).big(1.08).eyes(0.6, -0.3).oh(0.45).brows(-0.2, 0.5))])
            .fx(.shine),
        Clip("충전하며 꾸벅", [(0, o.lids(0.55).mouth(0.3, 0.1, w: 0.5)), (2, o.lids(0.8).at(0, 0.05).mouth(0.3, 0.15, w: 0.5)), (2.4, o.lids(0.45).mouth(0.5)), (4, o.lids(0.6).mouth(0.4, 0.1, w: 0.5))]).noBlink(),
        Clip("든든해", [(0, o.smile(0.9).mouth(0.7).blush(0.6).hand(1, .thumb, 1.45, 0.4, 0)), (2, o.smile(0.9).mouth(0.7).blush(0.6).tilt(5).hand(1, .thumb, 1.45, 0.35, -8))]),
    ]

    // MARK: 한 번만 하는 반응

    /// P에서 D로
    static let depart: [Clip] = [
        Clip("출발!", [(0, o), (0.3, o.big(1.15).oh(0.5)), (0.9, o.arc(1).laugh(0.6).hand(1, .fist, 1.4, -0.2, 0)), (2.2, o.arc(1).laugh(0.6).hand(1, .fist, 1.45, -0.35, 0))]).fx(.sparkle),
        Clip("신나서 통통", [(0, o.smile(1).laugh(0.5)), (0.25, o.smile(1).laugh(0.6).big(1.08).at(0, -0.12).hands(.palm, 1.45, -0.3, 20)), (0.5, o.smile(1).laugh(0.5)),
                         (0.75, o.smile(1).laugh(0.6).big(1.08).at(0, -0.12).hands(.palm, 1.45, -0.3, 20)), (1.6, o.mouth(0.5))]),
        Clip("앞으로 각오", [(0, o), (0.5, o.angry(0.2).lids(0.3).brows(0.5).grin(0.7).hand(1, .fist, 1.45, 0.3, 0)), (1.8, o.angry(0.2).lids(0.3).eyes(0, -0.1).brows(0.5).grin(0.7).hand(1, .fist, 1.45, 0.2, 0))]),
    ].map { $0.once() }

    static let fsdOn: [Clip] = [
        Clip("맡길게", [(0, o), (0.4, o.big(1.1).pupil(1.3).oh(0.4)), (1.2, o.arc(1).laugh(0.6).hands(.palm, 1.5, -0.55, 20)), (2.6, o.arc(1).laugh(0.6).hands(.palm, 1.55, -0.65, 25))])
            .fx(.sparkle),
        Clip("윙크 맡김", [(0, o), (0.35, o), (0.5, wink.mouth(0.7).hand(1, .thumb, 1.45, 0.35, 0)), (1.1, wink.mouth(0.7).hand(1, .thumb, 1.45, 0.3, -8)), (1.35, o.mouth(0.6)), (2.2, o)]).noBlink(),
        Clip("손 놓고 만세", [(0, o.big(1.06)), (0.5, o.arc(1).laugh(0.7).at(0, -0.06).hands(.palm, 1.55, -0.6, 20)), (1.1, o.arc(1).laugh(0.6).hands(.palm, 1.5, -0.5, 15)),
                            (1.7, o.arc(1).laugh(0.7).at(0, -0.06).hands(.palm, 1.55, -0.6, 20)), (2.6, o.smile(0.85).mouth(0.6))]).fx(.notes),
    ].map { $0.once().fixed() }

    static let fsdOff: [Clip] = [
        Clip("내가 할게", [(0, o.big(1.08)), (0.6, o.at(0, 0.06).brows(0.4)), (1, o.brows(0.4).grin(0.6)), (1.6, o.angry(0.15).lids(0.3).brows(0.4).mouth(0.1, w: 0.7))]),
        Clip("어? 직접", [(0, o.big(1.15).pupil(0.8).oh(0.6).brows(-0.2, 0.7)), (1.2, o.big(1.1).oh(0.4)), (2, o.mouth(0.3))]).fx(.exclaim),
        Clip("끄덕", [(0, o), (0.3, o.at(0, 0.08).lids(0.3).mouth(0.5)), (0.6, o), (0.9, o.at(0, 0.08).lids(0.3).mouth(0.5)), (1.4, o.mouth(0.4))]),
    ].map { $0.once() }

    /// 과속 카메라를 지났거나 과속이 풀림
    static let relief: [Clip] = [
        Clip("휴~", [(0, o.lids(0.5).angry(-0.2).oh(0.3).hand(1, .palm, 1.3, -0.6, -80)), (1, o.lids(0.6).angry(-0.2).at(0, 0.05).oh(0.35).hand(1, .palm, -0.2, -0.75, -90)),
                    (2, o.smile(0.8).mouth(0.6))]).fx(.sweat),
        Clip("잘했어", [(0, o.arc(1).laugh(0.5).hand(1, .thumb, 1.45, 0.35, 0)), (1.6, o.arc(1).laugh(0.5).big(1.06).tilt(6).hand(1, .thumb, 1.45, 0.3, -8))]).fx(.sparkle),
        Clip("한숨 돌림", [(0, o.lids(0.8).oh(0.4)), (0.8, o.lids(0.8).oh(0.3)), (1.4, o.big(1.05).mouth(0.5)), (2, o.mouth(0.5))]),
    ].map { $0.once() }

    /// 상향등 켬
    static let dazzle: [Clip] = [
        Clip("눈부셔", [(0, o.sq(1).wavy().hand(1, .palm, 0.9, -0.72, -90)), (1.5, o.sq(1).wavy().hand(1, .palm, 0.85, -0.7, -95))]).fx(.sparkle),
        Clip("선글라스 착", [(0, o.mouth(0.5).mouthAt(0.12, 0)), (1, o.mouth(0.6).mouthAt(0.12, 0)), (2, o.mouth(0.6).mouthAt(0.12, 0))]).fx(.shades),
    ].map { $0.once().noBlink() }

    /// 충전 시작
    static let chargeOn: [Clip] = [
        Clip("찌릿!", [(0, o), (0.2, o.big(1.25).pupil(0.7).oh(0.8).brows(-0.3, 0.8)), (1.2, o.big(1.2).oh(0.6)), (2, o.arc(1).laugh(0.5))]).fx(.sparkle),
        Clip("맛있다", [(0, o), (0.5, o.arc(1).laugh(0.6).blush(0.8)), (1.2, o.arc(1).mouth(0.7).blush(0.8).tilt(6)), (2, o.arc(1).laugh(0.6).blush(0.8).tilt(-6))]),
    ].map { $0.once() }

    /// 충전 끝 (케이블 뺌)
    static let chargeOff: [Clip] = [
        Clip("배불러", [(0, o.arc(1).mouth(0.7).blush(1)), (1, o.arc(1).mouth(0.8, 0.2).blush(1).big(1.1)), (2, o.arc(1).mouth(0.7).blush(1))]).fx(.sparkle),
        Clip("출발 준비", [(0, o), (0.6, o.big(1.08).oh(0.3)), (1.6, o.lids(0.3).angry(0.2).brows(0.4).grin(0.6).hand(1, .fist, 1.45, 0.25, 0))]),
    ].map { $0.once() }
}
