import SwiftUI

// 왕눈이 요소·상황 미리보기 (v1.0.22) — 설정 → '왕눈이 요소·상황 미리보기'
// 차 연결 없이 실제 화면 크기로 봄. 이름·묶음은 docs/face.md와 같음
//   요소: 감정·방향·아이템·배경·테두리를 하나씩 ('다른 동작' 단추로 같은 묶음의 다른 동작)
//   상황: 차 상태를 꾸며 실제 화면과 같은 고르기·겹치기로 틀어 봄 ('다시 고르기'로 무작위 다시)

/// 요소 하나를 그릴 재료
struct FacePart {
    var clip: Clip
    var look: Clip? = nil       // 방향 보기 (감정 동작 위에 겹침)
    var items: FX = []
    var glows = Glows()
    var bg = Backdrop()
    var lookDir: Dir? = nil     // 방향 보기의 방향 (물방울이 씀, v1.0.23)
}

/// 미리보기 목록 한 칸
struct FacePreviewItem {
    let group: String
    let name: String
    let variants: [String]          // 같은 묶음의 다른 동작 이름 (비면 하나뿐)
    let part: ((Int) -> FacePart)?  // 요소
    let scene: FaceInput?           // 상황 (실제 고르기)
}

enum FaceCatalog {
    private static let calm = FaceLibrary.calm[0]   // 편안히 앞 (방향·아이템·배경·테두리를 볼 때 바탕)

    private static func input(_ gear: String, _ kmh: Double, _ set: (inout FaceInput) -> Void = { _ in }) -> FaceInput {
        var i = FaceInput()
        i.connected = true; i.gear = gear; i.kmh = kmh; i.belt = true
        set(&i)
        return i
    }

    /// 상황: 이름과 꾸민 차 상태
    static let scenes: [(String, FaceInput)] = [
        ("FSD 주행", input("D", 70) { $0.fsd = true; $0.music = true }),
        ("FSD + 왼쪽 사각 + 오른쪽 깜빡이", input("D", 70) { $0.fsd = true; $0.blind = -1; $0.turn = 1 }),
        ("FSD + 왼쪽 깜빡이 + 왼쪽 사각", input("D", 70) { $0.fsd = true; $0.turn = -1; $0.blind = -1 }),
        ("FSD + 양쪽 사각", input("D", 70) { $0.fsd = true; $0.blind = 2 }),
        ("FSD 고속 (120km/h)", input("D", 120) { $0.fsd = true }),
        ("직접 운전", input("D", 60) { $0.music = true }),
        ("직접 운전 + 오른쪽 깜빡이", input("D", 40) { $0.turn = 1 }),
        ("신호 대기", input("D", 0)),
        ("과속 카메라 앞", input("D", 75) { $0.camera = true }),
        ("과속 조금", input("D", 85) { $0.camera = true; $0.speeding = true; $0.over = 5 }),
        ("과속 많이", input("D", 100) { $0.camera = true; $0.speeding = true; $0.over = 20 }),
        ("FSD + 과속 카메라 + 오른쪽 사각지대", input("D", 79) { $0.fsd = true; $0.camera = true; $0.blind = 1 }),
        ("FSD + 과속 조금 + 왼쪽 깜빡이", input("D", 86) { $0.fsd = true; $0.camera = true; $0.speeding = true; $0.over = 6; $0.turn = -1 }),
        ("비상등", input("D", 40) { $0.hazard = true }),
        ("전방 주시 경고", input("D", 80) { $0.fsd = true; $0.attention = true }),
        ("벨트 풂", input("D", 50) { $0.belt = false }),
        ("후진", input("R", 4)),
        ("FSD 자동주차 후진", input("R", 3) { $0.fsd = true }),
        ("FSD + 왼쪽 사각 + 오른쪽 깜빡이 + 전방 주시", input("D", 70) { $0.fsd = true; $0.blind = -1; $0.turn = 1; $0.attention = true }),
        ("중립", input("N", 0)),
        ("운전석 창문 열고 달리기", input("D", 50) { $0.winL = true }),
        ("운전석 문 열림", input("P", 0) { $0.door = 1 }),
        ("조수석 문 + 트렁크", input("P", 0) { $0.door = 2 | 32 }),
        ("충전 중", input("P", 0) { $0.charging = true }),
        ("주차", input("P", 0) { $0.music = true }),
        ("잠듦", input("P", 0) { $0.locked = true }),
        ("연결 없음", FaceInput()),
    ]

