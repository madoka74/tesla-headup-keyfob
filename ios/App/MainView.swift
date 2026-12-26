import SwiftUI

// MARK: 배치 계산 (세로: 위 차·아래 자켓 / 가로: 넓게 늘린 차 가운데 자켓)

/// 모든 테마가 같은 자리를 씀 (테마는 꾸밈만 다름). 기준:
/// - 세로: 다이내믹 아일랜드 아래 안전 영역 안에서 [아이콘 줄] · [차(위·아래 버튼 포함)] · [자켓] 사이와 아래 끝을 같은 간격으로
/// - 가로: 차(위·아래 버튼 포함)를 화면 위아래 가운데에, 위·아래 여백 같게
/// - 공기압 상자는 접힌 카드 탭(화면 끝 6pt) 안쪽으로, 문 화살표와 겹치지 않는 높이에
struct ClusterLayout {
    let land: Bool
    let W: CGFloat, H: CGFloat
    let body: CGRect
    let album: CGRect
    let bt: CGPoint
    let tita: CGPoint       // TITA 신호 아이콘 (블루투스 왼쪽)
    let gear: CGPoint
    let flag: CGPoint       // 시험용 '표시' 버튼 (TITA 아이콘 왼쪽)
    let temp: CGRect        // 실내·실외 온도: 아이콘 줄 반대편 (블루투스·설정과 좌우 대칭)
    let leftClosed: CGRect
    private let leftX: CGFloat, leftTop: CGFloat?   // 열린 왼쪽 카드: x, 세로일 때 위쪽(가로는 가운데 맞춤)
    let rightClosed: CGRect, rightOpen: CGRect
    private var bottomInset: CGFloat = 0

    static let peek: CGFloat = 6        // 접힌 카드가 화면 가장자리에 보이는 폭
    static let edge: CGFloat = 14       // 화면 끝에서 내용까지 최소 여백
    static let pillH: CGFloat = 44      // 프렁크·트렁크 버튼 높이 (차 위·아래 끝에 반쯤 걸침)
    static let iconRow: CGFloat = 44    // 블루투스·설정 아이콘 줄
    static let iconGap: CGFloat = 40    // 설정·블루투스·TITA·표시 아이콘 가운데끼리 같은 간격 (v1.0.13)

    init(W: CGFloat, H: CGFloat, ins: EdgeInsets) {
        self.W = W; self.H = H
        land = W > H
        let peek = Self.peek
        if !land {
            let top = ins.top, bottom = H - ins.bottom
            var size = min(W - 28, 420)                  // 자켓
            let gap: CGFloat = 22                        // 아이콘 줄↔차, 차↔자켓, 자켓↔아래 끝
            var bh = bottom - top - Self.iconRow - Self.pillH - size - gap * 3
            if bh < 230 { size -= 230 - bh; bh = 230 }   // 작은 화면: 자켓을 줄여 차 높이 확보
            let side = (W * 0.23).rounded()
            let bodyTop = top + Self.iconRow + gap + Self.pillH / 2
            body = CGRect(x: side, y: bodyTop, width: W - side * 2, height: bh)
            album = CGRect(x: (W - size) / 2, y: body.maxY + Self.pillH / 2 + gap, width: size, height: size)
            let iconY = top + Self.iconRow / 2
            gear = CGPoint(x: W - 34, y: iconY)
            bt = CGPoint(x: gear.x - Self.iconGap, y: iconY)
            tita = CGPoint(x: gear.x - Self.iconGap * 2, y: iconY)
            flag = CGPoint(x: gear.x - Self.iconGap * 3, y: iconY)
            temp = CGRect(x: 12, y: iconY - 22, width: 96, height: 44)
            // 좌우 카드는 가로와 같은 모양·크기, 위쪽에만 배치
            let cardTop = top + 8
            leftClosed = CGRect(x: peek - 112, y: cardTop, width: 112, height: 140)
            leftX = 12; leftTop = cardTop
            rightClosed = CGRect(x: W - peek, y: cardTop, width: 112, height: 140)
            rightOpen = CGRect(x: W - 12 - 330, y: top + 4, width: 330, height: min(370, H - ins.top - ins.bottom - 8))
        } else {
            let m: CGFloat = 14                          // 위·아래 같은 여백 (버튼 끝 기준)
            let bh = H - 2 * m - Self.pillH
            // 좌우: 공기압 칸(바퀴 11 + 6 + 상자 104)이 안전 영역 안(끝에서 8 이상, 화면 끝 14 이상)에 들어오게 차 폭을 맞춤
            let sideIn = max(ins.leading, ins.trailing, Self.edge - 8) + 8
            let bwMax = W - 2 * (sideIn + 17 + 104)
            let a = min(bh - 60, bwMax - 120)            // 자켓: 차 안에 문 자리(좌우 60) 남김
            let bw = min(a + 230, bwMax)
            body = CGRect(x: (W - bw) / 2, y: m + Self.pillH / 2, width: bw, height: bh)
            album = CGRect(x: (W - a) / 2, y: body.minY + 30, width: a, height: a)
            gear = CGPoint(x: W - ins.trailing - 22, y: 22)
            bt = CGPoint(x: gear.x - Self.iconGap, y: 22)
            tita = CGPoint(x: gear.x - Self.iconGap * 2, y: 22)
            flag = CGPoint(x: gear.x - Self.iconGap * 3, y: 22)
            temp = CGRect(x: ins.leading + 2, y: 0, width: 96, height: 44)
            let mid = H / 2
            leftClosed = CGRect(x: peek - 112, y: mid - 70, width: 112, height: 140)   // 화면 끝에서 살짝
            leftX = ins.leading + 8; leftTop = nil                                       // 다이내믹 아일랜드 오른쪽
            bottomInset = ins.bottom
            rightClosed = CGRect(x: W - peek, y: mid - 70, width: 112, height: 140)
            let rh = min(370, H - ins.bottom - 20)
            rightOpen = CGRect(x: W - ins.trailing - 8 - 330, y: 10, width: 330, height: rh)
        }
    }

