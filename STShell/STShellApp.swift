import SwiftUI
import UIKit

@main
struct STShellApp: App {
    @AppStorage("keep_alive_enabled") private var keepAliveEnabled: Bool = true
    @AppStorage("mix_with_music_enabled") private var mixWithMusicEnabled: Bool = true
    @AppStorage("keep_screen_on") private var keepScreenOn: Bool = false

    init() {
        NotificationManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = keepScreenOn
                    KeepAliveManager.shared.update(
                        keepAlive: keepAliveEnabled,
                        mixWithMusic: mixWithMusicEnabled
                    )
                }
        }
    }
}
