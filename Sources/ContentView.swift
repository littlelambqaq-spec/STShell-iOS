import SwiftUI

struct ContentView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var keepAlive = KeepAliveManager.shared
    @StateObject private var webStore = WebViewStore()
    @Environment(\.colorScheme) private var systemScheme

    @State private var showControlPanel = false
    @State private var quickURLInput = ""
    @State private var quickNameInput = ""

    @State private var fabOffset = CGPoint(x: UIScreen.main.bounds.width - 28, y: UIScreen.main.bounds.height * 0.72)
    @State private var isFabIdle = true

    private var isDark: Bool {
        switch settings.themeMode {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    /// 顶部灵动岛区域颜色：优先使用酒馆当前主题真实背景色（白/黑/暖色自动匹配），未加载时跟随系统日/夜
    private var topBarColor: Color {
        if let color = webStore.pageTopColor {
            return color
        }
        return isDark ? Color(red: 0.08, green: 0.09, blue: 0.11) : Color.white
    }

    /// 底部小黑条区域颜色：与酒馆底部无缝融为一体，彻底消除黑边
    private var bottomBarColor: Color {
        if let color = webStore.pageBottomColor {
            return color
        }
        return topBarColor
    }

    /// 状态栏时间/电量文字颜色：根据顶部灵动岛背景明暗自动切换黑字或白字
    private var effectiveColorScheme: ColorScheme? {
        if settings.currentServer != nil, let pageDark = webStore.isPageTopDark {
            return pageDark ? .dark : .light
        }
        return settings.themeMode.colorScheme
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 上下分色无缝底板：彻底消灭顶部灵动岛和底部黑条
                VStack(spacing: 0) {
                    topBarColor
                    bottomBarColor
                }
                .ignoresSafeArea()

                if let server = settings.currentServer {
                    WebViewContainer(
                        urlString: server.url,
                        ignoreTopSafeArea: settings.ignoreTopSafeArea,
                        store: webStore
                    )
                    .ignoresSafeArea(edges: settings.ignoreTopSafeArea ? .all : .bottom)

                    if let error = webStore.loadError {
                        errorOverlay(error: error, url: server.url)
                    }
                } else {
                    welcomeSetupView
                }

                if settings.currentServer != nil {
                    floatingControlButton(in: geo.size)
                }
            }
            .onAppear {
                fabOffset = CGPoint(x: geo.size.width - 24, y: geo.size.height * 0.72)
            }
        }
        .sheet(isPresented: $showControlPanel) {
            ControlPanelSheet(webStore: webStore)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .preferredColorScheme(effectiveColorScheme)
    }

    // MARK: - 柏宝阁 欢迎页（自动跟随系统日/夜间）
    private var welcomeSetupView: some View {
        ZStack {
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.09, green: 0.10, blue: 0.13), Color(red: 0.06, green: 0.07, blue: 0.09)]
                    : [Color(red: 0.96, green: 0.97, blue: 0.99), Color(red: 0.99, green: 0.98, blue: 0.97)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 26) {
                Spacer()

                VStack(spacing: 12) {
                    Text("柏宝阁")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text("输入你的酒馆地址，即可全屏沉浸体验")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "tag.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        TextField("名称（可选，如：家里电脑）", text: $quickNameInput)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(isDark ? Color.white.opacity(0.08) : Color(red: 0.95, green: 0.96, blue: 0.98))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    HStack(spacing: 12) {
                        Image(systemName: "link")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        TextField("http://192.168.x.x:8000", text: $quickURLInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(isDark ? Color.white.opacity(0.08) : Color(red: 0.95, green: 0.96, blue: 0.98))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Button {
                        settings.addServer(name: quickNameInput, rawURL: quickURLInput)
                        quickNameInput = ""
                        quickURLInput = ""
                    } label: {
                        Text("进入柏宝阁")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                LinearGradient(
                                    colors: quickURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? [Color.gray.opacity(0.4), Color.gray.opacity(0.4)]
                                        : [Color(red: 0.34, green: 0.48, blue: 0.98), Color(red: 0.48, green: 0.56, blue: 0.99)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(quickURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .padding(.top, 4)
                }
                .padding(20)
                .background(isDark ? Color(red: 0.14, green: 0.15, blue: 0.18) : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: Color.black.opacity(isDark ? 0.3 : 0.06), radius: 20, x: 0, y: 10)
                .padding(.horizontal, 24)

                Picker("外观", selection: $settings.themeMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 230)

                Spacer()
            }
        }
    }

    private func errorOverlay(error: String, url: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(.orange)
            Text("无法连接到酒馆")
                .font(.headline)
            Text(url)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(error)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            HStack(spacing: 12) {
                Button {
                    webStore.reload()
                } label: {
                    Text("重试")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.36, green: 0.49, blue: 0.98))

                Button {
                    showControlPanel = true
                } label: {
                    Text("切换地址")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, x: 0, y: 8)
        .padding(32)
    }

    private func floatingControlButton(in size: CGSize) -> some View {
        Button {
            isFabIdle = false
            showControlPanel = true
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 42, height: 42)
                    .overlay(
                        Circle()
                            .stroke(isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.08), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 8, x: 0, y: 4)

                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)

                Circle()
                    .fill(keepAlive.isRunning ? Color.green : Color.gray.opacity(0.6))
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.2))
                    .offset(x: 13, y: -13)
            }
        }
        .opacity(isFabIdle ? 0.45 : 0.92)
        .position(fabOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    isFabIdle = false
                    fabOffset = value.location
                }
                .onEnded { value in
                    let snappedX: CGFloat = value.location.x < size.width / 2 ? 22 : size.width - 22
                    let clampedY = min(max(value.location.y, 70), size.height - 90)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        fabOffset = CGPoint(x: snappedX, y: clampedY)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            isFabIdle = true
                        }
                    }
                }
        )
    }
}

