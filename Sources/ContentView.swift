import SwiftUI

struct ContentView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var keepAlive = KeepAliveManager.shared
    @StateObject private var webStore = WebViewStore()

    @State private var showControlPanel = false
    @State private var quickURLInput = ""
    @State private var quickNameInput = ""

    // 悬浮球拖动位置
    @State private var fabPosition = CGPoint(x: UIScreen.main.bounds.width - 34, y: UIScreen.main.bounds.height * 0.72)

    var body: some View {
        ZStack {
            Color(red: 0.08, green: 0.08, blue: 0.10)
                .ignoresSafeArea()

            if let server = settings.currentServer {
                WebViewContainer(urlString: server.url, store: webStore)
                    .ignoresSafeArea(edges: .bottom)

                if let error = webStore.loadError {
                    errorOverlay(error: error, url: server.url)
                }
            } else {
                welcomeSetupView
            }

            // 可拖动的半透明悬浮控制球
            if settings.currentServer != nil {
                floatingControlButton
            }
        }
        .sheet(isPresented: $showControlPanel) {
            ControlPanelSheet(webStore: webStore)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .preferredColorScheme(.dark)
    }

    private var welcomeSetupView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "sparkles.rectangle.stack.fill")
                .font(.system(size: 56))
                .foregroundStyle(.indigo)

            Text("添加你的酒馆地址")
                .font(.title2.bold())

            Text("支持局域网 IP（如 192.168.1.10:8000）或公网域名")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            VStack(spacing: 12) {
                TextField("名称（可选，如：家里电脑）", text: $quickNameInput)
                    .textFieldStyle(.roundedBorder)

                TextField("http://192.168.x.x:8000", text: $quickURLInput)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 28)

            Button {
                settings.addServer(name: quickNameInput, rawURL: quickURLInput)
                quickNameInput = ""
                quickURLInput = ""
            } label: {
                Text("进入酒馆")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .padding(.horizontal, 28)
            .disabled(quickURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Spacer()
        }
    }

    private func errorOverlay(error: String, url: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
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
                .padding(.horizontal)

            HStack(spacing: 12) {
                Button("重试") {
                    webStore.reload()
                }
                .buttonStyle(.borderedProminent)

                Button("切换地址") {
                    showControlPanel = true
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(32)
    }

    private var floatingControlButton: some View {
        Button {
            showControlPanel = true
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)

                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)

                // 右上角绿点指示后台保活运行状态
                Circle()
                    .fill(keepAlive.isRunning ? Color.green : Color.gray)
                    .frame(width: 9, height: 9)
                    .offset(x: 14, y: -14)
            }
        }
        .opacity(0.68)
        .position(fabPosition)
        .gesture(
            DragGesture()
                .onChanged { value in
                    fabPosition = value.location
                }
                .onEnded { value in
                    let screenW = UIScreen.main.bounds.width
                    let screenH = UIScreen.main.bounds.height
                    let snappedX: CGFloat = value.location.x < screenW / 2 ? 30 : screenW - 30
                    let clampedY = min(max(value.location.y, 90), screenH - 110)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                        fabPosition = CGPoint(x: snappedX, y: clampedY)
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
                // 保活与显示设置
                Section("后台保活与防休眠") {
                    Toggle(isOn: $settings.keepAliveEnabled) {
                        HStack {
                            Circle()
                                .fill(keepAlive.isRunning ? Color.green : Color.secondary)
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("后台静音保活")
                                Text(keepAlive.isRunning ? "运行中（切后台/锁屏不断联，不打断音乐）" : "已关闭")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Toggle(isOn: $settings.keepScreenAwake) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("屏幕常亮")
                            Text("防止等回复或看长文时自动熄屏")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                            HStack {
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
                                        .foregroundStyle(.indigo)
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
                                .disabled(newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        Button {
                            showAddForm = true
                        } label: {
                            Label("添加新服务器地址", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    Text("酒馆服务器列表（左滑可删除）")
                }

                // 网页操作
                Section("网页工具") {
                    Button {
                        webStore.reload()
                        dismiss()
                    } label: {
                        Label("刷新当前页面", systemImage: "arrow.clockwise")
                    }

                    Button(role: .destructive) {
                        webStore.clearCacheAndReload()
                        dismiss()
                    } label: {
                        Label("清除网页缓存并刷新", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("酒馆壳控制面板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
