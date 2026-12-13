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
    let tita: CGPoint       // TITA 신호 아이콘 (블루투스 왼쪽, 설정에서 켰을 때만 보임)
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
            bt = CGPoint(x: W - 76, y: iconY)
            tita = CGPoint(x: W - 112, y: iconY)
            flag = CGPoint(x: W - 152, y: iconY)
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
            bt = CGPoint(x: W - ins.trailing - 56, y: 22)
            tita = CGPoint(x: W - ins.trailing - 88, y: 22)
            flag = CGPoint(x: W - ins.trailing - 124, y: 22)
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
    func cabinArea(theme: Theme) -> (rect: CGRect, circle: Bool) {
        if theme == .halo { return (HaloView.cabinCircle(self), true) }
        if land { return (album, false) }
        return (body.insetBy(dx: 30, dy: Self.pillH / 2 + 2), false)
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
    static let glass = Color(red: 0.063, green: 0.071, blue: 0.082)
    static let part = Color(red: 0.227, green: 0.247, blue: 0.278)
    static let pill = Color(red: 0.149, green: 0.165, blue: 0.192)
    static let blue = Color(red: 0.298, green: 0.553, blue: 1.0)
    static let amber = Color(red: 1.0, green: 0.71, blue: 0.28)
    static let sub = Color(red: 0.56, green: 0.58, blue: 0.61)
    static let red = Color(red: 1.0, green: 0.33, blue: 0.33)
    static let card = Color(red: 0.090, green: 0.098, blue: 0.114)
    static let live = Color(white: 0.80)          // 누를 수 있는 문
    static let neon = Color(red: 0.37, green: 0.91, blue: 1.0)
    static let neon2 = Color(red: 0.30, green: 0.42, blue: 1.0)
    static let neonText = Color(red: 0.81, green: 0.96, blue: 1.0)
}

struct MainView: View {
    @EnvironmentObject var store: CarStore

