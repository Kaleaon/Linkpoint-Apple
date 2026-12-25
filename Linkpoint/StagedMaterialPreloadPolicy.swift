// Mirror cycle 471 (iOS): pure policy mirror of Android PR #295
// merge fbc7976cd05bc816a5fb1b6bd09f411a126312a3 "Implement async
// material preloading and staged renderer initialization"
// (11 files, +1478/-286; StagedMaterialPreloader.kt +53,
// Materials.kt core/optional partition, MobileMaterialCompiler.kt
// background payload prep, GlesShaderLibrary staged compile,
// deferred WeatherRenderer/stereo RefractionPass allocation,
// AsyncMaterialPreloadAndStagedInitTest.kt +513, 9 tests).
//
// Credit, not duplicated: cycle 435 PredictivePreloadOffloadPolicy
// (texture preload offload/index — this leg is MATERIAL payload
// staging, a different queue), cycle 466 MaterialBundlePolicy
// (20-material catalog + Metal .filamat bundles; the 13+7
// partition below is exactly that catalog), cycle 438
// weather_precip contract, cycle 429 GPU skinning.
//
// iOS translation (never an Android/macOS copy):
// - One Filament/Metal backend: there is NO GLES fallback engine
//   to switch to, so Android's Filament->GLES fallback and its
//   4-core/9-deferred GLES shader split become a per-frame
//   optional-material attach/compile budget on the main actor
//   (Android numbers kept: budget 2, warm-up 1).
// - Payload I/O + any .mat compile run off the main actor
//   (Task.detached / utility QoS); Engine construction and every
//   optional attach stay @MainActor — Filament Engine is never
//   touched off-thread or after disposal.
// - Strict lifecycle: scenePhase .background (or leaving the
//   single world window) cancels the staging task; checkpoints
//   before core preload, before engine creation, and before
//   each optional prepare/attach mirror Android's
//   ensureActive() points. No background GPU work is faked.
// - Sandbox: compiled-payload cache lives in Library/Caches
//   (purgeable; Android noBackupFilesDir/filamat_cache), written
//   temp-file-then-rename; bundles load read-only from the app
//   bundle (cycle 466). Touch/safe-area: no new surface, no
//   loading overlay — first frame renders with core materials.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM. Cycle 643 wired
// the runner into FilamentWorldRenderEngine's synchronous init
// (core materials fatal, optional materials non-fatal); cycle
// 644 defers the optionals to a budgeted post-first-frame pump
// (OptionalMaterialStagingQueue below), so init loads core only.
// Appetize verdict owed on the wiring commits.
import Foundation

// MARK: - Catalog partition (Materials.kt companion, verbatim order)

public enum StagedMaterialCatalog {
    /// Core materials required for first-frame world rendering (17).
    public static let coreNames: [String] = [
        "prim", "prim_blend", "prim_lit", "prim_lit_blend", "prim_lit_mask",
        "particle", "particle_add", "particle_multiply",
        "particle_screen", "flat", "terrain", "sky",
        "water", "water_lit", "underwater", "clouds", "stars",
    ]
    /// Optional materials prepared asynchronously and attached
    /// incrementally, in this order (8).
    public static let optionalNames: [String] = [
        "beacon", "prim_blend_highlight", "prim_lit_skinned",
        "prim_lit_skinned_mask", "prim_unlit_skinned", "aurora_sky",
        "god_rays", "weather_precip",
    ]
    public static func isCore(_ name: String) -> Bool {
        coreNames.contains(name)
    }

    public static func isOptional(_ name: String) -> Bool {
        optionalNames.contains(name)
    }

    /// Skinned optionals whose attach forces a mesh re-sync
    /// (Android WorldRenderer attachOptionalMaterial forceSync).
    public static let skinnedNames: Set<String> = [
        "prim_lit_skinned", "prim_lit_skinned_mask",
        "prim_unlit_skinned",
    ]
}

// MARK: - Prepared payload (MobileMaterialCompiler)

public enum MaterialPayloadSource: String, Equatable {
    case asset = "Asset (.filamat)"
    case diskCache = "Mobile Cache (.filamat)"
    case compiled = "Mobile Compiled (filamat-android)"
    case missing = "Missing"
    case fallback = "Fallback"
}

