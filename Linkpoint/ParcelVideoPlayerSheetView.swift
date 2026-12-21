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
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

struct ParcelVideoPlayerSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let target: ParcelVideoTarget
    let effectiveVolume: Float
    let isMuted: Bool
    let isMainMuted: Bool
    let endpointSecurityPolicy: EndpointSecurityPolicy
    let blockedDomains: [String]
    let onToggleMute: () -> Void
    let onClose: () -> Void

    @State private var resolvedHost: String?
    @State private var blockedErrorMessage: String?

    #if canImport(AVFoundation)
        @State private var player: AVPlayer?
        @State private var resourceLoaderDelegate: ParcelVideoResourceLoaderDelegate?
        @State private var preflightTask: Task<Void, Never>?
    #endif

    init(
        target: ParcelVideoTarget,
        effectiveVolume: Float,
        isMuted: Bool,
        isMainMuted: Bool,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        blockedDomains: [String] = [],
        onToggleMute: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.target = target
        self.effectiveVolume = effectiveVolume
        self.isMuted = isMuted
        self.isMainMuted = isMainMuted
        self.endpointSecurityPolicy = endpointSecurityPolicy
        self.blockedDomains = blockedDomains
        self.onToggleMute = onToggleMute
        self.onClose = onClose
    }

    private var displayedHost: String {
        resolvedHost ?? target.verifiedHost
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: blockedErrorMessage == nil ? "lock.fill" : "exclamationmark.shield.fill")
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(
                            theme.statusChromeColor(
                                blockedErrorMessage == nil ? .positive : .error,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                        .accessibilityHidden(true)
                    Text(displayedHost)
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
                        values: ["host": displayedHost]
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

            if let blockedErrorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .linkpointFont(.title2, weight: .semibold)
                        .foregroundStyle(
                            theme.statusChromeColor(
                                .error,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                        .accessibilityHidden(true)
                    Text(blockedErrorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
                .accessibilityIdentifier("parcel_video_blocked_error")
            } else {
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
                startValidatedPlayback()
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
                teardownPlayback()
            #endif
            onClose()
        }
        .linkpointSheetChrome(verbatimTitle: target.title, showsDismissButton: false)
        .accessibilityIdentifier("parcel_video_sheet")
    }

    #if canImport(AVFoundation)
        private func startValidatedPlayback() {
            teardownPlayback()
            blockedErrorMessage = nil
            resolvedHost = nil

            let initialUrl = target.url
            let activePolicy = endpointSecurityPolicy
            let activeBlockedDomains = blockedDomains

            preflightTask = Task {
                do {
                    let preflight = try await ParcelVideoPreflightResolver.resolve(
                        url: initialUrl,
                        policy: activePolicy,
                        blockedDomains: activeBlockedDomains
                    )
                    guard !Task.isCancelled else { return }
                    guard let customUrl = ParcelVideoUrlGuard.customSchemeUrl(for: preflight.finalUrl) else {
                        await MainActor.run {
                            blockedErrorMessage = ParcelVideoValidationError.insecureScheme(
                                preflight.finalUrl.scheme ?? "unknown"
                            ).message
                        }
                        return
                    }

                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        resolvedHost = preflight.verifiedHost
                        let delegate = ParcelVideoResourceLoaderDelegate(
                            policy: activePolicy,
                            blockedDomains: activeBlockedDomains,
                            onVerifiedHostUpdate: { host in
                                Task { @MainActor in
                                    resolvedHost = host
                                }
                            },
                            onBlockedError: { message in
                                Task { @MainActor in
                                    blockedErrorMessage = message
                                    player?.pause()
                                    player?.replaceCurrentItem(with: nil)
                                    player = nil
                                }
                            }
                        )
                        let asset = AVURLAsset(url: customUrl)
                        asset.resourceLoader.setDelegate(delegate, queue: delegate.loaderQueue)
                        let item = AVPlayerItem(asset: asset)
                        let newPlayer = AVPlayer(playerItem: item)
                        newPlayer.volume = effectiveVolume
                        newPlayer.isMuted = isMuted || effectiveVolume <= 0.0
                        resourceLoaderDelegate = delegate
                        player = newPlayer
                        newPlayer.play()
                    }
                } catch let validationError as ParcelVideoValidationError {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        blockedErrorMessage = validationError.message
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        blockedErrorMessage = error.localizedDescription
                    }
                }
            }
        }

        private func teardownPlayback() {
            preflightTask?.cancel()
            preflightTask = nil
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
            resourceLoaderDelegate?.invalidate()
            resourceLoaderDelegate = nil
        }
    #endif
}

