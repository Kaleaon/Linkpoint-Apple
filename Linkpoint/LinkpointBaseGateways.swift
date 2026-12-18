// LinkpointBaseGateways.swift — Live `linkpoint_base.ViewerSession`
// implementations of `DirectorySearchGateway` and `ParcelAdminGateway`.
//
// Excluded from `LinkpointCore` in `Package.swift` because this file imports
// `linkpoint_base`. Registered in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import Foundation
import linkpoint_base

// MARK: - Live Directory Search & Group Enrollment Gateway

/// Live `linkpoint_base` implementation of `DirectorySearchGateway` backed by
/// `ViewerSession.searchPlaces`, `searchPeople`, `searchEvents`, `searchGroups`,
/// `requestParcelInfo`, `requestEventInfo`, `requestGroupProfileAsync`,
/// `joinGroup`, and `activateGroup`.
///
/// When the connected grid does not answer a directory query (e.g. stock OpenSim
/// without a search module, where `linkpoint_base` returns `nil`), this gateway
/// returns `.unsupported` so `SessionBridge` cleanly falls back to local session
/// caches without fabricating directory responses.
final class LinkpointBaseDirectorySearchGateway: DirectorySearchGateway {
    private let sessionProvider: @MainActor () -> ViewerSession?
    private let groupMembershipsProvider: @MainActor () -> [GroupMembership]

    // DirFindFlags bit values matching `linkpoint-base` `DirFindFlags` / `llqueryflags.h`.
    private static let groupsFlag: Int32 = 16
    private static let dwellSortFlag: Int32 = 1024
    private static let dateEventsFlag: Int32 = 32
    private static let includeAllMaturitiesFlag: Int32 = 16_777_216 | 33_554_432 | 67_108_864
    private static let parcelCategoryAny: Int32 = -1
    private static let eventCategoryAll: Int32 = 0
    private static let inspectorTimeoutMs: Int64 = Int64(MapSearchTeleportPolicy.inspectorTimeoutSeconds * 1000)
    private static let zeroUUIDString = "00000000-0000-0000-0000-000000000000"

    init(
        sessionProvider: @escaping @MainActor () -> ViewerSession?,
        groupMembershipsProvider: @escaping @MainActor () -> [GroupMembership] = { [] }
    ) {
        self.sessionProvider = sessionProvider
        self.groupMembershipsProvider = groupMembershipsProvider
    }

    var capabilityStatus: CapabilityAvailability { .available }

