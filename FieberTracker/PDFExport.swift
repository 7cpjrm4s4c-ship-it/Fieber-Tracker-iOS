import Foundation
import UIKit

/// Erzeugt ein A4-PDF des Temperatur- und Medikamentenverlaufs eines Kindes.
enum PDFExporter {

    static func makePDF(child: Child, entries: [FeverEntry]) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)

        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .short
        df.locale = Locale(identifier: "de_DE")

        let sorted = entries.sorted { $0.timestamp > $1.timestamp }

        return renderer.pdfData { context in
            var y: CGFloat = 48

            func beginPage() {
                context.beginPage()
                y = 48
            }

            func draw(_ text: String, size: CGFloat = 11, bold: Bool = false, indent: CGFloat = 0) {
                let font = bold
                    ? UIFont.boldSystemFont(ofSize: size)
                    : UIFont.systemFont(ofSize: size)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor.black
                ]
                (text as NSString).draw(
                    at: CGPoint(x: 48 + indent, y: y),
                    withAttributes: attributes
                )
                y += font.lineHeight + 4
            }

            beginPage()
            draw("Fieber Tracker", size: 18, bold: true)
            draw("Verlauf von " + child.name, size: 13, bold: true)
            draw("Exportiert am " + df.string(from: Date()), size: 9)
            y += 10

            for entry in sorted {
                if y > pageRect.height - 70 { beginPage() }

                let tempText = entry.temp.map { String(format: "%.1f °C", $0) } ?? "ohne Messung"
                draw(df.string(from: entry.timestamp) + " · " + tempText + " · " + entry.site.rawValue, bold: true)

                var medLine = "Kein Fiebermittel"
                if entry.medType != .keine {
                    medLine = entry.medType.rawValue + " · " + entry.dose + " · " + entry.activeIngredient
                    if entry.medType == .zaepfchen, let h = entry.wirkDurationHours {
                        medLine += " (Wirkzeit " + String(h) + " h)"
                    }
                }
                draw(medLine, indent: 12)

                if !entry.note.isEmpty {
                    draw("Notiz: " + entry.note, indent: 12)
                }
                y += 6
            }

            if sorted.isEmpty {
                draw("Keine Einträge vorhanden.")
            }
        }
    }
}
