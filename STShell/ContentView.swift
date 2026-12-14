import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("active_server_url") private var activeServerURL: String = "http://192.168.50.237:8000/"
    @AppStorage("ad_block_enabled") private var adBlockEnabled: Bool = true
    @AppStorage("appearance_mode") private var appearanceMode: Int = 0
    @AppStorage("full_screen_island") private var fullScreenIsland: Bool = false

    @StateObject private var webController = WebViewController()
    @State private var showSettings: Bool = false

    private var resolvedColorScheme: ColorScheme? {
        switch appearanceMode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    // Automatically match status bar text (time/battery/signal) to sampled Dynamic Island background:
    // beige/white top bar -> crisp black text; dark top bar -> white text.
    private var statusBarColorScheme: ColorScheme? {
        if !fullScreenIsland, let isLight = webController.isTopColorLight {
            return isLight ? .light : .dark
        }
        return resolvedColorScheme
    }

    var body: some View {
        ZStack {
            webController.sampledTopColor
                .ignoresSafeArea()

            if fullScreenIsland {
                WebViewContainer(
                    urlString: activeServerURL,
                    adBlockEnabled: adBlockEnabled,
                    appearanceMode: appearanceMode,
                    controller: webController
                )
                .ignoresSafeArea()
            } else {
                WebViewContainer(
                    urlString: activeServerURL,
                    adBlockEnabled: adBlockEnabled,
                    appearanceMode: appearanceMode,
                    controller: webController
                )
                .ignoresSafeArea(edges: [.bottom, .horizontal])
            }

            FloatingSettingsButton {
                showSettings = true
            }
        }
        .preferredColorScheme(statusBarColorScheme)
        .onChange(of: adBlockEnabled) { newValue in
            webController.applyAdBlock(enabled: newValue)
        }
        .onChange(of: fullScreenIsland) { isFull in
            if !isFull {
                webController.scheduleTopColorSample(delay: 0.2)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                webController.scheduleTopColorSample(delay: 0.3)
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            webController.scheduleTopColorSample(delay: 0.25)
        }) {
            SettingsView(
                onSelectServer: { newURL in
                    webController.load(urlString: newURL)
                },
                onReloadWebView: {
                    webController.reload()
                },
                onClearCache: {
                    webController.clearCache {
                        webController.reload()
                    }
                },
                onResampleTopColor: {
                    webController.scheduleTopColorSample(delay: 0.25)
                }
            )
            .preferredColorScheme(resolvedColorScheme)
        }
    }
}
