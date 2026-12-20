// Linkpoint for iOS — Native AVPlayer parcel video playback sheet.
//
// Wraps `AVPlayerViewController` (UIKit) / `VideoPlayer` (AVKit) with a visible
// HTTPS host indicator, Play/Pause/Scrub controls, mute coordination with
// `SoundAudioSettings.mainMuted` and `MediaAudioState`, and clean `AVPlayer`
// teardown on dismissal.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation` and `AVKit`.

#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(AVKit)
    import AVKit
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

struct ParcelVideoPlayerSheetView: View {
    @Environment(\.locale) private var locale

    let target: ParcelVideoTarget
    let effectiveVolume: Float
    let isMuted: Bool
    let isMainMuted: Bool
    let onToggleMute: () -> Void
    let onClose: () -> Void

    #if canImport(AVFoundation)
        @State private var player: AVPlayer?
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(target.verifiedHost)
                        .linkpointFont(.caption, weight: .semibold)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.secondary.opacity(0.15), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    L10n.Shell.SharedMedia.httpsVideoHostA11y.formatted(
                        in: locale,
                        values: ["host": target.verifiedHost]
                    )
                )
                .accessibilityIdentifier("parcel_video_host_badge")

                Spacer(minLength: 0)

                Button {
                    onToggleMute()
                } label: {
                    Label(
                        isMuted ? "Unmute" : "Mute",
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    )
                    .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(isMainMuted)
                .accessibilityLabel(isMuted ? "Unmute parcel video" : "Mute parcel video")
                .accessibilityIdentifier("parcel_video_mute_button")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            #if canImport(AVKit) && canImport(UIKit)
                if let player {
                    ParcelVideoAvPlayerViewControllerRepresentable(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("parcel_video_avplayer_controller")
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .linkpointLoadingStatus(
                            L10n.Common.loading.localized(in: locale)
                        )
                }
            #elseif canImport(AVKit) && canImport(AVFoundation)
                if let player {
                    VideoPlayer(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("parcel_video_avplayer_controller")
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .linkpointLoadingStatus(
                            L10n.Common.loading.localized(in: locale)
                        )
                }
            #else
                VStack(spacing: 12) {
                    Text(target.url.absoluteString)
                        .linkpointFont(.footnote)
                    Text(L10n.Shell.SharedMedia.avPlayerUnavailable.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            #endif
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) {
                    onClose()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("parcel_video_close_button")
            }
        }
        .onAppear {
            #if canImport(AVFoundation)
                let newPlayer = AVPlayer(url: target.url)
                newPlayer.volume = effectiveVolume
                newPlayer.isMuted = isMuted || effectiveVolume <= 0.0
                player = newPlayer
                newPlayer.play()
            #endif
        }
        .onChange(of: effectiveVolume) { _, nextVolume in
            #if canImport(AVFoundation)
                player?.volume = nextVolume
                player?.isMuted = isMuted || nextVolume <= 0.0
            #endif
        }
        .onChange(of: isMuted) { _, muted in
            #if canImport(AVFoundation)
                player?.isMuted = muted || effectiveVolume <= 0.0
            #endif
        }
        .onDisappear {
            #if canImport(AVFoundation)
                player?.pause()
                player?.replaceCurrentItem(with: nil)
                player = nil
            #endif
            onClose()
        }
        .linkpointSheetChrome(verbatimTitle: target.title, showsDismissButton: false)
        .accessibilityIdentifier("parcel_video_sheet")
    }
}

struct ParcelVideoPlayerSheetModifier: ViewModifier {
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(VoiceStore.self) private var voiceStore

    @Binding var activeParcelVideo: ParcelVideoTarget?
    @Binding var isParcelVideoMuted: Bool

    func body(content: Content) -> some View {
        content.sheet(
            item: $activeParcelVideo,
            onDismiss: {
                parcelAudioPlayer.setParcelVideoActive(false)
            },
            content: { target in
                let settings = voiceStore.soundAudioSettings
                let mediaState = parcelAudioPlayer.mediaAudioState
                let effectiveVolume = ParcelVideoAudioPolicy.effectiveVolume(
                    settings: settings,
                    mediaState: mediaState,
                    isVideoMuted: isParcelVideoMuted
                )
                let isEffectivelyMuted = ParcelVideoAudioPolicy.isEffectivelyMuted(
                    settings: settings,
                    mediaState: mediaState,
                    isVideoMuted: isParcelVideoMuted
                )
                ParcelVideoPlayerSheetView(
                    target: target,
                    effectiveVolume: effectiveVolume,
                    isMuted: isEffectivelyMuted,
                    isMainMuted: settings.mainMuted,
                    onToggleMute: {
                        isParcelVideoMuted.toggle()
                    },
                    onClose: {
                        activeParcelVideo = nil
                        parcelAudioPlayer.setParcelVideoActive(false)
                    }
                )
            }
        )
    }
}

extension View {
    func parcelVideoPlayerSheet(
        activeParcelVideo: Binding<ParcelVideoTarget?>,
        isParcelVideoMuted: Binding<Bool>
    ) -> some View {
        modifier(
            ParcelVideoPlayerSheetModifier(
                activeParcelVideo: activeParcelVideo,
                isParcelVideoMuted: isParcelVideoMuted
            )
        )
    }
}

#if canImport(AVKit) && canImport(UIKit)
    private struct ParcelVideoAvPlayerViewControllerRepresentable: UIViewControllerRepresentable {
        let player: AVPlayer

        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let controller = AVPlayerViewController()
            controller.player = player
            controller.showsPlaybackControls = true
            return controller
        }

        func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
            if uiViewController.player !== player {
                uiViewController.player = player
            }
        }
    }
#endif
