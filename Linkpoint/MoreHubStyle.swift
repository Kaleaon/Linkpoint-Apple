// MoreHubStyle.swift — Mirror cycle 352 (STAGED, not landed)
//
// The Android More hub rebuild (`MoreScreens.kt`, blob
// `4af3a131…` at Android `d7557524`, commit `a60b1d1c`,
// v2.0.0.106) as SwiftUI: the `MoreSection` / `MoreScreen`
// inventory, the profile card, the 2-column quick-tile grid,
// and the sectioned list, with the 4-pack style tables
// (PIP_BOY / STARGATE_COMMAND / LIQUID_GLASS / M3_EXPRESSIVE).
// This leg (R4) is the fourth bounded piece of the §1c
// remainder (R1 SettingsThemeStyle staged cycle 349; R2
// AppearancePicker staged cycle 350; R3 PeopleScreens staged
// cycle 351; R5 DesignPackShells + Root dispatch + CRT riders
// follows). Local diff +431/−34, 7 hunks: imports, imports,
// theme imports, `MoreSection` + `MoreScreen` rework, hub
// rebuild, CRT collect, CRT pass-through.
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - dp == pt for layout (1:1). The hub is a SwiftUI
//   `ScrollView` + `LazyVStack` in `MoreHubView`, not a Compose
//   `LazyColumn` — same order (profile card → quick tiles →
//   sections) and same spacing (content padding 12, inter-item
//   spacing = hub spacing, coerced to >= 10).
// - `MaterialTheme.shapes.large` is the pack `cornerLarge` and
//   `shapes.medium` / `shapes.small` are `cornerMedium` /
//   `cornerSmall` (the same mapping `LayoutPackTile` and the R3
//   leg already use). The 4-pack radii in the R4 tables are
//   absolute pt values (profile 3/4/26/24, tile 2/4/20/18,
//   section 3/4/22/20) — they do NOT come from the pack's own
//   corner values (Pip-Boy's `cornerLarge` is 4, but its
//   profile radius is 3).
// - `SettingsThemeStyle.formatTitle` is NOT ported: live iOS
//   already carries the exact rule as
//   `LinkpointTheme.header(_:)` (uppercase iff
//   `layout.uppercaseHeaders`), so tile titles go through
//   `theme.header(_:)` — V-916.1 is answered for R4 by the live
//   helper, not by a new function (D352-4).
// - `SettingsThemeStyle.listSpacing` IS used for the hub
//   spacing — it is staged in cycle 349, so this leg lands
//   after 349 in the queue order (338 → … → 349 → 350 → 351 →
//   352); the vectors assert the dependency.
// - `ThemedSectionTitle` (Android, `ThemedToolChrome.kt:831`)
//   is ported as `MoreSectionTitleView`: same mark table
//   (LCARS 18x8 pill in secondary; ORBITAL 10x10 dot in
//   primary; LEFT_RAIL 3x14 bar in primary; BOTTOM_TERMINAL
//   ">" in primary; BOTTOM_EDITORIAL 4 pt spacer + outline
//   divider below), same casing rule, same labelLarge text
//   (14 pt semibold, `headerLetterSpacing`). There is no live
//   iOS section-title helper — this one is new (D352-5).
// - Material icons are translated to SF Symbols (mapping
//   table in the LANDING-NOTE); the mapping is an iOS
//   translation choice, and SF Symbol availability is a
//   first-Xcode-build check item.
// - Presence: the profile card reads
//   `host.session.presenceConfig` on Android
//   (`MoreScreens.kt:234`, `PresenceStatus` labels "Online" /
//   "Away" / "Busy (Do Not Disturb)" from
//   `core/tools/PresenceAndAo.kt:10`). Live presence is
//   BLOCKED ON BASE (no `presenceConfig` / `setPresence`),
//   so `MoreHubView` takes `presenceStatus` as an explicit
//   parameter — the host supplies the real status once base
//   lands it. No placeholder default is invented (D352-2).
// - CRT (D352-1, R5 rider): the hub tables carry NO
//   CRT-dependent values; R4's only CRT change is the
//   pass-through of `host.crtEffectsEnabled` into
//   `AppearanceSettingsPanel` (`MoreScreens.kt:808,816-817`),
//   which has no iOS host pref and no iOS panel to receive
//   it — so it is NOT staged here. The statics take no CRT
//   flag and the view takes none; the toggle wiring waits
//   for R5 with the host pref, same stance as D350-1/D351-1.
// - MOUNT (D352-3): iOS has NO More hub view — zero "More"
//   mentions in live `AppearanceViews.swift` / `Theme.swift` /
//   `RadarParity.swift`, and no file named *More* in the
//   remote Apple tree (350 entries). This file is staged
//   UNMOUNTED: `MoreHubView` is the hub a future More host
//   composes; no patch is staged — there is no live file to
//   patch into. The coordinator decides the host.
// - No movement, no dispatch, no `setMovement`: the R4 diff
//   contains no forward/back verb ("Movement pad" is only a
//   subtitle string on the CONTROLS entry). Forward/back
//   behaviour is unchanged — there is none on iOS to change.
//   V-910.1 is held: no chat-bar geometry is defined or
//   touched here.
// - No chat-bar geometry lives here. The V-910.1 correction
//   from cycle 348 (LCARS chat-bar inputShape 20/10/20/10,
//   feed 16/8/8/8) is untouched by this piece and is NOT
//   redefined: the staged `WorldChatBarGeometry.swift`
//   (cycle 348) already carries the source values. Do not
//   regress it.
//
// SOURCE PINS (fresh this leg, gh.py reads only):
// - `MoreScreens.kt` blob
//   `4af3a13174960ac511ec1173c9be0203259113f9` (63,386 B,
//   1,293 lines; git-blob SHA recomputed locally, MATCH).
//   Parent blob
//   `74613d7bafe38a77a1e54ac8d8372d81c9adc744` (43,455 B,
//   896 lines, MATCH). Local diff +431/−34 (the compare is
//   authoritative); 7 hunks.
// - `SettingsThemeStyle.kt` blob
//   `28b87d21bab361ff6e01efa1bed129aa6962ecb1` (17,688 B):
//   `formatTitle` = uppercase iff `uppercaseHeaders` (:83);
//   `listSpacing` PIP_BOY 10 / STARGATE 12 / LIQUID + M3 14
//   (:86).
// - `ThemedToolChrome.kt` blob
//   `f86fefbb7ee86699b50aa080eaae02a036cfdd96` (43,596 B,
//   890 lines): `ThemedSectionTitle` at :831-890.
// - `PresenceAndAo.kt` blob
//   `983ef37b09264cc763f6e77f8c6354d93495f57d` (17,013 B,
//   454 lines): `PresenceStatus` labels at :10-13,
//   `PresenceConfig` at :29.
// - Live iOS `AppearanceViews.swift` blob
//   `245b706928145ad884dc3e0be6580a2610b9e854` (28,271 B,
//   649 lines, MATCH); `Theme.swift` blob
//   `ffb50572650e02f7f1beb4e3817d5731a42eb707` (41,921 B,
//   994 lines, MATCH); `RadarParity.swift` blob
//   `fef6527d29de07db6f3e172245926f93c0ac2aef` (40,755 B,
//   933 lines, MATCH); `LoginProfile.swift` blob
//   `2ff632280d6dbd1e84a6a2f4bb0fa896d0c85121` (7,221 B,
//   164 lines, MATCH); pbxproj blob
//   `bda7b232503de84480e1075b319f9e050eeda290` (89,405 B,
//   MATCH). Apple head `22510a82`, tree `610b9842`
//   (350 entries, not truncated).
import SwiftUI

// MARK: - Inventory

/// The three canonical More-hub sections matching
/// `navigation-taxonomy.v1.json` (`moreCategories`):
/// `worldAndAssets` ("World and Assets"),
/// `socialAndGrid` ("Social and Grid"),
/// `systemAndAccount` ("System and Account").
enum MoreSection: String, CaseIterable {
    case worldAndAssets
    case socialAndGrid
    case systemAndAccount

    var title: String {
        switch self {
        case .worldAndAssets: return "World and Assets"
        case .socialAndGrid: return "Social and Grid"
        case .systemAndAccount: return "System and Account"
        }
    }

    var titleKey: String {
        switch self {
        case .worldAndAssets: return "more_section_world_and_assets"
        case .socialAndGrid: return "more_section_social_and_grid"
        case .systemAndAccount: return "more_section_system_and_account"
        }
    }

    func localizedTitle(in locale: Locale) -> String {
        AppLocalization.string(titleKey, locale: locale)
    }

    /// Android `MoreScreen.entries.filter { it.section == section }`,
    /// in trunk order.
    var items: [MoreScreen] {
        MoreScreen.allCases.filter { $0.section == self }
    }
}

/// One More-hub destination — Android `MoreScreen`
/// (`MoreScreens.kt`, R4 hunk 3), reworked from a bare label
/// enum into label + shortTitle + subtitle + icon + section +
/// isQuickTile. Order is trunk head order; the four quick
/// tiles lead, `developerSettings` trails with no section
/// (hidden from the hub, as `showInMoreList = false` was).
enum MoreScreen: String, CaseIterable {
    case inventory
    case outfits
    case groups
    case gridSearch
    case gestures
    case assetUpload
    case controls
    case areaSearch
    case objects
    case parcel
    case experiences
    case regionEstate
    case sound
    case contacts
    case blocked
    case calendar
    case marketplace
    case settings
    case diagnostics
    case developerSettings

