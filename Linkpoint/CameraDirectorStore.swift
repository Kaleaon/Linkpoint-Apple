// CameraDirectorStore.swift — @MainActor @Observable domain store for
// U-61 camera presets, live camera state, LEAP getCamera read-out, and
// U-66 Director track editing, playback, and undo/redo.

import Foundation
import Observation

/// Articulated bones controllable by the client-side local self-avatar poser.
enum SelfPoserJoint: String, CaseIterable, Identifiable, Sendable {
    case mPelvis
    case mChest
    case mHead
    case mShoulderLeft
    case mShoulderRight
    case mHipLeft
    case mHipRight
    case mFootLeft
    case mFootRight

    var id: String { rawValue }
}

/// Per-bone Euler rotation angles in degrees for the local self-avatar poser.
struct PoserEulerAngles: Equatable, Hashable, Sendable {
    var pitchDegrees: Float
    var yawDegrees: Float
    var rollDegrees: Float

    static let zero = PoserEulerAngles(pitchDegrees: 0, yawDegrees: 0, rollDegrees: 0)

    var isZero: Bool {
        abs(pitchDegrees) < 0.001 && abs(yawDegrees) < 0.001 && abs(rollDegrees) < 0.001
    }

    /// Converts intrinsic XYZ (roll X, pitch Y, yaw Z) degrees into a unit `PoserQuat`.
    func toPoserQuat() -> PoserQuat {
        let degToRad: Float = .pi / 180.0
        let hr = rollDegrees * degToRad * 0.5
        let hp = pitchDegrees * degToRad * 0.5
        let hy = yawDegrees * degToRad * 0.5

        let cr = cos(hr)
        let sr = sin(hr)
        let cp = cos(hp)
        let sp = sin(hp)
        let cy = cos(hy)
        let sy = sin(hy)

        let w = cr * cp * cy + sr * sp * sy
        let x = sr * cp * cy - cr * sp * sy
        let y = cr * sp * cy + sr * cp * sy
        let z = cr * cp * sy - sr * sp * cy

        let len = sqrt(x * x + y * y + z * z + w * w)
        guard len > 1e-6 else { return .identity }
        return PoserQuat(x: x / len, y: y / len, z: z / len, w: w / len)
    }
}

/// Built-in local-only self-avatar pose presets for photography framing.
enum SelfPoserPreset: String, CaseIterable, Identifiable, Sendable {
    case neutral
    case wave
    case heroic
    case relaxed
    case portrait

    var id: String { rawValue }

    var boneAngles: [String: PoserEulerAngles] {
        switch self {
        case .neutral:
            return [:]
        case .wave:
            return [
                SelfPoserJoint.mHead.rawValue: PoserEulerAngles(pitchDegrees: -5, yawDegrees: 10, rollDegrees: 6),
                SelfPoserJoint.mShoulderRight.rawValue: PoserEulerAngles(pitchDegrees: -65, yawDegrees: 12, rollDegrees: 35),
                SelfPoserJoint.mShoulderLeft.rawValue: PoserEulerAngles(pitchDegrees: 8, yawDegrees: 0, rollDegrees: -10),
            ]
        case .heroic:
            return [
                SelfPoserJoint.mChest.rawValue: PoserEulerAngles(pitchDegrees: -8, yawDegrees: 0, rollDegrees: 0),
                SelfPoserJoint.mHead.rawValue: PoserEulerAngles(pitchDegrees: -6, yawDegrees: 12, rollDegrees: 0),
                SelfPoserJoint.mShoulderLeft.rawValue: PoserEulerAngles(pitchDegrees: 15, yawDegrees: 0, rollDegrees: -28),
                SelfPoserJoint.mShoulderRight.rawValue: PoserEulerAngles(pitchDegrees: 15, yawDegrees: 0, rollDegrees: 28),
                SelfPoserJoint.mHipLeft.rawValue: PoserEulerAngles(pitchDegrees: 0, yawDegrees: 0, rollDegrees: -10),
                SelfPoserJoint.mHipRight.rawValue: PoserEulerAngles(pitchDegrees: 0, yawDegrees: 0, rollDegrees: 10),
            ]
        case .relaxed:
            return [
                SelfPoserJoint.mChest.rawValue: PoserEulerAngles(pitchDegrees: 4, yawDegrees: -6, rollDegrees: 2),
                SelfPoserJoint.mHead.rawValue: PoserEulerAngles(pitchDegrees: 4, yawDegrees: 10, rollDegrees: -6),
                SelfPoserJoint.mShoulderLeft.rawValue: PoserEulerAngles(pitchDegrees: 6, yawDegrees: 0, rollDegrees: -8),
                SelfPoserJoint.mShoulderRight.rawValue: PoserEulerAngles(pitchDegrees: -4, yawDegrees: 0, rollDegrees: 8),
            ]
        case .portrait:
            return [
                SelfPoserJoint.mPelvis.rawValue: PoserEulerAngles(pitchDegrees: 0, yawDegrees: -18, rollDegrees: 0),
                SelfPoserJoint.mChest.rawValue: PoserEulerAngles(pitchDegrees: -4, yawDegrees: 10, rollDegrees: 3),
                SelfPoserJoint.mHead.rawValue: PoserEulerAngles(pitchDegrees: -4, yawDegrees: 14, rollDegrees: -5),
                SelfPoserJoint.mShoulderLeft.rawValue: PoserEulerAngles(pitchDegrees: 12, yawDegrees: 0, rollDegrees: -14),
                SelfPoserJoint.mShoulderRight.rawValue: PoserEulerAngles(pitchDegrees: -8, yawDegrees: 0, rollDegrees: 14),
            ]
        }
    }
}

