// Linkpoint for iOS — localization catalog, coverage
// guardrail, plurals/format/fallback policy (mirror cycle
// 457A, STAGED).
//
// Swift translation of Android PR #115 FEATURE commit
// 188999315f0a0a76770556d2035a2c4719290bd8 (66 files
// +2168/-873, parent abbdd3dd77388387cfc8e0e6d4cbae73919d3254;
// merge e3216501), sub-chunk A ONLY: catalog + guardrail +
// plurals/format/fallback. Call-sites (~55 UI files) are
// 457B — nothing here rewires a view. HEAD form credited:
// 27a1c8a80bbe99bca29badd30ed31b8428baeff7 touched no
// strings_*.xml; 6030ffad5dff400e1e24774ceda0dbaec5b20fd0
// removed 19 keys, added 3, renamed 1, reworded 4 (see
// LocalizationCatalogManifest.json, generated from the
// feature patches + that delta, never hand-transcribed).
// Landing BLOCKED on s896 execution-risk flag — staged
// only, not landed to Kaleaon/Linkpoint-Apple, NOT
// re-asked. No Xcode — Apple proof pending,
// UNVERIFIED-ON-APPLE, honestly unwired.
//
// Exact Android contract mirrored:
// - Five domain catalogs in res/values/ (source locale
//   en ONLY — the feature adds no values-<locale> dir):
//   strings_shell/world/settings/social/commerce.xml.
//   Feature: 754 strings + 8 plurals (shell 226, settings
//   159, world 154+4p, social 157+3p, commerce 58+1p).
//   HEAD form: 738 strings + 8 plurals (shell 223,
//   settings 156, world 153+4p, social 148+3p, commerce
//   58+1p). No string-array, no translatable=false, one
//   formatted=false (the cache-eviction sentence whose
//   literal "90%" must not parse as a specifier).
// - Format: numbered positional only — %1$s...%7$s,
//   %1$d, %2$d, %% escape; argument indices contiguous
//   from 1 in every entry. Unnumbered %s/%d is a
//   guardrail failure outside formatted=false.
// - Plurals: 8 entries, each exactly one+other, each
//   carrying %1$d: upload_cost_linden (L$%1$d both),
//   chat_group_notice_count, chat_group_notices_button,
//   radar_nearby_count_header, world_gestures_active_
//   subtitle, world_gestures_active_section,
//   world_gestures_inventory_section,
//   world_gesture_step_count. Only notice_count and
//   step_count differ one/other in English.
// - Guardrail (UiLocalizationCoverageTest, 271 lines):
//   (1) coverage = localized calls / (localized +
//   non-exempt hardcoded Text literals) >= 0.95 over
//   >= 55 UI files, offenders sampled at 15; exempt =
//   79 exact technical tokens + 16 units (interpolated
//   literals whose words are all units are exempt);
//   (2) model layer carries resource IDs + typed
//   RenderFallbackReason (glesVersionTooLow(major,minor),
//   filamentInitFailed(detail)), never English prose;
//   (3) core surfaces resolve via stringResource /
//   pluralStringResource, debug pseudolocales on
//   (isPseudoLocalesEnabled, en-rXA);
//   (4) catalogs well-formed, duplicate-free by
//   (kind,name), positional format, plurals one+other,
//   >= 400 strings, >= 5 plurals across domain files +
//   strings.xml.
// - Render keys: render_engine_{filament,gles}_{name,
//   subtitle}, render_fallback_{gles_too_low (%1$d.%2$d),
//   filament_init_failed (%1$s), running_gles (%1$s)}.
//
// Existing iOS surface credited, NOT replaced:
// LanguagePreference.swift (U-63: preference file,
// LanguageResolverValue ladder exact->parent->same-
// language->en, supported en/fr/ja, community codes,
// {name} substitution) and Localizable.xcstrings (350
// dotted core keys, en/fr/ja all present, no plural
// variations). Conflicts kept explicit, never merged
// silently: (a) two key namespaces — dotted core keys
// with {name} vs snake_case shell keys with positional
// %n$ — both stay; a key is never renamed across;
// (b) the new catalog is en-only, so fr/ja resolve to
// English for these 746 entries until translated —
// per-locale coverage must be reported separately and
// the 350-key fr/ja completeness must not be quoted
// for the shell catalog; (c) Android pseudolocale
// en-rXA is a debug build flag, iOS equivalent is the
// scheme pseudolanguage (en-XA) — a landing-time scheme
// setting, not shipped code; pseudoLocalize below is
// the testable transform only.
//
// iOS PARAMETERS (translation, never a macOS/Android
// copy): single-window touch shell; catalog lives in
// Localizable.xcstrings (String Catalog) with plural
// variations, resolved through String(localized:) /
// LocalizedStringKey at 457B call-sites; language
// choice stays the U-63 per-account preference +
// resolver ladder (foreground sheet, sandbox file,
// strict lifecycle — no background re-resolve); Dynamic
// Type / safe areas are call-site concerns (457B), the
// guardrail only counts literals. Fallback: missing
// locale -> resolver ladder -> en source; missing key
// -> en source if present, else the key itself (visible
// defect, never blank, never a crash).

