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
    let filtered: [HealthEvent]
    @State private var storageFailed = false
    @State private var editing: HealthEvent?
    var body: some View {
        ScrollViewReader { proxy in
            history(filtered)
                .storageAlert($storageFailed)
                .onChange(of: scrollRequest) { proxy.scrollTo("historyTop", anchor: .top) }
        }
    }

    private func history(_ filtered: [HealthEvent]) -> some View {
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

            Section {
                ForEach(filtered) { entry in
                    EntryRow(entry: entry)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = entry }
                }
                .onDelete { indexSet in
                    let ids = Set(indexSet.compactMap { filtered.indices.contains($0) ? filtered[$0].id : nil })
                    do { try store.delete(ids: ids) }
                    catch { storageFailed = true }
                }
            } header: {
                Text(String(filtered.count) + (filtered.count == 1 ? " Eintrag" : " Einträge"))
            } footer: {
                if filtered.isEmpty {
                    Text("Keine Einträge im gewählten Zeitraum.")
                }
            }
        }
        .groupedContent(top: 0)
        .sheet(item: $editing) { entry in
            EditEntrySheet(entry: entry, childID: store.activeChildId)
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
    let filtered: [HealthEvent]
    let range: VerlaufView.Range

    private var reportEntries: [HealthEvent] {
        filtered.filter(\.hasMeasurementOrMedication)
    }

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

struct EntryRow: View {

    @EnvironmentObject private var store: FeverStore
    let entry: HealthEvent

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
                Text(entry.hasMeasurementOrMedication ? entry.temperatureText : String(localized: "Beobachtung"))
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
                if !entry.note.isEmpty {
                    chip(icon: "note.text", text: "Notiz")
                }
            }
            if let id = entry.illnessID, let illness = store.activeIllnesses.first(where: { $0.id == id }) {
                Text(illness.title).font(.subheadline.bold())
            }
            if !entry.symptoms.isEmpty { Text(entry.symptoms.joined(separator: ", ")) }
            if let wellbeing = entry.wellbeing { Text("Befinden: \(wellbeing)") }
            if let visit = entry.doctorVisit { Text("Arztbesuch: \(visit)") }
            if !entry.hasMeasurementOrMedication && !entry.note.isEmpty { Text(entry.note) }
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
