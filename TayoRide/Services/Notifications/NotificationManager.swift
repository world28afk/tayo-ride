import Foundation
import UserNotifications

/// 本地通知：控车结果与车辆状态提醒（对齐原版「通知」能力）。
public final class NotificationManager {

    public static let shared = NotificationManager()

    private var didRequest = false

    private init() {}

    public func requestAuthorizationIfNeeded() {
        guard !didRequest else { return }
        didRequest = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    public func notify(title: String, body: String) {
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    public func controlResult(_ name: String, success: Bool, detail: String? = nil) {
        notify(
            title: success ? "控车成功" : "控车失败",
            body: detail ?? "\(name)\(success ? "指令已发送" : "指令发送失败")"
        )
    }

    public func vehicleAlert(_ text: String) {
        notify(title: "车辆提醒", body: text)
    }
}
