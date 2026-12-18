// BvhToAnimEncoder.swift — Pure-Swift Biovision Hierarchy (.bvh) parser and
// Second Life binary `.anim` v1.0 encoder.
//
// Modeled on Firestorm `LLBVHLoader`, `OggVorbisCodec`, and `PoserAnimEncoder`:
// parses BVH `HIERARCHY` and `MOTION` sections, resolves Second Life and Bento
// joint aliases, converts Euler angles in declared channel order to Second Life
// joint quaternions (mapping BVH Y-up to SL Z-up), converts position channels
// from inches to meters, and serializes little-endian `.anim` v1.0 payloads
// enforcing Second Life's 60-second duration limit and 250 KB size limit.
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

/// Errors thrown while validating, parsing, or encoding a `.bvh` animation.
public enum BvhEncoderError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case missingHierarchy
    case missingMotion
    case noJoints
    case noRecognizedJoints
    case noFrames
    case invalidFrameTime
    case durationTooLong(Float)
    case malformedChannelCount
    case insufficientFrameData(expected: Int, actual: Int, frame: Int)
    case invalidPriority(Int)
    case encodedSizeExceedsLimit(actual: Int, limit: Int)
    case malformedSyntax(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "BVH animation payload is empty."
        case .missingHierarchy:
            return "BVH file is missing a HIERARCHY section."
        case .missingMotion:
            return "BVH file is missing a MOTION section."
        case .noJoints:
            return "No ROOT or JOINT hierarchy found in BVH file."
        case .noRecognizedJoints:
            return "BVH file contains no recognized Second Life or Bento skeleton joints."
        case .noFrames:
            return "BVH file contains zero motion frames."
        case .invalidFrameTime:
            return "BVH Frame Time must be a finite positive number."
        case let .durationTooLong(duration):
            return "Animation duration is \(String(format: "%.1fs", duration)); Second Life limits animations to 60 seconds."
        case .malformedChannelCount:
            return "BVH CHANNELS declaration is malformed."
        case let .insufficientFrameData(expected, actual, frame):
            return "BVH frame \(frame) has \(actual) values, expected \(expected)."
        case let .invalidPriority(priority):
            return "Animation priority \(priority) is out of range (must be 0 to 6)."
        case let .encodedSizeExceedsLimit(actual, limit):
            return "Encoded .anim size (\(actual) bytes) exceeds the Second Life \(limit / 1000) KB limit."
        case let .malformedSyntax(reason):
            return "Malformed BVH syntax: \(reason)"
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
}

/// A parsed joint node from a BVH `HIERARCHY` tree.
public struct BvhParsedJoint: Equatable, Sendable {
    public let rawName: String
    public let resolvedName: String?
    public let parentName: String?
    public let offsetX: Float
    public let offsetY: Float
    public let offsetZ: Float
    public let channels: [BvhChannel]
    public let channelStartIndex: Int
    public let isRoot: Bool
}

/// A fully parsed BVH document (`HIERARCHY` + `MOTION`).
public struct BvhParsedMotion: Equatable, Sendable {
    public let joints: [BvhParsedJoint]
    public let totalChannels: Int
    public let frameCount: Int
    public let frameTime: Float
    public let frames: [[Float]]

    public var duration: Float {
        Float(frameCount) * frameTime
    }
}

/// Pure-Swift BVH-to-Second Life `.anim` v1.0 validator, parser, and encoder.
public enum BvhToAnimEncoder {
    public static let formatVersion: UInt16 = 1
    public static let formatSubVersion: UInt16 = 0
    public static let minPriority: Int = 0
    public static let maxPriority: Int = 6
    public static let maxDurationSeconds: Float = 60.0
    public static let maxEncodedByteSize: Int = 250_000
    public static let maxJoints: Int = 256
    public static let maxPositionMeters: Float = 5.0
    public static let inchesToMeters: Float = 0.0254