    /// Android `label`.
    var label: String {
        switch self {
        case .inventory: return "Inventory"
        case .outfits: return "Outfits, wear & shape"
        case .groups: return "Groups"
        case .gridSearch: return "Grid search"
        case .gestures: return "Gestures"
        case .assetUpload: return "Upload local assets"
        case .controls: return "Controls & keybindings"
        case .areaSearch: return "Area search"
        case .objects: return "Nearby objects"
        case .parcel: return "Land & parcel admin"
        case .experiences: return "Experiences"
        case .regionEstate: return "Region & estate"
        case .sound: return "Sound, voice & media"
        case .contacts: return "Contacts"
        case .blocked: return "Blocked & muted"
        case .calendar: return "Calendar event (.ics)"
        case .marketplace: return "Marketplace"
        case .settings: return "Settings & appearance"
        case .diagnostics: return "Diagnostics & bug reports"
        case .developerSettings: return "Developer settings"
        }
    }

    /// Android `shortTitle` — defaults to `label`; only the
    /// four quick tiles override it.
    var shortTitle: String {
        switch self {
        case .inventory: return "Inventory"
        case .outfits: return "Outfits"
        case .groups: return "Groups"
        case .gridSearch: return "Grid Search"
        default: return label
        }
    }

    /// Android `subtitle` — empty unless set.
    var subtitle: String {
        switch self {
        case .inventory: return "Folders, wearables & items"
        case .outfits: return "Looks, attachments & shape"
        case .groups: return "Notices, roles & tags"
        case .gridSearch: return "Places, people & events"
        case .gestures: return "Trigger animations, sounds & text"
        case .assetUpload: return "Import textures, sounds & animations"
        case .controls: return "Movement pad, camera & shortcuts"
        case .areaSearch: return "Find objects across the region"
        case .objects: return "Inspect, touch, sit or edit prims"
        case .parcel: return "Parcel info, media & access tools"
        case .experiences: return "Allowed, blocked & owned Experiences"
        case .regionEstate: return "Debug flags, access lists & top objects"
        case .sound: return "Audio mix, parcel stream & WebRTC"
        case .contacts: return "Saved resident notes & links"
        case .blocked: return "Manage muted residents & objects"
        case .calendar: return "Create & export in-world invites"
        case .marketplace: return "Shop Second Life Marketplace"
        case .settings: return "Themes, layout packs & graphics"
        case .diagnostics: return "Connection health, logs & reports"
        case .developerSettings: return ""
        }
    }

    var labelKey: String {
        switch self {
        case .inventory: return "more_inventory_label"
        case .outfits: return "more_outfits_label"
        case .groups: return "more_groups_label"
        case .gridSearch: return "more_grid_search_label"
        case .gestures: return "more_gestures_label"
        case .assetUpload: return "more_asset_upload_label"
        case .controls: return "more_controls_label"
        case .areaSearch: return "more_area_search_label"
        case .objects: return "more_objects_label"
        case .parcel: return "more_parcel_label"
        case .experiences: return "more_experiences_label"
        case .regionEstate: return "more_region_estate_label"
        case .sound: return "more_sound_label"
        case .contacts: return "more_contacts_label"
        case .blocked: return "more_blocked_label"
        case .calendar: return "more_calendar_label"
        case .marketplace: return "more_marketplace_label"
        case .settings: return "more_settings_label"
        case .diagnostics: return "more_diagnostics_label"
        case .developerSettings: return "more_developer_settings_label"
        }
    }

    var shortTitleKey: String {
        switch self {
        case .inventory: return "more_inventory_label"
        case .outfits: return "more_outfits_short"
        case .groups: return "more_groups_label"
        case .gridSearch: return "more_grid_search_short"
        default: return labelKey
        }
    }

    var subtitleKey: String? {
        switch self {
        case .inventory: return "more_inventory_subtitle"
        case .outfits: return "more_outfits_subtitle"
        case .groups: return "more_groups_subtitle"
        case .gridSearch: return "more_grid_search_subtitle"
        case .gestures: return "more_gestures_subtitle"
        case .assetUpload: return "more_asset_upload_subtitle"
        case .controls: return "more_controls_subtitle"
        case .areaSearch: return "more_area_search_subtitle"
        case .objects: return "more_objects_subtitle"
        case .parcel: return "more_parcel_subtitle"
        case .experiences: return "more_experiences_subtitle"
        case .regionEstate: return "more_region_estate_subtitle"
        case .sound: return "more_sound_subtitle"
        case .contacts: return "more_contacts_subtitle"
        case .blocked: return "more_blocked_subtitle"
        case .calendar: return "more_calendar_subtitle"
        case .marketplace: return "more_marketplace_subtitle"
        case .settings: return "more_settings_subtitle"
        case .diagnostics: return "more_diagnostics_subtitle"
        case .developerSettings: return nil
        }
    }

    func label(parcelMutationAvailable: Bool) -> String {
        if self == .parcel, !parcelMutationAvailable {
            return "Land & parcel info"
        }
        return label
    }

    func subtitle(parcelMutationAvailable: Bool) -> String {
        if self == .parcel, !parcelMutationAvailable {
            return "Parcel details & media (read-only)"
        }
        return subtitle
    }

    func labelKey(parcelMutationAvailable: Bool) -> String {
        if self == .parcel, !parcelMutationAvailable {
            return "more_parcel_read_only_label"
        }
        return labelKey
    }

    func subtitleKey(parcelMutationAvailable: Bool) -> String? {
        if self == .parcel, !parcelMutationAvailable {
            return "more_parcel_read_only_subtitle"
        }
        return subtitleKey
    }

    func localizedLabel(in locale: Locale, parcelMutationAvailable: Bool = true) -> String {
        AppLocalization.string(labelKey(parcelMutationAvailable: parcelMutationAvailable), locale: locale)
    }

    func localizedShortTitle(in locale: Locale) -> String {
        AppLocalization.string(shortTitleKey, locale: locale)
    }

    func localizedSubtitle(in locale: Locale, parcelMutationAvailable: Bool = true) -> String {
        guard let subtitleKey = subtitleKey(parcelMutationAvailable: parcelMutationAvailable) else { return "" }
        return AppLocalization.string(subtitleKey, locale: locale)
    }

    /// The Material icon translated to an SF Symbol (iOS
    /// translation choice — see the LANDING-NOTE mapping
    /// table; availability is a first-Xcode-build check).
    var sfSymbol: String {
        switch self {
        case .inventory: return "archivebox" // Inventory2
        case .outfits: return "hanger" // Checkroom
        case .groups: return "person.3" // Groups
        case .gridSearch: return "magnifyingglass" // Search
        case .gestures: return "mic.fill" // RecordVoiceOver
        case .assetUpload: return "square.and.arrow.up" // CloudUpload
        case .controls: return "gamecontroller.fill" // Gamepad
        case .areaSearch: return "antenna.radiowaves.left.and.right" // Radar
        case .objects: return "cube.fill" // ViewInAr
        case .parcel: return "mountain.2.fill" // Landscape
        case .experiences: return "sparkles" // Experiences
        case .regionEstate: return "building.columns.fill" // Region & Estate
        case .sound: return "speaker.wave.2.fill" // VolumeUp
        case .contacts: return "person.text.rectangle" // Contacts
        case .blocked: return "nosign" // Block
        case .calendar: return "calendar" // Event
        case .marketplace: return "bag" // Storefront / Marketplace
        case .settings: return "gear" // Settings
        case .diagnostics: return "ladybug.fill" // BugReport
        case .developerSettings: return "wrench.and.screwdriver" // Build
        }
    }

    /// Canonical `MoreSection` for every Apple `MoreScreen`, matching
    /// `navigation-taxonomy.v1.json` (including quick tiles and developer settings).
    var canonicalSection: MoreSection {
        switch self {
        case .inventory, .outfits, .gestures, .assetUpload,
             .areaSearch, .objects, .parcel, .experiences, .regionEstate:
            return .worldAndAssets
        case .groups, .gridSearch, .contacts, .blocked, .calendar, .marketplace:
            return .socialAndGrid
        case .controls, .sound, .settings, .diagnostics, .developerSettings:
            return .systemAndAccount
        }
    }

    /// Hub-list `section` — nil for the four quick tiles (rendered in the
    /// top quick-tile grid) and `developerSettings` (hidden from the hub).
    var section: MoreSection? {
        switch self {
        case .inventory, .outfits, .groups, .gridSearch,
             .developerSettings:
            return nil
        default:
            return canonicalSection
        }
    }

    /// Android `isQuickTile` — the four leading entries.
    var isQuickTile: Bool {
        switch self {
        case .inventory, .outfits, .groups, .gridSearch:
            return true
        default:
            return false
        }
    }

    /// The four quick tiles, in trunk order.
    static var quickTiles: [MoreScreen] {
        allCases.filter { $0.isQuickTile }
    }

    /// Every entry the hub lists: quick tiles plus the
    /// sectioned entries (16); `developerSettings` is
    /// excluded. (Quick tiles carry `section == nil`, so
    /// filtering on section alone undercounts.)
    static var listedScreens: [MoreScreen] {
        allCases.filter { $0 != .developerSettings }
    }

    /// Android testTag `more_item_<name.lowercase()>` —
    /// the Kotlin enum name in snake_case.
    var testTag: String {
        "more_item_" + MoreHubStyle.snakeCase(rawValue)
    }

    /// iOS routing table for every `MoreScreen` destination:
    /// all 17 destinations route directly to live native SwiftUI
    /// surfaces (including `areaSearch`, `objects`, and `blocked`),
    /// with unlanded core verbs capability-gated inside each host.
    var route: MoreScreenRoute {
        switch self {
        case .inventory: return .inventory
        case .outfits: return .outfits
        case .groups: return .groups
        case .gridSearch: return .gridSearch
        case .gestures: return .gestures
        case .assetUpload: return .assetUpload
        case .controls: return .controls
        case .areaSearch: return .areaSearch
        case .objects: return .objects
        case .parcel: return .parcel
        case .experiences: return .experiences
        case .regionEstate: return .regionEstate
        case .sound: return .sound
        case .contacts: return .contacts
        case .blocked: return .blocked
        case .calendar: return .calendar
        case .marketplace: return .marketplace
        case .settings: return .settings
        case .diagnostics: return .diagnostics
        case .developerSettings: return .developerSettings
        }
    }
}

