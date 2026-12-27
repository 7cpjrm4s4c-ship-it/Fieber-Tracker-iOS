import SwiftUI

struct EditEntrySheet: View {
    let entry: FeverEntry

    var body: some View {
        NavigationStack {
            ErfassungView(entry: entry)
                .navigationTitle("Bearbeiten")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
