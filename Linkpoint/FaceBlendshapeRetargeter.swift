// FaceBlendshapeRetargeter.swift — Pure-Foundation 52-blendshape ARKit / Vision
// to Second Life Bento facial rig retargeter.
//
// Maps 52 ARKit blendshape weights in `[0, 1]` and 3D head Euler angles onto
// `mHead` and 31 Bento `mFace*` joints (32 total) with conservative rotation
// (`±24°`, jaw pitch `-6°...26°`) and millimeter position (`±12 mm`) bounds
// matching `Linkpoint-Android`'s `FaceBlendshapeRetargeter.kt`.
//
// Pure Foundation (zero UIKit or ARKit imports) so `Package.swift` compiles and
// unit-tests it deterministically under `swift test` on Linux and macOS CI.

import Foundation

/// 3D head orientation in degrees extracted from a facial transformation matrix.
struct FaceHeadEulerDegrees: Equatable, Hashable, Sendable {
    static let zero = FaceHeadEulerDegrees()

    var pitchDegrees: Float = 0
    var yawDegrees: Float = 0
    var rollDegrees: Float = 0

    var isZero: Bool {
        abs(pitchDegrees) < 0.1
            && abs(yawDegrees) < 0.1
            && abs(rollDegrees) < 0.1
    }
}

/// Pure-Swift snapshot of a single face-tracking or photo-landmark inference frame:
/// 52 ARKit blendshape weights in `[0, 1]` plus optional 3D head orientation.
struct FaceCaptureFrame: Equatable, Sendable {
    var blendshapes: [String: Float]
    var headEulerDegrees: FaceHeadEulerDegrees

    init(
        blendshapes: [String: Float],
        headEulerDegrees: FaceHeadEulerDegrees = .zero
    ) {
        self.blendshapes = blendshapes
        self.headEulerDegrees = headEulerDegrees
    }
}

/// Configuration for `FaceBlendshapeRetargeter.retarget`.
struct FaceRetargetOptions: Equatable, Sendable {
    /// Responsive EMA smoothing factor for single photo captures (no lag).
    static let defaultSmoothingAlpha: Float = 1.0
    /// Smooth EMA factor for live 30/60 Hz ARKit face tracking frames.
    static let liveStreamSmoothingAlpha: Float = 0.4

    var mirrorCamera: Bool
    var smoothingAlpha: Float
    var includeHeadRotation: Bool

    init(
        mirrorCamera: Bool = true,
        smoothingAlpha: Float = FaceRetargetOptions.defaultSmoothingAlpha,
        includeHeadRotation: Bool = true
    ) {
        self.mirrorCamera = mirrorCamera
        if smoothingAlpha.isFinite, smoothingAlpha > 0, smoothingAlpha <= 1 {
            self.smoothingAlpha = smoothingAlpha
        } else {
            self.smoothingAlpha = Self.defaultSmoothingAlpha
        }
        self.includeHeadRotation = includeHeadRotation
    }
}

/// Outcome of retargeting 52 ARKit blendshapes and head Euler angles onto Bento
/// `mFace*` and `mHead` joints.
struct FaceRetargetResult: Equatable, Sendable {
    var rotations: [String: PoserEulerAngles]
    var positions: [String: PoserPositionOffset]
    var updatedBones: Set<String>
    var activeBlendshapeCount: Int
}

/// Pure-Foundation 52-blendshape to Second Life Bento facial rig retargeter.
///
/// All rotations and millimeter position offsets are clamped to conservative Bento
/// bounds so third-party mesh heads (Lelutka, Genus, Catwa) do not distort or clip.
/// Non-facial body joints already present in `currentRotations` and `currentPositions`
/// are preserved untouched.
enum FaceBlendshapeRetargeter {
    /// Conservative Bento facial joint rotation limit (degrees) to avoid mesh-head clipping.
    static let maxFaceJointRotationDegrees: Float = 24.0

    /// Conservative jaw rotation bounds (degrees).
    static let minJawPitchDegrees: Float = -6.0
    static let maxJawPitchDegrees: Float = 26.0
    static let maxJawYawRollDegrees: Float = 12.0

