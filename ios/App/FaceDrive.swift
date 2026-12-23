import SwiftUI

// 가상주행 (v1.0.24) — 설정 → '가상주행'
// 차 없이 주행 한 바퀴(약 4분, v1.0.28)를 꾸며, 실제 화면과 같은 고르기(FaceDirector)로 지금 고른 캐릭터 테마를 이어서 틀어 봄.
// 상황이 바뀔 때 감정·방향·테두리·배경이 어떻게 넘어가는지 실제처럼 보려는 것. 끝나면 처음부터 되풀이

/// 주행 한 단계: 이름, 길이(초), 목표 속도, 차 상태
/// v1.0.28: 속도가 바뀌는 시간은 보통 가속(평균 1.8m/s²)에 맞춤. ramp를 주면 그 시간에 바꿈(급제동 등). steer를 주면 그 핸들 각도로 커브
struct DriveStep {
    let name: String
    let dur: Double
    let kmh: Double
    var ramp: Double? = nil
    var steer: Double? = nil
    let make: (inout FaceInput) -> Void
}

enum DriveScript {
    private static func s(_ name: String, _ dur: Double, _ gear: String, _ kmh: Double, ramp: Double? = nil, steer: Double? = nil,
                          _ set: @escaping (inout FaceInput) -> Void = { _ in }) -> DriveStep {
        DriveStep(name: name, dur: dur, kmh: kmh, ramp: ramp, steer: steer) { i in i.gear = gear; set(&i) }
    }

