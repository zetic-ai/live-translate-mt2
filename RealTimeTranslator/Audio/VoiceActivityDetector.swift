import Foundation

struct VoiceActivityEvent: Sendable {
    enum Kind: Sendable {
        case audio
        case speechStarted
        case speechEnded
    }

    let kind: Kind
    let samples: [Float]
    let level: Float
}
struct VoiceActivityDetector {
    private var noiseFloor: Float = 0.004
    private var voicedFrames = 0
    private var quietFrames = 0
    private(set) var isSpeaking = false

    private let startFrames = 3       // 60 ms
    private let endFrames = 35        // 700 ms
    private let absoluteThreshold: Float = 0.012

    mutating func process(samples: [Float]) -> VoiceActivityEvent {
        let rms = Self.rms(samples)
        let threshold = max(absoluteThreshold, noiseFloor * 2.8)
        let voiced = rms > threshold

        if !isSpeaking && !voiced {
            noiseFloor = (noiseFloor * 0.97) + (rms * 0.03)
        }

        if voiced {
            voicedFrames += 1
            quietFrames = 0
        } else {
            quietFrames += 1
            voicedFrames = 0
        }

        if !isSpeaking && voicedFrames >= startFrames {
            isSpeaking = true
            return VoiceActivityEvent(kind: .speechStarted, samples: samples, level: rms)
        }

        if isSpeaking && quietFrames >= endFrames {
            isSpeaking = false
            quietFrames = 0
            return VoiceActivityEvent(kind: .speechEnded, samples: samples, level: rms)
        }

        return VoiceActivityEvent(kind: .audio, samples: samples, level: rms)
    }

    mutating func reset() {
        voicedFrames = 0
        quietFrames = 0
        isSpeaking = false
    }

    private static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let energy = samples.reduce(Float.zero) { $0 + ($1 * $1) }
        return sqrt(energy / Float(samples.count))
    }
}
