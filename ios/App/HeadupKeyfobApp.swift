import SwiftUI

@main
struct HeadupKeyfobApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = CarStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainView()
                .keepLandscape()      // v1.0.22: 폰을 세로로 들면 화면도 세로(홈 밀기용), 내용은 가로 그대로
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onAppear { store.setActive(true); TitaSniffer.shared.resume(); OrientationKeeper.shared.start() }
        }
        .onChange(of: phase) { _, p in
            store.setActive(p == .active)
            if p == .active { OrientationKeeper.shared.start() } else { OrientationKeeper.shared.stop() }
        }
    }
}
