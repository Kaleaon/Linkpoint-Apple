// Linkpoint for iOS — Runtime Shared Media & in-app parcel video controller.
//
// Coordinates `ObjectMedia` capability resolution, HTTPS/allowlist URL
// validation, ephemeral `WKWebView` Shared Media sheet state, in-app
// `AVPlayerViewController` parcel video playback, and audio-focus / mute
// synchronization with `ParcelAudioPlayerController` and `SoundAudioSettings`.
//
// Excluded from `LinkpointCore` in `Package.swift` because it depends on
// `ParcelAudioPlayerController` and `AvAudioSessionCoordinator`.

import Foundation
import Observation

@MainActor
@Observable
final class SharedMediaController {
    /// Active Shared Media web sheet target mounted in `HudOverlaySlot.sharedMedia`.
    private(set) var activeSharedMedia: SharedMediaTarget?
    /// Active direct parcel/prim video stream target presented in `ParcelVideoPlayerSheetView`.
    private(set) var activeParcelVideo: ParcelVideoTarget?
    /// Pending untrusted-domain prompt when domain filtering blocks an unlisted host.
    var pendingApprovalPrompt: SharedMediaApprovalPrompt?
    /// Latest actionable validation or capability error message.
    private(set) var lastErrorMessage: String?
    /// True while fetching `ObjectMedia` capability data for a prim face.
    private(set) var isLoadingObjectMedia = false
    /// Per-sheet mute state for Shared Media web content (ORed with `SoundAudioSettings.mainMuted`).
    private(set) var isSharedMediaMuted = false
    /// Per-player mute state for in-app parcel video (ORed with `SoundAudioSettings.mainMuted`).
    private(set) var isParcelVideoMuted = false
    /// Current `SoundAudioSettings` snapshot mirrored from `VoiceStore`.
    private(set) var soundSettings: SoundAudioSettings = .default
    /// Current `MediaAudioState` forwarded from `AvAudioSessionCoordinator`.
    private(set) var mediaAudioState: MediaAudioState = .gained
    /// Hosts temporarily allowed for the current session via "Allow Once".
    private(set) var sessionAllowedHosts: Set<String> = []

    @ObservationIgnored private weak var parcelAudioPlayer: ParcelAudioPlayerController?
    @ObservationIgnored private weak var audioSessionCoordinator: AvAudioSessionCoordinator?
    @ObservationIgnored private var objectMediaCapabilityProvider: () -> String? = { nil }
    @ObservationIgnored private var endpointPolicyProvider: () -> EndpointSecurityPolicy = { .publicOnly }
    @ObservationIgnored private var objectMediaCache: [UUID: ObjectMediaRecord] = [:]
    @ObservationIgnored private var lastAutoplayedParcelKey: String?

    var isAnyMediaPresented: Bool {
        activeSharedMedia != nil || activeParcelVideo != nil
    }

    /// Effective mute state for Shared Media web content (`mainMuted` always forces mute).
    var effectiveSharedMediaMuted: Bool {
        SharedMediaAudioPolicy.isSharedMediaMuted(
            settings: soundSettings,
            sheetMuted: isSharedMediaMuted
        )
    }

    /// Effective `AVPlayer.volume` for in-app parcel video (`0.0` when `mainMuted` or `isParcelVideoMuted`).
    var effectiveParcelVideoVolume: Float {
        SharedMediaAudioPolicy.effectiveVideoVolume(
            settings: soundSettings,
            mediaState: mediaAudioState,
            videoMuted: isParcelVideoMuted
        )
    }

    var activeHostFilter: ParcelMediaHostFilter {
        ParcelMediaHostFilter.from(
            settings: soundSettings,
            sessionAllowedHosts: sessionAllowedHosts
        )
    }

