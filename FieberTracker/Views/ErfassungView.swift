import SwiftUI

/// Transient form state shared by the tabs. Editing uses its own draft.
@Observable
final class EntryDraft {
    var entry: HealthEvent
    var tempText: String
    var wirk: Int
    let editing: Bool
    let illnessForm: Bool
    private var original: HealthEvent
    private var originalWirk: Int
    let childID: String?

    init(childID: String?, entry: HealthEvent? = nil, wirkDefault: Int = 8, illnessForm: Bool = false) {
        self.illnessForm = illnessForm
        self.childID = childID
        editing = entry != nil
        let initial = entry ?? HealthEvent(
            temp: nil, timestamp: Date(), site: .rektal, medType: .keine,
            dose: "—", activeIngredient: "Paracetamol", note: ""
        )
        original = initial
        self.entry = initial
        tempText = entry?.temperature.value.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? ""
        let hours = entry?.medication.wirkDurationHours ?? wirkDefault
        originalWirk = hours
        wirk = hours
    }

    var hasChanges: Bool {
        let initialText = original.temperature.value.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? ""
        return tempText != initialText || entry != original || wirk != originalWirk
    }

    @MainActor
    func save(in store: FeverStore) throws {
        guard let childID, childID == store.activeChildId else { throw CocoaError(.fileNoSuchFile) }
        var draft = entry
        if illnessForm {
            draft.symptoms = draft.symptoms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            draft.wellbeing = cleaned(draft.wellbeing)
            draft.doctorVisit = cleaned(draft.doctorVisit)
        }
        if illnessForm && !draft.hasIllnessDetails && cleaned(draft.note) == nil &&
            draft.medication.type == .keine && cleaned(tempText) == nil {
            throw DraftError.empty
        }
        if illnessForm && cleaned(tempText) == nil {
            draft.temperature.value = nil
        } else {
            draft.temperature.value = try HealthEvent.validatedTemperature(tempText, medication: draft.medication.type)
        }
        if draft.medication.type == .keine {
            draft.medication.dose = "—"
            draft.medication.activeIngredient = "—"
        }
        draft.medication.wirkDurationHours = draft.medication.type == .zaepfchen ? wirk : nil
        if !editing { draft.note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines) }
        try store.save(draft, editing: editing)
        if !editing {
            if draft.medication.type == .zaepfchen { store.setWirkDefault(wirk) }
            // A sheet closes after saving. Keep its ID stable until dismissal.
            if illnessForm { return }
            // Keep the selected site and medication as before, but start a fresh entry.
            entry.id = UUID()
            entry.illnessID = nil
            entry.timestamp = Date()
            entry.note = ""
            tempText = ""
            original = entry
            originalWirk = wirk
        }
    }

    private enum DraftError: Error { case empty }

    private func cleaned(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    static func message(for error: Error) -> String {
        if error is DraftError {
            return String(localized: "Bitte dokumentiere eine Beobachtung, eine Messung oder ein Medikament.")
        }
        if let validation = error as? HealthEvent.ValidationError { return validation.localizedDescription }
        return String(localized: "Die Daten konnten nicht gespeichert werden. Deine Eingaben bleiben erhalten. Bitte prüfe den Speicherplatz und versuche es erneut.")
    }
}

struct ErfassungView: View {
    @EnvironmentObject private var store: FeverStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @Bindable var draft: EntryDraft
    @State private var errorText: String?
    var scrollRequest = 0

    private enum Field { case temperature, note, symptoms, wellbeing, visit }
    private var modal: Bool { draft.editing || draft.illnessForm }

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onChange(of: scrollRequest) { proxy.scrollTo(Field.temperature, anchor: .top) }
                .toolbarVisibility(focus == nil ? .automatic : .hidden, for: .tabBar)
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
            if draft.illnessForm {
                Section("Verlaufseintrag") {
                    DatePicker("Uhrzeit / Datum", selection: $draft.entry.timestamp)
                    illnessPicker
                }
                Section("Beobachtungen") {
                    TextField("Symptome, eines pro Zeile", text: Binding(
                        get: { draft.entry.symptoms.joined(separator: "\n") },
                        set: { draft.entry.symptoms = $0.components(separatedBy: "\n") }
                    ), axis: .vertical)
                    .focused($focus, equals: .symptoms)
                    TextField("Allgemeines Befinden", text: Binding(
                        get: { draft.entry.wellbeing ?? "" }, set: { draft.entry.wellbeing = $0 }
                    ), axis: .vertical)
                    .focused($focus, equals: .wellbeing)
                    TextField("Arztbesuch", text: Binding(
                        get: { draft.entry.doctorVisit ?? "" }, set: { draft.entry.doctorVisit = $0 }
                    ), axis: .vertical)
                    .focused($focus, equals: .visit)
                }
            }
            if !draft.illnessForm || draft.entry.temperature.value != nil {
                measurement
            }
            medication
            Section("Notiz (optional)") {
                TextEditor(text: $draft.entry.note)
                    .frame(minHeight: 70)
                    .focused($focus, equals: .note)
                    .id(Field.note)
            }

