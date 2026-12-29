import SwiftUI

@main
struct MediaManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        do {
            let store = try Store(folder: Store.defaultFolder)
            _model = StateObject(wrappedValue: AppModel(store: store))
        } catch {
            let alert = NSAlert()
            alert.messageText = "Media Manager can't open its index"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            exit(1)
        }
    }

    var body: some Scene {
        WindowGroup("Media Manager") {
            MainView()
            .frame(minWidth: 820, minHeight: 540)
            .environmentObject(model)
            .alert("Something went wrong", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") {}
            } message: { Text(model.error ?? "") }
        }
        .defaultSize(width: 1000, height: 660)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window keeps the app in the Dock so background scanning can go on.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
