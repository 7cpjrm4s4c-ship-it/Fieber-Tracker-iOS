import SwiftUI
import UIKit

@MainActor
enum PDFExporter {
    enum ExportError: Error {
        case empty, chart, document
    }

    private static let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("FieberTracker-Reports", isDirectory: true)

    // Only at process launch, before any shares can be in progress.
    static func removePreviousReports() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func export(child: Child, entries: [HealthEvent], period: String) throws -> URL {
        let data = try makePDF(child: child, entries: entries, period: period)
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        let url = folder.appendingPathComponent("Fieber-Tracker-\(date.string(from: Date())).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    private static let page = CGRect(x: 0, y: 0, width: 210 * 72.0 / 25.4, height: 297 * 72.0 / 25.4)
    private static let margin: CGFloat = 15 * 72 / 25.4
    private static let width = page.width - 2 * margin
    private static let ink = UIColor(red: 24/255, green: 51/255, blue: 78/255, alpha: 1)
    private static let orange = UIColor(red: 229/255, green: 138/255, blue: 53/255, alpha: 1)
    private static let pale = UIColor(red: 241/255, green: 245/255, blue: 249/255, alpha: 1)
    private static let muted = UIColor(red: 100/255, green: 116/255, blue: 139/255, alpha: 1)
    private static let columns: [CGFloat] = [8, 118, 206, 310]
    private static let bodyFont = UIFont.systemFont(ofSize: 10)

    private static func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 10,
                              bold: Bool = false, color: UIColor? = nil, limit: CGFloat? = nil) {
        var font = UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let length = (value as NSString).size(withAttributes: [.font: font]).width
        if let limit, length > limit {
            font = font.withSize(size * limit / length)
        }
        (value as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color ?? ink])
    }

