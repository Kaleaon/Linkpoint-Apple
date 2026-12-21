// Linkpoint for iOS — WebRTC voice parity contract
// (mirror cycle 419, STAGED).
//
// Swift translation of Android PR62 facb66d0 "WebRTC voice
// parity: TURN config, 10 Hz spatial poses, auto-rejoin, and
// reactive mute" (13 files, in Android main 5959400e), read
// exactly via the PAT route. Landing is BLOCKED on the s896
// execution-risk flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. Apple proof pending (no Xcode here).
//
// iOS parameters (translation, never a macOS/Android copy):
// Swift/SwiftUI, touch, single-window, safe areas owned by the
// shell, strict lifecycle/background limits, iOS entitlements
// (microphone usage description) and sandbox. Pure value-type
// policy — no SwiftUI/UIKit/WebRTC. The shell binds: a single
// @Published microphoneMuted (no per-view copy), the 100 ms
// spatial tick driven while the world view is live, and the
// RTCPeerConnection configuration below. Android PR62 defines
// NO background pose rule, so none is invented here; what iOS
// backgrounding does to the tick/peer is a landing-time wiring
// question (gap G-419-3), not a policy claim.

import Foundation

enum VoiceParityPolicy {
    // SoundController.TICK_MS = 100 -> 10 Hz spatial poses.
    static let spatialTickMs = 100
    static let headingScale: Float = 100
    static let cameraForwardMinLength: Float = 1e-4
    static let forwardMinLength: Float = 1e-5
    static let webRtcVoiceServerType = "webrtc"
    static let audioTrackId = "ARDAMSa0"
    static let audioStreamId = "ARDAMS"

    // Kotlin roundToInt ties toward +infinity (floor(x + 0.5));
    // Swift rounded() ties away from zero — they differ at
    // negative .5 (s1014 source check). Use Kotlin semantics.
    static func kotlinRound(_ x: Double) -> Int {
        Int((x + 0.5).rounded(.down))
    }

    static func kotlinRound(_ x: Float) -> Int {
        Int((x + 0.5).rounded(.down))
    }

