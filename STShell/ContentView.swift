import SwiftUI

struct ContentView: View {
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

    var body: some View {
        ZStack {
            webController.sampledTopColor
                .ignoresSafeArea()

            if fullScreenIsland {
                WebViewContainer(
                    urlString: activeServerURL,
                    adBlockEnabled: adBlockEnabled,
                    controller: webController
                )
                .ignoresSafeArea()
            } else {
                WebViewContainer(
                    urlString: activeServerURL,
                    adBlockEnabled: adBlockEnabled,
                    controller: webController
                )
                .ignoresSafeArea(edges: [.bottom, .horizontal])
            }

            FloatingSettingsButton {
                showSettings = true
            }
        }
        .preferredColorScheme(resolvedColorScheme)
        .onChange(of: adBlockEnabled) { newValue in
            webController.applyAdBlock(enabled: newValue)
        }
        .sheet(isPresented: $showSettings) {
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
                }
            )
            .preferredColorScheme(resolvedColorScheme)
        }
    }
}
