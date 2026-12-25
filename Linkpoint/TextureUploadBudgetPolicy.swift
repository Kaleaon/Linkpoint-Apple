import Foundation

// MARK: - Texture upload budget, monotonic nanoClock (cycle 525)

//
// Android PR #359 nanoClock slice f043f78e (shipped
// v2.0.0.433): TextureUploadBudget gained an injectable
// monotonic nanosecond clock; the texture-cache
// coordinator forwards its clock into the budget so one
// (fake, in tests) clock drives both. Budget semantics
// carried exactly: defaults 8 uploads / 4 preloads /
// 4 MiB / 4 ms per frame; configure clamps maxUploads
// >= 1, maxPreload >= 0, maxBytes >= 64 KiB, time
// budget >= 0; the first upload of a frame is always
// admitted (anti-starvation), then count, elapsed-time
// and byte caps apply; recordUpload / markDeferred as
// on Android. The Android test advances the fake clock
// past the time budget, sees the second texture
// deferred, and sees admission return next frame.
//
// Prior iOS credit, untouched: FilamentUploadGradingPolicy
// (cycle 439 upload seam), SessionBridge.noteTextureUpload.
// No TextureUploadBudget existed on iOS — that is the gap;
// this is the pure policy the Filament Metal upload queue
// wires to. Live wiring (G-525-1, session s1180):
// MetalWorldRenderer.pumpAndUploadTextures admits via
// TextureUploadFrameCoordinator, defers by requeue, and
// pauseForBackground/resumeFromBackground drive isSceneActive.
//
// iOS translation (never an Android/macOS copy):
// - Default clock is DispatchTime uptime nanoseconds:
//   monotonic with an arbitrary origin, only differences
//   meaningful — the System.nanoTime contract. Never
//   wall-clock Date, which NTP/user changes can move.
// - One budget for the single-window touch shell's
//   renderer/scene, confined to its render queue; not
//   thread-safe, matching Android. Safe areas/notch do
//   not inset renderer-internal uploads.
// - Strict lifecycle: while the scene is not active
//   (backgrounded), admission is closed and the frame is
//   marked deferred — no GPU claim is made off-screen;
//   the next active frame re-admits via anti-starvation.
// - Foreground drain runs before preload drain each
//   frame. No entitlement change; base
//   iosArm64/iosSimulatorArm64 frameworks untouched.
//
// Defects in the Android slice, recorded, not copied:
// (1) Wall-clock wording around a monotonic clock —
//     every name/doc here says monotonic nanoClock /
//     nowNanos, one naming scheme throughout (no
//     clockNs/nanoTime/wall-clock split).
// (2) Clock mixing: coordinator and budget could read
//     different clocks — here the coordinator seam
//     (TextureUploadFrameCoordinator) owns the single
//     nanoClock and forwards it into the budget it
//     creates; explicit nowNanos overrides exist only
//     for tests and share the same clamped elapsed.
// (3) No monotonic guard: a regressing injected clock
//     or stale nowNanos made elapsed negative, which
//     gates read as "within budget" forever. Here every
//     gate uses elapsed clamped at 0, and a regressing
//     reading never rewinds the frame start.
// (4) canPreload had no anti-starvation admission, so
//     an oversize preview mip deferred every frame
//     forever — first upload admitted via preload too
//     (maxPreload == 0 still blocks).
// (5) Byte-sum overflow on a hostile estimate —
//     headroom comparison + saturating record; Swift
//     must never trap on an estimate.
// UNVERIFIED-ON-APPLE (no Xcode on this VM; Appetize owed).

final class TextureUploadBudget {
    static let defaultMaxUploadsPerFrame = 8
    static let defaultMaxPreloadUploadsPerFrame = 4
    static let defaultMaxBytesPerFrame: Int64 = 4 * 1024 * 1024
    static let defaultMaxTimeBudgetNs: Int64 = 4_000_000
    static let minMaxBytesPerFrame: Int64 = 64 * 1024

