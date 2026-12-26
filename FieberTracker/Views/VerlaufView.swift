import SwiftUI

struct VerlaufView: View {
    private struct SharedPDF: Identifiable {
        let url: URL

        var id: String { url.absoluteString }
    }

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

    @State private var range: Range = .all
    @State private var editing: FeverEntry?
    @State private var sharedPDF: SharedPDF?
    @State private var exportFailed = false
    @State private var confirmClear = false

    private var filtered: [FeverEntry] {
        store.filteredEntries(hours: range.hours)
            .sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        List {
            if let med = store.latestMedEntry {
                Section {
                    WirkzeitBanner(entry: med)
                        .listRowInsets(EdgeInsets())
                }
            }

            Section {
                Picker("Zeitraum", selection: $range) {
                    ForEach(Range.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
            }

            Section {
                statsRow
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
                    let entries = filtered
                    for index in indexSet where index < entries.count {
                        store.delete(id: entries[index].id)
                    }
                }
            } header: {
                Text(String(filtered.count) + (filtered.count == 1 ? " Eintrag" : " Einträge"))
            } footer: {
                if filtered.isEmpty {
                    Text("Keine Einträge im gewählten Zeitraum.")
                }
            }
        }
        .sheet(item: $editing) { entry in
            EditEntrySheet(entry: entry)
        }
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
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    exportPDF()
                } label: {
                    Image(systemName: "doc")
                }
                .accessibilityLabel("PDF für den ausgewählten Zeitraum exportieren")
                .disabled(filtered.isEmpty || sharedPDF != nil)
                Button {
                    confirmClear = true
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .confirmationDialog(
            "Alle Einträge von " + (store.activeChild?.name ?? "dem ausgewählten Kind") + " löschen?",
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive) {
                store.clearActiveChild()
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    // MARK: - Statistik

    private var statsRow: some View {
        let s = FeverStore.stats(for: filtered)
        return HStack {
            stat(value: String(s.count), label: "Messungen")
            Spacer()
            stat(value: s.max.map { TempChart.number($0) } ?? "—", label: "Höchst °C")
            Spacer()
            stat(value: s.avg.map { TempChart.number($0) } ?? "—", label: "Ø Temp °C")
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - PDF

    private func exportPDF() {
        guard let child = store.activeChild else { return }
        let entries = filtered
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

    let entry: FeverEntry

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        f.locale = Locale(identifier: "de_DE")
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.temp.map { TempChart.number($0) + " °C" } ?? "—")
                    .font(.title3.bold())
                Spacer()
                Text(Self.formatter.string(from: entry.timestamp))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 6) {
                badge
                if entry.medType != .keine {
                    chip(icon: "pills", text: entry.medType.rawValue + " · " + entry.dose + " · " + entry.activeIngredient)
                }
                if !entry.note.isEmpty {
                    chip(icon: "note.text", text: "Notiz")
                }
            }
            Text(entry.site.rawValue)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var badge: some View {
        let cls = entry.tempClass
        return Text(cls.label)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color(for: cls).opacity(0.18), in: Capsule())
            .foregroundColor(color(for: cls))
    }

    private func color(for cls: TempClass) -> Color {
        switch cls {
        case .normal: return .green
        case .elevated: return .orange
        case .fever: return .red
        }
    }

    private func chip(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}
