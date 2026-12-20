// ViewerUriRouter.swift — Central @Observable router for Second Life
// Viewer URIs (`secondlife:///app/...` and `sl:///app/...`) and inline
// chat/notice/notecard links.
//
// Pure Foundation + Observation (no UIKit or SessionBridge imports) so
// LinkpointCore SwiftPM unit tests verify routing, cached name lookup,
// and guarded chat/parcel/objectim flows directly on macOS and Linux.

import Foundation
import Observation

/// Pending `secondlife:///app/chat/<channel>/<message>` command awaiting
/// explicit resident confirmation before sending.
struct PendingViewerChatCommand: Equatable, Identifiable {
    let id = UUID()
    let channel: Int32
    let message: String

    init(channel: Int32, message: String) {
        self.channel = channel
        self.message = message
    }

    var confirmationMessage: String {
        "Send \"\(message)\" on channel \(channel)?"
    }

    static func == (lhs: PendingViewerChatCommand, rhs: PendingViewerChatCommand) -> Bool {
        lhs.channel == rhs.channel && lhs.message == rhs.message
    }
}

/// Informational payload for a `secondlife:///app/parcel/<uuid>/...` link.
struct ViewerUriParcelDetails: Equatable, Identifiable {
    let parcelId: UUID
    let action: ViewerUri.ParcelAction
    var name: String?
    var regionName: String?
    var descriptionText: String?
    var slurl: SlurlDestination?
    var isLoading: Bool = false
    var fallbackMessage: String?

    var id: UUID { parcelId }
}

/// Informational payload for a `secondlife:///app/objectim/<uuid>?...` link.
struct ViewerUriObjectDetails: Equatable, Identifiable {
    let objectId: UUID
    let name: String?
    let ownerId: UUID?
    let ownerName: String?
    let groupOwned: Bool
    let slurl: String?
    let destination: SlurlDestination?
    let fallbackMessage: String

    var id: UUID { objectId }
}

/// Informational sheet payload for `parcel` and `objectim` Viewer URIs.
enum ViewerUriDetailPresentation: Equatable, Identifiable {
    case parcel(ViewerUriParcelDetails)
    case objectIm(ViewerUriObjectDetails)

    var id: String {
        switch self {
        case .parcel(let details):
            return "viewer_uri_parcel_\(details.parcelId.uuidString)"
        case .objectIm(let details):
            return "viewer_uri_object_\(details.objectId.uuidString)"
        }
    }
}

/// Presentation state for a `secondlife:///app/group/<uuid>/...` profile sheet
/// hydrated via `TeleportStore.hydrateGroupProfile(_:forceRefresh:completion:)`.
struct ViewerUriGroupProfilePresentation: Equatable, Identifiable {
    var group: GridSearchGroupResult
    var isLoading: Bool
    var errorMessage: String?

    var id: UUID { group.id }
}

/// Presentation state for a `secondlife:///app/experience/<uuid>/profile` sheet.
struct ViewerUriExperienceProfilePresentation: Equatable, Identifiable {
    let experienceId: UUID
    let action: ViewerUri.ExperienceAction

    var id: UUID { experienceId }
}

/// Pure, testable route plan produced by `ViewerUriRouter.resolveRoute`.
enum ViewerUriRoute: Equatable {
    case externalSlurl(String)
    case residentProfile(id: UUID, name: String)
    case instantMessage(partnerId: UUID, partnerName: String)
    case groupProfile(group: GridSearchGroupResult)
    case experienceProfile(id: UUID, action: ViewerUri.ExperienceAction)
    case chatConfirmation(PendingViewerChatCommand)
    case parcelDetails(ViewerUriParcelDetails)
    case objectDetails(ViewerUriObjectDetails)
}

/// Central router mapping every `ViewerUri` and `InlineChatLinkSpan` to
/// Linkpoint's guarded stores and presentation sheets.
@MainActor
@Observable
final class ViewerUriRouter {
    /// Active `chat` URI awaiting explicit user confirmation before sending.
    private(set) var pendingChatCommand: PendingViewerChatCommand?

    /// Active group profile sheet hydrated through `TeleportStore`.
    private(set) var presentedGroupProfile: ViewerUriGroupProfilePresentation?

    /// Active experience profile sheet hydrated through `ExperienceCacheStore`.
    private(set) var presentedExperienceProfile: ViewerUriExperienceProfilePresentation?

    /// Active informational detail sheet for `parcel` or `objectim` URIs.
    private(set) var presentedDetail: ViewerUriDetailPresentation?

    init() {}

    // MARK: - Pure route resolution

