import Foundation

// MARK: - Messort

enum MeasurementSite: String, CaseIterable, Codable, Identifiable {
    case rektal = "Rektal"
    case axillar = "Axillar (Achsel)"
    case oral = "Oral"
    case ohr = "Ohr"
    case stirn = "Stirn"

    var id: String { rawValue }
}

// MARK: - Fiebermittel

enum MedType: String, CaseIterable, Codable, Identifiable {
    case keine = "Keines"
    case zaepfchen = "Zäpfchen"
    case saft = "Saft"

    var id: String { rawValue }

    var doses: [String] {
        switch self {
        case .keine:
            return ["—"]
        case .zaepfchen:
            return ["60 mg", "75 mg", "125 mg", "250 mg"]
        case .saft:
            return ["2,5 ml", "3,75 ml", "5 ml", "7,5 ml"]
        }
    }

    var hint: String {
        switch self {
        case .keine:
            return ""
        case .zaepfchen:
            return "Für Kleinkinder ab 6 kg"
        case .saft:
            return "Dosierung nach Körpergewicht"
        }
    }

    var defaultWirkHours: Int {
        switch self {
        case .keine:
            return 0
        case .zaepfchen:
            return 8
        case .saft:
            return 8
        }
    }
}

// MARK: - Eintrag

enum TempClass {
    case normal
    case elevated
    case fever

    init(temperature: Double) {
        self = temperature < 37.5 ? .normal : (temperature < 38.5 ? .elevated : .fever)
    }

    var label: String {
        switch self {
        case .normal: return "Kein Fieber"
        case .elevated: return "Erhöhte Temp."
        case .fever: return "Fieber"
        }
    }
}

struct Illness: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var note: String?
    let createdAt: Date
    var updatedAt: Date
}

// Keep the recorded site even for legacy entries without a reading.
struct TemperatureMeasurement: Codable, Equatable {
    var value: Double?
    var site: MeasurementSite
}

struct MedicationAdministration: Codable, Equatable {
    var type: MedType
    var dose: String
    var activeIngredient: String
    var wirkDurationHours: Int?

    func endDate(from timestamp: Date) -> Date? {
        guard type != .keine else { return nil }
        let hours = type == .zaepfchen ? (wirkDurationHours ?? 8) : 8
        return timestamp.addingTimeInterval(Double(hours) * 3600)
    }
}

struct HealthEvent: Identifiable, Codable, Equatable {
    var id: UUID
    var timestamp: Date
    var illnessID: UUID?
    var temperature: TemperatureMeasurement
    var medication: MedicationAdministration
    var symptoms: [String] = []
    var wellbeing: String?
    var doctorVisit: String?
    var note: String
    var createdAt: Date?
    var updatedAt: Date?

    init(id: UUID = UUID(), temp: Double? = nil, timestamp: Date, site: MeasurementSite = .rektal,
         medType: MedType = .keine, dose: String = "—", activeIngredient: String = "—",
         note: String = "", wirkDurationHours: Int? = nil) {
        self.id = id
        self.timestamp = timestamp
        temperature = TemperatureMeasurement(value: temp, site: site)
        medication = MedicationAdministration(type: medType, dose: dose,
            activeIngredient: activeIngredient, wirkDurationHours: wirkDurationHours)
        self.note = note
    }

    var hasIllnessDetails: Bool {
        !symptoms.isEmpty || wellbeing != nil || doctorVisit != nil
    }

    var hasMeasurementOrMedication: Bool {
        temperature.value != nil || medication.type != .keine
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(1)))
    }

    static let temperatureRange = 34.0...42.5

    enum ValidationError: LocalizedError {
        case missing, invalid

        var errorDescription: String? {
            switch self {
            case .missing: return String(localized: "Bitte Temperatur oder Fiebermittel angeben.")
            case .invalid: return String(localized: "Bitte eine gültige Temperatur zwischen 34 und 42,5 °C eingeben.")
            }
        }
    }

    static func validatedTemperature(_ input: String, medication: MedType) throws -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            guard medication != .keine else { throw ValidationError.missing }
            return nil
        }
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard normalized.allSatisfy({ $0.isNumber || $0 == "." }),
              let value = Double(normalized), temperatureRange.contains(value) else {
            throw ValidationError.invalid
        }
        return value
    }

    var measuredTemperature: Double? {
        guard let temp = temperature.value, Self.temperatureRange.contains(temp) else { return nil }
        return temp
    }

    var hasInvalidTemperature: Bool { temperature.value != nil && measuredTemperature == nil }

    var temperatureText: String {
        guard let temp = temperature.value else { return "—" }
        if hasInvalidTemperature { return String(temp).replacingOccurrences(of: ".", with: ",") + " °C" }
        return Self.number(temp) + " °C"
    }

    var tempClass: TempClass {
        temperature.value.map(TempClass.init(temperature:)) ?? .normal
    }

    /// Ende der Wirkzeit; Saft fest 8 Stunden, Zäpfchen einstellbar 6 bis 8 Stunden.
    var wirkEndDate: Date? {
        medication.endDate(from: timestamp)
    }
}

// MARK: - Kind

/// Editierbares Kinderprofil. Die Verwaltung erfolgt über die
/// Kinderverwaltung (ChildManagementView); es gibt keine fest hinterlegten Profile.
struct Child: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var emoji: String
    var createdAt: Date = Date()
}

/// Emoji-Auswahl für die Kinderverwaltung.
enum ChildEmoji {
    static let options: [String] = [
        "👶🏻", "👧🏻", "👦🏻", "🧒🏻", "👧🏼", "👦🏼",
        "🧒🏼", "👧🏽", "👦🏽", "🧒🏽", "👧🏾", "👦🏾"
    ]
}