/// Live pose `.anim` publishing phase tracked by `CameraDirectorStore`.
enum LivePoserPublishPhase: Equatable, Sendable {
    case idle
    case quoting
    case awaitingConfirmation(quote: NewFileAgentInventoryQuote, poseName: String, payloadByteCount: Int)
    case uploading
    case published(assetId: UUID, poseName: String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .quoting, .uploading:
            return true
        case .idle, .awaitingConfirmation, .published, .failed:
            return false
        }
    }
}

/// The outcome of a comfort-FOV reset: applied live through the camera path
/// (`.applied`), saved to the account's camera file for the next login
/// (`.savedOffline`), already at Standard (`.alreadyStandard` — nothing was
/// written), no account to save for (`.noAccount`), or the write failed
/// (`.saveFailed`).
enum ComfortFovOutcome: Equatable {
    case applied
    case savedOffline
    case alreadyStandard
    case noAccount
    case saveFailed
}

@MainActor
@Observable
final class CameraDirectorStore {
    // MARK: - Camera Presets & Live Camera State (U-61)

    /// Clamped live Field of View bounds matching `WorldCameraMath.resolveCameraPose`.
    static let liveFovDegreesRange: ClosedRange<Float> = 25.0 ... 110.0
    static let defaultLiveFovDegrees: Float = 60.0

    static func clampLiveFovDegrees(_ degrees: Float) -> Float {
        guard degrees.isFinite else { return defaultLiveFovDegrees }
        return min(max(degrees, liveFovDegreesRange.lowerBound), liveFovDegreesRange.upperBound)
    }

    private(set) var cameraPresetSettings: CameraPresetSettingsValue = .default
    private(set) var cameraState: CameraStateValue?
    private(set) var leapCameraReply: LeapCameraReply?
    private(set) var sitCameraOverride: SitCameraTransitionPolicy.Override?
    private(set) var lastCameraModeAnnouncement: String?
    /// Live session-only Field of View override (degrees) scrubbed from Photo Tools.
    /// When `nil`, `effectiveLiveFovDegrees` falls back to the active camera preset FoV.
    private(set) var liveFovOverrideDegrees: Float?

    /// Active camera preset FoV converted to degrees and clamped to viewport projection bounds.
    var activePresetFovDegrees: Float {
        let presetDegrees = cameraPresetSettings.activePreset().fovRadians * (180.0 / .pi)
        return Self.clampLiveFovDegrees(presetDegrees)
    }

    /// Effective live Field of View (degrees) synced to `WorldRenderEngine.fovDegrees`.
    var effectiveLiveFovDegrees: Float {
        liveFovOverrideDegrees ?? activePresetFovDegrees
    }

    // MARK: - Wave 3: Camera Bookmarks, Cinematic Look & Animation Slerp

    /// Live avatar poser `.anim` v1.0 publishing is enabled via `PoserAnimEncoder`,
    /// `InventoryCapabilityUploadClient`, and `SessionBridge.startAnimation`.
    let supportsLiveAvatarPoser: Bool = true
    /// Client-side local self-avatar poser preview (applies to self avatar only).
    let supportsLocalSelfPoser: Bool = true

    private(set) var selfPoserOverrides = PoseRiggedUnifyPolicy.SelfPoserOverrides()
    private(set) var selfPoserEulerByBone: [String: PoserEulerAngles] = [:]
    private(set) var activeSelfPoserPreset: SelfPoserPreset? = .neutral

    /// Live published `.anim` pose tracking and upload quote state.
    private(set) var activePublishedPoseAssetId: UUID?
    private(set) var activePublishedPoseName: String?
    private(set) var pendingLivePoseQuote: NewFileAgentInventoryQuote?
    private(set) var pendingLivePosePayload: Data?
    private(set) var pendingLivePoseName: String?
    private(set) var livePoserPublishPhase: LivePoserPublishPhase = .idle

    var hasActiveSelfPoserOverrides: Bool {
        !selfPoserOverrides.map.isEmpty
    }

    private(set) var cameraBookmarks: [CameraBookmark] = []
    private(set) var cinematicLookState = CinematicLookState()
    private(set) var resolvedCinematicLook: ResolvedCinematicLook = CinematicLookState().resolve()
    private(set) var liveDofFocusDistanceMeters: Double = CinematicLookState.defaultFocusDistanceMeters
    private(set) var freezeFrameEnabled: Bool = false
    private(set) var studioLightState = StudioLightState()

    // MARK: - Director Track & Playback State (U-66)

    private(set) var directorTrack: DirectorTrackValue?
    private(set) var directorTrackNames: [String] = []
    private(set) var directorPlaybackState: DirectorPlaybackStateValue = .idle
    private(set) var directorPlayheadSeconds: Double = 0.0
    private(set) var directorDenial: String?
    private(set) var directorValidationErrors: [String] = []
    private(set) var directorIsRecording: Bool = false
    private(set) var directorRecordFps: Int = 30
    private(set) var directorRecordResolution: VideoResolutionPreset = .hd720p
    private(set) var directorEncodedFrameCount: Int64 = 0
    private(set) var directorLastSavedVideoURL: URL?
    private(set) var directorRecordingStatusMessage: String?
    private(set) var directorRecordingError: String?
    private(set) var directorIsReplayArmed: Bool = false
    private(set) var directorReplayWindowSeconds: Int = 15
    private(set) var directorCanUndo: Bool = false
    private(set) var directorCanRedo: Bool = false

