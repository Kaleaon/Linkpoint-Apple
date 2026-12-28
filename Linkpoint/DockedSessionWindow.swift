// Linkpoint for iOS — O2 docked session window (desktop-overhaul
// scope §4 item 2).
//
// The SwiftUI adapter over the cycle-122 O1 `LayoutModel.swift`, the
// iOS mirror of linkpoint-pc remote main `ee11e998` (parent
// `80437970`, tree `52115e43`, committed 2026-12-04T07:54:29Z):
// `PcDockedWindow.kt` +604 (blob
// `ffe637a5593286d0fe23cb833443954f3f8ff530`), `PcLayoutModel.kt` +6/−1
// (blob `bd5a5260632a29d5bdab96aefa2c4a0edf2f597e` — the V-O2-9
// floatRect open-gate), `AppConfig.kt` +10 (blob
// `324331ed2a158e1fa99e68ae35937537bf4ffec5` — the
// `layout.docked.enabled` flag), `Main.kt` +151/−8 (blob
// `1a194f491128556f5e23c1d68c4cb3a00a8f866e` — wiring + the
// raisePanel re-read fix), `SelfTest.kt` +1404/−1062 (blob
// `cf102ba2abb7481ad9d2ad9507537da49344fdc9` —
// `runO2DockedWindowChecks`, 12 vectors V-O2-1..V-O2-12).
// Local reference: pc-seed `eb41fed` (same tree `52115e43`,
// same author date — the push recreated the commit, so the local
// sha differs while the content is identical).
//
// The model package stays SwiftUI-free (`LayoutModel.swift`); this
// file is the SwiftUI side of the boundary. The adapter never
// constructs panels: the shell builds every panel view exactly as
// today and hands the adapter a builders map (id -> () -> AnyView)
// plus display titles. The adapter only decides CONTAINERS: which
// view lives in which dock, which floats as a sheet, which sits in
// the MORE · LEGACY list — and it re-parents views between those
// containers as the model state changes (D-O2-3, D-O2-11 carried).
//
// TODO(first-Xcode-build): the O122.1 first-build pins apply here
// too — `@Published` + `@ObservedObject` wiring, the
// `Binding<DockedFloatingSheet?>` sheet dance, the
// `.task(id: proxy.size)` viewport update, and the segmented
// `Picker` inside the bottom chat dock. No Xcode compile on this
// VM — Apple proof pending.
//
// O5 AMENDMENT (mirror cycle 131, linkpoint-pc 67d11c48):
// `switchPack` + `chromePlacementFor` + the merge-save +
// the named-pack loader (`fromPropertiesForPack`) + the header
// quick-switcher row in `DockedSessionView` (Zen toggle +
// layout-pack menu Picker). The host's onChange on
// `appearanceLayoutKey` (LinkpointApp.swift) is the one handler
// both switcher surfaces drive (D-O5-5); the Appearance sheet's
// tile grid is the other surface. New first-build pins: the
// `@EnvironmentObject` bridge reads in `DockedSessionView` /
// `DockedSessionHost`, the menu `Picker` with a `Binding` whose
// setter calls `bridge.setLayout`, and the `.onChange(of:)`
// two-parameter form (already used for scenePhase in LinkpointApp).

import Foundation
import Observation
import SwiftUI

// MARK: - The docked-layout flag (V-O2-1)

// Docked layout (desktop overhaul O2, scope §4 item 2): the session
// window's docked (docked-panels) shape vs the tabbed shape. Default
// OFF — the overhaul never strands Joe without a working viewer
// (scope §9). Read once, at session-window build time; toggling
// takes effect at the next login, never mid-session (O2 D-O2-1 /
// D-O2-2 carried). The bridge stores it in AppConfig
// (`dockedLayoutEnabled`, `layout.docked.enabled`); iOS stores the
// same key in UserDefaults. There is no command-line override.
public enum DockedLayoutFlag {
    /// The flag key — identical on every shell, so the setting is
    /// portable (F122.6: keys are the model's, the store is the
    /// shell's choice).
    public static let key = "layout.docked.enabled"

    /// Pure read over a string store (the vector seam): a missing
    /// key loads false, only the literal "true" enables.
    public static func isEnabled(in store: [String: String]) -> Bool {
        store[key] == "true"
    }

    /// The live read. A missing key loads false; a non-string value
    /// (e.g. a Bool stored by an older build) also reads false —
    /// fail-closed to the tabbed shape, never to a half-docked one.
    public static func isEnabled(
        defaults: UserDefaults = .standard
    ) -> Bool {
        defaults.string(forKey: key) == "true"
    }

    /// The live write. Stored as the literal "true"/"false" so the
    /// value reads back through the same string path the bridge
    /// `.properties` file uses.
    public static func setEnabled(
        _ enabled: Bool, defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled ? "true" : "false", forKey: key)
    }
}

// MARK: - Panel homes (V-O2-4)

/// Where one panel lives in the docked window. The V-O2-4
/// tab-count-parity rule: every tab slot has exactly one home —
/// BASE / dock / corner / chat mode / floating sheet / legacy list —
/// and none maps NOWHERE.
public enum DockedPanelHome: Equatable {
    /// The 3D world, the BASE layer under everything.
    case base
    /// An open panel in a LEFT / RIGHT / BOTTOM dock.
    case docked
    /// The Map panel's compact form in the bottom-trailing corner
    /// (shown only while the full Map panel is closed).
    case corner
    /// The IM-mode content of the Chat panel (the Messages tab).
    case chatMode
    /// A floating panel: its home is the sheet it opens on raise.
    case floating
    /// A migrated panel (O2 set + O4 pass-2 set) that is closed:
    /// its home is the PANELS launcher — it raises on click
    /// (be19cf5b slice 7, O4 pass 2; the PC SelfTest maps it
    /// "LAUNCHER" the same way). A migrated panel WITH a builder
    /// is a launcher entry; one without falls through to the
    /// floating fallback below, so it still has a home.
    case launcher
    /// An unmigrated panel in the MORE · LEGACY list.
    case strip
    /// No home — a parity failure if any of the 25 tab ids maps here.
    case nowhere
}

/// The Chat panel's modes (spec §2). LOCAL is the local-chat tab
/// content, IM is the Messages tab content, GROUP is a chip + a
/// GROUPS raise button (the one groups list lives in the Groups
/// panel — O4-groups D-O4-groups-2 — so GROUP mode carries no
/// second list).
public enum DockedChatMode: String, CaseIterable {
    case local = "LOCAL"
    case im = "IM"
    case group = "GROUP"
}

/// One floating panel's sheet, for SwiftUI's `.sheet(item:)`.
/// The sheet's identity IS the panel id (D-O2-IOS-5): reopening
/// re-shows the same panel at its saved model rect — the iOS form
/// of the bridge's same-handle rule (D-O2-10).
public struct DockedFloatingSheet: Identifiable {
    public let id: String
    public init(id: String) { self.id = id }
}

/// Unified active sheet identity for `DockedSessionView`.
/// Backing both floating panel sheets and the MORE · LEGACY list
/// with a single `.sheet(item:onDismiss:)` avoids SwiftUI's
/// sibling-sheet presentation conflict and allows legacy selections
/// to hand off cleanly to floating sheets inside `onDismiss`.
public enum DockedActiveSheet: Identifiable, Equatable {
    case floating(String)
    case legacyList

    public var id: String {
        switch self {
        case .floating(let panelId):
            return "floating:\(panelId)"
        case .legacyList:
            return "legacyList"
        }
    }
}

