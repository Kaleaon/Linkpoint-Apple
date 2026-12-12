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
    private(set) var voiceMicrophoneMuted: Bool = false
    private(set) var voiceListenOnly: Bool = false
    private(set) var voiceAudioInterrupted: Bool = false
    private(set) var isVoiceModerator: Bool = false
    private(set) var voiceParticipants: [VoiceParticipantRow] = []
    private(set) var voiceProcessingSettings: VoiceProcessingSettingsValue = .default
    private(set) var selfModeratorMuted: Bool = false
    private(set) var selfModeratorMutedNotice: String?
    private(set) var voiceModerationStatus: String?

    // MARK: - Recording Consent (U-67) via Typed Capability Gateway

    @ObservationIgnored let recordingConsentGateway: any RecordingConsentGateway
    private(set) var recordingConsent: Bool = RecordingConsent.defaultConsent
    private(set) var nearbyRecordingConsent: [NearbyAvatarConsent] = []
    private(set) var recordingConsentPush: RecordingConsentPushResult = .noSession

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
    @ObservationIgnored var onLoadCoreVoiceProcessing: ((String?) -> Void)?
    @ObservationIgnored var onApplyCoreVoiceProcessing: ((VoiceProcessingSettingsValue) -> Void)?
    @ObservationIgnored var onJoinLocalVoice: (() -> Void)?
    @ObservationIgnored var onLeaveVoice: (() -> Void)?
    @ObservationIgnored var onSetVoiceMicrophoneMuted: ((Bool) -> Void)?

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
    }

    // MARK: - Reactive Flow Intake (StateFlow + replay=0 SharedFlow)

    func applyVoiceAvailability(_ availability: VoiceAvailability) {
        voiceAvailability = availability
    }

    func applyVoiceCallState(_ state: VoiceCallState) {
        voiceCallState = state
    }

    func applyVoiceMicrophoneMuted(_ muted: Bool) {
        voiceMicrophoneMuted = muted
    }

    func applyVoiceListenOnly(_ listenOnly: Bool) {
        voiceListenOnly = listenOnly
    }

    func applyVoiceAudioInterrupted(_ interrupted: Bool) {
        voiceAudioInterrupted = interrupted
    }

    func joinLocalVoice() {
        guard hasActiveSession else { return }
        voiceCallState = .connecting
        onJoinLocalVoice?()
    }

    func leaveVoice() {
        guard hasActiveSession else {
            voiceCallState = .idle
            voiceListenOnly = false
            return
        }
        voiceCallState = .closing
        onLeaveVoice?()
    }

    func setVoiceMicrophoneMuted(_ muted: Bool) {
        guard !voiceListenOnly else {
            voiceMicrophoneMuted = true
            return
        }
        voiceMicrophoneMuted = muted
        onSetVoiceMicrophoneMuted?(muted)
    }

    func toggleVoiceMicrophoneMute() {
        setVoiceMicrophoneMuted(!voiceMicrophoneMuted)
    }

    func applyVoiceParticipants(_ participants: [VoiceParticipantRow]) {
        voiceParticipants = participants.sorted { $0.displayName < $1.displayName }
    }

    /// Feed point for `VoiceEvent.SelfModeratorMuted` (`VoiceController.events`,
    /// `replay = 0`). Subscribed before `session.connect` so moderator mute
    /// banners display immediately without missed emissions.
    func noteSelfModeratorMuted(_ muted: Bool) {
        selfModeratorMuted = muted
        selfModeratorMutedNotice = SelfModeratorMuteBanner.line(muted: muted)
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

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        voiceAvailability = .unknown
        voiceCallState = .idle
        voiceMicrophoneMuted = false
        voiceListenOnly = false
        voiceAudioInterrupted = false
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
    }
}