    @ObservationIgnored private var cameraAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var directorAccount: (gridKey: String, name: String)?
    @ObservationIgnored private let directorPlayer = DirectorPlayer()
    @ObservationIgnored private var directorUndoStack: [DirectorTrackValue] = []
    @ObservationIgnored private var directorRedoStack: [DirectorTrackValue] = []
    @ObservationIgnored private var hasActiveSession: Bool = false

    // Session action callbacks (wired by SessionBridge / WorldViewportHostView)
    @ObservationIgnored var onApplyCameraPresetSettings: ((CameraPresetSettingsValue) -> Void)?
    @ObservationIgnored var onApplyCoreCameraPreset: ((String) -> Bool)?
    @ObservationIgnored var onSaveCoreCameraPreset: ((CameraPresetValue) -> Bool)?
    @ObservationIgnored var onDeleteCoreCameraPreset: ((String) -> Bool)?
    @ObservationIgnored var onResetCoreCameraPresets: (() -> Void)?
    @ObservationIgnored var onDriveCoreCamera: ((CameraStateValue) -> Void)?
    @ObservationIgnored var onRememberedAccount: (() -> (gridKey: String, name: String)?)?
    @ObservationIgnored var onDirectorStartRecording: ((VideoResolutionPreset, Int) -> Bool)?
    @ObservationIgnored var onDirectorStopRecording: ((VideoStopReason) -> Void)?
    @ObservationIgnored var onDirectorTickRecording: ((Int64, Int) -> Void)?
    @ObservationIgnored var onDirectorSetReplayArmed: ((Bool, VideoResolutionPreset, Int) -> Bool)?
    @ObservationIgnored var onDirectorSaveReplayClip: (() async -> (url: URL?, status: String?, error: String?))?

    // MARK: - Session Binding

    func bindSession(gridKey: String, name: String) {
        hasActiveSession = true
        cameraAccount = (gridKey: gridKey, name: name)
        cameraPresetSettings = CameraPresetSettingsValue.parse(
            CameraPresetStore.load(gridKey: gridKey, name: name) ?? ""
        )
        applyCameraPresetSettings()

        directorAccount = (gridKey: gridKey, name: name)
        directorRefreshTrackNames()
    }

    // MARK: - Reactive StateFlow Intake

    func applyCoreCameraPresetSettings(_ settings: CameraPresetSettingsValue) {
        cameraPresetSettings = settings
        persistCameraPresetFile()
    }

    func applyCoreCameraState(_ state: CameraStateValue?) {
        if cameraState != state {
            cameraState = state
        }
        let nextReply = state.map { LeapCameraReply.getCameraReply(state: $0) }
        if leapCameraReply != nextReply {
            leapCameraReply = nextReply
        }
    }

    // MARK: - Camera Preset Actions (U-61)

    func applyCameraPresetSettings() {
        guard hasActiveSession else { return }
        onApplyCameraPresetSettings?(cameraPresetSettings)
    }

    @discardableResult
    func applyCameraPreset(_ name: String) -> Bool {
        guard hasActiveSession else { return false }
        guard onApplyCoreCameraPreset?(name) == true else { return false }
        liveFovOverrideDegrees = nil
        persistCameraPresetFile()
        return true
    }

    @discardableResult
    func saveCameraPreset(_ preset: CameraPresetValue) -> Bool {
        guard hasActiveSession else { return false }
        guard onSaveCoreCameraPreset?(preset) == true else { return false }
        persistCameraPresetFile()
        return true
    }

    @discardableResult
    func saveAndApplyCameraPreset(_ preset: CameraPresetValue) -> Bool {
        guard saveCameraPreset(preset) else { return false }
        return applyCameraPreset(preset.name)
    }

    @discardableResult
    func deleteCameraPreset(_ name: String) -> Bool {
        guard hasActiveSession else { return false }
        guard onDeleteCoreCameraPreset?(name) == true else { return false }
        persistCameraPresetFile()
        return true
    }

    func resetCameraPresets() {
        guard hasActiveSession else { return }
        onResetCoreCameraPresets?()
        cameraPresetSettings = .default
        persistCameraPresetFile()
    }

    /// Re-derives `leapCameraReply` from the latest reactive `cameraState`
    /// (no `.value_` polling).
    func refreshCameraState() {
        guard hasActiveSession else {
            if cameraState != nil { cameraState = nil }
            if leapCameraReply != nil { leapCameraReply = nil }
            return
        }
        if let state = cameraState {
            let reply = LeapCameraReply.getCameraReply(state: state)
            if leapCameraReply != reply {
                leapCameraReply = reply
            }
        }
    }

    func driveCamera(to state: CameraStateValue) {
        if cameraState != state {
            cameraState = state
        }
        let reply = LeapCameraReply.getCameraReply(state: state)
        if leapCameraReply != reply {
            leapCameraReply = reply
        }
        guard hasActiveSession else { return }
        onDriveCoreCamera?(state)
    }

    /// Installs or clears the session-only sit-camera override (Cycle 549).
    func installSitCameraOverride(_ override: SitCameraTransitionPolicy.Override?) {
        sitCameraOverride = override
    }

