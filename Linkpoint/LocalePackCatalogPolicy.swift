import Foundation

// Mirror cycle 586 (iOS): 11-language locale catalog,
// BCP-47 tag alignment, legacy migration, parity gate.
//
// Android PR #649, merge e0ae021fba3ab85eaa75f6a6223581e
// 02377e6e5 (head 212ed7bcca740dab6c71bc786256d33dc4d5e9e2):
// completes all 10 non-English locale packs across the
// six string catalogs, adds full Italian and Russian
// packs (2,747 strings, 60 plurals; it CLDR one/many/
// other, ru one/few/many/other), aligns canonical tags
// pt -> pt-BR and zh-Hans -> zh-CN with legacy persisted
// tags (pt, pt_BR, zh-Hans, zh-Hans-CN) migrating instead
// of resetting to English, and adds a CI parity gate:
// full key/plural/placeholder parity for every locale,
// 1:1 directory-to-tag parity, and an anti-English-
// passthrough check with an audited allowlist ([global]
// brand/format tokens, per-locale cognates).
//
// iOS audit at 465d986f: AppLanguagePillPolicy (cycle 568)
// and LocalizedContextPolicy (cycle 572) still carry the
// 9-language catalog (en/es/fr/de/pt/ja/ko/zh-Hans/ar);
// no Italian/Russian entries, no pt-BR/zh-CN canonical
// tags, no passthrough gate. That is the gap mirrored
// here, at contract level in iOS parameters.
//
// iOS parameters: canonical tag and bundle localisation
// differ where Apple convention differs — zh-CN is the
// canonical/persisted tag, zh-Hans is the .lproj /
// .xcstrings localisation; pt-BR is both. Per-app
// language rides AppleLanguages + a single SwiftUI scene
// reload, never a second window; the pill/picker stays
// in the safe area with Dynamic Type autonyms; RTL (ar)
// flips layout direction for the whole scene. Coverage
// stays declared: bundled strings are still en source +
// fr/ja partial, so it/ru and the other packs are
// declared-only until their .xcstrings translations land
// (G-586-1) — never presented as fully localised.
//
// Defects not copied: Android primary-language matching
// collapses zh-Hant -> zh-CN and pt-PT -> pt-BR (here:
// typed unsupported, prior choice preserved); unknown
// tags silently normalise to system default (here:
// unsupported is a value); the passthrough allowlist is
// keyed by resource directory (here: canonical tag).

/// One supported UI language in the canonical catalog.
struct LocalePackEntry: Equatable {
    /// Canonical BCP-47 tag, persisted and shown.
    let tag: String
    /// Two-letter pill code.
    let shortCode: String
    /// Autonym, in the language's own script.
    let nativeName: String
    /// English display name for search and accessibility.
    let englishName: String
    /// Apple bundle localisation (.lproj/.xcstrings),
    /// which is not always the canonical tag.
    let bundleLocalization: String
    let isRightToLeft: Bool
    /// CLDR cardinal plural quantities this locale must
    /// carry for every plural key.
    let pluralQuantities: [String]
    let searchKeywords: [String]
}

/// Result of normalising a raw tag. Unsupported is a
/// value, never a silent system default.
enum LocaleTagNormalization: Equatable {
    case systemDefault
    case canonical(String)
    case unsupported(String)
}

/// What to do with a persisted tag at launch.
enum LocaleMigrationPlan: Equatable {
    /// Nothing stored, or already canonical.
    case none
    /// Rewrite the stored tag to this canonical tag
    /// (legacy pt/zh-Hans forms), then reload the scene.
    case rewrite(String)
    /// Stored tag is not supported; keep it untouched
    /// and surface it, never reset to English.
    case preserveUnsupported(String)
}

enum LocalePackCatalogPolicy {
    /// Canonical catalog, Android PR #649 order.
    static let all: [LocalePackEntry] = [
        entry("en", "EN", "English", "English", "en", false,
              ["one", "other"], ["English", "en"]),
        entry("es", "ES", "Español", "Spanish", "es", false,
              ["one", "many", "other"],
              ["Spanish", "Espanol", "Español", "es"]),
        entry("fr", "FR", "Français", "French", "fr", false,
              ["one", "many", "other"],
              ["French", "Francais", "Français", "fr"]),
        entry("de", "DE", "Deutsch", "German", "de", false,
              ["one", "other"], ["German", "Deutsch", "de"]),
        entry("it", "IT", "Italiano", "Italian", "it", false,
              ["one", "many", "other"],
              ["Italian", "Italiano", "it"]),
        entry("pt-BR", "PT", "Português (Brasil)", "Portuguese", "pt-BR", false,
              ["one", "many", "other"],
              ["Portuguese", "Portugues", "Português",
               "Brazilian Portuguese", "pt", "pt-BR"]),
        entry("ru", "RU", "Русский", "Russian", "ru", false,
              ["one", "few", "many", "other"],
              ["Russian", "Russkiy", "Русский", "ru"]),
        entry("ja", "JA", "日本語", "Japanese", "ja", false,
              ["other"], ["Japanese", "Nihongo", "日本語", "ja"]),
        entry("ko", "KO", "한국어", "Korean", "ko", false,
              ["other"], ["Korean", "Hangul", "한국어", "ko"]),
        entry("zh-CN", "ZH", "简体中文", "Simplified Chinese", "zh-Hans", false,
              ["other"],
              ["Chinese", "Simplified Chinese", "简体中文",
               "中文", "zh", "zh-Hans", "zh-CN"]),
        entry("ar", "AR", "العربية", "Arabic", "ar", true,
              ["zero", "one", "two", "few", "many", "other"],
              ["Arabic", "العربية", "ar"]),
    ]

