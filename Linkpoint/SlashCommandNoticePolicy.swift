// Mirror cycle 802/803 (iOS): localized slash-command dispatch
// notices for the commands iOS already dispatches.
//
// Origin: Android ea836b9a "i18n(chat): localize slash-command
// dispatch statuses and errors" (23 world_chat_status_* /
// world_chat_error_* keys x11 locales, queued for iOS in c801
// because no unwired keys were to land). iOS does have a
// dispatch surface: NavigationCoordinator.handleChatLine over
// SlashCommandParser (RadarParity.swift), but its notices are
// hardcoded English ("Teleporting home.", "Following ...").
// This stages only the nine kinds that map to an existing iOS
// dispatch outcome; the other fourteen Android kinds
// (altitude/camera/ground teleport, draw distance, client AO,
// chat clear, and their errors) have no iOS command yet and
// stay queued rather than landing as unwired catalog keys.
//
// iOS translation, not a copy: one resolver feeds the
// single-window composer notice and its VoiceOver announcement
// identically; the notice renders above the keyboard inside
// the safe area (notch / home indicator) at Dynamic Type
// sizes, and an error kind is the only one that may pair with
// a haptic. Stable ids never localize. Origin %1$s/%1$d
// become %1$@ with integer arguments preformatted by the
// caller (origin passes toInt()). Missing, blank, or raw-key
// catalog entries degrade to the English template, never to
// a blank notice. Landed c803 with xcstrings x11 verbatim
// from Android, typed L10n.Shell.Chat keys, and
// NavigationCoordinator dispatch wiring (noticeLocale
// refreshed from the bridge app locale at dispatch).
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

import Foundation

enum SlashCommandNoticePolicy {
    enum Surface: String, CaseIterable, Equatable {
        case composerNotice
        case voiceOverAnnouncement
    }

    /// Origin key order for the nine kinds with an existing
    /// iOS dispatch outcome; raw value is the stable origin
    /// id, never localized.
    enum Kind: String, CaseIterable, Equatable {
        case teleportRegionNotStarted =
            "world_chat_error_teleport_region_not_started"
        case autopilotStopped =
            "world_chat_status_autopilot_stopped"
        case following =
            "world_chat_status_following"
        case homeSet =
            "world_chat_status_home_set"
        case landmarkCreatedNamed =
            "world_chat_status_landmark_created_named"
        case lookingAt =
            "world_chat_status_looking_at"
        case teleportCoords =
            "world_chat_status_teleport_coords"
        case teleportHome =
            "world_chat_status_teleport_home"
        case teleportTarget =
            "world_chat_status_teleport_target"

        var stableId: String { rawValue }

        var key: String {
            switch self {
            case .teleportRegionNotStarted: return L10n.Shell.Chat.slashTeleportRegionNotStarted.rawValue
            case .autopilotStopped: return L10n.Shell.Chat.slashAutopilotStopped.rawValue
            case .following: return L10n.Shell.Chat.slashFollowing.rawValue
            case .homeSet: return L10n.Shell.Chat.slashHomeSet.rawValue
            case .landmarkCreatedNamed: return L10n.Shell.Chat.slashLandmarkCreatedNamed.rawValue
            case .lookingAt: return L10n.Shell.Chat.slashLookingAt.rawValue
            case .teleportCoords: return L10n.Shell.Chat.slashTeleportCoords.rawValue
            case .teleportHome: return L10n.Shell.Chat.slashTeleportHome.rawValue
            case .teleportTarget: return L10n.Shell.Chat.slashTeleportTarget.rawValue
            }
        }

        var isError: Bool {
            rawValue.contains("_error_")
        }

        /// Only errors may pair with a haptic on iOS; status
        /// notices stay silent so touch typing is undisturbed.
        var allowsHaptic: Bool { isError }

