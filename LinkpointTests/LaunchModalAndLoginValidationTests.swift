import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LaunchModalAndLoginValidationTests: XCTestCase {
    // MARK: - LoginFormValidator

    func testLoginFormValidatorAllowsValidCredentialsAndAcceptedTos() {
        let input = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(input))
        XCTAssertNil(LoginFormValidator.blockingReason(for: input))
    }

    func testLoginFormValidatorBlocksWorkingEmptyCredentialsAndUnacceptedTos() {
        let workingInput = LoginFormValidator.Input(
            isWorking: true,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(workingInput))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: workingInput), .working)

        let blankNameInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "   \n\t ",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(blankNameInput))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: blankNameInput), .emptyAvatarName)

        let emptyPasswordInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(emptyPasswordInput))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: emptyPasswordInput), .emptyPassword)

        let unacceptedTosInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: false,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(unacceptedTosInput))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: unacceptedTosInput), .tosNotAccepted)
    }

    func testLoginFormValidatorEnforcesCustomSlurlValidation() {
        let invalidCustomStart = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "not://valid/slurl",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(invalidCustomStart))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: invalidCustomStart), .invalidCustomStart)

        let emptyCustomStart = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "",
            selectedDestination: nil
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(emptyCustomStart))

        let parsedDest = SlurlParser.parse("Ahern/128/128/30")
        XCTAssertNotNil(parsedDest)
        let validCustomStart = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "Ahern/128/128/30",
            selectedDestination: parsedDest
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(validCustomStart))

        // Leaving custom start mode with leftover text does not block login.
        let nonCustomWithLeftoverText = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "not://valid/slurl",
            selectedDestination: nil
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(nonCustomWithLeftoverText))
    }

    func testLoginFormValidatorBlocksUnrecognizedAndMismatchedCustomStartGridHosts() {
        let unknownDest = SlurlParser.parse("hop://unknown.opensim.example:8002/Plaza/128/128/25")
        XCTAssertNotNil(unknownDest)

        // 1. Unrecognized hop:// host blocks login even when credentials and ToS are valid.
        let unrecognizedInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "hop://unknown.opensim.example:8002/Plaza/128/128/25",
            selectedDestination: unknownDest,
            gridKey: "agni",
            gridOrigin: .builtIn
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(unrecognizedInput))
        XCTAssertEqual(
            LoginFormValidator.blockingReason(for: unrecognizedInput),
            .unrecognizedCustomStartGrid(host: "unknown.opensim.example:8002")
        )
        XCTAssertTrue(
            LoginGatingPolicy.disabledReason(for: unrecognizedInput)?.contains("unknown.opensim.example:8002") == true
        )

        // 2. Recognized built-in hop:// host mismatched against active grid blocks login.
        let osgridDest = SlurlParser.parse("hop://grid.osgrid.org:8002/Wright%20Plaza/128/128/24")
        XCTAssertNotNil(osgridDest)
        let mismatchedBuiltIn = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "hop://grid.osgrid.org:8002/Wright%20Plaza/128/128/24",
            selectedDestination: osgridDest,
            gridKey: "agni",
            gridOrigin: .builtIn
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(mismatchedBuiltIn))
        XCTAssertEqual(
            LoginFormValidator.blockingReason(for: mismatchedBuiltIn),
            .mismatchedCustomStartGrid(host: "grid.osgrid.org:8002")
        )
        XCTAssertTrue(
            LoginGatingPolicy.disabledReason(for: mismatchedBuiltIn)?.contains("grid.osgrid.org:8002") == true
        )

        // 3. Once the matching custom grid is saved and selected, login unblocks.
        let savedGrid = CustomGridRecord(
            key: "custom:new-opensim",
            label: "New OpenSim",
            loginUrl: "https://unknown.opensim.example:8002/"
        )
        let resolvedCustomInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "hop://unknown.opensim.example:8002/Plaza/128/128/25",
            selectedDestination: unknownDest,
            gridKey: savedGrid.key,
            gridOrigin: .custom,
            customGrids: [savedGrid]
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(resolvedCustomInput))
        XCTAssertNil(LoginFormValidator.blockingReason(for: resolvedCustomInput))
        XCTAssertNil(LoginGatingPolicy.disabledReason(for: resolvedCustomInput))

        // 4. Leaving custom start mode clears any unrecognized-host blocker.
        let switchedToHome = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "hop://unknown.opensim.example:8002/Plaza/128/128/25",
            selectedDestination: unknownDest,
            gridKey: "agni",
            gridOrigin: .builtIn
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(switchedToHome))
    }

    func testLoginFormValidatorEnforcesMfaTokenWhenNeedsMfa() {
        let emptyMfa = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            needsMfa: true,
            mfaInput: ""
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(emptyMfa))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: emptyMfa), .emptyMfaToken)

        let whitespaceAndUnicodeDashOnly = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            needsMfa: true,
            mfaInput: " \u{00A0}-\u{2014}\u{2212} "
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(whitespaceAndUnicodeDashOnly))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: whitespaceAndUnicodeDashOnly), .emptyMfaToken)

        let validRecoveryCode = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            needsMfa: true,
            mfaInput: "AB12-CD34 EF56"
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(validRecoveryCode))
        XCTAssertNil(LoginFormValidator.blockingReason(for: validRecoveryCode))

        let nonMfaEmptyToken = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Test Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            needsMfa: false,
            mfaInput: ""
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(nonMfaEmptyToken))
        XCTAssertNil(LoginFormValidator.blockingReason(for: nonMfaEmptyToken))
    }

    // MARK: - LaunchModalCoordinator

    @MainActor
    func testLaunchModalCoordinatorSerializesAndAdvancesInPriorityOrder() {
        let coordinator = LaunchModalCoordinator()
        let release = AppStoreRelease(
            version: "2.2.0",
            name: "Linkpoint Viewer",
            appStoreURL: URL(string: "https://apps.apple.com/app/id123456789")!
        )
        let crash = BugReport(
            id: "crash-1",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.1.0",
            kind: .crash,
            title: "SIGSEGV in renderer"
        )

        // When an update alert is active, a crash prompt queues behind it.
        coordinator.enqueue(.updateAvailable(release: release, currentVersion: "2.1.0"))
        coordinator.enqueue(.crashReport(crash))

        XCTAssertEqual(coordinator.activeUpdateAvailable?.release, release)
        XCTAssertNil(coordinator.activeCrashReport)
        XCTAssertEqual(coordinator.queuedModals, [.crashReport(crash)])

        // Dismissing the update alert promotes the queued crash report.
        coordinator.dismissActive()
        XCTAssertNil(coordinator.activeUpdateAvailable)
        XCTAssertEqual(coordinator.activeCrashReport, crash)
        XCTAssertTrue(coordinator.queuedModals.isEmpty)

        // Dismissing the crash report leaves no active modals.
        coordinator.dismissActive()
        XCTAssertNil(coordinator.activeModal)
    }

    @MainActor
    func testLaunchModalCoordinatorDoesNotInterruptActiveCrashSheetAndSortsQueuedByPriority() {
        let coordinator = LaunchModalCoordinator()
        let crash1 = BugReport(
            id: "crash-1",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.1.0",
            kind: .crash,
            title: "First crash"
        )
        let crash2 = BugReport(
            id: "crash-2",
            epochMs: 1_700_000_001_000,
            platform: "ios",
            appVersion: "2.1.0",
            kind: .crash,
            title: "Second crash"
        )
        let release = AppStoreRelease(
            version: "2.2.0",
            name: "Linkpoint Viewer",
            appStoreURL: URL(string: "https://apps.apple.com/app/id123456789")!
        )

        // Crash sheet opens first.
        coordinator.enqueue(.crashReport(crash1))
        XCTAssertEqual(coordinator.activeCrashReport, crash1)

        // Second crash and an update alert arrive while crash1 is still open.
        coordinator.enqueue(.crashReport(crash2))
        coordinator.enqueue(.updateAvailable(release: release, currentVersion: "2.1.0"))

        // Active modal is NOT interrupted; queue is sorted with updateAvailable ahead of crash2.
        XCTAssertEqual(coordinator.activeCrashReport, crash1)
        XCTAssertEqual(
            coordinator.queuedModals,
            [.updateAvailable(release: release, currentVersion: "2.1.0"), .crashReport(crash2)]
        )

        // Re-enqueuing duplicates does not add duplicate entries.
        coordinator.enqueue(.crashReport(crash1))
        coordinator.enqueue(.updateAvailable(release: release, currentVersion: "2.1.0"))
        XCTAssertEqual(coordinator.queuedModals.count, 2)

        // Dismissing crash1 promotes updateAvailable first, then crash2.
        coordinator.dismiss(.crashReport(crash1))
        XCTAssertEqual(coordinator.activeUpdateAvailable?.release, release)

        coordinator.cancelAll { modal in
            if case .updateAvailable = modal { return true }
            return false
        }
        XCTAssertEqual(coordinator.activeCrashReport, crash2)
    }

    // MARK: - GitHubBugReportBuilder explicit deviceDescription

    func testGitHubBugReportBuilderUsesExplicitDeviceDescription() {
        let report = BugReport(
            id: "crash-bg",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.1.0",
            kind: .crash,
            title: "Test crash",
            detail: "frame 0"
        )
        let payload = GitHubBugReportBuilder.build(
            report: report,
            additionalNotes: "typing notes",
            fullMarkdown: "# Report",
            deviceDescription: "iPhone (iOS 18.0)"
        )
        XCTAssertTrue(payload.body.contains("- **Device:** iPhone (iOS 18.0)"))
        XCTAssertTrue(payload.body.contains("typing notes"))
    }

    @MainActor
    func testLaunchModalCoordinatorTracksExternalOverlayState() {
        let coordinator = LaunchModalCoordinator()
        XCTAssertFalse(coordinator.isExternalOverlayOpen)

        coordinator.setExternalOverlayOpen(true)
        XCTAssertTrue(coordinator.isExternalOverlayOpen)

        // Idempotent repeat does not break state.
        coordinator.setExternalOverlayOpen(true)
        XCTAssertTrue(coordinator.isExternalOverlayOpen)

        coordinator.setExternalOverlayOpen(false)
        XCTAssertFalse(coordinator.isExternalOverlayOpen)
    }

    @MainActor
    func testLaunchModalCoordinatorPlacesFirstRunWelcomeBelowUpdateAndCrashPriority() {
        let coordinator = LaunchModalCoordinator()
        let release = AppStoreRelease(
            version: "2.2.0",
            name: "Linkpoint Viewer",
            appStoreURL: URL(string: "https://apps.apple.com/app/id123456789")!
        )
        let crash = BugReport(
            id: "crash-welcome-priority",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.1.0",
            kind: .crash,
            title: "Crash before welcome"
        )

        XCTAssertGreaterThan(LaunchModal.firstRunWelcome.priority, LaunchModal.crashReport(crash).priority)
        XCTAssertGreaterThan(LaunchModal.crashReport(crash).priority, LaunchModal.updateFailed(message: "err").priority)
        XCTAssertGreaterThan(LaunchModal.updateFailed(message: "err").priority, LaunchModal.updateAvailable(release: release, currentVersion: "2.1.0").priority)

        // Update alert opens first; crash and welcome queue behind it in priority order.
        coordinator.enqueue(.updateAvailable(release: release, currentVersion: "2.1.0"))
        coordinator.enqueue(.firstRunWelcome)
        coordinator.enqueue(.crashReport(crash))
        coordinator.enqueue(.firstRunWelcome) // duplicate ignored

        XCTAssertFalse(coordinator.isFirstRunWelcomeActive)
        XCTAssertEqual(coordinator.queuedModals, [.crashReport(crash), .firstRunWelcome])

        coordinator.dismissActive()
        XCTAssertEqual(coordinator.activeCrashReport, crash)
        XCTAssertFalse(coordinator.isFirstRunWelcomeActive)

        coordinator.dismissActive()
        XCTAssertTrue(coordinator.isFirstRunWelcomeActive)
        XCTAssertTrue(coordinator.queuedModals.isEmpty)

        coordinator.dismissActive()
        XCTAssertFalse(coordinator.isFirstRunWelcomeActive)
        XCTAssertNil(coordinator.activeModal)
    }

    func testCollectorConfigurationRequiresValidEndpointAndNonEmptyKey() {
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(endpoint: "", authKey: ""))
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(endpoint: "https://collector.example/ingest", authKey: ""))
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(endpoint: "https://collector.example/ingest", authKey: "   "))
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(endpoint: "$(BUG_REPORT_ENDPOINT)", authKey: "secret"))
        XCTAssertTrue(DiagnosticsSettings.isCollectorConfigured(endpoint: "https://collector.example/ingest", authKey: "bearer-token"))
        XCTAssertTrue(DiagnosticsSettings.isCollectorConfigured(endpoint: "http://127.0.0.1:8080/ingest", authKey: "bearer-token"))
    }
}

