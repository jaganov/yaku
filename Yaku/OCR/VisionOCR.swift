import Foundation
@preconcurrency import Vision

enum VisionOCRError: LocalizedError {
    case noImage
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noImage: return "No image to recognize."
        case .failed(let message): return message
        }
    }
}

enum VisionOCR {
    static func recognizeText(
        in image: CGImage,
        languages: [String] = ["ja-JP", "en-US", "ru-RU"],
        detectLanguage: Bool = true
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: VisionOCRError.failed(error.localizedDescription))
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                // Vision returns roughly top-to-bottom for horizontal text.
                let text = lines.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: text)
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages
            request.automaticallyDetectsLanguage = detectLanguage

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: VisionOCRError.failed(error.localizedDescription))
                }
            }
        }
    }
}