    /// 열린 과속 카드 자리 (높이는 내용에 맞춤)
    func leftOpen(height h: CGFloat) -> CGRect {
        CGRect(x: leftX, y: leftTop ?? ((H - bottomInset - h) / 2 + 4), width: CameraCard.width, height: h)
    }

    // 바퀴·공기압: 앞(0.17)·뒤(0.83) 높이 중심
    var wheelCY: [CGFloat] { [body.minY + body.height * 0.17, body.minY + body.height * 0.83] }
    var wheelH: CGFloat { (body.height * 0.15).rounded() }
    var wheelY: [CGFloat] { wheelCY.map { $0 - wheelH / 2 } }
    /// 공기압 상자 크기 (세로: 차 옆 좁은 칸, 가로: 넓은 칸)
    var tireSize: CGSize { land ? CGSize(width: 104, height: 82) : CGSize(width: 58, height: 60) }
    /// 공기압 상자 가운데: 바퀴 바깥쪽 (0 앞왼 1 앞오 2 뒤왼 3 뒤오)
    func tireCenter(_ i: Int) -> CGPoint {
        let left = i % 2 == 0
        let off: CGFloat = 17 + tireSize.width / 2      // 바퀴(몸통 밖 11pt) + 6pt 띄움
        return CGPoint(x: left ? body.minX - off : body.maxX + off, y: wheelCY[i / 2])
    }
    var doorH: CGFloat { body.height * 0.17 }
    /// 문 위쪽 끝(경첩) 위치: 0 운전석 1 조수석 2 뒤 왼쪽 3 뒤 오른쪽
    func doorTop(_ i: Int) -> CGPoint {
        let y0 = body.minY + body.height * 0.32
        let y = (i < 2) ? y0 : y0 + doorH + 8
        let x = (i % 2 == 0) ? body.minX : body.maxX
        return CGPoint(x: x, y: y)
    }
    var pillW: CGFloat { land ? 168 : 140 }

    /// 차 안 가운데 세로 줄 버튼(음악·창문·캠핑) 자리 — 가로·세로 모두 늘 있음
    /// 가로: 자켓 자리 안 (재생 중엔 자켓이 덮음) / 세로: 차 몸통 안 (위·아래 버튼에 걸친 부분 제외)
    func cabinArea() -> (rect: CGRect, circle: Bool) {
        (HaloView.cabinCircle(self), true)
    }

