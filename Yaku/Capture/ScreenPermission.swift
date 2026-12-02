import AppKit
import CoreGraphics
import Foundation

enum ScreenPermission {
    static var isGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Asks macOS for Screen Recording. Returns true if this process can capture now.
    @discardableResult
    static func requestAccess() -> Bool {
        if isGranted { return true }
        return CGRequestScreenCaptureAccess()
    }

    static func openSystemSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.Settings.PrivacySecurity.extension?Privacy_ScreenCapture",
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    static let missingMessage =
        "Screen Recording is off for \(Brand.name). System Settings → Privacy & Security → Screen Recording → enable Yaku, then Quit \(Brand.name) and reopen it."
}
