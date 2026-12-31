// WorldChatBarGeometry.swift — Mirror cycle 348 (STAGED, not landed)
//
// The WorldChatBar-geometry half of the 4-new-packs NavChrome
// piece from Android `a60b1d1c` ("feat(viewer): add new UI layout
// packs and movement preferences", v2.0.0.106), remote Android
// head `d7557524`: `WorldChatBar.kt` (blob `dabd1dbf…`, 742
// lines, re-pinned fresh this cycle, SHA recomputed locally
// and matched) — the four NavChrome geometry `when`s (bar
// shape, feed shape, container colour, border) plus the range
// accents and the mini-feed constants, with the four new packs
// (PIP_BOY / STARGATE_COMMAND / LIQUID_GLASS / M3_EXPRESSIVE)
// pinned exactly from the `a60b1d1c` diff (parent `cea65f1a`,
// `c346-WorldChatBar.patch`, 19 added lines).
//
// What is NOT here (separation, D348-6):
// - `onMessageSent` + the focus-clear in `sendCurrentMessage`
//   belong to W9 and were staged by cycle 347
//   (`ChatComposer.swift.patch`): they are NOT re-mirrored.
// - The bar VIEW itself (bottom-center dock, text field, send
//   button, collapsible mini-feed, range toggle) is a queued
//   follow-up: it needs the session chat feed + the composer
//   wiring, and iOS has only the `ChatComposer` sheet today.
//   This file is the NavChrome geometry that view will
//   consume — bar/feed/container/border/elevation, range
//   accents, testTags, and the feed constants — so the view
//   lands with no geometry left to invent.
//
// iOS parameters: dp → pt 1:1; colours from `LinkpointTheme`
// (never hardcoded); the mount geometry (BottomCenter, max
// 680 pt — WorldScreen.kt:2078–2085, pinned by cycle 347)
//   lives with the future bar view, not here.
// No movement, no session verbs, no forward/back path:
// pure geometry. Nothing here sends chat.
//
// Landing: 338 → 339 → 340 → 341 → 342 → 343 → 344 → 346 → 347,
// then 348 (this leg). Blocked on Joe's s896 call.

import SwiftUI

/// Local-chat range — Android's `LocalChatRange`
/// (WorldChatBar.kt:84–99). `chatType` is the wire type
/// (Say 1, Shout 2, Whisper 0); `next()` cycles
/// Say → Shout → Whisper → Say.
enum WorldChatRange: String, CaseIterable, Equatable {
    case say
    case shout
    case whisper

    var chatType: Int {
        switch self {
        case .say: return 1
        case .shout: return 2
        case .whisper: return 0
        }
    }

    /// Android's `shortLabel`, verbatim.
    var shortLabel: String {
        switch self {
        case .say: return "Say"
        case .shout: return "Shout"
        case .whisper: return "Whisper"
        }
    }

    /// Android's `placeholder`, verbatim (ellipsis is U+2026).
    var placeholder: String {
        switch self {
        case .say: return "Say in local chat…"
        case .shout: return "Shout in local chat…"
        case .whisper: return "Whisper in local chat…"
        }
    }

    func next() -> WorldChatRange {
        switch self {
        case .say: return .shout
        case .shout: return .whisper
        case .whisper: return .say
        }
    }

    /// Maps the viewport bar range to `SocialChatStore.sendChatLine` speech range.
    var speechRange: LocalChatSpeechRange {
        switch self {
        case .say: return .say
        case .shout: return .shout
        case .whisper: return .whisper
        }
    }
}

/// The pure NavChrome geometry for the world chat bar
/// (`WorldChatBar.kt:426–468`) and its mini-feed. Every
/// function is a direct translation of the matching `when
/// (pack.navChrome)` at `d7557524`; the 4-new-packs branches
/// are marked NEW below.
enum WorldChatBarGeometry {
    // MARK: Test tags (Android `testTag`, verbatim)

    static let barTestTag = "world_chat_bar"
    static let feedTestTag = "world_chat_feed"
    static let historyToggleTestTag = "world_chat_history_toggle"
    static let recentLinesTestTag = "world_chat_recent_lines"
    static let rangeToggleTestTag = "world_chat_range_toggle"
    static let inputTestTag = "world_chat_input"
    static let sendTestTag = "world_chat_send"
    static let openFullChatTestTag = "world_chat_open_full"

    // MARK: Feed constants

    /// Maximum bar width at bottom-center (Android `WorldScreen.kt:2078-2085`).
    static let maxWidth: CGFloat = 680
    /// The mini-feed shows the last 12 LOCAL / OBJECT_IM /
    /// SYSTEM lines, muted senders filtered
    /// (WorldChatBar.kt:411–421).
    static let recentLineLimit = 12
    /// The feed list caps at 144 pt tall
    /// (WorldChatBar.kt, `WorldChatMiniFeed`).
    static let feedMaxHeight: CGFloat = 144
    /// Empty-feed copy, verbatim.
    static let emptyFeedText = "No nearby chat yet."
    /// Feed header row background: surfaceContainerHighest
    /// at 0.35 alpha (WorldChatBar.kt, mini-feed header).
    static let feedHeaderBackgroundAlpha = 0.35

    /// Returns the most recent `limit` nearby chat lines in chronological order.
    static func recentEntries(
        from entries: [LocalChatEntry],
        limit: Int = recentLineLimit
    ) -> [LocalChatEntry] {
        guard limit > 0, !entries.isEmpty else { return [] }
        if entries.count <= limit {
            return entries
        }
        return Array(entries.suffix(limit))
    }

    /// Resolves a readable sender prefix for a mini-feed row.
    static func displaySender(for entry: LocalChatEntry) -> String {
        let trimmed = entry.fromName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return entry.kind == .system ? "System" : "Nearby"
    }

    // MARK: Bar shape (WorldChatBar.kt:426–440)

