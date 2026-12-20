// PoserAnimEncoder.swift — Pure-Swift Second Life binary `.anim` v1.0 encoder
// and round-trip decoder for live avatar poser publishing.
//
// Serializes active `PoseRiggedUnifyPolicy.SelfPoserOverrides` bone quaternions
// into the official `LLKeyframeMotion` v1.0 little-endian binary wire format so
// poses can be uploaded via `NewFileAgentInventory` and broadcast in-world via
// `ViewerSession.startAnimation`.
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) so `Package.swift`
// compiles and unit-tests it directly under `swift test`.

import Foundation

/// Errors thrown when encoding or decoding a Second Life binary `.anim` v1.0 asset.
public enum PoserAnimEncoderError: Error, Equatable, LocalizedError, Sendable {
    case emptyPose
    case invalidDuration
    case invalidPriority
    case invalidData(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPose:
            return "Adjust at least one avatar joint before publishing a live pose."
        case .invalidDuration:
            return "Animation duration must be finite and between 0.05 and 60 seconds."
        case .invalidPriority:
            return "Animation priority must be between 0 and 6."
        case .invalidData(let reason):
            return "Invalid .anim binary data: \(reason)"
        }
    }
}

/// Encoding options for a Second Life binary `.anim` v1.0 pose asset.
public struct PoserAnimOptions: Equatable, Sendable {
    public var priority: Int
    public var duration: Float
    public var loop: Bool
    public var loopIn: Float
    public var loopOut: Float?
    public var easeIn: Float
    public var easeOut: Float
    public var handPose: UInt32
    public var emoteName: String

    public init(
        priority: Int = 4,
        duration: Float = 1.0,
        loop: Bool = true,
        loopIn: Float = 0.0,
        loopOut: Float? = nil,
        easeIn: Float = 0.3,
        easeOut: Float = 0.3,
        handPose: UInt32 = 0,
        emoteName: String = ""
    ) {
        self.priority = priority
        self.duration = duration
        self.loop = loop
        self.loopIn = loopIn
        self.loopOut = loopOut
        self.easeIn = easeIn
        self.easeOut = easeOut
        self.handPose = handPose
        self.emoteName = emoteName
    }
}

/// One quantized rotation keyframe in a Second Life `.anim` v1.0 joint track.
public struct PoserAnimRotationKey: Equatable, Sendable {
    public let time: UInt16
    public let x: UInt16
    public let y: UInt16
    public let z: UInt16

    public init(time: UInt16, x: UInt16, y: UInt16, z: UInt16) {
        self.time = time
        self.x = x
        self.y = y
        self.z = z
    }
}

/// One quantized position keyframe in a Second Life `.anim` v1.0 joint track
/// (`[-5.0, 5.0]` meters quantized to `UInt16`).
public struct PoserAnimPositionKey: Equatable, Sendable {
    public let time: UInt16
    public let x: UInt16
    public let y: UInt16
    public let z: UInt16

    public init(time: UInt16, x: UInt16, y: UInt16, z: UInt16) {
        self.time = time
        self.x = x
        self.y = y
        self.z = z
    }
}

/// One joint entry inside a decoded Second Life `.anim` v1.0 payload.
public struct PoserAnimJointFrame: Equatable, Sendable {
    public let jointName: String
    public let priority: Int32
    public let rotationKeys: [PoserAnimRotationKey]
    public let positionKeys: [PoserAnimPositionKey]

    public var positionKeyCount: Int32 {
        Int32(positionKeys.count)
    }

    public init(
        jointName: String,
        priority: Int32,
        rotationKeys: [PoserAnimRotationKey],
        positionKeys: [PoserAnimPositionKey] = []
    ) {
        self.jointName = jointName
        self.priority = priority
        self.rotationKeys = rotationKeys
        self.positionKeys = positionKeys
    }
}

/// Decoded Second Life `.anim` v1.0 binary structure for round-trip verification.
public struct DecodedPoserAnim: Equatable, Sendable {
    public let version: UInt16
    public let subVersion: UInt16
    public let basePriority: Int32
    public let duration: Float
    public let emoteName: String
    public let loopIn: Float
    public let loopOut: Float
    public let loop: Bool
    public let easeIn: Float
    public let easeOut: Float
    public let handPose: UInt32
    public let joints: [PoserAnimJointFrame]
    public let constraintCount: Int32
}

/// Pure-Swift Second Life binary `.anim` v1.0 serializer and round-trip decoder.
public enum PoserAnimEncoder {
    public static let formatVersion: UInt16 = 1
    public static let formatSubVersion: UInt16 = 0
    public static let minPriority: Int = 0
    public static let maxPriority: Int = 6
    public static let minDurationSeconds: Float = 0.05
    public static let maxDurationSeconds: Float = 60.0
    public static let maxPositionMeters: Float = 5.0