    static func resolveRoute(
        for uri: ViewerUri,
        rawUrl: String? = nil,
        residentNameResolver: (UUID) -> String? = { _ in nil },
        groupNameResolver: (UUID) -> String? = { _ in nil }
    ) -> ViewerUriRoute {
        switch uri {
        case .teleport(let dest):
            let url = rawUrl ?? "secondlife:///app/teleport/\(dest.toCoordinatePath())"
            return .externalSlurl(url)

        case .worldmap(let dest):
            let url = rawUrl ?? "secondlife:///app/worldmap/\(dest.toCoordinatePath())"
            return .externalSlurl(url)

        case .agent(let id, let action):
            let resolved = nonEmpty(residentNameResolver(id)) ?? "Resident"
            if action == .im {
                return .instantMessage(partnerId: id, partnerName: resolved)
            }
            return .residentProfile(id: id, name: resolved)

        case .group(let id, _):
            let resolved = nonEmpty(groupNameResolver(id)) ?? "Group"
            return .groupProfile(group: GridSearchGroupResult(id: id, name: resolved))

        case .experience(let id, let action):
            return .experienceProfile(id: id, action: action)

        case .chat(let channel, let message):
            return .chatConfirmation(PendingViewerChatCommand(channel: channel, message: message))

        case .parcel(let id, let action):
            return .parcelDetails(
                ViewerUriParcelDetails(
                    parcelId: id,
                    action: action,
                    fallbackMessage: "Live parcel details are unavailable for this link."
                )
            )

        case .objectIm(let id, let name, let ownerId, let groupOwned, let slurl):
            let ownerName = ownerId.flatMap { owner in
                groupOwned ? nonEmpty(groupNameResolver(owner)) : nonEmpty(residentNameResolver(owner))
            }
            let destination = slurl.flatMap { SlurlParser.parse($0) }
            return .objectDetails(
                ViewerUriObjectDetails(
                    objectId: id,
                    name: nonEmpty(name),
                    ownerId: ownerId,
                    ownerName: ownerName,
                    groupOwned: groupOwned,
                    slurl: nonEmpty(slurl),
                    destination: destination,
                    fallbackMessage: "Direct object inspection is not supported from chat links. Parsed metadata is shown below."
                )
            )
        }
    }

    // MARK: - Cached name & display label helpers

    static func cachedResidentName(
        for id: UUID,
        socialChatStore: SocialChatStore
    ) -> String? {
        nonEmpty(socialChatStore.resolveViewerUriAgentName(for: id))
    }

    static func cachedGroupName(
        for id: UUID,
        socialChatStore: SocialChatStore,
        teleportStore: TeleportStore
    ) -> String? {
        if let cached = teleportStore.cachedGroupProfile(groupId: id),
           let name = nonEmpty(cached.name) {
            return name
        }
        if let resolved = nonEmpty(socialChatStore.resolvedGroupNames[id]) {
            return resolved
        }
        if let membership = socialChatStore.groupMemberships.first(where: { $0.id == id }),
           let name = nonEmpty(membership.name) {
            return name
        }
        return nil
    }

    /// Returns a cached human-readable name for `agent` or `group` links when available.
    func cachedEntityLabel(
        for span: InlineChatLinkSpan,
        socialChatStore: SocialChatStore,
        teleportStore: TeleportStore
    ) -> String? {
        guard case .viewerUri(let uri) = span.kind else { return nil }
        switch uri {
        case .agent(let id, _):
            return Self.cachedResidentName(for: id, socialChatStore: socialChatStore)
        case .group(let id, _):
            return Self.cachedGroupName(
                for: id,
                socialChatStore: socialChatStore,
                teleportStore: teleportStore
            )
        case .teleport, .worldmap, .parcel, .chat, .objectIm:
            return nil
        }
    }

    // MARK: - Dispatch

    /// Dispatches any `InlineChatLinkSpan` (SLURL, web URL, or Viewer URI)
    /// through the single safety policy: never auto-teleports, never opens
    /// Safari directly, and never sends chat commands without confirmation.
    func openInlineLink(
        _ span: InlineChatLinkSpan,
        senderName: String?,
        body: String,
        socialChatStore: SocialChatStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore
    ) {
        guard let route = InlineChatLinkParser.tapRoute(for: span) else { return }
        switch route {
        case .slurlConfirmation(let url):
            _ = lifecycleStore.handleExternalSlurl(url)
        case .webCaution:
            _ = socialChatStore.openWebLinkCaution(
                span: span,
                senderName: senderName,
                body: body
            )
        case .viewerUri(let uri):
            _ = open(
                uri,
                rawUrl: span.url,
                socialChatStore: socialChatStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore
            )
        }
    }

