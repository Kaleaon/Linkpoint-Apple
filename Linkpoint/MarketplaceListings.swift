// MarketplaceListings.swift — Native Second Life Marketplace (SLM) merchant
// models, pre-activation validation (LLFloaterMarketplaceValidation parity),
// and capability-gated SLM API client (LLMarketplaceData parity).

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Marketplace Folder Types

/// Second Life inventory folder type constants (`LLFolderType::EType`) for
/// Marketplace and Direct Delivery folders.
enum MarketplaceFolderType {
    /// Received Items (`FT_INBOX`).
    static let inbox = 50
    /// Legacy Merchant Outbox (`FT_OUTBOX`).
    static let outbox = 51
    /// Marketplace Listings root (`FT_MARKETPLACE_LISTINGS`).
    static let listings = 53
    /// No-copy stock folder inside a version folder (`FT_MARKETPLACE_STOCK`).
    static let stock = 54
    /// Product version folder inside a listing folder (`FT_MARKETPLACE_VERSION`).
    static let version = 55

    static func isMarketplaceSystemType(_ typeDefault: Int) -> Bool {
        typeDefault == outbox
            || typeDefault == listings
            || typeDefault == stock
            || typeDefault == version
    }
}

// MARK: - Merchant Status & Filter Tabs

/// Merchant account status returned by SLM `GET /merchant`.
enum MarketplaceMerchantStatus: Equatable, Sendable {
    case unknown
    case initializing
    case merchant
    case notMerchant
    case unavailable(reason: String)

    var isMerchant: Bool {
        self == .merchant
    }
}

/// Filter tabs matching Official SL Viewer `LLFloaterMarketplaceListings`.
enum MarketplaceListingFilterTab: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case active
    case inactive
    case unassociated

    var id: String { rawValue }
}

// MARK: - Listing State Tuple

/// Represents one Marketplace listing folder and its SLM server association,
/// mirroring `LLMarketplaceTuple`.
struct MarketplaceListingTuple: Identifiable, Equatable, Sendable {
    let listingFolderId: UUID
    var listingId: Int
    var versionFolderId: UUID?
    var isListed: Bool
    /// `-1` indicates unlimited (copyable) stock; `>= 0` indicates limited stock count on hand.
    var countOnHand: Int
    var name: String
    var editUrl: URL?

    var id: UUID { listingFolderId }

    var isAssociated: Bool { listingId > 0 }
    var isActive: Bool { isAssociated && isListed }
    var isInactive: Bool { isAssociated && !isListed }
    var isLimitedStock: Bool { countOnHand >= 0 }

    init(
        listingFolderId: UUID,
        listingId: Int = 0,
        versionFolderId: UUID? = nil,
        isListed: Bool = false,
        countOnHand: Int = -1,
        name: String = "",
        editUrl: URL? = nil
    ) {
        self.listingFolderId = listingFolderId
        self.listingId = max(0, listingId)
        self.versionFolderId = versionFolderId
        self.isListed = isListed
        self.countOnHand = countOnHand
        self.name = name
        self.editUrl = editUrl
    }

    func matches(tab: MarketplaceListingFilterTab) -> Bool {
        switch tab {
        case .all:
            return true
        case .active:
            return isActive
        case .inactive:
            return isInactive
        case .unassociated:
            return !isAssociated
        }
    }
}

// MARK: - Pre-Activation Validation (LLFloaterMarketplaceValidation Parity)

enum MarketplaceValidationSeverity: String, Equatable, Sendable {
    case error
    case warning
}

enum MarketplaceValidationCode: String, Equatable, Sendable {
    case missingListingFolder
    case missingVersionFolder
    case multipleVersionFolders
    case emptyVersionFolder
    case emptyStockFolder
    case noTransferItem
    case noCopyItemOutsideStock
    case inventoryLinkNotAllowed
    case unloadedFolderContents
    case deepNestingWarning
}

struct MarketplaceValidationIssue: Identifiable, Equatable, Sendable {
    let id: String
    let severity: MarketplaceValidationSeverity
    let code: MarketplaceValidationCode
    let message: String
    let folderId: UUID?
    let itemId: UUID?

    init(
        severity: MarketplaceValidationSeverity,
        code: MarketplaceValidationCode,
        message: String,
        folderId: UUID? = nil,
        itemId: UUID? = nil
    ) {
        let suffix = itemId?.uuidString ?? folderId?.uuidString ?? "root"
        self.id = "\(code.rawValue):\(suffix)"
        self.severity = severity
        self.code = code
        self.message = message
        self.folderId = folderId
        self.itemId = itemId
    }
}