import Foundation

/// The five Android domain catalogs, as iOS catalog
/// sections. Counts are the HEAD form (6030ffad).
enum LocalizationDomain: String, CaseIterable {
    case shell, world, settings, social, commerce

    var androidFileName: String { "strings_\(rawValue).xml" }

    /// (strings, plurals) at Android HEAD 6030ffad.
    var headCounts: (strings: Int, plurals: Int) {
        switch self {
        case .shell: return (223, 0)
        case .world: return (153, 4)
        case .settings: return (156, 0)
        case .social: return (148, 3)
        case .commerce: return (58, 1)
        }
    }

    static var headTotals: (strings: Int, plurals: Int) {
        allCases.reduce((0, 0)) {
            ($0.0 + $1.headCounts.strings,
             $0.1 + $1.headCounts.plurals)
        }
    }

    /// Feature-commit totals (18899931), pre-HEAD-delta.
    static let featureTotals = (strings: 754, plurals: 8)
}

/// One catalog entry as validated by the guardrail.
struct LocalizationEntry: Equatable {
    enum Kind: String { case string, plurals }
    var domain: LocalizationDomain
    var kind: Kind
    var key: String
    /// Source (en) text for strings; empty for plurals.
    var source: String = ""
    /// Plural variants by CLDR category ("one"/"other"
    /// required; zero/two/few/many allowed per locale).
    var variants: [String: String] = [:]
    /// Android formatted=false: literal % is not a
    /// specifier (exactly one such entry at HEAD).
    var formatted: Bool = true
}

enum LocalizationCatalogPolicy {
    static let minimumCoverage = 0.95
    static let minimumUiFiles = 55
    static let minimumStrings = 400
    static let minimumPlurals = 5
    static let offenderSampleLimit = 15
    static let sourceLocale = "en"
    /// Android debug pseudolocale; iOS scheme analogue.
    static let androidPseudoLocale = "en-rXA"
    static let iosPseudoLanguage = "en-XA"
    static let pluralCategoriesRequired: Set<String> =
        ["one", "other"]
    static let pluralCategoriesAllowed: Set<String> =
        ["zero", "one", "two", "few", "many", "other"]

    /// Android exemptExactTokens, verbatim (79).
    static let exemptExactTokens: Set<String> = [
        "L$", "FPS", "HUD", "GLES", "PBR", "UUID", "SLURL",
        "MCP", "AO", "RLVa", "EEP", "BOM", "LSL", "LOD",
        "VRAM", "RGB", "XYZ", "X", "Y", "Z", "W", "2D",
        "3D", "360°", "UI", "IM", "ID", "IP", "URL",
        "HTTP", "HTTPS", "UDP", "TCP", "DNS", "API",
        "JSON", "GLSL", "GLB", "DAE", "PNG", "JPEG",
        "J2K", "WAV", "OGG", "BVH", "ANIM", "COLLADA",
        "glTF", "MFA", "TOTP", "1x", "2x", "4x", "MS",
        "KB", "MB", "GB", "Hz", "dB", "m", "km", "s",
        "A", "B", "C", "D", "L1", "L2", "R1", "R2",
        "LB", "RB", "LT", "RT", "D-Pad", "L3", "R3",
        "Start", "Select",
    ]
    /// Android exemptUnits, verbatim (16).
    static let exemptUnits: Set<String> = [
        "m", "s", "ms", "px", "dp", "KB", "MB", "GB",
        "FPS", "Hz", "dB", "x", "X", "Y", "Z", "L",
    ]

