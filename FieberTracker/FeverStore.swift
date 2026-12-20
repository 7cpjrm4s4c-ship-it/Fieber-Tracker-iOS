import Foundation
import SwiftUI

/// Zentraler Zustand der App. Alle Daten werden ausschließlich lokal
/// als JSON im Dokumente-Ordner der App gespeichert.
@MainActor
final class FeverStore: ObservableObject {

    let children = Child.fixed

    @Published var activeChildId: String = Child.fixed[0].id
    @Published var entriesByChild: [String: [FeverEntry]] = [:]
    /// Standard-Wirkzeit für Zäpfchen (6 bis 8 Stunden).
    @Published var wirkDefault: Int = 8
    @Published var healthKitEnabled: Bool = false

    private let fileURL: URL
    private let prefs = UserDefaults.standard

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = dir.appendingPathComponent("fieber-tracker-data.json")

        wirkDefault = (6...8).contains(prefs.integer(forKey: "wirkDefault"))
            ? prefs.integer(forKey: "wirkDefault") : 8
        healthKitEnabled = prefs.bool(forKey: "healthKitEnabled")
        if let savedId = prefs.string(forKey: "activeChildId"),
           Child.fixed.contains(where: { $0.id == savedId }) {
            activeChildId = savedId
        }
        loadData()
    }

    // MARK: - Zugriff

    var activeChild: Child {
        children.first { $0.id == activeChildId } ?? children[0]
    }

    func entries(for childId: String) -> [FeverEntry] {
        entriesByChild[childId] ?? []
    }

    var activeEntries: [FeverEntry] {
        entries(for: activeChildId)
    }

    /// Neuester Eintrag mit Fiebermittel, unabhängig vom Zeitraumfilter.
    var latestMedEntry: FeverEntry? {
        activeEntries
            .filter { $0.medType != .keine }
            .max { $0.timestamp < $1.timestamp }
    }

    func select(_ id: String) {
        activeChildId = id
        prefs.set(id, forKey: "activeChildId")
        refreshNotification()
    }

    // MARK: - Mutationen

    func add(_ entry: FeverEntry) {
        entriesByChild[activeChildId, default: []].insert(entry, at: 0)
        persist()
        refreshNotification()
        if healthKitEnabled, let t = entry.temp {
            HealthKitService.shared.saveTemperature(t, at: entry.timestamp)
        }
    }

    func update(_ entry: FeverEntry) {
        guard var list = entriesByChild[activeChildId] else { return }
        guard let idx = list.firstIndex(where: { $0.id == entry.id }) else { return }
        list[idx] = entry
        entriesByChild[activeChildId] = list
        persist()
        refreshNotification()
    }

    func delete(id: UUID) {
        entriesByChild[activeChildId] = activeEntries.filter { $0.id != id }
        persist()
        refreshNotification()
    }

    func clearActiveChild() {
        entriesByChild[activeChildId] = []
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

    func filteredEntries(hours: Int?) -> [FeverEntry] {
        let entries = activeEntries
        guard let hours else { return entries }
        let cutoff = Date().addingTimeInterval(-Double(hours) * 3600)
        return entries.filter { $0.timestamp >= cutoff }
    }

    func stats(for entries: [FeverEntry]) -> (count: Int, max: Double?, avg: Double?) {
        let temps = entries.compactMap { $0.temp }
        let avg = temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)
        return (entries.count, temps.max(), avg)
    }

    // MARK: - Persistenz

    private func loadData() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let decoded = try? JSONDecoder().decode([String: [FeverEntry]].self, from: data) else { return }
        entriesByChild = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entriesByChild) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }

    private func refreshNotification() {
        NotificationService.shared.updateWirkzeitNotification(for: activeEntries)
    }
}
