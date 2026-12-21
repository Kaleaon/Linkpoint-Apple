// BvhAnimationEncoder.swift — Pure-Swift Biovision Hierarchy (.bvh) parser,
// keyframe optimizer, and Second Life binary `.anim` v1.0 (`LLKeyframeMotion`)
// serializer.
//
// Follows Firestorm/Second Life's `LLBVHLoader` pipeline:
//   1. Parse `HIERARCHY` (`ROOT`, `JOINT`, `End Site`, `OFFSET`, `CHANNELS`)
//      and `MOTION` (`Frames:`, `Frame Time:`, float frame matrix).
//   2. Map Poser/Mixamo/standard joint names (e.g. `hip` -> `mPelvis`,
//      `lShldr` -> `mShoulderLeft`) while preserving direct Second Life `m*`
//      and Bento bone names.
//   3. Convert per-frame Euler angle channels (in declared channel order) from
//      BVH Y-up coordinates into Second Life Z-up unit quaternions (`w >= 0`),
//      and convert root translation channels from inches to meters.
//   4. Optimize redundant intermediate rotation and position keyframes within
//      error tolerances while preserving animation endpoints.
//   5. Serialize into Second Life `LLKeyframeMotion` v1.0 little-endian binary
//      format (`version = 1`, `subVersion = 0`, quantized 16-bit keys).
//
// Pure Foundation (no UIKit, SwiftUI, or `linkpoint_base` imports) so
// `Package.swift` compiles and unit-tests it directly under `swift test`.

import Foundation

/// Standard Second Life hand poses matching Firestorm `LLFloaterBvhPreview` / `LLHandMotion`.
public enum BvhHandPose: UInt32, CaseIterable, Identifiable, Sendable {
    case spread = 0
    case relaxed = 1
    case pointBoth = 2
    case fist = 3
    case relaxedLeft = 4
    case pointLeft = 5
    case fistLeft = 6
    case relaxedRight = 7
    case pointRight = 8
    case fistRight = 9
    case saluteRight = 10
    case typing = 11
    case peaceRight = 12

    public var id: UInt32 { rawValue }

    public var displayName: String {
        switch self {
        case .spread: return "Spread"
        case .relaxed: return "Relaxed"
        case .pointBoth: return "Point Both"
        case .fist: return "Fist"
        case .relaxedLeft: return "Relaxed Left"
        case .pointLeft: return "Point Left"
        case .fistLeft: return "Fist Left"
        case .relaxedRight: return "Relaxed Right"
        case .pointRight: return "Point Right"
        case .fistRight: return "Fist Right"
        case .saluteRight: return "Salute Right"
        case .typing: return "Typing"
        case .peaceRight: return "Peace Right"
        }
    }
}

/// Standard Second Life facial expressions (emotes) matching Firestorm `LLFloaterBvhPreview`.
public enum BvhFacialExpression: String, CaseIterable, Identifiable, Sendable {
    case none = ""
    case afraid = "express_afraid_emote"
    case anger = "express_anger_emote"
    case bored = "express_bored_emote"
    case cry = "express_cry_emote"
    case disdain = "express_disdain_emote"
    case embarrassed = "express_embarrassed_emote"
    case frown = "express_frown"
    case kiss = "express_kiss"
    case laugh = "express_laugh_emote"
    case openMouth = "express_open_mouth"
    case repulsed = "express_repulsed_emote"
    case sad = "express_sad_emote"
    case shrug = "express_shrug_emote"
    case smile = "express_smile"
    case surprise = "express_surprise_emote"
    case tongueOut = "express_tongue_out"
    case toothsmile = "express_toothsmile"
    case wink = "express_wink_emote"
    case worry = "express_worry_emote"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .afraid: return "Afraid"
        case .anger: return "Anger"
        case .bored: return "Bored"
        case .cry: return "Cry"
        case .disdain: return "Disdain"
        case .embarrassed: return "Embarrassed"
        case .frown: return "Frown"
        case .kiss: return "Kiss"
        case .laugh: return "Laugh"
        case .openMouth: return "Open Mouth"
        case .repulsed: return "Repulsed"
        case .sad: return "Sad"
        case .shrug: return "Shrug"
        case .smile: return "Smile"
        case .surprise: return "Surprise"
        case .tongueOut: return "Tongue Out"
        case .toothsmile: return "Toothsmile"
        case .wink: return "Wink"
        case .worry: return "Worry"
        }
    }
}

/// User-configurable animation upload metadata modeled on Firestorm `LLBVHLoader`.
public struct BvhAnimationOptions: Equatable, Sendable {
    public var priority: Int
    public var loop: Bool
    public var loopInPercent: Float
    public var loopOutPercent: Float
    public var easeInSeconds: Float
    public var easeOutSeconds: Float
    public var handPose: BvhHandPose
    public var emote: BvhFacialExpression

