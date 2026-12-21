// VoiceStore.swift — @MainActor @Observable domain store for voice gate
// availability, spatial voice participants, moderator actions, real-time
// replay=0 VoiceController.events self-mute notices, voice-processing
// settings, and U-67 recording consent via RecordingConsentGateway.

import Foundation
import Observation

@MainActor
@Observable
final class VoiceStore {
    // MARK: - Voice Gate & Moderation State

    private(set) var voiceAvailability: VoiceAvailability = .unknown
    private(set) var voiceCallState: VoiceCallState = .idle
    /// Computed alias for `microphoneMuted` (single source of truth).
    var voiceMicrophoneMuted: Bool { microphoneMuted }
    /// Single source of truth for local microphone mute state
    /// (`VoiceParityPolicy.initialMicrophoneMuted`). Observed by all voice
    /// controls — never duplicated in per-view `@State`.
    private(set) var microphoneMuted: Bool = VoiceParityPolicy.initialMicrophoneMuted
    private(set) var voiceSessionState: VoiceSessionStateValue = .idle
    private(set) var voiceFailureMessage: String?
    private(set) var isPushToTalkActive: Bool = false
    private(set) var voiceListenOnly: Bool = false
    private(set) var voiceAudioInterrupted: Bool = false
    var voiceConnected: Bool { voiceSessionState == .connected }
    var voiceConnecting: Bool { voiceSessionState == .connecting }
    private(set) var voiceMicrophonePermissionDenied: Bool = false
    private(set) var voiceActiveSpec: VoiceParityPolicy.Spec?
    private(set) var voiceChannelLabel: String = "Not connected"
    private(set) var voiceStatusMessage: String?
    private(set) var voicePeerGains: [String: Float] = [:]
    private(set) var soundAudioSettings: SoundAudioSettings = SoundAudioSettingsStore.load()
    /// Keyword-alert configuration (session 1511):
    /// loaded once from `KeywordAlertSettingsStore`,
    /// replaced wholesale by the settings UI via
    /// `updateKeywordAlertConfig`. The chat-router
    /// cue call site reads it from here.
    private(set) var keywordAlertConfig: KeywordAlertConfig =
        KeywordAlertSettingsStore.load()
    private(set) var spatialAudioStatus: HeadTrackedSpatialAudioPolicy.Status = {
        var initial = HeadTrackedSpatialAudioPolicy.Status()
        initial.userPreferenceEnabled = SoundAudioSettingsStore.load().headTrackedSpatialAudio
        return initial
    }()

    private(set) var spatialAudioRouteChip: HeadTrackedSpatialAudioPolicy.RouteChip = .stereoFallback
    private(set) var spatialAudioSummary: HeadTrackedSpatialAudioPolicy.Summary = .unsupported
    private(set) var lastSpatialAudioAnnouncement: HeadTrackedSpatialAudioPolicy.Announcement?
    var latestSpatialAudioAnnouncement: HeadTrackedSpatialAudioPolicy.Announcement? {
        lastSpatialAudioAnnouncement
    }

    var spatialAudioAnnouncement: HeadTrackedSpatialAudioPolicy.Announcement? {
        lastSpatialAudioAnnouncement
    }

    private(set) var parcelAudioState: ParcelAudioState = .idle
    private(set) var isVoiceModerator: Bool = false
    private(set) var voiceParticipants: [VoiceParticipantRow] = []
    /// Peripheral sound-radar blips for the world HUD ring
    /// (session 1624), pushed by `SessionBridge` on the spatial
    /// pose tick from `InWorldAudioEngine.soundRadarBlips`.
    private(set) var soundRadarBlips: [SoundRadarBlip] = []
    /// Bounded active and recent in-world sounds published by `InWorldAudioEngine`.
    private(set) var soundExplorerEntries: [SoundExplorerEntry] = []
    /// Sound asset currently being previewed locally through the non-spatial UI cue path.
    private(set) var previewingSoundId: UUID?
    private(set) var voiceCaptionState: VoiceCaptionState = VoiceCaptionState()
    private(set) var spokenReadoutState: SpokenReadoutState = SpokenReadoutState()
    private(set) var voiceProcessingSettings: VoiceProcessingSettingsValue = .default
    private(set) var selfModeratorMuted: Bool = false
    private(set) var selfModeratorMutedNotice: String?
    private(set) var voiceModerationStatus: String?

    // MARK: - Wave 2: Incoming Voice Call Lifecycle (IncomingVoiceCallPolicy)

