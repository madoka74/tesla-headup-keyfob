import SwiftUI

// MARK: 배치 계산 (세로: 위 차·아래 자켓 / 가로: 넓게 늘린 차 가운데 자켓)

struct ClusterLayout {
    let land: Bool
    let body: CGRect
    let album: CGRect
    let bt: CGPoint
    let gear: CGPoint

    init(W: CGFloat, H: CGFloat, ins: EdgeInsets) {
        land = W > H
        if !land {
            let side = (W * 0.22).rounded()
            var size = W - 28
            let topRow: CGFloat = 40, gapB: CGFloat = 40
            var avail = H - ins.top - ins.bottom - size - gapB - topRow
            if avail - 18 < 230 { size -= (230 - (avail - 18)); avail = 230 + 18 }   // 작은 화면: 자켓을 줄여 차 높이 확보
            let b = CGRect(x: side, y: ins.top + topRow + 18, width: W - side * 2, height: avail - 18)
            body = b
            album = CGRect(x: (W - size) / 2, y: b.maxY + gapB, width: size, height: size)
            bt = CGPoint(x: 32, y: ins.top + 16)
            gear = CGPoint(x: W - 33, y: ins.top + 13)
        } else {
            let top = ins.top + 26
            let bh = H - ins.bottom - top - 14
            let a = bh - 60
            let bw = a + 230
            body = CGRect(x: (W - bw) / 2, y: top, width: bw, height: bh)
            album = CGRect(x: (W - a) / 2, y: top + 30, width: a, height: a)
            bt = CGPoint(x: ins.leading + 16, y: 26)
            gear = CGPoint(x: W - ins.trailing - 15, y: 25)
        }
    }

    var wheelH: CGFloat { (body.height * 0.15).rounded() }
    var wheelY: [CGFloat] { [body.minY + body.height * 0.14, body.minY + body.height * 0.86 - wheelH] }
    var doorH: CGFloat { body.height * 0.17 }
    /// 문 위쪽 끝(경첩) 위치: 0 운전석 1 조수석 2 뒤 왼쪽 3 뒤 오른쪽
    func doorTop(_ i: Int) -> CGPoint {
        let y0 = body.minY + body.height * 0.33
        let y = (i < 2) ? y0 : y0 + doorH + 8
        let x = (i % 2 == 0) ? body.minX : body.maxX
        return CGPoint(x: x, y: y)
    }
    var pillW: CGFloat { land ? 150 : 120 }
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
}

struct MainView: View {
    @EnvironmentObject var store: CarStore
    @State private var showSettings = false

    var body: some View {
        GeometryReader { g in
            let ins = g.safeAreaInsets
            let W = g.size.width + ins.leading + ins.trailing
            let H = g.size.height + ins.top + ins.bottom
            let L = ClusterLayout(W: W, H: H, ins: ins)
            ZStack(alignment: .topLeading) {
                Palette.bg
                CarView(L: L)
                AlbumView(rect: L.album, big: L.album.width > 320)
                    .frame(width: L.album.width, height: L.album.height)
                    .position(x: L.album.midX, y: L.album.midY)
                LinkIcon(state: store.link).position(L.bt)
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 21, weight: .regular)).foregroundStyle(Palette.sub)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("설정")
                .position(L.gear)
                if store.speeding { SpeedingGlow().allowsHitTesting(false) }
            }
            .frame(width: W, height: H)
            .offset(x: -ins.leading, y: -ins.top)
            .animation(.spring(response: 0.6, dampingFraction: 0.86), value: L.land)
        }
        .background(Palette.bg.ignoresSafeArea())
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }
}

// MARK: 차 (앞이 위)

struct CarView: View {
    @EnvironmentObject var store: CarStore
    let L: ClusterLayout

    var body: some View {
        let b = L.body
        let rTop = min(L.land ? 130 : 96, b.width / 2), rBot = min(L.land ? 96 : 64, b.width / 2)
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: rTop, bottomLeadingRadius: rBot,
                                   bottomTrailingRadius: rBot, topTrailingRadius: rTop, style: .continuous)
                .fill(Palette.body)
                .overlay(UnevenRoundedRectangle(topLeadingRadius: rTop, bottomLeadingRadius: rBot,
                                                bottomTrailingRadius: rBot, topTrailingRadius: rTop, style: .continuous)
                    .stroke(Palette.line, lineWidth: 2))
                .frame(width: b.width, height: b.height)
                .position(x: b.midX, y: b.midY)

            // 세로 모드: 앞·지붕·뒤 유리 (가로 모드는 그 자리에 자켓)
            if !L.land {
                glass(CGRect(x: b.minX + 22, y: b.minY + b.height * 0.2, width: b.width - 44, height: b.height * 0.2), r: 22)
                glass(CGRect(x: b.minX + 26, y: b.minY + b.height * 0.43, width: b.width - 52, height: b.height * 0.3), r: 14)
                glass(CGRect(x: b.minX + 30, y: b.minY + b.height * 0.76, width: b.width - 60, height: b.height * 0.08), r: 10)
                    .transition(.opacity)
            }

