import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = TranslatorViewModel()
    @State private var picker: LanguagePickerKind?
    @State private var isReviewingHistory = false
    @State private var pendingNewItemCount = 0

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                header
                    .padding(.bottom, 18)

                languageSwitcher
                    .padding(.bottom, 18)

                if case .loading(let progress) = viewModel.state {
                    ProgressView(value: progress)
                        .tint(.cyan)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 12)
                }

                translationStage

                sourceTranscript
                    .padding(.top, 12)

                conversationHistory
                    .padding(.top, 12)
                    .frame(maxHeight: .infinity)

                listeningControl
                    .padding(.top, 16)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .task {
            await viewModel.prepareAndStart()
        }
        .onDisappear {
            viewModel.stop()
        }
        .sheet(item: $picker) { kind in
            LanguagePickerSheet(
                kind: kind,
                sourceProfiles: viewModel.availableSourceProfiles,
                targetLanguages: viewModel.availableTargetLanguages,
                selectedSource: viewModel.sourceProfile,
                selectedTarget: viewModel.targetLanguage,
                onSelectSource: { profile in
                    picker = nil
                    Task { await viewModel.selectSource(profile) }
                },
                onSelectTarget: { language in
                    viewModel.selectTarget(language)
                    picker = nil
                }
            )
            .presentationDetents([.medium, .large])
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(red: 0.025, green: 0.035, blue: 0.055),
                Color(red: 0.04, green: 0.075, blue: 0.09),
                Color(red: 0.025, green: 0.04, blue: 0.065)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack {
            Text("Translate")
                .font(.system(size: 24, weight: .bold, design: .rounded))

            Spacer()

            Label("On device", systemImage: "lock.fill")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.green.opacity(0.8))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color.green.opacity(0.09))
                .clipShape(Capsule())

        }
    }

    private var languageSwitcher: some View {
        HStack(spacing: 9) {
            LanguageButton(
                eyebrow: "SPEAK",
                language: viewModel.sourceProfile.language,
                detail: viewModel.sourceProfile.engine.shortLabel
            ) {
                picker = .source
            }

            Button {
                Task { await viewModel.swapLanguages() }
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(Color.white.opacity(viewModel.canSwapLanguages ? 0.1 : 0.04))
                    .clipShape(Circle())
            }
            .foregroundStyle(.white.opacity(viewModel.canSwapLanguages ? 0.8 : 0.25))
            .disabled(!viewModel.canSwapLanguages)
            .accessibilityLabel("Swap languages")

            LanguageButton(
                eyebrow: "TRANSLATE",
                language: viewModel.targetLanguage,
                detail: "Tencent Hy-MT2"
            ) {
                picker = .target
            }
        }
        .disabled(isLoading)
    }

    private var translationStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CURRENT TRANSLATION")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(.cyan.opacity(0.8))
                Spacer()
                Text(viewModel.state.label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }

            ScrollView {
                Text(viewModel.translationText)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.18), value: viewModel.translationText)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxHeight: 190)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.075))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var sourceTranscript: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(viewModel.sourceProfile.language.nativeName)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                if !viewModel.stableSourceText.isEmpty {
                    Label("phrase sent", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.green.opacity(0.68))
                }
            }

            ScrollView {
                Text(viewModel.sourceText.isEmpty ? "Start speaking…" : viewModel.sourceText)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(viewModel.sourceText.isEmpty ? .white.opacity(0.28) : .white.opacity(0.86))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            }
            .frame(maxHeight: 100)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(Color.black.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var conversationHistory: some View {
        ConversationFeed(
            items: viewModel.history,
            isReviewing: $isReviewingHistory,
            pendingNewItemCount: $pendingNewItemCount
        )
    }

    private var listeningControl: some View {
        VStack(spacing: 8) {
            Button {
                Task { await viewModel.toggleListening() }
            } label: {
                ZStack {
                    Circle()
                        .fill(viewModel.isListening ? Color.red : Color.cyan)
                        .frame(width: 64, height: 64)
                        .shadow(
                            color: (viewModel.isListening ? Color.red : Color.cyan).opacity(0.25),
                            radius: 16
                        )

                    if viewModel.isListening {
                        LiveAudioBars(level: viewModel.audioLevel)
                    } else {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(Color(red: 0.02, green: 0.07, blue: 0.08))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.isListening ? "Pause listening" : "Start listening")

            Text(viewModel.statusMessage)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.42))
                .lineLimit(1)
        }
    }

    private var isLoading: Bool {
        if case .loading = viewModel.state { return true }
        return false
    }
}

