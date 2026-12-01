// Linkpoint for iOS — movement prediction + remote interpolation (U-68, mirror cycle 23).
//
// The pure-Swift mirror of the Windows session-179 spec
// (`u68-motion-interpolation-spec.md`, §§0–14) over design §14 U-68:
// forward extrapolation (dead reckoning) from the last update, with
// a phase-out — per frame, each non-static, unselected object
// advances by `pos += (vel + 0.5*(dt−1/45)*accel)*dt` with dt scaled
// by region time dilation. What U-68 is NOT (spec §3, K-U68-1): no
// client-side prediction of your own movement with server
// reconciliation, and no interpolation between ObjectUpdate
// snapshots with a render delay — a snapshot buffer would add 1–2 s
// of visible lag to every remote avatar, because straight-line
// walking avatars get an ObjectUpdate only once every 1–2 s.
//
// iOS parameters honoured (translation, never a copy of the
// Windows/macOS code):
// - Touch input, single-window phone/tablet form factor: the five
//   settings live in their own Motion Smoothing sheet (there is no
//   unified Settings screen in the iOS shell yet — session 361
//   F361.10), the same sheet-per-section pattern as Camera / Text
//   Mode / LOD / Voice moderation / Privacy. SwiftUI Toggle /
//   Stepper, no UIKit. Safe areas / notch are the sheet's own.
// - Sandbox: Application Support is app-private storage — the
//   per-account file (M3 shape below) never leaves the sandbox.
// - No background execution: the file is read at login while the
//   app is foregrounded, written on every settings edit while the
//   app is foregrounded; the once-per-login push happens in
//   `finishLogin`, never in the background.
// - Strict app lifecycle: the frame tick is a render-time
//   transform, not stored scene state — when the viewport is
//   hidden no frame is rendered and no tick is needed, so nothing
//   is drawn from stale predictions (spec §5).
//
// What this file does NOT do (the base half is unlanded):
// - No `lp_motion_tick` call exists yet: linkpoint-base has no
//   U-68 surface in commonMain (no MotionState, no per-frame tick,
//   no interpolation settings, no VelocityInterpolateOn/Off
//   messages, no time-dilation input — spec §0), so the bridge's
//   `requestMotionTick()` is a labelled seam — it records
//   `.pendingBase` and ticks nothing, never faking a live tick.
// - No engine-side prediction is built here: the core owns
//   `MotionState` per object and the pure `predict(state, now,
//   dt, timeDilation)` (spec §5); the pure functions below are the
//   shell-side mirror of that formula, verified against the
//   spec's §10 goldens — they are not a second prediction engine.
// - No sim-side toggle message send: flipping
//   `VelocityInterpolate` sends a reliable
//   `VelocityInterpolateOn`/`Off` message only after the sim-side
//   effect is verified by packet capture against the local
//   OpenSim (spec §8, D-U68-7, G-U68-5) — until that verification
//   lands the toggle drives the client-side static only, and this
//   file says so instead of pretending the message is proven.
// - No snapshot buffer, no render delay, no own-movement
//   prediction (D-U68-2, D-U68-8): own avatar stays
//   server-echo-only, ever — there is no function here that
//   predicts the agent position, and none may be added.
// - No §12 open item is decided here: taper curve shape (O-U68-4),
//   tick-vs-predict-on-read (O-U68-2), the public clock accessor
//   (O-U68-3), the On/Off send gate (O-U68-5), omega wire location
//   + terse velocity unpacking (O-U68-6), Z-clamp height source +
//   region-edge clip (O-U68-7), camera smoothing home (O-U68-8).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the bridge's `requestMotionTick()` maps
// to the proposed `lp_motion_tick(session)` (spec §8 — proposed
// only, the header freeze stands at 152 until a claim lands it),
// and the settings JSON keys below are the spec §8 getter's
// snake_case names (`phase_out` abbreviates
// `InterpolationPhaseOut`); the core's setting keys keep the full
// viewer names. The tick takes NO `now` argument (D-U68-7) — the
// core owns the clock via `animationNow()`, currently private
// (O-U68-3). This file itself needs no framework and is the part
// that can be checked here (brace/paren scan + the doc's test
// vectors).

