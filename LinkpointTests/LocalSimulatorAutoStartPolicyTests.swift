// XCTest goldens for LocalSimulatorAutoStartPolicy.swift
// (mirror cycle 543, Android PR #363 passwordless local
// simulator auto-start). UNVERIFIED-ON-APPLE: no Xcode on
// this VM; goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalSimulatorAutoStartPolicyTests: XCTestCase {
    private typealias P = LocalSimulatorAutoStartPolicy

    private let hosting = LocalRegionStatus.hosting(
        loginURL: "http://127.0.0.1:19000/login",
        shareable: false, inviteCode: nil
    )

    func testPasswordOptionalOnlyForBuiltInLocal() {
        XCTAssertTrue(P.isPasswordOptional(gridKey: "local", origin: .builtIn))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "agni", origin: .builtIn))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "aditi", origin: .builtIn))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "osgrid", origin: .builtIn))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "custom-grid-1234", origin: .custom))
        // A custom grid carrying the local key inherits
        // nothing; the legacy mock key is migrated first.
        XCTAssertFalse(P.isPasswordOptional(gridKey: "local", origin: .custom))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "mock", origin: .builtIn))
        XCTAssertFalse(P.isPasswordOptional(gridKey: "LOCAL", origin: .builtIn))
        XCTAssertFalse(P.requiresTermsAcceptance(gridKey: "local", origin: .builtIn))
        XCTAssertTrue(P.requiresTermsAcceptance(gridKey: "agni", origin: .builtIn))
        XCTAssertTrue(P.requiresTermsAcceptance(gridKey: "local", origin: .custom))
    }

    func testBlankPasswordLocalSubmitsExternalBlocks() {
        // PR #363: local + blank password + no ToS submits.
        XCTAssertNil(P.submitBlocker(
            isWorking: false, avatarName: "Alex Resident", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ))
        XCTAssertTrue(P.canSubmit(
            isWorking: false, avatarName: "Alex Resident", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ))
        // External still blocks blank (and whitespace-only).
        XCTAssertEqual(P.submitBlocker(
            isWorking: false, avatarName: "Alex Resident", password: "",
            tosAccepted: true, gridKey: "agni", origin: .builtIn
        ),
        .emptyPassword)
        XCTAssertEqual(P.submitBlocker(
            isWorking: false, avatarName: "Alex Resident", password: "   ",
            tosAccepted: true, gridKey: "agni", origin: .builtIn
        ),
        .emptyPassword)
        XCTAssertEqual(P.submitBlocker(
            isWorking: false, avatarName: "Alex Resident", password: "secret",
            tosAccepted: false, gridKey: "agni", origin: .builtIn
        ),
        .tosNotAccepted)
        // Working and name blockers still apply locally.
        XCTAssertEqual(P.submitBlocker(
            isWorking: true, avatarName: "Alex Resident", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ),
        .working)
        XCTAssertEqual(P.submitBlocker(
            isWorking: false, avatarName: "  ", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ),
        .emptyAvatarName)
    }

    func testReconnectSharesExemptions() {
        XCTAssertTrue(P.canReconnect(
            isWorking: false, avatarName: "Alex Resident", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ))
        XCTAssertFalse(P.canReconnect(
            isWorking: false, avatarName: "Alex Resident", password: "",
            tosAccepted: true, gridKey: "agni", origin: .builtIn
        ))
        XCTAssertFalse(P.canReconnect(
            isWorking: true, avatarName: "Alex Resident", password: "",
            tosAccepted: false, gridKey: "local", origin: .builtIn
        ))
    }

    func testAutoStartPlanByStatusAndScene() {
        let statuses: [(LocalRegionStatus, P.AutoStartPlan)] = [
            (.stopped, .startThenResolve),
            (.failed(message: "bind failed"), .startThenResolve),
            (.starting, .awaitExistingStart),
            (hosting, .resolveImmediately),
        ]
        for (status, plan) in statuses {
            XCTAssertEqual(P.autoStartPlan(
                gridKey: "local", origin: .builtIn,
                status: status, scene: .active
            ), plan)
            // iOS cannot host backgrounded: defer, never start.
            XCTAssertEqual(P.autoStartPlan(
                gridKey: "local", origin: .builtIn,
                status: status, scene: .background
            ),
            .deferUntilForeground)
            XCTAssertEqual(P.autoStartPlan(
                gridKey: "local", origin: .builtIn,
                status: status, scene: .inactive
            ),
            .deferUntilForeground)
            XCTAssertEqual(P.autoStartPlan(
                gridKey: "agni", origin: .builtIn,
                status: status, scene: .active
            ), .notLocal)
        }
    }

    func testResolveUsesPostStartURLAndSecret() {
        // Stopped -> (auto-start) -> Hosting: live URL +
        // generated secret win over the blank field.
        XCTAssertEqual(P.resolveTarget(
            gridKey: "local", origin: .builtIn,
            presetLoginURL: LocalRegion.localLoginURL,
            enteredPassword: "", readyStatus: hosting,
            activeSecret: "generated-local-secret"
        ),
        .resolved(P.ResolvedTarget(
            loginURL: "http://127.0.0.1:19000/login",
            password: "generated-local-secret",
            usedActiveSecret: true
        )))
        // Nil or empty secret falls back to the entered
        // invite code (Android falls back only on nil).
        for secret in [nil, ""] as [String?] {
            XCTAssertEqual(P.resolveTarget(
                gridKey: "local", origin: .builtIn,
                presetLoginURL: LocalRegion.localLoginURL,
                enteredPassword: "lan-invite-code",
                readyStatus: hosting, activeSecret: secret
            ),
            .resolved(P.ResolvedTarget(
                loginURL: "http://127.0.0.1:19000/login",
                password: "lan-invite-code",
                usedActiveSecret: false
            )))
        }
    }

    func testResolveExternalUntouchedAndLocalNotHostingRefuses() {
        // External grids are never rewritten, even with a
        // Hosting status and secret supplied.
        XCTAssertEqual(P.resolveTarget(
            gridKey: "agni", origin: .builtIn,
            presetLoginURL: "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
            enteredPassword: "user-pass", readyStatus: hosting,
            activeSecret: "generated-local-secret"
        ),
        .resolved(P.ResolvedTarget(
            loginURL: "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
            password: "user-pass", usedActiveSecret: false
        )))
        // Local but not Hosting: typed refusal, never a
        // silent login to the stale preset URL.
        for status in [LocalRegionStatus.stopped, .starting,
                       .failed(message: "x")] {
            XCTAssertEqual(P.resolveTarget(
                gridKey: "local", origin: .builtIn,
                presetLoginURL: LocalRegion.localLoginURL,
                enteredPassword: "", readyStatus: status,
                activeSecret: "generated-local-secret"
            ),
            .notHosting(status: status))
        }
        XCTAssertEqual(P.resolveTarget(
            gridKey: "local", origin: .builtIn,
            presetLoginURL: LocalRegion.localLoginURL,
            enteredPassword: "", readyStatus: nil,
            activeSecret: nil
        ),
        .notHosting(status: .stopped))
    }

    func testResolveRejectsUntrustedHostingURL() {
        for url in ["https://evil.example/login",
                    "http://203.0.113.9/login",
                    "http://10.0.0.999/login",
                    "ftp://127.0.0.1/login", "not a url"] {
            let status = LocalRegionStatus.hosting(
                loginURL: url, shareable: true, inviteCode: nil
            )
            XCTAssertEqual(P.resolveTarget(
                gridKey: "local", origin: .builtIn,
                presetLoginURL: LocalRegion.localLoginURL,
                enteredPassword: "lan-invite-code",
                readyStatus: status, activeSecret: nil
            ),
            .untrustedLoginURL(url), url)
        }
        // Private-LAN hosting (shareable) is trusted.
        let lan = LocalRegionStatus.hosting(
            loginURL: "http://192.168.1.20:19000/login",
            shareable: true, inviteCode: "12345678"
        )
        XCTAssertTrue(P.isTrustedLocalLoginURL("http://192.168.1.20:19000/login"))
        if case .resolved = P.resolveTarget(
            gridKey: "local", origin: .builtIn,
            presetLoginURL: LocalRegion.localLoginURL,
            enteredPassword: "12345678", readyStatus: lan,
            activeSecret: nil
        ) {
        } else {
            XCTFail("LAN hosting URL must resolve")
        }
    }

    func testCredentialPlanLocalRetainsAndPersistsNothing() {
        for save in [true, false] {
            for remember in [true, false] {
                let plan = P.credentialPlan(
                    gridKey: "local", origin: .builtIn,
                    enteredPassword: "lan-invite-code",
                    savePassword: save, remember: remember
                )
                XCTAssertEqual(plan.retainedSecret, "")
                XCTAssertEqual(plan.persistence, .leaveSavedPasswordUntouched)
                XCTAssertFalse(plan.savePasswordToggleEnabled)
            }
        }
        let saved = P.credentialPlan(
            gridKey: "agni", origin: .builtIn,
            enteredPassword: "user-pass",
            savePassword: true, remember: true
        )
        XCTAssertEqual(saved.retainedSecret, "user-pass")
        XCTAssertEqual(saved.persistence, .saveEnteredPassword)
        XCTAssertTrue(saved.savePasswordToggleEnabled)
        XCTAssertEqual(P.credentialPlan(
            gridKey: "agni", origin: .builtIn,
            enteredPassword: "user-pass",
            savePassword: true, remember: false
        ).persistence,
        .clearSavedPassword)
        XCTAssertEqual(P.credentialPlan(
            gridKey: "agni", origin: .builtIn,
            enteredPassword: "user-pass",
            savePassword: false, remember: true
        ).persistence,
        .clearSavedPassword)
    }

    func testPresentationKeysAndRedaction() {
        XCTAssertEqual(P.passwordLabelKey(gridKey: "local", origin: .builtIn),
                       "login.password_optional")
        XCTAssertEqual(P.passwordLabelKey(gridKey: "agni", origin: .builtIn),
                       "login.password")
        XCTAssertEqual(P.passwordHintKey(gridKey: "local", origin: .builtIn),
                       "login.password_optional_hint")
        XCTAssertNil(P.passwordHintKey(gridKey: "agni", origin: .builtIn))
        let target = P.ResolvedTarget(
            loginURL: "http://127.0.0.1:19000/login",
            password: "generated-local-secret", usedActiveSecret: true
        )
        XCTAssertFalse(target.description.contains("generated-local-secret"))
        XCTAssertTrue(target.description.contains("<redacted>"))
    }
}