    /// 물방울만: 관성·비·밤·충전 채우기·인사·집 (v1.0.28, docs/droplet.md 0-2장)
    static let dropScenes: [(String, FaceInput)] = [
        ("관성: 가속·제동·커브 되풀이", input("D", 50) { $0.demoMotion = true; $0.music = true }),
        ("관성 + 왼쪽 사각지대 (쏠려도 왼쪽을 봄)", input("D", 50) { $0.demoMotion = true; $0.blind = -1 }),
        ("관성 + FSD + 오른쪽 깜빡이", input("D", 50) { $0.demoMotion = true; $0.fsd = true; $0.turn = 1 }),
        ("비 (FSD)", input("D", 60) { $0.fsd = true; $0.rain = 0.8 }),
        ("밤 (FSD, 어둡고 은은하게)", input("D", 60) { $0.fsd = true; $0.night = 1 }),
        ("비 오는 밤 + 오른쪽 깜빡이", input("D", 50) { $0.rain = 0.7; $0.night = 1; $0.turn = 1 }),
        ("충전: 물이 차오름 (배터리 64%)", input("P", 0) { $0.charging = true; $0.battery = 64 }),
        ("탈 때 인사 (7초마다)", input("P", 0) { $0.demoGreet = 1 }),
        ("내릴 때 마무리 (7초마다, 운전석 문)", input("P", 0) { $0.door = 1; $0.demoGreet = 2 }),
        ("연결 없음 (집: 톡 치기·기울이기·소리)", FaceInput()),
        ("음악 리듬 (FSD, 차: 꾸민 박자 116)", input("D", 70) { $0.fsd = true; $0.music = true; $0.demoBPM = 116 }),
        ("음악 리듬 + 왼쪽 사각지대 (경고가 먼저, 음악은 작게)", input("D", 70) { $0.fsd = true; $0.music = true; $0.demoBPM = 116; $0.blind = -1 }),
        ("음악 리듬 + 오른쪽 깜빡이 (방향 볼 때 좌우는 작게)", input("D", 45) { $0.music = true; $0.demoBPM = 104; $0.turn = 1 }),
        ("음악 리듬 (집: 마디마다 색, 꾸민 박자 124)", { var i = FaceInput(); i.music = true; i.demoBPM = 124; return i }()),
    ]

    /// 관성 미리보기: 속도 25~75km/h를 8초, 핸들 좌우 35도를 11초마다 오감 (가속·제동·커브가 겹쳐 나옴)
    static func animate(_ i: FaceInput, _ t: Double) -> FaceInput {
        var j = i
        if j.music && j.demoBPM == 0 { j.demoBPM = 116 }      // v1.0.29: 음악 상황은 꾸민 박자 (물방울만 씀)
        guard i.demoMotion else { return j }
        j.kmh = 50 + 25 * sin(t * 2 * .pi / 8)
        j.steer = 35 * sin(t * 2 * .pi / 11 + 1)
        return j
    }

    /// 테마마다 목록 (v1.0.23: 물방울은 안 어울리는 아이템을 빼고 물방울 이름으로)
    static func list(_ t: FaceTheme) -> [FacePreviewItem] { t == .droplet ? dropItems : items }
    static let items: [FacePreviewItem] = build(drop: false)
    static let dropItems: [FacePreviewItem] = build(drop: true)

