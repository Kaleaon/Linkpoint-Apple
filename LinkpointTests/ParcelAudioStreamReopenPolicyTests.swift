import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 756 (iOS), landed session 1536 with
// ParcelAudioStreamReopenPolicy.swift. Mirrors Android StreamMetaTest
// (0e41149a) cases that have an iOS surface; fallback-candidate and
// bitrate cases have no iOS counterpart (no candidate list / bitrate).
final class ParcelAudioStreamReopenPolicyTests: XCTestCase {
    private let playing = ParcelAudioStreamMetadata(
        trackTitle: "Midnight Synth",
        artist: "DJ Luna",
        stationName: "Neon Radio",
        rawStreamTitle: "DJ Luna - Midnight Synth"
    )

    func testReopenSameEndpointDropsTrackKeepsStation() {
        let reopened = playing.droppingTrackForReopen()
        XCTAssertNil(reopened.trackTitle)
        XCTAssertNil(reopened.artist)
        XCTAssertNil(reopened.rawStreamTitle)
        XCTAssertEqual(reopened.stationName, "Neon Radio")
        XCTAssertFalse(reopened.hasTrackInfo)
    }

    func testReopenWithNoStationClearsToEmpty() {
        let noStation = ParcelAudioStreamMetadata(
            trackTitle: "Midnight Synth",
            artist: "DJ Luna",
            rawStreamTitle: "DJ Luna - Midnight Synth"
        )
        XCTAssertEqual(noStation.droppingTrackForReopen(), .empty)
    }

    func testFirstStartEmptyIsNoOp() {
        XCTAssertEqual(
            ParcelAudioStreamMetadata.empty.droppingTrackForReopen(),
            .empty
        )
    }

    func testReopenIsIdempotent() {
        XCTAssertEqual(
            playing.droppingTrackForReopen().droppingTrackForReopen(),
            playing.droppingTrackForReopen()
        )
    }

    // Already-shipped parity, pinned here beside the new policy:
    // empty / whitespace / nil ICY title clears the track, keeps station.
    func testEmptyIcyTitleClearsTrackKeepsStation() {
        for raw in ["", "   ", nil] as [String?] {
            let resolved = ParcelAudioPolicy.resolveStreamMetadata(
                rawStreamTitle: raw,
                stationName: playing.stationName
            )
            XCTAssertNil(resolved.trackTitle)
            XCTAssertNil(resolved.artist)
            XCTAssertEqual(resolved.stationName, "Neon Radio")
        }
    }

    func testIcyTitleTrims() {
        let parsed = ParcelAudioPolicy.parseIcyStreamTitle(
            "  DJ Luna - Midnight Synth  "
        )
        XCTAssertEqual(parsed.artist, "DJ Luna")
        XCTAssertEqual(parsed.trackTitle, "Midnight Synth")
    }
}
