// Linkpoint for iOS/macOS/visionOS — native AVSpeechSynthesizer spoken readout
// coordinator with AVAudioSession ducking, NaturalLanguage locale routing,
// headset-only gating, Privacy Shield & RLVa enforcement, and MediaPlayer
// lock-screen Skip/Mute controls.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation`, `NaturalLanguage`, and `MediaPlayer`.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation
#if canImport(MediaPlayer)
    import MediaPlayer
#endif
#if canImport(NaturalLanguage)
    import NaturalLanguage
#endif
#if os(iOS) && canImport(UIKit)
    import UIKit
#endif

@MainActor
final class SpokenReadoutCoordinator: NSObject {
    private let audioSessionCoordinator: AvAudioSessionCoordinator
    private let settingsProvider: () -> SoundAudioSettings
    private let isVoiceOrRingingActive: () -> Bool
    private let isDoNotDisturb: () -> Bool
    private let mutedIdsProvider: () -> Set<UUID>
    private let isPrivacyShieldActive: () -> Bool
    private let canShowNames: () -> Bool
    private let canShowLocation: () -> Bool
    private let appLocaleProvider: () -> Locale
    private let isParcelAudioOwningNowPlaying: () -> Bool
    private let onStateChanged: (SpokenReadoutState) -> Void

    private var queue = SpokenReadoutQueue(
        maxQueueDepth: SpokenReadoutPolicy.defaultMaxQueueDepth,
        coalesceWindowMs: SpokenReadoutPolicy.defaultCoalesceWindowMs,
        staleLowPriorityAgeMs: SpokenReadoutPolicy.defaultStaleLowPriorityAgeMs,
        maxUtteranceChars: SpokenReadoutPolicy.defaultMaxUtteranceChars
    )
    private var engineStatus: SpokenReadoutEngineStatus = .uninitialized
    private var focusHeld = false
    private var activeUtteranceId: String?
    private var ownsRemoteControls = false

    #if canImport(AVFoundation)
        private var synthesizer: AVSpeechSynthesizer?
        private var utteranceIdByObjectId: [ObjectIdentifier: String] = [:]
    #endif

    #if canImport(MediaPlayer)
        private var remoteNextTrackTarget: Any?
        private var remotePauseTarget: Any?
        private var remoteTogglePlayPauseTarget: Any?
    #endif

    init(
        audioSessionCoordinator: AvAudioSessionCoordinator,
        settingsProvider: @escaping () -> SoundAudioSettings,
        isVoiceOrRingingActive: @escaping () -> Bool,
        isDoNotDisturb: @escaping () -> Bool,
        mutedIdsProvider: @escaping () -> Set<UUID>,
        isPrivacyShieldActive: @escaping () -> Bool,
        canShowNames: @escaping () -> Bool,
        canShowLocation: @escaping () -> Bool,
        appLocaleProvider: @escaping () -> Locale,
        isParcelAudioOwningNowPlaying: @escaping () -> Bool,
        onStateChanged: @escaping (SpokenReadoutState) -> Void
    ) {
        self.audioSessionCoordinator = audioSessionCoordinator
        self.settingsProvider = settingsProvider
        self.isVoiceOrRingingActive = isVoiceOrRingingActive
        self.isDoNotDisturb = isDoNotDisturb
        self.mutedIdsProvider = mutedIdsProvider
        self.isPrivacyShieldActive = isPrivacyShieldActive
        self.canShowNames = canShowNames
        self.canShowLocation = canShowLocation
        self.appLocaleProvider = appLocaleProvider
        self.isParcelAudioOwningNowPlaying = isParcelAudioOwningNowPlaying
        self.onStateChanged = onStateChanged
        super.init()

        audioSessionCoordinator.onSpokenAudioPreempted = { [weak self] in
            self?.handleFocusPreempted()
        }
        audioSessionCoordinator.onSpokenReadoutRouteChanged = { [weak self] headphonesConnected in
            self?.handleAudioRouteChanged(headphonesConnected: headphonesConnected)
        }
        publishState()
    }