private enum LanguagePickerKind: String, Identifiable {
    case source
    case target

    var id: String { rawValue }
    var title: String { self == .source ? "Spoken language" : "Translate to" }
}

private struct LanguageButton: View {
    let eyebrow: String
    let language: AppLanguage
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.34))
                HStack(spacing: 5) {
                    Text(language.nativeName)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.35))
                }
                Text(detail)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.36))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13)
            .frame(height: 66)
            .background(Color.white.opacity(0.075))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct LanguagePickerSheet: View {
    let kind: LanguagePickerKind
    let sourceProfiles: [ASRModelProfile]
    let targetLanguages: [AppLanguage]
    let selectedSource: ASRModelProfile
    let selectedTarget: AppLanguage
    let onSelectSource: (ASRModelProfile) -> Void
    let onSelectTarget: (AppLanguage) -> Void

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private let quickIDs = ["en", "es", "fr", "pt", "ko", "ja"]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if query.isEmpty {
                        quickChoices
                            .padding(.bottom, 8)
                    }

                    ForEach(Array(filteredOptions.enumerated()), id: \.element.language.id) { _, option in
                        Button {
                            choose(option)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(option.language.nativeName)
                                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 6) {
                                        Text(option.language.name)
                                        if let engine = option.engine {
                                            Text("·")
                                            Text(engine.shortLabel)
                                        }
                                    }
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if option.isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.cyan)
                                }
                            }
                            .padding(.horizontal, 15)
                            .frame(height: 62)
                            .background(Color.primary.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .searchable(text: $query, prompt: "Search languages")
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private var quickChoices: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(quickOptions, id: \.language.id) { option in
                    Button(option.language.nativeName) {
                        choose(option)
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                    .background(option.isSelected ? Color.cyan.opacity(0.18) : Color.primary.opacity(0.07))
                    .clipShape(Capsule())
                }
            }
        }
    }

    private var filteredOptions: [PickerOption] {
        let options = allOptions
        guard !query.isEmpty else { return options }
        return options.filter {
            $0.language.name.localizedCaseInsensitiveContains(query)
                || $0.language.nativeName.localizedCaseInsensitiveContains(query)
        }
    }

    private var quickOptions: [PickerOption] {
        quickIDs.compactMap { id in allOptions.first { $0.language.id == id } }
    }

    private var allOptions: [PickerOption] {
        switch kind {
        case .source:
            return sourceProfiles.map {
                PickerOption(
                    language: $0.language,
                    profile: $0,
                    engine: $0.engine,
                    isSelected: $0 == selectedSource
                )
            }
        case .target:
            return targetLanguages.map {
                PickerOption(
                    language: $0,
                    profile: nil,
                    engine: nil,
                    isSelected: $0 == selectedTarget
                )
            }
        }
    }

    private func choose(_ option: PickerOption) {
        switch kind {
        case .source:
            if let profile = option.profile { onSelectSource(profile) }
        case .target:
            onSelectTarget(option.language)
        }
    }

    private struct PickerOption {
        let language: AppLanguage
        let profile: ASRModelProfile?
        let engine: SpeechEngine?
        let isSelected: Bool
    }
}

private struct LiveAudioBars: View {
    let level: Float

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(.white)
                    .frame(width: 3, height: max(8, CGFloat(level) * CGFloat(14 + index * 5)))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
    }
}

private struct ConversationFeed: View {
    let items: [TranslationCard]
    @Binding var isReviewing: Bool
    @Binding var pendingNewItemCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("RECENT TRANSLATIONS")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                if pendingNewItemCount > 0 {
                    Button("New translations: \(pendingNewItemCount)") {
                        isReviewing = false
                        pendingNewItemCount = 0
                    }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.cyan)
                }
            }

            if items.isEmpty {
                Text("Confirmed translations will appear here.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(items.reversed()) { item in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.translation)
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                    Text(item.source)
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.58))
                                        .textSelection(.enabled)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Color.white.opacity(0.055))
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .id(item.id)
                            }
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { _ in isReviewing = true }
                    )
                    .onChange(of: items) { updatedItems in
                        guard let newest = updatedItems.first else { return }
                        if isReviewing {
                            pendingNewItemCount += 1
                        } else {
                            withAnimation {
                                proxy.scrollTo(newest.id, anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: isReviewing) { reviewing in
                        guard !reviewing, let newest = items.first else { return }
                        withAnimation {
                            proxy.scrollTo(newest.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }
}
