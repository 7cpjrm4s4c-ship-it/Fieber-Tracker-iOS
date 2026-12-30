import Foundation
import SwiftUI

/// Persistenzcontainer. children ist optional, damit Dateien im
/// alten Format (nur Einträge, ohne Kinderprofile) gelesen werden können.
private struct AppData: Codable {
    var children: [Child]?
    var entriesByChild: [String: [FeverEntry]]?
}

/// Zentraler Zustand der App. Alle Daten werden ausschließlich lokal
/// als JSON im Dokumente-Ordner der App gespeichert.
@MainActor
final class FeverStore: ObservableObject {

    @Published var children: [Child] = []
    @Published var activeChildId: String?
    @Published var entriesByChild: [String: [FeverEntry]] = [:]
    /// Standard-Wirkzeit für Zäpfchen (6 bis 8 Stunden).
    @Published var wirkDefault: Int = 8
    @Published var healthKitEnabled: Bool = false

    private let fileURL: URL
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
        self.fileURL = fileURL
        self.prefs = prefs
        self.updateNotification = updateNotification
        self.exportTemperature = exportTemperature

        wirkDefault = (6...8).contains(prefs.integer(forKey: "wirkDefault"))
            ? prefs.integer(forKey: "wirkDefault") : 8
        healthKitEnabled = prefs.bool(forKey: "healthKitEnabled")

        loadData()
        migrateIfNeeded()

        // Gespeicherte Auswahl nur übernehmen, wenn das Kind noch existiert.
        if let savedId = prefs.string(forKey: "activeChildId"),
           children.contains(where: { $0.id == savedId }) {
            activeChildId = savedId
        }
        if activeChildId == nil {
            activeChildId = children.first?.id
        }

        refreshNotification()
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
        activeChildId = id
        prefs.set(id, forKey: "activeChildId")
        refreshNotification()
    }

    // MARK: - Kinderverwaltung

    func addChild(name: String, emoji: String) {
        let child = Child(
            id: "child-" + UUID().uuidString,
            name: name,
            emoji: emoji,
            createdAt: Date()
        )
        children.append(child)
        if activeChildId == nil {
            activeChildId = child.id
            prefs.set(child.id, forKey: "activeChildId")
        }
        persist()
    }

    func updateChild(_ child: Child) {
        guard let idx = children.firstIndex(where: { $0.id == child.id }) else { return }
        children[idx] = child
        persist()
    }

    /// Löscht das Kind einschließlich seiner Einträge.
    /// Die Aufrufschicht muss vorher eine Bestätigung einholen.
    func deleteChild(id: String) {
        children.removeAll { $0.id == id }
        entriesByChild[id] = nil
        if activeChildId == id {
            activeChildId = children.first?.id
            if let newId = activeChildId {
                prefs.set(newId, forKey: "activeChildId")
            } else {
                prefs.removeObject(forKey: "activeChildId")
            }
        }
        persist()
        refreshNotification()
    }

    // MARK: - Mutationen der Einträge

    @Published private(set) var saveConfirmation: UUID?

    func save(_ entry: FeverEntry, editing: Bool) throws {
        guard let id = activeChildId else { throw CocoaError(.fileNoSuchFile) }
        var updated = entriesByChild
        if editing {
            guard let index = updated[id]?.firstIndex(where: { $0.id == entry.id }) else {
                throw CocoaError(.fileNoSuchFile)
            }
            updated[id]?[index] = entry
        } else {
            updated[id, default: []].insert(entry, at: 0)
        }

        // Publish the change and trigger side effects only after the atomic write succeeds.
        try write(updated)
        entriesByChild = updated
        saveConfirmation = UUID()
        refreshNotification()
        if !editing, healthKitEnabled, let t = entry.temp {
            exportTemperature(t, entry.timestamp)
        }
    }

    func delete(id: UUID) {
        guard let childId = activeChildId else { return }
        entriesByChild[childId] = entries(for: childId).filter { $0.id != id }
        persist()
        refreshNotification()
    }

    func clearActiveChild() {
        guard let id = activeChildId else { return }
        entriesByChild[id] = []
        persist()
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

    // MARK: - Persistenz

    private func loadData() {
        guard let data = try? Data(contentsOf: fileURL) else { return }

        // Both fields are optional, so decoding alone also succeeds for a legacy dictionary.
        if let decoded = try? JSONDecoder().decode(AppData.self, from: data),
           decoded.children != nil || decoded.entriesByChild != nil {
            children = decoded.children ?? []
            entriesByChild = decoded.entriesByChild ?? [:]
            return
        }

        // Altes Format: nur Einträge, ohne Kinderprofile.
        if let decoded = try? JSONDecoder().decode([String: [FeverEntry]].self, from: data) {
            entriesByChild = decoded
            children = []
        }
    }

    private func persist() {
        try? write(entriesByChild)
    }

    private func write(_ entries: [String: [FeverEntry]]) throws {
        let data = AppData(children: children, entriesByChild: entries)
        let encoded = try JSONEncoder().encode(data)
        try encoded.write(to: fileURL, options: [.atomic])
    }

    /// Erststart und Migration alter Datenbestände.
    /// Läuft nur, solange noch keine Kinderliste gespeichert wurde.
    private func migrateIfNeeded() {
        guard children.isEmpty else { return }

        if !entriesByChild.isEmpty {
            // Legacy files contain only IDs. Preserve the keys that link each profile to its entries.
            children = entriesByChild.keys.sorted().enumerated().map { index, id in
                Child(id: id, name: "Kind \(index + 1)", emoji: "👶🏻")
            }
            persist()
            prefs.set(true, forKey: "didInitializeChildren")
        } else if !prefs.bool(forKey: "didInitializeChildren") {
            // Komplett frische Installation: ein Standardkind anlegen.
            children = [Child(id: "child-1", name: "Kind", emoji: "👶🏻")]
            persist()
            prefs.set(true, forKey: "didInitializeChildren")
        }
    }

    private func refreshNotification() {
        updateNotification(activeEntries)
    }
}
