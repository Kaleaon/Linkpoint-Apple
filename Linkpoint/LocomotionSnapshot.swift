// Linkpoint for iOS — locomotion snapshot feed for the client-side AO (design §14, D261 follow-up).
//
// Mirror cycle 354 of the Android locomotion feed as LANDED in `a60b1d1c`
// (v2.0.0.106 "Linkpoint 2.0.4", remote Linkpoint-Android head `d7557524`):
// - `core/tools/PresenceAndAo.kt` (blob `983ef37b…`, 17,013 B, 454 lines):
//   `ClientAoLocomotionState` (:171–197, `detectSlot()` :181–196) and
//   `ClientAoController.evaluate(profile:locomotion:nowMs:)` (:229).
//   `ClientAoLocomotionState` + `detectSlot()` are NOT redefined here — they
//   already exist in staged cycle-339 `ClientAo.swift` (same names,
//   same fields, same precedence). This file is the FEED that builds
//   that snapshot: the iOS translation of Android's session-side feed.
// - `core/ViewerSession.kt` (blob `f43ea556…`, 6,022 lines):
//   `locomotion: StateFlow<ClientAoLocomotionState>` (:245–247, public);
//   `setMovement(...)` (:5914–5952) publishes the snapshot on every
//   movement call — `isRunning = (fast || _alwaysRun) &&
//   (forward || strafe) != 0` (:5936), `isGroundSitting` from the
//   `SIT_ON_GROUND` control flag (:5948), `isSeated` from
//   `_isSeated` (:5947); `followOwnAvatar()` (:5965–5991) keeps
//   `isSeated` true to the scene graph — `parentId != 0` means
//   seated (:5967), with a pending-sit latch (:5969–5981, 3 s grace
//   `SIT_TRANSITION_GRACE_MS`, 600 ms stand-up latch
//   `STAND_UP_LATCH_MS`) and a `_locomotion` resync (:5982–5984).
//   There is NO base `locomotion` flow on iOS and no iOS session
//   movement push yet — the feed below is built from what iOS HAS
//   (the landed `WorldInputAxes` + the specified avatar flags),
//   not from a session flow that does not exist.
//
// WHAT THIS CLOSES (D354.6): the cycle-339 locomotion-feed gap at
// contract level. Cycle 339's `ClientAoSessionAdapter.locomotionState()` fed
// STAND / WALK / JUMP / CROUCH / TURN from the axes and left
// FLY / HOVER / SIT / GROUND_SIT / RUN unfeedable (no source for
// `isFlying` / `isRunning` / `isSeated` / `isGroundSitting`).
// This leg names the source for each flag and feeds what can be
// fed today — see the feed table in `LocomotionSnapshotFeed`.
// Nothing here invents a session source: every flag whose source
// does not exist yet stays `false` through an explicit,
// call-site-owned store (`AvatarLocomotionFlagsStore`).
//
// iOS parameters honoured:
// - Touch-first, single-window phone/tablet: the feed reads the
//   touch/keyboard/gamepad axes the landed `WorldInputController`
//   already publishes (`WorldInputAxes`, `WorldInput.swift` :887–903);
//   no world viewport, no session push, and no background work is
//   assumed. The ±0.2 threshold is the cycle-339 `ClientAoSessionAdapter` rule
//   (Android's turn threshold) — NOT the 0.01 `hasMotion` deadzone
//   the cycle-339 fork-(b) draft used. The two 339 drafts disagree
//   here; this leg follows the (a) `ClientAoSessionAdapter` draft it wires into
//   (see the landing note's fork table).
// - `isRunning` on Android is `(fast || alwaysRun) && moving`.
//   iOS has no `alwaysRun` preference source and no session
//   `setMovement(fast:)` call yet; the only fast source is the
//   touch joystick's run detent (`axes.runDetent`, cycle-338
//   staged, NOT landed). The feed therefore takes `runDetent`
//   explicitly and ORs it with the avatar store's `isRunning`
//   (default `false`); the missing `alwaysRun` half is a recorded
//   gap (D354.7), not a silent default.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. The feed mapping
// was checked against an independent Python model of the Kotlin
// source (`test-vectors/c354-ios-notecard-locomotion-vectors.py`) only.