    private struct RawQuat {
        var x: Float
        var y: Float
        var z: Float
        var w: Float

        static let identity = RawQuat(x: 0, y: 0, z: 0, w: 1)

        func normalized() -> RawQuat {
            let len = sqrt(x * x + y * y + z * z + w * w)
            guard len > 1e-6 else { return .identity }
            let inv = 1.0 / len
            return RawQuat(x: x * inv, y: y * inv, z: z * inv, w: w * inv)
        }

        static func * (lhs: RawQuat, rhs: RawQuat) -> RawQuat {
            RawQuat(
                x: lhs.w * rhs.x + lhs.x * rhs.w + lhs.y * rhs.z - lhs.z * rhs.y,
                y: lhs.w * rhs.y - lhs.x * rhs.z + lhs.y * rhs.w + lhs.z * rhs.x,
                z: lhs.w * rhs.z + lhs.x * rhs.y - lhs.y * rhs.x + lhs.z * rhs.w,
                w: lhs.w * rhs.w - lhs.x * rhs.x - lhs.y * rhs.y - lhs.z * rhs.z
            )
        }

        static func *= (lhs: inout RawQuat, rhs: RawQuat) {
            lhs = lhs * rhs
        }

        static func fromAxisAngle(ax: Float, ay: Float, az: Float, radians: Float) -> RawQuat {
            let half = radians * 0.5
            let s = sin(half)
            let c = cos(half)
            return RawQuat(x: ax * s, y: ay * s, z: az * s, w: c)
        }
    }

    private struct QuantizedKey: Equatable {
        let time: UInt16
        let x: UInt16
        let y: UInt16
        let z: UInt16

        func sameValue(as other: QuantizedKey) -> Bool {
            x == other.x && y == other.y && z == other.z
        }
    }

    private struct EncodedJointTrack {
        let jointName: String
        let rotationKeys: [QuantizedKey]
        let positionKeys: [QuantizedKey]
    }

    // MARK: - Canonical SL & Bento Joint Alias Resolution

    private static let canonicalJointByLowercase: [String: String] = {
        var map: [String: String] = [:]
        for joint in AnimRigJoints.joints {
            map[joint.name.lowercased()] = joint.name
        }
        return map
    }()

