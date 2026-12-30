import SwiftUI

struct EditEntrySheet: View {
    @State private var draft: EntryDraft

    init(entry: FeverEntry, childID: String?) {
        _draft = State(initialValue: EntryDraft(childID: childID, entry: entry))
    }

    var body: some View {
        NavigationStack {
            ErfassungView(draft: draft)
                .navigationTitle("Bearbeiten")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
