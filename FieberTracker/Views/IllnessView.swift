import SwiftUI

struct IllnessView: View {
    @EnvironmentObject private var store: FeverStore
    let childID: String
    let scrollRequest: Int

    @State private var selectedID: UUID?
    @State private var editor: Illness?
    @State private var creating = false
    @State private var event: HealthEvent?
    @State private var addingEvent = false
    @State private var deletion: Illness?
    @State private var storageFailed = false

    private var episodes: [Illness] {
        store.activeIllnesses.sorted { $0.startedAt > $1.startedAt }
    }

    private var events: [HealthEvent] {
        store.activeEntries
            .filter { selectedID == nil || $0.illnessID == selectedID }
            .sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    Button { creating = true } label: {
                        Label("Erkrankung anlegen", systemImage: "plus.circle")
                    }
                    .id("illnessTop")
                    ForEach(episodes) { illness in
                        Button { editor = illness } label: {
                            VStack(alignment: .leading, spacing: AppSpacing.tight) {
                                Text(illness.title).font(.headline)
                                Text(illness.startedAt, format: .dateTime.day().month().year().hour().minute())
                                if let end = illness.endedAt {
                                    Text("Ende: \(end.formatted(date: .numeric, time: .shortened))")
                                } else {
                                    Text("Offen").foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                        .swipeActions {
                            Button("Löschen", role: .destructive) { deletion = illness }
                        }
                    }
                } header: {
                    Text("Erkrankungen")
                }

                Section("Krankheitsverlauf") {
                    if !episodes.isEmpty {
                        Picker("Anzeigen", selection: $selectedID) {
                            Text("Alle Einträge").tag(UUID?.none)
                            ForEach(episodes) { illness in
                                Text(illness.displayName).tag(Optional(illness.id))
                            }
                        }
                    }
                    Button { addingEvent = true } label: {
                        Label("Verlaufseintrag hinzufügen", systemImage: "plus.circle")
                    }
                    let entries = events
                    if entries.isEmpty {
                        Text("Noch keine Einträge").foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        Button { event = entry } label: {
                            EntryRow(entry: entry).foregroundStyle(.primary)
                        }
                    }
                    .onDelete { offsets in
                        do { try store.delete(ids: Set(offsets.map { entries[$0].id })) }
                        catch { storageFailed = true }
                    }
                }
            }
            .groupedContent(top: 0)
            .onChange(of: scrollRequest) { proxy.scrollTo("illnessTop", anchor: .top) }
        }
        .sheet(isPresented: $creating) {
            IllnessEditor(childID: childID, illness: nil)
        }
        .sheet(item: $editor) { illness in
            IllnessEditor(childID: childID, illness: illness)
        }
        .sheet(isPresented: $addingEvent) {
            EditEntrySheet(entry: nil, childID: childID, illnessForm: true,
                           illnessID: selectedID, wirkDefault: store.wirkDefault)
        }
        .sheet(item: $event) { item in
            EditEntrySheet(entry: item, childID: childID, illnessForm: true)
        }
        .confirmationDialog("Erkrankung löschen?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), titleVisibility: .visible, presenting: deletion) { illness in
            Button("Erkrankung löschen", role: .destructive) {
                do {
                    try store.deleteIllness(id: illness.id, childID: childID)
                    if selectedID == illness.id { selectedID = nil }
                } catch {
                    storageFailed = true
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { illness in
            Text("Die Einträge zu „\(illness.title)“ bleiben im Verlauf erhalten.")
        }
        .storageAlert($storageFailed)
    }
}

extension Illness {
    var displayName: String {
        "\(title) · \(startedAt.formatted(date: .numeric, time: .shortened))"
    }
}

private struct IllnessEditor: View {
    @EnvironmentObject private var store: FeverStore
    @Environment(\.dismiss) private var dismiss
    let childID: String
    let editing: Bool
    @State private var draft: Illness
    @State private var storageFailed = false

    init(childID: String, illness: Illness?) {
        self.childID = childID
        editing = illness != nil
        let now = Date()
        _draft = State(initialValue: illness ?? Illness(id: UUID(), title: "", startedAt: now,
                                                       createdAt: now, updatedAt: now))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Erkrankung oder Beschwerden") {
                    TextField("Bezeichnung", text: $draft.title, axis: .vertical)
                    DatePicker("Beginn", selection: $draft.startedAt)
                    Toggle("Ende dokumentieren", isOn: Binding(
                        get: { draft.endedAt != nil },
                        set: { draft.endedAt = $0 ? max(Date(), draft.startedAt) : nil }
                    ))
                    if let end = draft.endedAt {
                        DatePicker("Ende", selection: Binding(
                            get: { draft.endedAt ?? end }, set: { draft.endedAt = $0 }
                        ))
                        if end < draft.startedAt {
                            Text("Das Ende liegt vor dem Beginn.").foregroundStyle(.red)
                        }
                    }
                }
                Section("Notiz (optional)") {
                    TextField("Notiz", text: Binding(
                        get: { draft.note ?? "" }, set: { draft.note = $0.isEmpty ? nil : $0 }
                    ), axis: .vertical)
                    .lineLimit(3...10)
                }
            }
            .groupedContent()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing ? "Erkrankung bearbeiten" : "Neue Erkrankung")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        do {
                            try store.saveIllness(draft, childID: childID, editing: editing)
                            dismiss()
                        } catch {
                            storageFailed = true
                        }
                    }
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (draft.endedAt.map { $0 < draft.startedAt } ?? false))
                }
            }
            .storageAlert($storageFailed)
        }
    }
}
