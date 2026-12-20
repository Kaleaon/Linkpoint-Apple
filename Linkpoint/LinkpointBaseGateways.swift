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
        searchDirectory(
            request: GridSearchRequest(tab: tab, query: query),
            hasSession: hasSession,
            completion: completion
        )
    }

    func searchDirectory(
        request: GridSearchRequest,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        let trimmed = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryStart = max(0, request.queryStart)
        let pageSize = request.tab.pageSize

        Task { @MainActor [sessionProvider, groupMembershipsProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }

            switch request.tab {
            case .places:
                do {
                    guard let page = try await session.searchPlaces(
                        text: trimmed,
                        queryStart: Int32(queryStart),
                        category: request.parcelCategory.rawValue,
                        flags: request.placesQueryFlags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [PlaceHit]) ?? []
                    let hasMore = page.hasMore || hits.count > pageSize
                    let places = hits.prefix(pageSize).map { hit in
                        GridSearchPlaceResult(
                            id: "\(hit.parcelId)",
                            name: hit.name,
                            simName: "",
                            dwell: hit.dwell
                        )
                    }
                    let note = places.isEmpty ? "No places found." : nil
                    completion(.live(GridSearchResultsPage(
                        places: places,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .people:
                guard !trimmed.isEmpty else {
                    completion(.live(GridSearchResultsPage(
                        queryStart: queryStart,
                        statusNote: "Enter a resident name to search."
                    )))
                    return
                }
                do {
                    guard let hits = try await session.searchPeople(
                        text: trimmed,
                        queryStart: Int32(queryStart)
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hasMore = hits.count > pageSize
                    let people = hits.prefix(pageSize).map { hit in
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
                    completion(.live(GridSearchResultsPage(
                        people: people,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .events:
                do {
                    guard let page = try await session.searchEvents(
                        text: trimmed,
                        queryStart: Int32(queryStart),
                        day: request.eventDay.rawValue,
                        category: request.eventCategory.rawValue,
                        flags: request.eventsQueryFlags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [EventHit]) ?? []
                    let hasMore = page.hasMore || hits.count > pageSize
                    let events = hits.prefix(pageSize).map { hit in
                        GridSearchEventResult(
                            id: UInt32(truncatingIfNeeded: hit.eventId),
                            name: hit.name,
                            dateText: hit.date,
                            simName: "",
                            flags: Int64(hit.flags)
                        )
                    }
                    let note = events.isEmpty ? "No events found." : nil
                    completion(.live(GridSearchResultsPage(
                        events: events,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .groups:
                do {
                    guard let page = try await session.searchGroups(
                        text: trimmed,
                        queryStart: Int32(queryStart),
                        flags: request.groupsQueryFlags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let memberIds = Set(groupMembershipsProvider().map(\.id))
                    let hits = (page.hits as? [GroupHit]) ?? []
                    let hasMore = page.hasMore || hits.count > pageSize
                    let groups: [GridSearchGroupResult] = hits.prefix(pageSize).compactMap { hit in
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
                    completion(.live(GridSearchResultsPage(
                        groups: groups,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .classifieds:
                do {
                    guard let page = try await session.searchClassifieds(
                        text: trimmed,
                        queryStart: Int32(queryStart),
                        category: request.classifiedCategory.rawValue,
                        flags: request.classifiedsQueryFlags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [ClassifiedHit]) ?? []
                    let hasMore = page.hasMore || hits.count > pageSize
                    let classifieds: [GridSearchClassifiedResult] = hits.prefix(pageSize).compactMap { hit in
                        guard let classifiedId = UUID(uuidString: "\(hit.classifiedId)") else {
                            return nil
                        }
                        return GridSearchClassifiedResult(
                            id: classifiedId,
                            name: hit.name,
                            category: Int(request.classifiedCategory.rawValue),
                            classifiedFlags: Int(hit.classifiedFlags),
                            priceForListing: max(0, Int(hit.priceForListing)),
                            creationDate: hit.creationDate > 0 ? hit.creationDate : nil,
                            expirationDate: hit.expirationDate > 0 ? hit.expirationDate : nil
                        )
                    }
                    let note = classifieds.isEmpty ? "No classifieds found." : nil
                    completion(.live(GridSearchResultsPage(
                        classifieds: classifieds,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }

            case .landSales:
                do {
                    guard let page = try await session.searchLand(
                        queryStart: Int32(queryStart),
                        searchType: request.landType.rawValue,
                        price: Int32(request.landMaxPrice ?? 0),
                        area: Int32(request.landMinArea ?? 0),
                        flags: request.landQueryFlags
                    ) else {
                        completion(.unsupported)
                        return
                    }
                    let hits = (page.hits as? [LandHit]) ?? []
                    let hasMore = page.hasMore || hits.count > pageSize
                    let allLand = hits.prefix(pageSize).map { hit in
                        GridSearchLandSaleResult(
                            id: "\(hit.parcelId)",
                            name: hit.name,
                            salePrice: max(0, Int(hit.salePrice)),
                            area: max(0, Int(hit.actualArea)),
                            isAuction: hit.auction,
                            isForSale: hit.forSale
                        )
                    }
                    let filteredLand = trimmed.isEmpty
                        ? allLand
                        : allLand.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
                    let note = filteredLand.isEmpty ? "No land listings found." : nil
                    completion(.live(GridSearchResultsPage(
                        landSales: filteredLand,
                        queryStart: queryStart,
                        hasMorePages: hasMore,
                        statusNote: note
                    )))
                } catch {
                    completion(.failed(error.localizedDescription))
                }
            }
        }
    }

    func fetchClassifiedDetail(
        classifiedId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let coreId = Uuid.companion.parse(text: classifiedId.uuidString.lowercased()) else {
            completion(.failed("Invalid classified identifier."))
            return
        }
        Task { @MainActor [sessionProvider] in
            guard let session = sessionProvider() else {
                completion(.failed("Not connected to grid"))
                return
            }
            var completed = false
            let finish: @MainActor (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void = { outcome in
                guard !completed else { return }
                completed = true
                completion(outcome)
            }
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                guard !Task.isCancelled else { return }
                finish(.failed("Classified details timed out after \(Int(MapSearchTeleportPolicy.inspectorTimeoutSeconds)) seconds."))
            }
            do {
                guard let detail = try await session.requestClassifiedDetail(classifiedId: coreId) else {
                    timeoutTask.cancel()
                    finish(.unsupported)
                    return
                }
                timeoutTask.cancel()
                let resolvedId = classifiedId
                let parcelUuid = UUID(uuidString: "\(detail.parcelId)")
                let snapshotUuid = UUID(uuidString: "\(detail.snapshotId)")
                let classified = GridSearchClassifiedResult(
                    id: resolvedId,
                    name: detail.name,
                    description: detail.desc,
                    category: Int(detail.category),
                    classifiedFlags: Int(detail.classifiedFlags),
                    priceForListing: max(0, Int(detail.priceForListing)),
                    creationDate: detail.creationDate > 0 ? detail.creationDate : nil,
                    expirationDate: detail.expirationDate > 0 ? detail.expirationDate : nil,
                    simName: detail.simName,
                    parcelName: detail.parcelName,
                    parcelId: parcelUuid?.uuidString.lowercased() == Self.zeroUUIDString ? nil : parcelUuid,
                    snapshotId: snapshotUuid?.uuidString.lowercased() == Self.zeroUUIDString ? nil : snapshotUuid,
                    globalX: Double(detail.posGlobal.x),
                    globalY: Double(detail.posGlobal.y),
                    globalZ: Double(detail.posGlobal.z)
                )
                finish(.live(classified))
            } catch {
                timeoutTask.cancel()
                finish(.failed(error.localizedDescription))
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
                    founderName: founderName,
                    showInList: profile.showInList,
                    allowPublish: profile.allowPublish,
                    maturePublish: profile.maturePublish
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
    static let updateParcelAccessListSelector =
        "updateParcelAccessListLocalId:isBanList:entries:"
    static let requestParcelAccessListSelector =
        "requestParcelAccessListLocalId:timeoutMs:completionHandler:"
    static let returnParcelObjectsSelector =
        "returnParcelObjectsLocalId:returnType:"
    static let requestEstateCovenantTimeoutSelector =
        "requestEstateCovenantTimeoutMs:completionHandler:"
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

    private typealias RequestAccessListIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        ObjCBool
    ) -> ObjCBool

    init(sessionProvider: @escaping () -> ViewerSession?) {
        self.sessionProvider = sessionProvider
    }

    var capabilityStatus: CapabilityAvailability {
        guard let session = sessionProvider() as NSObject? else { return .unavailable }
        if session.responds(to: NSSelectorFromString(Self.updateParcelPropertiesSelector))
            || session.responds(to: NSSelectorFromString(Self.updateParcelPropertiesWithSaleSelector))
            || session.responds(to: NSSelectorFromString(Self.updateParcelAccessListSelector))
            || session.responds(to: NSSelectorFromString(Self.returnParcelObjectsSelector))
            || session.responds(to: NSSelectorFromString(Self.requestEstateCovenantTimeoutSelector))
            || session.responds(to: NSSelectorFromString(Self.buyParcelSelector))
            || session.responds(to: NSSelectorFromString(Self.deedParcelSelector))
            || session.responds(to: NSSelectorFromString(Self.abandonParcelSelector)) {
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
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.requestEstateCovenantTimeoutSelector)) else {
            return .unsupported(
                "Estate covenant request verbs are not yet exported by this linkpoint-base build."
            )
        }
        do {
            guard let info = try await session.requestEstateCovenant(
                timeoutMs: Int64(BuyLandCovenantPurchaseErrorPolicy.covenantReplyTimeoutMs)
            ) else {
                return .failed("Timed out waiting for estate covenant reply.")
            }
            return .loaded(Self.mapCovenantInfo(info))
        } catch {
            return .failed(error.localizedDescription)
        }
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
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.buyParcelSelector)) else {
            return .unsupported(
                "Parcel purchase verbs are not yet exported by this linkpoint-base build."
            )
        }
        let coreGroupId = request.groupId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
        let sent = session.buyParcel(
            localId: Int32(truncatingIfNeeded: request.parcelLocalId),
            forGroup: request.forGroup,
            groupId: coreGroupId,
            removeContribution: request.removeContribution,
            parcelArea: Int32(truncatingIfNeeded: request.parcelArea),
            parcelPrice: Int32(truncatingIfNeeded: request.parcelPrice)
        )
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
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.deedParcelSelector)) else {
            return .unsupported(
                "Parcel deeding verbs are not yet exported by this linkpoint-base build."
            )
        }
        guard let coreGroupId = Uuid.companion.parse(text: request.groupId.uuidString) else {
            return .failed("Invalid target group ID for parcel deed.")
        }
        let sent = session.deedParcelToGroup(
            localId: Int32(truncatingIfNeeded: request.parcelLocalId),
            groupId: coreGroupId,
            contributeWithDeed: request.contributeWithDeed
        )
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
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString(Self.abandonParcelSelector)) else {
            return .unsupported(
                "Parcel abandonment verbs are not yet exported by this linkpoint-base build."
            )
        }
        let sent = session.abandonParcel(
            localId: Int32(truncatingIfNeeded: request.parcelLocalId)
        )
        return sent ? .sent : .failed("Failed to send parcel abandon request to simulator.")
    }

    private static func mapCovenantInfo(_ info: EstateCovenantInfo) -> ParcelCovenantReply {
        let rawCovenantId = "\(info.covenantId)".trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedCovenantId = UUID(uuidString: rawCovenantId).flatMap {
            $0.uuidString == "00000000-0000-0000-0000-000000000000" ? nil : $0
        }
        let trimmedText = info.covenantText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEstateName = info.estateName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOwnerName = info.estateOwnerName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ownerName = (trimmedOwnerName?.isEmpty == false) ? trimmedOwnerName : nil
        let timestamp: Int64? = info.covenantTimestamp > 0 ? info.covenantTimestamp : nil
        return ParcelCovenantReply(
            covenantId: parsedCovenantId,
            covenantText: trimmedText,
            estateName: trimmedEstateName,
            estateOwnerName: ownerName,
            updatedTimestamp: timestamp
        )
    }
}

/// Live `RegionEstateGateway` backed by `linkpoint_base.ViewerSession`.
/// Probes exported Objective-C selectors at runtime so builds against older
/// `linkpoint_base` XCFrameworks compile cleanly and report `.unsupported(...)`
/// honestly instead of crashing.
final class LinkpointBaseRegionEstateGateway: RegionEstateGateway {
    static let requestRegionInfoSelector =
        "requestRegionInfoTimeoutMs:completionHandler:"
    static let sendEstateOwnerMessageSelector =
        "sendEstateOwnerMessageMethod:invoice:params:"
    static let requestLandStatSelector =
        "requestLandStatReportType:filter:timeoutMs:completionHandler:"

    private let sessionProvider: () -> ViewerSession?

    private typealias SendEstateOwnerMessageIMP = @convention(c) (
        AnyObject,
        Selector,
        NSString,
        AnyObject,
        NSArray
    ) -> ObjCBool

    private typealias RequestRegionInfoIMP = @convention(c) (
        AnyObject,
        Selector,
        Int64,
        @escaping (AnyObject?, NSError?) -> Void
    ) -> Void

    private typealias RequestLandStatIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        NSString,
        Int64,
        @escaping (NSArray?, NSError?) -> Void
    ) -> Void

    init(sessionProvider: @escaping () -> ViewerSession?) {
        self.sessionProvider = sessionProvider
    }

    var capabilityStatus: CapabilityAvailability {
        guard let session = sessionProvider() as NSObject? else { return .unavailable }
        if session.responds(to: NSSelectorFromString(Self.requestRegionInfoSelector))
            || session.responds(to: NSSelectorFromString(Self.sendEstateOwnerMessageSelector))
            || session.responds(to: NSSelectorFromString(Self.requestLandStatSelector)) {
            return .available
        }
        return .pendingBase
    }

    func requestRegionInfo(
        hasSession: Bool
    ) async -> RegionEstateInfoGatewayOutcome {
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        let sel = NSSelectorFromString(Self.requestRegionInfoSelector)
        guard obj.responds(to: sel), let imp = obj.method(for: sel) else {
            return .unsupported(
                "Region info requests are not yet exported by this linkpoint-base build."
            )
        }
        let fn = unsafeBitCast(imp, to: RequestRegionInfoIMP.self)
        let rawResult: (AnyObject?, NSError?) = await withCheckedContinuation { continuation in
            fn(obj, sel, 8_000) { info, error in
                continuation.resume(returning: (info, error))
            }
        }
        if let error = rawResult.1 {
            return .failed(error.localizedDescription)
        }
        guard let infoObj = rawResult.0 as? NSObject else {
            return .failed("Region info request timed out.")
        }
        return .loaded(Self.mapRegionEstateInfo(infoObj))
    }

    func sendEstateOwnerMessage(
        method: String,
        params: [String],
        authority: RegionEstateAuthorityContext,
        requiredAction: RegionEstateAction,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome {
        guard authority.canPerform(requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        let sel = NSSelectorFromString(Self.sendEstateOwnerMessageSelector)
        guard obj.responds(to: sel), let imp = obj.method(for: sel) else {
            return .unsupported(
                "Estate owner commands are not yet exported by this linkpoint-base build."
            )
        }
        let invoiceCore = Uuid.companion.parse(text: UUID().uuidString) ?? Uuid.companion.ZERO
        let fn = unsafeBitCast(imp, to: SendEstateOwnerMessageIMP.self)
        let sent = fn(obj, sel, method as NSString, invoiceCore, params as NSArray).boolValue
        return sent ? .sent : .failed("Failed to send estate command to simulator.")
    }

    func requestTopObjects(
        kind: TopObjectsKind,
        filter: String,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> TopObjectsGatewayOutcome {
        guard authority.canPerform(.queryTopObjects) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        let sel = NSSelectorFromString(Self.requestLandStatSelector)
        guard obj.responds(to: sel), let imp = obj.method(for: sel) else {
            return .unsupported(
                "Top Objects queries are not yet exported by this linkpoint-base build."
            )
        }
        let fn = unsafeBitCast(imp, to: RequestLandStatIMP.self)
        let rawResult: (NSArray?, NSError?) = await withCheckedContinuation { continuation in
            fn(obj, sel, Int32(kind.rawValue), filter as NSString, 8_000) { entries, error in
                continuation.resume(returning: (entries, error))
            }
        }
        if let error = rawResult.1 {
            return .failed(error.localizedDescription)
        }
        let mapped = (rawResult.0 ?? []).compactMap { item -> TopObjectEntry? in
            guard let itemObj = item as? NSObject else { return nil }
            return Self.mapTopObjectEntry(itemObj)
        }
        return .loaded(mapped)
    }

    func returnTopObjects(
        taskIds: [UUID],
        ownerId: UUID?,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome {
        let requiredAction: RegionEstateAction = ownerId != nil ? .returnTopObjectsByOwner : .returnTopObject
        guard authority.canPerform(requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() else {
            return .failed("Not connected to grid")
        }
        let obj = session as NSObject
        let sel = NSSelectorFromString(Self.sendEstateOwnerMessageSelector)
        guard obj.responds(to: sel), let imp = obj.method(for: sel) else {
            return .unsupported(
                "Top Objects return commands are not yet exported by this linkpoint-base build."
            )
        }
        let method: String
        let params: [String]
        if let ownerId {
            method = "simulatormessage"
            params = ["returnobjectsowner", ownerId.uuidString.lowercased()]
        } else {
            method = "simulatormessage"
            params = ["returnobjects"] + taskIds.map { $0.uuidString.lowercased() }
        }
        let invoiceCore = Uuid.companion.parse(text: UUID().uuidString) ?? Uuid.companion.ZERO
        let fn = unsafeBitCast(imp, to: SendEstateOwnerMessageIMP.self)
        let sent = fn(obj, sel, method as NSString, invoiceCore, params as NSArray).boolValue
        return sent ? .sent : .failed("Failed to send object return command to simulator.")
    }

    private static func mapRegionEstateInfo(_ obj: NSObject) -> RegionEstateInfoSnapshot {
        let regionName = (obj.value(forKey: "simName") as? String) ?? ""
        let estateName = (obj.value(forKey: "estateName") as? String) ?? ""
        let estateId = (obj.value(forKey: "estateId") as? NSNumber)?.uint32Value ?? 0
        let simAccess = (obj.value(forKey: "simAccess") as? NSNumber)?.intValue ?? 0
        let maxAgents = (obj.value(forKey: "maxAgents") as? NSNumber)?.intValue ?? 0
        let billableFactor = (obj.value(forKey: "billableFactor") as? NSNumber)?.floatValue ?? 1.0
        let objectBonusFactor = (obj.value(forKey: "objectBonusFactor") as? NSNumber)?.floatValue ?? 1.0
        let waterHeight = (obj.value(forKey: "waterHeight") as? NSNumber)?.floatValue ?? 20.0
        let rawFlags = (obj.value(forKey: "regionFlags") as? NSNumber)?.uint64Value ?? 0
        return RegionEstateInfoSnapshot(
            regionName: regionName,
            estateName: estateName,
            estateId: estateId,
            simAccess: simAccess,
            maxAgents: maxAgents,
            billableFactor: billableFactor,
            objectBonusFactor: objectBonusFactor,
            waterHeight: waterHeight,
            debugFlags: RegionDebugFlags(rawRegionFlags: rawFlags)
        )
    }

    private static func mapTopObjectEntry(_ obj: NSObject) -> TopObjectEntry? {
        let rawTaskId = (obj.value(forKey: "taskId") as? CustomStringConvertible)?.description ?? ""
        guard let taskId = UUID(uuidString: rawTaskId) else { return nil }
        let localId = (obj.value(forKey: "taskLocalId") as? NSNumber)?.uint32Value ?? 0
        let name = (obj.value(forKey: "taskName") as? String) ?? ""
        let ownerName = (obj.value(forKey: "ownerName") as? String) ?? ""
        let score = (obj.value(forKey: "score") as? NSNumber)?.doubleValue ?? 0
        let locX = (obj.value(forKey: "locationX") as? NSNumber)?.floatValue ?? 0
        let locY = (obj.value(forKey: "locationY") as? NSNumber)?.floatValue ?? 0
        let locZ = (obj.value(forKey: "locationZ") as? NSNumber)?.floatValue ?? 0
        let memoryKb = (obj.value(forKey: "monoScore") as? NSNumber)?.doubleValue
        let publicUrls = (obj.value(forKey: "publicUrls") as? NSNumber)?.intValue
        return TopObjectEntry(
            taskId: taskId,
            localId: localId,
            name: name,
            ownerName: ownerName,
            score: score,
            locationX: locX,
            locationY: locY,
            locationZ: locZ,
            scriptMemoryKb: memoryKb,
            publicUrlCount: publicUrls
        )
    }
}
