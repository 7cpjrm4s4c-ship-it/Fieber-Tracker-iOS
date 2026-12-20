import SwiftUI

/// Bearbeitung eines bestehenden Eintrags.
struct EditEntrySheet: View {

    @EnvironmentObject private var store: FeverStore
    @Environment(\.dismiss) private var dismiss

    @State private var entry: FeverEntry

    init(entry: FeverEntry) {
        _entry = State(initialValue: entry)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Messung") {
                    TextField("Temperatur (leer = ohne Messung)", value: $entry.temp, format: .number)
                        .keyboardType(.decimalPad)
                    DatePicker("Uhrzeit / Datum", selection: $entry.timestamp)
                    Picker("Messort", selection: $entry.site) {
                        ForEach(MeasurementSite.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                }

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
                            Picker("Wirkzeit Zäpfchen", selection: Binding(
                                get: { entry.wirkDurationHours ?? 8 },
                                set: { entry.wirkDurationHours = $0 }
                            )) {
                                Text("6 Stunden").tag(6)
                                Text("7 Stunden").tag(7)
                                Text("8 Stunden").tag(8)
                            }
                        }
                    }
                }

                Section("Notiz") {
                    TextEditor(text: $entry.note)
                        .frame(minHeight: 70)
                }
            }
            .navigationTitle("Eintrag bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Speichern") {
                        store.update(entry)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
