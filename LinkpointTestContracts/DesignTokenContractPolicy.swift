// Schema v6 canonical design-token contract (100% parity with
// Kaleaon/linkpoint-design via DesignTokens/canonical-tokens.json
// and scripts/generate_design_tokens.py).

import Foundation

enum DesignTokenContractPolicy {
    static let schemaVersion = 6
    static let canonicalSource = "https://github.com/Kaleaon/linkpoint-design"
    static let androidSnapshotPath = "app/src/main/design-tokens/canonical-tokens.json"
    static let appleSnapshotPath = "DesignTokens/canonical-tokens.json"

    // Catalogue shape: all 64 palettes and 21 layout packs are
    // canonical in schema v6 (zero ungenerated extensions).
    static let canonicalPaletteCount = 64
    static let extensionPaletteCount = 0
    static let totalPaletteCount = 64
    static let canonicalLayoutCount = 21
    static let extensionLayoutCount = 0
    static let totalLayoutCount = 21
    /// What iOS ships today (Palettes.all / LayoutPacks.all).
    static let iosPresentPaletteCount = 64
    static let iosPresentLayoutCount = 21

    /// Canonical palette keys in snapshot order (64 palettes).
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
    /// All palettes are canonical in schema v6.
    static let extensionPaletteKeys: [String] = []

    /// Canonical layout keys in snapshot order (21 layouts).
    static let canonicalLayoutKeys: [String] = [
        "terminal", "pipboy", "win95", "swiss", "brutalist", "skeuomorph",
        "lcars", "metro", "frutiger_aero", "rule_rail", "press",
        "liquid_glass", "m3_expressive", "cyberpunk", "polished",
        "orbital", "compact", "stargate", "winamp", "psp_xmb", "mac_aqua",
    ]
    /// All layouts are canonical in schema v6.
    static let extensionLayoutKeys: [String] = []

    /// Zero iOS gap against the canonical schema v6 contract.
    static let iosMissingPaletteKeys: [String] = []
    static let iosMissingLayoutKeys: [String] = []

    /// Display names pinned by canonical schema v6.
    static let newCanonicalLayoutNames: [String: String] = [
        "swiss": "Swiss Grid", "brutalist": "Brutalist",
        "skeuomorph": "Skeuomorph", "cyberpunk": "Cyberpunk",
    ]

    static let layoutAliases: [String: String] = [
        "art_deco": "rule_rail", "modern_glass": "liquid_glass",
        "material3": "m3_expressive", "retro_os": "win95",
        "sweep": "lcars", "tiles": "metro", "glass": "frutiger_aero",
        "rules": "rule_rail", "retro-os": "win95",
        "frutiger-aero": "frutiger_aero", "art-deco": "rule_rail",
        "modern-glass": "liquid_glass", "windows-phone-metro": "metro",
        "ink-terminal-modern": "terminal", "psp-xmb": "psp_xmb",
        "mac-aqua": "mac_aqua",
    ]
    static let paletteAliases: [String: String] = [
        "pipboy": "pipboy_green",
        "ink-terminal-modern": "ink",
        "pipboy-amber": "pipboy_amber",
        "retro-os": "retro_os",
        "cassette-futurism": "cassette",
        "mid-century": "midcentury",
        "vault-tec": "vaulttec",
        "lcars-blue": "lcars_blue",
        "lcars-tng": "lcars_tng",
        "windows-phone-metro": "metro",
        "metro-zune": "metro_zune",
        "metro-magenta": "metro_magenta",
        "metro-cyan": "metro_cyan",
        "frutiger-aero": "aero",
        "navy-gold": "navy",
        "paper-ink": "paper",
        "art-deco": "deco",
        "neo-noir-neon": "noir",
        "emerald-silver": "emerald",
        "midnight-amber": "amber",
        "obsidian-crimson": "crimson",
        "art-nouveau": "nouveau",
        "aurora-glass-night": "aurora",
        "burgundy-rose-gold": "burgundy",
        "calm-clinical": "calm",
        "charcoal-champagne": "charcoal",
        "deep-purple-platinum": "deep",
        "forest-copper": "forest",
        "rose-gold": "rose",
        "royal-bronze": "royalb",
        "royal-silver": "royals",
        "slate-cyan": "slatec",
        "slate-gunmetal": "slateg",
        "solarpunk-civic": "solarpunk",
        "linkpoint-cobalt": "cobalt",
        "linkpoint-gold": "gold",
        "stargate-atlantis": "stargate_atlantis",
        "stargate-sg1": "stargate_sg1",
        "material-design": "material_design",
        "material-design-dark": "material_design_dark",
        "liquid-glass": "liquid_glass",
        "liquid-glass-dark": "liquid_glass_dark",
        "cyber-violet": "cyberv",
        "phosphor-matrix": "phosphor",
        "obsidian-copper": "obsidian_copper",
        "celestial-sapphire": "celestial",
        "nordic-frost": "frost",
        "parchment-warm": "parchment",
        "pipboy-blue": "pipboy_blue",
        "pipboy-white": "pipboy_white",
        "cyber-ice": "cyber_ice",
        "lcars-picard": "lcars_picard",
        "stargate-destiny": "stargate_destiny",
        "pipboy-manual": "pipboy_manual",
        "liquid-sky": "liquid_sky",
        "winamp-classic": "winamp_classic",
        "aero-aurora": "aero_aurora",
        "xmb-wave": "xmb_wave",
        "win95-classic": "win95_classic",
        "aqua-pinstripe": "aqua_pinstripe",
    ]