    var body: some View {
        GeometryReader { g in
            let ins = g.safeAreaInsets
            let W = g.size.width + ins.leading + ins.trailing
            let H = g.size.height + ins.top + ins.bottom
            let L = ClusterLayout(W: W, H: H, ins: ins)
            let camOn = store.guide != .none
            ZStack(alignment: .topLeading) {
                Palette.bg
                if store.theme == .glass { GlassBackdrop(L: L).transition(.opacity) }
                let ring = store.theme == .halo && L.land
                let art = ring ? HaloView.innerAlbum(L) : L.album
                Group {
                    switch store.theme {
                    case .glass: CarView(L: L)
                    case .halo: HaloView(L: L)
                    case .neon: NeonCarView(L: L)
                    }
                }
                .transition(.opacity)
                // 차 안 버튼은 가로·세로 늘 있음. 가로에서만 음악 재생 중이면 그 위를 자켓이 덮음 (세로는 자켓이 차 아래에 따로 있음)
                let showArt = !L.land || store.mediaPlaying
                let covered = L.land && store.mediaPlaying
                let cab = L.cabinArea(theme: store.theme)
                CabinButtons(rect: cab.rect, circle: cab.circle)
                    .opacity(covered ? 0 : 1)
                    .allowsHitTesting(!covered)
                if showArt {
                    AlbumView(rect: art, big: art.width > 320, circle: ring)
                        .frame(width: art.width, height: art.height)
                        .contentShape(ring ? AnyShape(Circle()) : AnyShape(Rectangle()))
                        .position(x: art.midX, y: art.midY)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // 왼쪽 카드: 앞쪽 과속 카메라가 있을 때만 필요한 만큼 나옴
                SideCard(closed: L.leftClosed, openRect: L.leftOpen(height: CameraCard.height(store.guide)), screenW: W, open: camOn, fromRight: false) {
                    CameraCard()
                }

                CabinTemp().frame(width: L.temp.width, height: L.temp.height).position(x: L.temp.midX, y: L.temp.midY)
                MissedButton().position(L.flag)
                LinkIcon(state: store.link).position(L.bt)
                if store.titaLink != .off { TitaIcon(state: store.titaLink).position(L.tita) }
                Button { store.showSettings.toggle() } label: {
                    Image(systemName: "gearshape").font(.system(size: 21, weight: .regular)).foregroundStyle(Palette.sub)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("설정")
                .position(L.gear)

                // 오른쪽 카드: 설정 (바깥을 누르면 닫힘)
                if store.showSettings {
                    Color.black.opacity(0.001).onTapGesture { store.showSettings = false }
                }
                SideCard(closed: L.rightClosed, openRect: L.rightOpen, screenW: W, open: store.showSettings, fromRight: true) {
                    SettingsCard()
                }

                if store.speeding { SpeedingGlow().allowsHitTesting(false) }
                if let n = store.missedToast {
                    MissedToast(n: n).position(x: W / 2, y: H / 2).allowsHitTesting(false)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .frame(width: W, height: H)
            .offset(x: -ins.leading, y: -ins.top)
            .animation(.spring(response: 0.6, dampingFraction: 0.86), value: L.land)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: camOn)
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: store.showSettings)
            .animation(.easeInOut(duration: 0.35), value: store.theme)
            .animation(.easeInOut(duration: 0.4), value: store.mediaPlaying)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: store.missedToast)
            // 좌우로 밀면 테마가 돌아가며 바뀜 (글래스 → 링 → 네온 → 글래스…, 끝 없음). 설정이 열려 있을 땐 안 함
            .simultaneousGesture(
                DragGesture(minimumDistance: 30).onEnded { v in
                    guard !store.showSettings else { return }
                    let dx = v.translation.width, dy = v.translation.height
                    guard abs(dx) > 80, abs(dx) > abs(dy) * 2 else { return }
                    let all = Theme.allCases
                    let i = all.firstIndex(of: store.theme) ?? 0
                    let n = all.count
                    store.theme = all[(i + (dx < 0 ? 1 : -1) + n) % n]
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            )
        }
        .ignoresSafeArea(.keyboard)
        .background(Palette.bg.ignoresSafeArea())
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
                .opacity(open ? 0 : 1)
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
        case .spot(_, _, let start): return start ? 236 : 222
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
            case .spot(let limit, let m, let start):
                let over = store.speeding
                if start { Tag(text: "구간단속 시작") }
                LimitSign(limit: limit, size: 56)
                value("현재", speed, size: 30, red: over)
                Text("km/h").font(.system(size: 11)).foregroundStyle(Palette.sub).padding(.top, -6)
                divider
                value(start ? "시점까지" : "카메라까지", Self.dist(m), size: 22, red: false)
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

/// 글래스 테마 바탕: 지금 곡 자켓을 크게 흐리게 깔아 유리 뒤로 색이 비치게 (자켓 없으면 색 덩어리)
struct GlassBackdrop: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout
    var body: some View {
        ZStack {
            if let img = store.artwork {
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: L.W, height: L.H).clipped()
                    .blur(radius: 70).saturation(1.5)
                    .opacity(0.85)
                    .transition(.opacity)
            } else {
                Circle().fill(Palette.blue).frame(width: L.W * 0.7).position(x: L.W * 0.2, y: L.H * 0.22).blur(radius: 90)
                Circle().fill(Color(red: 0.55, green: 0.3, blue: 1.0)).frame(width: L.W * 0.6).position(x: L.W * 0.85, y: L.H * 0.5).blur(radius: 100)
                Circle().fill(Color(red: 0.1, green: 0.8, blue: 0.75)).frame(width: L.W * 0.55).position(x: L.W * 0.3, y: L.H * 0.9).blur(radius: 100)
            }
            Color.black.opacity(0.38)
        }
        .frame(width: L.W, height: L.H)
        .position(x: L.W / 2, y: L.H / 2)
        .animation(.easeInOut(duration: 0.8), value: store.artwork)
        .allowsHitTesting(false)
    }
}

/// 유리 판 꾸밈: 뒤를 흐리는 재질 + 위에서 비치는 광택 + 빛 받는 테두리 + 그림자
struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    var strong = false
    var body: some View {
        shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(strong ? 0.26 : 0.18), Color.white.opacity(0.03), Color.white.opacity(0.08)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.85), Color.white.opacity(0.12), Color.white.opacity(0.45)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: strong ? 1.6 : 1.2))
            .shadow(color: .black.opacity(0.35), radius: strong ? 24 : 10, y: strong ? 12 : 4)
    }
}