    deinit {
        #if canImport(AVFoundation)
            synthesizer?.delegate = nil
            synthesizer?.stopSpeaking(at: .immediate)
        #endif
    }

    // MARK: - Lifecycle & Settings

    func onSettingsChanged(_ settings: SoundAudioSettings) {
        queue.pruneStaleLowPriority(nowMs: currentTimeMs())
        if !settings.spokenReadoutEnabled {
            stopAndClear(abandonFocus: true)
            return
        }
        ensureSynthesizerReady()
        if settings.spokenReadoutHeadsetOnly && !isHeadsetConnected {
            stopActiveAndAbandonFocus(clearQueue: false)
        } else {
            drainNextIfReady()
        }
    }

    func onParcelNowPlayingOwnershipChanged(parcelOwnsNowPlaying: Bool) {
        if parcelOwnsNowPlaying {
            unregisterRemoteControlsAndNowPlaying()
        } else if queue.activeUtterance != nil {
            registerRemoteControlsAndNowPlayingIfAllowed()
        }
    }

    func onVoiceOrCallBecameActive() {
        stopActiveAndAbandonFocus(clearQueue: false)
    }

    func onDictationStateChanged(listening: Bool) {
        let shouldStop = queue.setDictationListening(listening)
        if shouldStop {
            stopSynthesizerImmediate()
            releaseFocusIfHeld()
            unregisterRemoteControlsAndNowPlaying()
        }
        publishState()
        if !listening {
            drainNextIfReady()
        }
    }

    // MARK: - Public Event Ingestion

    func enqueueChatMessage(
        channel: SpokenReadoutChannel,
        priority: SpokenReadoutPriority,
        text: String,
        senderId: UUID?,
        senderName: String?,
        messageId: Int64?,
        conversationId: String?,
        isKeywordAlert: Bool = false,
        explicitLocaleTag: String? = nil
    ) {
        let item = SpokenReadoutItem(
            channel: channel,
            priority: priority,
            rawText: text,
            senderId: senderId,
            senderName: senderName,
            messageId: messageId,
            conversationId: conversationId,
            isKeywordAlert: isKeywordAlert,
            respectDoNotDisturb: true,
            enqueuedAtMs: currentTimeMs(),
            explicitLocaleTag: explicitLocaleTag
        )
        enqueue(item)
    }

    func enqueueRadarAlert(_ event: RadarAlertEvent) {
        let formatted = SpokenReadoutPolicy.formatRadarAlert(
            event: event,
            canShowNames: canShowNames(),
            canShowLocation: canShowLocation()
        )
        let item = SpokenReadoutItem(
            channel: .radarAlerts,
            priority: .normal,
            rawText: formatted,
            senderId: UUID(uuidString: event.residentId),
            senderName: nil,
            respectDoNotDisturb: true,
            enqueuedAtMs: currentTimeMs()
        )
        enqueue(item)
    }

    func enqueueScriptDialog(_ dialog: ScriptDialog) {
        let formatted = SpokenReadoutPolicy.formatScriptDialog(
            objectName: dialog.objectName,
            message: dialog.message,
            visibleButtons: dialog.visibleButtons,
            isTextBox: dialog.isTextBox
        )
        let item = SpokenReadoutItem(
            channel: .scriptDialogs,
            priority: .high,
            rawText: formatted,
            senderId: dialog.objectId,
            senderName: nil,
            respectDoNotDisturb: true,
            enqueuedAtMs: currentTimeMs()
        )
        enqueue(item)
    }

    // MARK: - Hands-Free Controls (UI, Notification Actions, Lock Screen)

    func skipCurrent() {
        let hadActive = queue.skipActive()
        activeUtteranceId = nil
        if hadActive {
            stopSynthesizerImmediate()
        }
        publishState()
        if !queue.items.isEmpty, !queue.isMuted, !queue.isSuppressedByDictation {
            drainNextIfReady()
        } else {
            releaseFocusIfHeld()
            unregisterRemoteControlsAndNowPlaying()
        }
    }