import Foundation

/// The five U-68 settings, under their viewer names — never
/// renamed, never paraphrased (spec §2) — with the shipped
/// defaults from official viewer 26.5 / Firestorm 7.2.5.
struct MotionInterpolationSettings: Equatable {

    /// Extrapolate object motion from the last packet based on
    /// received velocity. Default ON (1).
    var velocityInterpolate: Bool = true

    /// Extrapolate object position along the velocity vector based
    /// on ping delay. Default OFF (0) — and it stays off unless
    /// the user turns it on; the shell never enables it silently
    /// "for smoothness" (spec §2).
    var pingInterpolate: Bool = false

    /// How long to extrapolate object motion after the last packet
    /// received, in seconds. Default 3.
    var interpolationTime: Double = 3.0

    /// Seconds to phase out interpolated motion. Default 1.
    var phaseOut: Double = 1.0

    /// How long to extrapolate object motion after crossing
    /// regions, in seconds. Default 1.
    var regionCrossingTime: Double = 1.0

    /// The shipped defaults (spec §2). A fresh install has no
    /// file, and the absence IS the default.
    static let `default` = MotionInterpolationSettings()

    /// The NumberBox validation rule (spec §2): any finite,
    /// non-negative number. The shell invents no max — the
    /// effective behaviour caps live in the core (§3): a
    /// user-entered `InterpolationTime` of 30 s still stops
    /// extrapolating at 3 s of silence, because the core's phase
    /// table, not the setting, is the authority on the stop.
    static func isValidNumber(_ value: Double) -> Bool {
        value.isFinite && value >= 0
    }

    /// The flat JSON the spec §8 getter returns (snake_case of the
    /// viewer setting names; `phase_out` abbreviates
    /// `InterpolationPhaseOut` — the mapping is this table, not a
    /// guess). Field order is fixed: velocity, ping, time,
    /// phase-out, region-crossing.
    func jsonString() -> String {
        "{\"velocity_interpolate\": \(velocityInterpolate ? "true" : "false"), " +
        "\"ping_interpolate\": \(pingInterpolate ? "true" : "false"), " +
        "\"interpolation_time\": \(MotionInterpolation.jsonNumber(interpolationTime)), " +
        "\"phase_out\": \(MotionInterpolation.jsonNumber(phaseOut)), " +
        "\"region_crossing_time\": \(MotionInterpolation.jsonNumber(regionCrossingTime))}"
    }
}

/// A 3-vector of Doubles, for the predict / ping-advance
/// formulas. Plain struct, no simd import — the formulas are
/// arithmetic, and the shell mirror must not depend on a
/// framework that does not exist on this VM.
struct MotionVector3: Equatable {
    var x: Double
    var y: Double
    var z: Double

    static let zero = MotionVector3(x: 0, y: 0, z: 0)

