import AppKit
import SwiftUI

@main
struct MeetScribeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("Marbles", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 780, minHeight: 560)
        }
        .defaultSize(width: 1040, height: 760)

        Settings { ShortcutSettings() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppModel.shared.recordingID == nil && AppModel.shared.queued.isEmpty
    }

    /// Never lose a recording to an accidental ⌘Q.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = AppModel.shared
        let recording = model.recordingID != nil
        guard recording || !model.queued.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = recording ? "Stop recording and quit?" : "Quit while transcribing?"
        alert.informativeText = "The audio is saved. It will be transcribed when you reopen Marbles."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        guard recording else { return .terminateNow }
        Task {
            await model.stop(thenTranscribe: false)
            sender.terminate(nil)
        }
        return .terminateCancel
    }
}