    /// Monotonic nanosecond clock; origin arbitrary.
    typealias NanoClock = () -> Int64

    static func systemNanoClock() -> Int64 {
        Int64(clamping: DispatchTime.now().uptimeNanoseconds)
    }

    private let configuredMaxUploads: Int
    private let configuredMaxPreloadUploads: Int
    private let configuredMaxBytes: Int64
    private let configuredTimeBudgetNs: Int64
    private let nanoClock: NanoClock

    private var activeMaxUploads: Int
    private var activeMaxPreloadUploads: Int
    private var activeMaxBytes: Int64
    private var activeTimeBudgetNs: Int64
    private var frameStartNs: Int64 = 0

    /// iOS lifecycle gate: false while the scene is not
    /// active. Set by the shell on scenePhase changes.
    var isSceneActive = true

    private(set) var uploadsThisFrame = 0
    private(set) var bytesUploadedThisFrame: Int64 = 0
    private(set) var deferredThisFrame = false

    init(
        maxUploadsPerFrame: Int =
            TextureUploadBudget.defaultMaxUploadsPerFrame,
        maxPreloadUploadsPerFrame: Int =
            TextureUploadBudget.defaultMaxPreloadUploadsPerFrame,
        maxBytesPerFrame: Int64 =
            TextureUploadBudget.defaultMaxBytesPerFrame,
        maxTimeBudgetNs: Int64 =
            TextureUploadBudget.defaultMaxTimeBudgetNs,
        nanoClock: @escaping NanoClock =
            TextureUploadBudget.systemNanoClock
    ) {
        configuredMaxUploads = maxUploadsPerFrame
        configuredMaxPreloadUploads = maxPreloadUploadsPerFrame
        configuredMaxBytes = maxBytesPerFrame
        configuredTimeBudgetNs = maxTimeBudgetNs
        self.nanoClock = nanoClock
        activeMaxUploads = maxUploadsPerFrame
        activeMaxPreloadUploads = maxPreloadUploadsPerFrame
        activeMaxBytes = maxBytesPerFrame
        activeTimeBudgetNs = maxTimeBudgetNs
    }

    /// Reset active caps to the init-configured values.
    func configure() {
        configure(
            maxUploads: configuredMaxUploads,
            maxPreloadUploads: configuredMaxPreloadUploads,
            maxBytes: configuredMaxBytes,
            timeBudgetNs: configuredTimeBudgetNs
        )
    }

    func configure(
        maxUploads: Int,
        maxPreloadUploads: Int,
        maxBytes: Int64,
        timeBudgetNs: Int64
    ) {
        activeMaxUploads = max(1, maxUploads)
        activeMaxPreloadUploads = max(0, maxPreloadUploads)
        activeMaxBytes = max(Self.minMaxBytesPerFrame, maxBytes)
        activeTimeBudgetNs = max(0, timeBudgetNs)
    }

    /// Begin a frame at the injected clock's now, keeping
    /// the active caps.
    func beginFrame() {
        beginFrame(
            timeBudgetNs: activeTimeBudgetNs,
            maxUploads: activeMaxUploads,
            maxPreloadUploads: activeMaxPreloadUploads,
            maxBytes: activeMaxBytes,
            nowNanos: nanoClock()
        )
    }

    func beginFrame(
        timeBudgetNs: Int64,
        maxUploads: Int,
        maxPreloadUploads: Int,
        maxBytes: Int64,
        nowNanos: Int64
    ) {
        configure(
            maxUploads: maxUploads,
            maxPreloadUploads: maxPreloadUploads,
            maxBytes: maxBytes,
            timeBudgetNs: timeBudgetNs
        )
        frameStartNs = nowNanos
        uploadsThisFrame = 0
        bytesUploadedThisFrame = 0
        deferredThisFrame = false
    }