    /// 지름과 가운데 점들 — 원 안이면 버튼 네 모서리가 원 안에 들어오는 가장 큰 크기
    static func cabinButtons(in r: CGRect, circle: Bool) -> (size: CGFloat, centers: [CGPoint]) {
        var d: CGFloat, gap: CGFloat
        if circle {
            gap = 6
            let rho = r.width / 2 - 2
            d = 64
            while d > 36 {
                let far = ((d / 2) * (d / 2) + (1.5 * d + gap) * (1.5 * d + gap)).squareRoot()
                if far <= rho { break }
                d -= 1
            }
        } else {
            gap = r.height > 230 ? 16 : 10        // 세로 차 몸통은 낮아 간격을 줄임
            d = min(64, (r.height - 2 * gap - 4) / 3)
        }
        let step = d + gap
        return (d, (-1...1).map { CGPoint(x: r.midX, y: r.midY + CGFloat($0) * step) })
    }
}

// MARK: 색

enum Palette {
    static let bg = Color(red: 0.043, green: 0.047, blue: 0.055)
    static let body = Color(red: 0.082, green: 0.090, blue: 0.106)
    static let line = Color(red: 0.19, green: 0.20, blue: 0.23)
    static let part = Color(red: 0.227, green: 0.247, blue: 0.278)
    static let pill = Color(red: 0.149, green: 0.165, blue: 0.192)
    static let blue = Color(red: 0.298, green: 0.553, blue: 1.0)
    static let amber = Color(red: 1.0, green: 0.71, blue: 0.28)
    static let sub = Color(red: 0.56, green: 0.58, blue: 0.61)
    static let red = Color(red: 1.0, green: 0.33, blue: 0.33)
    static let card = Color(red: 0.090, green: 0.098, blue: 0.114)
    static let live = Color(white: 0.80)          // 누를 수 있는 문
}

struct MainView: View {
    @EnvironmentObject var store: CarStore
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.standard.rawValue

    var body: some View {
        GeometryReader { g in
            let ins = g.safeAreaInsets
            let W = g.size.width + ins.leading + ins.trailing
            let H = g.size.height + ins.top + ins.bottom
            let L = ClusterLayout(W: W, H: H, ins: ins)
            let camOn = store.guide != .none
            let onRing = store.page == .ring
            let fromLeft = store.pageFromLeft
            // 들어오는 페이지는 fromLeft 쪽에서, 나가는 페이지는 반대쪽으로
            let slide = AnyTransition.asymmetric(insertion: .move(edge: fromLeft ? .leading : .trailing),
                                                 removal: .move(edge: fromLeft ? .trailing : .leading))
            // 과속 카드가 나와 있으면 얼굴을 그만큼 오른쪽으로
            let faceInset = camOn ? L.leftOpen(height: CameraCard.height(store.guide)).maxX : 0
            ZStack(alignment: .topLeading) {
                Palette.bg
                Group {
                    if onRing {
                        ringPage(L)
                            .frame(width: W, height: H)
                            .transition(slide)
                    } else {
                        facePage(L, inset: faceInset)
                            .frame(width: W, height: H)
                            .transition(slide)
                    }
                }

                // 왼쪽 카드: 앞쪽 과속 카메라가 있을 때만 필요한 만큼 나옴 (링·왕눈이 둘 다 늘)
                SideCard(closed: L.leftClosed, openRect: L.leftOpen(height: CameraCard.height(store.guide)), screenW: W,
                         open: camOn, fromRight: false, tab: onRing) {
                    CameraCard()
                }

                if onRing {
                    // 오른쪽 카드: 설정 (바깥을 누르면 닫힘)
                    if store.showSettings {
                        Color.black.opacity(0.001).onTapGesture { store.showSettings = false }
                    }
                    SideCard(closed: L.rightClosed, openRect: L.rightOpen, screenW: W, open: store.showSettings, fromRight: true) {
                        SettingsCard()
                    }
                    if store.speeding { SpeedingGlow().allowsHitTesting(false) }
                }
                if let n = store.missedToast {
                    MissedToast(n: n).position(x: W / 2, y: H / 2).allowsHitTesting(false)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .frame(width: W, height: H)
            .clipped()
            .offset(x: -ins.leading, y: -ins.top)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: camOn)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: store.showSettings)
            .animation(.easeInOut(duration: 0.4), value: store.mediaPlaying)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: store.missedToast)
            // 좌우로 밀면 왕눈이 ↔ 링 (어느 쪽으로 밀어도 넘어감, 끝 없음). 설정이 열려 있을 땐 안 함
            .simultaneousGesture(
                DragGesture(minimumDistance: 30).onEnded { v in
                    guard !store.showSettings else { return }
                    // v1.0.21: 화면 끝 44pt 안에서 시작한 밀기는 무시 (홈으로 가기·앱 전환 같은 시스템 밀기와 겹치지 않게)
                    let s = v.startLocation, edge: CGFloat = 44
                    guard s.x > edge, s.x < W - edge, s.y > edge, s.y < H - edge else { return }
                    let dx = v.translation.width, dy = v.translation.height
                    guard abs(dx) > 80, abs(dx) > abs(dy) * 2 else { return }
                    store.showPage(store.page == .ring ? .face : .ring, fromLeft: dx > 0, why: "밀어서")
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            )
        }
        .ignoresSafeArea(.keyboard)
        .background(Palette.bg.ignoresSafeArea())
    }

