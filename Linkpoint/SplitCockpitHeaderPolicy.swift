import Foundation

// MARK: - Split cockpit routing, badges, header voice status,

// shell chrome (mirror cycle 548, Android PR #353)
//
// Origin: Linkpoint-Android PR #353 "Fix split cockpit
// routing, badges, voice status, and shell chrome" (merge
// 685a4ab47d96b89d561a1e47a53b53b75c1a153f, head bc7d1fff,
// base bfc2a50d, 9 files +280/-15). This is the iOS
// translation — touch, single-window phone/tablet, safe
// areas/notch, strict scene lifecycle; never the Android
// or macOS shell (no menu bar, no multi-window).
//
// Android semantics mirrored, as one bounded contract:
//  * Docked pane routing: SEARCH opens grid search (was
//    wrongly area search); OBJECTS keeps area search. The
//    world area-search chip opens OBJECTS when docked,
//    else the AREA_SEARCH more-destination.
//  * Docked tab unread badges: only CHAT and PEOPLE carry
//    counts (from the tab badges); pill label caps at
//    "99+", hidden at zero; the count is the tab's
//    accessibility value, the pill itself decorative.
//  * Cockpit reopen control: themed chip (label
//    "Cockpit"), 48 pt target, shown only wide (>= 840),
//    not zen, cockpit not already enabled.
//  * Global header voice status: label/icon/tone from the
//    voice session state with Android's exact precedence;
//    inline 48 pt button when secondary actions are not
//    collapsed, overflow menu item "Voice (<label>)" when
//    they are, nothing without a host; either opens the
//    voice controls sheet (large detent only).
//  * Shell chrome: PipBoy telemetry footer stays visible
//    on wide screens (hidden only by the keyboard);
//    Win95 menu-bar text flexes/truncates beside the
//    fixed header actions instead of pushing them out.
//  * Themed chip gains an optional trailing slot (the
//    badge pill) after its label.
//
// Credited, not duplicated: AdaptiveSplitCockpit.swift
// (cycle 348 pane tab model + header background — its
// 5-pane enum predates PEOPLE/INVENTORY/MAP/OBJECTS/
// PARCEL/SOUND and is NOT widened here; wiring adopts
// this policy's 10-pane routing), GridSearchView.swift,
// ChatLinkUnreadPolicy (unread counts), DesignPackShells
// header actions, cycle-527/537 voice policies (session
// identity/detach — this is only the header readout).
//
// Defects not copied: negative badge/speaker counts
// flowing through (clamped at zero), untrimmed active
// call label, fixed 9 pt badge text ignoring Dynamic
// Type (badge text scales, pill grows), voice flows
// collected conditionally on host presence (pure value
// inputs here; host loss dismisses the sheet), overflow
// voice item existing beside the inline button (exactly
// one placement), source-string contract tests.

/// Pure policy for PR #353's cockpit/header/chrome fixes.
enum SplitCockpitHeaderPolicy {
    // MARK: Docked panes and routing

    /// Android `SplitCockpitPane` (10 panes, order verbatim).
    enum Pane: String, CaseIterable, Equatable {
        case chat, people, inventory, map, search
        case outfits, voice, objects, parcel, regionEstate, sound

        var label: String {
            switch self {
            case .chat: return "Chat"
            case .people: return "People"
            case .inventory: return "Inventory"
            case .map: return "Map"
            case .search: return "Search"
            case .outfits: return "Outfits"
            case .voice: return "Voice"
            case .objects: return "Objects"
            case .parcel: return "Parcel"
            case .regionEstate: return "Region"
            case .sound: return "Sound"
            }
        }

        var tabIdentifier: String { "split_pane_tab_\(rawValue)" }
        var badgeIdentifier: String {
            "split_pane_tab_badge_\(rawValue)"
        }
    }

    /// What a docked pane mounts. SEARCH is grid search;
    /// OBJECTS is area search — the PR #353 split.
    enum Destination: Equatable {
        case chat, peopleHub, inventory, map, gridSearch
        case outfitsAppearance, voiceControls, areaSearch
        case parcelAdmin, regionEstate, sound
    }

    static func destination(for pane: Pane) -> Destination {
        switch pane {
        case .chat: return .chat
        case .people: return .peopleHub
        case .inventory: return .inventory
        case .map: return .map
        case .search: return .gridSearch
        case .outfits: return .outfitsAppearance
        case .voice: return .voiceControls
        case .objects: return .areaSearch
        case .parcel: return .parcelAdmin
        case .regionEstate: return .regionEstate
        case .sound: return .sound
        }
    }

    /// Android pads only VOICE and OBJECTS bodies by 10.
    static func bodyPadding(for pane: Pane) -> Double {
        (pane == .voice || pane == .objects) ? 10 : 0
    }

    /// World area-search chip: docked cockpit opens the
    /// OBJECTS pane; otherwise the more-destination.
    enum AreaSearchRoute: Equatable {
        case dockedPane(Pane)
        case moreDestination(String)
    }