    func searchDirectory(
        tab: GridSearchTab,
        query: String,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        Task { @MainActor [sessionProvider, groupMembershipsProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }

            switch tab {
            case .places:
                do {
                    let flags = Self.dwellSortFlag | Self.includeAllMaturitiesFlag
                    guard let page = try await session.searchPlaces(
                        text: trimmed,
                        queryStart: 0,
                        category: Self.parcelCategoryAny,
                        flags: flags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [PlaceHit]) ?? []
                    let places = hits.map { hit in
                        GridSearchPlaceResult(
                            id: "\(hit.parcelId)",
                            name: hit.name,
                            simName: "",
                            dwell: hit.dwell
                        )
                    }
                    let note = places.isEmpty ? "No places found." : nil
                    completion(.live(GridSearchResultsPage(places: places, statusNote: note)))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .people:
                guard !trimmed.isEmpty else {
                    completion(.live(GridSearchResultsPage(statusNote: "Enter a resident name to search.")))
                    return
                }
                do {
                    guard let hits = try await session.searchPeople(
                        text: trimmed,
                        queryStart: 0
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let people = hits.map { hit in
                        let fullName = "\(hit.firstName) \(hit.lastName)"
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        return GridSearchPersonResult(
                            id: "\(hit.id)",
                            displayName: fullName.isEmpty ? "\(hit.id)" : fullName,
                            username: fullName,
                            isOnline: hit.online,
                            about: hit.group
                        )
                    }
                    let note = people.isEmpty ? "No residents found." : nil
                    completion(.live(GridSearchResultsPage(people: people, statusNote: note)))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .events:
                do {
                    let flags = Self.dateEventsFlag | Self.includeAllMaturitiesFlag
                    guard let page = try await session.searchEvents(
                        text: trimmed,
                        queryStart: 0,
                        day: "u",
                        category: Self.eventCategoryAll,
                        flags: flags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [EventHit]) ?? []
                    let events = hits.map { hit in
                        GridSearchEventResult(
                            id: UInt32(truncatingIfNeeded: hit.eventId),
                            name: hit.name,
                            dateText: hit.date,
                            simName: "",
                            flags: Int64(hit.flags)
                        )
                    }
                    let note = events.isEmpty ? "No events found." : nil
                    completion(.live(GridSearchResultsPage(events: events, statusNote: note)))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .groups:
                do {
                    let flags = Self.groupsFlag | Self.includeAllMaturitiesFlag
                    guard let page = try await session.searchGroups(
                        text: trimmed,
                        queryStart: 0,
                        flags: flags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let memberIds = Set(groupMembershipsProvider().map(\.id))
                    let hits = (page.hits as? [GroupHit]) ?? []
                    let groups: [GridSearchGroupResult] = hits.compactMap { hit in
                        guard let groupId = UUID(uuidString: "\(hit.groupId)") else {
                            return nil
                        }
                        return GridSearchGroupResult(
                            id: groupId,
                            name: hit.groupName,
                            charter: "",
                            memberCount: max(0, Int(hit.members)),
                            roleCount: 0,
                            openEnrollment: false,
                            membershipFee: 0,
                            isMember: memberIds.contains(groupId)
                        )
                    }
                    let note = groups.isEmpty ? "No groups found." : nil
                    completion(.live(GridSearchResultsPage(groups: groups, statusNote: note)))
                } catch {
                    completion(.failed(error.localizedDescription))
                }
            }
        }
    }

    func fetchPlaceDetails(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let coreParcelId = Uuid.companion.parse(text: parcelId.uuidString.lowercased()) else {
            completion(.failed("Invalid parcel identifier."))
            return
        }
        Task { @MainActor [sessionProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            var completed = false
            let finish: @MainActor (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void = { outcome in
                guard !completed else { return }
                completed = true
                completion(outcome)
            }
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                guard !Task.isCancelled else { return }
                finish(.failed("Parcel details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."))
            }
            do {
                guard let info = try await session.requestParcelInfo(parcelId: coreParcelId) else {
                    timeoutTask.cancel()
                    finish(.unsupported)
                    return
                }
                timeoutTask.cancel()
                let place = GridSearchPlaceResult(
                    id: "\(info.parcelId)",
                    name: info.name,
                    description: info.desc,
                    simName: info.simName,
                    globalX: Double(info.globalX),
                    globalY: Double(info.globalY),
                    globalZ: Double(info.globalZ),
                    flags: Int64(info.flags),
                    dwell: info.dwell,
                    area: max(0, Int(info.actualArea))
                )
                finish(.live(place))
            } catch {
                timeoutTask.cancel()
                finish(.failed(error.localizedDescription))
            }
        }
    }

    func fetchEventDetails(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        Task { @MainActor [sessionProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            var completed = false
            let finish: @MainActor (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void = { outcome in
                guard !completed else { return }
                completed = true
                completion(outcome)
            }
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                guard !Task.isCancelled else { return }
                finish(.failed("Event details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."))
            }
            do {
                guard let info = try await session.requestEventInfo(eventId: Int64(eventId)) else {
                    timeoutTask.cancel()
                    finish(.unsupported)
                    return
                }
                timeoutTask.cancel()
                let event = GridSearchEventResult(
                    id: UInt32(truncatingIfNeeded: info.eventId),
                    name: info.name,
                    category: info.category.isEmpty ? "General" : info.category,
                    dateText: info.date,
                    durationMinutes: max(0, Int(info.duration)),
                    coverAmount: info.cover > 0 ? max(0, Int(info.amount)) : 0,
                    description: info.desc,
                    simName: info.simName,
                    globalX: info.globalX,
                    globalY: info.globalY,
                    globalZ: info.globalZ,
                    flags: Int64(info.eventFlags)
                )
                finish(.live(event))
            } catch {
                timeoutTask.cancel()
                finish(.failed(error.localizedDescription))
            }
        }
    }

    func joinGroup(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
            completion(.failed("Invalid group identifier."))
            return
        }
        Task { @MainActor [sessionProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            do {
                guard let joined = try await session.joinGroupAsync(
                    groupId: coreGroupId,
                    timeoutMs: Self.inspectorTimeoutMs
                ) else {
                    completion(.failed("Group join request timed out."))
                    return
                }
                completion(.live(joined.boolValue))
            } catch {
                completion(.failed(error.localizedDescription))
            }
        }
    }

    func activateGroupTag(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
            completion(.failed("Invalid group identifier."))
            return
        }
        Task { @MainActor [sessionProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            session.activateGroup(groupId: coreGroupId)
            completion(.live(true))
        }
    }

    func fetchPlaceDetail(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        fetchPlaceDetails(parcelId: parcelId, hasSession: hasSession, completion: completion)
    }

    func fetchParcelInfo(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        fetchPlaceDetails(parcelId: parcelId, hasSession: hasSession, completion: completion)
    }

    func fetchEventDetail(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        fetchEventDetails(eventId: eventId, hasSession: hasSession, completion: completion)
    }

    func fetchEventInfo(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        fetchEventDetails(eventId: eventId, hasSession: hasSession, completion: completion)
    }

    func fetchGroupProfile(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
            completion(.failed("Invalid group identifier."))
            return
        }
        Task { @MainActor [sessionProvider, groupMembershipsProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            do {
                guard let profile = try await session.requestGroupProfileAsync(
                    groupId: coreGroupId,
                    timeoutMs: Self.inspectorTimeoutMs
                ) else {
                    completion(.unsupported)
                    return
                }
                let memberIds = Set(groupMembershipsProvider().map(\.id))
                let resolvedId = UUID(uuidString: "\(profile.id)") ?? groupId
                let insigniaId = profile.insigniaId.flatMap { Self.nonZeroUUID(from: "\($0)") }
                let founderId = Self.nonZeroUUID(from: "\(profile.founderId)")
                let founderName = founderId != nil ? session.nameOf(id: profile.founderId) : nil
                let group = GridSearchGroupResult(
                    id: resolvedId,
                    name: profile.name,
                    charter: profile.charter,
                    memberCount: Int(profile.memberCount),
                    roleCount: Int(profile.roleCount),
                    openEnrollment: profile.openEnrollment,
                    membershipFee: Int(profile.membershipFee),
                    isMember: memberIds.contains(resolvedId),
                    memberTitle: profile.memberTitle,
                    insigniaId: insigniaId,
                    founderId: founderId,
                    founderName: founderName
                )
                completion(.live(group))
            } catch {
                completion(.failed(error.localizedDescription))
            }
        }
    }

    private static func nonZeroUUID(from text: String) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed != zeroUUIDString else { return nil }
        return UUID(uuidString: trimmed)
    }
}

// MARK: - Live Parcel Administration Gateway

/// Live `linkpoint_base` implementation of `ParcelAdminGateway`.
///
/// Always verifies authorization with `ParcelAdminGatingPolicy.canPerform`
/// before dispatching any parcel mutation. When the pinned `linkpoint_base`
/// build has not yet exported a parcel mutation verb, returns `.unsupported`
/// honestly without faking simulator confirmation.
final class LinkpointBaseParcelAdminGateway: ParcelAdminGateway {
    /// Exported Objective-C selectors from `ViewerSession` (aligned with `SessionBridge.probeBaseCapabilities`).
    static let updateParcelPropertiesSelector =
        "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:"
    static let updateParcelPropertiesWithSaleSelector =
        "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:"
    static let updateParcelPropertiesExtendedSelector =
        "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:landingType:userLocationX:userLocationY:userLocationZ:userLookAtX:userLookAtY:userLookAtZ:otherCleanTime:passPrice:passHours:"
    static let updateParcelAccessListSelector =
        "updateParcelAccessListLocalId:isBanList:entries:"
    static let requestParcelAccessListSelector =
        "requestParcelAccessListLocalId:timeoutMs:completionHandler:"
    static let returnParcelObjectsSelector =
        "returnParcelObjectsLocalId:returnType:"
    static let freezeUserSelectors = [
        "freezeUserLocalId:targetId:freeze:",
        "freezeUserTargetId:freeze:",
        "freezeUserAgentId:freeze:",
        "freezeAvatarTargetId:freeze:",
    ]
    static let ejectUserSelectors = [
        "ejectUserLocalId:targetId:ban:",
        "ejectUserTargetId:ban:",
        "ejectUserAgentId:ban:",
        "ejectAvatarTargetId:ban:",
    ]
    static let requestEstateCovenantTimeoutSelector =
        "requestEstateCovenantTimeoutMs:completionHandler:"
    static let requestEstateCovenantSelector =
        "requestEstateCovenantWithCompletionHandler:"
    static let requestEstateCovenantSyncSelector =
        "requestEstateCovenant"
    static let buyParcelSelector =
        "buyParcelLocalId:forGroup:groupId:removeContribution:parcelArea:parcelPrice:"
    static let deedParcelSelector =
        "deedParcelToGroupLocalId:groupId:contributeWithDeed:"
    static let abandonParcelSelector =
        "abandonParcelLocalId:"

    // Second Life `llparcel.h` ReturnType bitmask values.
    private static let returnTypeOwner: Int32 = 1 << 1
    private static let returnTypeGroup: Int32 = 1 << 2
    private static let returnTypeOther: Int32 = 1 << 3

    private let sessionProvider: () -> ViewerSession?

    private static let requestAccessListSelector = NSSelectorFromString(
        "requestParcelAccessListLocalId:isBanList:"
    )

    private typealias UpdateParcelPropertiesWithSaleIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        NSString,
        NSString,
        NSString,
        NSString,
        Int32,
        Int32,
        AnyObject
    ) -> ObjCBool

    private typealias UpdateParcelPropertiesExtendedIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        NSString,
        NSString,
        NSString,
        NSString,
        Int32,
        Int32,
        Float,
        Float,
        Float,
        Float,
        Float,
        Float,
        Int32,
        Int32,
        Float
    ) -> ObjCBool

    private typealias ModerateUserWithLocalIdIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        AnyObject,
        ObjCBool
    ) -> ObjCBool

    private typealias ModerateUserIMP = @convention(c) (
        AnyObject,
        Selector,
        AnyObject,
        ObjCBool
    ) -> ObjCBool

    private typealias RequestAccessListIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        ObjCBool
    ) -> ObjCBool

    private typealias RequestCovenantTimeoutIMP = @convention(c) (
        AnyObject,
        Selector,
        Int64,
        @escaping (AnyObject?, NSError?) -> Void
    ) -> Void

    private typealias RequestCovenantCompletionIMP = @convention(c) (
        AnyObject,
        Selector,
        @escaping (AnyObject?, NSError?) -> Void
    ) -> Void

    private typealias RequestCovenantSyncIMP = @convention(c) (
        AnyObject,
        Selector
    ) -> AnyObject?

    private typealias BuyParcelIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        ObjCBool,
        AnyObject?,
        ObjCBool,
        Int32,
        Int32
    ) -> ObjCBool

    private typealias DeedParcelIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        AnyObject,
        ObjCBool
    ) -> ObjCBool

