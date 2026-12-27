import SwiftUI

@main
struct GymTrackerApp: App {
    var body: some Scene {
        WindowGroup {
            TrackerScreen()
                .ignoresSafeArea()
                .preferredColorScheme(.dark)
        }
    }
}

struct TrackerScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TrackerViewController { TrackerViewController() }
    func updateUIViewController(_ controller: TrackerViewController, context: Context) {}
}
