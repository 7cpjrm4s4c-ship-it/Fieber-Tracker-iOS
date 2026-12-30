import SwiftUI

/// Banner mit Live-Countdown der Wirkzeit des letzten Fiebermittels.
struct WirkzeitBanner: View {

    let entry: HealthEvent

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let end = entry.wirkEndDate ?? now
            let total = end.timeIntervalSince(entry.timestamp)
            let left = end.timeIntervalSince(now)

            VStack(alignment: .leading, spacing: AppSpacing.standard) {
                HStack {
                    Label("Wirkzeit · " + entry.medication.type.rawValue, systemImage: "pills")
                        .font(.subheadline.bold())
                    Spacer()
                    if left <= 0 {
                        Text("Abgelaufen")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    } else {
                        Text(countdown(left))
                            .font(.headline.monospacedDigit())
                            .foregroundColor(left < 2 * 3600 ? .orange : .primary)
                    }
                }

                Text(entry.medication.dose + " · " + entry.medication.activeIngredient)
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack {
                    timeColumn(label: "Gegeben", date: entry.timestamp)
                    Spacer()
                    timeColumn(label: left <= 0 ? "Abgelaufen" : "Wirksam bis", date: end)
                }
                .font(.caption)

                ProgressView(value: min(max(left / max(total, 1), 0), 1))
                    .tint(left <= 0 ? .gray : (left < 2 * 3600 ? .orange : .red))
            }
            .padding(AppSpacing.standard)
            .background(
                (left <= 0 ? Color.gray : Color.red).opacity(0.12),
                in: RoundedRectangle(cornerRadius: AppSpacing.cardRadius, style: .continuous)
            )
        }
    }

    private func countdown(_ seconds: TimeInterval) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        return String(format: "%dh %02dm", h, m)
    }

    private func timeColumn(label: String, date: Date) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.tight) {
            Text(label)
                .foregroundColor(.secondary)
            Text(Self.timeFormatter.string(from: date))
                .bold()
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.locale = Locale(identifier: "de_DE")
        return f
    }()
}