            if !modal {
                Section {
                    Button(action: save) {
                        Label("Eintrag speichern", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .interactiveDismissDisabled(modal && draft.hasChanges)
        .groupedContent(top: modal ? AppSpacing.standard : 0, hideTopScrollEdge: !modal)
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            if focus != nil {
                Button("Fertig") { focus = nil }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .padding(.trailing)
                    .padding(.bottom, AppSpacing.standard)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if modal {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: save)
                }
            }
        }
        .onDisappear { focus = nil }
        .onChange(of: store.activeChildId) { focus = nil }
        .onChange(of: draft.entry.medication.type) { _, type in
            guard draft.hasChanges else { return }
            draft.entry.medication.dose = type.doses.first ?? "—"
            if type == .keine || draft.entry.medication.activeIngredient == "—" {
                draft.entry.medication.activeIngredient = "Paracetamol"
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

    private var illnessPicker: some View {
        Picker("Erkrankung", selection: $draft.entry.illnessID) {
            Text("Ohne Zuordnung").tag(UUID?.none)
            ForEach(store.activeIllnesses) { illness in
                Text(illness.displayName)
                    .tag(Optional(illness.id))
            }
        }
    }

    private var measurement: some View {
        Section {
            HStack {
                TextField("36,0", text: $draft.tempText)
                    .keyboardType(.decimalPad)
                    .font(.title2)
                    .focused($focus, equals: .temperature)
                Text("°C")
                    .foregroundColor(.secondary)
                Spacer()
                if let t = try? HealthEvent.validatedTemperature(draft.tempText, medication: draft.entry.medication.type) {
                    let level = TempClass(temperature: t)
                    Text(level.label)
                        .font(.caption)
                        .padding(.horizontal, AppSpacing.standard)
                        .padding(.vertical, AppSpacing.tight)
                        .background(level.color.opacity(0.2), in: Capsule())
                }
            }
            if !draft.illnessForm {
                DatePicker("Uhrzeit / Datum", selection: $draft.entry.timestamp)
                if !store.activeIllnesses.isEmpty { illnessPicker }
            }
            Picker("Messort", selection: $draft.entry.temperature.site) {
                ForEach(MeasurementSite.allCases) { s in
                    Text(s.rawValue).tag(s)
                }
            }
        } header: {
            Text("Messung").id(Field.temperature)
        }
        .simultaneousGesture(TapGesture().onEnded {
            if focus == .note { focus = nil }
        })
    }

    private var medication: some View {
        Section("Fiebermittel") {
            Picker("Mittel", selection: $draft.entry.medication.type) {
                ForEach(MedType.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            if draft.entry.medication.type != .keine {
                Picker("Menge", selection: $draft.entry.medication.dose) {
                    ForEach(draft.entry.medication.type.doses, id: \.self) { d in
                        Text(d).tag(d)
                    }
                }
                Picker("Wirkstoff", selection: $draft.entry.medication.activeIngredient) {
                    Text("Paracetamol").tag("Paracetamol")
                    Text("Ibuprofen").tag("Ibuprofen")
                }
                if draft.entry.medication.type == .zaepfchen {
                    Picker("Wirkzeit Zäpfchen", selection: $draft.wirk) {
                        Text("6 Stunden").tag(6)
                        Text("7 Stunden").tag(7)
                        Text("8 Stunden").tag(8)
                    }
                }
                Text(draft.entry.medication.type.hint)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { focus = nil })

    }

    private func save() {
        do {
            try draft.save(in: store)
            focus = nil
            if modal { dismiss() }
        } catch {
            errorText = EntryDraft.message(for: error)
        }
    }
}
