import SwiftUI

struct EditEntrySheet: View {
    @State private var draft: EntryDraft

    init(entry: HealthEvent?, childID: String?, illnessForm: Bool = false,
         illnessID: UUID? = nil, wirkDefault: Int = 8) {
        let details = entry.map { $0.hasIllnessDetails || !$0.hasMeasurementOrMedication } ?? false
        let draft = EntryDraft(childID: childID, entry: entry, wirkDefault: wirkDefault,
                               illnessForm: illnessForm || details)
        if entry == nil { draft.entry.illnessID = illnessID }
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            ErfassungView(draft: draft)
                .navigationTitle(draft.editing ? "Bearbeiten" : "Neuer Eintrag")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
