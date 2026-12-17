import SwiftUI
import UIKit
import CoreMotion

// v1.0.22: 폰을 실제로 세로로 들면 화면 방향도 세로로 (형선 님 요청)
// 예전엔 가로로만 고정이라, 거치대에서 떼어 세로로 들고 아래에서 위로 밀어 앱을 나가려 하면
// iOS는 그 변을 '가로 화면의 옆변'으로 보고 홈 밀기로 받지 않아서 앱의 좌우 밀기(왕눈이 ↔ 링)가 먼저 잡혔음.
// 이제 가속도계로 폰이 실제로 세로로 서 있으면 화면 방향을 세로로 바꿔 줌 → 홈 표시줄이 실제 아래로 가서 홈 밀기가 그대로 됨.
// 내용은 가로 화면 그대로 보이게 반대로 90도 돌려 그림 (KeepLandscape). 폰이 다시 가로면 예전처럼 가로로 고정.

final class OrientationKeeper: ObservableObject {
    static let shared = OrientationKeeper()

    /// 지금 허락하는 화면 방향 (AppDelegate가 iOS에 알려 줌)
    private(set) var mask: UIInterfaceOrientationMask = .landscape
    /// 세로 화면일 때 가로 내용을 돌릴 각도: 마지막으로 가로였던 방향 그대로 보이게 (+90 = 폰 오른쪽 변이 위였음)
    @Published private(set) var angle: Double = 90

    private let motion = CMMotionManager()
    private var gx = 0.0, gy = 0.0

    func start() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.2
        motion.startAccelerometerUpdates(to: .main) { [weak self] d, _ in
            guard let self, let a = d?.acceleration else { return }
            // 흔들림을 걸러 중력 방향만 봄
            self.gx += (a.x - self.gx) * 0.3
            self.gy += (a.y - self.gy) * 0.3
            self.update()
        }
    }

    func stop() { motion.stopAccelerometerUpdates() }

    private func update() {
        let ax = abs(gx), ay = abs(gy)
        var want = mask
        if ay > 0.75 && ay > ax * 1.8 && gy < 0 {
            want = .portrait                          // 바로 세워 듦 (거꾸로는 빼고)
        } else if ax > 0.75 && ax > ay * 1.8 {
            want = .landscape                         // 가로 (거치대)
            let a: Double = gx < 0 ? 90 : -90         // 폰 오른쪽 변이 위면 중력은 왼쪽(−x) → 내용을 시계 방향 90도
            if a != angle { angle = a }
        }
        // 그 사이(눕힘·비스듬)는 지금 방향 그대로
        guard want != mask else { return }
        mask = want
        apply()
    }

    private func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationKeeper.shared.mask
    }
}

/// 세로 화면이 되면 가로 내용을 그대로 보이게 돌려 그림. 가로 화면이면 아무것도 안 함
struct KeepLandscape: ViewModifier {
    @ObservedObject private var keeper = OrientationKeeper.shared

    func body(content: Content) -> some View {
        GeometryReader { g in
            let ins = g.safeAreaInsets
            let W = g.size.width + ins.leading + ins.trailing
            let H = g.size.height + ins.top + ins.bottom
            if H > W {
                // 세로: 가로 크기(H × W)로 그리고 돌림. 섬(위)과 홈 표시줄(아래)이 오는 쪽만 비움
                let cw = keeper.angle > 0
                content
                    .padding(.leading, cw ? ins.top : ins.bottom)
                    .padding(.trailing, cw ? ins.bottom : ins.top)
                    .frame(width: H, height: W)
                    .rotationEffect(.degrees(keeper.angle))
                    .position(x: W / 2, y: H / 2)
                    .ignoresSafeArea()
            } else {
                content
            }
        }
    }
}

extension View {
    func keepLandscape() -> some View { modifier(KeepLandscape()) }
}
