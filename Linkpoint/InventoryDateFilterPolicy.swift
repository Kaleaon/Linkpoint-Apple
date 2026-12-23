// Linkpoint for iOS — inventory creation-date / Since Logoff filter
// policy (mirror cycle 972).
//
// Translation of Android e5500925 ("feat(inventory): add
// creation-date and Since Logoff filters", in the
// 705a4c2c..4b2a1bdc delta) into iOS parameters: SwiftUI
// single-window phone/tablet, touch input, sheet-based filter UI
// (44pt HIG targets), strict lifecycle (last-logoff / login anchors
// are session state supplied by the caller, never a background
// crawl). Foundation-only so LinkpointCore compiles it and
// LinkpointTests unit-tests it; session 1837 wired the persisted
// last-logoff stamp and the inventory list pipeline to these
// decisions; mirror cycle 973 landed the filter sheet date
// section, strings, and active-filter chip. No
// protocol behaviour is invented:
// creationDate is the existing InventoryItemInfo field.
//
// Android contract kept: sinceLogoff wins over the age window;
// age = hours*3600 + days*86400 with negatives sanitised to 0;
// newer-than is creation >= now-age, older-than is
// creation <= now-age, cutoff clamped at 0; age input parses
// trimmed, clamps to 0...99_999, unparseable becomes 0; an active
// date filter counts as one active filter rule.
//
// Defect in the Android original that is NOT copied: sinceLogoff
// with neither a last-logoff nor a login anchor fell back to
// anchor 0, so "Since Logoff" silently matched everything (same
// class as the cycle-499 since-login defect). Here the anchor is
// unavailable (nil) and nothing matches until an anchor exists.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

/// Direction of the creation-date age window (Android
/// InventoryDateDirection).
enum InventoryDateDirection: Equatable {
    case newerThan
    case olderThan
}

/// Pure creation-date filter (Android InventoryDateFilter).
struct InventoryDateFilter: Equatable {
    var sinceLogoff: Bool = false
    var direction: InventoryDateDirection = .newerThan
    var hoursAgo: Int = 0
    var daysAgo: Int = 0

    var sanitizedHoursAgo: Int { max(hoursAgo, 0) }
    var sanitizedDaysAgo: Int { max(daysAgo, 0) }

    var totalAgeSeconds: Int64 {
        Int64(sanitizedHoursAgo) * 3_600 + Int64(sanitizedDaysAgo) * 86_400
    }

    var isActive: Bool {
        sinceLogoff || sanitizedHoursAgo > 0 || sanitizedDaysAgo > 0
    }

    /// Anchor for Since Logoff: last logoff, else this login, else
    /// unavailable (nil — never the Android 0 fallback).
    static func sinceLogoffAnchor(lastLogoffEpochSec: Int64?,
                                  loginEpochSec: Int64?) -> Int64? {
        guard let anchor = lastLogoffEpochSec ?? loginEpochSec else {
            return nil
        }
        return max(anchor, 0)
    }

    func matches(creationDateSec: Int32, nowEpochSec: Int64,
                 lastLogoffEpochSec: Int64?,
                 loginEpochSec: Int64?) -> Bool {
        if !isActive { return true }
        if sinceLogoff {
            guard let anchor = Self.sinceLogoffAnchor(
                lastLogoffEpochSec: lastLogoffEpochSec,
                loginEpochSec: loginEpochSec
            ) else { return false }
            return Int64(creationDateSec) >= anchor
        }
        let cutoff = max(nowEpochSec - totalAgeSeconds, 0)
        switch direction {
        case .newerThan: return Int64(creationDateSec) >= cutoff
        case .olderThan: return Int64(creationDateSec) <= cutoff
        }
    }

    /// Non-zero age parts for the active-filter chip, days
    /// first (mirror cycle 973). Empty when no age is set.
    var ageComponents: [(value: Int, isDays: Bool)] {
        var parts: [(value: Int, isDays: Bool)] = []
        if sanitizedDaysAgo > 0 {
            parts.append((value: sanitizedDaysAgo, isDays: true))
        }
        if sanitizedHoursAgo > 0 {
            parts.append((value: sanitizedHoursAgo, isDays: false))
        }
        return parts
    }

    static let maxAgeUnits = 99_999

    /// Age-field input: trimmed, clamped 0...99_999, else 0
    /// (Android parseAgeInput).
    static func parseAgeInput(_ raw: String) -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int64(trimmed) else { return 0 }
        return Int(min(max(value, 0), Int64(maxAgeUnits)))
    }
}

/// Persisted per-account last-logoff stamp (session 1837), the
/// Since Logoff anchor. Same per-account UserDefaults pattern as
/// InventoryFavouritesStore (one key per grid + avatar name; no
/// password or token ever lives here). The stored value is the
/// decimal epoch second; anything unparseable or non-positive
/// loads as nil (anchor unavailable — never the Android 0
/// fallback that matched everything).
enum InventoryLastLogoffStore {
    private static let prefsDomain = "inventory.lastLogoff"

    static func load(gridKey: String, name: String,
                     defaults: UserDefaults = .standard) -> Int64? {
        guard let raw = AccountUserDefaults.loadString(
                  domain: prefsDomain, gridKey: gridKey, name: name,
                  defaults: defaults
              ),
              let value = Int64(raw.trimmingCharacters(
                  in: .whitespacesAndNewlines
              )),
              value > 0 else {
            return nil
        }
        return value
    }

    /// Store the stamp for an account. Returns false for a
    /// non-positive stamp (nothing written) or unless the stored
    /// value reads back identical (the cycle-138 hardened-save
    /// precedent) — the caller never pretends the save landed.
    @discardableResult
    static func save(_ epochSec: Int64, gridKey: String, name: String,
                     defaults: UserDefaults = .standard) -> Bool {
        guard epochSec > 0 else { return false }
        let text = String(epochSec)
        AccountUserDefaults.saveString(
            text, domain: prefsDomain, gridKey: gridKey, name: name,
            defaults: defaults
        )
        return AccountUserDefaults.loadString(
            domain: prefsDomain, gridKey: gridKey, name: name,
            defaults: defaults
        ) == text
    }
}
