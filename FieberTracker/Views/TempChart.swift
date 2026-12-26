import Charts
import SwiftUI

/// Temperaturdiagramm mit Fieber-Referenzlinie bei 38,5 °C (Swift Charts, iOS 16+).
struct TempChart: View {

    let entries: [FeverEntry]

    private var plotted: [FeverEntry] {
        entries.filter { $0.temp != nil }.sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        if plotted.count < 2 {
            Text("Mindestens 2 Messungen für den Graphen")
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        } else {
            Chart {
                ForEach(plotted) { entry in
                    if let t = entry.temp {
                        LineMark(
                            x: .value("Zeit", entry.timestamp),
                            y: .value("Temperatur", t)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.red.gradient)

                        PointMark(
                            x: .value("Zeit", entry.timestamp),
                            y: .value("Temperatur", t)
                        )
                        .foregroundStyle(color(for: t))
                    }
                }
                RuleMark(y: .value("Fieber", 38.5))
                    .foregroundStyle(Color.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartYScale(domain: yDomain)
            .chartYAxis {
                AxisMarks(values: [36, 37, 37.5, 38, 38.5, 39, 40, 41]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(String(format: "%.1f", v))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().month())
                }
            }
            .frame(height: 180)
            .padding(.vertical, 4)
        }
    }

    private var yDomain: ClosedRange<Double> {
        let temps = plotted.compactMap { $0.temp }
        let minT = max(35, (temps.min() ?? 36) - 0.5)
        let maxT = min(42.5, (temps.max() ?? 38.5) + 0.5)
        return minT...maxT
    }

    private func color(for t: Double) -> Color {
        if t >= 38.5 { return .red }
        if t >= 37.5 { return .orange }
        return .green
    }
}