/// Pure, testable iOS destination routing for `MoreScreen`.
enum MoreScreenRoute: Equatable {
    case inventory
    case outfits
    case groups
    case gridSearch
    case gestures
    case assetUpload
    case controls
    case areaSearch
    case objects
    case parcel
    case experiences
    case regionEstate
    case sound
    case contacts
    case blocked
    case calendar
    case marketplace
    case settings
    case diagnostics
    case developerSettings
    case unavailable(MoreScreen)
}

/// Honest unavailable-destination descriptor presented when a user
/// taps a `MoreScreen` destination, docked panel, or profile action
/// that does not have a live iOS capability yet.
struct UnavailableFeatureNotice: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let message: String
    let sfSymbol: String

    static let profile = UnavailableFeatureNotice(
        id: "profile",
        title: "Resident Profile",
        subtitle: "Bio, picks, groups & account details",
        message: "Resident profile viewing and editing is not available on iOS yet. You can still update your presence status and switch accounts from the Account Hub.",
        sfSymbol: "person.crop.circle"
    )

    static func forScreen(_ screen: MoreScreen) -> UnavailableFeatureNotice {
        let message: String
        switch screen {
        case .areaSearch:
            message = "Region-wide area search by object name and properties is not available on iOS yet."
        case .objects:
            message = "Nearby object inspection, sit-on-object, and prim editing are not available on iOS yet."
        case .blocked:
            message = "Managing server-synced muted residents and objects is not available on iOS yet."
        default:
            message = "\(screen.label) is not available on iOS yet."
        }
        return UnavailableFeatureNotice(
            id: screen.rawValue,
            title: screen.label,
            subtitle: screen.subtitle,
            message: message,
            sfSymbol: screen.sfSymbol
        )
    }

    static func forDockedPanel(_ panelId: String) -> UnavailableFeatureNotice {
        switch panelId {
        case "objects":
            return forScreen(.objects)
        case "area_search":
            return forScreen(.areaSearch)
        case "mute_list":
            return forScreen(.blocked)
        case "blacklist":
            return UnavailableFeatureNotice(
                id: "blacklist",
                title: "Asset Blacklist",
                subtitle: "Local derender & asset filtering",
                message: "Asset blacklisting and local object derendering are not available on iOS yet.",
                sfSymbol: "eye.slash"
            )
        default:
            let title = LpLayoutModel.def(panelId)?.title ?? panelId
            return UnavailableFeatureNotice(
                id: panelId,
                title: title,
                subtitle: "",
                message: "\(title) is not available on iOS yet.",
                sfSymbol: "square.dashed"
            )
        }
    }
}

/// The presence status the profile card shows — Android
/// `PresenceStatus` (`core/tools/PresenceAndAo.kt:10`).
/// The host supplies the real status (D352-2); there is no
/// `.unknown` case because the trunk has none.
enum MorePresenceStatus: String, CaseIterable {
    case online
    case away
    case busy

    /// Android `PresenceStatus.label`.
    var label: String {
        switch self {
        case .online: return "Online"
        case .away: return "Away"
        case .busy: return "Busy (Do Not Disturb)"
        }
    }

    /// Android `dotColor` (`MoreScreens.kt:298-301`):
    /// ONLINE → primary, AWAY → tertiary, BUSY → error.
    func dotColor(_ scheme: LinkpointScheme) -> Color {
        switch self {
        case .online: return scheme.primary.color
        case .away: return scheme.tertiary.color
        case .busy: return scheme.error.color
        }
    }

    /// Distinct SF Symbol shape per presence state (WCAG 2.2 SC 1.4.1 / G111):
    /// filled circle for Online, moon glyph for Away, minus-circle for Busy.
    var indicatorSystemImage: String {
        switch self {
        case .online: return "circle.fill"
        case .away: return "moon.fill"
        case .busy: return "minus.circle.fill"
        }
    }
}