/// Registration entry for a docked panel view builder, pairing its
/// lazy builder closure with metadata describing whether the built
/// view already owns a root `NavigationStack` (and whether a bare
/// view already supplies its own Close toolbar item).
public struct DockedPanelBuilder {
    public let ownsNavigationStack: Bool
    public let hasCloseToolbarItem: Bool
    public let build: () -> AnyView

    public init(
        ownsNavigationStack: Bool = false,
        hasCloseToolbarItem: Bool = false,
        build: @escaping () -> AnyView
    ) {
        self.ownsNavigationStack = ownsNavigationStack
        self.hasCloseToolbarItem = hasCloseToolbarItem
        self.build = build
    }
}

// MARK: - The O2 docked session window

/// The O2 docked session window (spec §2/§4).
///
/// Owns the docked root (the view that replaces the tabbed pane
/// when the flag is on) and the floating sheets. The session chrome
/// — header, TPV disclosure, sound strip, status line — stays the
/// shell's; the adapter never touches frame chrome (D-O2-7
/// carried).
///
/// - Parameters:
///   - initialState: the model state to render first (loaded from
///     UserDefaults by `loadLayoutState`, or the pack default).
///   - panelBuilders: one lazy builder per panel id. Registry ids
///     use the O1 ids ("chat", "friends", "radar", "map",
///     "world_3d", …); "chat.im" is the IM-mode content of the
///     Chat panel (the Messages tab); ids with no registry entry
///     (bridge extras added after O1, e.g. "asset_upload") land in
///     the legacy list under their title.
///   - titles: display titles per builder id (the tab titles the
///     shell already uses); the registry title is the fallback.
///   - onStateChange: called with the new state after every gesture
///     (persist + re-render); the shell wires it to
///     `saveLayoutState`.
///   - onRaiseGroups: called when the Chat panel's GROUP mode asks
///     for the Groups panel (the one list lives in the Groups panel
///     — O4-groups D-O4-groups-2 — so GROUP mode carries a chip +
///     a GROUPS raise button, not a second list).
@Observable
public final class DockedSessionWindow {
    /// The live layout model. The view reads `state` through
    /// Observation; the setter is private so every mutation flows
    /// through `transition(_:)` — a computed property cannot carry
    /// a `private set` accessor (Xcode 16.4 rejects it; Appetize
    /// run 128, step 11), so `state` itself is the stored property.
    public private(set) var state: LpLayoutState

    /// The Chat panel's mode (LOCAL / IM / GROUP).
    public var chatMode: DockedChatMode = .local

    /// The floating panel currently presented as a sheet, if any.
    /// iOS presents one sheet at a time (D-O2-IOS-4): the presented
    /// panel is the top of `floatingStack` that is open, floating,
    /// and visible (Zen off). The stack keeps raise order; raising
    /// moves a panel to the top, which is the iOS form of "raise
    /// brings to front" (the bridge shows all floating dialogs at
    /// once — a desktop affordance with no iOS equivalent).
    public private(set) var presentedFloatingId: String?

    /// Live floating panels, in raise order — one entry per floating
    /// panel id. A closed panel stays in this stack (hidden,
    /// undisposed) so reopening re-shows the SAME panel at its
    /// saved rect (D-O2-10 carried); the stack is cleared only by
    /// `disposeFloatingSheets()` at session close. This mirrors the
    /// bridge's `floating` handle map, whose `floatingCount()` also
    /// counts hidden handles.
    @ObservationIgnored public private(set) var floatingStack: [String] = []

    /// The live legacy list (rebuilt on every render).
    @ObservationIgnored public private(set) var legacyStripIds: [String] = []

    /// Built panel views, cached by id (builders run once, lazily —
    /// D-O2-9 carried).
    @ObservationIgnored private var built: [String: AnyView] = [:]

    @ObservationIgnored private let panelBuilders: [String: () -> AnyView]
    @ObservationIgnored private let navigationStackOwners: Set<String>
    @ObservationIgnored private let closeToolbarProviders: Set<String>
    @ObservationIgnored private let titles: [String: String]
    @ObservationIgnored private let onStateChange: (LpLayoutState) -> Void
    @ObservationIgnored private let onRaiseGroups: () -> Void

    /// Mirror cycle 1092 (Android 1bd79f81): canonical floater
    /// rects, separate from the transient viewport-clamped rects
    /// in `state`. A rotation / Split View shrink clamps only the
    /// displayed rect; expanding restores the canonical rect, and
    /// persistence always writes the canonical rect — a transient
    /// shrink never overwrites the saved desktop/tablet layout.
    @ObservationIgnored private var canonicalFloatRects: [String: LpRect]
    /// The viewport written with the canonical rects. It only
    /// grows: a transient shrink must not lower the saved
    /// viewport the loader clamps canonical rects against.
    @ObservationIgnored private var persistedViewport: LpViewport

    private static func canonicalRects(
        of state: LpLayoutState
    ) -> [String: LpRect] {
        var rects: [String: LpRect] = [:]
        for (id, panel) in state.panels {
            if panel.slot == .floating, let rect = panel.floatRectDp {
                rects[id] = rect
            } else if panel.prevSlot == .floating,
                      let rect = panel.prevFloatRectDp {
                rects[id] = rect
            }
        }
        return rects
    }

    public init(
        initialState: LpLayoutState,
        panelBuilders: [String: () -> AnyView],
        navigationStackOwners: Set<String> = [],
        closeToolbarProviders: Set<String> = [],
        titles: [String: String] = [:],
        onStateChange: @escaping (LpLayoutState) -> Void = { _ in },
        onRaiseGroups: @escaping () -> Void = {}
    ) {
        self.state = initialState
        self.panelBuilders = panelBuilders
        self.navigationStackOwners = navigationStackOwners
        self.closeToolbarProviders = closeToolbarProviders
        self.titles = titles
        self.onStateChange = onStateChange
        self.onRaiseGroups = onRaiseGroups
        self.canonicalFloatRects = Self.canonicalRects(of: initialState)
        self.persistedViewport = initialState.viewport
        rebuildLegacyStrip()
        syncFloatingPresentation()
    }

    public convenience init(
        initialState: LpLayoutState,
        panelBuilders: [String: DockedPanelBuilder],
        titles: [String: String] = [:],
        onStateChange: @escaping (LpLayoutState) -> Void = { _ in },
        onRaiseGroups: @escaping () -> Void = {}
    ) {
        self.init(
            initialState: initialState,
            panelBuilders: panelBuilders.mapValues(\.build),
            navigationStackOwners: Set(
                panelBuilders.compactMap { $0.value.ownsNavigationStack ? $0.key : nil }
            ),
            closeToolbarProviders: Set(
                panelBuilders.compactMap { $0.value.hasCloseToolbarItem ? $0.key : nil }
            ),
            titles: titles,
            onStateChange: onStateChange,
            onRaiseGroups: onRaiseGroups
        )
    }

    /// Whether the registered panel view for `id` already wraps its
    /// own root `NavigationStack` (false for bare views and
    /// placeholders).
    public func panelOwnsNavigationStack(_ id: String) -> Bool {
        navigationStackOwners.contains(id)
    }

    /// Whether a bare panel view for `id` already defines a
    /// cancellation Close toolbar item of its own.
    public func panelProvidesCloseButton(_ id: String) -> Bool {
        closeToolbarProviders.contains(id)
    }

    // ---- The 25 tab slots (V-O2-4) ----