    // Grid-default STUN (VoiceTypes.defaultStunServers):
    // agni -> 3 hosts, any other non-blank grid -> 2,
    // null/blank -> none. Grid key trimmed + lowercased here
    // (unlike the MFA field's exact key match).
    static func defaultStunServers(gridKey: String?) -> [IceServer] {
        let grid = (gridKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !grid.isEmpty else { return [] }
        let hosts = grid == "agni" ? 3 : 2
        return (1 ... hosts).map {
            IceServer(
                urls: ["stun:stun\($0).\(grid).secondlife.io:3478"],
                username: nil, credential: nil
            )
        }
    }

    // MARK: - Spatial encoding (SlData)

    struct GlobalPos: Equatable {
        var x: Int
        var y: Int
        var z: Int

        // Region handle + local metres -> global centimetres.
        static func fromRegionHandle(
            _ regionHandle: Int64, localX: Float, localY: Float, localZ: Float
        ) -> GlobalPos {
            let originXM = Double(UInt64(bitPattern: regionHandle) >> 32)
            let originYM = Double(UInt64(bitPattern: regionHandle) & 0xFFFF_FFFF)
            return GlobalPos(
                x: kotlinRound((originXM + Double(localX)) * 100.0),
                y: kotlinRound((originYM + Double(localY)) * 100.0),
                z: kotlinRound(localZ * 100.0)
            )
        }
    }

    // Unit quaternion scaled by 100, as sent on the wire.
    struct Heading: Equatable {
        var x: Int
        var y: Int
        var z: Int
        var w: Int

        static let identity = Heading(x: 0, y: 0, z: 0, w: 100)

        // Z-up yaw quaternion (0 faces +X east, +pi/2 faces +Y north).
        static func fromYaw(_ yawRadians: Float) -> Heading {
            let half = yawRadians * 0.5
            return Heading(
                x: 0, y: 0,
                z: kotlinRound(sin(half) * 100),
                w: kotlinRound(cos(half) * 100)
            )
        }

        // Z-up unit quaternion facing forward (fx, fy, fz), up +Z:
        // yaw around +Z then pitch around local +Y. Degenerate
        // vectors fall back to identity.
        static func fromForward(_ fx: Float, _ fy: Float, _ fz: Float) -> Heading {
            let len = sqrt(fx * fx + fy * fy + fz * fz)
            if len <= forwardMinLength { return .identity }
            let nx = fx / len
            let ny = fy / len
            let nz = min(max(fz / len, -1), 1)
            let halfYaw = atan2(ny, nx) * 0.5
            let halfPitch = -asin(nz) * 0.5
            let sz = sin(halfYaw)
            let cz = cos(halfYaw)
            let sy = sin(halfPitch)
            let cy = cos(halfPitch)
            return Heading(
                x: kotlinRound(-sz * sy * 100),
                y: kotlinRound(cz * sy * 100),
                z: kotlinRound(sz * cy * 100),
                w: kotlinRound(cz * cy * 100)
            )
        }
    }

    struct Vec3: Equatable {
        var x: Float
        var y: Float
        var z: Float
        var length: Float { sqrt(x * x + y * y + z * z) }
    }

    // Camera forward is only replaced when the eye->lookAt
    // direction is non-degenerate (> 1e-4); otherwise the last
    // forward stands.
    static func updatedCameraForward(eye: Vec3, lookAt: Vec3, previous: Vec3?) -> Vec3? {
        let dir = Vec3(x: lookAt.x - eye.x, y: lookAt.y - eye.y, z: lookAt.z - eye.z)
        let len = dir.length
        if len > cameraForwardMinLength {
            return Vec3(x: dir.x / len, y: dir.y / len, z: dir.z / len)
        }
        return previous
    }

    struct SpatialFrame: Equatable {
        var speakerPos: GlobalPos
        var speakerHeading: Heading
        var listenerPos: GlobalPos
        var listenerHeading: Heading
    }

    // Speaker = avatar position (falling back to the region's
    // own position); listener = camera only when ears-at-camera
    // is on AND eye+forward are known, else the speaker.
    // Returns nil when no speaker position is known at all.
    static func spatialFrame(
        regionHandle: Int64,
        avatarPos: Vec3?,
        regionPos: Vec3?,
        bodyYawRadians: Float,
        earsAtCamera: Bool,
        cameraEye: Vec3?,
        cameraForward: Vec3?
    ) -> SpatialFrame? {
        guard let speaker = avatarPos ?? regionPos else { return nil }
        let sp = GlobalPos.fromRegionHandle(
            regionHandle, localX: speaker.x, localY: speaker.y, localZ: speaker.z
        )
        let sh = Heading.fromYaw(bodyYawRadians)
        if earsAtCamera, let eye = cameraEye, let fwd = cameraForward {
            return SpatialFrame(
                speakerPos: sp, speakerHeading: sh,
                listenerPos: GlobalPos.fromRegionHandle(
                    regionHandle, localX: eye.x, localY: eye.y, localZ: eye.z
                ),
                listenerHeading: Heading.fromForward(fwd.x, fwd.y, fwd.z)
            )
        }
        return SpatialFrame(
            speakerPos: sp, speakerHeading: sh,
            listenerPos: sp, listenerHeading: sh
        )
    }

    // Re-offering an identical frame sends nothing (session
    // dedupes unchanged spatial frames).
    static func shouldSendSpatial(previous: SpatialFrame?, next: SpatialFrame) -> Bool {
        previous != next
    }

    // MARK: - ICE / TURN config

    struct IceServer: Equatable {
        var urls: [String]
        var username: String?
        var credential: String?

        // Username/password are set on the builder only when
        // non-empty (TURN); plain STUN carries neither.
        var builderUsername: String? {
            (username?.isEmpty == false) ? username : nil
        }

        var builderCredential: String? {
            (credential?.isEmpty == false) ? credential : nil
        }
    }

    // RTCConfiguration contract: Unified Plan, max-bundle,
    // require RTCP mux, GATHER_CONTINUALLY (PR62 changed this
    // from GATHER_ONCE so provisioned TURN relays can allocate).
    enum RtcConfig {
        static let sdpSemantics = "unifiedPlan"
        static let bundlePolicy = "maxBundle"
        static let rtcpMuxPolicy = "require"
        static let continualGatheringPolicy = "gatherContinually"
    }

    // Join starts from cached provisioned servers when present,
    // else the grid STUN defaults (supplied by the caller —
    // PR62 does not change the defaults themselves).
    static func initialIceServers(cached: [IceServer], gridDefaults: [IceServer]) -> [IceServer] {
        cached.isEmpty ? gridDefaults : cached
    }

    // A non-empty provision answer is cached AND applied via
    // updateIceServers BEFORE the remote answer SDP; an empty
    // answer does neither.
    static func provisionedIceAction(servers: [IceServer]) -> (cache: Bool, updateBeforeRemote: Bool) {
        servers.isEmpty ? (false, false) : (true, true)
    }

    // updateIceServers is a no-op on a closed peer or an empty list.
    static func shouldUpdateIceServers(peerClosed: Bool, servers: [IceServer]) -> Bool {
        !peerClosed && !servers.isEmpty
    }

    // ICE failure retries exactly once, only when the join
    // started WITHOUT cached servers but provisioning has since
    // supplied some, the failing session is still current, and
    // no retry has fired yet. A second failure ends FAILED.
    static func shouldRetryIce(
        isIceRetry: Bool,
        startedWithCachedIceServers: Bool,
        cachedNow: [IceServer],
        sessionIsCurrent: Bool,
        retryAlreadyTriggered: Bool
    ) -> Bool {
        !isIceRetry && !startedWithCachedIceServers && !cachedNow.isEmpty
            && sessionIsCurrent && !retryAlreadyTriggered
    }

    // MARK: - Auto-rejoin / channel switching

    enum Spec: Equatable {
        case local(parcelLocalId: Int?)
        case multiagent
        var isLocal: Bool {
            if case .local = self { return true }
            return false
        }
    }

    enum Availability: Equatable {
        case unknown
        case webRtc
        case unavailable
    }

    // Joining sets spatial intent iff the spec is Local and
    // clears any pending parcel.
    static func spatialJoinDesired(afterJoining spec: Spec) -> Bool { spec.isLocal }

    enum RegionEntryAction: Equatable {
        case preserveMultiagent
        case leaveSpatialKeepIntent
    }

    // Region entry: Multiagent calls survive crossings; spatial
    // sessions disconnect but keep rejoin intent. Either way the
    // generation bumps, pending parcel clears, availability
    // resets to unknown and parcel voice clears.
    static func regionEntryAction(activeSpec: Spec?) -> RegionEntryAction {
        if case .multiagent = activeSpec { return .preserveMultiagent }
        return .leaveSpatialKeepIntent
    }

    enum ParcelRefreshAction: Equatable {
        case infoOnly
        case stashPendingUntilFeatures
        case applyForSpatial
        case leaveLocalKeepIntent
    }

    static func parcelRefreshAction(
        activeSpec: Spec?, spatialJoinDesired: Bool, availability: Availability
    ) -> ParcelRefreshAction {
        if case .multiagent = activeSpec { return .infoOnly }
        if !spatialJoinDesired { return .infoOnly }
        switch availability {
        case .unknown: return .stashPendingUntilFeatures
        case .webRtc: return .applyForSpatial
        case .unavailable:
            return (activeSpec?.isLocal == true) ? .leaveLocalKeepIntent : .infoOnly
        }
    }

    enum ApplyParcelAction: Equatable {
        case ignore
        case leaveLocalKeepIntent
        case alreadyOnChannel
        case joinLocal(parcelLocalId: Int?)
    }

    // Parcel voice is disabled when channelUri is empty or a
    // non-empty voice_server_type is not WebRTC: disconnect
    // spatial but keep intent. Same channelUri while CONNECTED
    // is a no-op. Otherwise (re)join Local with the parcel id,
    // 0 meaning nil.
    static func applyParcelAction(
        generationCurrent: Bool,
        spatialJoinDesired: Bool,
        activeSpec: Spec?,
        channelUri: String,
        voiceServerType: String,
        parcelLocalId: Int,
        sessionConnected: Bool,
        activeChannelUri: String?
    ) -> ApplyParcelAction {
        if !generationCurrent || !spatialJoinDesired { return .ignore }
        if case .multiagent = activeSpec { return .ignore }
        let disabled = channelUri.isEmpty
            || (!voiceServerType.isEmpty && voiceServerType != webRtcVoiceServerType)
        if disabled {
            return (activeSpec?.isLocal == true) ? .leaveLocalKeepIntent : .ignore
        }
        if activeSpec?.isLocal == true && sessionConnected
            && activeChannelUri == channelUri {
            return .alreadyOnChannel
        }
        return .joinLocal(parcelLocalId: parcelLocalId != 0 ? parcelLocalId : nil)
    }

    // User leave clears intent + pending; internal leaves keep
    // intent; disconnect additionally clears cached ICE servers.
    struct LeaveEffects: Equatable {
        var clearsSpatialIntent: Bool
        var clearsPendingParcel: Bool
        var clearsCachedIceServers: Bool
        var cancelsIceRetry: Bool
    }

    static let userLeave = LeaveEffects(
        clearsSpatialIntent: true, clearsPendingParcel: true,
        clearsCachedIceServers: false, cancelsIceRetry: true
    )
    static let internalLeave = LeaveEffects(
        clearsSpatialIntent: false, clearsPendingParcel: false,
        clearsCachedIceServers: false, cancelsIceRetry: true
    )
    static let disconnect = LeaveEffects(
        clearsSpatialIntent: true, clearsPendingParcel: true,
        clearsCachedIceServers: true, cancelsIceRetry: true
    )

    // ParcelProperties arrival (localId >= 0) triggers a
    // best-effort refreshParcelVoice; failures never crash the
    // event queue.
    static func parcelPropertiesTriggersVoiceRefresh(localId: Int) -> Bool {
        localId >= 0
    }

    // MARK: - Reactive mute (single source of truth)

    // microphoneMuted starts false; the UI observes the one
    // published value and toggles by negating it — no per-view
    // remembered copy. Listen-only join and denied mic
    // permission both set muted = true.
    static let initialMicrophoneMuted = false
    static func toggledMute(current: Bool) -> Bool { !current }
    static func microphoneEnabled(muted: Bool) -> Bool { !muted }

    // Inbound self moderator-mute sets muted = true; moderator
    // unmute NEVER unmutes the local mic.
    static func muteAfterModeratorEvent(current: Bool, moderatorMuted: Bool) -> Bool {
        moderatorMuted ? true : current
    }

    // MARK: - Voice processing / track swap

    struct Processing: Equatable {
        var echoCancellation: Bool
        var automaticGainControl: Bool
        var noiseSuppressionLevel: Int
        // googHighpassFilter is always "true".
        var highpassFilter: Bool { true }
        // googNoiseSuppression is on iff level > NS_NONE (0).
        var noiseSuppressionOn: Bool { noiseSuppressionLevel > 0 }
    }

    enum TrackSwapAction: Equatable {
        case noOpClosedOrListenOnly
        case swapDisposeOld
        case keepOldDisposeNew
    }

    // Applying processing mid-session swaps the audio track on
    // every active peer (preserving the stored mic-enabled
    // state on the new track); no sender (listen-only / not yet
    // attached) or a closed peer is a no-op; a failed swap
    // disposes the new track/source and keeps the old.
    static func trackSwapAction(
        peerClosed: Bool, hasSender: Bool, swapSucceeded: Bool
    ) -> TrackSwapAction {
        if peerClosed || !hasSender { return .noOpClosedOrListenOnly }
        return swapSucceeded ? .swapDisposeOld : .keepOldDisposeNew
    }
}

// MARK: - Mic recorder typed failures (mirror cycle 847)

// Translation of Android 6049d9a1 "stop raw mic recorder
// exception messages reaching the UI": capture-loop failures
// (read-failed with code, empty capture) and playback failures
// (uninitialised track, failed write) are TYPED localized
// errors carrying a caller-localized message; every other
// (raw platform) failure resolves to a caller-localized generic
// message, never its own description. Encode failure always
// The recorder sheet landed in Stitch PR #501 and binds
// this policy (s1681):
// AVAudioRecorder/AVAudioPlayer NSErrors are raw failures here,
// Task cancellation is never surfaced as an error, and all
// user-visible strings arrive caller-localized (no string is
// invented in this file). Touch/single-window shell owns
// presentation; backgrounding/interruption handling stays with
// the audio-session coordinator, not this resolver.
enum MicRecorderLocalizedError: Error, Equatable {
    case readFailed(code: Int, message: String)
    case emptyCapture(message: String)
    case playbackFailed(message: String)
    case localized(reason: String)

