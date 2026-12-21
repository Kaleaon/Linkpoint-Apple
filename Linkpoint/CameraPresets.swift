// Linkpoint for iOS — camera presets + LEAP-style camera API (U-61, design §14).
//
// Swift-side mirror of the base `CameraPreset` / `CameraPresetSettings`
// / `CameraState` / `LeapCameraApi` (core/scene/Camera.kt +
// core/scene/LeapCamera.kt, base remote main fe95aaba). The core owns
// the preset values, the resolve math, the settings format, and the
// LEAP reply shape; the shell mirrors them in Swift so the preset
// picker and the live-camera drive work without a round-trip through
// Kotlin types on every frame, and pushes/applies through the session
// verbs in SessionBridge.
//
// Pinned values, verbatim from the base (official viewer preset files
// at cf586871 + Penny Patton over-the-shoulder, Inara tutorial table):
// - Front View: camera (2.2, 0, 0), focus (0, 0, 0)
// - Rear View:  camera (-3.0, 0, 0.75), focus (1.0, 0, 1.0)
// - Side View:  camera (-1.0, 0.7, 0.5), focus (1.5, 0.7, 1.0)
// - Over the Shoulder L/C/R: camera (-2.0, ±0.4/0, -0.2), focus
//   (0.9, ±0.7/0, 0.2), offsetScale 1.5
// - FoV 1.047197551 rad (60°), zoomFraction 0.90322577953338623,
//   offsetScale 1.0. Default active preset "Rear View".
//
// Resolve math (official viewer 26.5.1, llagentcamera.cpp
// calcCameraPositionTargetGlobal): camera offset × zoomFraction ×
// offsetScale, rotated into the avatar frame; focus offset unscaled.
// Offsets are in the avatar's frame: x = forward (negative = behind),
// y = side (positive = left), z = up.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the Swift mirror here is pure Swift and
// needs no framework types. The bridge's `toBase()` / `init(base:)`
// conversions (see CameraPresetValue) DO touch the framework:
// `CameraPreset` / `CameraPresetSettings` / `CameraState` / `Vec3` /
// `Quat` / `CameraOffset` constructors take every parameter
// explicitly (Kotlin default arguments do not cross into Swift),
// Kotlin Float maps to Swift Float, Kotlin List<CameraPreset> to
// Swift [CameraPreset]. The nested `CameraMode` enum spelling and the
// `StateFlow.value` reads are TODO(first-Xcode-build) pins in
// SessionBridge, not here.
//
// Honest limits (never faked, never invented):
// - The camera floater + FoV slider are shell-side follow-up — this
//   chunk is the preset picker + custom save/apply/delete/reset +
//   live-camera drive wiring + LEAP read-out. FoV is shown read-only.
// - The LEAP transport (child process, stdin/stdout LLSD pumps) does
//   not exist in core or here — `LeapCameraReply` is the read-out
//   surface only, surfaced read-only.
// - Kokua's five extra presets (Left/Right/Top/FPS/Nearer) are
//   UNPINNED in core — no values are invented here either.
// - The orbit controller is U-66's job; `CameraModeValue.orbit`
//   exists as a mode value only.
// - The viewer's live camera adds mThirdPersonHeadOffset on top of
//   the frame centre; the core (and this mirror) resolve from the
//   avatar root position — the shell refines with head height once
//   the renderer knows it.

import Foundation

// MARK: - Small vector/quaternion math (mirror of core/scene/Math.kt)

// NOTE: these are named CameraVec3 / CameraQuat (not Vec3 / Quat) so
// they never collide with the framework's exported `linkpoint_base`
// types once the XCFramework is linked.

/// A 3-component float vector — the Swift mirror of core `Vec3`.
struct CameraVec3: Equatable, Sendable {
    var x: Float
    var y: Float
    var z: Float

    static let zero = CameraVec3(x: 0, y: 0, z: 0)

