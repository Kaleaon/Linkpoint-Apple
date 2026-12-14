// Killer Frost water prims — reflections cubemap source
// (mirror cycle 93; Linkpoint-Android remote main 84017d51,
// tree 993924d9; app ReflectionsManager.kt, blob
// d0709bbf09246ccf31b68f326bd762a3913ef409, 9,275 bytes;
// the file last moved in f2016b31, "Amblit material
// wiring" — it was NOT changed by 84017d51, which only
// carried the underwater variant; this cycle mirrors it at
// the head state because it is the live texture feed for
// the cycle-91 bind seam, O91.2).
//
// Dynamic-sky IBL, step 3 — the reflections cubemap and the
// skybox, regenerated from the resolved sky (the dynamic
// form of the Lumiya P3 sessions 29–30 splice).
//
// Owns the scene's cubemap texture and the skybox built
// from it. `update` renders the sample's sky into a
// `DynamicCubemap` (the same analytic sky the SH is
// projected from), uploads it as a mip-mapped R11F_G11F_B10F
// cubemap, and builds a skybox from the same texture — but
// only when the sky actually moved, gated on the same SH
// fingerprint the IndirectLight rebuild uses, so the
// reflections, the skybox and the irradiance SH all change
// on the same sync.
//
// The manager takes ownership of the scene skybox from
// construction: the flat-colour skybox the world renderer
// starts with is destroyed when the first cubemap skybox is
// installed, and `destroy` tears the current skybox down
// before its texture (a skybox does not own its texture —
// Lumiya session 30). The world renderer keeps calling
// setColor on the flat skybox only while `installed` is
// false.
//
// Never throws from `update`: an unsupported format or a
// failed upload leaves the previous skybox (or the flat
// colour) in place and returns false, so a device that
// cannot do R11F_G11F_B10F cubemaps still renders. showSun
// is explicitly false: the sun and moon discs are already
// baked into the generated cubemap (the sky function's
// glow) and drawn by the sky dome, so a second
// Filament-drawn sun would double them — and this scene has
// no SUN light for it to use anyway. Skybox intensity is
// omitted: it is ignored while an IndirectLight is set on
// the scene.
//
// Honest limits, same as the rest of this splice: the
// cubemap's mip chain is a box-filtered approximation of
// cmgen's roughness convolution (see DynamicCubemap), and
// the face orientation (V-flip) is device-pending — the
// mapping is pinned in the core tests as written. No
// device/emulator exists in this sandbox, so on-screen
// reflections/skybox behaviour is unverified (standing
// fact); what is verified is the core generation and the
// change-detection behaviour.
//
// iOS notes (trap T91-2 — how iOS answers the identity
// gate):
// - The cubemap is rebuilt as a FRESH texture object on
//   every SH-fingerprint move: `update` calls
//   `engine.buildTexture` once per rebuild, and the engine
//   returns a new object each time. The bind side answers
//   with the cycle-91 resolver (`resolveEnvironmentMapBind`,
//   `Texture: AnyObject`, the trunk's Kotlin `===`
//   reference identity verbatim): the same object passed
//   every sync in between costs nothing, a fresh object
//   rebinds. A value-type handle (a UUID, as the normal-map
//   gate uses) would compare equal-by-value and is NOT a
//   substitute here — two different cubemap rebuilds must
//   rebind even if some id happened to match, and the same
//   object must never rebind. The vectors pin both halves:
//   two successive rebuilds produce distinct identities,
//   and the same fingerprint produces no rebuild at all.
// - No Filament Engine / Scene / Texture / Skybox type
//   exists on iOS yet (no Filament world view; first Xcode
//   build pending), so the engine calls travel through
//   `ReflectionsEngine` — closures the Filament-on-Metal
//   view fills in when it lands. The texture and skybox
//   handles are opaque `AnyObject`; the manager never
//   samples the texture itself. The manager never touches
//   the scene: after `update` returns true the caller
//   installs `skybox` on the scene itself; after
//   `uninstall` it installs the returned flat skybox; on
//   `destroy` it nulls the scene skybox first. (Divergence
//   D93.2, closed cycle 557 (Android PR #549): the trunk
//   installs the scene skybox inside `update` before
//   destroying the old one; on iOS the install is the
//   caller's next statement, so the old skybox is now
//   RETIRED, not destroyed, inside `update`/`uninstall`
//   and destroyed by `destroyRetired` — which the caller
//   runs after repointing the scene at `activeSkybox`.
//   The scene therefore never points at a destroyed
//   skybox, even for one statement.)
// - The fingerprint is an input (`Int64`, the trunk's
//   `Long`): iOS has no DynamicSH yet, so the caller
//   supplies `DynamicSH.fingerprint(shIrradiance,
//   iblIntensity)` — quantized SH at 0.002, intensity at
//   0.01 — when the sky model lands. Until then the
//   environment sync passes its own fingerprint value; the
//   gate semantics (same fingerprint → no rebuild, move →
//   rebuild) are the model's, not the fingerprint's.
// - The format check is the trunk's
//   `Texture.isTextureFormatSupported(engine,
//   R11F_G11F_B10F)`, asked once and cached: the engine
//   reports it through `update`'s `formatSupported`
//   parameter, and the manager caches the first answer.
// - The per-face upload path is the Filament 1.81 shape
//   (the face-offsets overload is gone from the 1.81 Java
//   API, and its APIGEN JNI takes the buffer size from the
//   NIO buffer — the 1.53.4 double-shift bug no longer
//   exists). The engine's `buildTexture` owns the upload;
//   `DynamicCubemap.faceBuffer` supplies one face's words
//   at a time for it.
// - `showSun = false` and the omitted intensity are
//   builder contracts on `ReflectionsEngine.buildSkybox`:
//   the view's builder must build the skybox with the sun
//   hidden, as the trunk's `Skybox.Builder().environment
//   (newTexture).showSun(false)` does.
//
// Unverified until a device/CI run proves it: no Filament
// entity for a water prim has ever rendered on screen. No
// Xcode compile — Apple proof pending.

