// Linkpoint for iOS — Cache settings section (mirror cycle 75).
//
// SwiftUI translation of the trunk's `CacheSettingsSection`
// (Linkpoint-Android remote main 5de41303,
// app/.../ui/CacheSettingsSection.kt, blob
// 0c2370d55a29970a13cc76b34faa2b68a9b58918): the "Storage,
// Caches (Up to 100 GB) & Credentials" section — minus the
// credentials panel (D75.4: saved passwords are a later,
// Keychain-backed chunk, not this one) and minus the
// external-storage toggle (D75.3: iOS has no external storage
// location; the Caches directory is the only location).
//
// iOS PARAMETERS (translation, never a copy of Compose,
// never macOS code):
// - There is no unified Settings screen in the iOS shell yet,
//   so this section lives as its own sheet from the connected
//   view — the same sheet-per-section pattern as Camera /
//   Text Mode / LOD / Voice moderation / Language / Shadow
//   Detail. A unified Settings screen is the follow-up that
//   hosts this section under its heading.
// - Touch input, single-window phone/tablet form factor, safe
//   areas: sliders are full-width with large tap targets and
//   Dynamic Type text; the sheet dismisses by swipe-down,
//   which discards nothing — every change is saved
//   immediately, so there is no draft to lose.
// - The budget slider is the trunk's curve (2.2) with the
//   trunk's snap (64 MB steps below 4 GB, 512 MB steps at or
//   above 4 GB, 102,400 MB exact top) and the trunk's presets
//   (512 MB / 2 GB / 10 GB / 25 GB / 50 GB / 100 GB).
// - Clear All asks first (native .alert), like the Android
//   confirm dialog; Clear per bucket does not ask (the trunk
//   clears a single bucket immediately).
// - Test tags are the trunk's `testTag` strings, carried as
//   SwiftUI accessibility identifiers so UI tests address the
//   same names on both shells.
//
// Test vectors: docs/STREAMING-CACHE-IOS.md §Test vectors —
// `vectors.py` (R1 slider goldens, R3 view fragments).

import Foundation
#if canImport(SwiftUI) && canImport(linkpoint_base)
    import SwiftUI
#endif

/// The budget slider curve (trunk `SLIDER_CURVE` 2.2): the
/// slider position is the 2.2nd root of the normalised budget,
/// so small budgets get most of the slider's travel.
let cacheSliderCurve: Double = 2.2

/// Budget (MiB) → slider position 0...1 (trunk
/// `mbToSliderPosition`).
func cacheSliderPosition(forMb mb: Int) -> Double {
    let minMb = Double(AssetCacheManager.minTotalCacheMb)
    let maxMb = Double(AssetCacheManager.maxTotalCacheMb)
    let norm = Swift.min(Swift.max((Double(mb) - minMb) / (maxMb - minMb), 0), 1)
    return pow(norm, 1.0 / cacheSliderCurve)
}

/// Slider position 0...1 → budget (MiB) (trunk
/// `sliderPositionToMb`): curve back, then snap to 64 MB steps
/// below 4 GB and 512 MB steps at or above 4 GB, clamped to
/// 256–102,400 MiB.
func cacheSliderMb(forPosition pos: Double) -> Int {
    let minMb = Double(AssetCacheManager.minTotalCacheMb)
    let maxMb = Double(AssetCacheManager.maxTotalCacheMb)
    let curved = pow(Swift.min(Swift.max(pos, 0), 1), cacheSliderCurve)
    let raw = minMb + curved * (maxMb - minMb)
    let step: Double = raw < 4096 ? 64 : 512
    let snapped = Int((raw / step).rounded(.toNearestOrAwayFromZero)) * Int(step)
    return Swift.min(Swift.max(snapped,
                               AssetCacheManager.minTotalCacheMb),
                     AssetCacheManager.maxTotalCacheMb)
}

/// The cache budget presets in MiB (trunk
/// `CACHE_PRESETS_MB`); chip labels derive through
/// `CacheBucketAndSizeLabels.presetLabel(mb:)` so the unit
/// localizes (session 1649, Android cac708a5).
let cacheBudgetPresetsMb: [Int] = [512, 2048, 10240, 25600, 51200, 102400]