    /// Conservative head rotation limits (degrees).
    static let maxHeadPitchDegrees: Float = 35.0
    static let maxHeadYawDegrees: Float = 50.0
    static let maxHeadRollDegrees: Float = 30.0

    /// Conservative Bento facial position offset limit (±12 mm) safe across third-party mesh heads.
    static let maxFaceOffsetMeters: Float = PoserPositionOffset.maxFaceOffsetMeters

    private static let activeBlendshapeThreshold: Float = 0.02

    /// Canonical 31 Bento facial joints driven by this retargeter (32 total with `mHead`).
    static let facialBones: Set<String> = [
        "mFaceJaw",
        "mFaceChin",
        "mFaceLipCornerLeft",
        "mFaceLipCornerRight",
        "mFaceLipUpperCenter",
        "mFaceLipUpperLeft",
        "mFaceLipUpperRight",
        "mFaceLipLowerCenter",
        "mFaceLipLowerLeft",
        "mFaceLipLowerRight",
        "mFaceEyeLidUpperLeft",
        "mFaceEyeLidUpperRight",
        "mFaceEyeLidLowerLeft",
        "mFaceEyeLidLowerRight",
        "mFaceEyeAltLeft",
        "mFaceEyeAltRight",
        "mFaceEyebrowInnerLeft",
        "mFaceEyebrowInnerRight",
        "mFaceEyebrowCenterLeft",
        "mFaceEyebrowCenterRight",
        "mFaceEyebrowOuterLeft",
        "mFaceEyebrowOuterRight",
        "mFaceForeheadCenter",
        "mFaceForeheadLeft",
        "mFaceForeheadRight",
        "mFaceCheekUpperLeft",
        "mFaceCheekUpperRight",
        "mFaceCheekLowerLeft",
        "mFaceCheekLowerRight",
        "mFaceNoseLeft",
        "mFaceNoseRight",
    ]

    /// All 52 canonical ARKit blendshape identifiers.
    static let arkitBlendshapeNames: [String] = [
        "browDownLeft",
        "browDownRight",
        "browInnerUp",
        "browOuterUpLeft",
        "browOuterUpRight",
        "cheekPuff",
        "cheekSquintLeft",
        "cheekSquintRight",
        "eyeBlinkLeft",
        "eyeBlinkRight",
        "eyeLookDownLeft",
        "eyeLookDownRight",
        "eyeLookInLeft",
        "eyeLookInRight",
        "eyeLookOutLeft",
        "eyeLookOutRight",
        "eyeLookUpLeft",
        "eyeLookUpRight",
        "eyeSquintLeft",
        "eyeSquintRight",
        "eyeWideLeft",
        "eyeWideRight",
        "jawForward",
        "jawLeft",
        "jawOpen",
        "jawRight",
        "mouthClose",
        "mouthDimpleLeft",
        "mouthDimpleRight",
        "mouthFrownLeft",
        "mouthFrownRight",
        "mouthFunnel",
        "mouthLeft",
        "mouthLowerDownLeft",
        "mouthLowerDownRight",
        "mouthPressLeft",
        "mouthPressRight",
        "mouthPucker",
        "mouthRight",
        "mouthRollLower",
        "mouthRollUpper",
        "mouthShrugLower",
        "mouthShrugUpper",
        "mouthSmileLeft",
        "mouthSmileRight",
        "mouthStretchLeft",
        "mouthStretchRight",
        "mouthUpperUpLeft",
        "mouthUpperUpRight",
        "noseSneerLeft",
        "noseSneerRight",
        "tongueOut",
    ]