    /// The 25 tab slots the bridge's Main.kt hands the adapter
    /// (V-O2-4's `o2TabIds`, verbatim order). Extended-gated panels
    /// (Messages/Friends/Groups) count with builders present, as
    /// Main.kt passes them when Extended. The iOS shell has no
    /// Main.kt tab list of its own yet — this list is the parity
    /// set the home assignment is checked against (C125.4).
    public static let tabIds: [String] = [
        "world_3d", "chat", "chat.im", "friends", "radar", "map",
        "offers", "groups", "transactions", "mute_list", "inventory",
        "search", "profile", "area_search", "blacklist",
        "animation_override", "poser", "photo_tools", "material_editor",
        "asset_upload", "settings", "automation", "text_mode", "camera",
        "voice",
    ]

    /// Panels migrated to a docked home in O2 (spec §2): chat
    /// (BOTTOM, with IM mode), friends (LEFT), radar (RIGHT),
    /// map (RIGHT/corner), world_3d (BASE), offers/settings/camera/
    /// voice (FLOATING) — plus the O4 pass-2 set (be19cf5b slice 7):
    /// profile, groups, transactions, search, inventory, mute_list,
    /// area_search, blacklist, animation_override, poser,
    /// photo_tools, material_editor, automation, text_mode. ONE
    /// source for the legacy list and the PANELS launcher — the
    /// iOS form of PcDockedWindow.migratedPanelIds()
    /// (PcDockedWindow.kt, be19cf5b slice 7). Everything else rides
    /// the legacy list until its O4 migration. asset_upload is NOT
    /// here: it stays in the strip (pass 3 migrates it later).
    public static let migratedIds: Set<String> = [
        "world_3d", "chat", "chat.im", "friends", "radar", "map",
        "teleport", "parcel", "region_estate", "objects", "notices",
        "offers", "settings", "camera", "voice",
        "profile", "groups", "transactions", "search", "inventory",
        "mute_list", "area_search", "blacklist", "animation_override",
        "poser", "photo_tools", "material_editor", "automation",
        "text_mode", "debug_settings",
    ]

    // ---- Panel construction (lazy + guarded, D-O2-9) ----

    /// Build (once) or return the cached view for `id`.
    ///
    /// D-O2-IOS-7 (guarded-builder drill, the M5.1 lesson,
    /// adapter-side): Swift view builders cannot throw at
    /// construction time the way Kotlin builders can, so there is
    /// no throwing-builder seam to catch. The guard that carries
    /// is the honest placeholder: a missing builder yields the
    /// "not available in this build" view in its slot, the window
    /// still opens, and the builder runs exactly once (cached —
    /// the portable half of V-O2-10). A builder that wants to
    /// report a failure returns the placeholder itself.
    public func panelView(id: String) -> AnyView {
        if let cached = built[id] { return cached }
        let def = LpLayoutModel.def(id)
        let title = titles[id] ?? def?.title ?? id
        let view: AnyView
        if let builder = panelBuilders[id] {
            view = builder()
        } else {
            view = AnyView(
                UnavailablePanelPlaceholderView(
                    title: title,
                    reason: def?.availability.unavailableReason
                )
            )
        }
        built[id] = view
        return view
    }

    // ---- Homes (V-O2-4) ----

    /// The home of one tab slot in the current state.
    ///
    /// Order matters (STRIP-first, then LAUNCHER, then the
    /// FLOATING fallback): a closed migrated panel's home is the
    /// PANELS launcher (O4 pass 2 — it raises on click), so the
    /// launcher arm sits between the strip check and the floating
    /// fallback, exactly as the PC SelfTest maps it
    /// (SelfTest.kt V-O2-4: STRIP → LAUNCHER → FLOATING). A
    /// closed migrated panel with no builder in this window is
    /// not a launcher entry, so it falls through to the floating
    /// fallback (its def floats) instead of NOWHERE. The live
    /// slot reads HIDDEN for every closed panel (O1 V-O1-6), so
    /// the FLOATING arm above cannot see it; the strip is checked
    /// first so unmigrated floating panels (teleport/parcel)
    /// still map to the strip, where the adapter hosts them today.
    public static func home(
        for id: String, in state: LpLayoutState,
        legacyStripIds: [String], launcherEntries: [String]
    ) -> DockedPanelHome {
        if id == "world_3d" { return .base }
        if id == "chat.im" { return .chatMode }
        let panelState = state.panels[id]
        if panelState?.open == true && panelState?.slot == .floating {
            return .floating
        }
        if id == "map" && panelState?.open == false { return .corner }
        if panelState?.open == true { return .docked }
        if legacyStripIds.contains(id) { return .strip }
        if launcherEntries.contains(id) { return .launcher }
        if LpLayoutModel.def(id)?.defaultSlot == .floating {
            return .floating
        }
        return .nowhere
    }

    /// The home of one tab slot in this window's current state.
    public func home(for id: String) -> DockedPanelHome {
        Self.home(
            for: id, in: state, legacyStripIds: legacyStripIds,
            launcherEntries: panelLauncherEntries()
        )
    }

    /// Every tab slot has exactly one home (V-O2-4): no NOWHERE.
    public func allTabIdsHaveHomes() -> Bool {
        Self.tabIds.allSatisfy { home(for: $0) != .nowhere }
    }

    // ---- The MORE · LEGACY list (D-O2-4) ----

    /// The legacy list (D-O2-4): every panel that has not migrated
    /// yet in O4, in registry order, plus any builder id with no
    /// registry entry (bridge extras added after O1). The list is
    /// labelled so Joe can see what is still tabbed; it shrinks
    /// panel by panel as O4 lands and disappears with the last
    /// panel. Panels that were never tabs (Notices, Teleport,
    /// Objects, Parcel, Cache, Diagnostics) are NOT here — they
    /// stay where they are today until their O4 migration reads
    /// their host (G-O2-1 carried).
    ///
    /// iOS form: a sheet with a List, not a tab strip — there is
    /// no tab-strip container in the iOS session window. The
    /// "MORE · LEGACY" button opens it; tapping a row raises the
    /// panel (D-O2-IOS-3).
    public static func legacyStripIds(
        builders: [String: () -> AnyView]
    ) -> [String] {
        // Include every unmigrated registry panel AND every registry panel
        // without a registered builder so no registered panel silently
        // disappears from both PANELS and MORE · LEGACY.
        let registryIds = LpLayoutModel.registry
            .filter { !migratedIds.contains($0.id) || builders[$0.id] == nil }
            .map { $0.id }
        let extraIds = builders.keys.filter { id in
            !migratedIds.contains(id) && LpLayoutModel.def(id) == nil
        }.sorted()
        return registryIds + extraIds
    }

    private func rebuildLegacyStrip() {
        legacyStripIds = Self.legacyStripIds(builders: panelBuilders)
    }

    /// The legacy list's index for `id`, or -1 when the panel is
    /// not in the list (the shell selects it there).
    public func legacyStripIndex(id: String) -> Int {
        legacyStripIds.firstIndex(of: id) ?? -1
    }

    // ---- The PANELS launcher (O4 pass 2, be19cf5b slice 7) ----

    /// The panels the PANELS launcher offers: every migrated panel
    /// (the `migratedIds` set) that has a builder in this window,
    /// in registry order, bridge extras last. Pure bookkeeping over
    /// `panelBuilders` + the registry — the iOS form of
    /// PcDockedWindow.panelLauncherEntries()
    /// (PcDockedWindow.kt, be19cf5b slice 7), selftest-pinned.
    /// In this shell build the entries are world_3d, map, chat,
    /// groups, inventory, settings, automation, text_mode, camera,
    /// voice, offers (the migrated ids with builders registered
    /// in LinkpointApp.panelBuilders()); the other migrated ids
    /// have no builder yet, so they are not offered — their
    /// builders land with their O4 panel hosts.
    public func panelLauncherEntries() -> [String] {
        let registryOrder = LpLayoutModel.registry
            .map { $0.id }
            .filter { Self.migratedIds.contains($0) }
        let extras = panelBuilders.keys
            .filter { Self.migratedIds.contains($0) && LpLayoutModel.def($0) == nil }
            .sorted()
        return (registryOrder + extras).filter { panelBuilders[$0] != nil }
    }

