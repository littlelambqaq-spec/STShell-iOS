import SwiftUI
import PhotosUI

struct ContentView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var keepAlive = KeepAliveManager.shared
    @StateObject private var webStore = WebViewStore()
    @Environment(\.colorScheme) private var systemScheme

    @State private var showControlPanel = false
    @State private var quickURLInput = ""
    @State private var quickNameInput = ""

    // 悬浮球位置：支持贴边只露半个
    @State private var fabOffset = CGPoint(x: UIScreen.main.bounds.width, y: UIScreen.main.bounds.height * 0.72)
    @State private var isFabOnRight = true
    @State private var isFabHalfHidden = true

    private var isDark: Bool {
        switch settings.themeMode {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var topBarColor: Color {
        if let color = webStore.pageTopColor {
            return color
        }
        return isDark ? Color(red: 0.08, green: 0.09, blue: 0.11) : Color.white
    }

    private var bottomBarColor: Color {
        if let color = webStore.pageBottomColor {
            return color
        }
        return topBarColor
    }

    private var effectiveColorScheme: ColorScheme? {
        if settings.currentServer != nil, let pageDark = webStore.isPageTopDark {
            return pageDark ? .dark : .light
        }
        return settings.themeMode.colorScheme
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                VStack(spacing: 0) {
                    topBarColor
                    bottomBarColor
                }
                .ignoresSafeArea()

                if let server = settings.currentServer {
                    WebViewContainer(
                        urlString: server.url,
                        ignoreTopSafeArea: settings.ignoreTopSafeArea,
                        adBlockEnabled: settings.adBlockEnabled,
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
                isFabOnRight = true
                isFabHalfHidden = true
                fabOffset = CGPoint(x: geo.size.width, y: geo.size.height * 0.72)
            }
        }
        .sheet(isPresented: $showControlPanel) {
            ControlPanelSheet(webStore: webStore)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .preferredColorScheme(effectiveColorScheme)
    }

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

    // MARK: - 贴边只露半个 + 支持自定义头像的悬浮钮
    private func floatingControlButton(in size: CGSize) -> some View {
        Button {
            showControlPanel = true
        } label: {
            ZStack {
                if let customImg = settings.customFabImage {
                    Image(uiImage: customImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.75), lineWidth: 1.5)
                        )
                        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 3)
                } else {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: 46, height: 46)
                        .overlay(
                            Circle()
                                .stroke(isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.1), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 3)

                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.primary)
                }

                // 保活状态小圆点（放在露出来的那一侧，方便随时确认）
                Circle()
                    .fill(keepAlive.isRunning ? Color.green : Color.gray.opacity(0.6))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.2))
                    .offset(x: isFabOnRight ? -15 : 15, y: -15)
            }
        }
        .opacity(isFabHalfHidden ? 0.72 : 0.96)
        .position(fabOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    isFabHalfHidden = false
                    fabOffset = value.location
                }
                .onEnded { value in
                    let onRight = value.location.x >= size.width / 2
                    isFabOnRight = onRight
                    // 贴边只露半个（圆心直接落在屏幕边缘 0 或 size.width）
                    let snappedX: CGFloat = onRight ? size.width : 0
                    let clampedY = min(max(value.location.y, 80), size.height - 100)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        fabOffset = CGPoint(x: snappedX, y: clampedY)
                        isFabHalfHidden = true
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
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    var body: some View {
        NavigationStack {
            List {
                // 后台保活
                Section("后台保活与防休眠") {
                    Toggle(isOn: $settings.keepAliveEnabled) {
                        HStack(spacing: 12) {
                            settingsIcon("waveform", color: keepAlive.isRunning ? .green : .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("后台强力保活")
                                Text(keepAlive.isRunning ? "运行中（锁屏可见播放器，不断联）" : "已关闭")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if settings.keepAliveEnabled {
                        Toggle(isOn: $settings.allowMixWithMusic) {
                            HStack(spacing: 12) {
                                settingsIcon("music.note", color: .pink)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("允许与音乐 App 同时播放")
                                    Text("开启后不打断听歌，但锁屏不会显示保活播放器")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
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

                // 悬浮钮自定义与广告拦截
                Section("个性化与防广告") {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        HStack(spacing: 12) {
                            if let img = settings.customFabImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 28, height: 28)
                                    .clipShape(Circle())
                            } else {
                                settingsIcon("photo.fill", color: .purple)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("自定义悬浮钮图片")
                                Text("从相册选一张图替换悬浮球图标")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onChange(of: selectedPhotoItem) { newItem in
                        guard let item = newItem else { return }
                        Task {
                            if let data = try? await item.loadTransferable(type: Data.self),
                               let uiImage = UIImage(data: data) {
                                settings.saveCustomFabImage(uiImage)
                            }
                        }
                    }

                    if settings.customFabImage != nil {
                        Button(role: .destructive) {
                            settings.clearCustomFabImage()
                        } label: {
                            HStack(spacing: 12) {
                                settingsIcon("arrow.uturn.backward", color: .gray)
                                Text("恢复默认悬浮钮图标")
                            }
                        }
                    }

                    Toggle(isOn: $settings.adBlockEnabled) {
                        HStack(spacing: 12) {
                            settingsIcon("shield.lefthalf.filled", color: .mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("网页防广告拦截")
                                Text("拦截常见网页广告、横幅与第三方弹窗跳转")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // 外观与全屏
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

                // 服务器列表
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