    private static let leftRightBlendshapePairs: [String: String] = {
        let prefixes = [
            "browDown",
            "browOuterUp",
            "cheekSquint",
            "eyeBlink",
            "eyeLookDown",
            "eyeLookIn",
            "eyeLookOut",
            "eyeLookUp",
            "eyeSquint",
            "eyeWide",
            "jaw",
            "mouth",
            "mouthDimple",
            "mouthFrown",
            "mouthLowerDown",
            "mouthPress",
            "mouthSmile",
            "mouthStretch",
            "mouthUpperUp",
            "noseSneer",
        ]
        var pairs: [String: String] = [:]
        pairs.reserveCapacity(prefixes.count * 2)
        for prefix in prefixes {
            let left = "\(prefix)Left"
            let right = "\(prefix)Right"
            pairs[left] = right
            pairs[right] = left
        }
        return pairs
    }()

    /// Extracts 3D head Euler angles (degrees) from a column-major 4x4 facial
    /// transformation matrix (`ARFaceAnchor.transform` flattened to 16 floats).
    ///
    /// Second Life `mHead` Euler convention:
    /// - `pitchDegrees`: +nod down, -tilt up
    /// - `yawDegrees`: +turn left, -turn right
    /// - `rollDegrees`: +tilt right ear down, -tilt left ear down
    static func extractHeadEulerDegrees(fromColumnMajorMatrix4x4 matrix4x4: [Float]) -> FaceHeadEulerDegrees {
        guard matrix4x4.count >= 16 else { return .zero }
        for index in 0 ..< 16 where !matrix4x4[index].isFinite {
            return .zero
        }
        // Column-major 4x4 matrix: element (row r, col c) is matrix4x4[c * 4 + r]
        let r00 = matrix4x4[0]
        let r10 = matrix4x4[1]
        let r20 = matrix4x4[2]
        let r21 = matrix4x4[6]
        let r22 = matrix4x4[10]

        let radToDeg: Float = 180.0 / .pi
        let sy = sqrt(r00 * r00 + r10 * r10)
        let pitchRad: Float
        let yawRad: Float
        let rollRad: Float
        if sy > 1e-5 {
            pitchRad = atan2(r21, r22)
            yawRad = asin(clamp(-r20, min: -1.0, max: 1.0))
            rollRad = atan2(r10, r00)
        } else {
            pitchRad = atan2(-matrix4x4[9], matrix4x4[5])
            yawRad = asin(clamp(-r20, min: -1.0, max: 1.0))
            rollRad = 0
        }
        return FaceHeadEulerDegrees(
            pitchDegrees: clamp(-pitchRad * radToDeg, min: -maxHeadPitchDegrees, max: maxHeadPitchDegrees),
            yawDegrees: clamp(yawRad * radToDeg, min: -maxHeadYawDegrees, max: maxHeadYawDegrees),
            rollDegrees: clamp(-rollRad * radToDeg, min: -maxHeadRollDegrees, max: maxHeadRollDegrees)
        )
    }