    /// Toggle a launcher panel: open panels close, closed panels
    /// raise (PcDockedWindow.togglePanelFromLauncher, be19cf5b
    /// slice 7). Raising a closed floating panel opens it in the
    /// model and presents its sheet (raisePanel); raising a
    /// closed docked panel opens it in its dock.
    public func togglePanelFromLauncher(_ id: String) {
        if state.panels[id]?.open == true {
            closePanel(id)
        } else {
            raisePanel(id)
        }
    }

    // ---- Docks (what the view renders) ----

    /// Open panels in a side dock, in stack order — the panels the
    /// view lays out at their `panelRect` frames.
    public func sideDockPanelIds(slot: LpDockSlot) -> [String] {
        LpLayoutModel.registry
            .filter { def in
                guard let ps = state.panels[def.id] else { return false }
                return ps.open && ps.slot == slot
            }
            .sorted { (state.panels[$0.id]?.stackIndex ?? 0)
                < (state.panels[$1.id]?.stackIndex ?? 0)
            }
            .map { $0.id }
    }

    /// Whether a panel id has a registered view builder in this window.
    public func hasBuilder(for id: String) -> Bool {
        panelBuilders[id] != nil
    }

    /// Open docked panels (LEFT / RIGHT / BOTTOM, excluding the
    /// Chat panel, which the view renders with its mode switcher).
    /// Unwired panels (no registered builder) are filtered out so
    /// placeholder chrome never renders in side docks.
    public func dockedPanelIds() -> [String] {
        (sideDockPanelIds(slot: .left) + sideDockPanelIds(slot: .right))
            .filter { $0 != "chat" && hasBuilder(for: $0) }
    }

    /// Whether the minimap corner shows: the Map panel is closed
    /// and a map builder exists. While the Map panel is open the
    /// corner stays empty — the full map is visible in the dock
    /// then, and the corner would duplicate it. The corner IS the
    /// map view, re-parented (spec §2: a view of the Map panel,
    /// not a second Map).
    public func showsMinimapCorner() -> Bool {
        state.panels["map"]?.open != true
            && panelBuilders["map"] != nil
            && !state.zen
    }

    // ---- Gestures (D-O2-11: every gesture is a model transition) ----

    private func transition(_ next: LpLayoutState, persist: Bool = true) {
        if next == state { return }
        if persist {
            // An explicit gesture that moves/floats a panel updates
            // its canonical rect; an unchanged rect is the transient
            // clamped one and keeps the canonical rect. Docking
            // discards the canonical rect (V-O1-4); closing keeps it
            // for reopen (V-O1-3).
            for (id, panel) in next.panels {
                if panel.slot == .floating, let rect = panel.floatRectDp {
                    if state.panels[id]?.slot != .floating
                        || state.panels[id]?.floatRectDp != rect {
                        canonicalFloatRects[id] = rect
                    }
                } else if panel.slot != .hidden {
                    canonicalFloatRects.removeValue(forKey: id)
                }
            }
            persistedViewport = LpViewport(
                widthPx: max(persistedViewport.widthPx, next.viewport.widthPx),
                heightPx: max(
                    persistedViewport.heightPx, next.viewport.heightPx
                )
            )
            state = next
            onStateChange(canonicalStateForPersistence(next))
        } else {
            state = next
        }
        rebuildLegacyStrip()
        syncFloatingPresentation()
    }

    /// The state persistence sees: canonical floater rects (and
    /// canonical previous rects for closed floaters) in place of
    /// any transient viewport-clamped rects, at the persisted
    /// (never-shrunk) viewport.
    private func canonicalStateForPersistence(
        _ next: LpLayoutState
    ) -> LpLayoutState {
        var persisted = next
        persisted.viewport = persistedViewport
        for (id, panel) in next.panels {
            guard let canonical = canonicalFloatRects[id] else { continue }
            var restored = panel
            if panel.slot == .floating {
                restored.floatRectDp = canonical
                restored.widthDp = canonical.widthDp
                restored.heightDp = canonical.heightDp
            } else if panel.prevSlot == .floating {
                restored.prevFloatRectDp = canonical
            } else {
                continue
            }
            persisted.panels[id] = restored
        }
        return persisted
    }

    /// Sheet presentation follows the model: the presented sheet
    /// is the top of the floating stack that is open, floating,
    /// and visible (Zen off). Docked/closed/hidden panels never
    /// present a sheet. Prunes stack entries whose panel left the
    /// floating world (docked or disposed) — closed panels stay,
    /// hidden, for reopening (D-O2-10).
    private func syncFloatingPresentation() {
        floatingStack = floatingStack.filter { id in
            guard let ps = state.panels[id] else { return false }
            // A closed floating panel keeps its stack entry (hidden
            // handle); a docked panel leaves the floating world.
            return ps.slot == .floating || ps.slot == .hidden
        }
        if state.zen {
            presentedFloatingId = nil
            return
        }
        presentedFloatingId = floatingStack.last { id in
            guard let ps = state.panels[id] else { return false }
            return ps.open && ps.slot == .floating
        }
    }

    /// The top floating panel id (the presented sheet), if any.
    public var topFloatingId: String? { presentedFloatingId }

    /// Open a panel (restores its previous slot — O1 V-O1-3).
    public func openPanel(_ id: String) {
        transition(LpLayoutModel.openPanel(state, id))
    }

    /// Close a panel (moves it to HIDDEN, keeps placement — O1
    /// V-O1-3). A floating panel closes through its sheet (hide,
    /// keep the stack entry for reopening); a docked panel closes
    /// in the model.
    public func closePanel(_ id: String) {
        if floatingStack.contains(id) {
            closeFloating(id)
        } else {
            transition(LpLayoutModel.closePanel(state, id))
        }
    }

    /// Float a panel at a rect (clamped to the viewport — O1
    /// V-O1-13).
    public func floatPanel(_ id: String, rect: LpRect) {
        transition(LpLayoutModel.floatPanel(state, id, rect))
        openFloating(id)
    }

    /// Dock a panel into a slot (float rect discarded — O1 V-O1-4).
    /// Docking drops the floating sheet entry (the panel is leaving
    /// the floating world; closing-to-HIDDEN is for closes, not
    /// docks — the view itself is re-parented by the next render).
    public func dockPanel(_ id: String, slot: LpDockSlot) {
        floatingStack.removeAll { $0 == id }
        transition(LpLayoutModel.dockPanel(state, id, slot))
    }

    /// Zen toggle (O1 §6): Zen never mutates panels, so toggling
    /// twice round-trips to the identical state by construction.
    public func toggleZen() {
        transition(LpLayoutModel.setZen(state, !state.zen))
    }