    static func areaSearchRoute(
        cockpitDocked: Bool, hasPaneOpener: Bool
    ) -> AreaSearchRoute {
        if cockpitDocked && hasPaneOpener {
            return .dockedPane(.objects)
        }
        return .moreDestination("AREA_SEARCH")
    }

    // MARK: Tab unread badges

    /// Only CHAT and PEOPLE carry tab badges; every other
    /// pane is zero even if a count is supplied.
    static func badgeCount(
        for pane: Pane, chatUnread: Int, peopleUnread: Int
    ) -> Int {
        switch pane {
        case .chat: return max(0, chatUnread)
        case .people: return max(0, peopleUnread)
        default: return 0
        }
    }

    /// Android `formatShellBadgeCount`: nil at zero,
    /// "99+" above 99.
    static func badgeLabel(count: Int) -> String? {
        if count <= 0 { return nil }
        if count > 99 { return "99+" }
        return String(count)
    }

    struct BadgePlan: Equatable {
        var visible: Bool
        var label: String?
        /// VoiceOver value on the tab itself; the pill is
        /// decorative and hidden from accessibility.
        var accessibilityValue: String?
        var identifier: String
        var minSize: Double
        var horizontalPadding: Double
        var verticalPadding: Double
        /// Selected tab: primary/onPrimary; else
        /// primaryContainer/onPrimaryContainer.
        var usesSelectedColors: Bool
        var pillHiddenFromAccessibility: Bool
    }

    static func badgePlan(
        for pane: Pane, chatUnread: Int, peopleUnread: Int,
        isSelected: Bool
    ) -> BadgePlan {
        let count = badgeCount(for: pane, chatUnread: chatUnread,
                               peopleUnread: peopleUnread)
        let label = badgeLabel(count: count)
        return BadgePlan(
            visible: label != nil,
            label: label,
            accessibilityValue: count > 0
                ? "\(count) unread" : nil,
            identifier: pane.badgeIdentifier,
            minSize: 16, horizontalPadding: 4, verticalPadding: 1,
            usesSelectedColors: isSelected,
            pillHiddenFromAccessibility: true
        )
    }

    /// Themed chip trailing slot: present only with a
    /// badge, after the label, never part of the chip's
    /// accessibility label.
    static func chipHasTrailingBadge(_ plan: BadgePlan) -> Bool {
        plan.visible
    }

    // MARK: Cockpit reopen control

    struct ReopenPlan: Equatable {
        var visible: Bool
        var label: String
        var accessibilityLabel: String
        var identifier: String
        var minTarget: Double
        var edgePadding: Double
        var themed: Bool
    }

    /// Wide (>= 840 pt, iPad regular width), not zen,
    /// cockpit not already enabled. Themed chip, 48 pt,
    /// trailing safe-area edge.
    static func reopenPlan(
        isZen: Bool, availableWidth: Double,
        cockpitEnabled: Bool
    ) -> ReopenPlan {
        ReopenPlan(
            visible: !isZen && availableWidth >= 840
                && !cockpitEnabled,
            label: "Cockpit",
            accessibilityLabel: "Open split-screen cockpit",
            identifier: "split_cockpit_expand",
            minTarget: 48, edgePadding: 8, themed: true
        )
    }

    // MARK: Header voice status

    enum VoiceState: Equatable {
        case idle, connecting, connected, closing, failed, closed
    }

    struct VoiceInputs: Equatable {
        var state: VoiceState = .idle
        var speakingCount: Int = 0
        var microphoneMuted: Bool = false
        var listenOnly: Bool = false
        var moderatorMuted: Bool = false
        var pttEnabled: Bool = false
        var pttActive: Bool = false
        var activeCallLabel: String?
    }

    static func voiceState(from sessionState: VoiceSessionStateValue) -> VoiceState {
        switch sessionState {
        case .idle: return .idle
        case .connecting: return .connecting
        case .connected: return .connected
        case .closing: return .closing
        case .failed: return .failed
        case .closed: return .closed
        }
    }

    static func voiceInputs(
        sessionState: VoiceSessionStateValue,
        speakingCount: Int,
        microphoneMuted: Bool,
        listenOnly: Bool,
        moderatorMuted: Bool,
        pttEnabled: Bool = false,
        pttActive: Bool = false,
        activeCallLabel: String? = nil
    ) -> VoiceInputs {
        VoiceInputs(
            state: voiceState(from: sessionState),
            speakingCount: max(0, speakingCount),
            microphoneMuted: microphoneMuted,
            listenOnly: listenOnly,
            moderatorMuted: moderatorMuted,
            pttEnabled: pttEnabled,
            pttActive: pttActive,
            activeCallLabel: activeCallLabel
        )
    }

    @MainActor
    static func voiceInputs(from store: VoiceStore) -> VoiceInputs {
        voiceInputs(
            sessionState: store.voiceSessionState,
            speakingCount: store.voiceParticipants.filter(\.speaking).count,
            microphoneMuted: store.microphoneMuted,
            listenOnly: store.voiceListenOnly,
            moderatorMuted: store.selfModeratorMuted,
            pttEnabled: false,
            pttActive: store.isPushToTalkActive,
            activeCallLabel: store.activeVoiceCallLabel
        )
    }

