import SwiftUI
import PhotosUI
import UIKit

struct ServerItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var url: String
}

private enum ModernPalette {
    static let pageBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
            : UIColor(red: 0.965, green: 0.965, blue: 0.97, alpha: 1)
    })

    static let cardBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1)
            : UIColor.white
    })

    static let inkAccent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1)
            : UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    })

    static let inkButtonText = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor.black : UIColor.white
    })

    static let pillTrack = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.05)
    })

    static let hairline = Color.primary.opacity(0.06)
}

struct MinimalInkToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn ? ModernPalette.inkAccent : Color.primary.opacity(0.14))
                    .frame(width: 48, height: 28)

                Circle()
                    .fill(configuration.isOn ? ModernPalette.inkButtonText : Color.white)
                    .frame(width: 22, height: 22)
                    .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    .padding(3)
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.8), value: configuration.isOn)
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                configuration.isOn.toggle()
            }
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("auto_enter_last_server") private var autoEnterLastServer: Bool = false
    @AppStorage("keep_alive_enabled") private var keepAliveEnabled: Bool = true
    @AppStorage("mix_with_music_enabled") private var mixWithMusicEnabled: Bool = true
    @AppStorage("keep_screen_on") private var keepScreenOn: Bool = false
    @AppStorage(NotificationManager.genNotifyKey) private var genNotifyEnabled: Bool = true
    @AppStorage(NotificationManager.errNotifyKey) private var errNotifyEnabled: Bool = true
    @AppStorage("ad_block_enabled") private var adBlockEnabled: Bool = true
    @AppStorage("appearance_mode") private var appearanceMode: Int = 0
    @AppStorage("full_screen_island") private var fullScreenIsland: Bool = false
    @AppStorage("custom_fab_image_data") private var customImageData: Data?
    @AppStorage("fab_size") private var fabSize: Double = 48.0
    @AppStorage("active_server_url") private var activeServerURL: String = "http://192.168.50.237:8000/"
    @AppStorage("saved_servers_json") private var savedServersJSON: String = ""

    @ObservedObject private var notificationManager = NotificationManager.shared

    /// true when displayed directly as the launch/home menu before entering a server
    var isHomeMode: Bool = false
    /// Currently running server URL (only non-empty when a session is active)
    var runningServerURL: String = ""

    var onSelectServer: ((String) -> Void)?
    var onContinueSession: (() -> Void)?
    var onReloadWebView: (() -> Void)?
    var onClearCache: (() -> Void)?
    var onResampleTopColor: (() -> Void)?

    @State private var servers: [ServerItem] = []
    @State private var showingServerEditor = false
    @State private var editingServerID: UUID?
    @State private var editorServerName = ""
    @State private var editorServerURL = "http://"
    @State private var showingFloatingStyleSheet = false
    @State private var cacheClearedToast = false
    @State private var testAlertToast = false

    var body: some View {
        ZStack(alignment: .top) {
            ModernPalette.pageBackground.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    headerBar
                    serverCardsSection

                    sectionGroup(title: "进入酒馆") {
                        toggleRow(
                            title: "自动进入",
                            subtitle: "关闭时每次打开 App 先进入此菜单选酒馆；开启则自动打开上次使用的酒馆",
                            isOn: $autoEnterLastServer
                        )
                        divider
                        toggleRow(
                            title: "网页防广告拦截",
                            subtitle: "拦截常见网页广告、横幅与第三方弹窗跳转",
                            isOn: $adBlockEnabled
                        )
                    }

                    sectionGroup(title: "后台保活与防休眠") {
                        toggleRow(
                            title: "后台强力保活",
                            subtitle: keepAliveEnabled
                                ? "运行中（锁屏可见播放器，不断联）"
                                : "开启后切后台保持酒馆长连接不断线",
                            isOn: $keepAliveEnabled
                        )
                        divider
                        toggleRow(
                            title: "允许与音乐 App 同时播放",
                            subtitle: "开启后不打断听歌，但锁屏不会显示保活播放器",
                            isOn: $mixWithMusicEnabled
                        )
                        divider
                        toggleRow(
                            title: "屏幕常亮",
                            subtitle: "阅读长文或等待回复时不自动熄屏",
                            isOn: $keepScreenOn
                        )
                    }

                    sectionGroup(title: "提醒通知") {
                        toggleRow(
                            title: "生成完成提醒",
                            subtitle: "酒馆 AI 回复生成完毕时弹出系统顶部横幅与提示音",
                            isOn: $genNotifyEnabled
                        )
                        divider
                        toggleRow(
                            title: "报错异常提醒",
                            subtitle: "接口报错、流式中断或后台断联时立刻弹出横幅提醒",
                            isOn: $errNotifyEnabled
                        )
                        divider
                        notificationTestRow
                    }

                    sectionGroup(title: "外观与全屏显示") {
                        appearanceRow
                        divider
                        toggleRow(
                            title: "网页铺满灵动岛",
                            subtitle: "关闭时实时吸取酒馆顶部实际颜色（米色/白色均无缝同步）",
                            isOn: $fullScreenIsland
                        )
                    }

                    sectionGroup(title: "悬浮球") {
                        floatingAvatarRow
                    }

                    sectionGroup(title: "网页工具") {
                        if !isHomeMode {
                            actionPillRow(
                                title: "刷新当前网页",
                                subtitle: "重新加载酒馆会话页面",
                                buttonText: "立即刷新"
                            ) {
                                onReloadWebView?()
                                dismiss()
                            }
                            divider
                        }
                        actionPillRow(
                            title: "清理网页缓存",
                            subtitle: cacheClearedToast ? "缓存已清理完成" : "解决主题样式未生效或页面卡顿",
                            buttonText: "清理"
                        ) {
                            onClearCache?()
                            withAnimation { cacheClearedToast = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation { cacheClearedToast = false }
                            }
                        }
                    }

                    Text("不同酒馆的登录信息会分开保存")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                        .padding(.bottom, 28)
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
            }
        }
        .onAppear {
            loadServers()
            notificationManager.refreshAuthorizationStatus()
        }
        .onChange(of: keepScreenOn) { newValue in
            UIApplication.shared.isIdleTimerDisabled = newValue
        }
        .onChange(of: keepAliveEnabled) { newValue in
            KeepAliveManager.shared.update(keepAlive: newValue, mixWithMusic: mixWithMusicEnabled)
        }
        .onChange(of: mixWithMusicEnabled) { newValue in
            KeepAliveManager.shared.update(keepAlive: keepAliveEnabled, mixWithMusic: newValue)
        }
        .onChange(of: genNotifyEnabled) { newValue in
            if newValue {
                notificationManager.requestPermissionIfNeeded()
            }
        }
        .onChange(of: errNotifyEnabled) { newValue in
            if newValue {
                notificationManager.requestPermissionIfNeeded()
            }
        }
        .alert(editingServerID == nil ? "添加酒馆地址" : "编辑酒馆地址", isPresented: $showingServerEditor) {
            TextField("名称（如：家里电脑）", text: $editorServerName)
            TextField("地址（如：http://192.168.50.237:8000/）", text: $editorServerURL)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            Button("取消", role: .cancel) {}
            Button("保存") {
                saveEditedServer()
            }
        }
        .sheet(isPresented: $showingFloatingStyleSheet) {
            FloatingStyleEditorSheet(customImageData: $customImageData, fabSize: $fabSize)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("柏宝阁")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.primary)

            Spacer()

            Button {
                editingServerID = nil
                editorServerName = ""
                editorServerURL = "http://"
                showingServerEditor = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("添加")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(ModernPalette.inkButtonText)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(ModernPalette.inkAccent, in: Capsule())
            }
            .buttonStyle(.plain)

            if !isHomeMode {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .background(ModernPalette.pillTrack, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 2)
    }

    private var serverCardsSection: some View {
        VStack(spacing: 10) {
            ForEach(servers) { server in
                let isRunning = !isHomeMode && !runningServerURL.isEmpty && normalizeURL(server.url) == normalizeURL(runningServerURL)
                let isLastUsed = isHomeMode && normalizeURL(server.url) == normalizeURL(activeServerURL)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(server.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)

                            if isRunning {
                                Text("正在运行")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.25))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color(red: 0.12, green: 0.56, blue: 0.25).opacity(0.12), in: Capsule())
                            } else if isLastUsed {
                                Text("上次使用")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(ModernPalette.pillTrack, in: Capsule())
                            }
                        }

                        Text(server.url)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(isRunning ? "点击继续当前会话" : (isHomeMode ? "点击进入此酒馆" : "点击切换到此酒馆"))
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 1)
                    }

                    Spacer()

                    Menu {
                        Button(isRunning ? "继续当前会话" : "进入此酒馆") {
                            handleServerTap(server, isRunning: isRunning)
                        }
                        Button("编辑") {
                            editingServerID = server.id
                            editorServerName = server.name
                            editorServerURL = server.url
                            showingServerEditor = true
                        }
                        if servers.count > 1 {
                            Button("删除", role: .destructive) {
                                deleteServer(server)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .rotationEffect(.degrees(90))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
                .background(ModernPalette.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke((isRunning || isLastUsed) ? Color.primary.opacity(0.14) : ModernPalette.hairline, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    handleServerTap(server, isRunning: isRunning)
                }
            }
        }
    }

    private func sectionGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(ModernPalette.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(ModernPalette.hairline, lineWidth: 1)
            )
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(ModernPalette.hairline)
            .frame(height: 0.6)
            .padding(.horizontal, 18)
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(MinimalInkToggleStyle())
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var notificationTestRow: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 3) {
                Text("通知测试与横幅权限")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                Text(testAlertToast ? "已发送测试提醒，请查看屏幕顶部横幅" : notificationManager.statusSubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Button {
                    notificationManager.openSystemNotificationSettings()
                } label: {
                    Text("横幅设置")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(ModernPalette.cardBackground, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    notificationManager.sendTestNotification()
                    withAnimation { testAlertToast = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation { testAlertToast = false }
                    }
                } label: {
                    Text("发送测试")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ModernPalette.inkButtonText)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 7)
                        .background(ModernPalette.inkAccent, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var appearanceRow: some View {
        HStack(spacing: 12) {
            Text("界面外观")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)

            Spacer()

            HStack(spacing: 2) {
                appearanceOption(title: "跟随系统", tag: 0)
                appearanceOption(title: "日间", tag: 1)
                appearanceOption(title: "夜间", tag: 2)
            }
            .padding(3)
            .background(ModernPalette.pillTrack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func appearanceOption(title: String, tag: Int) -> some View {
        let selected = appearanceMode == tag
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                appearanceMode = tag
            }
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? ModernPalette.cardBackground : Color.clear)
                        .shadow(color: selected ? Color.black.opacity(0.06) : .clear, radius: 2, y: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var floatingAvatarRow: some View {
        Button {
            showingFloatingStyleSheet = true
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("悬浮球样式")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                    Text("自定义图标与大小，支持智能半贴边")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Group {
                    if let data = customImageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            ModernPalette.pillTrack
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(Circle().stroke(ModernPalette.hairline, lineWidth: 1))

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func actionPillRow(title: String, subtitle: String, buttonText: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: action) {
                Text(buttonText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(ModernPalette.cardBackground, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func loadServers() {
        if let data = savedServersJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([ServerItem].self, from: data),
           !decoded.isEmpty {
            servers = decoded
        } else {
            servers = [
                ServerItem(name: "家里电脑", url: activeServerURL)
            ]
            saveServers()
        }
    }

    private func saveServers() {
        if let data = try? JSONEncoder().encode(servers),
           let str = String(data: data, encoding: .utf8) {
            savedServersJSON = str
        }
    }

    private func saveEditedServer() {
        let trimmedURL = editorServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let name = editorServerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "酒馆服务器"
            : editorServerName.trimmingCharacters(in: .whitespacesAndNewlines)

        if let id = editingServerID, let idx = servers.firstIndex(where: { $0.id == id }) {
            let wasRunning = !isHomeMode && normalizeURL(servers[idx].url) == normalizeURL(runningServerURL)
            servers[idx].name = name
            servers[idx].url = trimmedURL
            saveServers()
            if wasRunning {
                selectServer(servers[idx])
            }
        } else {
            let item = ServerItem(name: name, url: trimmedURL)
            servers.append(item)
            saveServers()
        }
    }

    private func handleServerTap(_ server: ServerItem, isRunning: Bool) {
        if isRunning {
            onContinueSession?()
            dismiss()
        } else {
            selectServer(server)
        }
    }

    private func selectServer(_ server: ServerItem) {
        activeServerURL = server.url
        onSelectServer?(server.url)
        if !isHomeMode {
            dismiss()
        }
    }

    private func deleteServer(_ server: ServerItem) {
        servers.removeAll { $0.id == server.id }
        saveServers()
        if normalizeURL(activeServerURL) == normalizeURL(server.url), let first = servers.first {
            activeServerURL = first.url
        }
    }

    private func normalizeURL(_ url: String) -> String {
        url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private struct FloatingStyleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var customImageData: Data?
    @Binding var fabSize: Double
    @State private var selectedItem: PhotosPickerItem?

    var body: some View {
        ZStack {
            ModernPalette.pageBackground.ignoresSafeArea()

            VStack(spacing: 20) {
                HStack {
                    Text("悬浮球样式")
                        .font(.system(size: 20, weight: .bold))
                    Spacer()
                    Button("完成") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                ZStack {
                    if let data = customImageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: CGFloat(fabSize), height: CGFloat(fabSize))
                            .clipShape(Circle())
                    } else {
                        Circle()
                            .fill(ModernPalette.cardBackground)
                            .frame(width: CGFloat(fabSize), height: CGFloat(fabSize))
                            .overlay(
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: CGFloat(fabSize) * 0.38, weight: .semibold))
                                    .foregroundStyle(.primary)
                            )
                    }
                }
                .overlay(Circle().stroke(Color.primary.opacity(0.14), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
                .frame(height: 82)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("悬浮球大小")
                            .font(.system(size: 15, weight: .medium))
                        Spacer()
                        Text("\(Int(fabSize)) pt")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $fabSize, in: 38...64, step: 2)
                        .tint(ModernPalette.inkAccent)
                }
                .padding(16)
                .background(ModernPalette.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                HStack(spacing: 12) {
                    PhotosPicker(selection: $selectedItem, matching: .images) {
                        Text("从相册选图")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ModernPalette.inkButtonText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(ModernPalette.inkAccent, in: Capsule())
                    }

                    if customImageData != nil {
                        Button {
                            customImageData = nil
                        } label: {
                            Text("恢复默认")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 13)
                                .background(ModernPalette.cardBackground, in: Capsule())
                                .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()
            }
            .padding(20)
        }
        .onChange(of: selectedItem) { newItem in
            guard let newItem = newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        customImageData = data
                    }
                }
            }
        }
    }
}
