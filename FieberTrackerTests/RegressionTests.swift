import Foundation
import PDFKit
import Testing
import UserNotifications

private let now = Date(timeIntervalSinceReferenceDate: 750_000_000)

private func sample(_ temp: Double? = 38, at date: Date = now, medication: MedType = .keine) -> HealthEvent {
    HealthEvent(temp: temp, timestamp: date, site: .oral, medType: medication,
               dose: "Test", activeIngredient: "Probe", note: "ÄÖÜ 🌡️")
}

@MainActor
private final class Fixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let prefs: UserDefaults
    var file: URL { directory.appendingPathComponent("test.json") }
    var notifications: [[HealthEvent]] = []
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
        #expect(try HealthEvent.validatedTemperature(text, medication: .keine) == expected)
    }

    @Test(arguments: ["33.9", "42,6", "NaN", "38..5", "abc", "-1"])
    func invalid(_ text: String) {
        #expect(throws: HealthEvent.ValidationError.invalid) {
            try HealthEvent.validatedTemperature(text, medication: .saft)
        }
    }

    @Test func missing() throws {
        #expect(throws: HealthEvent.ValidationError.missing) {
            try HealthEvent.validatedTemperature(" ", medication: .keine)
        }
        #expect(try HealthEvent.validatedTemperature("", medication: .saft) == nil)
    }

    @Test(arguments: [24, 48, 168, 720])
    func timeWindow(_ hours: Int) throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let start = now.addingTimeInterval(-Double(hours) * 3600)
        for date in [start.addingTimeInterval(-1), start, now, now.addingTimeInterval(1)] {
            try store.save(sample(at: date), editing: false)
        }
        #expect(store.history(hours: hours, now: now).events.map(\.timestamp) == [now, start])
        #expect(store.history(hours: nil, now: now).events.count == 4)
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
        #expect(event.timestamp == now && event.temperature.value == 43 && event.hasInvalidTemperature)
        #expect(event.note == "Ä 🌡️" && event.medication.type == .saft && event.medication.dose == "Probe")
        #expect(event.medication.activeIngredient == "Test" && event.temperature.site == .oral)
        let reloaded = fixture.load()
        #expect(reloaded.children == store.children)
        #expect(reloaded.entries(for: "test-a") == [event] && reloaded.entries(for: "test-b").isEmpty)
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
        #expect(fixture.load().activeEntries == store.activeEntries)
        #expect(store.activeEntries.first?.note == "Bearbeitet" && store.activeEntries.first?.id == event.id)
        let draft = EntryDraft(childID: first)
        draft.tempText = "37,5"
        store.select(second)
        #expect(throws: CocoaError.self) { try draft.save(in: store) }
        #expect(draft.hasChanges && store.activeEntries.isEmpty)
        let other = sample(nil, medication: .saft)
        try store.save(other, editing: false)
        let savedOther = try #require(store.activeEntries.first)
        let reopened = fixture.load()
        #expect(reopened.activeChildId == second && reopened.activeEntries == [savedOther])
        reopened.select(first)
        try reopened.delete(ids: [event.id])
        #expect(fixture.load().activeEntries.isEmpty)
        #expect(fixture.load().entries(for: second) == [savedOther])
        try draft.save(in: reopened)
        #expect(!draft.hasChanges && reopened.activeEntries.first?.temperature.value == 37.5)
        try reopened.clearActiveChild()
        #expect(fixture.load().entries(for: second) == [savedOther])
        try reopened.deleteChild(id: second)
        #expect(!fixture.load().children.contains { $0.id == second })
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
            #expect(store.history(hours: hours, now: now.addingTimeInterval(800 * 3600)).events.isEmpty)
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
        let saved = try #require(initial.activeEntries.first)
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
        #expect(!store.loadFailed && store.activeEntries == [saved])
        #expect(fixture.notifications == [[saved]])
    }

    @Test func validEmptyStoreStaysEmpty() throws {
        let fixture = try Fixture()
        let bytes = Data(#"{"children":[],"entriesByChild":{}}"#.utf8)
        try bytes.write(to: fixture.file)
        let store = fixture.load()
        #expect(!store.loadFailed && store.activeChildId == nil && store.children.isEmpty)
        #expect(try Data(contentsOf: LocalDataStore(url: fixture.file).backupURL) == bytes)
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
        let entries = store.activeEntries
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
        #expect(store.children == profiles && store.activeEntries == entries)
        #expect(store.activeChildId == child.id && store.saveConfirmation == confirmation)
        #expect(fixture.prefs.string(forKey: "activeChildId") == child.id)
        #expect(fixture.notifications.isEmpty && fixture.exports.isEmpty)
        try FileManager.default.removeItem(at: fixture.file)
        try FileManager.default.moveItem(at: backup, to: fixture.file)
        try store.updateChild(edited)
        #expect(fixture.load().activeChild == edited)
        #expect(fixture.load().activeEntries == entries)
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
        #expect(fixture.load().activeEntries.map(\.id) == [other.id, entry.id])
        try store.delete(ids: [entry.id, other.id])
        #expect(fixture.load().activeEntries.isEmpty)
    }
}