    /// Android label precedence, verbatim strings.
    static func voiceLabel(_ v: VoiceInputs) -> String {
        switch v.state {
        case .idle, .closed: return "Voice"
        case .connecting: return "Joining…"
        case .closing: return "Leaving…"
        case .failed: return "Voice Err"
        case .connected:
            let call = (v.activeCallLabel ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !call.isEmpty { return call }
            if v.moderatorMuted { return "Mod Muted" }
            if v.listenOnly { return "Listen" }
            if v.pttEnabled && !v.pttActive { return "PTT" }
            if v.speakingCount > 0 {
                return "Live (\(v.speakingCount))"
            }
            if v.microphoneMuted { return "Muted" }
            return "Live"
        }
    }

    enum VoiceIcon: Equatable {
        case call, micOff, mic, connecting, idle

        var systemImage: String {
            switch self {
            case .call: return "phone.fill"
            case .micOff: return "mic.slash.fill"
            case .mic: return "mic.fill"
            case .connecting: return "waveform"
            case .idle: return "mic"
            }
        }
    }

    static func voiceIcon(_ v: VoiceInputs) -> VoiceIcon {
        switch v.state {
        case .connected:
            let call = (v.activeCallLabel ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !call.isEmpty { return .call }
            if v.microphoneMuted || v.listenOnly
                || v.moderatorMuted
                || (v.pttEnabled && !v.pttActive) {
                return .micOff
            }
            return .mic
        case .connecting: return .connecting
        default: return .idle
        }
    }

    enum VoiceTone: Equatable {
        /// primaryContainer / primary / onPrimaryContainer.
        case live
        /// errorContainer / error / onErrorContainer.
        case failed
        /// surface / outlineVariant / onSurfaceVariant.
        case neutral
    }

    static func voiceTone(_ v: VoiceInputs) -> VoiceTone {
        let live = v.state == .connected
            && !v.microphoneMuted && !v.listenOnly
            && !v.moderatorMuted
            && (!v.pttEnabled || v.pttActive)
        if live { return .live }
        if v.state == .failed { return .failed }
        return .neutral
    }

    enum VoicePlacement: Equatable {
        case none
        case inlineButton
        case overflowMenuItem
    }

    struct VoiceHeaderPlan: Equatable {
        var placement: VoicePlacement
        var label: String
        var icon: VoiceIcon
        var tone: VoiceTone
        var accessibilityLabel: String
        var accessibilityValue: String
        var buttonIdentifier: String
        var menuItemIdentifier: String
        var menuItemLabel: String
        var minTarget: Double
        var sheetIdentifier: String
        /// ModalBottomSheet skipPartiallyExpanded -> the
        /// sheet offers the large detent only.
        var sheetLargeDetentOnly: Bool
        var sheetHorizontalPadding: Double
        var sheetBottomPadding: Double
    }

    /// No host: no button, no menu item, no sheet.
    /// Collapsed secondary actions: overflow item only.
    /// Otherwise: inline button only. Exactly one.
    static func voiceHeaderPlan(
        hostPresent: Bool, collapseSecondary: Bool,
        inputs: VoiceInputs
    ) -> VoiceHeaderPlan {
        let label = voiceLabel(inputs)
        let placement: VoicePlacement = !hostPresent ? .none
            : (collapseSecondary ? .overflowMenuItem
                : .inlineButton)
        return VoiceHeaderPlan(
            placement: placement, label: label,
            icon: voiceIcon(inputs), tone: voiceTone(inputs),
            accessibilityLabel: "Voice controls",
            accessibilityValue: label,
            buttonIdentifier: "topbar_voice_status_button",
            menuItemIdentifier: "topbar_voice_status_menu_item",
            menuItemLabel: "Voice (\(label))",
            minTarget: 48,
            sheetIdentifier: "topbar_voice_controls_sheet",
            sheetLargeDetentOnly: true,
            sheetHorizontalPadding: 12, sheetBottomPadding: 24
        )
    }

    /// Strict lifecycle: losing the host (logout /
    /// disconnect) dismisses an open voice sheet; a
    /// backgrounded scene keeps it for return.
    static func voiceSheetStaysOpen(
        hostPresent: Bool, sceneActive: Bool
    ) -> Bool {
        hostPresent
    }

    // MARK: Shell chrome

    /// PipBoy telemetry footer: visible wide and narrow;
    /// only the software keyboard hides it.
    static func pipBoyTelemetryVisible(
        isWide: Bool, keyboardVisible: Bool
    ) -> Bool {
        !keyboardVisible
    }

    static let pipBoyTelemetryIdentifier =
        "shell_pipboy_telemetry_bar"

    struct MenuBarTextPlan: Equatable {
        var flexibleWidth: Bool
        var maxLines: Int
        var truncatesTail: Bool
        /// Header actions keep their fixed size; the menu
        /// text yields first.
        var yieldsToHeaderActions: Bool
        var minWidth: Double
    }

    static let win95MenuBarTextPlan = MenuBarTextPlan(
        flexibleWidth: true, maxLines: 1, truncatesTail: true,
        yieldsToHeaderActions: true, minWidth: 0
    )
}
