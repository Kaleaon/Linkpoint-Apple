// LinkpointBaseGateways.swift — Live `linkpoint_base.ViewerSession`
// implementations of `DirectorySearchGateway` and `ParcelAdminGateway`.
//
// Excluded from `LinkpointCore` in `Package.swift` because this file imports
// `linkpoint_base`. Registered in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import Foundation
import linkpoint_base

// MARK: - Live Directory Search & Group Enrollment Gateway

/// Live `linkpoint_base` implementation of `DirectorySearchGateway` backed by
/// `ViewerSession.searchPlaces`, `searchPeople`, `searchEvents`, `joinGroup`,
/// and `activateGroup`.
///
/// When the connected grid does not answer a directory query (e.g. stock OpenSim
/// without a search module, where `linkpoint_base` returns `nil`) or for tabs
/// whose core query is not yet exported (`groups`), this gateway returns
/// `.unsupported` so `SessionBridge` cleanly falls back to local session caches.
final class LinkpointBaseDirectorySearchGateway: DirectorySearchGateway {
    private let sessionProvider: @MainActor () -> ViewerSession?

    // DirFindFlags bit values matching `linkpoint-base` `DirFindFlags` / `llqueryflags.h`.
    private static let dwellSortFlag: Int32 = 1024
    private static let dateEventsFlag: Int32 = 32
    private static let includeAllMaturitiesFlag: Int32 = 16_777_216 | 33_554_432 | 67_108_864
    private static let parcelCategoryAny: Int32 = -1
    private static let eventCategoryAll: Int32 = 0

    init(sessionProvider: @escaping @MainActor () -> ViewerSession?) {
        self.sessionProvider = sessionProvider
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

        Task { @MainActor [sessionProvider] in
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
                // Live DirGroupsQuery is not yet exported on pinned linkpoint-base;
                // signal .unsupported so SessionBridge falls back cleanly to local
                // session group results.
                completion(.unsupported)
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
            session.joinGroup(groupId: coreGroupId)
            completion(.live(true))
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
}

// MARK: - Live Parcel Administration Gateway

/// Live `linkpoint_base` implementation of `ParcelAdminGateway`.
///
/// Always verifies authorization with `ParcelAdminGatingPolicy.canPerform`
/// before dispatching any parcel mutation. When the pinned `linkpoint_base`
/// build has not yet exported a parcel mutation verb, returns `.unsupported`
/// honestly without faking simulator confirmation.
final class LinkpointBaseParcelAdminGateway: ParcelAdminGateway {
    private let sessionProvider: () -> ViewerSession?

    private static let updatePropertiesSelector = NSSelectorFromString(
        "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:"
    )
    private static let updateAccessListSelector = NSSelectorFromString(
        "updateParcelAccessListLocalId:isBanList:entries:"
    )
    private static let returnObjectsSelector = NSSelectorFromString(
        "returnParcelObjectsLocalId:returnType:"
    )
    private static let requestAccessListSelector = NSSelectorFromString(
        "requestParcelAccessListLocalId:isBanList:"
    )

    private typealias UpdatePropertiesIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        NSString,
        NSString,
        NSString,
        NSString,
        Int32
    ) -> ObjCBool

    private typealias UpdateAccessListIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        ObjCBool,
        NSArray
    ) -> ObjCBool

    private typealias ReturnObjectsIMP = @convention(c) (
        AnyObject,
        Selector,
        Int32,
        Int32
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
        if session.responds(to: Self.updatePropertiesSelector) {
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
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        guard session.responds(to: Self.updatePropertiesSelector),
              let imp = session.method(for: Self.updatePropertiesSelector) else {
            return .unsupported(
                "Parcel property mutation verbs are not yet exported by this linkpoint-base build."
            )
        }
        let invoke = unsafeBitCast(imp, to: UpdatePropertiesIMP.self)
        let sent = invoke(
            session,
            Self.updatePropertiesSelector,
            Int32(truncatingIfNeeded: request.parcelLocalId),
            request.name as NSString,
            request.descriptionText as NSString,
            request.musicUrl as NSString,
            request.mediaUrl as NSString,
            Int32(truncatingIfNeeded: request.flags ?? 0)
        ).boolValue
        return sent ? .sent : .failed("Failed to dispatch parcel property update to simulator.")
    }

    func updateParcelAccessList(
        _ request: ParcelAccessListUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        guard session.responds(to: Self.updateAccessListSelector),
              let imp = session.method(for: Self.updateAccessListSelector) else {
            return .unsupported(
                "Parcel access-list mutation verbs are not yet exported by this linkpoint-base build."
            )
        }
        let coreIds = request.entryIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
        let invoke = unsafeBitCast(imp, to: UpdateAccessListIMP.self)
        let sent = invoke(
            session,
            Self.updateAccessListSelector,
            Int32(truncatingIfNeeded: request.parcelLocalId),
            ObjCBool(request.isBanList),
            coreIds as NSArray
        ).boolValue
        return sent ? .sent : .failed("Failed to dispatch parcel access-list update to simulator.")
    }

    func returnParcelObjects(
        _ request: ParcelReturnObjectsRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.mode.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession, let session = sessionProvider() as NSObject? else {
            return .failed("Not connected to grid")
        }
        guard session.responds(to: Self.returnObjectsSelector),
              let imp = session.method(for: Self.returnObjectsSelector) else {
            return .unsupported(
                "Parcel object return verbs are not yet exported by this linkpoint-base build."
            )
        }
        let returnType: Int32
        switch request.mode {
        case .nonGroup:
            returnType = 8 // RT_OTHER
        case .groupOwned:
            returnType = 4 // RT_GROUP
        case .groupSet:
            returnType = 2 // RT_OWNER
        }
        let invoke = unsafeBitCast(imp, to: ReturnObjectsIMP.self)
        let sent = invoke(
            session,
            Self.returnObjectsSelector,
            Int32(truncatingIfNeeded: request.parcelLocalId),
            returnType
        ).boolValue
        return sent ? .sent : .failed("Failed to dispatch parcel object return to simulator.")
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
}