    /// 오른쪽 페이지: 링 화면 (v1.0.8까지의 링 테마 그대로)
    @ViewBuilder private func ringPage(_ L: ClusterLayout) -> some View {
        let art = HaloView.innerAlbum(L)
        // 차 안 버튼은 늘 있음. 음악 재생 중이면 그 위를 자켓이 덮음
        // v1.0.20: 제목이 없거나(빈 자켓) P에서 운전석이 내리면 자켓을 치우고 버튼을 보여 줌
        let covered = store.mediaPlaying && !store.title.isEmpty && !store.driverOut
        let cab = L.cabinArea()
        ZStack(alignment: .topLeading) {
            HaloView(L: L)
            CabinButtons(rect: cab.rect, circle: cab.circle)
                .opacity(covered ? 0 : 1)
                .allowsHitTesting(!covered)
            if covered {
                AlbumView(rect: art, big: art.width > 320, circle: true)
                    .frame(width: art.width, height: art.height)
                    .contentShape(Circle())
                    .position(x: art.midX, y: art.midY)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            CabinTemp().frame(width: L.temp.width, height: L.temp.height).position(x: L.temp.midX, y: L.temp.midY)
            MissedButton().position(L.flag)
            LinkIcon(state: store.link).position(L.bt)
            if store.titaLink != .off { TitaIcon(state: store.titaLink).position(L.tita) }
            Button { store.showSettings.toggle() } label: {
                Image(systemName: "gearshape").font(TopIcon.font).foregroundStyle(Palette.sub)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("설정")
            .position(L.gear)
        }
    }

    /// 왼쪽 페이지: 왕눈이 얼굴만. 표시 버튼은 TITA를 쓸 때(확인 주행 중)만 흐리게
    /// v1.0.28: 연결 없을 때(집에서 화면 보호기처럼 둘 때)는 표시 버튼을 안 보임. 물방울이면 톡 치면 반응
    @ViewBuilder private func facePage(_ L: ClusterLayout, inset: CGFloat) -> some View {
        let connected = store.link == .connected || store.titaLink == .live
        ZStack(alignment: .topLeading) {
            FaceView(leftInset: inset)
            if !connected && themeID == FaceTheme.droplet.rawValue {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { v in DropEngine.shared.poke(v.location) })
                    .accessibilityHidden(true)
            }
            if store.titaLogOn && connected {
                MissedButton().opacity(0.45).position(L.flag)
            }
        }
    }
}

/// 가장자리 카드: 평소에는 화면 끝에 작은 탭만 살짝 보이고,
/// 열리면 내용이 담긴 카드 한 장이 그대로 밀려 들어옴 (상자·내용이 따로 움직이지 않음).
struct SideCard<Content: View>: View {
    let closed: CGRect        // 살짝 보이는 탭 자리
    let openRect: CGRect      // 열린 카드 자리
    let screenW: CGFloat
    let open: Bool
    let fromRight: Bool
    var tab = true            // 닫혔을 때 끝에 작은 탭을 보일지 (왕눈이 화면은 안 보임)
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        // 닫혔을 때 카드는 화면 밖에 통째로 숨어 있음
        let hiddenX = fromRight ? screenW + openRect.width / 2 + 24 : -openRect.width / 2 - 24
        ZStack(alignment: .topLeading) {
            shape.fill(Palette.card)
                .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 1))
                .frame(width: closed.width, height: closed.height)
                .position(x: closed.midX, y: closed.midY)
                .opacity(open || !tab ? 0 : 1)
                .allowsHitTesting(false)
            content()
                .frame(width: openRect.width, height: openRect.height)
                .background(shape.fill(Palette.card))
                .clipShape(shape)
                .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 1).allowsHitTesting(false))
                .contentShape(shape)
                .shadow(color: .black.opacity(0.5), radius: 18)
                .position(x: open ? openRect.midX : hiddenX, y: openRect.midY)
                .allowsHitTesting(open)
        }
    }
}