    /// O5 pack switch (spec §3.1 — the user-facing switcher; the
    /// theme half lives in the bridge, which drives this through the
    /// host's onChange on `appearanceLayoutKey`, so geometry lands
    /// with the theme re-resolve in the same runloop turn —
    /// D-O5-10's order in SwiftUI form). Steps: resolve (unknown ->
    /// polished, no throw); no-op when already on the pack; load
    /// the TARGET pack's stored state from UserDefaults (per-pack
    /// memory, D-O5-3) or its defaults on first use (D-O5-4);
    /// repair pass via `LpLayoutModel.applyPack`; transition
    /// (persists via onStateChange, syncs floating-sheet
    /// presentation, re-renders). Zen and the palette are
    /// session-level, not per-pack, so the current values are
    /// carried into the loaded state (D-O5-7, D-O5-9) — a switch in
    /// Zen stays in Zen, and the stored palette never clobbers the
    /// live one. Returns the new state. The bridge's layoutKey
    /// persist is the bridge's step (the adapter never touches the
    /// account file).
    @discardableResult
    public func switchPack(
        _ requestedKey: String,
        paletteKey: String? = nil,
        defaults: UserDefaults = .standard
    ) -> LpLayoutState {
        let key = LpLayoutModel.resolvedPackKey(requestedKey)
        if key == state.packKey { return state }
        let loaded = Self.loadLayoutState(
            packKey: key, viewport: state.viewport, defaults: defaults
        )
        // Step-4 repair pass (spec §3.1): applyPack is a no-op here
        // by construction — the forced loader already returns the
        // requested pack's state with clamped rects, and render()
        // reads live geometryFor() — but the call pins the
        // sequence, so a future geometry-record change that needs a
        // repair pass has its hook (C-O5-8).
        var carried = loaded
        carried.zen = state.zen
        carried.paletteKey = paletteKey ?? state.paletteKey
        let next = LpLayoutModel.applyPack(carried, key)
        // The loaded pack's rects are its canonical rects; the
        // outgoing pack's transient clamps do not carry over.
        canonicalFloatRects = Self.canonicalRects(of: next)
        transition(next)
        return state
    }

    /// The nav-chrome placement for a pack (spec §4.2): the adapter
    /// switches on the pack's `NavChrome` value, never the pack
    /// key, so a future pack lands in the table by construction.
    /// iOS has no movable toolbar component to re-home today — the
    /// header row is frame chrome (D-O5-8) and the chat bar is a
    /// panel — so this is the placement as data, pinned by V-O5-11;
    /// the component move waits on a toolbar component existing
    /// (C-O5-5). The iOS-only packs land by construction too
    /// (orbital → .orbitalHud, compact → .compactDock).
    ///
    /// Internal, not public: `LayoutPack` / `NavChrome` are internal
    /// theme types (Theme.swift), and a public method cannot use an
    /// internal type in its signature (Appetize run 128, step 11).
    func chromePlacementFor(_ pack: LayoutPack) -> NavChrome {
        pack.navChrome
    }

    /// Apply Zen visibility to the live view (spec §2): Zen ON
    /// hides every dock, floating sheet and the minimap corner;
    /// the header, status line and BASE stay. Zen OFF restores the
    /// exact pre-Zen state (the model was never mutated). On iOS
    /// this is a sync only — rendering is declarative, so there is
    /// no frame to re-lay out by hand (D-O2-IOS-6); the view
    /// re-renders from `state` on its own.
    public func applyZenToFrame() {
        syncFloatingPresentation()
    }

    // ---- Floating sheets (D-O2-10) ----

    /// Open (or re-show) the floating sheet for `id` at the
    /// model's rect. Closing hides the sheet and moves the panel
    /// to HIDDEN; reopening re-shows the SAME panel at its saved
    /// rect, with the view re-attached (it was re-parented into
    /// its dock while the sheet was hidden — D-O2-10). Returns
    /// false when the panel cannot float.
    @discardableResult
    public func openFloating(_ id: String) -> Bool {
        guard let def = LpLayoutModel.def(id), def.canFloat else {
            return false
        }
        _ = panelView(id: id)
        if !floatingStack.contains(id) {
            floatingStack.append(id)
        } else {
            // Raise to the top: the most recently raised panel is
            // the presented sheet (D-O2-IOS-5).
            floatingStack.removeAll { $0 == id }
            floatingStack.append(id)
        }
        syncFloatingPresentation()
        return true
    }

    /// Close a floating sheet to HIDDEN (never disposes the panel —
    /// the stack entry stays, hidden, for reopening).
    public func closeFloating(_ id: String) {
        transition(LpLayoutModel.closePanel(state, id))
    }

    /// The user swiped the presented sheet away. Only a real user
    /// dismissal closes the panel: the binding setter fires with
    /// nil while `presentedFloatingId` is still set, which a
    /// programmatic hide (Zen on, dock, model change) never does —
    /// the window clears `presentedFloatingId` itself first, so
    /// the setter never sees the change (D-O2-IOS-9). Guarded a
    /// second time on the live slot, so a Zen-driven dismissal
    /// can never close a panel by accident.
    public func sheetDismissed(_ id: String) {
        guard presentedFloatingId == id,
              state.panels[id]?.open == true,
              state.panels[id]?.slot == .floating,
              !state.zen else { return }
        closeFloating(id)
    }

    /// Drop every floating sheet entry at session close (D-O2-8 /
    /// D-O2-10). The views themselves are cached panel views, not
    /// windows — there is nothing to dispose; clearing the stack
    /// is the whole teardown.
    public func disposeFloatingSheets() {
        floatingStack.removeAll()
        syncFloatingPresentation()
    }

    /// Raise a panel: floating panels present their sheet, docked
    /// panels are already visible, legacy-list panels are selected
    /// in the list by the shell through `legacyStripIndex`.
    public func raisePanel(_ id: String) {
        guard state.panels[id] != nil else { return }
        if state.panels[id]?.open != true {
            openPanel(id)
        }
        // Re-read the state: openPanel() replaced it, so the
        // captured panel state still reads HIDDEN for a freshly
        // opened floating panel — without this, the first raise of
        // a closed floating panel opens it in the model but shows
        // no sheet (V-O2-11 / the Main.kt raisePanel fix, carried
        // verbatim).
        if state.panels[id]?.slot == .floating {
            openFloating(id)
        }
    }

    /// How many floating sheets are live (test seam: exactly one
    /// stack entry per floating panel, hidden entries included —
    /// the bridge's `floatingCount()` counts the same way).
    public func floatingCount() -> Int { floatingStack.count }

    /// Whether the floating sheet for `id` is the presented one.
    public func isFloatingPresented(_ id: String) -> Bool {
        presentedFloatingId == id
    }

    /// Show a Chat panel mode ("chat", "chat.im", or "chat.group")
    /// — used by the shell's Messages selection when the docked
    /// window is live (the tabbed path selects the Messages tab
    /// instead). Opens the Chat panel first when it is closed.
    public func showChatMode(_ modeId: String) {
        openPanel("chat")
        switch modeId {
        case "chat.im": chatMode = .im
        case "chat.group": chatMode = .group
        default: chatMode = .local
        }
    }

    /// The Groups raise, for the Chat panel's GROUP mode chip.
    public func raiseGroups() {
        onRaiseGroups()
    }

    // ---- Viewport (rotation / split view) ----