    /// Retargets `frame` onto Bento `mFace*` and `mHead` joints, merging onto
    /// `currentRotations` and `currentPositions` without overwriting non-facial body joints.
    static func retarget(
        frame: FaceCaptureFrame,
        currentRotations: [String: PoserEulerAngles] = [:],
        currentPositions: [String: PoserPositionOffset] = [:],
        options: FaceRetargetOptions = FaceRetargetOptions()
    ) -> FaceRetargetResult {
        let weights = normalizeWeights(frame.blendshapes, mirrorCamera: options.mirrorCamera)
        let activeCount = weights.reduce(0) { count, entry in
            entry.key != "_neutral" && entry.value >= activeBlendshapeThreshold ? count + 1 : count
        }

        func w(_ name: String) -> Float {
            weights[name] ?? 0
        }

        var targetRot: [String: PoserEulerAngles] = [:]
        targetRot.reserveCapacity(24)
        var targetPos: [String: PoserPositionOffset] = [:]
        targetPos.reserveCapacity(28)

        func addRot(
            _ bone: String,
            pitch: Float,
            yaw: Float,
            roll: Float,
            maxDeg: Float = maxFaceJointRotationDegrees
        ) {
            let clamped = PoserEulerAngles(
                pitchDegrees: clamp(pitch, min: -maxDeg, max: maxDeg),
                yawDegrees: clamp(yaw, min: -maxDeg, max: maxDeg),
                rollDegrees: clamp(roll, min: -maxDeg, max: maxDeg)
            )
            if !clamped.isZero {
                targetRot[bone] = clamped
            }
        }

        func addPos(_ bone: String, x: Float, y: Float, z: Float) {
            let clamped = PoserPositionOffset(x: x, y: y, z: z).clamped(maxMeters: maxFaceOffsetMeters)
            if !clamped.isZero {
                targetPos[bone] = clamped
            }
        }

        // 1. Head orientation (mHead)
        if options.includeHeadRotation {
            let h = frame.headEulerDegrees
            let yaw = options.mirrorCamera ? -h.yawDegrees : h.yawDegrees
            let roll = options.mirrorCamera ? -h.rollDegrees : h.rollDegrees
            let headRot = PoserEulerAngles(
                pitchDegrees: clamp(h.pitchDegrees.isFinite ? h.pitchDegrees : 0, min: -maxHeadPitchDegrees, max: maxHeadPitchDegrees),
                yawDegrees: clamp(yaw.isFinite ? yaw : 0, min: -maxHeadYawDegrees, max: maxHeadYawDegrees),
                rollDegrees: clamp(roll.isFinite ? roll : 0, min: -maxHeadRollDegrees, max: maxHeadRollDegrees)
            )
            if !headRot.isZero {
                targetRot["mHead"] = headRot
            }
        }

        // 2. Jaw & Chin
        let jawOpen = clamp(w("jawOpen") - w("mouthClose") * 0.45, min: 0, max: 1)
        let jawLeft = w("jawLeft")
        let jawRight = w("jawRight")
        let jawForward = w("jawForward")
        let jawPitch = clamp(jawOpen * 22.0, min: minJawPitchDegrees, max: maxJawPitchDegrees)
        let jawYaw = clamp((jawLeft - jawRight) * 10.0, min: -maxJawYawRollDegrees, max: maxJawYawRollDegrees)
        if abs(jawPitch) >= 0.1 || abs(jawYaw) >= 0.1 {
            targetRot["mFaceJaw"] = PoserEulerAngles(pitchDegrees: jawPitch, yawDegrees: jawYaw, rollDegrees: 0)
        }
        addPos(
            "mFaceJaw",
            x: jawForward * 0.005,
            y: (jawLeft - jawRight) * 0.004,
            z: -jawOpen * 0.002
        )
        addPos(
            "mFaceChin",
            x: jawForward * 0.003,
            y: (jawLeft - jawRight) * 0.003,
            z: -jawOpen * 0.003
        )

        // 3. Lip Corners (Left & Right)
        let mouthPucker = w("mouthPucker")
        let mouthFunnel = w("mouthFunnel")
        let mouthShiftY = (w("mouthLeft") - w("mouthRight")) * 0.004

        for isLeft in [true, false] {
            let side = isLeft ? "Left" : "Right"
            let sign: Float = isLeft ? 1.0 : -1.0
            let smile = w("mouthSmile\(side)")
            let frown = w("mouthFrown\(side)")
            let dimple = w("mouthDimple\(side)")
            let stretch = w("mouthStretch\(side)")
            let press = w("mouthPress\(side)")

            addRot(
                "mFaceLipCorner\(side)",
                pitch: (frown - smile) * 8.0,
                yaw: sign * (-smile * 9.0 + frown * 5.0 - stretch * 4.0 + mouthPucker * 7.0),
                roll: sign * (smile * 11.0 - frown * 10.0)
            )
            addPos(
                "mFaceLipCorner\(side)",
                x: -smile * 0.004 - dimple * 0.003 + mouthPucker * 0.006 + mouthFunnel * 0.004,
                y: sign * (smile * 0.006 + stretch * 0.005 + dimple * 0.003 - mouthPucker * 0.006 - mouthFunnel * 0.003) + mouthShiftY,
                z: smile * 0.007 - frown * 0.006 - press * 0.002
            )
        }

        // 4. Upper & Lower Lips
        let upperUpL = w("mouthUpperUpLeft")
        let upperUpR = w("mouthUpperUpRight")
        let upperUpAvg = 0.5 * (upperUpL + upperUpR)
        let lowerDownL = w("mouthLowerDownLeft")
        let lowerDownR = w("mouthLowerDownRight")
        let lowerDownAvg = 0.5 * (lowerDownL + lowerDownR)
        let rollUpper = w("mouthRollUpper")
        let rollLower = w("mouthRollLower")
        let shrugUpper = w("mouthShrugUpper")
        let shrugLower = w("mouthShrugLower")

        addRot(
            "mFaceLipUpperCenter",
            pitch: -upperUpAvg * 10.0 + rollUpper * 12.0 - mouthFunnel * 8.0,
            yaw: 0,
            roll: 0
        )
        addPos(
            "mFaceLipUpperCenter",
            x: mouthPucker * 0.007 + mouthFunnel * 0.006 - rollUpper * 0.004 + upperUpAvg * 0.002,
            y: mouthShiftY,
            z: upperUpAvg * 0.005 + shrugUpper * 0.004 - rollUpper * 0.002
        )
        addPos(
            "mFaceLipUpperLeft",
            x: mouthPucker * 0.005 + mouthFunnel * 0.004 - rollUpper * 0.003,
            y: -mouthPucker * 0.003 + mouthShiftY,
            z: upperUpL * 0.005 + shrugUpper * 0.003
        )
        addPos(
            "mFaceLipUpperRight",
            x: mouthPucker * 0.005 + mouthFunnel * 0.004 - rollUpper * 0.003,
            y: mouthPucker * 0.003 + mouthShiftY,
            z: upperUpR * 0.005 + shrugUpper * 0.003
        )

        addRot(
            "mFaceLipLowerCenter",
            pitch: lowerDownAvg * 10.0 - rollLower * 12.0 + mouthFunnel * 8.0,
            yaw: 0,
            roll: 0
        )
        addPos(
            "mFaceLipLowerCenter",
            x: mouthPucker * 0.007 + mouthFunnel * 0.006 - rollLower * 0.004 + lowerDownAvg * 0.002,
            y: mouthShiftY,
            z: -lowerDownAvg * 0.005 + shrugLower * 0.004 + rollLower * 0.002
        )
        addPos(
            "mFaceLipLowerLeft",
            x: mouthPucker * 0.005 + mouthFunnel * 0.004 - rollLower * 0.003,
            y: -mouthPucker * 0.003 + mouthShiftY,
            z: -lowerDownL * 0.005 + shrugLower * 0.003
        )
        addPos(
            "mFaceLipLowerRight",
            x: mouthPucker * 0.005 + mouthFunnel * 0.004 - rollLower * 0.003,
            y: mouthPucker * 0.003 + mouthShiftY,
            z: -lowerDownR * 0.005 + shrugLower * 0.003
        )

        // 5. Eyelids & Eye Gaze
        for isLeft in [true, false] {
            let side = isLeft ? "Left" : "Right"
            let sign: Float = isLeft ? 1.0 : -1.0
            let blink = w("eyeBlink\(side)")
            let squint = w("eyeSquint\(side)")
            let wide = w("eyeWide\(side)")
            let lookUp = w("eyeLookUp\(side)")
            let lookDown = w("eyeLookDown\(side)")
            let lookIn = w("eyeLookIn\(side)")
            let lookOut = w("eyeLookOut\(side)")

            addRot(
                "mFaceEyeLidUpper\(side)",
                pitch: blink * 22.0 + squint * 7.0 - wide * 12.0,
                yaw: 0,
                roll: 0
            )
            addPos(
                "mFaceEyeLidUpper\(side)",
                x: 0,
                y: 0,
                z: -blink * 0.006 - squint * 0.002 + wide * 0.004
            )
            addRot(
                "mFaceEyeLidLower\(side)",
                pitch: -squint * 8.0 - blink * 4.0 + wide * 4.0,
                yaw: 0,
                roll: 0
            )
            addPos(
                "mFaceEyeLidLower\(side)",
                x: 0,
                y: 0,
                z: squint * 0.004 + blink * 0.002 - wide * 0.002
            )
            let gazePitch = (lookDown - lookUp) * 14.0
            let gazeYaw = sign * (lookOut - lookIn) * 16.0
            addRot(
                "mFaceEyeAlt\(side)",
                pitch: gazePitch,
                yaw: gazeYaw,
                roll: 0
            )
        }

        // 6. Eyebrows & Forehead
        let browInnerUp = w("browInnerUp")
        let browDownL = w("browDownLeft")
        let browDownR = w("browDownRight")
        let browOuterUpL = w("browOuterUpLeft")
        let browOuterUpR = w("browOuterUpRight")

        for isLeft in [true, false] {
            let side = isLeft ? "Left" : "Right"
            let sign: Float = isLeft ? 1.0 : -1.0
            let down = isLeft ? browDownL : browDownR
            let outerUp = isLeft ? browOuterUpL : browOuterUpR

            addRot(
                "mFaceEyebrowInner\(side)",
                pitch: down * 8.0 - browInnerUp * 8.0,
                yaw: 0,
                roll: sign * (browInnerUp * 10.0 - down * 10.0)
            )
            addPos(
                "mFaceEyebrowInner\(side)",
                x: 0,
                y: -sign * down * 0.003,
                z: browInnerUp * 0.007 - down * 0.005
            )
            addRot(
                "mFaceEyebrowCenter\(side)",
                pitch: down * 7.0 - (browInnerUp * 0.5 + outerUp * 0.5) * 9.0,
                yaw: 0,
                roll: sign * (outerUp * 6.0 - down * 6.0)
            )
            addPos(
                "mFaceEyebrowCenter\(side)",
                x: 0,
                y: 0,
                z: (browInnerUp * 0.55 + outerUp * 0.65) * 0.007 - down * 0.005
            )
            addRot(
                "mFaceEyebrowOuter\(side)",
                pitch: down * 5.0 - outerUp * 8.0,
                yaw: 0,
                roll: sign * (outerUp * 8.0 - down * 5.0)
            )
            addPos(
                "mFaceEyebrowOuter\(side)",
                x: 0,
                y: 0,
                z: outerUp * 0.007 - down * 0.004
            )
            addPos(
                "mFaceForehead\(side)",
                x: 0,
                y: 0,
                z: (browInnerUp * 0.4 + outerUp * 0.5) * 0.004 - down * 0.003
            )
        }
        let avgBrowDown = 0.5 * (browDownL + browDownR)
        addPos(
            "mFaceForeheadCenter",
            x: 0,
            y: 0,
            z: browInnerUp * 0.005 - avgBrowDown * 0.004
        )

        // 7. Cheeks & Nose
        let cheekPuff = w("cheekPuff")
        for isLeft in [true, false] {
            let side = isLeft ? "Left" : "Right"
            let sign: Float = isLeft ? 1.0 : -1.0
            let cheekSquint = w("cheekSquint\(side)")
            let noseSneer = w("noseSneer\(side)")
            let smile = w("mouthSmile\(side)")

            addRot(
                "mFaceCheekUpper\(side)",
                pitch: -(cheekSquint + smile * 0.4) * 5.0,
                yaw: 0,
                roll: sign * (cheekSquint * 5.0 + smile * 3.0)
            )
            addPos(
                "mFaceCheekUpper\(side)",
                x: cheekPuff * 0.004 + cheekSquint * 0.003,
                y: sign * (cheekPuff * 0.005 + cheekSquint * 0.003),
                z: cheekSquint * 0.005 + smile * 0.003 + noseSneer * 0.002
            )
            addPos(
                "mFaceCheekLower\(side)",
                x: cheekPuff * 0.006,
                y: sign * cheekPuff * 0.007,
                z: cheekSquint * 0.002
            )
            addPos(
                "mFaceNose\(side)",
                x: 0,
                y: sign * noseSneer * 0.002,
                z: noseSneer * 0.005
            )
        }

        // Merge facial updates onto existing body pose with optional temporal EMA smoothing.
        let alpha = options.smoothingAlpha
        var mergedRot = currentRotations
        var mergedPos = currentPositions
        var updated: Set<String> = []

        var managedBones = facialBones
        if options.includeHeadRotation {
            managedBones.insert("mHead")
        }

        for bone in managedBones {
            let rawRot = targetRot[bone] ?? .zero
            let prevRot = currentRotations[bone] ?? .zero
            let nextRot: PoserEulerAngles
            if alpha >= 0.999 {
                nextRot = rawRot
            } else {
                nextRot = PoserEulerAngles(
                    pitchDegrees: lerp(prevRot.pitchDegrees, rawRot.pitchDegrees, alpha),
                    yawDegrees: lerp(prevRot.yawDegrees, rawRot.yawDegrees, alpha),
                    rollDegrees: lerp(prevRot.rollDegrees, rawRot.rollDegrees, alpha)
                )
            }
            if nextRot.isZero {
                if mergedRot.removeValue(forKey: bone) != nil {
                    updated.insert(bone)
                }
            } else {
                mergedRot[bone] = nextRot
                updated.insert(bone)
            }

            if bone != "mHead" {
                let rawPos = targetPos[bone] ?? .zero
                let prevPos = currentPositions[bone] ?? .zero
                let nextPos: PoserPositionOffset
                if alpha >= 0.999 {
                    nextPos = rawPos
                } else {
                    nextPos = PoserPositionOffset(
                        x: lerp(prevPos.x, rawPos.x, alpha),
                        y: lerp(prevPos.y, rawPos.y, alpha),
                        z: lerp(prevPos.z, rawPos.z, alpha)
                    ).clamped(maxMeters: maxFaceOffsetMeters)
                }
                if nextPos.isZero {
                    if mergedPos.removeValue(forKey: bone) != nil {
                        updated.insert(bone)
                    }
                } else {
                    mergedPos[bone] = nextPos
                    updated.insert(bone)
                }
            }
        }

        return FaceRetargetResult(
            rotations: mergedRot,
            positions: mergedPos,
            updatedBones: updated,
            activeBlendshapeCount: activeCount
        )
    }

