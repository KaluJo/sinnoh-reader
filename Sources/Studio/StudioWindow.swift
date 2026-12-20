import AppKit
import SwiftUI

@MainActor final class StudioWindow: NSObject, NSWindowDelegate {
    static let shared = StudioWindow()
    private(set) var session: StudioSession?
    private var window: NSWindow?
    var onClose: (() -> Void)?
    var isKey: Bool { window?.isKeyWindow == true || window?.attachedSheet?.isKeyWindow == true }

    func show(initial: StudioPreferences = StudioPreferences()) {
        if window == nil {
            let state = StudioSession(initial: initial)
            session = state
            let frame = NSRect(x: 0, y: 0, width: 946, height: 734)
            let panel = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                 backing: .buffered, defer: false)
            panel.title = "Sinnoh Studio"
            panel.contentView = NSHostingView(rootView: StudioView(session: state))
            panel.contentMinSize = NSSize(width: 830, height: 600)
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.center()
            panel.setFrameAutosaveName("SinnohStudioFrame")
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        session?.pause()
        window?.contentView = nil
        window = nil
        session = nil
        onClose?()
        onClose = nil
    }
}