/// Shape-encoded presence indicator driven by `MorePresenceStatus` so Online,
/// Away, and Busy states remain distinguishable without relying on color alone
/// (WCAG 2.2 SC 1.4.1 / G111 / G182). Draws a higher-contrast outline when
/// `linkpointDifferentiateWithoutColor` or high contrast is active.
struct MorePresenceIndicator: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.linkpointHighContrast) private var highContrast

    let status: MorePresenceStatus
    let size: CGFloat
    var borderWidth: CGFloat = 1.5
    var surfaceColor: Color

    private var emphasizeOutline: Bool {
        differentiateWithoutColor || highContrast || theme.highContrast
    }

    var body: some View {
        let outlineColor = emphasizeOutline ? theme.scheme.onSurface.color : surfaceColor
        let strokeWidth = emphasizeOutline ? max(borderWidth, 1.5) : borderWidth
        Image(systemName: status.indicatorSystemImage)
            .resizable()
            .scaledToFit()
            .foregroundStyle(status.dotColor(theme.scheme))
            .frame(width: size, height: size)
            .padding(1)
            .background(surfaceColor, in: Circle())
            .overlay {
                Circle().stroke(outlineColor, lineWidth: strokeWidth)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Style tables

/// One hub surface: a scheme role plus an alpha — the
/// Swift form of Android's `cs.<role>.copy(alpha = …)`.
struct MoreHubSurface: Equatable {
    enum Role: Equatable {
        case background
        case primary
        case primaryContainer
        case surfaceContainer
        case surfaceContainerLow
        case surfaceContainerHigh
    }

    var role: Role
    var alpha: CGFloat

    static let background = MoreHubSurface(role: .background, alpha: 1)
    static let surfaceContainer = MoreHubSurface(role: .surfaceContainer, alpha: 1)
    static let surfaceContainerLow = MoreHubSurface(role: .surfaceContainerLow, alpha: 1)
    static let surfaceContainerHigh = MoreHubSurface(role: .surfaceContainerHigh, alpha: 1)

    func color(_ scheme: LinkpointScheme) -> Color {
        let base: Color
        switch role {
        case .background: base = scheme.background.color
        case .primary: base = scheme.primary.color
        case .primaryContainer: base = scheme.primaryContainer.color
        case .surfaceContainer: base = scheme.surfaceContainer.color
        case .surfaceContainerLow: base = scheme.surfaceContainerLow.color
        case .surfaceContainerHigh: base = scheme.surfaceContainerHigh.color
        }
        return base.opacity(alpha)
    }
}

/// One hub card border — the Swift form of Android's
/// `BorderStroke(width, color)`.
struct MoreHubBorder: Equatable {
    enum Role: Equatable {
        case primary
        case onSurface
        case outlineVariant
    }

    var width: CGFloat
    var role: Role
    var alpha: CGFloat

    func color(_ scheme: LinkpointScheme) -> Color {
        let base: Color
        switch role {
        case .primary: base = scheme.primary.color
        case .onSurface: base = scheme.onSurface.color
        case .outlineVariant: base = scheme.outlineVariant.color
        }
        return base.opacity(alpha)
    }
}

/// The section-title mark — Android `ThemedSectionTitle`
/// (`ThemedToolChrome.kt:831-890`).
enum MoreSectionMark: Equatable {
    /// No mark (most chromes).
    case none
    /// LCARS: 18x8 pill in secondary.
    case pill
    /// ORBITAL_HUD: 10x10 dot in primary.
    case dot
    /// LEFT_RAIL: 3x14 bar in primary.
    case bar
    /// BOTTOM_TERMINAL: ">" text in primary.
    case chevronText
}

/// The R4 More-hub style tables as pure, testable statics.
enum MoreHubStyle {
    // MARK: Geometry (pt == dp, 1:1)

    /// `LazyColumn` content padding, horizontal + vertical.
    static let hubContentPadding: CGFloat = 12
    /// Quick-tile row spacing (8) and section column spacing (6).
    static let quickTileRowSpacing: CGFloat = 8
    static let sectionColumnSpacing: CGFloat = 6
    /// Quick-tile minimum height (68) and section-row minimum
    /// height (56).
    static let tileMinHeight: CGFloat = 68
    static let rowMinHeight: CGFloat = 56
    /// Profile avatar box (44) + icon (28) + presence dot (8).
    static let avatarBoxSize: CGFloat = 44
    static let avatarIconSize: CGFloat = 28
    static let presenceDotSize: CGFloat = 8
    /// Quick-tile icon box (36) + icon (20).
    static let tileIconBoxSize: CGFloat = 36
    static let tileIconSize: CGFloat = 20
    /// Section-row icon (22) and chevron (20).
    static let rowIconSize: CGFloat = 22
    static let chevronSize: CGFloat = 20
    /// Section divider leading inset (48).
    static let dividerLeadingInset: CGFloat = 48
    /// Profile row padding (14 horizontal, 12 vertical).
    static let profileRowHPadding: CGFloat = 14
    static let profileRowVPadding: CGFloat = 12
    /// Quick-tile padding (12 horizontal, 10 vertical) and
    /// section-row padding (14 horizontal, 10 vertical).
    static let tilePaddingH: CGFloat = 12
    static let tilePaddingV: CGFloat = 10
    static let rowPaddingH: CGFloat = 14
    static let rowPaddingV: CGFloat = 10
    /// Title/status row spacing (6) and row content spacing (12).
    static let titleStatusSpacing: CGFloat = 6
    static let rowContentSpacing: CGFloat = 12
    /// Quick-tile icon-box corner for LIQUID_GLASS /
    /// M3_EXPRESSIVE (12); other chromes use `cornerSmall`.
    static let tileIconBoxCornerRadius: CGFloat = 12
    /// Profile avatar-box corner for PIP_BOY / STARGATE_COMMAND
    /// (4); other chromes use a circle.
    static let avatarBoxCornerRadius: CGFloat = 4
    /// Section divider alpha (0.55) and row-chevron alpha (0.7).
    static let dividerAlpha: CGFloat = 0.55
    static let rowChevronAlpha: CGFloat = 0.7

    // MARK: Hub spacing

    /// `hubSpacing = SettingsThemeStyle.listSpacing(layout)`,
    /// coerced to >= 10 (`MoreScreens.kt:241`). Delegates to
    /// the cycle-349 staged `SettingsThemeStyle` — this leg
    /// lands after 349 in the queue order.
    static func hubSpacing(_ layout: LayoutPack) -> CGFloat {
        max(SettingsThemeStyle.listSpacing(layout), 10)
    }

    // MARK: Corner radii (absolute pt; else arms use the pack)

    /// `profileShape` (`MoreScreens.kt`, R4 hub hunk):
    /// PIP_BOY 3, STARGATE_COMMAND 4, LIQUID_GLASS 26,
    /// M3_EXPRESSIVE 24, else `cornerLarge`.
    static func profileCornerRadius(_ layout: LayoutPack) -> CGFloat {
        switch layout.navChrome {
        case .pipBoy: return 3
        case .stargateCommand: return 4
        case .liquidGlass: return 26
        case .m3Expressive: return 24
        default: return layout.cornerLarge
        }
    }

    /// `tileShape`: PIP_BOY 2, STARGATE_COMMAND 4,
    /// LIQUID_GLASS 20, M3_EXPRESSIVE 18, else `cornerMedium`.
    static func tileCornerRadius(_ layout: LayoutPack) -> CGFloat {
        switch layout.navChrome {
        case .pipBoy: return 2
        case .stargateCommand: return 4
        case .liquidGlass: return 20
        case .m3Expressive: return 18
        default: return layout.cornerMedium
        }
    }

    /// `sectionShape`: PIP_BOY 3, STARGATE_COMMAND 4,
    /// LIQUID_GLASS 22, M3_EXPRESSIVE 20, else `cornerMedium`.
    static func sectionCornerRadius(_ layout: LayoutPack) -> CGFloat {
        switch layout.navChrome {
        case .pipBoy: return 3
        case .stargateCommand: return 4
        case .liquidGlass: return 22
        case .m3Expressive: return 20
        default: return layout.cornerMedium
        }
    }

    // MARK: Surfaces

    /// `profileSurfaceColor`: PIP_BOY background,
    /// STARGATE_COMMAND surfaceContainer, LIQUID_GLASS
    /// surfaceContainerHigh α0.78, M3_EXPRESSIVE +
    /// else surfaceContainerHigh.
    static func profileSurface(_ navChrome: NavChrome) -> MoreHubSurface {
        switch navChrome {
        case .pipBoy: return .background
        case .stargateCommand: return .surfaceContainer
        case .liquidGlass:
            return MoreHubSurface(role: .surfaceContainerHigh, alpha: 0.78)
        default: return .surfaceContainerHigh
        }
    }

    /// `tileSurfaceColor`: PIP_BOY background,
    /// STARGATE_COMMAND surfaceContainerLow, LIQUID_GLASS
    /// surfaceContainer α0.74, M3_EXPRESSIVE + else
    /// surfaceContainer.
    static func tileSurface(_ navChrome: NavChrome) -> MoreHubSurface {
        switch navChrome {
        case .pipBoy: return .background
        case .stargateCommand: return .surfaceContainerLow
        case .liquidGlass:
            return MoreHubSurface(role: .surfaceContainer, alpha: 0.74)
        default: return .surfaceContainer
        }
    }

    /// `sectionSurfaceColor`: PIP_BOY background,
    /// STARGATE_COMMAND surfaceContainerLow, LIQUID_GLASS
    /// surfaceContainerLow α0.72, M3_EXPRESSIVE + else
    /// surfaceContainerLow.
    static func sectionSurface(_ navChrome: NavChrome) -> MoreHubSurface {
        switch navChrome {
        case .pipBoy: return .background
        case .stargateCommand: return .surfaceContainerLow
        case .liquidGlass:
            return MoreHubSurface(role: .surfaceContainerLow, alpha: 0.72)
        default: return .surfaceContainerLow
        }
    }

    /// `cardBorder`: PIP_BOY 1.25 pt primary α0.70,
    /// STARGATE_COMMAND 1.25 pt primary α0.48, LIQUID_GLASS
    /// 1 pt onSurface α0.20, M3_EXPRESSIVE 1 pt outlineVariant
    /// α0.7, else `borderWidth` in outlineVariant — or nil
    /// when the pack's border width is 0.
    static func cardBorder(_ layout: LayoutPack) -> MoreHubBorder? {
        switch layout.navChrome {
        case .pipBoy:
            return MoreHubBorder(width: 1.25, role: .primary, alpha: 0.70)
        case .stargateCommand:
            return MoreHubBorder(width: 1.25, role: .primary, alpha: 0.48)
        case .liquidGlass:
            return MoreHubBorder(width: 1, role: .onSurface, alpha: 0.20)
        case .m3Expressive:
            return MoreHubBorder(width: 1, role: .outlineVariant, alpha: 0.7)
        default:
            guard layout.borderWidth > 0 else { return nil }
            return MoreHubBorder(width: layout.borderWidth, role: .outlineVariant, alpha: 1)
        }
    }

    // MARK: Tile + avatar details

    /// Quick-tile icon-box background: PIP_BOY primary α0.16,
    /// else primaryContainer α0.72.
    static func tileIconBoxSurface(_ navChrome: NavChrome) -> MoreHubSurface {
        if navChrome == .pipBoy {
            return MoreHubSurface(role: .primary, alpha: 0.16)
        }
        return MoreHubSurface(role: .primaryContainer, alpha: 0.72)
    }

    /// Quick-tile icon-box corner: LIQUID_GLASS /
    /// M3_EXPRESSIVE 12, else the pack's `cornerSmall`.
    static func tileIconBoxCornerRadius(_ layout: LayoutPack) -> CGFloat {
        switch layout.navChrome {
        case .liquidGlass, .m3Expressive:
            return tileIconBoxCornerRadius
        default:
            return layout.cornerSmall
        }
    }

    /// Quick-tile icon tint is primary on PIP_BOY, else
    /// onPrimaryContainer.
    static func tileIconTintIsPrimary(_ navChrome: NavChrome) -> Bool {
        navChrome == .pipBoy
    }

    /// Profile avatar-box corner: 4 on PIP_BOY /
    /// STARGATE_COMMAND, else nil (a circle).
    static func avatarBoxCornerRadius(_ navChrome: NavChrome) -> CGFloat? {
        switch navChrome {
        case .pipBoy, .stargateCommand:
            return avatarBoxCornerRadius
        default:
            return nil
        }
    }

    /// Profile chevron tint is primary on PIP_BOY /
    /// STARGATE_COMMAND, else onSurfaceVariant.
    static func profileChevronTintIsPrimary(_ navChrome: NavChrome) -> Bool {
        switch navChrome {
        case .pipBoy, .stargateCommand:
            return true
        default:
            return false
        }
    }

    // MARK: Text rules

    /// The resident title: PIP_BOY wraps the uppercased
    /// account label in brackets (`"[ LABEL ]"`), other
    /// chromes use the label as written.
    static func residentTitle(accountLabel: String, navChrome: NavChrome) -> String {
        if navChrome == .pipBoy {
            return "[ \(accountLabel.uppercased()) ]"
        }
        return accountLabel
    }

    /// The presence status label, cased per the pack
    /// (`layout.uppercaseHeaders`) — the same rule as
    /// `LinkpointTheme.header(_:)`; the view passes
    /// `theme.layout.uppercaseHeaders`.
    static func presenceLabel(_ status: MorePresenceStatus, uppercaseHeaders: Bool) -> String {
        uppercaseHeaders ? status.label.uppercased() : status.label
    }

    // MARK: Section title (ThemedSectionTitle)

    /// The mark `ThemedSectionTitle` draws before the text.
    static func sectionMark(_ navChrome: NavChrome) -> MoreSectionMark {
        switch navChrome {
        case .lcarsSplitFrame: return .pill
        case .orbitalHud: return .dot
        case .leftRail: return .bar
        case .bottomTerminal: return .chevronText
        default: return .none
        }
    }

    /// The section-title text colour: secondary on LCARS,
    /// primary everywhere else.
    static func sectionTitleIsSecondary(_ navChrome: NavChrome) -> Bool {
        navChrome == .lcarsSplitFrame
    }

    /// BOTTOM_EDITORIAL draws a 4 pt spacer + an
    /// outlineVariant divider under the title.
    static func sectionTitleHasDivider(_ navChrome: NavChrome) -> Bool {
        navChrome == .bottomEditorial
    }

    // MARK: Helpers

    /// lowerCamel → snake_case (`gridSearch` →
    /// `grid_search`), for Android testTag parity.
    static func snakeCase(_ camel: String) -> String {
        var out = ""
        for ch in camel {
            if ch.isUppercase {
                out += "_"
                out += ch.lowercased()
            } else {
                out.append(ch)
            }
        }
        return out
    }
}

// MARK: - Section title view

/// Android `ThemedSectionTitle`
/// (`ThemedToolChrome.kt:831-890`) as SwiftUI: the pack mark
/// + the title in the pack's casing, with the
/// BOTTOM_EDITORIAL divider below.
struct MoreSectionTitleView: View {
    @Environment(\.linkpointTheme) private var theme

    let title: String

    var body: some View {
        let chrome = theme.layout.navChrome
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                sectionMark(chrome)
                #if canImport(UIKit)
                    Text(theme.header(title))
                        .linkpointFont(14, weight: .semibold)
                        .tracking(theme.layout.headerLetterSpacing)
                        .foregroundStyle(
                            MoreHubStyle.sectionTitleIsSecondary(chrome)
                                ? theme.scheme.secondary.color
                                : theme.scheme.primary.color
                        )
                        .accessibleLineLimit(1)
                        .linkpointHeading(.h2)
                #else
                    Text(theme.header(title))
                        .linkpointFont(14, weight: .semibold)
                        .tracking(theme.layout.headerLetterSpacing)
                        .foregroundStyle(
                            MoreHubStyle.sectionTitleIsSecondary(chrome)
                                ? theme.scheme.secondary.color
                                : theme.scheme.primary.color
                        )
                        .accessibleLineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h2)
                #endif
            }
            if MoreHubStyle.sectionTitleHasDivider(chrome) {
                Spacer()
                    .frame(height: 4)
                Divider()
                    .background(theme.scheme.outlineVariant.color)
            }
        }
    }

    @ViewBuilder
    private func sectionMark(_ chrome: NavChrome) -> some View {
        switch MoreHubStyle.sectionMark(chrome) {
        case .pill:
            RoundedRectangle(cornerRadius: 999)
                .fill(theme.scheme.secondary.color)
                .frame(width: 18, height: 8)
        case .dot:
            Circle()
                .fill(theme.scheme.primary.color)
                .frame(width: 10, height: 10)
        case .bar:
            Rectangle()
                .fill(theme.scheme.primary.color)
                .frame(width: 3, height: 14)
        case .chevronText:
            DirectionalIcon(.chevronForward)
                .linkpointFont(14, weight: .semibold)
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityHidden(true)
        case .none:
            EmptyView()
        }
    }
}