    /// NEW: PIP_BOY joins BOTTOM_TERMINAL / BOTTOM_EDITORIAL
    /// (2 pt); STARGATE_COMMAND (4 pt); LIQUID_GLASS joins
    /// ORBITAL_HUD (pill); M3_EXPRESSIVE joins BOTTOM_DOCK
    /// (`cornerLarge`). LCARS is the uneven 20/10/20/10
    /// (topStart/bottomStart 20, topEnd/bottomEnd 10).
    static func barCornerRadii(navChrome: NavChrome, pack: LayoutPack) -> ChromeCornerRadii {
        switch navChrome {
        case .topPivot, .winampClassic, .win95Classic, .swissGrid, .brutalist, .cyberpunk:
            return .rectangle
        case .lcarsSplitFrame:
            return ChromeCornerRadii(topLeading: 20, topTrailing: 10, bottomLeading: 20, bottomTrailing: 10)
        case .bottomTerminal, .bottomEditorial, .pipBoy:
            return .uniform(2)
        case .stargateCommand:
            return .uniform(4)
        case .leftRail:
            return .uniform(6)
        case .orbitalHud, .liquidGlass:
            return .pill
        case .compactDock, .pspXmb, .skeuomorph:
            return .uniform(pack.cornerMedium)
        case .bottomDock, .m3Expressive, .frutigerAero, .macAqua:
            return .uniform(pack.cornerLarge)
        }
    }

    // MARK: Feed shape (WorldChatBar.kt:442–449)

    /// NEW: PIP_BOY joins BOTTOM_TERMINAL / BOTTOM_EDITORIAL
    /// (2 pt); STARGATE_COMMAND (4 pt); LIQUID_GLASS (24 pt);
    /// M3_EXPRESSIVE (20 pt). LCARS is the uneven
    /// 16/8/8/8 (topStart 16, topEnd 8, bottomStart 8,
    /// bottomEnd 8). Everything else takes `cornerMedium`.
    static func feedCornerRadii(navChrome: NavChrome, pack: LayoutPack) -> ChromeCornerRadii {
        switch navChrome {
        case .topPivot:
            return .rectangle
        case .bottomTerminal, .bottomEditorial, .pipBoy:
            return .uniform(2)
        case .stargateCommand:
            return .uniform(4)
        case .lcarsSplitFrame:
            return ChromeCornerRadii(topLeading: 16, topTrailing: 8, bottomLeading: 8, bottomTrailing: 8)
        case .liquidGlass:
            return .uniform(24)
        case .m3Expressive:
            return .uniform(20)
        default:
            return .uniform(pack.cornerMedium)
        }
    }

    // MARK: Container colour (WorldChatBar.kt:452–459)

    /// NEW: PIP_BOY joins BOTTOM_TERMINAL (background α0.92
    /// — note the value changed in `a60b1d1c` from α0.90 at
    /// `cea65f1a` to α0.92); STARGATE_COMMAND
    /// (surfaceContainerLow α0.92); LIQUID_GLASS
    /// (surfaceContainerHigh α0.80); M3_EXPRESSIVE joins
    /// ORBITAL_HUD (surfaceContainerHigh α0.90).
    static func containerFill(navChrome: NavChrome, scheme: LinkpointScheme) -> ChromeFill {
        switch navChrome {
        case .lcarsSplitFrame:
            return ChromeFill(rgb: .black, alpha: 0.88)
        case .bottomTerminal, .pipBoy:
            return ChromeFill(rgb: scheme.background, alpha: 0.92)
        case .stargateCommand:
            return ChromeFill(rgb: scheme.surfaceContainerLow, alpha: 0.92)
        case .liquidGlass:
            return ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.80)
        case .orbitalHud, .m3Expressive:
            return ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.90)
        default:
            return ChromeFill(rgb: scheme.surfaceContainer, alpha: 0.90)
        }
    }

    // MARK: Border (WorldChatBar.kt:461–468)

    /// NEW: PIP_BOY joins BOTTOM_TERMINAL (1.25 pt, primary
    /// when focused else primary α0.65 — the width/alpha
    /// changed in `a60b1d1c` from 1 pt / α0.55 at `cea65f1a`);
    /// STARGATE_COMMAND (1.25 pt, primary α0.55 unfocused);
    /// LIQUID_GLASS (1 pt, onSurface α0.24 unfocused);
    /// M3_EXPRESSIVE joins ORBITAL_HUD (1 pt, primary α0.45
    /// unfocused). The focused colour is always the primary.
    static func border(navChrome: NavChrome, scheme: LinkpointScheme, focused: Bool) -> ChromeBorder {
        let primary = scheme.primary
        switch navChrome {
        case .bottomTerminal, .pipBoy:
            return ChromeBorder(width: 1.25, rgb: primary, alpha: focused ? 1.0 : 0.65)
        case .stargateCommand:
            return ChromeBorder(width: 1.25, rgb: primary, alpha: focused ? 1.0 : 0.55)
        case .lcarsSplitFrame:
            return ChromeBorder(width: 1.5, rgb: focused ? primary : scheme.secondary, alpha: focused ? 1.0 : 0.7)
        case .liquidGlass:
            return ChromeBorder(width: 1, rgb: focused ? primary : scheme.onSurface, alpha: focused ? 1.0 : 0.24)
        case .orbitalHud, .m3Expressive:
            return ChromeBorder(width: 1, rgb: primary, alpha: focused ? 1.0 : 0.45)
        default:
            return ChromeBorder(width: 1, rgb: focused ? primary : scheme.outlineVariant, alpha: focused ? 1.0 : 0.75)
        }
    }

    // MARK: Elevation (WorldChatBar.kt:512, pre-existing)

    /// Tonal elevation 4 dp for BOTTOM_DOCK / ORBITAL_HUD,
    /// 0 otherwise. UNCHANGED in `a60b1d1c` — pinned here
    /// because the future bar view needs it with the rest of
    /// the geometry; no new pack joins the set.
    static func tonalElevation(navChrome: NavChrome) -> CGFloat {
        switch navChrome {
        case .bottomDock, .orbitalHud:
            return 4
        default:
            return 0
        }
    }

    // MARK: Range accent (WorldChatBar.kt:541–554)

    /// The range toggle chip: Say → primaryContainer,
    /// Shout → tertiaryContainer, Whisper →
    /// secondaryContainer (background / on-colour pair).
    /// Range-independent — no NavChrome branch.
    static func rangeAccent(range: WorldChatRange, scheme: LinkpointScheme) -> ChromeColorPair {
        switch range {
        case .say:
            return ChromeColorPair(foreground: scheme.onPrimaryContainer, background: scheme.primaryContainer)
        case .shout:
            return ChromeColorPair(foreground: scheme.onTertiaryContainer, background: scheme.tertiaryContainer)
        case .whisper:
            return ChromeColorPair(foreground: scheme.onSecondaryContainer, background: scheme.secondaryContainer)
        }
    }
}

