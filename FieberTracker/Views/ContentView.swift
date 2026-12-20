import SwiftUI

struct ContentView: View {

    @EnvironmentObject private var store: FeverStore
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                childSelector
                    .padding(.horizontal)
                    .padding(.top, 6)

                Picker("Ansicht", selection: $tab) {
                    Text("📝 Erfassung").tag(0)
                    Text("📋 Verlauf").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 6)

                if tab == 0 {
                    ErfassungView()
                } else {
                    VerlaufView()
                }
            }
            .navigationTitle("Fieber Tracker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
        }
    }

    // MARK: - Kinderauswahl

    private var childSelector: some View {
        Menu {
            ForEach(store.children) { child in
                Button {
                    store.select(child.id)
                } label: {
                    Label(child.name, systemImage: child.id == store.activeChildId ? "checkmark" : "person")
                }
            }
        } label: {
            HStack(spacing: 10) {
                Text(store.activeChild.emoji)
                    .font(.system(size: 34))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.activeChild.name)
                        .font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var subtitle: String {
        let entries = store.entries(for: store.activeChildId)
        if entries.isEmpty { return "Keine Messungen" }
        let last = entries.max { $0.timestamp < $1.timestamp }
        let tempText = last?.temp.map { String(format: "%.1f °C", $0) } ?? "—"
        return String(entries.count) + " Messungen · Zuletzt " + tempText
    }
}
