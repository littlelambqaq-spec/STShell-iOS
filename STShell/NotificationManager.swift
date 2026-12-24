import Foundation
import SwiftUI
import UIKit
import UserNotifications
import AudioToolbox

struct InAppBannerItem: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let body: String
    let isError: Bool
}

final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    static let genNotifyKey = "gen_notify_enabled"
    static let errNotifyKey = "err_notify_enabled"

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var alertSetting: UNNotificationSetting = .notSupported
    @Published var inAppBanner: InAppBannerItem? = nil

    private var didConfigure: Bool = false
    private var generationBgTask: UIBackgroundTaskIdentifier = .invalid
    private var endBgTaskWorkItem: DispatchWorkItem?
    private var bannerDismissWorkItem: DispatchWorkItem?

    private override init() {
        super.init()
        UserDefaults.standard.register(defaults: [
            Self.genNotifyKey: true,
            Self.errNotifyKey: true
        ])
    }

    var isGenNotifyEnabled: Bool {
        if UserDefaults.standard.object(forKey: Self.genNotifyKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: Self.genNotifyKey)
    }

    var isErrNotifyEnabled: Bool {
        if UserDefaults.standard.object(forKey: Self.errNotifyKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: Self.errNotifyKey)
    }

    var statusSubtitle: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            if alertSetting == .disabled {
                return "已允许通知但未勾选「横幅」，请点“横幅设置”开启横幅弹窗"
            }
            return "系统横幅已就绪，切后台、锁屏或前台均可像短信一样顶部弹窗"
        case .denied:
            return "系统通知权限已关闭，请点“横幅设置”前往系统设置开启"
        case .notDetermined:
            return "点击“发送测试”授权并验证顶部横幅弹窗与提示音"
        @unknown default:
            return "支持酒馆回复生成完成与报错顶部横幅提醒"
        }
    }

    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        if !didConfigure {
            didConfigure = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWillEnterForeground),
                name: UIApplication.willEnterForegroundNotification,
                object: nil
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self = self else { return }
                if self.isGenNotifyEnabled || self.isErrNotifyEnabled {
                    self.requestPermissionIfNeeded()
                }
            }
        }
        refreshAuthorizationStatus()
    }

    @objc private func handleWillEnterForeground() {
        refreshAuthorizationStatus()
    }

    func refreshAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.authorizationStatus = settings.authorizationStatus
                self?.alertSetting = settings.alertSetting
            }
        }
    }

    func requestPermissionIfNeeded(completion: ((Bool) -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.authorizationStatus = settings.authorizationStatus
                self?.alertSetting = settings.alertSetting
            }
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
                    self?.refreshAuthorizationStatus()
                    if let completion = completion {
                        DispatchQueue.main.async {
                            completion(granted)
                        }
                    }
                }
            } else {
                let isAllowed = settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
                    || settings.authorizationStatus == .ephemeral
                if let completion = completion {
                    DispatchQueue.main.async {
                        completion(isAllowed)
                    }
                }
            }
        }
    }

    func openSystemNotificationSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        } else if let fallback = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(fallback, options: [:], completionHandler: nil)
        }
    }

    func setGenerationActive(_ active: Bool) {
        DispatchQueue.main.async {
            self.endBgTaskWorkItem?.cancel()
            self.endBgTaskWorkItem = nil

            if active {
                if self.generationBgTask == .invalid {
                    self.generationBgTask = UIApplication.shared.beginBackgroundTask(withName: "com.baibaoge.stshell.generation") { [weak self] in
                        self?.endBackgroundTaskNow()
                    }
                }
            } else {
                let item = DispatchWorkItem { [weak self] in
                    self?.endBackgroundTaskNow()
                }
                self.endBgTaskWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
            }
        }
    }

    private func endBackgroundTaskNow() {
        if generationBgTask != .invalid {
            let task = generationBgTask
            generationBgTask = .invalid
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    func sendGenerationDoneNotification(characterName: String?, messageBody: String) {
        guard isGenNotifyEnabled else { return }
        let trimmedChar = (characterName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedChar.isEmpty ? "酒馆回复生成完成" : "\(trimmedChar) · 回复生成完成"
        let body = trimmedBody.isEmpty ? "AI 回复已生成完毕，点击返回查看" : trimmedBody
        deliverNotification(title: title, body: body, isError: false)
    }

    func sendErrorNotification(messageBody: String) {
        guard isErrNotifyEnabled else { return }
        let trimmedBody = messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmedBody.isEmpty ? "酒馆请求或生成过程中出现错误" : trimmedBody
        deliverNotification(title: "酒馆报错提醒", body: body, isError: true)
    }

    func sendTestNotification() {
        requestPermissionIfNeeded { [weak self] _ in
            self?.deliverNotification(
                title: "柏宝阁提醒测试",
                body: "酒馆回复生成完成与报错顶部横幅提醒工作正常！",
                isError: false
            )
        }
    }

    private func deliverNotification(title: String, body: String, isError: Bool) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        center.getNotificationSettings { [weak self] settings in
            guard let self = self else { return }
            let isAuthorized = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral
            let canShowSystemBanner = isAuthorized && settings.alertSetting != .disabled

            DispatchQueue.main.async {
                self.authorizationStatus = settings.authorizationStatus
                self.alertSetting = settings.alertSetting
            }

            if isAuthorized {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                content.interruptionLevel = .active

                let request = UNNotificationRequest(
                    identifier: "bbg.alert.\(UUID().uuidString)",
                    content: content,
                    trigger: nil
                )
                center.add(request, withCompletionHandler: nil)
            }

            if !canShowSystemBanner {
                DispatchQueue.main.async {
                    if UIApplication.shared.applicationState == .active {
                        self.presentFallbackInAppBanner(title: title, body: body, isError: isError)
                    }
                }
            }
        }
    }

    private func presentFallbackInAppBanner(title: String, body: String, isError: Bool) {
        bannerDismissWorkItem?.cancel()
        UINotificationFeedbackGenerator().notificationOccurred(isError ? .error : .success)
        AudioServicesPlaySystemSound(isError ? 1053 : 1007)

        let item = InAppBannerItem(title: title, body: body, isError: isError)
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            self.inAppBanner = item
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.inAppBanner?.id == item.id else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                self.inAppBanner = nil
            }
        }
        bannerDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.2, execute: work)
    }

    func dismissInAppBanner() {
        bannerDismissWorkItem?.cancel()
        bannerDismissWorkItem = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            inAppBanner = nil
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

struct InAppNotificationBannerOverlay: View {
    @ObservedObject var manager = NotificationManager.shared

    var body: some View {
        if let banner = manager.inAppBanner {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "bell.badge.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(banner.isError ? Color.orange : Color.primary)
                    .frame(width: 36, height: 36)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(banner.body)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture {
                manager.dismissInAppBanner()
            }
            .zIndex(999)
        }
    }
}
