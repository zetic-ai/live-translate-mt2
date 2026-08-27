import Foundation
@preconcurrency import ZeticMLange

private let translationModelName = "SJ_zetic/Hy-MT2-1.8B"
private let translationModelVersion: Int? = 1

struct TranslationResult: Sendable {
    let source: String
    let text: String
    let latencyMs: Double
    let shouldAddToHistory: Bool
}

final class TranslationPipeline: @unchecked Sendable {
    typealias ResultHandler = @MainActor @Sendable (Result<TranslationResult, Error>) -> Void

    private struct Request {
        let source: String
        let sourceLanguage: AppLanguage
        let targetLanguage: AppLanguage
        let shouldAddToHistory: Bool
        let submittedAt: ContinuousClock.Instant
    }

    private let queue = DispatchQueue(label: "com.zeticai.live-translate.translation")
    private let clock = ContinuousClock()
    private var model: ZeticMLangeLLMModel?
    private var requests: [Request] = []
    private var active = false
    private var handler: ResultHandler?

    func prepare(
        personalKey: String,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let loaded = try await ZeticMLangeLLMModel(
            personalKey: personalKey,
            name: translationModelName,
            version: translationModelVersion,
            modelMode: .RUN_AUTO,
            initOption: LLMInitOption(nCtx: 1024),
            onDownload: { onProgress(Double($0)) }
        )
        await withCheckedContinuation { continuation in
            queue.async {
                self.model = loaded
                continuation.resume()
            }
        }
    }

    func enqueue(
        source: String,
        sourceLanguage: AppLanguage,
        targetLanguage: AppLanguage,
        shouldAddToHistory: Bool,
        onResult: @escaping ResultHandler
    ) {
        let cleaned = Self.cleaned(source)
        guard !cleaned.isEmpty else { return }
        queue.async {
            self.handler = onResult
            let request = Request(
                source: cleaned,
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage,
                shouldAddToHistory: shouldAddToHistory,
                submittedAt: self.clock.now
            )
            // Translation is a live caption: stale queued hypotheses should
            // never delay or overwrite the newest complete phrase.
            self.requests.removeAll(keepingCapacity: true)
            self.requests.append(request)
            self.runNext()
        }
    }

    func resetPending() {
        queue.async {
            self.requests.removeAll()
        }
    }

    func close() {
        queue.async {
            self.requests.removeAll()
            self.model?.close()
            self.model = nil
            self.active = false
        }
    }

    private func runNext() {
        guard !active, !requests.isEmpty, let model else { return }
        active = true
        let request = requests.removeFirst()

        do {
            try? model.cleanUp()
            let prompt = """
            Translate the following text into \(request.targetLanguage.name). Note that you should only output the translated result without any additional explanation:

            \(request.source)
            """
            _ = try model.run(prompt)
            var output = ""
            var tokenCount = 0
            while tokenCount < 160 {
                let token = model.waitForNextToken()
                if token.code != 0 || token.isFinal || token.token.isEmpty { break }
                output += token.token
                tokenCount += 1
            }
            let elapsed = request.submittedAt.duration(to: clock.now)
            let latencyMs = Double(elapsed.components.seconds) * 1_000
                + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
            let result = TranslationResult(
                source: request.source,
                text: Self.cleanModelOutput(output),
                latencyMs: latencyMs,
                shouldAddToHistory: request.shouldAddToHistory
            )
            print(
                "LiveTranslate: translation completed characters=\(result.text.count) latencyMs=\(Int(latencyMs))"
            )
            #if DEBUG
            print("LiveTranslate: translation source=\(result.source.debugDescription)")
            print("LiveTranslate: translation output=\(result.text.debugDescription)")
            #endif
            // If a newer cumulative hypothesis arrived while this request was
            // generating, suppress the obsolete result and run the latest one.
            if requests.isEmpty, let handler {
                Task { @MainActor in handler(.success(result)) }
            }
        } catch {
            print("LiveTranslate: translation failed: \(error.localizedDescription)")
            if let handler {
                Task { @MainActor in handler(.failure(error)) }
            }
        }

        active = false
        runNext()
    }

    private static func cleaned(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanModelOutput(_ text: String) -> String {
        var result = cleaned(text)
        for marker in ["\n\n", "###", "<|endoftext|>"] {
            if let range = result.range(of: marker) {
                result = String(result[..<range.lowerBound])
            }
        }
        return cleaned(result)
    }
}
