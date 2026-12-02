import AppKit
import Combine
import Foundation
import NaturalLanguage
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

    static func detect(in text: String) -> TextLanguage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(trimmed.prefix(2_000)))
        let hypotheses = recognizer.languageHypotheses(withMaximum: 4)
        guard let best = hypotheses.max(by: { $0.value < $1.value }),
              best.value >= 0.35 else {
            return nil
        }
        switch best.key {
        case .japanese: return .japanese
        case .english: return .english
        case .russian: return .russian
        default: return nil
        }
    }
}

/// Source can stay on Auto. Target is always an explicit language.
enum SourceChoice: String, CaseIterable, Identifiable {
    case auto
    case japanese = "ja"
    case english = "en"
    case russian = "ru"

    var id: String { rawValue }

    var short: String {
        switch self {
        case .auto: return "Auto"
        case .japanese: return "JA"
        case .english: return "EN"
        case .russian: return "RU"
        }
    }

    var language: TextLanguage? {
        switch self {
        case .auto: return nil
        case .japanese: return .japanese
        case .english: return .english
        case .russian: return .russian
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
    @Published var sourceLanguage: SourceChoice {
        didSet { UserDefaults.standard.set(sourceLanguage.rawValue, forKey: "sourceLanguage") }
    }
    @Published var targetLanguage: TextLanguage {
        didSet { UserDefaults.standard.set(targetLanguage.rawValue, forKey: "targetLanguage") }
    }
    @Published var detectedLanguage: TextLanguage?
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

    /// Language actually sent to the translator. Auto uses detection, then Apple's own guess.
    var resolvedSource: TextLanguage? {
        sourceLanguage.language ?? detectedLanguage
    }

    var ocrLanguages: [String] {
        let preferred = sourceLanguage.language?.visionCode
        let all = TextLanguage.allCases.map(\.visionCode)
        guard let preferred else { return all }
        return [preferred] + all.filter { $0 != preferred }
    }

    var detectsLanguageForOCR: Bool {
        sourceLanguage == .auto
    }

    private init() {
        let savedTarget = UserDefaults.standard.string(forKey: "targetLanguage") ?? "en"
        self.targetLanguage = TextLanguage(rawValue: savedTarget) ?? .english
        let savedSource = UserDefaults.standard.string(forKey: "sourceLanguage") ?? "auto"
        self.sourceLanguage = SourceChoice(rawValue: savedSource) ?? .auto
        self.autoCopyTranslation = UserDefaults.standard.bool(forKey: "autoCopyTranslation")
    }

    func prepareTypeMode() {
        panelMode = .type
        previewImage = nil
        phase = .idle
        errorMessage = nil
        detectedLanguage = nil
        statusMessage = "Type or paste text, then translate."
        sourceText = ""
        translatedText = ""
        focusSourceEditor = true
    }

    func clearAll() {
        sourceText = ""
        translatedText = ""
        previewImage = nil
        detectedLanguage = nil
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

        if sourceLanguage == .auto {
            detectedLanguage = TextLanguage.detect(in: trimmed)
        } else {
            detectedLanguage = nil
        }

        if let source = resolvedSource, source == targetLanguage {
            phase = .done
            translatedText = ""
            errorMessage = nil
            statusMessage = sourceLanguage == .auto
                ? "This already looks like \(source.name). Change From if it should be translated."
                : "From and To are both \(source.name)."
            return
        }

        errorMessage = nil
        phase = .translating
        statusMessage = "Translating into \(targetLanguage.name)…"
        translationNonce &+= 1
        rebuildTranslationConfiguration()
    }

    func rebuildTranslationConfiguration() {
        let source = resolvedSource?.localeLanguage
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
        detectedLanguage = nil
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
        if sourceLanguage == .auto {
            detectedLanguage = TextLanguage.detect(in: item.source)
        }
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
