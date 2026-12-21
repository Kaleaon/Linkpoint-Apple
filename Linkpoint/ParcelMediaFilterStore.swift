// Linkpoint for iOS — Observable Parcel Media Filter store.
//
// Owns persisted `ParcelMediaFilterPreferences` in `UserDefaults`, in-memory
// session-only Allow Once / Deny Once decisions (cleared on logout or app
// restart), and the active non-blocking crossing prompt state.
//
// Pure Foundation + Observation (no AVFoundation / UIKit / WebKit) so
// `LinkpointCore` compiles and tests cleanly on Linux and macOS.

import Foundation
import Observation

@MainActor
@Observable
public final class ParcelMediaFilterStore {
    public static let mediaFilterDefaultsKey = "linkpoint.parcelMediaFilter.preferences.v1"

    public private(set) var preferences: ParcelMediaFilterPreferences
    public private(set) var sessionAllowedHosts: Set<String> = []
    public private(set) var sessionDeniedHosts: Set<String> = []
    public private(set) var pendingPrompt: PendingParcelMediaPrompt?

    /// Invoked whenever persisted rules, the enabled flag, or session-only
    /// decisions change so active parcel audio can react immediately.
    @ObservationIgnored public var onRulesChanged: (() -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    public var sessionDecisionCount: Int {
        sessionAllowedHosts.count + sessionDeniedHosts.count
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.mediaFilterDefaultsKey),
           let decoded = try? JSONDecoder().decode(
               ParcelMediaFilterPreferences.self,
               from: data
           ) {
            preferences = decoded
        } else {
            preferences = .default
        }
    }

    // MARK: - Evaluation

    public func evaluate(url: URL) -> ParcelMediaFilterDecision {
        ParcelMediaFilterPolicy.evaluate(
            url: url,
            preferences: preferences,
            sessionAllowedHosts: sessionAllowedHosts,
            sessionDeniedHosts: sessionDeniedHosts
        )
    }

    public func normalizedHost(for url: URL) -> String? {
        ParcelMediaFilterPolicy.normalizedHost(for: url)
    }

    // MARK: - Preferences

    public func setEnabled(_ enabled: Bool) {
        guard preferences.isEnabled != enabled else { return }
        preferences.isEnabled = enabled
        if !enabled {
            pendingPrompt = nil
        }
        persistPreferences()
        onRulesChanged?()
    }

    @discardableResult
    public func addAllowedDomain(_ raw: String) -> Bool {
        guard let normalized = ParcelMediaFilterPolicy.normalizedDomainPattern(raw),
              !preferences.allowedDomains.contains(normalized) else {
            return false
        }
        preferences.allowedDomains.append(normalized)
        preferences.allowedDomains.sort()
        sessionDeniedHosts.remove(normalized)
        clearPendingPromptIfMatching(normalized)
        persistPreferences()
        onRulesChanged?()
        return true
    }

    public func removeAllowedDomain(_ pattern: String) {
        let before = preferences.allowedDomains.count
        preferences.allowedDomains.removeAll { $0 == pattern }
        guard preferences.allowedDomains.count != before else { return }
        persistPreferences()
        onRulesChanged?()
    }

    @discardableResult
    public func addBlockedDomain(_ raw: String) -> Bool {
        guard let normalized = ParcelMediaFilterPolicy.normalizedDomainPattern(raw),
              !preferences.blockedDomains.contains(normalized) else {
            return false
        }
        preferences.blockedDomains.append(normalized)
        preferences.blockedDomains.sort()
        sessionAllowedHosts.remove(normalized)
        clearPendingPromptIfMatching(normalized)
        persistPreferences()
        onRulesChanged?()
        return true
    }

    public func removeBlockedDomain(_ pattern: String) {
        let before = preferences.blockedDomains.count
        preferences.blockedDomains.removeAll { $0 == pattern }
        guard preferences.blockedDomains.count != before else { return }
        persistPreferences()
        onRulesChanged?()
    }

    // MARK: - Prompt & Session Decisions

    public func setPendingPrompt(_ prompt: PendingParcelMediaPrompt?) {
        pendingPrompt = prompt
    }

    public func supersedePendingPrompt(matchingKinds kinds: Set<ParcelMediaFilterMediaKind>) {
        if let current = pendingPrompt, kinds.contains(current.mediaKind) {
            pendingPrompt = nil
        }
    }

    public func recordDecision(_ action: ParcelMediaFilterAction, for rawHost: String) {
        let host = EndpointSecurityPolicy.normalizedHost(rawHost)
        guard !host.isEmpty else { return }

        switch action {
        case .allowOnce:
            sessionDeniedHosts.remove(host)
            sessionAllowedHosts.insert(host)
        case .denyOnce:
            sessionAllowedHosts.remove(host)
            sessionDeniedHosts.insert(host)
        case .alwaysAllow:
            sessionDeniedHosts.remove(host)
            sessionAllowedHosts.remove(host)
            preferences.blockedDomains.removeAll { $0 == host }
            if !preferences.allowedDomains.contains(host) {
                preferences.allowedDomains.append(host)
                preferences.allowedDomains.sort()
            }
            persistPreferences()
        case .alwaysDeny:
            sessionAllowedHosts.remove(host)
            sessionDeniedHosts.remove(host)
            preferences.allowedDomains.removeAll { $0 == host }
            if !preferences.blockedDomains.contains(host) {
                preferences.blockedDomains.append(host)
                preferences.blockedDomains.sort()
            }
            persistPreferences()
        }

        if pendingPrompt?.host == host {
            pendingPrompt = nil
        }
        onRulesChanged?()
    }

    public func clearSessionDecisions() {
        let hadState = !sessionAllowedHosts.isEmpty
            || !sessionDeniedHosts.isEmpty
            || pendingPrompt != nil
        sessionAllowedHosts.removeAll()
        sessionDeniedHosts.removeAll()
        pendingPrompt = nil
        if hadState {
            onRulesChanged?()
        }
    }

    // MARK: - Private Helpers

    private func clearPendingPromptIfMatching(_ normalizedPattern: String) {
        guard let current = pendingPrompt else { return }
        if SharedMediaDomainMatcher.matches(url: current.url, pattern: normalizedPattern) {
            pendingPrompt = nil
        }
    }

    private func persistPreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: Self.mediaFilterDefaultsKey)
        }
    }
}