    /// Selects a camera mode through `WorldViewportActionCoordinator` and
    /// `SitCameraTransitionPolicy`, clearing any active sit-camera override
    /// and forwarding the updated `CameraStateValue` to `onDriveCoreCamera`.
    @discardableResult
    func selectCameraMode(_ mode: CameraModeValue) -> WorldViewportCameraTransitionResult {
        let currentRigMode = cameraState.map {
            WorldViewportActionCoordinator.cameraRigMode(from: $0.mode)
        } ?? .follow
        let result = WorldViewportActionCoordinator.applyCameraModeSelection(
            target: mode,
            currentRigMode: currentRigMode,
            sitOverride: sitCameraOverride
        )
        applyCameraTransitionResult(result)
        return result
    }

    /// Cycles the camera mode through `WorldViewportActionCoordinator` and
    /// `SitCameraTransitionPolicy`, clearing any active sit-camera override
    /// and forwarding the updated `CameraStateValue` to `onDriveCoreCamera`.
    @discardableResult
    func cycleCameraMode(from currentRigMode: CameraRigMode? = nil) -> WorldViewportCameraTransitionResult {
        let effectiveMode = currentRigMode ?? cameraState.map {
            WorldViewportActionCoordinator.cameraRigMode(from: $0.mode)
        } ?? .follow
        let result = WorldViewportActionCoordinator.applyCameraModeCycle(
            currentRigMode: effectiveMode,
            sitOverride: sitCameraOverride
        )
        applyCameraTransitionResult(result)
        return result
    }

    private func applyCameraTransitionResult(_ result: WorldViewportCameraTransitionResult) {
        sitCameraOverride = result.sitOverride
        lastCameraModeAnnouncement = result.announcement
        var nextState = cameraState ?? CameraStateValue(
            position: .zero,
            rotation: .identity,
            focus: CameraVec3(x: 1, y: 0, z: 0),
            fovRadians: CameraPresetValue.defaultFovRadians,
            mode: result.cameraModeValue
        )
        nextState.mode = result.cameraModeValue
        driveCamera(to: nextState)
    }

    // Not UIKit-gated: AccessibilitySettingsView compiles in the
    // native macOS app target and calls this (6f680803 Appetize
    // macOS job 153608795733); every member it touches is
    // platform-neutral and ungated (s1401).
    /// Comfort FoV shortcut (U-74 AccessibilitySettingsView): resets the
    /// active camera preset's FoV to `CameraPresetValue.defaultFovRadians`.
    @discardableResult
    func applyComfortFovStandard() -> ComfortFovOutcome {
        let active = cameraPresetSettings.activePreset()
        guard abs(active.fovRadians - CameraPresetValue.defaultFovRadians) >= 0.001 else {
            return .alreadyStandard
        }
        var reset = active
        reset.fovRadians = CameraPresetValue.defaultFovRadians
        if hasActiveSession {
            return saveAndApplyCameraPreset(reset) ? .applied : .saveFailed
        }
        guard let account = cameraAccount ?? onRememberedAccount?() else {
            return .noAccount
        }
        cameraPresetSettings = cameraPresetSettings.withCustom(reset)
        guard CameraPresetStore.save(
            cameraPresetSettings.serialize(),
            gridKey: account.gridKey,
            name: account.name
        ) else {
            return .saveFailed
        }
        return .savedOffline
    }

    private func persistCameraPresetFile() {
        guard let account = cameraAccount else { return }
        CameraPresetStore.save(
            cameraPresetSettings.serialize(),
            gridKey: account.gridKey,
            name: account.name
        )
    }

    // MARK: - Director (U-66)

    func directorRefreshTrackNames() {
        guard let account = directorAccount else {
            directorTrackNames = []
            return
        }
        directorTrackNames = DirectorStore.trackNames(gridKey: account.gridKey, name: account.name)
    }

    @discardableResult
    func directorLoadTrack(named name: String) -> Bool {
        guard let account = directorAccount,
              let loaded = DirectorStore.load(trackName: name, gridKey: account.gridKey, name: account.name) else {
            directorValidationErrors = ["Could not load track \"\(name)\" — the file is missing or not a Director track."]
            return false
        }
        directorReplaceTrack(loaded)
        return true
    }

    @discardableResult
    func directorNewTrack(name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        directorReplaceTrack(DirectorTrackValue(name: trimmed))
        return true
    }

    @discardableResult
    func directorSaveTrack() -> Bool {
        guard let track = directorTrack else { return false }
        let errors = track.validate()
        directorValidationErrors = errors
        guard errors.isEmpty else { return false }
        guard let account = directorAccount else { return false }
        guard DirectorStore.save(track, gridKey: account.gridKey, name: account.name) else { return false }
        directorRefreshTrackNames()
        return true
    }

    @discardableResult
    func directorDeleteTrack(named name: String) -> Bool {
        guard let account = directorAccount else { return false }
        guard DirectorStore.delete(trackName: name, gridKey: account.gridKey, name: account.name) else { return false }
        if directorTrack?.name == name {
            directorPlayer.reset()
            directorTrack = nil
            directorPlaybackState = .idle
            directorPlayheadSeconds = 0.0
            directorValidationErrors = []
        }
        directorRefreshTrackNames()
        return true
    }

