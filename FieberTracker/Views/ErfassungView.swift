import SwiftUI

struct ErfassungView: View {
    @EnvironmentObject private var store: FeverStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var entry: FeverEntry
    @State private var tempText: String
    @State private var wirk: Int
    @State private var errorText: String?
    private let editing: Bool

    private enum Field { case temperature, note }

    init(entry: FeverEntry? = nil) {
        editing = entry != nil
        _entry = State(initialValue: entry ?? FeverEntry(
            temp: nil, timestamp: Date(), site: .rektal, medType: .keine,
            dose: "—", activeIngredient: "Paracetamol", note: ""
        ))
        _tempText = State(initialValue: entry?.temp.map {
            String($0).replacingOccurrences(of: ".", with: ",")
        } ?? "")
        _wirk = State(initialValue: entry?.wirkDurationHours ?? 8)
    }

    var body: some View {
        ScrollViewReader { proxy in
            form
                .task(id: focus) {
                    guard focus == .note else { return }
                    // Wait for the keyboard to resize the form before scrolling its final section.
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    withAnimation { proxy.scrollTo(Field.note, anchor: .top) }
                }
        }
    }

    private var form: some View {
        Form {
            Section("Messung") {
                HStack {
                    TextField("36,0", text: $tempText)
                        .keyboardType(.decimalPad)
                        .font(.title2)
                        .focused($focus, equals: .temperature)
                    Text("°C")
                        .foregroundColor(.secondary)
                    Spacer()
                    if let t = try? FeverEntry.validatedTemperature(tempText, medication: entry.medType) {
                        let level = TempClass(temperature: t)
                        Text(level.label)
                            .font(.caption)
                            .padding(.horizontal, AppSpacing.small)
                            .padding(.vertical, AppSpacing.tight)
                            .background(level.color.opacity(0.2), in: Capsule())
                    }
                }
                DatePicker("Uhrzeit / Datum", selection: $entry.timestamp)
                Picker("Messort", selection: $entry.site) {
                    ForEach(MeasurementSite.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                if focus == .note { focus = nil }
            })

            Section("Fiebermittel") {
                Picker("Mittel", selection: $entry.medType) {
                    ForEach(MedType.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                if entry.medType != .keine {
                    Picker("Menge", selection: $entry.dose) {
                        ForEach(entry.medType.doses, id: \.self) { d in
                            Text(d).tag(d)
                        }
                    }
                    Picker("Wirkstoff", selection: $entry.activeIngredient) {
                        Text("Paracetamol").tag("Paracetamol")
                        Text("Ibuprofen").tag("Ibuprofen")
                    }
                    if entry.medType == .zaepfchen {
                        Picker("Wirkzeit Zäpfchen", selection: $wirk) {
                            Text("6 Stunden").tag(6)
                            Text("7 Stunden").tag(7)
                            Text("8 Stunden").tag(8)
                        }
                    }
                    Text(entry.medType.hint)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .simultaneousGesture(TapGesture().onEnded { focus = nil })

            Section("Notiz (optional)") {
                TextEditor(text: $entry.note)
                    .frame(minHeight: 70)
                    .focused($focus, equals: .note)
                    .id(Field.note)
            }

            if !editing {
                Section {
                    Button(action: save) {
                        Label("Eintrag speichern", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .listSectionSpacing(AppSpacing.section)
        // Leave room for the floating keyboard toolbar below the last action.
        .safeAreaPadding(.bottom, focus == .note ? 4 * AppSpacing.section : 0)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if editing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: save)
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { focus = nil }
            }
        }
        .onAppear {
            if !editing { wirk = store.wirkDefault }
        }
        .onDisappear { focus = nil }
        .onChange(of: store.activeChildId) { focus = nil }
        .onChange(of: entry.medType) { _, type in
            entry.dose = type.doses.first ?? "—"
            if type == .keine || entry.activeIngredient == "—" {
                entry.activeIngredient = "Paracetamol"
            }
        }
        .alert("Eintrag nicht gespeichert", isPresented: Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }

    private func save() {
        do {
            var draft = entry
            draft.temp = try FeverEntry.validatedTemperature(tempText, medication: draft.medType)
            if draft.medType == .keine {
                draft.dose = "—"
                draft.activeIngredient = "—"
            }
            draft.wirkDurationHours = draft.medType == .zaepfchen ? wirk : nil
            if !editing { draft.note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines) }
            try store.save(draft, editing: editing)
            focus = nil
            if editing {
                dismiss()
            } else {
                if draft.medType == .zaepfchen { store.setWirkDefault(wirk) }
                entry.id = UUID()
                entry.note = ""
                entry.timestamp = Date()
                tempText = ""
            }
        } catch let error as FeverEntry.ValidationError {
            errorText = error.localizedDescription
        } catch {
            errorText = String(localized: "Die Daten konnten nicht gespeichert werden. Deine Eingaben bleiben erhalten. Bitte prüfe den Speicherplatz und versuche es erneut.")
        }
    }
}
