import AppKit

@main @MainActor final class StudioApp: NSObject, NSApplicationDelegate {
    static func main() {
        let args = CommandLine.arguments
        if args.count >= 2 && args[1] == "--identify-game" {
            guard args.count == 3, let game = try? StudioGameProfile.identify(URL(fileURLWithPath: args[2])) else {
                FileHandle.standardError.write(Data("Choose a supported .nds or .gba file.\n".utf8))
                exit(1)
            }
            print(game.name)
            return
        }
        let app = NSApplication.shared
        let delegate = StudioApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let group = NSMenu(title: title)
            item.submenu = group
            return group
        }
        let app = menu("Sinnoh Studio")
        app.addItem(withTitle: "About Sinnoh Studio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Sinnoh Studio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Sinnoh Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = menu("Edit")
        for (name, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
                                    ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let window = menu("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
        StudioWindow.shared.show()
    }

    @objc private func settings() { StudioWindow.shared.session?.openSettings() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { StudioWindow.shared.session?.pause() }
}