    var localizedReason: String {
        switch self {
        case let .readFailed(_, message): return message
        case let .emptyCapture(message): return message
        case let .playbackFailed(message): return message
        case let .localized(reason): return reason
        }
    }
}

enum MicRecorderFailurePolicy {
    // Capture start/runner seam: typed reason passes through,
    // raw platform failure becomes the generic unavailable
    // message (Android upload_mic_unavailable seam).
    static func captureDisplayMessage(
        for error: Error?, unavailableMessage: String
    ) -> String? {
        resolve(error, fallback: unavailableMessage)
    }

    // Playback seam: typed reason passes through, raw failure
    // becomes the generic playback-failed message.
    static func playbackDisplayMessage(
        for error: Error?, playbackFailedMessage: String
    ) -> String? {
        resolve(error, fallback: playbackFailedMessage)
    }

    // Encode seam: Android discards even a typed reason here;
    // any non-cancellation failure shows encode-failed only.
    static func encodeDisplayMessage(
        for error: Error?, encodeFailedMessage: String
    ) -> String? {
        guard let error, !(error is CancellationError) else { return nil }
        return encodeFailedMessage
    }

    private static func resolve(_ error: Error?, fallback: String) -> String? {
        guard let error, !(error is CancellationError) else { return nil }
        if let typed = error as? MicRecorderLocalizedError {
            let reason = typed.localizedReason
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return reason.isEmpty ? fallback : typed.localizedReason
        }
        return fallback
    }
}

/// Mirror cycle 849 (iOS, staged cycle 848 under s1678 lock): mic recorder
/// shell state policy, the shell half queued after cycle 847
/// landed `MicRecorderFailurePolicy` (typed failures) with no
/// recorder surface. Android origin: mic recorder 6049d9a1.
/// Expressed in iOS parameters only: single-window sheet,
/// AVAudioSession interruption/route-change, strict background
/// lifecycle, microphone-permission denial. No catalog strings
/// are invented here; `upload_mic_*` x11 keys land with wiring.
enum MicRecorderShellPolicy {
    enum FailureKind: Equatable {
        case permissionDenied
        case emptyCapture
        case readFailed
        case playbackFailed
        case encodeFailed
        case uploadFailed
    }