    private static func entry(
        _ tag: String, _ code: String, _ name: String,
        _ englishName: String, _ bundle: String, _ rtl: Bool,
        _ plurals: [String], _ keywords: [String]
    ) -> LocalePackEntry {
        LocalePackEntry(
            tag: tag, shortCode: code, nativeName: name,
            englishName: englishName, bundleLocalization: bundle,
            isRightToLeft: rtl, pluralQuantities: plurals,
            searchKeywords: keywords
        )
    }

    static var canonicalTags: [String] { all.map(\.tag) }

    /// Non-English packs the parity gate must cover.
    static var nonEnglishTags: [String] {
        canonicalTags.filter { $0 != "en" }
    }

    /// All 11 Apple bundle localisations shipped in `Localizable.xcstrings`.
    static let bundledLocalizations: Set<String> = Set(all.map(\.bundleLocalization))

    /// Catalog entries currently bundled, in canonical catalog order.
    static var bundledEntries: [LocalePackEntry] {
        all.filter {
            bundledLocalizations.contains($0.bundleLocalization)
                || bundledLocalizations.contains($0.tag)
        }
    }

    /// Canonical BCP-47 tags for bundled locales, in catalog order.
    static var bundledCanonicalTags: [String] {
        bundledEntries.map(\.tag)
    }

    /// Apple bundle localisation identifiers (.lproj / .xcstrings)
    /// for bundled locales, in catalog order.
    static var bundledBundleLocalizations: [String] {
        bundledEntries.map(\.bundleLocalization)
    }

    static func entry(forCanonicalTag tag: String) -> LocalePackEntry? {
        all.first { $0.tag == tag }
    }

    static func entry(forBundleLocalization bundleLocalization: String) -> LocalePackEntry? {
        all.first { $0.bundleLocalization.caseInsensitiveCompare(bundleLocalization) == .orderedSame }
    }

    static func bundleLocalization(forCanonicalTag tag: String) -> String {
        entry(forCanonicalTag: tag)?.bundleLocalization ?? tag
    }

    static func isRightToLeft(canonicalTag tag: String) -> Bool {
        entry(forCanonicalTag: tag)?.isRightToLeft ?? false
    }

    static func nativeName(forCanonicalTag tag: String) -> String? {
        entry(forCanonicalTag: tag)?.nativeName
    }

    /// Resolves a canonical BCP-47 VoiceOver speech language tag from a raw
    /// locale identifier, canonical tag, or Apple bundle localisation
    /// (`zh-Hans` -> `zh-CN`, `pt` / `pt_BR` -> `pt-BR`, stripping any ICU
    /// `@...` extension). Valid unsupported BCP-47 tags (such as `nl-NL` or
    /// `zh-Hant`) are normalized to hyphenated BCP-47 so system-default rows
    /// keep an accurate synthesizer tag; blank or malformed input returns `nil`.
    static func speechLanguageTag(for rawTag: String?) -> String? {
        let stripped = (rawTag ?? "")
            .split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? ""
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch normalize(trimmed) {
        case .systemDefault:
            return nil
        case .canonical(let canonical):
            return canonical
        case .unsupported(let raw):
            let hyphenated = raw.replacingOccurrences(of: "_", with: "-")
            let parts = hyphenated.split(separator: "-").map(String.init)
            guard let first = parts.first,
                  (2 ... 3).contains(first.count),
                  first.allSatisfy({ $0.isLetter && $0.isASCII }),
                  parts.dropFirst().allSatisfy({ subtag in
                      !subtag.isEmpty && subtag.allSatisfy { ($0.isLetter || $0.isNumber) && $0.isASCII }
                  })
            else { return nil }
            return hyphenated
        }
    }

    /// Convenience overload resolving the BCP-47 speech language tag from a `Locale`.
    static func speechLanguageTag(for locale: Locale) -> String? {
        speechLanguageTag(for: locale.identifier)
    }

