import SwiftUI

@main
struct STShellApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var settings = AppSettings.shared
    @StateObject private var keepAlive = KeepAliveManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
                    if settings.keepAliveEnabled {
                        keepAlive.start(mixWithOthers: settings.allowMixWithMusic)
                    }
                }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .background && settings.keepAliveEnabled {
                keepAlive.start(mixWithOthers: settings.allowMixWithMusic)
            } else if newPhase == .active {
                UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
                if settings.keepAliveEnabled && !keepAlive.isRunning {
                    keepAlive.start(mixWithOthers: settings.allowMixWithMusic)
                }
            }
        }
    }
}