// MARK: - Hub view (staged unmounted — D352-3)

/// Searchable metadata for a destination in `UnifiedSettingsHubView`.
/// Shared between `MoreHubView` (inline settings deep-links) and
/// `UnifiedSettingsHubView` (live `.searchable` filtering).
struct SettingsSearchItem: Identifiable, Hashable {
    let destinationId: String
    /// English title/section: the search fallback that keeps an
    /// English query working in any locale (mirrors
    /// `MoreHubSearch.matches(screen:)`), and the catalog `en`
    /// value the keys below must carry.
    let title: String
    let subtitle: String
    let sectionTitle: String
    let titleKey: L10nKey
    let subtitleKey: L10nKey
    let sectionTitleKey: L10nKey
    let systemImage: String
    let keywords: [String]

    var id: String { destinationId }

    func localizedTitle(in locale: Locale) -> String {
        titleKey.localized(in: locale)
    }

    func localizedSubtitle(in locale: Locale) -> String {
        subtitleKey.localized(in: locale)
    }

    func localizedSectionTitle(in locale: Locale) -> String {
        sectionTitleKey.localized(in: locale)
    }

    func matches(query: String, locale: Locale = .current) -> Bool {
        MoreHubSearch.matchesTokens(
            query: query,
            fields: [
                title, subtitle, sectionTitle,
                localizedTitle(in: locale),
                localizedSubtitle(in: locale),
                localizedSectionTitle(in: locale),
            ] + keywords,
            locale: locale
        )
    }
}

/// Pure, testable search catalog and filter helpers for `MoreHubView`
/// and `UnifiedSettingsHubView`.
enum MoreHubSearch {
    /// Canonical searchable catalog for all 26 `SettingsDestination` entries.
    static let allSettingsItems: [SettingsSearchItem] = [
        SettingsSearchItem(
            destinationId: "appearance",
            title: "Appearance",
            subtitle: "Themes, palettes & layout packs",
            sectionTitle: "Appearance & Interface",
            titleKey: L10n.Shell.AppShell.appearance,
            subtitleKey: L10n.Shell.AppShell.appearanceSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAppearanceInterface,
            systemImage: "paintpalette.fill",
            keywords: ["theme", "palette", "color", "colour", "layout", "pack", "dark", "light", "pipboy", "lcars"]
        ),
        SettingsSearchItem(
            destinationId: "dockedLayout",
            title: "Docked layout",
            subtitle: "Opt-in multi-panel workspace on next login",
            sectionTitle: "Appearance & Interface",
            titleKey: L10n.Shell.AppShell.dockedLayout,
            subtitleKey: L10n.Shell.AppShell.dockedLayoutSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAppearanceInterface,
            systemImage: "rectangle.split.3x1",
            keywords: ["dock", "workspace", "panels", "multi-panel", "tabs", "desktop"]
        ),
        SettingsSearchItem(
            destinationId: "language",
            title: "Language",
            subtitle: "App language & script sharing",
            sectionTitle: "Appearance & Interface",
            titleKey: L10n.Shell.AppShell.language,
            subtitleKey: L10n.Shell.AppShell.languageSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAppearanceInterface,
            systemImage: "globe",
            keywords: ["locale", "translation", "english", "french", "japanese", "i18n"]
        ),
        SettingsSearchItem(
            destinationId: "accessibility",
            title: "Accessibility",
            subtitle: "Text scale, reduce motion & remaps",
            sectionTitle: "Appearance & Interface",
            titleKey: L10n.Shell.AppShell.accessibility,
            subtitleKey: L10n.Shell.AppShell.accessibilitySubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAppearanceInterface,
            systemImage: "accessibility",
            keywords: ["a11y", "voiceover", "font", "text size", "colourblind", "colorblind", "motion", "captions", "fov"]
        ),
        SettingsSearchItem(
            destinationId: "notifications",
            title: "Notifications",
            subtitle: "Alerts, IM badges & quiet hours",
            sectionTitle: "Notifications",
            titleKey: L10n.Shell.AppShell.notificationsTitle,
            subtitleKey: L10n.Shell.AppShell.notificationsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.notificationsTitle,
            systemImage: "bell.badge.fill",
            keywords: ["alerts", "bell", "dnd", "do not disturb", "im", "push", "badges"]
        ),
        SettingsSearchItem(
            destinationId: "connectionBackground",
            title: "Connection & Background",
            subtitle: "Auto-reconnect, background keep-alive & power",
            sectionTitle: "Connection & Background",
            titleKey: L10n.Shell.AppShell.sectionConnectionBackground,
            subtitleKey: L10n.Shell.AppShell.connectionBackgroundSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionConnectionBackground,
            systemImage: "wifi",
            keywords: ["network", "reconnect", "background", "battery", "power", "disconnect", "wifi"]
        ),
        SettingsSearchItem(
            destinationId: "graphics",
            title: "Graphics",
            subtitle: "Render backend, LOD, shadows, glow & motion",
            sectionTitle: "Graphics & Rendering",
            titleKey: L10n.Shell.AppShell.graphics,
            subtitleKey: L10n.Shell.AppShell.graphicsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionGraphicsRendering,
            systemImage: "sparkles",
            keywords: ["render", "metal", "filament", "lod", "shadows", "glow", "bloom", "draw distance", "fps", "water", "sky"]
        ),
        SettingsSearchItem(
            destinationId: "quickPrefs",
            title: "Quick-Prefs",
            subtitle: "Fast render & complexity adjustments",
            sectionTitle: "Graphics & Rendering",
            titleKey: L10n.Shell.AppShell.quickPrefs,
            subtitleKey: L10n.Shell.AppShell.quickPrefsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionGraphicsRendering,
            systemImage: "slider.horizontal.3",
            keywords: ["quick", "complexity", "render", "sliders", "fast", "draw distance", "avatar"]
        ),
        SettingsSearchItem(
            destinationId: "assetStreaming",
            title: "Asset streaming",
            subtitle: "Priority streaming & diagnostics",
            sectionTitle: "Graphics & Rendering",
            titleKey: L10n.Shell.AppShell.assetStreaming,
            subtitleKey: L10n.Shell.AppShell.assetStreamingSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionGraphicsRendering,
            systemImage: "arrow.down.circle",
            keywords: ["textures", "mesh", "bandwidth", "download", "streaming", "assets"]
        ),
        SettingsSearchItem(
            destinationId: "controls",
            title: "Controls",
            subtitle: "Movement pad, joystick & input settings",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.controls,
            subtitleKey: L10n.Shell.AppShell.controlsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "gamecontroller.fill",
            keywords: ["movement", "joystick", "gamepad", "controller", "keybindings", "keyboard", "input", "walk", "fly"]
        ),
        SettingsSearchItem(
            destinationId: "sound",
            title: "Sound, voice & media",
            subtitle: "Master volume, spatial audio & voice processing",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.soundVoiceMedia,
            subtitleKey: L10n.Shell.AppShell.soundSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "speaker.wave.3.fill",
            keywords: ["audio", "volume", "mute", "music", "parcel stream", "webrtc", "microphone", "ears", "sound", "voice", "media"]
        ),
        SettingsSearchItem(
            destinationId: "voiceModeration",
            title: "Voice moderation",
            subtitle: "Parcel voice moderation & audio processing",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.voiceModeration,
            subtitleKey: L10n.Shell.AppShell.voiceModerationSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "speaker.wave.2.fill",
            keywords: ["voice", "moderation", "parcel", "mute", "audio"]
        ),
        SettingsSearchItem(
            destinationId: "privacy",
            title: "Privacy",
            subtitle: "Nearby recording consent settings",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.privacy,
            subtitleKey: L10n.Shell.AppShell.privacySubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "hand.raised.fill",
            keywords: ["recording", "consent", "safety", "block", "mute"]
        ),
        SettingsSearchItem(
            destinationId: "paymentSecurity",
            title: "Payment security",
            subtitle: "Biometric confirmation for L$ payments",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.paymentSecurity,
            subtitleKey: L10n.Shell.AppShell.paymentSecuritySubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "faceid",
            keywords: ["biometric", "face id", "touch id", "passcode", "payment", "confirm", "security", "linden"]
        ),
        SettingsSearchItem(
            destinationId: "spendGuardrails",
            title: "Spend guardrails",
            subtitle: "Daily L$ cap, single-payment limit & alerts",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.spendGuardrails,
            subtitleKey: L10n.Shell.AppShell.spendGuardrailsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "shield.lefthalf.filled",
            keywords: ["spend", "guardrails", "limit", "cap", "daily", "linden", "payment", "budget", "duplicate"]
        ),
        SettingsSearchItem(
            destinationId: "messageRules",
            title: "Message rules",
            subtitle: "Omnifilter chat & alert rules",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AppShell.messageRules,
            subtitleKey: L10n.Shell.AppShell.messageRulesSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "line.3.horizontal.decrease.circle",
            keywords: ["omnifilter", "filter", "spam", "chat", "auto-reply", "rules", "triggers"]
        ),
        SettingsSearchItem(
            destinationId: "chatAutoReplace",
            title: "Auto-Replace chat keywords",
            subtitle: "Expand chat keywords automatically as you type",
            sectionTitle: "Controls, Voice & Privacy",
            titleKey: L10n.Shell.AutoReplace.rowTitle,
            subtitleKey: L10n.Shell.AutoReplace.enableSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
            systemImage: "text.badge.checkmark",
            keywords: ["autoreplace", "auto-replace", "abbreviations", "spelling", "chat", "firestorm", "xml", "keywords"]
        ),
        SettingsSearchItem(
            destinationId: "savedAccounts",
            title: "Saved accounts",
            subtitle: "Switch or remove saved logins",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.savedAccounts,
            subtitleKey: L10n.Shell.AppShell.savedAccountsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "person.2.fill",
            keywords: ["alts", "accounts", "login", "profiles", "switch", "credentials"]
        ),
        SettingsSearchItem(
            destinationId: "backupAndRestore",
            title: "Backup & restore",
            subtitle: "Export & selectively restore grids, profiles & settings",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.backupAndRestore,
            subtitleKey: L10n.Shell.AppShell.backupAndRestoreSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "externaldrive.badge.timemachine",
            keywords: ["backup", "restore", "export", "import", "migrate", "portable", "json", "settings", "grids", "profiles", "presets"]
        ),
        SettingsSearchItem(
            destinationId: "presence",
            title: "Presence & auto-reply",
            subtitle: "Online, Away & Busy messages",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.presenceAutoReply,
            subtitleKey: L10n.Shell.AppShell.presenceAutoReplySubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "person.crop.circle.badge.checkmark",
            keywords: ["status", "away", "busy", "online", "auto-response", "auto-reply", "teleport", "decline"]
        ),
        SettingsSearchItem(
            destinationId: "cache",
            title: "Cache",
            subtitle: "Storage usage & cache clearing",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.cache,
            subtitleKey: L10n.Shell.AppShell.cacheSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "internaldrive",
            keywords: ["storage", "disk", "clear", "textures", "space", "cleanup"]
        ),
        SettingsSearchItem(
            destinationId: "diagnostics",
            title: "Diagnostics",
            subtitle: "Live session metrics & health",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.diagnostics,
            subtitleKey: L10n.Shell.AppShell.diagnosticsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "waveform.path.ecg",
            keywords: ["health", "metrics", "ping", "fps", "connection", "session", "stats"]
        ),
        SettingsSearchItem(
            destinationId: "bugReports",
            title: "Bug reports",
            subtitle: "Crash logs & issue submission",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.bugReports,
            subtitleKey: L10n.Shell.AppShell.bugReportsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "ladybug.fill",
            keywords: ["crash", "issue", "feedback", "report", "logs"]
        ),
        SettingsSearchItem(
            destinationId: "helpAndAbout",
            title: "Help & About",
            subtitle: "Version, renderer info & support links",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.helpAndAbout,
            subtitleKey: L10n.Shell.AppShell.helpAndAboutSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "questionmark.circle",
            keywords: ["version", "about", "support", "docs", "credits", "license"]
        ),
        SettingsSearchItem(
            destinationId: "updates",
            title: "Updates",
            subtitle: "App version & update checks",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.updates,
            subtitleKey: L10n.Shell.AppShell.updatesSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "arrow.triangle.2.circlepath",
            keywords: ["upgrade", "release", "version", "check"]
        ),
        SettingsSearchItem(
            destinationId: "developerSettings",
            title: "Developer settings",
            subtitle: "Performance monitor HUD & render stats",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.developerSettings,
            subtitleKey: L10n.Shell.AppShell.developerSettingsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "wrench.and.screwdriver",
            keywords: ["dev", "debug", "hud", "performance", "monitor", "render stats", "fps", "overlay"]
        ),
        SettingsSearchItem(
            destinationId: "debugSettings",
            title: "Debug Settings",
            subtitle: "Search, edit & reset viewer flags",
            sectionTitle: "Account & System",
            titleKey: L10n.Shell.AppShell.debugSettings,
            subtitleKey: L10n.Shell.AppShell.debugSettingsSubtitle,
            sectionTitleKey: L10n.Shell.AppShell.sectionAccountSystem,
            systemImage: "slider.horizontal.below.square.and.square.filled",
            keywords: ["debug", "settings", "inspector", "registry", "flags", "reset", "defaults", "keys"]
        ),
    ]