/// Background-prepared material bytes plus provenance. The bytes
/// themselves stay with the loader; policy carries size/source/
/// elapsed so records match Android's MaterialCompileRecord.
public struct PreparedMaterialPayload: Equatable {
    public let name: String
    public let byteCount: Int
    public let source: MaterialPayloadSource
    public let elapsedMs: Int64
    public init(name: String, byteCount: Int,
                source: MaterialPayloadSource, elapsedMs: Int64) {
        self.name = name
        self.byteCount = byteCount
        self.source = source
        self.elapsedMs = elapsedMs
    }

    /// Android Materials.load: a preloaded payload is used only
    /// when present AND non-empty; otherwise the bundled asset
    /// load path runs. Recorded elapsed = prepare + build.
    public var isUsablePreload: Bool { byteCount > 0 }
    public func recordedElapsedMs(buildMs: Int64) -> Int64 {
        elapsedMs + buildMs
    }
}

/// Payload-preparation precedence (prepareMaterialPayload):
/// bundled .filamat asset first, then warm disk cache, then
/// compile the .mat source once and cache it atomically;
/// missing asset+source or a compile error yields missing/
/// fallback, never a crash. Cancellation always rethrows —
/// it is never converted into a fallback payload.
public enum MaterialPayloadPrep {
    public enum Decision: Equatable {
        case useBundledAsset
        case useDiskCache
        case compileAndCacheAtomically
        case missing
        case compileFailedFallback
        case cancelled
    }

    public static func decide(hasBundledAsset: Bool,
                              hasDiskCache: Bool,
                              hasMatSource: Bool,
                              compileSucceeds: Bool,
                              cancelled: Bool) -> Decision {
        if cancelled { return .cancelled }
        if hasBundledAsset { return .useBundledAsset }
        if hasDiskCache { return .useDiskCache }
        if !hasMatSource { return .missing }
        return compileSucceeds ? .compileAndCacheAtomically
            : .compileFailedFallback
    }

    /// Atomic cache write: write "<cache>.tmp", rename over the
    /// cache file; a failed rename deletes the temp file and
    /// keeps the previous cache (writeCacheAtomically).
    public static func tempCacheName(for cacheName: String) -> String {
        cacheName + ".tmp"
    }

    /// loadOrCompile backward compatibility: a corrupted cache
    /// payload retries exactly once via re-preparation; a second
    /// failure surfaces as fallback, not a loop.
    public static func shouldRetryCorruptedCache(
        alreadyRetried: Bool
    ) -> Bool { !alreadyRetried }
}

// MARK: - Optional attach registry (Materials.attachOptionalMaterial)

/// Pure model of the optional-material slots: attach succeeds
/// only for a known optional name, not already loaded, not
/// destroyed, with a payload that builds. Destroy clears every
/// slot and latches destroyed (late attaches are refused).
public struct OptionalMaterialRegistry: Equatable {
    public private(set) var attached: Set<String> = []
    public private(set) var destroyed = false
    public init() {}
    public mutating func attach(name: String,
                                payloadBuilds: Bool) -> Bool {
        if destroyed { return false }
        guard StagedMaterialCatalog.isOptional(name) else {
            return false
        }
        if attached.contains(name) { return false }
        guard payloadBuilds else { return false }
        attached.insert(name)
        return true
    }

    /// Side effects a successful attach must trigger in the
    /// renderer: skinned -> forceSync mesh re-sync; beacon ->
    /// upgrade the fallback beacon instance when one exists and
    /// is not already using the custom material.
    public static func attachSideEffects(
        name: String, beaconEntityExists: Bool,
        beaconUsesCustomMaterial: Bool
    ) -> [String] {
        var effects: [String] = []
        if StagedMaterialCatalog.skinnedNames.contains(name) {
            effects.append("forceSyncSkinnedMeshes")
        }
        if name == "beacon" && beaconEntityExists
            && !beaconUsesCustomMaterial {
            effects.append("upgradeFallbackBeacon")
        }
        return effects
    }

    public mutating func destroy() {
        destroyed = true
        attached.removeAll()
    }
}

// MARK: - Staged initialization sequence (StagedMaterialPreloader)

/// Deterministic model of initializeAndStageOptional: optional
/// core preload off-main, engine creation on the main actor,
/// publish, then per-optional prepare (off-main) + attach
/// (main), with a cancellation checkpoint before core preload,
/// before engine creation, and before each prepare and attach.
/// iOS cancellation sources: backend/window teardown and
/// scenePhase .background.
public enum StagedInitStep: Equatable {
    case checkpoint(String)
    case preloadCore
    case createEngine(corePreloaded: Bool)
    case publishEngine
    case prepareOptional(String)
    case attachOptional(String)
}

