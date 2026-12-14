import SwiftUI
import AppKit

@main
struct ImagePrepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var doc = Doc.shared

    var body: some Scene {
        Window("Image Prep", id: "main") {
            ContentView(doc: doc)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…") { doc.openPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Paste Image (⌘V)") { doc.pasteFromClipboard() }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Export…") { doc.export() }
                    .keyboardShortcut("s")
                    .disabled(doc.result?.data == nil || doc.busy)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var pasteMonitor: Any?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// ⌘V pastes an image, unless you're typing in a text field (then it pastes text as usual).
    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.removeItem(at: Doc.dragDirectory)

        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, event.charactersIgnoringModifiers?.lowercased() == "v" else { return event }
            if event.window?.firstResponder is NSText { return event }
            Doc.shared.pasteFromClipboard()
            return nil
        }
    }

    /// Supports dropping an image on the Dock icon or "Open With".
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { Doc.shared.load(url) }
    }
}