    public init(
        priority: Int = 4,
        loop: Bool = false,
        loopInPercent: Float = 0.0,
        loopOutPercent: Float = 100.0,
        easeInSeconds: Float = 0.3,
        easeOutSeconds: Float = 0.3,
        handPose: BvhHandPose = .spread,
        emote: BvhFacialExpression = .none
    ) {
        self.priority = priority
        self.loop = loop
        self.loopInPercent = loopInPercent
        self.loopOutPercent = loopOutPercent
        self.easeInSeconds = easeInSeconds
        self.easeOutSeconds = easeOutSeconds
        self.handPose = handPose
        self.emote = emote
    }
}

/// Errors thrown while parsing or encoding a `.bvh` file.
public enum BvhAnimationEncoderError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case missingHierarchy
    case missingMotion
    case noValidJoints
    case zeroFrames
    case invalidFrameTime
    case durationTooLong(durationSeconds: Float, maxSeconds: Float)
    case insufficientFrameData(expected: Int, actual: Int)
    case invalidPriority(Int)
    case malformedSyntax(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "BVH animation payload is empty."
        case .missingHierarchy:
            return "BVH file is missing a HIERARCHY section."
        case .missingMotion:
            return "BVH file is missing a MOTION section."
        case .noValidJoints:
            return "BVH file contains no valid joints with animation channels."
        case .zeroFrames:
            return "BVH file contains zero animation frames."
        case .invalidFrameTime:
            return "BVH file has an invalid or non-positive Frame Time."
        case let .durationTooLong(duration, maxSec):
            return String(
                format: "BVH duration is %.1fs; Second Life limits animations to %.0f seconds.",
                duration,
                maxSec
            )
        case let .insufficientFrameData(expected, actual):
            return "BVH MOTION section has \(actual) channel values, but \(expected) are required."
        case let .invalidPriority(priority):
            return "Animation priority \(priority) is out of range (expected 0 to 6)."
        case let .malformedSyntax(detail):
            return "Malformed BVH file: \(detail)"
        }
    }
}

/// A single BVH motion channel declared in a `CHANNELS` line.
public enum BvhChannel: String, Equatable, Sendable {
    case xPosition = "Xposition"
    case yPosition = "Yposition"
    case zPosition = "Zposition"
    case xRotation = "Xrotation"
    case yRotation = "Yrotation"
    case zRotation = "Zrotation"

    init?(caseInsensitive raw: String) {
        switch raw.lowercased() {
        case "xposition": self = .xPosition
        case "yposition": self = .yPosition
        case "zposition": self = .zPosition
        case "xrotation": self = .xRotation
        case "yrotation": self = .yRotation
        case "zrotation": self = .zRotation
        default: return nil
        }
    }

    var isPosition: Bool {
        switch self {
        case .xPosition, .yPosition, .zPosition:
            return true
        case .xRotation, .yRotation, .zRotation:
            return false
        }
    }

    var isRotation: Bool { !isPosition }
}

/// One joint parsed from a BVH `HIERARCHY` block.
public struct ParsedBvhJoint: Equatable, Sendable {
    public let rawName: String
    public let mappedName: String
    public let isRoot: Bool
    public let offset: (Float, Float, Float)
    public let channels: [BvhChannel]
    public let channelStartIndex: Int

    public static func == (lhs: ParsedBvhJoint, rhs: ParsedBvhJoint) -> Bool {
        lhs.rawName == rhs.rawName
            && lhs.mappedName == rhs.mappedName
            && lhs.isRoot == rhs.isRoot
            && lhs.offset.0 == rhs.offset.0
            && lhs.offset.1 == rhs.offset.1
            && lhs.offset.2 == rhs.offset.2
            && lhs.channels == rhs.channels
            && lhs.channelStartIndex == rhs.channelStartIndex
    }
}

/// Complete parsed representation of a `.bvh` animation before serialization.
public struct ParsedBvhAnimation: Equatable, Sendable {
    public let joints: [ParsedBvhJoint]
    public let totalChannelsPerFrame: Int
    public let frameCount: Int
    public let frameTimeSeconds: Float
    public let durationSeconds: Float
    /// Flattened motion values (`frameCount * totalChannelsPerFrame`).
    public let frameValues: [Float]
}

/// Unit quaternion used by `BvhAnimationEncoder`.
public struct BvhQuaternion: Equatable, Sendable {
    public let x: Float
    public let y: Float
    public let z: Float
    public let w: Float

    public static let identity = BvhQuaternion(x: 0, y: 0, z: 0, w: 1)