    /// Dispatches a parsed `ViewerUri` to the corresponding app store entry point.
    @discardableResult
    func open(
        _ uri: ViewerUri,
        rawUrl: String? = nil,
        socialChatStore: SocialChatStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore
    ) -> ViewerUriRoute {
        let route = Self.resolveRoute(
            for: uri,
            rawUrl: rawUrl,
            residentNameResolver: { id in
                Self.cachedResidentName(for: id, socialChatStore: socialChatStore)
            },
            groupNameResolver: { id in
                Self.cachedGroupName(
                    for: id,
                    socialChatStore: socialChatStore,
                    teleportStore: teleportStore
                )
            }
        )

        switch route {
        case .externalSlurl(let url):
            _ = lifecycleStore.handleExternalSlurl(url)

        case .residentProfile(let id, let name):
            socialChatStore.openProfile(id: id, name: name)

        case .instantMessage(let partnerId, let partnerName):
            socialChatStore.openIm(partnerId: partnerId, partnerName: partnerName)

        case .groupProfile(let group):
            presentAndHydrateGroupProfile(group, forceRefresh: false, teleportStore: teleportStore)

        case .experienceProfile(let id, let action):
            presentedExperienceProfile = ViewerUriExperienceProfilePresentation(
                experienceId: id,
                action: action
            )

        case .chatConfirmation(let command):
            pendingChatCommand = command

        case .parcelDetails(var details):
            if teleportStore.isSessionConnected {
                details.isLoading = true
                presentedDetail = .parcel(details)
                let seedPlace = GridSearchPlaceResult(
                    id: details.parcelId.uuidString,
                    name: details.name ?? "",
                    simName: ""
                )
                teleportStore.fetchPlaceDetails(for: seedPlace) { [weak self] resolved in
                    guard let self else { return }
                    guard case .parcel(var active) = self.presentedDetail,
                          active.parcelId == details.parcelId else { return }
                    active.isLoading = false
                    if let resolved {
                        active.name = Self.nonEmpty(resolved.name) ?? active.name
                        active.regionName = Self.nonEmpty(resolved.simName) ?? active.regionName
                        active.descriptionText = Self.nonEmpty(resolved.description) ?? active.descriptionText
                        let coords = resolved.directoryCoords
                        if let simName = active.regionName, coords.hasPosition {
                            active.slurl = SlurlDestination(
                                region: simName,
                                x: Int(coords.localX),
                                y: Int(coords.localY),
                                z: Int(coords.localZ)
                            )
                        }
                        active.fallbackMessage = nil
                    } else {
                        active.fallbackMessage = "Live parcel details are unavailable for this link."
                    }
                    self.presentedDetail = .parcel(active)
                }
            } else {
                details.isLoading = false
                details.fallbackMessage = "Connect to a session to load live parcel details."
                presentedDetail = .parcel(details)
            }

        case .objectDetails(let details):
            presentedDetail = .objectIm(details)
        }

        return route
    }

    func retryGroupProfileHydration(using teleportStore: TeleportStore) {
        guard let active = presentedGroupProfile else { return }
        presentAndHydrateGroupProfile(active.group, forceRefresh: true, teleportStore: teleportStore)
    }

    func confirmPendingChatCommand(using socialChatStore: SocialChatStore) {
        guard let command = pendingChatCommand else { return }
        pendingChatCommand = nil
        socialChatStore.sendChatLine(
            command.message,
            speechRange: .say,
            channel: Int(command.channel)
        ) { _ in }
    }

    func dismissPendingChatCommand() {
        pendingChatCommand = nil
    }

    func dismissPresentedGroupProfile() {
        presentedGroupProfile = nil
    }

    func dismissPresentedExperienceProfile() {
        presentedExperienceProfile = nil
    }

    func dismissPresentedDetail() {
        presentedDetail = nil
    }

    func reset() {
        pendingChatCommand = nil
        presentedGroupProfile = nil
        presentedExperienceProfile = nil
        presentedDetail = nil
    }

    // MARK: - Private helpers

    private func presentAndHydrateGroupProfile(
        _ group: GridSearchGroupResult,
        forceRefresh: Bool,
        teleportStore: TeleportStore
    ) {
        if !forceRefresh, let cached = teleportStore.cachedGroupProfile(groupId: group.id) {
            presentedGroupProfile = ViewerUriGroupProfilePresentation(
                group: cached,
                isLoading: false,
                errorMessage: nil
            )
            return
        }

        presentedGroupProfile = ViewerUriGroupProfilePresentation(
            group: group,
            isLoading: true,
            errorMessage: nil
        )
        teleportStore.hydrateGroupProfile(group, forceRefresh: forceRefresh) { [weak self] result in
            guard let self else { return }
            guard self.presentedGroupProfile?.id == group.id else { return }
            switch result {
            case .success(let hydrated):
                self.presentedGroupProfile = ViewerUriGroupProfilePresentation(
                    group: hydrated,
                    isLoading: false,
                    errorMessage: nil
                )
            case .failure(let error):
                self.presentedGroupProfile = ViewerUriGroupProfilePresentation(
                    group: group,
                    isLoading: false,
                    errorMessage: error.localizedDescription
                )
            }
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
