import SwiftUI

// 왕눈이 동작 미리보기 (v1.0.10) — 설정 → '왕눈이 동작 미리보기'
// 차 연결 없이 모든 동작(v1.0.14 95개)을 실제 왕눈이 화면 크기 그대로 하나씩 틀어 봄. 번호·이름은 docs/face.md 3장과 같음

/// 미리보기 목록 한 칸
struct FacePreviewItem {
    let group: String
    let mood: (Bool) -> Mood // 속도선·상황 표시를 실제처럼 그리려고 (v1.0.14: 왼쪽·오른쪽에 따라 다름, true = 오른쪽)
    let directional: Bool    // 왼쪽·오른쪽이 따로 있는 동작 (깜빡이·사각지대·문)
    let make: (Bool) -> Clip // true = 오른쪽
}

enum FaceCatalog {
    /// face.md 3장 순서 그대로 (1번부터)
    static let items: [FacePreviewItem] = {
        var a: [FacePreviewItem] = []
        func add(_ g: String, _ m: Mood, _ list: [Clip]) {
            for i in list.indices { a.append(FacePreviewItem(group: g, mood: { _ in m }, directional: false) { _ in list[i] }) }
        }
        func addSide(_ g: String, _ m: @escaping (Int) -> Mood, _ list: @escaping (Int) -> [Clip], count: Int) {
            for i in 0..<count { a.append(FacePreviewItem(group: g, mood: { r in m(r ? 1 : -1) }, directional: true) { r in list(r ? 1 : -1)[i] }) }
        }
        add("FSD 주행", .fsd, FaceLibrary.fsd)
        add("직접 운전", .drive, FaceLibrary.drive)
        add("신호 대기", .waiting, FaceLibrary.waiting)
        addSide("깜빡이", { .turn($0) }, FaceLibrary.turn, count: 3)
        addSide("사각지대 한쪽", { .blind($0) }, FaceLibrary.blind, count: 3)
        add("사각지대 양쪽", .blind(0), FaceLibrary.blind(0))
        addSide("사각지대 쪽 깜빡이", { .blindTurn($0) }, FaceLibrary.blindTurn, count: 2)
        add("비상등", .hazard, FaceLibrary.hazard)
        add("후진", .reverse, FaceLibrary.reverse)
        add("중립", .neutral, FaceLibrary.neutral)
        add("주차", .parked, FaceLibrary.parked)
        // 문은 왼쪽 = 운전석 문, 오른쪽 = 조수석 문으로 봄 (mask 1, 2)
        addSide("문 열림", { .door($0 < 0 ? 1 : 2) }, { FaceLibrary.door($0 < 0 ? 1 : 2) }, count: 3)
        add("잠듦", .asleep, FaceLibrary.asleep)
        add("연결 없음", .lost, FaceLibrary.lost)
        add("과속 카메라 앞", .camera, FaceLibrary.camera)
        add("과속 조금", .speeding(false), FaceLibrary.speedingMild)
        add("과속 많이", .speeding(true), FaceLibrary.speedingStrong)
        add("벨트 풂", .belt, FaceLibrary.belt)
        add("반응: 출발", .parked, FaceLibrary.depart)
        add("반응: FSD 켬", .fsd, FaceLibrary.fsdOn)
        add("반응: FSD 끔", .drive, FaceLibrary.fsdOff)
        add("반응: 안도", .drive, FaceLibrary.relief)
        add("반응: 눈부심", .drive, FaceLibrary.dazzle)
        // v1.0.11에 더함 (81번부터)
        add("전방 주시 경고", .attention, FaceLibrary.attention)
        add("충전 중", .charging, FaceLibrary.charging)
        add("반응: 충전 시작", .charging, FaceLibrary.chargeOn)
        add("반응: 충전 끝", .parked, FaceLibrary.chargeOff)
        add("과속 카메라 앞 (카드 안 봄)", .camera, FaceLibrary.cameraMore)
        add("과속 조금 (카드 안 봄)", .speeding(false), FaceLibrary.speedingMildMore)
        // v1.0.14에 더함 (93번부터): 문이 양쪽 다 열림 — 왼쪽 버튼 = 앞문 둘, 오른쪽 버튼 = 네 문 + 트렁크
        addSide("문 양쪽 열림", { .door($0 < 0 ? 3 : 47) }, { FaceLibrary.door($0 < 0 ? 3 : 47) }, count: 3)
        return a
    }()
}

struct FacePreview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var right = false
    @State private var start = Date()
    @State private var showList = false
    @State private var lines = true        // 달리는 상황이면 속도선 (60km/h로 봄)

    private var items: [FacePreviewItem] { FaceCatalog.items }

    var body: some View {
        let item = items[index]
        let clip = item.make(right)
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Palette.bg
                TimelineView(.animation(minimumInterval: 1.0 / 45)) { tl in
                    Canvas { ctx, size in
                        let t = tl.date.timeIntervalSince(start)
                        // 한 번만 하는 반응은 끝나고 1.2초 쉬었다 다시
                        let ct = clip.loop ? t : t.truncatingRemainder(dividingBy: clip.length + 1.2)
                        let f = FaceDirector.Frame(pose: clip.pose(ct), clip: clip, t: ct,
                                                   blink: blink(t, clip.blink), mood: item.mood(right), inset: 0)
                        FaceDraw.draw(ctx, size: size, f: f, kmh: lines ? 60 : 0, now: tl.date.timeIntervalSinceReferenceDate)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)

                // 위: 번호·이름, 닫기
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(index + 1). \(clip.name)").font(.system(size: 18, weight: .bold))
                        Text(item.group + (item.directional ? (right ? " · 오른쪽" : " · 왼쪽") : "") + "  \(index + 1)/\(items.count)")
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

                // 아래: 앞·뒤, 좌우, 속도선, 목록
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        bar("chevron.left", "이전") { go(-1) }
                        bar("arrow.counterclockwise", "처음부터") { start = Date() }
                        if item.directional {
                            bar("arrow.left.arrow.right", right ? "왼쪽으로" : "오른쪽으로") { right.toggle(); start = Date() }
                        }
                        bar(lines ? "wind" : "wind.slash", lines ? "속도선 끄기" : "속도선 켜기") { lines.toggle() }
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

    private func go(_ d: Int) {
        index = (index + d + items.count) % items.count
        start = Date()
    }

    /// 미리보기용 깜빡임: 4초마다 한 번 (실제 화면은 2.2~5.5초 사이 무작위)
    private func blink(_ t: Double, _ on: Bool) -> CGFloat {
        guard on else { return 0 }
        let d = (t + 1.5).truncatingRemainder(dividingBy: 4)
        return d < 0.17 ? CGFloat(sin(.pi * d / 0.17)) : 0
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
                                index = i; start = Date(); showList = false
                            } label: {
                                Text("\(i + 1). \(items[i].make(false).name)")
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