    public init(x: Float, y: Float, z: Float, w: Float) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public func normalized() -> BvhQuaternion {
        guard x.isFinite, y.isFinite, z.isFinite, w.isFinite else { return .identity }
        let len = sqrt(x * x + y * y + z * z + w * w)
        guard len > 1e-6 else { return .identity }
        let sign: Float = w < 0 ? -1.0 : 1.0
        return BvhQuaternion(
            x: (x / len) * sign,
            y: (y / len) * sign,
            z: (z / len) * sign,
            w: (w / len) * sign
        )
    }

    static func * (lhs: BvhQuaternion, rhs: BvhQuaternion) -> BvhQuaternion {
        BvhQuaternion(
            x: lhs.w * rhs.x + lhs.x * rhs.w + lhs.y * rhs.z - lhs.z * rhs.y,
            y: lhs.w * rhs.y - lhs.x * rhs.z + lhs.y * rhs.w + lhs.z * rhs.x,
            z: lhs.w * rhs.z + lhs.x * rhs.y - lhs.y * rhs.x + lhs.z * rhs.w,
            w: lhs.w * rhs.w - lhs.x * rhs.x - lhs.y * rhs.y - lhs.z * rhs.z
        )
    }

    static func *= (lhs: inout BvhQuaternion, rhs: BvhQuaternion) {
        let product = lhs * rhs
        lhs = product
    }

    static func dot(_ a: BvhQuaternion, _ b: BvhQuaternion) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
    }

    /// Angular difference in radians between two unit quaternions.
    static func angleBetween(_ a: BvhQuaternion, _ b: BvhQuaternion) -> Float {
        let d = min(max(abs(dot(a, b)), 0.0), 1.0)
        return 2.0 * acos(d)
    }

    /// Normalized linear interpolation (adequate and fast for small inter-frame steps).
    static func nlerp(_ a: BvhQuaternion, _ b: BvhQuaternion, t: Float) -> BvhQuaternion {
        let sign: Float = dot(a, b) < 0 ? -1.0 : 1.0
        let invT = 1.0 - t
        return BvhQuaternion(
            x: a.x * invT + (b.x * sign) * t,
            y: a.y * invT + (b.y * sign) * t,
            z: a.z * invT + (b.z * sign) * t,
            w: a.w * invT + (b.w * sign) * t
        ).normalized()
    }
}

/// 3D vector in Second Life meters used for root position tracks.
public struct BvhVec3: Equatable, Sendable {
    public let x: Float
    public let y: Float
    public let z: Float

    public static let zero = BvhVec3(x: 0, y: 0, z: 0)

    public init(x: Float, y: Float, z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    static func lerp(_ a: BvhVec3, _ b: BvhVec3, t: Float) -> BvhVec3 {
        BvhVec3(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            z: a.z + (b.z - a.z) * t
        )
    }

    static func distance(_ a: BvhVec3, _ b: BvhVec3) -> Float {
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        return sqrt(dx * dx + dy * dy + dz * dz)
    }
}

/// Pure-Swift `.bvh` parser, optimizer, and Second Life `.anim` v1.0 serializer.
public enum BvhAnimationEncoder {
    public static let formatVersion: UInt16 = 1
    public static let formatSubVersion: UInt16 = 0
    public static let minPriority: Int = 0
    public static let maxPriority: Int = 6
    public static let maxDurationSeconds: Float = 60.0
    public static let maxPelvisOffsetMeters: Float = 5.0
    public static let inchesToMeters: Float = 0.0254
    /// Default angular tolerance (~0.3 deg) for keyframe pruning.
    public static let defaultRotationToleranceRadians: Float = 0.005
    /// Default positional tolerance (2 mm) for keyframe pruning.
    public static let defaultPositionToleranceMeters: Float = 0.002

    /// Standard Poser / BVH joint name to Second Life skeleton joint name mapping
    /// (case-insensitive keys). Direct Second Life `m*` and Bento names pass through.
    private static let poserToSlJointMap: [String: String] = [
        "hip": "mPelvis",
        "pelvis": "mPelvis",
        "abdomen": "mTorso",
        "waist": "mTorso",
        "torso": "mTorso",
        "chest": "mChest",
        "neck": "mNeck",
        "head": "mHead",
        "lcollar": "mCollarLeft",
        "rcollar": "mCollarRight",
        "lshldr": "mShoulderLeft",
        "rshldr": "mShoulderRight",
        "lshoulder": "mShoulderLeft",
        "rshoulder": "mShoulderRight",
        "lforearm": "mElbowLeft",
        "rforearm": "mElbowRight",
        "lelbow": "mElbowLeft",
        "relbow": "mElbowRight",
        "lhand": "mWristLeft",
        "rhand": "mWristRight",
        "lwrist": "mWristLeft",
        "rwrist": "mWristRight",
        "lthigh": "mHipLeft",
        "rthigh": "mHipRight",
        "lhip": "mHipLeft",
        "rhip": "mHipRight",
        "lshin": "mKneeLeft",
        "rshin": "mKneeRight",
        "lknee": "mKneeLeft",
        "rknee": "mKneeRight",
        "lfoot": "mAnkleLeft",
        "rfoot": "mAnkleRight",
        "lankle": "mAnkleLeft",
        "rankle": "mAnkleRight",
        "ltoe": "mToeLeft",
        "rtoe": "mToeRight",
        "lefteye": "mEyeLeft",
        "righteye": "mEyeRight",
        "leye": "mEyeLeft",
        "reye": "mEyeRight",
    ]

