// Linkpoint for iOS — Director persistence (U-66, design §14).
//
// Swift-side mirror of the base `DirectorPersistence`
// (core/scene/DirectorPersistence.kt, base remote main 63b2ca34):
// the core-owned LLSD map format `linkpoint-director` v1, the
// same record form as `linkpoint-pose` v1 — the shell owns the
// per-account file (DirectorStore.swift), the core owns the
// format. The shell serializes the record as JSON of the exact
// same map (keys, values and defaults identical); there is no
// LLSD encoder on iOS, and JSON object order carries no meaning,
// so a core-side reader of the same map gets the same track.
//
// ```
// { "format": "linkpoint-director", "version": 1, "name": ...,
//   "curve": "catmull_rom" | "straight", "even_speed": bool,
//   "smooth_start_end": bool, "picture_format": "16:9" | ...,
//   "dof": { "aperture": <num|null>, "focus_mode": "lock_target" | "distance",
//            "focus_distance": <num|null> },
//   "isolation": { "mode": "everything" | "self_only" | "chosen",
//                  "targets": ["<uuid>"...], "background": "live" | "flat",
//                  "key_color": "#00FF00" },
//   "keyframes": [ { "id": ..., "time": ..., "position": [x, y, z],
//                    "rotation": [x, y, z, w], "fov": ..., "duration": ...,
//                    "stop": bool,
//                    "lock": { "kind": "avatar" | "object", "id": "<uuid>",
//                              "joint": "head" | ... } | null } ... ] }
// ```
//
// The picture format is `picture_format` here (not `format` — the
// record's own `format` names the format itself, the Poser
// precedent). Positions are GLOBAL (D66.1). Load is all-or-
// nothing: a malformed record returns nil and applies nothing —
// the caller keeps its own track.

import Foundation
#if canImport(CoreFoundation)
    import CoreFoundation
#endif

enum DirectorPersistence {
    static let format = "linkpoint-director"
    static let version = 1

    /// The track as the core's `linkpoint-director` v1 map.
    static func saveTrack(_ track: DirectorTrackValue) -> [String: Any] {
        var keyframes: [[String: Any]] = []
        for kf in track.keyframes {
            var m: [String: Any] = [:]
            m["id"] = kf.id
            m["time"] = kf.timeSeconds
            m["position"] = [Double(kf.position.x), Double(kf.position.y), Double(kf.position.z)]
            m["rotation"] = [Double(kf.rotation.x), Double(kf.rotation.y), Double(kf.rotation.z), Double(kf.rotation.w)]
            m["fov"] = Double(kf.fovRadians)
            m["duration"] = kf.durationSeconds
            m["stop"] = kf.stop
            if let lock = kf.lock {
                var lm: [String: Any] = [:]
                lm["kind"] = lock.kind.rawValue
                lm["id"] = lock.id
                if let joint = lock.joint {
                    lm["joint"] = joint.rawValue
                }
                m["lock"] = lm
            }
            keyframes.append(m)
        }
        var dof: [String: Any] = [:]
        if let aperture = track.lens.aperture {
            dof["aperture"] = Double(aperture)
        }
        dof["focus_mode"] = track.lens.focusMode.rawValue
        if let focusDistance = track.lens.focusDistance {
            dof["focus_distance"] = Double(focusDistance)
        }
        let isolation: [String: Any] = [
            "mode": track.isolation.mode.rawValue,
            "targets": track.isolation.targets,
            "background": track.isolation.background.rawValue,
            "key_color": track.isolation.keyColor,
        ]
        return [
            "format": format,
            "version": version,
            "name": track.name,
            "curve": track.curve.rawValue,
            "even_speed": track.evenSpeed,
            "smooth_start_end": track.smoothStartEnd,
            "picture_format": track.format.rawValue,
            "dof": dof,
            "isolation": isolation,
            "keyframes": keyframes,
        ]
    }

