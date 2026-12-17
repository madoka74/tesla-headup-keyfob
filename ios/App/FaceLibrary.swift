import SwiftUI

// 왕눈이 요소 목록 (v1.0.21: 상황별 통짜 동작 대신 요소를 따로 두고 섞어 씀) — 이름·상황 표는 docs/face.md와 같음
//   감정(Emotion): 가운데 기본 동작, 감정마다 여러 개. 상황마다 감정 후보가 여럿(cast)이고 그중 무작위
//   방향 보기(look): 위·아래·왼쪽·오른쪽·뒤, 방향마다 여러 개. 눈길·얼굴 자리만 정하고 표정은 그때 감정 그대로 (Pose.blend)
//   아이템(items): 상황 후보에서 무작위로 덮어 그림. 감정 표시(물음표·땀·눈물·김 등)는 감정 동작이 가짐
//   한 번만 하는 반응(event): 출발·FSD 켬/끔·안도·눈부심·충전 시작/끝
// 규칙: 눈·눈동자는 기본 색만(흰 눈, 검은 눈동자). 눈 아래를 반달로 파지 않음. 웃는 눈은 감은 웃음 눈(arc, ∩ 선)이나 밝은 눈(smile)
//       위 눈꺼풀은 안 깎거나 0.28 이상 확실히. 손·큰 입·차 부품·고정 아이콘은 안 씀. 입은 꼭 필요할 때만
// 시각은 초. 되풀이 동작은 끝나면 처음 모양으로 부드럽게 돌아가 다시 시작함

/// 감정 (가운데 기본 동작의 묶음)
enum Emotion: String, CaseIterable {
    case blank = "멍", surprised = "놀라움", happy = "즐거움", shy = "부끄러움", sleepy = "졸림", sad = "슬픔", moved = "감동", angry = "화남"
    // 상황에 필요해서 더한 것
    case calm = "평온", focus = "집중", worried = "걱정", curious = "궁금", dizzy = "어질어질", asleep = "잠듦"
}