            // 바퀴 + 공기압(차 밖)
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0
                let y = L.wheelY[i / 2]
                RoundedRectangle(cornerRadius: 5).fill(Palette.part)
                    .frame(width: 10, height: L.wheelH)
                    .position(x: left ? b.minX - 2 : b.maxX + 2, y: y + L.wheelH / 2)
                TireLabel(psi: store.tires[i], warn: store.tireWarn[i], alignRight: left)
                    .frame(width: 76, height: 50, alignment: left ? .trailing : .leading)
                    .position(x: left ? b.minX - 18 - 38 : b.maxX + 18 + 38, y: y + L.wheelH / 2)
            }

            // 문 4개
            ForEach(0..<4, id: \.self) { i in
                DoorView(index: i, top: L.doorTop(i), height: L.doorH)
            }

            // 프렁크(앞) · 트렁크(뒤)
            PillButton(title: store.isOpen(store.frunk) ? "프렁크 열림" : "프렁크",
                       on: store.isOpen(store.frunk), busy: store.pendingFrunk) { store.tapFrunk() }
                .frame(width: L.pillW, height: 40)
                .position(x: b.midX, y: b.minY + 1)
            PillButton(title: store.isOpen(store.trunk) ? "트렁크 열림" : "트렁크",
                       on: store.isOpen(store.trunk), busy: store.pendingTrunk) { store.tapTrunk() }
                .frame(width: L.pillW, height: 40)
                .position(x: b.midX, y: b.maxY - 1)
        }
    }

    private func glass(_ r: CGRect, r radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Palette.glass)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 1))
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
    }
}

struct DoorView: View {
    @EnvironmentObject var store: CarStore
    let index: Int
    let top: CGPoint
    let height: CGFloat
    @State private var blink = false

    var body: some View {
        let open = store.isOpen(store.doors[index])
        let busy = store.pendingDoors.contains(index)
        let left = index % 2 == 0
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(open ? Palette.blue : Palette.part)
                .shadow(color: open ? Palette.blue.opacity(0.6) : .clear, radius: 9)
                .frame(width: 10, height: height)
                .opacity(busy ? (blink ? 0.35 : 1) : 1)
                .rotationEffect(.degrees(open ? (left ? 32 : -32) : 0), anchor: .top)
                .animation(.spring(response: 0.45, dampingFraction: 0.7), value: open)
        }
        .frame(width: 56, height: height + 12)
        .contentShape(Rectangle())
        .onTapGesture { store.tapDoor(index) }
        .position(x: top.x, y: top.y + height / 2)
        .accessibilityLabel(["운전석 문", "조수석 문", "뒷좌석 왼쪽 문", "뒷좌석 오른쪽 문"][index] + (open ? " 열림" : " 열기"))
        .accessibilityAddTraits(.isButton)
        .onChange(of: busy) { _, b in
            if b { withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true } }
            else { withAnimation(.default) { blink = false } }
        }
    }
}

struct PillButton: View {
    let title: String
    let on: Bool
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: on ? .bold : .medium))
                .foregroundStyle(on ? Color(red: 0.02, green: 0.07, blue: 0.16) : Color(white: 0.79))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Capsule().fill(on ? Palette.blue : Palette.pill))
                .overlay(Capsule().stroke(on ? Palette.blue : Palette.part, lineWidth: 1))
                .opacity(busy ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: on)
    }
}

struct TireLabel: View {
    let psi: Double?
    let warn: Bool
    let alignRight: Bool

    var body: some View {
        VStack(alignment: alignRight ? .trailing : .leading, spacing: 1) {
            Text(psi.map { String(Int($0.rounded())) } ?? "--")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(warn ? Palette.amber : Color(white: 0.92))
            Text("psi").font(.system(size: 12)).foregroundStyle(Palette.sub)
        }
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

// MARK: 앨범 자켓 + 곡 정보(자켓 안)

struct AlbumView: View {
    @EnvironmentObject var store: CarStore
    let rect: CGRect
    let big: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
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
                LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                    .frame(height: rect.height * 0.46)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                VStack(alignment: .leading, spacing: 3) {
                    Marquee(text: store.title, size: big ? 24 : 20, weight: .bold, color: .white)
                        .id(store.title)
                    Marquee(text: [store.artist, store.album].filter { !$0.isEmpty }.joined(separator: " · "),
                            size: big ? 15 : 13, weight: .regular, color: Color(white: 0.85))
                        .id(store.artist + store.album)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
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
    @State private var go = false

    var body: some View {
        GeometryReader { g in
            let over = max(0, textW - g.size.width)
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
                .offset(x: go ? -over : 0)
                .animation(over > 0 ? Animation.easeInOut(duration: Double(over) / 26 + 1.2).delay(1.6).repeatForever(autoreverses: true) : nil,
                           value: go)
                .onAppear { DispatchQueue.main.async { go = true } }
        }
        .frame(height: size * 1.3)
        .clipped()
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