    static let settingsByDestinationId: [String: SettingsSearchItem] = Dictionary(
        uniqueKeysWithValues: allSettingsItems.map { ($0.destinationId, $0) }
    )

    /// Settings-search normalize contract (session 1526, from the
    /// c752/c753 staged spec; Android settings-search parity):
    /// locale lowercase, canonical decomposition (NFD), strip
    /// U+0300...U+036F only. Marks outside that block stay
    /// distinct \u2014 dakuten (U+3099) is not folded away, unlike
    /// the previous `.diacriticInsensitive` folding. Category
    /// matching uses the localized section title supplied by the
    /// caller, never a raw key.
    static func normalize(_ text: String, locale: Locale = .current) -> String {
        let decomposed = text
            .lowercased(with: locale)
            .decomposedStringWithCanonicalMapping
        var scalars = String.UnicodeScalarView()
        for scalar in decomposed.unicodeScalars
            where !(0x0300 ... 0x036F).contains(scalar.value) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    static func normalizedTokens(
        from query: String,
        locale: Locale = .current
    ) -> [String] {
        normalize(query, locale: locale)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func matchesTokens(
        query: String,
        fields: [String],
        locale: Locale = .current
    ) -> Bool {
        let tokens = normalizedTokens(from: query, locale: locale)
        guard !tokens.isEmpty else { return true }
        let foldedFields = fields.map { normalize($0, locale: locale) }
        return tokens.allSatisfy { token in
            foldedFields.contains { $0.contains(token) }
        }
    }

    static func matchesSetting(
        destinationId: String,
        title: String,
        subtitle: String,
        sectionTitle: String,
        query: String,
        locale: Locale = .current
    ) -> Bool {
        let item = settingsByDestinationId[destinationId]
        let keywords = item?.keywords ?? []
        var fields = [title, subtitle, sectionTitle] + keywords
        if let item {
            fields += [
                item.title, item.subtitle, item.sectionTitle,
                item.localizedTitle(in: locale),
                item.localizedSubtitle(in: locale),
                item.localizedSectionTitle(in: locale),
            ]
        }
        return matchesTokens(
            query: query,
            fields: fields,
            locale: locale
        )
    }

    static func filterSettings(
        query: String,
        locale: Locale = .current
    ) -> [SettingsSearchItem] {
        guard !normalizedTokens(from: query, locale: locale).isEmpty else {
            return allSettingsItems
        }
        return allSettingsItems.filter { $0.matches(query: query, locale: locale) }
    }

    static func matches(
        screen: MoreScreen,
        query: String,
        locale: Locale = .current
    ) -> Bool {
        var fields = [
            screen.label,
            screen.shortTitle,
            screen.subtitle,
            screen.localizedLabel(in: locale),
            screen.localizedShortTitle(in: locale),
            screen.localizedSubtitle(in: locale),
        ]
        if let section = screen.section {
            fields.append(section.title)
            fields.append(section.localizedTitle(in: locale))
        }
        return matchesTokens(query: query, fields: fields, locale: locale)
    }

    static func filterQuickTiles(
        query: String,
        locale: Locale = .current
    ) -> [MoreScreen] {
        MoreScreen.quickTiles.filter { matches(screen: $0, query: query, locale: locale) }
    }

    static func filterSectionItems(
        _ section: MoreSection,
        query: String,
        locale: Locale = .current,
        marketplaceAvailable: Bool = true
    ) -> [MoreScreen] {
        section.items.filter { screen in
            if screen == .marketplace, !marketplaceAvailable {
                return false
            }
            return matches(screen: screen, query: query, locale: locale)
        }
    }
}

/// The R4 More hub as SwiftUI — the profile card, the
/// 2-column quick-tile grid, and the sectioned list, in trunk
/// order. The host supplies the account label, presence status,
/// and navigation callbacks.
struct MoreHubView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let accountLabel: String
    let presenceStatus: MorePresenceStatus
    var parcelMutationAvailable: Bool = false
    var marketplaceAvailable: Bool = false
    let onOpenProfile: () -> Void
    let onOpenScreen: (MoreScreen) -> Void
    var onOpenSettingsDestination: ((String) -> Void)?
    var onOpenMcpAgent: (() -> Void)?

    @State private var searchQuery: String = ""
    @State private var collapsedSections: Set<MoreSection> =
        MoreHubSectionCollapsePolicy.defaultCollapsedSections

    private var isSearching: Bool {
        !MoreHubSearch.normalizedTokens(from: searchQuery, locale: locale).isEmpty
    }

    private var filteredQuickTiles: [MoreScreen] {
        MoreHubSearch.filterQuickTiles(query: searchQuery, locale: locale)
    }

    private var filteredSections: [(section: MoreSection, items: [MoreScreen])] {
        MoreSection.allCases.compactMap { section in
            let items = MoreHubSearch.filterSectionItems(
                section,
                query: searchQuery,
                locale: locale,
                marketplaceAvailable: marketplaceAvailable
            )
            return items.isEmpty ? nil : (section, items)
        }
    }

    private var filteredSettingsMatches: [SettingsSearchItem] {
        guard isSearching else { return [] }
        return MoreHubSearch.filterSettings(query: searchQuery, locale: locale)
    }

    var body: some View {
        ScrollView {
            LazyVStack(
                alignment: .leading,
                spacing: MoreHubStyle.hubSpacing(theme.layout)
            ) {
                searchBar
                if !isSearching {
                    profileCard
                }
                if !filteredQuickTiles.isEmpty {
                    quickTilesView(filteredQuickTiles)
                }
                ForEach(filteredSections, id: \.section) { entry in
                    sectionBlock(entry.section, items: entry.items)
                }
                if !isSearching, let onOpenMcpAgent {
                    mcpAgentCard(onOpenMcpAgent)
                }
                if !filteredSettingsMatches.isEmpty {
                    settingsMatchesSection(filteredSettingsMatches)
                }
                if isSearching
                    && filteredQuickTiles.isEmpty
                    && filteredSections.isEmpty
                    && filteredSettingsMatches.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .accessibilityIdentifier("more_hub_search_empty")
                }
            }
            .padding(MoreHubStyle.hubContentPadding)
        }
        .background(theme.scheme.background.color)
    }

