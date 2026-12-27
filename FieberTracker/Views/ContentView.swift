import SwiftUI

enum AppSpacing {
    static let tight: CGFloat = 4
    static let small: CGFloat = 8
    static let card: CGFloat = 12
    static let section: CGFloat = 16
}

struct ContentView: View {

    @EnvironmentObject private var store: FeverStore
    @State private var confirmation: UUID?
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.activeChild != nil {
                    childSelector
                        .padding(.horizontal)
                        .padding(.vertical, AppSpacing.small)

                    Picker("Ansicht", selection: $tab) {
                        Text("📝 Erfassung").tag(0)
                        Text("📋 Verlauf").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if tab == 0 {
                        ErfassungView()
                    } else {
                        VerlaufView()
                    }
                } else {
                    emptyState
                }
            }
            .overlay(alignment: .bottom) {
                if confirmation != nil {
                    Label("Eintrag gespeichert", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .padding(AppSpacing.card)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, AppSpacing.section)
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: store.saveConfirmation) { _, value in
                confirmation = value
            }
            .task(id: confirmation) {
                guard confirmation != nil else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { confirmation = nil }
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

    // MARK: - Leerer Zustand (kein Kind angelegt)

    private var emptyState: some View {
        VStack(spacing: AppSpacing.section) {
            Spacer()
            Text("👶")
                .font(.system(size: 56))
            Text("Noch kein Kind angelegt")
                .font(.title3.bold())
            Text("Erstellen Sie ein Kinderprofil, um Messungen und Medikamente zu erfassen.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            NavigationLink {
                ChildManagementView()
            } label: {
                Label("Kind anlegen", systemImage: "person.crop.circle.badge.plus")
                    .bold()
                    .padding(.horizontal, AppSpacing.small)
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Divider()
            NavigationLink {
                ChildManagementView()
            } label: {
                Label("Kinder verwalten", systemImage: "person.crop.circle.badge.plus")
            }
        } label: {
            HStack(spacing: AppSpacing.card) {
                Text(store.activeChild?.emoji ?? "👶")
                    .font(.system(size: 34))
                VStack(alignment: .leading, spacing: AppSpacing.tight) {
                    Text(store.activeChild?.name ?? "")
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
            .padding(AppSpacing.card)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var subtitle: String {
        let entries = store.activeEntries
        let count = FeverStore.stats(for: entries).count
        guard let last = entries.filter({ $0.measuredTemperature != nil })
            .max(by: { $0.timestamp < $1.timestamp })?.measuredTemperature else {
            return "Keine Messungen"
        }
        let title = count == 1 ? "1 Messung" : "\(count) Messungen"
        return title + " · Zuletzt " + FeverEntry.number(last) + " °C"
    }
}