/// Cache clear operation status shown in the cache sheet
/// (session 1635, Android 18e78ee0 cache-operation status
/// i18n). Only clear running/success have a live status
/// case: iOS clear calls report no failure signal, and
/// move/purge/grid-remove have no iOS surface yet (no
/// external storage, D75.3). Their labels land in
/// CacheOperationStatusLabels (mirror cycle 835, Android
/// 744f3da9 ellipsis/plural) as policy only — no fake
/// status cases or callers.
public enum CacheOperationStatus: Equatable, Sendable {
    case clearingAll
    case clearedAll
    case clearingBucket(String)
    case clearedBucket(String)
}

/// Localized cache-operation status labels mirroring
/// Android settings_cache_operation_* x11, adapted to the
/// dotted catalog convention as shell.cache.operation_*.
public struct CacheOperationStatusLabels: Equatable, Sendable {
    public var clearAllRunning: String
    public var clearAllSuccess: String
    /// Template containing one %1$@ for the bucket label.
    public var clearRunning: String
    /// Template containing one %1$@ for the bucket label.
    public var clearSuccess: String
    // Mirror cycle 835 (Android 744f3da9, c817 stage):
    // move/purge/remove running labels + purged plural.
    // Defaulted so existing constructions are unchanged;
    // no iOS move/purge/remove surface yet (see above).
    public var moveRunningExternal: String =
        "Moving cache to external storage\u{2026}"
    public var moveRunningInternal: String =
        "Moving cache to internal storage\u{2026}"
    public var purgeRunning: String =
        "Purging older cached assets\u{2026}"
    /// Template containing one %1$@ for the grid label.
    public var removeRunning: String = "Removing %1$@\u{2026}"
    /// Plural template containing %1$lld and %2$@ (reason);
    /// English singular/plural render directly when no
    /// locale is set, catalog variations otherwise.
    public var purged: String =
        "Purged %1$lld older cached files (%2$@)."
    public var localeIdentifier: String?