import Foundation

/// The engine calls a `ReflectionsManager` needs — the
/// Filament-on-Metal view fills these in when it lands.
/// `buildSkybox` must build with the sun hidden (showSun
/// false) and no intensity: the sun/moon discs are baked
/// into the cubemap and drawn by the sky dome, and the
/// intensity is ignored while an IndirectLight is set.
struct ReflectionsEngine {
    /// Upload one generated cubemap as a mip-mapped
    /// SAMPLER_CUBEMAP R11F_G11F_B10F texture (one face at
    /// a time; `DynamicCubemap.Cubemap.faceBuffer`
    /// supplies the words). Nil on any failure.
    var buildTexture: (DynamicCubemap.Cubemap) -> AnyObject?
    /// Build a skybox from a cubemap texture. Nil on any
    /// failure.
    var buildSkybox: (AnyObject) -> AnyObject?
    /// Build a flat-colour skybox from linear RGB
    /// (`Lighting.sky`). Nil on any failure.
    var buildFlatSkybox: ([Double]) -> AnyObject?
    /// Destroy a cubemap texture.
    var destroyTexture: (AnyObject) -> Void
    /// Destroy a skybox.
    var destroySkybox: (AnyObject) -> Void
}

/// Dynamic-sky IBL, step 3 — the reflections cubemap and
/// the skybox, regenerated from the resolved sky (the
/// trunk's `ReflectionsManager`, app/.../world).
final class ReflectionsManager {
    /// The cubemap texture feeding IndirectLight.reflections
    /// (and both water binds), or nil while unavailable.
    private(set) var reflections: AnyObject?
    /// The current skybox — the cubemap skybox once
    /// installed, the flat-colour skybox before that. The
    /// caller installs this on the scene after `update`
    /// returns true.
    private(set) var skybox: AnyObject?
    /// The currently owned world skybox (initial flat
    /// colour, cubemap, or uninstalled flat colour) —
    /// the single source of truth a scene restore reads
    /// (Android PR #549 `activeSkybox`, cycle 557). There
    /// is deliberately no second skybox field anywhere.
    var activeSkybox: AnyObject? { skybox }
    /// A replaced skybox, destroyed by `destroyRetired`
    /// once the caller has repointed the scene at
    /// `activeSkybox` (cycle 557: never destroy the
    /// skybox the scene still points at). Bounded to
    /// one: a further transition flushes the previous
    /// retired skybox first, by which time the scene
    /// points at the then-current one.
    private var retiredSkybox: AnyObject?
    /// A replaced reflections cubemap, destroyed once all
    /// consumers have rebound (see `destroyRetired`).
    private var retiredTexture: AnyObject?
    /// The SH fingerprint of the installed cubemap, or nil
    /// before the first build / after teardown.
    private(set) var lastFingerprint: Int64?
    private var formatChecked = false
    private var formatSupportedCached = false

    /// True once a cubemap skybox has replaced the initial
    /// flat-colour skybox.
    var installed: Bool { reflections != nil }

    /// Cubemap rebuilds since creation (surfaced as
    /// `WorldStats.reflectionsRebuilds`).
    private(set) var rebuilds = 0

    /// Takes ownership of the scene skybox from
    /// construction (the flat-colour skybox the world
    /// renderer starts with; destroyed when the first
    /// cubemap skybox installs).
    init(initialSkybox: AnyObject? = nil) {
        skybox = initialSkybox
    }

