import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 521 vectors for Android PR #346 (forward
/// rebind dialog window input to WorldInputController, iOS
/// sheet/responder translation). UNVERIFIED-ON-APPLE until
/// Appetize/Xcode.
final class RebindDialogInputForwardingPolicyTests: XCTestCase {
    typealias P = RebindDialogInputForwardingPolicy

    func testKeyboardForwardsToCaptureInSheet() {
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard),
            .forwardToCapture
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, phase: .repeatDown),
            .swallow
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, phase: .up),
            .swallow
        )
    }

    func testEscapeCancelsOnlyOnFirstKeyDown() {
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, keyClass: .escape),
            .cancelCapture
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, keyClass: .escape,
                    phase: .repeatDown),
            .delegateToSystem
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, keyClass: .escape, phase: .up),
            .delegateToSystem
        )
    }

    func testTabAndModifierOnlyDelegate() {
        for keyClass in [P.KeyClass.tab, .modifierOnly] {
            XCTAssertEqual(
                P.route(presentation: .captureSheet, captureActive: true,
                        source: .keyboard, keyClass: keyClass),
                .delegateToSystem
            )
        }
    }

    func testActivationKeyDelegatesOnlyWhenButtonFocused() {
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, keyClass: .dialogActivation,
                    dialogButtonFocused: true),
            .delegateToSystem
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, keyClass: .dialogActivation,
                    dialogButtonFocused: false),
            .forwardToCapture
        )
    }

    func testGamepadButtonForwardsRegardlessOfButtonFocus() {
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .gamepadButton, dialogButtonFocused: true),
            .forwardToCapture
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .gamepadButton, phase: .up),
            .swallow
        )
    }

    func testGamepadAxesNeverCaptureOrDriveWorld() {
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .gamepadAxis),
            .swallow
        )
    }

    func testConflictAlertOwnsInput() {
        XCTAssertEqual(
            P.route(presentation: .conflictAlert, captureActive: true,
                    source: .keyboard, keyClass: .dialogActivation,
                    dialogButtonFocused: true),
            .delegateToSystem
        )
        XCTAssertEqual(
            P.route(presentation: .conflictAlert, captureActive: true,
                    source: .gamepadButton),
            .swallow
        )
        XCTAssertEqual(
            P.route(presentation: .otherModal, captureActive: true,
                    source: .keyboard),
            .delegateToSystem
        )
    }

    func testNoCaptureDelegatesAndInactiveIgnores() {
        XCTAssertEqual(
            P.route(presentation: .world, captureActive: false,
                    source: .keyboard),
            .delegateToSystem
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .keyboard, appActive: false),
            .ignoreInactive
        )
        XCTAssertEqual(
            P.route(presentation: .captureSheet, captureActive: true,
                    source: .gamepadButton, appActive: false),
            .ignoreInactive
        )
    }

    func testHostRequirements() {
        XCTAssertTrue(P.needsKeyboardCaptureHost(presentation: .captureSheet))
        XCTAssertFalse(P.needsKeyboardCaptureHost(presentation: .conflictAlert))
        XCTAssertFalse(P.needsKeyboardCaptureHost(presentation: .world))
        for presentation in [P.Presentation.world, .captureSheet,
                             .conflictAlert, .otherModal] {
            XCTAssertFalse(
                P.needsGamepadForwardingHost(presentation: presentation)
            )
        }
        XCTAssertTrue(P.shouldInstall(presentation: .captureSheet))
        XCTAssertFalse(P.shouldInstall(presentation: .conflictAlert))
        XCTAssertFalse(
            P.shouldInstall(presentation: .captureSheet, appActive: false)
        )
    }

    func testRestoreIdentityGuard() {
        XCTAssertTrue(
            P.shouldClearListenerOnRestore(currentOwner: 7, restoringOwner: 7)
        )
        // Stale sheet disappearing after a newer capture began
        // must not clear the new listener.
        XCTAssertFalse(
            P.shouldClearListenerOnRestore(currentOwner: 8, restoringOwner: 7)
        )
        XCTAssertFalse(
            P.shouldClearListenerOnRestore(currentOwner: nil, restoringOwner: 7)
        )
    }

    func testFirstResponderOwnership() {
        XCTAssertTrue(
            P.shouldBecomeFirstResponder(
                event: .sheetAppeared, isFirstResponder: false,
                dialogButtonFocused: false, captureActive: true
            )
        )
        // SwiftUI update must not steal focus from a
        // Tab-focused dialog button.
        XCTAssertFalse(
            P.shouldBecomeFirstResponder(
                event: .swiftUIUpdate, isFirstResponder: false,
                dialogButtonFocused: true, captureActive: true
            )
        )
        XCTAssertTrue(
            P.shouldBecomeFirstResponder(
                event: .swiftUIUpdate, isFirstResponder: false,
                dialogButtonFocused: false, captureActive: true
            )
        )
        XCTAssertFalse(
            P.shouldBecomeFirstResponder(
                event: .sheetAppeared, isFirstResponder: true,
                dialogButtonFocused: false, captureActive: true
            )
        )
        XCTAssertFalse(
            P.shouldBecomeFirstResponder(
                event: .sheetAppeared, isFirstResponder: false,
                dialogButtonFocused: false, captureActive: false
            )
        )
    }

    func testResignOnDisappearOnlyForOwner() {
        XCTAssertTrue(
            P.shouldResignOnDisappear(
                currentOwner: 7, disappearingOwner: 7,
                isFirstResponder: true
            )
        )
        XCTAssertFalse(
            P.shouldResignOnDisappear(
                currentOwner: 8, disappearingOwner: 7,
                isFirstResponder: true
            )
        )
        XCTAssertFalse(
            P.shouldResignOnDisappear(
                currentOwner: 7, disappearingOwner: 7,
                isFirstResponder: false
            )
        )
    }
}
