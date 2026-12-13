// Linkpoint for iOS — localization restoration +
// guardrail expansion (mirror cycle 486).
//
// Swift translation of Android PR #223 "Restore localized
// UI strings and expand localization unit test guardrail"
// (merge 47ac9a4cd8fc40869419410c1b33a12edc70d389, head
// 0b3f86ed7a0e4e0420a8c0c20b716e82e4ad4709, base
// 8741f096f50939599249590c0d18e82c3193a3e1; 6 files
// +286/-57). The FINAL diff against base is narrower than
// the PR body: InfoScreens.kt only swaps the landmark
// teleport key commerce_grid_search_teleport ->
// social_info_teleport, and GridSplashPanel.kt is absent
// (already restored in base via the PR's merge commits).
// The real delta mirrored here: ObjectBuySheet.kt +
// UpdateGate.kt extraction (17 commerce strings + 1
// plurals, 20 shell update strings) and the
// UiLocalizationCoverageTest expansion (whole viewer tree
// scan, zero-literal core surfaces, wrapper/accessibility/
// snackbar ratchet <= 488; reported coverage 881/900 =
// 97.89%, floor 95%).
//
// Credited, not duplicated: cycle 457A
// LocalizationCatalogPolicy (catalog, exempt sets, format/
// plurals/fallback, coverage counter, pseudolocalize) —
// this file only adds the PR #223 entries and guardrail
// parts 457A did not have. LanguagePreference (U-63) and
// Localizable.xcstrings stay the iOS resolution path;
// these snake_case entries are en-source until translated
// (per-locale coverage reported separately, 457A rule).
// ShoppingSheetsViews / AppUpdateViews are the iOS
// call-site analogues; rewiring them is catch-up, nothing
// here rewires a view.
//
// iOS PARAMETERS (translation, never a macOS/Android
// copy): single-window touch shell; entries resolve via
// String(localized:) / LocalizedStringKey from the String
// Catalog at call-sites, plurals via xcstrings variations;
// VoiceOver labels are the accessibility surface (the
// Android contentDescription analogue); there is no iOS
// sideload-install permission, so the two
// shell_update_permission_* entries are catalog parity
// only and must never be presented (App Store / TestFlight
// owns installation). The Android ratchet ceiling 488 is
// an Android-tree number, recorded as reference — the iOS
// ceiling is caller-supplied from an iOS tree count, never
// borrowed. No Xcode here: UNVERIFIED-ON-APPLE, Appetize
// verdict owed.
//
// Defects not copied: PR-body overclaim vs final diff
// (above); commerce_object_buy_cancel forking the generic
// cancel key (kept for parity, flagged — iOS call-sites
// should reuse the shared cancel entry); raw English
// passthrough for InvalidSale reason and exception
// messages (typed keys below, detail stays data);
// source-string test fragility — the Android regexes miss
// variable/concatenated/raw-string literals and count
// comments, and its positional rule counts any first-arg
// literal; the extractor here is behaviour-tested and its
// limits are stated, not hidden.

import Foundation

enum LocalizationRestoration486 {
    // MARK: PR #223 catalog delta (en source, exact)

