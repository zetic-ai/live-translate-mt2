@preconcurrency import AVFoundation
import Foundation
import Speech

final class AppleSpeechStreamingController: @unchecked Sendable {
    typealias UpdateHandler = @MainActor @Sendable (TranscriptUpdate) -> Void
    typealias StateHandler = @MainActor @Sendable (Bool, Float) -> Void
    typealias ErrorHandler = @MainActor @Sendable (String) -> Void

    private let localeIdentifier: String
    private let recognizer: SFSpeechRecognizer?
    private let audioEngine = AVAudioEngine()
    private let queue = DispatchQueue(label: "com.zeticai.live-translate.apple-speech")

    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var commitTimer: DispatchSourceTimer?
    private var restartWorkItem: DispatchWorkItem?
    private var currentText = ""
    private var lastCommittedText = ""
    private var lastTextChangeAt = Date.distantPast
    private var lastCheckpointAt = Date.distantPast
    private var recognitionID = 0
    private var active = false
    private var tapInstalled = false

    init(localeIdentifier: String) {
        self.localeIdentifier = localeIdentifier
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
    }

    func start(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        queue.async {
            guard !self.active else { return }
            self.active = true
            SFSpeechRecognizer.requestAuthorization { status in
                guard status == .authorized else {
                    self.fail("Speech recognition permission is required.", onError: onError)
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    guard granted else {
                        self.fail("Microphone access is required.", onError: onError)
                        return
                    }
                    self.queue.async {
                        self.begin(
                            onUpdate: onUpdate,
                            onState: onState,
                            onError: onError
                        )
                    }
                }
            }
        }
    }

    func stop() {
        queue.sync {
            active = false
            cleanup()
        }
    }

    private func begin(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        guard active else { return }
        guard let recognizer, recognizer.isAvailable else {
            fail("Speech recognition is unavailable for this language.", onError: onError)
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            fail(
                "On-device speech recognition is unavailable for \(localeIdentifier) on this iPhone.",
                onError: onError
            )
            return
        }

        cleanup()
        recognitionID += 1
        let activeRecognitionID = recognitionID
        currentText = ""
        lastCommittedText = ""
        let now = Date()
        lastTextChangeAt = now
        lastCheckpointAt = now

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.duckOthers, .allowBluetoothHFP, .defaultToSpeaker]
            )
            try session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self else { return }
                self.request?.append(buffer)
                let level = Self.level(buffer)
                Task { @MainActor in
                    onState(level > 0.12, level)
                }
            }
            tapInstalled = true

            audioEngine.prepare()
            try audioEngine.start()

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                self?.queue.async {
                    self?.handle(
                        recognitionID: activeRecognitionID,
                        result: result,
                        error: error,
                        onUpdate: onUpdate,
                        onState: onState,
                        onError: onError
                    )
                }
            }

            startCommitTimer(
                onUpdate: onUpdate,
                onState: onState,
                onError: onError
            )
            scheduleRestart(onUpdate: onUpdate, onState: onState, onError: onError)
        } catch {
            fail("Could not start on-device speech recognition.", onError: onError)
        }
    }

    private func handle(
        recognitionID: Int,
        result: SFSpeechRecognitionResult?,
        error: Error?,
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        guard active, recognitionID == self.recognitionID else { return }
        if let text = result?.bestTranscription.formattedString, !text.isEmpty {
            let nextText = normalized(text)
            if nextText != currentText {
                let startsNewUncommittedPhrase = currentText.isEmpty
                    || currentText == lastCommittedText
                currentText = nextText
                let now = Date()
                lastTextChangeAt = now
                if startsNewUncommittedPhrase {
                    lastCheckpointAt = now
                }
            }
            let update = TranscriptUpdate(
                text: currentText,
                stableText: lastCommittedText,
                kind: .partial,
                latencyMs: 0
            )
            Task { @MainActor in onUpdate(update) }
        }

        if result?.isFinal == true || error != nil {
            commitCurrent(onUpdate: onUpdate)
            restart(onUpdate: onUpdate, onState: onState, onError: onError)
        }
    }

    private func startCommitTimer(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        commitTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, self.active, self.currentText != self.lastCommittedText else { return }
            let now = Date()
            let unchangedFor = now.timeIntervalSince(self.lastTextChangeAt)
            if unchangedFor >= 0.9 {
                self.commitCurrent(onUpdate: onUpdate)
                self.restart(onUpdate: onUpdate, onState: onState, onError: onError)
            } else if now.timeIntervalSince(self.lastCheckpointAt) >= 3.5 {
                self.commitCurrent(onUpdate: onUpdate)
            }
        }
        commitTimer = timer
        timer.resume()
    }

    private func commitCurrent(onUpdate: @escaping UpdateHandler) {
        guard currentText != lastCommittedText, currentText.count >= 2 else { return }
        lastCommittedText = currentText
        lastCheckpointAt = Date()

        let update = TranscriptUpdate(
            text: currentText,
            stableText: currentText,
            kind: .final,
            latencyMs: 0
        )
        Task { @MainActor in onUpdate(update) }
    }

    private func scheduleRestart(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        restartWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.commitCurrent(onUpdate: onUpdate)
            self?.restart(onUpdate: onUpdate, onState: onState, onError: onError)
        }
        restartWorkItem = item
        queue.asyncAfter(deadline: .now() + 55, execute: item)
    }

    private func restart(
        onUpdate: @escaping UpdateHandler,
        onState: @escaping StateHandler,
        onError: @escaping ErrorHandler
    ) {
        guard active else { return }
        cleanup()
        queue.asyncAfter(deadline: .now() + 0.2) {
            self.begin(onUpdate: onUpdate, onState: onState, onError: onError)
        }
    }

    private func cleanup() {
        recognitionID += 1
        restartWorkItem?.cancel()
        restartWorkItem = nil
        commitTimer?.cancel()
        commitTimer = nil
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func fail(_ message: String, onError: @escaping ErrorHandler) {
        queue.async {
            self.active = false
            self.cleanup()
            Task { @MainActor in onError(message) }
        }
    }

    private func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else { return 0 }
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        let energy = samples.reduce(Float.zero) { $0 + ($1 * $1) }
        return min(1, sqrt(energy / Float(samples.count)) * 18)
    }
}
