import AppKit

@MainActor
final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var appController: AppController?

    init(appController: AppController) {
        self.appController = appController
        super.init()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let image = NSImage(named: "MenuBarIcon") {
                image.isTemplate = false
                image.size = NSSize(width: 18, height: 18)
                button.image = image
            } else {
                button.image = Self.fallbackMenuBarImage()
            }
            button.toolTip = "\(Brand.name) · \(Brand.reading)"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    func rebuildMenu() {
        // Menu is attached just-in-time on click.
    }

    private func popUpMenu() {
        guard let item = statusItem, let button = item.button else { return }
        let menu = buildMenu()
        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        menu.addItem(withTitle: "Show Window", action: #selector(showResult), keyEquivalent: "")
            .target = self

        menu.addItem(.separator())

        let capture = menu.addItem(withTitle: "Capture & Translate", action: #selector(capture), keyEquivalent: "t")
        capture.keyEquivalentModifierMask = [.control, .option, .command]
        capture.target = self

        let typeItem = menu.addItem(withTitle: "Type & Translate…", action: #selector(typeTranslate), keyEquivalent: "y")
        typeItem.keyEquivalentModifierMask = [.control, .option, .command]
        typeItem.target = self

        menu.addItem(withTitle: "Translate Clipboard Image", action: #selector(fromClipboard), keyEquivalent: "")
            .target = self

        let permissionTitle = ScreenPermission.isGranted
            ? "Screen Recording: On"
            : "Screen Recording: Off — Fix…"
        menu.addItem(withTitle: permissionTitle, action: #selector(checkPermission), keyEquivalent: "")
            .target = self

        menu.addItem(.separator())

        let language = NSMenuItem(title: "Translate to", action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        for lang in TextLanguage.allCases {
            let item = NSMenuItem(title: lang.name, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.representedObject = lang.rawValue
            item.state = AppState.shared.targetLanguage == lang ? .on : .off
            item.target = self
            languageMenu.addItem(item)
        }
        language.submenu = languageMenu
        menu.addItem(language)

        let autoCopy = NSMenuItem(title: "Auto-copy Translation", action: #selector(toggleAutoCopy), keyEquivalent: "")
        autoCopy.state = AppState.shared.autoCopyTranslation ? .on : .off
        autoCopy.target = self
        menu.addItem(autoCopy)

        let launch = NSMenuItem(title: "Open at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launch.state = LaunchAtLogin.isEnabled ? .on : .off
        launch.target = self
        menu.addItem(launch)

        menu.addItem(.separator())

        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
            .target = self
        menu.addItem(withTitle: "About \(Brand.name)", action: #selector(openAbout), keyEquivalent: "")
            .target = self

        menu.addItem(.separator())

        let hotkeys = NSMenuItem(title: "⌃⌥⌘T Capture · ⌃⌥⌘Y Type · ⌘↩ Translate", action: nil, keyEquivalent: "")
        hotkeys.isEnabled = false
        menu.addItem(hotkeys)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Brand.name)", action: #selector(quit), keyEquivalent: "q")
            .target = self

        return menu
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        popUpMenu()
    }

    @objc private func capture() {
        appController?.startCaptureFlow()
    }

    @objc private func typeTranslate() {
        appController?.openTypeMode()
    }

    @objc private func fromClipboard() {
        appController?.translateClipboardImage()
    }

    @objc private func showResult() {
        ResultWindowController.shared.show(nearMouse: false)
    }

    @objc private func checkPermission() {
        appController?.checkScreenPermission()
    }

    @objc private func openSettings() {
        AppState.shared.showSettings = true
        ResultWindowController.shared.show(nearMouse: false)
    }

    @objc private func openAbout() {
        AppState.shared.showAbout = true
        ResultWindowController.shared.show(nearMouse: false)
    }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = TextLanguage(rawValue: raw) else { return }
        AppState.shared.targetLanguage = lang
    }

    @objc private func toggleAutoCopy() {
        AppState.shared.autoCopyTranslation.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        let next = !LaunchAtLogin.isEnabled
        if !LaunchAtLogin.setEnabled(next) {
            AppState.shared.fail("Could not update Login Items. Check System Settings → General → Login Items.")
            ResultWindowController.shared.show(nearMouse: false)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private static func fallbackMenuBarImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        return NSImage(size: size, flipped: false) { rect in
            Brand.accentNS.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).fill()
            let text = "訳" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.white,
            ]
            let textSize = text.size(withAttributes: attrs)
            let origin = NSPoint(
                x: rect.midX - textSize.width / 2,
                y: rect.midY - textSize.height / 2 - 0.5
            )
            text.draw(at: origin, withAttributes: attrs)
            return true
        }
    }
}
