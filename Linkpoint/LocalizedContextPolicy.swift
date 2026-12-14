// Mirror cycle 572 — iOS translation of Android PR #572
// (merge d0c46e04) "add LocalizedContextProvider and extract
// system surface XML strings", principle-level, plus the AO
// docked-host alignment owed since cycle 569 (see
// DockedViewportPolicy). Newest Android landing ae322363 was
// Dependabot actions/cache 6.1.0 (CI only, non-substantive),
// so this cycle mirrors the queued #572 principle instead.
//
// Android contract: one provider resolves the active per-app
// locale for every surface, including system surfaces outside
// the main window (notification channels, foreground service
// notifications, widget, quick-settings tiles); an empty
// stored selection means "follow system"; changing the
// selection refreshes every system surface, each refresh
// isolated so one failure cannot block the rest; shell/social
// strings live in localised resources, not code.
//
// iOS translation, in iOS parameters only (single-window
// SwiftUI scene, strict lifecycle/background limits, sandbox):
// per-app language lives in the app's own preference mirrored
// to AppleLanguages; resolution is explicit-typed (stored
// selection vs follow-system, never a silent substitution);
// system surfaces are UNNotification categories/content,
// WidgetKit timelines, Live Activities and App Shortcuts;
// refresh work that needs the UI defers until the scene is
// active, system-surface re-registration runs immediately.
// No Android Context/LocaleManager code is copied.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-572.md):
// normalizeLanguageTags accepts any non-blank garbage tag and
// lets LocaleList drop it silently (here: BCP 47 shape is
// validated and invalid tags are reported, not swallowed);
// duplicate tags survive normalisation (here: de-duplicated);
// a stored tag with no matching localisation falls through to
// config/default with no signal (here: the fallback step is
// typed, and zh-Hant never collapses to zh-Hans); refresh
// failures are swallowed by runCatching with no record (here:
// every step reports its outcome); format placeholders in the
// extracted XML are unchecked across locales (here: source
// and translation placeholder signatures must match, plurals
// must carry one/other).

import Foundation

/// Whether the user picked a language or follows the system.
/// Empty stored tags mean follow-system — typed, so the UI
/// can say so instead of silently showing the system language
/// as if it were chosen.
enum AppLocaleSelection: Equatable {
    case followSystem
    case explicit(tags: [String])
}

/// Which step of the resolution chain produced the locale.
enum AppLocaleResolutionSource: Equatable {
    case storedSelection
    case systemPreferred
    case developmentFallback
}

struct ResolvedAppLocale: Equatable {
    /// Canonical BCP 47 tag of the matched localisation.
    var tag: String
    var source: AppLocaleResolutionSource
    /// True when the requested tag matched only by language
    /// (pt-BR -> pt), false on an exact/script match.
    var matchedByLanguageOnly: Bool
    var isRightToLeft: Bool
}

enum LocalizedContextPolicy {
    /// Localisations the shell ships (cycle 568 catalog).
    static let supportedTags = [
        "en", "es", "fr", "de", "pt", "ja", "ko", "zh-Hans", "ar",
    ]
    static let developmentTag = "en"
    /// UserDefaults key mirroring the stored selection.
    static let storedTagsDefaultsKey = "appLocaleTags"
    static let rightToLeftLanguages: Set<String> = [
        "ar", "he", "fa", "ur",
    ]

    // MARK: - Tag normalisation

