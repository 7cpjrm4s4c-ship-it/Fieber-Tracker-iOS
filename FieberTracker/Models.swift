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

    var label: String {
        switch self {
        case .normal: return "Kein Fieber"
        case .elevated: return "Erhöhte Temp."
        case .fever: return "Fieber"
        }
    }
}

struct FeverEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var temp: Double?
    var timestamp: Date
    var site: MeasurementSite
    var medType: MedType
    var dose: String
    var activeIngredient: String
    var note: String
    /// Wirkzeit in Stunden; nur für Zäpfchen relevant, sonst nil.
    var wirkDurationHours: Int?

    var measuredTemperature: Double? {
        guard let temp, (34...42.5).contains(temp) else { return nil }
        return temp
    }

    var hasTemperature: Bool { temp != nil }

    var tempClass: TempClass {
        guard let t = temp else { return .normal }
        if t < 37.5 { return .normal }
        if t < 38.5 { return .elevated }
        return .fever
    }

    /// Ende der Wirkzeit; Saft fest 8 Stunden, Zäpfchen einstellbar 6 bis 8 Stunden.
    var wirkEndDate: Date? {
        switch medType {
        case .keine:
            return nil
        case .zaepfchen:
            let hours = Double(wirkDurationHours ?? 8)
            return timestamp.addingTimeInterval(hours * 3600)
        case .saft:
            return timestamp.addingTimeInterval(8 * 3600)
        }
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