import Foundation

/// Avatar-state flags the session owns on Android and the bridge does
/// NOT yet expose on iOS. One struct, all defaulted `false` — the same
/// defaults as `ClientAoLocomotionState` — so a feed built with no avatar
/// information degrades exactly like cycle 339's feed did, and each
/// flag flips on only when its source lands.
///
/// Sources on Android (`ViewerSession.kt`, `a60b1d1c`):
/// - `isFlying`: the `fly` parameter of `setMovement` (:5914–5952).
/// - `isRunning`: `(fast || _alwaysRun) && moving` (:5936).
/// - `isSeated`: scene parenting via `followOwnAvatar` (:5965–5991).
/// - `isGroundSitting`: the `SIT_ON_GROUND` control flag (:5948).
struct AvatarLocomotionFlags: Equatable {
    var isFlying: Bool = false
    var isRunning: Bool = false
    var isSeated: Bool = false
    var isGroundSitting: Bool = false
    /// Airborne posture (Android `inferPostureState`
    /// FALLDOWN/JUMP AvatarAnimation UUIDs, s1795);
    /// no iOS source yet, defaults false.
    var isFalling: Bool = false
    var isJumping: Bool = false
}

/// Call-site-owned holder for `AvatarLocomotionFlags`.
///
/// The world view's sit / fly call sites own the transitions — the
/// same pairing Android does inside `ViewerSession`:
/// - `noteFlying` pairs with the fly toggle (`setMovement(fly:)`).
/// - `noteSeated` pairs with a furniture-sit call; `noteGroundSitting`
///   pairs with `sitOnGround()`; `noteStandUp` pairs with `standUp()`
///   (Android clears the seated state on stand-up with a 600 ms latch,
///   `STAND_UP_LATCH_MS` — the latch itself is session-side and is
///   NOT mirrored here; the flag clear is the contract).
/// Until the world view wires those call sites, every flag stays
/// `false` and the feed behaves exactly like cycle 339's feed.
/// A plain struct (no actor, no ObservableObject) so `ClientAoSessionAdapter`
/// (`@MainActor`) can own one as a `var` and the unit tests can
/// drive it without a host.
struct AvatarLocomotionFlagsStore: Equatable {
    private(set) var flags = AvatarLocomotionFlags()

    mutating func noteFlying(_ flying: Bool) {
        flags.isFlying = flying
    }

    mutating func noteRunning(_ running: Bool) {
        flags.isRunning = running
    }

    mutating func noteSeated(_ seated: Bool) {
        flags.isSeated = seated
    }

    mutating func noteGroundSitting(_ sitting: Bool) {
        flags.isGroundSitting = sitting
    }

    mutating func noteFalling(_ falling: Bool) {
        flags.isFalling = falling
    }

    mutating func noteJumping(_ jumping: Bool) {
        flags.isJumping = jumping
    }

    /// Stand up: clears both seated flags (Android's stand-up path
    /// clears the pending-sit state; the 600 ms latch is session-side).
    mutating func noteStandUp() {
        flags.isSeated = false
        flags.isGroundSitting = false
    }
}

