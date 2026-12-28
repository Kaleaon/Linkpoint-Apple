// Linkpoint for iOS — Native AVAudioEngine 44.1 kHz mono 16-bit PCM WAV sound recorder sheet.
//
// Provides:
// - On-demand microphone permission request (only when user taps Start Recording) with
//   clear denied-permission guidance and Settings deep link.
// - Clean WebRTC voice coordination: pauses/mutes active voice microphone during recording
//   and saves/restores `AVAudioSession` category, mode, and options on stop/dismiss.
// - Live RMS level meter and 30.0-second duration cap enforced by `MicPcmCaptureBuffer`.
// - Playback preview (`AVAudioPlayer`), Retake, and Use Recording emitting a validated
//   44.1 kHz mono 16-bit PCM `.wav` payload into Upload Studio.

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(AVFoundation)
    import AVFoundation
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// SwiftUI sheet for recording 44.1 kHz mono 16-bit PCM WAV clips up to 30 seconds.
struct MicSoundRecorderSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(VoiceStore.self) private var voiceStore

    let onComplete: (_ wavData: Data, _ fileName: String) -> Void

    /// Android upload_mic_* labels (s1680 catalog), in-app locale.
    private var labels: MicRecorderLabels {
        MicRecorderLabels.localized(in: locale)
    }

    @State private var isRecording: Bool = false
    @State private var isPlayingPreview: Bool = false
    @State private var permissionDenied: Bool = false
    @State private var inputLevel: Float = 0.0
    @State private var elapsedSeconds: Float = 0.0
    @State private var recordedWavData: Data?
    @State private var errorMessage: String?
    @State private var wasVoiceUnmutedBeforeRecording: Bool = false
    @StateObject private var recorder = MicWavRecorderController()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.Shell.LocalCapture.micSubtitle.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)

            if voiceStore.voiceConnected {
                // ThemedInline adoption
                // (s2121): voice-paused
                // notice, .status neutral
                // polite via adoptionPlan,
                // no bottom action;
                // incumbent .callout kept
                // explicit; banner
                // identifier kept.
                let voiceNoticePlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.LocalCapture.micVoicePausedNotice.localized(in: locale),
                    tone: voiceNoticePlan.tone,
                    announcementOverride:
                        voiceNoticePlan
                        .announcementOverride,
                    font: .callout
                )
                .accessibilityIdentifier("mic_recorder_voice_notice")
            }

            if permissionDenied {
                deniedView
            } else {
                meterCard
                controlsRow
            }

            if let errorMessage {
                // Mirror cycle 1183: ThemedInline
                // adoption, last census site in
                // file; error tone announces
                // assertively with no override,
                // incumbent .callout explicit,
                // identifier kept.
                let errorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: errorMessage,
                    tone: errorPlan.tone,
                    announcementOverride:
                        errorPlan
                        .announcementOverride,
                    font: .callout
                )
                .accessibilityIdentifier("mic_recorder_error")
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .linkpointSheetChrome(
            title: L10n.Shell.LocalCapture.micTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: {
                cleanupAndRestoreVoice()
                dismiss()
            }
        )
        .accessibilityIdentifier("mic_sound_recorder_sheet")
        .onDisappear {
            cleanupAndRestoreVoice()
        }
    }

    private var deniedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.slash.fill")
                .linkpointFont(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.LocalCapture.micPermissionDenied.key)
                .linkpointFont(.body)
                .multilineTextAlignment(.center)
            #if canImport(UIKit)
                Button(L10n.Shell.LocalCapture.openSettings.key) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("mic_recorder_open_settings_btn")
            #endif
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 14))
    }

    private var meterCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.Shell.LocalCapture.micLevelLabel.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(
                    L10n.Shell.LocalCapture.micElapsedFormat.formatted(
                        in: locale,
                        ["elapsed": String(format: "%.1f", elapsedSeconds)]
                    )
                )
                .linkpointFont(.headline)
                .monospacedDigit()
                .accessibilityIdentifier("mic_recorder_elapsed_text")
                if isRecording {
                    Text(
                        labels.countdownText(
                            remainingSeconds: Double(
                                MicRecorderShellPolicy
                                    .maximumCaptureSeconds
                                    - Double(elapsedSeconds)
                            )
                        )
                    )
                    .linkpointFont(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "mic_recorder_countdown_text"
                    )
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.scheme.outline.color.opacity(0.2))
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isRecording ? theme.scheme.error.color : theme.scheme.primary.color)
                        .frame(width: max(4, proxy.size.width * CGFloat(min(max(inputLevel, 0), 1))))
                }
            }
            .frame(height: 16)
            .accessibilityIdentifier("mic_recorder_level_meter")
        }
        .padding(16)
        .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 14))
    }

    private var controlsRow: some View {
        VStack(spacing: 12) {
            if isRecording {
                Button(L10n.Shell.LocalCapture.micStopBtn.key) {
                    stopRecording()
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.statusColor(.error))
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("mic_recorder_stop_btn")
            } else {
                Button(L10n.Shell.LocalCapture.micStartBtn.key) {
                    Task { await requestPermissionAndStartRecording() }
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("mic_recorder_start_btn")
            }

            if let wavData = recordedWavData, !isRecording {
                HStack(spacing: 12) {
                    Button(
                        isPlayingPreview
                            ? L10n.Shell.LocalCapture.micStopPreviewBtn.key
                            : L10n.Shell.LocalCapture.micPlayBtn.key
                    ) {
                        togglePreviewPlayback(wavData: wavData)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("mic_recorder_preview_btn")

                    Button(L10n.Shell.LocalCapture.micUseRecordingBtn.key) {
                        recorder.stopPreview()
                        restoreVoiceIfNeeded()
                        let timestamp = Int(Date().timeIntervalSince1970)
                        onComplete(wavData, "recorded_sound_\(timestamp).wav")
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("mic_recorder_use_btn")
                }

                Button(labels.retake) {
                    recorder.stopPreview()
                    isPlayingPreview = false
                    recordedWavData = nil
                    elapsedSeconds = 0
                    inputLevel = 0
                    errorMessage = nil
                }
                .buttonStyle(.bordered)
                .frame(
                    maxWidth: .infinity,
                    minHeight: AccessibleControlsDefaults
                        .minControlRowHeight
                )
                .accessibilityIdentifier("mic_recorder_retake_btn")
            }
        }
    }

    private func requestPermissionAndStartRecording() async {
        errorMessage = nil
        let granted: Bool
        #if os(iOS) || os(visionOS)
            granted = await AVAudioApplication.requestRecordPermission()
        #elseif os(macOS)
            granted = await AVCaptureDevice.requestAccess(for: .audio)
        #else
            granted = false
        #endif

        guard granted else {
            permissionDenied = true
            return
        }
        permissionDenied = false
        recordedWavData = nil
        elapsedSeconds = 0
        inputLevel = 0

        if voiceStore.voiceConnected && !voiceStore.voiceMicrophoneMuted {
            wasVoiceUnmutedBeforeRecording = true
            voiceStore.setVoiceMicrophoneMuted(true)
        }

        do {
            try recorder.startRecording(
                onProgress: { level, elapsed in
                    DispatchQueue.main.async {
                        inputLevel = level
                        elapsedSeconds = elapsed
                    }
                },
                onAutoStop: { wavData in
                    DispatchQueue.main.async {
                        isRecording = false
                        inputLevel = 0
                        recordedWavData = wavData
                        restoreVoiceIfNeeded()
                    }
                },
                onReadError: { code in
                    DispatchQueue.main.async {
                        errorMessage = labels.readFailedText(code: code)
                    }
                }
            )
            isRecording = true
        } catch {
            isRecording = false
            restoreVoiceIfNeeded()
            errorMessage = MicRecorderFailurePolicy
                .captureDisplayMessage(
                    for: error,
                    unavailableMessage: labels.unavailable
                )
        }
    }

    private func stopRecording() {
        let wavData = recorder.stopRecording()
        isRecording = false
        inputLevel = 0
        // Cycle-849 empty floor: a sub-0.5 s tap is an empty
        // capture, not a reviewable clip (Android 6049d9a1).
        if Double(elapsedSeconds)
            < MicRecorderShellPolicy.minimumCaptureSeconds {
            recordedWavData = nil
            errorMessage = labels.emptyCapture
        } else {
            recordedWavData = wavData
        }
        restoreVoiceIfNeeded()
    }

    private func togglePreviewPlayback(wavData: Data) {
        if isPlayingPreview {
            recorder.stopPreview()
            isPlayingPreview = false
            return
        }
        do {
            try recorder.playPreview(wavData: wavData) {
                DispatchQueue.main.async {
                    isPlayingPreview = false
                }
            }
            isPlayingPreview = true
        } catch {
            isPlayingPreview = false
            errorMessage = MicRecorderFailurePolicy
                .playbackDisplayMessage(
                    for: error,
                    playbackFailedMessage: labels.playbackFailed
                )
        }
    }

    private func restoreVoiceIfNeeded() {
        if wasVoiceUnmutedBeforeRecording {
            wasVoiceUnmutedBeforeRecording = false
            voiceStore.setVoiceMicrophoneMuted(false)
        }
    }

    private func cleanupAndRestoreVoice() {
        if isRecording {
            _ = recorder.stopRecording()
            isRecording = false
        }
        recorder.stopPreview()
        isPlayingPreview = false
        restoreVoiceIfNeeded()
    }
}

private final class MicWavRecorderController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    private let captureBuffer = MicPcmCaptureBuffer()
    private var audioEngine: AVAudioEngine?
    private var audioPlayer: AVAudioPlayer?
    private var onPlaybackFinished: (() -> Void)?
    #if os(iOS) || os(visionOS)
        private struct SavedAudioSessionState {
            let category: AVAudioSession.Category
            let mode: AVAudioSession.Mode
            let options: AVAudioSession.CategoryOptions
        }

        private var savedSessionState: SavedAudioSessionState?
    #endif

    func startRecording(
        onProgress: @escaping (_ level: Float, _ elapsedSec: Float) -> Void,
        onAutoStop: @escaping (_ wavData: Data) -> Void,
        onReadError: ((_ code: Int) -> Void)? = nil
    ) throws {
        stopPreview()
        captureBuffer.reset()

        #if os(iOS) || os(visionOS)
            let session = AVAudioSession.sharedInstance()
            if savedSessionState == nil {
                savedSessionState = SavedAudioSessionState(
                    category: session.category,
                    mode: session.mode,
                    options: session.categoryOptions
                )
            }
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        #endif

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(MicPcmCaptureBuffer.defaultSampleRateHz),
            channels: 1,
            interleaved: true
        ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            restoreAudioSessionIfNeeded()
            throw NSError(domain: "LinkpointMicRecorder", code: -1)
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let ratio = targetFormat.sampleRate / max(inputFormat.sampleRate, 1.0)
            let capacity = max(AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64, 256)
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
                return
            }
            var inputConsumed = false
            var convError: NSError?
            converter.convert(to: converted, error: &convError) { _, outStatus in
                if inputConsumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                inputConsumed = true
                outStatus.pointee = .haveData
                return buffer
            }
            if let convError {
                onReadError?(convError.code)
                return
            }
            guard let channelData = converted.int16ChannelData else {
                return
            }
            let frameCount = Int(converted.frameLength)
            guard frameCount > 0 else { return }
            let samplesPtr = channelData[0]
            let chunk = Array(UnsafeBufferPointer(start: samplesPtr, count: frameCount))
            _ = self.captureBuffer.append(chunk)
            let level = MicPcmCaptureBuffer.computeNormalizedLevel(chunk)
            let elapsed = self.captureBuffer.durationSec
            onProgress(level, elapsed)
            if self.captureBuffer.isFull {
                let wav = self.stopRecording()
                onAutoStop(wav)
            }
        }

        engine.prepare()
        try engine.start()
        audioEngine = engine
    }

    func stopRecording() -> Data {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        restoreAudioSessionIfNeeded()
        return captureBuffer.toWavData()
    }

    func playPreview(wavData: Data, onFinished: @escaping () -> Void) throws {
        stopPreview()
        #if os(iOS) || os(visionOS)
            let session = AVAudioSession.sharedInstance()
            if savedSessionState == nil {
                savedSessionState = SavedAudioSessionState(
                    category: session.category,
                    mode: session.mode,
                    options: session.categoryOptions
                )
            }
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        #endif
        let player = try AVAudioPlayer(data: wavData)
        player.delegate = self
        onPlaybackFinished = onFinished
        audioPlayer = player
        player.play()
    }

    func stopPreview() {
        audioPlayer?.stop()
        audioPlayer = nil
        onPlaybackFinished = nil
        restoreAudioSessionIfNeeded()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let callback = onPlaybackFinished
        audioPlayer = nil
        onPlaybackFinished = nil
        restoreAudioSessionIfNeeded()
        callback?()
    }

    private func restoreAudioSessionIfNeeded() {
        #if os(iOS) || os(visionOS)
            guard let saved = savedSessionState else { return }
            savedSessionState = nil
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(saved.category, mode: saved.mode, options: saved.options)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