public enum StagedMaterialPreloaderPolicy {
    public static func plan(
        needsCorePreload: Bool,
        shouldStageOptional: Bool,
        optionalNames: [String] = StagedMaterialCatalog.optionalNames
    ) -> [StagedInitStep] {
        var steps: [StagedInitStep] = []
        if needsCorePreload {
            steps.append(.checkpoint("beforeCorePreload"))
            steps.append(.preloadCore)
        }
        steps.append(.checkpoint("beforeCreateEngine"))
        steps.append(.createEngine(corePreloaded: needsCorePreload))
        steps.append(.publishEngine)
        if shouldStageOptional {
            for name in optionalNames {
                steps.append(.checkpoint("beforePrepare:\(name)"))
                steps.append(.prepareOptional(name))
                steps.append(.checkpoint("beforeAttach:\(name)"))
                steps.append(.attachOptional(name))
            }
        }
        return steps
    }

    /// Steps that actually execute when cancellation lands at
    /// the named checkpoint: that checkpoint and everything
    /// after it never run (the engine is never created after a
    /// pre-create cancel; an optional is never attached after a
    /// pre-attach cancel, even though its payload was prepared).
    public static func executedSteps(
        plan: [StagedInitStep],
        cancelledAtCheckpoint: String?
    ) -> [StagedInitStep] {
        guard let target = cancelledAtCheckpoint else { return plan }
        var out: [StagedInitStep] = []
        for step in plan {
            if case .checkpoint(let id) = step, id == target {
                break
            }
            out.append(step)
        }
        return out
    }
}

// MARK: - Optional staging runner (Android #856 non-fatal half)

/// Phase at which an optional material failed. Android
/// `StagedMaterialPreloader` (#856, `fa32f3cc`) wraps prepare,
/// attach and warm-up in one per-material try: a failure skips
/// that material, reports `onOptionalFailure`, and keeps
/// staging the rest — the engine is already published and
/// renders without it. Cancellation is the one exception: it
/// always propagates and stops staging.
public enum StagedOptionalFailurePhase: String, Equatable {
    case prepare
    case attach
    case warm
}

public struct StagedOptionalFailure: Equatable {
    public let name: String
    public let phase: StagedOptionalFailurePhase
    public let message: String
    public init(name: String,
                phase: StagedOptionalFailurePhase,
                message: String) {
        self.name = name
        self.phase = phase
        self.message = message
    }
}

public struct StagedOptionalRunSummary: Equatable {
    /// Materials whose attach succeeded, in staging order. A
    /// warm-up failure still counts here (the material is
    /// attached) and also appears in `failures`.
    public let attached: [String]
    /// Materials whose attach declined (returned false):
    /// no warm-up, no failure record, staging continues.
    public let skipped: [String]
    public let failures: [StagedOptionalFailure]
    public init(attached: [String], skipped: [String],
                failures: [StagedOptionalFailure]) {
        self.attached = attached
        self.skipped = skipped
        self.failures = failures
    }
}

/// The runner the live iOS Filament/Metal material loader wires
/// into (cycle 644: FilamentWorldRenderEngine's post-first-frame
/// display-link pump, synchronous form below in budgeted
/// batches; async form kept for a future off-main prepare).
/// iOS parameters:
/// prepare is payload I/O / .mat compile and must not touch
/// the Filament Engine; attach and warm-up run on the main
/// actor with the single world window's engine. Cancellation
/// (scenePhase .background, backend/window teardown) is
/// checked before each prepare and before each attach,
/// mirroring Android's ensureActive() points, and is never
/// converted into a per-material failure.
public enum StagedOptionalMaterialRunner {
    @MainActor
    public static func run<Payload>(
        names: [String] = StagedMaterialCatalog.optionalNames,
        prepare: (String) async throws -> Payload,
        attach: @MainActor (String, Payload) throws -> Bool,
        warm: @MainActor (String) throws -> Void = { _ in },
        onFailure: @MainActor (StagedOptionalFailure) -> Void = { _ in }
    ) async throws -> StagedOptionalRunSummary {
        var attached: [String] = []
        var skipped: [String] = []
        var failures: [StagedOptionalFailure] = []
        for name in names {
            var phase = StagedOptionalFailurePhase.prepare
            do {
                try Task.checkCancellation()
                let payload = try await prepare(name)
                phase = .attach
                try Task.checkCancellation()
                guard try attach(name, payload) else {
                    skipped.append(name)
                    continue
                }
                attached.append(name)
                phase = .warm
                try warm(name)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = StagedOptionalFailure(
                    name: name, phase: phase,
                    message: String(describing: error)
                )
                failures.append(failure)
                onFailure(failure)
            }
        }
        return StagedOptionalRunSummary(
            attached: attached, skipped: skipped,
            failures: failures
        )
    }