    static func + (a: CameraVec3, b: CameraVec3) -> CameraVec3 {
        CameraVec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
    }

    static func - (a: CameraVec3, b: CameraVec3) -> CameraVec3 {
        CameraVec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
    }

    static func * (v: CameraVec3, s: Float) -> CameraVec3 {
        CameraVec3(x: v.x * s, y: v.y * s, z: v.z * s)
    }

    static func += (lhs: inout CameraVec3, rhs: CameraVec3) {
        lhs = lhs + rhs
    }

    static func *= (lhs: inout CameraVec3, rhs: Float) {
        lhs = lhs * rhs
    }

    func dot(_ o: CameraVec3) -> Float {
        x * o.x + y * o.y + z * o.z
    }

    func cross(_ o: CameraVec3) -> CameraVec3 {
        CameraVec3(
            x: y * o.z - z * o.y,
            y: z * o.x - x * o.z,
            z: x * o.y - y * o.x
        )
    }

    func length() -> Float {
        sqrt(dot(self))
    }

    func normalized() -> CameraVec3 {
        let l = length()
        return l > 1e-12 ? self * (1 / l) : CameraVec3(x: 0, y: 0, z: 1)
    }
}

/// A quaternion — the Swift mirror of core `Quat` (x, y, z, w).
struct CameraQuat: Equatable {
    var x: Float
    var y: Float
    var z: Float
    var w: Float

    static let identity = CameraQuat(x: 0, y: 0, z: 0, w: 1)

    /// Rotation about the Z axis — the avatar body yaw.
    static func aroundZ(_ angle: Float) -> CameraQuat {
        CameraQuat(x: 0, y: 0, z: sin(angle / 2), w: cos(angle / 2))
    }

    /// Rotates `v` by this quaternion — the core `Quat.rotate`
    /// formula (u × v × 2, verbatim).
    func rotate(_ v: CameraVec3) -> CameraVec3 {
        let u = CameraVec3(x: x, y: y, z: z)
        let t = u.cross(v) * 2
        return v + t * w + u.cross(t)
    }

    /// Conjugate of this quaternion (-x, -y, -z, w) — equals the inverse
    /// for unit quaternions.
    var conjugated: CameraQuat {
        CameraQuat(x: -x, y: -y, z: -z, w: w)
    }

    /// Rotates `v` by the inverse (conjugate) of this unit quaternion.
    func unrotate(_ v: CameraVec3) -> CameraVec3 {
        conjugated.rotate(v)
    }

    /// The quaternion rotating +X onto the `target` direction from
    /// `eye`, with +Z mapped onto the `up` component — the core
    /// `CameraState.lookAt`, Shepperd's method, ported verbatim.
    /// Degenerate (eye == target) returns identity.
    static func lookAt(eye: CameraVec3, target: CameraVec3, up: CameraVec3 = CameraVec3(x: 0, y: 0, z: 1)) -> CameraQuat {
        let forward = target - eye
        if forward.length() < 1e-6 { return .identity }
        let f = forward.normalized()
        let up0: CameraVec3 = abs(f.z) > 0.999 ? CameraVec3(x: 0, y: 1, z: 0) : up
        // Orthonormal basis: x = forward, z = up component, y = left.
        let z = (up0 - f * f.dot(up0)).normalized()
        let y = z.cross(f)
        // Rotation matrix with columns [f | y | z], Shepperd's method.
        let m00 = f.x; let m01 = y.x; let m02 = z.x
        let m10 = f.y; let m11 = y.y; let m12 = z.y
        let m20 = f.z; let m21 = y.z; let m22 = z.z
        let trace = m00 + m11 + m22
        if trace > 0 {
            let s = sqrt(trace + 1) * 2
            return CameraQuat(x: (m21 - m12) / s, y: (m02 - m20) / s, z: (m10 - m01) / s, w: 0.25 * s)
        } else if m00 > m11 && m00 > m22 {
            let s = sqrt(1 + m00 - m11 - m22) * 2
            return CameraQuat(x: 0.25 * s, y: (m01 + m10) / s, z: (m02 + m20) / s, w: (m21 - m12) / s)
        } else if m11 > m22 {
            let s = sqrt(1 + m11 - m00 - m22) * 2
            return CameraQuat(x: (m01 + m10) / s, y: 0.25 * s, z: (m12 + m21) / s, w: (m02 - m20) / s)
        } else {
            let s = sqrt(1 + m22 - m00 - m11) * 2
            return CameraQuat(x: (m02 + m20) / s, y: (m12 + m21) / s, z: 0.25 * s, w: (m10 - m01) / s)
        }
    }
}

