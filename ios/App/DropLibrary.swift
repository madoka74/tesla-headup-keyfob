import SwiftUI

// 물방울 재료표 (v1.0.23) — docs/droplet.md 3·4장과 같음
// 왕눈이 동작 이름 하나마다 물방울 동작 하나 (1:1). 동작은 그림이 아니라 '성분을 어떻게 섞을지'만 적음:
//   P(...)      크기·길쭉함(st + 길쭉, − 납작)·쏠림(lean)·기울기(tilt, 도)·자리(x, y)를 범위 안에서 every초마다 다시 고름
//   .sway/.bob/.hop/.beat/.pulse/.twitch/.alternate/.doze   흔들기·둥실·통통·박자·부풀기·움찔·번갈아·스르르
//   .wobble/.boil/.shiver/.tip/.sag   표면 물결·끓음·떨림·뾰족·처짐
//   .gaze/.glow/.dim/.blush/.swirl    속빛(눈길) 자리·밝기·어두움·볼빛·소용돌이
//   .split      둘·셋으로 갈라지기 (twin·burst·bud·orbit·peek)
//   .emit       눈물·땀·거품·김·잠 거품·코 풍선·반짝·물 하트·물보라 등
//   .at(초, …)   그때 한 번 (loop가 있으면 그 간격마다)
// 좌우(쏠림·기울기·x·속빛 x·뾰족 방향)는 동작이 시작될 때마다 무작위로 뒤집힘.
// 왕눈이의 감정 표시(물음표·느낌표·땀·눈물·김·Z·반짝이)는 물방울에 맞는 것으로 바꿔 재료에 넣음 (4장 표).

enum DropLibrary {
    private static func r(_ a: Double, _ b: Double) -> ClosedRange<Double> { min(a, b)...max(a, b) }
    private static func P(size: ClosedRange<Double> = 1...1, st: ClosedRange<Double> = 0...0, lean: ClosedRange<Double> = 0...0,
                          tilt: ClosedRange<Double> = 0...0, x: ClosedRange<Double> = 0...0, y: ClosedRange<Double> = 0...0,
                          every: ClosedRange<Double> = 1.6...3) -> DropMove {
        .pose(size: size, st: st, lean: lean, tilt: tilt, x: x, y: y, every: every)
    }
    private static func gz(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double, _ every: ClosedRange<Double>) -> DropMove {
        .gaze(x: r(x0, x1), y: r(y0, y1), every: every)
    }

    // MARK: 감정마다 바탕 (모양·출렁임·색)

    static func mood(_ e: Emotion) -> DropMood {
        var m = DropMood()
        switch e {
        case .blank: m.roamY = 0.1; m.size = 0.97; m.st = -0.03; m.y = 0.03; m.w = 9; m.z = 0.5; m.tint = (0.62, 0.80, 0.95); m.bright = 0.92
        case .surprised: m.roamY = -0.15; m.size = 1.04; m.st = 0.06; m.w = 18; m.z = 0.32; m.tint = (0.50, 0.86, 1.0); m.bright = 1.08
        case .happy: m.roamY = -0.1; m.size = 1.02; m.st = 0.02; m.w = 15; m.z = 0.26; m.tint = (0.42, 0.88, 1.0); m.bright = 1.1; m.glow = 0.1
        case .shy: m.size = 0.95; m.st = -0.04; m.y = 0.04; m.w = 12; m.z = 0.38; m.tint = (0.70, 0.74, 1.0)
        case .sleepy: m.roamY = 0.3; m.size = 0.98; m.st = -0.1; m.y = 0.06; m.sag = 0.1; m.w = 6; m.z = 0.6; m.tint = (0.56, 0.62, 0.95); m.bright = 0.8
        case .sad: m.roamY = 0.35; m.size = 0.94; m.st = -0.06; m.y = 0.09; m.sag = 0.16; m.w = 7; m.z = 0.55; m.tint = (0.36, 0.54, 0.92); m.bright = 0.82
        case .moved: m.roamY = -0.25; m.size = 1.03; m.st = 0.03; m.w = 12; m.z = 0.34; m.tint = (0.58, 0.82, 1.0); m.bright = 1.14; m.glow = 0.25
        case .angry: m.st = -0.1; m.w = 20; m.z = 0.38; m.tint = (1.0, 0.56, 0.50); m.wob = 0.016
        case .calm: m.w = 9; m.z = 0.45
        case .focus: m.size = 0.98; m.st = 0.04; m.w = 14; m.z = 0.55; m.tint = (0.38, 0.82, 0.98); m.bright = 1.05; m.wob = 0.008
        case .worried: m.size = 0.95; m.st = -0.03; m.y = 0.03; m.w = 14; m.z = 0.45; m.tint = (0.54, 0.70, 0.92); m.bright = 0.95; m.wob = 0.016
        case .curious: m.st = 0.04; m.w = 13; m.z = 0.36; m.tint = (0.36, 0.86, 0.90); m.bright = 1.03
        case .dizzy: m.w = 10; m.z = 0.3; m.tint = (0.60, 0.70, 1.0); m.wob = 0.03
        case .asleep: m.size = 0.97; m.st = -0.13; m.y = 0.08; m.sag = 0.14; m.w = 5; m.z = 0.7; m.tint = (0.48, 0.54, 0.9); m.bright = 0.7
        }
        return m
    }

