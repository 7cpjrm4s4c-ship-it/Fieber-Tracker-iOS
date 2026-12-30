import SwiftUI

enum Appearance: String {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct SettingsView: View {

    @EnvironmentObject private var store: FeverStore
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var healthKitStatus = ""

    var body: some View {
        Form {
            Section("Darstellung") {
                Picker("Erscheinungsbild", selection: $appearance) {
                    Text("System").tag(Appearance.system)
                    Text("Hell").tag(Appearance.light)
                    Text("Dunkel").tag(Appearance.dark)
                }
            }

            Section {
                Picker("Wirkzeit Zäpfchen (Standard)", selection: Binding(
                    get: { store.wirkDefault },
                    set: { store.setWirkDefault($0) }
                )) {
                    Text("6 Stunden").tag(6)
                    Text("7 Stunden").tag(7)
                    Text("8 Stunden").tag(8)
                }
            } header: {
                Text("Fieber")
            } footer: {
                Text("Dieser Wert wird bei neuen Zäpfchen-Einträgen vorausgewählt. Saft hat eine feste Wirkzeit von 8 Stunden.")
            }

            Section {
                NavigationLink {
                    ChildManagementView()
                } label: {
                    Label("Kinder verwalten", systemImage: "person.crop.circle.badge.plus")
                }
            } header: {
                Text("Kinder")
            } footer: {
                Text("Kinder anlegen, umbenennen oder löschen. Die Anzahl der Kinder ist nicht begrenzt.")
            }

            Section {
                Toggle("Temperaturen nach HealthKit exportieren", isOn: Binding(
                    get: { store.healthKitEnabled },
                    set: { enabled in
                        if enabled {
                            HealthKitService.shared.requestAuthorization { success in
                                store.setHealthKitEnabled(success)
                                healthKitStatus = success
                                    ? "HealthKit verbunden. Neue Messungen werden automatisch gespeichert."
                                    : "HealthKit ist auf diesem Gerät nicht verfügbar oder die Berechtigung wurde abgelehnt."
                            }
                        } else {
                            store.setHealthKitEnabled(false)
                            healthKitStatus = ""
                        }
                    }
                ))
                if !healthKitStatus.isEmpty {
                    Text(healthKitStatus)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("HealthKit")
            } footer: {
                Text("Die App schreibt Fiebermessungen ausschließlich in HealthKit. Gesundheitsdaten werden nicht gelesen und nicht verlassen das Gerät.")
            }

            Section {
                Text("Alle Daten werden ausschließlich lokal auf diesem Gerät gespeichert. Es gibt keine Server-Verbindung und keine Nutzerkonten.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } header: {
                Text("Datenschutz")
            }
        }
        .groupedContent()
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
    }
}