    private typealias AbandonParcelIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32
    ) -> ObjCBool

    init(sessionProvider: @escaping () -> ViewerSession?) {
        self.sessionProvider = sessionProvider
    }

    var capabilityStatus: CapabilityAvailability {
        guard let session = sessionProvider() as NSObject? else { return .unavailable }
        if session.responds(to: NSSelectorFromString(Self.updateParcelPropertiesSelector))
            || session.responds(to: NSSelectorFromString(Self.updateParcelPropertiesWithSaleSelector))
            || session.responds(to: NSSelectorFromString(Self.updateParcelPropertiesExtendedSelector))
            || session.responds(to: NSSelectorFromString(Self.updateParcelAccessListSelector))
            || session.responds(to: NSSelectorFromString(Self.returnParcelObjectsSelector))
            || session.responds(to: NSSelectorFromString(Self.buyParcelSelector))
            || session.responds(to: NSSelectorFromString(Self.deedParcelSelector))
            || session.responds(to: NSSelectorFromString(Self.abandonParcelSelector))
            || Self.freezeUserSelectors.contains(where: { session.responds(to: NSSelectorFromString($0)) })
            || Self.ejectUserSelectors.contains(where: { session.responds(to: NSSelectorFromString($0)) }) {
            return .available
        }
        return .pendingBase
    }

    func updateParcelProperties(
        _ request: ParcelPropertiesUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        let includesSaleFields = request.updatesSaleInfo
            || request.salePrice != nil
            || request.authorizedBuyerId != nil

        if includesSaleFields {
            let saleSel = NSSelectorFromString(Self.updateParcelPropertiesWithSaleSelector)
            guard obj.responds(to: saleSel),
                  let imp = obj.method(for: saleSel)
            else {
                return .unsupported(
                    "Parcel sale mutation verbs are not yet exported by this linkpoint-base build."
                )
            }
            let authBuyerCore: Uuid
            if let buyerId = request.authorizedBuyerId,
               let parsed = Uuid.companion.parse(text: buyerId.uuidString) {
                authBuyerCore = parsed
            } else {
                authBuyerCore = Uuid.companion.ZERO
            }
            let fn = unsafeBitCast(imp, to: UpdateParcelPropertiesWithSaleIMP.self)
            let sent = fn(
                obj,
                saleSel,
                Int32(request.parcelLocalId),
                request.name as NSString,
                request.descriptionText as NSString,
                request.musicUrl as NSString,
                request.mediaUrl as NSString,
                Int32(request.flags ?? 0),
                Int32(max(0, request.salePrice ?? 0)),
                authBuyerCore as AnyObject
            )
            return sent.boolValue ? .sent : .failed("Failed to send parcel sale update to simulator.")
        }

        if request.updatesExtendedOptions {
            let extendedSel = NSSelectorFromString(Self.updateParcelPropertiesExtendedSelector)
            guard obj.responds(to: extendedSel),
                  let imp = obj.method(for: extendedSel)
            else {
                return .unsupported(
                    "Parcel landing, auto-return, and access pass updates are not yet exported by this linkpoint-base build."
                )
            }
            let location = request.userLocation ?? .zero
            let lookAt = request.userLookAt ?? .zero
            let fn = unsafeBitCast(imp, to: UpdateParcelPropertiesExtendedIMP.self)
            let sent = fn(
                obj,
                extendedSel,
                Int32(request.parcelLocalId),
                request.name as NSString,
                request.descriptionText as NSString,
                request.musicUrl as NSString,
                request.mediaUrl as NSString,
                Int32(request.flags ?? 0),
                Int32(request.landingTypeCode ?? 0),
                Float(location.x),
                Float(location.y),
                Float(location.z),
                Float(lookAt.x),
                Float(lookAt.y),
                Float(lookAt.z),
                Int32(max(0, request.otherCleanTime ?? 0)),
                Int32(max(0, request.passPrice ?? 0)),
                Float(max(0, request.passHours ?? 0))
            )
            return sent.boolValue ? .sent : .failed("Failed to send parcel options update to simulator.")
        }

        if obj.responds(to: NSSelectorFromString(Self.updateParcelPropertiesSelector)) {
            let sent = session.updateParcelProperties(
                localId: Int32(request.parcelLocalId),
                name: request.name,
                description: request.descriptionText,
                musicUrl: request.musicUrl,
                mediaUrl: request.mediaUrl,
                flags: Int32(request.flags ?? 0)
            )
            return sent ? .sent : .failed("Failed to send parcel property update to simulator.")
        }

        let saleSel = NSSelectorFromString(Self.updateParcelPropertiesWithSaleSelector)
        if obj.responds(to: saleSel), let imp = obj.method(for: saleSel) {
            let fn = unsafeBitCast(imp, to: UpdateParcelPropertiesWithSaleIMP.self)
            let sent = fn(
                obj,
                saleSel,
                Int32(request.parcelLocalId),
                request.name as NSString,
                request.descriptionText as NSString,
                request.musicUrl as NSString,
                request.mediaUrl as NSString,
                Int32(request.flags ?? 0),
                0,
                Uuid.companion.ZERO as AnyObject
            )
            return sent.boolValue ? .sent : .failed("Failed to send parcel property update to simulator.")
        }

        return .unsupported(
            "Parcel property mutation verbs are not yet exported by this linkpoint-base build."
        )
    }

    func updateParcelAccessList(
        _ request: ParcelAccessListUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.updateParcelAccessListSelector)) else {
            return .unsupported(
                "Parcel access-list mutation verbs are not yet exported by this linkpoint-base build."
            )
        }
        let coreEntries = request.entryIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
        let sent = session.updateParcelAccessList(
            localId: Int32(request.parcelLocalId),
            isBanList: request.isBanList,
            entries: coreEntries
        )
        return sent ? .sent : .failed("Failed to send parcel access-list update to simulator.")
    }

    func returnParcelObjects(
        _ request: ParcelReturnObjectsRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.mode.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.returnParcelObjectsSelector)) else {
            return .unsupported(
                "Parcel object return verbs are not yet exported by this linkpoint-base build."
            )
        }
        let returnType: Int32
        switch request.mode {
        case .nonGroup:
            returnType = Self.returnTypeOther
        case .groupOwned:
            returnType = Self.returnTypeGroup
        case .groupSet:
            returnType = Self.returnTypeOwner
        }
        let sent = session.returnParcelObjects(
            localId: Int32(request.parcelLocalId),
            returnType: returnType
        )
        return sent ? .sent : .failed("Failed to send parcel object return request to simulator.")
    }

    func requestParcelAccessList(
        parcelLocalId: Int,
        isBanList: Bool,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        guard session.responds(to: Self.requestAccessListSelector),
              let imp = session.method(for: Self.requestAccessListSelector) else {
            return .unsupported(
                "Parcel access-list request verbs are not yet exported by this linkpoint-base build."
            )
        }
        let invoke = unsafeBitCast(imp, to: RequestAccessListIMP.self)
        let sent = invoke(
            session,
            Self.requestAccessListSelector,
            Int32(truncatingIfNeeded: parcelLocalId),
            ObjCBool(isBanList)
        ).boolValue
        return sent ? .sent : .failed("Failed to request parcel access list from simulator.")
    }

    func requestEstateCovenant(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelCovenantGatewayOutcome {
        _ = parcelLocalId
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }

        let timeoutSel = NSSelectorFromString(Self.requestEstateCovenantTimeoutSelector)
        if session.responds(to: timeoutSel), let imp = session.method(for: timeoutSel) {
            let invoke = unsafeBitCast(imp, to: RequestCovenantTimeoutIMP.self)
            return await withCheckedContinuation { continuation in
                invoke(
                    session,
                    timeoutSel,
                    Int64(BuyLandCovenantPurchaseErrorPolicy.covenantReplyTimeoutMs)
                ) { rawReply, error in
                    if let error {
                        continuation.resume(returning: .failed(error.localizedDescription))
                    } else if let obj = rawReply as? NSObject {
                        continuation.resume(returning: .loaded(Self.parseCovenantReply(obj)))
                    } else {
                        continuation.resume(returning: .loaded(ParcelCovenantReply()))
                    }
                }
            }
        }

        let completionSel = NSSelectorFromString(Self.requestEstateCovenantSelector)
        if session.responds(to: completionSel), let imp = session.method(for: completionSel) {
            let invoke = unsafeBitCast(imp, to: RequestCovenantCompletionIMP.self)
            return await withCheckedContinuation { continuation in
                invoke(session, completionSel) { rawReply, error in
                    if let error {
                        continuation.resume(returning: .failed(error.localizedDescription))
                    } else if let obj = rawReply as? NSObject {
                        continuation.resume(returning: .loaded(Self.parseCovenantReply(obj)))
                    } else {
                        continuation.resume(returning: .loaded(ParcelCovenantReply()))
                    }
                }
            }
        }

        let syncSel = NSSelectorFromString(Self.requestEstateCovenantSyncSelector)
        if session.responds(to: syncSel), let imp = session.method(for: syncSel) {
            let invoke = unsafeBitCast(imp, to: RequestCovenantSyncIMP.self)
            if let obj = invoke(session, syncSel) as? NSObject {
                return .loaded(Self.parseCovenantReply(obj))
            }
            return .loaded(ParcelCovenantReply())
        }

        return .unsupported(
            "Estate covenant request verbs are not yet exported by this linkpoint-base build."
        )
    }

    func buyParcel(
        _ request: ParcelBuyRequest,
        groups: [ParcelAdminGroup],
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        if request.forGroup,
           !ParcelAdminGatingPolicy.canBuyForGroup(groupId: request.groupId, groups: groups) {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        let sel = NSSelectorFromString(Self.buyParcelSelector)
        guard session.responds(to: sel), let imp = session.method(for: sel) else {
            return .unsupported(
                "Parcel purchase verbs are not yet exported by this linkpoint-base build."
            )
        }
        let coreGroupId: AnyObject? = request.groupId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
        let invoke = unsafeBitCast(imp, to: BuyParcelIMP.self)
        let sent = invoke(
            session,
            sel,
            Int32(truncatingIfNeeded: request.parcelLocalId),
            ObjCBool(request.forGroup),
            coreGroupId,
            ObjCBool(request.removeContribution),
            Int32(truncatingIfNeeded: request.parcelArea),
            Int32(truncatingIfNeeded: request.parcelPrice)
        ).boolValue
        return sent ? .sent : .failed("Failed to send parcel purchase request to simulator.")
    }

    func deedParcel(
        _ request: ParcelDeedRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.deedToGroup) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        let sel = NSSelectorFromString(Self.deedParcelSelector)
        guard session.responds(to: sel), let imp = session.method(for: sel) else {
            return .unsupported(
                "Parcel deeding verbs are not yet exported by this linkpoint-base build."
            )
        }
        guard let coreGroupId = Uuid.companion.parse(text: request.groupId.uuidString) else {
            return .failed("Invalid target group ID for parcel deed.")
        }
        let invoke = unsafeBitCast(imp, to: DeedParcelIMP.self)
        let sent = invoke(
            session,
            sel,
            Int32(truncatingIfNeeded: request.parcelLocalId),
            coreGroupId,
            ObjCBool(request.contributeWithDeed)
        ).boolValue
        return sent ? .sent : .failed("Failed to send parcel deed request to simulator.")
    }

    func abandonParcel(
        _ request: ParcelAbandonRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.abandonLand) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        let sel = NSSelectorFromString(Self.abandonParcelSelector)
        guard session.responds(to: sel), let imp = session.method(for: sel) else {
            return .unsupported(
                "Parcel abandonment verbs are not yet exported by this linkpoint-base build."
            )
        }
        let invoke = unsafeBitCast(imp, to: AbandonParcelIMP.self)
        let sent = invoke(
            session,
            sel,
            Int32(truncatingIfNeeded: request.parcelLocalId)
        ).boolValue
        return sent ? .sent : .failed("Failed to send parcel abandon request to simulator.")
    }

    func freezeUser(
        _ request: ParcelUserModerationRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.landAdmin) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        return invokeUserModeration(
            selectors: Self.freezeUserSelectors,
            on: session,
            request: request,
            unsupportedMessage: "Freezing residents is not supported by this linkpoint-base build.",
            failureMessage: "Failed to send freeze command to simulator."
        )
    }

    func ejectUser(
        _ request: ParcelUserModerationRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.landAdmin) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        return invokeUserModeration(
            selectors: Self.ejectUserSelectors,
            on: session,
            request: request,
            unsupportedMessage: "Ejecting residents is not supported by this linkpoint-base build.",
            failureMessage: "Failed to send eject command to simulator."
        )
    }

    private func invokeUserModeration(
        selectors: [String],
        on session: NSObject,
        request: ParcelUserModerationRequest,
        unsupportedMessage: String,
        failureMessage: String
    ) -> ParcelAdminGatewayOutcome {
        guard let coreTargetId = Uuid.companion.parse(text: request.targetId.uuidString) else {
            return .failed("Resident UUID is invalid.")
        }
        for selectorName in selectors {
            let sel = NSSelectorFromString(selectorName)
            guard session.responds(to: sel), let imp = session.method(for: sel) else {
                continue
            }
            let sent: ObjCBool
            if selectorName.contains("LocalId:") {
                let fn = unsafeBitCast(imp, to: ModerateUserWithLocalIdIMP.self)
                sent = fn(
                    session,
                    sel,
                    Int32(truncatingIfNeeded: request.parcelLocalId),
                    coreTargetId as AnyObject,
                    ObjCBool(request.flag)
                )
            } else {
                let fn = unsafeBitCast(imp, to: ModerateUserIMP.self)
                sent = fn(
                    session,
                    sel,
                    coreTargetId as AnyObject,
                    ObjCBool(request.flag)
                )
            }
            return sent.boolValue ? .sent : .failed(failureMessage)
        }
        return .unsupported(unsupportedMessage)
    }

    private static func parseCovenantReply(_ obj: NSObject) -> ParcelCovenantReply {
        func stringProp(_ keys: [String]) -> String? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let value = obj.value(forKey: key) as? String {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }
        func uuidProp(_ keys: [String]) -> UUID? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                guard let raw = obj.value(forKey: key) else { continue }
                let text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
                if let parsed = UUID(uuidString: text) { return parsed }
            }
            return nil
        }
        func int64Prop(_ keys: [String]) -> Int64? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let number = obj.value(forKey: key) as? NSNumber {
                    return number.int64Value
                }
            }
            return nil
        }
        return ParcelCovenantReply(
            covenantId: uuidProp(["covenantId", "covenantID", "id"]),
            covenantText: stringProp(["covenantText", "text", "body"]) ?? "",
            estateName: stringProp(["estateName", "estate"]) ?? "",
            estateOwnerName: stringProp(["estateOwnerName", "ownerName"]),
            updatedTimestamp: int64Prop(["covenantTimestamp", "updatedTimestamp", "timestamp"])
        )
    }
}
