import Foundation

@MainActor
final class TranslatorViewModel: ObservableObject {
    @Published var sourceProfile = ASRModelProfile.preferredProfile()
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
    @Published var statusMessage = "Preparing the on-device translation model…"
    @Published var isPrepared = false

    private let translator = TranslationPipeline()
    private var speechStream: AppleSpeechStreamingController?
    private var translatedSegments = Set<String>()
    private var translationGeneration: UInt = 0
    private var stopped = false

    var isListening: Bool { state == .listening || state == .translating }
    var canSwapLanguages: Bool { ASRModelProfile.profile(for: targetLanguage) != nil }
    var availableSourceProfiles: [ASRModelProfile] { ASRModelProfile.bundled }
    var availableTargetLanguages: [AppLanguage] { LanguageCatalog.translationTargets }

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
        await Task.detached(priority: .utility) { ModelStorageMaintenance.runBeforeLoadingModels() }.value

        do {
            try await translator.prepare(personalKey: key, onProgress: { [weak self] progress in
                Task { @MainActor in
                    self?.state = .loading(progress)
                    self?.statusMessage = "Loading translation model \(Int(progress * 100))%"
                }
            })
            guard !stopped else { return }
            isPrepared = true
            state = .ready
            statusMessage = defaultSpeechStatus()
            await startListening()
        } catch {
            let message = userFacingMessage(for: error)
            state = .failed(message)
            statusMessage = message
            translationText = "Model setup failed"
        }
    }

    func toggleListening() async {
        if isListening { pause() }
        else if isPrepared { await startListening() }
        else { await prepareAndStart() }
    }

    func startListening() async {
        guard isPrepared else { return }
        stopSpeechOnly()
        let controller = AppleSpeechStreamingController(localeIdentifier: sourceProfile.language.id)
        speechStream = controller
        controller.start(
            onUpdate: { [weak self] update in self?.handleTranscript(update) },
            onState: { [weak self] speaking, level in
                self?.isSpeaking = speaking
                self?.audioLevel = level
            },
            onError: { [weak self] message in
                self?.state = .failed(message)
                self?.statusMessage = message
            }
        )
        state = .listening
        statusMessage = "Apple Speech · \(sourceProfile.language.name). Speak naturally."
    }

    func selectSource(_ profile: ASRModelProfile) async {
        guard profile != sourceProfile else { return }
        let shouldResume = isListening
        stopSpeechOnly()
        sourceProfile = profile
        resetConversationForLanguageChange()
        if shouldResume { await startListening() }
        else {
            state = .paused
            statusMessage = "Apple Speech · \(profile.language.name). Tap the microphone to start."
        }
    }

    func selectTarget(_ language: AppLanguage) {
        guard language != targetLanguage else { return }
        targetLanguage = language
        invalidatePendingTranslations()
        translatedSegments.removeAll()
        translationText = "Listening for \(sourceProfile.language.name)…"
        if state == .translating { state = .listening }
    }

    func swapLanguages() async {
        guard let nextSource = ASRModelProfile.profile(for: targetLanguage) else { return }
        let oldSource = sourceProfile.language
        let shouldResume = isListening
        stopSpeechOnly()
        sourceProfile = nextSource
        targetLanguage = oldSource
        resetConversationForLanguageChange()
        if shouldResume { await startListening() }
        else { state = .paused }
    }

    func pause() {
        stopSpeechOnly()
        state = .paused
        statusMessage = "Paused. Tap the microphone to resume."
    }

    func stop() {
        stopped = true
        stopSpeechOnly()
        translator.close()
    }

    private func stopSpeechOnly() {
        speechStream?.stop()
        speechStream = nil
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

    private func handleTranscript(_ update: TranscriptUpdate) {
        sourceText = update.text
        stableSourceText = update.stableText
        asrLatencyMs = update.latencyMs
        guard update.kind == .final else {
            state = .listening
            enqueueTranslation(for: normalized(update.text), isConfirmed: false)
            return
        }
        enqueueTranslation(for: normalized(update.text), isConfirmed: true)
    }

    private func enqueueTranslation(for segment: String, isConfirmed: Bool) {
        guard segment.count >= 2 else { return }
        if isConfirmed {
            guard !translatedSegments.contains(segment) else { return }
            translatedSegments.insert(segment)
            if translatedSegments.count > 20 { translatedSegments.removeAll(keepingCapacity: true) }
        }
        state = .translating
        statusMessage = "Translating the latest phrase…"
        let generation = translationGeneration
        translator.enqueue(
            source: segment,
            sourceLanguage: sourceProfile.language,
            targetLanguage: targetLanguage,
            shouldAddToHistory: isConfirmed,
            onResult: { [weak self] result in self?.handleTranslation(result, generation: generation) }
        )
    }

    private func handleTranslation(_ result: Result<TranslationResult, Error>, generation: UInt) {
        guard generation == translationGeneration else { return }
        switch result {
        case .success(let value):
            guard !value.text.isEmpty else { return }
            translationText = value.text
            translationLatencyMs = value.latencyMs
            if value.shouldAddToHistory {
                history.insert(TranslationCard(source: value.source, translation: value.text), at: 0)
                if history.count > 20 { history.removeLast(history.count - 20) }
            }
            state = .listening
            statusMessage = "Listening — translation updated on device."
        case .failure(let error):
            state = .listening
            statusMessage = "Translation skipped: \(error.localizedDescription)"
        }
    }

    private func invalidatePendingTranslations() {
        translationGeneration &+= 1
        translator.resetPending()
    }

    private func defaultSpeechStatus() -> String {
        let preferredLanguage: String?
        if #available(iOS 26, *) {
            preferredLanguage = Locale.preferredLocales.first?.language.languageCode?.identifier
        } else {
            preferredLanguage = Locale.preferredLanguages.first.map(Locale.init(identifier:))?.language.languageCode?.identifier
        }
        if preferredLanguage != sourceProfile.language.id {
            return "Device language is unavailable in this app; using \(sourceProfile.language.name)."
        }
        return "Apple Speech availability and on-device processing depend on this iPhone and its language downloads."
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
        if detail.contains("no space left on device") { return "Not enough storage for the translation model." }
        return "Could not prepare the translation model. Check your key and connection."
    }
}
