// Linkpoint for iOS — device-tier store-cap policy.
//
// Session 1493, bounded-stores remainder from Android 5726655a
// ("Bound app-private stores and register them in
// AssetCacheManager"): DeviceTier propagation to the three
// bounded stores already on iOS — chat logs (c732), outfit
// lookbook (c733), bug reports (s1492). Session 1495
// registered the three stores as AssetCacheManager
// external contributors. Session 1496 landed the
// MobileMaterialCompiler cache half (FilamatCacheStore,
// filamat cap 16 MiB default / 6 MiB constrained) and
// registered it as the priority-2 contributor; iOS still
// has no material compiler writing into it. Session
// 1494 wired the host
// launch call-site: `LinkpointApp` applies the current tier
// to the store owners at launch (see the owner overload of
// `applyCurrentDeviceTier` below).
//
// Android classification (core DeviceTier.kt, classifyDeviceTier)
// is a hardware probe: constrained wins on low-RAM flag,
// total RAM <= 4 GiB, memory class <= 192 MiB, heap cap
// <= 256 MiB, GLES <= 2, or a weak/software GPU token; high-end
// on RAM >= 8 GiB or Media Performance Class >= 33; a probed
// GLES device without Vulkan is constrained; unknown metrics
// classify standard. Only total RAM translates honestly to
// iOS (ProcessInfo.physicalMemory): iOS exposes no low-RAM
// flag, memory class, heap cap, GLES version, Vulkan support,
// or media performance class, and inventing proxies for them
// would misclassify real devices. Thermal state and Low Power
// Mode are runtime power signals, not hardware tier — Android
// handles those separately (isPowerConstrained) — and they
// must not shrink disk caps here: lowering a store cap deletes
// data irreversibly, so a transient thermal spike must never
// trigger it. They are carried as `isPowerConstrained` for
// callers that throttle work, and deliberately do not change
// the tier or the caps.
//
// Store caps are Android DeviceTierDefaults verbatim. Standard
// and high-end share the default caps on Android (its test
// asserts this); constrained tightens every store. Caps are
// consulted at apply time only and never persisted, matching
// Android's never-write-tier-defaults rule.

import Foundation

/// Coarse hardware capability tier (Android `DeviceTier`).
enum DeviceTier: Equatable, Sendable {
    /// <= 4 GiB physical memory (Android constrained RAM rule).
    case constrained
    /// Mid-range, and the unknown-metrics fallback.
    case standard
    /// >= 8 GiB physical memory (Android high-end RAM rule).
    case highEnd
}

/// App-private store ceilings for one tier (the bounded-store
/// slice of Android `DeviceTierDefaults`).
struct DeviceTierStoreCaps: Equatable, Sendable {
    /// Per-account chat transcript ceiling.
    let chatLogMaxBytes: Int64
    /// Chat transcript ceiling across every account.
    let chatLogGlobalMaxBytes: Int64
    /// Outfit lookbook thumbnail ceiling across accounts.
    let outfitLookbookMaxBytes: Int64
    /// Outfit lookbook thumbnail file cap per account.
    let outfitLookbookMaxFilesPerAccount: Int
    /// Bug-reports directory ceiling.
    let bugReportsMaxBytes: Int64
    /// On-device `.filamat` cache ceiling (Android
    /// `filamatCacheMaxBytes`, s1496).
    let filamatCacheMaxBytes: Int64

    private static let mib: Int64 = 1024 * 1024

    /// Android constrained caps: chat 1/4 MiB, lookbook
    /// 4 MiB / 64 files, bug reports 4 MiB, filamat
    /// cache 6 MiB.
    static let constrained = DeviceTierStoreCaps(
        chatLogMaxBytes: 1 * mib,
        chatLogGlobalMaxBytes: 4 * mib,
        outfitLookbookMaxBytes: 4 * mib,
        outfitLookbookMaxFilesPerAccount: 64,
        bugReportsMaxBytes: 4 * mib,
        filamatCacheMaxBytes: 6 * mib
    )

    /// Android default caps, shared by standard and high-end:
    /// chat 4/16 MiB, lookbook 16 MiB / 128 files, bug
    /// reports 20 MiB, filamat cache 16 MiB.
    static let standard = DeviceTierStoreCaps(
        chatLogMaxBytes: 4 * mib,
        chatLogGlobalMaxBytes: 16 * mib,
        outfitLookbookMaxBytes: 16 * mib,
        outfitLookbookMaxFilesPerAccount: 128,
        bugReportsMaxBytes: 20 * mib,
        filamatCacheMaxBytes: 16 * mib
    )

