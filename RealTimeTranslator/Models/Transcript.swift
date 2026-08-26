import Foundation

struct TranscriptUpdate: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case partial
        case final
    }

    let text: String
    let stableText: String
    let kind: Kind
    let latencyMs: Double
}
struct TranslationCard: Identifiable, Equatable {
    let id = UUID()
    let source: String
    let translation: String
    let createdAt = Date()
}

enum LiveState: Equatable {
    case setup
    case loading(Double)
    case ready
    case listening
    case translating
    case paused
    case failed(String)

    var label: String {
        switch self {
        case .setup: return "Setup needed"
        case .loading(let progress): return "Loading \(Int(progress * 100))%"
        case .ready: return "Ready"
        case .listening: return "Listening"
        case .translating: return "Translating"
        case .paused: return "Paused"
        case .failed: return "Needs attention"
        }
    }
}