    static let commerceEntries: [LocalizationEntry] = [
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_close_preview",
              source: "Close purchase preview"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_contents_loading",
              source: "Contents (loading…)"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_contents_unavailable",
              source: "Contents (unavailable)"),
        .init(domain: .commerce, kind: .plurals,
              key: "commerce_object_buy_contents_count",
              variants: [
                  "one": "Contents (%1$d item)",
                  "other": "Contents (%1$d items)",
              ]),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_loading_contents",
              source: "Loading object contents…"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_no_contained_items",
              source: "No contained items reported for this object."),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_no_extra_items",
              source: "No extra items inside; purchases the object itself."),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_delivery_original",
              source: "Transfers original object in-world"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_delivery_contents",
              source: "Delivers live to \"%1$s\" folder"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_purchased_contents_folder",
              source: "Purchased Contents"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_delivery_received_items",
              source: "Delivers live to Received Items folder"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_cancel",
              source: "Cancel"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_processing",
              source: "Processing…"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_confirm",
              source: "Confirm Buy %1$s"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_purchased",
              source: "Purchased %1$s (%2$s)"),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_insufficient_balance_short",
              source: "Insufficient balance (have L$%1$d, need L$%2$d)."),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_disconnected",
              source: "Not connected to simulator."),
        .init(domain: .commerce, kind: .string,
              key: "commerce_object_buy_failed",
              source: "Purchase failed."),
    ]

    static let updateEntries: [LocalizationEntry] = [
        .init(domain: .shell, kind: .string,
              key: "shell_update_available_title",
              source: "Update available"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_ready_to_install",
              source: "Linkpoint %1$s is ready to install."),
        .init(domain: .shell, kind: .string,
              key: "shell_update_available_body",
              source: "You're on v%1$s. The new build downloads from the project's GitHub releases and installs over this one — your settings are kept."),
        .init(domain: .shell, kind: .string,
              key: "shell_update_now", source: "Update now"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_skip_version",
              source: "Skip this version"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_later", source: "Later"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_downloading_title",
              source: "Downloading update"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_downloading_progress",
              source: "%1$d%% of Linkpoint %2$s"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_downloading_indeterminate",
              source: "Downloading Linkpoint %1$s…"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_please_wait",
              source: "Please wait"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_permission_title",
              source: "Allow Linkpoint to install updates"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_permission_body",
              source: "The update is downloaded, but Android needs your OK before Linkpoint can install it. Open Settings, turn on \"Allow from this source\" for Linkpoint, then come back here and tap Install."),
        .init(domain: .shell, kind: .string,
              key: "shell_update_open_settings",
              source: "Open Settings"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_install", source: "Install"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_failed_title",
              source: "Update failed"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_retry", source: "Retry"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_dismiss", source: "Dismiss"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_check_for_updates",
              source: "Check for updates"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_checking",
              source: "Checking for updates…"),
        .init(domain: .shell, kind: .string,
              key: "shell_update_up_to_date",
              source: "You're on the latest version — v%1$s"),
    ]

    static var entries: [LocalizationEntry] {
        commerceEntries + updateEntries
    }

    /// Catalog parity only on iOS — never presented.
    static let androidOnlyKeys: Set<String> = [
        "shell_update_permission_title",
        "shell_update_permission_body",
        "shell_update_open_settings",
        "shell_update_install",
    ]

    /// InfoScreens landmark-teleport key correction, the
    /// whole InfoScreens delta in the final PR #223 diff.
    static let teleportKeyCorrection =
        (from: "commerce_grid_search_teleport",
         to: "social_info_teleport")

    /// Android-reported guardrail numbers (reference only;
    /// the iOS tree must produce its own).
    static let androidCoverage = (localized: 881, total: 900)
    static let androidRatchetCeiling = 488

    // MARK: Object-buy decisions (keys, never prose)

    struct KeyedMessage: Equatable {
        var key: String
        var isPlural = false
        var count: Int?
        /// Positional argument count the caller must supply.
        var argumentCount = 0
    }

    /// Contents header: count known -> plurals (count is
    /// both selector and %1$d, Android form); error ->
    /// unavailable; otherwise loading. Error never wins
    /// over a known count (Android when-order).
    static func contentsHeader(count: Int?,
                               hasError: Bool) -> KeyedMessage {
        if let count {
            return KeyedMessage(
                key: "commerce_object_buy_contents_count",
                isPlural: true, count: count, argumentCount: 1
            )
        }
        if hasError {
            return KeyedMessage(
                key: "commerce_object_buy_contents_unavailable"
            )
        }
        return KeyedMessage(
            key: "commerce_object_buy_contents_loading"
        )
    }

    /// Delivery summary by sale type: 1 = original,
    /// 3 = contents into named folder (blank name falls
    /// back to the purchased-contents folder key, resolved
    /// by the caller), anything else = Received Items.
    static func deliverySummary(saleType: Int,
                                folderName: String)
        -> KeyedMessage {
        switch saleType {
        case 1:
            return KeyedMessage(
                key: "commerce_object_buy_delivery_original"
            )
        case 3:
            let name = folderName.trimmingCharacters(
                in: .whitespaces
            )
            return KeyedMessage(
                key: name.isEmpty
                    ? "commerce_object_buy_purchased_contents_folder"
                    : "commerce_object_buy_delivery_contents",
                argumentCount: name.isEmpty ? 0 : 1
            )
        default:
            return KeyedMessage(
                key: "commerce_object_buy_delivery_received_items"
            )
        }
    }

    enum BuyFeedback: Equatable {
        case purchased, insufficientBalance
        case disconnected, failed
        /// Server/session detail stays data, never a
        /// localized sentence (Android passthrough defect).
        case invalidSale(detail: String)

        var message: KeyedMessage? {
            switch self {
            case .purchased:
                return KeyedMessage(
                    key: "commerce_object_buy_purchased",
                    argumentCount: 2
                )
            case .insufficientBalance:
                return KeyedMessage(
                    key: "commerce_object_buy_insufficient_balance_short",
                    argumentCount: 2
                )
            case .disconnected:
                return KeyedMessage(
                    key: "commerce_object_buy_disconnected"
                )
            case .failed:
                return KeyedMessage(
                    key: "commerce_object_buy_failed"
                )
            case .invalidSale:
                return nil
            }
        }
    }

    // MARK: Self-update surfaces (keys per state)

    enum UpdateSurface: Equatable {
        case available, downloading(determinate: Bool)
        case failed, settingsRow(checking: Bool, upToDate: Bool)
    }

    /// Ordered keys a surface presents. The Android
    /// install-permission surface has no iOS case at all.
    static func updateKeys(for surface: UpdateSurface)
        -> [String] {
        switch surface {
        case .available:
            return ["shell_update_available_title",
                    "shell_update_ready_to_install",
                    "shell_update_available_body",
                    "shell_update_now",
                    "shell_update_skip_version",
                    "shell_update_later"]
        case .downloading(let determinate):
            return ["shell_update_downloading_title",
                    determinate
                        ? "shell_update_downloading_progress"
                        : "shell_update_downloading_indeterminate",
                    "shell_update_please_wait"]
        case .failed:
            return ["shell_update_failed_title",
                    "shell_update_retry",
                    "shell_update_dismiss"]
        case .settingsRow(let checking, let upToDate):
            if checking { return ["shell_update_checking"] }
            return upToDate
                ? ["shell_update_up_to_date"]
                : ["shell_update_check_for_updates"]
        }
    }

    // MARK: Guardrail expansion (PR #223 test semantics)

    /// Core surfaces that must resolve via localized calls
    /// with zero non-exempt hardcoded Text literals:
    /// Android paths and their iOS analogues.
    static let coreSurfaces: [(android: String, ios: String)] = [
        ("ui/InfoScreens.kt", "InventoryView.swift"),
        ("ui/GridSplashPanel.kt", "GridSplashPanelView.swift"),
        ("ui/ObjectBuySheet.kt", "ShoppingSheetsViews.swift"),
        ("update/UpdateGate.kt", "AppUpdateViews.swift"),
    ]

    /// Whole-tree coverage: PR #223 widened the scan from
    /// viewer/ui to the entire viewer tree. iOS form scans
    /// the whole Linkpoint/ source set the caller passes;
    /// floor and file minimum stay 457A's (0.95 / 55).
    static func wholeTreeCoverage(
        sources: [(name: String, text: String)]
    ) -> LocalizationCatalogPolicy.CoverageResult {
        LocalizationCatalogPolicy.coverage(sources: sources)
    }

    /// Zero-literal core-surface check. A surface passes
    /// only if it contains a localized marker AND no
    /// non-exempt Text("...") literal. Returns violations
    /// as "name: reason" strings; empty = pass.
    static func coreSurfaceViolations(
        sources: [(name: String, text: String)]
    ) -> [String] {
        var out: [String] = []
        for src in sources {
            let localized =
                src.text.contains("String(localized:")
                    || src.text.contains("LocalizedStringKey(")
            if !localized {
                out.append("\(src.name): no localized marker")
            }
            let hardcoded = LocalizationCatalogPolicy
                .textLiterals(in: src.text)
                .filter {
                    LocalizationCatalogPolicy
                        .isNonExemptLiteral($0)
                }
            if !hardcoded.isEmpty {
                out.append(
                    "\(src.name): \(hardcoded.count) hardcoded "
                        + "literals \(Array(hardcoded.prefix(5)))"
                )
            }
        }
        return out
    }

    // MARK: Wrapper / accessibility / snackbar ratchet

    struct WrapperSpec: Equatable {
        var callName: String
        /// Named parameters whose literal counts; the first
        /// positional literal always counts (Android rule,
        /// kept explicit — it can over-count a non-title
        /// first argument, a stated limit).
        var namedParams: Set<String> = []
    }

    /// iOS analogues of ThemedSwitchRow / ThemedRadioRow /
    /// ThemedSectionTitle / ThemedHudChip / contentDescription
    /// / showSnackbar: SwiftUI title-bearing controls,
    /// VoiceOver label/hint, and alert titles.
    static let iosWrapperSpecs: [WrapperSpec] = [
        .init(callName: "Toggle", namedParams: ["isOn"]),
        .init(callName: "Button", namedParams: ["role"]),
        .init(callName: "Label", namedParams: ["systemImage"]),
        .init(callName: "TextField", namedParams: ["text"]),
        .init(callName: "Picker", namedParams: ["selection"]),
        .init(callName: "accessibilityLabel"),
        .init(callName: "accessibilityHint"),
        .init(callName: "navigationTitle"),
        .init(callName: "alert"),
    ]

    struct RatchetResult: Equatable {
        var total: Int
        var breakdown: [String: Int]
        var ceiling: Int
        var passes: Bool { total <= ceiling }
    }

    /// Counts non-exempt literals in wrapper call sites.
    /// Ceiling is caller-supplied from an iOS tree count;
    /// Android's 488 is never borrowed as the iOS gate.
    static func wrapperRatchet(
        sources: [(name: String, text: String)],
        specs: [WrapperSpec] = iosWrapperSpecs,
        ceiling: Int
    ) -> RatchetResult {
        var breakdown: [String: Int] = [:]
        var total = 0
        for spec in specs { breakdown[spec.callName] = 0 }
        for src in sources {
            for spec in specs {
                for argList in extractCallArgs(
                    src.text, callName: spec.callName
                ) {
                    for (index, arg) in splitTopLevelArgs(
                        argList
                    ).enumerated() {
                        guard let raw = literalArgument(
                                  arg, index: index,
                                  namedParams: spec.namedParams
                              ),
                              LocalizationCatalogPolicy
                                  .isNonExemptLiteral(raw)
                        else { continue }
                        total += 1
                        breakdown[spec.callName, default: 0] += 1
                    }
                }
            }
        }
        return RatchetResult(total: total,
                             breakdown: breakdown,
                             ceiling: ceiling)
    }

    /// Literal body if `arg` is a plain string literal in
    /// a counted position: first positional, or a named
    /// parameter in `namedParams` whose value is a literal
    /// title-ish parameter name. Named non-title params
    /// (isOn/text/selection/systemImage/role) never count
    /// — their values are bindings, not copy; they are
    /// listed in specs only to document the call shape.
    static func literalArgument(_ arg: String, index: Int,
                                namedParams: Set<String>)
        -> String? {
        let trimmed = arg.trimmingCharacters(
            in: .whitespaces
        )
        if index == 0, let body = stringLiteralBody(trimmed) {
            return body
        }
        // Named form `title: "..."` / `label: "..."` — also at
        // index 0 (`Label(title:systemImage:)`).
        for name in ["title", "label", "message",
                     "actionLabel", "summary"] {
            let prefix = "\(name):"
            if trimmed.hasPrefix(prefix) {
                let rest = trimmed.dropFirst(prefix.count)
                    .trimmingCharacters(in: .whitespaces)
                return stringLiteralBody(rest)
            }
        }
        return nil
    }

    /// Body of a plain "..." literal (escapes kept raw),
    /// nil for anything else (variables, interpolation-only
    /// expressions still return their raw body and are
    /// judged by isNonExemptLiteral).
    static func stringLiteralBody(_ arg: String) -> String? {
        let chars = Array(arg)
        guard chars.count >= 2, chars.first == "\"",
              chars.last == "\"" else { return nil }
        var i = 1, body = ""
        while i < chars.count - 1 {
            if chars[i] == "\\", i + 1 < chars.count {
                body.append(chars[i])
                body.append(chars[i + 1]); i += 2
            } else if chars[i] == "\"" {
                return nil
            } else {
                body.append(chars[i]); i += 1
            }
        }
        return body
    }

    /// Argument-list text of every `callName(` call,
    /// balanced and string-aware; `func callName(`
    /// declarations are skipped (Android extractCallArgs,
    /// Swift form). Limits: comments and raw strings are
    /// not stripped — a call named in a comment counts,
    /// stated rather than hidden.
    static func extractCallArgs(_ source: String,
                                callName: String) -> [String] {
        let chars = Array(source)
        let needle = Array("\(callName)(")
        var out: [String] = []
        var i = 0
        while i + needle.count <= chars.count {
            let matches = Array(chars[i ..< (i + needle.count)])
                == needle
            let boundary = i == 0
                || !(chars[i - 1].isLetter
                    || chars[i - 1] == "_"
                    || chars[i - 1].isNumber)
            if matches, boundary {
                let prefix = String(
                    chars[max(0, i - 5) ..< i]
                )
                if prefix.hasSuffix("func ") {
                    i += needle.count; continue
                }
                var j = i + needle.count
                var depth = 1, inStr = false, args = ""
                while j < chars.count, depth > 0 {
                    let c = chars[j]
                    if inStr {
                        args.append(c)
                        if c == "\\", j + 1 < chars.count {
                            args.append(chars[j + 1]); j += 2
                            continue
                        }
                        if c == "\"" { inStr = false }
                    } else if c == "\"" {
                        inStr = true; args.append(c)
                    } else if c == "(" {
                        depth += 1; args.append(c)
                    } else if c == ")" {
                        depth -= 1
                        if depth > 0 { args.append(c) }
                    } else {
                        args.append(c)
                    }
                    j += 1
                }
                if depth == 0 { out.append(args) }
                i = j; continue
            }
            i += 1
        }
        return out
    }

    /// Split an argument list on top-level commas,
    /// respecting nested () [] {} and string literals.
    static func splitTopLevelArgs(_ argList: String)
        -> [String] {
        let chars = Array(argList)
        var out: [String] = []
        var depth = 0, inStr = false, current = "", i = 0
        while i < chars.count {
            let c = chars[i]
            if inStr {
                current.append(c)
                if c == "\\", i + 1 < chars.count {
                    current.append(chars[i + 1]); i += 2
                    continue
                }
                if c == "\"" { inStr = false }
            } else if c == "\"" {
                inStr = true; current.append(c)
            } else if c == "(" || c == "[" || c == "{" {
                depth += 1; current.append(c)
            } else if c == ")" || c == "]" || c == "}" {
                depth -= 1; current.append(c)
            } else if c == ",", depth == 0 {
                out.append(current.trimmingCharacters(
                    in: .whitespaces
                ))
                current = ""
            } else {
                current.append(c)
            }
            i += 1
        }
        let tail = current.trimmingCharacters(
            in: .whitespaces
        )
        if !tail.isEmpty { out.append(tail) }
        return out
    }
}