struct MarketplaceValidationResult: Equatable, Sendable {
    let listingFolderId: UUID
    let versionFolderId: UUID?
    let issues: [MarketplaceValidationIssue]

    var isValid: Bool {
        !issues.contains { $0.severity == .error }
    }

    var errors: [MarketplaceValidationIssue] {
        issues.filter { $0.severity == .error }
    }

    var warnings: [MarketplaceValidationIssue] {
        issues.filter { $0.severity == .warning }
    }
}

/// Validates a Marketplace listing folder and its active version folder before
/// activation or SLM sync, matching `LLFloaterMarketplaceValidation`.
enum MarketplaceListingValidator {
    static let maxRecommendedDepth = 4

    static func validate(
        listingFolderId: UUID,
        versionFolderId: UUID?,
        in snapshot: InventorySnapshot
    ) -> MarketplaceValidationResult {
        var issues: [MarketplaceValidationIssue] = []

        guard snapshot.folders[listingFolderId] != nil else {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .error,
                    code: .missingListingFolder,
                    message: "Listing folder not found in inventory.",
                    folderId: listingFolderId
                )
            )
            return MarketplaceValidationResult(
                listingFolderId: listingFolderId,
                versionFolderId: nil,
                issues: issues
            )
        }

        let explicitVersionFolder: InventoryFolderInfo? = versionFolderId.flatMap { vid in
            guard let folder = snapshot.folders[vid],
                  snapshot.isInSubtree(vid, listingFolderId),
                  vid != listingFolderId else {
                return nil
            }
            return folder
        }

        let typedVersionFolders = snapshot.marketplaceVersionFolders(in: listingFolderId)
        if explicitVersionFolder == nil && typedVersionFolders.count > 1 {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .error,
                    code: .multipleVersionFolders,
                    message: "Listing has multiple version folders. Choose one active version folder.",
                    folderId: listingFolderId
                )
            )
        }

        guard let activeVersion = explicitVersionFolder ?? typedVersionFolders.first else {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .error,
                    code: .missingVersionFolder,
                    message: "Assign a version folder before activating this listing.",
                    folderId: listingFolderId
                )
            )
            return MarketplaceValidationResult(
                listingFolderId: listingFolderId,
                versionFolderId: nil,
                issues: issues
            )
        }

        var totalItems = 0
        var visited = Set<UUID>()
        inspectSubtree(
            folderId: activeVersion.id,
            depth: 0,
            insideStockFolder: activeVersion.typeDefault == MarketplaceFolderType.stock,
            in: snapshot,
            visited: &visited,
            totalItems: &totalItems,
            issues: &issues
        )

        if totalItems == 0 {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .error,
                    code: .emptyVersionFolder,
                    message: "Version folder \"\(activeVersion.name)\" contains no items.",
                    folderId: activeVersion.id
                )
            )
        }

        return MarketplaceValidationResult(
            listingFolderId: listingFolderId,
            versionFolderId: activeVersion.id,
            issues: issues
        )
    }

    /// Computes stock count on hand for `versionFolderId`.
    /// Returns `-1` when no `FT_MARKETPLACE_STOCK` folders exist (unlimited copyable listing),
    /// otherwise returns the minimum item count across stock folders (0 if any stock folder is empty).
    static func computeStockCount(
        versionFolderId: UUID,
        in snapshot: InventorySnapshot
    ) -> Int {
        let stockFolders = snapshot.marketplaceStockFolders(in: versionFolderId)
        guard !stockFolders.isEmpty else { return -1 }
        var minCount = Int.max
        for stockFolder in stockFolders {
            let count = (snapshot.items[stockFolder.id] ?? [])
                .filter { !$0.isLink }
                .count
            minCount = min(minCount, count)
        }
        return minCount == Int.max ? 0 : minCount
    }

    private static func inspectSubtree(
        folderId: UUID,
        depth: Int,
        insideStockFolder: Bool,
        in snapshot: InventorySnapshot,
        visited: inout Set<UUID>,
        totalItems: inout Int,
        issues: inout [MarketplaceValidationIssue]
    ) {
        guard visited.insert(folderId).inserted else { return }
        guard let folder = snapshot.folders[folderId] else { return }

        if !snapshot.loaded.contains(folderId) && snapshot.items[folderId] == nil {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .warning,
                    code: .unloadedFolderContents,
                    message: "Folder \"\(folder.name)\" has not finished loading its contents.",
                    folderId: folderId
                )
            )
        }

        if depth > maxRecommendedDepth {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .warning,
                    code: .deepNestingWarning,
                    message: "Folder \"\(folder.name)\" exceeds recommended Marketplace nesting depth (\(maxRecommendedDepth)).",
                    folderId: folderId
                )
            )
        }

        let isStock = insideStockFolder || folder.typeDefault == MarketplaceFolderType.stock
        let folderItems = snapshot.items[folderId] ?? []

        if folder.typeDefault == MarketplaceFolderType.stock && folderItems.isEmpty {
            issues.append(
                MarketplaceValidationIssue(
                    severity: .warning,
                    code: .emptyStockFolder,
                    message: "Stock folder \"\(folder.name)\" is empty (0 items on hand).",
                    folderId: folderId
                )
            )
        }

        for item in folderItems {
            totalItems += 1
            if item.isLink {
                issues.append(
                    MarketplaceValidationIssue(
                        severity: .error,
                        code: .inventoryLinkNotAllowed,
                        message: "Inventory link \"\(item.name)\" cannot be included in a Marketplace listing.",
                        folderId: folderId,
                        itemId: item.id
                    )
                )
                continue
            }
            if !item.canOwnerTransfer {
                issues.append(
                    MarketplaceValidationIssue(
                        severity: .error,
                        code: .noTransferItem,
                        message: "Item \"\(item.name)\" must have Transfer permission to be sold on Marketplace.",
                        folderId: folderId,
                        itemId: item.id
                    )
                )
            }
            if !item.canOwnerCopy && !isStock {
                issues.append(
                    MarketplaceValidationIssue(
                        severity: .error,
                        code: .noCopyItemOutsideStock,
                        message: "No-copy item \"\(item.name)\" must be placed inside a Marketplace Stock folder.",
                        folderId: folderId,
                        itemId: item.id
                    )
                )
            }
        }

        for child in snapshot.children(of: folderId) {
            inspectSubtree(
                folderId: child.id,
                depth: depth + 1,
                insideStockFolder: isStock,
                in: snapshot,
                visited: &visited,
                totalItems: &totalItems,
                issues: &issues
            )
        }
    }
}