extension RegressionTests {
    private var legacyMedication: String {
        """
        {"id":"00000000-0000-4000-8000-000000000022","timestamp":123.375,
         "site":"Ohr","medType":"Zäpfchen","dose":"Test","activeIngredient":"Probe",
         "note":"Notiz 🧪","wirkDurationHours":6}
        """
    }

    @Test func migrationPreservesFieldsAndBackup() throws {
        let fixture = try Fixture()
        let storage = LocalDataStore(url: fixture.file)
        let bytes = Data("""
        {"children":[{"id":"empty","name":"A","emoji":"A","createdAt":0}],
         "entriesByChild":{"orphan":[\(legacyMedication)]}}
        """.utf8)
        try bytes.write(to: fixture.file)
        fixture.prefs.set("orphan", forKey: "activeChildId")
        let store = fixture.load()
        #expect(store.children.map(\.id) == ["empty", "orphan"])
        #expect(store.activeChildId == "orphan" && store.activeIllnesses.isEmpty)
        let event = try #require(store.activeEntries.first)
        #expect(event.temperature.value == nil && event.temperature.site == .ohr)
        #expect(event.timestamp.timeIntervalSinceReferenceDate == 123.375)
        #expect(event.createdAt == nil && event.updatedAt == nil && event.illnessID == nil)
        #expect(event.medication.wirkDurationHours == 6 && event.medication.type == .zaepfchen)
        #expect(event.wirkEndDate == event.timestamp.addingTimeInterval(21600))
        #expect(event.note == "Notiz 🧪" && event.symptoms.isEmpty)
        #expect(try Data(contentsOf: storage.backupURL) == bytes)
        let migrated = try Data(contentsOf: fixture.file)
        let decoded = try JSONDecoder().decode(AppData.self, from: migrated)
        #expect(decoded.schemaVersion == 1 && decoded.profiles.count == 2)
        #expect(fixture.load().activeEntries == [event])
        #expect(try Data(contentsOf: fixture.file) == migrated)
        #expect(try Data(contentsOf: storage.backupURL) == bytes)
        #expect(fixture.exports.isEmpty)
    }

