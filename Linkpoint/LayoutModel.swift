// O1 layout-model core — pure-Swift dock / panel-registry / per-pack
// geometry model, the iOS mirror of linkpoint-pc remote main 6347fa00
// (PcLayoutModel.kt +933, SelfTest runO1LayoutModelChecks, 13 vectors
// V-O1-1..V-O1-13). No UIKit, no SwiftUI, no Filament imports — pure
// data + pure functions over immutable state, so the vectors in
// docs/O1-LAYOUT-MODEL-IOS.md run without a window.
//
// TRANSLATION TO iOS PARAMETERS (never a copy of the Windows bridge
// model):
//  F122.1 — the viewport the shell passes is POST-safe-area: the notch
//    / Dynamic Island / home indicator are excluded before the model
//    ever sees the rect, so no chrome the model places can sit under
//    them. The model itself is inset-agnostic (density-agnostic dp,
//    width/height < 1 clamp to 1, same as the bridge model).
//  F122.2 — the narrow rule is the iPhone rule: an iPhone portrait
//    viewport (~390 pt wide) is NARROW, so the RIGHT dock's panels
//    float rather than clipping (V-O1-12 transliterated at 390x844).
//    iPad landscape is WIDE and docks normally.
//  F122.3 — the 6 bridge packs carry the bridge geometry verbatim.
//    The 2 iOS-only packs (orbital, compact — Theme.swift) have no
//    bridge geometry; their rows below are iOS-only reasoned defaults
//    marked [iOS], awaiting Joe's eye (O122.3), in the same spirit as
//    the bridge model's own [R] reasoned defaults.
//  F122.4 — palette resolution consults the iOS registry
//    (Palettes.all, 28 keys incl. the iOS-only cyberv / phosphor /
//    obsidian_copper / celestial / frost / parchment), not the PC key
//    list. An unknown palette key leaves the current palette
//    unchanged (V-O1-2).
//  F122.5 — pack resolution consults the iOS registry
//    (LayoutPacks.byKey, 12 packs); an unknown pack key falls back to
//    polished, the iOS default.
//  F122.6 — persistence uses the SAME property keys as the bridge
//    model (layout.pack.<key>.panel.<id>.*, schemaVersion 1), so a
//    layout file is portable across shells. The shell stores them in
//    UserDefaults; the store is the shell's choice, the keys are the
//    model's.
//  F122.7 — touch: floatPanel takes its rect from a drag gesture's
//    end point; minimise is a tap on the 48-pt header strip; the
//    model carries no hover semantics.
//  F122.8 — no SwiftUI view consumes this model yet (O122.2); this
//    file is pure logic, not a runnable dock.
//
// O2 AMENDMENT (mirror cycle 125, linkpoint-pc ee11e998):
// `fromProperties` gates the loaded float rect on `open` (V-O2-9)
// — a closed panel carries no float rect (O1 V-O1-6 canonical
// closed representation). The O1 mirror shipped without this gate;
// the O2 leg adds it (see the floatRect note in `fromProperties`).
// Everything else in this file is unchanged O1.
//
// O5 AMENDMENT (mirror cycle 131, linkpoint-pc 67d11c48):
// `fromPropertiesForPack` loads the NAMED pack's namespaced keys
// (the pre-O5 `fromProperties` read `layout.packKey` from the map,
// so a switch into lcars loaded polished's stored panels —
// C-O5-7). `fromProperties` itself is unchanged in behaviour
// (V-O1-6/7 depend on it); both share `fromPropertiesOrDefaults`.
// The merge-save that keeps several packs in one dictionary lives
// in `DockedSessionWindow.saveLayoutState`, not here.
//
// SPEC CORRECTION (carried verbatim from the bridge model, Session
// 360): the spec §9 V-O1-1 threshold (default-state unobstructed
// fraction >= 0.85 on 1920x1080) is NOT attainable with the spec's
// own §4.2 default-open set + §5.2 geometry — toolbar (1920x56) +
// chat bar (1920x120) alone cover 16.3% of the viewport, and
// Friends + Radar at 320 dp each bring the default to 44.2%
// covered (fraction 0.558). The model computes the fraction exactly
// per §2 (union area, chrome counted); V-O1-1 asserts the true
// measured value and records the 0.85 shortfall as an open decision
// (G-O1-2: the 85% number is mobile-stated; Joe/design own the
// desktop number). Nothing here fudges the geometry to hit it.

import Foundation

/// Dock slots (spec §3.1). BASE is the 3D world only; HIDDEN is a real slot.
public enum LpDockSlot: String, CaseIterable, Hashable {
    case top = "TOP"
    case bottom = "BOTTOM"
    case left = "LEFT"
    case right = "RIGHT"
    case floating = "FLOATING"
    case hidden = "HIDDEN"
    case base = "BASE"
}

/// The session window's content area, post-safe-area (F122.1). The shell
/// supplies dp-converted size (the model is density-agnostic);
/// width/height < 1 clamp to 1.
public struct LpViewport: Equatable {
    public var widthPx: Int
    public var heightPx: Int
    public var width: Int { max(widthPx, 1) }
    public var height: Int { max(heightPx, 1) }
    public init(widthPx: Int, heightPx: Int) {
        self.widthPx = widthPx
        self.heightPx = heightPx
    }
}

/// A viewport-relative rectangle in dp.
public struct LpRect: Equatable {
    public var xDp: Int
    public var yDp: Int
    public var widthDp: Int
    public var heightDp: Int
    public init(xDp: Int, yDp: Int, widthDp: Int, heightDp: Int) {
        self.xDp = xDp
        self.yDp = yDp
        self.widthDp = widthDp
        self.heightDp = heightDp
    }
}

/// Viewport class (spec §3.2): WIDE >= 720 dp, NARROW below.
public enum LpViewportClass {
    case wide
    case narrow
}

/// Availability of a registered panel in the docked iOS shell.
/// Wired panels have a live SwiftUI builder in `DockedSessionHost`;
/// unavailable panels remain visible in the registry and `MORE · LEGACY`
/// with a short user-facing reason until their backing subsystem lands.
public enum LpPanelAvailability: Equatable, Hashable {
    case wired
    case unavailable(reason: String)

    public var isWired: Bool {
        if case .wired = self { return true }
        return false
    }

