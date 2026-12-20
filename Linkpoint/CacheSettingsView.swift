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

/// The cache budget presets (trunk `CACHE_PRESETS_MB`).
let cacheBudgetPresetsMb: [(mb: Int, label: String)] = [
    (512, "512 MB"),
    (2048, "2 GB"),
    (10240, "10 GB"),
    (25600, "25 GB"),
    (51200, "50 GB"),
    (102400, "100 GB"),
]

/// Cache clear operation status shown in the cache sheet
/// (session 1635, Android 18e78ee0 cache-operation status
/// i18n). Only running/success land: iOS clear calls report
/// no failure signal, and move/purge/grid-remove have no
/// iOS surface (no external storage, D75.3) — those Android
/// labels stay queued, no fake callers.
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

    public static let english = CacheOperationStatusLabels(
        clearAllRunning: "Clearing all grid caches...",
        clearAllSuccess: "Cleared all grid caches.",
        clearRunning: "Clearing %1$@ cache...",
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
                .operationClearSuccess.localized(in: locale)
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
            || trimmed.hasPrefix("settings_cache_operation_")
        {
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
                    ForEach(cacheBudgetPresetsMb, id: \.mb) { preset in
                        Button {
                            sliderMb = preset.mb
                            renderingSettingsStore.setCacheTotalLimitMb(preset.mb)
                        } label: {
                            HStack {
                                Text(preset.label)
                                Spacer()
                                if sliderMb == preset.mb {
                                    Text(L10n.Shell.Common.active.key).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings_cache_preset_\(preset.mb)")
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
                        .cacheOperationStatus
                    {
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
            var line = "\(AssetCacheManager.formatBytes(stats.bytesUsed)) / "
            line += stats.enabled ? AssetCacheManager.formatBytes(stats.limitBytes) : "Disabled"
            if stats.entryCount > 0 {
                line += " · \(stats.entryCount) items"
            }
            if stats.hits + stats.misses > 0 {
                line += " · \(stats.hits) hits / \(stats.misses) misses"
            }
            return line
        }
    }
#endif