    @Test func interruptedMigrationIsRetryable() throws {
        let fixture = try Fixture()
        let storage = LocalDataStore(url: fixture.file)
        let bytes = Data(#"{"test":[]}"#.utf8)
        try bytes.write(to: fixture.file)
        let blocked = fixture.file.appendingPathExtension("migrating")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        let store = fixture.load()
        #expect(store.loadFailed && fixture.notifications.isEmpty)
        #expect(try Data(contentsOf: fixture.file) == bytes)
        #expect(try Data(contentsOf: storage.backupURL) == bytes)
        try FileManager.default.removeItem(at: blocked)
        store.retryLoading()
        #expect(!store.loadFailed && store.activeChildId == "test")
        #expect(try Data(contentsOf: storage.backupURL) == bytes)
    }

    @Test func conflictingBackupIsNeverReplaced() throws {
        let fixture = try Fixture()
        let storage = LocalDataStore(url: fixture.file)
        let bytes = Data(#"{"test":[]}"#.utf8)
        let backup = Data(#"{"other":[]}"#.utf8)
        try bytes.write(to: fixture.file)
        try backup.write(to: storage.backupURL)
        #expect(fixture.load().loadFailed)
        #expect(try Data(contentsOf: fixture.file) == bytes)
        #expect(try Data(contentsOf: storage.backupURL) == backup)
    }

    @Test func invalidLegacyDataRemainsUntouched() throws {
        let fixture = try Fixture()
        let unknown = legacyMedication.replacingOccurrences(of: "123.375", with: #"123.375,"extra":42"#)
        let child = #"{"id":"test","name":"A","emoji":"A","createdAt":0}"#
        for json in [
            "{\"a\":[\(legacyMedication),\(legacyMedication)]}",
            "{\"a\":[\(unknown)]}",
            "{\"children\":[\(child),\(child)],\"entriesByChild\":{}}",
            #"{"schemaVersion":2,"profiles":[]}"#
        ] {
            let bytes = Data(json.utf8)
            try bytes.write(to: fixture.file)
            #expect(fixture.load().loadFailed)
            #expect(try Data(contentsOf: fixture.file) == bytes)
        }
        #expect(fixture.notifications.isEmpty)
    }

    @Test func illnessRelationshipsAreProfileScoped() throws {
        let fixture = try Fixture()
        let storage = LocalDataStore(url: fixture.file)
        let illness = Illness(id: UUID(), title: "Testepisode", startedAt: now,
                              createdAt: now, updatedAt: now)
        var event = sample(nil, medication: .saft)
        event.illnessID = illness.id
        event.symptoms = ["Test A", "Test B"]
        event.wellbeing = "Testzustand"
        event.doctorVisit = "Testtermin"
        let a = ProfileData(child: Child(id: "a", name: "A", emoji: "A"), illnesses: [illness], events: [event])
        let b = ProfileData(child: Child(id: "b", name: "B", emoji: "B"))
        let data = AppData(profiles: [a, b])
        try storage.write(data)
        #expect(try storage.load(initialize: false) == data)
        let store = fixture.load()
        #expect(store.activeIllnesses == [illness] && store.activeEntries == [event])
        store.select("b")
        #expect(throws: CocoaError.self) { try store.save(event, editing: false) }
        #expect(store.activeEntries.isEmpty && store.activeIllnesses.isEmpty)
        #expect(try storage.load(initialize: false) == data)
        var invalid = data
        invalid.profiles[0].illnesses[0].endedAt = now.addingTimeInterval(-1)
        #expect(throws: CocoaError.self) { try storage.write(invalid) }
        #expect(try storage.load(initialize: false) == data)
    }
}

extension RegressionTests {
    @Test func auditDatesAndStableIdentity() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let event = sample(37)
        try store.save(event, editing: false)
        var saved = try #require(store.activeEntries.first)
        let created = try #require(saved.createdAt)
        #expect(saved.updatedAt == created)
        saved.note = "Bearbeitung"
        try store.save(saved, editing: true)
        let edited = try #require(fixture.load().activeEntries.first)
        #expect(edited.id == event.id && edited.timestamp == event.timestamp)
        #expect(edited.createdAt == created)
        let updated = try #require(edited.updatedAt)
        #expect(updated >= created)
    }

    @Test func migrationDoesNotMergeSimilarEntries() throws {
        let fixture = try Fixture()
        let other = legacyMedication.replacingOccurrences(of: "000000000022", with: "000000000023")
        let bytes = Data("{\"entriesByChild\":{\"test\":[\(legacyMedication),\(other)]}}".utf8)
        try bytes.write(to: fixture.file)
        let store = fixture.load()
        #expect(store.activeEntries.count == 2)
        #expect(store.activeEntries.map { String($0.id.uuidString.suffix(2)) } == ["22", "23"])
        #expect(fixture.load().activeEntries == store.activeEntries)
        #expect(try Data(contentsOf: LocalDataStore(url: fixture.file).backupURL) == bytes)
    }
}

extension RegressionTests {
    @Test(arguments: [true, false])
    func migratedHistoryThroughEditorAndExport(legacy: Bool) throws {
        let fixture = try Fixture()
        let groups = """
        {"test-a":[
            {"id":"00000000-0000-4000-8000-000000000001","timestamp":750000000,
             "temp":38.2,"site":"Ohr","medType":"Zäpfchen","dose":"75 mg",
             "activeIngredient":"Paracetamol","wirkDurationHours":6,"note":"Original"},
            {"id":"00000000-0000-4000-8000-000000000002","timestamp":749900000,
             "temp":37,"site":"Oral","medType":"Keines","dose":"—","activeIngredient":"—","note":"Altwert"}],
         "test-b":[\(legacyMedication)]}
        """
        let container = """
        {"children":[{"id":"test-b","name":"Profil B","emoji":"B","createdAt":0},
                     {"id":"test-a","name":"Profil A","emoji":"A","createdAt":1}],
         "entriesByChild":\(groups)}
        """
        let original = Data((legacy ? groups : container).utf8)
        try original.write(to: fixture.file)
        fixture.prefs.set("test-a", forKey: "activeChildId")
        fixture.prefs.set(true, forKey: "healthKitEnabled")
        let store = fixture.load()
        #expect(store.activeChildId == "test-a")
        let other = store.entries(for: "test-b")
        #expect(other.count == 1)
        let event = try #require(store.activeEntries.first)
        let edit = EntryDraft(childID: store.activeChildId, entry: event)
        edit.tempText = "38,6"
        edit.entry.note = "Bearbeitet"
        try edit.save(in: store)
        #expect(fixture.exports.isEmpty)
        let draft = EntryDraft(childID: store.activeChildId)
        draft.entry.timestamp = now.addingTimeInterval(-3600)
        draft.tempText = "37,4"
        try draft.save(in: store)
        #expect(fixture.exports == [37.4])
        let reopened = fixture.load()
        let child = try #require(reopened.activeChild)
        let range = VerlaufView.Range.h24
        let filtered = reopened.history(hours: range.hours, now: now).events
        let stats = FeverStore.stats(for: filtered)
        #expect(stats.count == 2 && stats.min == 37.4 && stats.max == 38.6 && stats.avg == 38)
        let edited = try #require(filtered.first { $0.id == event.id })
        #expect(edited.medication == event.medication && edited.temperature.site == .ohr)
        #expect(edited.timestamp == event.timestamp && edited.wirkEndDate == event.wirkEndDate)
        let scheduled = try #require(fixture.notifications.last)
        #expect(scheduled.count == 3 && scheduled == reopened.activeEntries)
        #expect(scheduled.filter { $0.medication.type != .keine }.map(\.id) == [event.id])
        let pdf = try PDFExporter.makePDF(child: child, entries: filtered, period: range.rawValue)
        let text = try #require(PDFDocument(data: pdf)?.string)
        #expect(text.contains("Bearbeitet") && text.contains("38,6") && text.contains("37,4"))
        #expect(text.components(separatedBy: "75 mg").count == 2)
        #expect(!text.contains("Altwert") && !text.contains("Probe"))
        reopened.select("test-b")
        #expect(reopened.activeEntries == other)
        #expect(try Data(contentsOf: LocalDataStore(url: fixture.file).backupURL) == original)
    }
}

extension RegressionTests {
    private func testIllness() -> Illness {
        Illness(id: UUID(), title: "Testepisode", startedAt: now, createdAt: now, updatedAt: now)
    }

    @Test func illnessLifecycle() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let id = try #require(store.activeChildId)
        var illness = testIllness()
        try store.saveIllness(illness, childID: id, editing: false)
        try store.saveIllness(testIllness(), childID: id, editing: false)
        #expect(store.activeIllnesses.count == 2)
        illness.endedAt = now.addingTimeInterval(3600)
        illness.note = "Testnotiz"
        try store.saveIllness(illness, childID: id, editing: true)
        let saved = try #require(fixture.load().activeIllnesses.first)
        #expect(saved.endedAt == illness.endedAt && saved.note == illness.note)
        illness.endedAt = nil
        try store.saveIllness(illness, childID: id, editing: true)
        let reopened = try #require(fixture.load().activeIllnesses.first)
        #expect(reopened.id == illness.id && reopened.endedAt == nil && reopened.createdAt == now)
        #expect(store.activeEntries.isEmpty)
    }

    @Test func illnessValidationAndProfileGuard() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let id = try #require(store.activeChildId)
        var illness = testIllness()
        illness.title = "  "
        #expect(throws: CocoaError.self) { try store.saveIllness(illness, childID: id, editing: false) }
        illness.title = "Test"
        illness.endedAt = now.addingTimeInterval(-60)
        #expect(throws: CocoaError.self) { try store.saveIllness(illness, childID: id, editing: false) }
        #expect(store.activeIllnesses.isEmpty && store.saveConfirmation == nil)
        illness.endedAt = nil
        try store.saveIllness(illness, childID: id, editing: false)
        try store.addChild(name: "Test B", emoji: "B")
        store.select(try #require(store.children.last?.id))
        #expect(throws: CocoaError.self) { try store.saveIllness(illness, childID: id, editing: true) }
        #expect(throws: CocoaError.self) { try store.deleteIllness(id: illness.id, childID: id) }
        #expect(store.activeIllnesses.isEmpty)
        store.select(id)
        #expect(store.activeIllnesses.first?.id == illness.id)
    }

    @Test func observationsWithoutTemperature() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        store.setHealthKitEnabled(true)
        let draft = EntryDraft(childID: store.activeChildId, illnessForm: true)
        draft.entry.note = " "
        draft.entry.symptoms = ["  "]
        #expect(throws: (any Error).self) { try draft.save(in: store) }
        draft.entry.symptoms = [" Test A ", "", "Test B"]
        draft.entry.wellbeing = " Testzustand "
        draft.entry.doctorVisit = "Testtermin"
        try draft.save(in: store)
        let event = try #require(fixture.load().activeEntries.first)
        #expect(event.symptoms == ["Test A", "Test B"] && event.wellbeing == "Testzustand")
        #expect(event.doctorVisit == "Testtermin" && event.illnessID == nil)
        #expect(!event.hasMeasurementOrMedication && fixture.exports.isEmpty)
        #expect(FeverStore.stats(for: store.activeEntries).count == 0)
        #expect(NotificationService.request(for: store.activeEntries, now: now) == nil)
    }

    @Test func illnessMedicationRemainsSingleWhenUnlinked() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let child = try #require(store.activeChildId)
        let illness = testIllness()
        try store.saveIllness(illness, childID: child, editing: false)
        let draft = EntryDraft(childID: child, illnessForm: true)
        draft.entry.illnessID = illness.id
        draft.entry.timestamp = now
        draft.entry.medication = MedicationAdministration(type: .saft, dose: "Test", activeIngredient: "Probe")
        try draft.save(in: store)
        let event = try #require(store.activeEntries.first)
        #expect(throws: CocoaError.self) { try draft.save(in: store) }
        let edit = EntryDraft(childID: child, entry: event)
        edit.entry.note = "Bearbeitet"
        try edit.save(in: store)
        #expect(store.activeEntries.count == 1 && store.activeEntries.first?.illnessID == illness.id)
        try store.deleteIllness(id: illness.id, childID: child)
        let loaded = fixture.load()
        #expect(loaded.activeIllnesses.isEmpty && loaded.activeEntries.count == 1)
        let remaining = try #require(loaded.activeEntries.first)
        #expect(remaining.id == event.id && remaining.illnessID == nil && remaining.note == "Bearbeitet")
        #expect(remaining.medication == event.medication && remaining.wirkEndDate == event.wirkEndDate)
    }

