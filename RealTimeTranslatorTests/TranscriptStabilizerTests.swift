import XCTest
@testable import LiveTranslateHyMT2

final class TranscriptStabilizerTests: XCTestCase {
    func testOnlyCommitsWordsSharedAcrossSuccessiveHypotheses() {
        var stabilizer = TranscriptStabilizer()

        _ = stabilizer.ingest("hello from the", isFinal: false)
        let second = stabilizer.ingest("hello from this", isFinal: false)

        XCTAssertEqual(second.stable, "hello from")
        XCTAssertEqual(second.newlyStable, "hello from")
        XCTAssertEqual(second.display, "hello from this")
    }

    func testFinalFlushesUnstableTail() {
        var stabilizer = TranscriptStabilizer()
        _ = stabilizer.ingest("we are building", isFinal: false)
        _ = stabilizer.ingest("we are building", isFinal: false)

        let final = stabilizer.ingest("we are building locally", isFinal: true)

        XCTAssertEqual(final.stable, "we are building locally")
        XCTAssertEqual(final.newlyStable, "locally")
    }
}
