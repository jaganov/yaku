import AppKit
import Carbon.HIToolbox

@MainActor
final class RegionSelector {
    static let shared = RegionSelector()

    private var overlays: [SelectionOverlayController] = []
    private var continuation: CheckedContinuation<CGRect?, Never>?

    private init() {}

    /// Interactive drag selection across all screens. Returns nil if cancelled.
    func selectRegion() async -> CGRect? {
        if continuation != nil {
            cancel()
        }

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            presentOverlays()
        }
    }

    func cancel() {
        tearDownOverlays()
        finish(nil)
    }

    private func presentOverlays() {
        overlays = NSScreen.screens.map { screen in
            let controller = SelectionOverlayController(screen: screen)
            controller.onComplete = { [weak self] rect in
                self?.tearDownOverlays()
                self?.finish(rect)
            }
            controller.onCancel = { [weak self] in
                self?.tearDownOverlays()
                self?.finish(nil)
            }
            controller.show()
            return controller
        }
    }

    private func tearDownOverlays() {
        overlays.forEach { $0.close() }
        overlays.removeAll()
    }

    private func finish(_ rect: CGRect?) {
        continuation?.resume(returning: rect)
        continuation = nil
    }
}

@MainActor
private final class SelectionOverlayController: NSObject {
    var onComplete: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private let screen: NSScreen
    private var window: NSWindow?
    private var view: SelectionOverlayView?

    init(screen: NSScreen) {
        self.screen = screen
    }

    func show() {
        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.level = .screenSaver
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        win.ignoresMouseEvents = false
        win.acceptsMouseMovedEvents = true
        win.hasShadow = false
        win.isReleasedWhenClosed = false

        let overlay = SelectionOverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
        overlay.onDragFinished = { [weak self] localRect in
            guard let self else { return }
            // Convert local overlay coords (bottom-left) to global screen coords.
            let global = CGRect(
                x: self.screen.frame.origin.x + localRect.origin.x,
                y: self.screen.frame.origin.y + localRect.origin.y,
                width: localRect.width,
                height: localRect.height
            )
            self.onComplete?(global)
        }
        overlay.onCancel = { [weak self] in
            self?.onCancel?()
        }

        win.contentView = overlay
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = win
        self.view = overlay
    }

    func close() {
        view?.removeMonitors()
        window?.orderOut(nil)
        window = nil
        view = nil
    }
}

@MainActor
private final class SelectionOverlayView: NSView {
    var onDragFinished: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?
    private var trackingMonitor: Any?
    private var keyMonitor: Any?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        installMonitors()
    }

    deinit {
        // Monitors removed in close path via removeMonitors from controller lifecycle on MainActor.
    }

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                self?.removeMonitors()
                self?.onCancel?()
                return nil
            }
            return event
        }
    }

    func removeMonitors() {
        if let trackingMonitor {
            NSEvent.removeMonitor(trackingMonitor)
            self.trackingMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
        guard let rect = selectionRect, rect.width > 4, rect.height > 4 else {
            removeMonitors()
            onCancel?()
            return
        }
        removeMonitors()
        onDragFinished?(rect)
    }

    private var selectionRect: CGRect? {
        guard let startPoint, let currentPoint else { return nil }
        return CGRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(currentPoint.x - startPoint.x),
            height: abs(currentPoint.y - startPoint.y)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()

        guard let selectionRect else {
            drawHint()
            return
        }

        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(rect: selectionRect))
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        path.fill()

        NSColor.white.withAlphaComponent(0.95).setStroke()
        let border = NSBezierPath(rect: selectionRect.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1.5
        border.stroke()

        drawHint()
    }

    private func drawHint() {
        let text = "Drag to select · Esc to cancel"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9)
        ]
        let size = text.size(withAttributes: attrs)
        let point = CGPoint(
            x: (bounds.width - size.width) / 2,
            y: bounds.height - size.height - 36
        )
        text.draw(at: point, withAttributes: attrs)
    }
}
