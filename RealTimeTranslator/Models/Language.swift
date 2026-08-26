import Foundation

struct AppLanguage: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let nativeName: String

    var label: String {
        nativeName == name ? name : "\(nativeName) · \(name)"
    }
}

enum SpeechEngine: Hashable {
    case moonshineStreaming
    case appleOnDevice(localeIdentifier: String)

    var shortLabel: String {
        switch self {
        case .moonshineStreaming:
            return "Moonshine · streaming"
        case .appleOnDevice:
            return "Apple · on-device"
        }
    }
}

enum LanguageCatalog {
    static let english = AppLanguage(id: "en", name: "English", nativeName: "English")

    static let translationTargets: [AppLanguage] = [
        AppLanguage(id: "ar", name: "Arabic", nativeName: "العربية"),
        AppLanguage(id: "zh", name: "Chinese", nativeName: "中文"),
        AppLanguage(id: "en", name: "English", nativeName: "English"),
        AppLanguage(id: "fr", name: "French", nativeName: "Français"),
        AppLanguage(id: "de", name: "German", nativeName: "Deutsch"),
        AppLanguage(id: "hi", name: "Hindi", nativeName: "हिन्दी"),
        AppLanguage(id: "id", name: "Indonesian", nativeName: "Bahasa Indonesia"),
        AppLanguage(id: "it", name: "Italian", nativeName: "Italiano"),
        AppLanguage(id: "ja", name: "Japanese", nativeName: "日本語"),
        AppLanguage(id: "ko", name: "Korean", nativeName: "한국어"),
        AppLanguage(id: "pt", name: "Portuguese", nativeName: "Português"),
        AppLanguage(id: "es", name: "Spanish", nativeName: "Español"),
        AppLanguage(id: "uk", name: "Ukrainian", nativeName: "Українська"),
        AppLanguage(id: "vi", name: "Vietnamese", nativeName: "Tiếng Việt")
    ]
}

struct ASRModelProfile: Identifiable, Hashable {
    let id: String
    let language: AppLanguage
    let engine: SpeechEngine
    let encoderName: String?
    let decoderName: String?
    let version: Int?

    static let bundled: [ASRModelProfile] = [
        ASRModelProfile(
            id: "moonshine-streaming-en",
            language: LanguageCatalog.english,
            engine: .moonshineStreaming,
            encoderName: "realtonypark/Moonshine-Streaming-ASR-Encoder",
            decoderName: "realtonypark/Moonshine-Streaming-ASR-Decoder",
            version: nil
        ),
        apple(id: "es", name: "Spanish", nativeName: "Español", locale: "es-ES"),
        apple(id: "fr", name: "French", nativeName: "Français", locale: "fr-FR"),
        apple(id: "pt", name: "Portuguese", nativeName: "Português", locale: "pt-BR"),
        apple(id: "de", name: "German", nativeName: "Deutsch", locale: "de-DE"),
        apple(id: "it", name: "Italian", nativeName: "Italiano", locale: "it-IT"),
        apple(id: "ko", name: "Korean", nativeName: "한국어", locale: "ko-KR"),
        apple(id: "ja", name: "Japanese", nativeName: "日本語", locale: "ja-JP"),
        apple(id: "zh", name: "Chinese", nativeName: "中文", locale: "zh-CN")
    ]

    static func profile(for language: AppLanguage) -> ASRModelProfile? {
        bundled.first { $0.language.id == language.id }
    }

    private static func apple(
        id: String,
        name: String,
        nativeName: String,
        locale: String
    ) -> ASRModelProfile {
        ASRModelProfile(
            id: "apple-\(id)",
            language: AppLanguage(id: id, name: name, nativeName: nativeName),
            engine: .appleOnDevice(localeIdentifier: locale),
            encoderName: nil,
            decoderName: nil,
            version: nil
        )
    }
}