    /// Canonical form of one tag, or nil when the shape is
    /// not BCP 47 (language 2-3 letters; subtags 2-8
    /// alphanumerics; script Titlecase, region UPPERCASE).
    /// Underscores are accepted as separators (iOS locale
    /// identifiers use them) and canonicalised to hyphens.
    static func canonicalTag(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "_", with: "-")
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: "-").map(String.init)
        guard let language = parts.first,
              (2 ... 3).contains(language.count),
              language.allSatisfy({ $0.isLetter && $0.isASCII })
        else { return nil }
        var out = [language.lowercased()]
        for sub in parts.dropFirst() {
            guard (2 ... 8).contains(sub.count),
                  sub.allSatisfy({ $0.isLetter || $0.isNumber })
            else { return nil }
            if sub.count == 4, sub.allSatisfy({ $0.isLetter }) {
                out.append(sub.prefix(1).uppercased()
                    + sub.dropFirst().lowercased())
            } else if (sub.count == 2 && sub.allSatisfy { $0.isLetter })
                || (sub.count == 3 && sub.allSatisfy { $0.isNumber }) {
                out.append(sub.uppercased())
            } else {
                out.append(sub.lowercased())
            }
        }
        return out.joined(separator: "-")
    }

    /// Normalise a stored comma-joined tag list: canonicalise,
    /// de-duplicate case-insensitively keeping first order,
    /// and report (never silently drop) invalid entries.
    static func normalizeStoredTags(
        _ raw: String?
    ) -> (selection: AppLocaleSelection, invalid: [String]) {
        guard let raw else { return (.followSystem, []) }
        var seen: Set<String> = []
        var tags: [String] = []
        var invalid: [String] = []
        for piece in raw.split(separator: ",") {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard let canon = canonicalTag(trimmed) else {
                invalid.append(trimmed)
                continue
            }
            if seen.insert(canon.lowercased()).inserted {
                tags.append(canon)
            }
        }
        if tags.isEmpty { return (.followSystem, invalid) }
        return (.explicit(tags: tags), invalid)
    }

    static func languageSubtag(of tag: String) -> String {
        String(tag.split(separator: "-").first ?? "")
    }

    static func scriptSubtag(of tag: String) -> String? {
        for part in tag.split(separator: "-").dropFirst()
            where part.count == 4 && part.allSatisfy({ $0.isLetter }) {
            return String(part)
        }
        return nil
    }

    static func isRightToLeft(tag: String) -> Bool {
        rightToLeftLanguages.contains(languageSubtag(of: tag))
    }

    // MARK: - Resolution

    /// Match one requested tag against the supported catalog:
    /// exact, then language+script, then language alone only
    /// when exactly one supported tag carries that language
    /// and neither side names a conflicting script — so
    /// zh-Hant never resolves to zh-Hans.
    static func match(
        _ requested: String,
        supported: [String] = supportedTags
    ) -> (tag: String, byLanguageOnly: Bool)? {
        guard let canon = canonicalTag(requested) else { return nil }
        if supported.contains(canon) { return (canon, false) }
        let lang = languageSubtag(of: canon)
        let script = scriptSubtag(of: canon)
        if let script {
            let langScript = "\(lang)-\(script)"
            if supported.contains(langScript) {
                return (langScript, false)
            }
        }
        let sameLanguage = supported.filter {
            languageSubtag(of: $0) == lang
        }
        guard sameLanguage.count == 1, let only = sameLanguage.first
        else { return nil }
        if let script, let onlyScript = scriptSubtag(of: only),
           script != onlyScript {
            return nil
        }
        return (only, true)
    }

    /// Full chain: stored selection first (when explicit),
    /// then system preferred languages in order, then the
    /// development localisation. The winning step is typed.
    static func resolve(
        selection: AppLocaleSelection,
        systemPreferred: [String],
        supported: [String] = supportedTags
    ) -> ResolvedAppLocale {
        if case .explicit(let tags) = selection {
            for tag in tags {
                if let m = match(tag, supported: supported) {
                    return ResolvedAppLocale(
                        tag: m.tag, source: .storedSelection,
                        matchedByLanguageOnly: m.byLanguageOnly,
                        isRightToLeft: isRightToLeft(tag: m.tag)
                    )
                }
            }
        }
        for tag in systemPreferred {
            if let m = match(tag, supported: supported) {
                return ResolvedAppLocale(
                    tag: m.tag, source: .systemPreferred,
                    matchedByLanguageOnly: m.byLanguageOnly,
                    isRightToLeft: isRightToLeft(tag: m.tag)
                )
            }
        }
        return ResolvedAppLocale(
            tag: developmentTag, source: .developmentFallback,
            matchedByLanguageOnly: false,
            isRightToLeft: isRightToLeft(tag: developmentTag)
        )
    }

    // MARK: - Change detection and refresh plan

    /// A refresh is owed only when the resolved tag actually
    /// changes; re-selecting the same language is a no-op
    /// (the origin refreshed every surface unconditionally).
    static func refreshOwed(
        previous: ResolvedAppLocale,
        next: ResolvedAppLocale
    ) -> Bool {
        previous.tag != next.tag
    }

    /// System surfaces outside the main scene that carry
    /// localised strings and must re-register on a language
    /// change — the iOS counterparts of Android's notification
    /// channels, foreground notifications, widget and tiles.
    enum SystemSurface: String, Equatable, CaseIterable {
        case notificationCategories
        case activeNotifications
        case widgetTimelines
        case liveActivities
        case appShortcuts
        /// True when the step needs an active scene (UI work);
        /// false for system re-registration that may run in
        /// the background within iOS limits.
        var requiresActiveScene: Bool {
            switch self {
            case .notificationCategories, .activeNotifications,
                 .widgetTimelines:
                return false
            case .liveActivities, .appShortcuts:
                return true
            }
        }
    }

    struct RefreshStep: Equatable {
        var surface: SystemSurface
        /// Run now, or defer until the scene becomes active.
        var deferredUntilSceneActive: Bool
        /// One surface failing never blocks the rest.
        var continueOnFailure: Bool
    }

    /// Ordered refresh plan for a locale change. When the
    /// scene is not active, UI-bound steps defer instead of
    /// being dropped (strict iOS background limits).
    static func refreshPlan(
        sceneIsActive: Bool
    ) -> [RefreshStep] {
        SystemSurface.allCases.map { surface in
            RefreshStep(
                surface: surface,
                deferredUntilSceneActive: surface.requiresActiveScene && !sceneIsActive,
                continueOnFailure: true
            )
        }
    }

    struct RefreshOutcome: Equatable {
        var surface: SystemSurface
        var succeeded: Bool
        var deferred: Bool
    }

    /// Aggregate per-step outcomes; failures are recorded,
    /// not swallowed, and deferred steps are not failures.
    static func summariseRefresh(
        _ outcomes: [RefreshOutcome]
    ) -> (succeeded: Int, failed: [SystemSurface], deferred: Int) {
        var ok = 0
        var failed: [SystemSurface] = []
        var deferred = 0
        for outcome in outcomes {
            if outcome.deferred {
                deferred += 1
            } else if outcome.succeeded {
                ok += 1
            } else {
                failed.append(outcome.surface)
            }
        }
        return (ok, failed, deferred)
    }

    // MARK: - Extracted-string validation

    /// Placeholder signature of a format string, e.g.
    /// "Recent (%1$d)" -> ["1:d"]; positional specifiers keep
    /// their index so reordered translations still match.
    static func placeholderSignature(_ format: String) -> [String] {
        var signature: [String] = []
        let chars = Array(format)
        var i = 0
        while i < chars.count {
            guard chars[i] == "%" else { i += 1; continue }
            if i + 1 < chars.count, chars[i + 1] == "%" {
                i += 2
                continue
            }
            var j = i + 1
            var index = ""
            while j < chars.count, chars[j].isNumber {
                index.append(chars[j])
                j += 1
            }
            if j < chars.count, chars[j] == "$", !index.isEmpty {
                j += 1
            } else {
                index = "\(signature.count + 1)"
                j = i + 1
            }
            while j < chars.count, "hlqLztj".contains(chars[j]) {
                j += 1
            }
            guard j < chars.count,
                  "diouxXeEfFgGaAcCsSp@".contains(chars[j])
            else { i += 1; continue }
            let kind = chars[j] == "@" ? "s" : String(chars[j])
            signature.append("\(index):\(kind)")
            i = j + 1
        }
        return signature.sorted()
    }

    /// A translation is shippable only when its placeholder
    /// signature equals the source's.
    static func translationMatchesSource(
        source: String, translation: String
    ) -> Bool {
        placeholderSignature(source)
            == placeholderSignature(translation)
    }

    /// Plural entries must carry at least one/other forms,
    /// each matching the source signature.
    static func pluralIsValid(
        source: String, forms: [String: String]
    ) -> Bool {
        guard forms["one"] != nil, forms["other"] != nil
        else { return false }
        return forms.values.allSatisfy {
            translationMatchesSource(source: source, translation: $0)
        }
    }

    /// String-catalog keys for the extracted shell/social
    /// surfaces (origin strings_shell.xml / strings_social.xml
    /// principle); values live in the catalog, never in code.
    static let shellStringKeys = [
        "tab.chat", "tab.people", "tab.friends", "tab.radar",
        "tab.map", "tab.world", "tab.inventory", "tab.outfits",
        "tab.objects", "tab.parcel", "tab.transactions",
        "tab.muteList", "tab.more",
        "dest.teleport.title", "dest.teleport.go",
        "dest.gridConsole.title", "dest.offlineGrid.title",
    ]
    static let socialStringKeys = [
        "social.friendOnline", "social.friendOffline",
        "social.imReceived", "social.groupNotice",
        "social.presenceWidget.title",
    ]
}