    static let steps: [DriveStep] = [
        s("주차 (음악)", 10, "P", 0) { $0.music = true },
        s("운전석 문 열림", 7, "P", 0) { $0.door = 1 },
        s("타고 D, 벨트 안 맴", 5, "D", 0) { $0.belt = false },
        s("출발, 직접 운전", 10, "D", 45) { $0.music = true },
        s("오른쪽 깜빡이", 5, "D", 45) { $0.turn = 1 },
        s("왼쪽 커브 (관성: 바깥 오른쪽으로 쏠림)", 7, "D", 50, steer: 40),
        s("왼쪽 커브 + 왼쪽 사각지대 (쏠려도 왼쪽을 봄)", 7, "D", 50, steer: 40) { $0.blind = -1 },
        s("급제동 (관성: 앞으로 쏠렸다 출렁)", 4, "D", 12, ramp: 2.6),
        s("다시 가속", 6, "D", 45) { $0.music = true },
        s("FSD 켬", 14, "D", 70) { $0.fsd = true; $0.music = true },
        s("FSD + 왼쪽 사각지대 (음악은 작게, 경고가 먼저)", 5, "D", 72) { $0.fsd = true; $0.blind = -1; $0.music = true },
        s("FSD + 오른쪽 깜빡이 + 오른쪽 사각지대", 5, "D", 70) { $0.fsd = true; $0.turn = 1; $0.blind = 1 },
        s("FSD + 왼쪽 사각 + 오른쪽 깜빡이 + 전방 주시", 5, "D", 70) { $0.fsd = true; $0.blind = -1; $0.turn = 1; $0.attention = true },
        s("과속 카메라 앞 (제한 80)", 6, "D", 78) { $0.fsd = true; $0.camera = true },
        s("과속 조금 (제한 80)", 5, "D", 86) { $0.fsd = true; $0.camera = true; $0.speeding = true; $0.over = 6 },
        s("과속 많이 (제한 80)", 5, "D", 102) { $0.fsd = true; $0.camera = true; $0.speeding = true; $0.over = 22 },
        s("과속 카메라 + 오른쪽 사각지대", 5, "D", 79) { $0.fsd = true; $0.camera = true; $0.blind = 1 },
        s("FSD 고속", 10, "D", 118) { $0.fsd = true },
        s("밤 (어둡고 은은하게)", 9, "D", 110) { $0.fsd = true; $0.night = 1 },
        s("비 오는 밤", 10, "D", 90) { $0.fsd = true; $0.night = 1; $0.rain = 0.8 },
        s("비 (낮)", 8, "D", 90) { $0.fsd = true; $0.rain = 0.8 },
        s("전방 주시 경고", 6, "D", 100) { $0.fsd = true; $0.attention = true },
        s("신호 대기", 12, "D", 0),
        s("다시 출발, 운전석 창문 열고", 9, "D", 50) { $0.winL = true },
        s("비상등", 6, "D", 30) { $0.hazard = true },
        s("FSD 자동주차 후진", 8, "R", 3) { $0.fsd = true },
        s("후진", 6, "R", 4),
        s("주차, 충전 (물이 차오름)", 12, "P", 0) { $0.charging = true; $0.battery = 64 },
        s("운전석 문 열고 내림 (마무리)", 7, "P", 0) { $0.door = 1 },
        s("조수석 문 + 트렁크", 7, "P", 0) { $0.door = 2 | 32 },
        s("잠금, 잠듦", 12, "P", 0) { $0.locked = true },
        s("연결 끊김 (집: 톡 치기·기울이기)", 10, "", 0) { $0.connected = false },
        s("집: 음악에 맞춰 (꾸민 박자, 마디마다 색)", 12, "", 0) { $0.connected = false; $0.music = true },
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

    /// 과속 카메라 단계가 이어지는 동안의 시간 (카드가 나오는 데 씀, v1.0.25)
    static func cameraTime(_ t: Double) -> Double? {
        var (k, u) = locate(t)
        var i = FaceInput()
        steps[k].make(&i)
        guard i.camera else { return nil }
        // 앞 단계도 카메라면 그만큼 더함 (카드가 단계마다 다시 나오지 않게)
        var n = 0
        while n < steps.count {
            let p = (k - 1 + steps.count) % steps.count
            var j = FaceInput()
            steps[p].make(&j)
            guard j.camera else { break }
            u += steps[p].dur; k = p; n += 1
        }
        return u
    }

    /// t초의 차 상태. 속도는 앞 단계 속도에서 바뀜(보통 평균 1.8m/s², v1.0.28), 깜빡이 때는 핸들을 살짝 돌림, 커브 단계는 그 각도로
    static func input(at t: Double) -> FaceInput {
        let (k, u) = locate(t)
        var i = FaceInput()
        i.connected = true; i.belt = true
        let st = steps[k]
        st.make(&i)
        if i.music { i.demoBPM = 116 }      // v1.0.29: 음악 단계는 마이크 대신 꾸민 박자
        let prev = steps[(k - 1 + steps.count) % steps.count].kmh
        let ramp = st.ramp ?? min(st.dur * 0.85, max(2.5, abs(st.kmh - prev) / 3.6 / 1.8))
        let e = min(1, u / ramp)
        i.kmh = prev + (st.kmh - prev) * e * e * (3 - 2 * e)
        if let a = st.steer {
            // 커브: 들어가며 돌리고 나오며 풂
            i.steer = a * sin(min(1, u / st.dur) * .pi)
        } else {
            // 평소 살짝 흔들리는 핸들은 빠를수록 작게 (고속에서 10도면 실제보다 훨씬 센 커브라 관성이 과해짐)
            i.steer = i.turn != 0 ? -Double(i.turn) * 45 * min(1, 30 / max(1, i.kmh)) * sin(min(1, u / 2.5) * .pi) : 10 * min(1, 35 / max(1, i.kmh)) * sin(t * 0.35)
        }
        return i
    }
}

struct FaceDrive: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.standard.rawValue
    @State private var start = Date()
    @State private var offset = 0.0                // 단계를 건너뛴 만큼 더한 시간
    @State private var director = FaceDirector()   // 실제 화면과 따로
    @State private var drop = DropEngine()

