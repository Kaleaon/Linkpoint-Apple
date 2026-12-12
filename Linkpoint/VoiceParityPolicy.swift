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
