import Foundation
import PDFKit
import Testing
import UserNotifications

private let now = Date(timeIntervalSinceReferenceDate: 750_000_000)

private func sample(_ temp: Double? = 38, at date: Date = now, medication: MedType = .keine) -> FeverEntry {
    FeverEntry(temp: temp, timestamp: date, site: .oral, medType: medication,
               dose: "Test", activeIngredient: "Probe", note: "ÄÖÜ 🌡️")
}

@MainActor
private final class Fixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let prefs: UserDefaults
    var file: URL { directory.appendingPathComponent("test.json") }
    var notifications: [[FeverEntry]] = []
    var exports: [Double] = []

    init() throws {
        prefs = try #require(UserDefaults(suiteName: directory.lastPathComponent))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        prefs.removePersistentDomain(forName: directory.lastPathComponent)
        try? FileManager.default.removeItem(at: directory)
    }

    func load() -> FeverStore {
        FeverStore(fileURL: file, prefs: prefs,
                   updateNotification: { [weak self] in self?.notifications.append($0) },
                   exportTemperature: { [weak self] value, _ in self?.exports.append(value) })
    }
}

@MainActor
struct RegressionTests {
    @Test(arguments: ["34", "42,5", " 38.5 ", "38,5"])
    func valid(_ text: String) throws {
        let expected = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        #expect(try FeverEntry.validatedTemperature(text, medication: .keine) == expected)
    }

    @Test(arguments: ["33.9", "42,6", "NaN", "38..5", "abc", "-1"])
    func invalid(_ text: String) {
        #expect(throws: FeverEntry.ValidationError.invalid) {
            try FeverEntry.validatedTemperature(text, medication: .saft)
        }
    }

    @Test func missing() throws {
        #expect(throws: FeverEntry.ValidationError.missing) {
            try FeverEntry.validatedTemperature(" ", medication: .keine)
        }
        #expect(try FeverEntry.validatedTemperature("", medication: .saft) == nil)
    }

    @Test(arguments: [24, 48, 168, 720])
    func timeWindow(_ hours: Int) throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let start = now.addingTimeInterval(-Double(hours) * 3600)
        for date in [start.addingTimeInterval(-1), start, now, now.addingTimeInterval(1)] {
            try store.save(sample(at: date), editing: false)
        }
        #expect(store.filteredEntries(hours: hours, now: now).map(\.timestamp) == [now, start])
        #expect(store.filteredEntries(hours: nil, now: now).count == 4)
    }

    @Test func statistics() {
        let excluded = [sample(nil, medication: .saft), sample(43)]
        let empty = FeverStore.stats(for: excluded)
        #expect(empty.count == 0 && empty.avg == nil && empty.min == nil && empty.max == nil)
        let stats = FeverStore.stats(for: excluded + [sample(37), sample(39)])
        #expect(stats.count == 2 && stats.min == 37 && stats.max == 39 && stats.avg == 38)
    }
}

extension RegressionTests {
    @Test(arguments: [true, false])
    func historicalFiles(legacy: Bool) throws {
        let fixture = try Fixture()
        // Frozen JSON keeps this test independent of the current encoder.
        let entries = """
        {"test-a":[{"id":"00000000-0000-4000-8000-000000000001","timestamp":750000000,
        "temp":43,"site":"Oral","medType":"Saft","dose":"Probe","activeIngredient":"Test","note":"Ä 🌡️"}],
        "test-b":[]}
        """
        let current = """
        {"children":[{"id":"test-a","name":"Profil A","emoji":"A","createdAt":123},
        {"id":"test-b","name":"Profil B","emoji":"B","createdAt":456}],"entriesByChild":\(entries)}
        """
        try Data((legacy ? entries : current).utf8).write(to: fixture.file)
        let store = fixture.load()
        #expect(store.children.map(\.id) == ["test-a", "test-b"])
        if !legacy {
            #expect(store.children.first?.name == "Profil A")
            #expect(store.children.first?.createdAt == Date(timeIntervalSinceReferenceDate: 123))
        }
        let event = try #require(store.activeEntries.first)
        #expect(event.id.uuidString == "00000000-0000-4000-8000-000000000001")
        #expect(event.timestamp == now && event.temp == 43 && event.hasInvalidTemperature)
        #expect(event.note == "Ä 🌡️" && event.medType == .saft && event.dose == "Probe")
        #expect(event.activeIngredient == "Test" && event.site == .oral)
        let reloaded = fixture.load()
        #expect(reloaded.children == store.children)
        #expect(reloaded.entriesByChild == ["test-a": [event], "test-b": []])
        #expect(fixture.exports.isEmpty)
    }

