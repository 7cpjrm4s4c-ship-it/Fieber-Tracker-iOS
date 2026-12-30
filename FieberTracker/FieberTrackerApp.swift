import SwiftUI

@main
struct FieberTrackerApp: App {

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
                .onAppear {
                    NotificationService.shared.requestAuthorization()
                }
        }
    }
}