    public static let english = CacheOperationStatusLabels(
        clearAllRunning: "Clearing all grid caches…",
        clearAllSuccess: "Cleared all grid caches.",
        clearRunning: "Clearing %1$@ cache…",
        clearSuccess: "Cleared %1$@ cache."
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> CacheOperationStatusLabels {
        CacheOperationStatusLabels(
            clearAllRunning: L10n.Shell.Cache
                .operationClearAllRunning.localized(in: locale),
            clearAllSuccess: L10n.Shell.Cache
                .operationClearAllSuccess.localized(in: locale),
            clearRunning: L10n.Shell.Cache
                .operationClearRunning.localized(in: locale),
            clearSuccess: L10n.Shell.Cache
                .operationClearSuccess.localized(in: locale),
            moveRunningExternal: L10n.Shell.Cache
                .operationMoveRunningExternal
                .localized(in: locale),
            moveRunningInternal: L10n.Shell.Cache
                .operationMoveRunningInternal
                .localized(in: locale),
            purgeRunning: L10n.Shell.Cache
                .operationPurgeRunning.localized(in: locale),
            removeRunning: L10n.Shell.Cache
                .operationRemoveRunning.localized(in: locale),
            purged: L10n.Shell.Cache
                .operationPurged.localized(in: locale),
            localeIdentifier: locale.identifier
        )
    }

    public func text(for status: CacheOperationStatus) -> String {
        switch status {
        case .clearingAll:
            return Self.plain(
                clearAllRunning,
                fallback: Self.english.clearAllRunning
            )
        case .clearedAll:
            return Self.plain(
                clearAllSuccess,
                fallback: Self.english.clearAllSuccess
            )
        case .clearingBucket(let bucket):
            return Self.interpolate(
                Self.plain(
                    clearRunning,
                    fallback: Self.english.clearRunning
                ),
                bucket
            )
        case .clearedBucket(let bucket):
            return Self.interpolate(
                Self.plain(
                    clearSuccess,
                    fallback: Self.english.clearSuccess
                ),
                bucket
            )
        }
    }

    /// Move-running label (policy only, no iOS surface).
    public func moveRunningText(external: Bool) -> String {
        external
            ? Self.plain(
                moveRunningExternal,
                fallback: Self.english.moveRunningExternal
            )
            : Self.plain(
                moveRunningInternal,
                fallback: Self.english.moveRunningInternal
            )
    }

    public var purgeRunningText: String {
        Self.plain(
            purgeRunning, fallback: Self.english.purgeRunning
        )
    }

    /// Remove-running label for a grid/bucket name; a
    /// blank name degrades to the English template with
    /// no dangling gap (Android interpolates raw).
    public func removeRunningText(name: String) -> String {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let template = Self.plain(
            removeRunning, fallback: Self.english.removeRunning
        )
        guard template.contains("%1$@")
            || template.contains("%@")
        else {
            return Self.interpolate(
                Self.english.removeRunning, "item"
            )
        }
        if trimmed.isEmpty {
            return Self.interpolate(
                Self.english.removeRunning, "item"
            )
        }
        return Self.interpolate(template, trimmed)
    }

    /// Purged-count label (Android 744f3da9 CLDR plural,
    /// quantity = files removed, %2$@ = reason). Negative
    /// counts clamp to zero (Android interpolates raw;
    /// not copied). Catalog plural variations select the
    /// category when a locale is set; blank/raw-key or
    /// malformed resolutions degrade to English.
    public func purgedText(count: Int, reason: String) -> String {
        let quantity = max(0, count)
        let trimmedReason = reason.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if let localeIdentifier {
            let resolved = AppLocalization.plural(
                L10n.Shell.Cache.operationPurged.rawValue,
                count: quantity,
                locale: Locale(identifier: localeIdentifier),
                stringArguments: [trimmedReason]
            )
            let trimmed = resolved.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !trimmed.isEmpty,
               trimmed != L10n.Shell.Cache.operationPurged.rawValue,
               !resolved.contains("%") {
                return resolved
            }
        }
        let noun = quantity == 1 ? "file" : "files"
        if trimmedReason.isEmpty {
            return "Purged \(quantity) older cached \(noun)."
        }
        return "Purged \(quantity) older cached \(noun) "
            + "(\(trimmedReason))."
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.cache.")
            || trimmed.hasPrefix("settings_cache_operation_") {
            return fallback
        }
        return value
    }

    private static func interpolate(
        _ template: String,
        _ arg: String
    ) -> String {
        for token in ["%1$@", "%@"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: arg
                )
            }
        }
        return template
    }
}

/// Cache bucket stats + size-preset labels (session 1649,
/// Android `cac708a5` cache telemetry/bucket/size i18n,
/// wireable subset): bucket disabled/items/hits-misses
/// fragments and GB/MB size templates, 5 keys x11 locales
/// verbatim Android `settings_cache_bucket_*` /
/// `settings_cache_size_*`. The background-telemetry
/// fragments and GB/MB unit toggle from the same Android
/// commit have no iOS surface (no bg telemetry line, no
/// unit toggle) and stay queued — no fake callers.
///
/// Fragments keep their leading " · " separator verbatim;
/// assembly preserves the existing conditional fragments.
/// Blank/raw-key or malformed-template catalog values
/// degrade to the English template.
public struct CacheBucketAndSizeLabels: Equatable, Sendable {
    /// Fragment template containing one %1$lld
    /// (Android settings_cache_bg_queued).
    public var bgQueued: String = " \u{00B7} %1$lld queued"
    public var bucketDisabled: String
    /// Fragment template containing one %1$lld.
    public var bucketItems: String
    /// Fragment template containing %1$lld and %2$lld.
    public var bucketHitsMisses: String
    /// Template containing one %1$lld.
    public var sizeGb: String
    /// Template containing one %1$lld.
    public var sizeMb: String
    /// Locale the bucket fragments resolve plurals in
    /// (Android 60d6af71: bucket items / hits-misses are
    /// CLDR plurals). Nil for the English labels, which
    /// render the English singular/plural forms directly.
    public var localeIdentifier: String?

    public static let english = CacheBucketAndSizeLabels(
        bucketDisabled: "Disabled",
        bucketItems: " · %1$lld items",
        bucketHitsMisses: " · %1$lld hits / %2$lld misses",
        sizeGb: "%1$lld GB",
        sizeMb: "%1$lld MB"
    )

