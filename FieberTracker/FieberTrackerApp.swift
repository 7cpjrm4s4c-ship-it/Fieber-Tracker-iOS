import SwiftUI

@main
struct FieberTrackerApp: App {

    @StateObject private var store = FeverStore()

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
