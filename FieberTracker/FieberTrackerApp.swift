import SwiftUI

@main
struct FieberTrackerApp: App {

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = Appearance.system
    @StateObject private var store = FeverStore()

    init() {
        PDFExporter.removePreviousReports()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(appearance.scheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refreshNotifications(requestPermission: true) }
                }
        }
    }
}