    /// Applies one environment sample's reflections.
    /// Returns true when the cubemap (and the skybox built
    /// from it) was rebuilt; false when the sky was
    /// unchanged, the format is unsupported, or the build
    /// failed. `fingerprint` is the sample's SH fingerprint
    /// (the same value the IndirectLight rebuild uses, so
    /// the reflections, the skybox and the irradiance SH
    /// all change on the same sync); `skyRadiance` is the
    /// sky function (see `DynamicCubemap.generate`).
    /// `size` is the level-0 edge (64 by default). A
    /// failed build leaves the previous skybox (or the flat
    /// colour) in place and does NOT consume the
    /// fingerprint, so the next sync retries.
    @discardableResult
    func update(
        fingerprint: Int64,
        skyRadiance: (Double, Double, Double) -> (Double, Double, Double),
        size: Int = DynamicCubemap.baseSize,
        formatSupported: Bool,
        engine: ReflectionsEngine
    ) -> Bool {
        if fingerprint == lastFingerprint { return false }
        if !formatChecked {
            formatSupportedCached = formatSupported
            formatChecked = true
        }
        if !formatSupportedCached { return false }
        guard let cubemap = DynamicCubemap.generate(srgbRadiance: skyRadiance, size: size) else { return false }
        guard let newTexture = engine.buildTexture(cubemap) else { return false }
        guard let newSkybox = engine.buildSkybox(newTexture) else {
            engine.destroyTexture(newTexture)
            return false
        }
        // Install: point the manager at the new skybox
        // first, then RETIRE the old skybox (cycle 557) —
        // the caller repoints the scene at `activeSkybox`
        // and calls destroyRetired, which destroys it.
        // Defer destroying the old texture likewise until
        // consumers (water, IndirectLight) have switched.
        let oldSkybox = skybox
        let oldTexture = reflections
        skybox = newSkybox
        reflections = newTexture
        if let retired = retiredSkybox { engine.destroySkybox(retired) }
        retiredSkybox = oldSkybox
        if let retired = retiredTexture { engine.destroyTexture(retired) }
        retiredTexture = oldTexture
        lastFingerprint = fingerprint
        rebuilds += 1
        return true
    }

    /// Destroys a replaced reflections cubemap once all
    /// consumers have rebound.
    func destroyRetired(engine: ReflectionsEngine) {
        if let retired = retiredSkybox { engine.destroySkybox(retired) }
        retiredSkybox = nil
        if let retired = retiredTexture { engine.destroyTexture(retired) }
        retiredTexture = nil
    }

    /// Flag-off path (design §6 "Dynamic sky lighting"):
    /// tears the cubemap skybox and its texture down and
    /// installs a fresh flat-colour skybox from `flatSky`
    /// (`Lighting.sky`), returning it so the caller can
    /// keep calling setColor on it while the flag is off.
    /// Resets the fingerprint, so the next `update` after
    /// the flag comes back on rebuilds from scratch. The
    /// manager keeps owning the returned skybox: a later
    /// `update` destroys it when the first cubemap skybox
    /// installs, exactly as it did the world renderer's
    /// original flat skybox. Nil when the flat skybox
    /// cannot be built — the state is left untouched.
    @discardableResult
    func uninstall(
        flatSky: [Double],
        engine: ReflectionsEngine
    ) -> AnyObject? {
        guard let flat = engine.buildFlatSkybox(flatSky) else { return nil }
        let oldSkybox = skybox
        let oldTexture = reflections
        skybox = flat
        reflections = nil
        // Retire, don't destroy (cycle 557): the caller
        // installs the returned flat skybox on the scene
        // (unless a backdrop overrides the world sky —
        // FilamentHandleLifecyclePolicy.shouldAttachToScene)
        // and destroyRetired destroys the old one.
        if let retired = retiredSkybox { engine.destroySkybox(retired) }
        retiredSkybox = oldSkybox
        if let oldTexture { engine.destroyTexture(oldTexture) }
        // Flush only the retired TEXTURE here; the retired
        // skybox above must survive until the caller has
        // installed the flat skybox and calls destroyRetired.
        if let retired = retiredTexture { engine.destroyTexture(retired) }
        retiredTexture = nil
        lastFingerprint = nil
        return flat
    }

    /// Tears everything down. The caller nulls the scene
    /// skybox first (the manager never touches the scene).
    func destroy(engine: ReflectionsEngine) {
        if let sb = skybox { engine.destroySkybox(sb) }
        skybox = nil
        if let retired = retiredSkybox { engine.destroySkybox(retired) }
        retiredSkybox = nil
        if let tex = reflections { engine.destroyTexture(tex) }
        reflections = nil
        destroyRetired(engine: engine)
        lastFingerprint = nil
    }

    /// Drops every tracked handle WITHOUT destroying it.
    /// Call only when the engine is already gone (view
    /// teardown / logout): the view destroys the textures
    /// at teardown, and this only drops the manager's
    /// references so a dead handle can never rebind into
    /// the next session. Resets the fingerprint and the
    /// rebuild count with it.
    func forget() {
        skybox = nil
        reflections = nil
        retiredSkybox = nil
        retiredTexture = nil
        lastFingerprint = nil
        rebuilds = 0
    }
}