    static func forTier(_ tier: DeviceTier) -> DeviceTierStoreCaps {
        switch tier {
        case .constrained:
            return .constrained
        case .standard, .highEnd:
            return .standard
        }
    }
}

/// Snapshot of the iOS signals this policy reads. Injectable
/// so classification is testable without a device.
struct DeviceTierInputs: Equatable, Sendable {
    /// Total device RAM (`ProcessInfo.physicalMemory`);
    /// zero means unknown and classifies standard, matching
    /// Android's positive-only constrained guards.
    var physicalMemoryBytes: UInt64
    /// Low Power Mode at snapshot time. Power signal only;
    /// never changes the tier or the caps (see header).
    var isLowPowerModeEnabled: Bool
    /// Thermal state at snapshot time, as a severity rank
    /// (0 nominal, 1 fair, 2 serious, 3 critical) so the
    /// snapshot stays a plain value. Power signal only.
    var thermalSeverity: Int

    init(
        physicalMemoryBytes: UInt64,
        isLowPowerModeEnabled: Bool = false,
        thermalSeverity: Int = 0
    ) {
        self.physicalMemoryBytes = physicalMemoryBytes
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.thermalSeverity = thermalSeverity
    }

    /// The live device snapshot.
    static func current(
        processInfo: ProcessInfo = .processInfo
    ) -> DeviceTierInputs {
        let severity: Int
        switch processInfo.thermalState {
        case .nominal:
            severity = 0
        case .fair:
            severity = 1
        case .serious:
            severity = 2
        case .critical:
            severity = 3
        @unknown default:
            severity = 1
        }
        return DeviceTierInputs(
            physicalMemoryBytes: processInfo.physicalMemory,
            isLowPowerModeEnabled: processInfo.isLowPowerModeEnabled,
            thermalSeverity: severity
        )
    }

    /// Runtime power pressure (Low Power Mode, or serious /
    /// critical thermal state). For throttling work only;
    /// it never lowers store caps.
    var isPowerConstrained: Bool {
        isLowPowerModeEnabled || thermalSeverity >= 2
    }
}

/// Classification and cap propagation (Android
/// `classifyDeviceTier` + the ViewerHost tier-apply block in
/// 5726655a, iOS terms).
enum DeviceTierPolicy {
    /// 4 GiB (Android `CONSTRAINED_MAX_RAM_BYTES`).
    static let constrainedMaxRamBytes: UInt64 = 4 * 1024 * 1024 * 1024
    /// 8 GiB (Android `HIGH_END_MIN_RAM_BYTES`).
    static let highEndMinRamBytes: UInt64 = 8 * 1024 * 1024 * 1024

    /// RAM-only classification; constrained wins over
    /// high-end by construction (the ranges cannot overlap),
    /// and unknown (zero) memory is standard, never
    /// constrained. Power signals do not participate.
    static func classify(_ inputs: DeviceTierInputs) -> DeviceTier {
        let ram = inputs.physicalMemoryBytes
        if ram > 0, ram <= constrainedMaxRamBytes {
            return .constrained
        }
        if ram >= highEndMinRamBytes {
            return .highEnd
        }
        return .standard
    }

    static func caps(for inputs: DeviceTierInputs) -> DeviceTierStoreCaps {
        DeviceTierStoreCaps.forTier(classify(inputs))
    }

    /// Propagate one tier's caps to the bounded stores that
    /// exist. Each store clamps and enforces on lower through
    /// its own update anchor; a nil store is skipped (the
    /// chat store is nil when Application Support is absent).
    /// Main-actor because the lookbook store is.
    @MainActor
    static func apply(
        _ caps: DeviceTierStoreCaps,
        chatLogStore: ChatLogStore?,
        outfitLookbookStore: OutfitLookbookStore?,
        bugReporter: AutoBugReporter?,
        filamatCacheStore: FilamatCacheStore? = nil
    ) {
        chatLogStore?.updateMaxLogBytes(
            caps.chatLogMaxBytes,
            maxGlobalLogBytes: caps.chatLogGlobalMaxBytes
        )
        outfitLookbookStore?.updateLimits(
            maxTotalBytes: caps.outfitLookbookMaxBytes,
            maxFilesPerAccount: caps.outfitLookbookMaxFilesPerAccount
        )
        bugReporter?.updateMaxReportsDirBytes(caps.bugReportsMaxBytes)
        filamatCacheStore?.updateMaxCacheBytes(
            caps.filamatCacheMaxBytes
        )
    }

