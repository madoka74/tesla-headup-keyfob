import SwiftUI

/// 화면 테마 (설정에서 고름)
enum Theme: String, CaseIterable, Identifiable {
    case basic, glass, halo, neon
    var id: String { rawValue }
    var name: String {
        switch self {
        case .basic: return "기본"
        case .glass: return "글래스"
        case .halo: return "링"
        case .neon: return "네온"
        }
    }
}

// MARK: 공통 조각

/// 프렁크(앞)·트렁크(뒤) 버튼 한 쌍
struct FrunkTrunk: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout
    let frunkY: CGFloat
    let trunkY: CGFloat
    let width: CGFloat

    var body: some View {
        let b = L.body
        PillButton(title: store.isOpen(store.frunk) ? "프렁크 열림" : "프렁크", state: store.frunkState) { store.tapFrunk() }
            .frame(width: width, height: 44)
            .position(x: b.midX, y: frunkY)
        PillButton(title: store.isOpen(store.trunk) ? "트렁크 열림" : "트렁크", state: store.trunkState,
                   tapWhenOpen: store.operable) { store.tapTrunk() }
            .frame(width: width, height: 44)
            .position(x: b.midX, y: trunkY)
    }
}

/// 앞이 위인 차 윤곽 (차 모양을 흉내 낸 곡선)
struct CarShape: Shape {
    func path(in r: CGRect) -> Path {
        let x = r.minX, y = r.minY, w = r.width, h = r.height
        let m = x + w / 2, rx = x + w, b = y + h
        func P(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: px, y: py) }
        var p = Path()
        p.move(to: P(m, y))
        p.addCurve(to: P(rx - w * 0.02, y + h * 0.13), control1: P(x + w * 0.80, y), control2: P(rx - w * 0.03, y + h * 0.03))
        p.addCurve(to: P(rx - w * 0.005, y + h * 0.40), control1: P(rx, y + h * 0.22), control2: P(rx, y + h * 0.30))
        p.addLine(to: P(rx - w * 0.005, y + h * 0.70))
        p.addCurve(to: P(rx - w * 0.06, b - h * 0.02), control1: P(rx, y + h * 0.80), control2: P(rx - w * 0.01, y + h * 0.92))
        p.addCurve(to: P(m, b), control1: P(rx - w * 0.14, b), control2: P(m + w * 0.2, b))
        p.addCurve(to: P(x + w * 0.06, b - h * 0.02), control1: P(m - w * 0.2, b), control2: P(x + w * 0.14, b))
        p.addCurve(to: P(x + w * 0.005, y + h * 0.70), control1: P(x + w * 0.01, y + h * 0.92), control2: P(x, y + h * 0.80))
        p.addLine(to: P(x + w * 0.005, y + h * 0.40))
        p.addCurve(to: P(x + w * 0.02, y + h * 0.13), control1: P(x, y + h * 0.30), control2: P(x, y + h * 0.22))
        p.addCurve(to: P(m, y), control1: P(x + w * 0.03, y + h * 0.03), control2: P(x + w * 0.20, y))
        p.closeSubpath()
        return p
    }
}

private extension ClusterLayout {
    /// 글래스·네온 테마의 바퀴 위치 (위·아래 중심 y)와 높이
    var tireY: [CGFloat] { [body.minY + body.height * 0.21, body.minY + body.height * 0.86] }
    var tireH: CGFloat { body.height * 0.12 }
}

// MARK: 글래스 (실루엣 + 유리 질감)