// MARK: - Camera mode

/// Which camera mode the camera is in — the Swift mirror of core
/// `CameraMode`. Mouselook is a mode, not a preset (D56.4).
enum CameraModeValue: String, Equatable {
    /// Third-person follow camera — the preset-resolvable mode.
    case thirdPerson
    /// First-person camera at the avatar's head.
    case mouselook
    /// Free-fly camera (not attached to the avatar).
    case flycam
    /// Orbit camera around a focus point — controller is U-66's job.
    case orbit
}

// MARK: - Camera state

/// The camera's state of record — the Swift mirror of core
/// `CameraState`: position and focus in agent (region) coordinates,
/// orientation as a quaternion, vertical field of view in radians,
/// and the mode.
struct CameraStateValue: Equatable {
    var position: CameraVec3
    var rotation: CameraQuat
    var focus: CameraVec3
    var fovRadians: Float
    var mode: CameraModeValue
}

// MARK: - Camera preset

/// One camera preset — the Swift mirror of core `CameraPreset`.
struct CameraPresetValue: Equatable, Identifiable {
    var name: String
    var cameraOffset: CameraVec3
    var focusOffset: CameraVec3
    var fovRadians: Float
    var offsetScale: Float
    var zoomFraction: Float

    var id: String { name }

    init(
        name: String,
        cameraOffset: CameraVec3,
        focusOffset: CameraVec3,
        fovRadians: Float = CameraPresetValue.defaultFovRadians,
        offsetScale: Float = CameraPresetValue.defaultOffsetScale,
        zoomFraction: Float = CameraPresetValue.defaultZoomFraction
    ) {
        self.name = name
        self.cameraOffset = cameraOffset
        self.focusOffset = focusOffset
        self.fovRadians = fovRadians
        self.offsetScale = offsetScale
        self.zoomFraction = zoomFraction
    }

    /// The official `CameraAngle` — 60° in radians (F32 value from
    /// the preset files).
    static let defaultFovRadians: Float = 1.047197551
    /// The official `CameraOffsetScale` default.
    static let defaultOffsetScale: Float = 1.0
    /// The official `CameraZoomFraction` from the preset files.
    static let defaultZoomFraction: Float = 0.90322577953338623

    /// The default active preset — the official `PresetCameraActive`
    /// default.
    static let defaultActiveName = "Rear View"

    /// Front View — official preset file `Front.xml` at cf586871.
    static let front = CameraPresetValue(
        name: "Front View",
        cameraOffset: CameraVec3(x: 2.2, y: 0, z: 0),
        focusOffset: CameraVec3(x: 0, y: 0, z: 0)
    )

    /// Rear View — official preset file `Rear.xml` at cf586871.
    static let rear = CameraPresetValue(
        name: "Rear View",
        cameraOffset: CameraVec3(x: -3.0, y: 0, z: 0.75),
        focusOffset: CameraVec3(x: 1.0, y: 0, z: 1.0)
    )

    /// Side View — official preset file `Side.xml` at cf586871.
    static let side = CameraPresetValue(
        name: "Side View",
        cameraOffset: CameraVec3(x: -1.0, y: 0.7, z: 0.5),
        focusOffset: CameraVec3(x: 1.5, y: 0.7, z: 1.0)
    )

