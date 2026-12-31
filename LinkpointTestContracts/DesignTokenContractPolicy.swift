// Mirror cycle 478 (iOS): Android PR #235 merge 5de466d5
// "feat(theme): build-time design token codegen and explicit M3
// surface tokens" (20f +5739/-543, PAT-read exactly), translated
// to iOS parameters: touch, single-window phone/tablet, safe
// areas, strict lifecycle, points not dp, no Gradle.
//
// Shells need the token CONTRACT, not generated copies: Android
// checked in a canonical-tokens.json snapshot of linkpoint-design
// (schemaVersion 1) and generates immutable Kotlin catalogs from
// it at build time (:app:generateDesignTokens, verified by
// :app:verifyDesignTokensParity wired into :app:check + CI, zero
// new runtime dependencies). Copying Android's generated Kotlin
// (or its 2165-line snapshot) into this repo would create a second
// drifting source of truth, so this bounded chunk lands the pure
// contract iOS must satisfy when the snapshot import is wired:
// catalogue counts/keys, alias resolution, explicit-surface
// precedence, drift rules, and the exact iOS gap. It deliberately
// does NOT add the 4 new NavChrome cases (swissGrid / brutalist /
// skeuomorph / cyberpunk): every NavChrome switch in this repo is
// exhaustive over 17 cases and Appetize is the only compiler
// proof, so new cases land with their shells, not ahead of them.
//
// Credited prior iOS work, not duplicated: Palettes.swift (56
// packs, generated from Android Palettes.kt, cycles 80/157/337/
// 370), Theme.swift LayoutPacks (17 packs) + derived M3 surface
// containers (blend fallbacks below are the existing iOS/Android
// derivation), cycle-370 theme data, cycle-472 HUD surface AA.
//
// Android defects deliberately NOT copied:
//  - rawSurf2/surf2 silently prefer surfaceContainerHigh over the
//    palette's own surf2 token (kept here only as a pinned
//    contract note, not as iOS behaviour to adopt blindly).
//  - generated catalogs checked in beside their snapshot invite
//    hand edits; the contract is snapshot-is-truth + drift-fail.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

enum DesignTokenContractPolicy {
    static let schemaVersion = 4
    static let canonicalSource = "https://github.com/Kaleaon/linkpoint-design"
    /// Pinned schema v4 snapshot path in Linkpoint-Apple.
    static let iosSnapshotPath = "design-tokens/canonical-tokens.json"
    /// Android snapshot path for cross-platform reference.
    static let androidSnapshotPath = "app/src/main/design-tokens/canonical-tokens.json"

    // Catalogue shape: schema v4 unifies all 64 palettes and 21 layout packs
    // as canonical snapshot entries with zero missing keys on Apple.
    static let canonicalPaletteCount = 64
    static let extensionPaletteCount = 0
    static let totalPaletteCount = 64
    static let canonicalLayoutCount = 21
    static let extensionLayoutCount = 0
    static let totalLayoutCount = 21
    /// What iOS ships today (Palettes.all / LayoutPacks.all).
    static let iosPresentPaletteCount = 64
    static let iosPresentLayoutCount = 21