struct GlassCarView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    var body: some View {
        let b = L.body
        ZStack(alignment: .topLeading) {
            // 바닥 빛
            Ellipse()
                .fill(RadialGradient(colors: [Palette.blue.opacity(0.18), .clear], center: .center, startRadius: 0, endRadius: max(b.width, b.height) * 0.7))
                .frame(width: b.width * 1.5, height: b.height * 1.25)
                .position(x: b.midX, y: b.midY)
            // 타이어 (홈 있는 고무)
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                Tread(height: L.tireH)
                    .position(x: left ? b.minX + 1 : b.maxX - 1, y: L.tireY[i / 2] - L.tireH / 2)
            }
            CarShape()
                .fill(LinearGradient(colors: [Color(red: 0.165, green: 0.18, blue: 0.21), Palette.body, Color(red: 0.063, green: 0.067, blue: 0.078)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(CarShape().stroke(Color(red: 0.23, green: 0.25, blue: 0.28), lineWidth: 1.5))
                .frame(width: b.width, height: b.height)
                .position(x: b.midX, y: b.midY)
            // 유리
            if L.land {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.043, green: 0.05, blue: 0.07)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Color(red: 0.18, green: 0.2, blue: 0.25), lineWidth: 1))
                    .frame(width: L.album.width + 28, height: L.album.height + 28)
                    .position(x: L.album.midX, y: L.album.midY)
            } else {
                GlassRoof()
                    .fill(LinearGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.043, green: 0.05, blue: 0.07)], startPoint: .top, endPoint: .bottom))
                    .overlay(GlassRoof().stroke(Color(red: 0.18, green: 0.2, blue: 0.25), lineWidth: 1))
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.white.opacity(0.16)).frame(width: b.width * 0.36, height: 2).padding(.top, b.height * 0.07)
                    }
                    .frame(width: b.width * 0.74, height: b.height * 0.5)
                    .position(x: b.midX, y: b.minY + b.height * 0.51)
            }
            // 문
            ForEach(0..<4, id: \.self) { i in DoorView(index: i, top: L.doorTop(i), height: L.doorH) }
            // 공기압 배지 (바퀴에서 선으로 이음)
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                let y = L.tireY[i / 2] - L.tireH / 2
                let lead: CGFloat = L.land ? 26 : 8
                let x0 = left ? b.minX - 12 : b.maxX + 12
                Path { p in p.move(to: CGPoint(x: x0, y: y)); p.addLine(to: CGPoint(x: x0 + (left ? -lead : lead), y: y)) }
                    .stroke(Color(red: 0.23, green: 0.25, blue: 0.28), lineWidth: 1)
                TireBadge(i: i).position(x: x0 + (left ? -lead - 29 : lead + 29), y: y)
            }
            let pw: CGFloat = L.land ? 140 : 110
            FrunkTrunk(L: L, frunkY: b.minY + (L.land ? 26 : 34), trunkY: b.maxY - (L.land ? 26 : 34), width: pw)
        }
    }
}

private struct Tread: View {
    let height: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(Color(red: 0.10, green: 0.105, blue: 0.118))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(red: 0.23, green: 0.25, blue: 0.27), lineWidth: 1.2))
            VStack(spacing: height / 5 - 1.5) {
                ForEach(0..<4, id: \.self) { _ in Rectangle().fill(Color(red: 0.2, green: 0.21, blue: 0.235)).frame(width: 14, height: 1.5) }
            }
        }
        .frame(width: 22, height: height)
    }
}

private struct GlassRoof: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.12))
        p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.minY + r.height * 0.12), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.06))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - r.height * 0.06))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - r.height * 0.06), control: CGPoint(x: r.midX, y: r.maxY + r.height * 0.06))
        p.closeSubpath()
        return p
    }
}

private struct TireBadge: View {
    @EnvironmentObject var store: CarStore
    let i: Int
    var body: some View {
        let tint = store.tireTint(i)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(store.psi[i].map { String($0) } ?? "--").font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(tint)
            Text("psi").font(.system(size: 10)).foregroundStyle(Palette.sub)
        }
        .frame(width: 58, height: 34)
        .background(Capsule().fill(Color(red: 0.082, green: 0.09, blue: 0.106)))
        .overlay(Capsule().stroke(tint == Color(white: 0.92) ? Color.white.opacity(0.12) : tint.opacity(0.6), lineWidth: 1))
    }
}

// MARK: 네온 (빛나는 선)