/// 과속 안내 카드 — 가로·세로 같은 모양(세로로 긴 카드)
/// 일반: 제한속도 · 현재 · 카메라까지 / 구간단속: 제한속도 · 현재 · 구간 평균 · 종점까지
struct CameraCard: View {
    @EnvironmentObject var store: CarStore
    static let width: CGFloat = 108
    static func height(_ c: GuideCard) -> CGFloat {
        switch c {
        case .spot(_, _, let start, let mobile): return start || mobile ? 236 : 222
        case .section: return 304
        case .none: return 222
        }
    }
    @State private var last: GuideCard = .none   // 닫히는 동안 내용 유지

    var body: some View {
        let c = store.guide == .none ? last : store.guide
        let speed = store.speedKmh.map { String(Int($0.rounded())) } ?? "--"
        VStack(spacing: 8) {
            switch c {
            case .spot(let limit, let m, let start, let mobile):
                let over = store.speeding
                if start { Tag(text: "구간단속 시작") } else if mobile { Tag(text: "이동식") }
                LimitSign(limit: limit, size: 56)
                value("현재", speed, size: 30, red: over)
                Text("km/h").font(.system(size: 11)).foregroundStyle(Palette.sub).padding(.top, -6)
                divider
                value(start ? "시점까지" : (mobile ? "단속함까지" : "카메라까지"), Self.dist(m), size: 22, red: false)
                if store.guideEstimated { estimated }
            case .section(let limit, let avg, let m):
                let v = store.speedKmh
                let avgOver = store.speeding && (avg ?? 0) >= Double(limit) + 0.5
                let curOver = store.speeding && (v ?? 0) >= Double(limit) + 0.5
                Tag(text: "구간단속")
                LimitSign(limit: limit, size: 52)
                value("현재", speed, size: 28, red: curOver)
                value("구간 평균", avg.map { String(Int($0.rounded())) } ?? "--", size: 28, red: avgOver)
                divider
                value("종점까지", Self.dist(m), size: 22, red: false)
                if store.guideEstimated { estimated }
            case .none:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: store.guide) { _, g in if g != .none { last = g } }
        .onAppear { if store.guide != .none { last = store.guide } }
        .accessibilityElement(children: .combine)
    }

    private var divider: some View { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 72, height: 1) }
    private var estimated: some View { Text("위치 추정").font(.system(size: 10)).foregroundStyle(Palette.sub) }

    private func value(_ label: String, _ v: AttributedString, size: CGFloat, red: Bool) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundStyle(Palette.sub)
            Text(v).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(red ? Palette.red : .white).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
    private func value(_ label: String, _ v: String, size: CGFloat, red: Bool) -> some View {
        value(label, AttributedString(v), size: size, red: red)
    }

    /// 1km 미만은 10m 단위, 이상은 0.1km 단위, 모르면 —
    static func dist(_ m: Double?) -> AttributedString {
        guard let m else { return AttributedString("—") }
        var num: AttributedString, unit: AttributedString
        if m < 1000 { num = AttributedString(String(Int((m / 10).rounded()) * 10)); unit = AttributedString(" m") }
        else { num = AttributedString(String(format: "%.1f", m / 1000)); unit = AttributedString(" km") }
        unit.font = .system(size: 11, weight: .medium)
        unit.foregroundColor = Palette.sub
        return num + unit
    }
}

struct Tag: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10, weight: .bold)).foregroundStyle(Color(red: 0.04, green: 0.05, blue: 0.06))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(red: 1.0, green: 0.79, blue: 0.24)))
    }
}

struct LimitSign: View {
    let limit: Int
    let size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(Color.white)
            Circle().strokeBorder(Color(red: 0.86, green: 0.12, blue: 0.12), lineWidth: size * 0.12)
            Text("\(limit)").font(.system(size: size * (limit >= 100 ? 0.36 : 0.42), weight: .heavy, design: .rounded))
                .foregroundStyle(.black).monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}

// MARK: 차 (앞이 위)

/// 버튼 상태 규칙 (문·프렁크·트렁크 공통)
/// - 비활성: 어두운 바탕 + 점선 테두리 + 흐린 글자
/// - 활성: 밝은 바탕 + 실선 테두리 + 밝은 글자
/// - 보내는 중: 버튼 전체가 흰빛으로 번쩍임(최소 두 번, v1.0.27 BusyFlash)
/// - 열림: 파란 바탕
/// 어느 상태든 바탕은 불투명이라 뒤의 차 선이 비치지 않음.
enum PartState { case disabled, enabled, busy, open }

