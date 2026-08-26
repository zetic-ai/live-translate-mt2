import Foundation
@preconcurrency import ZeticMLange

enum MoonshineBackendError: LocalizedError {
    case notReady
    case noEncoderOutput
    case noDecoderOutput
    case invalidLogits

    var errorDescription: String? {
        switch self {
        case .notReady: return "Moonshine is not ready."
        case .noEncoderOutput: return "Moonshine encoder returned no output."
        case .noDecoderOutput: return "Moonshine decoder returned no output."
        case .invalidLogits: return "Moonshine decoder returned an unexpected tensor."
        }
    }
}

final class ZeticMoonshineBackend: @unchecked Sendable {
    private let modelQueue = DispatchQueue(label: "com.zeticai.live-translate.moonshine")
    private var encoder: ZeticMLangeModel?
    private var decoder: ZeticMLangeModel?
    private var tokenizer: MoonshineTokenizer?

    func prepare(
        personalKey: String,
        profile: ASRModelProfile,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let encoderName = profile.encoderName,
              let decoderName = profile.decoderName else {
            throw MoonshineBackendError.notReady
        }
        let tokenizer = try MoonshineTokenizer()
        let encoder = try await ZeticMLangeModel(
            personalKey: personalKey,
            name: encoderName,
            version: profile.version,
            modelMode: .RUN_SPEED,
            onDownload: { onProgress(Double($0) * 0.45) }
        )
        let decoder = try await ZeticMLangeModel(
            personalKey: personalKey,
            name: decoderName,
            version: profile.version,
            modelMode: .RUN_SPEED,
            onDownload: { onProgress(0.45 + (Double($0) * 0.55)) }
        )

        await withCheckedContinuation { continuation in
            modelQueue.async {
                self.encoder = encoder
                self.decoder = decoder
                self.tokenizer = tokenizer
                continuation.resume()
            }
        }
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            modelQueue.async {
                do {
                    continuation.resume(returning: try self.transcribeSync(samples))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func close() {
        modelQueue.async {
            self.encoder?.close()
            self.decoder?.close()
            self.encoder = nil
            self.decoder = nil
            self.tokenizer = nil
        }
    }

    private func transcribeSync(_ samples: [Float]) throws -> String {
        guard let encoder, let decoder, let tokenizer else {
            throw MoonshineBackendError.notReady
        }

        let normalized = Self.fixedWindow(samples)
        let encoderInput = Tensor(
            data: normalized.withUnsafeBufferPointer { Data(buffer: $0) },
            dataType: BuiltinDataType.float32,
            shape: [1, MoonshineModelContract.encoderInputSamples]
        )
        guard let encoded = try encoder.run(inputs: [encoderInput]).first else {
            throw MoonshineBackendError.noEncoderOutput
        }

        var ids = [Int64](repeating: Int64(MoonshineModelContract.padToken),
                          count: MoonshineModelContract.decoderSequenceLength)
        ids[0] = Int64(MoonshineModelContract.bosToken)
        var generated: [Int] = []

        for position in 0..<(MoonshineModelContract.decoderSequenceLength - 1) {
            let outputs = try decoder.run(inputs: [
                Self.int64Tensor(ids, shape: [1, MoonshineModelContract.decoderSequenceLength]),
                encoded
            ])
            guard let logitsTensor = outputs.first else {
                throw MoonshineBackendError.noDecoderOutput
            }
            let logits = Self.floatValues(logitsTensor.data)
            guard logits.count >= MoonshineModelContract.decoderSequenceLength else {
                throw MoonshineBackendError.invalidLogits
            }

            let vocabularySize = logits.count / MoonshineModelContract.decoderSequenceLength
            let start = position * vocabularySize
            let end = min(start + vocabularySize, logits.count)
            guard start < end else { throw MoonshineBackendError.invalidLogits }
            let next = Self.argmax(logits[start..<end])
            if next == MoonshineModelContract.eosToken { break }

            generated.append(next)
            ids[position + 1] = Int64(next)
        }

        return tokenizer.decode(generated)
    }

    private static func fixedWindow(_ samples: [Float]) -> [Float] {
        let count = MoonshineModelContract.encoderInputSamples
        if samples.count >= count {
            return Array(samples.suffix(count))
        }
        return samples + Array(repeating: 0, count: count - samples.count)
    }

    private static func int64Tensor(_ values: [Int64], shape: [Int]) -> Tensor {
        Tensor(
            data: values.withUnsafeBufferPointer { Data(buffer: $0) },
            dataType: BuiltinDataType.int64,
            shape: shape
        )
    }

    private static func floatValues(_ data: Data) -> [Float] {
        data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self))
        }
    }

    private static func argmax(_ values: ArraySlice<Float>) -> Int {
        guard var best = values.indices.first else { return 0 }
        for index in values.indices.dropFirst() where values[index] > values[best] {
            best = index
        }
        return best - values.startIndex
    }
}