    /// Over the shoulder, left — Penny Patton (Inara tutorial), scale 1.5.
    static let overShoulderLeft = CameraPresetValue(
        name: "Over the Shoulder — Left",
        cameraOffset: CameraVec3(x: -2.0, y: 0.4, z: -0.2),
        focusOffset: CameraVec3(x: 0.9, y: 0.7, z: 0.2),
        offsetScale: 1.5
    )

    /// Over the shoulder, centre — Penny Patton (Inara tutorial), scale 1.5.
    static let overShoulderCentre = CameraPresetValue(
        name: "Over the Shoulder — Centre",
        cameraOffset: CameraVec3(x: -2.0, y: 0, z: -0.2),
        focusOffset: CameraVec3(x: 0.9, y: 0, z: 0.2),
        offsetScale: 1.5
    )

    /// Over the shoulder, right — Penny Patton (Inara tutorial), scale 1.5.
    static let overShoulderRight = CameraPresetValue(
        name: "Over the Shoulder — Right",
        cameraOffset: CameraVec3(x: -2.0, y: -0.4, z: -0.2),
        focusOffset: CameraVec3(x: 0.9, y: -0.7, z: 0.2),
        offsetScale: 1.5
    )

    /// The six value-pinned built-ins (3 official + 3 Penny Patton).
    static let builtIns: [CameraPresetValue] = [
        .front, .rear, .side,
        .overShoulderLeft, .overShoulderCentre, .overShoulderRight,
    ]

    /// Looks a built-in up by name (exact, then case-insensitive).
    static func builtInByName(_ name: String) -> CameraPresetValue? {
        builtIns.first { $0.name == name }
            ?? builtIns.first { $0.name.lowercased() == name.lowercased() }
    }

    /// Resolves the preset into a `CameraStateValue` for an avatar
    /// at `avatarPosition` facing `avatarRotation` — the viewer's
    /// third-person math: focus = avatar position + rotated focus
    /// offset; camera = focus + rotated camera offset ×
    /// zoomFraction × offsetScale; the camera looks at the focus.
    func resolve(avatarPosition: CameraVec3, avatarRotation: CameraQuat) -> CameraStateValue {
        let focus = avatarPosition + avatarRotation.rotate(focusOffset)
        let offset = avatarRotation.rotate(cameraOffset * (zoomFraction * offsetScale))
        let position = focus + offset
        return CameraStateValue(
            position: position,
            rotation: CameraQuat.lookAt(eye: position, target: focus),
            focus: focus,
            fovRadians: fovRadians,
            mode: .thirdPerson
        )
    }
}

// MARK: - Preset settings (the per-account file format)

// The settings: the active preset name plus the user's custom
// presets. Per-account; the shell owns the file, the core owns the
// format (D56.5 pattern). A custom may share a built-in's name —
// that replaces the built-in (the official Save floater permits
// it); `reset()` restores the built-ins and drops the customs.
// Built-ins cannot be deleted, only replaced and reset.
struct CameraPresetSettingsValue: Equatable {
    var activeName: String
    var customs: [CameraPresetValue]

    static let `default` = CameraPresetSettingsValue(
        activeName: CameraPresetValue.defaultActiveName,
        customs: []
    )

    /// The default camera state: Rear View at the origin, facing +X.
    static let defaultState: CameraStateValue =
        CameraPresetValue.rear.resolve(
            avatarPosition: .zero, avatarRotation: .identity
        )

    init(activeName: String = CameraPresetValue.defaultActiveName, customs: [CameraPresetValue] = []) {
        self.activeName = activeName
        self.customs = customs
    }

    /// The active preset: custom override first, then built-in,
    /// then Rear View.
    func activePreset() -> CameraPresetValue {
        customs.first { $0.name == activeName }
            ?? CameraPresetValue.builtInByName(activeName)
            ?? .rear
    }