/// SF 심볼이 없는 iOS면 대신할 심볼로
func symbol(_ name: String, _ fallback: String) -> String {
    UIImage(systemName: name) != nil ? name : fallback
}

struct PillButton: View {
    @EnvironmentObject var store: CarStore
    let title: String              // 읽어 주기용 (화면엔 아이콘만)
    let icon: String
    let state: PartState
    var tapWhenOpen = false        // 트렁크처럼 열린 상태에서 눌러 닫을 수 있을 때
    let action: () -> Void
    @State private var flash = BusyFlashState()

    var body: some View {
        let fill: Color = state == .open ? Palette.blue
            : (state == .disabled ? Palette.card : Color(red: 0.19, green: 0.21, blue: 0.25))
        let text: Color = state == .open ? Color(red: 0.02, green: 0.07, blue: 0.16)
            : (state == .disabled ? Color(white: 0.38) : Color(white: 0.95))
        let weight: Font.Weight = state == .disabled ? .regular : .semibold
        Button { if state == .enabled || (state == .open && tapWhenOpen) { action() } } label: {
            // 보내는 중: 알약 전체가 흰빛으로 번쩍이고 아이콘이 어둡게 뒤집힘 (v1.0.27, BusyFlash)
            TimelineView(.animation(minimumInterval: nil, paused: !flash.on)) { ctx in
                let a = BusyFlash(start: flash.start).level(ctx.date)
                let edge: Color = state == .open ? Palette.blue
                    : (state == .disabled ? Palette.part : Color.white.opacity(0.6 + 0.4 * a))
                ZStack {
                    Image(systemName: icon)
                        .font(.system(size: 27, weight: weight))
                        .foregroundStyle(text)
                        .opacity(1 - a)
                    if a > 0.001 {
                        Image(systemName: icon)
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(BusyFlash.ink)
                            .opacity(a)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    ZStack {
                        Capsule().fill(Palette.bg)
                        Capsule().fill(fill)
                        if a > 0.001 {
                            Capsule().fill(Color.white.opacity(0.82 * a))
                                .shadow(color: Color.white.opacity(0.75 * a), radius: 6 + 14 * a)
                        }
                    }
                )
                .overlay(Capsule().stroke(edge, style: StrokeStyle(lineWidth: state == .disabled ? 1.2 : 1.6 + 1.4 * a,
                                                                   dash: state == .disabled ? [4, 4] : [])))
            }
            .contentShape(Capsule().inset(by: -8))
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: state)
        .onAppear { _ = flash.update(busy: state == .busy) }
        .onChange(of: state) { _, s in
            if let stop = flash.update(busy: s == .busy) {
                DispatchQueue.main.asyncAfter(deadline: .now() + stop.0) { flash.clear(stop.1) }
            }
        }
        .accessibilityLabel(title + (state == .open ? " 열림" : "") + (state == .disabled ? ", 지금은 누를 수 없음" : ""))
    }
}

/// 상단 아이콘 공통: 설정·블루투스·TITA·표시가 같은 크기·같은 굵기의 선 기호로 보이게 (v1.0.13)
enum TopIcon {
    static let font = Font.system(size: 19, weight: .medium)
    static let stroke: CGFloat = 1.8      // SF 기호 19pt medium 선 굵기와 비슷하게
}

/// 블루투스 기호 (SF Symbols에 없어서 직접 그림). 위아래 끝이 세로선, 오른쪽 두 꼭짓점에서 꺾이는 한 붓 그리기
struct BluetoothGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let h = r.height, cx = r.midX, a = h * 0.25
        var p = Path()
        p.move(to: CGPoint(x: cx - a, y: r.minY + h * 0.28))
        p.addLine(to: CGPoint(x: cx + a, y: r.minY + h * 0.72))
        p.addLine(to: CGPoint(x: cx, y: r.maxY))
        p.addLine(to: CGPoint(x: cx, y: r.minY))
        p.addLine(to: CGPoint(x: cx + a, y: r.minY + h * 0.28))
        p.addLine(to: CGPoint(x: cx - a, y: r.minY + h * 0.72))
        return p
    }
}