    public var unavailableReason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

/// One registry entry (spec §4.1).
public struct LpPanelDef: Equatable {
    public var id: String
    public var code: String?
    public var title: String
    public var defaultSlot: LpDockSlot
    public var allowedSlots: Set<LpDockSlot>
    public var defaultOpen: Bool
    public var minWidthDp: Int
    public var minHeightDp: Int
    public var canFloat: Bool
    public var canClose: Bool
    public var canMinimise: Bool
    public var bridgeExtra: Bool
    public var availability: LpPanelAvailability
    public init(
        id: String, code: String?, title: String, defaultSlot: LpDockSlot,
        allowedSlots: Set<LpDockSlot>, defaultOpen: Bool,
        minWidthDp: Int, minHeightDp: Int,
        canFloat: Bool, canClose: Bool, canMinimise: Bool, bridgeExtra: Bool,
        availability: LpPanelAvailability = .wired
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.defaultSlot = defaultSlot
        self.allowedSlots = allowedSlots
        self.defaultOpen = defaultOpen
        self.minWidthDp = minWidthDp
        self.minHeightDp = minHeightDp
        self.canFloat = canFloat
        self.canClose = canClose
        self.canMinimise = canMinimise
        self.bridgeExtra = bridgeExtra
        self.availability = availability
    }
}

/// Per-panel state. prevSlot/prevFloatRectDp remember where a closed
/// panel lived so reopening restores it (V-O1-3); they are nil while
/// the panel is open. minimised collapses the panel to its slot's
/// 48-dp header strip (spec §8 note).
public struct LpPanelState: Equatable {
    public var open: Bool
    public var slot: LpDockSlot
    public var widthDp: Int
    public var heightDp: Int
    public var floatRectDp: LpRect?
    public var stackIndex: Int
    public var minimised: Bool
    public var prevSlot: LpDockSlot?
    public var prevFloatRectDp: LpRect?
    public init(
        open: Bool, slot: LpDockSlot, widthDp: Int, heightDp: Int,
        floatRectDp: LpRect?, stackIndex: Int, minimised: Bool = false,
        prevSlot: LpDockSlot? = nil, prevFloatRectDp: LpRect? = nil
    ) {
        self.open = open
        self.slot = slot
        self.widthDp = widthDp
        self.heightDp = heightDp
        self.floatRectDp = floatRectDp
        self.stackIndex = stackIndex
        self.minimised = minimised
        self.prevSlot = prevSlot
        self.prevFloatRectDp = prevFloatRectDp
    }
}

/// Whole-layout state. Zen never mutates panels: when zen is true the
/// dock state is intact but hidden, so toggling Zen twice round-trips
/// to the identical state by construction (V-O1-9).
public struct LpLayoutState: Equatable {
    public var packKey: String
    public var paletteKey: String
    public var zen: Bool
    public var panels: [String: LpPanelState]
    public var viewport: LpViewport
    public init(
        packKey: String, paletteKey: String, zen: Bool,
        panels: [String: LpPanelState], viewport: LpViewport
    ) {
        self.packKey = packKey
        self.paletteKey = paletteKey
        self.zen = zen
        self.panels = panels
        self.viewport = viewport
    }
}

/// Per-pack geometry record (spec §5.1). minMetadataDp is the terminal
/// pack's 12-unit metadata floor; 0 for the other packs.
public struct LpPackGeometry: Equatable {
    public var packKey: String
    public var dockRailWidthDp: Int
    public var dockBarHeightDp: Int
    public var chatBarHeightDp: Int
    public var toolbarHeightDp: Int
    public var minimapSizeDp: Int
    public var panelGapDp: Int
    public var floatingDefaultWidthDp: Int
    public var floatingDefaultHeightDp: Int
    public var sideDockMinWidthDp: Int
    public var sideDockMaxWidthDp: Int
    public var zenHidesChrome: Bool
    public var minMetadataDp: Int
    public init(
        packKey: String, dockRailWidthDp: Int, dockBarHeightDp: Int,
        chatBarHeightDp: Int, toolbarHeightDp: Int, minimapSizeDp: Int,
        panelGapDp: Int, floatingDefaultWidthDp: Int,
        floatingDefaultHeightDp: Int, sideDockMinWidthDp: Int,
        sideDockMaxWidthDp: Int, zenHidesChrome: Bool, minMetadataDp: Int = 0
    ) {
        self.packKey = packKey
        self.dockRailWidthDp = dockRailWidthDp
        self.dockBarHeightDp = dockBarHeightDp
        self.chatBarHeightDp = chatBarHeightDp
        self.toolbarHeightDp = toolbarHeightDp
        self.minimapSizeDp = minimapSizeDp
        self.panelGapDp = panelGapDp
        self.floatingDefaultWidthDp = floatingDefaultWidthDp
        self.floatingDefaultHeightDp = floatingDefaultHeightDp
        self.sideDockMinWidthDp = sideDockMinWidthDp
        self.sideDockMaxWidthDp = sideDockMaxWidthDp
        self.zenHidesChrome = zenHidesChrome
        self.minMetadataDp = minMetadataDp
    }
}

/// O1 layout model. Holds the registry + per-pack geometry and exposes
/// the pure functions of spec §8. Every function returns a new state;
/// the model holds no mutable layout state of its own.
public enum LpLayoutModel {
    /// The >=85% unobstructed budget (spec D-O1-1). It constrains the
    /// DEFAULT layout, never the user (D-O1-2); see the file header for
    /// why the current default does not meet it.
    public static let minUnobstructedFraction: Float = 0.85

    /// Minimum interaction target (spec §2): 48 dp of clickable chrome.
    public static let headerStripDp = 48

    /// Narrow-viewport breakpoint (spec §3.2): below 720 dp is NARROW.
    public static let narrowBreakpointDp = 720

    /// Minimum world width the narrow rule protects (implementation
    /// decision, Session 360): when the two side-dock minima plus this
    /// exceed the viewport width, the RIGHT dock's panels move to
    /// FLOATING rather than clipping content (spec §3.2).
    public static let minWorldWidthDp = 240

    /// Cascade step for floating rects created by the narrow rule, so
    /// overflowed panels do not land exactly on top of each other.
    public static let floatCascadeDp = 24

    // ---- Registry (spec §4.2 — the 22 design screens) ----

    private static func sideDef(
        _ id: String, _ code: String, _ title: String,
        _ defaultSlot: LpDockSlot, _ defaultOpen: Bool,
        _ allowed: Set<LpDockSlot> = [.left, .right, .floating, .hidden],
        availability: LpPanelAvailability = .wired
    ) -> LpPanelDef {
        LpPanelDef(
            id: id, code: code, title: title, defaultSlot: defaultSlot,
            allowedSlots: allowed, defaultOpen: defaultOpen,
            minWidthDp: 0, minHeightDp: 0, canFloat: true, canClose: true,
            canMinimise: true, bridgeExtra: false, availability: availability
        )
    }

    private static func extraDef(
        _ id: String, _ title: String,
        availability: LpPanelAvailability = .wired
    ) -> LpPanelDef {
        LpPanelDef(
            id: id, code: nil, title: title, defaultSlot: .floating,
            allowedSlots: [.left, .right, .floating, .hidden],
            defaultOpen: false, minWidthDp: 0, minHeightDp: 0, canFloat: true,
            canClose: true, canMinimise: true, bridgeExtra: true,
            availability: availability
        )
    }

    /// The single source of which panels exist (spec §4). WORLD_3D is
    /// the only BASE entry (D-O1-3); LOGIN is not registered (D-O1-4);
    /// NEARBY is an alias view of RADAR, not a panel (spec §4.3).
    public static let registry: [LpPanelDef] = [
        LpPanelDef(
            id: "world_3d", code: "1010", title: "3D VIEW",
            defaultSlot: .base, allowedSlots: [.base],
            defaultOpen: true, minWidthDp: 0, minHeightDp: 0,
            canFloat: false, canClose: false, canMinimise: false,
            bridgeExtra: false
        ),
        sideDef("radar", "1020", "RADAR", .right, false),
        sideDef("map", "1030", "MAP", .right, false),
        sideDef("teleport", "1040", "TELEPORT", .floating, false),
        sideDef("parcel", "1050", "PARCEL", .floating, false),
        sideDef("region_estate", "1055", "REGION & ESTATE", .floating, false),
        sideDef("objects", "1060", "OBJECTS", .right, false),
        LpPanelDef(
            id: "chat", code: "2010", title: "CHAT",
            defaultSlot: .bottom,
            allowedSlots: [.bottom, .left, .right, .floating, .hidden],
            defaultOpen: true, minWidthDp: 0, minHeightDp: 0,
            canFloat: true, canClose: false, canMinimise: true,
            bridgeExtra: false
        ),
        sideDef("friends", "2020", "FRIENDS", .left, false),
        sideDef("groups", "2030", "GROUPS", .left, false),
        sideDef("notices", "2040", "NOTICES", .left, false),
        // Pass 2 (O4): default FLOATING, not HIDDEN — HIDDEN as a
        // default slot made openPanel a no-op (it restores
        // prevSlot ?: defaultSlot), so the panel could never be
        // raised from the launcher. FLOATING is in its allowed set.
        // Carried from PcLayoutModel.kt:184 (be19cf5b slice 7).
        sideDef("mute_list", "2050", "MUTE LIST", .floating, false),
        sideDef("inventory", "3010", "INVENTORY", .right, false),
        sideDef("outfits", "3020", "OUTFITS", .right, false),
        sideDef("profile", "3030", "PROFILE", .floating, false),
        sideDef("transactions", "3040", "TRANSACTIONS", .floating, false),
        sideDef("search", "4020", "SEARCH", .floating, false),
        sideDef("settings", "4030", "SETTINGS", .floating, false),
        sideDef("cache", "5010", "CACHE", .floating, false),
        sideDef("diagnostics", "5020", "DIAGNOSTICS", .floating, false),
        sideDef("offline_grid", "5030", "OFFLINE GRID", .floating, false),
        // Default FLOATING (matching mute_list above) so opening never
        // resolves to a HIDDEN no-op once a grid console host lands.
        sideDef("grid_console", "5040", "GRID CONSOLE", .floating, false),
        sideDef("debug_settings", "5050", "DEBUG SETTINGS", .floating, false),
        // Bridge extras (spec §4.3): no design screen, code stays nil.
        extraDef("area_search", "AREA SEARCH"),
        extraDef("blacklist", "BLACKLIST"),
        extraDef("animation_override", "ANIMATION OVERRIDE"),
        extraDef("poser", "POSER"),
        extraDef("photo_tools", "PHOTO TOOLS"),
        extraDef("material_editor", "MATERIAL EDITOR"),
        extraDef("automation", "AUTOMATION"),
        extraDef("text_mode", "TEXT MODE"),
        extraDef("camera", "CAMERA"),
        extraDef("voice", "VOICE"),
        extraDef("offers", "OFFERS"),
        extraDef("asset_upload", "ASSET UPLOAD"),
    ]