    /// Poser, Firestorm `LLBVHLoader`, and common mocap aliases mapped to canonical Second Life joint names.
    private static let jointAliases: [String: String] = [
        "hip": "mPelvis",
        "hips": "mPelvis",
        "pelvis": "mPelvis",
        "root": "mPelvis",
        "abdomen": "mTorso",
        "waist": "mTorso",
        "torso": "mTorso",
        "spine": "mTorso",
        "chest": "mChest",
        "upperchest": "mChest",
        "neck": "mNeck",
        "head": "mHead",
        "skull": "mSkull",
        "leye": "mEyeLeft",
        "lefteye": "mEyeLeft",
        "eyeleft": "mEyeLeft",
        "reye": "mEyeRight",
        "righteye": "mEyeRight",
        "eyeright": "mEyeRight",
        "lcollar": "mCollarLeft",
        "leftcollar": "mCollarLeft",
        "leftclavicle": "mCollarLeft",
        "lshldr": "mShoulderLeft",
        "lshoulder": "mShoulderLeft",
        "leftshoulder": "mShoulderLeft",
        "leftarm": "mShoulderLeft",
        "leftupperarm": "mShoulderLeft",
        "lforearm": "mElbowLeft",
        "lelbow": "mElbowLeft",
        "leftforearm": "mElbowLeft",
        "leftelbow": "mElbowLeft",
        "lhand": "mWristLeft",
        "lwrist": "mWristLeft",
        "lefthand": "mWristLeft",
        "leftwrist": "mWristLeft",
        "rcollar": "mCollarRight",
        "rightcollar": "mCollarRight",
        "rightclavicle": "mCollarRight",
        "rshldr": "mShoulderRight",
        "rshoulder": "mShoulderRight",
        "rightshoulder": "mShoulderRight",
        "rightarm": "mShoulderRight",
        "rightupperarm": "mShoulderRight",
        "rforearm": "mElbowRight",
        "relbow": "mElbowRight",
        "rightforearm": "mElbowRight",
        "rightelbow": "mElbowRight",
        "rhand": "mWristRight",
        "rwrist": "mWristRight",
        "righthand": "mWristRight",
        "rightwrist": "mWristRight",
        "lthigh": "mHipLeft",
        "lhip": "mHipLeft",
        "leftthigh": "mHipLeft",
        "leftupleg": "mHipLeft",
        "lefthip": "mHipLeft",
        "lshin": "mKneeLeft",
        "lknee": "mKneeLeft",
        "leftshin": "mKneeLeft",
        "leftleg": "mKneeLeft",
        "leftknee": "mKneeLeft",
        "lfoot": "mAnkleLeft",
        "lankle": "mAnkleLeft",
        "leftfoot": "mAnkleLeft",
        "leftankle": "mAnkleLeft",
        "ltoe": "mToeLeft",
        "lefttoe": "mToeLeft",
        "lefttoebase": "mToeLeft",
        "rthigh": "mHipRight",
        "rhip": "mHipRight",
        "rightthigh": "mHipRight",
        "rightupleg": "mHipRight",
        "righthip": "mHipRight",
        "rshin": "mKneeRight",
        "rknee": "mKneeRight",
        "rightshin": "mKneeRight",
        "rightleg": "mKneeRight",
        "rightknee": "mKneeRight",
        "rfoot": "mAnkleRight",
        "rankle": "mAnkleRight",
        "rightfoot": "mAnkleRight",
        "rightankle": "mAnkleRight",
        "rtoe": "mToeRight",
        "righttoe": "mToeRight",
        "righttoebase": "mToeRight",
    ]

    /// Resolves a BVH joint name (including Poser, Mixamo, Second Life `m*`, and Bento names)
    /// to a canonical Second Life skeleton joint name, or `nil` if unrecognized.
    public static func resolveJointName(_ rawName: String) -> String? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Strip common namespace prefixes like "mixamorig:", "avatar:", "sl:".
        let stripped: String
        if let colonIndex = trimmed.lastIndex(of: ":") {
            stripped = String(trimmed[trimmed.index(after: colonIndex)...])
        } else {
            stripped = trimmed
        }
        guard !stripped.isEmpty else { return nil }

        // Exact match in canonical Second Life / Bento rig table.
        if AnimRigJoints.index[stripped] != nil {
            return stripped
        }

        let lower = stripped.lowercased()