    /// Looks any preset up by name (custom override first, then
    /// built-in).
    func presetByName(_ name: String) -> CameraPresetValue? {
        customs.first { $0.name == name }
            ?? CameraPresetValue.builtInByName(name)
    }

    /// Stores a custom preset (replaces a custom of the same name,
    /// or a built-in by name).
    func withCustom(_ preset: CameraPresetValue) -> CameraPresetSettingsValue {
        CameraPresetSettingsValue(
            activeName: activeName,
            customs: customs.filter { $0.name != preset.name } + [preset]
        )
    }

    /// Drops a custom preset by name; built-ins are unaffected.
    func withoutCustom(_ name: String) -> CameraPresetSettingsValue {
        CameraPresetSettingsValue(
            activeName: activeName,
            customs: customs.filter { $0.name != name }
        )
    }

    /// Restores the defaults: Rear View active, no customs.
    func reset() -> CameraPresetSettingsValue {
        .default
    }

    /// Resolves the active preset for an avatar at
    /// `avatarPosition` facing `avatarRotation`.
    func resolve(avatarPosition: CameraVec3, avatarRotation: CameraQuat) -> CameraStateValue {
        activePreset().resolve(avatarPosition: avatarPosition, avatarRotation: avatarRotation)
    }

    // MARK: - The `# linkpoint-camera-presets v1` format

    /// Serializes to the shell's per-account file format — the same
    /// bytes the core's `CameraPresetSettings.serialize()` produces
    /// (verified by the round-trip vectors in
    /// docs/CAMERA-PRESETS-IOS.md). When a session is live the
    /// bridge prefers the core's own `cameraPresetSettingsText()`
    /// for the file; this mirror is what the picker edits offline
    /// and what the vectors verify.
    func serialize() -> String {
        var text = "# linkpoint-camera-presets v1\n"
        text += "active=\(activeName)\n"
        for preset in customs {
            text += "[preset \"\(preset.name)\"]\n"
            text += "camera_offset=\(preset.cameraOffset.x),\(preset.cameraOffset.y),\(preset.cameraOffset.z)\n"
            text += "focus_offset=\(preset.focusOffset.x),\(preset.focusOffset.y),\(preset.focusOffset.z)\n"
            text += "fov=\(preset.fovRadians)\n"
            text += "offset_scale=\(preset.offsetScale)\n"
            text += "zoom_fraction=\(preset.zoomFraction)\n"
        }
        return text
    }

