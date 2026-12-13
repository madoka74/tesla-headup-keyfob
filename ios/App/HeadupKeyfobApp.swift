import SwiftUI

@main
struct HeadupKeyfobApp: App {
    @StateObject private var store = CarStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onAppear { store.setActive(true); TitaSniffer.shared.resume() }
        }
        .onChange(of: phase) { _, p in store.setActive(p == .active) }
    }
}
