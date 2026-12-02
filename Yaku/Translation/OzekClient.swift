import Foundation

/// A selectable Ozek lane discovered from `/v1/presets` or `/v1/profiles`.
struct OzekModelOption: Identifiable, Hashable, Codable {
    enum Kind: String, Codable, Hashable {
        case preset
        case profile
    }

    var kind: Kind
    /// Preset name or profile id.
    var key: String
    var label: String
    /// Underlying MLX / HF model id or local path, when known.
    var model: String?

    var id: String { selectionID }

    var selectionID: String { "\(kind.rawValue):\(key)" }

    static func migrateLegacySelection(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.contains(":") { return raw }
        switch raw {
        case "4bit":
            return "preset:llmjp-short"
        case "8bit":
            return "preset:llmjp-short-8bit"
        case "mixed36":
            return "preset:llmjp-short-mixed"
        default:
            return "profile:\(raw)"
        }
    }
}

struct OzekCatalog: Equatable {
    var options: [OzekModelOption]
    var configPath: String?
}

struct OzekMetrics: Equatable {
    var model: String
    var promptTokens: Int
    var completionTokens: Int
    var totalTokens: Int
    var wallSeconds: Double
    var ttftSeconds: Double
    var decodeTps: Double
    var peakMemoryGB: Double
    var clientSeconds: Double

    var summaryLine: String {
        String(
            format: "%.1fs · TTFT %.2fs · %d→%d tok · %.1f tok/s · %.1f GB",
            wallSeconds,
            ttftSeconds,
            promptTokens,
            completionTokens,
            decodeTps,
            peakMemoryGB
        )
    }
}

struct OzekTranslateResult {
    var text: String
    var metrics: OzekMetrics
}

enum OzekClientError: LocalizedError {
    case emptySource
    case badURL
    case httpStatus(Int, String)
    case decode
    case unreachable(String)
    case noModelSelected

    var errorDescription: String? {
        switch self {
        case .emptySource:
            return "Nothing to translate."
        case .badURL:
            return "Invalid Ozek URL."
        case .httpStatus(let code, let body):
            return "Ozek HTTP \(code): \(body)"
        case .decode:
            return "Could not read Ozek response."
        case .unreachable(let detail):
            return "Ozek is not reachable (\(detail)). Start ozek-server on localhost."
        case .noModelSelected:
            return "No Ozek model selected. Open Settings after Ozek is available."
        }
    }
}

enum OzekClient {
    static var defaultBaseURL: String { "http://127.0.0.1:8787" }