    /// Foreground admission at the injected clock's now.
    func canUpload(estimatedBytes: Int64) -> Bool {
        canUpload(estimatedBytes: estimatedBytes, nowNanos: nanoClock())
    }

    /// Always admits at least one texture per active
    /// frame, even one exceeding the byte/time caps, so
    /// textures never starve (Android semantics).
    func canUpload(estimatedBytes: Int64, nowNanos: Int64) -> Bool {
        if !isSceneActive { return false }
        if uploadsThisFrame == 0 { return true }
        if uploadsThisFrame >= activeMaxUploads { return false }
        if timeBudgetSpent(nowNanos: nowNanos) { return false }
        return fitsBytes(estimatedBytes)
    }

    /// Background preview-mip admission at the clock's now.
    func canPreload(estimatedBytes: Int64) -> Bool {
        canPreload(estimatedBytes: estimatedBytes, nowNanos: nanoClock())
    }

    func canPreload(estimatedBytes: Int64, nowNanos: Int64) -> Bool {
        if !isSceneActive { return false }
        if uploadsThisFrame >= activeMaxPreloadUploads { return false }
        // Defect (4): first-upload anti-starvation, as in
        // canUpload. maxPreload == 0 still blocks above.
        if uploadsThisFrame == 0 { return true }
        if timeBudgetSpent(nowNanos: nowNanos) { return false }
        return fitsBytes(estimatedBytes)
    }

    func elapsedFrameNanos() -> Int64 {
        elapsedFrameNanos(nowNanos: nanoClock())
    }

    func elapsedFrameNanos(nowNanos: Int64) -> Int64 {
        // Defect (3): clamped at 0; the gates share this,
        // so a regressing clock reads as zero elapsed —
        // never negative, never rewinding frameStartNs.
        max(0, nowNanos &- frameStartNs)
    }

    func recordUpload(estimatedBytes: Int64) {
        uploadsThisFrame += 1
        let add = max(0, estimatedBytes)
        // Saturating add: a hostile estimate must not trap.
        bytesUploadedThisFrame =
            add > Int64.max - bytesUploadedThisFrame
                ? Int64.max
                : bytesUploadedThisFrame + add
    }

    func markDeferred() {
        deferredThisFrame = true
    }

    private func timeBudgetSpent(nowNanos: Int64) -> Bool {
        activeTimeBudgetNs > 0
            && elapsedFrameNanos(nowNanos: nowNanos) >= activeTimeBudgetNs
    }

    private func fitsBytes(_ estimatedBytes: Int64) -> Bool {
        // Defect (5): headroom comparison, no overflowing sum.
        let headroom = activeMaxBytes - bytesUploadedThisFrame
        return max(0, estimatedBytes) <= headroom
    }
}

/// Coordinator seam: owns the ONE monotonic nanoClock and
/// forwards it into the budget (Android clock-forwarding
/// parity, defect (2) not copied — coordinator and budget
/// can never read different clocks). MetalWorldRenderer
/// owns the live instance (G-525-1).
final class TextureUploadFrameCoordinator {
    let nanoClock: TextureUploadBudget.NanoClock
    let budget: TextureUploadBudget

    init(
        nanoClock: @escaping TextureUploadBudget.NanoClock =
            TextureUploadBudget.systemNanoClock
    ) {
        self.nanoClock = nanoClock
        budget = TextureUploadBudget(nanoClock: nanoClock)
    }

    func beginFrameBudget() {
        budget.beginFrame()
    }

    func canAcceptForegroundUpload(estimatedBytes: Int64) -> Bool {
        budget.canUpload(estimatedBytes: estimatedBytes)
    }

    func canAcceptPreloadUpload(estimatedBytes: Int64) -> Bool {
        budget.canPreload(estimatedBytes: estimatedBytes)
    }
}

// MARK: - Pending texture upload index (cycle 1047)