struct NeonCarView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    var body: some View {
        let b = L.body
        let grad = LinearGradient(colors: [Palette.neon, Palette.neon2], startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack(alignment: .topLeading) {
            CarShape().stroke(grad, lineWidth: 2)
                .shadow(color: Palette.neon.opacity(0.7), radius: 6)
                .shadow(color: Palette.neon2.opacity(0.4), radius: 14)
                .frame(width: b.width, height: b.height)
                .position(x: b.midX, y: b.midY)
            CarShape().stroke(Palette.neon.opacity(0.18), lineWidth: 1)
                .frame(width: b.width * 0.8, height: b.height * 0.86)
                .position(x: b.midX, y: b.midY)
            // 공기압: 바퀴 자리의 빛나는 상자
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                let h = L.tireH + 12
                NeonTire(i: i, height: h)
                    .position(x: left ? b.minX - 30 : b.maxX + 30, y: L.tireY[i / 2] - L.tireH / 2)
            }
            ForEach(0..<4, id: \.self) { i in DoorView(index: i, top: L.doorTop(i), height: L.doorH) }
            FrunkTrunk(L: L, frunkY: b.minY, trunkY: b.maxY, width: L.land ? 140 : 110)
        }
    }
}

private struct NeonTire: View {
    @EnvironmentObject var store: CarStore
    let i: Int
    let height: CGFloat
    var body: some View {
        let tint = store.tireTint(i)
        let edge = tint == Color(white: 0.92) ? Palette.neon.opacity(0.55) : tint
        VStack(spacing: 0) {
            Text(store.psi[i].map { String($0) } ?? "--").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(tint)
            Text("psi").font(.system(size: 9)).foregroundStyle(Color(red: 0.44, green: 0.46, blue: 0.5))
        }
        .frame(width: 56, height: max(48, height))
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.bg))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(edge, lineWidth: 1.5))
        .shadow(color: edge.opacity(0.35), radius: 7)
    }
}

// MARK: 링 (차 모양 없이 고리 + 게이지)

struct HaloView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    struct Geo { let c: CGPoint; let R: CGFloat; let sw: CGFloat }

    static func geo(_ L: ClusterLayout) -> Geo {
        let b = L.body
        if L.land {
            let R = b.height / 2 - 4
            return Geo(c: CGPoint(x: b.midX, y: b.midY), R: R, sw: 22)
        } else {
            let R = min(L.W / 2 - 76, b.height / 2 - 6)
            return Geo(c: CGPoint(x: b.midX, y: b.midY), R: R, sw: 20)
        }
    }

    /// 가로 모드: 고리 안 동그란 자켓 자리
    static func innerAlbum(_ L: ClusterLayout) -> CGRect {
        let g = geo(L)
        let d = (g.R - g.sw / 2 - 12) * 2
        return CGRect(x: g.c.x - d / 2, y: g.c.y - d / 2, width: d, height: d)
    }

    var body: some View {
        let g = Self.geo(L)
        // 조각: 이름, 시작·끝 각도(위 0°, 시계 방향), 상태, 동작
        let parts: [(String, Double, Double, PartState, Bool, () -> Void)] = [
            ("프렁크", -30, 30, store.frunkState, false, { store.tapFrunk() }),
            ("조수석", 36, 86, store.doorState(1), false, { store.tapDoor(1) }),
            ("뒤 오른쪽", 94, 144, store.doorState(3), false, { store.tapDoor(3) }),
            ("트렁크", 150, 210, store.trunkState, store.operable, { store.tapTrunk() }),
            ("뒤 왼쪽", 216, 266, store.doorState(2), false, { store.tapDoor(2) }),
            ("운전석", 274, 324, store.doorState(0), false, { store.tapDoor(0) }),
        ]
        ZStack(alignment: .topLeading) {
            Circle().fill(Color(red: 0.063, green: 0.071, blue: 0.082))
                .frame(width: (g.R - g.sw / 2 - 6) * 2, height: (g.R - g.sw / 2 - 6) * 2)
                .position(g.c)
            ForEach(0..<parts.count, id: \.self) { k in
                let p = parts[k]
                ArcButton(center: g.c, radius: g.R, width: g.sw, start: p.1, end: p.2, title: p.0,
                          state: p.3, tapWhenOpen: p.4, labelOut: L.land ? 30 : 20, action: p.5)
            }
            if !L.land {
                VStack(spacing: 4) {
                    Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold))
                    Text("앞").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color(red: 0.36, green: 0.38, blue: 0.41))
                .position(g.c)
            }
            // 공기압 게이지 (36~45, 10칸)
            let gx: CGFloat = L.land ? g.R + 118 : L.W / 2 - 46
            let gy: CGFloat = L.land ? g.R * 0.52 : g.R * 0.92
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0, front = i < 2
                SegmentGauge(i: i, radius: L.land ? 34 : 26)
                    .position(x: g.c.x + (left ? -gx : gx), y: g.c.y + (front ? -gy : gy))
            }
        }
    }
}