    /// Synchronous form for the display-link pump, which cannot
    /// await inside a frame tick: prepare/attach run on the
    /// main thread between frames, in batches of at most
    /// `FrameCompileBudget.defaultFrameBudget` (cycle 644;
    /// cycle 643 ran all 7 at engine init). An optional failure
    /// is recorded and staging continues instead of destroying
    /// the engine. Lifecycle cancellation is the queue's:
    /// backgrounding stops the display link, teardown cancels
    /// the queue, so no batch starts while either holds.
    public static func runSynchronously<Payload>(
        names: [String] = StagedMaterialCatalog.optionalNames,
        prepare: (String) throws -> Payload,
        attach: (String, Payload) throws -> Bool,
        warm: (String) throws -> Void = { _ in },
        onFailure: (StagedOptionalFailure) -> Void = { _ in }
    ) -> StagedOptionalRunSummary {
        var attached: [String] = []
        var skipped: [String] = []
        var failures: [StagedOptionalFailure] = []
        for name in names {
            var phase = StagedOptionalFailurePhase.prepare
            do {
                let payload = try prepare(name)
                phase = .attach
                guard try attach(name, payload) else {
                    skipped.append(name)
                    continue
                }
                attached.append(name)
                phase = .warm
                try warm(name)
            } catch {
                let failure = StagedOptionalFailure(
                    name: name, phase: phase,
                    message: String(describing: error)
                )
                failures.append(failure)
                onFailure(failure)
            }
        }
        return StagedOptionalRunSummary(
            attached: attached, skipped: skipped,
            failures: failures
        )
    }
}

// MARK: - Post-first-frame staging queue (cycle 644)

/// Deterministic queue for the live loader's deferred optional
/// attach: engine init loads only the 13 core materials, the
/// first frame renders core-only, and each later display-link
/// tick stages at most `FrameCompileBudget.defaultFrameBudget`
/// (2) optionals in catalog order until the queue drains.
/// iOS lifecycle: the pump runs on the main run loop's display
/// link, so scenePhase .background (which stops the link) and
/// teardown (which cancels the queue) both halt staging with
/// no background GPU work; a name leaves the queue exactly
/// once, so a failed optional is never retried per frame.
public struct OptionalMaterialStagingQueue: Equatable {
    public private(set) var pending: [String]
    public init(
        names: [String] = StagedMaterialCatalog.optionalNames
    ) {
        pending = names
    }

    public var isComplete: Bool { pending.isEmpty }

    /// First frame must render before any optional work, and
    /// staging never runs while backgrounded or destroyed.
    public static func shouldStage(
        hasRenderedFirstFrame: Bool,
        isForegroundActive: Bool,
        isDestroyed: Bool
    ) -> Bool {
        hasRenderedFirstFrame && isForegroundActive
            && !isDestroyed
    }

    /// Remove and return the next batch, in catalog order.
    public mutating func nextBatch(
        maxCount: Int = FrameCompileBudget.defaultFrameBudget
    ) -> [String] {
        let count = min(max(maxCount, 0), pending.count)
        let batch = Array(pending.prefix(count))
        pending.removeFirst(count)
        return batch
    }

    /// Teardown: drop everything not yet staged.
    public mutating func cancel() {
        pending.removeAll()
    }
}

// MARK: - Per-frame compile/attach budget (GlesShaderLibrary)