    /// Bound to `linkpoint_base`'s `VoiceController.supportsIncomingVoiceCallSignaling`
    /// when a live session is active (defaults to `false` when disconnected/unwired).
    private(set) var supportsIncomingVoiceCallSignaling: Bool = false
    @ObservationIgnored private var incomingCallLifecycle = IncomingVoiceCallLifecycle482()
    private(set) var ringingIncomingCall: IncomingVoiceCall482?
    private(set) var activeVoiceCallLabel: String?
    private(set) var activeCallPersistencePlan: ActiveVoiceCallPersistencePlan482?

    // MARK: - ICE Restart Reconnect Surface (IceRestartReconnectPolicy)

    private(set) var isIceRestartInFlight: Bool = false
    private(set) var voiceScenePhase: IceRestartReconnectPolicy.ScenePhase = .active

    var reconnectShellSurface: IceRestartReconnectPolicy.ShellSurface {
        let policyState: IceRestartReconnectPolicy.SessionState
        switch voiceSessionState {
        case .idle: policyState = .idle
        case .connecting: policyState = .connecting
        case .connected: policyState = .connected
        case .closing, .closed: policyState = .closed
        case .failed: policyState = .failed
        }
        return IceRestartReconnectPolicy.shellSurface(
            state: policyState,
            restartInFlight: isIceRestartInFlight,
            scene: voiceScenePhase
        )
    }

    // MARK: - Recording Consent (U-67) via Typed Capability Gateway

    @ObservationIgnored let recordingConsentGateway: any RecordingConsentGateway
    private(set) var recordingConsent: Bool = RecordingConsent.defaultConsent
    private(set) var nearbyRecordingConsent: [NearbyAvatarConsent] = []
    private(set) var recordingConsentPush: RecordingConsentPushResult = .noSession
    private(set) var showLoginDestinationsAtLogin: Bool = LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin
    private(set) var hasLoginDestinationHistory: Bool = false
    private(set) var loginDestinationsClearedNotice: String?
    @ObservationIgnored var loginDestinationDefaults: UserDefaults = .standard

    /// Single polarity mapping for the Privacy sheet toggle: ON <=> consent false.
    var recordingConsentOptOut: Bool {
        RecordingConsent.optOutToggleIsOn(forConsent: recordingConsent)
    }

    var optedOutNearbyCount: Int {
        optedOutCount(nearby: nearbyRecordingConsent)
    }

    var recordingConsentCapabilityStatus: CapabilityAvailability {
        recordingConsentGateway.capabilityStatus
    }

    var currentVoiceProcessingSettings: VoiceProcessingSettingsValue {
        voiceProcessingSettings
    }

    // Account bindings & session state
    @ObservationIgnored private var voiceProcessingAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var recordingConsentAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var hasActiveSession: Bool = false

    // Session action callbacks (wired by SessionBridge)
    @ObservationIgnored var onRefreshModerationContext: (() -> Bool)?
    @ObservationIgnored var onTrustRankLabel: ((String) -> String)?
    @ObservationIgnored var onModerateMute: ((String, @escaping (Bool) -> Void) -> Void)?
    @ObservationIgnored var onModerateUnmute: ((String, @escaping (Bool) -> Void) -> Void)?
    @ObservationIgnored var onModerateMuteAll: ((@escaping (Bool) -> Void) -> Void)?
    @ObservationIgnored var onModerateUnmuteAll: ((@escaping (Bool) -> Void) -> Void)?
    @ObservationIgnored var onSetPeerMuted: ((String, Bool) -> Void)?
    @ObservationIgnored var onSetPeerGain: ((String, Float) -> Void)?
    @ObservationIgnored var onLoadCoreVoiceProcessing: ((String?) -> Void)?
    @ObservationIgnored var onApplyCoreVoiceProcessing: ((VoiceProcessingSettingsValue) -> Void)?
    @ObservationIgnored var onJoinSpatialVoice: ((Int?, Bool) -> Void)?
    @ObservationIgnored var onJoinGroupVoice: ((String, String, Bool) -> Void)?
    @ObservationIgnored var onCallResident: ((String, String) -> Void)?
    @ObservationIgnored var onAcceptIncomingVoiceCall: ((String?) -> Void)?
    @ObservationIgnored var onRejectIncomingVoiceCall: ((String?) -> Void)?
    @ObservationIgnored var onLeaveVoice: ((Bool, Bool) -> Void)?
    @ObservationIgnored var onSetMicrophoneMuted: ((Bool) -> Void)?
    @ObservationIgnored var onToggleMicrophoneMute: (() -> Void)?
    @ObservationIgnored var onSetPushToTalk: ((Bool) -> Void)?
    @ObservationIgnored var onSelfModeratorMuted: ((Bool) -> Void)?
    @ObservationIgnored var onApplySoundAudioSettings: ((SoundAudioSettings) -> Void)?
    @ObservationIgnored var onSkipSpokenReadout: (() -> Void)?
    @ObservationIgnored var onToggleSpokenReadoutMuted: (() -> Void)?
    @ObservationIgnored var onSetSpokenReadoutMuted: ((Bool) -> Void)?
    @ObservationIgnored var onPlayParcelAudio: (() -> Void)?
    @ObservationIgnored var onPauseParcelAudio: (() -> Void)?
    @ObservationIgnored var onRecoverParcelAudio: (() -> Void)?
    @ObservationIgnored var onStopParcelAudio: (() -> Void)?
    @ObservationIgnored var onReconnectVoice: (() -> Void)?
    @ObservationIgnored var onSetLiveCaptionsEnabled: ((Bool) -> Void)?
    @ObservationIgnored var onClearLiveCaptionsTranscript: (() -> Void)?
    @ObservationIgnored var onPreviewSoundLocally: ((UUID) -> Void)?
    @ObservationIgnored var onStopLocalSoundPreview: (() -> Void)?
    @ObservationIgnored var onStopActiveSound: ((Int?, UUID) -> Void)?
    @ObservationIgnored var onClearSoundExplorerHistory: (() -> Void)?