struct ControlPanelSheet: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var keepAlive = KeepAliveManager.shared
    @ObservedObject var webStore: WebViewStore
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""
    @State private var newURL = ""
    @State private var showAddForm = false

    var body: some View {
        NavigationStack {
            List {
                Section("外观与全屏显示") {
                    HStack {
                        settingsIcon("circle.lefthalf.filled", color: .orange)
                        Text("界面外观")
                        Spacer()
                        Picker("", selection: $settings.themeMode) {
                            ForEach(AppThemeMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 185)
                    }

                    Toggle(isOn: $settings.ignoreTopSafeArea) {
                        HStack(spacing: 12) {
                            settingsIcon("arrow.up.left.and.arrow.down.right", color: .indigo)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("网页铺满灵动岛")
                                Text("关闭时顶栏自动吸取酒馆主题色，防遮挡")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("后台保活与防休眠") {
                    Toggle(isOn: $settings.keepAliveEnabled) {
                        HStack(spacing: 12) {
                            settingsIcon("waveform", color: keepAlive.isRunning ? .green : .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("后台静音保活")
                                Text(keepAlive.isRunning ? "运行中（切后台不断联，不打断音乐）" : "已关闭")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle(isOn: $settings.keepScreenAwake) {
                        HStack(spacing: 12) {
                            settingsIcon("bolt.fill", color: .yellow)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("屏幕常亮")
                                Text("阅读长文或等待回复时不自动熄屏")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    ForEach(settings.servers) { server in
                        Button {
                            settings.selectedServerId = server.id
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                settingsIcon("server.rack", color: .blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(server.name)
                                        .foregroundStyle(.primary)
                                        .font(.body.weight(.medium))
                                    Text(server.url)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if settings.currentServer?.id == server.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color(red: 0.36, green: 0.49, blue: 0.98))
                                }
                            }
                        }
                    }
                    .onDelete(perform: settings.deleteServer)

                    if showAddForm {
                        VStack(spacing: 10) {
                            TextField("备注名（如：局域网 / 穿透）", text: $newName)
                            TextField("http://192.168.x.x:8000", text: $newURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                            HStack {
                                Button("取消") {
                                    showAddForm = false
                                    newName = ""
                                    newURL = ""
                                }
                                .foregroundStyle(.secondary)
                                Spacer()
                                Button("保存并切换") {
                                    settings.addServer(name: newName, rawURL: newURL)
                                    showAddForm = false
                                    newName = ""
                                    newURL = ""
                                    dismiss()
                                }
                                .fontWeight(.semibold)
                                .disabled(newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        Button {
                            showAddForm = true
                        } label: {
                            HStack(spacing: 12) {
                                settingsIcon("plus", color: .teal)
                                Text("添加新服务器地址")
                            }
                        }
                    }
                } header: {
                    Text("酒馆服务器（左滑可删除）")
                }

                Section("网页工具") {
                    Button {
                        webStore.reload()
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("arrow.clockwise", color: .cyan)
                            Text("刷新当前页面")
                                .foregroundStyle(.primary)
                        }
                    }

                    Button(role: .destructive) {
                        webStore.clearCacheAndReload()
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("trash.fill", color: .red)
                            Text("清除网页缓存并刷新")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("柏宝阁")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
    }

    private func settingsIcon(_ systemName: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.gradient)
                .frame(width: 28, height: 28)
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}
