// Mirror cycle 564 — iOS translation of Android PR #538
// (merge 8e18e321) "Add unified EEP Settings fetcher,
// inventory actions, and My Environments picker", at
// contract/policy level in iOS parameters: touch-first
// single-window sheet (44pt targets, detents, safe areas,
// search field visible above the keyboard), iOS lifecycle
// (single-flight load state survives sheet dismissal via a
// generation token), no Android/macOS shell code copied.
//
// Contract mirrored: EEP Settings assets are AssetType 56,
// fetched from the ViewerAsset capability as
// ?settings_id=<uuid> with Accept: application/llsd+xml,
// 30s timeout, RAM+disk cache (2 MiB default, 4 concurrent),
// parsed into typed sky / water / day-cycle settings;
// inventory collection unwraps links (effective type),
// excludes trash by default, searches name+description
// (item and link-resolved), kind from cached parse else
// II_FLAGS subtype (0 sky, 1 water, 2 day cycle); applying
// a sky preserves current water and vice versa, a day cycle
// installs a local animated environment; RLVa environment
// lock is checked before AND after the fetch; picker
// filters All/Sky/Water/Day Cycle; inventory sheet actions
// apply-local / apply-parcel (confirmed) / open-in-editor /
// use-shared.
//
// Origin defects NOT copied (named in docs/MIRROR-CYCLE-564.md):
// unknown flag subtype silently labelled Sky; apply-to-grid
// had no RLVa check and the parcel row was not disabled
// under RLVa; sky/water payloads with only type+name passed
// and were fabricated from defaults; present-but-invalid
// day_length/day_offset silently fell back; untrimmed names;
// fetcher config (concurrency/cache bytes) and capability
// URL unvalidated; day-cycle cache size estimate ignored
// tracks; picker sort had no deterministic tiebreak.
//
// UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize owed
// (G-564-2). Live wiring is G-564-1.

import Foundation

enum EepSettingsKind: String, CaseIterable, Equatable, Sendable {
    case sky
    case water
    case dayCycle

    /// II_FLAGS_SUBTYPE_MASK (0xFF) values for AssetType 56.
    var flagSubtype: Int32 {
        switch self {
        case .sky: return 0
        case .water: return 1
        case .dayCycle: return 2
        }
    }

    /// Unknown subtypes are unknown — never defaulted to sky.
    static func fromFlagSubtype(_ subtype: Int32) -> EepSettingsKind? {
        allCases.first { $0.flagSubtype == subtype }
    }
}

enum EepSettingsPolicy {
    static let assetTypeSettings = 56
    static let defaultDayLengthSeconds = 14_400.0
    static let defaultDayOffsetSeconds = 57_600.0
    /// Sanity bound, not protocol: a present day_length past
    /// a week is a corrupt asset, not a long day.
    static let maxDayLengthSeconds = 604_800.0
    static let fetchTimeoutSeconds = 30.0
    static let defaultMaxCachedBytes = 2 * 1024 * 1024
    static let defaultMaxConcurrent = 4
    /// iOS touch parameters for the picker sheet.
    static let minTouchTargetPoints = 44.0
    static let sheetDetents: [String] = ["medium", "large"]
    static let searchStaysVisibleAboveKeyboard = true

    static func isUsableAssetID(_ id: UUID?) -> Bool {
        guard let id else { return false }
        // Session 1871 (Android 4bf5604c): the settings
        // fetcher refuses the whole sentinel set, not
        // just the null UUID -- blank/invisible/BoM
        // settings ids plan no fetch and mark no row
        // usable. Session 1905 (Android 01ca0ca5):
        // default-avatar joins that set via the shared
        // predicate (session 1904).
        return CapabilityAssetSentinelPolicy.mayFetch(id: id)
    }
}

// MARK: - Inventory collection + picker rows

struct EepSettingsItemInput: Equatable {
    let itemID: UUID
    let assetID: UUID?
    let name: String
    let description: String
    let resolvedName: String?
    let resolvedDescription: String?
    /// Effective asset type after unwrapping AT_LINK.
    let effectiveAssetType: Int
    let flags: Int32
    let inTrash: Bool
    let cachedKind: EepSettingsKind?
}