// MARK: - SLM API Client (LLMarketplaceData Parity)

enum MarketplaceSlmError: LocalizedError, Equatable, Sendable {
    case noActiveSession
    case capabilityUnavailable
    case invalidCapabilityURL
    case notMerchant
    case httpStatus(Int)
    case invalidResponse
    case listingNotAssociated
    case invalidListingId
    case validationFailed([MarketplaceValidationIssue])
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .noActiveSession:
            return "Connect to a Second Life grid to manage Marketplace listings."
        case .capabilityUnavailable:
            return "Marketplace merchant API is not advertised by this grid."
        case .invalidCapabilityURL:
            return "Marketplace capability URL failed endpoint security validation."
        case .notMerchant:
            return "This account is not registered as a Marketplace merchant."
        case .httpStatus(let code):
            return "Marketplace server returned HTTP \(code)."
        case .invalidResponse:
            return "Marketplace server returned an unexpected response."
        case .listingNotAssociated:
            return "Create or associate this folder with a Marketplace listing first."
        case .invalidListingId:
            return "Enter a valid positive Marketplace listing ID."
        case .validationFailed(let issues):
            let firstMessage = issues.first(where: { $0.severity == .error })?.message
            return firstMessage ?? "Listing validation failed."
        case .networkError(let message):
            return message
        }
    }

    /// Typed DirectDelivery failure for the localized
    /// banner seam (c900, Android 8a6b2179), or nil
    /// when this case carries its own specific
    /// user-facing text (no session, not a merchant,
    /// unassociated/invalid listing, validation
    /// issues) that the generic DirectDelivery labels
    /// must not flatten. A capability URL that fails
    /// endpoint validation means Direct Delivery is
    /// not usable on this grid (unsupportedGrid); a
    /// capability the grid does not advertise is
    /// missingCapability. iOS does not capture an
    /// HTTP response-body detail, so httpStatus maps
    /// with nil detail (plain HTTP message, never
    /// invented prose). networkError maps to the
    /// generic loadFailed label: raw transport prose
    /// never reaches the banner, matching Android's
    /// unknown-throwable fallback.
    var directDeliveryFailure: DirectDeliveryFailure? {
        switch self {
        case .capabilityUnavailable:
            return .missingCapability
        case .invalidCapabilityURL:
            return .unsupportedGrid
        case .httpStatus(let code):
            return .httpFailure(
                statusCode: code, serverDetail: nil
            )
        case .invalidResponse:
            return .invalidResponse
        case .networkError:
            return .loadFailed
        case .noActiveSession, .notMerchant,
             .listingNotAssociated, .invalidListingId,
             .validationFailed:
            return nil
        }
    }

    /// Banner text for the listings sheet: localized
    /// DirectDelivery label when mappable, otherwise
    /// this error's own specific description.
    func bannerMessage(
        labels: DirectDeliveryErrorLabels
    ) -> String {
        if let failure = directDeliveryFailure {
            return labels.message(for: failure)
        }
        return errorDescription ?? labels.loadFailed
    }

    func bannerMessage() -> String {
        bannerMessage(
            labels: .localized(in: .current)
        )
    }
}