    /// The track as JSON text of the v1 map (deterministic bytes:
    /// pretty-printed, keys sorted — the map, not the byte order,
    /// is the format).
    static func saveTrackJSON(_ track: DirectorTrackValue) -> String? {
        let map = saveTrack(track)
        guard JSONSerialization.isValidJSONObject(map),
              let data = try? JSONSerialization.data(
                  withJSONObject: map, options: [.prettyPrinted, .sortedKeys]
              ) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Loads a track record. Returns nil (and applies nothing —
    /// the caller keeps its own track) when the record is not a
    /// Director track (wrong format, unknown version, malformed
    /// keyframe/lock). Unknown keys are ignored; unknown enum
    /// values fail the load.
    static func loadTrack(_ record: [String: Any]) -> DirectorTrackValue? {
        guard let formatValue = record["format"] as? String, formatValue == format else { return nil }
        guard let versionValue = num(record["version"]), Int(versionValue) == version, versionValue == Double(version) else { return nil }
        guard let name = record["name"] as? String else { return nil }
        let curve: DirectorCurveValue
        switch (record["curve"] as? String)?.lowercased() {
        case "catmull_rom": curve = .catmullRom
        case "straight": curve = .straight
        case nil: curve = .catmullRom
        default: return nil
        }
        let evenSpeed = bool(record["even_speed"]) ?? false
        let smoothStartEnd = bool(record["smooth_start_end"]) ?? false
        let formatValue2: DirectorFormatValue
        if let label = record["picture_format"] as? String {
            guard let f = DirectorFormatValue(rawValue: label) else { return nil }
            formatValue2 = f
        } else {
            formatValue2 = .sixteenNine
        }
        guard let lens = parseLens(record["dof"] as? [String: Any]) else { return nil }
        guard let isolation = parseIsolation(record["isolation"] as? [String: Any]) else { return nil }
        guard let keyframeList = record["keyframes"] as? [Any] else { return nil }
        var keyframes: [DirectorKeyframeValue] = []
        for raw in keyframeList {
            guard let entry = raw as? [String: Any],
                  let kf = parseKeyframe(entry) else { return nil }
            keyframes.append(kf)
        }
        let track = DirectorTrackValue(
            name: name, keyframes: keyframes, curve: curve,
            evenSpeed: evenSpeed, smoothStartEnd: smoothStartEnd,
            format: formatValue2, lens: lens, isolation: isolation
        )
        guard track.isValid() else { return nil }
        return track
    }

    /// Loads a track from JSON text of the v1 map. Nil for
    /// unparseable JSON or a malformed record.
    static func loadTrackJSON(_ text: String) -> DirectorTrackValue? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let record = obj as? [String: Any] else {
            return nil
        }
        return loadTrack(record)
    }

    private static func parseLens(_ raw: [String: Any]?) -> DirectorLensValue? {
        guard let raw = raw else { return DirectorLensValue() }
        let aperture = raw["aperture"].map { num($0) }.flatMap { $0 }.map { Float($0) }
        let focusMode: DirectorFocusModeValue
        switch (raw["focus_mode"] as? String)?.lowercased() {
        case nil, "lock_target": focusMode = .lockTarget
        case "distance": focusMode = .distance
        default: return nil
        }
        let focusDistance = raw["focus_distance"].map { num($0) }.flatMap { $0 }.map { Float($0) }
        return DirectorLensValue(aperture: aperture, focusMode: focusMode, focusDistance: focusDistance)
    }

    private static func parseIsolation(_ raw: [String: Any]?) -> DirectorIsolationValue? {
        guard let raw = raw else { return DirectorIsolationValue() }
        let mode: DirectorIsolationModeValue
        switch (raw["mode"] as? String)?.lowercased() {
        case nil, "everything": mode = .everything
        case "self_only": mode = .selfOnly
        case "chosen": mode = .chosen
        default: return nil
        }
        var targets: [String] = []
        if let list = raw["targets"] as? [Any] {
            for t in list {
                guard let s = t as? String, UUID(uuidString: s) != nil else { return nil }
                targets.append(s)
            }
        }
        let background: DirectorBackgroundValue
        switch (raw["background"] as? String)?.lowercased() {
        case nil, "live": background = .live
        case "flat": background = .flat
        default: return nil
        }
        let keyColor = raw["key_color"] as? String ?? "#00FF00"
        return DirectorIsolationValue(mode: mode, targets: targets, background: background, keyColor: keyColor)
    }

    private static func parseKeyframe(_ entry: [String: Any]) -> DirectorKeyframeValue? {
        let id = entry["id"] as? String ?? UUID().uuidString
        guard let time = num(entry["time"]) else { return nil }
        guard let position = vec3(entry["position"]) else { return nil }
        guard let rotation = vec4(entry["rotation"]) else { return nil }
        let fov = num(entry["fov"]).map { Float($0) } ?? DirectorKeyframeValue.defaultFovRadians
        let duration = num(entry["duration"]) ?? DirectorKeyframeValue.defaultSegmentSeconds
        let stop = bool(entry["stop"]) ?? false
        let lock: DirectorLockTargetValue?
        if let rawLock = entry["lock"] {
            guard let lockMap = rawLock as? [String: Any],
                  let parsed = parseLock(lockMap) else { return nil }
            lock = parsed
        } else {
            lock = nil
        }
        return DirectorKeyframeValue(
            id: id, timeSeconds: time, position: position, rotation: rotation,
            fovRadians: fov, durationSeconds: duration, stop: stop, lock: lock
        )
    }

    private static func parseLock(_ raw: [String: Any]) -> DirectorLockTargetValue? {
        let kind: DirectorLockTargetValue.Kind
        switch (raw["kind"] as? String)?.lowercased() {
        case "avatar": kind = .avatar
        case "object": kind = .object
        default: return nil
        }
        guard let idString = raw["id"] as? String, UUID(uuidString: idString) != nil else { return nil }
        let joint: DirectorJointValue?
        if let j = (raw["joint"] as? String)?.lowercased() {
            guard let parsed = DirectorJointValue(rawValue: j) else { return nil }
            joint = parsed
        } else {
            joint = nil
        }
        let target = DirectorLockTargetValue(kind: kind, id: idString, joint: joint)
        return target.isWellFormed() ? target : nil
    }

    private static func isBooleanNSNumber(_ n: NSNumber) -> Bool {
        #if canImport(ObjectiveC)
            return CFGetTypeID(n) == CFBooleanGetTypeID()
        #else
            return type(of: n) == type(of: NSNumber(value: true))
        #endif
    }

    /// A JSON number as a Double — a JSON boolean is NOT a number
    /// (the core's `as? Number` rejects it), so CFBoolean values
    /// return nil here.
    private static func num(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber else { return nil }
        if isBooleanNSNumber(n) { return nil }
        return n.doubleValue
    }

    /// A JSON boolean — only a real boolean parses (a numeric 1
    /// is not `true`: the core's `as? Boolean` rejects it).
    private static func bool(_ v: Any?) -> Bool? {
        guard let n = v as? NSNumber, isBooleanNSNumber(n) else { return nil }
        return n.boolValue
    }

    private static func vec3(_ v: Any?) -> CameraVec3? {
        guard let list = v as? [Any], list.count == 3,
              let x = num(list[0]), let y = num(list[1]), let z = num(list[2]) else { return nil }
        return CameraVec3(x: Float(x), y: Float(y), z: Float(z))
    }

    private static func vec4(_ v: Any?) -> CameraQuat? {
        guard let list = v as? [Any], list.count == 4,
              let x = num(list[0]), let y = num(list[1]),
              let z = num(list[2]), let w = num(list[3]) else { return nil }
        return CameraQuat(x: Float(x), y: Float(y), z: Float(z), w: Float(w))
    }
}
