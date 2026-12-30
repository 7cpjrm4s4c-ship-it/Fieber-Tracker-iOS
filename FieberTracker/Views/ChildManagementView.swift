import SwiftUI

/// Verwaltung der Kinderprofile: Liste, Anlegen, Bearbeiten, Löschen.
struct ChildManagementView: View {

    @EnvironmentObject private var store: FeverStore
    @State private var storageFailed = false

    @Environment(EntryDraft.self) private var draft
    @State private var blockedDeletion = false
    @State private var editing: Child?
    @State private var showAdd = false
    @State private var confirmDelete: Child?

    var body: some View {
        List {
            ForEach(store.children) { child in
                Button {
                    editing = child
                } label: {
                    row(for: child)
                }
                .swipeActions {
                    Button(role: .destructive) {
                        if child.id == store.activeChildId && draft.hasChanges {
                            blockedDeletion = true
                        } else {
                            confirmDelete = child
                        }
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                    Button {
                        editing = child
                    } label: {
                        Label("Bearbeiten", systemImage: "pencil")
                    }
                }
            }
        }
        .groupedContent()
        .navigationTitle("Kinder")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            ChildFormView(child: nil)
        }
        .sheet(item: $editing) { child in
            ChildFormView(child: child)
        }
        .storageAlert($storageFailed)
        .alert("Ungespeicherter Eintrag", isPresented: $blockedDeletion) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Speichere den Eintrag zuerst oder wechsle das Profil und verwirf den Entwurf, bevor du dieses Kind löschst.")
        }
        .confirmationDialog(
            confirmDeleteText,
            isPresented: Binding(
                get: { confirmDelete != nil },
                set: { if !$0 { confirmDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive) {
                if let child = confirmDelete {
                    do { try store.deleteChild(id: child.id) }
                    catch { storageFailed = true }
                }
                confirmDelete = nil
            }
            Button("Abbrechen", role: .cancel) {
                confirmDelete = nil
            }
        }
    }

    private var confirmDeleteText: String {
        guard let child = confirmDelete else { return "" }
        let count = store.entries(for: child.id).count
        let entryText = count == 0
            ? "Es sind keine Messungen vorhanden."
            : "Es werden " + String(count) + (count == 1 ? " Messung" : " Messungen") + " mitgelöscht."
        return child.name + " löschen? " + entryText + " Dies kann nicht rückgängig gemacht werden."
    }

    private func row(for child: Child) -> some View {
        HStack(spacing: AppSpacing.standard) {
            Text(child.emoji)
                .font(.system(size: 32))
            VStack(alignment: .leading, spacing: AppSpacing.tight) {
                Text(child.name)
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(subtitle(for: child))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if child.id == store.activeChildId {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.accentColor)
            }
        }
        .contentShape(Rectangle())
    }

    private func subtitle(for child: Child) -> String {
        let entries = store.entries(for: child.id)
        if entries.isEmpty { return "Keine Messungen" }
        let last = entries.max { $0.timestamp < $1.timestamp }
        let tempText = last?.temperature.value.map { String(format: "%.1f °C", $0) } ?? "—"
        return String(entries.count) + " Messungen · Zuletzt " + tempText
    }
}

/// Formular zum Anlegen und Bearbeiten eines Kindes.
struct ChildFormView: View {

    @EnvironmentObject private var store: FeverStore
    @State private var storageFailed = false
    @Environment(\.dismiss) private var dismiss

    /// nil = neues Kind anlegen.
    let child: Child?

    @State private var name = ""
    @State private var emoji = ChildEmoji.options[0]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name des Kindes", text: $name)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > 20 {
                                name = String(newValue.prefix(20))
                            }
                        }
                }
                Section("Emoji") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: AppSpacing.standard) {
                            ForEach(ChildEmoji.options, id: \.self) { option in
                                Button {
                                    emoji = option
                                } label: {
                                    Text(option)
                                        .font(.system(size: 30))
                                        .padding(AppSpacing.standard)
                                        .background(
                                            emoji == option ? Color.accentColor.opacity(0.25) : Color.clear,
                                            in: Circle()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, AppSpacing.tight)
                    }
                }
            }
            .groupedContent()
            .navigationTitle(child == nil ? "Kind hinzufügen" : "Kind bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Speichern") {
                        save()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .storageAlert($storageFailed)
            .onAppear {
                if let child {
                    name = child.name
                    emoji = child.emoji
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            if var updated = child {
                updated.name = trimmed
                updated.emoji = emoji
                try store.updateChild(updated)
            } else {
                try store.addChild(name: trimmed, emoji: emoji)
            }
            dismiss()
        } catch {
            storageFailed = true
        }
    }
}