    static func isReachable(baseURLString: String) async -> Bool {
        let root = normalizedRoot(baseURLString)
        guard let url = URL(string: "\(root)/health") else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 1.5
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return false
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ok = json["ok"] as? Bool {
                return ok
            }
            return true
        } catch {
            return false
        }
    }

    /// Loads model lanes from Ozek presets (with a `model`) plus built-in profiles.
    static func fetchCatalog(baseURLString: String) async throws -> OzekCatalog {
        let root = normalizedRoot(baseURLString)
        async let presetsData = getJSON(root: root, path: "/v1/presets")
        async let profilesData = getJSON(root: root, path: "/v1/profiles")
        let presetsJSON = try await presetsData
        let profilesJSON = try await profilesData

        var options: [OzekModelOption] = []
        var seenModels = Set<String>()
        var configPath: String?

        if let path = presetsJSON["config"] as? String {
            configPath = path
        }

        if let presets = presetsJSON["presets"] as? [String: Any] {
            for name in presets.keys.sorted() {
                guard let body = presets[name] as? [String: Any] else { continue }
                let model = stringValue(body["model"])
                guard let model, !model.isEmpty else { continue }
                let normalizedModel = normalizeModelID(model)
                seenModels.insert(normalizedModel)
                options.append(
                    OzekModelOption(
                        kind: .preset,
                        key: name,
                        label: prettyPresetLabel(name, model: model),
                        model: model
                    )
                )
            }
        }

        if let profiles = profilesJSON["profiles"] as? [[String: Any]] {
            for profile in profiles {
                guard let id = stringValue(profile["id"]), !id.isEmpty else { continue }
                let model = stringValue(profile["model"])
                if let model, seenModels.contains(normalizeModelID(model)) {
                    continue
                }
                if let model { seenModels.insert(normalizeModelID(model)) }
                let label = stringValue(profile["label"]).flatMap { $0.isEmpty ? nil : $0 } ?? id
                options.append(
                    OzekModelOption(
                        kind: .profile,
                        key: id,
                        label: label,
                        model: model
                    )
                )
            }
        }

        return OzekCatalog(options: options, configPath: configPath)
    }

    static func translate(
        text: String,
        from: TextLanguage,
        to: TextLanguage,
        model: OzekModelOption,
        baseURLString: String
    ) async throws -> OzekTranslateResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw OzekClientError.emptySource }

        let root = normalizedRoot(baseURLString)
        guard let url = URL(string: "\(root)/v1/chat/completions") else {
            throw OzekClientError.badURL
        }

        let prompt = """
        Translate the following text from \(from.name) to \(to.name).
        Return only the translation. No quotes, labels, or commentary.

        \(trimmed)
        """

        var body: [String: Any] = [
            "temperature": 0,
            "max_tokens": 512,
            "final_only": true,
            "reasoning_effort": "low",
            "stop_after_final": true,
            "messages": [
                ["role": "user", "content": prompt],
            ],
        ]

        switch model.kind {
        case .preset:
            body["preset"] = model.key
        case .profile:
            body["profile"] = model.key
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw OzekClientError.unreachable(error.localizedDescription)
        }
        let clientSeconds = Date().timeIntervalSince(started)

        guard let http = response as? HTTPURLResponse else {
            throw OzekClientError.decode
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw OzekClientError.httpStatus(http.statusCode, String(bodyText.prefix(240)))
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OzekClientError.decode
        }

        let choices = json["choices"] as? [[String: Any]]
        let message = choices?.first?["message"] as? [String: Any]
        let content = (message?["content"] as? String)
            ?? (json["final"] as? String)
            ?? (json["text"] as? String)
            ?? ""
        let cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw OzekClientError.decode }

        let usage = json["usage"] as? [String: Any] ?? [:]
        let stats = json["ozek_stats"] as? [String: Any] ?? [:]
        let promptTokens = intValue(usage["prompt_tokens"] ?? stats["prompt_tokens"])
        let completionTokens = intValue(usage["completion_tokens"] ?? stats["generation_tokens"])
        let metrics = OzekMetrics(
            model: (json["model"] as? String) ?? model.model ?? model.key,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            totalTokens: intValue(usage["total_tokens"]) > 0
                ? intValue(usage["total_tokens"])
                : promptTokens + completionTokens,
            wallSeconds: doubleValue(stats["wall_s"], fallback: clientSeconds),
            ttftSeconds: doubleValue(stats["ttft_s"]),
            decodeTps: doubleValue(stats["generation_tps"] ?? stats["decode_tps"]),
            peakMemoryGB: doubleValue(stats["peak_memory_gb"]),
            clientSeconds: clientSeconds
        )

        return OzekTranslateResult(text: cleaned, metrics: metrics)
    }

    // MARK: - Helpers

    private static func normalizedRoot(_ baseURLString: String) -> String {
        baseURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func getJSON(root: String, path: String) async throws -> [String: Any] {
        guard let url = URL(string: "\(root)\(path)") else { throw OzekClientError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw OzekClientError.unreachable(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw OzekClientError.decode }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw OzekClientError.httpStatus(http.statusCode, String(bodyText.prefix(240)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OzekClientError.decode
        }
        return json
    }

    private static func prettyPresetLabel(_ name: String, model: String) -> String {
        let shortModel = (model as NSString).lastPathComponent
        return "\(name) · \(shortModel)"
    }

    private static func normalizeModelID(_ model: String) -> String {
        model
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .expandingTildeInPath
            .lowercased()
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    private static func intValue(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let d = any as? Double { return Int(d) }
        return 0
    }

    private static func doubleValue(_ any: Any?, fallback: Double = 0) -> Double {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let i = any as? Int { return Double(i) }
        return fallback
    }
}

private extension String {
    var expandingTildeInPath: String {
        (self as NSString).expandingTildeInPath
    }
}
