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
        NavigationStack {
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
                    .accessibilityLabel("HTTPS video host \(target.verifiedHost)")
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
                    }
                #elseif canImport(AVKit) && canImport(AVFoundation)
                    if let player {
                        VideoPlayer(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier("parcel_video_avplayer_controller")
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                #else
                    VStack(spacing: 12) {
                        Text(target.url.absoluteString)
                            .linkpointFont(.footnote)
                        Text("AVPlayer video playback is unavailable on this platform.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                #endif
            }
            .navigationTitle(target.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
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
        }
        .accessibilityIdentifier("parcel_video_sheet")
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