/// 차 블루투스 아이콘: 블루투스 기호. 연결됨 파랑, 찾는 중 회색 깜빡임, 키 미등록 주황 열쇠
struct LinkIcon: View {
    let state: LinkState
    @State private var pulse = false
    var body: some View {
        let searching = state == .searching || state == .connecting
        let col = state == .connected ? Palette.blue : (state == .unpaired ? Palette.amber : Palette.sub)
        Group {
            if state == .unpaired {
                Image(systemName: "key.slash").font(TopIcon.font)
            } else {
                BluetoothGlyph()
                    .stroke(style: StrokeStyle(lineWidth: TopIcon.stroke, lineCap: .round, lineJoin: .round))
                    .frame(width: 11, height: 19)
            }
        }
        .foregroundStyle(col)
        .frame(width: 22, height: 22)
        .opacity(searching ? (pulse ? 0.3 : 1) : 1)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
        .accessibilityLabel(LinkIcon.label(state))
    }

    static func label(_ s: LinkState) -> String {
        switch s {
        case .off: return "블루투스 꺼짐"
        case .noVIN: return "VIN 없음"
        case .searching: return "차 찾는 중"
        case .connecting: return "연결 중"
        case .unpaired: return "키 미등록"
        case .connected: return "연결됨"
        }
    }
}

/// TITA 신호 아이콘: 신호 발신 기호 (•)). 받는 중 파랑(블루투스 연결과 같은 색), 찾는 중 회색 깜빡임 (v1.0.13)
struct TitaIcon: View {
    let state: TitaLink
    @State private var pulse = false
    var body: some View {
        Image(systemName: "dot.radiowaves.left.and.right")
            .font(TopIcon.font)
            .foregroundStyle(state == .live ? Palette.blue : Palette.sub)
            .opacity(state == .searching ? (pulse ? 0.3 : 1) : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
            .accessibilityLabel(state == .live ? "TITA 받는 중" : "TITA 찾는 중")
    }
}

// MARK: 앨범 자켓 + 곡 정보(자켓 안)

/// 시험용 '표시' 버튼: 과속 카메라 놓침이나 TITA 시험 동작 순간에 누름 → 그 순간 판단 자료를 주행 기록에 남김 (누른 횟수 표시)
struct MissedButton: View {
    @EnvironmentObject var store: CarStore
    var body: some View {
        Button { store.markMissed() } label: {
            // v1.0.13: 다른 상단 아이콘과 같은 크기·선 기호. 누른 횟수는 깃발 오른쪽 위 작은 숫자라 깃발 자리가 안 움직임
            Image(systemName: "flag").font(TopIcon.font)
                .overlay(alignment: .topTrailing) {
                    if store.missedCount > 0 {
                        Text("\(store.missedCount)").font(.system(size: 11, weight: .heavy, design: .rounded)).monospacedDigit()
                            .fixedSize().offset(x: 12, y: -7)
                    }
                }
            .foregroundStyle(Palette.amber)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())          // 깃발 그림만이 아니라 44pt 칸 전체가 눌리게 (예전엔 그림만 눌려 대부분 빗나감)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("표시, \(store.missedCount)번")
    }
}

/// 표시를 누르면 화면 가운데 위에 잠깐 크게 뜸 — 운전 중 눌렸는지 바로 알 수 있게
struct MissedToast: View {
    let n: Int
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flag.fill").font(.system(size: 26, weight: .bold))
            Text("표시 \(n)").font(.system(size: 26, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 22).padding(.vertical, 14)
        .background(Capsule().fill(Palette.amber))
        .shadow(color: .black.opacity(0.5), radius: 16)
    }
}

/// 실내·실외 온도 (아이콘 + 숫자°, 설정 아이콘 크기를 넘지 않게)
struct CabinTemp: View {
    @EnvironmentObject var store: CarStore
    var body: some View {
        HStack(spacing: 10) {
            item(symbol("car.fill", "house.fill"), store.insideC)
            item(symbol("tree.fill", "sun.max.fill"), store.outsideC)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("실내 \(store.insideC.map { "\(Int($0.rounded()))도" } ?? "모름"), 실외 \(store.outsideC.map { "\(Int($0.rounded()))도" } ?? "모름")")
    }
    private func item(_ icon: String, _ v: Double?) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 13, weight: .regular))
            Text(v.map { "\(Int($0.rounded()))°" } ?? "--°").font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).fixedSize()
        }
        .foregroundStyle(Palette.sub)
    }
}