    /// Quantizes a normalized quaternion component in `[-1.0, 1.0]` to `UInt16` (`0...65535`),
    /// matching Second Life's `F32_to_U16(val, -1.0f, 1.0f)`.
    public static func quantizeUnitComponent(_ value: Float) -> UInt16 {
        guard value.isFinite else { return 32768 }
        let clamped = min(max(Double(value), -1.0), 1.0)
        let normalized = (clamped + 1.0) * 0.5
        return UInt16(clamping: Int((normalized * 65535.0).rounded()))
    }

    /// Dequantizes a `UInt16` (`0...65535`) back to `[-1.0, 1.0]`,
    /// matching Second Life's `U16_to_F32(ival, -1.0f, 1.0f)`.
    public static func dequantizeUnitComponent(_ raw: UInt16) -> Float {
        let normalized = Float(raw) / 65535.0
        return normalized * 2.0 - 1.0
    }

    /// Quantizes a local-space position component in `[-5.0, 5.0]` meters to `UInt16` (`0...65535`),
    /// matching Second Life's `F32_to_U16(val, -LL_MAX_PELVIS_OFFSET, LL_MAX_PELVIS_OFFSET)`.
    public static func quantizePositionComponent(_ meters: Float) -> UInt16 {
        guard meters.isFinite else { return 32768 }
        let maxRange = Double(maxPositionMeters)
        let clamped = min(max(Double(meters), -maxRange), maxRange)
        let normalized = (clamped + maxRange) / (2.0 * maxRange)
        return UInt16(clamping: Int((normalized * 65535.0).rounded()))
    }

    /// Dequantizes a `UInt16` (`0...65535`) back to `[-5.0, 5.0]` meters,
    /// matching Second Life's `U16_to_F32(ival, -5.0f, 5.0f)`.
    public static func dequantizePositionComponent(_ raw: UInt16) -> Float {
        let normalized = Float(raw) / 65535.0
        return (normalized * 2.0 - 1.0) * maxPositionMeters
    }

    /// Quantizes a `PoserPositionOffset` in meters to a `UInt16` `(x, y, z)` triple.
    static func quantizePosition(_ offset: PoserPositionOffset) -> (x: UInt16, y: UInt16, z: UInt16) {
        (
            quantizePositionComponent(offset.x),
            quantizePositionComponent(offset.y),
            quantizePositionComponent(offset.z)
        )
    }

    /// Reconstructs a `PoserPositionOffset` in meters from quantized `(x, y, z)` values.
    static func dequantizePosition(x: UInt16, y: UInt16, z: UInt16) -> PoserPositionOffset {
        PoserPositionOffset(
            x: dequantizePositionComponent(x),
            y: dequantizePositionComponent(y),
            z: dequantizePositionComponent(z)
        )
    }

    /// Normalizes `quat`, ensures `w >= 0` (since SL `.anim` reconstructs non-negative `w`),
    /// and quantizes `(x, y, z)` to `UInt16` triples.
    static func quantizeQuaternion(_ quat: PoserQuat) -> (x: UInt16, y: UInt16, z: UInt16) {
        guard quat.x.isFinite, quat.y.isFinite, quat.z.isFinite, quat.w.isFinite else {
            return (
                quantizeUnitComponent(0),
                quantizeUnitComponent(0),
                quantizeUnitComponent(0)
            )
        }
        let len = sqrt(quat.x * quat.x + quat.y * quat.y + quat.z * quat.z + quat.w * quat.w)
        guard len > 1e-6 else {
            return (
                quantizeUnitComponent(0),
                quantizeUnitComponent(0),
                quantizeUnitComponent(0)
            )
        }
        let sign: Float = quat.w < 0 ? -1.0 : 1.0
        let nx = (quat.x / len) * sign
        let ny = (quat.y / len) * sign
        let nz = (quat.z / len) * sign
        return (
            quantizeUnitComponent(nx),
            quantizeUnitComponent(ny),
            quantizeUnitComponent(nz)
        )
    }

    /// Reconstructs a normalized `PoserQuat` with `w >= 0` from quantized `(x, y, z)`.
    static func dequantizeQuaternion(x: UInt16, y: UInt16, z: UInt16) -> PoserQuat {
        let fx = dequantizeUnitComponent(x)
        let fy = dequantizeUnitComponent(y)
        let fz = dequantizeUnitComponent(z)
        let sumSq = fx * fx + fy * fy + fz * fz
        let fw = sqrt(max(0.0, 1.0 - sumSq))
        return PoserQuat(x: fx, y: fy, z: fz, w: fw)
    }