#if canImport(AVFoundation)
    private final class ParcelVideoResourceLoaderDelegate: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
        let loaderQueue = DispatchQueue(label: "app.linkpoint.parcel-video-resource-loader")

        private let policy: EndpointSecurityPolicy
        private let blockedDomains: [String]
        private let session: URLSession
        private let onVerifiedHostUpdate: @Sendable (String) -> Void
        private let onBlockedError: @Sendable (String) -> Void

        private let lock = NSLock()
        private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
        private var isInvalidated = false

        init(
            policy: EndpointSecurityPolicy,
            blockedDomains: [String],
            onVerifiedHostUpdate: @escaping @Sendable (String) -> Void,
            onBlockedError: @escaping @Sendable (String) -> Void
        ) {
            self.policy = policy
            self.blockedDomains = blockedDomains
            self.session = EndpointPolicySessionFactory.makeSession(
                policy: policy,
                timeoutIntervalForRequest: 20,
                timeoutIntervalForResource: 120
            )
            self.onVerifiedHostUpdate = onVerifiedHostUpdate
            self.onBlockedError = onBlockedError
            super.init()
        }

        func invalidate() {
            lock.lock()
            isInvalidated = true
            let tasks = Array(activeTasks.values)
            activeTasks.removeAll()
            lock.unlock()

            for task in tasks {
                task.cancel()
            }
            session.invalidateAndCancel()
        }

        func resourceLoader(
            _ resourceLoader: AVAssetResourceLoader,
            shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
        ) -> Bool {
            guard let requestUrl = loadingRequest.request.url,
                  requestUrl.scheme?.lowercased() == ParcelVideoUrlGuard.customScheme,
                  let httpsUrl = ParcelVideoUrlGuard.httpsUrl(from: requestUrl) else {
                loadingRequest.finishLoading(
                    with: ParcelVideoValidationError.invalidUrl("Blocked parcel video request with unsupported URL scheme.")
                )
                return false
            }

            let validatedInitial: (url: URL, host: String)
            do {
                validatedInitial = try ParcelVideoUrlGuard.validateMediaUrl(
                    httpsUrl.absoluteString,
                    policy: policy,
                    blockedDomains: blockedDomains
                )
            } catch let validationError as ParcelVideoValidationError {
                onBlockedError(validationError.message)
                loadingRequest.finishLoading(with: validationError)
                return true
            } catch {
                loadingRequest.finishLoading(with: error)
                return true
            }

            let requestId = ObjectIdentifier(loadingRequest)
            let loadTask = Task { [weak self] in
                guard let self else { return }
                defer { self.removeTask(for: requestId) }
                await self.handleLoadingRequest(
                    loadingRequest,
                    initialUrl: validatedInitial.url
                )
            }

            lock.lock()
            if isInvalidated {
                lock.unlock()
                loadTask.cancel()
                loadingRequest.finishLoading(with: CancellationError())
                return true
            }
            activeTasks[requestId] = loadTask
            lock.unlock()
            return true
        }

        func resourceLoader(
            _ resourceLoader: AVAssetResourceLoader,
            didCancel loadingRequest: AVAssetResourceLoadingRequest
        ) {
            let requestId = ObjectIdentifier(loadingRequest)
            lock.lock()
            let task = activeTasks.removeValue(forKey: requestId)
            lock.unlock()
            task?.cancel()
        }

        private func removeTask(for requestId: ObjectIdentifier) {
            lock.lock()
            activeTasks.removeValue(forKey: requestId)
            lock.unlock()
        }

        private func handleLoadingRequest(
            _ loadingRequest: AVAssetResourceLoadingRequest,
            initialUrl: URL
        ) async {
            var urlRequest = URLRequest(url: initialUrl)
            urlRequest.httpMethod = "GET"

            let isLikelyManifest = ParcelVideoUrlGuard.isHlsManifest(url: initialUrl)
            let dataRequest = loadingRequest.dataRequest
            let isRangedRequest: Bool
            if !isLikelyManifest, let dataRequest {
                if !dataRequest.requestsAllDataToEndOfResource, dataRequest.requestedLength > 0 {
                    let start = dataRequest.requestedOffset
                    let end = start + Int64(dataRequest.requestedLength) - 1
                    urlRequest.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
                    isRangedRequest = true
                } else if dataRequest.requestedOffset > 0 {
                    urlRequest.setValue("bytes=\(dataRequest.requestedOffset)-", forHTTPHeaderField: "Range")
                    isRangedRequest = true
                } else {
                    isRangedRequest = false
                }
            } else {
                isRangedRequest = false
            }

            let maxBytes: Int
            if isLikelyManifest {
                maxBytes = ParcelVideoUrlGuard.maxPlaylistBytes
            } else if let dataRequest, !dataRequest.requestsAllDataToEndOfResource, dataRequest.requestedLength > 0 {
                maxBytes = min(
                    max(dataRequest.requestedLength, HttpResponseCapPolicy.chunkBytes),
                    HttpResponseCapPolicy.maxTextureResponseBytes
                )
            } else {
                maxBytes = HttpResponseCapPolicy.maxTextureResponseBytes
            }

            let redirectDelegate = ParcelVideoRedirectDelegate(
                policy: policy,
                blockedDomains: blockedDomains
            )

            do {
                let (rawData, response) = try await session.boundedData(
                    for: urlRequest,
                    delegate: redirectDelegate,
                    maxResponseBytes: maxBytes
                )

                guard !Task.isCancelled, !loadingRequest.isCancelled else { return }

                if let blockedError = redirectDelegate.lastBlockedError {
                    throw blockedError
                }

                let httpResponse = response as? HTTPURLResponse
                if let status = httpResponse?.statusCode,
                   EndpointSecurityPolicy.redirectStatuses.contains(status) {
                    throw ParcelVideoValidationError.redirectBlocked(
                        "HTTP redirect (status \(status)) was blocked by endpoint security policy."
                    )
                }

                let finalCandidateUrl = httpResponse?.url ?? redirectDelegate.lastValidatedUrl ?? initialUrl
                let verifiedFinal = try ParcelVideoUrlGuard.validateMediaUrl(
                    finalCandidateUrl.absoluteString,
                    policy: policy,
                    blockedDomains: blockedDomains
                )

                let contentTypeHeader = httpResponse?.value(forHTTPHeaderField: "Content-Type") ?? httpResponse?.mimeType
                let isManifest = ParcelVideoUrlGuard.isHlsManifest(
                    url: verifiedFinal.url,
                    contentType: contentTypeHeader,
                    data: rawData
                )

                let payloadData: Data
                if isManifest {
                    guard rawData.count <= ParcelVideoUrlGuard.maxPlaylistBytes else {
                        throw ParcelVideoValidationError.playlistTooLarge(
                            maxBytes: ParcelVideoUrlGuard.maxPlaylistBytes
                        )
                    }
                    guard let manifestText = String(data: rawData, encoding: .utf8) else {
                        throw ParcelVideoValidationError.invalidPlaylist(
                            "Blocked HLS playlist with invalid UTF-8 encoding."
                        )
                    }
                    onVerifiedHostUpdate(verifiedFinal.host)
                    let rewritten = try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                        manifestText,
                        baseUrl: verifiedFinal.url,
                        policy: policy,
                        blockedDomains: blockedDomains,
                        rewriteToCustomScheme: true
                    )
                    payloadData = Data(rewritten.utf8)
                } else {
                    payloadData = rawData
                }

                if let contentInfo = loadingRequest.contentInformationRequest {
                    contentInfo.contentType = Self.uniformTypeIdentifier(
                        mimeType: httpResponse?.mimeType,
                        isManifest: isManifest
                    )
                    let acceptRanges = httpResponse?.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() ?? ""
                    contentInfo.isByteRangeAccessSupported = !isManifest
                        && (acceptRanges.contains("bytes") || httpResponse?.statusCode == 206)
                    if isManifest {
                        contentInfo.contentLength = Int64(payloadData.count)
                    } else if let totalLength = Self.totalLengthFromContentRange(
                        httpResponse?.value(forHTTPHeaderField: "Content-Range")
                    ) {
                        contentInfo.contentLength = totalLength
                    } else if let expected = httpResponse?.expectedContentLength, expected >= 0 {
                        contentInfo.contentLength = expected
                    } else {
                        contentInfo.contentLength = Int64(payloadData.count)
                    }
                }

                if let dataRequest {
                    if !isManifest,
                       isRangedRequest,
                       httpResponse?.statusCode == 200,
                       dataRequest.requestedOffset > 0 {
                        let startIndex = Int(dataRequest.requestedOffset)
                        if startIndex < payloadData.count {
                            let endIndex: Int
                            if !dataRequest.requestsAllDataToEndOfResource, dataRequest.requestedLength > 0 {
                                endIndex = min(payloadData.count, startIndex + dataRequest.requestedLength)
                            } else {
                                endIndex = payloadData.count
                            }
                            dataRequest.respond(with: payloadData.subdata(in: startIndex ..< endIndex))
                        }
                    } else {
                        dataRequest.respond(with: payloadData)
                    }
                }

                loadingRequest.finishLoading()
            } catch let validationError as ParcelVideoValidationError {
                guard !Task.isCancelled, !loadingRequest.isCancelled else { return }
                onBlockedError(validationError.message)
                loadingRequest.finishLoading(with: validationError)
            } catch let capError as HttpResponseCapError {
                guard !Task.isCancelled, !loadingRequest.isCancelled else { return }
                let message = capError.tooLarge?.message ?? capError.localizedDescription
                let wrapped = isLikelyManifest
                    ? ParcelVideoValidationError.playlistTooLarge(maxBytes: ParcelVideoUrlGuard.maxPlaylistBytes)
                    : ParcelVideoValidationError.networkError(message)
                onBlockedError(wrapped.message)
                loadingRequest.finishLoading(with: wrapped)
            } catch {
                guard !Task.isCancelled, !loadingRequest.isCancelled else { return }
                if let blockedError = redirectDelegate.lastBlockedError {
                    onBlockedError(blockedError.message)
                    loadingRequest.finishLoading(with: blockedError)
                } else {
                    loadingRequest.finishLoading(with: error)
                }
            }
        }

        private static func uniformTypeIdentifier(mimeType: String?, isManifest: Bool) -> String? {
            if isManifest {
                #if canImport(UniformTypeIdentifiers)
                    return UTType(mimeType: "application/vnd.apple.mpegurl")?.identifier ?? "public.m3u-playlist"
                #else
                    return "public.m3u-playlist"
                #endif
            }
            guard let mimeType, !mimeType.isEmpty else { return nil }
            #if canImport(UniformTypeIdentifiers)
                if let utType = UTType(mimeType: mimeType) {
                    return utType.identifier
                }
            #endif
            return mimeType
        }

        private static func totalLengthFromContentRange(_ header: String?) -> Int64? {
            guard let header, let slashIndex = header.lastIndex(of: "/") else {
                return nil
            }
            let totalPart = header[header.index(after: slashIndex)...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Int64(totalPart)
        }
    }
#endif

struct ParcelVideoPlayerSheetModifier: ViewModifier {
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SharedMediaStore.self) private var sharedMediaStore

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
                    endpointSecurityPolicy: lifecycleStore.endpointSecurityPolicy,
                    blockedDomains: sharedMediaStore.preferences.blockedDomains,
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
