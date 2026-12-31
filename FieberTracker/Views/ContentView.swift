import SwiftUI

enum AppSpacing {
    static let tight: CGFloat = 4
    static let standard: CGFloat = 10
    static let cardRadius: CGFloat = 20
}

extension View {
    func storageAlert(_ presented: Binding<Bool>) -> some View {
        alert("Änderung nicht gespeichert", isPresented: presented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Die bisherigen Daten bleiben erhalten. Bitte prüfe den verfügbaren Speicherplatz und versuche es erneut.")
        }
    }

    func groupedContent(top: CGFloat = AppSpacing.standard, hideTopScrollEdge: Bool = false) -> some View {
        self
            .scrollEdgeEffectHidden(hideTopScrollEdge, for: .top)
            .listSectionSpacing(AppSpacing.standard)
            .contentMargins(.top, top, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
    }
}

struct ContentView: View {
    private enum Area { case fever, illness, history }

    @EnvironmentObject private var store: FeverStore
    @State private var confirmation: UUID?
    @State private var tab: Area = .fever
    @State private var range: VerlaufView.Range = .all
    @State private var feverScroll = 0
    @State private var illnessScroll = 0
    @State private var historyScroll = 0
    @State private var draft = EntryDraft(childID: nil)
    @State private var pendingChild: Child?
    @State private var saveError: String?

    private var selection: Binding<Area> {
        Binding(get: { tab }, set: { next in
            if next == tab {
                switch next {
                case .fever: feverScroll += 1
                case .history: historyScroll += 1
                case .illness: illnessScroll += 1
                }
            }
            tab = next
        })
    }

    var body: some View {
        let history = store.history(hours: range.hours)
        NavigationStack {
            VStack(spacing: 0) {
                if store.loadFailed {
                    ContentUnavailableView {
                        Label("Daten nicht verfügbar", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("Die Daten konnten nicht geladen oder vorbereitet werden. Änderungen sind zum Schutz deiner Daten gesperrt.")
                    } actions: {
                        Button("Erneut versuchen") { store.retryLoading() }
                    }
                } else if store.activeChild != nil {
                    childSelector
                        .padding(.horizontal)
                        .padding(.vertical, AppSpacing.standard)

                    TabView(selection: selection) {
                        Tab("Fieber", systemImage: "thermometer", value: Area.fever) {
                            ErfassungView(draft: draft, scrollRequest: feverScroll)
                        }
                        Tab("Krankheit", systemImage: "cross.case", value: Area.illness) {
                            if let child = store.activeChild {
                                IllnessView(childID: child.id, scrollRequest: illnessScroll)
                                    .id(child.id)
                            }
                        }
                        Tab("Verlauf", systemImage: "chart.line.uptrend.xyaxis", value: Area.history) {
                            VerlaufView(scrollRequest: historyScroll, range: $range, history: history)
                        }
                    }
                    .tabBarMinimizeBehavior(.never)
                } else {
                    emptyState
                }
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .onChange(of: store.activeChildId, initial: true) {
                guard draft.childID != store.activeChildId else { return }
                draft = EntryDraft(childID: store.activeChildId, wirkDefault: store.wirkDefault)
            }
            .onChange(of: store.wirkDefault) {
                if !draft.hasChanges {
                    draft = EntryDraft(childID: store.activeChildId, wirkDefault: store.wirkDefault)
                }
            }
            .confirmationDialog("Ungespeicherter Eintrag für \(store.activeChild?.name ?? "")",
                isPresented: Binding(get: { pendingChild != nil }, set: { if !$0 { pendingChild = nil } }),
                titleVisibility: .visible, presenting: pendingChild
            ) { child in
                Button("Speichern und wechseln") {
                    do {
                        try draft.save(in: store)
                        store.select(child.id)
                    } catch {
                        saveError = EntryDraft.message(for: error)
                    }
                }
                Button("Verwerfen und wechseln", role: .destructive) { store.select(child.id) }
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Eintrag nicht gespeichert", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
            .overlay(alignment: .top) {
                if confirmation != nil {
                    Label("Eintrag gespeichert", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .padding(AppSpacing.standard)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, AppSpacing.standard)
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
                if tab == .history && store.activeChild != nil {
                    HistoryActions(reportEntries: history.reportEntries, range: range)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Einstellungen", systemImage: "gearshape")
                    }
                    .disabled(store.loadFailed)
                }
            }
        }
        .environment(draft)
    }

    // MARK: - Leerer Zustand (kein Kind angelegt)

    private var emptyState: some View {
        VStack(spacing: AppSpacing.standard) {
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
                    .padding(.horizontal, AppSpacing.standard)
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
                    guard child.id != store.activeChildId else { return }
                    if draft.hasChanges {
                        pendingChild = child
                    } else {
                        store.select(child.id)
                    }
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
            HStack(spacing: AppSpacing.standard) {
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
            .padding(AppSpacing.standard)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AppSpacing.cardRadius, style: .continuous))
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
        return title + " · Zuletzt " + HealthEvent.number(last) + " °C"
    }
}