    func attach(
        parcelAudioPlayer: ParcelAudioPlayerController,
        audioSessionCoordinator: AvAudioSessionCoordinator,
        objectMediaCapabilityProvider: @escaping () -> String?,
        endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy,
        soundSettings: SoundAudioSettings
    ) {
        self.parcelAudioPlayer = parcelAudioPlayer
        self.audioSessionCoordinator = audioSessionCoordinator
        self.objectMediaCapabilityProvider = objectMediaCapabilityProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.soundSettings = soundSettings.clamped()
    }

    /// Synchronizes `SoundAudioSettings` updates immediately (including `mainMuted`
    /// and `sharedMediaEnabled`).
    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        soundSettings = settings.clamped()
        if !soundSettings.sharedMediaEnabled, activeSharedMedia?.source == .sharedMedia {
            dismissSharedMedia()
        }
    }

    /// Synchronizes `AudioFocusArbiter` media-state changes (`gained`, `ducked`, `paused`).
    func applyMediaAudioState(_ state: MediaAudioState) {
        mediaAudioState = state
    }

    /// Handles parcel crossings. Autoplay is off by default (`soundSettings.autoplayMedia == false`),
    /// so no network request is made on parcel entry unless the resident explicitly enabled autoplay
    /// and the URL passes HTTPS, `EndpointSecurityPolicy`, and domain filter rules.
    func handleParcelChanged(_ parcel: ParcelSnapshot?) {
        guard let parcel,
              let rawMediaUrl = parcel.mediaUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawMediaUrl.isEmpty else {
            lastAutoplayedParcelKey = nil
            return
        }
        guard soundSettings.autoplayMedia else {
            return
        }
        let parcelKey = "\(parcel.localId)|\(rawMediaUrl)"
        guard parcelKey != lastAutoplayedParcelKey else { return }

        let evaluation = ParcelMediaUrlValidation.evaluate(
            rawMediaUrl,
            policy: endpointPolicyProvider(),
            hostFilter: activeHostFilter,
            source: .parcelMedia
        )
        guard case .allowed(let url, let host) = evaluation else {
            return
        }
        let kind = ParcelMediaContentKind.classify(url: url)
        if kind == .webPage && !soundSettings.sharedMediaEnabled {
            return
        }
        lastAutoplayedParcelKey = parcelKey
        presentValidatedMedia(
            url: url,
            homeUrl: url,
            host: host,
            title: parcel.displayName,
            source: .parcelMedia,
            navBarStyle: .standard,
            objectId: nil,
            localId: nil,
            faceIndex: nil
        )
    }

    /// Launches a parcel media URL in-app (routing `HLS`/`MP4`/`MOV` to `AVPlayerViewController`
    /// and web URLs to the sandboxed `WKWebView` sheet). Returns `true` if presented immediately.
    @discardableResult
    func openParcelMedia(
        rawUrl: String,
        title: String,
        policy: EndpointSecurityPolicy? = nil
    ) -> Bool {
        let resolvedPolicy = policy ?? endpointPolicyProvider()
        let evaluation = ParcelMediaUrlValidation.evaluate(
            rawUrl,
            policy: resolvedPolicy,
            hostFilter: activeHostFilter,
            source: .parcelMedia
        )
        switch evaluation {
        case .empty:
            lastErrorMessage = "No parcel media URL is set for this parcel."
            return false
        case .blocked(let reason):
            lastErrorMessage = reason
            return false
        case .requiresUserApproval(let url, let host, let reason):
            lastErrorMessage = reason
            pendingApprovalPrompt = SharedMediaApprovalPrompt(
                title: title,
                url: url,
                host: host,
                source: .parcelMedia,
                navBarStyle: .standard,
                homeUrl: url
            )
            return false
        case .allowed(let url, let host):
            let kind = ParcelMediaContentKind.classify(url: url)
            if kind == .webPage && !soundSettings.sharedMediaEnabled {
                lastErrorMessage = "Shared Media is disabled in Sound & Media settings."
                return false
            }
            lastErrorMessage = nil
            presentValidatedMedia(
                url: url,
                homeUrl: url,
                host: host,
                title: title,
                source: .parcelMedia,
                navBarStyle: .standard,
                objectId: nil,
                localId: nil,
                faceIndex: nil
            )
            return true
        }
    }

    /// Resolves `ObjectMedia` capability data for a tapped prim face or HUD attachment
    /// and opens the face's Shared Media sheet (or video player) after HTTPS & allowlist checks.
    func openPrimFaceMedia(
        objectId: UUID,
        localId: Int64,
        faceIndex: Int,
        title: String,
        fallbackToFirstFace: Bool = false
    ) async {
        guard soundSettings.sharedMediaEnabled else {
            lastErrorMessage = "Shared Media is disabled in Sound & Media settings."
            return
        }

        let record: ObjectMediaRecord?
        if let cached = objectMediaCache[objectId] {
            record = cached
        } else {
            record = await fetchObjectMedia(objectId: objectId)
        }

        guard let record,
              let face = record.face(at: faceIndex, fallbackToFirstWithUrl: fallbackToFirstFace),
              let rawUrl = face.preferredUrl else {
            if lastErrorMessage == nil {
                lastErrorMessage = "No Shared Media is configured on this object face."
            }
            return
        }

        let policy = endpointPolicyProvider()
        let evaluation = ParcelMediaUrlValidation.evaluate(
            rawUrl,
            policy: policy,
            hostFilter: activeHostFilter,
            source: .sharedMedia
        )
        let validatedHomeUrl: URL? = face.resolvedHomeUrl.flatMap { rawHome in
            if case .allowed(let url, _) = ParcelMediaUrlValidation.evaluate(
                rawHome,
                policy: policy,
                hostFilter: activeHostFilter,
                source: .sharedMedia
            ) {
                return url
            }
            return nil
        }

        switch evaluation {
        case .empty:
            lastErrorMessage = "No Shared Media URL is configured on this object face."
        case .blocked(let reason):
            lastErrorMessage = reason
        case .requiresUserApproval(let url, let host, let reason):
            lastErrorMessage = reason
            pendingApprovalPrompt = SharedMediaApprovalPrompt(
                title: title,
                url: url,
                host: host,
                source: .sharedMedia,
                navBarStyle: face.controls,
                homeUrl: validatedHomeUrl ?? url,
                objectId: objectId,
                localId: localId,
                faceIndex: face.faceIndex
            )
        case .allowed(let url, let host):
            lastErrorMessage = nil
            presentValidatedMedia(
                url: url,
                homeUrl: validatedHomeUrl ?? url,
                host: host,
                title: title,
                source: .sharedMedia,
                navBarStyle: face.controls,
                objectId: objectId,
                localId: localId,
                faceIndex: face.faceIndex
            )
        }
    }

    /// Fetches and caches the `ObjectMedia` capability record for `objectId`.
    func fetchObjectMedia(objectId: UUID) async -> ObjectMediaRecord? {
        guard let rawCapUrl = objectMediaCapabilityProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawCapUrl.isEmpty else {
            lastErrorMessage = "This region does not advertise the ObjectMedia capability."
            return nil
        }
        let capUrl: URL
        do {
            capUrl = try endpointPolicyProvider().validateUrl(rawCapUrl)
        } catch let error as EndpointBlockedError {
            lastErrorMessage = error.message
            return nil
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }

        isLoadingObjectMedia = true
        defer { isLoadingObjectMedia = false }

        var request = URLRequest(url: capUrl)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = ObjectMediaLlsdCodec.encodeGetRequest(objectId: objectId).data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.boundedData(
                for: request,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ..< 300).contains(status),
                  let parsed = ObjectMediaLlsdCodec.parseResponse(from: data, fallbackObjectId: objectId) else {
                lastErrorMessage = "Unable to load Shared Media metadata (HTTP \(status))."
                return nil
            }
            objectMediaCache[objectId] = parsed
            lastErrorMessage = nil
            return parsed
        } catch {
            lastErrorMessage = "Failed to fetch Shared Media metadata: \(error.localizedDescription)"
            return nil
        }
    }

    /// Approves an untrusted host for the current session only and launches its media.
    func allowOnce(_ prompt: SharedMediaApprovalPrompt) {
        let normalized = EndpointSecurityPolicy.normalizedHost(prompt.host)
        if !normalized.isEmpty {
            sessionAllowedHosts.insert(normalized)
        }
        pendingApprovalPrompt = nil
        lastErrorMessage = nil
        presentValidatedMedia(
            url: prompt.url,
            homeUrl: prompt.homeUrl ?? prompt.url,
            host: prompt.host,
            title: prompt.title,
            source: prompt.source,
            navBarStyle: prompt.navBarStyle,
            objectId: prompt.objectId,
            localId: prompt.localId,
            faceIndex: prompt.faceIndex
        )
    }

    /// Persists an untrusted host to the resident's media allowlist and launches its media.
    func allowDomain(_ prompt: SharedMediaApprovalPrompt, voiceStore: VoiceStore) {
        voiceStore.addMediaAllowedHost(prompt.host)
        soundSettings = voiceStore.soundAudioSettings.clamped()
        pendingApprovalPrompt = nil
        lastErrorMessage = nil
        presentValidatedMedia(
            url: prompt.url,
            homeUrl: prompt.homeUrl ?? prompt.url,
            host: prompt.host,
            title: prompt.title,
            source: prompt.source,
            navBarStyle: prompt.navBarStyle,
            objectId: prompt.objectId,
            localId: prompt.localId,
            faceIndex: prompt.faceIndex
        )
    }

    func dismissApprovalPrompt() {
        pendingApprovalPrompt = nil
    }

    func toggleSharedMediaMuted() {
        isSharedMediaMuted.toggle()
    }

    func toggleParcelVideoMuted() {
        isParcelVideoMuted.toggle()
    }

    func dismissSharedMedia() {
        activeSharedMedia = nil
    }

    func dismissParcelVideo() {
        let wasActive = activeParcelVideo != nil
        activeParcelVideo = nil
        if wasActive {
            parcelAudioPlayer?.setParcelVideoActive(false)
            if parcelAudioPlayer?.playbackState.isPlayingOrLoading != true {
                audioSessionCoordinator?.setParcelMediaWanted(false)
            }
        }
    }

    func clearError() {
        lastErrorMessage = nil
    }

    func resetForLogout() {
        dismissSharedMedia()
        dismissParcelVideo()
        pendingApprovalPrompt = nil
        lastErrorMessage = nil
        sessionAllowedHosts.removeAll()
        objectMediaCache.removeAll()
        lastAutoplayedParcelKey = nil
        isSharedMediaMuted = false
        isParcelVideoMuted = false
    }

    // MARK: - Private Presentation

    private func presentValidatedMedia(
        url: URL,
        homeUrl: URL,
        host: String,
        title: String,
        source: ParcelMediaUrlSource,
        navBarStyle: SharedMediaNavBarStyle,
        objectId: UUID?,
        localId: Int64?,
        faceIndex: Int?
    ) {
        let kind = ParcelMediaContentKind.classify(url: url)
        switch kind {
        case .directVideo:
            dismissSharedMedia()
            parcelAudioPlayer?.setParcelVideoActive(true)
            audioSessionCoordinator?.setParcelMediaWanted(true)
            activeParcelVideo = ParcelVideoTarget(
                title: title,
                url: url,
                verifiedHost: host,
                source: source
            )
        case .webPage:
            activeSharedMedia = SharedMediaTarget(
                title: title,
                currentUrl: url,
                homeUrl: homeUrl,
                verifiedHost: host,
                navBarStyle: navBarStyle,
                objectId: objectId,
                localId: localId,
                faceIndex: faceIndex,
                source: source
            )
        }
    }
}