    /// Family totals over all 64 canonical palettes.
    static let familyTotals: [String: Int] = [
        "TERMINAL_NEON": 18, "CONSOLE_AMBER": 10, "METAL_JEWEL": 19,
        "DAYLIGHT": 17,
    ]

    // Canonical token invariants.
    static let ruleRailCornerPt: Double = 0
    static let pressBodyFontIsSerif = true

    /// The 7 explicit M3 tonal surface tokens, codegen order.
    static let surfaceTokenOrder: [String] = [
        "surfaceDim", "surfaceContainerLowest", "surfaceContainerLow",
        "surfaceContainer", "surfaceContainerHigh",
        "surfaceContainerHighest", "surfaceBright",
    ]

    // MARK: Key resolution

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

    /// byKey fallbacks: palette -> first (ink), layout -> DEFAULT (polished).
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

    /// True only when iOS actually ships the resolved key.
    static func isPresentOnIosPalette(_ key: String?) -> Bool {
        guard let resolved = resolvePaletteKey(key) else { return false }
        return !iosMissingPaletteKeys.contains(resolved)
    }

    static func isPresentOnIosLayout(_ key: String?) -> Bool {
        guard let resolved = resolveLayoutKey(key) else { return false }
        return !iosMissingLayoutKeys.contains(resolved)
    }

    // MARK: Explicit surface precedence

    enum SurfaceSource: Equatable {
        case explicit
        case voidOverride
        case derivedWhite
        case derivedBackground
        case derivedBlendLow
        case derivedSurf
        case derivedSurf2
        case derivedBlendHighest
        case derivedBlendDim
        case derivedHighest
    }

    /// Per-token source. forceVoid beats explicit tokens; explicit
    /// beats derivation; ad-hoc palettes without explicit tokens derive.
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
        case drifted(file: String)
    }

    /// verifyDesignTokensParity: generated content differing from
    /// the snapshot is a build failure naming the file.
    static func driftVerdict(generatedMatchesSnapshot: Bool,
                             file: String) -> DriftVerdict {
        generatedMatchesSnapshot ? .inSync : .drifted(file: file)
    }

    /// iOS canonical token rules.
    static let iosImportRules: [String] = [
        "snapshot is the single source of truth; generated Swift is never hand-edited",
        "drift check runs in CI/static guardrails, not at app runtime",
        "zero new runtime dependencies; no reflection",
        "dp values translate to pt; 44pt HIG floor still applies to controls",
        "new NavChrome cases land only with exhaustive-switch shells",
    ]
}
