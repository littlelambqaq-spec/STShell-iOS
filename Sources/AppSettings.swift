import Foundation
import SwiftUI
import UIKit

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "日间"
        case .dark: return "夜间"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct ServerItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var url: String
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let serversKey = "stshell_servers_v1"
    private let selectedServerKey = "stshell_selected_server_v1"
    private let keepAliveKey = "stshell_keep_alive_v1"
    private let mixAudioKey = "stshell_mix_audio_v1"
    private let keepAwakeKey = "stshell_keep_awake_v1"
    private let themeModeKey = "stshell_theme_mode_v2"
    private let ignoreTopSafeAreaKey = "stshell_ignore_top_safe_area_v1"
    private let adBlockKey = "stshell_adblock_v1"

    @Published var servers: [ServerItem] {
        didSet { saveServers() }
    }

    @Published var selectedServerId: UUID? {
        didSet {
            if let id = selectedServerId {
                UserDefaults.standard.set(id.uuidString, forKey: selectedServerKey)
            } else {
                UserDefaults.standard.removeObject(forKey: selectedServerKey)
            }
        }
    }

    @Published var keepAliveEnabled: Bool {
        didSet {
            UserDefaults.standard.set(keepAliveEnabled, forKey: keepAliveKey)
            if keepAliveEnabled {
                KeepAliveManager.shared.start(mixWithOthers: allowMixWithMusic)
            } else {
                KeepAliveManager.shared.stop()
            }
        }
    }

    /// 关闭（默认）= 强力锁屏保活（锁屏显示播放器，最稳）；开启 = 混音模式（不打断音乐但锁屏无播放器）
    @Published var allowMixWithMusic: Bool {
        didSet {
            UserDefaults.standard.set(allowMixWithMusic, forKey: mixAudioKey)
            if keepAliveEnabled {
                KeepAliveManager.shared.start(mixWithOthers: allowMixWithMusic)
            }
        }
    }

    @Published var keepScreenAwake: Bool {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: keepAwakeKey)
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = self.keepScreenAwake
            }
        }
    }

    @Published var themeMode: AppThemeMode {
        didSet {
            UserDefaults.standard.set(themeMode.rawValue, forKey: themeModeKey)
        }
    }

    @Published var ignoreTopSafeArea: Bool {
        didSet {
            UserDefaults.standard.set(ignoreTopSafeArea, forKey: ignoreTopSafeAreaKey)
        }
    }

    @Published var adBlockEnabled: Bool {
        didSet {
            UserDefaults.standard.set(adBlockEnabled, forKey: adBlockKey)
        }
    }

    @Published var customFabImage: UIImage? = nil

    var currentServer: ServerItem? {
        if let id = selectedServerId, let match = servers.first(where: { $0.id == id }) {
            return match
        }
        return servers.first
    }

    private var fabImageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("custom_fab_icon.jpg")
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: serversKey),
           let decoded = try? JSONDecoder().decode([ServerItem].self, from: data) {
            self.servers = decoded
        } else {
            self.servers = []
        }

        if let idString = UserDefaults.standard.string(forKey: selectedServerKey),
           let uuid = UUID(uuidString: idString) {
            self.selectedServerId = uuid
        } else {
            self.selectedServerId = nil
        }

        if UserDefaults.standard.object(forKey: keepAliveKey) != nil {
            self.keepAliveEnabled = UserDefaults.standard.bool(forKey: keepAliveKey)
        } else {
            self.keepAliveEnabled = true
        }

        self.allowMixWithMusic = UserDefaults.standard.bool(forKey: mixAudioKey)
        self.keepScreenAwake = UserDefaults.standard.bool(forKey: keepAwakeKey)

        if let savedTheme = UserDefaults.standard.string(forKey: themeModeKey),
           let mode = AppThemeMode(rawValue: savedTheme) {
            self.themeMode = mode
        } else {
            self.themeMode = .system
        }

        self.ignoreTopSafeArea = UserDefaults.standard.bool(forKey: ignoreTopSafeAreaKey)

        if UserDefaults.standard.object(forKey: adBlockKey) != nil {
            self.adBlockEnabled = UserDefaults.standard.bool(forKey: adBlockKey)
        } else {
            self.adBlockEnabled = true
        }

        loadCustomFabImage()
    }

    private func saveServers() {
        if let encoded = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(encoded, forKey: serversKey)
        }
    }

    func saveCustomFabImage(_ image: UIImage) {
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: fabImageURL)
            DispatchQueue.main.async {
                self.customFabImage = image
            }
        }
    }

    func clearCustomFabImage() {
        try? FileManager.default.removeItem(at: fabImageURL)
        DispatchQueue.main.async {
            self.customFabImage = nil
        }
    }

    private func loadCustomFabImage() {
        if let data = try? Data(contentsOf: fabImageURL), let img = UIImage(data: data) {
            self.customFabImage = img
        }
    }

    func addServer(name: String, rawURL: String) {
        let normalized = Self.normalizeURL(rawURL)
        guard !normalized.isEmpty else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? normalized : trimmedName
        let item = ServerItem(name: finalName, url: normalized)
        servers.append(item)
        selectedServerId = item.id
    }

    func deleteServer(at offsets: IndexSet) {
        servers.remove(atOffsets: offsets)
        if let current = selectedServerId, !servers.contains(where: { $0.id == current }) {
            selectedServerId = servers.first?.id
        }
    }

    static func normalizeURL(_ input: String) -> String {
        var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        return trimmed
    }
}