    // MARK: 감정 동작 (왕눈이 이름과 같음)

    static let all: [DropAct] = [
        // 멍
        DropAct("멍하니", [P(size: r(0.97, 0.99), st: r(-0.06, -0.03), y: r(0.03, 0.05), every: 3...5), .bob(0.012, period: 3.6),
                         gz(-0.1, 0.1, 0.15, 0.3, 3...5), .dim(0.06)]),
        DropAct("멀뚱멀뚱", [P(size: r(1.02, 1.05), st: r(0, 0.04), every: 2...3.5), .twitch(st: -0.14, size: 0, every: 1.8...3.6),
                          gz(-0.15, 0.15, 0, 0.2, 2...3), .bob(0.015, period: 2.4)]),
        DropAct("초점 없이", [.roam(x: 0...0.9, y: -0.4...0.6, every: 1.8...3), P(st: r(-0.1, -0.06), every: 2...3), .wander(x: 0.14, y: 0.03, every: 2...3.5),
                          gz(-0.5, 0.5, 0.15, 0.35, 1.8...3), .dim(0.08), .wobble(0.01)]),
        DropAct("딴생각", [.roam(x: 0.4...0.9, y: -0.8 ... -0.3, every: 3...5), .split(.bud(deg: -40, dist: 1.42, r: 0.22)), gz(-0.55, -0.4, -0.6, -0.45, 2...4),
                         P(lean: r(-0.08, -0.04), tilt: r(-5, -2), every: 2...4), .bob(0.02, period: 2.8)]),
        // 놀라움
        DropAct("깜짝", loop: 2.8, [.at(0.05, .jump(0.55)), .at(0.12, .spit), P(size: r(1.06, 1.1), st: r(0.12, 0.18), every: 1...2),
                                  .shiver(0.004), .glow(0.25), gz(-0.05, 0.05, -0.3, -0.2, 1...2)]),
        DropAct("휘둥그레", [.at(0.15, .pop(0.18)), .at(0.2, .ripple(0.08)), P(size: r(1.1, 1.14), st: r(0.04, 0.09), every: 1.2...2),
                          .glow(0.35), gz(-0.1, 0.1, -0.1, 0.1, 1...2), .twitch(st: 0.08, size: 0.03, every: 1.4...2.4)]),
        DropAct("어머", loop: 3.6, [P(st: r(0.1, 0.14), tilt: r(3, 6), every: 1.5...2.5), .at(0.1, .pop(0.1)), .at(0.3, .emit(.bubble)),
                                  .wobble(0.015), gz(-0.1, 0.1, -0.35, -0.2, 1.5...2.5)]),
        DropAct("화들짝", loop: 3.4, [.roam(x: 0.5...0.9, y: -0.6...0.6, every: 0.8...1.4), .at(0.12, .jump(0.35)), .split(.burst(n: 3, at: 0.15, hold: 0.55)), .shiver(0.006),
                                   P(size: r(1.05, 1.1), st: r(0.06, 0.12), every: 0.8...1.5)]),
        DropAct("어? 직접", [.at(0.05, .pop(0.12)), .at(0.1, .spit), P(st: r(0.06, 0.1), tilt: r(-4, 4), every: 0.6...1),
                          gz(-0.1, 0.1, -0.5, -0.3, 0.8...1.2)]),
        DropAct("찌릿!", [.at(0.18, .jolt), .emit(.glint, every: 0.12...0.25), P(size: r(1.04, 1.1), st: r(0.05, 0.1), every: 0.5...0.9),
                        .glow(0.4), .at(1.4, .ripple(0.06))]),
        // 즐거움
        DropAct("싱글벙글", [.sway(x: 0.04, lean: 0.07, tilt: 6, period: 1.5), .bob(0.03, period: 0.75), .blush(0.45),
                          .emit(.glint, every: 1...2.2), .glow(0.15)]),
        DropAct("들썩들썩", [.roam(x: 0...0.9, y: -0.5...0.4, every: 0.8...1.4), .hop(0.28, every: 0.3...0.45), .emit(.glint, every: 0.4...0.9), P(st: r(0.02, 0.06), every: 1...2),
                          .blush(0.3), .glow(0.2)]),
        DropAct("흥얼흥얼", [.roam(x: 0...0.85, y: -0.4...0.4, every: 1.2...2), .sway(x: 0.05, lean: 0.08, tilt: 7, period: 1.2), .bob(0.03, period: 0.6), .emit(.bubble, every: 0.7...1.3), .glow(0.12)]),
        DropAct("신나서 통통", [.roam(x: 0...0.9, y: -0.5...0.4, every: 0.9...1.6), .split(.twin(gap: 0.72, bounce: true, every: 1.6...3)), .beat(0.22, period: 0.5), .glow(0.2), .blush(0.25)]),
        DropAct("메롱 윙크", loop: 4, [.emit(.poke, every: 2.2...3.6), P(lean: r(-0.05, 0), tilt: r(-6, -2), every: 1.5...2.5),
                                    .at(1.7, .lean(0.25)), .bob(0.02, period: 1.1)]),
        DropAct("출발!", [.roam(x: 0...0.3, y: -0.9 ... -0.6, every: 3...4), .at(0.1, .squash(0.25)), .at(0.4, .jump(0.6)), .at(0.55, .splash(10)), .emit(.glint, every: 0.2...0.4),
                        P(st: r(0.08, 0.14), every: 0.8...1.2), .glow(0.3)]),
        DropAct("야호", [.roam(x: 0...0.9, y: -0.7...0.2, every: 0.8...1.3), .at(0.3, .jump(0.5)), .at(0.45, .splash(7)), .at(1.5, .jump(0.45)), .at(1.65, .splash(7)), .glow(0.25),
                       .sway(x: 0.03, lean: 0.06, tilt: 5, period: 1.2)]),
        DropAct("윙크 맡김", [.at(0.45, .lean(0.3)), .at(0.5, .squash(0.12)), .emit(.glint, every: 0.5...0.9),
                          P(tilt: r(-5, -3), every: 1...2), .glow(0.2)]),
        DropAct("잘했어", [.at(0.1, .sink(0.12)), .at(0.5, .pop(0.1)), .emit(.glint, every: 0.3...0.6),
                         P(st: r(0.02, 0.06), tilt: r(3, 6), every: 0.8...1.4), .blush(0.3)]),
        DropAct("맛있다", [.sway(x: 0.05, lean: 0.12, tilt: 8, period: 0.5), .blush(0.7), .pulse(0.05, period: 0.5, double: false),
                         .at(0.5, .ripple(0.06))]),
        DropAct("배불러", [P(size: r(1.08, 1.13), st: r(-0.08, -0.04), every: 0.9...1.2), .blush(0.8), .emit(.glint, every: 0.5...1),
                         .at(1.0, .pop(0.08)), .bob(0.02, period: 1.2)]),
        // 부끄러움
        DropAct("발그레", [.roam(x: 0.6...0.92, y: 0.2...0.7, every: 2...3.5), P(size: r(0.92, 0.95), lean: r(0.07, 0.12), tilt: r(2, 5), y: r(0.03, 0.06), every: 2...3),
                         gz(0.4, 0.6, 0.35, 0.5, 2...3), .blush(1), .bob(0.012, period: 2)]),
        DropAct("수줍은 웃음", [.roam(x: 0.5...0.9, y: 0.1...0.6, every: 2...3.5), .sway(x: 0.02, lean: 0.05, tilt: 6, period: 1.6), .blush(0.9), P(size: r(0.95, 0.98), y: r(0.03, 0.05), every: 1.5...2.5),
                           .emit(.glint, every: 1.6...3)]),
        DropAct("눈 피하기", [.alternate(x: 0.22, lean: 0.1, tilt: 4, every: 1.5...2.3), .blush(0.85), P(size: r(0.93, 0.96), every: 2...3)]),
        DropAct("볼 부풀리기", [P(size: r(1.06, 1.1), st: r(-0.12, -0.08), every: 1.2...2), .pulse(0.03, period: 1.5, double: false), .blush(1),
                           gz(-0.3, 0.3, -0.5, -0.4, 1.2...2), .wobble(0.008)]),
        // 졸림
        DropAct("꾸벅꾸벅", [.roam(x: 0...0.6, y: 0.4...0.8, every: 4...6), .doze(every: 2.2...3.2, startle: false), .dim(0.12), P(st: r(-0.08, -0.04), every: 2...3)]),
        DropAct("하품", loop: 6, [P(st: r(-0.06, -0.02), every: 2...3), .at(0.9, .stretch(0.3)), .at(1.3, .emit(.zzz)), .at(1.8, .emit(.bubble)),
                                .at(2.3, .squash(0.2)), .dim(0.1)]),
        DropAct("게슴츠레", [.roam(x: 0...0.6, y: 0.4...0.85, every: 4...6), P(st: r(-0.16, -0.11), y: r(0.04, 0.07), every: 2.5...4), .sag(0.1), gz(-0.3, 0.3, 0.2, 0.35, 2.5...4),
                          .dim(0.14), .wobble(0.006)]),
        DropAct("졸다 깜짝", [.doze(every: 4.5...6, startle: true), P(st: r(-0.06, -0.03), every: 2...3), .dim(0.06)]),
        // 슬픔
        DropAct("시무룩", [.roam(x: 0.3...0.85, y: 0.6...0.95, every: 4...6), P(size: r(0.92, 0.95), st: r(-0.1, -0.06), y: r(0.09, 0.13), every: 3...4.5), .sag(0.18), .dim(0.15),
                         gz(-0.15, 0.15, 0.4, 0.55, 3...4), .bob(0.01, period: 3.5)]),
        DropAct("글썽글썽", [.wobble(0.02), .boil(0.008), .glow(0.35), .shiver(0.0025), P(size: r(0.96, 0.99), st: r(-0.04, 0), y: r(0.04, 0.06), every: 1.5...2.5),
                          .emit(.glint, every: 1.2...2.4)]),
        DropAct("눈물 뚝뚝", [.emit(.tear, every: 0.55...1.1), .sag(0.16), P(st: r(-0.08, -0.04), y: r(0.07, 0.1), every: 2...3), .dim(0.12),
                          gz(-0.1, 0.1, 0.35, 0.5, 2...3)]),
        DropAct("축 처짐", [.roam(x: 0.3...0.85, y: 0.7...1, every: 4...6), .sag(0.3), P(size: r(0.95, 0.98), st: r(-0.2, -0.15), tilt: r(-5, -2), y: r(0.12, 0.16), every: 3...4.5),
                          .sway(x: 0.02, lean: 0.03, tilt: 3, period: 4.5), .dim(0.18)]),
        // 감동
        DropAct("감탄 반짝", [.roam(x: 0...0.4, y: -0.9 ... -0.5, every: 1.5...3), P(size: r(1.06, 1.1), st: r(0.06, 0.1), y: r(-0.06, -0.03), every: 1...2), .emit(.glint, every: 0.15...0.35),
                          .glow(0.5), gz(-0.1, 0.1, -0.4, -0.2, 1...2), .at(0.3, .pop(0.1))]),
        DropAct("뭉클", [.pulse(0.04, period: 2.4, double: false), P(size: r(1.04, 1.08), every: 1.5...2.5), .glow(0.4), .wobble(0.012),
                       .shiver(0.0015), .emit(.glint, every: 1.5...3)]),
        DropAct("고마워", loop: 3.5, [.roam(x: 0...0.5, y: 0.1...0.5, every: 2.5...4), .at(0.4, .sink(0.15)), .at(0.45, .squash(0.12)), .sway(x: 0.02, lean: 0.05, tilt: 6, period: 2.2),
                                   .blush(0.7), .glow(0.2), .emit(.heart, every: 1.8...3)]),
        DropAct("두근두근", [.roam(x: 0...0.5, y: -0.5...0.2, every: 1.5...2.5), .pulse(0.07, period: 0.85, double: true), .blush(0.7), .emit(.heart, every: 1.2...2.2), .glow(0.25)]),
        // 화남
        DropAct("째려보기", [P(st: r(-0.14, -0.1), lean: r(-0.12, -0.08), x: r(-0.06, -0.03), every: 2...3), .tip(0.22, deg: -90),
                          gz(-0.75, -0.6, 0, 0.1, 2...3), .wobble(0.006)]),
        DropAct("부글부글", [.boil(0.045), .shiver(0.006), .emit(.steam, every: 0.12...0.28), P(size: r(1.02, 1.06), st: r(-0.12, -0.06), every: 0.6...1.2),
                          .pulse(0.03, period: 0.5, double: false)]),
        DropAct("뾰로통", [P(size: r(1.03, 1.06), st: r(-0.08, -0.04), lean: r(-0.12, -0.08), tilt: r(-6, -3), every: 2...3), .blush(0.5),
                         gz(0.4, 0.55, 0, 0.15, 2...3), .bob(0.01, period: 2.5)]),
        DropAct("씩씩", [.pulse(0.05, period: 0.8, double: false), .emit(.steam, every: 0.35...0.6), P(st: r(-0.1, -0.06), every: 1...2), .boil(0.015)]),
        // 평온
        DropAct("편안히 앞", [.pulse(0.02, period: 3.6, double: false), .bob(0.015, period: 3.6), gz(-0.15, 0.15, -0.1, 0.1, 2.5...4), .wobble(0.006)]),
        DropAct("느긋하게 기대기", [.alternate(x: 0.1, lean: 0.1, tilt: 6, every: 2.6...3.6), P(st: r(-0.06, -0.03), y: r(0.03, 0.05), every: 3...4)]),
        DropAct("창밖 구경", [.alternate(x: 0.24, lean: 0.1, tilt: 3, every: 2.2...3.2), P(size: r(1, 1.04), every: 2...3)]),
        DropAct("하늘 보기", [.roam(x: 0...0.4, y: -0.95 ... -0.6, every: 3...5), P(st: r(0.1, 0.15), y: r(-0.06, -0.03), every: 2...3.5), .tip(0.12, deg: 0), gz(-0.2, 0.2, -0.8, -0.6, 2...3),
                          .glow(0.2), .bob(0.015, period: 3)]),
        DropAct("미소", [.bob(0.02, period: 1.6), .blush(0.4), .emit(.glint, every: 1.5...3), gz(-0.3, 0.3, -0.1, 0.1, 1.5...3),
                       .sway(x: 0.015, lean: 0.03, tilt: 3, period: 3)]),
        DropAct("맡길게", [.at(0.3, .pop(0.12)), .at(1.1, .squash(0.12)), P(st: r(-0.05, 0), every: 1...1.5), .glow(0.4), .emit(.glint, every: 0.3...0.6)]),
        DropAct("휴~", [.at(0.1, .sink(0.1)), P(size: r(0.94, 0.97), st: r(-0.08, -0.04), every: 0.8...1.2), .at(0.3, .emit(.sweat)), .at(1.6, .pop(0.06))]),
        DropAct("한숨 돌림", [.at(0.1, .squash(0.2)), .at(0.9, .pop(0.12)), P(st: r(-0.06, -0.02), every: 1...1.5), .at(1.0, .ripple(0.05))]),
        // 집중
        DropAct("집중", [P(size: r(0.97, 0.99), st: r(0.05, 0.08), every: 2...3.5), .tip(0.14, deg: 0), gz(-0.1, 0.1, -0.55, -0.4, 2...3.5), .wobble(-0.004)]),
        DropAct("힘내서 쭉", [P(st: r(0.1, 0.16), y: r(-0.05, -0.02), every: 1.2...2), .pulse(0.03, period: 1.5, double: false), .tip(0.18, deg: 0),
                          gz(-0.1, 0.1, -0.6, -0.45, 1.5...2.5), .glow(0.15)]),
        DropAct("좌우 살피기", [.split(.twin(gap: 0.92, bounce: false, every: 1.8...2.8)), gz(-0.6, 0.6, -0.2, 0, 0.8...1.4), P(st: r(0, 0.04), every: 1.5...2.5)]),
        DropAct("거울 확인", loop: 6, [.at(2.5, .stretch(0.22)), .at(2.5, .gaze(0, -0.95, 0.9)), P(st: r(0.03, 0.06), every: 2...3), .tip(0.08, deg: 0)]),
        DropAct("앞으로 각오", [.at(0.4, .stretch(0.2)), P(st: r(0.1, 0.15), every: 0.8...1.2), .tip(0.2, deg: 0), gz(-0.05, 0.05, -0.6, -0.5, 1...2), .glow(0.2)]),
        DropAct("내가 할게", [.at(0.05, .pop(0.12)), .at(0.6, .sink(0.12)), .at(1.0, .stretch(0.15)), .tip(0.15, deg: 0), P(st: r(0.05, 0.1), every: 0.8...1.2)]),
        DropAct("끄덕", [.at(0.2, .sink(0.14)), .at(0.75, .sink(0.14)), P(st: r(0, 0.03), every: 1...1.5)]),
        DropAct("출발 준비", [.at(0.1, .squash(0.25)), .at(0.7, .stretch(0.28)), .tip(0.16, deg: 0), P(st: r(0.04, 0.1), every: 0.8...1.2), .glow(0.15)]),
        // 걱정
        DropAct("조심 땀", [.emit(.sweat, every: 0.9...1.6), P(size: r(0.94, 0.97), st: r(-0.04, 0), every: 1.5...2.5), .wobble(0.012), .shiver(0.0015),
                          gz(-0.2, 0.2, 0.1, 0.3, 1.2...2)]),
        DropAct("절레절레", [.roam(x: 0...0.4, y: -0.2...0.3, every: 1...1.8), .sway(x: 0.07, lean: 0.1, tilt: 5, period: 0.38), P(size: r(0.95, 0.98), st: r(-0.04, -0.01), every: 1...2), .wobble(0.012)]),
        DropAct("천천히~", [.bob(0.06, period: 2.4), P(st: r(-0.06, -0.02), every: 2...3), gz(-0.1, 0.1, -0.2, 0.4, 1.2...2.4), .wobble(0.01)]),
        DropAct("움츠림", [.roam(x: 0.7...0.95, y: 0.4...0.9, every: 2.5...4), P(size: r(0.84, 0.88), st: r(-0.12, -0.08), y: r(0.05, 0.08), every: 1.5...2.5), .shiver(0.004),
                         .emit(.sweat, every: 1.4...2.4), .dim(0.08)]),
        // 궁금
        DropAct("갸웃", [P(lean: r(0.06, 0.1), tilt: r(9, 13), every: 1.5...2.5), .split(.bud(deg: 40, dist: 1.45, r: 0.18)),
                       gz(0.15, 0.3, -0.35, -0.2, 1.5...2.5), .bob(0.015, period: 1.8)]),
        DropAct("두리번", [.alternate(x: 0.22, lean: 0.12, tilt: 4, every: 1.1...1.7), P(size: r(1, 1.04), st: r(0.02, 0.06), every: 1.5...2.5), .tipGaze(0.1)]),
        DropAct("빤히", [P(size: r(1.05, 1.09), st: r(0.02, 0.05), every: 1.5...2.5), .glow(0.3), .pulse(0.015, period: 2, double: false),
                       gz(-0.05, 0.05, -0.1, 0.05, 2...3), .wobble(-0.004)]),
        DropAct("갸우뚱 반대로", [.alternate(x: 0.04, lean: 0.08, tilt: 11, every: 1.7...2.3), .split(.bud(deg: 0, dist: 1.5, r: 0.17))]),
        // 어질어질
        DropAct("티타 비상등", [.roam(x: 0...0.7, y: -0.5...0.5, every: 0.7...1.2), .split(.orbit(n: 2, speed: 2.2)), .wobble(0.03), .swirl(2.5), .sway(x: 0.03, lean: 0.05, tilt: 5, period: 1.3)]),
        DropAct("빙글빙글", [.roam(x: 0...0.8, y: -0.6...0.6, every: 0.8...1.4), .swirl(3.5), .sway(x: 0.04, lean: 0.08, tilt: 8, period: 2), .wobble(0.04), .split(.orbit(n: 1, speed: 1.6))]),
        // 잠듦
        DropAct("새근새근", [.pulse(0.035, period: 3.2, double: false), P(st: r(-0.16, -0.12), y: r(0.08, 0.11), every: 3...4),
                          .emit(.zzz, every: 1.4...2.2), .dim(0.2), .sag(0.1)]),
        DropAct("행복한 꿈", [.sway(x: 0.04, lean: 0.06, tilt: 10, period: 4.8), .blush(0.6), .emit(.heart, every: 2.5...4),
                          P(st: r(-0.12, -0.08), y: r(0.05, 0.08), every: 3...4), .dim(0.15)]),
        DropAct("한쪽 실눈", loop: 6, [.split(.peek(at: 2.6, hold: 1.6)), P(st: r(-0.14, -0.1), y: r(0.06, 0.09), every: 3...4),
                                    .emit(.zzz, every: 2...3), .dim(0.2)]),
        DropAct("코 풍선", [.emit(.snot, every: 2.6...3.4), P(st: r(-0.14, -0.1), y: r(0.07, 0.1), every: 3...4),
                          .pulse(0.02, period: 3.2, double: false), .dim(0.18)]),
        DropAct("잠꼬대", [.twitch(st: 0.06, size: 0.02, every: 0.4...1.2), P(st: r(-0.13, -0.09), y: r(0.06, 0.09), every: 3...4),
                         .emit(.bubble, every: 1.5...2.5), .dim(0.18)]),
    ]

