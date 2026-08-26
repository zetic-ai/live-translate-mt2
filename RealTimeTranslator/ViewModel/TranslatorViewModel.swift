import Foundation

@MainActor
final class TranslatorViewModel: ObservableObject {
    @Published var sourceProfile = ASRModelProfile.bundled[0]
    @Published var targetLanguage = LanguageCatalog.translationTargets.first(where: { $0.id == "ko" })!
    @Published var state: LiveState = .ready
    @Published var sourceText = ""
    @Published var stableSourceText = ""
    @Published var translationText = "Your translation will appear here"
    @Published var history: [TranslationCard] = []
    @Published var isSpeaking = false
    @Published var audioLevel: Float = 0
    @Published var asrLatencyMs: Double = 0
    @Published var translationLatencyMs: Double = 0
    @Published var statusMessage = "Preparing private on-device models…"
    @Published var isPrepared = false

    private let moonshine = ZeticMoonshineBackend()
    private let translator = TranslationPipeline()
    private lazy var stream = StreamingASRController(backend: moonshine)
    private var appleStream: AppleSpeechStreamingController?
    private var preparedProfileID: String?
    private var translatedSegments = Set<String>()
    private var translationGeneration: UInt = 0
    private var applePartialCommitTask: Task<Void, Never>?
    private var stopped = false

    var isListening: Bool {
        state == .listening || state == .translating
    }

    func prepareAndStart() async {
        guard !isPrepared else {
            await startListening()
            return
        }

        let key = configuredPersonalKey()
        guard !key.isEmpty else {
            state = .setup
            statusMessage = "Add your Melange Personal Key, then rebuild."
            translationText = "One-time setup needed"
            return
        }

        stopped = false
        state = .loading(0)
        statusMessage = "Optimizing on-device storage…"

        await Task.detached(priority: .utility) {
            ModelStorageMaintenance.runBeforeLoadingModels()
        }.value

        statusMessage = "Loading Moonshine streaming ASR…"

        do {
            guard let moonshineProfile = ASRModelProfile.bundled.first(where: {
                $0.engine == .moonshineStreaming
            }) else {
                throw MoonshineBackendError.notReady
            }
            try await moonshine.prepare(
                personalKey: key,
                profile: moonshineProfile,
                onProgress: { [weak self] progress in
                    Task { @MainActor in
                        self?.state = .loading(progress * 0.45)
                        self?.statusMessage = "Loading Moonshine \(Int(progress * 100))%"
                    }
                }
            )
            preparedProfileID = moonshineProfile.id
            try await translator.prepare(
                personalKey: key,
                onProgress: { [weak self] progress in
                    Task { @MainActor in
                        self?.state = .loading(0.45 + (progress * 0.55))
                        self?.statusMessage = "Loading translation model \(Int(progress * 100))%"
                    }
                }
            )
            guard !stopped else { return }
            isPrepared = true
            state = .ready
            statusMessage = "Models stay on this device after download."
            await startListening()
        } catch {
            let message = userFacingMessage(for: error)
            state = .failed(message)
            statusMessage = message
            translationText = "Model setup failed"
        }
    }

    func toggleListening() async {
        if isListening {
            pause()
        } else if isPrepared {
            await startListening()
        } else {
            await prepareAndStart()
        }
    }

    func startListening() async {
        guard isPrepared else { return }
        let onUpdate: StreamingASRController.UpdateHandler = { [weak self] update in
            self?.handleTranscript(update)
        }
        let onState: StreamingASRController.StateHandler = { [weak self] speaking, level in
            self?.isSpeaking = speaking
            self?.audioLevel = level
        }
        let onError: StreamingASRController.ErrorHandler = { [weak self] message in
            self?.state = .failed(message)
            self?.statusMessage = message
        }

        switch sourceProfile.engine {
        case .moonshineStreaming:
            guard preparedProfileID == sourceProfile.id else { return }
            do {
                try await stream.start(
                    onUpdate: onUpdate,
                    onState: onState,
                    onError: onError
                )
            } catch {
                state = .failed(error.localizedDescription)
                statusMessage = error.localizedDescription
                return
            }
        case .appleOnDevice(let localeIdentifier):
            let controller = AppleSpeechStreamingController(localeIdentifier: localeIdentifier)
            appleStream = controller
            controller.start(
                onUpdate: onUpdate,
                onState: onState,
                onError: onError
            )
        }

        state = .listening
        statusMessage = "\(sourceProfile.engine.shortLabel). Speak naturally."
    }

    func selectSource(_ profile: ASRModelProfile) async {
        guard profile != sourceProfile else { return }
        let shouldResume = isListening
        stopSpeechOnly()
        sourceProfile = profile
        resetConversationForLanguageChange()
        if shouldResume {
            await startListening()
        } else {
            state = .paused
            statusMessage = "\(profile.engine.shortLabel). Tap the microphone to start."
        }
    }

    func selectTarget(_ language: AppLanguage) {
        guard language != targetLanguage else { return }
        targetLanguage = language
        invalidatePendingTranslations()
        translatedSegments.removeAll()
        translationText = "Listening for \(sourceProfile.language.name)…"
        if state == .translating {
            state = .listening
        }
    }

