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
                        Text("Used")
                        Spacer()
                        Text(usedText)
                            .linkpointFont(.body, monospacedDigit: true)
                    }
                    HStack {
                        Text("Free space")
                        Spacer()
                        Text(freeText)
                            .linkpointFont(.body, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                    }
                    if cacheExceedsFreeSpace {
                        Text("Note: Configured cap exceeds current free space — LRU eviction trims caches automatically to keep space safe.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Max Total")
                            Spacer()
                            Text(AssetCacheManager.formatMbBudget(sliderMb))
                                .linkpointFont(.body, monospacedDigit: true)
                        }
                        Slider(
                            value: Binding(
                                get: { cacheSliderPosition(forMb: sliderMb) },
                                set: { sliderMb = cacheSliderMb(forPosition: $0) }
                            ),
                            in: 0 ... 1,
                            onEditingChanged: { editing in
                                if !editing { renderingSettingsStore.setCacheTotalLimitMb(sliderMb) }
                            }
                        )
                        .accessibilityIdentifier("settings_cache_budget_slider")
                        .accessibilityLabel("Maximum total cache size")
                        .accessibilityValue(AssetCacheManager.formatMbBudget(sliderMb))
                        .disabled(!renderingSettingsStore.cacheReady)
                        Text("256 MB to 100 GB. The cache never grows past this cap — least-recently-used entries are evicted first.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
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
                                    Text("Active").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings_cache_preset_\(preset.mb)")
                        .disabled(!renderingSettingsStore.cacheReady)
                    }
                    // Global enable / disable (iOS addition — the
                    // trunk has per-bucket toggles only; the global
                    // switch applies a 0-byte total limit).
                    Toggle("Enable disk cache", isOn: Binding(
                        get: { isEnabled },
                        set: { renderingSettingsStore.setCacheEnabled($0) }
                    ))
                    .disabled(!renderingSettingsStore.cacheReady)
                    Button("Clear All Caches") {
                        confirmClearAll = true
                    }
                    .accessibilityIdentifier("settings_cache_clear_all")
                    .disabled(!renderingSettingsStore.cacheReady)
                    Text("Per-account cache in the iOS Caches directory — never backed up to iCloud, never shared with another account. Cached bytes are asset data only; no password, token, or session key is ever cached.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Cache Budget")
                } footer: {
                    Text("Cache · 5010 — the persistent cache the U-69 streaming sheet pointed at as its §5.3 follow-up. Fetchers still download fresh until they are wired to it; the store is live, the fetch paths are not.")
                }

                Section {
                    // Buckets — the trunk's "Cache Buckets"
                    // panel: one row per bucket with its toggle,
                    // its usage, and its Clear button.
                    ForEach(CacheBucket.allCases, id: \.self) { bucket in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Toggle(bucket.label, isOn: Binding(
                                    get: { renderingSettingsStore.isCacheBucketEnabled(bucket) },
                                    set: { renderingSettingsStore.setCacheBucketEnabled(bucket, enabled: $0) }
                                ))
                                .accessibilityIdentifier("settings_cache_toggle_\(bucket.dirName)")
                                .disabled(!renderingSettingsStore.cacheReady)
                                Button("Clear") {
                                    renderingSettingsStore.clearCacheBucket(bucket)
                                }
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
                    Text("Cache Buckets")
                } footer: {
                    Text("Local sounds, streaming media, textures, meshes & downloads. Disabling a bucket gives its share of the budget to the rest; clearing a bucket deletes its cached bytes immediately.")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .toolbar {
                ToolbarItem(placement: embeddedInNavigationStack ? .confirmationAction : .topBarLeading) {
                    Button("Refresh") { renderingSettingsStore.refreshCacheOverview() }
                        .accessibilityIdentifier("settings_cache_refresh")
                        .disabled(!renderingSettingsStore.cacheReady)
                }
            }
            .alert("Clear all caches?", isPresented: $confirmClearAll) {
                Button("Clear All", role: .destructive) {
                    renderingSettingsStore.clearAllCaches()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes cached local sounds, streaming segments, textures, meshes, animations, and downloads (\(usedText)).")
            }
            .onAppear {
                sliderMb = totalLimitMb
                renderingSettingsStore.refreshCacheOverview()
            }
            .onChange(of: totalLimitMb) { _, newValue in
                sliderMb = newValue
            }
            .linkpointSheetChrome(
                title: "Cache",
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