/// 차 안 버튼: 설정에서 할당한 것만, 개수에 따라 배치 (0 비움 · 1 가운데 · 2 위·아래 · 3 위·가운데·아래)
/// 모양·상태 규칙은 프렁크·트렁크 버튼과 같음
struct CabinButtons: View {
    @EnvironmentObject var store: CarStore
    let rect: CGRect
    let circle: Bool
    var body: some View {
        let g = ClusterLayout.cabinButtons(in: rect, circle: circle)
        let items = store.cabinSlots.filter { $0 != .none }
        let slots: [Int] = items.count == 1 ? [1] : (items.count == 2 ? [0, 2] : [0, 1, 2])
        ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.element) { k, a in
                let on = store.isActive(a) ?? false
                PillButton(title: a.title, icon: a.icon(active: on), state: store.cabinState(a), tapWhenOpen: true) { store.tapCabin(a) }
                    .frame(width: g.size, height: g.size)
                    .position(g.centers[slots[k]])
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: items)
    }
}

struct AlbumView: View {
    @EnvironmentObject var store: CarStore
    let rect: CGRect
    let big: Bool
    var circle = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if let img = store.artwork {
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: rect.width, height: rect.height).clipped()
                    .transition(.opacity)
            } else {
                Rectangle().fill(Color(red: 0.13, green: 0.14, blue: 0.16))
                Image(systemName: "music.note")
                    .font(.system(size: rect.width * 0.16, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.22))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !store.title.isEmpty {
                LinearGradient(colors: [.clear, .black.opacity(0.55), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    .frame(height: rect.height * 0.55)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                // 폰은 대시보드에 놓여 팔 길이보다 멀리서 보므로 크게: 제목 ≈ 자켓 폭의 10%, 가수 ≈ 6.5%
                let ts = max(24, min(44, rect.width * (circle ? 0.105 : 0.098)))
                let ss = max(17, min(28, rect.width * (circle ? 0.068 : 0.064)))
                VStack(alignment: .center, spacing: 4) {
                    Marquee(text: store.title, size: ts, weight: .heavy, color: .white)
                        .id(store.title)
                    // 제목 아래 가수만 (앨범 이름은 표시 안 함)
                    if !store.artist.isEmpty {
                        Marquee(text: store.artist, size: ss, weight: .semibold, color: Color(white: 0.88))
                            .id(store.artist)
                    }
                }
                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                .padding(.horizontal, circle ? rect.width * 0.12 : 18)
                .padding(.bottom, circle ? rect.height * 0.12 : 20)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(RoundedRectangle(cornerRadius: circle ? rect.width / 2 : 22, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
    }
}

/// 넘치는 글자는 천천히 좌우로 흐름
struct Marquee: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let color: Color
    @State private var textW: CGFloat = 0
    @State private var boxW: CGFloat = 0
    @State private var x: CGFloat = 0

    /// 넘치는 만큼: 처음 보고(1.6초) → 끝까지 흐름 → 끝에서 멈춤(1.6초) → 반대로 처음까지 → 반복 (곡이 바뀌면 새로 시작)
    var body: some View {
        GeometryReader { g in
            Text(text)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize()
                .background(GeometryReader { t in
                    Color.clear
                        .onAppear { textW = t.size.width }
                        .onChange(of: t.size.width) { _, w in textW = w }
                })
                .offset(x: textW > g.size.width ? x : (g.size.width - textW) / 2)
                .onAppear { boxW = g.size.width }
                .onChange(of: g.size.width) { _, w in boxW = w }
        }
        .frame(height: size * 1.3)
        .clipped()
        .task(id: "\(text)|\(Int(textW))|\(Int(boxW))") {
            x = 0
            let over = textW - boxW
            guard over > 1, boxW > 0 else { return }
            let dur = Double(over) / 30 + 0.8          // 초당 약 30pt
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.6))
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: dur)) { x = -over }
                try? await Task.sleep(for: .seconds(dur + 1.6))
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: dur)) { x = 0 }
                try? await Task.sleep(for: .seconds(dur))
            }
        }
    }
}

// MARK: 과속: 화면 전체 반투명 붉은 깜빡임

struct SpeedingGlow: View {
    @State private var on = false
    var body: some View {
        ZStack {
            Color.red.opacity(0.18)
            Rectangle().stroke(Color.red.opacity(0.65), lineWidth: 90).blur(radius: 50)
        }
        .ignoresSafeArea()
        .opacity(on ? 1 : 0.15)
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true } }
    }
}