struct EepSettingsRow: Equatable {
    let item: EepSettingsItemInput
    /// Cached parse wins; else flag subtype; else unknown.
    let kind: EepSettingsKind?
    let isActive: Bool
    let hasUsableAssetID: Bool
}

enum EepPickerFilter: String, CaseIterable, Equatable {
    case all
    case sky
    case water
    case dayCycle

    func matches(_ kind: EepSettingsKind?) -> Bool {
        switch self {
        case .all: return true
        case .sky: return kind == .sky
        case .water: return kind == .water
        case .dayCycle: return kind == .dayCycle
        }
    }
}

extension EepSettingsPolicy {
    static func inferKind(of item: EepSettingsItemInput) -> EepSettingsKind? {
        if let cachedKind = item.cachedKind { return cachedKind }
        return EepSettingsKind.fromFlagSubtype(item.flags & 0xFF)
    }

    static func collectRows(
        items: [EepSettingsItemInput],
        query: String = "",
        excludeTrash: Bool = true,
        activeAssetID: UUID? = nil,
        fixedSkyAssetID: UUID? = nil
    ) -> [EepSettingsRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let rows = items.compactMap { item -> EepSettingsRow? in
            guard item.effectiveAssetType == assetTypeSettings else { return nil }
            if excludeTrash && item.inTrash { return nil }
            if !needle.isEmpty {
                let haystacks = [item.name, item.resolvedName ?? "",
                                 item.description,
                                 item.resolvedDescription ?? ""]
                guard haystacks.contains(where: {
                    $0.lowercased().contains(needle)
                }) else { return nil }
            }
            let usable = isUsableAssetID(item.assetID)
            let active = usable && (item.assetID == activeAssetID
                || item.assetID == fixedSkyAssetID)
            return EepSettingsRow(item: item, kind: inferKind(of: item),
                                  isActive: active, hasUsableAssetID: usable)
        }
        // Deterministic: name, then item id (origin sorted by
        // lowercased name only, ties left to chance).
        return rows.sorted {
            let a = $0.item.name.lowercased()
            let b = $1.item.name.lowercased()
            if a != b { return a < b }
            return $0.item.itemID.uuidString < $1.item.itemID.uuidString
        }
    }

    static func visibleRows(_ rows: [EepSettingsRow],
                            filter: EepPickerFilter) -> [EepSettingsRow] {
        rows.filter { filter.matches($0.kind) }
    }
}

// MARK: - Fetcher plan (ViewerAsset capability)

struct EepFetcherConfig: Equatable {
    let maxConcurrent: Int
    let maxCachedBytes: Int

    /// Origin passed config through unvalidated; clamp here.
    init(maxConcurrent: Int = EepSettingsPolicy.defaultMaxConcurrent,
         maxCachedBytes: Int = EepSettingsPolicy.defaultMaxCachedBytes) {
        self.maxConcurrent = min(8, max(1, maxConcurrent))
        self.maxCachedBytes = min(16 * 1024 * 1024,
                                  max(64 * 1024, maxCachedBytes))
    }
}

struct EepFetchPlan: Equatable {
    let url: URL
    let acceptHeader: String
    let timeoutSeconds: Double
    let cacheKey: String
}

enum EepFetchPlanResult: Equatable {
    case plan(EepFetchPlan)
    case missingCapability
    case invalidCapability
    case missingAssetID
}

extension EepSettingsPolicy {
    static func fetchPlan(capability: String?,
                          assetID: UUID?) -> EepFetchPlanResult {
        guard isUsableAssetID(assetID), let assetID else {
            return .missingAssetID
        }
        let trimmed = (capability ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .missingCapability }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.fragment == nil
        else { return .invalidCapability }
        let loopback = ["127.0.0.1", "localhost", "::1"].contains(host)
        guard scheme == "https" || (scheme == "http" && loopback) else {
            return .invalidCapability
        }
        var query = (components.queryItems ?? [])
            .filter { $0.name != "settings_id" }
        query.append(URLQueryItem(name: "settings_id",
                                  value: assetID.uuidString.lowercased()))
        components.queryItems = query
        guard let url = components.url else { return .invalidCapability }
        return .plan(EepFetchPlan(
            url: url,
            acceptHeader: "application/llsd+xml",
            timeoutSeconds: fetchTimeoutSeconds,
            cacheKey: "settings/" + assetID.uuidString.lowercased()
        ))
    }

