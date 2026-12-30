import Foundation
import SwiftUI

private struct AppData: Codable {
    var children: [Child] = []
    var entriesByChild: [String: [FeverEntry]] = [:]
}

private struct LocalDataStore {
    let url: URL

    func load(initialize: Bool) throws -> AppData {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            guard initialize else { throw CocoaError(.fileReadNoSuchFile) }
            let initial = AppData(children: [Child(id: "child-1", name: "Kind", emoji: "👶🏻")])
            try write(initial)
            return initial
        }

        guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              object["schemaVersion"] == nil else { throw CocoaError(.fileReadCorruptFile) }
        let decoder = JSONDecoder()
        var data: AppData
        if object["children"] != nil || object["entriesByChild"] != nil {
            guard Set(object.keys).isSubset(of: ["children", "entriesByChild"]) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            // Older containers may omit the profile list, but must contain the entries.
            if object["children"] == nil {
                struct EntriesOnly: Decodable { let entriesByChild: [String: [FeverEntry]] }
                data = AppData(entriesByChild: try decoder.decode(EntriesOnly.self, from: bytes).entriesByChild)
            } else {
                data = try decoder.decode(AppData.self, from: bytes)
            }
        } else {
            data = AppData(entriesByChild: try decoder.decode([String: [FeverEntry]].self, from: bytes))
        }

        let ids = Set(data.children.map(\.id))
        guard ids.count == data.children.count,
              data.entriesByChild.values.allSatisfy({ Set($0.map(\.id)).count == $0.count }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let missing = data.entriesByChild.keys.filter { !ids.contains($0) }.sorted()
        if !missing.isEmpty {
            for id in missing {
                data.children.append(Child(id: id, name: "Kind \(data.children.count + 1)", emoji: "👶🏻"))
            }
            try write(data)
        }
        return data
    }

    func write(_ data: AppData) throws {
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }
}

/// Zentraler Zustand der App. Alle Daten werden ausschließlich lokal
/// als JSON im Dokumente-Ordner der App gespeichert.
@MainActor
final class FeverStore: ObservableObject {

    @Published private var data = AppData()
    @Published private(set) var loadFailed = false
    @Published private(set) var activeChildId: String?
    var children: [Child] { data.children }
    var entriesByChild: [String: [FeverEntry]] { data.entriesByChild }
    /// Standard-Wirkzeit für Zäpfchen (6 bis 8 Stunden).
    @Published var wirkDefault: Int = 8
    @Published var healthKitEnabled: Bool = false

    private let storage: LocalDataStore
    private let prefs: UserDefaults
    private let updateNotification: ([FeverEntry]) -> Void
    private let exportTemperature: (Double, Date) -> Void

    convenience init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.init(
            fileURL: dir.appendingPathComponent("fieber-tracker-data.json"),
            prefs: .standard,
            updateNotification: { NotificationService.shared.updateWirkzeitNotification(for: $0) },
            exportTemperature: { HealthKitService.shared.saveTemperature($0, at: $1) }
        )
    }

    init(fileURL: URL, prefs: UserDefaults,
         updateNotification: @escaping ([FeverEntry]) -> Void,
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
        refreshNotification()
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

    func entries(for childId: String) -> [FeverEntry] {
        entriesByChild[childId] ?? []
    }

    var activeEntries: [FeverEntry] {
        guard let id = activeChildId else { return [] }
        return entries(for: id)
    }

    func select(_ id: String) {
        guard children.contains(where: { $0.id == id }) else { return }
        activeChildId = id
        prefs.set(id, forKey: "activeChildId")
        refreshNotification()
    }

    // MARK: - Kinderverwaltung

    func addChild(name: String, emoji: String) throws {
        let child = Child(
            id: "child-" + UUID().uuidString,
            name: name,
            emoji: emoji,
            createdAt: Date()
        )
        try commit { $0.children.append(child) }
        if activeChildId == nil {
            activeChildId = child.id
            prefs.set(child.id, forKey: "activeChildId")
        }
    }

    func updateChild(_ child: Child) throws {
        guard let idx = children.firstIndex(where: { $0.id == child.id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try commit { $0.children[idx] = child }
    }

    func deleteChild(id: String) throws {
        try commit {
            $0.children.removeAll { $0.id == id }
            $0.entriesByChild[id] = nil
        }
        if activeChildId == id {
            activeChildId = children.first?.id
            prefs.set(activeChildId, forKey: "activeChildId")
        }
        refreshNotification()
    }

    // MARK: - Mutationen der Einträge

    @Published private(set) var saveConfirmation: UUID?

    func save(_ entry: FeverEntry, editing: Bool) throws {
        guard let id = activeChildId else { throw CocoaError(.fileNoSuchFile) }
        try commit { candidate in
            if editing {
                guard let index = candidate.entriesByChild[id]?.firstIndex(where: { $0.id == entry.id }) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                candidate.entriesByChild[id]?[index] = entry
            } else {
                guard !entries(for: id).contains(where: { $0.id == entry.id }) else {
                    throw CocoaError(.fileWriteFileExists)
                }
                candidate.entriesByChild[id, default: []].insert(entry, at: 0)
            }
        }
        saveConfirmation = UUID()
        refreshNotification()
        if !editing, healthKitEnabled, let t = entry.temp {
            exportTemperature(t, entry.timestamp)
        }
    }

    func delete(ids: Set<UUID>) throws {
        guard let id = activeChildId else { throw CocoaError(.fileNoSuchFile) }
        try commit { $0.entriesByChild[id]?.removeAll { ids.contains($0.id) } }
        refreshNotification()
    }

    func clearActiveChild() throws {
        guard let id = activeChildId else { throw CocoaError(.fileNoSuchFile) }
        try commit { $0.entriesByChild[id] = [] }
        refreshNotification()
    }

    func setWirkDefault(_ hours: Int) {
        wirkDefault = hours
        prefs.set(hours, forKey: "wirkDefault")
    }

    func setHealthKitEnabled(_ enabled: Bool) {
        healthKitEnabled = enabled
        prefs.set(enabled, forKey: "healthKitEnabled")
    }

    // MARK: - Statistik

    func filteredEntries(hours: Int?, now: Date = .now) -> [FeverEntry] {
        let entries = activeEntries
        guard let hours else { return entries }
        let cutoff = now.addingTimeInterval(-Double(hours) * 3600)
        return entries.filter { $0.timestamp >= cutoff && $0.timestamp <= now }
    }

    static func stats(for entries: [FeverEntry]) -> (count: Int, min: Double?, max: Double?, avg: Double?) {
        let temps = entries.compactMap(\.measuredTemperature)
        let avg = temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)
        return (temps.count, temps.min(), temps.max(), avg)
    }

    private func refreshNotification() {
        updateNotification(activeEntries)
    }
}