    /// Parses the per-account file format — the same tolerant rules
    /// as the core's `CameraPresetSettings.parse`: blank lines, `#`
    /// comments and unknown keys are ignored; a missing or
    /// unparseable value fails safe to its default — an unknown
    /// active name fails safe to "Rear View" (via `activePreset()`),
    /// a bad number fails safe to the preset default. A custom block
    /// with a blank name is dropped.
    static func parse(_ text: String) -> CameraPresetSettingsValue {
        var activeName = CameraPresetValue.defaultActiveName
        var customs: [CameraPresetValue] = []
        // The preset block being filled, or nil outside a block.
        // MutablePreset defaults are the Rear View values, verbatim
        // from the core's parse.
        var currentName: String?
        var currentCameraOffset = CameraVec3(x: -3.0, y: 0, z: 0.75)
        var currentFocusOffset = CameraVec3(x: 1.0, y: 0, z: 1.0)
        var currentFov = CameraPresetValue.defaultFovRadians
        var currentOffsetScale = CameraPresetValue.defaultOffsetScale
        var currentZoomFraction = CameraPresetValue.defaultZoomFraction

        func flush() {
            guard let name = currentName, !name.isEmpty else { return }
            customs.append(CameraPresetValue(
                name: name,
                cameraOffset: currentCameraOffset,
                focusOffset: currentFocusOffset,
                fovRadians: currentFov,
                offsetScale: currentOffsetScale,
                zoomFraction: currentZoomFraction
            ))
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[preset") {
                flush()
                currentName = line.presetName()
                currentCameraOffset = CameraVec3(x: -3.0, y: 0, z: 0.75)
                currentFocusOffset = CameraVec3(x: 1.0, y: 0, z: 1.0)
                currentFov = CameraPresetValue.defaultFovRadians
                currentOffsetScale = CameraPresetValue.defaultOffsetScale
                currentZoomFraction = CameraPresetValue.defaultZoomFraction
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if currentName == nil {
                if key == "active", !value.isEmpty {
                    activeName = value
                }
            } else {
                switch key {
                case "camera_offset":
                    if let v = parseVec3(value) { currentCameraOffset = v }
                case "focus_offset":
                    if let v = parseVec3(value) { currentFocusOffset = v }
                case "fov":
                    if let v = Float(value) { currentFov = v }
                case "offset_scale":
                    if let v = Float(value) { currentOffsetScale = v }
                case "zoom_fraction":
                    if let v = Float(value) { currentZoomFraction = v }
                default:
                    break
                }
            }
        }
        flush()
        return CameraPresetSettingsValue(activeName: activeName, customs: customs)
    }

    private static func parseVec3(_ value: String) -> CameraVec3? {
        let parts = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3,
              let x = Float(parts[0]),
              let y = Float(parts[1]),
              let z = Float(parts[2]) else { return nil }
        return CameraVec3(x: x, y: y, z: z)
    }
}

private extension String {
    /// The quoted name out of a `[preset "Name"]` header line — the
    /// text between the first and second `"`, or "" when the line
    /// carries no quotes (the core's `substringAfter('"')` /
    /// `substringBefore('"')` shape).
    func presetName() -> String {
        guard let first = firstIndex(of: "\"") else { return "" }
        let afterFirst = index(after: first)
        guard let second = self[afterFirst...].firstIndex(of: "\"") else { return "" }
        return String(self[afterFirst ..< second])
    }
}

// MARK: - LEAP getCamera read-out (read-only)

// The LEAP-style camera API read-out — the Swift mirror of core
// `LeapCameraApi` (official viewer 26.5.1, `llagentlistener.cpp`:
// `LLAgent` / `getCamera`). The reply map is exactly the viewer's:
// `position` [x, y, z], `rotation` [x, y, z, w], `fov` (radians),
// `focus_position` [x, y, z] — agent coordinates, reals as Double.
// Read-only: the set side (`setCameraParams` /
// `removeCameraParams`, follow-cam, permission-gated) is not in
// scope, and the LEAP transport itself does not exist here.
struct LeapCameraReply: Equatable {
    var position: [Double]
    var rotation: [Double]
    var fov: Double
    var focusPosition: [Double]

    /// The event-API name the official viewer registers the camera
    /// ops under.
    static let apiName = "LLAgent"
    /// The op that reads the camera.
    static let opGetCamera = "getCamera"

    /// Builds the exact `getCamera` reply map for `state`.
    static func getCameraReply(state: CameraStateValue) -> LeapCameraReply {
        LeapCameraReply(
            position: [
                Double(state.position.x), Double(state.position.y), Double(state.position.z),
            ],
            rotation: [
                Double(state.rotation.x), Double(state.rotation.y),
                Double(state.rotation.z), Double(state.rotation.w),
            ],
            fov: Double(state.fovRadians),
            focusPosition: [
                Double(state.focus.x), Double(state.focus.y), Double(state.focus.z),
            ]
        )
    }

    /// Dispatches a LEAP-style request: returns the `getCamera`
    /// reply for `state` when `api` is "LLAgent" and `op` is
    /// "getCamera", nil for any other API or op.
    static func dispatch(api: String, op: String, state: CameraStateValue) -> LeapCameraReply? {
        guard api == apiName, op == opGetCamera else { return nil }
        return getCameraReply(state: state)
    }
}