struct CarView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    var body: some View {
        let b = L.body
        let rTop = min(L.land ? 130 : 96, b.width / 2), rBot = min(L.land ? 96 : 64, b.width / 2)
        let shape = UnevenRoundedRectangle(topLeadingRadius: rTop, bottomLeadingRadius: rBot,
                                           bottomTrailingRadius: rBot, topTrailingRadius: rTop, style: .continuous)
        ZStack(alignment: .topLeading) {
            // 바퀴 (차 몸통 뒤)
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                GlassSurface(shape: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .frame(width: 16, height: L.wheelH)
                    .position(x: left ? b.minX - 3 : b.maxX + 3, y: L.wheelCY[i / 2])
            }
            // 몸통: 유리
            GlassSurface(shape: shape, strong: true)
                .frame(width: b.width, height: b.height)
                .position(x: b.midX, y: b.midY)

            // 공기압: 바퀴 옆 유리 알약 (크게)
            ForEach(0..<4, id: \.self) { i in
                TireLabel(psi: store.psi[i], tint: store.tireTint(i), alert: store.tireAlert(i), big: L.land)
                    .frame(width: L.tireSize.width, height: L.tireSize.height)
                    .background(GlassSurface(shape: RoundedRectangle(cornerRadius: L.land ? 20 : 16, style: .continuous)))
                    .position(L.tireCenter(i))
            }

            // 문 4개
            ForEach(0..<4, id: \.self) { i in
                DoorView(index: i, top: L.doorTop(i), height: L.doorH)
            }

            // 프렁크(앞) · 트렁크(뒤)
            FrunkTrunk(L: L, frunkY: b.minY, trunkY: b.maxY, width: L.pillW)
        }
        .environment(\.colorScheme, .dark)
    }

    /// 차 안 유리창: 더 어둡고 반사 줄이 있는 유리
    private func pane(_ r: CGRect, r radius: CGFloat) -> some View {
        let s = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return s.fill(Color.black.opacity(0.35))
            .overlay(s.fill(.ultraThinMaterial).opacity(0.6))
            .overlay(s.fill(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .white.opacity(0.02), location: 0.45),
                                                   .init(color: .white.opacity(0.10), location: 0.5), .init(color: .clear, location: 0.62)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(s.strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
    }
}

/// 문: 차 옆에 붙은 굵은 막대 + 바깥쪽 큰 화살표(누를 수 있을 때). 열리면 파랗게 바깥으로 벌어짐.
struct DoorView: View {
    @EnvironmentObject var store: CarStore
    let index: Int
    let top: CGPoint
    let height: CGFloat
    @State private var blink = false

    var body: some View {
        let open = store.isOpen(store.doors[index])
        let busy = store.pendingDoors.contains(index)
        let enabled = store.operable && !open
        let left = index % 2 == 0
        let th = store.theme
        let neon = th == .neon
        let w: CGFloat = 18
        let s = RoundedRectangle(cornerRadius: w / 2, style: .continuous)
        let live: Color = neon ? Palette.neonText : Color.white.opacity(0.92)
        ZStack {
            if enabled {
                Image(systemName: left ? "chevron.left" : "chevron.right")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(neon ? Palette.neon : Color.white.opacity(0.85))
                    .shadow(color: neon ? Palette.neon.opacity(0.9) : .black.opacity(0.4), radius: neon ? 8 : 3)
                    .offset(x: left ? -30 : 30)
                    .transition(.opacity)
            }
            ZStack {
                if open {
                    s.fill(Palette.blue)
                } else if enabled {
                    s.fill(live)
                } else {
                    s.fill(neon ? Palette.bg : Color.black.opacity(0.45))
                    if th == .glass { s.fill(.ultraThinMaterial).opacity(0.5) }
                    s.strokeBorder(neon ? Palette.neon.opacity(0.45) : Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
            .shadow(color: open ? Palette.blue.opacity(0.85)
                    : (busy && blink ? Color.white.opacity(0.95) : (neon && enabled ? Palette.neon.opacity(0.9) : .clear)), radius: neon ? 12 : 10)
            .frame(width: w, height: height)
            .rotationEffect(.degrees(open ? (left ? 32 : -32) : 0), anchor: .top)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: open)
        }
        .frame(width: 96, height: height + 24)
        .contentShape(Rectangle())
        .onTapGesture { store.tapDoor(index) }
        .position(x: top.x, y: top.y + height / 2)
        .animation(.easeInOut(duration: 0.25), value: enabled)
        .environment(\.colorScheme, .dark)
        .accessibilityLabel(["운전석 문", "조수석 문", "뒷좌석 왼쪽 문", "뒷좌석 오른쪽 문"][index] + (open ? " 열림" : (enabled ? " 열기" : " 지금은 열 수 없음")))
        .accessibilityAddTraits(.isButton)
        .onChange(of: busy) { _, b in
            if b { withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true } }
            else { withAnimation(.default) { blink = false } }
        }
    }
}

/// 버튼 상태 규칙 (문·프렁크·트렁크 공통)
/// - 비활성: 어두운 바탕 + 점선 테두리 + 흐린 글자
/// - 활성: 밝은 바탕 + 실선 테두리 + 밝은 글자
/// - 보내는 중: 활성 모양 + 테두리가 깜빡임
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
    @State private var blink = false

    var body: some View {
        let neon = store.theme == .neon
        let glass = store.theme == .glass
        let fill: Color = state == .open ? Palette.blue
            : (state == .disabled ? Palette.card : (neon ? Palette.bg : Color(red: 0.19, green: 0.21, blue: 0.25)))
        let text: Color = state == .open ? Color(red: 0.02, green: 0.07, blue: 0.16)
            : (state == .disabled ? Color(white: 0.38) : (neon ? Palette.neonText : Color(white: 0.95)))
        let base: Color = neon ? Palette.neon : Color.white
        let edge: Color = state == .open ? Palette.blue
            : (state == .disabled ? (neon ? Palette.neon.opacity(0.3) : Palette.part)
               : base.opacity(state == .busy && blink ? 0.95 : (neon ? 0.95 : 0.6)))
        Button { if state == .enabled || (state == .open && tapWhenOpen) { action() } } label: {
            Image(systemName: icon)
                .font(.system(size: 27, weight: state == .disabled ? .regular : .semibold))
                .foregroundStyle(glass && state == .enabled ? .white : text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if glass && state != .open {
                        // 유리: 뒤를 흐리는 재질 + 광택, 비활성은 어둡게
                        Capsule().fill(.ultraThinMaterial)
                            .overlay(Capsule().fill(state == .disabled ? Color.black.opacity(0.4)
                                                    : Color.white.opacity(0.16)))
                            .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)))
                    } else {
                        Capsule().fill(fill).background(Capsule().fill(Palette.bg))
                    }
                }
                .overlay(Capsule().stroke(edge, style: StrokeStyle(lineWidth: state == .disabled ? 1.2 : (neon ? 2 : 1.6),
                                                                   dash: state == .disabled ? [4, 4] : [])))
                .compositingGroup()
                .shadow(color: state == .open ? Palette.blue.opacity(neon || glass ? 0.7 : 0) : (neon && state != .disabled ? Palette.neon.opacity(0.75) : .clear), radius: neon ? 12 : 8)
                .shadow(color: neon && state != .disabled ? Palette.neon2.opacity(0.45) : .clear, radius: 24)
                .contentShape(Capsule().inset(by: -8))
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: state)
        .onChange(of: state) { _, s in
            if s == .busy { withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true } }
            else { withAnimation(.default) { blink = false } }
        }
        .accessibilityLabel(title + (state == .open ? " 열림" : "") + (state == .disabled ? ", 지금은 누를 수 없음" : ""))
    }
}