    init(recordingConsentGateway: any RecordingConsentGateway = PendingBaseRecordingConsentGateway()) {
        self.recordingConsentGateway = recordingConsentGateway
    }

    // MARK: - Session Binding

    func bindSession(gridKey: String, name: String) {
        hasActiveSession = true
        voiceProcessingAccount = (gridKey: gridKey, name: name)
        loadVoiceProcessingSettings()
        recordingConsentAccount = (gridKey: gridKey, name: name)
        loadRecordingConsent()
        loadLoginDestinationPrivacy()
    }

    // MARK: - Reactive Flow Intake (StateFlow + replay=0 SharedFlow)

    func applyVoiceAvailability(_ availability: VoiceAvailability) {
        voiceAvailability = availability
    }

    func updateVoiceSessionState(_ state: VoiceSessionStateValue, failure: String? = nil) {
        voiceSessionState = state
        if let failure {
            voiceFailureMessage = failure
            voiceStatusMessage = failure
        } else if state != .failed {
            voiceFailureMessage = nil
        }
        switch state {
        case .idle:
            voiceCallState = .idle
        case .connecting:
            voiceCallState = .connecting
        case .connected:
            voiceCallState = .connected
        case .closing:
            voiceCallState = .closing
        case .closed:
            voiceCallState = .closed
        case .failed:
            voiceCallState = .failed(voiceFailureMessage ?? "Voice connection failed")
        }
    }

    func applyVoiceCallState(_ state: VoiceCallState) {
        voiceCallState = state
    }

    func applyVoiceFailure(_ message: String?) {
        voiceFailureMessage = message
        if let message, !message.isEmpty {
            voiceStatusMessage = message
        }
    }

    func applyVoiceMicrophoneMuted(_ muted: Bool) {
        microphoneMuted = muted
    }

    func applyVoiceMicrophonePermissionDenied(_ denied: Bool) {
        voiceMicrophonePermissionDenied = denied
    }

    func applyVoiceListenOnly(_ listenOnly: Bool) {
        voiceListenOnly = listenOnly
    }

    func applyVoiceAudioInterrupted(_ interrupted: Bool) {
        voiceAudioInterrupted = interrupted
    }

    func applyPushToTalkActive(_ active: Bool) {
        isPushToTalkActive = active
    }

    func applyVoiceActiveSpec(_ spec: VoiceParityPolicy.Spec?) {
        voiceActiveSpec = spec
    }

    func applyVoiceChannelLabel(_ label: String) {
        voiceChannelLabel = label
    }

    func applyVoiceStatusMessage(_ message: String?) {
        voiceStatusMessage = message
    }

    func joinLocalVoice() {
        joinSpatialVoice(parcelLocalId: nil, isIceRetry: false)
    }

    func joinSpatialVoice(parcelLocalId: Int? = nil, isIceRetry: Bool = false) {
        guard hasActiveSession else {
            voiceStatusMessage = "Connect to a region before joining voice."
            return
        }
        if let handler = onJoinSpatialVoice {
            handler(parcelLocalId, isIceRetry)
        } else {
            updateVoiceSessionState(.connecting)
        }
    }

    func joinGroupVoice(groupId: String, groupName: String, isIceRetry: Bool = false) {
        guard hasActiveSession else {
            voiceStatusMessage = "Connect to a region before joining voice."
            return
        }
        onJoinGroupVoice?(groupId, groupName, isIceRetry)
    }

