import Foundation

final class StreamingASRController: @unchecked Sendable {
    typealias UpdateHandler = @MainActor @Sendable (TranscriptUpdate) -> Void
    typealias StateHandler = @MainActor @Sendable (Bool, Float) -> Void
    typealias ErrorHandler = @MainActor @Sendable (String) -> Void

    private struct InferenceRequest {
        let samples: [Float]
        let isFinal: Bool
        let submittedAt: ContinuousClock.Instant
    }

    private let backend: ZeticMoonshineBackend
    private let microphone = MicrophoneCapture()
    private let coordinationQueue = DispatchQueue(label: "com.zeticai.live-translate.stream")
    private let clock = ContinuousClock()

    private var detector = VoiceActivityDetector()
    private var stabilizer = TranscriptStabilizer()
    private var preRoll: [Float] = []
    private var utterance: [Float] = []
    private var samplesSinceInference = 0
    private var inferenceActive = false
    private var pendingRequest: InferenceRequest?
    private var running = false

    private let hopSamples = 10_240          // 640 ms
    private let minimumSamples = 12_800      // 800 ms
    private let forcedSegmentSamples = 57_600 // 3.6 s
    private let preRollSamples = 3_200        // 200 ms

    init(backend: ZeticMoonshineBackend) {
        self.backend = backend
    }

    func start(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) async throws {
        coordinationQueue.sync {
            running = true
            detector.reset()
            stabilizer.reset()
            preRoll.removeAll(keepingCapacity: true)
            utterance.removeAll(keepingCapacity: true)
            samplesSinceInference = 0
            pendingRequest = nil
        }

        try await microphone.start { [weak self] frame in
            self?.coordinationQueue.async {
                self?.consume(frame, onUpdate: onUpdate, onState: onState, onError: onError)
            }
        }
        print("LiveTranslate: microphone stream started")
    }

    func stop() {
        microphone.stop()
        coordinationQueue.sync {
            running = false
            pendingRequest = nil
            inferenceActive = false
            utterance.removeAll(keepingCapacity: false)
            preRoll.removeAll(keepingCapacity: false)
            detector.reset()
            stabilizer.reset()
        }
    }

    private func consume(
        _ frame: [Float],
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        guard running else { return }
        let event = detector.process(samples: frame)

        Task { @MainActor in
            onState(detector.isSpeaking, min(1, event.level * 18))
        }

        switch event.kind {
        case .speechStarted:
            print("LiveTranslate: speech started")
            utterance = preRoll + frame
            samplesSinceInference = utterance.count
        case .audio:
            if detector.isSpeaking {
                utterance.append(contentsOf: frame)
                samplesSinceInference += frame.count
                schedulePartialIfNeeded(onUpdate: onUpdate, onError: onError)
            } else {
                appendPreRoll(frame)
            }
        case .speechEnded:
            print("LiveTranslate: speech ended")
            if !utterance.isEmpty {
                utterance.append(contentsOf: frame)
                submit(
                    InferenceRequest(samples: utterance, isFinal: true, submittedAt: clock.now),
                    onUpdate: onUpdate,
                    onError: onError
                )
            }
            utterance.removeAll(keepingCapacity: true)
            samplesSinceInference = 0
            preRoll.removeAll(keepingCapacity: true)
        }
    }

    private func schedulePartialIfNeeded(
        onUpdate: @escaping UpdateHandler,
        onError: @escaping ErrorHandler
    ) {
        guard utterance.count >= minimumSamples, samplesSinceInference >= hopSamples else { return }
        let forcedFinal = utterance.count >= forcedSegmentSamples
        submit(
            InferenceRequest(samples: utterance, isFinal: forcedFinal, submittedAt: clock.now),
            onUpdate: onUpdate,
            onError: onError
        )
        samplesSinceInference = 0

        if forcedFinal {
            let overlap = Array(utterance.suffix(preRollSamples))
            utterance = overlap
        }
    }

    private func submit(
        _ request: InferenceRequest,
        onUpdate: @escaping UpdateHandler,
        onError: @escaping ErrorHandler
    ) {
        if inferenceActive {
            // Replace stale partial work. A final flush always wins over a partial.
            if pendingRequest?.isFinal == true && !request.isFinal { return }
            pendingRequest = request
            return
        }
        print(
            "LiveTranslate: ASR request queued samples=\(request.samples.count) final=\(request.isFinal)"
        )
        inferenceActive = true
        run(request, onUpdate: onUpdate, onError: onError)
    }

    private func run(
        _ request: InferenceRequest,
        onUpdate: @escaping UpdateHandler,
        onError: @escaping ErrorHandler
    ) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let text = try await backend.transcribe(request.samples)
                coordinationQueue.async {
                    let result = self.stabilizer.ingest(text, isFinal: request.isFinal)
                    let elapsed = request.submittedAt.duration(to: self.clock.now)
                    let latencyMs = Double(elapsed.components.seconds) * 1_000
                        + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
                    let update = TranscriptUpdate(
                        text: result.display,
                        stableText: result.stable,
                        kind: request.isFinal ? .final : .partial,
                        latencyMs: latencyMs
                    )
                    print(
                        "LiveTranslate: ASR completed characters=\(text.count) latencyMs=\(Int(latencyMs))"
                    )
                    #if DEBUG
                    print("LiveTranslate: ASR text=\(text.debugDescription)")
                    #endif
                    if request.isFinal {
                        self.stabilizer.reset()
                    }
                    Task { @MainActor in onUpdate(update) }
                    self.finishRequest(onUpdate: onUpdate, onError: onError)
                }
            } catch {
                coordinationQueue.async {
                    print("LiveTranslate: ASR failed: \(error.localizedDescription)")
                    Task { @MainActor in onError(error.localizedDescription) }
                    self.finishRequest(onUpdate: onUpdate, onError: onError)
                }
            }
        }
    }

    private func finishRequest(
        onUpdate: @escaping UpdateHandler,
        onError: @escaping ErrorHandler
    ) {
        if let next = pendingRequest {
            pendingRequest = nil
            run(next, onUpdate: onUpdate, onError: onError)
        } else {
            inferenceActive = false
        }
    }

    private func appendPreRoll(_ frame: [Float]) {
        preRoll.append(contentsOf: frame)
        if preRoll.count > preRollSamples {
            preRoll.removeFirst(preRoll.count - preRollSamples)
        }
    }
}
