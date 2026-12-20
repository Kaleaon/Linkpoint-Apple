// Mirror cycles 777/781 - PiP World Tools placement pins.
// UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PictureInPictureWorldToolsPolicyTests: XCTestCase {
    func testPlacementIsWorldToolsOnly() {
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.placement, .worldTools)
    }

    func testSettingKeyAndDefaultUnchanged() {
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.settingKey,
                       PictureInPicturePolicy.settingKey)
        XCTAssertFalse(PictureInPictureWorldToolsPolicy.defaultEnabled)
    }

    func testLabels() {
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.label(enabled: false), "PiP")
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.label(enabled: true),
                       "PiP \u{00B7} ON")
    }

    func testLabelKeys() {
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.labelKey(enabled: false),
                       "shell.world_tools.pip")
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.labelKey(enabled: true),
                       "shell.world_tools.pip_on")
        XCTAssertNotEqual(PictureInPictureWorldToolsPolicy.labelKey(enabled: false),
                          PictureInPictureWorldToolsPolicy.labelKey(enabled: true))
    }

    func testTapRequestsOppositeOnly() {
        XCTAssertTrue(PictureInPictureWorldToolsPolicy.requestedEnabled(current: false))
        XCTAssertFalse(PictureInPictureWorldToolsPolicy.requestedEnabled(current: true))
    }

    func testAvailabilityPrecedence() {
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.availability(
            deviceSupported: false, hasSampleBufferSource: false
        ),
        .deviceUnsupported)
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.availability(
            deviceSupported: true, hasSampleBufferSource: false
        ),
        .sampleBufferSourceMissing)
        XCTAssertEqual(PictureInPictureWorldToolsPolicy.availability(
            deviceSupported: true, hasSampleBufferSource: true
        ), .available)
    }

    func testEligibilityDelegatesUnchanged() {
        XCTAssertFalse(PictureInPictureWorldToolsPolicy.isEligible(
            connectionState: .connected, activeTab: .world,
            settingEnabled: true, deviceSupported: true,
            hasSampleBufferSource: false
        ))
        XCTAssertTrue(PictureInPictureWorldToolsPolicy.isEligible(
            connectionState: .connected, activeTab: .world,
            settingEnabled: true, deviceSupported: true,
            hasSampleBufferSource: true
        ))
    }

    func testTouchTarget() {
        XCTAssertGreaterThanOrEqual(
            PictureInPictureWorldToolsPolicy.minTouchTargetPt, 44
        )
    }
}