    var body: some View {
        let theme = FaceTheme(rawValue: themeID) ?? .standard
        let dir = director, de = drop, t0 = start, off = offset
        let n = DriveScript.steps.count
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Palette.bg
                TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
                    Canvas { ctx, size in
                        let t = tl.date.timeIntervalSince(t0) + off
                        var inp = DriveScript.input(at: t)
                        // 과속 카메라 단계: 실제 화면처럼 왼쪽에 카드가 나오고 캐릭터는 그 오른쪽 공간만 씀 (v1.0.25)
                        let camT = DriveScript.cameraTime(t)
                        let card = FaceDrive.cardRect(size, lead: g.safeAreaInsets.leading)
                        if camT != nil { inp.leftInset = card.maxX }
                        let k = DriveScript.locate(t).k
                        dir.pace = theme.pace
                        let f = dir.frame(tl.date, inp)
                        theme.draw(ctx, size: size, f: f, now: tl.date.timeIntervalSinceReferenceDate, drop: de)
                        if let ct = camT { FaceDrive.drawCard(ctx, card, inp, ct) }
                        let gear = inp.gear.isEmpty ? "-" : inp.gear
                        ctx.draw(Text("\(k + 1)/\(n)  \(DriveScript.steps[k].name)").font(.system(size: 16, weight: .bold)).foregroundColor(.white.opacity(0.9)),
                                 at: CGPoint(x: 20, y: 12), anchor: .topLeading)
                        ctx.draw(Text("\(gear)  \(Int(inp.kmh.rounded()))km/h   ·   \(f.label)").font(.system(size: 12)).foregroundColor(.white.opacity(0.6)),
                                 at: CGPoint(x: 20, y: 36), anchor: .topLeading)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                // v1.0.28: '연결 끊김' 단계에서는 톡 치면 반응 (실제 화면과 같음)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in de.poke(v.location) })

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

    /// 가짜 과속 카드 자리: 실제 화면과 같은 너비·높이, 왼쪽 안전 영역 옆 (MainView leftOpen)
    static func cardRect(_ size: CGSize, lead: CGFloat) -> CGRect {
        let h: CGFloat = 222
        return CGRect(x: max(lead, 44) + 8, y: (size.height - h) / 2 + 4, width: CameraCard.width, height: h)
    }

    /// 가짜 과속 카드 (제한 80, 지금 속도, 카메라까지 남은 거리). 들어올 때 0.35초 동안 왼쪽에서 밀려 나옴
    static func drawCard(_ ctx: GraphicsContext, _ r0: CGRect, _ i: FaceInput, _ ct: Double) {
        let k = min(1, ct / 0.35)
        let e = k * k * (3 - 2 * k)
        let r = r0.offsetBy(dx: -(r0.maxX + 10) * CGFloat(1 - e), dy: 0)
        let box = Path(roundedRect: r, cornerRadius: 18)
        ctx.fill(box, with: .color(Palette.card))
        ctx.stroke(box, with: .color(Palette.line), lineWidth: 1)
        let cx = r.midX
        let sign = CGRect(x: cx - 28, y: r.minY + 16, width: 56, height: 56)
        ctx.fill(Path(ellipseIn: sign), with: .color(.white))
        ctx.stroke(Path(ellipseIn: sign.insetBy(dx: 3.5, dy: 3.5)), with: .color(Palette.red), lineWidth: 7)
        ctx.draw(Text("80").font(.system(size: 22, weight: .heavy)).foregroundColor(.black), at: CGPoint(x: cx, y: sign.midY))
        ctx.draw(Text("현재").font(.system(size: 11)).foregroundColor(Palette.sub), at: CGPoint(x: cx, y: r.minY + 92))
        ctx.draw(Text("\(Int(i.kmh.rounded()))").font(.system(size: 30, weight: .bold)).foregroundColor(i.speeding ? Palette.red : .white),
                 at: CGPoint(x: cx, y: r.minY + 118))
        ctx.draw(Text("km/h").font(.system(size: 11)).foregroundColor(Palette.sub), at: CGPoint(x: cx, y: r.minY + 141))
        ctx.draw(Text("카메라까지").font(.system(size: 11)).foregroundColor(Palette.sub), at: CGPoint(x: cx, y: r.minY + 168))
        ctx.draw(Text("\(max(20, 500 - Int(ct * 22)))m").font(.system(size: 20, weight: .semibold)).foregroundColor(.white),
                 at: CGPoint(x: cx, y: r.minY + 192))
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