    // MARK: Search bar

    private var searchBar: some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.tileCornerRadius(layout)
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .linkpointFont(MoreHubStyle.chevronSize)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityHidden(true)
            TextField(L10n.Common.search.key, text: $searchQuery)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.onSurface.color)
                .frame(minHeight: 44)
                .accessibilityIdentifier("more_hub_search_field")
                // Bevel per-field adoption
                // (s2152): the More hub
                // search well in
                // MoreHubView
                // (more_hub_search_field)
                // takes the s2066
                // text-field bevel host
                // (sunken, rimless,
                // enabled forwarded --
                // this field is never
                // disabled), following
                // s2138-s2151 and
                // c1201-c1207. Applied on
                // the field itself so the
                // overlay matches the
                // well, with the
                // magnifier and clear
                // siblings outside it.
                // The s2063 gate keeps
                // every non-skeuomorph
                // pack on the existing
                // well unchanged; the
                // overlay is decorative
                // and hit-test-transparent,
                // so entry, filtering,
                // and the 44 pt touch
                // target are untouched.
                // Corner is the pack
                // cornerSmall floored at
                // 8 pt, 0 when the pack
                // geometry is rectangular.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .linkpointFont(MoreHubStyle.chevronSize)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Inventory.clearSearch.key)
                .accessibilityIdentifier("more_hub_search_clear")
            }
        }
        .padding(.horizontal, MoreHubStyle.rowPaddingH)
        .background(
            MoreHubStyle.sectionSurface(chrome).color(theme.scheme),
            in: RoundedRectangle(cornerRadius: radius)
        )
        .overlay {
            borderOverlay(layout: layout, radius: radius)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }

    // MARK: Profile card

    private var profileCard: some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.profileCornerRadius(layout)
        return Button(action: onOpenProfile) {
            HStack(spacing: MoreHubStyle.rowContentSpacing) {
                avatarBox(chrome)
                VStack(alignment: .leading, spacing: 2) {
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: MoreHubStyle.titleStatusSpacing,
                        verticalSpacing: 4
                    ) {
                        Text(MoreHubStyle.residentTitle(
                            accountLabel: accountLabel, navChrome: chrome
                        ))
                        .linkpointFont(.headline)
                        .fontWeight(.semibold)
                        .foregroundStyle(
                            chrome == .pipBoy
                                ? theme.scheme.primary.color
                                : theme.scheme.onSurface.color
                        )
                        .accessibleLineLimit(1)
                        HStack(spacing: MoreHubStyle.titleStatusSpacing) {
                            Circle()
                                .fill(presenceStatus.dotColor(theme.scheme))
                                .frame(
                                    width: MoreHubStyle.presenceDotSize,
                                    height: MoreHubStyle.presenceDotSize
                                )
                            Text(MoreHubStyle.presenceLabel(
                                presenceStatus,
                                uppercaseHeaders: layout.uppercaseHeaders
                            ))
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .accessibleLineLimit(1)
                        }
                    }
                    Text(L10n.Shell.More.myProfileBioPicksClassifieds.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibleLineLimit(1)
                }
                Spacer()
                DirectionalIcon(.chevronForward)
                    .linkpointFont(MoreHubStyle.chevronSize)
                    .foregroundStyle(
                        MoreHubStyle.profileChevronTintIsPrimary(chrome)
                            ? theme.scheme.primary.color
                            : theme.scheme.onSurfaceVariant.color
                    )
            }
            .padding(.horizontal, MoreHubStyle.profileRowHPadding)
            .padding(.vertical, MoreHubStyle.profileRowVPadding)
        }
        .buttonStyle(.linkpointFocusable(cornerRadius: radius))
        .background(
            MoreHubStyle.profileSurface(chrome).color(theme.scheme),
            in: RoundedRectangle(cornerRadius: radius)
        )
        .overlay {
            borderOverlay(layout: layout, radius: radius)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .accessibilityIdentifier("more_item_my_profile")
    }

    private func mcpAgentCard(_ action: @escaping () -> Void) -> some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.tileCornerRadius(layout)
        return Button(action: action) {
            HStack(spacing: MoreHubStyle.rowContentSpacing) {
                Image(systemName: "cpu")
                    .linkpointFont(MoreHubStyle.tileIconSize)
                    .foregroundStyle(theme.scheme.primary.color)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.Typed.ToolHub.mcpAgentTitle.key)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                    Text(L10n.Shell.Mcp.hubSubtitle.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                }
                Spacer()
                DirectionalIcon(.chevronForward)
                    .linkpointFont(MoreHubStyle.chevronSize)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            .padding(.horizontal, MoreHubStyle.rowPaddingH)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(
                MoreHubStyle.sectionSurface(chrome).color(theme.scheme),
                in: RoundedRectangle(cornerRadius: radius)
            )
            .overlay {
                borderOverlay(layout: layout, radius: radius)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
        }
        .buttonStyle(.linkpointFocusable(cornerRadius: radius))
        .accessibilityIdentifier("more_item_mcp_agent")
    }

    private func avatarBox(_ chrome: NavChrome) -> some View {
        let box = ZStack {
            (MoreHubStyle.avatarBoxCornerRadius(chrome) != nil
                ? AnyShape(RoundedRectangle(
                    cornerRadius: MoreHubStyle.avatarBoxCornerRadius(chrome)!
                ))
                : AnyShape(Circle()))
                .fill(theme.scheme.primaryContainer.color)
            Image(systemName: "person.crop.circle.fill")
                .linkpointFont(MoreHubStyle.avatarIconSize)
                .foregroundStyle(theme.scheme.onPrimaryContainer.color)
        }
        .frame(
            width: MoreHubStyle.avatarBoxSize,
            height: MoreHubStyle.avatarBoxSize
        )
        return box
    }

    // MARK: Quick tiles

    private func quickTilesView(_ tiles: [MoreScreen]) -> some View {
        let rows = tiles.chunked(into: 2)
        return VStack(spacing: MoreHubStyle.quickTileRowSpacing) {
            ForEach(rows.indices, id: \.self) { rowIndex in
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: MoreHubStyle.quickTileRowSpacing
                ) {
                    ForEach(rows[rowIndex], id: \.self) { tile in
                        quickTile(tile)
                    }
                }
            }
        }
        .accessibilityIdentifier("more_quick_tiles")
    }

    private func quickTile(_ tile: MoreScreen) -> some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.tileCornerRadius(layout)
        return Button {
            onOpenScreen(tile)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: MoreHubStyle.tileIconBoxCornerRadius(layout)
                    )
                    .fill(MoreHubStyle.tileIconBoxSurface(chrome)
                        .color(theme.scheme))
                    Image(systemName: tile.sfSymbol)
                        .linkpointFont(MoreHubStyle.tileIconSize)
                        .foregroundStyle(
                            MoreHubStyle.tileIconTintIsPrimary(chrome)
                                ? theme.scheme.primary.color
                                : theme.scheme.onPrimaryContainer.color
                        )
                }
                .frame(
                    width: MoreHubStyle.tileIconBoxSize,
                    height: MoreHubStyle.tileIconBoxSize
                )
                VStack(alignment: .leading, spacing: 0) {
                    Text(theme.header(tile.localizedShortTitle(in: locale)))
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .accessibleLineLimit(1)
                    Text(tile.localizedSubtitle(in: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibleLineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, MoreHubStyle.tilePaddingH)
            .padding(.vertical, MoreHubStyle.tilePaddingV)
            .frame(minHeight: MoreHubStyle.tileMinHeight)
        }
        .buttonStyle(.linkpointFocusable(cornerRadius: radius))
        .frame(maxWidth: .infinity)
        .background(
            MoreHubStyle.tileSurface(chrome).color(theme.scheme),
            in: RoundedRectangle(cornerRadius: radius)
        )
        .overlay {
            borderOverlay(layout: layout, radius: radius)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .accessibilityIdentifier(tile.testTag)
    }

    // MARK: Sections

    private func sectionBlock(_ section: MoreSection, items: [MoreScreen]) -> some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.sectionCornerRadius(layout)
        let expanded = MoreHubSectionCollapsePolicy.isExpanded(
            section,
            collapsedSections: collapsedSections,
            isSearching: isSearching
        )
        let visible = MoreHubSectionCollapsePolicy.visibleItems(
            section,
            items: items,
            collapsedSections: collapsedSections,
            isSearching: isSearching
        )
        return VStack(
            alignment: .leading,
            spacing: MoreHubStyle.sectionColumnSpacing
        ) {
            Button {
                guard !isSearching else { return }
                collapsedSections =
                    MoreHubSectionCollapsePolicy.toggled(
                        section, in: collapsedSections
                    )
            } label: {
                HStack(spacing: 8) {
                    MoreSectionTitleView(
                        title: section.localizedTitle(in: locale)
                    )
                    Spacer()
                    Image(
                        systemName: expanded
                            ? "chevron.up" : "chevron.down"
                    )
                    .linkpointFont(MoreHubStyle.chevronSize)
                    .foregroundStyle(
                        theme.scheme.onSurfaceVariant.color
                    )
                    .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusableRectangle)
            .accessibilityValue(
                expanded
                    ? L10n.Shell.Accessibility.stateExpanded
                    .localized(in: locale)
                    : L10n.Shell.Accessibility.stateCollapsed
                    .localized(in: locale)
            )
            .accessibilityIdentifier(
                "more_section_toggle_"
                    + MoreHubStyle.snakeCase(section.rawValue)
            )
            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(visible.indices, id: \.self) { index in
                        sectionRow(visible[index])
                        if index < visible.count - 1 {
                            Divider()
                                .background(theme.scheme.outlineVariant.color
                                    .opacity(MoreHubStyle.dividerAlpha))
                                .padding(.leading, MoreHubStyle.dividerLeadingInset)
                        }
                    }
                }
                .background(
                    MoreHubStyle.sectionSurface(chrome).color(theme.scheme),
                    in: RoundedRectangle(cornerRadius: radius)
                )
                .overlay {
                    borderOverlay(layout: layout, radius: radius)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius))
            }
        }
        .accessibilityIdentifier(
            "section_" + MoreHubStyle.snakeCase(section.rawValue)
        )
    }

    private func sectionRow(_ screen: MoreScreen) -> some View {
        Button {
            onOpenScreen(screen)
        } label: {
            HStack(spacing: MoreHubStyle.rowContentSpacing) {
                Image(systemName: screen.sfSymbol)
                    .linkpointFont(MoreHubStyle.rowIconSize)
                    .foregroundStyle(theme.scheme.primary.color)
                VStack(alignment: .leading, spacing: 0) {
                    Text(screen.localizedLabel(in: locale, parcelMutationAvailable: parcelMutationAvailable))
                        .linkpointFont(.body)
                        .accessibleLineLimit(1)
                    let localizedSub = screen.localizedSubtitle(
                        in: locale,
                        parcelMutationAvailable: parcelMutationAvailable
                    )
                    if !localizedSub.isEmpty {
                        Text(localizedSub)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .accessibleLineLimit(1)
                    }
                }
                Spacer()
                DirectionalIcon(.chevronForward)
                    .linkpointFont(MoreHubStyle.chevronSize)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color
                        .opacity(MoreHubStyle.rowChevronAlpha))
            }
            .padding(.horizontal, MoreHubStyle.rowPaddingH)
            .padding(.vertical, MoreHubStyle.rowPaddingV)
            .frame(minHeight: MoreHubStyle.rowMinHeight)
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .accessibilityIdentifier(screen.testTag)
    }

    // MARK: Settings search results

    private func settingsMatchesSection(_ items: [SettingsSearchItem]) -> some View {
        let layout = theme.layout
        let chrome = layout.navChrome
        let radius = MoreHubStyle.sectionCornerRadius(layout)
        return VStack(
            alignment: .leading,
            spacing: MoreHubStyle.sectionColumnSpacing
        ) {
            MoreSectionTitleView(title: L10n.Screen.settings.localized(in: locale))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    settingsMatchRow(items[index])
                    if index < items.count - 1 {
                        Divider()
                            .background(theme.scheme.outlineVariant.color
                                .opacity(MoreHubStyle.dividerAlpha))
                            .padding(.leading, MoreHubStyle.dividerLeadingInset)
                    }
                }
            }
            .background(
                MoreHubStyle.sectionSurface(chrome).color(theme.scheme),
                in: RoundedRectangle(cornerRadius: radius)
            )
            .overlay {
                borderOverlay(layout: layout, radius: radius)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
        }
        .accessibilityIdentifier("section_more_settings_search")
    }

    private func settingsMatchRow(_ item: SettingsSearchItem) -> some View {
        Button {
            if let onOpenSettingsDestination {
                onOpenSettingsDestination(item.destinationId)
            } else {
                onOpenScreen(.settings)
            }
        } label: {
            HStack(spacing: MoreHubStyle.rowContentSpacing) {
                Image(systemName: item.systemImage)
                    .linkpointFont(MoreHubStyle.rowIconSize)
                    .foregroundStyle(theme.scheme.primary.color)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.localizedTitle(in: locale))
                        .linkpointFont(.body)
                        .accessibleLineLimit(1)
                    Text(item.localizedSubtitle(in: locale))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibleLineLimit(1)
                }
                Spacer()
                DirectionalIcon(.chevronForward)
                    .linkpointFont(MoreHubStyle.chevronSize)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color
                        .opacity(MoreHubStyle.rowChevronAlpha))
            }
            .padding(.horizontal, MoreHubStyle.rowPaddingH)
            .padding(.vertical, MoreHubStyle.rowPaddingV)
            .frame(minHeight: MoreHubStyle.rowMinHeight)
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .accessibilityIdentifier("more_search_setting_\(item.destinationId)")
    }

    // MARK: Shared border

    @ViewBuilder
    private func borderOverlay(layout: LayoutPack, radius: CGFloat) -> some View {
        if let border = MoreHubStyle.cardBorder(layout) {
            RoundedRectangle(cornerRadius: radius)
                .stroke(border.color(theme.scheme), lineWidth: border.width)
        }
    }
}