    @Test func failedIllnessDeletionKeepsLinks() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let child = try #require(store.activeChildId)
        let illness = testIllness()
        try store.saveIllness(illness, childID: child, editing: false)
        var event = sample()
        event.illnessID = illness.id
        try store.save(event, editing: false)
        let before = store.activeEntries
        try FileManager.default.moveItem(at: fixture.file, to: fixture.directory.appendingPathComponent("saved"))
        try FileManager.default.createDirectory(at: fixture.file, withIntermediateDirectories: false)
        #expect(throws: CocoaError.self) { try store.deleteIllness(id: illness.id, childID: child) }
        #expect(store.activeIllnesses.first?.id == illness.id && store.activeEntries == before)
    }
}

extension RegressionTests {
    @Test(arguments: [24, 48, 168, 720])
    func overlappingIllnessesWithoutEvents(hours: Int) throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let child = try #require(store.activeChildId)
        let start = now.addingTimeInterval(-Double(hours) * 3600)
        let before = start.addingTimeInterval(-1)
        let after = now.addingTimeInterval(1)
        let periods: [(Date, Date?)] = [
            (before, before), (before, start), (before, nil),
            (before, after), (now, now), (after, nil)
        ]
        for (index, period) in periods.enumerated() {
            var illness = testIllness()
            illness.title = "Test \(index)"
            illness.startedAt = period.0
            illness.endedAt = period.1
            try store.saveIllness(illness, childID: child, editing: false)
        }
        let history = store.history(hours: hours, now: now)
        #expect(history.events.isEmpty && history.reportEntries.isEmpty)
        #expect(Set(history.illnesses.map(\.title)) == ["Test 1", "Test 2", "Test 3", "Test 4"])
        #expect(store.history(hours: nil, now: now).illnesses.count == 6)
    }

    @Test func sharedHistoryKeepsOneEventPerID() throws {
        let fixture = try Fixture()
        let store = fixture.load()
        let child = try #require(store.activeChildId)
        let illness = testIllness()
        try store.saveIllness(illness, childID: child, editing: false)
        var combined = sample(38, medication: .saft)
        combined.illnessID = illness.id
        combined.symptoms = ["Test"]
        var observation = sample(nil, at: now.addingTimeInterval(-1))
        observation.illnessID = illness.id
        observation.doctorVisit = "Testtermin"
        let medication = sample(nil, medication: .zaepfchen)
        let future = sample(40, at: now.addingTimeInterval(1))
        for event in [combined, medication, future, observation] {
            try store.save(event, editing: false)
        }
        let calls = fixture.notifications.count
        let history = store.history(hours: 24, now: now)
        #expect(history.events.map(\.id) == [medication.id, combined.id, observation.id])
        #expect(history.reportEntries.map(\.id) == [medication.id, combined.id])
        #expect(FeverStore.stats(for: history.events).count == 1)
        let linked = store.history(hours: nil, illnessID: illness.id, now: now)
        #expect(linked.events.map(\.id) == [combined.id, observation.id])
        #expect(fixture.notifications.count == calls)
        try store.delete(ids: [combined.id])
        #expect(store.history(hours: nil, illnessID: illness.id).events.map(\.id) == [observation.id])
        #expect(store.history(hours: 24, now: now).reportEntries.map(\.id) == [medication.id])
        try store.clearActiveChild()
        let reloaded = fixture.load().history(hours: nil)
        #expect(reloaded.events.isEmpty && reloaded.illnesses.map(\.id) == [illness.id])
    }
}