    private static func normalizeWeights(
        _ raw: [String: Float],
        mirrorCamera: Bool
    ) -> [String: Float] {
        guard !raw.isEmpty else { return [:] }
        var out: [String: Float] = [:]
        out.reserveCapacity(raw.count)
        for (name, score) in raw where score.isFinite {
            let clamped = clamp(score, min: 0, max: 1)
            let mappedName = mirrorCamera ? (leftRightBlendshapePairs[name] ?? name) : name
            out[mappedName] = clamped
        }
        return out
    }

    private static func clamp(_ value: Float, min lower: Float, max upper: Float) -> Float {
        min(max(value, lower), upper)
    }

    private static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }
}

/// Normalized facial landmark ratios extracted from Vision `VNFaceLandmarks2D`
/// for photo-based face capture fallback on non-TrueDepth devices.
struct FaceVisionLandmarkMetrics: Equatable, Sendable {
    /// Left eye vertical-to-horizontal aspect ratio (typical open ~0.28, blink ~0.06).
    var leftEyeAspectRatio: Float = 0.28
    /// Right eye vertical-to-horizontal aspect ratio.
    var rightEyeAspectRatio: Float = 0.28
    /// Left eyebrow vertical lift relative to eye height (neutral ~0.55).
    var leftBrowLiftRatio: Float = 0.55
    /// Right eyebrow vertical lift relative to eye height.
    var rightBrowLiftRatio: Float = 0.55
    /// Inner lips vertical opening divided by mouth width (closed ~0.04, open ~0.45).
    var mouthOpenRatio: Float = 0.04
    /// Mouth corner vertical lift relative to mouth center divided by mouth width
    /// (positive = smile, negative = frown).
    var mouthCornerLiftRatio: Float = 0.0
    /// Mouth width divided by inter-ocular distance (neutral ~0.85, pucker < 0.65).
    var mouthWidthRatio: Float = 0.85
    /// Head orientation in degrees from Vision face observation (`roll`, `yaw`, `pitch`).
    var headEulerDegrees: FaceHeadEulerDegrees = .zero
}

