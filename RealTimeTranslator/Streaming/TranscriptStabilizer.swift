import Foundation

struct TranscriptStabilizer {
    private(set) var committedWords: [String] = []
    private var hypotheses: [[String]] = []
    private let agreementDepth: Int

    init(agreementDepth: Int = 2) {
        self.agreementDepth = max(2, agreementDepth)
    }

    mutating func ingest(_ text: String, isFinal: Bool) -> (display: String, stable: String, newlyStable: String) {
        let words = Self.words(in: text)
        guard !words.isEmpty else {
            return (committedWords.joined(separator: " "), committedWords.joined(separator: " "), "")
        }

        if isFinal {
            let newWords = suffixAfterCommitted(in: words)
            committedWords = words
            hypotheses.removeAll()
            return (
                words.joined(separator: " "),
                words.joined(separator: " "),
                newWords.joined(separator: " ")
            )
        }

        hypotheses.append(words)
        if hypotheses.count > agreementDepth {
            hypotheses.removeFirst(hypotheses.count - agreementDepth)
        }

        var newlyStable: [String] = []
        if hypotheses.count == agreementDepth {
            let prefix = Self.commonPrefix(hypotheses)
            if prefix.count > committedWords.count {
                newlyStable = Array(prefix.dropFirst(committedWords.count))
                committedWords = prefix
            }
        }

        return (
            words.joined(separator: " "),
            committedWords.joined(separator: " "),
            newlyStable.joined(separator: " ")
        )
    }

    mutating func reset(keepingCommitted: Bool = false) {
        hypotheses.removeAll()
        if !keepingCommitted {
            committedWords.removeAll()
        }
    }

    private func suffixAfterCommitted(in words: [String]) -> [String] {
        guard words.starts(with: committedWords) else { return words }
        return Array(words.dropFirst(committedWords.count))
    }

    private static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func commonPrefix(_ values: [[String]]) -> [String] {
        guard let shortest = values.min(by: { $0.count < $1.count }) else { return [] }
        var result: [String] = []
        for index in shortest.indices {
            let candidate = shortest[index]
            guard values.allSatisfy({ $0[index] == candidate }) else { break }
            result.append(candidate)
        }
        return result
    }
}