    @discardableResult
    func directorCaptureKeyframe() -> Bool {
        guard directorTrack != nil, let camera = cameraState else { return false }
        let kf = DirectorKeyframeValue.fromCameraState(camera, timeSeconds: directorPlayheadSeconds)
        directorEdit { $0.addKeyframe(kf) }
        return true
    }

    @discardableResult
    func directorPlay(loop: Bool) -> Bool {
        guard let track = directorTrack, let camera = cameraState else { return false }
        if directorPlayer.track != track {
            _ = directorPlayer.setTrack(track)
        }
        guard directorPlayer.play(view: camera, loop: loop) else {
            directorDenial = directorPlayer.lastDenial
                ?? "The track could not be played (empty, unnamed or invalid)."
            directorPublishPlayback()
            return false
        }
        directorDenial = nil
        directorPublishPlayback()
        return true
    }

    func directorStop() {
        guard directorPlayer.isActive else { return }
        if let ret = directorPlayer.stop() {
            driveCamera(to: ret)
        }
        if directorIsRecording {
            directorIsRecording = false
            onDirectorStopRecording?(.userStopped)
        }
        directorPublishPlayback()
    }

    /// Ends Director playback automatically when `TeleportStore` observes
    /// a completed teleport (D66.1).
    func directorEndForTeleport() {
        directorStop()
    }

    @discardableResult
    func directorResume() -> Bool {
        guard directorPlayer.resume() else {
            if let denial = directorPlayer.lastDenial {
                directorDenial = denial
            }
            directorPublishPlayback()
            return false
        }
        directorPublishPlayback()
        return true
    }

    func directorScrub(to timeSeconds: Double) {
        guard let camera = cameraState ?? directorFallbackCamera() else { return }
        guard let view = directorPlayer.scrubTo(timeSeconds, currentCamera: camera) else {
            if let denial = directorPlayer.lastDenial {
                directorDenial = denial
            }
            return
        }
        driveCamera(to: view)
        directorPublishPlayback()
    }

    func directorGoToStart() {
        directorScrub(to: 0.0)
    }

    func directorTick() {
        guard directorPlayer.isActive else { return }
        guard let camera = cameraState else {
            directorStop()
            return
        }
        if let view = directorPlayer.tick(currentCamera: camera) {
            driveCamera(to: view)
        }
        if directorIsRecording {
            if !directorPlayer.isActive {
                directorIsRecording = false
                onDirectorStopRecording?(.userStopped)
            } else {
                let frameIndex = directorFrameIndex()
                onDirectorTickRecording?(frameIndex, directorRecordFps)
            }
        }
        directorPublishPlayback()
    }

    func directorClearDenial() {
        directorDenial = nil
    }

    func directorSetRecording(_ recording: Bool, stopReason: VideoStopReason = .userStopped) {
        guard recording == false || directorPlayer.isActive else { return }
        if recording {
            guard !directorIsRecording else { return }
            evaluateFreezeFrameAutoUnfreeze(videoRecordingStarting: true)
            directorRecordingError = nil
            directorRecordingStatusMessage = nil
            directorEncodedFrameCount = 0
            if let startCallback = onDirectorStartRecording {
                let started = startCallback(directorRecordResolution, directorRecordFps)
                directorIsRecording = started
                if !started, directorRecordingError == nil {
                    directorRecordingError = "Unable to start video encoder."
                }
            } else {
                directorIsRecording = true
            }
        } else {
            let wasRecording = directorIsRecording
            directorIsRecording = false
            if wasRecording {
                onDirectorStopRecording?(stopReason)
            }
        }
    }

    func directorSetRecordFps(_ fps: Int) {
        guard VideoRecordingPolicy.supportedFrameRates.contains(fps) else { return }
        directorRecordFps = fps
    }

    func directorSetRecordResolution(_ resolution: VideoResolutionPreset) {
        directorRecordResolution = resolution
    }

    func directorReportRecordingProgress(encodedFrameCount: Int64) {
        directorEncodedFrameCount = max(encodedFrameCount, 0)
    }

    func directorReportRecordingFinished(url: URL?, statusMessage: String?, error: String?) {
        directorIsRecording = false
        if let url {
            directorLastSavedVideoURL = url
        }
        directorRecordingStatusMessage = statusMessage
        directorRecordingError = error
    }

    func directorSetReplayWindowSeconds(_ seconds: Int) {
        let clamped = min(max(seconds, VideoRecordingPolicy.minReplayWindowSeconds), VideoRecordingPolicy.maxReplayWindowSeconds)
        directorReplayWindowSeconds = clamped
    }

    func directorSetReplayArmed(_ armed: Bool) {
        directorRecordingError = nil
        if let callback = onDirectorSetReplayArmed {
            let result = callback(armed, directorRecordResolution, directorReplayWindowSeconds)
            directorIsReplayArmed = armed ? result : false
            if armed && !result && directorRecordingError == nil {
                directorRecordingError = "Instant Replay is currently unavailable."
            }
        } else {
            directorIsReplayArmed = armed
        }
    }

    func directorSaveReplayClip() async {
        guard directorIsReplayArmed else { return }
        guard let callback = onDirectorSaveReplayClip else { return }
        let outcome = await callback()
        if let url = outcome.url {
            directorLastSavedVideoURL = url
        }
        directorRecordingStatusMessage = outcome.status
        directorRecordingError = outcome.error
    }

    func directorFrameIndex() -> Int64 {
        directorPlayer.frameIndexAt(nowMs: SystemDirectorClock().nowMs(), fps: directorRecordFps)
    }