/// Pure-Foundation estimator converting `FaceVisionLandmarkMetrics` into ARKit-compatible
/// blendshape weights so the Vision photo fallback feeds directly into `FaceBlendshapeRetargeter`.
enum FaceVisionLandmarkEstimator {
    static func estimateFrame(from metrics: FaceVisionLandmarkMetrics) -> FaceCaptureFrame {
        var blendshapes: [String: Float] = [:]

        // Eye blink & wide from eye aspect ratio
        let leftBlink = clamp((0.24 - metrics.leftEyeAspectRatio) / 0.18, min: 0, max: 1)
        let rightBlink = clamp((0.24 - metrics.rightEyeAspectRatio) / 0.18, min: 0, max: 1)
        let leftWide = clamp((metrics.leftEyeAspectRatio - 0.34) / 0.16, min: 0, max: 1)
        let rightWide = clamp((metrics.rightEyeAspectRatio - 0.34) / 0.16, min: 0, max: 1)
        if leftBlink > 0.02 { blendshapes["eyeBlinkLeft"] = leftBlink }
        if rightBlink > 0.02 { blendshapes["eyeBlinkRight"] = rightBlink }
        if leftWide > 0.02 { blendshapes["eyeWideLeft"] = leftWide }
        if rightWide > 0.02 { blendshapes["eyeWideRight"] = rightWide }

        // Brows up / down
        let leftBrowUp = clamp((metrics.leftBrowLiftRatio - 0.62) / 0.30, min: 0, max: 1)
        let rightBrowUp = clamp((metrics.rightBrowLiftRatio - 0.62) / 0.30, min: 0, max: 1)
        let leftBrowDown = clamp((0.48 - metrics.leftBrowLiftRatio) / 0.25, min: 0, max: 1)
        let rightBrowDown = clamp((0.48 - metrics.rightBrowLiftRatio) / 0.25, min: 0, max: 1)
        let innerBrowUp = 0.5 * (leftBrowUp + rightBrowUp)
        if innerBrowUp > 0.02 { blendshapes["browInnerUp"] = innerBrowUp }
        if leftBrowUp > 0.02 { blendshapes["browOuterUpLeft"] = leftBrowUp }
        if rightBrowUp > 0.02 { blendshapes["browOuterUpRight"] = rightBrowUp }
        if leftBrowDown > 0.02 { blendshapes["browDownLeft"] = leftBrowDown }
        if rightBrowDown > 0.02 { blendshapes["browDownRight"] = rightBrowDown }

        // Jaw open
        let jawOpen = clamp((metrics.mouthOpenRatio - 0.08) / 0.35, min: 0, max: 1)
        if jawOpen > 0.02 { blendshapes["jawOpen"] = jawOpen }

        // Smile / Frown from corner lift
        let smile = clamp(metrics.mouthCornerLiftRatio / 0.16, min: 0, max: 1)
        let frown = clamp(-metrics.mouthCornerLiftRatio / 0.14, min: 0, max: 1)
        if smile > 0.02 {
            blendshapes["mouthSmileLeft"] = smile
            blendshapes["mouthSmileRight"] = smile
            blendshapes["cheekSquintLeft"] = smile * 0.45
            blendshapes["cheekSquintRight"] = smile * 0.45
        }
        if frown > 0.02 {
            blendshapes["mouthFrownLeft"] = frown
            blendshapes["mouthFrownRight"] = frown
        }

        // Pucker from narrowed mouth width
        let pucker = clamp((0.72 - metrics.mouthWidthRatio) / 0.25, min: 0, max: 1)
        if pucker > 0.02 { blendshapes["mouthPucker"] = pucker }

        return FaceCaptureFrame(
            blendshapes: blendshapes,
            headEulerDegrees: metrics.headEulerDegrees
        )
    }

    private static func clamp(_ value: Float, min lower: Float, max upper: Float) -> Float {
        min(max(value, lower), upper)
    }
}
