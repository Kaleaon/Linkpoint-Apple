import Foundation

/// Mirror cycle 776 (iOS), staged c766: Android c719f72a localizes
/// People-screen resident fallbacks (PeopleScreens.kt) —
/// social_people_resident_fallback "Resident",
/// social_people_a_resident_fallback "A resident" (RLVa hide-names).
/// iOS already had shell.chat.resident_fallback with the same
/// translations and a localized remove-friend/add-friend toggle;
/// the gaps were FriendsScreenView hardcoding "Resident" and no
/// a-resident key. iOS parameters: pure policy, host row supplies
/// localized strings (touch list, VoiceOver reads the same label);
/// no macOS window/menu state. UNVERIFIED-ON-APPLE.
enum PeopleResidentFallbackPolicy {
    /// Display name for a People row: the resident's own name when
    /// present, the localized resident fallback when empty/blank,
    /// and the localized indefinite fallback when names are hidden
    /// (RLVa @shownames off — Android hideNames branch). A hidden
    /// name never leaks through the fallback path. Whitespace trim
    /// is an iOS-side hardening; Android checks null only.
    static func displayName(
        _ name: String?,
        hideNames: Bool,
        residentFallback: String,
        aResidentFallback: String
    ) -> String {
        if hideNames { return aResidentFallback }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? residentFallback : trimmed
    }
}

// MARK: - PeoplePresenceAndFollowLabels (session 1676)

/// Android 9926675d: friend-list/detail presence and
/// radar follow labels localized (presence_status_online/
/// offline reused, social_people_status_unknown/follow
/// new, badge_blocked/stop reused). English defaults
/// reproduce the Android literals; blank, raw-key,
/// placeholder-bearing, or control-character catalog
/// values degrade per-field to English (cycle-822/830
/// shape). iOS FriendRow.online is non-optional, so the
/// unknown/blocked/follow/stop labels are policy-ready
/// for the detail/radar surfaces; the friend row wires
/// online/offline live (visible + VoiceOver).
struct PeoplePresenceAndFollowLabels: Equatable {
    var online = "Online"
    var offline = "Offline"
    var statusUnknown = "Status unknown"
    var blocked = "Blocked"
    var follow = "Follow"
    var stop = "Stop"

    static let english = PeoplePresenceAndFollowLabels()

    static func localized(
        in locale: Locale
    ) -> PeoplePresenceAndFollowLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> PeoplePresenceAndFollowLabels {
        PeoplePresenceAndFollowLabels(
            online: plain(
                localized(L10n.Shell.People.presenceOnline),
                key: L10n.Shell.People.presenceOnline,
                androidKey: "presence_status_online"
            ) ?? english.online,
            offline: plain(
                localized(L10n.Shell.People.presenceOffline),
                key: L10n.Shell.People.presenceOffline,
                androidKey: "presence_status_offline"
            ) ?? english.offline,
            statusUnknown: plain(
                localized(L10n.Shell.People.statusUnknown),
                key: L10n.Shell.People.statusUnknown,
                androidKey: "social_people_status_unknown"
            ) ?? english.statusUnknown,
            blocked: plain(
                localized(L10n.Shell.People.badgeBlocked),
                key: L10n.Shell.People.badgeBlocked,
                androidKey: "social_people_badge_blocked"
            ) ?? english.blocked,
            follow: plain(
                localized(L10n.Shell.People.follow),
                key: L10n.Shell.People.follow,
                androidKey: "social_people_follow"
            ) ?? english.follow,
            stop: plain(
                localized(L10n.Shell.People.stop),
                key: L10n.Shell.People.stop,
                androidKey: "social_people_stop"
            ) ?? english.stop
        )
    }

    /// Android FriendListCard/FriendDetailSheetContent:
    /// unknown presence is its own label, never offline.
    func presenceLabel(online: Bool?) -> String {
        switch online {
        case .some(true): return self.online
        case .some(false): return offline
        case .none: return statusUnknown
        }
    }

    /// Android detail subtitle: blocked appends after
    /// the presence label, separated by " · ".
    func statusLabel(online: Bool?, blocked: Bool) -> String {
        let presence = presenceLabel(online: online)
        return blocked ? "\(presence) · \(self.blocked)" : presence
    }

    /// Android RadarAvatarCard follow chip.
    func followLabel(isFollowing: Bool) -> String {
        isFollowing ? stop : follow
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}
