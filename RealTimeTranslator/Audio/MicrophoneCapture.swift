@preconcurrency import AVFoundation
import Foundation

enum MicrophoneCaptureError: LocalizedError {
    case permissionDenied
    case unavailable
    case formatConversion

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access is required. Enable it in Settings."
        case .unavailable:
            return "The microphone is unavailable."
        case .formatConversion:
            return "The microphone audio format could not be converted."
        }
    }
}
final class MicrophoneCapture: @unchecked Sendable {
    static let sampleRate = 16_000.0
    static let frameSamples = 320

    private let audioEngine = AVAudioEngine()
    private let processingQueue = DispatchQueue(label: "com.zeticai.live-translate.audio")
    private var converter: AVAudioConverter?
    private var accumulator: [Float] = []
    private var running = false

    func start(onFrame: @escaping @Sendable ([Float]) -> Void) async throws {
        guard await requestPermission() else {
            throw MicrophoneCaptureError.permissionDenied
        }

        try processingQueue.sync {
            guard !running else { return }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.duckOthers, .allowBluetoothHFP, .defaultToSpeaker]
            )
            try session.setPreferredSampleRate(Self.sampleRate)
            try session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let input = audioEngine.inputNode
            let sourceFormat = input.outputFormat(forBus: 0)
            guard sourceFormat.sampleRate > 0,
                  let targetFormat = AVAudioFormat(
                    commonFormat: .pcmFormatFloat32,
                    sampleRate: Self.sampleRate,
                    channels: 1,
                    interleaved: false
                  ),
                  let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
                throw MicrophoneCaptureError.unavailable
            }

            self.converter = converter
            accumulator.removeAll(keepingCapacity: true)

            input.installTap(onBus: 0, bufferSize: 1024, format: sourceFormat) { [weak self] buffer, _ in
                self?.processingQueue.async {
                    self?.consume(buffer, targetFormat: targetFormat, onFrame: onFrame)
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            running = true
        }
    }

    func stop() {
        processingQueue.sync {
            guard running else { return }
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
            converter = nil
            accumulator.removeAll(keepingCapacity: false)
            running = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func consume(
        _ source: AVAudioPCMBuffer,
        targetFormat: AVAudioFormat,
        onFrame: @escaping @Sendable ([Float]) -> Void
    ) {
        guard let converter else { return }
        let ratio = targetFormat.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * ratio)) + 1
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var supplied = false
        var conversionError: NSError?
        converter.convert(to: converted, error: &conversionError) { _, status in
            guard !supplied else {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return source
        }

        guard conversionError == nil,
              let channel = converted.floatChannelData?.pointee,
              converted.frameLength > 0 else { return }

        accumulator.append(contentsOf: UnsafeBufferPointer(
            start: channel,
            count: Int(converted.frameLength)
        ))

        while accumulator.count >= Self.frameSamples {
            let frame = Array(accumulator.prefix(Self.frameSamples))
            accumulator.removeFirst(Self.frameSamples)
            onFrame(frame)
        }
    }

    private func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
