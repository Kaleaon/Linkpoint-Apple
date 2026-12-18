// Mirror cycle 565 — XCTest mirror of Android PR #573
// (merge 16c066df): layered Robolectric/GMD test suite,
// translated to the iOS policy. Not executed here: no
// Xcode on this VM — UNVERIFIED-ON-APPLE, Appetize owed
// (G-565-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LayeredTestStartupPolicyTests: XCTestCase {
    private typealias Policy = LayeredTestStartupPolicy

    func testThreeLayersWithDistinctRuntimes() {
        XCTAssertEqual(LayeredTestLayer.allCases.count, 3)
        XCTAssertEqual(
            LayeredTestLayer.hostUnit.runtime, .hostProcess
        )
        XCTAssertEqual(
            LayeredTestLayer.simulatorUI.runtime, .simulator
        )
        XCTAssertEqual(
            LayeredTestLayer.deviceNative.runtime,
            .deviceOrAppetize
        )
    }

    func testOnlyDeviceLayerRequiresNativeGraphics() {
        XCTAssertFalse(
            LayeredTestLayer.hostUnit.requiresNativeGraphics
        )
        XCTAssertFalse(
            LayeredTestLayer.simulatorUI.requiresNativeGraphics
        )
        XCTAssertTrue(
            LayeredTestLayer.deviceNative.requiresNativeGraphics
        )
    }

    func testRequiredCheckContextsAreDistinct() {
        let contexts = LayeredTestLayer.allCases.map(
            \.requiredCheckContext
        )
        XCTAssertEqual(Set(contexts).count, 3)
        XCTAssertTrue(contexts.contains(
            "verify / iOS Device Native & Filament Tests"
        ))
    }

    func testPreflightSkipsSimulatorAndDeviceWithoutChanges() {
        XCTAssertEqual(
            Policy.shouldRun(
                layer: .simulatorUI, appOrCoreChanged: false,
                runtimeAvailable: true
            ),
            .skippedNoAppChanges
        )
        XCTAssertEqual(
            Policy.shouldRun(
                layer: .deviceNative, appOrCoreChanged: false,
                runtimeAvailable: true
            ),
            .skippedNoAppChanges
        )
        // Host layer always runs when its runtime exists.
        XCTAssertNil(Policy.shouldRun(
            layer: .hostUnit, appOrCoreChanged: false,
            runtimeAvailable: true
        ))
    }

    func testRuntimeUnavailableSkipDoesNotSatisfyGate() {
        let outcome = Policy.shouldRun(
            layer: .deviceNative, appOrCoreChanged: true,
            runtimeAvailable: false
        )
        XCTAssertEqual(outcome, .skippedRuntimeUnavailable)
        XCTAssertFalse(
            LayeredTestOutcome.skippedRuntimeUnavailable
                .satisfiesRequiredCheck
        )
        XCTAssertTrue(
            LayeredTestOutcome.skippedNoAppChanges
                .satisfiesRequiredCheck
        )
        XCTAssertTrue(
            LayeredTestOutcome.passed.satisfiesRequiredCheck
        )
        XCTAssertFalse(
            LayeredTestOutcome.failed.satisfiesRequiredCheck
        )
    }

    func testStartupOrderAndFailureModes() {
        XCTAssertEqual(
            Policy.StartupStep.allCases,
            [.bugReporterInstall, .flushPendingReportsBlocking,
             .nativeGraphicsInit, .hostConstruction,
             .imageLoaderInstall, .localeSnapshot]
        )
        XCTAssertEqual(
            Policy.failureMode(for: .hostConstruction),
            .captureSyncAndRethrow
        )
        XCTAssertEqual(
            Policy.failureMode(for: .imageLoaderInstall),
            .captureAndContinue
        )
        XCTAssertEqual(
            Policy.failureMode(for: .nativeGraphicsInit),
            .recordStateAndContinue
        )
    }

    func testHostSeamStubsOnlyNativeGraphics() {
        XCTAssertTrue(Policy.seamIsValid(Policy.hostTestSeam))
        XCTAssertEqual(
            Policy.hostTestSeam.stubbedStep, .nativeGraphicsInit
        )
        XCTAssertTrue(Policy.hostTestSeam.stillWired.contains(
            .bugReporterInstall
        ))
        XCTAssertTrue(Policy.hostTestSeam.stillWired.contains(
            .hostConstruction
        ))
        XCTAssertFalse(Policy.hostTestSeam.stillWired.contains(
            .nativeGraphicsInit
        ))
        let bad = Policy.NativeSeamStub(
            stubbedStep: .hostConstruction, reason: "x",
            stillWired: []
        )
        XCTAssertFalse(Policy.seamIsValid(bad))
    }

    func testSecondLifeSlurlRoutesToPendingLogin() {
        XCTAssertEqual(
            Policy.route(urlString: "secondlife://Ahern/128/64/25"),
            .pendingLoginStartLocation("uri:Ahern&128&64&25")
        )
    }

    func testMapsHttpsUrlRoutesToPendingLogin() {
        XCTAssertEqual(
            Policy.route(
                urlString: "https://maps.secondlife.com/secondlife/"
                    + "Morris/200/150/30"
            ),
            .pendingLoginStartLocation("uri:Morris&200&150&30")
        )
    }

    func testMalformedSlurlsAreIgnored() {
        for bad in [
            "secondlife://Ahern/128/64",
            "secondlife://Ahern/x/y/z",
            "secondlife:///128/64/25",
            "secondlife://Ahern/999/64/25",
            "secondlife://Ahern/128/64/-1",
            "https://example.com/secondlife/Ahern/1/2/3",
            "secondlife://A&hern/128/64/25",
            "",
        ] {
            XCTAssertEqual(
                Policy.route(urlString: bad), .ignored, bad
            )
        }
    }

    func testWidgetAndVoiceActionsRoute() {
        XCTAssertEqual(
            Policy.route(action: "presenceWidget.people"),
            .peopleFriends
        )
        XCTAssertEqual(
            Policy.route(action: "voice.openVoiceUI"), .world
        )
        XCTAssertEqual(
            Policy.route(action: "unknown.action"), .ignored
        )
    }

    func testNotificationPromptOnlyWhenNotDetermined() {
        XCTAssertTrue(Policy.shouldPromptForNotifications(
            .notDetermined
        ))
        for status in [
            Policy.NotificationAuthorization.authorized,
            .provisional, .ephemeral, .denied,
        ] {
            XCTAssertFalse(
                Policy.shouldPromptForNotifications(status)
            )
        }
    }

    func testLoginIdentifiersAndHeaderPattern() {
        XCTAssertEqual(Policy.loginIdentifiers, [
            "login_grid_selector",
            "login_name_input",
            "login_password_input",
            "login_password_visibility_button",
            "login_tos_checkbox",
        ])
        XCTAssertEqual(
            Policy.loginHeaderIdentifier(pack: "pipboy"),
            "login_header_pipboy"
        )
        XCTAssertEqual(
            Policy.loginHeaderIdentifier(pack: "Swiss"),
            "login_header_swiss"
        )
        XCTAssertNil(Policy.loginHeaderIdentifier(pack: ""))
        XCTAssertNil(
            Policy.loginHeaderIdentifier(pack: "bad pack!")
        )
    }

    func testMipChainShape() {
        let levels = Policy.mipChainDimensions(
            width: 16, height: 16
        )
        XCTAssertEqual(levels.count, 5)
        XCTAssertEqual(levels.first?.width, 16)
        XCTAssertEqual(levels.last?.width, 1)
        XCTAssertEqual(levels.last?.height, 1)
        XCTAssertEqual(
            Policy.mipChainDimensions(width: 1, height: 1).count,
            1
        )
        XCTAssertTrue(
            Policy.mipChainDimensions(width: 0, height: 16)
                .isEmpty
        )
        // Non-square: each axis clamps at 1 independently.
        let rect = Policy.mipChainDimensions(
            width: 16, height: 4
        )
        XCTAssertEqual(
            rect.map(\.height), [4, 2, 1, 1, 1]
        )
    }

    func testNativeFormatsExcludeEtc2() {
        let raw = Policy.NativeTextureFormat.allCases.map(
            \.rawValue
        )
        XCTAssertTrue(raw.contains("astc4x4"))
        XCTAssertFalse(raw.contains { $0.contains("etc") })
    }

    func testProbeResultIsNotATautology() {
        XCTAssertTrue(Policy.probeSatisfiesSmoke(
            .available, availabilityRequired: true
        ))
        XCTAssertFalse(Policy.probeSatisfiesSmoke(
            .unavailable(reason: "missing"),
            availabilityRequired: true
        ))
        XCTAssertTrue(Policy.probeSatisfiesSmoke(
            .unavailable(reason: "stock build"),
            availabilityRequired: false
        ))
        XCTAssertFalse(Policy.probeSatisfiesSmoke(
            .probeFailed, availabilityRequired: false
        ))
    }

    func testDeclarationChecks() {
        XCTAssertTrue(Policy.declarationIsValid(
            schemes: ["secondlife", "sl", "hop"],
            internalComponentsExported: false
        ))
        XCTAssertFalse(Policy.declarationIsValid(
            schemes: ["secondlife"],
            internalComponentsExported: false
        ))
        XCTAssertFalse(Policy.declarationIsValid(
            schemes: ["secondlife", "sl", "hop"],
            internalComponentsExported: true
        ))
    }

    func testLinkpointAppStartupSeamAndDeepLinkHostFlow() {
        XCTAssertTrue(Policy.seamIsValid(Policy.hostTestSeam))
        XCTAssertEqual(
            Policy.failureMode(for: .nativeGraphicsInit),
            .recordStateAndContinue
        )
        XCTAssertEqual(
            Policy.route(urlString: "secondlife://Ahern/128/128/24"),
            .pendingLoginStartLocation("uri:Ahern&128&128&24")
        )
        XCTAssertEqual(
            Policy.loginHeaderIdentifier(pack: "world_first"),
            "login_header_world_first"
        )
        XCTAssertTrue(Policy.shouldPromptForNotifications(.notDetermined))
        XCTAssertFalse(Policy.shouldPromptForNotifications(.authorized))
    }
}
