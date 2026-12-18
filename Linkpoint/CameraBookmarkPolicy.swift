import Foundation

// MARK: - Camera bookmarks codec + store (iOS catch-up,

// cycle 494 slice)
//
// Android PR #264 (merge 8fe5468b) unified camera-bookmark
// persistence: Prefs loadCameraBookmarks reads
// `camera_bookmarks_v1` first and falls back to the legacy
// `phototools_camera_bookmarks_json` key; saveCameraBookmarks
// writes only v1. The codec (CameraRig.kt
// CameraBookmark/CameraBookmarkCodec) caps at 50 entries,
// trims names to 64 chars, drops blank names, wraps yaw
// into (-pi, pi], clamps pitch [-1.42, 1.42], distance
// [1.2, 64], fovDegrees [10, 150] (legacy `fov` key
// accepted, default 60), rollDegrees [-180, 180], mode by
// enum name (unknown -> ORBIT), focusTarget/freeOffset
// vectors clamped to +/-4096 per axis, malformed payloads
// and non-finite numbers decode to empty/skipped, and a
// `{"items": [...]}` wrapper object is accepted.
//
// Windows (camera_bookmarks_v1 unified codec) and macOS
// (MacCameraBookmark494) landed this slice in mirror
// cycle 494; iOS was the recorded catch-up. This is that
// catch-up, same semantics and same defect fixes.
//
// iOS credit (already present, not duplicated): CameraVec3
// (CameraPresets.swift) is reused for focusTarget /
// freeOffset. CameraModeValue's raw values are the core
// CameraMode names (thirdPerson/mouselook/flycam/orbit),
// NOT the bookmark wire names, so the bookmark mode keeps
// its own enum with the Android wire names — mapping to
// CameraModeValue belongs to live rig apply (U-66).
//
// Defects in the Android slice NOT copied (as macOS 494):
// 1. encode() takes the first 50 BEFORE dropping blank
//    names, wasting slots decode would have kept; here
//    sanitize filters first, then caps.
// 2. encode() writes non-finite floats verbatim (invalid
//    JSON / undecodable); here non-finite fields are
//    sanitized to clamped defaults on encode too.
// 3. save never clears the legacy key, so blanking v1
//    resurrects stale legacy bookmarks; here save removes
//    the legacy key after writing v1.
// 4. Missing id falls back to the (non-unique) name; kept
//    for wire compatibility but duplicate ids are
//    de-duplicated with a numeric suffix on decode.
//
// Live rig capture/apply waits on the base camera seam
// (U-66); stored bookmarks load/save for real today.
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed).

enum CameraBookmarkMode: String, Equatable {
    case orbit = "ORBIT"
    case mouselook = "MOUSELOOK"
    case focus = "FOCUS"
    case freePan = "FREE_PAN"

    var label: String {
        switch self {
        case .orbit: return "Follow"
        case .mouselook: return "Mouselook"
        case .focus: return "Free Orbit"
        case .freePan: return "Camera Pan"
        }
    }
}

struct CameraBookmark: Equatable, Identifiable {
    var id: String
    var name: String
    var yaw: Float
    var pitch: Float
    var distance: Float
    var fovDegrees: Float = 60
    var mode: CameraBookmarkMode = .orbit
    var focusTarget: CameraVec3?
    var freeOffset: CameraVec3 = .zero
    var rollDegrees: Float = 0
}

enum CameraBookmarkPolicy {
    static let maxSavedBookmarks = 50
    static let maxNameLength = 64
    static let maxIdLength = 64
    static let minDistance: Float = 1.2
    static let maxDistance: Float = 64
    static let unconstrainedMaxDistance: Float = 512
    static let minFovDegrees: Float = 10
    static let maxFovDegrees: Float = 150
    static let defaultFovDegrees: Float = 60
    static let minRollDegrees: Float = -180
    static let maxRollDegrees: Float = 180
    static let maxPitch: Float = 1.42
    static let maxCoord: Float = 4096
    static let v1Key = "camera_bookmarks_v1"
    static let legacyKey = "phototools_camera_bookmarks_json"

    static func effectiveMaxDistance(disableCameraConstraints: Bool) -> Float {
        disableCameraConstraints ? unconstrainedMaxDistance : maxDistance
    }

    static func clampFovDegrees(_ degrees: Float) -> Float {
        degrees.isFinite
            ? min(max(degrees, minFovDegrees), maxFovDegrees)
            : defaultFovDegrees
    }