    /// Normalise a raw BCP-47 / iOS locale identifier.
    /// Legacy pt and zh-Hans forms migrate to pt-BR and
    /// zh-CN; regional variants of a supported language
    /// resolve to it (es-MX -> es), except where region
    /// or script changes the language itself: pt-PT and
    /// zh-Hant/zh-TW are unsupported, never collapsed.
    static func normalize(_ raw: String?) -> LocaleTagNormalization {
        let trimmed = (raw ?? "")
            .trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .systemDefault }
        let hyphenated = trimmed.replacingOccurrences(
            of: "_", with: "-"
        )
        let parts = hyphenated.split(separator: "-").map(String.init)
        guard let first = parts.first,
              (2 ... 3).contains(first.count),
              first.allSatisfy({ $0.isLetter && $0.isASCII })
        else { return .unsupported(trimmed) }
        let language = first.lowercased()
        if let exact = all.first(where: {
            $0.tag.lowercased() == hyphenated.lowercased()
        }) {
            return .canonical(exact.tag)
        }
        switch language {
        case "pt":
            // Bare pt is the legacy tag for the Brazilian
            // pack; any other Portuguese region is a
            // different pack we do not ship.
            return parts.count == 1
                ? .canonical("pt-BR") : .unsupported(trimmed)
        case "zh":
            if parts.count == 1 { return .canonical("zh-CN") }
            let second = parts[1].lowercased()
            if second == "hans" || second == "cn" {
                return .canonical("zh-CN")
            }
            return .unsupported(trimmed)
        default:
            if let match = all.first(where: { $0.tag == language }) {
                return .canonical(match.tag)
            }
            return .unsupported(trimmed)
        }
    }

    /// Launch-time migration for a persisted tag: rewrite
    /// only when normalisation lands on a different
    /// canonical tag; preserve unsupported choices.
    static func migrationPlan(storedTag: String?) -> LocaleMigrationPlan {
        switch normalize(storedTag) {
        case .systemDefault:
            return .none
        case .canonical(let tag):
            let stored = (storedTag ?? "")
                .trimmingCharacters(in: .whitespaces)
            return stored == tag ? .none : .rewrite(tag)
        case .unsupported(let raw):
            return .preserveUnsupported(raw)
        }
    }

    static func pluralQuantities(forCanonicalTag tag: String) -> [String] {
        entry(forCanonicalTag: tag)?.pluralQuantities ?? []
    }

    /// Placeholder signature of a format string, e.g.
    /// ["%1$@", "%2$d"], in order of appearance. "%%" is
    /// a literal percent, not a placeholder.
    static func placeholderSignature(_ value: String) -> [String] {
        var out: [String] = []
        var i = value.startIndex
        while i < value.endIndex {
            guard value[i] == "%" else {
                i = value.index(after: i)
                continue
            }
            var j = value.index(after: i)
            if j < value.endIndex, value[j] == "%" {
                i = value.index(after: j)
                continue
            }
            var spec = "%"
            while j < value.endIndex,
                  value[j].isNumber || value[j] == "$" {
                spec.append(value[j])
                j = value.index(after: j)
            }
            if j < value.endIndex {
                spec.append(value[j])
                j = value.index(after: j)
            }
            out.append(spec)
            i = j
        }
        return out
    }

    /// CI parity gate, translated: every non-English pack
    /// must carry every source key (and no extras), with
    /// matching placeholder signatures, no untranslated
    /// English passthrough outside the audited allowlist
    /// (global brand/format keys plus per-locale
    /// cognates), and every plural key in the locale's
    /// full CLDR quantity set. Returns sorted violations;
    /// empty means the packs are at parity.
    static func parityViolations(
        source: [String: String],
        packs: [String: [String: String]],
        pluralForms: [String: [String: [String: String]]] = [:],
        globalAllowlist: Set<String> = [],
        perLocaleAllowlist: [String: Set<String>] = [:]
    ) -> [String] {
        var violations: [String] = []
        for tag in nonEnglishTags {
            guard let pack = packs[tag] else {
                violations.append("\(tag): missing pack")
                continue
            }
            let allowed = globalAllowlist
                .union(perLocaleAllowlist[tag] ?? [])
            for key in source.keys.sorted() {
                guard let value = pack[key] else {
                    violations.append("\(tag): missing key \(key)")
                    continue
                }
                if placeholderSignature(value)
                    != placeholderSignature(source[key] ?? "") {
                    violations.append(
                        "\(tag): placeholder mismatch \(key)"
                    )
                }
                if value == source[key], !allowed.contains(key) {
                    violations.append(
                        "\(tag): english passthrough \(key)"
                    )
                }
            }
            for key in pack.keys.sorted() where source[key] == nil {
                violations.append("\(tag): extra key \(key)")
            }
            let required = Set(pluralQuantities(forCanonicalTag: tag))
            for (key, forms) in (pluralForms[tag] ?? [:])
                .sorted(by: { $0.key < $1.key }) {
                let present = Set(forms.keys)
                for quantity in required.subtracting(present).sorted() {
                    violations.append(
                        "\(tag): plural \(key) missing \(quantity)"
                    )
                }
                for quantity in present.subtracting(required).sorted() {
                    violations.append(
                        "\(tag): plural \(key) extra \(quantity)"
                    )
                }
            }
        }
        for tag in packs.keys.sorted()
            where !canonicalTags.contains(tag) {
            violations.append("\(tag): unknown pack")
        }
        return violations.sorted()
    }
}