    public static func localized(
        in locale: Locale
    ) -> CacheBucketAndSizeLabels {
        CacheBucketAndSizeLabels(
            bgQueued: L10n.Shell.Cache
                .bgQueued.localized(in: locale),
            bucketDisabled: L10n.Shell.Cache
                .bucketDisabled.localized(in: locale),
            bucketItems: L10n.Shell.Cache
                .bucketItems.localized(in: locale),
            bucketHitsMisses: L10n.Shell.Cache
                .bucketHitsMisses.localized(in: locale),
            sizeGb: L10n.Shell.Cache
                .sizeGb.localized(in: locale),
            sizeMb: L10n.Shell.Cache
                .sizeMb.localized(in: locale),
            localeIdentifier: locale.identifier
        )
    }

    /// Preset chip label: whole-GiB presets use the GB
    /// template, the rest MB — reproducing the exact English
    /// labels (512 MB, 2 GB, 10 GB, 25 GB, 50 GB, 100 GB).
    public func presetLabel(mb: Int) -> String {
        if mb >= 1024, mb % 1024 == 0 {
            return Self.interpolate(
                Self.template(sizeGb, fallback: Self.english.sizeGb),
                mb / 1024
            )
        }
        return Self.interpolate(
            Self.template(sizeMb, fallback: Self.english.sizeMb),
            mb
        )
    }

    public var disabledText: String {
        Self.plain(bucketDisabled, fallback: Self.english.bucketDisabled)
    }

    /// Background-write queue fragment (Android
    /// 60d6af71 settings_cache_bg_queued, the last of the
    /// three cache plurals; no iOS bg-telemetry line yet,
    /// so no live caller — policy only, no fake surface).
    /// English one/other are identical on Android
    /// (" \u{00B7} %1$d queued"), mirrored verbatim.
    public func bgQueuedFragment(count: Int) -> String {
        if let localeIdentifier {
            let resolved = AppLocalization.plural(
                L10n.Shell.Cache.bgQueued.rawValue,
                count: count,
                locale: Locale(identifier: localeIdentifier)
            )
            if Self.isUsablePlural(
                resolved, key: L10n.Shell.Cache.bgQueued.rawValue
            ) {
                return resolved
            }
            return Self.interpolate(Self.english.bgQueued, count)
        }
        let template = Self.template(
            bgQueued, fallback: Self.english.bgQueued
        )
        return Self.interpolate(template, count)
    }

    public func itemsFragment(count: Int) -> String {
        if let localeIdentifier {
            let resolved = AppLocalization.plural(
                L10n.Shell.Cache.bucketItems.rawValue,
                count: count,
                locale: Locale(identifier: localeIdentifier)
            )
            if Self.isUsablePlural(
                resolved, key: L10n.Shell.Cache.bucketItems.rawValue
            ) {
                return resolved
            }
            return Self.englishItemsFragment(count: count)
        }
        let template = Self.template(
            bucketItems, fallback: Self.english.bucketItems
        )
        if template == Self.english.bucketItems {
            return Self.englishItemsFragment(count: count)
        }
        return Self.interpolate(template, count)
    }

    /// Hits/misses are Int64 in the bucket stats — taking
    /// Int here broke the device/macOS compile
    /// (CacheSettingsView:576, CI on f908743c) while the
    /// simulator target stayed green.
    public func hitsMissesFragment(
        hits: Int64, misses: Int64
    ) -> String {
        if let localeIdentifier {
            // Plural quantity clamps like Android's
            // coerceIn(0, Int.MAX_VALUE); misses rides as
            // the positional second argument.
            let quantity = Int(min(max(hits, 0), Int64(Int.max)))
            let resolved = AppLocalization.plural(
                L10n.Shell.Cache.bucketHitsMisses.rawValue,
                count: quantity,
                locale: Locale(identifier: localeIdentifier),
                additionalArguments: [misses]
            )
            if Self.isUsablePlural(
                resolved,
                key: L10n.Shell.Cache.bucketHitsMisses.rawValue
            ) {
                return resolved
            }
            return Self.englishHitsMissesFragment(
                hits: hits, misses: misses
            )
        }
        let template = Self.template(
            bucketHitsMisses,
            fallback: Self.english.bucketHitsMisses,
            secondArg: true
        )
        if template == Self.english.bucketHitsMisses {
            return Self.englishHitsMissesFragment(
                hits: hits, misses: misses
            )
        }
        return Self.interpolate64(template, hits, misses)
    }

