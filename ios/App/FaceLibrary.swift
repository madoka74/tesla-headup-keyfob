import SwiftUI

// 왕눈이 동작 목록 (v1.0.17 새로 만듦, v1.0.19 다시 눈 중심으로) — 이름·설명은 docs/face.md 3장과 같음
// v1.0.19: XiaoMu 로봇 얼굴처럼 눈과 눈동자로 표정과 내용을 냄. 손은 없음.
//          입은 꼭 필요할 때만(하품·메롱·휘파람·냠냠·잠꼬대·크게 화남 등), 눈썹은 가끔
// 상황 색(FSD 파랑, 주의 노랑, 경고 빨강, 충전 초록)은 눈이 아니라 화면 테두리로만 냄 (Mood.border, Face.swift)
// 고정 아이콘·차 부품(카메라·차 문·벨트·번개·화살표)과 말풍선은 안 씀. 어울리는 소품(커피·헤드폰·음표·돋보기·시계·달·색종이 등)은 떠다니며 씀
// 규칙: 웃는 눈은 반달 눈동자(smile) 또는 감은 웃음 눈(arc, ∩ 선). 눈 아래 반원은 안 씀. 반달 눈동자에 위 눈꺼풀은 안 씀
//       위 눈꺼풀은 안 깎거나 0.28 이상 확실히, 기울기는 그때만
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

    // MARK: 동작 목록 (아래부터 확인용 그림 도구가 그대로 읽음 — 닫는 괄호 없이 한 줄 끝나는 꼴 유지)

    private static let o = Pose()
    /// 윙크: 왼쪽 눈만 감김, 얼굴은 살짝 기울고 올라감 (뒤집으면 오른쪽 눈)
    private static let wink = Pose().tilt(-4).at(0, -0.03).lidL(1)

    // MARK: FSD 주행 — 맡겨 두고 느긋한 눈 (테두리 전체 파랑, 느린 숨쉬기)

    static let fsd: [Clip] = [
        Clip("편안히 앞", [(0, o.lids(0.3)), (2.5, o.lids(0.3).eyes(0.15)), (5, o.lids(0.3).eyes(-0.12, 0.05))]),
        Clip("느긋하게 기대기", [(0, o.lids(0.38).eyes(0.3, -0.35).at(0, 0.04)), (3, o.lids(0.42).eyes(0.45, -0.4).tilt(-6).at(0, 0.06)), (6, o.lids(0.38).eyes(-0.35, -0.35).tilt(6).at(0, 0.04))]),
        Clip("커피 한 모금", [(0, o.look(0.5, 0.3)), (1.5, o.look(0.6, 0.35).big(1.05)), (2.5, o.arc(1).blush(0.6)), (4.5, o.arc(1).blush(0.6).tilt(4)), (5.3, o)]).fx(.cup),
        Clip("선글라스", [(0, o), (2, o.tilt(-4)), (4, o.tilt(4).at(0, -0.03))]).fx([.shades, .sparkle]),
        Clip("콧노래", [(0, o.smile(0.8).tilt(-6).at(0, -0.04)), (0.6, o.smile(0.8).tilt(6).at(0, 0.03)), (1.2, o.smile(0.8).tilt(-6).at(0, -0.04)), (1.8, o.smile(0.8).tilt(6).at(0, 0.03))])
            .fx([.notes, .phones]).needsMusic(),
        Clip("창밖 구경", [(0, o), (1, o.look(-0.8)), (3.5, o.look(-0.8, -0.1).big(1.05)), (4.5, o), (6, o.look(0.8)), (8.5, o.look(0.8, 0.1).big(1.05)), (9.5, o)]),
        Clip("감탄 반짝", [(0, o), (0.4, o.big(1.12).brows(-0.2, 0.6)), (3, o.big(1.1).brows(-0.2, 0.6).eyes(0, -0.1)), (3.6, o)]).fx([.sparkle, .starEye]),
        Clip("하품", [(0, o), (1, o.lids(0.55, 0.3).oh(0.6).tilt(-5)), (2.2, o.sq(1).oh(0.9).tilt(5)), (3, o.big(1.08)), (3.6, o), (6, o)]),
        Clip("들썩들썩", [(0, o.arc(1)), (0.3, o.arc(1).at(0, -0.12)), (0.6, o.arc(1)), (0.9, o.arc(1).at(0, -0.12)), (1.2, o.arc(1)), (3, o.smile(0.85).blush(0.5))]).fx(.sparkle),
        Clip("졸린 척 깜짝", [(0, o), (2, o.lids(0.6)), (3.5, o.lids(0.88)), (3.75, o.big(1.15).pupil(0.7).brows(-0.3, 0.8)), (4.4, o), (6, o)]).noBlink(),
        Clip("하늘 보기", [(0, o), (1, o.look(0.1, -0.85)), (4, o.look(-0.2, -0.8).pupil(1.15)), (5, o)]),
        Clip("멍", [(0, o.pupil(0.75).gap(1.05)), (4, o.pupil(0.75).gap(1.05).eyes(0.05, 0.1))]).noBlink(),
        Clip("메롱 윙크", [(0, o), (1.6, o), (1.75, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.6, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.85, o), (4, o)])
            .fx(.sparkle).noBlink(),
        Clip("고마워", [(0, o.arc(1).blush(0.8)), (0.5, o.arc(1).blush(0.8).tilt(-6).at(0, -0.05)), (2.5, o.arc(1).blush(0.8).tilt(6)), (3.5, o.smile(0.8))]).fx(.hearts),
    ]

    // MARK: 직접 운전 — 테두리 없음

    static let drive: [Clip] = [
        Clip("집중", [(0, o.lids(0.3).angry(0.15).brows(0.3)), (3, o.lids(0.3).angry(0.15).brows(0.3).eyes(0.1)), (6, o.lids(0.3).angry(0.15).brows(0.3).eyes(-0.1))]),
        Clip("좌우 살피기", [(0, o), (1.5, o.look(-0.5)), (3, o), (4.5, o.look(0.5)), (6, o)]),
        Clip("거울 확인", [(0, o), (2.5, o), (2.8, o.eyes(0, -0.85)), (3.6, o.eyes(0, -0.85)), (3.9, o), (6, o)]),
        Clip("즐거운 드라이브", [(0, o.smile(0.8).tilt(-3).blush(0.5)), (2, o.smile(0.8).tilt(3).blush(0.5)), (4, o.smile(0.8).tilt(-3).blush(0.5))]),
        Clip("휘파람", [(0, o.lids(0.3).oh(0.22).mouthAt(0.08, 0)), (2, o.lids(0.3).eyes(0.3, -0.2).oh(0.18).mouthAt(0.08, 0)), (4, o.lids(0.3).eyes(-0.2, -0.2).oh(0.22).mouthAt(0.08, 0))])
            .fx(.notes),
        Clip("힘내서 쭉", [(0, o.brows(0.45).lids(0.3).angry(0.2)), (1.5, o.brows(0.5).lids(0.3).angry(0.2).big(1.04).at(0, -0.04)), (3, o.brows(0.45).lids(0.3).angry(0.2))]),
    ]

    // MARK: 신호 대기 (D에서 1초 넘게 멈춤) — 테두리 없음

    static let waiting: [Clip] = [
        Clip("두리번", [(0, o), (1.2, o.look(-0.7)), (2.6, o.look(-0.7).big(1.04)), (3.2, o.look(0.7)), (4.6, o.look(0.7).big(1.04)), (5.4, o)]),
        Clip("째깍째깍", [(0, o.lids(0.35).eyes(-0.5, 0.25)), (0.45, o.lids(0.35).eyes(-0.5, 0.25)), (0.55, o.lids(0.35).eyes(0.5, 0.25)), (1, o.lids(0.35).eyes(0.5, 0.25)),
                       (1.1, o.lids(0.35).eyes(-0.5, 0.25)), (1.55, o.lids(0.35).eyes(-0.5, 0.25)), (1.65, o.lids(0.35).eyes(0.5, 0.25))]).fx(.clock),
        Clip("하품 쩍", [(0, o), (1.5, o.lids(0.6, 0.3).oh(0.5)), (2.2, o.sq(1).oh(0.9)), (3.2, o.sq(1).oh(0.75)), (3.8, o.lids(0.3)), (6, o.lids(0.3))]).fx(.dozeZ),
        Clip("볼 부풀리기", [(0, o.eyes(0, -0.5).mouth(-0.1, w: 0.4).blush(1)), (1.5, o.eyes(0.3, -0.6).mouth(-0.1, w: 0.4).blush(1).big(1.05)), (3, o.eyes(-0.3, -0.6).mouth(-0.1, w: 0.4).blush(1))]),
        Clip("심심해", [(0, o.lids(0.45).tilt(-8).at(-0.05, 0.04).eyes(-0.3, 0.2)), (3, o.lids(0.5).tilt(-10).at(-0.05, 0.06).eyes(0.4, 0.15)), (5, o.lids(0.45).tilt(-8).at(-0.05, 0.04).eyes(0, 0.3))]),
        Clip("박자 맞추기", [(0, o.smile(0.8).tilt(-5)), (0.5, o.smile(0.8).tilt(5).at(0, -0.03)), (1, o.smile(0.8).tilt(-5))]).fx(.notes).needsMusic(),
    ]

    // MARK: 깜빡이 (−1 왼쪽, 1 오른쪽) — 그쪽 테두리 노랑이 깜빡이 박자로, 눈이 그쪽을 봄

    static func turn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("이쪽이야", [(0, o.look(0.85 * k).tilt(4 * k).brows(-0.2, 0.3)), (3, o.look(0.85 * k, 0.1).tilt(5 * k).brows(-0.2, 0.3))]),
            Clip("고개 돌려 확인", [(0, o.look(0.8 * k)), (1.2, o), (2, o.look(0.9 * k).big(1.05).brows(-0.2, 0.4)), (3.4, o.look(0.9 * k).nudge(0, 0.06))]),
            Clip("깜빡이 박자", [(0, o.look(0.7 * k)), (0.37, o.look(0.7 * k).big(1.08).nudge(0.12 * k, -0.04)), (0.74, o.look(0.7 * k))]),
        ].map { $0.fixed() }
    }

    // MARK: 사각지대 한쪽 — 그쪽 테두리 빨강 빠르게, 빨간 눈동자

    static func blind(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("옆에 차!", [(0, o.look(0.85 * k).big(1.15).pupil(0.6).brows(-0.3, 0.7)), (2, o.look(0.9 * k).big(1.12).pupil(0.6).brows(-0.3, 0.7))]).fx(.exclaim),
            Clip("경계", [(0, o.look(0.8 * k).angry(0.3).lids(0.3).brows(0.6)), (2, o.look(0.85 * k).angry(0.35).lids(0.32).brows(0.65))]).shake(0.01),
            Clip("흘끔흘끔", [(0, o.look(0.85 * k).brows(-0.5, 0.3)), (0.6, o.look(0.1 * k).brows(-0.5, 0.3)), (1.2, o.look(0.85 * k).brows(-0.5, 0.3)), (1.8, o.look(0.1 * k).brows(-0.5, 0.3))]).fx(.sweat),
        ].map { $0.tint(red).fixed() }
    }

    /// 사각지대 양쪽 — 왼쪽·오른쪽 테두리 (전체 아님)
    static let blindBoth: [Clip] = [
        Clip("양쪽 깜짝", [(0, o.big(1.15).pupil(0.6).gap(1.1).brows(-0.3, 0.7)), (1.5, o.big(1.12).pupil(0.6).gap(1.1).eyes(0, 0.1).brows(-0.3, 0.7))]).fx(.exclaim),
        Clip("양쪽 경계", [(0, o.angry(0.3).lids(0.3).eyes(-0.8).brows(0.6)), (0.8, o.angry(0.3).lids(0.3).eyes(0.8).brows(0.6))]).shake(0.01),
        Clip("움츠림", [(0, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).brows(-0.6, 0.2)), (2, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).eyes(0, 0.3).brows(-0.6, 0.2))]).fx(.sweat),
    ].map { $0.tint(red).fixed() }

    /// 사각지대 쪽으로 깜빡이를 켬 — 가장 센 경고 (이를 악문 입이 함께 나옴)
    static func blindTurn(_ s: Int) -> [Clip] {
        let k = CGFloat(s)
        return [
            Clip("안 돼!", [(0, o.look(0.9 * k).big(1.22).pupil(0.55).grin(0.8).brows(0.7)), (1, o.look(0.9 * k).big(1.2).pupil(0.55).grin(0.8).brows(0.7))]).fx(.exclaim).shake(0.018),
            Clip("고개 저어", [(0, o.angry(0.45).lids(0.28).at(-0.12, 0).brows(0.8)), (0.25, o.angry(0.45).lids(0.28).at(0.12, 0).brows(0.8)), (0.5, o.angry(0.45).lids(0.28).at(-0.12, 0).brows(0.8)),
                            (0.75, o.angry(0.45).lids(0.28).at(0.12, 0).brows(0.8)), (1.2, o.look(0.9 * k).angry(0.45).lids(0.28).brows(0.8))]).fx(.exclaim),
        ].map { $0.tint(red).fixed().noBlink() }
    }

    // MARK: 비상등 — 테두리 전체 빨강이 깜빡이 박자로

    static let hazard: [Clip] = [
        Clip("깜짝 놀람", [(0, o.big(1.1).pupil(0.7).brows(-0.2, 0.7)), (1.5, o.big(1.12).pupil(0.7).eyes(0, -0.1).brows(-0.2, 0.7))]),
        // 티타 비상등: 동그란 눈, 눈동자가 따로 빙글 (v1.0.13부터)
        Clip("티타 비상등", [(0, o)]).fx(.roll).noBlink(),
        Clip("주변 경계", [(0, o.look(-0.7).brows(-0.4, 0.3)), (1, o.look(0.7).brows(-0.4, 0.3)), (2, o.look(0, 0.5).brows(-0.4, 0.3)), (3, o.brows(-0.4, 0.3))]),
        Clip("어질어질", [(0, o.tilt(-8)), (1, o.tilt(8)), (2, o.tilt(-8))]).fx(.spiral),
    ].map { $0.fixed() }

    // MARK: 후진 R — 아래 테두리 빨강, 고개를 돌려 어깨 너머로 뒤를 봄 (back)

    static let reverse: [Clip] = [
        Clip("어깨 너머로", [(0, o), (0.7, o.back(1)), (2.8, o.back(1).nudge(0, 0.03)), (3.4, o), (4.1, o.back(-1)), (6.2, o.back(-1).nudge(0, 0.03)), (6.8, o)]),
        Clip("뒤로 뒤로", [(0, o.back(1)), (0.4, o.back(1).nudge(0, -0.06)), (0.8, o.back(1)), (1.2, o.back(1).nudge(0, -0.06))]),
        Clip("조심조심", [(0, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2)), (1.2, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2).at(0.32, 0.04)), (2.4, o.back(1).lids(0.3).angry(-0.25).brows(-0.5, 0.2))])
            .fx(.sweat),
        Clip("뒤 화면 보기", [(0, o.look(0, 0.85).lids(0.3).brows(0.3)), (1.5, o.look(-0.25, 0.9).lids(0.3).brows(0.3)), (3, o.look(0.25, 0.9).lids(0.3).brows(0.3))]),
    ].map { $0.fixed() }

    // MARK: 중립 N — 테두리 없음

    static let neutral: [Clip] = [
        Clip("갸웃", [(0, o.tilt(10).eyes(0.1, -0.1)), (2, o.tilt(12).eyes(0.2, -0.25).big(1.04))]).fx(.question),
        Clip("기다림", [(0, o.lids(0.3)), (3, o.lids(0.3).eyes(0.3, 0.1)), (6, o.lids(0.35).eyes(-0.3))]),
        Clip("멀뚱", [(0, o.pupil(0.8).big(1.05)), (3, o.pupil(0.8).big(1.05).eyes(0, 0.15))]),
    ]

    // MARK: 주차 P (문 닫힘, 잠기지 않음) — 테두리 없음, 느긋한 얼굴

    static let parked: [Clip] = [
        Clip("편안", [(0, o.smile(0.8).blush(0.6)), (3, o.smile(0.8).eyes(0.4).blush(0.6)), (6, o.smile(0.8).eyes(-0.4).blush(0.6))]),
        Clip("꾸벅꾸벅", [(0, o.lids(0.5)), (2, o.lids(0.75).at(0, 0.06)), (2.3, o.lids(0.3).big(1.04)), (4.5, o.lids(0.65).at(0, 0.05))]).noBlink(),
        Clip("두리번", [(0, o), (1.5, o.look(-0.6, -0.2)), (3, o.look(0.6, 0.1).smile(0.6)), (4.5, o)]),
        Clip("반가워", [(0, o.arc(1).blush(1)), (0.3, o.arc(1).blush(1).at(0, -0.1)), (0.6, o.arc(1).blush(1)), (1.5, o.arc(1).blush(1).tilt(6)), (3, o.arc(1).blush(1).tilt(-6))]).fx(.hearts),
        Clip("음악 감상", [(0, o.smile(0.9).eyes(-0.2, -0.25).tilt(-8)), (0.8, o.smile(0.9).eyes(0.2, -0.25).tilt(8))]).fx([.notes, .phones]).needsMusic(),
        Clip("차 한 잔", [(0, o.look(0.5, 0.3)), (1.5, o.arc(1).blush(0.8)), (4, o.arc(1).blush(0.8)), (5, o.look(0.4, 0.2))]).fx(.cup),
        Clip("기지개", [(0, o), (0.8, o.sq(1).size(0.9, 1.15).at(0, -0.08)), (2.2, o.sq(1).size(0.86, 1.22).at(0, -0.12)), (3, o.arc(1)), (4.5, o)]),
    ]

    // MARK: 주차 중 문 열림 — 열린 쪽 테두리 노랑 (운전석 왼쪽, 조수석 오른쪽, 뒷문·트렁크 아래, 프렁크 위), 눈은 그 자리 쪽 (doorLook)

    static func door(_ mask: Int) -> [Clip] {
        let s = doorLook(mask)
        return [
            Clip("어? 열렸네", seat(s) { x, y in o.look(x, y).big(1.06).brows(-0.2, 0.4) }).fx(.question),
            Clip("어서 와요", seat(s) { x, y in o.look(x, y).arc(1).blush(1) }).fx(.hearts),
            Clip("바람 들어와", seat(s) { x, y in o.look(x, y).angry(-0.25).lids(0.3).brows(-0.5, 0.2) }).fx(.wind).shake(0.004),
            Clip("잘 가요", seat(s) { x, y in o.look(x, y).smile(0.9) }).fx(.sparkle),
        ].map { $0.fixed() }
    }

    // MARK: 잠김·차 잠듦 — 테두리 없음

    static let asleep: [Clip] = [
        Clip("새근새근", [(0, o.lids(1).at(0, 0.12)), (1.8, o.lids(1).at(0, 0.06).big(1.06))]).fx([.zzz, .moon]),
        Clip("행복한 꿈", [(0, o.lids(1).tilt(-14).at(-0.05, -0.05).blush(0.8)), (2.4, o.lids(1).tilt(14).at(0.05, -0.05).blush(0.8))]).fx(.hearts),
        Clip("한쪽 실눈", [(0, o.lids(1)), (2.5, o.lids(1)), (2.9, o.lids(1).lidR(0).eyes(-0.6)), (3.9, o.lids(1).lidR(0).eyes(0.6)), (4.4, o.lids(1))]).fx(.dozeZ),
        Clip("코 풍선", [(0, o.lids(1).at(0, 0.1)), (1.6, o.lids(1).at(0, 0.13))]).fx(.snot),
        Clip("잠꼬대", [(0, o.lids(1).mouth(0.3, 0.15, w: 0.5)), (0.4, o.lids(1).mouth(0.3, 0, w: 0.6)), (0.8, o.lids(1).mouth(0.3, 0.2, w: 0.5)), (1.2, o.lids(1).mouth(0.3, 0, w: 0.6)), (3, o.lids(1).mouth(0.5))]),
    ].map { $0.noBlink() }

    // MARK: 연결 없음 (블루투스도 TITA도 안 됨) — 테두리 없음, 돋보기로 찾음

    static let lost: [Clip] = [
        Clip("어디 갔지?", [(0, o.look(-0.6)), (1.5, o.look(0.6)), (3, o.look(0, -0.4).big(1.04))]).fx([.question, .glass]),
        Clip("갸웃 물음", [(0, o.tilt(-10).pupil(0.8).eyes(-0.3, -0.2)), (2, o.tilt(10).pupil(0.8).eyes(0.3, -0.2))]).fx(.question),
        Clip("시무룩", [(0, o.angry(-0.35).lids(0.3).eyes(0, 0.4).brows(-0.6)), (3, o.angry(-0.35).lids(0.35).eyes(0.2, 0.45).brows(-0.6))]).fx(.tears),
    ]

    // MARK: 과속 카메라 앞 (아직 안 넘음) — 테두리 전체 노랑 천천히. 카드는 늘 왼쪽에 나옴

    static let camera: [Clip] = [
        Clip("카드 힐끗", [(0, o), (1, o.look(-0.8)), (2.5, o.look(-0.8).lids(0.3)), (3.2, o), (5, o)]),
        Clip("조심 땀", [(0, o.lids(0.3).angry(-0.25).brows(-0.5, 0.2)), (2, o.lids(0.32).angry(-0.25).eyes(0, 0.2).brows(-0.5, 0.2))]).fx(.sweat),
        Clip("속도 확인", [(0, o), (1, o.eyes(0, 0.75)), (2.2, o.eyes(0, 0.75).big(1.04)), (2.8, o), (4.5, o)]),
        Clip("살금살금", [(0, o.lids(0.35).size(0.92, 0.92).eyes(-0.6, 0.1)), (1.5, o.lids(0.35).size(0.92, 0.92).eyes(0.6, 0.1)), (3, o.lids(0.35).size(0.92, 0.92).eyes(-0.6, 0.1))]),
        Clip("숨 죽이기", [(0, o.lids(0.3).pupil(0.8).size(0.95, 0.9).blush(0.6)), (2, o.lids(0.3).pupil(0.8).size(0.95, 0.9).eyes(0, 0.3).blush(0.6))]),
    ].map { $0.fixed() }

    // MARK: 과속 — 테두리 전체 빨강. 조금(10km/h 미만)은 느린 숨쉬기 + 달래는 눈, 많이(10 이상)는 빠른 깜빡임 + 화난 빨간 눈

    static let speedingMild: [Clip] = [
        Clip("천천히~", [(0, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, 0.5)), (1.2, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, -0.2).at(0, -0.04)), (2.4, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, 0.5))]),
        Clip("흘겨보기", [(0, o.lids(0.45).angry(0.35).eyes(-0.7).brows(0.5)), (2, o.lids(0.5).angry(0.35).eyes(-0.75, 0.1).brows(0.5))]).fx(.sweat),
        Clip("절레절레", [(0, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2)), (0.35, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2)), (0.7, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2)),
                       (1.05, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2)), (2, o.lids(0.3).angry(-0.3).brows(-0.5, 0.2))]),
    ].map { $0.fixed() }

    static let speedingStrong: [Clip] = [
        Clip("화났어", [(0, o.angry(0.55).lids(0.28).brows(0.9).grin(0.8)), (0.5, o.angry(0.6).lids(0.28).big(1.05).brows(1).grin(0.8)), (1, o.angry(0.55).lids(0.28).brows(0.9).grin(0.8))])
            .fx([.anger, .steam]).shake(0.012),
        Clip("브레이크!", [(0, o.big(1.2).pupil(0.5).brows(-0.3, 0.8)), (0.6, o.big(1.24).pupil(0.45).at(0, -0.04).brows(-0.3, 0.8))]).fx(.exclaim).shake(0.016),
    ].map { $0.tint(red).fixed().noBlink() }

    // MARK: 달리는데 안전벨트 풂 — 그 자리 테두리 노랑 (운전석 왼쪽, 조수석 오른쪽, 뒷자리 아래), 눈은 그 자리 쪽 (beltLook)

    static func belt(_ seats: Int) -> [Clip] {
        let s = beltLook(seats)
        return [
            Clip("벨트!", seat(s) { x, y in o.look(x, y).lids(0.3).angry(0.25).brows(0.5) }).fx(.exclaim),
            Clip("부탁해요", seat(s) { x, y in o.look(x, y).angry(-0.35).lids(0.3).pupil(1.3).brows(-0.6, 0.3) }).fx([.sweat, .shine]),
            Clip("어? 안 맸네", seat(s) { x, y in o.look(x, y).big(1.12).pupil(0.8).brows(-0.3, 0.6) }).fx(.question),
        ].map { $0.fixed() }
    }

    // MARK: 전방 주시 경고 (TITA 신호 뒤 6초) — 위 테두리 노랑 빠르게, 눈이 위(앞)로

    static let attention: [Clip] = [
        Clip("앞을 봐요!", [(0, o.big(1.2).pupil(0.7).eyes(0, -0.8).brows(-0.3, 0.8)), (0.5, o.big(1.25).pupil(0.65).eyes(0, -0.9).at(0, -0.08).brows(-0.3, 0.8)), (1, o.big(1.2).pupil(0.7).eyes(0, -0.8).brows(-0.3, 0.8))])
            .fx(.exclaim).shake(0.008),
        Clip("여기요 여기", [(0, o.big(1.15).brows(-0.2, 0.6)), (0.4, o.big(1.15).eyes(0, -0.7).at(0, -0.1).brows(-0.2, 0.6)), (0.8, o.big(1.15).brows(-0.2, 0.6))]).fx(.exclaim),
        Clip("톡톡 깨우기", [(0, o.big(1.1)), (0.2, o.big(1.2).at(0, -0.1)), (0.4, o.big(1.1)), (0.6, o.big(1.2).at(0, -0.1)), (1.6, o.big(1.1).angry(-0.3).lids(0.3).brows(-0.5, 0.3))]),
    ].map { $0.fixed().noBlink() }

    // MARK: 충전 중 (P) — 테두리 전체 초록 천천히, 밥 먹듯 냠냠

    static let charging: [Clip] = [
        Clip("냠냠 충전", [(0, o.arc(1).laugh(0.45).blush(0.8)), (0.35, o.arc(1).mouth(0.6).blush(0.8).at(0, 0.03)), (0.7, o.arc(1).laugh(0.45).blush(0.8))]),
        Clip("꽉 차는 중", [(0, o.pupil(0.85).eyes(0.5, 0)), (3, o.pupil(1.35).big(1.08).eyes(0.6, -0.3).brows(-0.2, 0.5)), (4, o.pupil(1.35).big(1.08).eyes(0.6, -0.3).brows(-0.2, 0.5))]).fx(.shine),
        Clip("충전하며 꾸벅", [(0, o.lids(0.55)), (2, o.lids(0.8).at(0, 0.05)), (2.4, o.lids(0.45)), (4, o.lids(0.6))]).noBlink(),
        Clip("든든해", [(0, o.smile(0.9).blush(0.6)), (2, o.smile(0.9).blush(0.6).tilt(5))]).fx(.sparkle),
    ]

    // MARK: 한 번만 하는 반응

    /// P에서 D로
    static let depart: [Clip] = [
        Clip("출발!", [(0, o), (0.3, o.big(1.15)), (0.9, o.arc(1).at(0, -0.08)), (2.2, o.arc(1))]).fx([.sparkle, .confetti]),
        Clip("신나서 통통", [(0, o.smile(1)), (0.25, o.smile(1).big(1.08).at(0, -0.12)), (0.5, o.smile(1)), (0.75, o.smile(1).big(1.08).at(0, -0.12)), (1.6, o.smile(0.8))]),
        Clip("앞으로 각오", [(0, o), (0.5, o.angry(0.2).lids(0.3).brows(0.5)), (1.8, o.angry(0.2).lids(0.3).eyes(0, -0.1).brows(0.5).big(1.05))]),
    ].map { $0.once() }

    static let fsdOn: [Clip] = [
        Clip("맡길게", [(0, o), (0.4, o.big(1.1).pupil(1.3)), (1.2, o.arc(1)), (2.6, o.arc(1).tilt(5))]).fx([.sparkle, .shine]),
        Clip("윙크 맡김", [(0, o), (0.35, o), (0.5, wink), (1.1, wink), (1.35, o), (2.2, o)]).fx(.sparkle).noBlink(),
        Clip("야호", [(0, o.big(1.06)), (0.5, o.arc(1).at(0, -0.1)), (1.1, o.arc(1)), (1.7, o.arc(1).at(0, -0.1)), (2.6, o.smile(0.85))]).fx([.notes, .confetti]),
    ].map { $0.once().fixed() }

    static let fsdOff: [Clip] = [
        Clip("내가 할게", [(0, o.big(1.08)), (0.6, o.at(0, 0.06).brows(0.4)), (1, o.brows(0.4).big(1.04)), (1.6, o.angry(0.15).lids(0.3).brows(0.4))]),
        Clip("어? 직접", [(0, o.big(1.15).pupil(0.8).brows(-0.2, 0.7)), (1.2, o.big(1.1)), (2, o)]).fx(.exclaim),
        Clip("끄덕", [(0, o), (0.3, o.at(0, 0.08).lids(0.3)), (0.6, o), (0.9, o.at(0, 0.08).lids(0.3)), (1.4, o)]),
    ].map { $0.once() }

    /// 과속 카메라를 지났거나 과속이 풀림
    static let relief: [Clip] = [
        Clip("휴~", [(0, o.lids(0.5).angry(-0.2)), (1, o.lids(0.6).angry(-0.2).at(0, 0.05)), (2, o.smile(0.8))]).fx(.sweat),
        Clip("잘했어", [(0, o.arc(1)), (1.6, o.arc(1).big(1.06).tilt(6))]).fx(.sparkle),
        Clip("한숨 돌림", [(0, o.lids(0.8)), (0.8, o.lids(0.8).at(0, 0.05)), (1.4, o.big(1.05)), (2, o)]),
    ].map { $0.once() }

    /// 상향등 켬
    static let dazzle: [Clip] = [
        Clip("눈부셔", [(0, o.sq(1).size(0.9, 0.9)), (1.5, o.sq(1).size(0.88, 0.88).at(0, 0.04))]).fx(.sparkle),
        Clip("선글라스 착", [(0, o), (1, o.tilt(-3)), (2, o.tilt(3))]).fx(.shades),
    ].map { $0.once().noBlink() }

    /// 충전 시작
    static let chargeOn: [Clip] = [
        Clip("찌릿!", [(0, o), (0.2, o.big(1.25).pupil(0.7).brows(-0.3, 0.8)), (1.2, o.big(1.2)), (2, o.arc(1))]).fx(.sparkle),
        Clip("맛있다", [(0, o), (0.5, o.arc(1).laugh(0.5).blush(0.8)), (1.2, o.arc(1).mouth(0.7).blush(0.8).tilt(6)), (2, o.arc(1).laugh(0.5).blush(0.8).tilt(-6))]),
    ].map { $0.once() }

    /// 충전 끝 (케이블 뺌)
    static let chargeOff: [Clip] = [
        Clip("배불러", [(0, o.arc(1).blush(1)), (1, o.arc(1).blush(1).big(1.1)), (2, o.arc(1).blush(1))]).fx(.sparkle),
        Clip("출발 준비", [(0, o), (0.6, o.big(1.08)), (1.6, o.lids(0.3).angry(0.2).brows(0.4))]),
    ].map { $0.once() }
}
