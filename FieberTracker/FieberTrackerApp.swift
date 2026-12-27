import SwiftUI

enum Appearance: String {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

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
