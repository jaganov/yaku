import AppKit
import SwiftUI

@MainActor
final class ResultWindowController {
    static let shared = ResultWindowController()

    private var window: NSPanel?
    private var hosting: NSHostingView<ResultPanel>?

    private init() {}

    func show(nearMouse: Bool = true) {
        ensureWindow()
        guard let window else { return }
        if nearMouse {
            positionNearMouse(window)
        } else if !window.isVisible {
            window.center()
        }
        refreshRoot()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showTypeMode() {
        AppState.shared.prepareTypeMode()
        show(nearMouse: false)
    }

    func hide() {
        window?.orderOut(nil)
    }

    private func ensureWindow() {
        guard window == nil else { return }

        let panel = makePanelView()
        let host = NSHostingView(rootView: panel)
        let win = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 720),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        win.title = Brand.name
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isFloatingPanel = true
        win.level = .floating
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 560, height: 620)
        win.contentView = host
        win.setContentSize(NSSize(width: 600, height: 720))
        win.center()

        window = win
        hosting = host
    }

    private func refreshRoot() {
        hosting?.rootView = makePanelView()
    }

    private func makePanelView() -> ResultPanel {
        ResultPanel(
            state: AppState.shared,
            onClose: { [weak self] in self?.hide() },
            onCapture: {
                NotificationCenter.default.post(name: .yakuStartCapture, object: nil)
            }
        )
    }

    private func positionNearMouse(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let size = window.frame.size
        var origin = CGPoint(x: mouse.x + 16, y: mouse.y - size.height - 16)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        window.setFrameOrigin(origin)
    }
}

extension Notification.Name {
    static let yakuStartCapture = Notification.Name("yakuStartCapture")
    static let yakuOpenTypeMode = Notification.Name("yakuOpenTypeMode")
}