    static func + (lhs: MotionVector3, rhs: MotionVector3) -> MotionVector3 {
        MotionVector3(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    static func * (lhs: MotionVector3, rhs: Double) -> MotionVector3 {
        MotionVector3(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs)
    }

    static func * (lhs: Double, rhs: MotionVector3) -> MotionVector3 {
        rhs * lhs
    }
}

/// The extrapolation phase for a time-since-last-update `t`
/// (spec §3, the INTENDED mapping — D-U68-1). Linden's shipped
/// code assigns the settings crossed (phase-out gets 3, max gets
/// 1), so shipped viewers extrapolate at full strength for 3 s
/// then stop dead and the taper is dead code; Linkpoint tapers
/// from 1 s and stops at 3 s. The taper curve shape between the
/// boundaries is the core claim's pin (O-U68-4) — this enum
/// asserts the boundaries only, never a curve.
enum MotionPhase: Equatable {
    /// Full-strength extrapolation (strength 1.0).
    case full
    /// Tapering (strength strictly decreasing with `t`, spec
    /// §10 T11) — the shape is O-U68-4, never asserted here.
    case tapering
    /// Hard stop — no runaway, no drift (spec §10 T14).
    case stopped
}

/// Why extrapolation is blocked for one object at one tick
/// (spec §3 scope guards, enforced in the core, restated here
/// so the shell never asks for an exception).
enum MotionBlockReason: Equatable {
    /// `VelocityInterpolate` is off — which also stops
    /// `llTargetOmega` wheels and spinners (spec §2).
    case interpolationDisabled
    /// The user has selected the object — it sits exactly where
    /// the last update put it (spec §10 T17).
    case selected
    /// A static object is never extrapolated (spec §10 T18).
    case staticObject
    /// The circuit is dead or blocked — extrapolation stops dead
    /// at once (spec §10 T19).
    case circuitDead
    /// Past the `InterpolationTime` cap (spec §10 T14).
    case pastCap
    /// Past `RegionCrossingInterpolationTime` after a region
    /// crossing, even if `InterpolationTime` would allow more
    /// (spec §10 T15).
    case pastRegionCrossing
}

enum MotionInterpolation {

    /// `PHYSICS_TIMESTEP = 1/45 s` (spec §3): the velocity in an
    /// update is the *average* velocity of the last physics
    /// timestep, not the final velocity, so the half-step
    /// correction in `predict` matters.
    static let physicsTimestep: Double = 1.0 / 45.0

    /// The capabilities key for the whole section (spec §4,
    /// D-U68-5): one key, `motion_interpolation`, `false` in M2
    /// and `true` at the U-68 milestone with a live session. The
    /// five settings live or die together, because the core's
    /// MotionState + tick land as one chunk — per-setting keys are
    /// not offered.
    static let capabilityKey = "motion_interpolation"

    /// The M2 capability value: `false`. The 3D view does not
    /// exist yet, the core has no tick, and no setting is live.
    static let capabilityAvailableInM2 = false

    /// The toggle's help line, verbatim (spec §2). Do not soften
    /// it to "may affect animations".
    static let velocityInterpolateHelpLine =
        "Turning this off also stops llTargetOmega wheels and spinners."

    /// The M2 honest line under the sub-section header (spec §4).
    static let m2HonestLine = "Motion smoothing arrives with the 3D view (M3)."

    /// The effective frame dt: the real frame interval scaled by
    /// region time dilation (spec §3/§5, survey F340.1). The
    /// dilation value arrives on the slower SimStats/heartbeat
    /// path, so a sudden sim slowdown still outruns the
    /// correction (G-U68-6); before the first SimStats the
    /// Diagnostics TIME DILATION card shows "—", never a stale
    /// dilation as current.
    static func effectiveFrameDt(frameDuration: Double, timeDilation: Double) -> Double {
        frameDuration * timeDilation
    }

    /// The forward-extrapolation step (survey F340.1, spec §3):
    /// `new_pos = pos + (vel + 0.5·(dt − 1/45)·accel)·dt`,
    /// `new_v = vel + accel·dt`, with `dt` the dilation-scaled
    /// frame interval. The caller passes the *last* position and
    /// velocity; the returned position is the predicted render
    /// position for this frame, the returned velocity is the
    /// velocity to carry into the next frame. The half-step term
    /// is the discriminator (spec §10 T2): a naive
    /// `vel·dt + 0.5·accel·dt²` gives 2.5, not 2.488889.
    static func predict(
        position: MotionVector3,
        velocity: MotionVector3,
        acceleration: MotionVector3,
        frameDuration: Double,
        timeDilation: Double
    ) -> (position: MotionVector3, velocity: MotionVector3) {
        let dt = effectiveFrameDt(frameDuration: frameDuration, timeDilation: timeDilation)
        let halfStep = 0.5 * (dt - physicsTimestep)
        let newPosition = position + (velocity + acceleration * halfStep) * dt
        let newVelocity = velocity + acceleration * dt
        return (newPosition, newVelocity)
    }

    /// The phase for a time-since-last-update `t`, in terms of
    /// the settings, not hardcoded constants (spec §3): full
    /// strength while `t` is within the taper start, tapering
    /// until `InterpolationTime`, hard stop at or past it. The
    /// taper start is clamped to `min(phaseOut,
    /// interpolationTime)` (spec §8): a `phaseOut` larger than
    /// `interpolationTime` does not resurrect the swap.
    static func phase(elapsed: Double, settings: MotionInterpolationSettings) -> MotionPhase {
        if elapsed >= settings.interpolationTime { return .stopped }
        let taperStart = min(settings.phaseOut, settings.interpolationTime)
        if elapsed <= taperStart { return .full }
        return .tapering
    }

    /// The ping-interpolation advance (survey F340.4, spec §2):
    /// a freshly received position is advanced by
    /// `velocity × 0.5 × dilation × (ping + one frame)` at apply
    /// time. Ping interpolation is OFF by default and advances
    /// nothing while off — the caller gates on
    /// `settings.pingInterpolate`; this function is the formula,
    /// not the gate.
    static func pingAdvance(
        velocity: MotionVector3,
        pingSeconds: Double,
        timeDilation: Double,
        frameDuration: Double
    ) -> MotionVector3 {
        let delay = 0.5 * timeDilation * (pingSeconds + frameDuration)
        return velocity * delay
    }

    /// Angular-velocity rotation for one frame (spec §10 T9/T16):
    /// `llTargetOmega` wheels and spinners keep rotating after
    /// their translation phase-out — the official code
    /// deliberately does not kill angular velocity on phase-out
    /// (`llviewerobject.cpp:2598` comment). Attachments get
    /// angular velocity only (spec §3). Disabling
    /// `VelocityInterpolate` stops them (spec §2).
    static func omegaRotation(omega: Double, frameDuration: Double) -> Double {
        omega * frameDuration
    }

    /// The scope-guard decision for one object at one tick (spec
    /// §3, §10 T13/T17–T19): nil means extrapolation may proceed;
    /// a reason means it stops dead. The order is the spec's
    /// order — the toggle first, then selection, then static,
    /// then the circuit, then the caps. A zero-velocity update
    /// halts extrapolation at once (T13): the caller reports that
    /// as `.pastCap` with `elapsed` at the cap, never as a coast.
    static func blockedReason(
        velocityInterpolate: Bool,
        isSelected: Bool,
        isStatic: Bool,
        circuitAlive: Bool,
        elapsed: Double,
        settings: MotionInterpolationSettings,
        secondsSinceRegionCrossing: Double?
    ) -> MotionBlockReason? {
        if !velocityInterpolate { return .interpolationDisabled }
        if isSelected { return .selected }
        if isStatic { return .staticObject }
        if !circuitAlive { return .circuitDead }
        if let sinceCrossing = secondsSinceRegionCrossing,
           sinceCrossing >= settings.regionCrossingTime {
            return .pastRegionCrossing
        }
        if elapsed >= settings.interpolationTime { return .pastCap }
        return nil
    }

    /// JSON number formatting for `jsonString()`: whole seconds
    /// print as `3` — the spec §8 getter example writes `3.0`,
    /// and the shell keeps the `.0` so a reader never mistakes a
    /// duration for a count.
    static func jsonNumber(_ value: Double) -> String {
        if value == value.rounded() {
            return "\(Int(value)).0"
        }
        return "\(value)"
    }
}

/// The result of a frame-tick request (spec §5). There is no core
/// function to call until the U-68 base claim lands — `.pendingBase`
/// is the honest answer while the session exists, never a faked
/// tick.
enum MotionTickResult: Equatable {
    /// No session exists — nothing to tick (pre-login).
    case noSession
    /// A session exists but the core has no `lp_motion_tick` yet
    /// (no U-68 surface in base, O-U68-3 clock accessor unlanded)
    /// — the Filament render loop will call once per rendered
    /// frame once the call exists.
    case pendingBase
    /// The core tick ran for this frame.
    case ticked
}

/// The per-account motion-interpolation settings file — M3 SHAPE
/// ONLY. The shell owns the file, the core owns the settings
/// (the CameraPresetStore / VoiceProcessingSettingsStore pattern):
/// the file holds the `# linkpoint-motion-interpolation v1` text
/// the core's serializer defines once the base half lands. NO
/// CALLER EXISTS IN M2: the bridge never calls `load` or `save`
/// in this milestone — a disabled control that writes a settings
/// file is a fake control (spec §4, D-U68-4), so the five rows
/// show the shipped defaults as display values only and no file
/// is written until the section goes live. When the U-68
/// milestone lands, the section becomes live and the shell
/// persists the values in this store + pushes them to the core
/// once per login (the U-67 push pattern: once, always, even
/// when default).
enum MotionInterpolationStore {

    /// The file name inside the account directory. The format
    /// version lives inside the file (`#
    /// linkpoint-motion-interpolation v1`), not in the name — a
    /// v2 format, if one ever lands, reuses this file.
    static let fileName = "motion-interpolation.txt"

    /// The file header line.
    static let fileHeader = "# linkpoint-motion-interpolation v1"

    /// The settings keys, snake_case of the viewer names (spec
    /// §8 getter table); `phase_out` abbreviates
    /// `InterpolationPhaseOut`. The core's setting keys keep the
    /// full viewer names; the mapping is this table, not a guess.
    static let velocityKey = "velocity_interpolate"
    static let pingKey = "ping_interpolate"
    static let interpolationTimeKey = "interpolation_time"
    static let phaseOutKey = "phase_out"
    static let regionCrossingTimeKey = "region_crossing_time"

    /// The account's motion directory:
    /// Application Support/linkpoint/motion/<grid>_<name>/.
    static func settingsDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("motion", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's settings file URL.
    static func settingsURL(gridKey: String, name: String) -> URL? {
        settingsDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account has a settings file on disk. In M2
    /// this is always false — no file is ever written — and the
    /// view never calls it to justify a control.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's settings file, or nil when there is no
    /// file (the bridge then uses the shipped defaults). A file
    /// that cannot be decoded as UTF-8, or whose values are
    /// absent/unparseable/out of range, fails safe to the
    /// defaults — a bad file can never silently turn motion
    /// smoothing off or stretch the cap.
    static func load(gridKey: String, name: String) -> MotionInterpolationSettings? {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return settings(from: text)
    }

    /// Parse v1 file text. Returns nil when any present value is
    /// unparseable or out of range; absent keys keep the shipped
    /// default, so a future v1 extension never breaks an old
    /// reader. Unknown lines are ignored.
    static func settings(from text: String) -> MotionInterpolationSettings? {
        var settings = MotionInterpolationSettings.default
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case velocityKey:
                if value == "true" { settings.velocityInterpolate = true }
                else if value == "false" { settings.velocityInterpolate = false }
                else { return nil }
            case pingKey:
                if value == "true" { settings.pingInterpolate = true }
                else if value == "false" { settings.pingInterpolate = false }
                else { return nil }
            case interpolationTimeKey, phaseOutKey, regionCrossingTimeKey:
                guard let number = Double(value),
                      MotionInterpolationSettings.isValidNumber(number) else {
                    return nil
                }
                if key == interpolationTimeKey { settings.interpolationTime = number }
                else if key == phaseOutKey { settings.phaseOut = number }
                else { settings.regionCrossingTime = number }
            default:
                continue
            }
        }
        return settings
    }

    /// Serialize settings as v1 file text.
    static func serialize(_ settings: MotionInterpolationSettings) -> String {
        "\(fileHeader)\n" +
        "\(velocityKey)=\(settings.velocityInterpolate ? "true" : "false")\n" +
        "\(pingKey)=\(settings.pingInterpolate ? "true" : "false")\n" +
        "\(interpolationTimeKey)=\(MotionInterpolation.jsonNumber(settings.interpolationTime))\n" +
        "\(phaseOutKey)=\(MotionInterpolation.jsonNumber(settings.phaseOut))\n" +
        "\(regionCrossingTimeKey)=\(MotionInterpolation.jsonNumber(settings.regionCrossingTime))\n"
    }

    /// Save settings as the account's settings file, creating the
    /// account directory when needed. Returns false when the save
    /// failed — the bridge reports it instead of pretending the
    /// save landed. M2 NOTE: no caller — see the enum header.
    @discardableResult
    static func save(_ settings: MotionInterpolationSettings, gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let directory = settingsDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try serialize(settings).write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// The shared sanitizer: letters/digits/`-_.` survive, anything
    /// else (including `/` and `\`) becomes `_`. This is what stops
    /// a grid key or avatar name like `../../x` from escaping the
    /// account directory.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}
