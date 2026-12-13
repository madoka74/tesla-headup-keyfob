import SwiftUI

// MARK: 링 화면 (차 모양 없이 고리 + 게이지) — v1.0.9부터 테마는 이것 하나 (오른쪽 페이지)

struct HaloView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    struct Geo { let c: CGPoint; let R: CGFloat; let sw: CGFloat }

    static func geo(_ L: ClusterLayout) -> Geo {
        let b = L.body
        if L.land {
            let R = b.height / 2 - 4
            return Geo(c: CGPoint(x: b.midX, y: b.midY), R: R - 6, sw: 36)
        } else {
            // 모서리 공기압 게이지(반지름 34)와 6pt 이상 떨어지게
            let gx = L.W / 2 - ClusterLayout.edge - 34 * 1.12, gy = b.height * 0.33
            let maxOuter = (gx * gx + gy * gy).squareRoot() - 34 * 1.12 - 6
            let R = min(L.W / 2 - 82, b.height / 2 - 12, maxOuter - 17)
            return Geo(c: CGPoint(x: b.midX, y: b.midY), R: R, sw: 34)
        }
    }

    /// 가로 모드: 고리 안 동그란 자켓 자리
    /// 링 안쪽 빈 원 전체 (차 안 버튼 자리)
    static func cabinCircle(_ L: ClusterLayout) -> CGRect {
        let g = geo(L)
        let d = (g.R - g.sw / 2 - 4) * 2
        return CGRect(x: g.c.x - d / 2, y: g.c.y - d / 2, width: d, height: d)
    }

    static func innerAlbum(_ L: ClusterLayout) -> CGRect {
        let g = geo(L)
        let d = (g.R - g.sw / 2 - 12) * 2
        return CGRect(x: g.c.x - d / 2, y: g.c.y - d / 2, width: d, height: d)
    }

    var body: some View {
        let g = Self.geo(L)
        // 조각: 부품, 시작·끝 각도(위 0°, 시계 방향), 상태, 열린 채 누를 수 있는지, 동작 — 조각 사이 10° 틈
        let parts: [(Part, Double, Double, PartState, Bool, () -> Void)] = [
            (.frunk, -25, 25, store.frunkState, false, { store.tapFrunk() }),
            (.door(1), 35, 85, store.doorState(1), false, { store.tapDoor(1) }),
            (.door(3), 95, 145, store.doorState(3), false, { store.tapDoor(3) }),
            (.trunk, 155, 205, store.trunkState, store.operable, { store.tapTrunk() }),
            (.door(2), 215, 265, store.doorState(2), false, { store.tapDoor(2) }),
            (.door(0), 275, 325, store.doorState(0), false, { store.tapDoor(0) }),
        ]
        ZStack(alignment: .topLeading) {
            Circle().fill(Color(red: 0.063, green: 0.071, blue: 0.082))
                .frame(width: (g.R - g.sw / 2 - 6) * 2, height: (g.R - g.sw / 2 - 6) * 2)
                .position(g.c)
            ForEach(0..<parts.count, id: \.self) { k in
                let p = parts[k]
                ArcButton(center: g.c, radius: g.R, width: g.sw, start: p.1, end: p.2, part: p.0,
                          state: p.3, tapWhenOpen: p.4, action: p.5)
            }
            // 공기압 게이지 (36~45, 10칸)
            let gr: CGFloat = L.land ? 40 : 34
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                let p = L.tireCenter(i)
                let x = L.land ? p.x : (left ? ClusterLayout.edge + gr * 1.12 : L.W - ClusterLayout.edge - gr * 1.12)
                // 가로: 위쪽 게이지는 아이콘 줄(높이 44) 아래로, 아래쪽은 차 가운데 기준 대칭
                let fy = L.land ? max(L.wheelCY[0], ClusterLayout.iconRow + 4 + gr * 1.12) : L.wheelCY[0]
                let y = i < 2 ? fy : (L.land ? 2 * L.body.midY - fy : L.wheelCY[1])
                SegmentGauge(i: i, radius: gr)
                    .position(x: x, y: y)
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

/// 문·프렁크·트렁크 — 화면엔 아이콘만 (운전 중 한눈에)
enum Part {
    case frunk, trunk, door(Int)
    var title: String {
        switch self {
        case .frunk: return "프렁크"
        case .trunk: return "트렁크"
        case .door(let i): return ["운전석 문", "조수석 문", "뒤 왼쪽 문", "뒤 오른쪽 문"][i]
        }
    }
    /// 위에서 본 차에서 해당 문이 열린 모양 / 옆에서 본 차의 앞·뒤 열림
    var icon: String {
        switch self {
        case .frunk: return symbol("car.side.front.open", "arrow.up.square")
        case .trunk: return symbol("car.side.rear.open", "arrow.down.square")
        case .door(let i):
            let n = ["car.top.door.front.left.open", "car.top.door.front.right.open",
                     "car.top.door.rear.left.open", "car.top.door.rear.right.open"][i]
            return symbol(n, "door.left.hand.open")
        }
    }
}

/// 링 조각 버튼: 굵은 조각 + 또렷한 테두리, 조각끼리 10° 틈으로 분리, 가운데 아이콘
/// 비활성 = 어두운 바탕 + 점선 테두리 + 흐린 아이콘 / 활성 = 밝은 바탕 + 실선 / 보내는 중 = 테두리 깜빡임 / 열림 = 파랑
struct ArcButton: View {
    let center: CGPoint
    let radius: CGFloat
    let width: CGFloat
    let start: Double
    let end: Double
    let part: Part
    let state: PartState
    let tapWhenOpen: Bool
    let action: () -> Void
    @State private var blink = false

    var body: some View {
        // 둥근 끝이 틈을 먹지 않도록 끝 반지름만큼 각도를 줄임
        let cap = Double(width / 2 / radius) * 180 / .pi
        let arc = ArcShape(center: center, radius: radius, start: start + cap, end: end - cap)
        let band = arc.path(in: .zero).strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
        let fill: Color = state == .open ? Palette.blue
            : (state == .disabled ? Color(red: 0.10, green: 0.11, blue: 0.13) : Color(red: 0.25, green: 0.28, blue: 0.33))
        let edge: Color = state == .open ? Color(red: 0.62, green: 0.76, blue: 1.0)
            : (state == .disabled ? Color(white: 0.30) : Color.white.opacity(state == .busy && blink ? 0.95 : 0.55))
        let ink: Color = state == .open ? .white : (state == .disabled ? Color(white: 0.34) : Color(white: 0.96))
        let mid = (start + end) / 2 * .pi / 180
        ZStack(alignment: .topLeading) {
            band.fill(fill)
                .shadow(color: state == .open ? Palette.blue.opacity(0.65) : .clear, radius: 10)
            band.stroke(edge, style: StrokeStyle(lineWidth: state == .disabled ? 1.2 : 1.6, dash: state == .disabled ? [4, 4] : []))
            Image(systemName: part.icon)
                .font(.system(size: width * 0.62, weight: state == .disabled ? .regular : .semibold))
                .foregroundStyle(ink)
                .position(x: center.x + radius * CGFloat(sin(mid)), y: center.y - radius * CGFloat(cos(mid)))
        }
        .contentShape(arc.path(in: .zero).strokedPath(StrokeStyle(lineWidth: width + 22, lineCap: .round)))
        .onTapGesture { if state == .enabled || (state == .open && tapWhenOpen) { action() } }
        .animation(.easeInOut(duration: 0.25), value: state)
        .onChange(of: state) { _, s in
            if s == .busy { withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true } }
            else { withAnimation(.default) { blink = false } }
        }
        .accessibilityElement()
        .accessibilityLabel(part.title + (state == .open ? " 열림" : (state == .disabled ? ", 지금은 누를 수 없음" : "")))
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
        let alert = store.tireAlert(i)
        // 평소: 흐리게(채운 칸은 빈 칸과 구분되는 정도), 경고: 그 타이어만 선명한 노랑·빨강 + 빛
        let tint = alert ? store.tireTint(i) : Color.white.opacity(0.32)
        let empty = alert ? Color(red: 0.16, green: 0.175, blue: 0.2) : Color.white.opacity(0.07)
        let span = 270.0, gap = 4.0
        let seg = (span - gap * 9) / 10
        let c = CGPoint(x: radius + radius * 0.12, y: radius + radius * 0.12)
        ZStack {
            ForEach(0..<10, id: \.self) { k in
                let a0 = -135 + Double(k) * (seg + gap)
                ArcShape(center: c, radius: radius, start: a0, end: a0 + seg)
                    .stroke(k < filled ? tint : empty, style: StrokeStyle(lineWidth: radius * 0.2, lineCap: .butt))
            }
            VStack(spacing: 0) {
                Text(v.map { String($0) } ?? "--").font(.system(size: radius * 0.78, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(alert ? tint : Color.white.opacity(0.45))
                Text("psi").font(.system(size: radius * 0.28, weight: .medium)).foregroundStyle(Color.white.opacity(alert ? 0.7 : 0.3))
            }
        }
        .shadow(color: alert ? store.tireTint(i).opacity(0.7) : .clear, radius: 10)
        .frame(width: radius * 2.24, height: radius * 2.24)
        .animation(.easeInOut(duration: 0.4), value: filled)
        .animation(.easeInOut(duration: 0.4), value: alert)
    }
}
