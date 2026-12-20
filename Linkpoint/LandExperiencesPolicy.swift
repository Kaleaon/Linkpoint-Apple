// Linkpoint for iOS — Land/Estate Experiences tab (mirror cycle 805,
// Android 35fa92dd + 3c05d62f shared Experiences tabs).
//
// iOS parameters: single-window parcel sheet, touch list rows in the
// safe area, environment locale. Parcel scope carries Allowed and
// Blocked lists (ParcelAccessList flags ALLOW_EXPERIENCE 8 /
// BLOCK_EXPERIENCE 16, llparcel.h); estate scope adds the Key
// (trusted) list. iOS has no RegionExperiences / FindExperienceByName
// capability wiring yet, so the live parcel section presents the
// unsupported state honestly — never fake lists or fake success.
// Capability, search and mutation wiring stay queued; this policy
// pins the list/state/label contract they will drive.

import Foundation

enum LandExperiencesPolicy {
    enum Scope: Equatable, Sendable {
        case parcel
        case estate
    }

    enum ListKind: String, CaseIterable, Equatable, Sendable {
        case key
        case allowed
        case blocked
    }

    /// ParcelAccessListRequest/Reply/Update flag bits (llparcel.h).
    enum ParcelAccessFlags {
        static let access: Int64 = 1
        static let ban: Int64 = 2
        static let allowExperience: Int64 = 8
        static let blockExperience: Int64 = 16
    }

    static func parcelFlag(for kind: ListKind) -> Int64? {
        switch kind {
        case .allowed:
            return ParcelAccessFlags.allowExperience
        case .blocked:
            return ParcelAccessFlags.blockExperience
        case .key:
            return nil
        }
    }

    static func listKinds(for scope: Scope) -> [ListKind] {
        switch scope {
        case .parcel:
            return [.allowed, .blocked]
        case .estate:
            return [.key, .allowed, .blocked]
        }
    }

    struct State: Equatable, Sendable {
        var keyIds: [UUID] = []
        var allowedIds: [UUID] = []
        var blockedIds: [UUID] = []
        var loading = false
        var loaded = false
        var capabilitiesAvailable = false
        var findByNameAvailable = false

        func ids(for kind: ListKind) -> [UUID] {
            switch kind {
            case .key:
                return keyIds
            case .allowed:
                return allowedIds
            case .blocked:
                return blockedIds
            }
        }
    }

    /// Order-preserving dedupe; nil-UUID entries are dropped by the
    /// caller-side parse, duplicates never reach the lists.
    static func deduped(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        return ids.filter { seen.insert($0).inserted }
    }

    enum Presentation: Equatable, Sendable {
        case unsupported
        case loading
        case lists(readOnly: Bool)
    }

    static func presentation(
        state: State,
        canModify: Bool
    ) -> Presentation {
        guard state.capabilitiesAvailable else {
            return .unsupported
        }
        if state.loading && !state.loaded {
            return .loading
        }
        return .lists(readOnly: !canModify)
    }

    enum AddValidation: Equatable, Sendable {
        case valid(UUID)
        case invalidUuid
        case alreadyInList
    }

    static func validateAdd(
        input: String,
        existing: [UUID]
    ) -> AddValidation {
        let trimmed = input.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard let uuid = UUID(uuidString: trimmed) else {
            return .invalidUuid
        }
        if existing.contains(uuid) {
            return .alreadyInList
        }
        return .valid(uuid)
    }

    static func applyingAdd(
        _ uuid: UUID,
        to ids: [UUID]
    ) -> [UUID] {
        deduped(ids + [uuid])
    }

    static func applyingRemove(
        _ uuid: UUID,
        from ids: [UUID]
    ) -> [UUID] {
        ids.filter { $0 != uuid }
    }

    // Label keys (Android settings_land_experiences_* verbatim x11).
    static let tabKey = "parcel.experiences.tab"
    static let unsupportedTitleKey =
        "parcel.experiences.unsupported_title"
    static let unsupportedBodyKey =
        "parcel.experiences.unsupported_body"
    static let loadingKey = "parcel.experiences.loading"
    static let readOnlyNoticeKey =
        "parcel.experiences.read_only_notice"
    static let alreadyInListKey =
        "parcel.experiences.already_in_list"
    static let invalidUuidKey = "parcel.experiences.invalid_uuid"

    private static func chipKey(for kind: ListKind) -> String {
        "parcel.experiences.chip_\(kind.rawValue)"
    }

    static func emptyKey(for kind: ListKind) -> String {
        "parcel.experiences.empty_\(kind.rawValue)"
    }

    static func helperKey(
        scope: Scope,
        kind: ListKind
    ) -> String {
        let scopeName = scope == .parcel ? "parcel" : "estate"
        return "parcel.experiences.\(scopeName)_helper_\(kind.rawValue)"
    }

    private static let englishFallback: [String: String] = [
        tabKey: "Experiences",
        unsupportedTitleKey: "Experiences not supported here",
        loadingKey: "Loading Experiences…",
    ]

    /// Resolve a catalog value, degrading blank or raw-key results
    /// (missing catalog entry) to the English fallback.
    static func resolve(
        key: String,
        localized: (String) -> String
    ) -> String {
        let value = localized(key).trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if value.isEmpty || value == key {
            return englishFallback[key] ?? key
        }
        return value
    }

    static func chipTitle(
        kind: ListKind,
        count: Int,
        localized: (String) -> String
    ) -> String {
        let template = resolve(
            key: chipKey(for: kind),
            localized: localized
        )
        return template.replacingOccurrences(
            of: "{count}",
            with: String(max(0, count))
        )
    }
}
