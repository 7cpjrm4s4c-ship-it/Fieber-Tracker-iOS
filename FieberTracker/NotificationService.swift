import Foundation
import UserNotifications

/// Plant eine lokale Benachrichtigung für das Ende der Wirkzeit
/// des zuletzt erfassten Fiebermittels.
final class NotificationService {

    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()
    private static let identifier = "wirkzeit-end"

    private init() {}

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func updateWirkzeitNotification(for entries: [HealthEvent]) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])

        if let request = Self.request(for: entries, now: Date()) {
            center.add(request)
        }
    }

    static func request(for entries: [HealthEvent], now: Date) -> UNNotificationRequest? {
        let latest = entries
            .filter { $0.medication.type != .keine }
            .max { $0.timestamp < $1.timestamp }

        guard let latest, let end = latest.wirkEndDate, end > now else { return nil }

        let content = UNMutableNotificationContent()
        content.title = "Wirkzeit abgelaufen"
        content.body = "Die Wirkzeit von \(latest.medication.type.rawValue) (\(latest.medication.dose), \(latest.medication.activeIngredient)) ist abgelaufen."
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: end)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