    @Test func profileIsolation() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let first = try #require(store.activeChildId)
        try store.addChild(name: "Test B", emoji: "B")
        let second = try #require(store.children.last?.id)
        #expect(first != second)
        var event = sample(38, medication: .saft)
        try store.save(event, editing: false)
        event.note = "Bearbeitet"
        try store.save(event, editing: true)
        #expect(fixture.load().activeEntries == [event])
        let draft = EntryDraft(childID: first)
        draft.tempText = "37,5"
        store.select(second)
        #expect(throws: CocoaError.self) { try draft.save(in: store) }
        #expect(draft.hasChanges && store.activeEntries.isEmpty)
        let other = sample(nil, medication: .saft)
        try store.save(other, editing: false)
        let reopened = fixture.load()
        #expect(reopened.activeChildId == second && reopened.activeEntries == [other])
        reopened.select(first)
        try reopened.delete(ids: [event.id])
        #expect(fixture.load().activeEntries.isEmpty)
        #expect(fixture.load().entries(for: second) == [other])
        try draft.save(in: reopened)
        #expect(!draft.hasChanges && reopened.activeEntries.first?.temp == 37.5)
        try reopened.clearActiveChild()
        #expect(fixture.load().entries(for: second) == [other])
        try reopened.deleteChild(id: second)
        #expect(fixture.load().entriesByChild[second] == nil)
    }

    @Test func failedWritePreservesDraft() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        store.setHealthKitEnabled(true)
        let draft = EntryDraft(childID: store.activeChildId)
        draft.tempText = "37,5"
        draft.entry.note = "Testnotiz"
        let initial = fixture.notifications.count
        // A directory at the destination deterministically rejects atomic file replacement.
        try FileManager.default.removeItem(at: fixture.file)
        try FileManager.default.createDirectory(at: fixture.file, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try draft.save(in: store) }
        #expect(store.activeEntries.isEmpty && store.saveConfirmation == nil)
        #expect(draft.tempText == "37,5" && draft.entry.note == "Testnotiz")
        #expect(fixture.exports.isEmpty && fixture.notifications.count == initial)
        try FileManager.default.removeItem(at: fixture.file)
        try draft.save(in: store)
        #expect(fixture.exports == [37.5] && store.saveConfirmation != nil)
        #expect(fixture.load().activeEntries.count == 1)
    }

    @Test func notificationPlan() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let med = sample(nil, at: now.addingTimeInterval(-3600), medication: .saft)
        try store.save(med, editing: false)
        try store.save(sample(), editing: false)
        let calls = fixture.notifications.count
        for hours in [24, 48, 168, 720] {
            #expect(store.filteredEntries(hours: hours, now: now.addingTimeInterval(800 * 3600)).isEmpty)
        }
        #expect(fixture.notifications.count == calls)
        let entries = try #require(fixture.notifications.last)
        #expect(entries == store.activeEntries)
        let request = try #require(NotificationService.request(for: entries, now: now))
        #expect(request.identifier == "wirkzeit-end")
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        let end = now.addingTimeInterval(7 * 3600)
        let expected = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: end)
        #expect(trigger.dateComponents == expected && !trigger.repeats)
        #expect(NotificationService.request(for: entries, now: end) == nil)
        try store.delete(ids: [med.id])
        let after = try #require(fixture.notifications.last)
        #expect(NotificationService.request(for: after, now: now) == nil)
    }
}

extension RegressionTests {
    private var child: Child { Child(id: "test", name: "Profil QA", emoji: "A") }

    @Test func emptyReport() {
        #expect(throws: PDFExporter.ExportError.empty) {
            try PDFExporter.makePDF(child: child, entries: [], period: "Test")
        }
    }

    @Test func medicationReport() throws {
        let data = try PDFExporter.makePDF(child: child, entries: [sample(nil, medication: .saft)], period: "Test")
        let document = try #require(PDFDocument(data: data))
        let text = try #require(document.string)
        #expect(document.pageCount == 1)
        #expect(text.contains("Keine Temperaturmessungen") && text.contains("Saft"))
    }

    @Test func longReport() throws {
        var entry = sample()
        entry.note = (0..<180).map { String(format: "Abschnitt%03d", $0) }.joined(separator: "\n")
        var earlier = sample(37, at: now.addingTimeInterval(-3600))
        earlier.note = "Anfang"
        let data = try PDFExporter.makePDF(child: child, entries: [entry, earlier], period: "Test")
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount > 1)
        let text = try #require(document.string)
        #expect(text.contains("37,0") && text.contains("38,0"))
        let first = try #require(text.range(of: "Anfang"))
        let next = try #require(text.range(of: "Abschnitt000"))
        #expect(first.lowerBound < next.lowerBound)
        let markers = text.components(separatedBy: .whitespacesAndNewlines).filter { $0.hasPrefix("Abschnitt") }
        #expect(markers == entry.note.components(separatedBy: "\n"))
        for index in 0..<document.pageCount {
            let page = try #require(document.page(at: index))
            let bounds = page.bounds(for: .mediaBox)
            #expect(abs(bounds.width - 595.28) < 1 && abs(bounds.height - 841.89) < 1)
            let content = try #require(page.string)
            #expect(content.contains("Seite \(index + 1) / \(document.pageCount)"))
            #expect(content.contains("Verlaufsübersicht"))
        }
    }
}