    func swapLanguages() async {
        guard let nextSource = ASRModelProfile.profile(for: targetLanguage) else { return }
        let oldSource = sourceProfile.language
        let shouldResume = isListening
        stopSpeechOnly()
        sourceProfile = nextSource
        targetLanguage = oldSource
        resetConversationForLanguageChange()
        if shouldResume {
            await startListening()
        } else {
            state = .paused
            statusMessage = "\(nextSource.engine.shortLabel). Tap the microphone to start."
        }
    }

    var canSwapLanguages: Bool {
        ASRModelProfile.profile(for: targetLanguage) != nil
    }

    var availableSourceProfiles: [ASRModelProfile] {
        ASRModelProfile.bundled
    }

    var availableTargetLanguages: [AppLanguage] {
        LanguageCatalog.translationTargets.filter { $0.id != sourceProfile.language.id }
    }

    private func stopSpeechOnly() {
        applePartialCommitTask?.cancel()
        applePartialCommitTask = nil
        stream.stop()
        appleStream?.stop()
        appleStream = nil
        isSpeaking = false
        audioLevel = 0
    }

    private func resetConversationForLanguageChange() {
        invalidatePendingTranslations()
        sourceText = ""
        stableSourceText = ""
        translationText = "Speak \(sourceProfile.language.name)"
        translatedSegments.removeAll()
    }

    func pause() {
        stopSpeechOnly()
        state = .paused
        statusMessage = "Paused. Tap the microphone to resume."
    }

    func clear() {
        invalidatePendingTranslations()
        sourceText = ""
        stableSourceText = ""
        translationText = "Your translation will appear here"
        history.removeAll()
        translatedSegments.removeAll()
    }

    func stop() {
        stopped = true
        stopSpeechOnly()
        moonshine.close()
        translator.close()
    }

    private func handleTranscript(_ update: TranscriptUpdate) {
        #if DEBUG
        print(
            "LiveTranslate: transcript engine=\(sourceProfile.engine.shortLabel) "
                + "kind=\(update.kind) text=\(update.text.debugDescription)"
        )
        #endif
        sourceText = update.text
        stableSourceText = update.stableText
        asrLatencyMs = update.latencyMs

        guard update.kind == .final else {
            if case .appleOnDevice = sourceProfile.engine {
                scheduleApplePartialCommit(update.text)
            }
            state = .listening
            return
        }

        applePartialCommitTask?.cancel()
        applePartialCommitTask = nil
        let segment: String
        switch sourceProfile.engine {
        case .appleOnDevice:
            segment = normalized(update.text)
        case .moonshineStreaming:
            segment = normalized(update.stableText.isEmpty ? update.text : update.stableText)
        }
        enqueueTranslation(for: segment)
    }

    private func scheduleApplePartialCommit(_ text: String) {
        applePartialCommitTask?.cancel()
        let candidate = normalized(text)
        guard candidate.count >= 2 else { return }
        let generation = translationGeneration
        let profileID = sourceProfile.id
        applePartialCommitTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled, let self,
                  generation == self.translationGeneration,
                  profileID == self.sourceProfile.id,
                  self.normalized(self.sourceText) == candidate else {
                return
            }
            self.enqueueTranslation(for: candidate)
        }
    }

    private func enqueueTranslation(for segment: String) {
        guard segment.count >= 2, !translatedSegments.contains(segment) else { return }
        translatedSegments.insert(segment)
        if translatedSegments.count > 20 {
            translatedSegments.removeAll(keepingCapacity: true)
            translatedSegments.insert(segment)
        }

        state = .translating
        statusMessage = "Translating the latest stable phrase…"
        let generation = translationGeneration
        let sourceLanguage = sourceProfile.language
        let destinationLanguage = targetLanguage
        translator.enqueue(
            source: segment,
            sourceLanguage: sourceLanguage,
            targetLanguage: destinationLanguage,
            onResult: { [weak self] result in
                self?.handleTranslation(result, generation: generation)
            }
        )
    }

    private func handleTranslation(
        _ result: Result<TranslationResult, Error>,
        generation: UInt
    ) {
        guard generation == translationGeneration else { return }
        switch result {
        case .success(let value):
            guard !value.text.isEmpty else { return }
            translationText = value.text
            translationLatencyMs = value.latencyMs
            let card = TranslationCard(source: value.source, translation: value.text)
            if let previous = history.first,
               value.source.hasPrefix(previous.source),
               Date().timeIntervalSince(previous.createdAt) < 8 {
                history[0] = card
            } else {
                history.insert(card, at: 0)
            }
            if history.count > 20 {
                history.removeLast(history.count - 20)
            }
            state = .listening
            statusMessage = "Listening — translation updated on device."
        case .failure(let error):
            state = .listening
            statusMessage = "Translation skipped: \(error.localizedDescription)"
        }
    }

    private func invalidatePendingTranslations() {
        applePartialCommitTask?.cancel()
        applePartialCommitTask = nil
        translationGeneration &+= 1
        translator.resetPending()
    }

    private func configuredPersonalKey() -> String {
        (Bundle.main.object(forInfoDictionaryKey: "MLANGE_PERSONAL_KEY") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func userFacingMessage(for error: Error) -> String {
        let detail = error.localizedDescription.lowercased()
        if detail.contains("no space left on device")
            || detail.contains("nsposixerrordomain code=28") {
            return "Not enough iPhone storage. Free 6–8 GB, then reopen the app."
        }
        return error.localizedDescription
    }
}
