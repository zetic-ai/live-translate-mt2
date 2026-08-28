import Foundation
import Speech

struct AppLanguage: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let nativeName: String

    var label: String { nativeName == name ? name : "\(nativeName) · \(name)" }
}

enum SpeechEngine: Hashable {
    case appleSpeech(localeIdentifier: String)

    var shortLabel: String { "Apple Speech" }
}

enum LanguageCatalog {
    static let translationTargets: [AppLanguage] = [
        AppLanguage(id: "ar", name: "Arabic", nativeName: "العربية"), AppLanguage(id: "bn", name: "Bengali", nativeName: "বাংলা"),
        AppLanguage(id: "my", name: "Burmese", nativeName: "မြန်မာ"), AppLanguage(id: "yue", name: "Cantonese", nativeName: "廣東話"),
        AppLanguage(id: "km", name: "Khmer", nativeName: "ខ្មែរ"), AppLanguage(id: "zh", name: "Chinese", nativeName: "中文"),
        AppLanguage(id: "zh-Hant", name: "Traditional Chinese", nativeName: "繁體中文"), AppLanguage(id: "cs", name: "Czech", nativeName: "Čeština"),
        AppLanguage(id: "nl", name: "Dutch", nativeName: "Nederlands"), AppLanguage(id: "en", name: "English", nativeName: "English"),
        AppLanguage(id: "fa", name: "Persian", nativeName: "فارسی"), AppLanguage(id: "tl", name: "Filipino", nativeName: "Filipino"),
        AppLanguage(id: "fr", name: "French", nativeName: "Français"), AppLanguage(id: "de", name: "German", nativeName: "Deutsch"),
        AppLanguage(id: "gu", name: "Gujarati", nativeName: "ગુજરાતી"), AppLanguage(id: "he", name: "Hebrew", nativeName: "עברית"),
        AppLanguage(id: "hi", name: "Hindi", nativeName: "हिन्दी"), AppLanguage(id: "id", name: "Indonesian", nativeName: "Bahasa Indonesia"),
        AppLanguage(id: "it", name: "Italian", nativeName: "Italiano"), AppLanguage(id: "ja", name: "Japanese", nativeName: "日本語"),
        AppLanguage(id: "kk", name: "Kazakh", nativeName: "Қазақша"), AppLanguage(id: "ko", name: "Korean", nativeName: "한국어"),
        AppLanguage(id: "ms", name: "Malay", nativeName: "Bahasa Melayu"), AppLanguage(id: "mr", name: "Marathi", nativeName: "मराठी"),
        AppLanguage(id: "mn", name: "Mongolian", nativeName: "Монгол"), AppLanguage(id: "pl", name: "Polish", nativeName: "Polski"),
        AppLanguage(id: "pt", name: "Portuguese", nativeName: "Português"), AppLanguage(id: "ru", name: "Russian", nativeName: "Русский"),
        AppLanguage(id: "es", name: "Spanish", nativeName: "Español"), AppLanguage(id: "ta", name: "Tamil", nativeName: "தமிழ்"),
        AppLanguage(id: "te", name: "Telugu", nativeName: "తెలుగు"), AppLanguage(id: "th", name: "Thai", nativeName: "ไทย"),
        AppLanguage(id: "bo", name: "Tibetan", nativeName: "བོད་སྐད"), AppLanguage(id: "tr", name: "Turkish", nativeName: "Türkçe"),
        AppLanguage(id: "uk", name: "Ukrainian", nativeName: "Українська"), AppLanguage(id: "ug", name: "Uyghur", nativeName: "ئۇيغۇرچە"),
        AppLanguage(id: "ur", name: "Urdu", nativeName: "اردو"), AppLanguage(id: "vi", name: "Vietnamese", nativeName: "Tiếng Việt")
    ]
}

struct ASRModelProfile: Identifiable, Hashable {
    let language: AppLanguage
    let engine: SpeechEngine

    var id: String { language.id }

    static let bundled = LanguageCatalog.translationTargets.map { language in
        ASRModelProfile(language: language, engine: .appleSpeech(localeIdentifier: language.id))
    }

    static func profile(for language: AppLanguage) -> ASRModelProfile? {
        bundled.first { $0.language.id == language.id }
    }

    static func preferredProfile() -> ASRModelProfile {
        let preferred: [Locale]
        if #available(iOS 26, *) {
            preferred = Locale.preferredLocales
        } else {
            preferred = Locale.preferredLanguages.map(Locale.init(identifier:))
        }
        for locale in preferred {
            if let profile = bundled.first(where: { profile in
                exactMatch(profile.language, locale: locale) && supports(profile.language)
            }) {
                return profile
            }
        }
        return bundled.first { supports($0.language) } ?? bundled[0]
    }

    static func supports(_ language: AppLanguage) -> Bool {
        SFSpeechRecognizer.supportedLocales().contains { exactMatch(language, locale: $0) }
    }

    private static func exactMatch(_ language: AppLanguage, locale: Locale) -> Bool {
        let wanted = Locale(identifier: language.id)
        guard wanted.language.languageCode == locale.language.languageCode else { return false }
        guard let wantedScript = wanted.language.script else { return true }
        return wantedScript == locale.language.script
    }
}
