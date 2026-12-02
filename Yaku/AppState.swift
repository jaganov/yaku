import AppKit
import Combine
import Foundation
import Translation

enum TextLanguage: String, CaseIterable, Identifiable {
    case japanese = "ja"
    case english = "en"
    case russian = "ru"

    var id: String { rawValue }

    var short: String {
        switch self {
        case .japanese: return "JA"
        case .english: return "EN"
        case .russian: return "RU"
        }
    }

    var name: String {
        switch self {
        case .japanese: return "Japanese"
        case .english: return "English"
        case .russian: return "Russian"
        }
    }

    var localeLanguage: Locale.Language {
        Locale.Language(identifier: rawValue)
    }

    var visionCode: String {
        switch self {
        case .japanese: return "ja-JP"
        case .english: return "en-US"
        case .russian: return "ru-RU"
        }
    }
}

enum PanelMode: String {
    case capture
    case type
}

enum WorkPhase: Equatable {
    case idle
    case selecting
    case reading
    case translating
    case done
    case failed
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var sourceText = ""
    @Published var translatedText = ""
    @Published var sourceLanguage: TextLanguage {
        didSet { UserDefaults.standard.set(sourceLanguage.rawValue, forKey: "sourceLanguage") }
    }
    @Published var targetLanguage: TextLanguage {
        didSet { UserDefaults.standard.set(targetLanguage.rawValue, forKey: "targetLanguage") }
    }
    @Published var panelMode: PanelMode = .capture
    @Published var phase: WorkPhase = .idle
    @Published var statusMessage = "Capture a region, or type with ⌃⌥⌘Y."
    @Published var errorMessage: String?
    @Published var previewImage: NSImage?
    @Published var previewToken = 0
    @Published var history: [HistoryItem] = []
    @Published var showHistory = false
    @Published var translationNonce = 0
    @Published var translationConfiguration: TranslationSession.Configuration?
    @Published var autoCopyTranslation: Bool {
        didSet { UserDefaults.standard.set(autoCopyTranslation, forKey: "autoCopyTranslation") }
    }
    @Published var focusSourceEditor = false

    struct HistoryItem: Identifiable, Equatable {
        let id = UUID()
        let source: String
        let translation: String
        let target: TextLanguage
        let date = Date()
    }

    var ocrLanguages: [String] {
        let preferred = sourceLanguage.visionCode
        let rest = TextLanguage.allCases.map(\.visionCode).filter { $0 != preferred }
        return [preferred] + rest
    }

    private init() {
        let savedTarget = UserDefaults.standard.string(forKey: "targetLanguage") ?? "en"
        self.targetLanguage = TextLanguage(rawValue: savedTarget) ?? .english
        let savedSource = UserDefaults.standard.string(forKey: "sourceLanguage") ?? "ja"
        // Migrate away from the old Auto value.
        self.sourceLanguage = TextLanguage(rawValue: savedSource) ?? .japanese
        self.autoCopyTranslation = UserDefaults.standard.bool(forKey: "autoCopyTranslation")
    }

    func prepareTypeMode() {
        panelMode = .type
        previewImage = nil
        phase = .idle
        errorMessage = nil
        statusMessage = "Type or paste text, then translate."
        sourceText = ""
        translatedText = ""
        focusSourceEditor = true
    }

    func clearAll() {
        sourceText = ""
        translatedText = ""
        previewImage = nil
        errorMessage = nil
        phase = .idle
        statusMessage = idleStatus
        focusSourceEditor = panelMode == .type
    }

    func requestTranslation() {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            translatedText = ""
            phase = .idle
            statusMessage = idleStatus
            return
        }

        if sourceLanguage == targetLanguage {
            phase = .done
            translatedText = ""
            errorMessage = nil
            statusMessage = "From and To are both \(sourceLanguage.name)."
            return
        }

        errorMessage = nil
        phase = .translating
        statusMessage = "Translating into \(targetLanguage.name)…"
        translationNonce &+= 1
        rebuildTranslationConfiguration()
    }

    func rebuildTranslationConfiguration() {
        let source = sourceLanguage.localeLanguage
        let target = targetLanguage.localeLanguage
        if translationConfiguration == nil {
            translationConfiguration = .init(source: source, target: target)
        } else {
            translationConfiguration?.source = source
            translationConfiguration?.target = target
            translationConfiguration?.invalidate()
        }
    }

    func applyTranslation(_ text: String) {
        translatedText = text
        phase = .done
        statusMessage = autoCopyTranslation ? "Done · copied to the clipboard" : "Done"
        errorMessage = nil

        if autoCopyTranslation {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }

        let item = HistoryItem(source: sourceText, translation: text, target: targetLanguage)
        history.insert(item, at: 0)
        if history.count > 30 {
            history = Array(history.prefix(30))
        }
    }

    func fail(_ message: String) {
        phase = .failed
        errorMessage = message
        statusMessage = message
    }

    func applyTranslationFailure(_ message: String) {
        fail(message)
    }

    func resetForCapture() {
        panelMode = .capture
        errorMessage = nil
        phase = .selecting
        statusMessage = "Drag around the text"
        focusSourceEditor = false
    }

    func cancelSelection() {
        if sourceText.isEmpty, previewImage == nil {
            phase = .idle
            statusMessage = idleStatus
        } else {
            phase = .done
            statusMessage = "Selection cancelled"
        }
    }

    func showCapture(_ image: CGImage) {
        let size = NSSize(width: image.width, height: image.height)
        previewImage = NSImage(cgImage: image, size: size)
        previewToken &+= 1
        panelMode = .capture
        sourceText = ""
        translatedText = ""
        errorMessage = nil
        phase = .reading
        statusMessage = "Reading the screenshot…"
        focusSourceEditor = false
    }

    func finishRecognizing(_ text: String) {
        sourceText = text
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fail("No text found in this screenshot.")
        } else {
            requestTranslation()
        }
    }

    func noteCopied() {
        guard phase != .reading, phase != .translating, phase != .selecting else { return }
        phase = .done
        errorMessage = nil
        statusMessage = "Copied"
    }

    func restoreHistory(_ item: HistoryItem) {
        sourceText = item.source
        translatedText = item.translation
        targetLanguage = item.target
        phase = .done
        statusMessage = "Restored from history"
        errorMessage = nil
        showHistory = false
    }

    private var idleStatus: String {
        panelMode == .type
            ? "Type or paste text, then translate."
            : "Capture a region, or type with ⌃⌥⌘Y."
    }
}