    /// Encodes active `SelfPoserOverrides` (rotations and Bento position offsets)
    /// into a Second Life binary `.anim` v1.0 payload.
    static func encode(
        overrides: PoseRiggedUnifyPolicy.SelfPoserOverrides,
        options: PoserAnimOptions = PoserAnimOptions()
    ) throws -> Data {
        try encode(
            rotations: overrides.map,
            positions: overrides.positionMap,
            options: options
        )
    }

    /// Encodes bone rotation quaternions and optional local-space position offsets
    /// (in meters, quantized over `[-5.0, 5.0]` m) into a Second Life binary `.anim` v1.0 payload.
    /// Supports rotation-only, position-only, and mixed Bento joint tracks.
    static func encode(
        rotations: [String: PoserQuat],
        positions: [String: PoserPositionOffset] = [:],
        options: PoserAnimOptions = PoserAnimOptions()
    ) throws -> Data {
        guard (minPriority ... maxPriority).contains(options.priority) else {
            throw PoserAnimEncoderError.invalidPriority
        }
        guard options.duration.isFinite,
              options.duration >= minDurationSeconds,
              options.duration <= maxDurationSeconds
        else {
            throw PoserAnimEncoderError.invalidDuration
        }

        let validRotations = rotations.filter {
            !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let validPositions = positions.filter {
            !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.isZero
        }
        let sortedJointNames = Set(validRotations.keys)
            .union(validPositions.keys)
            .sorted()
        guard !sortedJointNames.isEmpty else {
            throw PoserAnimEncoderError.emptyPose
        }

        let safeLoopIn = options.loopIn.isFinite
            ? min(max(options.loopIn, 0.0), options.duration)
            : 0.0
        let rawLoopOut = options.loopOut ?? options.duration
        let safeLoopOut = rawLoopOut.isFinite
            ? min(max(rawLoopOut, safeLoopIn), options.duration)
            : options.duration
        let safeEaseIn = options.easeIn.isFinite ? max(options.easeIn, 0.0) : 0.0
        let safeEaseOut = options.easeOut.isFinite ? max(options.easeOut, 0.0) : 0.0
        let basePriority = Int32(options.priority)

        var data = Data()
        data.reserveCapacity(64 + sortedJointNames.count * 40)

        appendUInt16LE(&data, formatVersion)
        appendUInt16LE(&data, formatSubVersion)
        appendInt32LE(&data, basePriority)
        appendFloat32LE(&data, options.duration)
        appendNullTerminatedUTF8(&data, options.emoteName)
        appendFloat32LE(&data, safeLoopIn)
        appendFloat32LE(&data, safeLoopOut)
        appendInt32LE(&data, options.loop ? 1 : 0)
        appendFloat32LE(&data, safeEaseIn)
        appendFloat32LE(&data, safeEaseOut)
        appendUInt32LE(&data, options.handPose)
        appendUInt32LE(&data, UInt32(sortedJointNames.count))

        for jointName in sortedJointNames {
            appendNullTerminatedUTF8(&data, jointName)
            appendInt32LE(&data, basePriority)
            if let quat = validRotations[jointName] {
                // Single keyframe at t = 0 holds the pose rotation across the duration.
                appendInt32LE(&data, 1)
                let q = quantizeQuaternion(quat)
                appendUInt16LE(&data, 0)
                appendUInt16LE(&data, q.x)
                appendUInt16LE(&data, q.y)
                appendUInt16LE(&data, q.z)
            } else {
                appendInt32LE(&data, 0)
            }
            if let pos = validPositions[jointName] {
                // Single keyframe at t = 0 holds the Bento position offset across the duration.
                appendInt32LE(&data, 1)
                let p = quantizePosition(pos)
                appendUInt16LE(&data, 0)
                appendUInt16LE(&data, p.x)
                appendUInt16LE(&data, p.y)
                appendUInt16LE(&data, p.z)
            } else {
                appendInt32LE(&data, 0)
            }
        }

        // No IK constraints.
        appendInt32LE(&data, 0)

        return data
    }

    /// Decodes a Second Life binary `.anim` v1.0 payload back into structured fields.
    public static func decode(_ data: Data) throws -> DecodedPoserAnim {
        var offset = 0
        let version = try readUInt16LE(data, offset: &offset)
        let subVersion = try readUInt16LE(data, offset: &offset)
        guard version == formatVersion, subVersion == formatSubVersion else {
            throw PoserAnimEncoderError.invalidData(
                "Unsupported .anim version \(version).\(subVersion)"
            )
        }
        let basePriority = try readInt32LE(data, offset: &offset)
        let duration = try readFloat32LE(data, offset: &offset)
        let emoteName = try readNullTerminatedUTF8(data, offset: &offset)
        let loopIn = try readFloat32LE(data, offset: &offset)
        let loopOut = try readFloat32LE(data, offset: &offset)
        let loopFlag = try readInt32LE(data, offset: &offset)
        let easeIn = try readFloat32LE(data, offset: &offset)
        let easeOut = try readFloat32LE(data, offset: &offset)
        let handPose = try readUInt32LE(data, offset: &offset)
        let jointCount = try readUInt32LE(data, offset: &offset)
        guard jointCount <= 256 else {
            throw PoserAnimEncoderError.invalidData("Joint count \(jointCount) exceeds limit")
        }

        var joints: [PoserAnimJointFrame] = []
        joints.reserveCapacity(Int(jointCount))
        for _ in 0 ..< jointCount {
            let jointName = try readNullTerminatedUTF8(data, offset: &offset)
            let jointPriority = try readInt32LE(data, offset: &offset)
            let rotKeyCount = try readInt32LE(data, offset: &offset)
            guard rotKeyCount >= 0, rotKeyCount <= 10_000 else {
                throw PoserAnimEncoderError.invalidData("Invalid rotation key count \(rotKeyCount)")
            }
            var rotKeys: [PoserAnimRotationKey] = []
            rotKeys.reserveCapacity(Int(rotKeyCount))
            for _ in 0 ..< rotKeyCount {
                let time = try readUInt16LE(data, offset: &offset)
                let qx = try readUInt16LE(data, offset: &offset)
                let qy = try readUInt16LE(data, offset: &offset)
                let qz = try readUInt16LE(data, offset: &offset)
                rotKeys.append(PoserAnimRotationKey(time: time, x: qx, y: qy, z: qz))
            }
            let posKeyCount = try readInt32LE(data, offset: &offset)
            guard posKeyCount >= 0, posKeyCount <= 10_000 else {
                throw PoserAnimEncoderError.invalidData("Invalid position key count \(posKeyCount)")
            }
            var posKeys: [PoserAnimPositionKey] = []
            posKeys.reserveCapacity(Int(posKeyCount))
            for _ in 0 ..< posKeyCount {
                let time = try readUInt16LE(data, offset: &offset)
                let px = try readUInt16LE(data, offset: &offset)
                let py = try readUInt16LE(data, offset: &offset)
                let pz = try readUInt16LE(data, offset: &offset)
                posKeys.append(PoserAnimPositionKey(time: time, x: px, y: py, z: pz))
            }
            joints.append(
                PoserAnimJointFrame(
                    jointName: jointName,
                    priority: jointPriority,
                    rotationKeys: rotKeys,
                    positionKeys: posKeys
                )
            )
        }

        let constraintCount = try readInt32LE(data, offset: &offset)
        return DecodedPoserAnim(
            version: version,
            subVersion: subVersion,
            basePriority: basePriority,
            duration: duration,
            emoteName: emoteName,
            loopIn: loopIn,
            loopOut: loopOut,
            loop: loopFlag != 0,
            easeIn: easeIn,
            easeOut: easeOut,
            handPose: handPose,
            joints: joints,
            constraintCount: constraintCount
        )
    }

    // MARK: - Little-Endian Binary Helpers

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendInt32LE(_ data: inout Data, _ value: Int32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendFloat32LE(_ data: inout Data, _ value: Float) {
        appendUInt32LE(&data, value.bitPattern)
    }

    private static func appendNullTerminatedUTF8(_ data: inout Data, _ string: String) {
        let sanitized = string.replacingOccurrences(of: "\0", with: "")
        data.append(contentsOf: sanitized.utf8)
        data.append(0)
    }

    private static func readUInt16LE(_ data: Data, offset: inout Int) throws -> UInt16 {
        guard offset + 2 <= data.count else {
            throw PoserAnimEncoderError.invalidData("Unexpected EOF reading UInt16 at \(offset)")
        }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        offset += 2
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, offset: inout Int) throws -> UInt32 {
        guard offset + 4 <= data.count else {
            throw PoserAnimEncoderError.invalidData("Unexpected EOF reading UInt32 at \(offset)")
        }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        offset += 4
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    private static func readInt32LE(_ data: Data, offset: inout Int) throws -> Int32 {
        Int32(bitPattern: try readUInt32LE(data, offset: &offset))
    }

    private static func readFloat32LE(_ data: Data, offset: inout Int) throws -> Float {
        Float(bitPattern: try readUInt32LE(data, offset: &offset))
    }

    private static func readNullTerminatedUTF8(_ data: Data, offset: inout Int) throws -> String {
        let start = offset
        while offset < data.count {
            if data[data.startIndex + offset] == 0 {
                let slice = data[(data.startIndex + start) ..< (data.startIndex + offset)]
                offset += 1
                return String(decoding: slice, as: UTF8.self)
            }
            offset += 1
        }
        throw PoserAnimEncoderError.invalidData("Unterminated string starting at \(start)")
    }
}