    private static func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor) {
        color.setFill()
        UIRectFill(CGRect(x: x, y: y, width: w, height: h))
    }

    // TextKit supplies actual line breaks, including composed characters and explicit newlines.
    private static func lines(_ text: String, width: CGFloat) -> [String] {
        let storage = NSTextStorage(string: text, attributes: [.font: bodyFont])
        let layout = NSLayoutManager()
        let box = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(box)
        var result: [String] = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: box)) { _, _, _, range, _ in
            let chars = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            result.append((text as NSString).substring(with: chars).trimmingCharacters(in: .newlines))
        }
        return result
    }

    private enum Row {
        case values([String])
        case note(String)
        case continuation(String)
        case divider

        var height: CGFloat {
            switch self {
            case .divider: return 12
            default: return 15
            }
        }

        @MainActor
        func draw(at y: CGFloat) {
            switch self {
            case .values(let values):
                for (x, value) in zip(columns, values) {
                    label(value, x, y)
                }
            case .note(let text):
                label(text, 8, y)
            case .continuation(let text):
                label(text, 8, y, 9, bold: true, color: muted)
            case .divider:
                fill(0, y + 4, width, 0.8, pale)
            }
        }
    }

    private static func rows(for entry: HealthEvent, date: String) -> [Row] {
        var medication = ["—"]
        if entry.medication.type != .keine {
            medication = [entry.medication.type.rawValue, entry.medication.dose, entry.medication.activeIngredient].filter { !$0.isEmpty }
            if entry.medication.type == .zaepfchen, let hours = entry.medication.wirkDurationHours {
                medication.append("Wirkzeit: \(hours) h")
            }
        }
        let details = lines(medication.joined(separator: " · "), width: width - 318)
        let temperature = entry.hasInvalidTemperature ? "Ungültig" : entry.temperatureText
        var rows: [Row] = [.values([date, temperature, entry.temperature.value == nil ? "—" : entry.temperature.site.rawValue,
                                    details.first ?? "—"])]
        rows += details.dropFirst().map { .values(["", "", "", $0]) }
        if entry.hasInvalidTemperature {
            rows += lines("Ungültiger Messwert: " + entry.temperatureText + " (nicht ausgewertet)", width: width - 16).map(Row.note)
        }
        if !entry.note.isEmpty {
            rows += lines("Notiz: " + entry.note, width: width - 16).map(Row.note)
        }
        rows.append(.divider)
        return rows
    }

    private static func paginate(_ entries: [HealthEvent], formatter: DateFormatter, firstTop: CGFloat) -> [[Row]] {
        let bottom = page.height - margin * 2 - 30
        var pages: [[Row]] = [[]]
        var y = firstTop
        for entry in entries {
            let date = formatter.string(from: entry.timestamp)
            let block = rows(for: entry, date: date)
            let height = block.reduce(CGFloat.zero) { $0 + $1.height }
            // Keep normal entries together. Split overlong ones only between printed lines.
            if y + height > bottom && (height <= bottom - 66 || bottom - y < 45) {
                pages.append([])
                y = 66
            }
            for row in block {
                if y + row.height > bottom {
                    if case .divider = row { continue }
                    pages.append([.continuation("\(date) · Fortsetzung")])
                    y = 81
                }
                pages[pages.count - 1].append(row)
                y += row.height
            }
        }
        return pages
    }

    private static func chartImage(_ entries: [HealthEvent]) throws -> UIImage {
        let chart = TempChart(entries: entries, height: 174)
            .frame(width: width, height: 182)
            .background(Color.white)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .medium)
            .environment(\.timeZone, .current)
        let renderer = ImageRenderer(content: chart)
        renderer.scale = 300 / 72
        guard let image = renderer.uiImage else { throw ExportError.chart }
        return image
    }

    static func makePDF(child: Child, entries: [HealthEvent], period: String) throws -> Data {
        guard !entries.isEmpty else { throw ExportError.empty }
        let sorted = entries.sorted { $0.timestamp < $1.timestamp }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        let created = formatter.string(from: Date())
        let interval = formatter.string(from: sorted[0].timestamp) + " – " + formatter.string(from: sorted[sorted.count - 1].timestamp)
        let stats = FeverStore.stats(for: sorted)
        let chart = stats.count > 0 ? try chartImage(sorted) : nil
        let firstTop: CGFloat = chart == nil ? 282 : 440
        let pages = paginate(sorted, formatter: formatter, firstTop: firstTop)
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for (index, rows) in pages.enumerated() {
                context.beginPage()
                fill(0, 0, page.width, page.height, .white)
                let cg = context.cgContext
                cg.saveGState()
                cg.translateBy(x: margin, y: margin)
                if index == 0 {
                    fill(0, 0, 4, 43, orange)
                    label("Fieber Tracker", 14, -2, 22, bold: true)
                    label("Gesundheits- und Temperaturverlauf", 14, 26, 12, color: muted)
                    label(child.name, 0, 55, 16, bold: true, limit: width)
                    label("Berichtszeitraum: \(period)  ·  \(interval)", 0, 80, limit: width)
                    label("Erstellt am \(created) Uhr", 0, 95, color: muted)
                    let values = [stats.min, stats.max, stats.avg].map {
                        $0.map { HealthEvent.number($0) + " °C" } ?? "—"
                    } + [String(stats.count)]
                    let cell = (width + 6) / 4
                    for (i, title) in ["Minimum", "Maximum", "Mittelwert", "Messungen"].enumerated() {
                        let x = CGFloat(i) * cell
                        fill(x, 119, cell - 6, 53, pale)
                        label(title, x + 10, 126, color: muted)
                        label(values[i], x + 10, 141, 16, bold: true)
                    }
                    label("Temperaturverlauf (°C)", 0, 186, 12, bold: true)
                    if let chart {
                        chart.draw(in: CGRect(x: 0, y: 205, width: width, height: 182))
                    } else {
                        label("Keine Temperaturmessungen im gewählten Zeitraum.", 0, 207, color: muted)
                    }
                } else {
                    label("Fieber Tracker  ·  \(child.name)", 0, 0, 12, bold: true, limit: width)
                }
                var y: CGFloat = index == 0 ? firstTop : 66
                label("Verlaufsübersicht", 0, y - 47, 12, bold: true)
                fill(0, y - 27, width, 21, ink)
                for (x, title) in zip(columns, ["Datum / Uhrzeit", "Temperatur", "Messort", "Medikament"]) {
                    label(title, x, y - 23, 10, bold: true, color: .white)
                }
                for row in rows {
                    row.draw(at: y)
                    y += row.height
                }
                let footer = page.height - 2 * margin - 12
                fill(0, footer - 8, width, 1, orange)
                label("Erstellt mit Fieber Tracker", 0, footer, 9, color: muted)
                label("Seite \(index + 1) / \(pages.count)", width - 90, footer, 9, color: muted)
                cg.restoreGState()
            }
        }
        guard !data.isEmpty else { throw ExportError.document }
        return data
    }
}