// MARK: - Private helpers

private extension Array {
    /// Consecutive chunks of `size` (`quickTiles.chunked(2)`).
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [] }
        var out: [[Element]] = []
        var index = startIndex
        while index < endIndex {
            let next = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            out.append(Array(self[index ..< next]))
            index = next
        }
        return out
    }
}

/// Type-erased shape for the avatar box (rounded rect on
/// PIP_BOY / STARGATE_COMMAND, circle elsewhere).
private struct AnyShape: Shape {
    private let pathBuilder: (CGRect) -> Path

    init<S: Shape>(_ shape: S) {
        pathBuilder = { shape.path(in: $0) }
    }

    func path(in rect: CGRect) -> Path {
        pathBuilder(rect)
    }
}

// MARK: - MoreHubSectionCollapsePolicy (session 1674)

/// Android e2997c0d declutter slice 9: More hub sections
/// toggle from their headers and the system section starts
/// collapsed. iOS parameters: the system section is
/// `viewerSystem` (Settings & appearance, Diagnostics);
/// Settings stays reachable while collapsed (Android keeps
/// Settings as a quick tile — iOS quick tiles are Inventory/
/// Outfits/Groups/Grid search, so the Settings row itself
/// stays visible instead, disclosed). Searching forces
/// every section expanded so matches are never hidden
/// behind a collapsed header. The MCP agent card sits
/// outside the sections and stays visible, mirroring
/// Android's always-visible pending-outbox row.
enum MoreHubSectionCollapsePolicy {
    static let defaultCollapsedSections: Set<MoreSection> = [
        .systemAndAccount,
    ]

    static func isExpanded(
        _ section: MoreSection,
        collapsedSections: Set<MoreSection>,
        isSearching: Bool
    ) -> Bool {
        isSearching || !collapsedSections.contains(section)
    }

    static func visibleItems(
        _ section: MoreSection,
        items: [MoreScreen],
        collapsedSections: Set<MoreSection>,
        isSearching: Bool
    ) -> [MoreScreen] {
        if isExpanded(
            section,
            collapsedSections: collapsedSections,
            isSearching: isSearching
        ) {
            return items
        }
        return items.filter { $0 == .settings }
    }

    static func toggled(
        _ section: MoreSection,
        in collapsedSections: Set<MoreSection>
    ) -> Set<MoreSection> {
        var next = collapsedSections
        if next.contains(section) {
            next.remove(section)
        } else {
            next.insert(section)
        }
        return next
    }
}

// MARK: - SettingsHubSectionCollapsePolicy (session 1691)

/// Android e2997c0d declutter slice 12: Settings opens as
/// a scannable list of headers -- only Appearance starts
/// expanded, every other panel starts collapsed; search,
/// deep links, and header taps still reach every body.
/// iOS parameters: the hub is push-navigation sections of
/// destination rows (UnifiedSettingsHubView), not inline
/// panels, so the section ids are the hub's own
/// (appearance_interface leads, mirroring Android's
/// Appearance panel; there is no brand-header section).
/// Searching forces every section expanded so matches are
/// never hidden; a pending scroll target (deep link)
/// expands its panel section before scrolling.
enum SettingsHubSectionCollapsePolicy {
    static let defaultExpandedSectionId =
        "appearance_interface"

    static let defaultCollapsedSectionIds: Set<String> = [
        "settings_notifications_panel",
        "settings_connection_panel",
        "settings_graphics_panel",
        "controls_voice_privacy",
        "account_system",
    ]

    static func isExpanded(
        _ sectionId: String,
        collapsedSectionIds: Set<String>,
        isSearching: Bool
    ) -> Bool {
        isSearching
            || !collapsedSectionIds.contains(sectionId)
    }

    static func visibleRows<Row>(
        _ rows: [Row],
        sectionId: String,
        collapsedSectionIds: Set<String>,
        isSearching: Bool
    ) -> [Row] {
        if isExpanded(
            sectionId,
            collapsedSectionIds: collapsedSectionIds,
            isSearching: isSearching
        ) {
            return rows
        }
        return []
    }

    static func toggled(
        _ sectionId: String,
        in collapsedSectionIds: Set<String>
    ) -> Set<String> {
        var next = collapsedSectionIds
        if next.contains(sectionId) {
            next.remove(sectionId)
        } else {
            next.insert(sectionId)
        }
        return next
    }

    static func expanding(
        _ sectionId: String,
        in collapsedSectionIds: Set<String>
    ) -> Set<String> {
        var next = collapsedSectionIds
        next.remove(sectionId)
        return next
    }
}
