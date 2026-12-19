import SwiftUI

// 가상주행 (v1.0.24) — 설정 → '가상주행'
// 차 없이 주행 한 바퀴(약 3분)를 꾸며, 실제 화면과 같은 고르기(FaceDirector)로 지금 고른 캐릭터 테마를 이어서 틀어 봄.
// 상황이 바뀔 때 감정·방향·테두리·배경이 어떻게 넘어가는지 실제처럼 보려는 것. 끝나면 처음부터 되풀이

/// 주행 한 단계: 이름, 길이(초), 목표 속도, 차 상태
struct DriveStep {
    let name: String
    let dur: Double
    let kmh: Double
    let make: (inout FaceInput) -> Void
}

enum DriveScript {
    private static func s(_ name: String, _ dur: Double, _ gear: String, _ kmh: Double,
                          _ set: @escaping (inout FaceInput) -> Void = { _ in }) -> DriveStep {
        DriveStep(name: name, dur: dur, kmh: kmh) { i in i.gear = gear; set(&i) }
    }

    static let steps: [DriveStep] = [
        s("주차 (음악)", 10, "P", 0) { $0.music = true },
        s("운전석 문 열림", 7, "P", 0) { $0.door = 1 },
        s("타고 D, 벨트 안 맴", 5, "D", 0) { $0.belt = false },
        s("출발, 직접 운전", 10, "D", 45) { $0.music = true },
        s("오른쪽 깜빡이", 5, "D", 45) { $0.turn = 1 },
        s("FSD 켬", 14, "D", 70) { $0.fsd = true; $0.music = true },
        s("FSD + 왼쪽 사각지대", 5, "D", 72) { $0.fsd = true; $0.blind = -1 },
        s("FSD + 오른쪽 깜빡이 + 오른쪽 사각지대", 5, "D", 70) { $0.fsd = true; $0.turn = 1; $0.blind = 1 },
        s("FSD + 왼쪽 사각 + 오른쪽 깜빡이 + 전방 주시", 5, "D", 70) { $0.fsd = true; $0.blind = -1; $0.turn = 1; $0.attention = true },
        s("과속 카메라 앞", 6, "D", 78) { $0.fsd = true; $0.camera = true },
        s("과속 조금", 5, "D", 86) { $0.fsd = true; $0.camera = true; $0.speeding = true; $0.over = 6 },
        s("과속 많이", 5, "D", 102) { $0.fsd = true; $0.camera = true; $0.speeding = true; $0.over = 22 },
        s("FSD 고속", 10, "D", 118) { $0.fsd = true },
        s("전방 주시 경고", 6, "D", 100) { $0.fsd = true; $0.attention = true },
        s("신호 대기", 12, "D", 0),
        s("다시 출발, 운전석 창문 열고", 9, "D", 50) { $0.winL = true },
        s("비상등", 6, "D", 30) { $0.hazard = true },
        s("FSD 자동주차 후진", 8, "R", 3) { $0.fsd = true },
        s("후진", 6, "R", 4),
        s("주차, 충전", 12, "P", 0) { $0.charging = true },
        s("조수석 문 + 트렁크", 7, "P", 0) { $0.door = 2 | 32 },
        s("잠금, 잠듦", 12, "P", 0) { $0.locked = true },
        s("연결 끊김", 6, "", 0) { $0.connected = false },
    ]
    static let total: Double = steps.reduce(0) { $0 + $1.dur }

    /// 단계 번호와 그 단계 안에서 지난 시간
    static func locate(_ t: Double) -> (k: Int, u: Double) {
        var u = t.truncatingRemainder(dividingBy: total)
        if u < 0 { u += total }
        var k = 0
        while k < steps.count - 1 && u >= steps[k].dur { u -= steps[k].dur; k += 1 }
        return (k, u)
    }

    /// t초의 차 상태. 속도는 앞 단계 속도에서 3초에 걸쳐 바뀜, 깜빡이 때는 핸들을 살짝 돌림
    static func input(at t: Double) -> FaceInput {
        let (k, u) = locate(t)
        var i = FaceInput()
        i.connected = true; i.belt = true
        steps[k].make(&i)
        let prev = steps[(k - 1 + steps.count) % steps.count].kmh
        let e = min(1, u / 3)
        i.kmh = prev + (steps[k].kmh - prev) * e * e * (3 - 2 * e)
        i.steer = i.turn != 0 ? -Double(i.turn) * 45 * sin(min(1, u / 2.5) * .pi) : 10 * sin(t * 0.35)
        return i
    }
}

struct FaceDrive: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.bigEyes.rawValue
    @State private var start = Date()
    @State private var offset = 0.0                // 단계를 건너뛴 만큼 더한 시간
    @State private var director = FaceDirector()   // 실제 화면과 따로
    @State private var drop = DropEngine()

    var body: some View {
        let theme = FaceTheme(rawValue: themeID) ?? .bigEyes
        let dir = director, de = drop, t0 = start, off = offset
        let n = DriveScript.steps.count
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Palette.bg
                TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
                    Canvas { ctx, size in
                        let t = tl.date.timeIntervalSince(t0) + off
                        let inp = DriveScript.input(at: t)
                        let k = DriveScript.locate(t).k
                        dir.pace = theme.pace
                        let f = dir.frame(tl.date, inp)
                        theme.draw(ctx, size: size, f: f, now: tl.date.timeIntervalSinceReferenceDate, drop: de)
                        let gear = inp.gear.isEmpty ? "-" : inp.gear
                        ctx.draw(Text("\(k + 1)/\(n)  \(DriveScript.steps[k].name)").font(.system(size: 16, weight: .bold)).foregroundColor(.white.opacity(0.9)),
                                 at: CGPoint(x: 20, y: 12), anchor: .topLeading)
                        ctx.draw(Text("\(gear)  \(Int(inp.kmh.rounded()))km/h   ·   \(f.label)").font(.system(size: 12)).foregroundColor(.white.opacity(0.6)),
                                 at: CGPoint(x: 20, y: 36), anchor: .topLeading)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)

                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .bold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(.white)
                    .accessibilityLabel("닫기")
                }
                .padding(.horizontal, 20).padding(.top, 10)

                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        bar("backward.end.fill", "이전 단계") { jump(-1) }
                        bar("arrow.counterclockwise", "처음부터") { restart() }
                        bar("forward.end.fill", "다음 단계") { jump(1) }
                    }
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
    }

    /// 앞·뒤 단계로 건너뜀 (얼굴은 이어서 움직임). 뒤로는 단계 시작 1.5초 안이면 앞 단계로, 아니면 이 단계 처음으로
    private func jump(_ d: Int) {
        let t = Date().timeIntervalSince(start) + offset
        let (k, u) = DriveScript.locate(t)
        if d > 0 {
            offset += DriveScript.steps[k].dur - u + 0.01
        } else {
            let back = u < 1.5 ? u + DriveScript.steps[(k - 1 + DriveScript.steps.count) % DriveScript.steps.count].dur : u
            offset -= back
        }
    }

    private func restart() {
        start = Date()
        offset = 0
        director = FaceDirector()
        drop = DropEngine()
    }

    private func bar(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(width: 60, height: 44)
                .background(Capsule().fill(Color.white.opacity(0.10)))
                .contentShape(Capsule())
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .accessibilityLabel(label)
    }
}