    static func clampRollDegrees(_ degrees: Float) -> Float {
        degrees.isFinite
            ? min(max(degrees, minRollDegrees), maxRollDegrees)
            : 0
    }

    /// Wrap into (-pi, pi]; identity inside so round-trips
    /// stay exact (Android wrapAngle).
    static func wrapAngle(_ radians: Float) -> Float {
        guard radians.isFinite else { return 0 }
        let pi = Float.pi
        if radians > -pi && radians <= pi { return radians }
        let twoPi = 2 * pi
        var a = (radians + pi).truncatingRemainder(dividingBy: twoPi)
        if a < 0 { a += twoPi }
        return a - pi
    }

    private static func clamp(_ v: Float, _ lo: Float, _ hi: Float,
                              fallback: Float) -> Float {
        v.isFinite ? min(max(v, lo), hi) : fallback
    }

    private static func sanitizeVec(_ v: CameraVec3) -> CameraVec3 {
        CameraVec3(x: clamp(v.x, -maxCoord, maxCoord, fallback: 0),
                   y: clamp(v.y, -maxCoord, maxCoord, fallback: 0),
                   z: clamp(v.z, -maxCoord, maxCoord, fallback: 0))
    }

    /// Filter blank names first, then cap (defect 1 fix);
    /// every numeric field clamped/finite (defect 2 fix).
    static func sanitize(
        _ bookmarks: [CameraBookmark],
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let maxDist = effectiveMaxDistance(
            disableCameraConstraints: disableCameraConstraints
        )
        var out: [CameraBookmark] = []
        var seenIds: Set<String> = []
        for b in bookmarks {
            if out.count >= maxSavedBookmarks { break }
            let name = sanitizeName(b.name)
            if name.isEmpty { continue }
            guard b.yaw.isFinite, b.pitch.isFinite,
                  b.distance.isFinite else { continue }
            var id = String(b.id.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).prefix(maxIdLength))
            if id.isEmpty { id = name }
            if seenIds.contains(id) {
                var n = 2
                while seenIds.contains("\(id)-\(n)") { n += 1 }
                id = "\(id)-\(n)"
            }
            seenIds.insert(id)
            out.append(CameraBookmark(
                id: id, name: name,
                yaw: wrapAngle(b.yaw),
                pitch: clamp(b.pitch, -maxPitch, maxPitch, fallback: 0),
                distance: clamp(b.distance, minDistance,
                                maxDist, fallback: minDistance),
                fovDegrees: clampFovDegrees(b.fovDegrees),
                mode: b.mode,
                focusTarget: b.focusTarget.map(sanitizeVec),
                freeOffset: sanitizeVec(b.freeOffset),
                rollDegrees: clampRollDegrees(b.rollDegrees)
            ))
        }
        return out
    }

    static func encode(
        _ bookmarks: [CameraBookmark],
        disableCameraConstraints: Bool = false
    ) -> String {
        let arr: [[String: Any]] = sanitize(
            bookmarks,
            disableCameraConstraints: disableCameraConstraints
        ).map { b in
            var obj: [String: Any] = [
                "id": b.id, "name": b.name,
                "yaw": Double(b.yaw), "pitch": Double(b.pitch),
                "distance": Double(b.distance),
                "fovDegrees": Double(b.fovDegrees),
                "mode": b.mode.rawValue,
                "freeOffset": vecJson(b.freeOffset),
                "rollDegrees": Double(b.rollDegrees),
            ]
            if let f = b.focusTarget { obj["focusTarget"] = vecJson(f) }
            return obj
        }
        guard let data = try? JSONSerialization.data(
                  withJSONObject: arr, options: [.sortedKeys]
              ),
              let s = String(data: data, encoding: .utf8)
        else { return "[]" }
        return s
    }

    static func decode(
        _ raw: String?,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        guard let raw, !raw.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).isEmpty,
              let data = raw.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data)
        else { return [] }
        let arr: [Any]
        if let a = root as? [Any] {
            arr = a
        } else if let o = root as? [String: Any],
                  let a = o["items"] as? [Any] {
            arr = a
        } else {
            return []
        }
        var parsed: [CameraBookmark] = []
        for elem in arr {
            guard let obj = elem as? [String: Any],
                  let name = obj["name"] as? String,
                  let yaw = finiteFloat(obj["yaw"]),
                  let pitch = finiteFloat(obj["pitch"]),
                  let distance = finiteFloat(obj["distance"])
            else { continue }
            parsed.append(CameraBookmark(
                id: (obj["id"] as? String) ?? "",
                name: name, yaw: yaw, pitch: pitch,
                distance: distance,
                fovDegrees: finiteFloat(obj["fovDegrees"])
                    ?? finiteFloat(obj["fov"]) ?? defaultFovDegrees,
                mode: CameraBookmarkMode(
                    rawValue: (obj["mode"] as? String) ?? ""
                ) ?? .orbit,
                focusTarget: vecFromJson(obj["focusTarget"]),
                freeOffset: vecFromJson(obj["freeOffset"]) ?? .zero,
                rollDegrees: finiteFloat(obj["rollDegrees"]) ?? 0
            ))
        }
        return sanitize(parsed, disableCameraConstraints: disableCameraConstraints)
    }

    private static func isBooleanNSNumber(_ n: NSNumber) -> Bool {
        #if canImport(ObjectiveC)
            return CFGetTypeID(n) == CFBooleanGetTypeID()
        #else
            return type(of: n) == type(of: NSNumber(value: true))
        #endif
    }

    private static func finiteFloat(_ v: Any?) -> Float? {
        // A JSON boolean bridges to NSNumber (true reads as
        // 1.0, false as 0.0): a boolean yaw/pitch/distance
        // would keep a malformed bookmark alive with invented
        // pose values, a boolean fovDegrees would clamp to
        // 10 instead of falling back to the legacy fov key /
        // default, and a boolean vector component would
        // invent a 1 m offset. Treat booleans as absent, the
        // same pattern as DirectorPersistence / spend
        // guardrails; genuine 0/1 numbers still count.
        guard let n = v as? NSNumber,
              !isBooleanNSNumber(n) else { return nil }
        let f = n.floatValue
        return f.isFinite ? f : nil
    }

    private static func vecJson(_ v: CameraVec3) -> [String: Any] {
        ["x": Double(v.x), "y": Double(v.y), "z": Double(v.z)]
    }

    private static func vecFromJson(_ v: Any?) -> CameraVec3? {
        guard let o = v as? [String: Any],
              let x = finiteFloat(o["x"]),
              let y = finiteFloat(o["y"]),
              let z = finiteFloat(o["z"]) else { return nil }
        return CameraVec3(x: x, y: y, z: z)
    }

    // MARK: Preset naming + overwrite (mirror cycle 673)

    //
    // Android 3a35000e (PR #1156) added a Phototools camera
    // preset name field plus an overwrite action:
    // resolveCameraPresetName sanitizes typed input, or
    // falls back to the first free "Shot #n (fov, roll)"
    // label; captureCameraBookmark re-captures the live rig
    // under an existing preset's id + name; the codec's
    // addOrReplace replaces by sanitized name and moves
    // the entry to the end, keeping the newest 50.
    //
    // iOS translation: the policy half lands here so the
    // single-window touch drawer (live rig seam U-66,
    // still queued) binds a name field capped at
    // maxNameLength and an overwrite button to exactly
    // these verbs — no drawer view is claimed this cycle.

    /// Android CameraBookmarkCodec.sanitizeName: trim,
    /// collapse internal whitespace runs to one space,
    /// cap at maxNameLength.
    static func sanitizeName(_ raw: String) -> String {
        let collapsed = raw.components(
            separatedBy: .whitespacesAndNewlines
        ).filter { !$0.isEmpty }.joined(separator: " ")
        return String(collapsed.prefix(maxNameLength))
    }

    private static func formatSignedDegrees(
        _ value: Float
    ) -> String {
        let rounded = Int(clampRollDegrees(value)
            .rounded(.toNearestOrEven))
        return rounded > 0 ? "+\(rounded)°" : "\(rounded)°"
    }

    /// Typed name wins (sanitized); blank input falls back
    /// to the first free Shot label for this fov/roll, so
    /// deleting Shot #1 lets the next save reuse #1 while
    /// a surviving Shot #2 is never collided with.
    static func resolvePresetName(
        rawInput: String,
        existing: [CameraBookmark],
        fovDeg: Float,
        rollDeg: Float
    ) -> String {
        let sanitized = sanitizeName(rawInput)
        if !sanitized.isEmpty { return sanitized }
        let existingNames = Set(existing.map {
            sanitizeName($0.name)
        })
        let fov = Int(clampFovDegrees(fovDeg)
            .rounded(.toNearestOrEven))
        let suffix = "(\(fov)°, "
            + "\(formatSignedDegrees(rollDeg)))"
        var idx = 1
        while existingNames.contains("Shot #\(idx) \(suffix)") {
            idx += 1
        }
        return "Shot #\(idx) \(suffix)"
    }

    /// Capture the current pose under a name; pass an
    /// existing preset's id + name to overwrite it in
    /// place (Android captureCameraBookmark).
    static func capturePreset(
        id: String = UUID().uuidString,
        name: String,
        yaw: Float,
        pitch: Float,
        distance: Float,
        fovDegrees: Float,
        mode: CameraBookmarkMode,
        focusTarget: CameraVec3?,
        freeOffset: CameraVec3,
        rollDegrees: Float
    ) -> CameraBookmark {
        CameraBookmark(
            id: id, name: name, yaw: yaw, pitch: pitch,
            distance: distance, fovDegrees: fovDegrees,
            mode: mode, focusTarget: focusTarget,
            freeOffset: freeOffset, rollDegrees: rollDegrees
        )
    }

    /// Android addOrReplace: blank name is a no-op keeping
    /// the newest 50; otherwise any same-name entry is
    /// replaced, the new entry lands last, and overflow
    /// drops the oldest (never the just-saved preset).
    static func addOrReplace(
        _ existing: [CameraBookmark],
        _ bookmark: CameraBookmark,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let cleanName = sanitizeName(bookmark.name)
        if cleanName.isEmpty {
            return Array(existing.suffix(maxSavedBookmarks))
        }
        var incoming = bookmark
        incoming.name = cleanName
        if incoming.id.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            incoming.id = UUID().uuidString
        }
        guard let normalized = sanitize(
            [incoming],
            disableCameraConstraints: disableCameraConstraints
        ).first
        else { return Array(existing.suffix(maxSavedBookmarks)) }
        var list = existing.filter {
            sanitizeName($0.name) != cleanName
        }
        list.append(normalized)
        return sanitize(
            Array(list.suffix(maxSavedBookmarks)),
            disableCameraConstraints: disableCameraConstraints
        )
    }

    // MARK: Store (UserDefaults, app sandbox)

    /// v1 first; legacy fallback only when v1 absent/blank
    /// (Android loadCameraBookmarks).
    static func load(
        from defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let rawV1 = defaults.string(forKey: v1Key)
        if let rawV1, !rawV1.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            return decode(rawV1, disableCameraConstraints: disableCameraConstraints)
        }
        return decode(
            defaults.string(forKey: legacyKey),
            disableCameraConstraints: disableCameraConstraints
        )
    }

    /// Writes v1 and clears the legacy key so stale legacy
    /// data cannot resurrect (defect 3 fix).
    static func save(
        _ bookmarks: [CameraBookmark],
        to defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) {
        defaults.set(
            encode(bookmarks, disableCameraConstraints: disableCameraConstraints),
            forKey: v1Key
        )
        defaults.removeObject(forKey: legacyKey)
    }

    /// Append one bookmark (sanitized, capped); returns the
    /// stored list so the caller can refresh its UI from
    /// exactly what persisted.
    @discardableResult
    static func add(
        _ bookmark: CameraBookmark,
        to defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let stored = sanitize(
            load(from: defaults, disableCameraConstraints: disableCameraConstraints) + [bookmark],
            disableCameraConstraints: disableCameraConstraints
        )
        save(stored, to: defaults, disableCameraConstraints: disableCameraConstraints)
        return stored
    }

    /// Overwrite-aware save for the preset drawer: same
    /// name replaces, new name appends (addOrReplace).
    @discardableResult
    static func addOrReplace(
        _ bookmark: CameraBookmark,
        to defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let stored = addOrReplace(
            load(from: defaults, disableCameraConstraints: disableCameraConstraints),
            bookmark,
            disableCameraConstraints: disableCameraConstraints
        )
        save(stored, to: defaults, disableCameraConstraints: disableCameraConstraints)
        return stored
    }

    @discardableResult
    static func remove(
        id: String,
        from defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) -> [CameraBookmark] {
        let stored = load(
            from: defaults,
            disableCameraConstraints: disableCameraConstraints
        ).filter { $0.id != id }
        save(stored, to: defaults, disableCameraConstraints: disableCameraConstraints)
        return stored
    }
}