    /// Maps a BVH joint name to its Second Life skeleton equivalent.
    /// Known Poser aliases map to `m*` names; direct Second Life names are preserved.
    public static func mapJointName(_ rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if let mapped = poserToSlJointMap[trimmed.lowercased()] {
            return mapped
        }
        return trimmed
    }

    /// Returns `true` when `fileName` or leading bytes identify a BVH text file.
    public static func isBvhData(_ bytes: Data, fileName: String? = nil) -> Bool {
        if let fileName, fileName.lowercased().hasSuffix(".bvh") {
            return true
        }
        guard bytes.count >= 9 else { return false }
        let head = stripBom(String(decoding: bytes.prefix(64), as: UTF8.self))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return head.hasPrefix("HIERARCHY")
    }

    /// Validates raw `.bvh` bytes prior to upload quoting.
    /// Returns `nil` when valid, or an actionable error reason when invalid.
    public static func validateBvhForUpload(_ data: Data) -> String? {
        do {
            _ = try parse(data)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Parses a `.bvh` file into its joint hierarchy, timing, and motion frames.
    public static func parse(_ data: Data) throws -> ParsedBvhAnimation {
        guard !data.isEmpty else {
            throw BvhAnimationEncoderError.emptyInput
        }
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.components(separatedBy: .newlines)

        var lineIndex = 0
        while lineIndex < lines.count,
              lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lineIndex += 1
        }
        guard lineIndex < lines.count,
              lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                  .caseInsensitiveCompare("HIERARCHY") == .orderedSame else {
            throw BvhAnimationEncoderError.missingHierarchy
        }
        lineIndex += 1

        var joints: [ParsedBvhJoint] = []
        var totalChannels = 0
        var foundMotion = false

        struct PendingJoint {
            let rawName: String
            let isRoot: Bool
            let isEndSite: Bool
            var offset: (Float, Float, Float) = (0, 0, 0)
            var channels: [BvhChannel] = []
            var committed = false
        }

        var stack: [PendingJoint] = []

        func commitTopJointIfNeeded() {
            guard !stack.isEmpty else { return }
            let idx = stack.count - 1
            guard !stack[idx].committed, !stack[idx].isEndSite else { return }
            stack[idx].committed = true
            let pending = stack[idx]
            let startIdx = totalChannels
            totalChannels += pending.channels.count
            joints.append(
                ParsedBvhJoint(
                    rawName: pending.rawName,
                    mappedName: mapJointName(pending.rawName),
                    isRoot: pending.isRoot,
                    offset: pending.offset,
                    channels: pending.channels,
                    channelStartIndex: startIdx
                )
            )
        }

        while lineIndex < lines.count {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            lineIndex += 1
            if trimmed.isEmpty { continue }

            if trimmed.caseInsensitiveCompare("MOTION") == .orderedSame {
                commitTopJointIfNeeded()
                foundMotion = true
                break
            }

            let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let keyword = tokens.first else { continue }
            let upperKeyword = keyword.uppercased()

            if upperKeyword == "ROOT" || upperKeyword == "JOINT" {
                commitTopJointIfNeeded()
                let name = tokens.dropFirst().joined(separator: " ")
                guard !name.isEmpty else {
                    throw BvhAnimationEncoderError.malformedSyntax("\(upperKeyword) declaration is missing a name.")
                }
                stack.append(PendingJoint(rawName: name, isRoot: upperKeyword == "ROOT", isEndSite: false))
            } else if upperKeyword == "END", tokens.count >= 2, tokens[1].uppercased() == "SITE" {
                commitTopJointIfNeeded()
                stack.append(PendingJoint(rawName: "End Site", isRoot: false, isEndSite: true))
            } else if upperKeyword == "OFFSET" {
                guard tokens.count >= 4,
                      let ox = Float(tokens[1]),
                      let oy = Float(tokens[2]),
                      let oz = Float(tokens[3]),
                      ox.isFinite, oy.isFinite, oz.isFinite else {
                    throw BvhAnimationEncoderError.malformedSyntax("Invalid OFFSET line: \(trimmed)")
                }
                if !stack.isEmpty {
                    stack[stack.count - 1].offset = (ox, oy, oz)
                }
            } else if upperKeyword == "CHANNELS" {
                guard tokens.count >= 2, let declaredCount = Int(tokens[1]), declaredCount >= 0 else {
                    throw BvhAnimationEncoderError.malformedSyntax("Invalid CHANNELS count: \(trimmed)")
                }
                let channelTokens = Array(tokens.dropFirst(2))
                guard channelTokens.count >= declaredCount else {
                    throw BvhAnimationEncoderError.malformedSyntax("CHANNELS line declared \(declaredCount) channels but provided \(channelTokens.count).")
                }
                var parsedChannels: [BvhChannel] = []
                parsedChannels.reserveCapacity(declaredCount)
                for token in channelTokens.prefix(declaredCount) {
                    guard let channel = parseChannelToken(token) else {
                        throw BvhAnimationEncoderError.malformedSyntax("Unknown BVH channel \"\(token)\".")
                    }
                    parsedChannels.append(channel)
                }
                if !stack.isEmpty {
                    stack[stack.count - 1].channels = parsedChannels
                }
            } else if trimmed == "}" {
                commitTopJointIfNeeded()
                if !stack.isEmpty {
                    stack.removeLast()
                }
            }
        }

        guard foundMotion else {
            throw BvhAnimationEncoderError.missingMotion
        }

        let activeJoints = joints.filter { !$0.channels.isEmpty }
        guard !activeJoints.isEmpty, totalChannels > 0 else {
            throw BvhAnimationEncoderError.noValidJoints
        }

        var frameCount: Int?
        var frameTime: Float?
        var frameValues: [Float] = []

        while lineIndex < lines.count {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            lineIndex += 1
            if trimmed.isEmpty { continue }

            if frameCount == nil {
                if let value = extractHeaderValue(trimmed, prefix: "Frames:") {
                    guard let parsedFrames = Int(value) else {
                        throw BvhAnimationEncoderError.malformedSyntax("Invalid Frames count: \(value)")
                    }
                    frameCount = parsedFrames
                    continue
                }
            }

            if frameTime == nil {
                if let value = extractHeaderValue(trimmed, prefix: "Frame Time:") {
                    guard let parsedTime = Float(value) else {
                        throw BvhAnimationEncoderError.invalidFrameTime
                    }
                    frameTime = parsedTime
                    if let count = frameCount, count > 0 {
                        frameValues.reserveCapacity(count * totalChannels)
                    }
                    continue
                }
            }

            if frameCount != nil, frameTime != nil {
                for token in trimmed.split(whereSeparator: { $0.isWhitespace }) {
                    guard let val = Float(token), val.isFinite else {
                        throw BvhAnimationEncoderError.malformedSyntax("Non-numeric motion sample \"\(token)\".")
                    }
                    frameValues.append(val)
                }
            }
        }

        guard let frames = frameCount, frames > 0 else {
            throw BvhAnimationEncoderError.zeroFrames
        }
        guard let dt = frameTime, dt.isFinite, dt > 0 else {
            throw BvhAnimationEncoderError.invalidFrameTime
        }

        let duration = Float(frames) * dt
        if duration > maxDurationSeconds + 0.05 {
            throw BvhAnimationEncoderError.durationTooLong(
                durationSeconds: duration,
                maxSeconds: maxDurationSeconds
            )
        }

        let expectedValues = frames * totalChannels
        guard frameValues.count >= expectedValues else {
            throw BvhAnimationEncoderError.insufficientFrameData(
                expected: expectedValues,
                actual: frameValues.count
            )
        }

        return ParsedBvhAnimation(
            joints: joints,
            totalChannelsPerFrame: totalChannels,
            frameCount: frames,
            frameTimeSeconds: dt,
            durationSeconds: min(duration, maxDurationSeconds),
            frameValues: Array(frameValues.prefix(expectedValues))
        )
    }

    /// Converts BVH Euler channel angles (in degrees) into a Second Life Z-up
    /// unit quaternion (`w >= 0`), applying the cyclic right-handed swizzle
    /// `(X_bvh, Y_bvh, Z_bvh) -> (Y_sl, Z_sl, X_sl)`.
    public static func eulerToSlQuaternion(
        channels: [BvhChannel],
        values: [Float]
    ) -> BvhQuaternion {
        var result = BvhQuaternion.identity
        let degToRad = Float.pi / 180.0
        for (channel, degrees) in zip(channels, values) {
            guard channel.isRotation, degrees.isFinite else { continue }
            let halfAngle = degrees * degToRad * 0.5
            let s = sin(halfAngle)
            let c = cos(halfAngle)
            let axisQuat: BvhQuaternion
            switch channel {
            case .xRotation:
                // BVH +X maps to SL +Y.
                axisQuat = BvhQuaternion(x: 0, y: s, z: 0, w: c)
            case .yRotation:
                // BVH +Y maps to SL +Z.
                axisQuat = BvhQuaternion(x: 0, y: 0, z: s, w: c)
            case .zRotation:
                // BVH +Z maps to SL +X.
                axisQuat = BvhQuaternion(x: s, y: 0, z: 0, w: c)
            case .xPosition, .yPosition, .zPosition:
                continue
            }
            result *= axisQuat
        }
        return result.normalized()
    }

    /// Converts a BVH position delta (in inches) into Second Life meters
    /// `(X_sl = Z_bvh, Y_sl = X_bvh, Z_sl = Y_bvh)` clamped to `[-5, 5]`.
    public static func bvhPositionToSlMeters(bx: Float, by: Float, bz: Float) -> BvhVec3 {
        let sx = clamp(bz * inchesToMeters, min: -maxPelvisOffsetMeters, max: maxPelvisOffsetMeters)
        let sy = clamp(bx * inchesToMeters, min: -maxPelvisOffsetMeters, max: maxPelvisOffsetMeters)
        let sz = clamp(by * inchesToMeters, min: -maxPelvisOffsetMeters, max: maxPelvisOffsetMeters)
        return BvhVec3(x: sx, y: sy, z: sz)
    }

    /// Removes redundant intermediate rotation keyframes whose interpolated value
    /// stays within `toleranceRadians` of the original sample.
    public static func optimizeRotationKeys(
        _ keys: [(time: Float, quat: BvhQuaternion)],
        toleranceRadians: Float = defaultRotationToleranceRadians
    ) -> [(time: Float, quat: BvhQuaternion)] {
        guard keys.count > 2 else {
            if keys.count == 2,
               BvhQuaternion.angleBetween(keys[0].quat, keys[1].quat) <= toleranceRadians {
                return [keys[0]]
            }
            return keys
        }

        // Collapse completely static tracks to a single key at t = 0.
        let firstQuat = keys[0].quat
        if keys.allSatisfy({ BvhQuaternion.angleBetween(firstQuat, $0.quat) <= toleranceRadians }) {
            return [keys[0]]
        }

        var kept: [(time: Float, quat: BvhQuaternion)] = [keys[0]]
        var anchorIndex = 0
        var candidateIndex = 1

        while candidateIndex < keys.count - 1 {
            let nextIndex = candidateIndex + 1
            let start = keys[anchorIndex]
            let end = keys[nextIndex]
            let span = max(end.time - start.time, 1e-6)

            var allWithinTolerance = true
            for mid in (anchorIndex + 1) ... candidateIndex {
                let t = clamp((keys[mid].time - start.time) / span, min: 0, max: 1)
                let interp = BvhQuaternion.nlerp(start.quat, end.quat, t: t)
                if BvhQuaternion.angleBetween(interp, keys[mid].quat) > toleranceRadians {
                    allWithinTolerance = false
                    break
                }
            }

            if !allWithinTolerance {
                kept.append(keys[candidateIndex])
                anchorIndex = candidateIndex
            }
            candidateIndex += 1
        }

        kept.append(keys[keys.count - 1])
        return kept
    }

    /// Removes redundant intermediate position keyframes within `toleranceMeters`.
    public static func optimizePositionKeys(
        _ keys: [(time: Float, pos: BvhVec3)],
        toleranceMeters: Float = defaultPositionToleranceMeters
    ) -> [(time: Float, pos: BvhVec3)] {
        guard !keys.isEmpty else { return [] }
        // Omit position track entirely if every sample is effectively zero.
        if keys.allSatisfy({ BvhVec3.distance($0.pos, .zero) <= toleranceMeters }) {
            return []
        }
        guard keys.count > 2 else {
            if keys.count == 2, BvhVec3.distance(keys[0].pos, keys[1].pos) <= toleranceMeters {
                return [keys[0]]
            }
            return keys
        }

        let firstPos = keys[0].pos
        if keys.allSatisfy({ BvhVec3.distance(firstPos, $0.pos) <= toleranceMeters }) {
            return [keys[0]]
        }

        var kept: [(time: Float, pos: BvhVec3)] = [keys[0]]
        var anchorIndex = 0
        var candidateIndex = 1

        while candidateIndex < keys.count - 1 {
            let nextIndex = candidateIndex + 1
            let start = keys[anchorIndex]
            let end = keys[nextIndex]
            let span = max(end.time - start.time, 1e-6)

            var allWithinTolerance = true
            for mid in (anchorIndex + 1) ... candidateIndex {
                let t = clamp((keys[mid].time - start.time) / span, min: 0, max: 1)
                let interp = BvhVec3.lerp(start.pos, end.pos, t: t)
                if BvhVec3.distance(interp, keys[mid].pos) > toleranceMeters {
                    allWithinTolerance = false
                    break
                }
            }

            if !allWithinTolerance {
                kept.append(keys[candidateIndex])
                anchorIndex = candidateIndex
            }
            candidateIndex += 1
        }

        kept.append(keys[keys.count - 1])
        return kept
    }

    /// Quantizes a value in `[lower, upper]` to `UInt16` (`0...65535`),
    /// matching Second Life's `F32_to_U16`.
    public static func quantizeUInt16(_ value: Float, lower: Float, upper: Float) -> UInt16 {
        guard value.isFinite, upper > lower else { return 0 }
        let clamped = min(max(Double(value), Double(lower)), Double(upper))
        let normalized = (clamped - Double(lower)) / (Double(upper) - Double(lower))
        return UInt16(clamping: Int((normalized * 65535.0).rounded()))
    }

    /// Parses `.bvh` bytes and compiles them into a Second Life `LLKeyframeMotion`
    /// v1.0 binary `.anim` payload.
    public static func encode(
        _ data: Data,
        options: BvhAnimationOptions = BvhAnimationOptions()
    ) throws -> Data {
        guard (minPriority ... maxPriority).contains(options.priority) else {
            throw BvhAnimationEncoderError.invalidPriority(options.priority)
        }
        let parsed = try parse(data)
        return try serialize(parsed, options: options)
    }

    /// Serializes a parsed BVH animation into Second Life `LLKeyframeMotion` v1.0 binary bytes.
    public static func serialize(
        _ parsed: ParsedBvhAnimation,
        options: BvhAnimationOptions = BvhAnimationOptions()
    ) throws -> Data {
        guard (minPriority ... maxPriority).contains(options.priority) else {
            throw BvhAnimationEncoderError.invalidPriority(options.priority)
        }

        let duration = max(parsed.durationSeconds, 0.001)
        let loopInFraction = clamp(options.loopInPercent / 100.0, min: 0.0, max: 1.0)
        let loopOutFraction = clamp(options.loopOutPercent / 100.0, min: loopInFraction, max: 1.0)
        let loopInTime = duration * loopInFraction
        let loopOutTime = duration * loopOutFraction
        let easeIn = options.easeInSeconds.isFinite ? max(options.easeInSeconds, 0.0) : 0.0
        let easeOut = options.easeOutSeconds.isFinite ? max(options.easeOutSeconds, 0.0) : 0.0

        struct EncodedJointTrack {
            let name: String
            let rotationKeys: [(time: Float, quat: BvhQuaternion)]
            let positionKeys: [(time: Float, pos: BvhVec3)]
        }

        var tracks: [EncodedJointTrack] = []
        let animatedJoints = parsed.joints.filter { !$0.channels.isEmpty }
        tracks.reserveCapacity(animatedJoints.count)

        for joint in animatedJoints {
            let hasRot = joint.channels.contains(where: \.isRotation)
            let hasPos = joint.isRoot && joint.channels.contains(where: \.isPosition)

            var rawRotKeys: [(time: Float, quat: BvhQuaternion)] = []
            var rawPosKeys: [(time: Float, pos: BvhVec3)] = []
            if hasRot { rawRotKeys.reserveCapacity(parsed.frameCount) }
            if hasPos { rawPosKeys.reserveCapacity(parsed.frameCount) }

            var restPos: (Float, Float, Float)?

            for frameIdx in 0 ..< parsed.frameCount {
                let frameTime: Float
                if parsed.frameCount > 1 {
                    frameTime = Float(frameIdx) * (duration / Float(parsed.frameCount - 1))
                } else {
                    frameTime = 0.0
                }
                let base = frameIdx * parsed.totalChannelsPerFrame + joint.channelStartIndex
                var slice: [Float] = []
                slice.reserveCapacity(joint.channels.count)
                for offset in 0 ..< joint.channels.count {
                    slice.append(parsed.frameValues[base + offset])
                }

                if hasRot {
                    let q = eulerToSlQuaternion(channels: joint.channels, values: slice)
                    rawRotKeys.append((time: frameTime, quat: q))
                }

                if hasPos {
                    var px: Float = 0
                    var py: Float = 0
                    var pz: Float = 0
                    for (channel, value) in zip(joint.channels, slice) {
                        switch channel {
                        case .xPosition: px = value
                        case .yPosition: py = value
                        case .zPosition: pz = value
                        case .xRotation, .yRotation, .zRotation: break
                        }
                    }
                    if restPos == nil {
                        restPos = (px, py, pz)
                    }
                    let origin = restPos ?? (0, 0, 0)
                    let posMeters = bvhPositionToSlMeters(
                        bx: px - origin.0,
                        by: py - origin.1,
                        bz: pz - origin.2
                    )
                    rawPosKeys.append((time: frameTime, pos: posMeters))
                }
            }

            let optimizedRot = hasRot ? optimizeRotationKeys(rawRotKeys) : []
            let optimizedPos = hasPos ? optimizePositionKeys(rawPosKeys) : []
            if !optimizedRot.isEmpty || !optimizedPos.isEmpty {
                tracks.append(
                    EncodedJointTrack(
                        name: joint.mappedName,
                        rotationKeys: optimizedRot,
                        positionKeys: optimizedPos
                    )
                )
            }
        }

        guard !tracks.isEmpty else {
            throw BvhAnimationEncoderError.noValidJoints
        }

        let basePriority = Int32(options.priority)
        var out = Data()
        out.reserveCapacity(64 + tracks.count * 64)

        PoserAnimEncoder.appendUInt16LE(&out, formatVersion)
        PoserAnimEncoder.appendUInt16LE(&out, formatSubVersion)
        PoserAnimEncoder.appendInt32LE(&out, basePriority)
        PoserAnimEncoder.appendFloat32LE(&out, duration)
        PoserAnimEncoder.appendNullTerminatedUTF8(&out, serializedEmoteName(for: options.emote))
        PoserAnimEncoder.appendFloat32LE(&out, loopInTime)
        PoserAnimEncoder.appendFloat32LE(&out, loopOutTime)
        PoserAnimEncoder.appendInt32LE(&out, options.loop ? 1 : 0)
        PoserAnimEncoder.appendFloat32LE(&out, easeIn)
        PoserAnimEncoder.appendFloat32LE(&out, easeOut)
        PoserAnimEncoder.appendUInt32LE(&out, options.handPose.rawValue)
        PoserAnimEncoder.appendUInt32LE(&out, UInt32(tracks.count))

        for track in tracks {
            PoserAnimEncoder.appendNullTerminatedUTF8(&out, track.name)
            PoserAnimEncoder.appendInt32LE(&out, basePriority)

            PoserAnimEncoder.appendInt32LE(&out, Int32(track.rotationKeys.count))
            for key in track.rotationKeys {
                let q = key.quat.normalized()
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(key.time, lower: 0.0, upper: duration))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(q.x, lower: -1.0, upper: 1.0))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(q.y, lower: -1.0, upper: 1.0))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(q.z, lower: -1.0, upper: 1.0))
            }