    /// Canonical schema v4 palette keys in snapshot order.
    static let canonicalPaletteKeys: [String] = [
        "ink", "pipboy_green", "pipboy_amber", "vaporwave", "retro_os",
        "cassette", "bauhaus", "midcentury", "vaulttec", "lcars",
        "lcars_blue", "metro", "metro_zune", "metro_magenta", "aero",
        "navy", "paper", "deco", "noir", "emerald", "amber", "crimson",
        "nouveau", "aurora", "burgundy", "calm", "charcoal", "deep",
        "forest", "rose", "royalb", "royals", "slatec", "slateg",
        "solarpunk", "cobalt", "gold", "lcars_tng", "metro_cyan",
        "stargate_atlantis", "stargate_sg1", "material_design",
        "material_design_dark", "liquid_glass", "liquid_glass_dark",
        "cyberv", "phosphor", "obsidian_copper", "celestial", "frost",
        "parchment", "pipboy_blue", "pipboy_white", "synthwave",
        "cyber_ice", "lcars_picard", "stargate_destiny", "pipboy_manual",
        "liquid_sky", "winamp_classic", "aero_aurora", "xmb_wave",
        "win95_classic", "aqua_pinstripe",
    ]
    /// Extension palettes (empty under schema v4; all 64 palettes are canonical).
    static let extensionPaletteKeys: [String] = []
    /// Canonical schema v4 layout keys in snapshot order.
    static let canonicalLayoutKeys: [String] = [
        "terminal", "pipboy", "win95", "swiss", "brutalist", "skeuomorph",
        "lcars", "metro", "frutiger_aero", "rule_rail", "press",
        "liquid_glass", "m3_expressive", "cyberpunk", "polished",
        "orbital", "compact", "stargate", "winamp", "psp_xmb", "mac_aqua",
    ]
    static let extensionLayoutKeys: [String] = []
    /// Exact iOS gap against the schema v4 contract (0 missing palettes/layouts).
    static let iosMissingPaletteKeys: [String] = []
    static let iosMissingLayoutKeys: [String] = []
    /// Display names pinned by cross-platform theme tests.
    static let newCanonicalLayoutNames: [String: String] = [
        "swiss": "Swiss Grid", "brutalist": "Brutalist",
        "skeuomorph": "Skeuomorph", "cyberpunk": "Cyberpunk",
    ]

    static let layoutAliases: [String: String] = [
        "art-deco": "rule_rail", "art_deco": "rule_rail",
        "frutiger-aero": "frutiger_aero", "glass": "frutiger_aero",
        "ink-terminal-modern": "terminal", "mac-aqua": "mac_aqua",
        "material3": "m3_expressive", "modern-glass": "liquid_glass",
        "modern_glass": "liquid_glass", "psp-xmb": "psp_xmb",
        "retro-os": "win95", "retro_os": "win95",
        "rules": "rule_rail", "sweep": "lcars",
        "tiles": "metro", "windows-phone-metro": "metro",
    ]
    static let paletteAliases: [String: String] = [
        "pipboy": "pipboy_green",
        "ink-terminal-modern": "ink",
        "retro-os": "retro_os",
        "cassette-futurism": "cassette",
        "mid-century": "midcentury",
        "vault-tec": "vaulttec",
        "lcars-blue": "lcars_blue",
        "metro-magenta": "metro_magenta",
    ]

    /// Family totals over all 64 canonical schema v4 palettes.
    static let familyTotals: [String: Int] = [
        "TERMINAL_NEON": 18, "CONSOLE_AMBER": 10, "METAL_JEWEL": 19,
        "DAYLIGHT": 17,
    ]

    // Canonical token fixes carried by PR #235.
    static let ruleRailCornerPt: Double = 0 // small/medium/large
    static let pressBodyFontIsSerif = true

    /// The 7 explicit M3 tonal surface tokens, codegen order.
    /// Canonical palettes carry all 7; extension palettes omit
    /// them and fall back to derivation.
    static let surfaceTokenOrder: [String] = [
        "surfaceDim", "surfaceContainerLowest", "surfaceContainerLow",
        "surfaceContainer", "surfaceContainerHigh",
        "surfaceContainerHighest", "surfaceBright",
    ]

    // MARK: Key resolution (Android resolveKey / byKey / isCanonical)

    /// nil/blank/unknown -> nil; alias -> canonical target.
    static func resolvePaletteKey(_ key: String?) -> String? {
        resolve(key, aliases: paletteAliases,
                known: Set(canonicalPaletteKeys + extensionPaletteKeys))
    }

    static func resolveLayoutKey(_ key: String?) -> String? {
        resolve(key, aliases: layoutAliases,
                known: Set(canonicalLayoutKeys + extensionLayoutKeys))
    }