    private static func englishItemsFragment(count: Int) -> String {
        count == 1 ? " \u{00B7} 1 item" : " \u{00B7} \(count) items"
    }

    private static func englishHitsMissesFragment(
        hits: Int64, misses: Int64
    ) -> String {
        hits == 1
            ? " \u{00B7} 1 hit / \(misses) misses"
            : " \u{00B7} \(hits) hits / \(misses) misses"
    }

    private static func isUsablePlural(
        _ resolved: String, key: String
    ) -> Bool {
        let trimmed = resolved.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return !trimmed.isEmpty
            && trimmed != key
            && !resolved.contains("%")
    }

    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.cache.")
            || trimmed.hasPrefix("settings_cache_")
            || trimmed.contains("%") {
            return fallback
        }
        return value
    }

    /// A usable template carries exactly the expected
    /// numeric tokens and no stray specifier.
    private static func template(
        _ value: String,
        fallback: String,
        secondArg: Bool = false
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("shell.cache."),
              !trimmed.hasPrefix("settings_cache_")
        else { return fallback }
        let first = ["%1$lld", "%1$d", "%lld"]
            .filter { value.contains($0) }
        guard first.count == 1 else { return fallback }
        var rest = value.replacingOccurrences(
            of: first[0], with: ""
        )
        if secondArg {
            let second = ["%2$lld", "%2$d"]
                .filter { rest.contains($0) }
            guard second.count == 1 else { return fallback }
            rest = rest.replacingOccurrences(
                of: second[0], with: ""
            )
        }
        guard !rest.contains("%") else { return fallback }
        return value
    }

    private static func interpolate(
        _ template: String,
        _ arg: Int,
        _ second: Int? = nil
    ) -> String {
        var out = template
        for token in ["%1$lld", "%1$d", "%lld"] {
            if let range = out.range(of: token) {
                out.replaceSubrange(range, with: String(arg))
                break
            }
        }
        if let second {
            for token in ["%2$lld", "%2$d"] {
                if let range = out.range(of: token) {
                    out.replaceSubrange(range, with: String(second))
                    break
                }
            }
        }
        return out
    }

    private static func interpolate64(
        _ template: String,
        _ arg: Int64,
        _ second: Int64
    ) -> String {
        var out = template
        for token in ["%1$lld", "%1$d", "%lld"] {
            if let range = out.range(of: token) {
                out.replaceSubrange(range, with: String(arg))
                break
            }
        }
        for token in ["%2$lld", "%2$d"] {
            if let range = out.range(of: token) {
                out.replaceSubrange(range, with: String(second))
                break
            }
        }
        return out
    }
}