        var argumentCount: Int {
            switch self {
            case .teleportCoords:
                return 3
            case .teleportRegionNotStarted, .following,
                 .landmarkCreatedNamed, .lookingAt,
                 .teleportTarget:
                return 1
            case .autopilotStopped, .homeSet, .teleportHome:
                return 0
            }
        }

        /// English templates verbatim from Android ea836b9a.
        /// Note the deliberate wording deltas from the current
        /// hardcoded iOS notices at wiring time: no trailing
        /// period, "Home location set" (was "...updated."),
        /// landmark quotes without curly punctuation, and
        /// coords without the region name / parentheses.
        var english: String {
            switch self {
            case .teleportRegionNotStarted:
                return "Teleport to \"%1$@\" could not be started"
            case .autopilotStopped:
                return "Auto-Pilot stopped"
            case .following:
                return "Following %1$@"
            case .homeSet:
                return "Home location set"
            case .landmarkCreatedNamed:
                return "Landmark \"%1$@\" created"
            case .lookingAt:
                return "Looking at %1$@"
            case .teleportCoords:
                return "Teleporting to %1$@, %2$@, %3$@"
            case .teleportHome:
                return "Teleporting home"
            case .teleportTarget:
                return "Teleporting to %1$@"
            }
        }
    }

    static func usable(
        _ resolved: String, key: String
    ) -> String? {
        let trimmed = resolved
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        if trimmed.isEmpty || trimmed == key {
            return nil
        }
        return resolved
    }

    static func label(
        _ kind: Kind,
        surface: Surface = .composerNotice,
        resolve: (String) -> String
    ) -> String {
        _ = surface
        return usable(resolve(kind.key), key: kind.key)
            ?? kind.english
    }

    /// Positional substitution; surplus arguments are
    /// ignored and missing ones leave the placeholder
    /// visible rather than crashing dispatch.
    static func formatted(
        _ kind: Kind,
        arguments: [String] = [],
        surface: Surface = .composerNotice,
        resolve: (String) -> String
    ) -> String {
        var text = label(kind, surface: surface,
                         resolve: resolve)
        for (index, argument) in arguments.enumerated() {
            text = text.replacingOccurrences(
                of: "%\(index + 1)$@",
                with: argument
            )
        }
        return text
    }
}

/// Mirror cycle 881 (iOS): Auto-Pilot stop system
/// messages (Android 766da95b). Android stop sites --
/// floating chip, People/radar banners, /stop slash --
/// posted raw English "Auto-Pilot stopped", and a
/// follow stop posted "Stopped following"; they now
/// resolve `world_chat_status_autopilot_stopped`
/// (already on iOS as the slash notice, x11) and the
/// new `social_people_stopped_following` (x11 verbatim
/// in the catalog). iOS parameters: the single-window
/// radar banner Stop tap (44 pt touch target, safe
/// area) now posts the localized stopped message to
/// the status banner instead of stopping silently;
/// the radar follow toggle keeps its named
/// `shell.radar.stopped_following` message, so the
/// unnamed follow label is the seam for stop surfaces
/// without a resident name. Per-field English
/// degradation on blank or raw-key templates.
enum AutoPilotStopMessageLabels {
    static func autopilotStopped(template: String) -> String {
        usable(template, key: L10n.Shell.Chat
            .slashAutopilotStopped.rawValue)
            ?? "Auto-Pilot stopped"
    }

    static func autopilotStopped(locale: Locale) -> String {
        autopilotStopped(template: L10n.Shell.Chat
            .slashAutopilotStopped.localized(in: locale))
    }

    static func stoppedFollowing(template: String) -> String {
        usable(template, key: L10n.Shell.Radar
            .peopleStoppedFollowing.rawValue)
            ?? "Stopped following"
    }

    static func stoppedFollowing(locale: Locale) -> String {
        stoppedFollowing(template: L10n.Shell.Radar
            .peopleStoppedFollowing.localized(in: locale))
    }

    private static func usable(
        _ template: String, key: String
    ) -> String? {
        let trimmed = template.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty || trimmed == key {
            return nil
        }
        return template
    }
}
