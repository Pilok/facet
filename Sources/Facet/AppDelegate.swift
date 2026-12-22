import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let quitTimeout: TimeInterval = 2
    static weak var model: AppModel?
    private var replied = false

    /// Lets a camera write in progress finish: quitting halfway through an autofocus restart
    /// would leave the lens blurred. Quits anyway after `quitTimeout`.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model else { return .terminateNow }
        Task { await model.finishCameraWork(); reply(sender) }
        // A run loop timer, because a quit sent from the main queue keeps that queue, and so
        // every main actor task, waiting until the reply.
        let timer = Timer(timeInterval: Self.quitTimeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reply(NSApplication.shared) }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.model?.showIcon()
        return true
    }

    private func reply(_ app: NSApplication) {
        guard !replied else { return }
        replied = true
        app.reply(toApplicationShouldTerminate: true)
    }
}