    // MARK: Format specifiers

    /// Positional indices used, e.g. "%2$s of %1$s" -> [1,2].
    /// %% is an escaped literal, never an index.
    static func positionalIndices(_ text: String) -> [Int] {
        var out: [Int] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            if chars[i] == "%", i + 1 < chars.count {
                if chars[i + 1] == "%" { i += 2; continue }
                var j = i + 1
                var digits = ""
                while j < chars.count, chars[j].isNumber {
                    digits.append(chars[j]); j += 1
                }
                if !digits.isEmpty, j < chars.count,
                   chars[j] == "$", let n = Int(digits) {
                    out.append(n); i = j + 1; continue
                }
            }
            i += 1
        }
        return out
    }

    /// Android unnumberedFormatRegex equivalent:
    /// %[sdfoxegac] not preceded by % and not %n$.
    static func hasUnnumberedSpecifier(_ text: String) -> Bool {
        let chars = Array(text)
        let conv: Set<Character> = ["s", "d", "f", "o", "x",
                                    "e", "g", "a", "c"]
        for i in chars.indices where chars[i] == "%" {
            if i > 0, chars[i - 1] == "%" { continue }
            guard i + 1 < chars.count else { continue }
            if chars[i + 1] == "%" { continue }
            if conv.contains(chars[i + 1]) { return true }
        }
        return false
    }

    /// Indices must be contiguous from 1 (true of every
    /// HEAD entry; a gap means a dropped argument).
    static func formatIsValid(_ text: String,
                              formatted: Bool = true) -> Bool {
        if !formatted { return true }
        if hasUnnumberedSpecifier(text) { return false }
        let idx = Set(positionalIndices(text))
        guard let max = idx.max() else { return true }
        return idx == Set(1 ... max)
    }

    // MARK: Catalog validation (guardrail part 4)

    /// Returns defect strings; empty = pass. Mirrors
    /// domainStringResourcesAreValidPositionalAndComplete-
    /// Plurals, plus the HEAD totals as a floor check the
    /// caller opts into via `requireHeadTotals`.
    static func validateCatalog(
        _ entries: [LocalizationEntry],
        requireHeadTotals: Bool = false
    ) -> [String] {
        var defects: [String] = []
        var seen: [String: LocalizationDomain] = [:]
        var strings = 0, plurals = 0
        for e in entries {
            if e.key.trimmingCharacters(
                in: .whitespaces
            ).isEmpty {
                defects.append("blank key in \(e.domain)")
                continue
            }
            let id = "\(e.kind.rawValue):\(e.key)"
            if let prev = seen[id] {
                defects.append(
                    "duplicate \(id) in \(prev) and \(e.domain)"
                )
            }
            seen[id] = e.domain
            switch e.kind {
            case .string:
                strings += 1
                if !formatIsValid(e.source,
                                  formatted: e.formatted) {
                    defects.append(
                        "format \(e.domain)/\(e.key)"
                    )
                }
            case .plurals:
                plurals += 1
                let cats = Set(e.variants.keys)
                if !pluralCategoriesRequired.isSubset(of: cats) {
                    defects.append(
                        "plurals \(e.key) missing one/other"
                    )
                }
                if !cats.isSubset(of: pluralCategoriesAllowed) {
                    defects.append(
                        "plurals \(e.key) unknown category"
                    )
                }
                for (cat, text) in e.variants
                    where !formatIsValid(text) {
                    defects.append(
                        "format plurals \(e.key)/\(cat)"
                    )
                }
            }
        }
        if strings < minimumStrings {
            defects.append("strings \(strings) < \(minimumStrings)")
        }
        if plurals < minimumPlurals {
            defects.append("plurals \(plurals) < \(minimumPlurals)")
        }
        if requireHeadTotals,
           (strings, plurals) != LocalizationDomain.headTotals {
            defects.append(
                "totals \(strings)/\(plurals) != HEAD " +
                    "\(LocalizationDomain.headTotals)"
            )
        }
        return defects
    }

    // MARK: Plurals + fallback

    /// CLDR category for English; other locales supply
    /// their own category at the call site (xcstrings
    /// variations select natively at landing).
    static func englishCategory(count: Int) -> String {
        count == 1 ? "one" : "other"
    }

    /// Variant selection: exact category, else "other",
    /// else "one", else nil (missing entry = defect).
    static func pluralVariant(
        _ variants: [String: String], category: String
    ) -> String? {
        variants[category] ?? variants["other"]
            ?? variants["one"]
    }

    /// Fallback ladder for one key: requested locale
    /// (already resolved by LanguageResolverValue), then
    /// en source, then the key itself. Never blank.
    static func resolve(
        key: String,
        localized: [String: String],
        source: [String: String]
    ) -> String {
        if let v = localized[key], !v.isEmpty { return v }
        if let v = source[key], !v.isEmpty { return v }
        return key
    }

    /// Per-locale coverage of the shell catalog, reported
    /// separately from the 350-key core catalog: en is
    /// complete by construction, fr/ja start at 0 for
    /// these entries until translated.
    static func localeCoverage(
        translatedKeys: Set<String>,
        catalogKeys: Set<String>
    ) -> Double {
        guard !catalogKeys.isEmpty else { return 1 }
        return Double(translatedKeys.intersection(
            catalogKeys
        ).count) / Double(catalogKeys.count)
    }

    // MARK: Coverage guardrail (part 1, Swift form)

    /// Literal-only text of a Swift string literal body:
    /// interpolation \(...) removed (nested, string-aware),
    /// escapes skipped. Returns (text, hadInterpolation).
    static func literalOnlyText(
        _ raw: String
    ) -> (text: String, interpolation: Bool) {
        let chars = Array(raw)
        var out = "", interp = false, i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                if chars[i + 1] == "(" {
                    interp = true
                    var depth = 1, j = i + 2, inStr = false
                    while j < chars.count, depth > 0 {
                        let c = chars[j]
                        if inStr {
                            if c == "\\" { j += 1 } else if c == "\"" { inStr = false }
                        } else if c == "\"" { inStr = true } else if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
                        j += 1
                    }
                    i = j; continue
                }
                i += 2; continue
            }
            out.append(chars[i]); i += 1
        }
        return (out.trimmingCharacters(in: .whitespaces),
                interp)
    }

    static func isNonExemptLiteral(_ raw: String) -> Bool {
        let (lit, interp) = literalOnlyText(raw)
        if lit.isEmpty || exemptExactTokens.contains(lit) {
            return false
        }
        let words = lit.split { !$0.isLetter }
            .map(String.init)
        if words.isEmpty { return false }
        if interp, words.allSatisfy(exemptUnits.contains) {
            return false
        }
        return true
    }

    struct CoverageResult: Equatable {
        var localized: Int
        var hardcoded: Int
        var offenders: [String]
        var coverage: Double {
            let total = localized + hardcoded
            return total == 0 ? 0
                : Double(localized) / Double(total)
        }

        var passes: Bool { coverage >= minimumCoverage }
    }

    /// Counts over Swift sources: localized markers are
    /// String(localized: / LocalizedStringKey( / L10n. /
    /// LocalizedStrings. / AppLocalization.string( /
    /// AppLocalization.plural( ; hardcoded are non-exempt
    /// literals in Text, Button, Section, TextField, Picker,
    /// Label, .navigationTitle, .accessibilityLabel, and
    /// .accessibilityHint.
    static func coverage(sources: [(name: String,
                                    text: String)])
        -> CoverageResult {
        var localized = 0, hardcoded = 0
        var offenders: [String] = []
        for src in sources {
            let uncommented = stripComments(in: src.text)
            localized += occurrences(
                of: "String(localized:", in: uncommented
            )
            localized += occurrences(
                of: "LocalizedStringKey(", in: uncommented
            )
            localized += occurrences(
                of: "L10n.", in: uncommented
            )
            localized += occurrences(
                of: "LocalizedStrings.", in: uncommented
            )
            localized += occurrences(
                of: "AppLocalization.string(", in: uncommented
            )
            localized += occurrences(
                of: "AppLocalization.plural(", in: uncommented
            )
            for lit in uiLiterals(in: uncommented)
                where isNonExemptLiteral(lit) {
                hardcoded += 1
                if offenders.count < offenderSampleLimit {
                    offenders.append("\(src.name): \"\(lit)\"")
                }
            }
        }
        return CoverageResult(localized: localized,
                              hardcoded: hardcoded,
                              offenders: offenders)
    }

    static func occurrences(of needle: String,
                            in haystack: String) -> Int {
        var count = 0, start = haystack.startIndex
        while let r = haystack.range(
            of: needle, range: start ..< haystack.endIndex
        ) {
            count += 1; start = r.upperBound
        }
        return count
    }

    /// Strips Swift `//` and `/* ... */` comments while
    /// preserving string literals (including nested
    /// interpolations) and newlines.
    static func stripComments(in source: String) -> String {
        let chars = Array(source)
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, chars[i] != "\n" {
                    i += 1
                }
            } else if chars[i] == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                var depth = 1
                i += 2
                while i < chars.count, depth > 0 {
                    if chars[i] == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                        depth += 1
                        i += 2
                    } else if chars[i] == "*", i + 1 < chars.count, chars[i + 1] == "/" {
                        depth -= 1
                        i += 2
                    } else {
                        if chars[i] == "\n" { out.append("\n") }
                        i += 1
                    }
                }
            } else if chars[i] == "\"" {
                out.append("\"")
                let (body, end) = readStringLiteralBody(in: chars, from: i + 1)
                out.append(contentsOf: body)
                if end < chars.count {
                    out.append("\"")
                    i = end + 1
                } else {
                    i = end
                }
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return String(out)
    }

    /// Reads a Swift string literal body starting immediately
    /// after the opening `"`, handling `\"` escapes and nested
    /// `\(... "..." ...)` interpolations. Returns the raw body
    /// and the index of the closing `"` (or `chars.count`).
    private static func readStringLiteralBody(
        in chars: [Character],
        from start: Int
    ) -> (body: String, closingQuoteIndex: Int) {
        var j = start
        var body = ""
        while j < chars.count, chars[j] != "\"" {
            if chars[j] == "\\", j + 1 < chars.count {
                if chars[j + 1] == "(" {
                    body.append("\\(")
                    j += 2
                    var depth = 1
                    var inStr = false
                    while j < chars.count, depth > 0 {
                        let c = chars[j]
                        body.append(c)
                        if inStr {
                            if c == "\\", j + 1 < chars.count {
                                j += 1
                                body.append(chars[j])
                            } else if c == "\"" {
                                inStr = false
                            }
                        } else if c == "\"" {
                            inStr = true
                        } else if c == "(" {
                            depth += 1
                        } else if c == ")" {
                            depth -= 1
                        }
                        j += 1
                    }
                } else {
                    body.append(chars[j])
                    body.append(chars[j + 1])
                    j += 2
                }
            } else {
                body.append(chars[j])
                j += 1
            }
        }
        return (body, j)
    }

    private static let uiLiteralMarkers: [(marker: [Character], isModifier: Bool)] = [
        (Array("Text(\""), false),
        (Array("Button(\""), false),
        (Array("Section(\""), false),
        (Array("TextField(\""), false),
        (Array("Picker(\""), false),
        (Array("Label(\""), false),
        (Array(".navigationTitle(\""), true),
        (Array(".accessibilityLabel(\""), true),
        (Array(".accessibilityHint(\""), true),
    ]

    /// UI string literal bodies across `Text`, `Button`,
    /// `Section`, `TextField`, `Picker`, `Label`,
    /// `.navigationTitle`, `.accessibilityLabel`, and
    /// `.accessibilityHint` (escapes kept raw).
    static func uiLiterals(in source: String) -> [String] {
        let chars = Array(source)
        var out: [String] = []
        var i = 0
        while i < chars.count {
            var matched = false
            for entry in uiLiteralMarkers {
                let marker = entry.marker
                guard i + marker.count <= chars.count,
                      Array(chars[i ..< (i + marker.count)]) == marker
                else {
                    continue
                }
                if !entry.isModifier,
                   i > 0,
                   chars[i - 1].isLetter || chars[i - 1] == "_" || chars[i - 1].isNumber {
                    continue
                }
                let (body, end) = readStringLiteralBody(in: chars, from: i + marker.count)
                out.append(body)
                i = end < chars.count ? end + 1 : end
                matched = true
                break
            }
            if !matched {
                i += 1
            }
        }
        return out
    }

    /// Text("...") literal bodies (escapes kept raw).
    static func textLiterals(in source: String) -> [String] {
        let chars = Array(source)
        var out: [String] = [], i = 0
        let marker = Array("Text(\"")
        while i + marker.count <= chars.count {
            if Array(chars[i ..< (i + marker.count)]) == marker,
               i == 0 || !(chars[i - 1].isLetter
                   || chars[i - 1] == "_"
                   || chars[i - 1].isNumber) {
                let (body, end) = readStringLiteralBody(in: chars, from: i + marker.count)
                out.append(body)
                i = end < chars.count ? end + 1 : end
            } else { i += 1 }
        }
        return out
    }

    // MARK: Pseudolocalization (test transform)

    /// en-XA-style transform: bracket, accent vowels,
    /// preserve %n$ specifiers and {name} placeholders
    /// byte-for-byte. Length growth exposes truncation
    /// in single-window touch layouts at 457B.
    static func pseudoLocalize(_ text: String) -> String {
        let accents: [Character: Character] = [
            "a": "à", "e": "è", "i": "ì", "o": "ò",
            "u": "ù", "A": "À", "E": "È", "I": "Ì",
            "O": "Ò", "U": "Ù",
        ]
        var out = "[", chars = Array(text), i = 0
        while i < chars.count {
            if chars[i] == "%" {
                var j = i + 1
                while j < chars.count,
                      chars[j].isNumber || chars[j] == "$" {
                    j += 1
                }
                if j < chars.count { j += 1 }
                out += String(chars[i ..< j]); i = j; continue
            }
            if chars[i] == "{" {
                var j = i
                while j < chars.count, chars[j] != "}" { j += 1 }
                if j < chars.count { j += 1 }
                out += String(chars[i ..< j]); i = j; continue
            }
            out.append(accents[chars[i]] ?? chars[i]); i += 1
        }
        return out + "]"
    }
}

/// Typed render-fallback reason (guardrail part 2):
/// model layer carries keys, never English prose.
/// iOS note: Filament runs on Metal here, so the GLES
/// cases are catalog parity only — no iOS call-site
/// constructs them until/unless a GLES path exists;
/// do not invent one.
enum RenderFallbackReasonPolicy: Equatable {
    case glesVersionTooLow(major: Int, minor: Int)
    case filamentInitFailed(detail: String)

    var messageKey: String {
        switch self {
        case .glesVersionTooLow:
            return "render_fallback_gles_too_low"
        case .filamentInitFailed:
            return "render_fallback_filament_init_failed"
        }
    }

    static let runningKey = "render_fallback_running_gles"
    static let engineNameKeys = [
        "render_engine_filament_name",
        "render_engine_gles_name",
    ]
    static let engineSubtitleKeys = [
        "render_engine_filament_subtitle",
        "render_engine_gles_subtitle",
    ]
}
