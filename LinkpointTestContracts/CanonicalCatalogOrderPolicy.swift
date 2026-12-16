// Linkpoint for iOS — canonical string-catalog order
// (mirror cycle 599).
//
// Android PR #773 (merge b91e7bcd) is mostly refactor:
// four Kotlin hub files split signature-preserving, a
// duplicated AndroidManifest attribute removed, and a
// MapScreen recomposition read swapped for an existing
// helper — none of that translates. The genuine
// behavioural residue is deterministic canonical
// alphabetical sorting of every string catalog plus a
// guardrail that fails when order drifts (and, on
// Android, three missing it/ru translations surfaced by
// dynamic discovery; iOS ships en/fr/ja only, so those
// keys have no iOS locale to land in, and the HUD
// overlay pref-key registration has no iOS registry
// counterpart — HUD scale policy already exists here).
//
// iOS translation: Localizable.xcstrings at cycle-599
// head already holds its 1,999 keys in canonical order,
// but nothing enforced it — appended key blocks drifted
// out of order in earlier catalog revisions. This
// policy is the guardrail contract: strict codepoint
// (UTF-8 byte) order, duplicates and empty keys are
// violations, and check/fix agree by construction
// (isCanonical(canonicalOrder(keys)) whenever keys are
// unique and non-empty).
//
// Origin defects NOT copied: Android --check passes
// files its --fix would rewrite (standalone comments
// are silently dropped by fix, blank-line layout is
// normalised, yet check only compares adjacent names);
// duplicate names pass check (equal neighbours are not
// "out of order"); sort is Python codepoint order with
// no stated contract. Here duplicates/empties fail,
// order is explicitly UTF-8 lexicographic (locale-free,
// matching Xcode's own catalog key ordering for the
// ASCII dotted/snake_case namespaces in use), and no
// entry content is ever dropped or rewritten — sorting
// reorders whole entries only.
//
// iOS parameters: single-window touch shell, catalog
// resolved via String(localized:) / LocalizedStringKey,
// language choice stays the per-account preference +
// resolver ladder; this policy is pure sequence logic,
// no lifecycle, safe-area, or background behaviour.
// No Xcode here — UNVERIFIED-ON-APPLE (G-599-2).

import Foundation

/// Canonical-order contract for string-catalog keys
/// (and, by reuse, per-entry locale codes).
enum CanonicalCatalogOrderPolicy {
    enum ViolationKind: Equatable {
        case emptyKey
        case duplicate
        case outOfOrder
    }

    struct Violation: Equatable {
        let kind: ViolationKind
        /// Index of the offending key in the sequence.
        let index: Int
        /// Previous key, when one exists.
        let previous: String?
        let current: String
    }

    /// Strict UTF-8 lexicographic order: locale-free,
    /// case-sensitive ("Z" < "a"), "." (0x2E) < "_" (0x5F).
    static func precedes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
    }

    /// Every violation in `keys`, in sequence order.
    /// Adjacent equal keys are duplicates; a key equal
    /// to any earlier key is also a duplicate even if
    /// an inversion separates them.
    static func violations(in keys: [String]) -> [Violation] {
        var result: [Violation] = []
        var seen: Set<String> = []
        for (index, key) in keys.enumerated() {
            let previous = index > 0 ? keys[index - 1] : nil
            if key.isEmpty {
                result.append(Violation(
                    kind: .emptyKey, index: index,
                    previous: previous, current: key
                ))
            } else if seen.contains(key) {
                result.append(Violation(
                    kind: .duplicate, index: index,
                    previous: previous, current: key
                ))
            } else if let previous, !precedes(previous, key) {
                result.append(Violation(
                    kind: .outOfOrder, index: index,
                    previous: previous, current: key
                ))
            }
            seen.insert(key)
        }
        return result
    }

    static func isCanonical(_ keys: [String]) -> Bool {
        violations(in: keys).isEmpty
    }

    /// The canonical sequence for `keys`: sorted in
    /// UTF-8 order, duplicates and empty keys removed
    /// (removal is reported by `violations`, never
    /// silent in a check). Idempotent, and canonical
    /// by construction — check and fix cannot disagree.
    static func canonicalOrder(_ keys: [String]) -> [String] {
        var seen: Set<String> = []
        return keys
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted(by: precedes)
    }

    /// Locale codes inside one catalog entry obey the
    /// same contract (en < fr < ja).
    static func isCanonicalLocaleOrder(_ locales: [String]) -> Bool {
        isCanonical(locales)
    }
}