    enum Phase: Equatable {
        case idle
        case requestingPermission
        case recording
        case pausedInterrupted
        case reviewing
        case uploading
        case done
        case failed(FailureKind)
    }

    struct State: Equatable {
        var phase: Phase = .idle
        var capturedSeconds: Double = 0
    }

    enum Event: Equatable {
        case startTapped(permissionGranted: Bool?)
        case permissionResolved(granted: Bool)
        case tick(seconds: Double)
        case stopTapped
        case interruptionBegan
        case interruptionEnded(shouldResume: Bool)
        case routeChangedOldDeviceUnavailable
        case enteredBackground
        case uploadTapped
        case uploadFinished(success: Bool)
        case playbackFailed
        case encodeFailed
        case cancelTapped
        case reset
    }

    /// Captures shorter than this are treated as empty, matching
    /// the cycle-847 empty-capture failure instead of uploading
    /// a tap-noise clip.
    static let minimumCaptureSeconds: Double = 0.5
    /// Hard cap: Android upload_mic_hint/elapsed state a
    /// 30 s maximum for Second Life / OpenSim; reaching it
    /// finalizes to review exactly like Stop.
    static let maximumCaptureSeconds: Double = 30

    static func reduce(_ state: State, _ event: Event) -> State {
        var next = state
        switch (state.phase, event) {
        case (.idle, .startTapped(let granted)),
             (.failed, .startTapped(let granted)),
             (.done, .startTapped(let granted)):
            next.capturedSeconds = 0
            switch granted {
            case .some(true): next.phase = .recording
            case .some(false): next.phase = .failed(.permissionDenied)
            case .none: next.phase = .requestingPermission
            }
        case (.requestingPermission, .permissionResolved(let granted)):
            next.phase = granted ? .recording : .failed(.permissionDenied)
        case (.recording, .tick(let seconds)):
            let clean = seconds.isFinite ? max(seconds, 0) : 0
            next.capturedSeconds = min(
                state.capturedSeconds + clean, maximumCaptureSeconds
            )
            if next.capturedSeconds >= maximumCaptureSeconds {
                next.phase = .reviewing
            }
        case (.recording, .stopTapped),
             (.pausedInterrupted, .stopTapped):
            next.phase = state.capturedSeconds >= minimumCaptureSeconds
                ? .reviewing : .failed(.emptyCapture)
        case (.recording, .interruptionBegan),
             (.recording, .routeChangedOldDeviceUnavailable):
            // Call/Siri/route loss: keep the partial capture,
            // never silently keep recording through it.
            next.phase = .pausedInterrupted
        case (.pausedInterrupted, .interruptionEnded(let shouldResume)):
            if shouldResume {
                next.phase = .recording
            } else {
                next.phase = state.capturedSeconds >= minimumCaptureSeconds
                    ? .reviewing : .failed(.emptyCapture)
            }
        case (.recording, .enteredBackground),
             (.pausedInterrupted, .enteredBackground):
            // iOS background limits: finalize, do not record on.
            next.phase = state.capturedSeconds >= minimumCaptureSeconds
                ? .reviewing : .failed(.emptyCapture)
        case (.reviewing, .uploadTapped):
            next.phase = state.capturedSeconds >= minimumCaptureSeconds
                ? .uploading : .failed(.emptyCapture)
        case (.uploading, .uploadFinished(let success)):
            next.phase = success ? .done : .failed(.uploadFailed)
        case (.reviewing, .playbackFailed):
            next.phase = .failed(.playbackFailed)
        case (.reviewing, .encodeFailed),
             (.uploading, .encodeFailed):
            next.phase = .failed(.encodeFailed)
        case (_, .cancelTapped), (_, .reset):
            next = State()
        default:
            break
        }
        return next
    }
}

// MARK: - MicRecorderLabels (session 1680)

/// Android 6049d9a1 upload_mic_* catalog (23 keys x11,
/// verbatim at 382c0ad3). English defaults reproduce the
/// Android literals; blank, raw-key, control-character,
/// or wrong-placeholder catalog values degrade per-field
/// to English (cycle-822/830 shape). Bound by
/// MicSoundRecorderSheetView (Stitch PR #501, s1681) beside
/// the cycle-847 failure policy and cycle-849 shell reducer.
struct MicRecorderLabels: Equatable {
    var countdown = "-%1$.1fs"
    var dialogTitle = "Record Sound Clip"
    var discardBody =
        "Closing now will discard your unsaved sound clip."
    var discardConfirm = "Discard"
    var discardKeep = "Keep Recording"
    var discardTitle = "Discard recording?"
    var elapsed = "%1$.1fs / 30.0s"
    var emptyCapture =
        "No audio was captured. Check your microphone and try again."
    var encodeFailed = "Could not encode the recorded clip."
    var encoding = "Encoding…"
    var hint =
        "44.1 kHz mono PCM · 30s maximum for Second Life / OpenSim"
    var levelLabel = "Input Level"
    var permissionDenied =
        "Microphone permission is required to record a sound clip. "
            + "You can still choose a .wav or .ogg file without "
            + "microphone permission."
    var play = "Play Preview"
    var playbackFailed = "Could not play back the recorded clip."
    var playbackProgress = "Playback Progress"
    var readFailed = "Microphone read failed (error %1$lld)."
    var retake = "Retake"
    var start = "Start Recording"
    var stop = "Stop"
    var stopPlay = "Stop Preview"
    var unavailable =
        "Microphone audio recorder could not be initialized."
    var useClip = "Use Recording"