    /// Adopt a new viewport (rotation, split view, Stage Manager).
    /// Panels are preserved; rects re-derive from the model at
    /// render time, and the narrow rule re-applies (D-O2-IOS-8).
    /// The bridge model has no viewport-change function — the
    /// narrow rule re-applies here exactly as `fromProperties`
    /// applies it on load, and a widened viewport does not un-float
    /// panels the narrow rule floated (bridge parity).
    public func updateViewport(_ viewport: LpViewport) {
        guard viewport.widthPx != state.viewport.widthPx
            || viewport.heightPx != state.viewport.heightPx else { return }
        var next = state
        next.viewport = viewport
        next = LpLayoutModel.applyNarrowRule(next)
        // Transient clamp only (Android 1bd79f81): displayed
        // floater rects re-clamp from their CANONICAL rects into
        // the new post-safe-area viewport, so expanding again
        // restores the exact saved rect. This transition never
        // persists — rotation / Split View / Stage Manager
        // resizes are not layout edits, and the first measured
        // viewport after a cold start must not overwrite the
        // stored layout.
        for (id, panel) in next.panels where panel.slot == .floating {
            let source = canonicalFloatRects[id] ?? panel.floatRectDp
            guard let source else { continue }
            let clamped = LpLayoutModel.clampFloatRect(source, viewport)
            var displayed = panel
            displayed.floatRectDp = clamped
            displayed.widthDp = clamped.widthDp
            displayed.heightDp = clamped.heightDp
            next.panels[id] = displayed
        }
        transition(next, persist: false)
    }

    // ---- Persistence (O1 §7 schema, F122.6) ----

    /// The layout state's UserDefaults key. The value is the
    /// `toProperties` dictionary itself — the keys are the bridge
    /// schema (`layout.pack.<key>.panel.<id>.*`, schemaVersion 1),
    /// so a layout is portable across shells; the store (a
    /// UserDefaults dictionary, not the bridge's
    /// `linkpoint-layout.properties` file) is the shell's choice.
    /// Kept separate from any other settings on purpose: a
    /// whole-dictionary write never drops the layout keys.
    public static let layoutStateDefaultsKey = "layout.state"

    /// Load the persisted layout state FOR THE NAMED PACK, or that
    /// pack's defaults when no state (or a corrupt one) exists —
    /// fail-open, O1 D-O1-9. O5: this loads the named pack's
    /// namespaced keys (see `LpLayoutModel.fromPropertiesForPack`);
    /// the pre-O5 form read the dictionary's top-level packKey
    /// instead, so a switch into lcars loaded polished's stored
    /// panels.
    /// A stored dictionary with a non-string value, or an unknown
    /// schemaVersion, loads whole-layout defaults (V-O2-9's
    /// garbage cases, carried). O7-a slice 1: the load viewport is
    /// the SAVED viewport when the stored state carries one
    /// (`layout.viewportWidthDp/HeightDp`), else the live viewport
    /// passed in — see the body below.
    public static func loadLayoutState(
        packKey: String,
        viewport: LpViewport,
        defaults: UserDefaults = .standard
    ) -> LpLayoutState {
        guard let raw = defaults.dictionary(forKey: layoutStateDefaultsKey)
        else {
            return LpLayoutModel.defaultState(packKey, viewport: viewport)
        }
        var map: [String: String] = [:]
        for (key, value) in raw {
            guard let string = value as? String else {
                return LpLayoutModel.defaultState(packKey, viewport: viewport)
            }
            map[key] = string
        }
        // O7-a slice 1 (pc be19cf5b, D-O7-8): the stored state
        // records the viewport it was saved at — load against it,
        // so a wide (landscape iPad / Stage Manager) layout is
        // never crushed by the provisional launch viewport
        // (DockedSessionHost's 390x844 iPhone-14 placeholder). The
        // live resize feed (`.task(id: proxy.size)` →
        // `updateViewport`) corrects to the real post-safe-area
        // size on first layout. Files written before O7 carry no
        // saved-viewport keys and load exactly as today (fail-open:
        // absent or non-positive keys fall back to the live
        // viewport).
        let savedW = map["layout.viewportWidthDp"].flatMap(Int.init)
        let savedH = map["layout.viewportHeightDp"].flatMap(Int.init)
        let loadViewport: LpViewport
        if let savedW, let savedH, savedW > 0, savedH > 0 {
            loadViewport = LpViewport(widthPx: savedW, heightPx: savedH)
        } else {
            loadViewport = viewport
        }
        return LpLayoutModel.fromPropertiesForPack(
            map, packKey: packKey, viewport: loadViewport
        )
    }

    /// Persist the layout state (per-pack namespaced keys, O1 §7).
    /// O5: MERGE, never overwrite — the dictionary holds one
    /// namespaced state per pack, and a plain overwrite would
    /// destroy every other pack's stored state on the first switch
    /// (D-O5-3 needs per-pack memory). This pack's stale keys are
    /// dropped first (a panel that stopped floating leaves
    /// floatXdp behind otherwise); every other pack's keys survive
    /// untouched. The top-level layout.packKey/paletteKey/zen are
    /// the last-saved session values, as before.
    /// UserDefaults has no throwing write; the return is true
    /// when the dictionary was stored, and a failed write
    /// surfaces as load-defaults on the next launch (fail-open).
    /// O7-a slice 1 (pc be19cf5b, D-O7-9 — the failed-save half
    /// of V-O7-7): the store is read back after the set, so the
    /// return is a verified write, not an assumed one. The
    /// on-disk atomicity itself is the system's: UserDefaults
    /// persists the plist by atomic file replacement, so a crash
    /// mid-save can lose at most the in-flight save, never tear
    /// the stored dictionary; the file store beside it
    /// (`AppearanceStore.save`, the theme layout pack) already
    /// writes with `atomically: true` (temp file + rename).
    @discardableResult
    public static func saveLayoutState(
        _ state: LpLayoutState,
        defaults: UserDefaults = .standard
    ) -> Bool {
        var merged: [String: String] = [:]
        if let raw = defaults.dictionary(forKey: layoutStateDefaultsKey) {
            for (key, value) in raw {
                // A non-string value cannot be a layout key; it is
                // dropped by the merge (the loader fails open to
                // defaults on it anyway — V-O2-9's garbage case).
                if let string = value as? String {
                    merged[key] = string
                }
            }
        }
        let prefix = "layout.pack.\(state.packKey)."
        for key in merged.keys where key.hasPrefix(prefix) {
            merged.removeValue(forKey: key)
        }
        for (key, value) in LpLayoutModel.toProperties(state) {
            merged[key] = value
        }
        defaults.set(merged, forKey: layoutStateDefaultsKey)
        // Read-back: the stored dictionary must be exactly what
        // was written. A mismatch (or a missing key) is a failed
        // save — false, so the caller can report it instead of
        // pretending the save landed.
        guard let stored = defaults.dictionary(forKey: layoutStateDefaultsKey) else {
            return false
        }
        var storedStrings: [String: String] = [:]
        for (key, value) in stored {
            guard let string = value as? String else { return false }
            storedStrings[key] = string
        }
        return storedStrings == merged
    }
}

// MARK: - The docked root view

/// The docked root: the view that replaces the tabbed pane when
/// the `layout.docked.enabled` flag is on.
///
/// Layout, from the model (D-O2-11: the model is the only source
/// of truth): the BASE (3D view) fills the root; side docks are
/// vertical stacks whose panels take their `panelRect` frames (the
/// model's math already splits a stack's height equally among its
/// open panels — there are no draggable dividers, because divider
/// positions are not model state); the Chat panel docks at the
/// bottom with its LOCAL / IM / GROUP switcher; the minimap corner
/// shows the Map panel's compact form while the full map is closed;
/// floating panels present as sheets, one at a time (D-O2-IOS-4).
///
/// The shell places this view inside the safe area (F122.1): the
/// GeometryReader size it reads is the post-safe-area viewport, so
/// no chrome the model places can sit under the notch, the Dynamic
/// Island, or the home indicator. The view never opts out of the
/// safe area.
///
/// Touch-first (F122.7 carried): every control is a Button or a
/// segmented Picker — no hover semantics, no drag dividers. A
/// floating sheet's rect comes from the model (the bridge's drag
/// end-point); moving a sheet is a later gesture, not this chunk.
public struct DockedSessionView: View {
    @Bindable public var window: DockedSessionWindow
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @State private var showingLegacyList = false
    @State private var pendingLegacyPanelId: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    public init(window: DockedSessionWindow) {
        self.window = window
    }

