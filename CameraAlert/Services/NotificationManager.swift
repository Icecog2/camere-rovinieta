import Foundation
import UserNotifications
import CameraCore

/// Notificarile locale: alerta + repetarile programate dinainte, cu butonul „Am înțeles”.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let categoryId = "CAMERA_ALERT"
    static let confirmActionId = "CONFIRM"

    /// Apasat „Am înțeles” pe notificare (si de pe ecranul blocat). Parametrul e id-ul alertei.
    var onConfirm: ((String) -> Void)?

    private let center = UNUserNotificationCenter.current()

    func setup() {
        center.delegate = self
        // Fara .foreground si fara .authenticationRequired: merge direct de pe ecranul blocat.
        let confirm = UNNotificationAction(identifier: Self.confirmActionId, title: "Am înțeles", options: [])
        let category = UNNotificationCategory(identifier: Self.categoryId, actions: [confirm],
                                              intentIdentifiers: [], options: [.customDismissAction])
        center.setNotificationCategories([category])
    }

    func requestAuthorization(_ done: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }

    func checkAuthorization(_ done: @escaping (Bool) -> Void) {
        center.getNotificationSettings { s in
            DispatchQueue.main.async { done(s.authorizationStatus == .authorized) }
        }
    }

    /// Prima notificare imediat, apoi `repeats` repetari la fiecare `interval` secunde.
    /// O singura alerta e activa odata, deci sunt cel mult 11 notificari programate (limita iOS e 64).
    func post(_ alert: ActiveAlert, repeats: Int, interval: TimeInterval, test: Bool = false) {
        let baseTitle: String
        switch alert.kind {
        case .before: baseTitle = alert.cameraCount > 1 ? "Camere rovinietă" : "Cameră rovinietă"
        case .after: baseTitle = "Ai trecut de camere"
        }
        for i in 0...repeats {
            let c = UNMutableNotificationContent()
            var title = i == 0 ? baseTitle : "\(baseTitle) — repetare \(i)"
            if test { title = "[TEST] " + title }
            c.title = title
            c.body = alert.text
            c.sound = .default
            c.categoryIdentifier = Self.categoryId
            c.threadIdentifier = "camere"
            c.interruptionLevel = .active
            c.userInfo = ["alertId": alert.id]
            let trigger: UNNotificationTrigger? = i == 0
                ? nil
                : UNTimeIntervalNotificationTrigger(timeInterval: interval * Double(i), repeats: false)
            center.add(UNNotificationRequest(identifier: "\(alert.id)-\(i)", content: c, trigger: trigger))
        }
    }

    func remove(alertId: String, includingDelivered: Bool = true) {
        let ids = (0...20).map { "\(alertId)-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        if includingDelivered {
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    func removeAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func pendingCount(_ done: @escaping (Int) -> Void) {
        center.getPendingNotificationRequests { r in DispatchQueue.main.async { done(r.count) } }
    }

    /// Notificare de proba peste 10 secunde (ca sa blochezi telefonul si sa vezi butonul).
    func postTest() {
        let c = UNMutableNotificationContent()
        c.title = "[TEST] Cameră rovinietă"
        c.body = "Așa arată alerta. Apasă lung (sau trage în jos) pe notificare și alege „Am înțeles”."
        c.sound = .default
        c.categoryIdentifier = Self.categoryId
        c.userInfo = ["alertId": "test"]
        center.add(UNNotificationRequest(identifier: "test-0", content: c,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)))
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let alertId = response.notification.request.content.userInfo["alertId"] as? String ?? ""
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            if action == Self.confirmActionId {
                self.onConfirm?(alertId)
            }
            completionHandler()
        }
    }
}
