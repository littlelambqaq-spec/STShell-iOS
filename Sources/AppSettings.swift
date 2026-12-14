import Foundation
import SwiftUI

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
    private let keepAwakeKey = "stshell_keep_awake_v1"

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
                KeepAliveManager.shared.start()
            } else {
                KeepAliveManager.shared.stop()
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

    var currentServer: ServerItem? {
        if let id = selectedServerId, let match = servers.first(where: { $0.id == id }) {
            return match
        }
        return servers.first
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

        self.keepScreenAwake = UserDefaults.standard.bool(forKey: keepAwakeKey)
    }

    private func saveServers() {
        if let encoded = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(encoded, forKey: serversKey)
        }
    }

    func addServer(name: String, rawURL: String) {
        let normalized = Self.normalizeURL(rawURL)
        guard !normalized.isEmpty else { return }
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? normalized : name.trimmingCharacters(in: .whitespacesAndNewlines)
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
