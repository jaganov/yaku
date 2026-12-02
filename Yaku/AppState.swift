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

    // Manual expand overrides. nil = follow phase layout.
    @Published var shotExpandedOverride: Bool?
    @Published var sourceExpandedOverride: Bool?
    @Published var appleExpandedOverride: Bool?

    // Optional Ozek / llm-jp compare path (off until the user opens it).
    @Published var llmSectionExpanded = false
    /// Selection id: `preset:…` or `profile:…` from the live Ozek catalog.
    @Published var ozekModelID: String {
        didSet { UserDefaults.standard.set(ozekModelID, forKey: "ozekModel") }
    }
    @Published var ozekModels: [OzekModelOption] = []
    @Published var ozekBaseURL: String {
        didSet { UserDefaults.standard.set(ozekBaseURL, forKey: "ozekBaseURL") }
    }
    @Published var llmText = ""
    @Published var llmMetrics: OzekMetrics?
    @Published var llmError: String?
    @Published var isLLMRunning = false
    @Published var llmNonce = 0

    @Published var ocrSeconds: Double?
    @Published var appleSeconds: Double?
    @Published var ozekAvailable = false
    @Published var ozekStatusText = "Not checked"
    @Published var isProbingOzek = false
    @Published var showSettings = false
    @Published var showAbout = false

    var selectedOzekModel: OzekModelOption? {
        ozekModels.first { $0.selectionID == ozekModelID } ?? ozekModels.first
    }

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

    var isShotExpanded: Bool {
        if let shotExpandedOverride { return shotExpandedOverride }
        guard previewImage != nil else { return false }
        switch phase {
        case .reading:
            return true
        case .translating, .done, .failed:
            return false
        case .idle, .selecting:
            return sourceText.isEmpty
        }
    }

    var isSourceExpanded: Bool {
        if let sourceExpandedOverride { return sourceExpandedOverride }
        if panelMode == .type { return true }
        switch phase {
        case .reading:
            return false
        case .translating:
            return true
        case .done:
            return translatedText.isEmpty
        case .failed:
            return !sourceText.isEmpty
        case .idle, .selecting:
            return previewImage == nil
        }
    }

    var isAppleExpanded: Bool {
        if let appleExpandedOverride { return appleExpandedOverride }
        if panelMode == .type {
            return !translatedText.isEmpty || phase == .translating
        }
        switch phase {
        case .reading:
            return false
        case .translating, .done:
            return true
        case .failed:
            return !translatedText.isEmpty
        case .idle, .selecting:
            return !translatedText.isEmpty
        }
    }

    var stageTimingLine: String? {
        var parts: [String] = []
        if let ocrSeconds {
            parts.append(String(format: "OCR %.2fs", ocrSeconds))
        }
        if let appleSeconds {
            parts.append(String(format: "Apple %.2fs", appleSeconds))
        }
        if let llmMetrics {
            parts.append(String(format: "Ozek %.2fs", llmMetrics.wallSeconds))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private init() {
        let savedTarget = UserDefaults.standard.string(forKey: "targetLanguage") ?? "en"
        self.targetLanguage = TextLanguage(rawValue: savedTarget) ?? .english
        let savedSource = UserDefaults.standard.string(forKey: "sourceLanguage") ?? "ja"
        self.sourceLanguage = TextLanguage(rawValue: savedSource) ?? .japanese
        self.autoCopyTranslation = UserDefaults.standard.bool(forKey: "autoCopyTranslation")
        let savedModel = UserDefaults.standard.string(forKey: "ozekModel")
        self.ozekModelID = OzekModelOption.migrateLegacySelection(savedModel) ?? "preset:llmjp-short"
        self.ozekBaseURL = UserDefaults.standard.string(forKey: "ozekBaseURL") ?? OzekClient.defaultBaseURL
    }

    func toggleShotExpanded() {
        shotExpandedOverride = !isShotExpanded
    }

    func toggleSourceExpanded() {
        sourceExpandedOverride = !isSourceExpanded
    }

    func toggleAppleExpanded() {
        appleExpandedOverride = !isAppleExpanded
    }

    func clearSectionOverrides() {
        shotExpandedOverride = nil
        sourceExpandedOverride = nil
        appleExpandedOverride = nil
    }

    func prepareTypeMode() {
        panelMode = .type
        previewImage = nil
        phase = .idle
        errorMessage = nil
        statusMessage = "Type or paste text, then translate."
        sourceText = ""
        translatedText = ""
        clearLLMResult()
        clearStageTimings()
        clearSectionOverrides()
        focusSourceEditor = true
    }

    func clearAll() {
        sourceText = ""
        translatedText = ""
        previewImage = nil
        errorMessage = nil
        phase = .idle
        statusMessage = idleStatus
        clearLLMResult()
        clearStageTimings()
        clearSectionOverrides()
        focusSourceEditor = panelMode == .type
    }

    func clearStageTimings() {
        ocrSeconds = nil
        appleSeconds = nil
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
        appleSeconds = nil
        statusMessage = "Translating into \(targetLanguage.name)…"
        translationNonce &+= 1
        // Keep shot collapsed and From open while Apple runs.
        shotExpandedOverride = nil
        sourceExpandedOverride = nil
        appleExpandedOverride = nil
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

    func applyTranslation(_ text: String, durationSeconds: Double? = nil) {
        translatedText = text
        if let durationSeconds {
            appleSeconds = durationSeconds
        }
        phase = .done
        if let line = stageTimingLine {
            statusMessage = autoCopyTranslation ? "Done · copied · \(line)" : "Done · \(line)"
        } else {
            statusMessage = autoCopyTranslation ? "Done · copied to the clipboard" : "Done"
        }
        errorMessage = nil
        // Prefer the Apple result; collapse From.
        sourceExpandedOverride = nil
        appleExpandedOverride = nil
        shotExpandedOverride = nil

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
        clearLLMResult()
        clearStageTimings()
        clearSectionOverrides()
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
        clearLLMResult()
        clearStageTimings()
        clearSectionOverrides()
    }

    func finishRecognizing(_ text: String, durationSeconds: Double? = nil) {
        sourceText = text
        if let durationSeconds {
            ocrSeconds = durationSeconds
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fail("No text found in this screenshot.")
        } else {
            requestTranslation()
        }
    }

    func noteCopied() {
        guard phase != .reading, phase != .translating, phase != .selecting, !isLLMRunning else { return }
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
        clearLLMResult()
        clearStageTimings()
        clearSectionOverrides()
    }

    func clearLLMResult() {
        llmText = ""
        llmMetrics = nil
        llmError = nil
        isLLMRunning = false
    }

    func refreshOzekAvailability() {
        let base = ozekBaseURL
        isProbingOzek = true
        Task {
            let ok = await OzekClient.isReachable(baseURLString: base)
            guard ok else {
                await MainActor.run {
                    self.ozekAvailable = false
                    self.ozekStatusText = "Not reachable"
                    self.isProbingOzek = false
                    self.llmSectionExpanded = false
                }
                return
            }

            do {
                let catalog = try await OzekClient.fetchCatalog(baseURLString: base)
                await MainActor.run {
                    self.applyOzekCatalog(catalog, baseURL: base)
                    self.isProbingOzek = false
                }
            } catch {
                await MainActor.run {
                    self.ozekAvailable = true
                    self.ozekModels = []
                    self.ozekStatusText = "Reachable, but model list failed: \(error.localizedDescription)"
                    self.isProbingOzek = false
                }
            }
        }
    }

    private func applyOzekCatalog(_ catalog: OzekCatalog, baseURL: String) {
        ozekAvailable = true
        ozekModels = catalog.options
        if let match = catalog.options.first(where: { $0.selectionID == ozekModelID }) {
            ozekModelID = match.selectionID
        } else if let first = catalog.options.first {
            ozekModelID = first.selectionID
        }
        let count = catalog.options.count
        if let config = catalog.configPath, !config.isEmpty {
            ozekStatusText = "Available · \(count) model\(count == 1 ? "" : "s") · \(baseURL)"
        } else {
            ozekStatusText = "Available · \(count) model\(count == 1 ? "" : "s") · \(baseURL)"
        }
    }

    func requestLLMTranslation() {
        guard ozekAvailable else {
            llmError = "Ozek is not available. Start ozek-server, then check Settings."
            refreshOzekAvailability()
            return
        }
        guard let model = selectedOzekModel else {
            llmError = OzekClientError.noModelSelected.localizedDescription
            refreshOzekAvailability()
            return
        }
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            llmError = "Nothing to translate."
            return
        }
        if sourceLanguage == targetLanguage {
            llmError = "From and To are both \(sourceLanguage.name)."
            return
        }

        llmSectionExpanded = true
        llmError = nil
        llmText = ""
        llmMetrics = nil
        isLLMRunning = true
        llmNonce &+= 1
        let nonce = llmNonce
        let from = sourceLanguage
        let to = targetLanguage
        let base = ozekBaseURL
        let text = trimmed

        Task {
            do {
                let result = try await OzekClient.translate(
                    text: text,
                    from: from,
                    to: to,
                    model: model,
                    baseURLString: base
                )
                await MainActor.run {
                    guard self.llmNonce == nonce else { return }
                    self.llmText = result.text
                    self.llmMetrics = result.metrics
                    self.isLLMRunning = false
                    self.statusMessage = "Ozek · \(result.metrics.summaryLine)"
                }
            } catch {
                await MainActor.run {
                    guard self.llmNonce == nonce else { return }
                    self.isLLMRunning = false
                    self.llmError = error.localizedDescription
                }
            }
        }
    }

    private var idleStatus: String {
        panelMode == .type
            ? "Type or paste text, then translate."
            : "Capture a region, or type with ⌃⌥⌘Y."
    }
}