    private static func build(drop: Bool) -> [FacePreviewItem] {
        var a: [FacePreviewItem] = []
        func el(_ g: String, _ n: String, _ part: FacePart) {
            a.append(FacePreviewItem(group: g, name: n, variants: [], part: { _ in part }, scene: nil))
        }
        // 1) 감정: 감정 하나에 동작 여럿
        for e in Emotion.allCases {
            let list = FaceLibrary.emotion(e)
            a.append(FacePreviewItem(group: "감정", name: e.rawValue, variants: list.map { $0.name },
                                     part: { v in FacePart(clip: list[v % list.count]) }, scene: nil))
        }
        // 2) 방향: 편안한 얼굴 위에 보기 동작을 겹침 (실제와 같음)
        for d in Dir.allCases {
            let list = FaceLibrary.look(d)
            var gl = Glows()
            switch d {
            case .up: gl.add(.top, .yellow, 2)
            case .down: gl.add(.bottom, .yellow, 2)
            case .left: gl.add(.left, .yellow, 2)
            case .right: gl.add(.right, .yellow, 2)
            }
            let glows = gl
            a.append(FacePreviewItem(group: "방향", name: d.name + " 보기", variants: list.map { $0.name },
                                     part: { v in FacePart(clip: calm, look: list[v % list.count], glows: glows, lookDir: d) }, scene: nil))
        }
        // 3) 아이템
        for (n, fx) in FaceLibrary.items {
            if drop {
                if let dn = DropLibrary.itemName(fx) { el("아이템", dn, FacePart(clip: calm, items: fx)) }
            } else {
                el("아이템", n, FacePart(clip: calm, items: fx))
            }
        }
        // 4) 배경
        let speeds = ["11~30", "31~50", "51~70", "71~90", "91~110", "110 넘음"]
        for s in 1...6 { var b = Backdrop(); b.step = s; el("배경", "바람 \(s)단계 (\(speeds[s - 1])km/h)", FacePart(clip: calm, bg: b)) }
        var wl = Backdrop(); wl.windL = true
        el("배경", "왼쪽에서 바람 (운전석 쪽 문·창문)", FacePart(clip: calm, bg: wl))
        var wr = Backdrop(); wr.windR = true
        el("배경", "오른쪽에서 바람 (조수석 쪽 문·창문)", FacePart(clip: calm, bg: wr))
        var st = Backdrop(); st.stars = true
        el("배경", "별 (잠듦)", FacePart(clip: FaceLibrary.asleep[0], bg: st))
        // 5) 테두리: 깜빡임 3단계와 겹침
        func border(_ n: String, _ set: (inout Glows) -> Void) { var g = Glows(); set(&g); el("테두리", n, FacePart(clip: calm, glows: g)) }
        border("1단계 느리게: FSD 파랑") { $0.add(.all, .blue, 1) }
        border("1단계 느리게: 충전 초록") { $0.add(.all, .green, 1) }
        border("2단계 보통: 깜빡이 노랑 (오른쪽)") { $0.add(.right, .yellow, 2) }
        border("2단계 보통: 과속 조금 빨강") { $0.add(.all, .red, 2) }
        border("3단계 빠르게: 과속 많이·비상등") { $0.add(.all, .red, 3) }
        border("겹침: FSD + 왼쪽 사각 + 오른쪽 깜빡이") { $0.add(.all, .blue, 1); $0.add(.left, .red, 2); $0.add(.right, .yellow, 2) }
        border("겹침: FSD + 왼쪽 깜빡이 쪽 사각") { $0.add(.all, .blue, 1); $0.add(.left, .yellow, 2); $0.add(.left, .red, 3) }
        border("겹침: 후진 + 운전석 문") { $0.add(.bottom, .red, 1); $0.add(.left, .yellow, 1) }
        // 6) 상황: 실제처럼 섞어서
        for (n, i) in scenes { a.append(FacePreviewItem(group: "상황", name: n, variants: [], part: nil, scene: i)) }
        if drop { for (n, i) in dropScenes { a.append(FacePreviewItem(group: "물방울 새 효과", name: n, variants: [], part: nil, scene: i)) } }
        return a
    }
}