    /// Cache size estimate; day cycles count tracks too
    /// (origin counted frames only and undercounted).
    static func estimatedCachedBytes(kind: EepSettingsKind,
                                     frameCount: Int = 0,
                                     trackEntryCount: Int = 0) -> Int {
        switch kind {
        case .sky: return 2_048
        case .water: return 1_024
        case .dayCycle:
            return 1_024 + max(1, frameCount) * 2_048
                + max(0, trackEntryCount) * 512
        }
    }
}

// MARK: - Parse classification (typed settings contract)

struct EepPayloadDescriptor: Equatable {
    let byteCount: Int
    let rootKeys: Set<String>
    let typeValue: String?
    let name: String?
    let dayLength: Double?
    let dayOffset: Double?
    let frameCount: Int
    let trackEntryCount: Int
    let hasEnvelopeDayCycle: Bool
}

enum EepParseDecision: Equatable {
    case valid(kind: EepSettingsKind, name: String,
               dayLength: Double, dayOffset: Double)
    case invalid(reason: String)
}

extension EepSettingsPolicy {
    static func classify(_ payload: EepPayloadDescriptor) -> EepParseDecision {
        if payload.byteCount <= 0 { return .invalid(reason: "emptyPayload") }
        if payload.rootKeys.isEmpty && !payload.hasEnvelopeDayCycle {
            return .invalid(reason: "emptyRootMap")
        }
        let rawType = payload.typeValue?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let kind: EepSettingsKind
        if payload.hasEnvelopeDayCycle {
            kind = .dayCycle
        } else if let rawType, !rawType.isEmpty {
            switch rawType {
            case "sky": kind = .sky
            case "water": kind = .water
            case "daycycle", "day_cycle": kind = .dayCycle
            default: return .invalid(reason: "unsupportedType")
            }
        } else if payload.rootKeys.contains("tracks")
            && payload.rootKeys.contains("frames") {
            kind = .dayCycle
        } else if !payload.rootKeys.isDisjoint(with: [
            "water_fog_color", "waterFogColor", "water_fog_density",
        ]) {
            kind = .water
        } else if !payload.rootKeys.isDisjoint(with: [
            "sunlight_color", "sunlightColor",
            "blue_horizon", "blueHorizon",
        ]) {
            kind = .sky
        } else {
            return .invalid(reason: "unrecognizedPayload")
        }

        switch kind {
        case .sky, .water:
            // type+name alone is not a setting; origin let
            // defaults fabricate the rest.
            let parameters = payload.rootKeys.subtracting(["type", "name"])
            if parameters.isEmpty {
                return .invalid(reason: "noParameters")
            }
            return .valid(kind: kind,
                          name: cleanedName(payload.name, kind: kind),
                          dayLength: defaultDayLengthSeconds,
                          dayOffset: defaultDayOffsetSeconds)
        case .dayCycle:
            if payload.frameCount <= 0 && payload.trackEntryCount <= 0 {
                return .invalid(reason: "noFramesOrTracks")
            }
            // Present-but-invalid timing is corrupt, not a
            // cue to silently substitute defaults.
            let length: Double
            if let given = payload.dayLength {
                guard given.isFinite, given > 0,
                      given <= maxDayLengthSeconds else {
                    return .invalid(reason: "invalidDayLength")
                }
                length = given
            } else {
                length = defaultDayLengthSeconds
            }
            let offset: Double
            if let given = payload.dayOffset {
                guard given.isFinite else {
                    return .invalid(reason: "invalidDayOffset")
                }
                offset = given.truncatingRemainder(dividingBy: length)
            } else {
                offset = defaultDayOffsetSeconds
                    .truncatingRemainder(dividingBy: length)
            }
            return .valid(kind: kind,
                          name: cleanedName(payload.name, kind: kind),
                          dayLength: length,
                          dayOffset: offset < 0 ? offset + length : offset)
        }
    }