    @discardableResult
    func toggleMuted() -> Bool {
        let nextMuted = !queue.isMuted
        setMuted(nextMuted)
        return nextMuted
    }

    func setMuted(_ muted: Bool) {
        let shouldStop = queue.setMuted(muted)
        if muted {
            activeUtteranceId = nil
            if shouldStop {
                stopSynthesizerImmediate()
            }
            releaseFocusIfHeld()
            unregisterRemoteControlsAndNowPlaying()
        }
        publishState()
    }

    func shutdown() {
        stopAndClear(abandonFocus: true)
        #if canImport(AVFoundation)
            synthesizer?.delegate = nil
            synthesizer = nil
        #endif
        engineStatus = .uninitialized
        publishState()
    }

    // MARK: - Internal Queueing & Playback

    private func enqueue(_ item: SpokenReadoutItem) {
        let context = makeContext()
        guard context.settings.spokenReadoutEnabled else { return }
        ensureSynthesizerReady()

        let detectedTag = detectLanguageTag(for: item.rawText)
        let enqueued = queue.enqueue(
            item,
            context: context,
            detectedLocaleTag: detectedTag,
            isLanguageSupported: { [weak self] tag in
                self?.isVoiceAvailable(for: tag) ?? false
            }
        )
        if queue.lastMissingLocaleTag != nil && engineStatus == .ready {
            engineStatus = .languageMissing
        }
        publishState()
        if enqueued {
            drainNextIfReady()
        }
    }

    private func drainNextIfReady() {
        let context = makeContext()
        guard let next = queue.popNextIfReady(nowMs: currentTimeMs(), context: context) else {
            if queue.activeUtterance == nil {
                releaseFocusIfHeld()
                unregisterRemoteControlsAndNowPlaying()
            }
            publishState()
            return
        }

        if !focusHeld {
            let granted = audioSessionCoordinator.requestSpokenAudioFocus(
                owner: AudioFocusCoordinatorCore.defaultSpokenAudioOwner
            )
            guard granted else {
                _ = queue.completeActive(id: next.id)
                publishState()
                return
            }
            focusHeld = true
        }

        activeUtteranceId = next.id
        publishState()
        registerRemoteControlsAndNowPlayingIfAllowed()

        #if canImport(AVFoundation)
            ensureSynthesizerReady()
            guard let synthesizer else {
                handleUtteranceFinished(id: next.id)
                return
            }
            let utterance = AVSpeechUtterance(string: next.spokenText)
            utterance.volume = context.settings.effectiveSpokenReadoutVolume
            utterance.rate = SpokenReadoutPolicy.mapSpeechRate(
                userMultiplier: context.settings.effectiveSpokenReadoutRate,
                minimumRate: AVSpeechUtteranceMinimumSpeechRate,
                defaultRate: AVSpeechUtteranceDefaultSpeechRate,
                maximumRate: AVSpeechUtteranceMaximumSpeechRate
            )
            if let voice = resolveVoice(localeTag: next.localeTag, fallbackLocale: context.appLocale) {
                utterance.voice = voice
            }
            utteranceIdByObjectId[ObjectIdentifier(utterance)] = next.id
            synthesizer.speak(utterance)
        #else
            handleUtteranceFinished(id: next.id)
        #endif
    }

    private func handleUtteranceFinished(id: String) {
        guard queue.completeActive(id: id) else { return }
        if activeUtteranceId == id {
            activeUtteranceId = nil
        }
        publishState()
        if !queue.items.isEmpty && !queue.isMuted && !queue.isSuppressedByDictation {
            drainNextIfReady()
        } else {
            releaseFocusIfHeld()
            unregisterRemoteControlsAndNowPlaying()
        }
    }

    private func handleFocusPreempted() {
        focusHeld = false
        let hadActive = queue.interruptActive(clearQueue: false)
        activeUtteranceId = nil
        if hadActive {
            stopSynthesizerImmediate()
        }
        unregisterRemoteControlsAndNowPlaying()
        publishState()
    }