struct FacePreview: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.standard.rawValue
    @State private var index = 0
    @State private var variant = 0
    @State private var start = Date()
    @State private var showList = false
    @State private var director = FaceDirector()   // 상황 미리보기 전용 (실제 화면과 따로)
    @State private var drop = DropEngine()         // 물방울 미리보기 전용 (v1.0.23)

    private var items: [FacePreviewItem] { FaceCatalog.list(FaceTheme(rawValue: themeID) ?? .standard) }

    var body: some View {
        let item = items[index]
        let v = item.variants.isEmpty ? 0 : variant % item.variants.count
        let theme = FaceTheme(rawValue: themeID) ?? .standard
        let dir = director
        let de = drop
        let t0 = start
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Palette.bg
                TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
                    Canvas { ctx, size in
                        let now = tl.date.timeIntervalSinceReferenceDate
                        var f = FaceDirector.Frame()
                        dir.pace = theme.pace
                        // 과속 카메라 상황: 실제 화면처럼 왼쪽에 카드를 띄우고 캐릭터는 그 오른쪽 공간만 씀 (v1.0.25)
                        let card = FaceDrive.cardRect(size, lead: g.safeAreaInsets.leading)
                        if var sc = item.scene {
                            if sc.camera { sc.leftInset = card.maxX }
                            sc = FaceCatalog.animate(sc, tl.date.timeIntervalSince(t0))
                            f = dir.frame(tl.date, sc)
                        } else if let make = item.part {
                            f = FacePreview.frame(make(v), tl.date.timeIntervalSince(t0))
                        }
                        theme.draw(ctx, size: size, f: f, now: now, drop: de)
                        if let sc = item.scene, sc.camera { FaceDrive.drawCard(ctx, card, sc, tl.date.timeIntervalSince(t0)) }
                        if item.scene != nil {
                            // 지금 고른 것: 상황 · 감정 · 동작 · 방향
                            ctx.draw(Text(f.label).font(.system(size: 13)).foregroundColor(Color.white.opacity(0.75)),
                                     at: CGPoint(x: 20, y: 58), anchor: .topLeading)
                        }
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                // v1.0.28: 물방울 '연결 없음'에서는 톡 치면 반응 (실제 화면과 같음)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in de.poke(v.location) })

                // 위: 묶음·이름, 닫기
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name + (item.variants.isEmpty ? "" : " · " + item.variants[v])).font(.system(size: 18, weight: .bold))
                        Text(item.group + (item.variants.count > 1 ? "  \(v + 1)/\(item.variants.count)" : "") + "   \(index + 1)/\(items.count)")
                            .font(.system(size: 13)).foregroundStyle(Palette.sub)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .bold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("닫기")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20).padding(.top, 10)

                // 아래: 앞·뒤, 다른 동작(또는 다시 고르기), 목록
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        bar("chevron.left", "이전") { go(-1) }
                        bar("arrow.counterclockwise", "처음부터") { restart() }
                        if item.scene != nil {
                            bar("shuffle", "다시 고르기") { restart() }
                        } else if item.variants.count > 1 {
                            bar("arrow.triangle.2.circlepath", "다른 동작") { variant = (v + 1) % item.variants.count; start = Date() }
                        }
                        bar("list.bullet", "목록") { showList = true }
                        bar("chevron.right", "다음") { go(1) }
                    }
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                }

                if showList { list(g.size) }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        // 좌우로 밀어도 앞·뒤로 넘어감
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            guard !showList, abs(v.translation.width) > 60, abs(v.translation.width) > abs(v.translation.height) else { return }
            go(v.translation.width < 0 ? 1 : -1)
        })
    }

    /// 요소 한 장면: 감정 동작 + (방향 보기) + 아이템 + 테두리 + 배경
    static func frame(_ part: FacePart, _ t: Double) -> FaceDirector.Frame {
        let c = part.clip
        // 한 번만 하는 반응은 끝나고 1.2초 쉬었다 다시
        let ct = c.loop ? t : t.truncatingRemainder(dividingBy: c.length + 1.2)
        var f = FaceDirector.Frame()
        f.pose = c.pose(ct)
        if let L = part.look { f.pose = f.pose.blend(look: L.pose(t), 1) }
        // 물방울용: 동작 이름과 방향 (v1.0.23)
        f.act = c.name
        if let L = part.look, let d = part.lookDir { f.look = d; f.lookAct = L.name; f.lookW = 1 }
        f.marks = c.fx
        f.items = part.items
        f.blink = blink(t, c.blink)
        f.glows = part.glows
        f.bg = part.bg
        f.speed = Double(part.bg.step) / 6
        f.flow = t * (0.25 + 2.1 * f.speed)
        return f
    }

    /// 미리보기용 깜빡임: 4초마다 한 번 (실제 화면은 2.2~5.5초 사이 무작위)
    static func blink(_ t: Double, _ on: Bool) -> CGFloat {
        guard on else { return 0 }
        let d = (t + 1.5).truncatingRemainder(dividingBy: 4)
        return d < 0.17 ? CGFloat(sin(.pi * d / 0.17)) : 0
    }

    private func go(_ d: Int) {
        index = (index + d + items.count) % items.count
        variant = 0
        restart()
    }

    private func restart() {
        start = Date()
        director = FaceDirector()
        drop = DropEngine()
    }

    private func bar(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(width: 52, height: 44)
                .background(Capsule().fill(Color.white.opacity(0.10)))
                .contentShape(Capsule())
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .accessibilityLabel(label)
    }

    private func list(_ size: CGSize) -> some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.4).onTapGesture { showList = false }
            ScrollViewReader { sp in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items.indices, id: \.self) { i in
                            if i == 0 || items[i - 1].group != items[i].group {
                                Text(items[i].group).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sub)
                                    .padding(.top, i == 0 ? 0 : 12).padding(.bottom, 4)
                            }
                            Button {
                                index = i; variant = 0; restart(); showList = false
                            } label: {
                                Text(items[i].name + (items[i].variants.count > 1 ? " (\(items[i].variants.count))" : ""))
                                    .font(.system(size: 15, weight: i == index ? .bold : .regular))
                                    .foregroundStyle(i == index ? Palette.blue : .white)
                                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .id(i)
                        }
                    }
                    .padding(16)
                }
                .onAppear { sp.scrollTo(index, anchor: .center) }
            }
            .frame(width: min(320, size.width * 0.4), height: size.height)
            .background(Palette.card)
        }
    }
}