/// Pure request/response builder and capability URL validator for the Second Life
/// Marketplace (SLM) REST API (`LLMarketplaceData` parity).
enum MarketplaceSlmClient {
    /// Capability names checked in priority order. Never falls back to hardcoded
    /// `secondlife.com` URLs so OpenSim and custom grids never leak traffic.
    static let capabilityKeys = ["DirectDelivery", "Marketplace", "SLM"]

    static let jsonContentType = "application/json"

    /// Resolves and validates the SLM capability URL through `EndpointSecurityPolicy`.
    /// Requires HTTPS unless `policy.allowsLocal` is enabled for local test grids.
    static func validatedCapabilityURL(
        from capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> URL? {
        for key in capabilityKeys {
            guard let raw = capabilities[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                continue
            }
            guard let url = try? policy.validateUrl(raw) else {
                continue
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "https" || (policy.allowsLocal && scheme == "http") {
                return url
            }
        }
        return nil
    }

    /// Builds a validated SLM endpoint URL for a relative API route (e.g. `merchant`,
    /// `listings`, `listing/12345`).
    static func endpointURL(
        baseCapURL: URL,
        route: String,
        policy: EndpointSecurityPolicy
    ) -> URL? {
        let trimmedRoute = route.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedRoute.isEmpty else { return nil }
        var base = baseCapURL.absoluteString
        while base.hasSuffix("/") {
            base.removeLast()
        }
        let combined = "\(base)/\(trimmedRoute)"
        guard let url = try? policy.validateUrl(combined) else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "https" || (policy.allowsLocal && scheme == "http") else {
            return nil
        }
        return url
    }

    /// Builds a validated web listing editor URL for `MarketplaceSafariSheetContainer`.
    /// Uses the listing's SLM-provided `editUrl` when valid, or constructs a grid-scoped
    /// merchant product URL from `marketplaceBaseURL` without ever falling back to
    /// `secondlife.com` on non-SLM grids.
    static func webEditorURL(
        for listing: MarketplaceListingTuple,
        marketplaceBaseURL: URL?
    ) -> URL? {
        if let editUrl = listing.editUrl,
           let validated = MarketplacePolicy.validatedURL(raw: editUrl.absoluteString) {
            return validated
        }
        guard listing.listingId > 0,
              let base = marketplaceBaseURL,
              let validatedBase = MarketplacePolicy.validatedURL(raw: base.absoluteString) else {
            return nil
        }
        var baseString = validatedBase.absoluteString
        while baseString.hasSuffix("/") {
            baseString.removeLast()
        }
        return MarketplacePolicy.validatedURL(
            raw: "\(baseString)/merchants/store/products/\(listing.listingId)/edit"
        )
    }

    static func makeRequest(
        url: URL,
        method: String,
        body: Data? = nil
    ) -> URLRequest {
        var request = NotecardFetchSession.makeRequest(url: url)
        request.httpMethod = method
        request.setValue(jsonContentType, forHTTPHeaderField: "Accept")
        if let body {
            request.setValue(jsonContentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    // MARK: - JSON Encoding

    static func encodeCreateListingBody(
        folderId: UUID,
        name: String,
        versionFolderId: UUID? = nil,
        countOnHand: Int? = nil
    ) throws -> Data {
        var listing: [String: Any] = [
            "listing_folder_id": folderId.uuidString.lowercased(),
            "name": name,
        ]
        if let versionFolderId {
            listing["version_folder_id"] = versionFolderId.uuidString.lowercased()
        }
        if let countOnHand {
            listing["count_on_hand"] = countOnHand
        }
        return try JSONSerialization.data(withJSONObject: ["listing": listing])
    }

    static func encodeUpdateListingBody(
        listingFolderId: UUID? = nil,
        versionFolderId: UUID? = nil,
        isListed: Bool? = nil,
        countOnHand: Int? = nil
    ) throws -> Data {
        var listing: [String: Any] = [:]
        if let listingFolderId {
            listing["listing_folder_id"] = listingFolderId.uuidString.lowercased()
        }
        if let versionFolderId {
            listing["version_folder_id"] = versionFolderId.uuidString.lowercased()
        }
        if let isListed {
            listing["is_listed"] = isListed
        }
        if let countOnHand {
            listing["count_on_hand"] = countOnHand
        }
        return try JSONSerialization.data(withJSONObject: ["listing": listing])
    }

    // MARK: - JSON Decoding

    static func parseMerchantStatus(statusCode: Int, data: Data) -> MarketplaceMerchantStatus {
        if statusCode == 404 || statusCode == 403 {
            return .notMerchant
        }
        guard (200 ... 299).contains(statusCode) else {
            return .unavailable(reason: "Marketplace server returned HTTP \(statusCode).")
        }
        if data.isEmpty {
            return .merchant
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .merchant
        }
        if let isMerchant = object["is_merchant"] as? Bool {
            return isMerchant ? .merchant : .notMerchant
        }
        if let status = (object["status"] as? String)?.lowercased() {
            if status == "merchant" || status == "active" || status == "ok" {
                return .merchant
            }
            if status == "not_merchant" || status == "none" {
                return .notMerchant
            }
        }
        return .merchant
    }

    static func parseListingsResponse(data: Data) throws -> [MarketplaceListingTuple] {
        guard !data.isEmpty else { return [] }
        let json = try JSONSerialization.jsonObject(with: data)
        let rawList: [[String: Any]]
        if let dict = json as? [String: Any], let listings = dict["listings"] as? [[String: Any]] {
            rawList = listings
        } else if let array = json as? [[String: Any]] {
            rawList = array
        } else if let dict = json as? [String: Any], let single = dict["listing"] as? [String: Any] {
            rawList = [single]
        } else {
            throw MarketplaceSlmError.invalidResponse
        }
        return rawList.compactMap { parseListingDictionary($0) }
    }

    static func parseSingleListingResponse(
        data: Data,
        fallbackFolderId: UUID,
        fallbackName: String = ""
    ) throws -> MarketplaceListingTuple {
        guard !data.isEmpty else {
            throw MarketplaceSlmError.invalidResponse
        }
        let json = try JSONSerialization.jsonObject(with: data)
        let dict: [String: Any]
        if let wrapper = json as? [String: Any], let inner = wrapper["listing"] as? [String: Any] {
            dict = inner
        } else if let direct = json as? [String: Any] {
            dict = direct
        } else {
            throw MarketplaceSlmError.invalidResponse
        }
        guard let parsed = parseListingDictionary(
            dict,
            fallbackFolderId: fallbackFolderId,
            fallbackName: fallbackName
        ) else {
            throw MarketplaceSlmError.invalidResponse
        }
        return parsed
    }

    private static func parseListingDictionary(
        _ dict: [String: Any],
        fallbackFolderId: UUID? = nil,
        fallbackName: String = ""
    ) -> MarketplaceListingTuple? {
        let folderUUID: UUID?
        if let rawFolderId = dict["listing_folder_id"] as? String {
            folderUUID = UUID(uuidString: rawFolderId)
        } else {
            folderUUID = fallbackFolderId
        }
        guard let listingFolderId = folderUUID else { return nil }

        let listingId: Int
        if let intId = dict["id"] as? Int {
            listingId = intId
        } else if let intId = dict["listing_id"] as? Int {
            listingId = intId
        } else if let strId = dict["id"] as? String, let parsed = Int(strId) {
            listingId = parsed
        } else {
            listingId = 0
        }

        let versionFolderId: UUID? = (dict["version_folder_id"] as? String)
            .flatMap { UUID(uuidString: $0) }
        let isListed = (dict["is_listed"] as? Bool) ?? false
        let countOnHand = (dict["count_on_hand"] as? Int) ?? -1
        let name = (dict["name"] as? String) ?? fallbackName
        let editUrl = (dict["edit_url"] as? String)
            .flatMap { MarketplacePolicy.validatedURL(raw: $0) }

        return MarketplaceListingTuple(
            listingFolderId: listingFolderId,
            listingId: listingId,
            versionFolderId: versionFolderId,
            isListed: isListed,
            countOnHand: countOnHand,
            name: name,
            editUrl: editUrl
        )
    }
}