enum FaceLibrary {
    static let blue = Color(red: 0.12, green: 0.47, blue: 1.0)     // FSD 파랑
    static let green = Color(red: 0.25, green: 0.88, blue: 0.45)   // 충전
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.18)   // 주의
    static let red = Palette.red                                   // 경고

    // MARK: 상황별 후보 (시나리오 표, docs/face.md와 같음)

    /// 상황 하나의 감정 후보(같은 감정을 여러 번 넣으면 더 자주 나옴), 아이템 후보, 아이템이 나올 확률
    struct Cast {
        var emotions: [Emotion]
        var items: [FX] = []
        var chance = 0.0
    }

    static func cast(_ s: Situation, music: Bool) -> Cast {
        // 음악이 나올 때만: 헤드폰·음표
        let tune: [FX] = music ? [[.phones, .notes], .notes, .phones] : []
        switch s {
        case .lost: return Cast(emotions: [.curious, .curious, .sad, .blank], items: [.glass], chance: 0.8)
        case .blindTurn: return Cast(emotions: [.surprised, .worried])
        case .blind: return Cast(emotions: [.surprised, .worried, .focus])
        case .attention: return Cast(emotions: [.surprised, .surprised, .worried])
        case .speedingStrong: return Cast(emotions: [.angry, .angry, .surprised])
        case .speedingMild: return Cast(emotions: [.worried, .worried, .focus])
        case .hazard: return Cast(emotions: [.surprised, .worried, .dizzy])
        case .camera: return Cast(emotions: [.worried, .focus], items: [.glass], chance: 0.3)
        case .turn: return Cast(emotions: [.focus, .focus, .calm, .curious])
        case .belt: return Cast(emotions: [.worried, .angry, .surprised])
        case .reverse: return Cast(emotions: [.focus, .focus, .worried])
        case .waiting: return Cast(emotions: [.blank, .sleepy, .curious, .calm, .happy], items: [.clock, .clock, .cup] + tune, chance: 0.5)
        case .fsd: return Cast(emotions: [.calm, .calm, .happy, .moved, .blank, .shy], items: [.cup, .shades, .wind] + tune + tune, chance: 0.55)
        case .drive: return Cast(emotions: [.focus, .focus, .calm, .happy], items: [.shades] + tune, chance: 0.35)
        case .neutral: return Cast(emotions: [.curious, .blank], items: [.clock], chance: 0.3)
        case .door: return Cast(emotions: [.surprised, .happy, .curious], items: [.hearts], chance: 0.35)
        case .charging: return Cast(emotions: [.happy, .moved, .calm, .sleepy], items: [.cup, .clock, .hearts], chance: 0.5)
        case .asleep: return Cast(emotions: [.asleep], items: [.moon, .moon, .hearts], chance: 0.8)
        case .parked: return Cast(emotions: [.calm, .happy, .sleepy, .blank, .shy], items: [.cup, .hearts] + tune, chance: 0.45)
        }
    }

    /// 아이템 (미리보기·문서용 이름)
    static let items: [(String, FX)] = [("커피", .cup), ("선글라스", .shades), ("헤드폰", .phones), ("음표", .notes), ("하트", .hearts),
                                        ("타이머", .clock), ("돋보기", .glass), ("달", .moon), ("바람", .wind), ("색종이", .confetti)]

    static func emotion(_ e: Emotion) -> [Clip] {
        switch e {
        case .blank: return blank
        case .surprised: return surprised
        case .happy: return happy
        case .shy: return shy
        case .sleepy: return sleepy
        case .sad: return sad
        case .moved: return moved
        case .angry: return angry
        case .calm: return calm
        case .focus: return focus
        case .worried: return worried
        case .curious: return curious
        case .dizzy: return dizzy
        case .asleep: return asleep
        }
    }

    static func look(_ d: Dir) -> [Clip] {
        switch d {
        case .left: return side(-1)
        case .right: return side(1)
        case .up: return up
        case .down: return down
        case .back: return back
        }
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

    // MARK: 동작 목록 (아래부터 확인용 그림 도구가 그대로 읽음 — 닫는 괄호 없이 한 줄 끝나는 꼴 유지)

    private static let o = Pose()
    /// 윙크: 왼쪽 눈만 감김, 얼굴은 살짝 기울고 올라감 (뒤집으면 오른쪽 눈)
    private static let wink = Pose().tilt(-4).at(0, -0.03).lidL(1)

    // MARK: 감정 — 멍

    static let blank: [Clip] = [
        Clip("멍하니", [(0, o.pupil(0.75).gap(1.05)), (4, o.pupil(0.75).gap(1.05).eyes(0.05, 0.1))]).noBlink(),
        Clip("멀뚱멀뚱", [(0, o.pupil(0.8).big(1.05)), (3, o.pupil(0.8).big(1.05).eyes(0, 0.15))]),
        Clip("초점 없이", [(0, o.lids(0.3).pupil(0.8).eyes(-0.25, 0.2)), (3.5, o.lids(0.3).pupil(0.8).eyes(0.25, 0.25)), (7, o.lids(0.3).pupil(0.8).eyes(-0.25, 0.2))]),
        Clip("딴생각", [(0, o), (1.5, o.look(-0.45, -0.55).pupil(0.85)), (5, o.look(-0.5, -0.6).pupil(0.85)), (6, o)]),
    ]

    // MARK: 감정 — 놀라움

    static let surprised: [Clip] = [
        Clip("깜짝", [(0, o.big(1.15).pupil(0.6).brows(-0.3, 0.7)), (2, o.big(1.12).pupil(0.6).eyes(0, -0.1).brows(-0.3, 0.7))]).fx(.exclaim),
        Clip("휘둥그레", [(0, o), (0.25, o.big(1.22).pupil(0.55).at(0, -0.06)), (1.5, o.big(1.12).pupil(0.7)), (3, o.big(1.12).pupil(0.7).eyes(0, 0.1))]).noBlink(),
        Clip("어머", [(0, o.big(1.1).pupil(0.75).oh(0.35).brows(-0.2, 0.6)), (1.8, o.big(1.12).pupil(0.75).oh(0.3).brows(-0.2, 0.6).tilt(4))]),
        Clip("화들짝", [(0, o), (0.2, o.big(1.25).pupil(0.5).at(0, -0.1).brows(-0.3, 0.9)), (0.8, o.big(1.15).pupil(0.6).brows(-0.3, 0.7)), (2, o.big(1.12).pupil(0.65).brows(-0.3, 0.7))]).shake(0.008).noBlink(),
    ]

    // MARK: 감정 — 즐거움

    static let happy: [Clip] = [
        Clip("싱글벙글", [(0, o.arc(1).blush(0.6)), (1.5, o.arc(1).blush(0.6).tilt(5)), (3, o.arc(1).blush(0.6).tilt(-5))]),
        Clip("들썩들썩", [(0, o.arc(1)), (0.3, o.arc(1).at(0, -0.12)), (0.6, o.arc(1)), (0.9, o.arc(1).at(0, -0.12)), (1.2, o.arc(1)), (3, o.smile(0.85).blush(0.5))]).fx(.sparkle),
        Clip("흥얼흥얼", [(0, o.smile(0.8).tilt(-6).at(0, -0.04)), (0.6, o.smile(0.8).tilt(6).at(0, 0.03)), (1.2, o.smile(0.8).tilt(-6).at(0, -0.04)), (1.8, o.smile(0.8).tilt(6).at(0, 0.03))]),
        Clip("신나서 통통", [(0, o.smile(1)), (0.25, o.smile(1).big(1.08).at(0, -0.12)), (0.5, o.smile(1)), (0.75, o.smile(1).big(1.08).at(0, -0.12)), (1.6, o.smile(0.8))]),
        Clip("메롱 윙크", [(0, o), (1.6, o), (1.75, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.6, wink.mouth(0.7, 0.25, w: 0.8).tongue(1)), (2.85, o), (4, o)]).noBlink(),
    ]

    // MARK: 감정 — 부끄러움

    static let shy: [Clip] = [
        Clip("발그레", [(0, o.look(0.45, 0.45).lids(0.3).blush(1)), (2.5, o.look(0.55, 0.5).lids(0.3).blush(1).tilt(5))]),
        Clip("수줍은 웃음", [(0, o.arc(1).blush(1).at(0, 0.04)), (1.5, o.arc(1).blush(1).tilt(7).at(0.03, 0.05)), (3, o.arc(1).blush(1).tilt(-4).at(0, 0.04))]),
        Clip("눈 피하기", [(0, o.blush(0.8)), (0.6, o.look(-0.65, 0.35).blush(0.9).size(0.95, 0.95)), (2.2, o.look(-0.65, 0.35).blush(0.9).size(0.95, 0.95)), (2.8, o.blush(0.8)), (3.4, o.look(0.65, 0.35).blush(0.9).size(0.95, 0.95)), (5, o.look(0.65, 0.35).blush(0.9).size(0.95, 0.95))]),
        Clip("볼 부풀리기", [(0, o.eyes(0, -0.5).mouth(-0.1, w: 0.4).blush(1)), (1.5, o.eyes(0.3, -0.6).mouth(-0.1, w: 0.4).blush(1).big(1.05)), (3, o.eyes(-0.3, -0.6).mouth(-0.1, w: 0.4).blush(1))]),
    ]

    // MARK: 감정 — 졸림

    static let sleepy: [Clip] = [
        Clip("꾸벅꾸벅", [(0, o.lids(0.5)), (2, o.lids(0.75).at(0, 0.06)), (2.3, o.lids(0.3).big(1.04)), (4.5, o.lids(0.65).at(0, 0.05))]).noBlink(),
        Clip("하품", [(0, o), (1, o.lids(0.55).oh(0.6).tilt(-5)), (2.2, o.sq(1).oh(0.9).tilt(5)), (3, o.big(1.08)), (3.6, o), (6, o)]).fx(.dozeZ),
        Clip("게슴츠레", [(0, o.lids(0.55).eyes(0, 0.2)), (3, o.lids(0.62).eyes(0.2, 0.25)), (6, o.lids(0.55).eyes(-0.2, 0.2))]),
        Clip("졸다 깜짝", [(0, o), (2, o.lids(0.6)), (3.5, o.lids(0.88)), (3.75, o.big(1.15).pupil(0.7).brows(-0.3, 0.8)), (4.4, o), (6, o)]).noBlink(),
    ]

    // MARK: 감정 — 슬픔

    static let sad: [Clip] = [
        Clip("시무룩", [(0, o.angry(-0.35).lids(0.3).eyes(0, 0.4).brows(-0.6)), (3, o.angry(-0.35).lids(0.35).eyes(0.2, 0.45).brows(-0.6))]),
        Clip("글썽글썽", [(0, o.angry(-0.3).lids(0.3).pupil(1.25).brows(-0.6, 0.2)), (2.5, o.angry(-0.3).lids(0.3).pupil(1.3).eyes(0, 0.15).brows(-0.6, 0.2))]).fx(.shine),
        Clip("눈물 뚝뚝", [(0, o.angry(-0.4).lids(0.35).eyes(0, 0.35).brows(-0.7)), (2.5, o.angry(-0.4).lids(0.38).eyes(0.1, 0.4).brows(-0.7).at(0, 0.03))]).fx(.tears),
        Clip("축 처짐", [(0, o.angry(-0.3).lids(0.4).eyes(0.2, 0.5).at(0, 0.08)), (3, o.angry(-0.3).lids(0.45).eyes(-0.2, 0.5).at(0, 0.1).tilt(-5))]),
    ]

    // MARK: 감정 — 감동

    static let moved: [Clip] = [
        Clip("감탄 반짝", [(0, o), (0.4, o.big(1.12).brows(-0.2, 0.6)), (3, o.big(1.1).brows(-0.2, 0.6).eyes(0, -0.1)), (3.6, o)]).fx([.sparkle, .starEye]),
        Clip("뭉클", [(0, o.pupil(1.3).big(1.06).brows(-0.3, 0.4)), (2.5, o.pupil(1.35).big(1.08).eyes(0, -0.15).brows(-0.3, 0.5))]).fx(.shine),
        Clip("고마워", [(0, o.arc(1).blush(0.8)), (0.5, o.arc(1).blush(0.8).tilt(-6).at(0, -0.05)), (2.5, o.arc(1).blush(0.8).tilt(6)), (3.5, o.smile(0.8))]),
        Clip("두근두근", [(0, o.pupil(1.25).blush(0.7)), (0.3, o.pupil(1.25).big(1.08).blush(0.7)), (0.6, o.pupil(1.25).blush(0.7)), (0.9, o.pupil(1.25).big(1.08).blush(0.7)), (2, o.pupil(1.25).blush(0.7))]).fx(.shine),
    ]

    // MARK: 감정 — 화남

    static let angry: [Clip] = [
        Clip("째려보기", [(0, o.lids(0.45).angry(0.35).eyes(-0.5).brows(0.5)), (2.5, o.lids(0.5).angry(0.35).eyes(-0.55, 0.1).brows(0.5))]),
        Clip("부글부글", [(0, o.angry(0.55).lids(0.3).brows(0.9).mouth(-0.4, w: 0.6)), (0.5, o.angry(0.6).lids(0.3).big(1.05).brows(1).mouth(-0.4, w: 0.6)), (1, o.angry(0.55).lids(0.3).brows(0.9).mouth(-0.4, w: 0.6))]).fx([.anger, .steam]).shake(0.01),
        Clip("뾰로통", [(0, o.angry(0.3).lids(0.3).brows(0.6).mouth(-0.3, w: 0.5).blush(0.5)), (2.5, o.angry(0.3).lids(0.3).brows(0.6).mouth(-0.3, w: 0.5).blush(0.5).eyes(0.4, 0.1).tilt(-5))]),
        Clip("씩씩", [(0, o.angry(0.4).lids(0.3).brows(0.7)), (0.4, o.angry(0.4).lids(0.3).brows(0.7).at(0, -0.04).big(1.04)), (0.8, o.angry(0.4).lids(0.3).brows(0.7))]).fx(.steam),
    ]

    // MARK: 감정 — 평온 (더함)

    static let calm: [Clip] = [
        Clip("편안히 앞", [(0, o.lids(0.3)), (2.5, o.lids(0.3).eyes(0.15)), (5, o.lids(0.3).eyes(-0.12, 0.05))]),
        Clip("느긋하게 기대기", [(0, o.lids(0.38).eyes(0.3, -0.35).at(0, 0.04)), (3, o.lids(0.42).eyes(0.45, -0.4).tilt(-6).at(0, 0.06)), (6, o.lids(0.38).eyes(-0.35, -0.35).tilt(6).at(0, 0.04))]),
        Clip("창밖 구경", [(0, o), (1, o.look(-0.8)), (3.5, o.look(-0.8, -0.1).big(1.05)), (4.5, o), (6, o.look(0.8)), (8.5, o.look(0.8, 0.1).big(1.05)), (9.5, o)]),
        Clip("하늘 보기", [(0, o), (1, o.look(0.1, -0.85)), (4, o.look(-0.2, -0.8).pupil(1.15)), (5, o)]),
        Clip("미소", [(0, o.smile(0.8).blush(0.5)), (3, o.smile(0.8).eyes(0.3).blush(0.5)), (6, o.smile(0.8).eyes(-0.3).blush(0.5))]),
    ]

    // MARK: 감정 — 집중 (더함)

    static let focus: [Clip] = [
        Clip("집중", [(0, o.lids(0.3).angry(0.15).brows(0.3)), (3, o.lids(0.3).angry(0.15).brows(0.3).eyes(0.1)), (6, o.lids(0.3).angry(0.15).brows(0.3).eyes(-0.1))]),
        Clip("힘내서 쭉", [(0, o.brows(0.45).lids(0.3).angry(0.2)), (1.5, o.brows(0.5).lids(0.3).angry(0.2).big(1.04).at(0, -0.04)), (3, o.brows(0.45).lids(0.3).angry(0.2))]),
        Clip("좌우 살피기", [(0, o), (1.5, o.look(-0.5)), (3, o), (4.5, o.look(0.5)), (6, o)]),
        Clip("거울 확인", [(0, o), (2.5, o), (2.8, o.eyes(0, -0.85)), (3.6, o.eyes(0, -0.85)), (3.9, o), (6, o)]),
    ]

    // MARK: 감정 — 걱정 (더함)

    static let worried: [Clip] = [
        Clip("조심 땀", [(0, o.lids(0.3).angry(-0.25).brows(-0.5, 0.2)), (2, o.lids(0.32).angry(-0.25).eyes(0, 0.2).brows(-0.5, 0.2))]).fx(.sweat),
        Clip("절레절레", [(0, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2)), (0.35, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2)), (0.7, o.lids(0.3).angry(-0.3).at(-0.07, 0).brows(-0.5, 0.2)), (1.05, o.lids(0.3).angry(-0.3).at(0.07, 0).brows(-0.5, 0.2)), (2, o.lids(0.3).angry(-0.3).brows(-0.5, 0.2))]),
        Clip("천천히~", [(0, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, 0.5)), (1.2, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, -0.2).at(0, -0.04)), (2.4, o.angry(-0.3).lids(0.3).brows(-0.5, 0.2).eyes(0, 0.5))]),
        Clip("움츠림", [(0, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).brows(-0.6, 0.2)), (2, o.size(0.9, 0.82).lids(0.3).angry(-0.4).pupil(0.75).gap(0.9).eyes(0, 0.3).brows(-0.6, 0.2))]).fx(.sweat),
    ]

    // MARK: 감정 — 궁금 (더함)

    static let curious: [Clip] = [
        Clip("갸웃", [(0, o.tilt(10).eyes(0.1, -0.1)), (2, o.tilt(12).eyes(0.2, -0.25).big(1.04))]).fx(.question),
        Clip("두리번", [(0, o), (1.2, o.look(-0.7)), (2.6, o.look(-0.7).big(1.04)), (3.2, o.look(0.7)), (4.6, o.look(0.7).big(1.04)), (5.4, o)]),
        Clip("빤히", [(0, o.big(1.06).pupil(1.1)), (2, o.big(1.1).pupil(1.15).at(0, -0.03)), (3.5, o.big(1.06).pupil(1.1).tilt(-6))]),
        Clip("갸우뚱 반대로", [(0, o.tilt(-10).pupil(0.8).eyes(-0.3, -0.2)), (2, o.tilt(10).pupil(0.8).eyes(0.3, -0.2))]).fx(.question),
    ]

    // MARK: 감정 — 어질어질 (더함, 비상등)

    static let dizzy: [Clip] = [
        Clip("티타 비상등", [(0, o)]).fx(.roll).noBlink(),
        Clip("빙글빙글", [(0, o.tilt(-8)), (1, o.tilt(8)), (2, o.tilt(-8))]).fx(.spiral),
    ]

    // MARK: 감정 — 잠듦 (더함, 잠김·차 잠듦)

    static let asleep: [Clip] = [
        Clip("새근새근", [(0, o.lids(1).at(0, 0.12)), (1.8, o.lids(1).at(0, 0.06).big(1.06))]).fx(.zzz),
        Clip("행복한 꿈", [(0, o.lids(1).tilt(-14).at(-0.05, -0.05).blush(0.8)), (2.4, o.lids(1).tilt(14).at(0.05, -0.05).blush(0.8))]),
        Clip("한쪽 실눈", [(0, o.lids(1)), (2.5, o.lids(1)), (2.9, o.lids(1).lidR(0).eyes(-0.6)), (3.9, o.lids(1).lidR(0).eyes(0.6)), (4.4, o.lids(1))]).fx(.dozeZ),
        Clip("코 풍선", [(0, o.lids(1).at(0, 0.1)), (1.6, o.lids(1).at(0, 0.13))]).fx(.snot),
        Clip("잠꼬대", [(0, o.lids(1).mouth(0.3, 0.15, w: 0.5)), (0.4, o.lids(1).mouth(0.3, 0, w: 0.6)), (0.8, o.lids(1).mouth(0.3, 0.2, w: 0.5)), (1.2, o.lids(1).mouth(0.3, 0, w: 0.6)), (3, o.lids(1).mouth(0.5))]),
    ].map { $0.noBlink() }

    // MARK: 방향 보기 — 왼쪽(k −1)·오른쪽(k 1). 눈길·얼굴 자리만, 표정은 그때 감정 그대로

    static func side(_ k: CGFloat) -> [Clip] {
        return [
            Clip("그쪽 보기", [(0, o.look(0.85 * k)), (2.5, o.look(0.9 * k, 0.1))]),
            Clip("돌아보며 확인", [(0, o.look(0.85 * k)), (0.8, o.look(0.3 * k)), (1.4, o.look(0.9 * k).big(1.05)), (2.6, o.look(0.9 * k).nudge(0, 0.05))]),
            Clip("기울여 보기", [(0, o.look(0.85 * k).tilt(5 * k)), (2.5, o.look(0.9 * k, 0.15).tilt(7 * k))]),
            Clip("흘끔흘끔", [(0, o.look(0.85 * k)), (0.6, o.look(0.15 * k)), (1.2, o.look(0.85 * k)), (1.8, o.look(0.15 * k))]),
            Clip("쭉 내다보기", [(0, o.look(0.9 * k).nudge(0.08 * k, 0)), (1.2, o.look(0.95 * k, -0.1).nudge(0.14 * k, -0.03).big(1.05)), (2.4, o.look(0.9 * k).nudge(0.08 * k, 0))]),
        ].map { $0.fixed() }
    }

    // MARK: 방향 보기 — 위 (전방 주시 경고, 프렁크)

    static let up: [Clip] = [
        Clip("올려다보기", [(0, o.look(0, -0.85)), (2.5, o.look(0.12, -0.9))]),
        Clip("고개 들어 보기", [(0, o.look(0, -0.85).nudge(0, -0.05)), (1.5, o.look(-0.1, -0.9).nudge(0, -0.08).big(1.05)), (3, o.look(0, -0.85).nudge(0, -0.05))]),
        Clip("위 흘끔", [(0, o.look(0, -0.85)), (0.7, o.look(0, -0.2)), (1.4, o.look(0, -0.85))]),
    ].map { $0.fixed() }

    // MARK: 방향 보기 — 아래 (벨트, 뒷문·트렁크)

    static let down: [Clip] = [
        Clip("내려다보기", [(0, o.look(0, 0.85)), (2.5, o.look(-0.15, 0.9))]),
        Clip("고개 숙여 보기", [(0, o.look(0, 0.85).nudge(0, 0.06)), (1.5, o.look(0.15, 0.9).nudge(0, 0.09).tilt(4)), (3, o.look(0, 0.85).nudge(0, 0.06))]),
        Clip("아래 흘끔", [(0, o.look(0, 0.85)), (0.7, o.look(0, 0.2)), (1.4, o.look(0, 0.85))]),
        Clip("이리저리 아래", [(0, o.look(-0.35, 0.85)), (1.5, o.look(0.35, 0.85)), (3, o.look(-0.35, 0.85))]),
    ].map { $0.fixed() }

    // MARK: 방향 보기 — 뒤 (후진: 고개를 돌려 어깨 너머로)

    static let back: [Clip] = [
        Clip("어깨 너머로", [(0, o.back(1)), (2.2, o.back(1).nudge(0, 0.03)), (2.8, o.back(-1)), (5, o.back(-1).nudge(0, 0.03))]),
        Clip("오른쪽 어깨 너머", [(0, o.back(1)), (0.4, o.back(1).nudge(0, -0.06)), (0.8, o.back(1)), (1.2, o.back(1).nudge(0, -0.06))]),
        Clip("왼쪽 어깨 너머", [(0, o.back(-1)), (0.4, o.back(-1).nudge(0, -0.06)), (0.8, o.back(-1)), (1.2, o.back(-1).nudge(0, -0.06))]),
        Clip("뒤 화면 보기", [(0, o.look(0, 0.85)), (1.5, o.look(-0.25, 0.9)), (3, o.look(0.25, 0.9))]),
    ].map { $0.fixed() }

    // MARK: 한 번만 하는 반응

    /// P에서 D로
    static let depart: [Clip] = [
        Clip("출발!", [(0, o), (0.3, o.big(1.15)), (0.9, o.arc(1).at(0, -0.08)), (2.2, o.arc(1))]).fx([.sparkle, .confetti]),
        Clip("신나서 출발", [(0, o.smile(1)), (0.25, o.smile(1).big(1.08).at(0, -0.12)), (0.5, o.smile(1)), (0.75, o.smile(1).big(1.08).at(0, -0.12)), (1.6, o.smile(0.8))]),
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