final class LoginFailureLabelsTests: XCTestCase {
    func testTosRequiredInterpolatesGridLabel() {
        XCTAssertEqual(
            LoginFailureLabels.english
                .tosRequiredMessage(gridLabel: "Second Life"),
            "Please read and accept Second Life\u{2019}s "
                + "Terms of Service on the login screen "
                + "before logging in."
        )
    }

    func testTosRequiredBlankGridDegrades() {
        XCTAssertEqual(
            LoginFailureLabels.english
                .tosRequiredMessage(gridLabel: "  "),
            "Check the details you entered"
        )
    }

    func testInvalidInputKeepsRealDetail() {
        XCTAssertEqual(
            LoginFailureLabels.english
                .invalidInputMessage(detail: "Bad start location"),
            "Bad start location"
        )
        XCTAssertEqual(
            LoginFailureLabels.english
                .invalidInputMessage(detail: nil),
            "Check the details you entered"
        )
        XCTAssertEqual(
            LoginFailureLabels.english
                .invalidInputMessage(detail: " \n"),
            "Check the details you entered"
        )
    }

    func testConnectionErrorFillsUnknown() {
        XCTAssertEqual(
            LoginFailureLabels.english
                .connectionErrorMessage(detail: "timed out"),
            "Could not connect: timed out"
        )
        XCTAssertEqual(
            LoginFailureLabels.english
                .connectionErrorMessage(detail: nil),
            "Could not connect: Unknown error"
        )
        XCTAssertEqual(
            LoginFailureLabels.english
                .connectionErrorMessage(detail: ""),
            "Could not connect: Unknown error"
        )
    }

    func testBlankLabelsFallBackToEnglish() {
        let blank = LoginFailureLabels(
            checkDetails: "",
            couldNotConnect: " ",
            tosRequired: "",
            unknownError: ""
        )
        XCTAssertEqual(
            blank.connectionErrorMessage(detail: nil),
            "Could not connect: Unknown error"
        )
        XCTAssertEqual(
            blank.invalidInputMessage(detail: nil),
            "Check the details you entered"
        )
    }

    func testFailedKeysInAllKeys() {
        for key in [
            L10n.Shell.Login.failedCheckDetails,
            L10n.Shell.Login.failedCouldNotConnect,
            L10n.Shell.Login.failedTosRequired,
            L10n.Shell.Login.failedUnknownError,
        ] {
            XCTAssertTrue(
                L10n.Shell.Login.allKeys.contains(key),
                key.rawValue
            )
        }
    }
}
