import Foundation
import SwiftUI

struct ProfileData: Codable, Equatable {
    var child: Child
    var illnesses: [Illness] = []
    var events: [HealthEvent] = []
}

struct AppData: Codable, Equatable {
    static let currentVersion = 1
    var schemaVersion = currentVersion
    var profiles: [ProfileData] = []

    func validate() throws {
        guard schemaVersion == Self.currentVersion,
              Set(profiles.map { $0.child.id }).count == profiles.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for profile in profiles {
            let ids = Set(profile.illnesses.map(\.id))
            guard ids.count == profile.illnesses.count,
                  Set(profile.events.map(\.id)).count == profile.events.count,
                  profile.events.allSatisfy({ $0.illnessID.map(ids.contains) ?? true }),
                  profile.illnesses.allSatisfy({ illness in
                      !illness.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      (illness.endedAt.map { $0 >= illness.startedAt } ?? true)
                  }) else { throw CocoaError(.fileReadCorruptFile) }
        }
    }
}

// Read-only adapter for both unversioned formats. Never use form validation on historical values.
private struct LegacyEntry: Decodable {
    let id: UUID
    let temp: Double?
    let timestamp: Date
    let site: MeasurementSite
    let medType: MedType
    let dose: String
    let activeIngredient: String
    let note: String
    let wirkDurationHours: Int?

    var event: HealthEvent {
        HealthEvent(id: id, temp: temp, timestamp: timestamp, site: site, medType: medType,
                    dose: dose, activeIngredient: activeIngredient, note: note,
                    wirkDurationHours: wirkDurationHours)
    }
}

struct LocalDataStore {
    let url: URL

    var backupURL: URL { url.appendingPathExtension("pre-v1") }

    func load(initialize: Bool) throws -> AppData {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            guard initialize, !FileManager.default.fileExists(atPath: backupURL.path) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let child = Child(id: "child-1", name: "Kind", emoji: "👶🏻")
            let initial = AppData(profiles: [ProfileData(child: child)])
            try write(initial)
            return initial
        }

        guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if object["schemaVersion"] != nil {
            guard Set(object.keys) == ["schemaVersion", "profiles"] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let data = try JSONDecoder().decode(AppData.self, from: bytes)
            try data.validate()
            return data
        }
        let migrated = try migrate(bytes, object: object)
        try migrated.validate()
        try installMigration(migrated, original: bytes)
        return migrated
    }

    private func migrate(_ bytes: Data, object: [String: Any]) throws -> AppData {
        let keys = Set(object.keys)
        // Codable ignores unknown fields. Reject unsupported legacy extensions before replacement.
        let fields: Set<String> = ["id", "timestamp", "temp", "site", "medType", "dose",
                                   "activeIngredient", "note", "wirkDurationHours"]
        let groups = object["entriesByChild"] as? [String: Any] ?? object
        for case let entries as [[String: Any]] in groups.values {
            guard entries.allSatisfy({ fields.isSuperset(of: $0.keys) }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        if let children = object["children"] as? [[String: Any]],
           !children.allSatisfy({ Set($0.keys).isSubset(of: ["id", "name", "emoji", "createdAt"]) }) {
            throw CocoaError(.fileReadCorruptFile)
        }
        struct LegacyContainer: Decodable {
            let children: [Child]?
            let entriesByChild: [String: [LegacyEntry]]
        }
        let decoder = JSONDecoder()
        let legacy: LegacyContainer
        if keys.contains("children") || keys.contains("entriesByChild") {
            guard keys.isSubset(of: ["children", "entriesByChild"]) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            legacy = try decoder.decode(LegacyContainer.self, from: bytes)
            if keys.contains("children") && legacy.children == nil { throw CocoaError(.fileReadCorruptFile) }
        } else {
            let entries = try decoder.decode([String: [LegacyEntry]].self, from: bytes)
            legacy = LegacyContainer(children: nil, entriesByChild: entries)
        }
        var children = legacy.children ?? []
        let ids = Set(children.map(\.id))
        for id in legacy.entriesByChild.keys.sorted() where !ids.contains(id) {
            children.append(Child(id: id, name: "Kind \(children.count + 1)", emoji: "👶🏻"))
        }
        return AppData(profiles: children.map { child in
            ProfileData(child: child, events: (legacy.entriesByChild[child.id] ?? []).map(\.event))
        })
    }

    private func installMigration(_ data: AppData, original: Data) throws {
        let manager = FileManager.default
        var backup = backupURL
        if !manager.fileExists(atPath: backup.path) {
            try original.write(to: backup, options: [.atomic, .completeFileProtection])
        }
        // A retry may reuse a verified backup, but must never overwrite a different one.
        guard try Data(contentsOf: backup) == original else { throw CocoaError(.fileWriteFileExists) }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try backup.setResourceValues(values)

        let staged = url.appendingPathExtension("migrating")
        try write(data, to: staged)
        defer { try? manager.removeItem(at: staged) }
        let verified = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: staged))
        guard verified == data, try Data(contentsOf: url) == original else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Same-directory rename replaces the original atomically after verification.
        guard rename(staged.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    func write(_ data: AppData) throws {
        try data.validate()
        try write(data, to: url)
    }

    private func write(_ data: AppData, to destination: URL) throws {
        try JSONEncoder().encode(data).write(to: destination, options: [.atomic, .completeFileProtection])
    }
}

/// Zentraler Zustand der App. Alle Daten werden ausschließlich lokal
/// als JSON im Dokumente-Ordner der App gespeichert.
@MainActor
final class FeverStore: ObservableObject {

    @Published private var data = AppData()
    @Published private(set) var loadFailed = false
    @Published private(set) var activeChildId: String?
    var children: [Child] { data.profiles.map(\.child) }
    var activeIllnesses: [Illness] {
        data.profiles.first { $0.child.id == activeChildId }?.illnesses ?? []
    }
    /// Standard-Wirkzeit für Zäpfchen (6 bis 8 Stunden).
    @Published var wirkDefault: Int = 8
    @Published var healthKitEnabled: Bool = false

    private let storage: LocalDataStore
    private let prefs: UserDefaults
    private let updateNotification: ([ProfileData], Bool) -> Void
    private let exportTemperature: (Double, Date) -> Void

    convenience init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.init(
            fileURL: dir.appendingPathComponent("fieber-tracker-data.json"),
            prefs: .standard,
            updateNotification: { NotificationService.shared.submit($0, requestPermission: $1) },
            exportTemperature: { HealthKitService.shared.saveTemperature($0, at: $1) }
        )
    }

    init(fileURL: URL, prefs: UserDefaults,
         updateNotification: @escaping ([ProfileData], Bool) -> Void,
         exportTemperature: @escaping (Double, Date) -> Void) {
        storage = LocalDataStore(url: fileURL)
        self.prefs = prefs
        self.updateNotification = updateNotification
        self.exportTemperature = exportTemperature

        wirkDefault = (6...8).contains(prefs.integer(forKey: "wirkDefault"))
            ? prefs.integer(forKey: "wirkDefault") : 8
        healthKitEnabled = prefs.bool(forKey: "healthKitEnabled")

        load()
    }

    func retryLoading() {
        guard loadFailed else { return }
        load()
    }

    private func load() {
        do {
            data = try storage.load(initialize: !prefs.bool(forKey: "didInitializeChildren"))
        } catch {
            loadFailed = true
            return
        }
        prefs.set(true, forKey: "didInitializeChildren")
        loadFailed = false
        let saved = prefs.string(forKey: "activeChildId")
        activeChildId = children.first { $0.id == saved }?.id ?? children.first?.id
        refreshNotifications(requestPermission: true)
    }

    // Only publish the candidate after its atomic replacement succeeded.
    private func commit(_ change: (inout AppData) throws -> Void) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        var candidate = data
        try change(&candidate)
        try storage.write(candidate)
        data = candidate
    }

    // MARK: - Zugriff

    var activeChild: Child? {
        children.first { $0.id == activeChildId }
    }

    func entries(for childId: String) -> [HealthEvent] {
        data.profiles.first { $0.child.id == childId }?.events ?? []
    }

    var activeEntries: [HealthEvent] {
        guard let id = activeChildId else { return [] }
        return entries(for: id)
    }

    func select(_ id: String) {
        guard children.contains(where: { $0.id == id }) else { return }
        activeChildId = id
        prefs.set(id, forKey: "activeChildId")
    }

    // MARK: - Kinderverwaltung

    func addChild(name: String, emoji: String) throws {
        let child = Child(
            id: "child-" + UUID().uuidString,
            name: name,
            emoji: emoji,
            createdAt: Date()
        )
        try commit { $0.profiles.append(ProfileData(child: child)) }
        if activeChildId == nil {
            activeChildId = child.id
            prefs.set(child.id, forKey: "activeChildId")
        }
    }

    func updateChild(_ child: Child) throws {
        guard let idx = children.firstIndex(where: { $0.id == child.id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try commit { $0.profiles[idx].child = child }
    }

    func deleteChild(id: String) throws {
        try commit {
            $0.profiles.removeAll { $0.child.id == id }
        }
        if activeChildId == id {
            activeChildId = children.first?.id
            prefs.set(activeChildId, forKey: "activeChildId")
        }
        refreshNotifications()
    }

    // MARK: - Erkrankungen

    func saveIllness(_ illness: Illness, childID: String, editing: Bool) throws {
        guard activeChildId == childID,
              let index = children.firstIndex(where: { $0.id == childID }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        var saved = illness
        saved.title = illness.title.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.updatedAt = Date()
        try commit { data in
            let existing = data.profiles[index].illnesses.firstIndex { $0.id == saved.id }
            if editing {
                guard let existing else { throw CocoaError(.fileNoSuchFile) }
                data.profiles[index].illnesses[existing] = saved
            } else {
                guard existing == nil else { throw CocoaError(.fileWriteFileExists) }
                data.profiles[index].illnesses.append(saved)
            }
        }
        saveConfirmation = UUID()
    }

    func deleteIllness(id: UUID, childID: String) throws {
        guard childID == activeChildId, let index = children.firstIndex(where: { $0.id == childID }),
              activeIllnesses.contains(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        try commit { data in
            var profile = data.profiles[index]
            profile.illnesses.removeAll { $0.id == id }
            let now = Date()
            for i in profile.events.indices where profile.events[i].illnessID == id {
                profile.events[i].illnessID = nil
                profile.events[i].updatedAt = now
            }
            data.profiles[index] = profile
        }
    }

    // MARK: - Mutationen der Einträge

    @Published private(set) var saveConfirmation: UUID?

    private func changeEvents(_ change: (inout [HealthEvent]) throws -> Void) throws {
        guard let index = data.profiles.firstIndex(where: { $0.child.id == activeChildId }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try commit { try change(&$0.profiles[index].events) }
    }

    func save(_ entry: HealthEvent, editing: Bool) throws {
        try changeEvents { events in
            var saved = entry
            let now = Date()
            saved.updatedAt = now
            if editing {
                guard let index = events.firstIndex(where: { $0.id == entry.id }) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                saved.createdAt = events[index].createdAt
                events[index] = saved
            } else {
                guard !events.contains(where: { $0.id == entry.id }) else {
                    throw CocoaError(.fileWriteFileExists)
                }
                saved.createdAt = now
                events.insert(saved, at: 0)
            }
        }
        saveConfirmation = UUID()
        refreshNotifications()
        if !editing, healthKitEnabled, let t = entry.temperature.value {
            exportTemperature(t, entry.timestamp)
        }
    }

    func delete(ids: Set<UUID>) throws {
        try changeEvents { $0.removeAll { ids.contains($0.id) } }
        refreshNotifications()
    }

    func clearActiveChild() throws {
        try changeEvents { $0.removeAll() }
        refreshNotifications()
    }

    func setWirkDefault(_ hours: Int) {
        wirkDefault = hours
        prefs.set(hours, forKey: "wirkDefault")
    }

    func setHealthKitEnabled(_ enabled: Bool) {
        healthKitEnabled = enabled
        prefs.set(enabled, forKey: "healthKitEnabled")
    }

    // MARK: - Gemeinsamer Verlauf

    struct History {
        let events: [HealthEvent]
        let illnesses: [Illness]

        var reportEntries: [HealthEvent] { events.filter(\.hasMeasurementOrMedication) }
    }

    func history(hours: Int?, illnessID: UUID? = nil, now: Date = .now) -> History {
        let window = hours.map { now.addingTimeInterval(-Double($0) * 3600)...now }
        let events = activeEntries.filter { event in
            (illnessID == nil || event.illnessID == illnessID) &&
            (window?.contains(event.timestamp) ?? true)
        }.sorted { $0.timestamp > $1.timestamp }

        // An episode may span the entire window without any individual events in it.
        let illnesses = activeIllnesses.filter { illness in
            guard let window else { return true }
            return illness.startedAt <= window.upperBound &&
                (illness.endedAt.map { $0 >= window.lowerBound } ?? true)
        }.sorted { $0.startedAt > $1.startedAt }
        return History(events: events, illnesses: illnesses)
    }

    static func stats(for entries: [HealthEvent]) -> (count: Int, min: Double?, max: Double?, avg: Double?) {
        let temps = entries.compactMap(\.measuredTemperature)
        let avg = temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)
        return (temps.count, temps.min(), temps.max(), avg)
    }

    func refreshNotifications(requestPermission: Bool = false) {
        guard !loadFailed else { return }
        updateNotification(data.profiles, requestPermission)
    }
}
