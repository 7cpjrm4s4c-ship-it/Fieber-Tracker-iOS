import Charts
import SwiftUI

struct TempChart: View {
    let entries: [FeverEntry]
    var height: CGFloat = 180

    var body: some View {
        let points = entries.filter { $0.measuredTemperature != nil }.sorted { $0.timestamp < $1.timestamp }
        if let first = points.first, let last = points.last {
            let span = last.timestamp.timeIntervalSince(first.timestamp)
            let padding = span == 0 ? 60 : span * 0.08
            let times = first.timestamp.addingTimeInterval(-padding)...last.timestamp.addingTimeInterval(padding)
            let temperatures = points.compactMap(\.measuredTemperature)
            let lower = min(38.5, temperatures.min() ?? 38.5) - 0.4
            let upper = max(38.5, temperatures.max() ?? 38.5) + 0.4
            let ticks = span == 0 ? [first.timestamp] : (0...3).map {
                first.timestamp.addingTimeInterval(span * Double($0) / 3)
            }

            Chart {
                ForEach(points) { entry in
                    if let t = entry.measuredTemperature {
                        LineMark(x: .value("Zeit", entry.timestamp), y: .value("Temperatur", t))
                            .interpolationMethod(.linear)
                            .foregroundStyle(Color.red.gradient)
                        PointMark(x: .value("Zeit", entry.timestamp), y: .value("Temperatur", t))
                            .foregroundStyle(color(for: entry.tempClass))
                    }
                }
                RuleMark(y: .value("Fieber", 38.5))
                    .foregroundStyle(Color.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartYScale(domain: lower...upper)
            .chartXScale(domain: times)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let t = value.as(Double.self) {
                            Text(verbatim: Self.number(t))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            VStack(spacing: 1) {
                                Text(date, format: .dateTime.day(.twoDigits).month(.twoDigits))
                                if span < 3 * 86400 {
                                    if span > 0 && span < 180 {
                                        Text(date, format: .dateTime.hour().minute().second())
                                    } else {
                                        Text(date, format: .dateTime.hour().minute())
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "de_DE"))
            .frame(height: height)
            .padding(.vertical, 4)
        } else {
            Text("Keine Temperaturmessungen im gewählten Zeitraum.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(1)))
    }

    private func color(for level: TempClass) -> Color {
        switch level {
        case .normal: return .green
        case .elevated: return .orange
        case .fever: return .red
        }
    }
}