    static let fallback = DropAct("편안히 앞", [.pulse(0.02, period: 3.6, double: false), .bob(0.015, period: 3.6)])
    private static let byName: [String: DropAct] = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    static func act(_ name: String) -> DropAct { byName[name] ?? fallback }

    /// 동작 이름 → 감정 (미리보기처럼 감정을 모를 때)
    static let emotionOf: [String: Emotion] = {
        var d: [String: Emotion] = [:]
        for e in Emotion.allCases { for c in FaceLibrary.emotion(e) { d[c.name] = e } }
        return d
    }()

    // MARK: 방향 보기 (왕눈이 이름과 같음)

    static let looks: [DropLook] = [
        // 왼쪽·오른쪽
        DropLook("그쪽 보기"),
        DropLook("돌아보며 확인", check: true),
        DropLook("기울여 보기", tilt: 7),
        DropLook("흘끔흘끔", glance: 1.2),
        DropLook("쭉 내다보기", reach: 1.25, pod: true),
        // 위
        DropLook("올려다보기"),
        DropLook("고개 들어 보기", reach: 1.2, bob: 0.03),
        DropLook("위 흘끔", glance: 1.4),
        // 아래 (차 뒤쪽)
        DropLook("내려다보기"),
        DropLook("고개 숙여 보기", reach: 1.15, tilt: 4),
        DropLook("아래 흘끔", glance: 1.4),
        DropLook("이리저리 아래", sweep: 0.18),
        DropLook("어깨 너머로", shoulder: 2),
        DropLook("오른쪽 어깨 너머", shoulder: 1, bob: 0.04),
        DropLook("왼쪽 어깨 너머", shoulder: -1, bob: 0.04),
    ]
    private static let lookByName: [String: DropLook] = Dictionary(looks.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    static func look(_ name: String) -> DropLook { lookByName[name] ?? DropLook(name) }

    // MARK: 아이템

    /// 물방울에서 보이는 아이템 이름 (nil이면 안 어울려서 뺌)
    static func itemName(_ fx: FX) -> String? {
        switch fx {
        case .notes: return "음표 (박자 맞춰 통통)"
        case .hearts: return "하트 (물 하트)"
        case .clock: return "타이머 (똑똑 떨어지는 물)"
        case .glass: return "돋보기 (작은 물방울 렌즈)"
        case .moon: return "달 (표면에 비친 초승달)"
        case .wind: return "바람 (뒤로 흩날리는 작은 방울)"
        case .confetti: return "색종이 (물보라)"
        default: return nil    // 커피·선글라스·이어폰
        }
    }
}