    /// Classify the live device and propagate its caps.
    @MainActor
    @discardableResult
    static func applyCurrentDeviceTier(
        chatLogStore: ChatLogStore?,
        outfitLookbookStore: OutfitLookbookStore?,
        bugReporter: AutoBugReporter?,
        filamatCacheStore: FilamatCacheStore? = nil,
        inputs: DeviceTierInputs = .current()
    ) -> DeviceTier {
        let tier = classify(inputs)
        apply(
            DeviceTierStoreCaps.forTier(tier),
            chatLogStore: chatLogStore,
            outfitLookbookStore: outfitLookbookStore,
            bugReporter: bugReporter,
            filamatCacheStore: filamatCacheStore
        )
        return tier
    }

    /// Owner form of the launch call-site (session 1494):
    /// classify the live device and propagate its caps
    /// through the stores' owners — `SocialChatStore`
    /// privately owns the chat-log store and
    /// `CommerceInventoryStore` owns the lookbook store,
    /// so the app host hands over the owners, not the
    /// stores. A nil owner is skipped, matching the
    /// store form. Re-applying the same tier is idempotent:
    /// each store enforces only when a cap actually lowers
    /// below what is on disk, so a repeated host `onAppear`
    /// cannot trim twice.
    @MainActor
    @discardableResult
    static func applyCurrentDeviceTier(
        socialChatStore: SocialChatStore?,
        commerceInventoryStore: CommerceInventoryStore?,
        bugReporter: AutoBugReporter?,
        filamatCacheStore: FilamatCacheStore? = nil,
        inputs: DeviceTierInputs = .current()
    ) -> DeviceTier {
        let tier = classify(inputs)
        let caps = DeviceTierStoreCaps.forTier(tier)
        socialChatStore?.applyDeviceTierCaps(caps)
        commerceInventoryStore?.applyDeviceTierCaps(caps)
        bugReporter?.updateMaxReportsDirBytes(caps.bugReportsMaxBytes)
        filamatCacheStore?.updateMaxCacheBytes(
            caps.filamatCacheMaxBytes
        )
        return tier
    }
}

/// Per-kind single-asset upload ingestion ceilings for
/// one tier (Android `DeviceTierDefaults.uploadMax*Bytes`,
/// 3fd3e5a3; session 1909). Standard and high-end share
/// the default caps; constrained tightens every kind.
/// Caps gate raw picked-file bytes before inspection;
/// they are consulted at ingestion time only and never
/// persisted, matching the store caps above.
struct DeviceTierUploadCaps: Equatable, Sendable {
    let meshMaxBytes: Int64
    let imageMaxBytes: Int64
    let animationMaxBytes: Int64
    let soundMaxBytes: Int64
    let materialMaxBytes: Int64
    let textMaxBytes: Int64

    private static let mib: Int64 = 1024 * 1024

    /// Android constrained caps: mesh 16, image 8,
    /// animation 4, sound 8, material 1, text 1 MiB.
    static let constrained = DeviceTierUploadCaps(
        meshMaxBytes: 16 * mib,
        imageMaxBytes: 8 * mib,
        animationMaxBytes: 4 * mib,
        soundMaxBytes: 8 * mib,
        materialMaxBytes: 1 * mib,
        textMaxBytes: 1 * mib
    )

    /// Android default caps, shared by standard and
    /// high-end: mesh 50, image 20, animation 10,
    /// sound 20, material 2, text 2 MiB.
    static let standard = DeviceTierUploadCaps(
        meshMaxBytes: 50 * mib,
        imageMaxBytes: 20 * mib,
        animationMaxBytes: 10 * mib,
        soundMaxBytes: 20 * mib,
        materialMaxBytes: 2 * mib,
        textMaxBytes: 2 * mib
    )

    static func forTier(
        _ tier: DeviceTier
    ) -> DeviceTierUploadCaps {
        switch tier {
        case .constrained:
            return .constrained
        case .standard, .highEnd:
            return .standard
        }
    }

    /// Ceiling for one upload kind (Android
    /// `AssetUploadLogic.maxIngestionBytes(kind, tier)`).
    func maxBytes(for kind: UploadAssetKind) -> Int64 {
        switch kind {
        case .mesh: return meshMaxBytes
        case .image: return imageMaxBytes
        case .animation: return animationMaxBytes
        case .sound: return soundMaxBytes
        case .material: return materialMaxBytes
        case .text: return textMaxBytes
        }
    }

    /// Highest ceiling across kinds (Android
    /// `maxAnyIngestionBytes`); mesh on both tiers.
    var maxAnyBytes: Int64 {
        UploadAssetKind.allCases
            .map { maxBytes(for: $0) }
            .max() ?? 0
    }
}