struct ArcShape: Shape {
    let center: CGPoint
    let radius: CGFloat
    let start: Double
    let end: Double
    func path(in _: CGRect) -> Path {
        var p = Path()
        // SwiftUI 각도: 0° = 오른쪽, 시계 방향 → 위 0° 기준으로 -90°
        p.addArc(center: center, radius: radius, startAngle: .degrees(start - 90), endAngle: .degrees(end - 90), clockwise: false)
        return p
    }
}

struct ArcButton: View {
    let center: CGPoint
    let radius: CGFloat
    let width: CGFloat
    let start: Double
    let end: Double
    let title: String
    let state: PartState
    let tapWhenOpen: Bool
    let labelOut: CGFloat
    let action: () -> Void
    @State private var blink = false

    var body: some View {
        let arc = ArcShape(center: center, radius: radius, start: start, end: end)
        let color: Color = state == .open ? Palette.blue
            : (state == .disabled ? Color(red: 0.12, green: 0.13, blue: 0.15) : Color(red: 0.23, green: 0.26, blue: 0.31))
        let mid = (start + end) / 2 * .pi / 180
        let lr = radius + width / 2 + labelOut - 14
        ZStack(alignment: .topLeading) {
            arc.stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .shadow(color: state == .open ? Palette.blue.opacity(0.6) : .clear, radius: 8)
            if state == .disabled {
                arc.stroke(Palette.part, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 4]))
            }
            if state == .busy {
                arc.stroke(Color.white.opacity(blink ? 0.9 : 0.25), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            Text(title)
                .font(.system(size: 11, weight: state == .disabled ? .regular : .semibold))
                .foregroundStyle(state == .open ? Color(red: 0.56, green: 0.71, blue: 1.0) : (state == .disabled ? Color(white: 0.35) : Palette.sub))
                .fixedSize()
                .position(x: center.x + lr * CGFloat(sin(mid)), y: center.y - lr * CGFloat(cos(mid)))
        }
        .contentShape(arc.path(in: .zero).strokedPath(StrokeStyle(lineWidth: width + 22, lineCap: .round)))
        .onTapGesture { if state == .enabled || (state == .open && tapWhenOpen) { action() } }
        .animation(.easeInOut(duration: 0.25), value: state)
        .onChange(of: state) { _, s in
            if s == .busy { withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true } }
            else { withAnimation(.default) { blink = false } }
        }
        .accessibilityElement()
        .accessibilityLabel(title + (state == .open ? " 열림" : (state == .disabled ? ", 지금은 누를 수 없음" : "")))
        .accessibilityAddTraits(.isButton)
    }
}

/// 공기압 게이지: 36부터 45까지 10칸, 1 psi마다 한 칸씩 채움
struct SegmentGauge: View {
    @EnvironmentObject var store: CarStore
    let i: Int
    let radius: CGFloat

    var body: some View {
        let v = store.psi[i]
        let filled = v.map { min(10, max(0, $0 - 35)) } ?? 0
        let tint = store.tireTint(i)
        let span = 270.0, gap = 4.0
        let seg = (span - gap * 9) / 10
        let c = CGPoint(x: radius + 6, y: radius + 6)
        ZStack {
            ForEach(0..<10, id: \.self) { k in
                let a0 = -135 + Double(k) * (seg + gap)
                ArcShape(center: c, radius: radius, start: a0, end: a0 + seg)
                    .stroke(k < filled ? tint : Color(red: 0.13, green: 0.145, blue: 0.17), style: StrokeStyle(lineWidth: 6, lineCap: .butt))
            }
            VStack(spacing: 0) {
                Text(v.map { String($0) } ?? "--").font(.system(size: radius * 0.66, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(tint)
                Text("psi").font(.system(size: 9)).foregroundStyle(Palette.sub)
            }
        }
        .frame(width: radius * 2 + 12, height: radius * 2 + 12)
        .animation(.easeInOut(duration: 0.4), value: filled)
    }
}
