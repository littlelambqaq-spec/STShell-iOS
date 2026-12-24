import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("auto_enter_last_server") private var autoEnterLastServer: Bool = false
    @AppStorage("active_server_url") private var activeServerURL: String = "http://192.168.50.237:8000/"
    @AppStorage("ad_block_enabled") private var adBlockEnabled: Bool = true
    @AppStorage("appearance_mode") private var appearanceMode: Int = 0
    @AppStorage("full_screen_island") private var fullScreenIsland: Bool = false

    @StateObject private var webController = WebViewController()
    @State private var hasEnteredSession: Bool = false
    @State private var didInitializeLaunchState: Bool = false
    @State private var showSettings: Bool = false

    private var resolvedColorScheme: ColorScheme? {
        switch appearanceMode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    private var statusBarColorScheme: ColorScheme? {
        if hasEnteredSession, !fullScreenIsland, let isLight = webController.isTopColorLight {
            return isLight ? .light : .dark
        }
        return resolvedColorScheme
    }

    var body: some View {
        Group {
            if hasEnteredSession {
                sessionView
            } else {
                SettingsView(
                    isHomeMode: true,
                    runningServerURL: "",
                    onSelectServer: { newURL in
                        activeServerURL = newURL
                        withAnimation(.easeInOut(duration: 0.22)) {
                            hasEnteredSession = true
                        }
                    },
                    onClearCache: {
                        webController.clearCache {}
                    }
                )
            }
        }
        .overlay(alignment: .top) {
            if !showSettings {
                InAppNotificationBannerOverlay()
            }
        }
        .preferredColorScheme(statusBarColorScheme)
        .onAppear {
            guard !didInitializeLaunchState else { return }
            didInitializeLaunchState = true
            if autoEnterLastServer && !activeServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hasEnteredSession = true
            }
        }
        .onChange(of: adBlockEnabled) { newValue in
            webController.applyAdBlock(enabled: newValue)
        }
        .onChange(of: fullScreenIsland) { isFull in
            if hasEnteredSession && !isFull {
                webController.scheduleTopColorSample(delay: 0.2)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                NotificationManager.shared.refreshAuthorizationStatus()
                if hasEnteredSession {
                    webController.scheduleTopColorSample(delay: 0.3)
                }
            } else if phase == .background {
                KeepAliveManager.shared.ensureActiveIfNeeded()
            }
        }
    }

    private var sessionView: some View {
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

            if webController.isLoading && webController.loadErrorMessage == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(1.1)
                    Text("正在连接酒馆…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .allowsHitTesting(false)
            }

            if let errorMsg = webController.loadErrorMessage {
                connectionErrorOverlay(message: errorMsg)
            }

            FloatingSettingsButton {
                showSettings = true
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            webController.scheduleTopColorSample(delay: 0.25)
        }) {
            SettingsView(
                isHomeMode: false,
                runningServerURL: activeServerURL,
                onSelectServer: { newURL in
                    activeServerURL = newURL
                    webController.load(urlString: newURL)
                },
                onContinueSession: {
                    showSettings = false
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
            .overlay(alignment: .top) {
                InAppNotificationBannerOverlay()
            }
            .preferredColorScheme(resolvedColorScheme)
        }
    }

    private func connectionErrorOverlay(message: String) -> some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("暂时无法连接到酒馆")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(activeServerURL)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("请确认电脑端酒馆已启动，且手机与电脑在同一局域网并允许本地网络访问。\n(\(message))")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                HStack(spacing: 12) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            hasEnteredSession = false
                        }
                    } label: {
                        Text("返回选酒馆")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                            .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        webController.reload()
                    } label: {
                        Text("重新连接")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Color.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(24)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .padding(.horizontal, 28)
        }
    }
}
