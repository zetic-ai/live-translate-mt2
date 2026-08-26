import Foundation

@main
enum StabilizerSelfTest {
    static func main() {
        var stabilizer = TranscriptStabilizer()
        _ = stabilizer.ingest("hello from the", isFinal: false)
        let revised = stabilizer.ingest("hello from this", isFinal: false)
        precondition(revised.stable == "hello from")
        precondition(revised.newlyStable == "hello from")

        let final = stabilizer.ingest("hello from this device", isFinal: true)
        precondition(final.stable == "hello from this device")
        precondition(final.newlyStable == "this device")

        print("TranscriptStabilizer self-test passed")
    }
}
