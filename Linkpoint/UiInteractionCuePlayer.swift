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
            volume: settings.effectiveUiGain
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

    private func playTone(_ tone: UiInteractionCueTone, volume: Float) {
        guard volume > 0 else { return }
        #if canImport(AVFoundation)
            guard let buffer = makeBuffer(tone: tone, volume: volume) else {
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
            tone: UiInteractionCueTone,
            volume: Float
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
            let scaledGain = 0.18 * Double(min(1.0, max(0.0, volume)))
            var phase = 0.0
            for frame in 0 ..< Int(frameCount) {
                let progress = Double(frame) / Double(frameCount)
                let hz = tone.startHz
                    + (tone.endHz - tone.startHz) * progress
                phase += 2.0 * Double.pi * hz / sampleRate
                let envelope = sin(Double.pi * progress)
                channel[frame] = Float(
                    scaledGain * envelope * sin(phase)
                )
            }
            return buffer
        }
    #endif
}