            PoserAnimEncoder.appendInt32LE(&out, Int32(track.positionKeys.count))
            for key in track.positionKeys {
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(key.time, lower: 0.0, upper: duration))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(key.pos.x, lower: -maxPelvisOffsetMeters, upper: maxPelvisOffsetMeters))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(key.pos.y, lower: -maxPelvisOffsetMeters, upper: maxPelvisOffsetMeters))
                PoserAnimEncoder.appendUInt16LE(&out, quantizeUInt16(key.pos.z, lower: -maxPelvisOffsetMeters, upper: maxPelvisOffsetMeters))
            }
        }

        // No IK constraints.
        PoserAnimEncoder.appendInt32LE(&out, 0)
        return out
    }

    // MARK: - Private helpers

    private static func serializedEmoteName(for facialExpression: BvhFacialExpression) -> String {
        switch facialExpression {
        case .none: return ""
        case .afraid: return "Express_Afraid"
        case .anger: return "Express_Anger"
        case .bored: return "Express_Bored"
        case .cry: return "Express_Cry"
        case .disdain: return "Express_Disdain"
        case .embarrassed: return "Express_Embarrassed"
        case .frown: return "Express_Frown"
        case .kiss: return "Express_Kiss"
        case .laugh: return "Express_Laugh"
        case .openMouth: return "Express_Open_Mouth"
        case .repulsed: return "Express_Repulsed"
        case .sad: return "Express_Sad"
        case .shrug: return "Express_Shrug"
        case .smile: return "Express_Smile"
        case .surprise: return "Express_Surprise"
        case .tongueOut: return "Express_Tongue_Out"
        case .toothsmile: return "Express_Toothsmile"
        case .wink: return "Express_Wink"
        case .worry: return "Express_Worry"
        }
    }

    private static func stripBom(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }

    private static func parseChannelToken(_ token: String) -> BvhChannel? {
        BvhChannel(caseInsensitive: token)
    }

    private static func extractHeaderValue(_ line: String, prefix: String) -> String? {
        guard line.count >= prefix.count else { return nil }
        let startRange = line.startIndex ..< line.index(line.startIndex, offsetBy: prefix.count)
        guard line[startRange].caseInsensitiveCompare(prefix) == .orderedSame else { return nil }
        return line[startRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func clamp(_ value: Float, min minValue: Float, max maxValue: Float) -> Float {
        guard value.isFinite else { return minValue }
        return Swift.min(Swift.max(value, minValue), maxValue)
    }
}
