import AppKit
import ScreenCaptureKit

@MainActor
final class AppController {
    private var statusBar: StatusBarController?
    private var observers: [NSObjectProtocol] = []

    func start() {
        statusBar = StatusBarController(appController: self)

        HotkeyManager.shared.registerDefaults(
            onCapture: { [weak self] in self?.startCaptureFlow() },
            onType: { [weak self] in self?.openTypeMode() }
        )

        observers.append(NotificationCenter.default.addObserver(
            forName: .yakuStartCapture,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.startCaptureFlow() }
        })

        observers.append(NotificationCenter.default.addObserver(
            forName: .yakuOpenTypeMode,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.openTypeMode() }
        })

        // Soft check only. Do not call ScreenCaptureKit here — a failure used to
        // look like "permission required" even when TCC was already granted.
        if !ScreenPermission.isGranted {
            AppState.shared.statusMessage =
                "Screen Recording is off. Capture once to allow it, or open it from the menu."
        }

        AppState.shared.refreshOzekAvailability()
    }

    func openTypeMode() {
        ResultWindowController.shared.showTypeMode()
    }

    func startCaptureFlow() {
        Task { @MainActor in
            guard ensureCaptureAllowed() else { return }

            let state = AppState.shared
            state.resetForCapture()
            ResultWindowController.shared.hide()

            let rect = await RegionSelector.shared.selectRegion()
            guard let rect else {
                state.cancelSelection()
                return
            }

            await processImageCapture {
                try await ScreenCaptureService.captureRegion(rect)
            }
        }
    }

    func translateClipboardImage() {
        Task { @MainActor in
            guard let image = ScreenCaptureService.imageFromPasteboard() else {
                AppState.shared.fail("No image on the clipboard.")
                ResultWindowController.shared.show(nearMouse: false)
                return
            }
            await processRecognizedImage(image)
        }
    }

    func checkScreenPermission(showWindow: Bool = true) {
        if ScreenPermission.isGranted {
            AppState.shared.phase = .idle
            AppState.shared.errorMessage = nil
            AppState.shared.statusMessage = "Screen Recording is on for \(Brand.name)."
        } else {
            AppState.shared.fail(ScreenPermission.missingMessage)
            ScreenPermission.openSystemSettings()
        }
        if showWindow {
            ResultWindowController.shared.show(nearMouse: false)
        }
        statusBar?.rebuildMenu()
    }

    private func ensureCaptureAllowed() -> Bool {
        if ScreenPermission.isGranted {
            return true
        }

        // Shows the system prompt when possible. If the user already flipped the
        // toggle while Yaku was running, this stays false until a full relaunch.
        if ScreenPermission.requestAccess() {
            return true
        }

        AppState.shared.fail(ScreenPermission.missingMessage)
        ResultWindowController.shared.show(nearMouse: false)
        ScreenPermission.openSystemSettings()
        return false
    }

    private func processImageCapture(_ capture: () async throws -> CGImage) async {
        do {
            let image = try await capture()
            await processRecognizedImage(image)
        } catch {
            AppState.shared.fail(error.localizedDescription)
            ResultWindowController.shared.show()
        }
    }

    private func processRecognizedImage(_ image: CGImage) async {
        let state = AppState.shared
        state.showCapture(image)
        ResultWindowController.shared.show()

        do {
            let started = Date()
            let text = try await VisionOCR.recognizeText(
                in: image,
                languages: state.ocrLanguages
            )
            let seconds = Date().timeIntervalSince(started)
            state.finishRecognizing(text, durationSeconds: seconds)
        } catch {
            state.fail(error.localizedDescription)
        }
    }
}