    /// Unified sheet binding backing both floating panel sheets and
    /// the MORE · LEGACY list. SwiftUI sets nil on ANY dismissal, so
    /// the setter closes either the legacy list or the currently
    /// presented floating panel — a programmatic hide clears
    /// `presentedFloatingId` first and the setter never fires
    /// (D-O2-IOS-9; see `sheetDismissed(_:)`).
    private var activeSheetBinding: Binding<DockedActiveSheet?> {
        Binding(
            get: {
                if showingLegacyList {
                    return .legacyList
                }
                if let id = window.presentedFloatingId {
                    return .floating(id)
                }
                return nil
            },
            set: { newValue in
                if newValue == nil {
                    if showingLegacyList {
                        showingLegacyList = false
                    } else if let id = window.presentedFloatingId {
                        window.sheetDismissed(id)
                    }
                }
            }
        )
    }

    /// O5 header row (spec §2.2, iOS form): the Zen toggle beside
    /// the layout-pack quick-switcher, at the top of the docked
    /// window in the toolbar strip the model already reserves
    /// (56 dp — the 44-pt row ends inside it). The Picker lists
    /// the same items in the same order as the Appearance sheet's
    /// tile grid (`LayoutPacks.all`, "Name (key)") and drives the
    /// same handler — `bridge.setLayout` — so the two surfaces
    /// cannot drift (D-O5-5); the host's onChange on
    /// `appearanceLayoutKey` calls `switchPack`, which is the
    /// geometry half. Touch-first: Button + menu Picker, no hover
    /// semantics, 44-pt minimum targets (F122.7 carried). The
    /// tooltip equivalent is the selected pack's subtitle, exposed
    /// as the Picker's accessibility hint (data, not copy). No
    /// keyboard shortcut in O5 (G-O5-4).
    ///
    /// The PANELS launcher (O4 pass 2, be19cf5b slice 7) sits
    /// first in this row — the leftmost affordance, the iOS form
    /// of PcDockedWindow's "PANELS ▾" button at the top-left of
    /// the docked root (6,6,110,26, POPUP_LAYER). A SwiftUI Menu,
    /// not a JButton copy: the row is inside the safe area, so no
    /// notch/Dynamic Island math is needed, and the menu is built
    /// from live state on every render (the iOS form of "built on
    /// click from LIVE state").
    /// Native SwiftUI top toolbar placed inside `.safeAreaInset(edge: .top)`.
    /// Uses an adaptive `HStack` with `Spacer()` and compact menus so
    /// `PANELS`, `Zen`, layout pack picker, `MORE · LEGACY`, and `Log out`
    /// stay visible inside the safe area with >= 44pt touch targets and zero
    /// clipping or overlap on 390pt iPhone portrait widths.
    @ViewBuilder
    private func topToolbar() -> some View {
        let activePack = LayoutPacks.byKey(window.state.packKey)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Menu {
                    ForEach(window.panelLauncherEntries(), id: \.self) { id in
                        let title = LpLayoutModel.def(id)?.title ?? id
                        Button(
                            window.state.panels[id]?.open == true
                                ? AppLocalization.string(
                                    .shellDockedClosePanel,
                                    locale: locale,
                                    placeholders: ["name": title]
                                )
                                : title
                        ) {
                            window.togglePanelFromLauncher(id)
                        }
                    }
                } label: {
                    Text(L10n.Shell.Docked.panels.key)
                        .linkpointFont(.caption, weight: .semibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(AppLocalization.string(.shellDockedPanelsA11y, locale: locale))

                Button {
                    window.toggleZen()
                } label: {
                    Text(
                        AppLocalization.string(
                            window.state.zen ? .shellDockedExitZen : .shellDockedZen,
                            locale: locale
                        )
                    )
                    .linkpointFont(.caption, weight: .semibold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(
                    AppLocalization.string(
                        window.state.zen ? .shellDockedExitZen : .shellDockedEnterZen,
                        locale: locale
                    )
                )

                Menu {
                    ForEach(LayoutPacks.all, id: \.key) { pack in
                        Button {
                            renderingSettingsStore.setLayout(pack.key)
                        } label: {
                            if pack.key == window.state.packKey {
                                Label("\(pack.name) (\(pack.key))", systemImage: "checkmark")
                            } else {
                                Text("\(pack.name) (\(pack.key))")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(activePack.name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.down")
                            .linkpointFont(.caption2)
                    }
                    .linkpointFont(.caption, weight: .medium)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .layoutPriority(-1)
                .accessibilityLabel(
                    AppLocalization.string(
                        .shellDockedLayoutPackA11y,
                        locale: locale,
                        placeholders: ["name": activePack.name]
                    )
                )
                .accessibilityHint(activePack.subtitle)

                Spacer(minLength: 4)

                if !window.state.zen && !window.legacyStripIds.isEmpty {
                    Button {
                        showingLegacyList = true
                    } label: {
                        Text(L10n.Shell.Docked.moreLegacy.key)
                            .linkpointFont(.caption2, weight: .semibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel(
                        AppLocalization.string(
                            .shellDockedMorePanelsA11y,
                            locale: locale,
                            placeholders: ["count": "\(window.legacyStripIds.count)"]
                        )
                    )
                    .accessibilityIdentifier("docked_more_legacy_button")
                }

                Menu {
                    Button(role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(.logout) {
                            lifecycleStore.logout()
                        }
                    } label: {
                        Label {
                            Text(L10n.Shell.Connected.logOut.key)
                        } icon: {
                            DirectionalIcon(.signOut)
                        }
                    }
                    .accessibilityIdentifier("docked_logout_button")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .linkpointFont(.body)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(AppLocalization.string(.shellDockedSessionOptionsA11y, locale: locale))
                .accessibilityIdentifier("docked_session_menu")
            }

            if window.state.zen {
                Text(L10n.Shell.Docked.layoutAppliesWhenZenIs.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        AppLocalization.string(
                            .shellDockedZenLayoutA11y,
                            locale: locale,
                            placeholders: ["name": activePack.name]
                        )
                    )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency)
        )
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // BASE layer: the 3D view fills the root (D-O2-6 —
                // the same guarded construction the bridge uses;
                // the fallback placeholder is the BASE when the
                // builder is missing). Placed once and kept: the
                // view is cached by `panelView(id:)`, never rebuilt
                // on re-render (the M5.1 lesson, applied to the
                // container).
                window.panelView(id: "world_3d")
                    .frame(
                        width: proxy.size.width,
                        height: proxy.size.height
                    )
                    .linkpointLandmarkRegion("3D world view", sortPriority: 1)

                if !window.state.zen {
                    // Side docks + bottom chat, at their model rects.
                    ForEach(window.dockedPanelIds(), id: \.self) { id in
                        if let def = LpLayoutModel.def(id),
                           let rect = LpLayoutModel.panelRect(window.state, def) {
                            window.panelView(id: id)
                                .environment(\.linkpointSheetPresentationContext, .dockedPanel)
                                .frame(
                                    width: CGFloat(rect.widthDp),
                                    height: CGFloat(rect.heightDp),
                                    alignment: .topLeading
                                )
                                .offset(
                                    x: CGFloat(rect.xDp),
                                    y: CGFloat(rect.yDp)
                                )
                                .linkpointLandmarkRegion(def.title, sortPriority: 4)
                        }
                    }
                    chatDock(in: proxy.size)
                        .linkpointLandmarkRegion("Chat dock", sortPriority: 3)

                    // Minimap corner (empty when the Map panel is
                    // open — the full map is visible in the dock
                    // then, and the corner would duplicate it).
                    if window.showsMinimapCorner() {
                        let geo = LpLayoutModel.geometryFor(window.state.packKey)
                        AccessiblePanelTrigger(
                            accessibilityLabel: "Map — open the full map",
                            action: { window.raisePanel("map") },
                            content: {
                                window.panelView(id: "map")
                                    .frame(
                                        width: CGFloat(geo.minimapSizeDp),
                                        height: CGFloat(geo.minimapSizeDp)
                                    )
                            }
                        )
                        .frame(
                            width: CGFloat(geo.minimapSizeDp),
                            height: CGFloat(geo.minimapSizeDp)
                        )
                        .offset(
                            x: proxy.size.width - CGFloat(geo.minimapSizeDp),
                            y: proxy.size.height
                                - CGFloat(geo.chatBarHeightDp)
                                - CGFloat(geo.minimapSizeDp)
                        )
                        .linkpointLandmarkRegion(
                            "Minimap — tap to open the full map",
                            sortPriority: 2
                        )
                    }
                }
            }
            .task(id: proxy.size) {
                // Rotation / split view / Stage Manager: adopt the
                // new post-safe-area viewport, panels preserved
                // (D-O2-IOS-8).
                window.updateViewport(LpViewport(
                    widthPx: Int(proxy.size.width),
                    heightPx: Int(proxy.size.height)
                ))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topToolbar()
                .linkpointLandmarkRegion("Session toolbar", sortPriority: 5)
        }
        .sheet(
            item: activeSheetBinding,
            onDismiss: {
                if let id = pendingLegacyPanelId {
                    pendingLegacyPanelId = nil
                    window.raisePanel(id)
                }
            },
            content: { sheet in
                switch sheet {
                case .floating(let id):
                    floatingSheetView(id: id)
                case .legacyList:
                    legacyListView()
                }
            }
        )
        .destructiveConfirmation($pendingDestructiveAction)
    }

    /// The Chat panel: LOCAL / IM / GROUP modes in one panel
    /// (spec §2). LOCAL is the local-chat view, IM is the Messages
    /// view, GROUP is a chip + a GROUPS raise button (the one
    /// groups list lives in the Groups panel).
    @ViewBuilder
    private func chatDock(in size: CGSize) -> some View {
        if let def = LpLayoutModel.def("chat"),
           let rect = LpLayoutModel.panelRect(window.state, def),
           window.state.panels["chat"]?.open == true {
            VStack(spacing: 0) {
                Picker(L10n.Shell.Docked.chatMode.key, selection: $window.chatMode) {
                    Text(L10n.Shell.Docked.local.key).tag(DockedChatMode.local)
                    Text(AppLocalization.string(.shellDockedIm, locale: locale)).tag(DockedChatMode.im)
                    Text(L10n.Shell.Docked.group.key).tag(DockedChatMode.group)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel(L10n.Shell.Docked.chatMode.key)
                switch window.chatMode {
                case .local:
                    window.panelView(id: "chat")
                case .im:
                    window.panelView(id: "chat.im")
                case .group:
                    HStack {
                        Text(L10n.Shell.Docked.groupChatLivesInThe.key)
                        Spacer()
                        Button(AppLocalization.string(.shellDockedGroupsButton, locale: locale)) {
                            window.raiseGroups()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                }
            }
            .frame(
                width: CGFloat(rect.widthDp),
                height: CGFloat(rect.heightDp),
                alignment: .topLeading
            )
            .offset(x: CGFloat(rect.xDp), y: CGFloat(rect.yDp))
        }
    }

    /// One floating panel's sheet: views that already own a root
    /// `NavigationStack` are presented directly (avoiding nested
    /// navigation bars), while bare views and placeholders are wrapped
    /// in a single `NavigationStack` with title and Close action.
    /// Closing hides the sheet and moves the panel to HIDDEN
    /// (D-O2-10); reopening re-shows the same panel at its saved rect.
    @ViewBuilder
    private func floatingSheetView(id: String) -> some View {
        if window.panelOwnsNavigationStack(id) {
            window.panelView(id: id)
                .linkpointScreenSurface()
                .linkpointFont(.body)
                .environment(\.linkpointSheetPresentationContext, .modalSheet)
        } else {
            let panelTitle = LpLayoutModel.def(id)?.title ?? id
            let providesClose = window.panelProvidesCloseButton(id)
            window.panelView(id: id)
                .linkpointFont(.body)
                .environment(\.linkpointSheetPresentationContext, .modalSheet)
                .linkpointSheetChrome(
                    title: panelTitle,
                    dismissLabel: L10n.Common.close,
                    dismissPlacement: .cancellationAction,
                    showsDismissButton: !providesClose,
                    onDismiss: { window.closeFloating(id) }
                )
        }
    }

    /// The MORE · LEGACY list: every unmigrated panel, grouped by
    /// builder availability so users can clearly see which panels are
    /// wired in this build and which are not yet available. Tapping an
    /// available row stores `pendingLegacyPanelId` and dismisses the
    /// list so the unified sheet's `onDismiss` raises the target panel
    /// cleanly after dismissal completes.
    @ViewBuilder
    private func legacyListView() -> some View {
        let availableIds = window.legacyStripIds.filter { window.hasBuilder(for: $0) }
        let unavailableIds = window.legacyStripIds.filter { !window.hasBuilder(for: $0) }
        List {
            if !availableIds.isEmpty {
                Section(AppLocalization.string(.commonAvailable, locale: locale)) {
                    ForEach(availableIds, id: \.self) { id in
                        Button {
                            pendingLegacyPanelId = id
                            showingLegacyList = false
                        } label: {
                            HStack {
                                Text(LpLayoutModel.def(id)?.title ?? id)
                                Spacer()
                                Text(AppLocalization.string(.commonReady, locale: locale))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
            }
            if !unavailableIds.isEmpty {
                Section(AppLocalization.string(.shellDockedNotAvailableSection, locale: locale)) {
                    ForEach(unavailableIds, id: \.self) { id in
                        let def = LpLayoutModel.def(id)
                        let title = def?.title ?? id
                        let reason = def?.availability.unavailableReason
                            ?? AppLocalization.string(.shellDockedNotWiredReason, locale: locale)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .linkpointFont(.body)
                                .foregroundStyle(.secondary)
                            Text(reason)
                                .linkpointFont(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            AppLocalization.string(
                                .shellDockedUnavailableRowA11y,
                                locale: locale,
                                placeholders: ["name": title, "reason": reason]
                            )
                        )
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.moreLegacy,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: { showingLegacyList = false }
        )
    }
}

private struct UnavailablePanelPlaceholderView: View {
    @Environment(\.locale) private var locale
    let title: String
    let reason: String?

    private var message: String {
        if let reason, !reason.isEmpty {
            AppLocalization.string(
                .shellDockedPanelUnavailableReason,
                locale: locale,
                placeholders: ["name": title, "reason": reason]
            )
        } else {
            AppLocalization.string(
                .shellDockedPanelUnavailable,
                locale: locale,
                placeholders: ["name": title]
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .linkpointFont(.headline)
            Text(message)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}