    /// Registry lookup by id.
    public static func def(_ id: String) -> LpPanelDef? {
        registry.first { $0.id == id }
    }

    // ---- Per-pack geometry (spec §5.2) ----
    // [S] lcars rail 76 / gap 4 (standards contract); [R] the rest are
    // reasoned defaults awaiting Joe's eye on his PC (O2 visual proof).
    // [iOS] orbital / compact are iOS-only packs with no bridge
    // geometry (F122.3): orbital mirrors polished (floating canopy,
    // same chrome); compact is the slim dock (240-dp rail, 48-dp bars,
    // 96-dp chat, 160-dp minimap, 200–360-dp side docks).

    public static let geometry: [String: LpPackGeometry] = [
        "polished": LpPackGeometry(
            packKey: "polished", dockRailWidthDp: 320, dockBarHeightDp: 56,
            chatBarHeightDp: 120, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "terminal": LpPackGeometry(
            packKey: "terminal", dockRailWidthDp: 300, dockBarHeightDp: 48,
            chatBarHeightDp: 140, toolbarHeightDp: 48, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true,
            minMetadataDp: 12
        ),
        "lcars": LpPackGeometry(
            packKey: "lcars", dockRailWidthDp: 76, dockBarHeightDp: 48,
            chatBarHeightDp: 120, toolbarHeightDp: 48, minimapSizeDp: 192,
            panelGapDp: 4, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "metro": LpPackGeometry(
            packKey: "metro", dockRailWidthDp: 320, dockBarHeightDp: 64,
            chatBarHeightDp: 120, toolbarHeightDp: 64, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "rule_rail": LpPackGeometry(
            packKey: "rule_rail", dockRailWidthDp: 280, dockBarHeightDp: 56,
            chatBarHeightDp: 110, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 6, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "press": LpPackGeometry(
            packKey: "press", dockRailWidthDp: 300, dockBarHeightDp: 56,
            chatBarHeightDp: 110, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "orbital": LpPackGeometry(
            packKey: "orbital", dockRailWidthDp: 320, dockBarHeightDp: 56,
            chatBarHeightDp: 120, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "compact": LpPackGeometry(
            packKey: "compact", dockRailWidthDp: 240, dockBarHeightDp: 48,
            chatBarHeightDp: 96, toolbarHeightDp: 48, minimapSizeDp: 160,
            panelGapDp: 6, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 200, sideDockMaxWidthDp: 360, zenHidesChrome: true
        ),
        "pipboy": LpPackGeometry(
            packKey: "pipboy", dockRailWidthDp: 300, dockBarHeightDp: 48,
            chatBarHeightDp: 120, toolbarHeightDp: 48, minimapSizeDp: 180,
            panelGapDp: 6, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true,
            minMetadataDp: 12
        ),
        "stargate": LpPackGeometry(
            packKey: "stargate", dockRailWidthDp: 280, dockBarHeightDp: 56,
            chatBarHeightDp: 120, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 6, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "liquid_glass": LpPackGeometry(
            packKey: "liquid_glass", dockRailWidthDp: 320, dockBarHeightDp: 56,
            chatBarHeightDp: 120, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 10, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "m3_expressive": LpPackGeometry(
            packKey: "m3_expressive", dockRailWidthDp: 320, dockBarHeightDp: 64,
            chatBarHeightDp: 120, toolbarHeightDp: 64, minimapSizeDp: 192,
            panelGapDp: 10, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "winamp": LpPackGeometry(
            packKey: "winamp", dockRailWidthDp: 280, dockBarHeightDp: 48,
            chatBarHeightDp: 110, toolbarHeightDp: 48, minimapSizeDp: 176,
            panelGapDp: 4, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 220, sideDockMaxWidthDp: 440, zenHidesChrome: true
        ),
        "win95": LpPackGeometry(
            packKey: "win95", dockRailWidthDp: 280, dockBarHeightDp: 48,
            chatBarHeightDp: 112, toolbarHeightDp: 48, minimapSizeDp: 180,
            panelGapDp: 6, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 220, sideDockMaxWidthDp: 460, zenHidesChrome: true
        ),
        "frutiger_aero": LpPackGeometry(
            packKey: "frutiger_aero", dockRailWidthDp: 320, dockBarHeightDp: 56,
            chatBarHeightDp: 120, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
        "psp_xmb": LpPackGeometry(
            packKey: "psp_xmb", dockRailWidthDp: 260, dockBarHeightDp: 52,
            chatBarHeightDp: 104, toolbarHeightDp: 52, minimapSizeDp: 176,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 220, sideDockMaxWidthDp: 420, zenHidesChrome: true
        ),
        "mac_aqua": LpPackGeometry(
            packKey: "mac_aqua", dockRailWidthDp: 300, dockBarHeightDp: 56,
            chatBarHeightDp: 116, toolbarHeightDp: 56, minimapSizeDp: 192,
            panelGapDp: 8, floatingDefaultWidthDp: 480, floatingDefaultHeightDp: 360,
            sideDockMinWidthDp: 240, sideDockMaxWidthDp: 480, zenHidesChrome: true
        ),
    ]

    /// Geometry for a pack key; unknown keys resolve to the polished
    /// default (D-O1-10/D-O1-11 — the model never throws on a pack).
    public static func geometryFor(_ packKey: String) -> LpPackGeometry {
        geometry[packKey] ?? geometry[LayoutPacks.default.key]!
    }

    /// Resolved pack key for a possibly-unknown key (D-O1-10, F122.5).
    public static func resolvedPackKey(_ packKey: String) -> String {
        LayoutPacks.byKey(packKey).key
    }

    /// Resolved palette key (V-O1-2, F122.4): a known key is adopted;
    /// an unknown key leaves the current palette unchanged — palette
    /// is orthogonal to layout, the loader never clobbers it. The
    /// known set is the iOS registry (Palettes.all).
    public static func resolvedPaletteKey(
        _ paletteKey: String?, currentPaletteKey: String
    ) -> String {
        guard let key = paletteKey, !key.isEmpty else { return currentPaletteKey }
        return Palettes.all.contains { $0.key == key } ? key : currentPaletteKey
    }

    // ---- Viewport ----

    public static func viewportClass(_ viewport: LpViewport) -> LpViewportClass {
        viewport.width >= narrowBreakpointDp ? .wide : .narrow
    }

    // ---- State construction ----

    /// Fresh default state for a pack (D-O1-8/D-O1-10: unknown pack key
    /// falls back to polished). Applies the narrow rule when the
    /// viewport is NARROW.
    public static func defaultState(
        _ packKey: String, viewport: LpViewport
    ) -> LpLayoutState {
        let key = resolvedPackKey(packKey)
        let geo = geometryFor(key)
        var panels: [String: LpPanelState] = [:]
        for panelDef in registry {
            panels[panelDef.id] = defaultPanelState(panelDef, geo, viewport)
        }
        let state = LpLayoutState(
            packKey: key, paletteKey: "ink", zen: false,
            panels: panels, viewport: viewport
        )
        return applyNarrowRule(state)
    }

    private static func defaultPanelState(
        _ panelDef: LpPanelDef, _ geo: LpPackGeometry, _ viewport: LpViewport
    ) -> LpPanelState {
        if panelDef.id == "world_3d" {
            return LpPanelState(
                open: true, slot: .base, widthDp: 0, heightDp: 0,
                floatRectDp: nil, stackIndex: 0
            )
        }
        let size = defaultSizeFor(panelDef, geo)
        // Canonical closed representation (V-O1-6): a closed panel's
        // slot is HIDDEN and it carries no float rect — the same shape
        // closePanel produces — so the persistence round-trip is exact.
        // Its default slot lives in the def for reopening.
        let rect: LpRect? =
            (panelDef.defaultOpen && panelDef.defaultSlot == .floating)
                ? centredFloatRect(size.0, size.1, viewport) : nil
        return LpPanelState(
            open: panelDef.defaultOpen,
            slot: panelDef.defaultOpen ? panelDef.defaultSlot : .hidden,
            widthDp: size.0, heightDp: size.1,
            floatRectDp: rect, stackIndex: 0
        )
    }

    /// Dock width for a side slot under a pack, clamped to the pack's
    /// min/max (the lcars 76-dp frame rail clamps up to the 240-dp
    /// minimum — stored widths always equal rendered widths).
    public static func sideDockWidth(_ geo: LpPackGeometry) -> Int {
        min(max(geo.dockRailWidthDp, geo.sideDockMinWidthDp),
            geo.sideDockMaxWidthDp)
    }

    /// Default (width, height) for a panel in a slot under a pack:
    /// side docks take the pack rail width, the chat bar its height,
    /// floating panels the pack's floating default size.
    public static func defaultSizeFor(
        _ panelDef: LpPanelDef, _ geo: LpPackGeometry
    ) -> (Int, Int) {
        defaultSizeFor(slot: panelDef.defaultSlot, geo: geo)
    }

    public static func defaultSizeFor(
        slot: LpDockSlot, geo: LpPackGeometry
    ) -> (Int, Int) {
        switch slot {
        case .left, .right:
            return (sideDockWidth(geo), 0)
        case .bottom:
            return (0, geo.chatBarHeightDp)
        case .top:
            return (0, geo.dockBarHeightDp)
        case .floating:
            return (geo.floatingDefaultWidthDp, geo.floatingDefaultHeightDp)
        default:
            return (0, 0)
        }
    }

    private static func centredFloatRect(
        _ widthDp: Int, _ heightDp: Int, _ viewport: LpViewport
    ) -> LpRect {
        let w = min(widthDp, viewport.width)
        let h = min(heightDp, viewport.height)
        return LpRect(
            xDp: max((viewport.width - w) / 2, 0),
            yDp: max((viewport.height - h) / 2, 0),
            widthDp: w, heightDp: h
        )
    }

    /// Clamp a floating rect fully inside the viewport; a rect larger
    /// than the viewport shrinks to it (V-O1-13). Session 1926
    /// (Android b84744a4): when `effectiveHeightDp` is smaller
    /// than the rect height (a shaded floater's visible title
    /// bar), y clamps against the visible height while the
    /// stored unshaded height is preserved.
    public static func clampFloatRect(
        _ rect: LpRect, _ viewport: LpViewport,
        effectiveHeightDp: Int? = nil
    ) -> LpRect {
        let w = min(max(rect.widthDp, 1), viewport.width)
        let h = min(max(rect.heightDp, 1), viewport.height)
        let effectiveH = min(
            max(effectiveHeightDp ?? rect.heightDp, 1),
            viewport.height
        )
        return LpRect(
            xDp: min(max(rect.xDp, 0), max(viewport.width - w, 0)),
            yDp: min(
                max(rect.yDp, 0),
                max(viewport.height - effectiveH, 0)
            ),
            widthDp: w, heightDp: h
        )
    }

    // ---- Panel operations (all return a new state) ----

    /// Open a panel: a HIDDEN panel restores its previous slot and
    /// floating rect (V-O1-3); an already-open panel is unchanged.
    public static func openPanel(_ state: LpLayoutState, _ id: String) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if current.open { return state }
        let slot = current.prevSlot ?? panelDef.defaultSlot
        let geo = geometryFor(state.packKey)
        let rect: LpRect? = (slot == .floating)
            ? (current.prevFloatRectDp
                ?? centredFloatRect(
                    geo.floatingDefaultWidthDp,
                    geo.floatingDefaultHeightDp, state.viewport
                ))
            : nil
        let size: (Int, Int) = (slot == .floating && rect != nil)
            ? (rect!.widthDp, rect!.heightDp)
            : defaultSizeFor(slot: slot, geo: geo)
        current.open = true
        current.slot = slot
        current.widthDp = size.0
        current.heightDp = size.1
        current.floatRectDp = rect
        current.prevSlot = nil
        current.prevFloatRectDp = nil
        var next = state
        next.panels[id] = current
        return next
    }

    /// Close a panel: moves it to HIDDEN, keeps its placement for
    /// reopen (V-O1-3). Permanent chrome (canClose == false) and
    /// WORLD_3D never close.
    public static func closePanel(_ state: LpLayoutState, _ id: String) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if !panelDef.canClose || !current.open { return state }
        let oldSlot = current.slot
        let oldRect = current.floatRectDp
        current.open = false
        current.slot = .hidden
        current.floatRectDp = nil
        current.prevSlot = oldSlot
        current.prevFloatRectDp = oldRect
        var next = state
        next.panels[id] = current
        return next
    }

    /// Minimise: collapses to the slot's 48-dp header strip; the panel
    /// stays open and un-minimise restores the full size (V-O1-5).
    public static func minimisePanel(_ state: LpLayoutState, _ id: String) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if !panelDef.canMinimise || !current.open || current.minimised { return state }
        current.minimised = true
        var next = state
        next.panels[id] = current
        return next
    }

    /// Un-minimise: restores the full size.
    public static func unminimisePanel(_ state: LpLayoutState, _ id: String) -> LpLayoutState {
        guard var current = state.panels[id] else { return state }
        if !current.minimised { return state }
        current.minimised = false
        var next = state
        next.panels[id] = current
        return next
    }

    /// Move a panel to a slot. A slot outside the panel's allowed set
    /// (including reserved TOP/BOTTOM for non-chat panels and BASE for
    /// anything but WORLD_3D) falls back to the panel's default slot —
    /// the model records the correction by using the default, never
    /// silently accepting the request (spec §3.1). WORLD_3D never moves.
    public static func movePanel(
        _ state: LpLayoutState, _ id: String, _ slot: LpDockSlot, _ stackIndex: Int
    ) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if panelDef.id == "world_3d" { return state }
        let target = panelDef.allowedSlots.contains(slot) ? slot : panelDef.defaultSlot
        let geo = geometryFor(state.packKey)
        let size = defaultSizeFor(slot: target, geo: geo)
        let rect: LpRect? = (target == .floating)
            ? (current.floatRectDp.map { clampFloatRect($0, state.viewport) }
                ?? centredFloatRect(size.0, size.1, state.viewport))
            : nil
        current.open = true
        current.slot = target
        current.widthDp = size.0
        current.heightDp = size.1
        current.floatRectDp = rect
        current.stackIndex = max(stackIndex, 0)
        current.prevSlot = nil
        current.prevFloatRectDp = nil
        var next = state
        next.panels[id] = current
        return next
    }

    /// Float a panel at a rect (clamped to the viewport, V-O1-13).
    public static func floatPanel(
        _ state: LpLayoutState, _ id: String, _ rect: LpRect,
        effectiveHeightDp: Int? = nil
    ) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if !panelDef.canFloat || panelDef.id == "world_3d" { return state }
        let clamped = clampFloatRect(
            rect, state.viewport,
            effectiveHeightDp: effectiveHeightDp
        )
        current.open = true
        current.slot = .floating
        current.widthDp = clamped.widthDp
        current.heightDp = clamped.heightDp
        current.floatRectDp = clamped
        current.prevSlot = nil
        current.prevFloatRectDp = nil
        var next = state
        next.panels[id] = current
        return next
    }

    /// Dock a panel: its floating rect is discarded on docking, never
    /// reused stale (V-O1-4).
    public static func dockPanel(
        _ state: LpLayoutState, _ id: String, _ slot: LpDockSlot
    ) -> LpLayoutState {
        guard let panelDef = def(id), var current = state.panels[id] else { return state }
        if panelDef.id == "world_3d" { return state }
        let target = (panelDef.allowedSlots.contains(slot) && slot != .floating)
            ? slot : panelDef.defaultSlot
        let geo = geometryFor(state.packKey)
        let size = defaultSizeFor(slot: target, geo: geo)
        current.open = true
        current.slot = target
        current.widthDp = size.0
        current.heightDp = size.1
        current.floatRectDp = nil
        current.prevSlot = nil
        current.prevFloatRectDp = nil
        var next = state
        next.panels[id] = current
        return next
    }

    /// Pack switch (D-O1-8): open panels stay open, floating rects are
    /// re-clamped, dock sizes re-derive from the new pack. Pack switch
    /// never closes a panel and never resets dock state.
    public static func applyPack(_ state: LpLayoutState, _ packKey: String) -> LpLayoutState {
        let key = resolvedPackKey(packKey)
        if key == state.packKey { return state }
        let geo = geometryFor(key)
        var panels = state.panels
        for (id, panelState) in panels {
            guard def(id) != nil else { continue }
            if panelState.slot == .floating, let rect = panelState.floatRectDp {
                let clamped = clampFloatRect(rect, state.viewport)
                var next = panelState
                next.widthDp = clamped.widthDp
                next.heightDp = clamped.heightDp
                next.floatRectDp = clamped
                panels[id] = next
            } else if panelState.slot == .left || panelState.slot == .right {
                var next = panelState
                next.widthDp = sideDockWidth(geo)
                panels[id] = next
            } else if panelState.slot == .bottom {
                var next = panelState
                next.heightDp = geo.chatBarHeightDp
                panels[id] = next
            }
        }
        var next = state
        next.packKey = key
        next.panels = applyNarrowRulePanels(panels, state.viewport, geo)
        return next
    }

    /// Zen toggle (spec §6): flips the flag only — the dock state is
    /// never mutated, so Zen off restores the exact pre-Zen state.
    public static func setZen(_ state: LpLayoutState, _ on: Bool) -> LpLayoutState {
        if state.zen == on { return state }
        var next = state
        next.zen = on
        return next
    }

    /// Panels actually visible right now: none in Zen, else every open
    /// panel except WORLD_3D (the base layer).
    public static func visiblePanels(_ state: LpLayoutState) -> [LpPanelDef] {
        if state.zen { return [] }
        return registry.filter { panelDef in
            panelDef.id != "world_3d" && (state.panels[panelDef.id]?.open == true)
        }
    }

    // ---- Geometry: rects + unobstructed fraction (spec §2) ----

    /// Dock width for a side slot under the current pack, clamped to
    /// the pack's min/max.
    public static func dockWidth(_ state: LpLayoutState) -> Int {
        let geo = geometryFor(state.packKey)
        return min(max(geo.dockRailWidthDp, geo.sideDockMinWidthDp),
                   geo.sideDockMaxWidthDp)
    }

    /// The on-screen rectangle of one visible panel, or nil when it
    /// occupies no area (hidden, base layer, or Zen). Stacked side-dock
    /// panels split the available height equally after minimised
    /// panels take their 48-dp strips.
    public static func panelRect(
        _ state: LpLayoutState, _ panelDef: LpPanelDef
    ) -> LpRect? {
        if state.zen { return nil }
        guard let panelState = state.panels[panelDef.id] else { return nil }
        if !panelState.open { return nil }
        let geo = geometryFor(state.packKey)
        let vp = state.viewport
        let topH = geo.toolbarHeightDp
        let bottomH = geo.chatBarHeightDp
        switch panelState.slot {
        case .base, .hidden:
            return nil
        case .top:
            return LpRect(xDp: 0, yDp: 0, widthDp: vp.width, heightDp: geo.dockBarHeightDp)
        case .bottom:
            return LpRect(
                xDp: 0, yDp: vp.height - bottomH, widthDp: vp.width,
                heightDp: panelState.minimised ? headerStripDp : bottomH
            )
        case .left, .right:
            let width = dockWidth(state)
            let x = (panelState.slot == .left) ? 0 : vp.width - width
            let siblings = sideStack(state, panelState.slot)
            let availH = max(vp.height - topH - bottomH, 0)
            let minimisedCount = siblings.filter {
                state.panels[$0.id]?.minimised == true
            }.count
            let fullCount = max(siblings.count - minimisedCount, 1)
            let fullH = max((availH - minimisedCount * headerStripDp) / fullCount,
                            headerStripDp)
            let y: Int
            if panelState.minimised {
                let index = siblings.filter {
                    state.panels[$0.id]?.minimised == true
                }.firstIndex(of: panelDef) ?? 0
                y = topH + index * headerStripDp
            } else {
                let fullBefore = siblings.filter {
                    state.panels[$0.id]?.minimised == false
                }.firstIndex(of: panelDef) ?? 0
                y = topH + minimisedCount * headerStripDp + fullBefore * fullH
            }
            let h = panelState.minimised ? headerStripDp : fullH
            return LpRect(xDp: x, yDp: y, widthDp: width, heightDp: h)
        case .floating:
            let rect = panelState.floatRectDp
                ?? centredFloatRect(panelState.widthDp, panelState.heightDp, vp)
            if panelState.minimised {
                return LpRect(
                    xDp: rect.xDp, yDp: rect.yDp,
                    widthDp: rect.widthDp, heightDp: headerStripDp
                )
            }
            return rect
        }
    }

    /// Open panels in a side dock, in stack order.
    private static func sideStack(
        _ state: LpLayoutState, _ slot: LpDockSlot
    ) -> [LpPanelDef] {
        registry.filter { panelDef in
            guard let panelState = state.panels[panelDef.id] else { return false }
            return panelState.open && panelState.slot == slot
        }.sorted { (state.panels[$0.id]?.stackIndex ?? 0) < (state.panels[$1.id]?.stackIndex ?? 0) }
    }

    /// Reserved chrome rects (spec §2): the toolbar strip and the
    /// minimap corner always count as covered area.
    public static func chromeRects(_ state: LpLayoutState) -> [LpRect] {
        if state.zen { return [] }
        let geo = geometryFor(state.packKey)
        let vp = state.viewport
        let minimap = geo.minimapSizeDp
        return [
            LpRect(xDp: 0, yDp: 0, widthDp: vp.width, heightDp: geo.toolbarHeightDp),
            LpRect(
                xDp: max(vp.width - minimap, 0),
                yDp: max(vp.height - geo.chatBarHeightDp - minimap, 0),
                widthDp: minimap, heightDp: minimap
            ),
        ]
    }

    /// Exact union area of axis-aligned rects (x-slab sweep).
    public static func unionArea(_ rects: [LpRect]) -> Int {
        if rects.isEmpty { return 0 }
        let xs = Array(Set(rects.flatMap { [$0.xDp, $0.xDp + $0.widthDp] })).sorted()
        var area = 0
        for i in 0 ..< (xs.count - 1) {
            let x0 = xs[i]
            let x1 = xs[i + 1]
            if x1 <= x0 { continue }
            let slabWidth = x1 - x0
            let spans = rects
                .filter { $0.xDp <= x0 && $0.xDp + $0.widthDp >= x1 }
                .map { ($0.yDp, $0.yDp + $0.heightDp) }
                .sorted { $0.0 < $1.0 }
            var coveredY = 0
            var curStart = Int.min
            var curEnd = Int.min
            for (y0, y1) in spans {
                if y0 > curEnd {
                    if curEnd > Int.min { coveredY += curEnd - curStart }
                    curStart = y0
                    curEnd = y1
                } else if y1 > curEnd {
                    curEnd = y1
                }
            }
            if curEnd > Int.min { coveredY += curEnd - curStart }
            area += slabWidth * coveredY
        }
        return area
    }

    /// Unobstructed fraction (spec §2): 1 minus the union area of all
    /// visible docked + floating panels and reserved chrome, clipped
    /// to the viewport, over the viewport area. 1.0 in Zen (the toggle
    /// itself is excluded as chrome below the measurement threshold,
    /// spec §6) and for a zero-size viewport.
    public static func unobstructedFraction(_ state: LpLayoutState) -> Float {
        if state.zen { return 1.0 }
        let vp = state.viewport
        let total = vp.width * vp.height
        if total <= 0 { return 1.0 }
        let rects = chromeRects(state)
            + registry.compactMap { panelRect(state, $0) }
        let covered = min(unionArea(rects), total)
        return 1.0 - Float(covered) / Float(total)
    }

    // ---- Narrow rule (spec §3.2) ----

    /// Narrow-viewport pass: side docks collapse to their minimum and
    /// panels that no longer fit move to FLOATING rather than clipping
    /// (spec §3.2). The trigger is the world floor: when both dock
    /// minima plus MIN_WORLD_WIDTH_DP exceed the viewport width, the
    /// RIGHT dock's panels float (LEFT keeps the people panels).
    public static func applyNarrowRule(_ state: LpLayoutState) -> LpLayoutState {
        if viewportClass(state.viewport) == .wide { return state }
        let geo = geometryFor(state.packKey)
        var next = state
        next.panels = applyNarrowRulePanels(state.panels, state.viewport, geo)
        return next
    }

    private static func applyNarrowRulePanels(
        _ panels: [String: LpPanelState], _ viewport: LpViewport,
        _ geo: LpPackGeometry
    ) -> [String: LpPanelState] {
        if viewport.width >= narrowBreakpointDp { return panels }
        let dockW = geo.sideDockMinWidthDp
        var out: [String: LpPanelState] = [:]
        for (id, panelState) in panels {
            guard def(id) != nil else { out[id] = panelState; continue }
            if (panelState.slot == .left || panelState.slot == .right)
                && panelState.open && id != "world_3d" {
                var next = panelState
                next.widthDp = dockW
                out[id] = next
            } else {
                out[id] = panelState
            }
        }
        if dockW + dockW + minWorldWidthDp > viewport.width {
            var cascade = 0
            var floated: [String: LpPanelState] = [:]
            for (id, panelState) in out {
                guard def(id) != nil else { floated[id] = panelState; continue }
                if panelState.slot == .right && panelState.open && id != "world_3d" {
                    var rect = centredFloatRect(
                        geo.floatingDefaultWidthDp,
                        geo.floatingDefaultHeightDp, viewport
                    )
                    rect.xDp = min(
                        rect.xDp + cascade * floatCascadeDp,
                        max(viewport.width - rect.widthDp, 0)
                    )
                    rect.yDp = min(
                        rect.yDp + cascade * floatCascadeDp,
                        max(viewport.height - rect.heightDp, 0)
                    )
                    cascade += 1
                    var next = panelState
                    next.slot = .floating
                    next.floatRectDp = rect
                    next.widthDp = rect.widthDp
                    next.heightDp = rect.heightDp
                    floated[id] = next
                } else {
                    floated[id] = panelState
                }
            }
            out = floated
        }
        return out
    }

    // ---- Validation (spec §8) ----

    /// Definition errors; empty = valid. Catches duplicate ids, a
    /// default slot outside the panel's allowed set, a panel claiming
    /// BASE other than WORLD_3D, a panel claiming TOP/BOTTOM other than
    /// CHAT (BOTTOM), and a missing geometry record for a pack key.
    public static func validate(_ state: LpLayoutState) -> [String] {
        var errors: [String] = []
        var seen = Set<String>()
        for panelDef in registry {
            if !seen.insert(panelDef.id).inserted {
                errors.append("duplicate panel id \(panelDef.id)")
            }
            if !panelDef.allowedSlots.contains(panelDef.defaultSlot) {
                errors.append(
                    "panel \(panelDef.id) default slot \(panelDef.defaultSlot.rawValue) not in allowed slots"
                )
            }
            if panelDef.defaultSlot == .base && panelDef.id != "world_3d" {
                errors.append("panel \(panelDef.id) claims BASE (only WORLD_3D may)")
            }
            if (panelDef.defaultSlot == .top || panelDef.defaultSlot == .bottom)
                && panelDef.id != "chat" {
                errors.append(
                    "panel \(panelDef.id) claims reserved slot \(panelDef.defaultSlot.rawValue) (only CHAT may claim BOTTOM)"
                )
            }
        }
        for panelDef in registry {
            if panelDef.id == "world_3d" { continue }
            if panelDef.allowedSlots.contains(.base) {
                errors.append("panel \(panelDef.id) allows BASE")
            }
        }
        if geometryFor(state.packKey).packKey != resolvedPackKey(state.packKey) {
            errors.append("no geometry for pack \(state.packKey)")
        }
        return errors
    }

    // ---- Persistence (spec §7) ----
    // Keys are namespaced per pack: layout.pack.<key>.panel.<id>.*.
    // O1-implementation extensions of the §7 schema (needed for a true
    // round-trip, V-O1-6): layout.panel.<id>.minimised,
    // layout.panel.<id>.prevSlot, layout.panel.<id>.prevFloatXdp /
    // .prevFloatYdp / .prevFloatWidthDp / .prevFloatHeightDp.

    public static func toProperties(_ state: LpLayoutState) -> [String: String] {
        var out: [String: String] = [:]
        out["layout.schemaVersion"] = "1"
        out["layout.packKey"] = state.packKey
        out["layout.paletteKey"] = state.paletteKey
        out["layout.zen"] = state.zen ? "true" : "false"
        // O7-a slice 1 (pc be19cf5b, D-O7-8): the viewport the
        // state was saved at, so a load never crushes a wide layout
        // with the provisional launch viewport (DockedSessionHost's
        // 390x844 iPhone-14 placeholder, or pc's 880x560). The
        // loader reads these back as the load viewport
        // (DockedSessionWindow.loadLayoutState). Additive keys,
        // schema stays v1 — files written before O7 carry neither
        // and load exactly as today (fail-open). iOS points are
        // the density-independent unit here, so the `Dp` key names
        // carry over unchanged from the bridge schema.
        out["layout.viewportWidthDp"] = String(state.viewport.width)
        out["layout.viewportHeightDp"] = String(state.viewport.height)
        for (id, panelState) in state.panels {
            let prefix = "layout.pack.\(state.packKey).panel.\(id)"
            out["\(prefix).open"] = panelState.open ? "true" : "false"
            out["\(prefix).slot"] = panelState.slot.rawValue
            out["\(prefix).widthDp"] = String(panelState.widthDp)
            out["\(prefix).heightDp"] = String(panelState.heightDp)
            out["\(prefix).stackIndex"] = String(panelState.stackIndex)
            out["\(prefix).minimised"] = panelState.minimised ? "true" : "false"
            if let rect = panelState.floatRectDp {
                out["\(prefix).floatXdp"] = String(rect.xDp)
                out["\(prefix).floatYdp"] = String(rect.yDp)
                out["\(prefix).floatWidthDp"] = String(rect.widthDp)
                out["\(prefix).floatHeightDp"] = String(rect.heightDp)
            }
            if let prev = panelState.prevSlot {
                out["\(prefix).prevSlot"] = prev.rawValue
            }
            if let rect = panelState.prevFloatRectDp {
                out["\(prefix).prevFloatXdp"] = String(rect.xDp)
                out["\(prefix).prevFloatYdp"] = String(rect.yDp)
                out["\(prefix).prevFloatWidthDp"] = String(rect.widthDp)
                out["\(prefix).prevFloatHeightDp"] = String(rect.heightDp)
            }
        }
        return out
    }

    /// O5: load the NAMED pack's namespaced keys from a map that may
    /// hold several packs (the UserDefaults dictionary after the O5
    /// merge-save). Unlike `fromProperties` this never reads
    /// `layout.packKey` from the map — the caller names the pack, so
    /// a switch into lcars loads lcars' stored panels, not whatever
    /// pack was saved last (the pre-O5 loader read the map's
    /// top-level packKey and the pre-O5 save overwrote the
    /// dictionary with one pack, so per-pack memory did not exist —
    /// D-O5-3 was unimplementable until this function + the merged
    /// save landed; C-O5-7). Unknown key -> polished;
    /// schemaVersion > 1 -> the named pack's defaults; never throws.
    public static func fromPropertiesForPack(
        _ map: [String: String], packKey: String, viewport: LpViewport,
        currentPaletteKey: String = "ink"
    ) -> LpLayoutState {
        fromPropertiesOrDefaults(
            map, viewport: viewport,
            currentPaletteKey: currentPaletteKey, packKeyOverride: packKey
        )
    }

    /// Fail-open load (D-O1-9): a missing key takes the panel/pack
    /// default; an unknown panel id is dropped; an unknown slot falls
    /// back to the panel's default slot; an out-of-range size clamps
    /// to the pack's min/max; a corrupt file — or a schemaVersion newer
    /// than the code understands — loads whole-layout defaults.
    /// Loading never throws to the caller.
    public static func fromProperties(
        _ map: [String: String], viewport: LpViewport,
        currentPaletteKey: String = "ink"
    ) -> LpLayoutState {
        fromPropertiesOrDefaults(
            map, viewport: viewport, currentPaletteKey: currentPaletteKey,
            packKeyOverride: nil
        )
    }

    /// The shared loader. A named `packKeyOverride` (O5) resolves
    /// first, so the schemaVersion > 1 fallback is that pack's
    /// defaults, not polished's; with no override the pack comes
    /// from the map's `layout.packKey`, exactly as before.
    private static func fromPropertiesOrDefaults(
        _ map: [String: String], viewport: LpViewport,
        currentPaletteKey: String = "ink",
        packKeyOverride: String? = nil
    ) -> LpLayoutState {
        let version = map["layout.schemaVersion"].flatMap(Int.init) ?? 1
        let packKey = packKeyOverride.map(resolvedPackKey)
            ?? resolvedPackKey(map["layout.packKey"] ?? LayoutPacks.default.key)
        if version > 1 { return defaultState(packKey, viewport: viewport) }
        let paletteKey = resolvedPaletteKey(map["layout.paletteKey"], currentPaletteKey: currentPaletteKey)
        let zen = strictBool(map["layout.zen"]) ?? false
        let geo = geometryFor(packKey)
        var panels: [String: LpPanelState] = [:]
        for panelDef in registry {
            let prefix = "layout.pack.\(packKey).panel.\(panelDef.id)"
            let defaultState = defaultPanelState(panelDef, geo, viewport)
            if panelDef.id == "world_3d" {
                panels[panelDef.id] = defaultState
                continue
            }
            let open = strictBool(map["\(prefix).open"]) ?? defaultState.open
            let slotRaw = map["\(prefix).slot"].flatMap { LpDockSlot(rawValue: $0) }
            let slot = slotRaw ?? panelDef.defaultSlot
            let slotOk = panelDef.allowedSlots.contains(slot) ? slot : panelDef.defaultSlot
            let width = min(max(map["\(prefix).widthDp"].flatMap(Int.init) ?? defaultState.widthDp,
                                0), max(viewport.width, 1))
            let height = min(max(map["\(prefix).heightDp"].flatMap(Int.init) ?? defaultState.heightDp,
                                 0), max(viewport.height, 1))
            let stackIndex = max(map["\(prefix).stackIndex"].flatMap(Int.init) ?? 0, 0)
            let minimised = strictBool(map["\(prefix).minimised"]) ?? false
            // A closed panel carries no float rect (O1 V-O1-6 canonical
            // closed representation; O2 V-O2-9 open-gate, carried from
            // linkpoint-pc ee11e998 PcLayoutModel.kt +6/−1): without
            // the open gate, a closed panel whose def floats would
            // load a centred rect the default state does not have,
            // breaking the persistence round-trip (the V-O2-9 garbage
            // case). The iOS O1 mirror (cycle 122) shipped without
            // this gate — the O2 leg adds it here.
            let floatRect: LpRect? = (open && slotOk == .floating)
                ? floatRectFrom(map, prefix, viewport, geo) : nil
            let prevSlot = map["\(prefix).prevSlot"].flatMap { LpDockSlot(rawValue: $0) }
            let prevFloat = prevFloatRectFrom(map, prefix)
            panels[panelDef.id] = LpPanelState(
                open: open, slot: open ? slotOk : .hidden,
                widthDp: width, heightDp: height, floatRectDp: floatRect,
                stackIndex: stackIndex, minimised: minimised,
                prevSlot: open ? nil : prevSlot,
                prevFloatRectDp: open ? nil : prevFloat
            )
        }
        let state = LpLayoutState(
            packKey: packKey, paletteKey: paletteKey, zen: zen,
            panels: panels, viewport: viewport
        )
        return applyNarrowRule(state)
    }

    private static func floatRectFrom(
        _ map: [String: String], _ prefix: String,
        _ viewport: LpViewport, _ geo: LpPackGeometry
    ) -> LpRect {
        if let fx = map["\(prefix).floatXdp"].flatMap(Int.init),
           let fy = map["\(prefix).floatYdp"].flatMap(Int.init),
           let fw = map["\(prefix).floatWidthDp"].flatMap(Int.init),
           let fh = map["\(prefix).floatHeightDp"].flatMap(Int.init) {
            return clampFloatRect(LpRect(xDp: fx, yDp: fy, widthDp: fw, heightDp: fh), viewport)
        }
        return centredFloatRect(
            geo.floatingDefaultWidthDp, geo.floatingDefaultHeightDp, viewport
        )
    }

    private static func prevFloatRectFrom(
        _ map: [String: String], _ prefix: String
    ) -> LpRect? {
        guard let fx = map["\(prefix).prevFloatXdp"].flatMap(Int.init),
              let fy = map["\(prefix).prevFloatYdp"].flatMap(Int.init),
              let fw = map["\(prefix).prevFloatWidthDp"].flatMap(Int.init),
              let fh = map["\(prefix).prevFloatHeightDp"].flatMap(Int.init) else {
            return nil
        }
        return LpRect(xDp: fx, yDp: fy, widthDp: fw, heightDp: fh)
    }

    /// Strict boolean: only "true"/"false" parse; anything else is nil
    /// (the bridge model's toBooleanStrictOrNull).
    private static func strictBool(_ raw: String?) -> Bool? {
        switch raw {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }
}

// Session 1778: desktop floater host pure seam
// (Android DesktopFloatersHost.kt:45-148 +
// LayoutPackStateController.enforceFloaterRect,
// read live @4b91a63d). Screen-mode classification,
// nav-destination -> panel-id mapping, minimum-size
// enforcement, and default floater placement. The
// SwiftUI host (drag/resize, z-order, shade, modal
// overlay) is still owed; no view invented here.
// UNVERIFIED-ON-APPLE.

/// Android `DesktopScreenMode`.
enum DesktopScreenMode: Equatable {
    case baseWorld
    case floater
    case modalOverlay
}

/// Android shell `NavDestination` cases that map to
/// desktop floater panels (plus world/more -> nil).
enum DesktopNavDestination: Equatable {
    case chat, friends, radar, map, inventory
    case outfits, objects, parcel, transactions
    case muteList, world, more
}

enum DesktopFloaterHostPolicy {
    static let modalOverlayIds: Set<String> = [
        "login", "connecting", "appearance_sheet",
        "settings_backup",
    ]

    /// Android `resolveDesktopScreenMode`: trimmed,
    /// lowercased; world ids are the base layer, the
    /// four modal ids overlay, everything else floats
    /// (unknown ids included -- Android has no nil).
    static func screenMode(
        forScreenId screenId: String
    ) -> DesktopScreenMode {
        let id = screenId
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch id {
        case "world_3d", "world":
            return .baseWorld
        case _ where modalOverlayIds.contains(id):
            return .modalOverlay
        default:
            return .floater
        }
    }

    /// Android `NavDestination.toDesktopFloaterPanelId`.
    static func floaterPanelId(
        for destination: DesktopNavDestination
    ) -> String? {
        switch destination {
        case .chat: return "chat"
        case .friends: return "friends"
        case .radar: return "radar"
        case .map: return "map"
        case .inventory: return "inventory"
        case .outfits: return "outfits"
        case .objects: return "objects"
        case .parcel: return "parcel"
        case .transactions: return "transactions"
        case .muteList: return "mute_list"
        case .world, .more: return nil
        }
    }

    /// Android MIN_FLOATER_WIDTH_DP / HEIGHT_DP.
    static let minFloaterWidthDp = 216
    static let minFloaterHeightDp = 96

    /// Visible shaded title-bar height. Android's
    /// DEFAULT_SHADED_HEADER_HEIGHT_DP is 26; the iOS
    /// floater title bar is the 44 pt touch floor
    /// (DockedPanelHostViews height when shaded).
    static let defaultShadedHeaderHeightDp = 44

    /// Android `enforceFloaterRect`: floor the size at
    /// 216x96 (capped by the viewport itself), then
    /// clamp fully inside via LpLayoutModel. Session
    /// 1926 (Android b84744a4): a shaded floater
    /// clamps y by its visible header height while
    /// preserving the unshaded stored height, so it
    /// can sit lower than a full-height clamp allows;
    /// unshading re-enforces with the full height.
    static func enforceFloaterRect(
        _ rect: LpRect, viewport: LpViewport,
        shaded: Bool = false,
        headerHeightDp: Int = defaultShadedHeaderHeightDp
    ) -> LpRect {
        let minW = min(minFloaterWidthDp, viewport.width)
        let minH = min(minFloaterHeightDp, viewport.height)
        let sized = LpRect(
            xDp: rect.xDp, yDp: rect.yDp,
            widthDp: max(rect.widthDp, minW),
            heightDp: max(rect.heightDp, minH)
        )
        return LpLayoutModel.clampFloatRect(
            sized, viewport,
            effectiveHeightDp: shaded
                ? max(headerHeightDp, 1) : sized.heightDp
        )
    }

    /// Android `resolveDesktopFloaterRect`: persisted
    /// rect wins (enforced); otherwise the panel's
    /// deterministic default placement, enforced.
    /// Inventory's y uses height-460 for a 440 height
    /// on Android -- preserved, not harmonised.
    static func resolveFloaterRect(
        panelId: String,
        persistedRect: LpRect?,
        viewport: LpViewport,
        packKey: String,
        shaded: Bool = false,
        headerHeightDp: Int = defaultShadedHeaderHeightDp
    ) -> LpRect {
        if let persistedRect {
            return enforceFloaterRect(
                persistedRect, viewport: viewport,
                shaded: shaded,
                headerHeightDp: headerHeightDp
            )
        }
        let geometry = LpLayoutModel.geometryFor(packKey)
        let defaultW = max(
            geometry.floatingDefaultWidthDp,
            minFloaterWidthDp
        )
        let defaultH = max(
            geometry.floatingDefaultHeightDp,
            minFloaterHeightDp
        )
        let margin = 16
        let raw: LpRect
        switch panelId {
        case "chat":
            raw = LpRect(
                xDp: margin,
                yDp: max(viewport.height - defaultH - margin,
                         margin),
                widthDp: max(defaultW, 440),
                heightDp: max(min(defaultH, 320), 220)
            )
        case "friends":
            raw = LpRect(
                xDp: margin, yDp: margin,
                widthDp: 340, heightDp: 420
            )
        case "radar":
            raw = LpRect(
                xDp: max(viewport.width - 340 - margin,
                         margin),
                yDp: margin,
                widthDp: 340, heightDp: 380
            )
        case "inventory":
            raw = LpRect(
                xDp: max(viewport.width - 420 - margin,
                         margin),
                yDp: max(viewport.height - 460 - margin,
                         margin),
                widthDp: 420, heightDp: 440
            )
        case "map":
            raw = LpRect(
                xDp: max((viewport.width - 460) / 2, margin),
                yDp: margin + 24,
                widthDp: 460, heightDp: 400
            )
        default:
            let idx = max(
                LpLayoutModel.registry.firstIndex {
                    $0.id == panelId
                } ?? 0, 0
            )
            let step = (idx % 8)
                * LpLayoutModel.floatCascadeDp
            raw = LpRect(
                xDp: margin + 48 + step,
                yDp: margin + 48 + step,
                widthDp: defaultW, heightDp: defaultH
            )
        }
        return enforceFloaterRect(
            raw, viewport: viewport,
            shaded: shaded,
            headerHeightDp: headerHeightDp
        )
    }
}

// MARK: - Desktop floater host composition (session 1779)

//
// Pure composition seam for the SwiftUI DesktopFloatersHost
// still owed: which panels render as floaters, in what
// z-order, which sit in the minimised tray, and where each
// visible floater sits. Android DesktopFloatersHost.kt
// :170-415 @7a1827ee. The host view owns drag/resize,
// callbacks, and content builders; this policy owns the
// selection/ordering/routing decisions only.

/// One open panel as the desktop host renders it (c929:
/// renamed from DesktopFloaterEntry -- that name is the
/// s1775 View-menu/taskbar pill entry in
/// SemanticLookPrimitivesPolicy.swift; two top-level
/// types with one name is an invalid redeclaration).
/// `rect`
/// is nil for minimised entries (Android resolves a rect
/// only for visible floaters).
struct DesktopFloaterHostEntry: Equatable {
    var panelDef: LpPanelDef
    var panelState: LpPanelState
    var rect: LpRect?
    var isFocused: Bool
    var shaded: Bool
}

/// The host's panel composition for one layout state.
struct DesktopFloaterComposition: Equatable {
    var visible: [DesktopFloaterHostEntry]
    var minimised: [DesktopFloaterHostEntry]
    var topStackIndex: Int

    var showsMinimisedTray: Bool { !minimised.isEmpty }
}

/// Android `DesktopFloaterPanelContent` routing: which
/// screen a floater body hosts. Unknown ids fall through
/// to More, exactly as Android's else branch does.
enum DesktopFloaterContentRoute: Equatable {
    case chat
    case peopleHub
    case radar
    case map
    case inventory
    case outfits
    case areaSearch
    case parcel
    case gridSearch
    case transactions
    case blockedList
    case voice
    case more
}

enum DesktopFloaterCompositionPolicy {
    static let hostIdentifier = "desktop_floaters_host"
    static let worldBaseIdentifier =
        "desktop_world_base_layer"
    static let minimisedTrayIdentifier =
        "desktop_minimised_tray"
    static let modalIdentifier =
        "desktop_modal_overlay_dialog"
    static let modalContentIdentifier =
        "desktop_modal_overlay_content"
    static let loginModalBackdropIdentifier =
        "desktop_login_modal_backdrop"
    static let loginModalContainerIdentifier =
        "desktop_login_modal_container"
    static let restoreAccessibilityLabelKey =
        "desktop_floater_restore_cd"
    static let modalCloseAccessibilityLabelKey =
        "desktop_floater_modal_close_cd"

    // Minimised tray metrics (Android :248-276): bottom-
    // centre row, 16x12 padding, restore chips at least
    // 48x48.
    static let trayHorizontalPaddingDp = 16
    static let trayVerticalPaddingDp = 12
    static let restoreChipMinSizeDp = 48

    // Modal metrics (Android :305-351): overlay dialog
    // caps at 720 wide / 680 tall; the login container
    // is 420...960 wide, at most 760 tall, 24 padding.
    static let modalMaxWidthDp = 720
    static let modalContentMaxHeightDp = 680
    static let loginModalMinWidthDp = 420
    static let loginModalMaxWidthDp = 960
    static let loginModalMaxHeightDp = 760
    static let loginModalPaddingDp = 24

    static func restoreIdentifier(
        panelId: String
    ) -> String {
        "desktop_restore_\(panelId)"
    }

    /// Android clamps the measured host size to at
    /// least 1dp per axis before it becomes the live
    /// viewport (:183-186).
    static func liveViewport(
        widthDp: Int, heightDp: Int
    ) -> LpViewport {
        LpViewport(
            widthPx: max(widthDp, 1),
            heightPx: max(heightDp, 1)
        )
    }

    /// Android shows the modal overlay only when title,
    /// dismiss handler, and content are ALL present
    /// (:301); any one missing renders nothing.
    static func shouldShowModal(
        hasTitle: Bool,
        hasDismissHandler: Bool,
        hasContent: Bool
    ) -> Bool {
        hasTitle && hasDismissHandler && hasContent
    }

    /// Android `desktopFloaterTitle`: the localised
    /// label key for known panels, nil for the rest
    /// (the host then uses the registry title verbatim).
    static func titleLabelKey(
        panelId: String
    ) -> String? {
        switch panelId {
        case "chat": return "tab_chat"
        case "friends": return "tab_people"
        case "radar": return "tab_radar"
        case "map": return "tab_map"
        case "inventory": return "tab_inventory"
        case "outfits": return "tab_outfits"
        case "objects": return "tab_objects"
        case "parcel": return "tab_parcel"
        case "search":
            return "shell_split_cockpit_pane_search"
        case "voice":
            return "shell_split_cockpit_pane_voice"
        case "transactions": return "tab_transactions"
        case "mute_list": return "tab_mute_list"
        default: return nil
        }
    }

    static func contentRoute(
        panelId: String
    ) -> DesktopFloaterContentRoute {
        switch panelId {
        case "chat": return .chat
        case "friends", "groups", "notices":
            return .peopleHub
        case "radar": return .radar
        case "map": return .map
        case "inventory": return .inventory
        case "outfits": return .outfits
        case "objects", "area_search":
            return .areaSearch
        case "parcel": return .parcel
        case "search": return .gridSearch
        case "transactions": return .transactions
        case "mute_list", "blacklist":
            return .blockedList
        case "voice": return .voice
        default: return .more
        }
    }

    /// Android host composition (:205-246): zen hides
    /// every floater and the tray (the world base and
    /// modal still render -- the host's concern, not
    /// this policy's). Open entries follow registry
    /// order, skipping world_3d, missing states, and
    /// closed panels. Visible floaters sort by
    /// stackIndex ascending (stable, so equal indices
    /// keep registry order); every floater at the top
    /// index counts as focused, ties included.
    /// Minimised entries keep registry order for the
    /// tray. Visible rects resolve through
    /// DesktopFloaterHostPolicy against the live
    /// viewport and the state's pack.
    static func compose(
        state: LpLayoutState,
        registry: [LpPanelDef] = LpLayoutModel.registry,
        shadedPanelIds: Set<String> = []
    ) -> DesktopFloaterComposition {
        guard !state.zen else {
            return DesktopFloaterComposition(
                visible: [], minimised: [],
                topStackIndex: 0
            )
        }
        let openEntries: [(LpPanelDef, LpPanelState)] =
            registry.compactMap { panelDef in
                if panelDef.id == "world_3d" { return nil }
                guard let panelState =
                    state.panels[panelDef.id],
                    panelState.open
                else { return nil }
                return (panelDef, panelState)
            }
        let visibleStates = openEntries
            .filter { !$0.1.minimised }
            .sorted { $0.1.stackIndex < $1.1.stackIndex }
        let topStackIndex = visibleStates
            .map { $0.1.stackIndex }.max() ?? 0
        let visible = visibleStates.map {
            panelDef, panelState in
            DesktopFloaterHostEntry(
                panelDef: panelDef,
                panelState: panelState,
                rect: DesktopFloaterHostPolicy
                    .resolveFloaterRect(
                        panelId: panelDef.id,
                        persistedRect: panelState.floatRectDp,
                        viewport: state.viewport,
                        packKey: state.packKey,
                        shaded: shadedPanelIds
                            .contains(panelDef.id)
                    ),
                isFocused: panelState.stackIndex
                    == topStackIndex,
                shaded: shadedPanelIds
                    .contains(panelDef.id)
            )
        }
        let minimised = openEntries
            .filter { $0.1.minimised }
            .map { panelDef, panelState in
                DesktopFloaterHostEntry(
                    panelDef: panelDef,
                    panelState: panelState,
                    rect: nil,
                    isFocused: false,
                    shaded: shadedPanelIds
                        .contains(panelDef.id)
                )
            }
        return DesktopFloaterComposition(
            visible: visible,
            minimised: minimised,
            topStackIndex: topStackIndex
        )
    }
}