    static let english = MicRecorderLabels()

    static func localized(in locale: Locale) -> MicRecorderLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> MicRecorderLabels {
        MicRecorderLabels(
            countdown: templated(
                localized(L10n.Shell.Upload.micCountdown),
                key: L10n.Shell.Upload.micCountdown,
                placeholder: "%1$.1f"
            ) ?? english.countdown,
            dialogTitle: plain(
                localized(L10n.Shell.Upload.micDialogTitle),
                key: L10n.Shell.Upload.micDialogTitle
            )
                ?? english.dialogTitle,
            discardBody: plain(
                localized(L10n.Shell.Upload.micDiscardBody),
                key: L10n.Shell.Upload.micDiscardBody
            )
                ?? english.discardBody,
            discardConfirm: plain(
                localized(L10n.Shell.Upload.micDiscardConfirm),
                key: L10n.Shell.Upload.micDiscardConfirm
            )
                ?? english.discardConfirm,
            discardKeep: plain(
                localized(L10n.Shell.Upload.micDiscardKeep),
                key: L10n.Shell.Upload.micDiscardKeep
            )
                ?? english.discardKeep,
            discardTitle: plain(
                localized(L10n.Shell.Upload.micDiscardTitle),
                key: L10n.Shell.Upload.micDiscardTitle
            )
                ?? english.discardTitle,
            elapsed: templated(
                localized(L10n.Shell.Upload.micElapsed),
                key: L10n.Shell.Upload.micElapsed,
                placeholder: "%1$.1f"
            ) ?? english.elapsed,
            emptyCapture: plain(
                localized(L10n.Shell.Upload.micEmptyCapture),
                key: L10n.Shell.Upload.micEmptyCapture
            )
                ?? english.emptyCapture,
            encodeFailed: plain(
                localized(L10n.Shell.Upload.micEncodeFailed),
                key: L10n.Shell.Upload.micEncodeFailed
            )
                ?? english.encodeFailed,
            encoding: plain(
                localized(L10n.Shell.Upload.micEncoding),
                key: L10n.Shell.Upload.micEncoding
            )
                ?? english.encoding,
            hint: plain(
                localized(L10n.Shell.Upload.micHint),
                key: L10n.Shell.Upload.micHint
            ) ?? english.hint,
            levelLabel: plain(
                localized(L10n.Shell.Upload.micLevelLabel),
                key: L10n.Shell.Upload.micLevelLabel
            )
                ?? english.levelLabel,
            permissionDenied: plain(
                localized(L10n.Shell.Upload.micPermissionDenied),
                key: L10n.Shell.Upload.micPermissionDenied
            )
                ?? english.permissionDenied,
            play: plain(
                localized(L10n.Shell.Upload.micPlay),
                key: L10n.Shell.Upload.micPlay
            ) ?? english.play,
            playbackFailed: plain(
                localized(L10n.Shell.Upload.micPlaybackFailed),
                key: L10n.Shell.Upload.micPlaybackFailed
            )
                ?? english.playbackFailed,
            playbackProgress: plain(
                localized(L10n.Shell.Upload.micPlaybackProgress),
                key: L10n.Shell.Upload.micPlaybackProgress
            )
                ?? english.playbackProgress,
            readFailed: templated(
                localized(L10n.Shell.Upload.micReadFailed),
                key: L10n.Shell.Upload.micReadFailed,
                placeholder: "%1$lld"
            ) ?? english.readFailed,
            retake: plain(
                localized(L10n.Shell.Upload.micRetake),
                key: L10n.Shell.Upload.micRetake
            )
                ?? english.retake,
            start: plain(
                localized(L10n.Shell.Upload.micStart),
                key: L10n.Shell.Upload.micStart
            )
                ?? english.start,
            stop: plain(
                localized(L10n.Shell.Upload.micStop),
                key: L10n.Shell.Upload.micStop
            ) ?? english.stop,
            stopPlay: plain(
                localized(L10n.Shell.Upload.micStopPlay),
                key: L10n.Shell.Upload.micStopPlay
            )
                ?? english.stopPlay,
            unavailable: plain(
                localized(L10n.Shell.Upload.micUnavailable),
                key: L10n.Shell.Upload.micUnavailable
            )
                ?? english.unavailable,
            useClip: plain(
                localized(L10n.Shell.Upload.micUseClip),
                key: L10n.Shell.Upload.micUseClip
            )
                ?? english.useClip
        )
    }

    func countdownText(remainingSeconds: Double) -> String {
        String(format: countdown, max(remainingSeconds, 0))
    }

    func elapsedText(capturedSeconds: Double) -> String {
        String(format: elapsed, max(capturedSeconds, 0))
    }

    func readFailedText(code: Int) -> String {
        String(format: readFailed, code)
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func templated(
        _ value: String, key: L10nKey, placeholder: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard trimmed != key.rawValue,
              trimmed.components(separatedBy: placeholder).count == 2,
              trimmed.replacingOccurrences(
                  of: placeholder, with: ""
              ).contains("%") == false,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}
