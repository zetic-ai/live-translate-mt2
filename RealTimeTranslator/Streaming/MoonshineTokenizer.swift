import Foundation

enum MoonshineTokenizerError: LocalizedError {
    case missingResource
    case invalidResource

    var errorDescription: String? {
        switch self {
        case .missingResource: return "Moonshine tokenizer.json is missing from the app bundle."
        case .invalidResource: return "Moonshine tokenizer.json could not be read."
        }
    }
}

struct MoonshineTokenizer {
    private let piecesById: [Int: String]
    private let specialIds: Set<Int>

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "tokenizer", withExtension: "json") else {
            throw MoonshineTokenizerError.missingResource
        }
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let model = root["model"] as? [String: Any] else {
            throw MoonshineTokenizerError.invalidResource
        }

        var pieces: [Int: String] = [:]
        if let vocabulary = model["vocab"] as? [String: Int] {
            for (piece, id) in vocabulary {
                pieces[id] = piece
            }
        } else if let vocabulary = model["vocab"] as? [[Any]] {
            for (index, entry) in vocabulary.enumerated() {
                if let piece = entry.first as? String {
                    pieces[index] = piece
                }
            }
        } else {
            throw MoonshineTokenizerError.invalidResource
        }

        var special = Set([0, 1, 2])
        if let added = root["added_tokens"] as? [[String: Any]] {
            for token in added where token["special"] as? Bool == true {
                if let id = token["id"] as? Int, let content = token["content"] as? String {
                    special.insert(id)
                    pieces[id] = content
                }
            }
        }
        piecesById = pieces
        specialIds = special
    }

    func decode(_ ids: [Int]) -> String {
        var output = ""
        var byteBuffer: [UInt8] = []

        func flushBytes() -> String {
            guard !byteBuffer.isEmpty else { return "" }
            defer { byteBuffer.removeAll(keepingCapacity: true) }
            return String(decoding: byteBuffer, as: UTF8.self)
        }

        for id in ids where !specialIds.contains(id) {
            guard let piece = piecesById[id] else { continue }
            if piece.hasPrefix("<0x"), piece.hasSuffix(">"),
               let value = UInt8(piece.dropFirst(3).dropLast(), radix: 16) {
                byteBuffer.append(value)
                continue
            }
            output += flushBytes()
            output += piece.replacingOccurrences(of: "▁", with: " ")
        }
        output += flushBytes()
        return output
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
