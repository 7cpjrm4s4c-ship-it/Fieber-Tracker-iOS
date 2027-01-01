import CryptoKit
import Foundation
import OSLog
import UserNotifications

struct MedicationReminder: Equatable {
    static let prefix = "ft.medicationEnd."
    let id: String
    let date: Date

    static func plan(_ profiles: [ProfileData], now: Date) -> [Self] {
        var result: [Self] = []
        for profile in profiles {
            // Legacy profile IDs may contain names. Keep them out of the system identifier.
            let digest = SHA256.hash(data: Data(profile.child.id.utf8))
            let profileKey = Data(digest).base64EncodedString()
            for event in profile.events {
                guard let end = event.wirkEndDate, end > now else { continue }
                let id = prefix + profileKey + "." + event.id.uuidString
                let date = Date(timeIntervalSince1970: end.timeIntervalSince1970.rounded(.up))
                result.append(Self(id: id, date: date))
            }
        }
        return result.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Erinnerung zur Medikamentendokumentation")
        content.body = String(localized: "Der hinterlegte Zeitraum ist beendet. Weitere Informationen findest du im Verlauf.")
        content.sound = .default

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = calendar.dateComponents(
            [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    func matches(_ pending: UNNotificationRequest) -> Bool {
        guard let trigger = pending.trigger as? UNCalendarNotificationTrigger,
              !trigger.repeats, trigger.dateComponents.date == date else { return false }
        let expected = request.content
        return pending.content.title == expected.title && pending.content.body == expected.body &&
            pending.content.sound == expected.sound
    }
}

@MainActor
protocol ReminderCenter {
    func authorization() async -> UNAuthorizationStatus
    func authorize() async throws -> Bool
    func pending() async -> [UNNotificationRequest]
    func remove(_ ids: [String])
    func schedule(_ request: UNNotificationRequest) async throws
}

private struct SystemReminderCenter: ReminderCenter {
    private let center = UNUserNotificationCenter.current()

    func authorization() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func authorize() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func pending() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
    }

    func remove(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func schedule(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}

@MainActor
final class NotificationService {
    static let shared = NotificationService(center: SystemReminderCenter())
    private static let legacyID = "wirkzeit-end"
    private let log = Logger(subsystem: "com.fiebertracker.FieberTracker", category: "Reminders")
    private let center: any ReminderCenter
    private let capacity: Int
    private let clock: () -> Date

    struct Result {
        var authorized = false
        var deferred = 0
        var failures = 0
    }

    private(set) var lastResult = Result()
    private var queued: [ProfileData]?
    private var worker: Task<Void, Never>?
    private var promptRequested = false

    init(center: any ReminderCenter, capacity: Int = 64, clock: @escaping () -> Date = { Date() }) {
        self.center = center
        self.capacity = capacity
        self.clock = clock
    }

    // Synchronous submission on the store's actor preserves commit order. Only one
    // worker calls iOS, even when a new snapshot arrives during an await.
    @discardableResult
    func submit(_ profiles: [ProfileData], requestPermission: Bool = false) -> Task<Void, Never> {
        queued = profiles
        promptRequested = promptRequested || requestPermission
        if let worker { return worker }
        let task = Task {
            while let snapshot = queued {
                queued = nil
                lastResult = await reconcile(snapshot)
            }
            worker = nil
        }
        worker = task
        return task
    }

    private func reconcile(_ profiles: [ProfileData]) async -> Result {
        var result = Result()
        let status = await center.authorization()
        let prompt = promptRequested
        promptRequested = false
        switch status {
        case .authorized, .provisional, .ephemeral:
            result.authorized = true
        case .notDetermined:
            guard prompt else { return result }
            do {
                result.authorized = try await center.authorize()
            } catch {
                log.error("Authorization request failed: \((error as NSError).code)")
                result.failures += 1
                return result
            }
        case .denied:
            break
        @unknown default:
            log.error("Unknown notification authorization status")
            return result
        }
        if !result.authorized { log.notice("Notification authorization unavailable") }
        let pending = await center.pending()
        guard queued == nil else { return result }
        let owned = pending.filter { $0.identifier.hasPrefix(MedicationReminder.prefix) }
        let legacy = pending.contains { $0.identifier == Self.legacyID }
        let foreignCount = pending.count - owned.count - (legacy ? 1 : 0)
        let plan = MedicationReminder.plan(profiles, now: clock())
        let desired = plan.prefix(max(0, capacity - foreignCount))
        result.deferred = plan.count - desired.count
        if result.deferred > 0 { log.notice("Deferred reminders: \(result.deferred)") }

        let expected = Dictionary(uniqueKeysWithValues: desired.map { ($0.id, $0) })
        let existing = Dictionary(uniqueKeysWithValues: owned.map { ($0.identifier, $0) })
        var obsolete = owned.compactMap { pending -> String? in
            guard let reminder = expected[pending.identifier] else { return pending.identifier }
            return !result.authorized && !reminder.matches(pending) ? pending.identifier : nil
        }
        if legacy { obsolete.append(Self.legacyID) }
        if !obsolete.isEmpty {
            center.remove(obsolete)
            // Native cancellation is asynchronous. Do not duplicate the old global request.
            var remaining = Set(await center.pending().map(\.identifier)).intersection(obsolete)
            for delay in [50, 150] where !remaining.isEmpty {
                try? await Task.sleep(for: .milliseconds(delay))
                remaining.formIntersection(await center.pending().map(\.identifier))
            }
            if !remaining.isEmpty {
                result.failures += remaining.count
                log.error("Pending cancellations not confirmed: \(remaining.count)")
                if remaining.contains(Self.legacyID) { return result }
            }
        }
        guard result.authorized else { return result }
        var failedIDs = Set<String>()
        var attempted = false
        for reminder in desired {
            guard queued == nil else { return result }
            guard reminder.date > clock() else { continue }
            if let current = existing[reminder.id], reminder.matches(current) { continue }
            do {
                attempted = true
                try await center.schedule(reminder.request)
            } catch {
                failedIDs.insert(reminder.id)
                log.error("Scheduling failed: \((error as NSError).code)")
            }
        }
        if attempted && queued == nil {
            let actual = await center.pending()
            // An unsuccessful replacement can leave the old delivery time active.
            let outdated = actual.compactMap { request -> String? in
                guard let reminder = expected[request.identifier],
                      !reminder.matches(request) else { return nil }
                return request.identifier
            }
            if !outdated.isEmpty { center.remove(outdated) }
            let confirmed = Set(actual.map(\.identifier)).subtracting(outdated)
            for reminder in desired where reminder.date > clock() && !confirmed.contains(reminder.id) {
                failedIDs.insert(reminder.id)
            }
        }
        if !failedIDs.isEmpty {
            result.failures += failedIDs.count
            log.error("Unconfirmed reminders: \(failedIDs.count)")
        }
        return result
    }
}