/// World-chat channel label + input description templates
/// (Android 45070505 world_chat_channel_label /
/// world_chat_input_description_cd, catalog x11 s1683).
/// Per-field degradation as in MicRecorderLabels: a template
/// missing/duplicating its placeholders, carrying a stray %,
/// blank, raw-key, or control characters falls back to
/// English. Range short labels stay English on iOS (no
/// catalogued range labels yet; Android shortLabelRes).
struct WorldChatChannelLabels {
    var channelTemplate = "Ch %1$lld"
    var inputDescriptionTemplate =
        "Local chat message on channel %1$lld (%2$@)"

    static let english = WorldChatChannelLabels()

    static func localized(in locale: Locale)
        -> WorldChatChannelLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> WorldChatChannelLabels {
        WorldChatChannelLabels(
            channelTemplate: template(
                localized(L10n.World.chatChannelLabel),
                key: L10n.World.chatChannelLabel,
                required: ["%1$lld"]
            ) ?? english.channelTemplate,
            inputDescriptionTemplate: template(
                localized(L10n.World.chatInputDescriptionCd),
                key: L10n.World.chatInputDescriptionCd,
                required: ["%1$lld", "%2$@"]
            ) ?? english.inputDescriptionTemplate
        )
    }

    private static func template(
        _ value: String, key: L10nKey, required: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key.rawValue,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var rest = trimmed
        for placeholder in required {
            guard rest.components(
                separatedBy: placeholder
            ).count == 2
            else { return nil }
            rest = rest.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

/// Active-channel resolution for the world chat bar
/// (Android resolveActiveChatChannel /
/// resolveWorldChatChannelLabel /
/// resolveWorldChatInputDescription, 45070505). Android's
/// label branches all render the channel template (the
/// resolved channel, else 0), so they collapse here.
enum WorldChatChannelLabelPolicy {
    static func activeChannel(raw: String) -> Int {
        let trimmed = raw.drop(while: { $0.isWhitespace })
        guard trimmed.hasPrefix("/") else { return 0 }
        let token = trimmed.dropFirst()
            .prefix(while: { $0 != " " })
        return Int(token) ?? 0
    }

    static func effectiveRange(
        raw: String, range: WorldChatRange
    ) -> WorldChatRange {
        guard activeChannel(raw: raw) == 0 else { return range }
        let trimmed = raw.drop(while: { $0.isWhitespace })
        guard trimmed.hasPrefix("/") else { return range }
        let cmd = trimmed.dropFirst()
            .prefix(while: { $0 != " " }).lowercased()
        switch cmd {
        case "shout": return .shout
        case "whisper": return .whisper
        case "say": return .say
        default: return range
        }
    }

    static func channelLabel(
        raw: String, labels: WorldChatChannelLabels
    ) -> String {
        labels.channelTemplate.replacingOccurrences(
            of: "%1$lld",
            with: String(activeChannel(raw: raw))
        )
    }

    static func inputDescription(
        raw: String, range: WorldChatRange,
        labels: WorldChatChannelLabels
    ) -> String {
        labels.inputDescriptionTemplate
            .replacingOccurrences(
                of: "%1$lld",
                with: String(activeChannel(raw: raw))
            )
            .replacingOccurrences(
                of: "%2$@",
                with: effectiveRange(raw: raw, range: range)
                    .shortLabel
            )
    }
}

/// Slash-command usage/invalid error templates (Android
/// 67ace9f6 world_chat_error_usage_* / invalid_*, catalog
/// x11 s1685). iOS has no validateSlashCommandError call
/// site yet (CmdLinePreferences usage strings differ in
/// wording), so this is the labels/policy seam only,
/// mirroring Android's token dispatch. Per-field
/// degradation as in WorldChatChannelLabels: a template
/// missing/duplicating its placeholder, carrying a stray
/// %, blank, raw-key, or control characters falls back
/// to English. Calc inner detail is typed
/// (CalcExpressionErrorKind, Android 164fd185).
struct SlashCommandUsageLabels {
    var invalidExpression = "Invalid expression: %1$@"
    var invalidSlashCommand = "Invalid slash command: %1$@"
    var usageCalc = "Usage: %1$@calc <expression>"
    var usageCao = "Usage: %1$@cao <on|off|toggle>"
    var usageClrchat = "Usage: %1$@clrchat"
    var usageDd = "Usage: %1$@dd <meters>"
    var usageFlr = "Usage: %1$@flr"
    var usageFollow = "Usage: /follow <resident name>"
    var usageGth = "Usage: %1$@gth <altitude>"
    var usageGtp = "Usage: %1$@gtp <x> <y> [z]"
    var usageLookat = "Usage: /lookat <resident name>"
    var usageMapto = "Usage: %1$@mapto <region> [x y z]"
    var usageMessageAfterChannel = "Enter a message after /%1$@"
    var usageMessageCommand = "Usage: /%1$@ <message>"
    var usageTp = "Usage: /tp x y [z] or /tp Region/x/y/z"
    var usageTp2 = "Usage: %1$@tp2 <resident name>"
    var usageTp2cam = "Usage: %1$@tp2cam"
    var usageTph = "Usage: %1$@tph"
    var calcDivisionByZero = "Division by zero"
    var calcExpectedNumber = "Expected a number"
    var calcExpressionTooDeeplyNested =
        "Expression is too deeply nested"
    var calcInvalidNumber = "Invalid number"
    var calcMissingClosingParenthesis =
        "Missing closing parenthesis"
    var calcResultNotFinite = "Result is not finite"
    var calcUnexpectedCharacter =
        "Unexpected character '%1$@'"
    var calcUnexpectedEnd =
        "Unexpected end of expression"

    static let english = SlashCommandUsageLabels()

    static func localized(in locale: Locale)
        -> SlashCommandUsageLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> SlashCommandUsageLabels {
        typealias K = L10n.World
        return SlashCommandUsageLabels(
            invalidExpression: template(
                localized(K.chatErrorInvalidExpression),
                key: K.chatErrorInvalidExpression, required: ["%1$@"]
            ) ?? english.invalidExpression,
            invalidSlashCommand: template(
                localized(K.chatErrorInvalidSlashCommand),
                key: K.chatErrorInvalidSlashCommand, required: ["%1$@"]
            ) ?? english.invalidSlashCommand,
            usageCalc: template(
                localized(K.chatErrorUsageCalc),
                key: K.chatErrorUsageCalc, required: ["%1$@"]
            ) ?? english.usageCalc,
            usageCao: template(
                localized(K.chatErrorUsageCao),
                key: K.chatErrorUsageCao, required: ["%1$@"]
            ) ?? english.usageCao,
            usageClrchat: template(
                localized(K.chatErrorUsageClrchat),
                key: K.chatErrorUsageClrchat, required: ["%1$@"]
            ) ?? english.usageClrchat,
            usageDd: template(
                localized(K.chatErrorUsageDd),
                key: K.chatErrorUsageDd, required: ["%1$@"]
            ) ?? english.usageDd,
            usageFlr: template(
                localized(K.chatErrorUsageFlr),
                key: K.chatErrorUsageFlr, required: ["%1$@"]
            ) ?? english.usageFlr,
            usageFollow: template(
                localized(K.chatErrorUsageFollow),
                key: K.chatErrorUsageFollow, required: []
            ) ?? english.usageFollow,
            usageGth: template(
                localized(K.chatErrorUsageGth),
                key: K.chatErrorUsageGth, required: ["%1$@"]
            ) ?? english.usageGth,
            usageGtp: template(
                localized(K.chatErrorUsageGtp),
                key: K.chatErrorUsageGtp, required: ["%1$@"]
            ) ?? english.usageGtp,
            usageLookat: template(
                localized(K.chatErrorUsageLookat),
                key: K.chatErrorUsageLookat, required: []
            ) ?? english.usageLookat,
            usageMapto: template(
                localized(K.chatErrorUsageMapto),
                key: K.chatErrorUsageMapto, required: ["%1$@"]
            ) ?? english.usageMapto,
            usageMessageAfterChannel: template(
                localized(K.chatErrorUsageMessageAfterChannel),
                key: K.chatErrorUsageMessageAfterChannel, required: ["%1$@"]
            ) ?? english.usageMessageAfterChannel,
            usageMessageCommand: template(
                localized(K.chatErrorUsageMessageCommand),
                key: K.chatErrorUsageMessageCommand, required: ["%1$@"]
            ) ?? english.usageMessageCommand,
            usageTp: template(
                localized(K.chatErrorUsageTp),
                key: K.chatErrorUsageTp, required: []
            ) ?? english.usageTp,
            usageTp2: template(
                localized(K.chatErrorUsageTp2),
                key: K.chatErrorUsageTp2, required: ["%1$@"]
            ) ?? english.usageTp2,
            usageTp2cam: template(
                localized(K.chatErrorUsageTp2cam),
                key: K.chatErrorUsageTp2cam, required: ["%1$@"]
            ) ?? english.usageTp2cam,
            usageTph: template(
                localized(K.chatErrorUsageTph),
                key: K.chatErrorUsageTph, required: ["%1$@"]
            ) ?? english.usageTph,
            calcDivisionByZero: template(
                localized(K.chatErrorCalcDivisionByZero),
                key: K.chatErrorCalcDivisionByZero, required: []
            ) ?? english.calcDivisionByZero,
            calcExpectedNumber: template(
                localized(K.chatErrorCalcExpectedNumber),
                key: K.chatErrorCalcExpectedNumber, required: []
            ) ?? english.calcExpectedNumber,
            calcExpressionTooDeeplyNested: template(
                localized(K.chatErrorCalcExpressionTooDeeplyNested),
                key: K.chatErrorCalcExpressionTooDeeplyNested, required: []
            ) ?? english.calcExpressionTooDeeplyNested,
            calcInvalidNumber: template(
                localized(K.chatErrorCalcInvalidNumber),
                key: K.chatErrorCalcInvalidNumber, required: []
            ) ?? english.calcInvalidNumber,
            calcMissingClosingParenthesis: template(
                localized(K.chatErrorCalcMissingClosingParenthesis),
                key: K.chatErrorCalcMissingClosingParenthesis, required: []
            ) ?? english.calcMissingClosingParenthesis,
            calcResultNotFinite: template(
                localized(K.chatErrorCalcResultNotFinite),
                key: K.chatErrorCalcResultNotFinite, required: []
            ) ?? english.calcResultNotFinite,
            calcUnexpectedCharacter: template(
                localized(K.chatErrorCalcUnexpectedCharacter),
                key: K.chatErrorCalcUnexpectedCharacter, required: ["%1$@"]
            ) ?? english.calcUnexpectedCharacter,
            calcUnexpectedEnd: template(
                localized(K.chatErrorCalcUnexpectedEnd),
                key: K.chatErrorCalcUnexpectedEnd, required: []
            ) ?? english.calcUnexpectedEnd
        )
    }

    /// Android validateSlashCommandError token dispatch,
    /// minus its parse-validity gate (no iOS parser seam
    /// yet): known tokens render their usage template
    /// with the slash prefix (empty for bare Firestorm
    /// commands), channel numbers ask for a message,
    /// anything else is the invalid-command error.
    func errorMessage(
        token: String, prefix: String, trimmed: String,
        calcDetail: String? = nil
    ) -> String {
        func fill(_ template: String, _ value: String) -> String {
            template.replacingOccurrences(of: "%1$@", with: value)
        }
        switch token.lowercased() {
        case "gth": return fill(usageGth, prefix)
        case "gtp": return fill(usageGtp, prefix)
        case "flr": return fill(usageFlr, prefix)
        case "tp2cam": return fill(usageTp2cam, prefix)
        case "tp2": return fill(usageTp2, prefix)
        case "tph": return fill(usageTph, prefix)
        case "mapto": return fill(usageMapto, prefix)
        case "dd": return fill(usageDd, prefix)
        case "cao": return fill(usageCao, prefix)
        case "clrchat": return fill(usageClrchat, prefix)
        case "calc":
            if let calcDetail, !calcDetail.isEmpty {
                return fill(invalidExpression, calcDetail)
            }
            return fill(usageCalc, prefix)
        case "tp", "teleport": return usageTp
        case "follow": return usageFollow
        case "lookat": return usageLookat
        case "shout", "whisper", "say":
            return fill(usageMessageCommand, token.lowercased())
        default:
            if Int(token) != nil {
                return fill(usageMessageAfterChannel, token)
            }
            return fill(invalidSlashCommand, trimmed)
        }
    }

    /// Localized calc inner detail (Android 164fd185
    /// MathEvalErrorKind): English byte-identical to the
    /// evaluator messages; unexpected-character carries
    /// the offending character, blank detail degrades to
    /// an empty quoted character rather than a raw key.
    func calcDetail(
        kind: CalcExpressionErrorKind,
        character: String? = nil
    ) -> String {
        switch kind {
        case .divisionByZero: return calcDivisionByZero
        case .expectedNumber: return calcExpectedNumber
        case .expressionTooDeeplyNested:
            return calcExpressionTooDeeplyNested
        case .invalidNumber: return calcInvalidNumber
        case .missingClosingParenthesis:
            return calcMissingClosingParenthesis
        case .resultNotFinite: return calcResultNotFinite
        case .unexpectedCharacter:
            return calcUnexpectedCharacter
                .replacingOccurrences(
                    of: "%1$@", with: character ?? ""
                )
        case .unexpectedEnd: return calcUnexpectedEnd
        }
    }

    /// Calc dispatch with a typed error kind: renders
    /// the invalid-expression template around the
    /// localized detail (Android validateSlashCommandError).
    func calcErrorMessage(
        kind: CalcExpressionErrorKind,
        character: String? = nil
    ) -> String {
        invalidExpression.replacingOccurrences(
            of: "%1$@",
            with: calcDetail(kind: kind, character: character)
        )
    }

    private static func template(
        _ value: String, key: L10nKey, required: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key.rawValue,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var rest = trimmed
        for placeholder in required {
            guard rest.components(
                separatedBy: placeholder
            ).count == 2
            else { return nil }
            rest = rest.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

// Session 1692 (mirror c858 stage landed): bare slash-trigger
// usage errors. SlashCommandUsageLabels (s1685) has no
// production call site; LocalChatTriggerParser silently
// returns .empty for a bare /shout, /whisper, /say, or
// /<channel> with no body, so the line vanishes with no
// feedback. This policy is the single decision for that
// seam: exactly those four bare triggers render their
// localized usage message; everything else returns nil
// and keeps its current route. Bare /me stays silent
// (no usage label exists for it -- none invented), a
// trigger with a body is ordinary triggered chat, and
// an unknown /word still passes through to CmdLine
// matching untouched. iOS parameters: single-window
// composer, the message surfaces through the existing
// navigationNotice outcome (never sent on the wire),
// VoiceOver announces it as-is; no sheet, no 44 pt
// target, no new strings.
enum SlashBareTriggerUsagePolicy {
    static func message(
        forTrimmedLine line: String,
        labels: SlashCommandUsageLabels
    ) -> String? {
        guard line.hasPrefix("/") else { return nil }
        let afterSlash = line.dropFirst()
        let token: String
        let remainder: String
        if let spaceIdx = afterSlash.firstIndex(
            where: { $0.isWhitespace }
        ) {
            token = String(afterSlash[..<spaceIdx])
            remainder = String(
                afterSlash[afterSlash.index(after: spaceIdx)...]
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            token = String(afterSlash)
            remainder = ""
        }
        guard remainder.isEmpty, !token.isEmpty else {
            return nil
        }
        switch token.lowercased() {
        case "shout", "whisper", "say":
            return labels.errorMessage(
                token: token, prefix: "/", trimmed: line
            )
        default:
            guard Int(token) != nil else { return nil }
            return labels.errorMessage(
                token: token, prefix: "/", trimmed: line
            )
        }
    }
}

/// Typed calc evaluator failures (Android 164fd185
/// MathEvalErrorKind). iOS calc runtime authority is
/// the base core (CmdLinePreferences), so this is the
/// shell labels seam a validateSlashCommandError call
/// site binds; no evaluator is re-implemented here.
enum CalcExpressionErrorKind: CaseIterable {
    case divisionByZero
    case expectedNumber
    case expressionTooDeeplyNested
    case invalidNumber
    case missingClosingParenthesis
    case resultNotFinite
    case unexpectedCharacter
    case unexpectedEnd
}

// MARK: Nearby chat toast border (Android a9360ba4)

/// Nearby-chat toast pill border policy, resolved per
/// NavChrome — Android LookResolver.worldChatChromeFor
/// toastBorderPolicy + WorldChatBarSupport
/// resolveNearbyChatToastBorder. Wave43 (a9360ba4)
/// moved M3_EXPRESSIVE from STANDARD_UNFOCUSED to NONE,
/// joining STARGATE_COMMAND and LEFT_RAIL: those three
/// pills draw no border stroke at all (Android returns
/// a null BorderStroke, not a transparent one).
/// WINAMP/WIN95 keep BEVEL_TRANSPARENT: a real 0.5pt
/// stroke in a fully transparent colour, so the bevel
/// chrome owns the edge without a layout shift. Every
/// other iOS chrome is STANDARD_UNFOCUSED: the host's
/// input-unfocused border colour at the caller's
/// borderAlpha, width = host control-border width
/// (Android ResolvedLook.borderStroke defaults).
/// Android's BRUTALIST_HUD / CYBERPUNK_CONTRAST_CLAMPED
/// / SKEUOMORPH_CONTROL arms have no iOS NavChrome
/// case yet (17 here vs 21 Android) and are not
/// invented here; they land with those chromes.
/// Colour/contrast enforcement stays host-owned:
/// Android borderStroke contrast-clamps the standard
/// arm, so a host that passes the raw unfocused colour
/// at borderAlpha is not yet at parity.
enum NearbyChatToastBorderPolicy: Equatable {
    case none
    case bevelTransparent
    case standardUnfocused

    static func resolve(
        navChrome: NavChrome
    ) -> NearbyChatToastBorderPolicy {
        switch navChrome {
        case .stargateCommand, .leftRail, .m3Expressive:
            return .none
        case .winampClassic, .win95Classic:
            return .bevelTransparent
        case .bottomDock, .bottomTerminal, .lcarsSplitFrame,
             .topPivot, .bottomEditorial, .orbitalHud,
             .compactDock, .pipBoy, .liquidGlass,
             .frutigerAero, .pspXmb, .macAqua,
             .swissGrid, .brutalist, .skeuomorph, .cyberpunk:
            return .standardUnfocused
        }
    }

    /// Stroke the host should draw, abstracted from
    /// colour: nil means draw nothing (Android null
    /// BorderStroke). bevelTransparent is a present
    /// 0.5pt stroke at alpha 0. standardUnfocused
    /// carries widthPt nil = host control-border width
    /// and the caller's borderAlpha sanitised to
    /// 0...1 (non-finite reads as 0, never opaque).
    struct StrokePlan: Equatable {
        var widthPt: Double?
        var alpha: Double
    }

    func strokePlan(borderAlpha: Double) -> StrokePlan? {
        switch self {
        case .none:
            return nil
        case .bevelTransparent:
            return StrokePlan(widthPt: 0.5, alpha: 0)
        case .standardUnfocused:
            let alpha = borderAlpha.isFinite
                ? min(max(borderAlpha, 0), 1) : 0
            return StrokePlan(widthPt: nil, alpha: alpha)
        }
    }
}

// MARK: - Chat transcript row border (session 1957)

/// Android `resolveChatTranscriptRowSurfaceStyle` +
/// `resolveTranscriptBubbleBorder`
/// (ChatTranscriptRowStyle.kt), final arm (the QUIET
/// and RULE card arms return earlier with no border
/// stroke and are not this policy).
///
/// Width: an active-search row under wireframe HUD
/// chrome is exactly 1pt -- not the control width
/// floored, the literal 1. Any other active-search
/// row, and a keyword match under command-prompt
/// chrome, floor the control width at 2pt; every
/// other row floors it at 1pt.
///
/// Colour route: under command-prompt chrome (Pip-Boy
/// / bottom terminal, Android ChromeProfile
/// TERMINAL_CRT) and NOT active search, Android
/// builds a raw BorderStroke to preserve the exact
/// Pip-Boy runtime token colour -- its contrast-
/// clamping borderStroke would clamp the token alpha
/// away from the pinned value. Every other row goes
/// through the contrast-clamped route. Note the
/// exact route also carries a keyword-alert colour
/// under command-prompt chrome: Android's condition
/// checks chrome and active-search only, flagged
/// here rather than silently narrowed.
///
/// Colour source order (Android): active search wins
/// outright (secondary); then keyword historical /
/// live alert borders; then Pip-Boy token borders
/// (outgoing historical / outgoing live / incoming,
/// incoming historical shares the incoming token);
/// then historical outgoing primary at 0.24 alpha,
/// historical outlineVariant, outgoing primary at
/// 0.35 alpha, else outlineVariant. Colour values
/// stay host/token-owned; this plan names the source
/// and route only. A garbage control width sanitises
/// to zero before the floors, so it can never thin
/// a row below its floor; the wireframe active-search
/// width is 1pt regardless.
enum ChatTranscriptRowBorderPolicy {
    enum ColorSource: Equatable {
        case activeSearchSecondary
        case keywordHistorical
        case keywordLive
        case pipBoyOutgoingHistorical
        case pipBoyOutgoingLive
        case pipBoyIncoming
        case historicalOutgoingPrimary24
        case historicalOutlineVariant
        case outgoingPrimary35
        case outlineVariant
    }

    enum Route: Equatable {
        /// Raw stroke, exact token colour preserved.
        case exactToken
        /// Host contrast-clamping border route.
        case contrastClamped
    }

    struct Plan: Equatable {
        let widthPt: Double
        let colorSource: ColorSource
        let route: Route
    }

    /// Android ResolvedLook.usesWireframeHudChrome:
    /// flat BOX card with zero shadow elevation
    /// (BRUTALIST / TERMINAL). Exact zero only --
    /// a garbage elevation is not wireframe.
    static func usesWireframeHudChrome(
        card: CardStyle,
        cardShadowElevationPt: Double
    ) -> Bool {
        card == .box && cardShadowElevationPt == 0
    }

    static func plan(
        isActiveSearchMessage: Bool,
        isKeywordMatch: Bool,
        isHistorical: Bool,
        isOutgoing: Bool,
        isCommandPromptChrome: Bool,
        usesWireframeHudChrome: Bool,
        controlBorderWidthPt: Double
    ) -> Plan {
        let control = controlBorderWidthPt.isFinite
            ? max(0, controlBorderWidthPt) : 0
        let width: Double
        if isActiveSearchMessage && usesWireframeHudChrome {
            width = 1
        } else if isActiveSearchMessage
            || (isCommandPromptChrome && isKeywordMatch) {
            width = max(control, 2)
        } else {
            width = max(control, 1)
        }
        let source: ColorSource
        if isActiveSearchMessage {
            source = .activeSearchSecondary
        } else if isKeywordMatch {
            source = isHistorical
                ? .keywordHistorical : .keywordLive
        } else if isCommandPromptChrome {
            if isOutgoing && isHistorical {
                source = .pipBoyOutgoingHistorical
            } else if isOutgoing {
                source = .pipBoyOutgoingLive
            } else {
                source = .pipBoyIncoming
            }
        } else if isHistorical && isOutgoing {
            source = .historicalOutgoingPrimary24
        } else if isHistorical {
            source = .historicalOutlineVariant
        } else if isOutgoing {
            source = .outgoingPrimary35
        } else {
            source = .outlineVariant
        }
        return Plan(
            widthPt: width,
            colorSource: source,
            route: isCommandPromptChrome
                && !isActiveSearchMessage
                ? .exactToken : .contrastClamped)
    }

    /// Android ae1678ac: the exact-token (Pip-Boy,
    /// non-active-search) route is
    /// `borderStroke(enforceContrast = false)`; every
    /// other row takes the default contrast-clamped
    /// route. Hosts pass this straight to
    /// `InteractiveBorderStrokePolicy.plan`.
    static func enforceContrast(for route: Route) -> Bool {
        route == .contrastClamped
    }
}

/// Android `AdaptiveActionBarDefaults` +
/// `isCompactActionBarSpace` (AdaptiveActionBarPrimitives.kt)
/// and the chat-composer call site (15db9287): the composer
/// collapses its leading range/channel pills and secondary
/// actions into overflow below 680 dp — not the 400 dp
/// default — because at 412 dp they crushed the weighted
/// input to 27 dp despite its 160 dp minimum. iOS
/// parameters: dp -> pt 1:1; `fontScale` is the shell text
/// scale (`linkpointTextScale`, 1.0/1.25/1.50 — Dynamic
/// Type rides on top and is not counted, flagged); the
/// verdict is verbatim Android, so non-finite width/scale
/// comparisons are false and never collapse on garbage.
enum AdaptiveComposerPolicy {
    /// Android `COMPACT_WIDTH_THRESHOLD`.
    static let defaultCompactWidthThreshold: CGFloat = 400
    /// Android ChatComposer `compactWidthThreshold = 680.dp`
    /// (15db9287; same breakpoint WorldChatBar uses to keep
    /// its input >= 160 dp).
    static let chatComposerCompactWidthThreshold: CGFloat = 680
    /// Android `COMPACT_FONT_SCALE_THRESHOLD`.
    static let compactFontScaleThreshold: CGFloat = 1.3
    /// Android `MIN_COMPOSER_INPUT_WIDTH`.
    static let minComposerInputWidth: CGFloat = 160

    /// Android `isCompactActionBarSpace`, verbatim.
    static func isCompactSpace(
        maxWidth: CGFloat,
        fontScale: CGFloat,
        compactWidthThreshold: CGFloat =
            defaultCompactWidthThreshold
    ) -> Bool {
        maxWidth < compactWidthThreshold
            || fontScale >= compactFontScaleThreshold
    }

    /// Chat composer/bar verdict at the 680 pt breakpoint:
    /// compact collapses leading chrome (range/channel
    /// pills on Android; the channel badge on iOS, whose
    /// range toggle stays inline — no overflow host yet)
    /// so the input keeps its 160 pt floor.
    static func chatComposerIsCompact(
        maxWidth: CGFloat,
        fontScale: CGFloat
    ) -> Bool {
        isCompactSpace(
            maxWidth: maxWidth,
            fontScale: fontScale,
            compactWidthThreshold:
                chatComposerCompactWidthThreshold)
    }
}

// Session 2018: non-compact chat-bar width budget
// (Android 906e9f47, verified live at 829b8e19).
// Android's budget undercounted the wide single-row
// bar: the emoji button was rendered but not reserved,
// so the input could be crushed below its 160 dp
// floor before compact mode engaged. Base count is
// now 6 (history, range, emoji, translate, roleplay,
// send), default 7 with one conditional trigger.
// iOS bar today renders fewer buttons (history,
// range, badge, input, send; no emoji/translate/
// roleplay hosts yet), so this lands as the pure
// budget the bar consumes as those hosts arrive;
// counts are Android's, never a guessed iOS subset.
// Non-finite inputs sanitise to the floors (Android
// Dp arithmetic propagates them; iOS never collapses
// or expands on garbage). UNVERIFIED-ON-APPLE.

enum WorldChatBarWidthBudgetPolicy {
    /// Android `WORLD_CHAT_BAR_BASE_NON_COMPACT_BUTTON_COUNT`
    /// (906e9f47: 5 -> 6, emoji now budgeted).
    static let baseNonCompactButtonCount = 6
    /// Android `WORLD_CHAT_BAR_DEFAULT_NON_COMPACT_BUTTON_COUNT`.
    static let defaultNonCompactButtonCount = 7
    /// Android `WORLD_CHAT_BAR_OUTER_HORIZONTAL_PADDING`.
    static let outerHorizontalPaddingPt: CGFloat = 4
    /// Android `WORLD_CHAT_BAR_INPUT_ROW_HORIZONTAL_PADDING`.
    static let inputRowHorizontalPaddingPt: CGFloat = 4
    /// Android `WORLD_CHAT_BAR_ESTIMATED_CHANNEL_BADGE_BASE_WIDTH`.
    static let estimatedChannelBadgeBaseWidthPt: CGFloat = 44
    /// Android `WORLD_CHAT_BAR_COMMAND_PROMPT_ESTIMATED_WIDTH`.
    static let commandPromptEstimatedWidthPt: CGFloat = 16
    /// Android `WORLD_CHAT_BAR_RETRO_INPUT_WELL_CHROME_WIDTH`.
    static let retroInputWellChromeWidthPt: CGFloat = 12
    /// Android `HUD_MIN_TOUCH_TARGET`.
    static let minTouchTargetPt: CGFloat = 48
    /// Android `HUD_COMPACT_CHAT_BAR_MAX_WIDTH`: the
    /// compact verdict never requires less than this.
    static let compactChatBarMaxWidthPt: CGFloat = 420
    /// Android `COMPACT_CHAT_BAR_MIN_INPUT_WIDTH`.
    static let minInputWidthPt: CGFloat = 160

    /// Android `computeNonCompactChatBarButtonCount`:
    /// base 6 plus voice dictation and sent-history
    /// recall triggers when present (6/7/7/8).
    static func nonCompactButtonCount(
        speechRecognitionAvailable: Bool,
        showHistoryRecallTrigger: Bool
    ) -> Int {
        baseNonCompactButtonCount
            + (speechRecognitionAvailable ? 1 : 0)
            + (showHistoryRecallTrigger ? 1 : 0)
    }

    private static func sanitised(
        _ value: CGFloat, floor: CGFloat
    ) -> CGFloat {
        value.isFinite ? max(value, floor) : floor
    }

    /// Android `computeNonCompactChatBarMinWidthDp`:
    /// outer padding x2 + buttons (range button may be
    /// wider than the target, never narrower) + one
    /// gap per button + input-row padding x2 + inline
    /// chrome (badge/prompt/retro well) + input floor.
    static func nonCompactMinWidthPt(
        targetSizePt: CGFloat,
        buttonCount: Int = defaultNonCompactButtonCount,
        rangeButtonWidthPt: CGFloat? = nil,
        outerHorizontalPaddingPt: CGFloat =
            outerHorizontalPaddingPt,
        itemSpacingPt: CGFloat,
        inputRowHorizontalPaddingPt: CGFloat =
            inputRowHorizontalPaddingPt,
        inlineChromeWidthPt: CGFloat = 0,
        minInputWidthPt: CGFloat = minInputWidthPt
    ) -> CGFloat {
        let target = sanitised(
            targetSizePt, floor: minTouchTargetPt)
        let count = max(buttonCount, 1)
        let rangeWidth = sanitised(
            rangeButtonWidthPt ?? target, floor: target)
        let buttonsWidth =
            target * CGFloat(count - 1) + rangeWidth
        let gapsWidth =
            sanitised(itemSpacingPt, floor: 0)
            * CGFloat(count)
        return sanitised(outerHorizontalPaddingPt, floor: 0) * 2
            + buttonsWidth
            + gapsWidth
            + sanitised(inputRowHorizontalPaddingPt, floor: 0) * 2
            + sanitised(inlineChromeWidthPt, floor: 0)
            + sanitised(minInputWidthPt, floor: 0)
    }

    /// Android `computeNonCompactChatBarRemainingInputWidthDp`:
    /// what is left for text entry, floored at zero.
    static func nonCompactRemainingInputWidthPt(
        availableWidthPt: CGFloat,
        targetSizePt: CGFloat,
        buttonCount: Int = defaultNonCompactButtonCount,
        rangeButtonWidthPt: CGFloat? = nil,
        itemSpacingPt: CGFloat,
        inlineChromeWidthPt: CGFloat = 0
    ) -> CGFloat {
        guard availableWidthPt.isFinite else { return 0 }
        let nonInputWidth = nonCompactMinWidthPt(
            targetSizePt: targetSizePt,
            buttonCount: buttonCount,
            rangeButtonWidthPt: rangeButtonWidthPt,
            itemSpacingPt: itemSpacingPt,
            inlineChromeWidthPt: inlineChromeWidthPt,
            minInputWidthPt: 0)
        return max(availableWidthPt - nonInputWidth, 0)
    }

    /// Android `shouldUseCompactChatBarForWidthBudget`:
    /// compact when the available width cannot leave
    /// the 160 pt input floor (or falls under the
    /// 420 pt baseline). Unknown/non-positive width
    /// never forces compact.
    static func shouldUseCompactForWidthBudget(
        availableWidthPt: CGFloat,
        targetSizePt: CGFloat,
        buttonCount: Int = defaultNonCompactButtonCount,
        rangeButtonWidthPt: CGFloat? = nil,
        itemSpacingPt: CGFloat,
        inlineChromeWidthPt: CGFloat = 0,
        minInputWidthPt: CGFloat = minInputWidthPt
    ) -> Bool {
        guard availableWidthPt.isFinite,
              availableWidthPt > 0 else { return false }
        let requiredMinWidth = max(
            compactChatBarMaxWidthPt,
            nonCompactMinWidthPt(
                targetSizePt: targetSizePt,
                buttonCount: buttonCount,
                rangeButtonWidthPt: rangeButtonWidthPt,
                itemSpacingPt: itemSpacingPt,
                inlineChromeWidthPt: inlineChromeWidthPt,
                minInputWidthPt: minInputWidthPt))
        return availableWidthPt < requiredMinWidth
    }
}
