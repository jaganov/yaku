import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case noDisplay
    case permissionDenied
    case captureFailed(String)
    case invalidCrop

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "No display found for the selection."
        case .permissionDenied: return ScreenPermission.missingMessage
        case .captureFailed(let detail): return "Screen capture failed: \(detail)"
        case .invalidCrop: return "Could not crop the selected region."
        }
    }
}

enum ScreenCaptureService {
    /// Captures `rect` in global AppKit screen coordinates (origin bottom-left).
    static func captureRegion(_ rect: CGRect) async throws -> CGImage {
        guard ScreenPermission.isGranted else {
            throw ScreenCaptureError.permissionDenied
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !ScreenPermission.isGranted {
                throw ScreenCaptureError.permissionDenied
            }
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        guard let display = content.displays.first(where: { display in
            let frame = CGRect(
                x: display.frame.origin.x,
                y: display.frame.origin.y,
                width: display.frame.width,
                height: display.frame.height
            )
            return frame.intersects(rect)
        }) ?? content.displays.first else {
            throw ScreenCaptureError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.scalesToFit = false
        config.showsCursor = false
        config.capturesAudio = false

        // Prefer capturing only the selection when possible (sharper + faster).
        let displayFrame = display.frame
        let intersection = rect.intersection(displayFrame)
        guard !intersection.isNull, intersection.width > 1, intersection.height > 1 else {
            throw ScreenCaptureError.invalidCrop
        }

        let scaleX = CGFloat(display.width) / displayFrame.width
        let scaleY = CGFloat(display.height) / displayFrame.height

        let localX = intersection.origin.x - displayFrame.origin.x
        let localYFromBottom = intersection.origin.y - displayFrame.origin.y
        // SCStreamConfiguration.sourceRect uses top-left origin in points.
        let localYFromTop = displayFrame.height - localYFromBottom - intersection.height

        config.sourceRect = CGRect(
            x: (localX * scaleX).rounded(.down),
            y: (localYFromTop * scaleY).rounded(.down),
            width: max(1, (intersection.width * scaleX).rounded(.up)),
            height: max(1, (intersection.height * scaleY).rounded(.up))
        )
        config.width = max(1, Int(config.sourceRect.width))
        config.height = max(1, Int(config.sourceRect.height))

        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            if !ScreenPermission.isGranted {
                throw ScreenCaptureError.permissionDenied
            }
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }
    }

    static func imageFromPasteboard() -> CGImage? {
        guard let image = NSImage(pasteboard: .general) else { return nil }
        var proposed = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
    }
}