/// Builds the `ClientAoLocomotionState` snapshot the staged-339
/// `ClientAoController.evaluate(profile:locomotion:nowMs:)` consumes
/// (`ClientAoSessionAdapter.evaluateNow`, 1 s ticker + `noteInputChanged` hook).
///
/// Feed table — what feeds today, what stays specified-but-unfed:
///
/// | ClientAoLocomotionState field | iOS source today | Status |
/// |---|---|---|
/// | `forward` / `strafe` / `up` / `turn` | `WorldInputAxes` floats (`moveForward` / `moveStrafe` / `moveUp` / `turnYaw`), collapsed to −1 / 0 / +1 at ±0.2 | FEEDS TODAY (landed axes; same ±0.2 rule as cycle-339 `ClientAoSessionAdapter`) |
/// | `isRunning` | `axes.runDetent` (cycle-338 staged) OR `avatar.isRunning` | FED ONCE 338 LANDS; `false` until then (no `alwaysRun` source — D354.7) |
/// | `isFlying` | `avatar.isFlying`, via `AvatarLocomotionFlagsStore.noteFlying` | SPECIFIED-BUT-UNFED (no bridge/session source; world-view call site pending) |
/// | `isSeated` | `avatar.isSeated`, via `noteSeated` / `noteStandUp` | SPECIFIED-BUT-UNFED (no scene-parenting source; `followOwnAvatar` has no iOS equivalent yet) |
/// | `isGroundSitting` | `avatar.isGroundSitting`, via `noteGroundSitting` / `noteStandUp` | SPECIFIED-BUT-UNFED (no `SIT_ON_GROUND` flag source; `sitOnGround()` call site pending) |
///
/// Consequence, recorded not faked: STAND / WALK / JUMP / CROUCH /
/// TURN_LEFT / TURN_RIGHT trigger from input today; RUN triggers once
/// cycle 338 lands; FLY / HOVER / FLY_UP / FLY_DOWN / SIT /
/// GROUND_SIT cannot trigger until the world view wires the
/// `noteAvatar*` hooks (landing-note §2 patch). The controller and
/// the tests cover all 13 slots; the limitation is at the feed layer
/// only — exactly the cycle-339 limitation, now with named sources.
enum LocomotionSnapshotFeed {
    /// Collapse one landed axis float to a discrete −1 / 0 / +1 dir.
    /// ±0.2 is Android's own turn threshold and the cycle-339
    /// `ClientAoSessionAdapter` rule: `value > 0.2 → 1`, `value < −0.2 → −1`, else 0.
    /// Exactly ±0.2 is 0 (strict comparison, as in `ClientAoSessionAdapter`).
    static func direction(_ value: Float) -> Int {
        if value > 0.2 { return 1 }
        if value < -0.2 { return -1 }
        return 0
    }

    /// Build the snapshot from the live axes plus avatar flags.
    ///
    /// - `runDetent`: the touch joystick's run detent, read from
    ///   `axes.runDetent` once cycle 338 lands. Pass `nil` to fall
    ///   back to `avatar.isRunning` (the pre-338 behaviour, where
    ///   `isRunning` is always `false`). `runDetent` alone never
    ///   produces RUN without motion: `detectSlot()` only consults
    ///   `isRunning` when `forward` or `strafe` is nonzero, which
    ///   is exactly Android's `(fast || alwaysRun) && moving` rule
    ///   with the motion half enforced by the slot detector.
    /// - Turn sign: `turnYaw > 0.2 → turn +1 → TURN_LEFT`, matching
    ///   `ClientAoLocomotionState.detectSlot()` (`turn > 0 → TURN_LEFT`)
    ///   and the cycle-339 `ClientAoSessionAdapter` mapping verbatim. Whether
    ///   positive `turnYaw` is actually a left turn on device is a
    ///   first-device pin (D354.8) — the mapping is inherited, not
    ///   re-derived here.
    static func snapshot(
        axes: WorldInputAxes,
        avatar: AvatarLocomotionFlags = AvatarLocomotionFlags(),
        runDetent: Bool? = nil
    ) -> ClientAoLocomotionState {
        ClientAoLocomotionState(
            forward: direction(axes.moveForward),
            strafe: direction(axes.moveStrafe),
            up: direction(axes.moveUp),
            turn: direction(axes.turnYaw),
            isFlying: avatar.isFlying,
            isRunning: runDetent ?? avatar.isRunning,
            isSeated: avatar.isSeated,
            isGroundSitting: avatar.isGroundSitting,
            isFalling: avatar.isFalling,
            isJumping: avatar.isJumping
        )
    }
}
