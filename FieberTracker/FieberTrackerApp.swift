import SwiftUI

@main
struct FieberTrackerApp: App {

    @StateObject private var store = FeverStore()

    init() {
        PDFExporter.removePreviousReports()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onAppear {
                    NotificationService.shared.requestAuthorization()
                }
        }
    }
}
