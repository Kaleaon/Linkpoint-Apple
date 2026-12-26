// Linkpoint for iOS — UI interaction cue player
// (mirror cycle 668, wiring follow-up to cycle 667).
//
// Renders `UiInteractionCuePolicy` decisions as short
// synthesized sine glides via AVAudioEngine — no bundled
// audio assets, no protocol behaviour. The policy owns
// WHETHER a cue sounds (UI + interaction toggles, master
// mute deliberately excluded) and WHAT tone it is; this
// type only plays it. App-target only (excluded from
// `LinkpointCore` in Package.swift, like
// `ParcelAudioPlayerController`); AVFoundation exists on
// iOS, macOS and visionOS app targets, and every engine
// failure is silent — a cue must never break interaction.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

@MainActor
final class UiInteractionCuePlayer {
    static let shared = UiInteractionCuePlayer()

    #if canImport(AVFoundation)
        private let engine = AVAudioEngine()
        private let node = AVAudioPlayerNode()
        private var isAttached = false
        private let effectPlayer = UiSoundPlayer()
    #endif

    private init() {}

    /// Play `cue` if the policy gate allows it.
    func play(
        _ cue: UiInteractionCue?,
        settings: SoundAudioSettings
    ) {
        guard let cue = UiInteractionCuePolicy.gated(
            cue,
            settings: settings
        ) else {
            return
        }
        playTone(
            UiInteractionCuePolicy.tone(for: cue),
            gain: settings.effectiveUiGain
        )
    }

    /// Master-mute call site: muting falls, unmuting rises,
    /// and master mute itself never gates the cue (667).
    func playMasterMute(
        nextMuted: Bool,
        settings: SoundAudioSettings
    ) {
        play(
            UiInteractionCuePolicy.masterMuteCue(
                nextMuted: nextMuted
            ),
            settings: settings
        )
    }

    /// Event-effect host entry point (session 1501):
    /// the eleven Android `LocalUiSounds` cues play
    /// through the c740 bounded AVAudioPlayer pool
    /// (`UiSoundPlayer`: gate + cache store +
    /// synthesiser). Per-event call sites (IM received,
    /// chat, offer, ...) route through here, which is
    /// also what makes the effect stack reachable from
    /// the app target. Monotonic uptime drives the
    /// per-effect cooldown, so wall-clock changes can
    /// neither extend nor skip it.
    @discardableResult
    func playEffect(
        _ effect: UiSoundEffect,
        settings: SoundAudioSettings
    ) -> Bool {
        #if canImport(AVFoundation)
            return effectPlayer.play(
                effect,
                settings: settings,
                nowMs: Int64(
                    ProcessInfo.processInfo.systemUptime * 1000
                )
            )
        #else
            return false
        #endif
    }

    /// Silence pooled event cues and any sounding
    /// interaction tone (backgrounding / disconnect
    /// lifecycle hook, wired mirror cycle 742; the
    /// decision of WHEN lives in
    /// `UiSoundLifecyclePolicy`). The tone node is
    /// stopped, not detached, so the next foreground
    /// cue replays through the same graph.
    func stopEffects() {
        #if canImport(AVFoundation)
            effectPlayer.stopAll()
            if isAttached {
                node.stop()
            }
        #endif
    }

    /// Settings-change host entry point (mirror
    /// cycle 1086; Android 5e3ef552
    /// `onSettingsChanged`): disabling UI sounds or
    /// dropping UI volume to inaudible silences cues
    /// already sounding, not just future ones. The
    /// decision lives in `UiSoundSettingsChangePolicy`;
    /// master mute and the interaction-only toggle
    /// deliberately do not stop playback.
    func onSettingsChanged(settings: SoundAudioSettings) {
        if UiSoundSettingsChangePolicy.shouldStopEffects(
            settings: settings
        ) {
            stopEffects()
        }
    }

    private func playTone(_ tone: UiInteractionCueTone, gain: Float = 1.0) {
        #if canImport(AVFoundation)
            guard gain > 0.0, let buffer = makeBuffer(tone: tone) else {
                return
            }
            if !isAttached {
                engine.attach(node)
                engine.connect(
                    node,
                    to: engine.mainMixerNode,
                    format: buffer.format
                )
                isAttached = true
            }
            node.volume = min(1.0, max(0.0, gain))
            if !engine.isRunning {
                try? engine.start()
            }
            guard engine.isRunning else {
                return
            }
            node.scheduleBuffer(
                buffer,
                at: nil,
                options: .interrupts,
                completionHandler: nil
            )
            node.play()
        #endif
    }

    #if canImport(AVFoundation)
        private func makeBuffer(
            tone: UiInteractionCueTone
        ) -> AVAudioPCMBuffer? {
            let sampleRate = 44100.0
            let frameCount = AVAudioFrameCount(
                sampleRate * Double(tone.durationMs) / 1000.0
            )
            guard frameCount > 0,
                  let format = AVAudioFormat(
                      standardFormatWithSampleRate: sampleRate,
                      channels: 1
                  ),
                  let buffer = AVAudioPCMBuffer(
                      pcmFormat: format,
                      frameCapacity: frameCount
                  ),
                  let channel = buffer.floatChannelData?[0]
            else {
                return nil
            }
            buffer.frameLength = frameCount
            var phase = 0.0
            for frame in 0 ..< Int(frameCount) {
                let progress = Double(frame) / Double(frameCount)
                let hz = tone.startHz
                    + (tone.endHz - tone.startHz) * progress
                phase += 2.0 * Double.pi * hz / sampleRate
                let envelope = sin(Double.pi * progress)
                channel[frame] = Float(
                    0.18 * envelope * sin(phase)
                )
            }
            return buffer
        }
    #endif
}
