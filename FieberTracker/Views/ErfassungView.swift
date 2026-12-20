import SwiftUI

struct ErfassungView: View {

    @EnvironmentObject private var store: FeverStore

    @State private var tempText = ""
    @State private var timestamp = Date()
    @State private var site: MeasurementSite = .rektal
    @State private var medType: MedType = .keine
    @State private var dose = "60 mg"
    @State private var activeIngredient = "Paracetamol"
    @State private var note = ""
    @State private var wirk = 8
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("Messung") {
                HStack {
                    TextField("36,0", text: $tempText)
                        .keyboardType(.decimalPad)
                        .font(.title2)
                    Text("°C")
                        .foregroundColor(.secondary)
                    Spacer()
                    tempBadge
                }
                DatePicker("Uhrzeit / Datum", selection: $timestamp)
                Picker("Messort", selection: $site) {
                    ForEach(MeasurementSite.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
            }

            Section("Fiebermittel") {
                Picker("Mittel", selection: $medType) {
                    ForEach(MedType.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                if medType != .keine {
                    Picker("Menge", selection: $dose) {
                        ForEach(medType.doses, id: \.self) { d in
                            Text(d).tag(d)
                        }
                    }
                    Picker("Wirkstoff", selection: $activeIngredient) {
                        Text("Paracetamol").tag("Paracetamol")
                        Text("Ibuprofen").tag("Ibuprofen")
                    }
                    if medType == .zaepfchen {
                        Picker("Wirkzeit Zäpfchen", selection: $wirk) {
                            Text("6 Stunden").tag(6)
                            Text("7 Stunden").tag(7)
                            Text("8 Stunden").tag(8)
                        }
                    }
                    Text(medType.hint)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

            Section("Notiz (optional)") {
                TextEditor(text: $note)
                    .frame(minHeight: 70)
            }

            Section {
                Button {
                    save()
                } label: {
                    Label("Eintrag speichern", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .foregroundColor(.red)
                        .font(.footnote)
                }
            }
        }
        .onAppear {
            wirk = store.wirkDefault
        }
        .onChange(of: medType) { _, _ in
            dose = medType.doses.first ?? "—"
            if medType == .keine {
                activeIngredient = "Paracetamol"
            }
        }
    }

    // MARK: - Hilfsansichten

    @ViewBuilder
    private var tempBadge: some View {
        if let t = parsedTemp {
            let cls = tempClass(for: t)
            Text(cls.label)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(color(for: cls).opacity(0.2), in: Capsule())
                .foregroundColor(color(for: cls))
        }
    }

    private func tempClass(for t: Double) -> TempClass {
        if t < 37.5 { return .normal }
        if t < 38.5 { return .elevated }
        return .fever
    }

    private func color(for cls: TempClass) -> Color {
        switch cls {
        case .normal: return .green
        case .elevated: return .orange
        case .fever: return .red
        }
    }

    /// Akzeptiert Punkt und Komma als Dezimaltrennzeichen.
    private var parsedTemp: Double? {
        let normalized = tempText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized) else { return nil }
        return value
    }

    // MARK: - Speichern

    private func save() {
        errorText = nil

        let temp = parsedTemp
        if let temp, temp < 34 || temp > 42.5 {
            errorText = "Bitte gültige Temperatur eingeben (34–42,5 °C)."
            return
        }
        if temp == nil && medType == .keine {
            errorText = "Bitte Temperatur oder Fiebermittel angeben."
            return
        }

        let entry = FeverEntry(
            temp: temp,
            timestamp: timestamp,
            site: site,
            medType: medType,
            dose: medType == .keine ? "—" : dose,
            activeIngredient: medType == .keine ? "—" : activeIngredient,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            wirkDurationHours: medType == .zaepfchen ? wirk : nil
        )

        store.add(entry)

        // Felder zurücksetzen
        tempText = ""
        note = ""
        timestamp = Date()
        if medType == .zaepfchen {
            store.setWirkDefault(wirk)
        }
    }
}