extension RegressionTests {
    @Test(arguments: [
        "", "{", "[]", #"{"children":[]}"#, #"{"entriesByChild":null}"#,
        #"{"schemaVersion":99,"children":[],"entriesByChild":{}}"#,
        #"{"children":[],"entriesByChild":{},"unknown":[]}"#,
        #"{"test-a":[{"temp":37}]}"#
    ])
    func unreadableDataBlocksWrites(json: String) throws {
        let fixture = try Fixture()
        let bytes = Data(json.utf8)
        try bytes.write(to: fixture.file)
        let store = fixture.load()
        #expect(store.loadFailed)
        #expect(throws: CocoaError.self) { try store.addChild(name: "Test", emoji: "A") }
        store.retryLoading()
        #expect(store.loadFailed && store.children.isEmpty)
        #expect(try Data(contentsOf: fixture.file) == bytes)
        #expect(!fixture.prefs.bool(forKey: "didInitializeChildren"))
        #expect(fixture.notifications.isEmpty && fixture.exports.isEmpty)
    }

    @Test func retryRead() throws {
        let fixture = try Fixture()
        let initial = fixture.load()
        let entry = sample()
        try initial.save(entry, editing: false)
        let backup = fixture.directory.appendingPathComponent("saved")
        try FileManager.default.moveItem(at: fixture.file, to: backup)
        fixture.notifications.removeAll()
        let store = fixture.load()
        #expect(store.loadFailed && !FileManager.default.fileExists(atPath: fixture.file.path))
        try FileManager.default.createDirectory(at: fixture.file, withIntermediateDirectories: false)
        store.retryLoading()
        #expect(store.loadFailed && fixture.notifications.isEmpty)
        try FileManager.default.removeItem(at: fixture.file)
        try FileManager.default.moveItem(at: backup, to: fixture.file)
        store.retryLoading()
        #expect(!store.loadFailed && store.activeEntries == [entry])
        #expect(fixture.notifications == [[entry]])
    }

    @Test func validEmptyStoreStaysEmpty() throws {
        let fixture = try Fixture()
        let bytes = Data(#"{"children":[],"entriesByChild":{}}"#.utf8)
        try bytes.write(to: fixture.file)
        let store = fixture.load()
        #expect(!store.loadFailed && store.activeChildId == nil && store.children.isEmpty)
        #expect(try Data(contentsOf: fixture.file) == bytes)
        try store.addChild(name: "Test", emoji: "A")
        let id = try #require(store.activeChildId)
        try store.deleteChild(id: id)
        #expect(fixture.load().children.isEmpty)
        #expect(fixture.prefs.string(forKey: "activeChildId") == nil)
    }

    @Test func writeFailuresAreAtomic() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        try store.addChild(name: "Test B", emoji: "B")
        let child = try #require(store.children.last)
        store.select(child.id)
        let entry = sample(38, medication: .saft)
        try store.save(entry, editing: false)
        let confirmation = store.saveConfirmation
        let profiles = store.children
        let entries = store.entriesByChild
        let backup = fixture.directory.appendingPathComponent("saved")
        try FileManager.default.moveItem(at: fixture.file, to: backup)
        try FileManager.default.createDirectory(at: fixture.file, withIntermediateDirectories: false)
        fixture.notifications.removeAll()
        var edited = child
        edited.name = "Test C"
        var changed = entry
        changed.note = "Teständerung"
        #expect(throws: CocoaError.self) { try store.updateChild(edited) }
        #expect(throws: CocoaError.self) { try store.addChild(name: "Test D", emoji: "D") }
        #expect(throws: CocoaError.self) { try store.save(changed, editing: true) }
        #expect(throws: CocoaError.self) { try store.delete(ids: [entry.id]) }
        #expect(throws: CocoaError.self) { try store.clearActiveChild() }
        #expect(throws: CocoaError.self) { try store.deleteChild(id: child.id) }
        #expect(store.children == profiles && store.entriesByChild == entries)
        #expect(store.activeChildId == child.id && store.saveConfirmation == confirmation)
        #expect(fixture.prefs.string(forKey: "activeChildId") == child.id)
        #expect(fixture.notifications.isEmpty && fixture.exports.isEmpty)
        try FileManager.default.removeItem(at: fixture.file)
        try FileManager.default.moveItem(at: backup, to: fixture.file)
        try store.updateChild(edited)
        #expect(fixture.load().activeChild == edited)
        #expect(fixture.load().activeEntries == [entry])
    }

    @Test func repeatedMedicationID() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let entry = sample(nil, medication: .saft)
        try store.save(entry, editing: false)
        let count = fixture.notifications.count
        #expect(throws: CocoaError.self) { try store.save(entry, editing: false) }
        #expect(fixture.notifications.count == count)
        var other = entry
        other.id = UUID()
        try store.save(other, editing: false)
        #expect(fixture.load().activeEntries == [other, entry])
        try store.delete(ids: [entry.id, other.id])
        #expect(fixture.load().activeEntries.isEmpty)
    }
}