struct TireLabel: View {
    let psi: Int?
    let tint: Color
    let alert: Bool        // 경고일 때만 선명하게
    let big: Bool

    var body: some View {
        VStack(spacing: -2) {
            Text(psi.map { String($0) } ?? "--")
                .font(.system(size: big ? 46 : 32, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7).lineLimit(1)
                .monospacedDigit()
                .foregroundStyle(alert ? tint : Color.white.opacity(0.45))
                .shadow(color: alert ? tint.opacity(0.8) : .clear, radius: 8)
            Text("psi").font(.system(size: big ? 14 : 12, weight: .medium)).foregroundStyle(Color.white.opacity(alert ? 0.7 : 0.3))
        }
        .animation(.easeInOut(duration: 0.3), value: psi)
        .animation(.easeInOut(duration: 0.3), value: alert)
    }
}

struct LinkIcon: View {
    let state: LinkState
    @State private var pulse = false
    var body: some View {
        let searching = state == .searching || state == .connecting
        Image(systemName: state == .unpaired ? "key.slash" : "dot.radiowaves.left.and.right")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(state == .connected ? Palette.blue : (state == .unpaired ? Palette.amber : Palette.sub))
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

/// TITA 신호 아이콘 — 블루투스(차 키 연결)와 따로. 받는 중 파랑, 못 받으면 회색 깜빡임
struct TitaIcon: View {
    let state: TitaLink
    @State private var pulse = false
    var body: some View {
        Image(systemName: "antenna.radiowaves.left.and.right")
            .font(.system(size: 14, weight: .semibold))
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
            HStack(spacing: 3) {
                Image(systemName: "flag.fill").font(.system(size: 17, weight: .semibold))
                if store.missedCount > 0 {
                    Text("\(store.missedCount)").font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
                }
            }
            .foregroundStyle(Palette.amber)
            .frame(minWidth: 44, minHeight: 44)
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
        .overlay(RoundedRectangle(cornerRadius: circle ? rect.width / 2 : 22, style: .continuous)
            .stroke(store.theme == .neon ? Palette.neon.opacity(0.6) : (store.theme == .glass ? Color.white.opacity(0.35) : .clear), lineWidth: store.theme == .neon ? 1.5 : 1))
        .shadow(color: store.theme == .neon ? Palette.neon.opacity(0.35) : .black.opacity(0.45), radius: store.theme == .neon ? 26 : 20, y: store.theme == .neon ? 0 : 10)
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
