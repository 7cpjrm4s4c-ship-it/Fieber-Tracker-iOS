import SwiftUI
import UIKit

/// Wrapper für den iOS-Teilen-Dialog (zum Teilen der exportierten PDF-Datei).
struct ShareSheet: UIViewControllerRepresentable {

    let url: URL
    let onFinish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, error in
            try? FileManager.default.removeItem(at: url)
            Task { @MainActor in
                onFinish(error != nil)
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
