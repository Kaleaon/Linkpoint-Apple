import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 183 — Android commit `76a562ab` ("feat(update):
/// signer-match gate before install (TeleFlip parity)",
/// `UpdateSignerTest.kt`, 7 tests): the signer-match comparison
/// in iOS parameters.
///
/// Android's `UpdateSignerTest` pins the pure comparison
/// (`UpdateSigner.signaturesMatch`): SHA-256 known vectors, an
/// identical signer matching, a different signer not matching,
/// order-insensitive multi-signer matching, subset/superset never
/// matching, an empty side never matching, duplicates collapsing
/// to the same set. All seven are mirrored here against
/// `SignerGate`, with the same seeds and the same vectors —
/// including the two fixed public SHA-256 vectors (empty input and
/// "abc").
///
/// The eighth test is iOS-only: it pins the platform-equivalent
/// guard — there is no in-app self-install path today, so there is
/// no install step a gate could sit in front of. iOS enforces the
/// signer at install in the OS (App Store / TestFlight / Appetize);
/// the shell's update flow is a version check + an "Open App
/// Store" hand-off with no download and no install (cycle 76,
/// docs/SELF-UPDATE-IOS.md). The pin is a spec lock: any future
/// downloaded-code path must flip `SignerGate.selfInstallPathExists`
/// AND route the download through `signaturesMatch` before install.
final class SignerGateTests: XCTestCase {
    private func sig(_ seed: String) -> Data { Data(seed.utf8) }

    // ---- sha256Hex ------------------------------------------------------

    func testSha256HexIsTheKnownDigestOfTheInput() {
        // SHA-256 of the empty input and of "abc" are fixed public vectors.
        XCTAssertEqual(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            SignerGate.sha256Hex(Data())
        )
        XCTAssertEqual(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            SignerGate.sha256Hex(sig("abc"))
        )
    }

    // ---- signaturesMatch --------------------------------------------------

    func testIdenticalSignerMatches() {
        XCTAssertTrue(
            SignerGate.signaturesMatch(
                installed: [sig("linkpoint-key")],
                candidate: [sig("linkpoint-key")]
            )
        )
    }

    func testDifferentSignerDoesNotMatch() {
        XCTAssertFalse(
            SignerGate.signaturesMatch(
                installed: [sig("linkpoint-key")],
                candidate: [sig("someone-elses-key")]
            )
        )
    }

    func testMatchIsOrderInsensitiveAcrossMultipleSigners() {
        XCTAssertTrue(
            SignerGate.signaturesMatch(
                installed: [sig("key-a"), sig("key-b")],
                candidate: [sig("key-b"), sig("key-a")]
            )
        )
    }

    func testASubsetOrSupersetOfSignersDoesNotMatch() {
        XCTAssertFalse(
            SignerGate.signaturesMatch(
                installed: [sig("key-a")],
                candidate: [sig("key-a"), sig("key-b")]
            )
        )
        XCTAssertFalse(
            SignerGate.signaturesMatch(
                installed: [sig("key-a"), sig("key-b")],
                candidate: [sig("key-a")]
            )
        )
    }

    func testAnEmptySideNeverMatches() {
        XCTAssertFalse(SignerGate.signaturesMatch(installed: [], candidate: [sig("key-a")]))
        XCTAssertFalse(SignerGate.signaturesMatch(installed: [sig("key-a")], candidate: []))
        XCTAssertFalse(SignerGate.signaturesMatch(installed: [], candidate: []))
    }

    func testDuplicateCertificatesCollapseToTheSameSet() {
        XCTAssertTrue(
            SignerGate.signaturesMatch(
                installed: [sig("key-a"), sig("key-a")],
                candidate: [sig("key-a")]
            )
        )
    }

    // ---- iOS guard: no self-install path exists today --------------------

    func testNoSelfInstallPathExistsToday() {
        // iOS installs come only from the App Store / TestFlight /
        // Appetize, where the OS verifies the signer at install.
        // The shell has no download-install flow (cycle 76): the
        // update controller's only hand-off is openAppStore(), and
        // AppUpdateState has no Downloading / install state. If a
        // future downloaded-code path appears, this pin must flip
        // WITH the gate wired through signaturesMatch first.
        XCTAssertFalse(SignerGate.selfInstallPathExists)
    }
}

// Session 1879: ask before installing (Android
// f64ce4e9). A found update waits in `.available`
// (the iOS ReadyToInstall analogue); only an
// explicit install tap may open the App Store
// hand-off. Checks never confirm an install.
final class Session1879AskBeforeInstallTests: XCTestCase {
    private var available: AppUpdateState {
        .available(
            release: AppStoreRelease(
                version: "2.0.1",
                name: "Linkpoint",
                appStoreURL: URL(
                    string: "https://apps.apple.com/app/id1")!
            ),
            currentVersion: "2.0.0"
        )
    }

    func testAvailableWaitsForExplicitInstallTap() {
        XCTAssertFalse(
            AppUpdateController.mayOpenAppStore(
                state: available,
                userConfirmedInstall: false))
        XCTAssertTrue(
            AppUpdateController.mayOpenAppStore(
                state: available,
                userConfirmedInstall: true))
    }

    func testNoOtherStateOpensEvenWhenConfirmed() {
        for state in [AppUpdateState.idle, .checking,
                      .upToDate(version: "2.0.0"),
                      .failed(message: "x", release: nil)] {
            XCTAssertFalse(
                AppUpdateController.mayOpenAppStore(
                    state: state,
                    userConfirmedInstall: true))
            XCTAssertFalse(
                AppUpdateController.mayOpenAppStore(
                    state: state,
                    userConfirmedInstall: false))
        }
    }
}
