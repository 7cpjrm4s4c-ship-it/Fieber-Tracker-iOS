import SwiftUI

struct VerlaufView: View {
    @EnvironmentObject private var store: FeverStore

    enum Range: String, CaseIterable, Identifiable {
        case all = "Gesamter Verlauf"
        case h24 = "Letzte 24 Stunden"
        case h48 = "Letzte 48 Stunden"
        case h168 = "Letzte 7 Tage"
        case h720 = "Letzte 30 Tage"

        var id: String { rawValue }

        var hours: Int? {
            switch self {
            case .all: return nil
            case .h24: return 24
            case .h48: return 48
            case .h168: return 168
            case .h720: return 720
            }
        }
    }

    var scrollRequest = 0
    @Binding var range: Range
    let history: FeverStore.History
    @State private var editingIllness: Illness?

    var body: some View {
        ScrollViewReader { proxy in
            eventList(history.events)
                .onChange(of: scrollRequest) { proxy.scrollTo("historyTop", anchor: .top) }
        }
    }

    private func eventList(_ filtered: [HealthEvent]) -> some View {
        let medication = filtered.first { $0.medication.type != .keine }
        return List {
            if let med = medication {
                Section {
                    WirkzeitBanner(entry: med)
                        .listRowInsets(EdgeInsets())
                        .id("historyTop")
                }
            }

            Section {
                Picker("Zeitraum", selection: $range) {
                    ForEach(Range.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
                .id(medication == nil ? "historyTop" : "range")
            }

            Section {
                statsRow(filtered)
            } header: {
                Text("Statistik")
            }

            Section {
                TempChart(entries: filtered)
            } header: {
                Text("Temperaturverlauf")
            }

            if !history.illnesses.isEmpty {
                Section("Erkrankungen im Zeitraum") {
                    ForEach(history.illnesses) { illness in
                        Button { editingIllness = illness } label: {
                            IllnessSummary(illness: illness)
                        }
                    }
                }
            }

            Section {
                ForEach(filtered) { entry in
                    EventRow(entry: entry, illnessForm: false)
                }
            } header: {
                Text(String(filtered.count) + (filtered.count == 1 ? " Eintrag" : " Einträge"))
            } footer: {
                if filtered.isEmpty {
                    Text("Keine Einträge im gewählten Zeitraum.")
                }
            }
        }
        .groupedContent(top: 0, hideTopScrollEdge: true)
        .sheet(item: $editingIllness) { illness in
            if let id = store.activeChildId {
                IllnessEditor(childID: id, illness: illness)
            }
        }
    }

    // MARK: - Statistik

    private func statsRow(_ filtered: [HealthEvent]) -> some View {
        let s = FeverStore.stats(for: filtered)
        return HStack {
            stat(value: String(s.count), label: "Messungen")
            Spacer()
            stat(value: s.max.map { HealthEvent.number($0) } ?? "—", label: "Höchst °C")
            Spacer()
            stat(value: s.avg.map { HealthEvent.number($0) } ?? "—", label: "Ø Temp °C")
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(value: String, label: String) -> some View {
        VStack(spacing: AppSpacing.tight) {
            Text(value)
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

}

struct HistoryActions: ToolbarContent {
    @EnvironmentObject private var store: FeverStore
    let reportEntries: [HealthEvent]
    let range: VerlaufView.Range

    private struct SharedPDF: Identifiable {
        let url: URL

        var id: String { url.absoluteString }
    }

    @State private var sharedPDF: SharedPDF?
    @State private var exportFailed = false
    @State private var storageFailed = false
    @State private var confirmClear = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                exportPDF(reportEntries)
            } label: {
                Label("PDF teilen", systemImage: "square.and.arrow.up")
            }
            .disabled(reportEntries.isEmpty || sharedPDF != nil)
            .sheet(item: $sharedPDF) { pdf in
                ShareSheet(url: pdf.url) { failed in
                    sharedPDF = nil
                    exportFailed = failed
                }
            }
            .alert("PDF konnte nicht erstellt oder geteilt werden", isPresented: $exportFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Bitte prüfe den verfügbaren Speicherplatz und versuche es erneut.")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                confirmClear = true
            } label: {
                Label("Alle Einträge löschen", systemImage: "trash")
            }
            .disabled(store.activeEntries.isEmpty)
            .storageAlert($storageFailed)
            .confirmationDialog(
                "Alle Einträge von " + (store.activeChild?.name ?? "dem ausgewählten Kind") + " löschen?",
                isPresented: $confirmClear,
                titleVisibility: .visible
            ) {
                Button("Löschen", role: .destructive) {
                    do { try store.clearActiveChild() }
                    catch { storageFailed = true }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Alle Verlaufseinträge dieses Profils werden unabhängig vom Zeitraum gelöscht. Die Erkrankungen bleiben erhalten.")
            }
        }
    }

    // MARK: - PDF

    private func exportPDF(_ entries: [HealthEvent]) {
        guard let child = store.activeChild else { return }
        guard !entries.isEmpty else { return }
        do {
            let url = try PDFExporter.export(child: child, entries: entries, period: range.rawValue)
            sharedPDF = SharedPDF(url: url)
        } catch {
            exportFailed = true
        }
    }
}

// MARK: - Eintragszeile

struct EventRow: View {
    @EnvironmentObject private var store: FeverStore
    let entry: HealthEvent
    let illnessForm: Bool
    @State private var editing = false
    @State private var deleting = false
    @State private var storageFailed = false

    var body: some View {
        Button { editing = true } label: {
            EntryRow(entry: entry).foregroundStyle(.primary)
        }
        .swipeActions(allowsFullSwipe: false) {
            Button("Löschen", role: .destructive) { deleting = true }
        }
        .sheet(isPresented: $editing) {
            EditEntrySheet(entry: entry, childID: store.activeChildId, illnessForm: illnessForm)
        }
        .confirmationDialog("Verlaufseintrag löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Eintrag löschen", role: .destructive) {
                do { try store.delete(ids: [entry.id]) }
                catch { storageFailed = true }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Eintrag vom \(entry.timestamp.formatted(date: .numeric, time: .shortened)) wird aus allen Ansichten entfernt.")
        }
        .storageAlert($storageFailed)
    }
}

private struct EntryRow: View {

    @EnvironmentObject private var store: FeverStore
    let entry: HealthEvent

    private var heading: String {
        if entry.temperature.value != nil { return entry.temperatureText }
        if entry.medication.type != .keine { return String(localized: "Medikament") }
        if entry.doctorVisit != nil { return String(localized: "Arztbesuch") }
        if !entry.symptoms.isEmpty { return String(localized: "Beschwerden") }
        if entry.wellbeing != nil { return String(localized: "Befinden") }
        return String(localized: "Notiz")
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        f.locale = Locale(identifier: "de_DE")
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.standard) {
            HStack {
                Text(heading)
                    .font(.title3.bold())
                Spacer()
                Text(Self.formatter.string(from: entry.timestamp))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: AppSpacing.standard) {
                if entry.hasInvalidTemperature {
                    Text("Ungültiger Messwert").font(.caption.bold())
                } else if entry.temperature.value != nil {
                    badge
                }
                if entry.medication.type != .keine {
                    chip(icon: "pills", text: entry.medication.type.rawValue + " · " + entry.medication.dose + " · " + entry.medication.activeIngredient)
                }
            }
            if let id = entry.illnessID, let illness = store.activeIllnesses.first(where: { $0.id == id }) {
                Label(illness.displayName, systemImage: "cross.case").font(.subheadline)
            }
            if !entry.symptoms.isEmpty { Text(entry.symptoms.joined(separator: ", ")) }
            if let wellbeing = entry.wellbeing { Text("Befinden: \(wellbeing)") }
            if let visit = entry.doctorVisit { Text("Arztbesuch: \(visit)") }
            if !entry.note.isEmpty { Text(entry.note).lineLimit(3) }
            if entry.temperature.value != nil {
                Text(entry.temperature.site.rawValue)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var badge: some View {
        let cls = entry.tempClass
        return Text(cls.label)
            .font(.caption2.bold())
            .padding(.horizontal, AppSpacing.standard)
            .padding(.vertical, AppSpacing.tight)
            .background(cls.color.opacity(0.18), in: Capsule())
            .foregroundStyle(.primary)
    }

    private func chip(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2)
            .padding(.horizontal, AppSpacing.standard)
            .padding(.vertical, AppSpacing.tight)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}