    @discardableResult
    func directorUndo() -> Bool {
        guard let current = directorTrack, let prev = directorUndoStack.popLast() else { return false }
        directorRedoStack.append(current)
        if directorRedoStack.count > 100 { directorRedoStack.removeFirst() }
        directorApplyRestoredTrack(prev)
        return true
    }

    @discardableResult
    func directorRedo() -> Bool {
        guard let current = directorTrack, let next = directorRedoStack.popLast() else { return false }
        directorUndoStack.append(current)
        if directorUndoStack.count > 100 { directorUndoStack.removeFirst() }
        directorApplyRestoredTrack(next)
        return true
    }

    // MARK: - Director Track Edits

    func directorMoveKeyframe(id: String, to seconds: Double) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            return track.withKeyframeTime(idx, seconds: seconds)
        }
    }

    func directorSetSegmentDuration(index: Int, seconds: Double) {
        directorEdit { $0.withSegmentDuration(index, seconds: seconds) }
    }

    func directorSetKeyframeStop(id: String, stop: Bool) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.stop = stop
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    func directorSetKeyframeFov(id: String, degrees: Double) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.fovRadians = Float(degrees * Double.pi / 180.0)
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    func directorClearKeyframeLock(id: String) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.lock = nil
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    func directorDeleteKeyframe(id: String) {
        directorEdit { $0.withoutKeyframe(id: id) }
    }

    func directorSetCurve(_ curve: DirectorCurveValue) {
        directorEdit { track in
            var out = track
            out.curve = curve
            return out
        }
    }

    func directorSetFormat(_ format: DirectorFormatValue) {
        directorEdit { track in
            var out = track
            out.format = format
            return out
        }
    }

    func directorSetEvenSpeed(_ enabled: Bool) {
        directorEdit { $0.withEvenSpeed(enabled) }
    }

    func directorSetSmoothStartEnd(_ enabled: Bool) {
        directorEdit { track in
            var out = track
            out.smoothStartEnd = enabled
            return out
        }
    }

    func directorSetTotalDuration(_ seconds: Double) {
        directorEdit { $0.withTotalDuration(seconds) }
    }

    func directorSetFocusDistance(_ metres: Float?) {
        directorEdit { track in
            var out = track
            out.lens.focusDistance = metres
            return out
        }
    }

    func directorSetKeyColor(_ color: String) {
        directorEdit { track in
            var out = track
            out.isolation.keyColor = color
            return out
        }
    }

    // MARK: - Director Internals

    private func directorFallbackCamera() -> CameraStateValue? {
        guard hasActiveSession else { return nil }
        return CameraPresetSettingsValue.defaultState
    }

    private func directorReplaceTrack(_ track: DirectorTrackValue) {
        directorPlayer.reset()
        _ = directorPlayer.setTrack(track)
        directorTrack = track
        directorValidationErrors = track.validate()
        directorUndoStack = []
        directorRedoStack = []
        directorCanUndo = false
        directorCanRedo = false
        directorIsRecording = false
        directorDenial = nil
        directorPublishPlayback()
    }

    private func directorEdit(_ transform: (DirectorTrackValue) -> DirectorTrackValue) {
        guard let current = directorTrack else { return }
        let next = transform(current)
        guard next != current else { return }
        directorUndoStack.append(current)
        if directorUndoStack.count > 100 { directorUndoStack.removeFirst() }
        directorRedoStack = []
        directorApplyRestoredTrack(next)
    }

    private func directorApplyRestoredTrack(_ track: DirectorTrackValue) {
        directorTrack = track
        _ = directorPlayer.setTrack(track)
        directorValidationErrors = track.validate()
        directorCanUndo = !directorUndoStack.isEmpty
        directorCanRedo = !directorRedoStack.isEmpty
        directorPublishPlayback()
    }

    private func directorPublishPlayback() {
        let nextState = directorPlayer.state
        if directorPlaybackState != nextState {
            directorPlaybackState = nextState
        }
        let nextPlayhead = directorPlayer.trackTimeSeconds
        if directorPlayheadSeconds != nextPlayhead {
            directorPlayheadSeconds = nextPlayhead
        }
    }

    // MARK: - Wave 3: Camera Bookmarks, Cinematic Look & Animation Blending

    func loadCameraBookmarks(
        from defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) {
        let maxDistance = CameraBookmarkPolicy.effectiveMaxDistance(
            disableCameraConstraints: disableCameraConstraints
        )
        cameraBookmarks = CameraBookmarkPolicy.load(
            from: defaults,
            maxDistance: maxDistance
        )
    }

    func saveCameraBookmarks(
        _ bookmarks: [CameraBookmark],
        to defaults: UserDefaults = .standard,
        disableCameraConstraints: Bool = false
    ) {
        let maxDistance = CameraBookmarkPolicy.effectiveMaxDistance(
            disableCameraConstraints: disableCameraConstraints
        )
        let sanitized = CameraBookmarkPolicy.sanitize(
            bookmarks,
            maxDistance: maxDistance
        )
        CameraBookmarkPolicy.save(
            sanitized,
            to: defaults,
            maxDistance: maxDistance
        )
        cameraBookmarks = sanitized
    }

    /// Sets the session-only live Field of View override (degrees) without mutating
    /// saved camera presets.
    func setLiveFovDegrees(_ degrees: Float) {
        let clamped = Self.clampLiveFovDegrees(degrees)
        if liveFovOverrideDegrees != clamped {
            liveFovOverrideDegrees = clamped
        }
    }

    /// Clears the live Field of View override so the active camera preset FoV applies.
    func resetLiveFovDegrees() {
        liveFovOverrideDegrees = nil
    }

    func updateCinematicLook(_ state: CinematicLookState) {
        cinematicLookState = state
        resolvedCinematicLook = state.resolve()
    }

    func updateLiveDofFocusDistance(_ meters: Double) {
        let clamped = CinematicLookState.clamp(
            meters,
            CinematicLookState.minFocusDistanceMeters,
            CinematicLookState.maxFocusDistanceMeters,
            fallback: CinematicLookState.defaultFocusDistanceMeters
        )
        guard abs(clamped - liveDofFocusDistanceMeters) >= CinematicLookState.dofFocusUpdateThresholdMeters else {
            return
        }
        liveDofFocusDistanceMeters = clamped
    }

    func setDofFocusMode(_ mode: DofFocusMode) {
        var updated = cinematicLookState
        if mode == .locked {
            updated.focusDistanceMeters = CinematicLookState.clamp(
                liveDofFocusDistanceMeters,
                CinematicLookState.minFocusDistanceMeters,
                CinematicLookState.maxFocusDistanceMeters,
                fallback: updated.focusDistanceMeters
            )
        }
        updated.dofFocusMode = mode
        updateCinematicLook(updated)
    }

    func toggleDofFocusLock() {
        if cinematicLookState.dofFocusMode == .locked {
            setDofFocusMode(.auto)
        } else {
            setDofFocusMode(.locked)
        }
    }

    func setManualDofFocusDistance(_ meters: Double) {
        var updated = cinematicLookState
        updated.focusDistanceMeters = CinematicLookState.clamp(
            meters,
            CinematicLookState.minFocusDistanceMeters,
            CinematicLookState.maxFocusDistanceMeters,
            fallback: CinematicLookState.defaultFocusDistanceMeters
        )
        updated.dofFocusMode = .manual
        updateCinematicLook(updated)
    }

    func setFreezeFrameEnabled(_ enabled: Bool) {
        if enabled, directorIsRecording {
            freezeFrameEnabled = false
            return
        }
        guard freezeFrameEnabled != enabled else { return }
        freezeFrameEnabled = enabled
    }

    func evaluateFreezeFrameAutoUnfreeze(
        regionChanged: Bool = false,
        videoRecordingStarting: Bool = false,
        teleportActive: Bool = false,
        sessionDisconnected: Bool = false
    ) {
        guard freezeFrameEnabled else { return }
        if FreezeFrameClock.shouldAutoUnfreeze(
            regionChanged: regionChanged,
            videoRecordingStarting: videoRecordingStarting,
            teleportActive: teleportActive,
            sessionDisconnected: sessionDisconnected
        ) {
            freezeFrameEnabled = false
        }
    }

    func resetCinematicLook() {
        updateCinematicLook(CinematicLookState())
    }

    func updateStudioLight(_ state: StudioLightState) {
        studioLightState = state
    }

    func resetStudioLight() {
        studioLightState = StudioLightState()
    }

    func sampleAnimationRotation(keys: [AnimRotKey], at t: Float) -> CameraQuat? {
        AnimSlerp.sampleRotation(keys: keys, t: t)
    }

    func blendAnimationRotations(_ contributions: [AnimBlendContribution]) -> CameraQuat {
        AnimSlerp.blendRotations(contributions)
    }

    // MARK: - Local Self-Avatar Poser Overrides

    /// Returns Euler angles in degrees for a bone (`.zero` when unposed).
    func selfPoserAngles(for boneName: String) -> PoserEulerAngles {
        selfPoserEulerByBone[boneName] ?? .zero
    }

    /// Sets local rotation overrides for a single self-avatar bone from Euler angles in degrees.
    @discardableResult
    func setSelfPoserBoneRotation(
        boneName: String,
        pitchDegrees: Float,
        yawDegrees: Float,
        rollDegrees: Float,
        trackedAvatarIds: [Int64] = []
    ) -> [Int64] {
        let clamped = PoserEulerAngles(
            pitchDegrees: min(max(pitchDegrees, -90), 90),
            yawDegrees: min(max(yawDegrees, -90), 90),
            rollDegrees: min(max(rollDegrees, -90), 90)
        )
        var nextMap = selfPoserOverrides.map
        if clamped.isZero {
            selfPoserEulerByBone.removeValue(forKey: boneName)
            nextMap.removeValue(forKey: boneName)
        } else {
            selfPoserEulerByBone[boneName] = clamped
            nextMap[boneName] = clamped.toPoserQuat()
        }
        activeSelfPoserPreset = nextMap.isEmpty ? .neutral : nil
        return selfPoserOverrides.set(nextMap, trackedAvatarIds: trackedAvatarIds)
    }

    /// Sets a direct quaternion override for a single self-avatar bone.
    @discardableResult
    func setSelfPoserBoneQuaternion(
        boneName: String,
        rotation: PoserQuat,
        trackedAvatarIds: [Int64] = []
    ) -> [Int64] {
        var nextMap = selfPoserOverrides.map
        if rotation == .identity {
            selfPoserEulerByBone.removeValue(forKey: boneName)
            nextMap.removeValue(forKey: boneName)
        } else {
            nextMap[boneName] = rotation
        }
        activeSelfPoserPreset = nextMap.isEmpty ? .neutral : nil
        return selfPoserOverrides.set(nextMap, trackedAvatarIds: trackedAvatarIds)
    }

    /// Resets a single bone back to neutral.
    @discardableResult
    func resetSelfPoserBone(_ boneName: String, trackedAvatarIds: [Int64] = []) -> [Int64] {
        selfPoserEulerByBone.removeValue(forKey: boneName)
        var nextMap = selfPoserOverrides.map
        nextMap.removeValue(forKey: boneName)
        activeSelfPoserPreset = nextMap.isEmpty ? .neutral : nil
        return selfPoserOverrides.set(nextMap, trackedAvatarIds: trackedAvatarIds)
    }

    /// Resets all self-avatar poser overrides back to neutral.
    @discardableResult
    func resetAllSelfPoserOverrides(trackedAvatarIds: [Int64] = []) -> [Int64] {
        selfPoserEulerByBone = [:]
        activeSelfPoserPreset = .neutral
        return selfPoserOverrides.set([:], trackedAvatarIds: trackedAvatarIds)
    }

    /// Applies a built-in local pose preset to the self avatar.
    @discardableResult
    func applySelfPoserPreset(_ preset: SelfPoserPreset, trackedAvatarIds: [Int64] = []) -> [Int64] {
        let angles = preset.boneAngles
        selfPoserEulerByBone = angles
        var nextMap: [String: PoserQuat] = [:]
        for (bone, euler) in angles where !euler.isZero {
            nextMap[bone] = euler.toPoserQuat()
        }
        activeSelfPoserPreset = preset
        return selfPoserOverrides.set(nextMap, trackedAvatarIds: trackedAvatarIds)
    }

    /// Scoped override lookup: returns active overrides for the self avatar only;
    /// remote avatars and Animesh always receive an empty map.
    func selfPoserOverridesForAvatar(isSelf: Bool) -> [String: PoserQuat] {
        selfPoserOverrides.overrides(isSelf: isSelf)
    }

    // MARK: - Live Avatar Poser `.anim` Publish State

    /// Encodes the current local `selfPoserOverrides` into a Second Life binary `.anim` v1.0 payload.
    func encodeCurrentSelfPoserAnim(options: PoserAnimOptions = PoserAnimOptions()) throws -> Data {
        try PoserAnimEncoder.encode(overrides: selfPoserOverrides, options: options)
    }

    func beginLivePoseQuote() {
        pendingLivePoseQuote = nil
        pendingLivePosePayload = nil
        pendingLivePoseName = nil
        livePoserPublishPhase = .quoting
    }

    func stageLivePoseQuote(
        _ quote: NewFileAgentInventoryQuote,
        payload: Data,
        poseName: String
    ) {
        pendingLivePoseQuote = quote
        pendingLivePosePayload = payload
        pendingLivePoseName = poseName
        livePoserPublishPhase = .awaitingConfirmation(
            quote: quote,
            poseName: poseName,
            payloadByteCount: payload.count
        )
    }

    func beginLivePoseUpload() {
        livePoserPublishPhase = .uploading
    }

    func markLivePosePublished(assetId: UUID, poseName: String) {
        activePublishedPoseAssetId = assetId
        activePublishedPoseName = poseName
        pendingLivePoseQuote = nil
        pendingLivePosePayload = nil
        pendingLivePoseName = nil
        livePoserPublishPhase = .published(assetId: assetId, poseName: poseName)
    }

    func markLivePoseFailed(_ message: String) {
        pendingLivePoseQuote = nil
        pendingLivePosePayload = nil
        pendingLivePoseName = nil
        livePoserPublishPhase = .failed(message)
    }

    func cancelPendingLivePoseQuote() {
        pendingLivePoseQuote = nil
        pendingLivePosePayload = nil
        pendingLivePoseName = nil
        if let activeId = activePublishedPoseAssetId, let activeName = activePublishedPoseName {
            livePoserPublishPhase = .published(assetId: activeId, poseName: activeName)
        } else {
            livePoserPublishPhase = .idle
        }
    }

    func clearActivePublishedPose() {
        activePublishedPoseAssetId = nil
        activePublishedPoseName = nil
        if case .published = livePoserPublishPhase {
            livePoserPublishPhase = .idle
        }
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        cameraAccount = nil
        cameraState = nil
        leapCameraReply = nil
        liveFovOverrideDegrees = nil
        cinematicLookState = CinematicLookState()
        resolvedCinematicLook = cinematicLookState.resolve()
        liveDofFocusDistanceMeters = CinematicLookState.defaultFocusDistanceMeters
        evaluateFreezeFrameAutoUnfreeze(sessionDisconnected: true)
        freezeFrameEnabled = false
        resetAllSelfPoserOverrides()
        activePublishedPoseAssetId = nil
        activePublishedPoseName = nil
        pendingLivePoseQuote = nil
        pendingLivePosePayload = nil
        pendingLivePoseName = nil
        livePoserPublishPhase = .idle

        directorAccount = nil
        directorPlayer.reset()
        directorTrack = nil
        directorTrackNames = []
        directorPlaybackState = .idle
        directorPlayheadSeconds = 0.0
        directorDenial = nil
        directorValidationErrors = []
        directorIsRecording = false
        directorIsReplayArmed = false
        directorUndoStack = []
        directorRedoStack = []
        directorCanUndo = false
        directorCanRedo = false
    }
}