    private func handleAudioRouteChanged(headphonesConnected: Bool) {
        let settings = settingsProvider()
        if settings.spokenReadoutHeadsetOnly && !headphonesConnected {
            stopActiveAndAbandonFocus(clearQueue: false)
        }
    }

    private func stopActiveAndAbandonFocus(clearQueue: Bool) {
        let hadActive = queue.interruptActive(clearQueue: clearQueue)
        activeUtteranceId = nil
        if hadActive {
            stopSynthesizerImmediate()
        }
        releaseFocusIfHeld()
        unregisterRemoteControlsAndNowPlaying()
        publishState()
    }

    private func stopAndClear(abandonFocus: Bool) {
        let hadActive = queue.interruptActive(clearQueue: true)
        activeUtteranceId = nil
        if hadActive {
            stopSynthesizerImmediate()
        }
        if abandonFocus {
            releaseFocusIfHeld()
        }
        unregisterRemoteControlsAndNowPlaying()
        publishState()
    }

    private func releaseFocusIfHeld() {
        guard focusHeld else { return }
        focusHeld = false
        audioSessionCoordinator.abandonSpokenAudioFocus(
            owner: AudioFocusCoordinatorCore.defaultSpokenAudioOwner
        )
    }

    private func stopSynthesizerImmediate() {
        #if canImport(AVFoundation)
            utteranceIdByObjectId.removeAll()
            synthesizer?.stopSpeaking(at: .immediate)
        #endif
    }

    private func ensureSynthesizerReady() {
        #if canImport(AVFoundation)
            if synthesizer == nil {
                let instance = AVSpeechSynthesizer()
                instance.delegate = self
                synthesizer = instance
            }
            let voices = AVSpeechSynthesisVoice.speechVoices()
            if voices.isEmpty {
                engineStatus = .unavailable
            } else if engineStatus == .uninitialized || engineStatus == .initializing {
                engineStatus = .ready
            }
        #else
            engineStatus = .unavailable
        #endif
    }

    // MARK: - Voice & Language Detection

    private func detectLanguageTag(for text: String) -> String? {
        #if canImport(NaturalLanguage)
            let normalized = SpokenReadoutPolicy.normalize(text)
            guard normalized.count >= 8 else { return nil }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(normalized)
            guard let language = recognizer.dominantLanguage,
                  language != .undetermined
            else {
                return nil
            }
            return language.rawValue
        #else
            return nil
        #endif
    }

    private func isVoiceAvailable(for localeTag: String) -> Bool {
        #if canImport(AVFoundation)
            if AVSpeechSynthesisVoice(language: localeTag) != nil {
                return true
            }
            let normalized = localeTag.replacingOccurrences(of: "_", with: "-").lowercased()
            let base = normalized.split(separator: "-").first.map(String.init) ?? normalized
            return AVSpeechSynthesisVoice.speechVoices().contains { voice in
                let lang = voice.language.lowercased()
                return lang == normalized || lang.hasPrefix("\(base)-") || lang == base
            }
        #else
            return false
        #endif
    }

    #if canImport(AVFoundation)
        private func resolveVoice(localeTag: String?, fallbackLocale: Locale) -> AVSpeechSynthesisVoice? {
            if let localeTag, let direct = AVSpeechSynthesisVoice(language: localeTag) {
                return direct
            }
            if let fallback = AVSpeechSynthesisVoice(language: fallbackLocale.identifier) {
                return fallback
            }
            return AVSpeechSynthesisVoice(language: Locale.current.identifier)
                ?? AVSpeechSynthesisVoice.speechVoices().first
        }
    #endif

    // MARK: - Remote Media Controls & Lock-Screen Now Playing