// Android f2247af9: every successful GLES asset
// upload (direct get, prewarm, particle/HUD/terrain
// pass, priority-queue drain) is routed to retained
// draw patching, not only uploads the scene drain
// returns. iOS audit @ebaf8c0b: no pending-texture
// index exists (search PendingTexture/pendingTexture/
// awaitedTexture/collectAffected all empty), so a
// texture uploaded by another pass could not mark
// the retained draw items waiting on it. This is
// the pure index the Filament Metal texture cache
// wires to: the cache reports each successful asset
// upload (non-zero GPU handle only, Android glId!=0)
// via recordUploadedTexture, and the retained-draw
// pass consumes collectRecordedUploads once per
// frame. Semantics exact from GlesPendingTextureIndex:
// only currently-awaited textures are remembered
// (unrelated uploads cannot grow the set), recorded
// notifications are consumed once, collect does not
// drop pending entries (the host clearObject()s an
// object once its items are patched), clear() resets
// all three maps. Single-window touch shell: the
// index is owned by the one scene renderer, no
// cross-window sharing. UNVERIFIED-ON-APPLE.

/// Retained draw items waiting on texture uploads,
/// keyed both ways (texture -> objects, object ->
/// textures) plus the recorded-upload notifications.
final class PendingTextureUploadIndex {
    private var textureToObjects: [UUID: Set<Int64>] = [:]
    private var objectToTextures: [Int64: Set<UUID>] = [:]
    private var recordedUploadedTextures: Set<UUID> = []

    var isNotEmpty: Bool { !textureToObjects.isEmpty }

    var trackedTextureCount: Int { textureToObjects.count }

    /// A retained draw item for `localId` is waiting
    /// on `textureId`.
    func record(textureId: UUID, localId: Int64) {
        textureToObjects[textureId, default: []]
            .insert(localId)
        objectToTextures[localId, default: []]
            .insert(textureId)
    }

    /// Drop every pending entry for one object
    /// (patched, removed, or rebuilt).
    func clearObject(_ localId: Int64) {
        guard let texSet = objectToTextures
            .removeValue(forKey: localId) else { return }
        for texId in texSet {
            textureToObjects[texId]?.remove(localId)
            if textureToObjects[texId]?.isEmpty == true {
                textureToObjects.removeValue(forKey: texId)
            }
        }
    }

    /// Scene teardown / context loss: forget pending
    /// entries and unconsumed notifications alike.
    func clear() {
        textureToObjects.removeAll()
        objectToTextures.removeAll()
        recordedUploadedTextures.removeAll()
    }

    /// Record a successful asset upload regardless of
    /// which renderer pass triggered it. Only textures
    /// currently awaited by retained draw items are
    /// remembered; unrelated uploads need no object
    /// patch and cannot grow this set.
    func recordUploadedTexture(_ textureId: UUID) {
        if textureToObjects[textureId] != nil {
            recordedUploadedTextures.insert(textureId)
        }
    }

    /// Consume pending upload notifications once,
    /// after their GPU uploads have completed.
    /// Returns true if at least one object matched.
    @discardableResult
    func collectRecordedUploads(
        into outLocalIds: inout Set<Int64>
    ) -> Bool {
        let matched = collectAffectedObjects(
            uploadedIds: recordedUploadedTextures,
            into: &outLocalIds)
        recordedUploadedTextures.removeAll()
        return matched
    }

    /// Collect every object waiting on any texture in
    /// `uploadedIds`. Pending entries survive the
    /// collect; the host clears patched objects.
    @discardableResult
    func collectAffectedObjects(
        uploadedIds: Set<UUID>,
        into outLocalIds: inout Set<Int64>
    ) -> Bool {
        if uploadedIds.isEmpty
            || textureToObjects.isEmpty { return false }
        var matched = false
        for texId in uploadedIds {
            guard let objSet = textureToObjects[texId]
            else { continue }
            outLocalIds.formUnion(objSet)
            matched = true
        }
        return matched
    }
}
