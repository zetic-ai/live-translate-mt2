import Foundation

/// The two private Melange deployments are fixed-shape exported-program wrappers.
/// Keep their deployment-specific dimensions here so the rest of the app remains
/// independent from the exact export. Update these values if the dashboard model
/// signatures differ.
enum MoonshineModelContract {
    static let sampleRate = 16_000
    static let encoderInputSamples = 160_000
    static let encoderFrames = 500
    static let encoderDimension = 768
    static let decoderSequenceLength = 64
    static let bosToken = 1
    static let eosToken = 2
    static let padToken = 0
}