    private static func resolve(_ key: String?, aliases: [String: String],
                                known: Set<String>) -> String? {
        guard let key, !key.trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        let mapped = aliases[key] ?? key
        return known.contains(mapped) ? mapped : nil
    }

    /// byKey fallbacks: palette -> first (ink), layout -> DEFAULT.
    static func paletteKeyOrDefault(_ key: String?) -> String {
        resolvePaletteKey(key) ?? "ink"
    }

    static func layoutKeyOrDefault(_ key: String?) -> String {
        resolveLayoutKey(key) ?? "polished"
    }

    static func isCanonicalPalette(_ key: String?) -> Bool {
        guard let resolved = resolvePaletteKey(key) else { return false }
        return canonicalPaletteKeys.contains(resolved)
    }

    static func isCanonicalLayout(_ key: String?) -> Bool {
        guard let resolved = resolveLayoutKey(key) else { return false }
        return canonicalLayoutKeys.contains(resolved)
    }

    /// True only when iOS actually ships the resolved key today.
    static func isPresentOnIosPalette(_ key: String?) -> Bool {
        guard let resolved = resolvePaletteKey(key) else { return false }
        return !iosMissingPaletteKeys.contains(resolved)
    }

    static func isPresentOnIosLayout(_ key: String?) -> Bool {
        guard let resolved = resolveLayoutKey(key) else { return false }
        return !iosMissingLayoutKeys.contains(resolved)
    }

    // MARK: Explicit surface precedence (Android Theme.kt)

    enum SurfaceSource: Equatable {
        case explicit // canonical token wins
        case voidOverride // useVoidBackground forces void ramp
        case derivedWhite
        case derivedBackground // rawBg
        case derivedBlendLow // blend(bg, surf, 0.55)
        case derivedSurf // rawSurf
        case derivedSurf2 // rawSurf2
        case derivedBlendHighest // blend(surf2, ink, 0.08 light/0.10 dark)
        case derivedBlendDim // blend(bg, ink, 0.06) light
        case derivedHighest // surfHighest (dark bright)
    }

    /// Per-token source. forceVoid beats explicit tokens; explicit
    /// beats derivation; extension palettes (no explicit) derive.
    static func surfaceSource(token: String, forceVoid: Bool,
                              hasExplicit: Bool,
                              effectiveLight: Bool) -> SurfaceSource? {
        guard surfaceTokenOrder.contains(token) else { return nil }
        if forceVoid { return .voidOverride }
        if hasExplicit { return .explicit }
        switch token {
        case "surfaceContainerLowest":
            return effectiveLight ? .derivedWhite : .derivedBackground
        case "surfaceContainerLow": return .derivedBlendLow
        case "surfaceContainer": return .derivedSurf
        case "surfaceContainerHigh": return .derivedSurf2
        case "surfaceContainerHighest": return .derivedBlendHighest
        case "surfaceDim":
            return effectiveLight ? .derivedBlendDim : .derivedBackground
        case "surfaceBright":
            return effectiveLight ? .derivedWhite : .derivedHighest
        default: return nil
        }
    }

    // MARK: Codegen / drift contract

    enum DriftVerdict: Equatable {
        case inSync
        case drifted(file: String) // regenerate, never hand-edit
    }

    /// verifyDesignTokensParity: generated content differing from
    /// the snapshot is a build failure naming the file.
    static func driftVerdict(generatedMatchesSnapshot: Bool,
                             file: String) -> DriftVerdict {
        generatedMatchesSnapshot ? .inSync : .drifted(file: file)
    }

    /// iOS translation rules for the owed snapshot import.
    static let iosImportRules: [String] = [
        "snapshot is the single source of truth; generated Swift is never hand-edited",
        "drift check runs in CI/Appetize path, not at app runtime",
        "zero new runtime dependencies; no reflection",
        "dp values translate to pt; 44pt HIG floor still applies to controls",
        "new NavChrome cases land only with exhaustive-switch shells",
    ]
}