#if canImport(SwiftUI) && canImport(linkpoint_base)
    /// Settings → Cache section. Edits the bridge's cache
    /// preferences live: every change is clamped, persisted under
    /// the logged-in account, and applied to the cache manager
    /// immediately — no relog, no rebuild. Before login the sheet
    /// shows the defaults with the controls disabled: the cache
    /// root is per-account, so there is nothing to manage until
    /// an account is bound (D75.1).
    struct CacheSettingsView: View {
        var embeddedInNavigationStack: Bool = false
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(\.locale) private var locale
        @State private var sliderMb: Int = CachePreferences.defaultTotalLimitMb
        @State private var confirmClearAll = false

        private var overview: CacheOverview? { renderingSettingsStore.cacheOverview }
        private var totalLimitMb: Int { renderingSettingsStore.cachePreferences.totalLimitMb }
        private var isEnabled: Bool { renderingSettingsStore.cachePreferences.isEnabled }

        var body: some View {
            Form {
                Section {
                    // Budget — used / limit + free space, the
                    // trunk's "Cache Budget & Location" panel
                    // minus the location half (D75.3).
                    HStack {
                        Text(L10n.Shell.Cache.used.key)
                        Spacer()
                        Text(usedText)
                            .linkpointFont(.body, monospacedDigit: true)
                    }
                    HStack {
                        Text(L10n.Shell.Cache.freeSpace.key)
                        Spacer()
                        Text(freeText)
                            .linkpointFont(.body, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                    }
                    if cacheExceedsFreeSpace {
                        Text(L10n.Shell.Cache.noteConfiguredCapExceedsCurrent.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    AccessibleLabeledSlider(
                        label: L10n.Shell.Cache.maxTotal.localized(in: locale),
                        value: Binding(
                            get: { cacheSliderPosition(forMb: sliderMb) },
                            set: { sliderMb = cacheSliderMb(forPosition: $0) }
                        ),
                        range: 0 ... 1,
                        summary: L10n.Shell.Cache.v256MbTo100Gb.localized(in: locale),
                        enabled: renderingSettingsStore.cacheReady,
                        accessibilityLabelOverride: "Maximum total cache size",
                        accessibilityIdentifier: "settings_cache_budget_slider",
                        onEditingChanged: { editing in
                            if !editing { renderingSettingsStore.setCacheTotalLimitMb(sliderMb) }
                        },
                        formatValue: { _ in AssetCacheManager.formatMbBudget(sliderMb) }
                    )
                    // Presets — the trunk's FlowRow of chips, as
                    // full-width rows of buttons (touch targets).
                    ForEach(cacheBudgetPresetsMb, id: \.self) { presetMb in
                        Button {
                            sliderMb = presetMb
                            renderingSettingsStore.setCacheTotalLimitMb(presetMb)
                        } label: {
                            HStack {
                                Text(
                                    CacheBucketAndSizeLabels
                                        .localized(in: locale)
                                        .presetLabel(mb: presetMb)
                                )
                                Spacer()
                                if sliderMb == presetMb {
                                    Text(L10n.Shell.Common.active.key).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings_cache_preset_\(presetMb)")
                        .disabled(!renderingSettingsStore.cacheReady)
                    }
                    // Global enable / disable (iOS addition — the
                    // trunk has per-bucket toggles only; the global
                    // switch applies a 0-byte total limit).
                    AccessibleSwitchRow(
                        title: L10n.Shell.Cache.enableDiskCache.localized(in: locale),
                        isOn: Binding(
                            get: { isEnabled },
                            set: { renderingSettingsStore.setCacheEnabled($0) }
                        ),
                        enabled: renderingSettingsStore.cacheReady
                    )
                    Button(L10n.Shell.Cache.clearAllCaches.key) {
                        confirmClearAll = true
                    }
                    .accessibilityIdentifier("settings_cache_clear_all")
                    .disabled(!renderingSettingsStore.cacheReady)
                    Text(L10n.Shell.Cache.perAccountCacheInThe.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if let status = renderingSettingsStore
                        .cacheOperationStatus {
                        Text(
                            CacheOperationStatusLabels
                                .localized(in: locale)
                                .text(for: status)
                        )
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "settings_cache_operation_status"
                        )
                    }
                } header: {
                    Text(L10n.Shell.Cache.cacheBudget.key)
                } footer: {
                    Text(L10n.Shell.Cache.cache5010ThePersistentCache.key)
                }

                Section {
                    // Buckets — the trunk's "Cache Buckets"
                    // panel: one row per bucket with its toggle,
                    // its usage, and its Clear button.
                    ForEach(CacheBucket.allCases, id: \.self) { bucket in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                AccessibleInlineToggle(
                                    title: bucket.label,
                                    isOn: Binding(
                                        get: { renderingSettingsStore.isCacheBucketEnabled(bucket) },
                                        set: { renderingSettingsStore.setCacheBucketEnabled(bucket, enabled: $0) }
                                    ),
                                    accessibilityLabel: bucket.label,
                                    enabled: renderingSettingsStore.cacheReady,
                                    accessibilityIdentifier: "settings_cache_toggle_\(bucket.dirName)"
                                )
                                Button(L10n.Common.clear.key) {
                                    renderingSettingsStore.clearCacheBucket(bucket)
                                }
                                .linkpointEntityActionLabel(
                                    action: L10n.Common.clear.localized(in: locale),
                                    entity: bucket.label,
                                    fallbackEntity: "cache"
                                )
                                .accessibilityIdentifier("settings_cache_clear_\(bucket.dirName)")
                                .disabled(!renderingSettingsStore.cacheReady)
                            }
                            Text(bucket.description)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                            Text(bucketStatsLine(bucket))
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text(L10n.Shell.Cache.cacheBuckets.key)
                } footer: {
                    Text(L10n.Shell.Cache.localSoundsStreamingMediaTextures.key)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .toolbar {
                ToolbarItem(placement: embeddedInNavigationStack ? .confirmationAction : .topBarLeading) {
                    Button(L10n.Shell.Common.refresh.key) { renderingSettingsStore.refreshCacheOverview() }
                        .accessibilityIdentifier("settings_cache_refresh")
                        .disabled(!renderingSettingsStore.cacheReady)
                }
            }
            .alert(L10n.Shell.Ui.clearAllCaches.key, isPresented: $confirmClearAll) {
                Button(L10n.Settings.clearAll.key, role: .destructive) {
                    renderingSettingsStore.clearAllCaches()
                }
                Button(L10n.Common.cancel.key, role: .cancel) {}
            } message: {
                Text(AppLocalization.string("cache.clear_confirmation_detail", locale: locale, placeholders: ["size": usedText]))
            }
            .onAppear {
                sliderMb = totalLimitMb
                renderingSettingsStore.refreshCacheOverview()
            }
            .onChange(of: totalLimitMb) { _, newValue in
                sliderMb = newValue
            }
            .linkpointSheetChrome(
                title: L10n.Screen.cache,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
        }

        private var usedText: String {
            guard let overview else { return "—" }
            return "\(AssetCacheManager.formatBytes(overview.totalBytesUsed)) used of \(AssetCacheManager.formatMbBudget(totalLimitMb))"
        }

        private var freeText: String {
            guard let overview else { return "—" }
            return AssetCacheManager.formatBytes(overview.freeDiskBytes)
        }

        private var cacheExceedsFreeSpace: Bool {
            guard let overview else { return false }
            let limitBytes = Int64(totalLimitMb) * AssetCacheManager.bytesPerMib
            return overview.freeDiskBytes >= 1 && overview.freeDiskBytes < limitBytes
        }

        private func bucketStats(for bucket: CacheBucket) -> BucketStats? {
            overview?.buckets.first { $0.bucket == bucket }
        }

        private func bucketStatsLine(_ bucket: CacheBucket) -> String {
            guard let stats = bucketStats(for: bucket) else { return "—" }
            let labels = CacheBucketAndSizeLabels.localized(in: locale)
            var line = "\(AssetCacheManager.formatBytes(stats.bytesUsed)) / "
            line += stats.enabled
                ? AssetCacheManager.formatBytes(stats.limitBytes)
                : labels.disabledText
            if stats.entryCount > 0 {
                line += labels.itemsFragment(count: stats.entryCount)
            }
            if stats.hits + stats.misses > 0 {
                line += labels.hitsMissesFragment(
                    hits: stats.hits, misses: stats.misses
                )
            }
            return line
        }
    }
#endif

/// Android 8477cc33: cache switch-root confirmation
/// target (`settings_cache_switch_root_target_*`).
/// iOS has no external storage (D75.3) and no
/// switch-root confirmation yet, so this is the seam
/// that dialog binds if a root choice ever lands;
/// English degradation, English byte-identical.
enum CacheSwitchRootTargetLabels {
    static func target(
        external: Bool, template: String
    ) -> String {
        let key = external
            ? "settings_cache_switch_root_target_external"
            : "settings_cache_switch_root_target_internal"
        let trimmed = template.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key else {
            return external
                ? "app-private external storage"
                : "internal app cache"
        }
        return trimmed
    }

    static func target(
        external: Bool, locale: Locale
    ) -> String {
        target(
            external: external,
            template: (external
                ? L10n.Shell.Cache.switchRootTargetExternal
                : L10n.Shell.Cache.switchRootTargetInternal)
                .localized(in: locale)
        )
    }
}
