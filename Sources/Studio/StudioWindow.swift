import AppKit
import SwiftUI

@MainActor final class StudioWindow: NSObject, NSWindowDelegate {
    static let shared = StudioWindow()
    private(set) var session: StudioSession?
    private var window: NSWindow?
    var onClose: (() -> Void)?
    private var regularFrame: NSRect?
    private var playFrame: NSRect?
    private var pinned = true

    func pin(_ enabled: Bool) {
        pinned = enabled
        window?.level = enabled && session?.playView == true ? .floating : .normal
    }

    private func resize(_ compact: Bool) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let next: NSRect
        if compact {
            regularFrame = window.frame
            window.setFrameAutosaveName("")
            let width = max(360, min(480, (visible.width * 0.24).rounded()))
            let side = NSRect(x: visible.maxX - width, y: visible.minY, width: width, height: visible.height)
            next = playFrame.flatMap { visible.contains($0) ? $0 : nil } ?? side
        } else {
            playFrame = window.frame
            next = regularFrame ?? window.frame
        }
        window.contentMinSize = compact ? NSSize(width: 335, height: 440) : NSSize(width: 830, height: 600)
        window.appearance = compact ? NSAppearance(named: .darkAqua) : nil
        window.title = compact ? "Sinnoh · Play view" : "Sinnoh Studio"
        window.level = compact && pinned ? .floating : .normal
        window.contentView?.layoutSubtreeIfNeeded()
        window.setFrame(window.constrainFrameRect(next, to: screen), display: true)
        if !compact { window.setFrameAutosaveName("SinnohStudioFrame") }
    }
    var isKey: Bool { window?.isKeyWindow == true || window?.attachedSheet?.isKeyWindow == true }

    func show(initial: StudioPreferences = StudioPreferences(),
              credential: @escaping (StudioService) throws -> String = StudioKeys.read) {
        if window == nil {
            let state = StudioSession(initial: initial, credential: credential)
            session = state
            state.onLayout = { [weak self] enabled in self?.resize(enabled) }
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
        session?.onLayout = nil
        window?.contentView = nil
        window = nil
        session = nil
        onClose?()
        onClose = nil
    }
}
