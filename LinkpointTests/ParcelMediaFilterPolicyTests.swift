// Unit tests for ParcelMediaFilterPolicy, ParcelMediaFilterStore, and
// ParcelAudioPlaybackState.awaitingConsent.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelMediaFilterPolicyTests: XCTestCase {
    // MARK: - Host Normalization & Wildcard Matching

    func testNormalizedHostHandlesCaseTrailingDotAndPort() throws {
        let url = try XCTUnwrap(URL(string: "https://Stream.RADIO.Example.:8000/live.mp3"))
        XCTAssertEqual(ParcelMediaFilterPolicy.normalizedHost(for: url), "stream.radio.example")

        let noHost = try XCTUnwrap(URL(string: "about:blank"))
        XCTAssertNil(ParcelMediaFilterPolicy.normalizedHost(for: noHost))
    }

    func testWildcardMatchingSupportsSubdomainDotSuffixAndExactHost() throws {
        let prefs = ParcelMediaFilterPreferences(
            isEnabled: true,
            allowedDomains: ["*.radio.example", ".club.example", "exact.example"],
            blockedDomains: []
        )

        let subUrl = try XCTUnwrap(URL(string: "https://live.radio.example:8443/stream"))
        XCTAssertEqual(
            ParcelMediaFilterPolicy.evaluate(url: subUrl, preferences: prefs),
            .allow
        )

        // `*.radio.example` requires a subdomain; apex should prompt.
        let apexUrl = try XCTUnwrap(URL(string: "https://radio.example/stream"))
        XCTAssertEqual(
            ParcelMediaFilterPolicy.evaluate(url: apexUrl, preferences: prefs),
            .prompt(host: "radio.example")
        )

        // `.club.example` matches both apex and subdomains.
        let clubApex = try XCTUnwrap(URL(string: "https://club.example/music"))
        let clubSub = try XCTUnwrap(URL(string: "https://dj.club.example/music"))
        XCTAssertEqual(ParcelMediaFilterPolicy.evaluate(url: clubApex, preferences: prefs), .allow)
        XCTAssertEqual(ParcelMediaFilterPolicy.evaluate(url: clubSub, preferences: prefs), .allow)

        let exactUrl = try XCTUnwrap(URL(string: "https://EXACT.EXAMPLE/audio.mp3"))
        XCTAssertEqual(ParcelMediaFilterPolicy.evaluate(url: exactUrl, preferences: prefs), .allow)
    }

    // MARK: - Blocklist Precedence

    func testBlocklistAlwaysOverridesBroaderAllowlistWildcard() throws {
        let prefs = ParcelMediaFilterPreferences(
            isEnabled: true,
            allowedDomains: ["*.example.com", ".example.org"],
            blockedDomains: ["ads.example.com", "tracker.example.org"]
        )

        let allowedSub = try XCTUnwrap(URL(string: "https://music.example.com/stream"))
        XCTAssertEqual(
            ParcelMediaFilterPolicy.evaluate(url: allowedSub, preferences: prefs),
            .allow
        )

        let blockedSub = try XCTUnwrap(URL(string: "https://ads.example.com/stream"))
        if case .deny(let reason) = ParcelMediaFilterPolicy.evaluate(
            url: blockedSub,
            preferences: prefs,
            sessionAllowedHosts: ["ads.example.com"]
        ) {
            XCTAssertTrue(reason.contains("ads.example.com"))
        } else {
            XCTFail("Expected blocklist entry to override allowlist wildcard and session allow")
        }

        let blockedTracker = try XCTUnwrap(URL(string: "https://tracker.example.org/video.mp4"))
        if case .deny = ParcelMediaFilterPolicy.evaluate(url: blockedTracker, preferences: prefs) {
            // expected
        } else {
            XCTFail("Expected explicit blocklist entry to override .example.org allowlist")
        }
    }

    func testDisabledFilterAllowsUnknownHostsWithoutPrompting() throws {
        let prefs = ParcelMediaFilterPreferences(
            isEnabled: false,
            allowedDomains: [],
            blockedDomains: ["blocked.example.com"]
        )
        let url = try XCTUnwrap(URL(string: "https://blocked.example.com/stream"))
        XCTAssertEqual(
            ParcelMediaFilterPolicy.evaluate(url: url, preferences: prefs),
            .allow
        )
    }

    // MARK: - Store: Session-Only Decisions & Persistence Round-Trip

    func testSessionDecisionsStayInMemoryAndClearOnReset() async throws {
        try await MainActor.run {
            let suiteName = "ParcelMediaFilterPolicyTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let store = ParcelMediaFilterStore(defaults: defaults)
            XCTAssertTrue(store.preferences.isEnabled)
            XCTAssertEqual(store.sessionDecisionCount, 0)

            let allowUrl = try XCTUnwrap(URL(string: "https://once-allow.example/stream"))
            let denyUrl = try XCTUnwrap(URL(string: "https://once-deny.example/stream"))

            XCTAssertEqual(store.evaluate(url: allowUrl), .prompt(host: "once-allow.example"))
            XCTAssertEqual(store.evaluate(url: denyUrl), .prompt(host: "once-deny.example"))

            var ruleChangeNotifications = 0
            store.onRulesChanged = { ruleChangeNotifications += 1 }

            store.recordDecision(.allowOnce, for: "ONCE-ALLOW.EXAMPLE.")
            store.recordDecision(.denyOnce, for: "once-deny.example")

            XCTAssertEqual(store.evaluate(url: allowUrl), .allow)
            if case .deny = store.evaluate(url: denyUrl) {
                // expected
            } else {
                XCTFail("Expected session-denied host to evaluate to .deny")
            }
            XCTAssertEqual(store.sessionDecisionCount, 2)
            XCTAssertEqual(ruleChangeNotifications, 2)

            // Session-only decisions must NOT be written to UserDefaults.
            let reloaded = ParcelMediaFilterStore(defaults: defaults)
            XCTAssertEqual(reloaded.evaluate(url: allowUrl), .prompt(host: "once-allow.example"))
            XCTAssertEqual(reloaded.evaluate(url: denyUrl), .prompt(host: "once-deny.example"))
            XCTAssertEqual(reloaded.sessionDecisionCount, 0)

            // Clearing session decisions resets in-memory allow/deny sets and notifies.
            store.clearSessionDecisions()
            XCTAssertEqual(store.sessionDecisionCount, 0)
            XCTAssertEqual(store.evaluate(url: allowUrl), .prompt(host: "once-allow.example"))
            XCTAssertEqual(store.evaluate(url: denyUrl), .prompt(host: "once-deny.example"))
            XCTAssertEqual(ruleChangeNotifications, 3)
        }
    }

    func testPermanentDecisionsAndTogglePersistAcrossReload() async throws {
        try await MainActor.run {
            let suiteName = "ParcelMediaFilterPolicyTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let store = ParcelMediaFilterStore(defaults: defaults)
            store.recordDecision(.alwaysAllow, for: "Trusted.Radio.Example")
            store.recordDecision(.alwaysDeny, for: "Untrusted.Host.Example")
            XCTAssertTrue(store.addAllowedDomain("*.club.example"))
            XCTAssertFalse(store.addAllowedDomain("*.club.example"))
            XCTAssertTrue(store.addBlockedDomain("ads.club.example"))
            store.setEnabled(false)

            let reloaded = ParcelMediaFilterStore(defaults: defaults)
            XCTAssertFalse(reloaded.preferences.isEnabled)
            XCTAssertEqual(reloaded.preferences.allowedDomains, ["*.club.example", "trusted.radio.example"])
            XCTAssertEqual(reloaded.preferences.blockedDomains, ["ads.club.example", "untrusted.host.example"])

            reloaded.setEnabled(true)
            let trustedUrl = try XCTUnwrap(URL(string: "https://trusted.radio.example/live"))
            let untrustedUrl = try XCTUnwrap(URL(string: "https://untrusted.host.example/live"))
            let blockedClubUrl = try XCTUnwrap(URL(string: "https://ads.club.example/live"))
            let allowedClubUrl = try XCTUnwrap(URL(string: "https://dj.club.example/live"))

            XCTAssertEqual(reloaded.evaluate(url: trustedUrl), .allow)
            XCTAssertEqual(reloaded.evaluate(url: allowedClubUrl), .allow)
            if case .deny = reloaded.evaluate(url: untrustedUrl) {
                // expected
            } else {
                XCTFail("Expected alwaysDeny host to remain blocked after reload")
            }
            if case .deny = reloaded.evaluate(url: blockedClubUrl) {
                // expected
            } else {
                XCTFail("Expected ads.club.example to override *.club.example after reload")
            }

            reloaded.removeAllowedDomain("trusted.radio.example")
            reloaded.removeBlockedDomain("untrusted.host.example")
            let afterRemoval = ParcelMediaFilterStore(defaults: defaults)
            XCTAssertEqual(afterRemoval.evaluate(url: trustedUrl), .prompt(host: "trusted.radio.example"))
            XCTAssertEqual(afterRemoval.evaluate(url: untrustedUrl), .prompt(host: "untrusted.host.example"))
        }
    }

    func testPendingPromptSupersedingByKind() async throws {
        try await MainActor.run {
            let suiteName = "ParcelMediaFilterPolicyTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let store = ParcelMediaFilterStore(defaults: defaults)
            let audioUrl = try XCTUnwrap(URL(string: "https://radio.example/stream"))
            let audioPrompt = PendingParcelMediaPrompt(
                url: audioUrl,
                host: "radio.example",
                parcelName: "Club Horizon",
                mediaKind: .audio
            )
            store.setPendingPrompt(audioPrompt)
            XCTAssertEqual(store.pendingPrompt, audioPrompt)

            // Superseding video/web prompts must not clear an audio prompt.
            store.supersedePendingPrompt(matchingKinds: [.video, .webPage, .safari])
            XCTAssertEqual(store.pendingPrompt, audioPrompt)

            // Superseding audio prompts clears it.
            store.supersedePendingPrompt(matchingKinds: [.audio])
            XCTAssertNil(store.pendingPrompt)
        }
    }

    func testAwaitingConsentPlaybackStateProperties() {
        let state = ParcelAudioPlaybackState.awaitingConsent(host: "radio.example")
        XCTAssertFalse(state.isPlayingOrLoading)
        XCTAssertEqual(state.statusLabel, "Awaiting Permission (radio.example)")

        let labels = ParcelStreamStatusLabels(
            offMuted: "OFF",
            couldNotPlay: "ERR",
            connecting: "CONN",
            playing: "PLAY",
            paused: "PAUSE",
            idle: "IDLE"
        )
        XCTAssertEqual(
            state.localizedStatusLabel(enabled: true, labels: labels),
            "Awaiting Permission (radio.example)"
        )
        XCTAssertEqual(
            state.localizedStatusLabel(enabled: false, labels: labels),
            "OFF"
        )
    }
}