        // Normalize underscores/spaces/hyphens for alias lookup before case-insensitive
        // rig lookup so Poser/Mixamo names like "chest", "neck", "head", and "pelvis"
        // resolve to skeleton bones (mChest, mNeck, mHead, mPelvis) rather than
        // uppercase collision volumes (CHEST, NECK, HEAD, PELVIS).
        let compact = lower
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        if let alias = jointAliases[compact] {
            return alias
        }
        if let canonical = canonicalJointByLowercase["m\(compact)"] {
            return canonical
        }
        if let canonical = canonicalJointByLowercase[lower] {
            return canonical
        }
        return nil
    }

    // MARK: - Detection & Validation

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

    /// Validates a raw `.bvh` file locally before any `NewFileAgentInventory` Step 1 quote.
    /// Returns `nil` when the BVH is valid and encodable, or an actionable error message otherwise.
    public static func validateBvhForUpload(
        _ bytes: Data,
        options: BvhAnimationOptions = BvhAnimationOptions()
    ) -> String? {
        do {
            _ = try encode(bytes, options: options)
            return nil
        } catch let error as BvhEncoderError {
            return error.localizedDescription
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - BVH Parsing

    /// Parses a BVH text payload into its joint hierarchy and motion frame samples.
    public static func parseBvh(_ bytes: Data) throws -> BvhParsedMotion {
        guard !bytes.isEmpty else {
            throw BvhEncoderError.emptyInput
        }
        let rawText = stripBom(String(decoding: bytes, as: UTF8.self))
        let lines = rawText.components(separatedBy: .newlines)

        guard let hierarchyIdx = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "HIERARCHY"
        }) else {
            throw BvhEncoderError.missingHierarchy
        }

        guard let motionIdx = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "MOTION"
        }), motionIdx > hierarchyIdx else {
            throw BvhEncoderError.missingMotion
        }

        var joints: [BvhParsedJoint] = []
        var totalChannels = 0
        var lineIndex = hierarchyIdx + 1

        try parseHierarchyNodes(
            lines: lines,
            endIndex: motionIdx,
            lineIndex: &lineIndex,
            parentName: nil,
            joints: &joints,
            totalChannels: &totalChannels
        )

        guard !joints.isEmpty else {
            throw BvhEncoderError.noJoints
        }

        // Parse MOTION header: Frames & Frame Time.
        var motionCursor = motionIdx + 1
        var frameCount: Int?
        var frameTime: Float?

        while motionCursor < lines.count {
            let trimmed = lines[motionCursor].trimmingCharacters(in: .whitespacesAndNewlines)
            motionCursor += 1
            if trimmed.isEmpty { continue }
            let lower = trimmed.lowercased()
            if lower.hasPrefix("frames:") {
                let valueStr = trimmed.dropFirst("frames:".count).trimmingCharacters(in: .whitespaces)
                frameCount = Int(valueStr)
            } else if lower.hasPrefix("frame time:") {
                let valueStr = trimmed.dropFirst("frame time:".count).trimmingCharacters(in: .whitespaces)
                frameTime = Float(valueStr)
                break
            } else {
                // Unexpected line before Frames/Frame Time
                break
            }
        }

        guard let parsedFrameCount = frameCount, parsedFrameCount > 0 else {
            throw BvhEncoderError.noFrames
        }
        guard let parsedFrameTime = frameTime, parsedFrameTime.isFinite, parsedFrameTime > 0 else {
            throw BvhEncoderError.invalidFrameTime
        }

        let duration = Float(parsedFrameCount) * parsedFrameTime
        if duration > maxDurationSeconds {
            throw BvhEncoderError.durationTooLong(duration)
        }

        var frames: [[Float]] = []
        frames.reserveCapacity(parsedFrameCount)

        if totalChannels > 0 {
            var remainingValues: [Float] = []
            remainingValues.reserveCapacity(parsedFrameCount * totalChannels)
            for idx in motionCursor ..< lines.count {
                let trimmed = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                for part in parts {
                    guard let val = Float(part), val.isFinite else {
                        throw BvhEncoderError.malformedSyntax("Non-numeric motion value '\(part)'")
                    }
                    remainingValues.append(val)
                }
            }

            let expectedTotal = parsedFrameCount * totalChannels
            if remainingValues.count < expectedTotal {
                let failingFrame = remainingValues.count / totalChannels
                let actualInFrame = remainingValues.count % totalChannels
                throw BvhEncoderError.insufficientFrameData(
                    expected: totalChannels,
                    actual: actualInFrame,
                    frame: failingFrame
                )
            }

            for f in 0 ..< parsedFrameCount {
                let start = f * totalChannels
                frames.append(Array(remainingValues[start ..< (start + totalChannels)]))
            }
        } else {
            for _ in 0 ..< parsedFrameCount {
                frames.append([])
            }
        }

        return BvhParsedMotion(
            joints: joints,
            totalChannels: totalChannels,
            frameCount: parsedFrameCount,
            frameTime: parsedFrameTime,
            frames: frames
        )
    }

    private static func parseHierarchyNodes(
        lines: [String],
        endIndex: Int,
        lineIndex: inout Int,
        parentName: String?,
        joints: inout [BvhParsedJoint],
        totalChannels: inout Int
    ) throws {
        while lineIndex < endIndex {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                lineIndex += 1
                continue
            }
            if trimmed == "}" {
                lineIndex += 1
                return
            }

            let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let keyword = tokens.first?.uppercased() else {
                lineIndex += 1
                continue
            }

            if keyword == "ROOT" || keyword == "JOINT" {
                let isRoot = keyword == "ROOT"
                let rawName = tokens.count > 1 ? tokens.dropFirst().joined(separator: " ") : ""
                let resolvedName = resolveJointName(rawName)
                lineIndex += 1

                // Expect opening brace '{'
                try consumeOpeningBrace(lines: lines, endIndex: endIndex, lineIndex: &lineIndex)

                var offsetX: Float = 0
                var offsetY: Float = 0
                var offsetZ: Float = 0
                var channels: [BvhChannel] = []
                let channelStart = totalChannels
                var jointRecorded = false

                func recordJointIfNeeded() {
                    guard !jointRecorded else { return }
                    jointRecorded = true
                    joints.append(
                        BvhParsedJoint(
                            rawName: rawName,
                            resolvedName: resolvedName,
                            parentName: parentName,
                            offsetX: offsetX,
                            offsetY: offsetY,
                            offsetZ: offsetZ,
                            channels: channels,
                            channelStartIndex: channelStart,
                            isRoot: isRoot
                        )
                    )
                    totalChannels += channels.count
                }

                while lineIndex < endIndex {
                    let inner = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                    if inner.isEmpty {
                        lineIndex += 1
                        continue
                    }
                    if inner == "}" {
                        recordJointIfNeeded()
                        lineIndex += 1
                        break
                    }
                    let innerTokens = inner.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                    let innerKey = innerTokens.first?.uppercased() ?? ""
                    if innerKey == "OFFSET" {
                        if innerTokens.count >= 4 {
                            offsetX = Float(innerTokens[1]) ?? 0
                            offsetY = Float(innerTokens[2]) ?? 0
                            offsetZ = Float(innerTokens[3]) ?? 0
                        }
                        lineIndex += 1
                    } else if innerKey == "CHANNELS" {
                        guard innerTokens.count >= 2,
                              let count = Int(innerTokens[1]),
                              count >= 0,
                              innerTokens.count >= 2 + count else {
                            throw BvhEncoderError.malformedChannelCount
                        }
                        channels = []
                        channels.reserveCapacity(count)
                        for cIdx in 0 ..< count {
                            guard let ch = BvhChannel(caseInsensitive: innerTokens[2 + cIdx]) else {
                                throw BvhEncoderError.malformedChannelCount
                            }
                            channels.append(ch)
                        }
                        lineIndex += 1
                    } else if innerKey == "JOINT" || innerKey == "ROOT" {
                        recordJointIfNeeded()
                        try parseHierarchyNodes(
                            lines: lines,
                            endIndex: endIndex,
                            lineIndex: &lineIndex,
                            parentName: resolvedName ?? rawName,
                            joints: &joints,
                            totalChannels: &totalChannels
                        )
                    } else if innerKey == "END" {
                        recordJointIfNeeded()
                        lineIndex += 1
                        try skipBraceBlock(lines: lines, endIndex: endIndex, lineIndex: &lineIndex)
                    } else {
                        lineIndex += 1
                    }
                }
                recordJointIfNeeded()
            } else if keyword == "END" {
                lineIndex += 1
                try skipBraceBlock(lines: lines, endIndex: endIndex, lineIndex: &lineIndex)
            } else {
                lineIndex += 1
            }
        }
    }

    private static func consumeOpeningBrace(
        lines: [String],
        endIndex: Int,
        lineIndex: inout Int
    ) throws {
        while lineIndex < endIndex {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                lineIndex += 1
                continue
            }
            if trimmed == "{" {
                lineIndex += 1
                return
            }
            throw BvhEncoderError.malformedSyntax("Expected '{' in HIERARCHY block, found '\(trimmed)'")
        }
        throw BvhEncoderError.malformedSyntax("Unexpected end of HIERARCHY before '{'")
    }

    private static func skipBraceBlock(
        lines: [String],
        endIndex: Int,
        lineIndex: inout Int
    ) throws {
        try consumeOpeningBrace(lines: lines, endIndex: endIndex, lineIndex: &lineIndex)
        var depth = 1
        while lineIndex < endIndex && depth > 0 {
            let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            lineIndex += 1
            if trimmed == "{" {
                depth += 1
            } else if trimmed == "}" {
                depth -= 1
            }
        }
    }

    // MARK: - Encoding to Second Life Binary .anim v1.0

    /// Encodes a raw `.bvh` file into a Second Life binary `.anim` v1.0 payload.
    public static func encode(
        _ bytes: Data,
        options: BvhAnimationOptions = BvhAnimationOptions()
    ) throws -> Data {
        guard (minPriority ... maxPriority).contains(options.priority) else {
            throw BvhEncoderError.invalidPriority(options.priority)
        }

        let parsed = try parseBvh(bytes)
        let duration = parsed.duration
        guard duration.isFinite, duration > 0 else {
            throw BvhEncoderError.invalidFrameTime
        }
        guard duration <= maxDurationSeconds else {
            throw BvhEncoderError.durationTooLong(duration)
        }

        var tracks: [EncodedJointTrack] = []
        var seenJointNames: Set<String> = []

        for joint in parsed.joints {
            guard let slJointName = joint.resolvedName else { continue }
            guard !seenJointNames.contains(slJointName) else { continue }

            let hasRotation = joint.channels.contains {
                $0 == .xRotation || $0 == .yRotation || $0 == .zRotation
            }
            let hasPosition = joint.channels.contains {
                $0 == .xPosition || $0 == .yPosition || $0 == .zPosition
            }
            guard hasRotation || hasPosition else { continue }

            seenJointNames.insert(slJointName)

            var rotKeys: [QuantizedKey] = []
            var posKeys: [QuantizedKey] = []

            if hasRotation {
                rotKeys.reserveCapacity(parsed.frameCount)
            }
            if hasPosition {
                posKeys.reserveCapacity(parsed.frameCount)
            }

            let baseFrame = parsed.frames.first ?? []
            let basePos = hasPosition ? extractPositionMeters(joint: joint, frame: baseFrame) : (x: Float(0), y: Float(0), z: Float(0))

            for frameIdx in 0 ..< parsed.frameCount {
                let frame = parsed.frames[frameIdx]
                let timeSec: Float = parsed.frameCount > 1
                    ? (Float(frameIdx) / Float(parsed.frameCount - 1)) * duration
                    : 0.0
                let quantizedTime = quantizeTime(timeSec, duration: duration)

                if hasRotation {
                    let quat = extractSlQuaternion(joint: joint, frame: frame)
                    let q = quantizeRawQuaternion(quat)
                    rotKeys.append(QuantizedKey(time: quantizedTime, x: q.x, y: q.y, z: q.z))
                }

                if hasPosition {
                    let pos = extractPositionMeters(joint: joint, frame: frame)
                    // Express pelvis/joint position relative to frame 0 reference unless single-frame.
                    let dx = parsed.frameCount > 1 ? (pos.x - basePos.x) : pos.x
                    let dy = parsed.frameCount > 1 ? (pos.y - basePos.y) : pos.y
                    let dz = parsed.frameCount > 1 ? (pos.z - basePos.z) : pos.z
                    let qx = quantizePositionComponent(dx)
                    let qy = quantizePositionComponent(dy)
                    let qz = quantizePositionComponent(dz)
                    posKeys.append(QuantizedKey(time: quantizedTime, x: qx, y: qy, z: qz))
                }
            }

            let prunedRot = pruneRedundantKeys(rotKeys)
            let prunedPos: [QuantizedKey]
            if posKeys.isEmpty {
                prunedPos = []
            } else {
                let pruned = pruneRedundantKeys(posKeys)
                // Omit zero-delta position tracks for non-root joints to keep payload compact.
                let zeroPos = quantizePositionComponent(0)
                let allZero = pruned.allSatisfy { $0.x == zeroPos && $0.y == zeroPos && $0.z == zeroPos }
                prunedPos = (!joint.isRoot && allZero) ? [] : pruned
            }

            tracks.append(
                EncodedJointTrack(
                    jointName: slJointName,
                    rotationKeys: prunedRot,
                    positionKeys: prunedPos
                )
            )
            if tracks.count >= maxJoints {
                break
            }
        }

        guard !tracks.isEmpty else {
            throw BvhEncoderError.noRecognizedJoints
        }

        let safeLoopInPct = options.loopInPercent.isFinite ? min(max(options.loopInPercent, 0.0), 100.0) : 0.0
        let safeLoopOutPct = options.loopOutPercent.isFinite ? min(max(options.loopOutPercent, safeLoopInPct), 100.0) : 100.0
        let loopInSec = (safeLoopInPct / 100.0) * duration
        let loopOutSec = (safeLoopOutPct / 100.0) * duration
        let safeEaseIn = options.easeInSeconds.isFinite ? min(max(options.easeInSeconds, 0.0), 10.0) : 0.3
        let safeEaseOut = options.easeOutSeconds.isFinite ? min(max(options.easeOutSeconds, 0.0), 10.0) : 0.3
        let basePriority = Int32(options.priority)

        var data = Data()
        data.reserveCapacity(128 + tracks.count * 64)

        appendUInt16LE(&data, formatVersion)
        appendUInt16LE(&data, formatSubVersion)
        appendInt32LE(&data, basePriority)
        appendFloat32LE(&data, duration)
        appendNullTerminatedUTF8(&data, options.emote.rawValue)
        appendFloat32LE(&data, loopInSec)
        appendFloat32LE(&data, loopOutSec)
        appendInt32LE(&data, options.loop ? 1 : 0)
        appendFloat32LE(&data, safeEaseIn)
        appendFloat32LE(&data, safeEaseOut)
        appendUInt32LE(&data, options.handPose.rawValue)
        appendUInt32LE(&data, UInt32(tracks.count))

        for track in tracks {
            appendNullTerminatedUTF8(&data, track.jointName)
            appendInt32LE(&data, basePriority)

            appendInt32LE(&data, Int32(track.rotationKeys.count))
            for key in track.rotationKeys {
                appendUInt16LE(&data, key.time)
                appendUInt16LE(&data, key.x)
                appendUInt16LE(&data, key.y)
                appendUInt16LE(&data, key.z)
            }

            appendInt32LE(&data, Int32(track.positionKeys.count))
            for key in track.positionKeys {
                appendUInt16LE(&data, key.time)
                appendUInt16LE(&data, key.x)
                appendUInt16LE(&data, key.y)
                appendUInt16LE(&data, key.z)
            }
        }

        // Zero IK constraints.
        appendInt32LE(&data, 0)

        if data.count > maxEncodedByteSize {
            throw BvhEncoderError.encodedSizeExceedsLimit(
                actual: data.count,
                limit: maxEncodedByteSize
            )
        }

        return data
    }

    // MARK: - Math & Quantization Helpers

    /// Composes BVH Euler rotation channels in declared order, mapping BVH Y-up axes
    /// into Second Life Z-up coordinates (`SL.x = BVH.z`, `SL.y = BVH.x`, `SL.z = BVH.y`).
    private static func extractSlQuaternion(joint: BvhParsedJoint, frame: [Float]) -> RawQuat {
        var result = RawQuat.identity
        let degToRad = Float.pi / 180.0
        for (idx, channel) in joint.channels.enumerated() {
            let valueIndex = joint.channelStartIndex + idx
            guard valueIndex < frame.count else { continue }
            let radians = frame[valueIndex] * degToRad
            switch channel {
            case .xRotation:
                // BVH +X maps to SL +Y
                result *= RawQuat.fromAxisAngle(ax: 0, ay: 1, az: 0, radians: radians)
            case .yRotation:
                // BVH +Y maps to SL +Z
                result *= RawQuat.fromAxisAngle(ax: 0, ay: 0, az: 1, radians: radians)
            case .zRotation:
                // BVH +Z maps to SL +X
                result *= RawQuat.fromAxisAngle(ax: 1, ay: 0, az: 0, radians: radians)
            case .xPosition, .yPosition, .zPosition:
                break
            }
        }
        return result.normalized()
    }

    /// Extracts BVH position channels (in inches) and maps them into Second Life Z-up meters.
    private static func extractPositionMeters(
        joint: BvhParsedJoint,
        frame: [Float]
    ) -> (x: Float, y: Float, z: Float) {
        var bvhX: Float = 0
        var bvhY: Float = 0
        var bvhZ: Float = 0
        for (idx, channel) in joint.channels.enumerated() {
            let valueIndex = joint.channelStartIndex + idx
            guard valueIndex < frame.count else { continue }
            switch channel {
            case .xPosition: bvhX = frame[valueIndex]
            case .yPosition: bvhY = frame[valueIndex]
            case .zPosition: bvhZ = frame[valueIndex]
            case .xRotation, .yRotation, .zRotation: break
            }
        }
        return (
            x: bvhZ * inchesToMeters,
            y: bvhX * inchesToMeters,
            z: bvhY * inchesToMeters
        )
    }

    private static func quantizeRawQuaternion(_ quat: RawQuat) -> (x: UInt16, y: UInt16, z: UInt16) {
        let n = quat.normalized()
        let sign: Float = n.w < 0 ? -1.0 : 1.0
        return (
            PoserAnimEncoder.quantizeUnitComponent(n.x * sign),
            PoserAnimEncoder.quantizeUnitComponent(n.y * sign),
            PoserAnimEncoder.quantizeUnitComponent(n.z * sign)
        )
    }

    /// Quantizes time `t` in `[0, duration]` to `UInt16` (`0...65535`).
    public static func quantizeTime(_ time: Float, duration: Float) -> UInt16 {
        guard time.isFinite, duration.isFinite, duration > 0 else { return 0 }
        let normalized = min(max(Double(time) / Double(duration), 0.0), 1.0)
        return UInt16(clamping: Int((normalized * 65535.0).rounded()))
    }

    /// Quantizes a position component in `[-5.0, 5.0]` meters to `UInt16` (`0...65535`).
    public static func quantizePositionComponent(_ meters: Float) -> UInt16 {
        guard meters.isFinite else { return 32768 }
        let clamped = min(max(Double(meters), Double(-maxPositionMeters)), Double(maxPositionMeters))
        let normalized = (clamped + Double(maxPositionMeters)) / (2.0 * Double(maxPositionMeters))
        return UInt16(clamping: Int((normalized * 65535.0).rounded()))
    }

    /// Removes redundant interior keyframes that are identical to both neighbors,
    /// preserving first and last keyframes for exact playback endpoints.
    private static func pruneRedundantKeys(_ keys: [QuantizedKey]) -> [QuantizedKey] {
        guard keys.count > 2 else { return keys }
        var result: [QuantizedKey] = [keys[0]]
        result.reserveCapacity(keys.count)
        for i in 1 ..< (keys.count - 1) {
            let prev = keys[i - 1]
            let curr = keys[i]
            let next = keys[i + 1]
            if curr.sameValue(as: prev) && curr.sameValue(as: next) {
                continue
            }
            result.append(curr)
        }
        result.append(keys[keys.count - 1])
        return result
    }

    private static func stripBom(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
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
}