    func callResident(agentId: String, residentName: String) {
        guard hasActiveSession else {
            voiceStatusMessage = "Connect to a region before calling a resident."
            return
        }
        let trimmedId = agentId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            voiceStatusMessage = "Invalid resident for voice call."
            return
        }
        let trimmedName = residentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmedName.isEmpty ? "Resident" : trimmedName
        if let handler = onCallResident {
            handler(trimmedId, label)
        } else {
            voiceChannelLabel = label
            voiceStatusMessage = "Calling \(label)…"
            updateVoiceSessionState(.connecting)
        }
    }

    func callResident(agentId: UUID, residentName: String) {
        callResident(agentId: agentId.uuidString.lowercased(), residentName: residentName)
    }

    func leaveVoice(userInitiated: Bool = true, isDisconnect: Bool = false) {
        if let handler = onLeaveVoice {
            handler(userInitiated, isDisconnect)
            return
        }
        isPushToTalkActive = false
        voiceListenOnly = false
        voiceActiveSpec = nil
        voiceChannelLabel = "Not connected"
        voiceFailureMessage = nil
        voiceCaptionState.active = false
        voiceCaptionState.activeSpeakerName = nil
        voiceCaptionState.segments = []
        voiceCaptionState.partialSegment = nil
        voiceCaptionState.error = nil
        if userInitiated {
            voiceStatusMessage = "Left voice channel."
        }
        guard hasActiveSession else {
            updateVoiceSessionState(.idle)
            voiceParticipants = []
            return
        }
        updateVoiceSessionState(.closing)
    }

    func setVoiceMicrophoneMuted(_ muted: Bool) {
        setMicrophoneMuted(muted)
    }

    func toggleVoiceMicrophoneMute() {
        toggleMicrophoneMute()
    }

    func setMicrophoneMuted(_ muted: Bool) {
        if let handler = onSetMicrophoneMuted {
            handler(muted)
            return
        }
        guard !voiceListenOnly else {
            microphoneMuted = true
            isPushToTalkActive = false
            return
        }
        microphoneMuted = muted
        isPushToTalkActive = false
    }

    func toggleMicrophoneMute() {
        if let handler = onToggleMicrophoneMute {
            handler()
            return
        }
        setMicrophoneMuted(!microphoneMuted)
    }

    func setPushToTalk(_ active: Bool) {
        if let handler = onSetPushToTalk {
            handler(active)
            return
        }
        guard !voiceListenOnly && !selfModeratorMuted else {
            isPushToTalkActive = false
            microphoneMuted = true
            return
        }
        isPushToTalkActive = active
        microphoneMuted = !active
    }

    func applySoundRadarBlips(_ blips: [SoundRadarBlip]) {
        if blips != soundRadarBlips {
            soundRadarBlips = blips
        }
    }

    func applySoundExplorerEntries(_ entries: [SoundExplorerEntry]) {
        if entries != soundExplorerEntries {
            soundExplorerEntries = entries
        }
    }

    func previewSoundLocally(_ soundId: UUID) {
        previewingSoundId = soundId
        onPreviewSoundLocally?(soundId)
    }

    func stopLocalSoundPreview() {
        previewingSoundId = nil
        onStopLocalSoundPreview?()
    }

    func stopActiveSound(channelId: Int?, soundId: UUID) {
        if previewingSoundId == soundId {
            previewingSoundId = nil
        }
        onStopActiveSound?(channelId, soundId)
    }

    func clearSoundExplorerHistory() {
        soundExplorerEntries = []
        onClearSoundExplorerHistory?()
    }

    func applyVoiceParticipants(_ participants: [VoiceParticipantRow]) {
        voiceParticipants = participants.sorted { $0.displayName < $1.displayName }
    }

    func applyVoiceCaptionState(_ state: VoiceCaptionState) {
        voiceCaptionState = state
    }

    func setLiveCaptionsEnabled(_ enabled: Bool) {
        if let handler = onSetLiveCaptionsEnabled {
            handler(enabled)
            return
        }
        voiceCaptionState.enabled = enabled
        if !enabled {
            voiceCaptionState.active = false
            voiceCaptionState.partialSegment = nil
            voiceCaptionState.error = nil
        }
    }

    func clearLiveCaptionsTranscript() {
        if let handler = onClearLiveCaptionsTranscript {
            handler()
            return
        }
        voiceCaptionState.segments = []
        voiceCaptionState.partialSegment = nil
    }

    /// Feed point for `VoiceEvent.SelfModeratorMuted` (`VoiceController.events`,
    /// `replay = 0`). Subscribed before `session.connect` so moderator mute
    /// banners display immediately without missed emissions.
    func noteSelfModeratorMuted(_ muted: Bool) {
        selfModeratorMuted = muted
        selfModeratorMutedNotice = SelfModeratorMuteBanner.line(muted: muted)
        if muted {
            microphoneMuted = true
            isPushToTalkActive = false
        }
        onSelfModeratorMuted?(muted)
    }

    func dismissSelfModeratorMuteNotice() {
        selfModeratorMutedNotice = nil
    }

    // MARK: - Moderation Actions

    func refreshModerationContext() {
        guard hasActiveSession else {
            isVoiceModerator = false
            return
        }
        isVoiceModerator = onRefreshModerationContext?() ?? false
    }

    func trustRankLabel(for agentId: String) -> String {
        guard hasActiveSession else { return TrustRankValue.visitor.label }
        return onTrustRankLabel?(agentId) ?? TrustRankValue.visitor.label
    }

    func moderateMute(agentId: String, displayName: String) {
        guard hasActiveSession, let handler = onModerateMute else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        handler(agentId) { [weak self] success in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voiceModerationStatus = success
                    ? VoiceModerationStatus.success(operand: .mute, displayName: displayName)
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
            }
        }
    }

    func moderateUnmute(agentId: String, displayName: String) {
        guard hasActiveSession, let handler = onModerateUnmute else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        handler(agentId) { [weak self] success in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voiceModerationStatus = success
                    ? VoiceModerationStatus.success(operand: .unmute, displayName: displayName)
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
            }
        }
    }

    func moderateMuteAll() {
        guard hasActiveSession, let handler = onModerateMuteAll else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        handler { [weak self] success in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voiceModerationStatus = success
                    ? VoiceModerationStatus.success(operand: .muteAll, displayName: "")
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
            }
        }
    }

    func moderateUnmuteAll() {
        guard hasActiveSession, let handler = onModerateUnmuteAll else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        handler { [weak self] success in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voiceModerationStatus = success
                    ? VoiceModerationStatus.success(operand: .unmuteAll, displayName: "")
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
            }
        }
    }

    func setPeerMuted(agentId: String, muted: Bool) {
        guard hasActiveSession else { return }
        onSetPeerMuted?(agentId, muted)
    }

    /// Returns the stored per-speaker gain override (0.0...2.0, default 1.0).
    func peerGain(for agentId: String) -> Float {
        voicePeerGains[agentId] ?? VoiceSpeakerGain.defaultGain
    }

    /// Adjusts one speaker's volume via the server-side mixer `"ug"` gain map
    /// without muting other residents.
    func setPeerGain(agentId: String, gain: Float) {
        let clamped = VoiceSpeakerGain.clamp(gain)
        voicePeerGains[agentId] = clamped
        guard hasActiveSession else { return }
        onSetPeerGain?(agentId, clamped)
    }

    // MARK: - Master Audio Settings (SoundSettingsView)

    func updateSoundAudioSettings(_ next: SoundAudioSettings) {
        let clamped = next.clamped()
        soundAudioSettings = clamped
        SoundAudioSettingsStore.save(clamped)
        onApplySoundAudioSettings?(clamped)
    }

    /// Replaces and persists the keyword-alert
    /// configuration (session 1511), mirroring
    /// `updateSoundAudioSettings` above.
    func updateKeywordAlertConfig(
        _ next: KeywordAlertConfig
    ) {
        keywordAlertConfig = next
        KeywordAlertSettingsStore.save(next)
    }

    func setMainMuted(_ muted: Bool) {
        var next = soundAudioSettings
        next.mainMuted = muted
        updateSoundAudioSettings(next)
    }

    func setMainVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.mainVolume = volume
        updateSoundAudioSettings(next)
    }

    func setVoiceVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.voiceVolume = volume
        updateSoundAudioSettings(next)
    }

    func setParcelStreamVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.parcelStreamVolume = volume
        updateSoundAudioSettings(next)
    }

    func setSfxVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.sfxVolume = volume
        updateSoundAudioSettings(next)
    }

    func setAmbientVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.ambientVolume = volume
        updateSoundAudioSettings(next)
    }

    func setUiVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.uiVolume = volume
        updateSoundAudioSettings(next)
    }

    func setHeadTrackedSpatialAudioEnabled(_ enabled: Bool) {
        setHeadTrackedSpatialAudio(enabled)
    }

    /// Updates derived six-gate spatial audio status, route chip
    /// (`5.1 SPATIALIZER` vs `STEREO FALLBACK`), summary copy, and polite
    /// atomic VoiceOver announcement (deduped when unchanged).
    func applySpatialAudioStatus(
        _ status: HeadTrackedSpatialAudioPolicy.Status,
        announcement: HeadTrackedSpatialAudioPolicy.Announcement? = nil
    ) {
        let previous = spatialAudioStatus
        spatialAudioStatus = status
        spatialAudioRouteChip = HeadTrackedSpatialAudioPolicy.routeChip(for: status)
        spatialAudioSummary = HeadTrackedSpatialAudioPolicy.summary(for: status)
        if let announcement {
            lastSpatialAudioAnnouncement = announcement
        } else if let computed = HeadTrackedSpatialAudioPolicy.announcement(
            for: status,
            previous: previous
        ) {
            lastSpatialAudioAnnouncement = computed
        }
    }

    func setParcelStreamEnabled(_ enabled: Bool) {
        var next = soundAudioSettings
        next.parcelStreamEnabled = enabled
        updateSoundAudioSettings(next)
    }

    func setEarsAtCamera(_ enabled: Bool) {
        var next = soundAudioSettings
        next.earsAtCamera = enabled
        updateSoundAudioSettings(next)
    }

    func setUiSoundsOn(_ enabled: Bool) {
        var next = soundAudioSettings
        next.uiSoundsOn = enabled
        updateSoundAudioSettings(next)
    }

    func setUiInteractionSoundsOn(_ enabled: Bool) {
        var next = soundAudioSettings
        next.uiInteractionSoundsOn = enabled
        updateSoundAudioSettings(next)
    }

    func setGestureVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.gestureVolume = volume
        updateSoundAudioSettings(next)
    }

    func setEffectsVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.effectsVolume = volume
        updateSoundAudioSettings(next)
    }

    func setSpokenReadoutEnabled(_ enabled: Bool) {
        var next = soundAudioSettings
        next.spokenReadoutEnabled = enabled
        updateSoundAudioSettings(next)
    }

    func setSpokenReadoutVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.spokenReadoutVolume = volume
        updateSoundAudioSettings(next)
    }

    func setSpokenReadoutRate(_ rate: Float) {
        var next = soundAudioSettings
        next.spokenReadoutRate = rate
        updateSoundAudioSettings(next)
    }

    func setSpokenReadoutHeadsetOnly(_ headsetOnly: Bool) {
        var next = soundAudioSettings
        next.spokenReadoutHeadsetOnly = headsetOnly
        updateSoundAudioSettings(next)
    }

    func setSpokenReadoutChannelEnabled(
        _ channel: SpokenReadoutChannel,
        enabled: Bool
    ) {
        let next = soundAudioSettings.withSpokenReadoutChannelEnabled(
            channel,
            enabled: enabled
        )
        updateSoundAudioSettings(next)
    }

    func applySpokenReadoutState(_ state: SpokenReadoutState) {
        spokenReadoutState = state
    }

    func skipSpokenReadout() {
        onSkipSpokenReadout?()
    }

    func toggleSpokenReadoutMuted() {
        onToggleSpokenReadoutMuted?()
    }

    func setSpokenReadoutMuted(_ muted: Bool) {
        onSetSpokenReadoutMuted?(muted)
    }

    func setHeadTrackedSpatialAudio(_ enabled: Bool) {
        var next = soundAudioSettings
        next.headTrackedSpatialAudio = enabled
        updateSoundAudioSettings(next)
        var nextStatus = spatialAudioStatus
        nextStatus.userPreferenceEnabled = enabled
        applySpatialAudioStatus(nextStatus)
    }

    // MARK: - Parcel Audio Playback

    func applyParcelAudioState(_ next: ParcelAudioState) {
        parcelAudioState = next
    }

    func playParcelAudio() {
        onPlayParcelAudio?()
    }

    func pauseParcelAudio() {
        onPauseParcelAudio?()
    }

    func recoverParcelAudio() {
        onRecoverParcelAudio?()
    }

    func stopParcelAudio() {
        onStopParcelAudio?()
    }

    // MARK: - Voice Processing Settings (U-62)

    func applyVoiceProcessingSettings() {
        guard hasActiveSession else { return }
        onApplyCoreVoiceProcessing?(voiceProcessingSettings)
    }

    func loadVoiceProcessingSettings() {
        guard let account = voiceProcessingAccount else { return }
        let text = VoiceProcessingSettingsStore.load(gridKey: account.gridKey, name: account.name)
        voiceProcessingSettings = VoiceProcessingSettingsValue.parse(text ?? "")
        guard hasActiveSession else { return }
        onLoadCoreVoiceProcessing?(text)
        applyVoiceProcessingSettings()
    }

    func updateVoiceProcessingSettings(_ settings: VoiceProcessingSettingsValue) {
        let clamped = settings.clamped()
        voiceProcessingSettings = clamped
        if let account = voiceProcessingAccount {
            VoiceProcessingSettingsStore.save(clamped.serialize(), gridKey: account.gridKey, name: account.name)
        }
        applyVoiceProcessingSettings()
    }

    func setEchoCancellation(_ enabled: Bool) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: enabled,
            automaticGainControl: voiceProcessingSettings.automaticGainControl,
            noiseSuppressionLevel: voiceProcessingSettings.noiseSuppressionLevel
        ))
    }

    func setAutomaticGainControl(_ enabled: Bool) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: voiceProcessingSettings.echoCancellation,
            automaticGainControl: enabled,
            noiseSuppressionLevel: voiceProcessingSettings.noiseSuppressionLevel
        ))
    }

    func setNoiseSuppressionLevel(_ level: Int) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: voiceProcessingSettings.echoCancellation,
            automaticGainControl: voiceProcessingSettings.automaticGainControl,
            noiseSuppressionLevel: level
        ))
    }

    // MARK: - Recording Consent (U-67)

    func loadRecordingConsent() {
        guard let account = recordingConsentAccount else { return }
        recordingConsent = RecordingConsentStore.load(
            gridKey: account.gridKey, name: account.name
        ) ?? RecordingConsent.defaultConsent
        recordingConsentPush = pushRecordingConsent()
    }

    func setRecordingConsentOptOut(_ isOn: Bool) {
        let consent = RecordingConsent.consent(forOptOutToggle: isOn)
        recordingConsent = consent
        if let account = recordingConsentAccount {
            RecordingConsentStore.save(consent, gridKey: account.gridKey, name: account.name)
        }
        recordingConsentPush = pushRecordingConsent()
    }

    func pushRecordingConsent() -> RecordingConsentPushResult {
        recordingConsentGateway.pushRecordingConsent(recordingConsent, hasSession: hasActiveSession)
    }

    func refreshNearbyRecordingConsent() {
        nearbyRecordingConsent = recordingConsentGateway.nearbyRecordingConsent(hasSession: hasActiveSession)
    }

    // MARK: - Login Destination Privacy

    func loadLoginDestinationPrivacy() {
        guard let account = recordingConsentAccount else {
            showLoginDestinationsAtLogin = LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin
            hasLoginDestinationHistory = false
            return
        }
        let snapshot = LoginDestinationStore.menuSnapshot(
            gridKey: account.gridKey,
            name: account.name,
            defaults: loginDestinationDefaults
        )
        showLoginDestinationsAtLogin = snapshot.showPersonalDestinations
        hasLoginDestinationHistory = snapshot.hasStoredPersonalHistory
    }

    func setShowLoginDestinationsAtLogin(_ enabled: Bool) {
        showLoginDestinationsAtLogin = enabled
        if let account = recordingConsentAccount {
            LoginDestinationStore.setShowDestinationsAtLogin(
                enabled,
                gridKey: account.gridKey,
                name: account.name,
                defaults: loginDestinationDefaults
            )
        }
    }

    func clearLoginDestinationHistory() {
        guard let account = recordingConsentAccount else { return }
        LoginDestinationStore.clear(
            gridKey: account.gridKey,
            name: account.name,
            defaults: loginDestinationDefaults
        )
        hasLoginDestinationHistory = false
        loginDestinationsClearedNotice = "Cleared saved favorites and recent regions for this account."
    }

    // MARK: - Incoming Voice Call Lifecycle (Wave 2)

    func applySupportsIncomingVoiceCallSignaling(_ supported: Bool) {
        supportsIncomingVoiceCallSignaling = supported
    }

    func applyIceRestartInFlight(_ inFlight: Bool) {
        isIceRestartInFlight = inFlight
    }

    func applyVoiceScenePhase(_ phase: IceRestartReconnectPolicy.ScenePhase) {
        voiceScenePhase = phase
    }

    func reconnectVoice() {
        onReconnectVoice?()
    }

    /// Synchronizes `ringingIncomingCall` with `VoiceCallKitCoordinator` when
    /// CallKit, notification actions, or the 45 s timeout resolve an invite.
    func syncRingingIncomingCall(_ call: IncomingVoiceCall482?) {
        ringingIncomingCall = call
        if call == nil {
            _ = incomingCallLifecycle.clear()
        } else if incomingCallLifecycle.ringing?.callId != call?.callId, let call {
            _ = incomingCallLifecycle.onInvite(call)
        }
    }

    /// UI entry point for accepting the ringing call banner. Delegates through
    /// `SessionBridge` / `VoiceCallKitCoordinator` when wired so async
    /// `ChatSessionRequest` credential resolution preserves the 45 s deadline.
    func requestAcceptIncomingVoiceCall(callId: String? = nil) {
        if let handler = onAcceptIncomingVoiceCall {
            handler(callId)
        } else {
            _ = acceptIncomingVoiceCall(callId: callId)
        }
    }

    /// UI entry point for declining the ringing call banner. Delegates through
    /// `SessionBridge` / `VoiceCallKitCoordinator` so the decline verb is sent.
    func requestRejectIncomingVoiceCall(callId: String? = nil) {
        if let handler = onRejectIncomingVoiceCall {
            handler(callId)
        } else {
            _ = rejectIncomingVoiceCall(callId: callId)
        }
    }

    @discardableResult
    func receiveIncomingVoiceCall(_ call: IncomingVoiceCall482) -> [IncomingVoiceCallEvent482] {
        let events = incomingCallLifecycle.onInvite(call)
        ringingIncomingCall = incomingCallLifecycle.ringing
        return events
    }

    @discardableResult
    func tickIncomingVoiceCall(nowMonotonic: Double) -> [IncomingVoiceCallEvent482] {
        let events = incomingCallLifecycle.tick(nowMonotonic: nowMonotonic)
        ringingIncomingCall = incomingCallLifecycle.ringing
        return events
    }

    func applyRingingIncomingCall(_ call: IncomingVoiceCall482?) {
        ringingIncomingCall = call
    }

    func clearRingingIncomingCall(matching callId: String? = nil) {
        if let callId, ringingIncomingCall?.callId != callId {
            return
        }
        ringingIncomingCall = nil
    }

    @discardableResult
    func acceptIncomingVoiceCall(callId: String? = nil) -> [IncomingVoiceCallEvent482] {
        guard supportsIncomingVoiceCallSignaling else {
            voiceStatusMessage = "Incoming voice call signaling is not yet available in linkpoint-base."
            return []
        }
        if let handler = onAcceptIncomingVoiceCall {
            handler(callId ?? ringingIncomingCall?.callId)
            return []
        }
        let events = incomingCallLifecycle.accept(callId: callId)
        ringingIncomingCall = incomingCallLifecycle.ringing
        for event in events {
            if case .accepted(_, _, _, let label) = event {
                incomingCallLifecycle.onJoinSucceeded(label: label, isSpatial: false)
                activeVoiceCallLabel = incomingCallLifecycle.activeCallLabel
                refreshActiveCallPersistencePlan()
            }
        }
        return events
    }

    @discardableResult
    func rejectIncomingVoiceCall(callId: String? = nil) -> [IncomingVoiceCallEvent482] {
        if let handler = onRejectIncomingVoiceCall {
            let targetId = callId ?? ringingIncomingCall?.callId
            clearRingingIncomingCall(matching: targetId)
            handler(targetId)
            return []
        }
        let events = incomingCallLifecycle.reject(callId: callId)
        ringingIncomingCall = incomingCallLifecycle.ringing
        return events
    }

    func refreshActiveCallPersistencePlan() {
        guard voiceConnecting || voiceConnected else {
            activeCallPersistencePlan = nil
            return
        }
        let label = activeVoiceCallLabel ?? (voiceChannelLabel.isEmpty ? "Spatial Voice" : voiceChannelLabel)
        activeCallPersistencePlan = ActiveVoiceCallPersistencePlan482(
            label: label,
            connecting: voiceConnecting,
            microphoneMuted: microphoneMuted,
            listenOnlyRequested: voiceListenOnly,
            microphonePermissionGranted: !voiceMicrophonePermissionDenied
        )
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        supportsIncomingVoiceCallSignaling = false
        isIceRestartInFlight = false
        _ = incomingCallLifecycle.clear()
        ringingIncomingCall = nil
        activeVoiceCallLabel = nil
        activeCallPersistencePlan = nil
        voiceAvailability = .unknown
        updateVoiceSessionState(.idle)
        microphoneMuted = VoiceParityPolicy.initialMicrophoneMuted
        voiceFailureMessage = nil
        isPushToTalkActive = false
        voiceListenOnly = false
        voiceAudioInterrupted = false
        voiceMicrophonePermissionDenied = false
        voiceActiveSpec = nil
        voiceChannelLabel = "Not connected"
        voiceStatusMessage = nil
        voicePeerGains = [:]
        voiceProcessingAccount = nil
        isVoiceModerator = false
        voiceParticipants = []
        selfModeratorMuted = false
        selfModeratorMutedNotice = nil
        voiceModerationStatus = nil
        recordingConsentAccount = nil
        recordingConsent = RecordingConsent.defaultConsent
        nearbyRecordingConsent = []
        recordingConsentPush = .noSession
        showLoginDestinationsAtLogin = LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin
        hasLoginDestinationHistory = false
        loginDestinationsClearedNotice = nil
        parcelAudioState = .idle
    }
}