    private static func cleanedName(_ name: String?,
                                    kind: EepSettingsKind) -> String {
        let trimmed = (name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .sky: return "Linkpoint Sky"
        case .water: return "Linkpoint Water"
        case .dayCycle: return "Linkpoint Day Cycle"
        }
    }
}

// MARK: - Apply plan + inventory actions

enum EepApplyTarget: Equatable {
    case local
    case parcel(localID: Int)
    case region
}

enum EepApplyDecision: Equatable {
    case blockedByRlva
    case blockedDisconnected
    case invalidParcel
    case needsConfirmation
    /// preserve: the half of the current environment kept.
    case apply(preserve: EepSettingsKind?, selectionIsLocal: Bool)
}

extension EepSettingsPolicy {
    /// RLVa is checked before and after the fetch for EVERY
    /// target (origin checked local only, grid unchecked).
    static func applyDecision(
        kind: EepSettingsKind,
        target: EepApplyTarget,
        rlvaCanSetEnvironmentBeforeFetch: Bool,
        rlvaCanSetEnvironmentAfterFetch: Bool,
        connected: Bool,
        confirmed: Bool
    ) -> EepApplyDecision {
        if !rlvaCanSetEnvironmentBeforeFetch
            || !rlvaCanSetEnvironmentAfterFetch {
            return .blockedByRlva
        }
        switch target {
        case .local:
            break
        case .parcel(let localID):
            if localID <= 0 { return .invalidParcel }
            if !connected { return .blockedDisconnected }
            if !confirmed { return .needsConfirmation }
        case .region:
            if !connected { return .blockedDisconnected }
            if !confirmed { return .needsConfirmation }
        }
        let preserve: EepSettingsKind?
        switch kind {
        case .sky: preserve = .water
        case .water: preserve = .sky
        case .dayCycle: preserve = nil
        }
        return .apply(preserve: preserve,
                      selectionIsLocal: target == .local)
    }
}

struct EepInventoryAction: Equatable {
    let id: String
    let isEnabled: Bool
    let requiresConfirmation: Bool
}

extension EepSettingsPolicy {
    /// Settings-item sheet actions. Parcel row exists only
    /// with a current parcel and, unlike origin, is disabled
    /// under RLVa like every other environment change.
    static func inventoryActions(rlvaLocked: Bool,
                                 hasCurrentParcel: Bool) -> [EepInventoryAction] {
        var actions = [
            EepInventoryAction(id: "inventory_sheet_settings_apply_local",
                               isEnabled: !rlvaLocked,
                               requiresConfirmation: false),
        ]
        if hasCurrentParcel {
            actions.append(EepInventoryAction(
                id: "inventory_sheet_settings_apply_parcel",
                isEnabled: !rlvaLocked, requiresConfirmation: true
            ))
        }
        actions.append(EepInventoryAction(
            id: "inventory_sheet_settings_open_eep",
            isEnabled: !rlvaLocked, requiresConfirmation: false
        ))
        actions.append(EepInventoryAction(
            id: "inventory_sheet_settings_use_shared",
            isEnabled: !rlvaLocked, requiresConfirmation: false
        ))
        return actions
    }
}

// MARK: - Picker single-flight load state

/// One load at a time; a stale completion (sheet dismissed
/// and reopened, item re-tapped) cannot clear a newer load.
struct EepPickerLoadState: Equatable {
    private(set) var loadingItemID: UUID?
    private(set) var generation = 0

    mutating func begin(itemID: UUID) -> Int? {
        if loadingItemID != nil { return nil }
        generation += 1
        loadingItemID = itemID
        return generation
    }

    mutating func finish(generation token: Int) -> Bool {
        guard token == generation, loadingItemID != nil else { return false }
        loadingItemID = nil
        return true
    }
}
