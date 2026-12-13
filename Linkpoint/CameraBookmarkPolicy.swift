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
    static let minFovDegrees: Float = 10
    static let maxFovDegrees: Float = 150
    static let defaultFovDegrees: Float = 60
    static let minRollDegrees: Float = -180
    static let maxRollDegrees: Float = 180
    static let maxPitch: Float = 1.42
    static let maxCoord: Float = 4096
    static let v1Key = "camera_bookmarks_v1"
    static let legacyKey = "phototools_camera_bookmarks_json"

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
    static func sanitize(_ bookmarks: [CameraBookmark])
        -> [CameraBookmark] {
        var out: [CameraBookmark] = []
        var seenIds: Set<String> = []
        for b in bookmarks {
            if out.count >= maxSavedBookmarks { break }
            let name = String(b.name.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).prefix(maxNameLength))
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
                                maxDistance, fallback: minDistance),
                fovDegrees: clampFovDegrees(b.fovDegrees),
                mode: b.mode,
                focusTarget: b.focusTarget.map(sanitizeVec),
                freeOffset: sanitizeVec(b.freeOffset),
                rollDegrees: clampRollDegrees(b.rollDegrees)
            ))
        }
        return out
    }

    static func encode(_ bookmarks: [CameraBookmark]) -> String {
        let arr: [[String: Any]] = sanitize(bookmarks).map { b in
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

    static func decode(_ raw: String?) -> [CameraBookmark] {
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
        return sanitize(parsed)
    }

    private static func finiteFloat(_ v: Any?) -> Float? {
        guard let n = v as? NSNumber else { return nil }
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

    // MARK: Store (UserDefaults, app sandbox)

    /// v1 first; legacy fallback only when v1 absent/blank
    /// (Android loadCameraBookmarks).
    static func load(from defaults: UserDefaults = .standard)
        -> [CameraBookmark] {
        let rawV1 = defaults.string(forKey: v1Key)
        if let rawV1, !rawV1.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            return decode(rawV1)
        }
        return decode(defaults.string(forKey: legacyKey))
    }

    /// Writes v1 and clears the legacy key so stale legacy
    /// data cannot resurrect (defect 3 fix).
    static func save(_ bookmarks: [CameraBookmark],
                     to defaults: UserDefaults = .standard) {
        defaults.set(encode(bookmarks), forKey: v1Key)
        defaults.removeObject(forKey: legacyKey)
    }

    /// Append one bookmark (sanitized, capped); returns the
    /// stored list so the caller can refresh its UI from
    /// exactly what persisted.
    @discardableResult
    static func add(_ bookmark: CameraBookmark,
                    to defaults: UserDefaults = .standard)
        -> [CameraBookmark] {
        let stored = sanitize(load(from: defaults) + [bookmark])
        save(stored, to: defaults)
        return stored
    }

    @discardableResult
    static func remove(id: String,
                       from defaults: UserDefaults = .standard)
        -> [CameraBookmark] {
        let stored = load(from: defaults).filter { $0.id != id }
        save(stored, to: defaults)
        return stored
    }
}