/// Android compiles 4 core GLES programs synchronously and
/// budgets the 9 deferred ones (beginFrame(2), warmUpNext(1),
/// lazy on-demand within budget, attempted-program memoization
/// so failures are never retried, non-compiling peek). iOS has
/// one Metal backend, so the same budget governs optional
/// material attach/compile work per frame after first frame.
public struct FrameCompileBudget: Equatable {
    public static let defaultFrameBudget = 2
    public static let defaultWarmUpPerFrame = 1
    /// Android CORE_PROGRAMS / DEFERRED_PROGRAMS, kept as the
    /// staging vocabulary; on iOS these name shader families
    /// whose optional materials attach under the budget.
    public static let corePrograms = [
        "sky", "terrain", "prim_lit", "prim_unlit",
    ]
    public static let deferredPrograms = [
        "water", "rigged_mesh", "hud", "particle",
        "shadow_depth", "shadow_rigged", "post_bloom",
        "god_rays", "weather_precip",
    ]
    public private(set) var budget = Int.max
    public private(set) var compilesThisFrame = 0
    public private(set) var attempted: Set<String> = []
    public private(set) var compiled: Set<String> = []
    public init() {}
    public var hasPendingDeferred: Bool {
        Self.deferredPrograms.contains { !attempted.contains($0) }
    }

    /// Core programs compile synchronously at surface/engine
    /// creation; already-attempted programs are skipped.
    public mutating func compileCore(
        compile: (String) -> Bool
    ) {
        for id in Self.corePrograms where !attempted.contains(id) {
            attempted.insert(id)
            if compile(id) { compiled.insert(id) }
        }
    }

    public mutating func beginFrame(
        maxCompilesPerFrame: Int = FrameCompileBudget.defaultFrameBudget
    ) {
        budget = max(0, maxCompilesPerFrame)
        compilesThisFrame = 0
    }

    /// Warm up to maxPrograms deferred programs within the
    /// remaining frame budget; returns how many were attempted.
    @discardableResult
    public mutating func warmUpNext(
        maxPrograms: Int = FrameCompileBudget.defaultWarmUpPerFrame,
        compile: (String) -> Bool
    ) -> Int {
        guard hasPendingDeferred, maxPrograms > 0 else { return 0 }
        let limit = min(maxPrograms,
                        max(0, budget - compilesThisFrame))
        guard limit > 0 else { return 0 }
        var done = 0
        for id in Self.deferredPrograms {
            if done >= limit { break }
            if !attempted.contains(id) {
                attempted.insert(id)
                if compile(id) { compiled.insert(id) }
                compilesThisFrame += 1
                done += 1
            }
        }
        return done
    }

    /// Non-compiling lookup (peek): never triggers work.
    public func peek(_ id: String) -> Bool { compiled.contains(id) }
    /// Lazy on-demand compile within budget; an attempted
    /// failure is memoized and returns false forever after.
    public mutating func program(
        _ id: String, compile: (String) -> Bool
    ) -> Bool {
        if compiled.contains(id) { return true }
        if attempted.contains(id) { return false }
        if compilesThisFrame < budget {
            attempted.insert(id)
            if compile(id) { compiled.insert(id) }
            compilesThisFrame += 1
        }
        return compiled.contains(id)
    }

    public mutating func destroy() {
        attempted.removeAll()
        compiled.removeAll()
    }
}

// MARK: - Deferred GPU allocation gates

public enum DeferredGpuAllocation {
    /// WeatherRenderer buffers/entity allocate lazily, only
    /// once precipitation is active AND weather_precip has
    /// attached (cycle 438 material).
    public static func shouldAllocateWeather(
        precipitationActive: Bool,
        weatherPrecipAttached: Bool
    ) -> Bool {
        precipitationActive && weatherPrecipAttached
    }

    /// Stereo refraction passes allocate only when stereo
    /// preview is on and the viewport is at least 2 px wide
    /// (each eye gets viewportWidth/2).
    public static func shouldAllocateStereoRefraction(
        stereoPreviewEnabled: Bool, viewportWidth: Int
    ) -> Bool {
        stereoPreviewEnabled && viewportWidth >= 2
    }

    public static func stereoEyeWidth(viewportWidth: Int) -> Int {
        viewportWidth / 2
    }

    /// Aurora/god-rays instances build lazily on first want:
    /// sky shown, layer visible, strength above 0.005, and the
    /// optional material attached; before attach the layer is
    /// simply absent that frame.
    public static func shouldBuildSkyEffect(
        showSky: Bool, skyLayerVisible: Bool,
        effectiveStrength: Float, materialAttached: Bool
    ) -> Bool {
        showSky && skyLayerVisible && effectiveStrength > 0.005
            && materialAttached
    }
}
