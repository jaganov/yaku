import AppKit
import SwiftUI

enum Brand {
    /// Matches the red 訳 mark in the panel, Dock icon, and menu bar.
    static let accentNS = NSColor(srgbRed: 0.82, green: 0.28, blue: 0.24, alpha: 1)
    static let accent = Color(accentNS)

    /// Latin brand. Bundle folder stays `Yaku.app`; Finder shows this via CFBundleDisplayName.
    static let name = "Yaku!"
    /// How it reads in Japanese (katakana).
    static let reading = "ホンヤク"
}