    private func registerRemoteControlsAndNowPlayingIfAllowed() {
        #if canImport(MediaPlayer)
            guard !isParcelAudioOwningNowPlaying() else {
                unregisterRemoteControlsAndNowPlaying()
                return
            }
            let commandCenter = MPRemoteCommandCenter.shared()
            if remoteNextTrackTarget == nil {
                commandCenter.nextTrackCommand.isEnabled = true
                remoteNextTrackTarget = commandCenter.nextTrackCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        self.skipCurrent()
                    }
                    return .success
                }
            }
            if remotePauseTarget == nil {
                commandCenter.pauseCommand.isEnabled = true
                remotePauseTarget = commandCenter.pauseCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        self.setMuted(true)
                    }
                    return .success
                }
            }
            if remoteTogglePlayPauseTarget == nil {
                commandCenter.togglePlayPauseCommand.isEnabled = true
                remoteTogglePlayPauseTarget = commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        _ = self.toggleMuted()
                    }
                    return .success
                }
            }
            ownsRemoteControls = true
            let locale = appLocaleProvider()
            let info: [String: Any] = [
                MPMediaItemPropertyTitle: L10n.Shell.Sound.spokenReadoutNowPlayingTitle.localized(in: locale),
                MPMediaItemPropertyArtist: "Linkpoint",
                MPNowPlayingInfoPropertyPlaybackRate: queue.isMuted ? 0.0 : 1.0,
            ]
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }

    private func unregisterRemoteControlsAndNowPlaying() {
        #if canImport(MediaPlayer)
            let commandCenter = MPRemoteCommandCenter.shared()
            if let target = remoteNextTrackTarget {
                commandCenter.nextTrackCommand.removeTarget(target)
                commandCenter.nextTrackCommand.isEnabled = false
                remoteNextTrackTarget = nil
            }
            if let target = remotePauseTarget {
                commandCenter.pauseCommand.removeTarget(target)
                commandCenter.pauseCommand.isEnabled = false
                remotePauseTarget = nil
            }
            if let target = remoteTogglePlayPauseTarget {
                commandCenter.togglePlayPauseCommand.removeTarget(target)
                commandCenter.togglePlayPauseCommand.isEnabled = false
                remoteTogglePlayPauseTarget = nil
            }
            if ownsRemoteControls {
                ownsRemoteControls = false
                if !isParcelAudioOwningNowPlaying() {
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                }
            }
        #endif
    }

    // MARK: - Helpers

    private var isHeadsetConnected: Bool {
        #if os(iOS) || os(visionOS)
            return audioSessionCoordinator.currentRouteIsHeadphones
        #else
            return true
        #endif
    }

    private var isScreenCaptured: Bool {
        #if os(iOS) && canImport(UIKit)
            return UIScreen.main.isCaptured
        #else
            return false
        #endif
    }

    private func makeContext() -> SpokenReadoutContext {
        SpokenReadoutContext(
            settings: settingsProvider(),
            isDoNotDisturb: isDoNotDisturb(),
            mutedIds: mutedIdsProvider(),
            isHeadsetConnected: isHeadsetConnected,
            isVoiceOrRingingActive: isVoiceOrRingingActive(),
            isPrivacyShieldActive: isPrivacyShieldActive() || isScreenCaptured,
            canShowNames: canShowNames(),
            canShowLocation: canShowLocation(),
            appLocale: appLocaleProvider()
        )
    }

    private func currentTimeMs() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000.0).rounded())
    }

    private func publishState() {
        onStateChanged(queue.makeState(engineStatus: engineStatus))
    }
}

#if canImport(AVFoundation)
    extension SpokenReadoutCoordinator: AVSpeechSynthesizerDelegate {
        nonisolated func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didFinish utterance: AVSpeechUtterance
        ) {
            let objectId = ObjectIdentifier(utterance)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let id = self.utteranceIdByObjectId.removeValue(forKey: objectId)
                    ?? self.activeUtteranceId
                if let id {
                    self.handleUtteranceFinished(id: id)
                }
            }
        }

        nonisolated func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didCancel utterance: AVSpeechUtterance
        ) {
            let objectId = ObjectIdentifier(utterance)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let id = self.utteranceIdByObjectId.removeValue(forKey: objectId)
                if let id, self.activeUtteranceId == id {
                    self.handleUtteranceFinished(id: id)
                }
            }
        }
    }
#endif
