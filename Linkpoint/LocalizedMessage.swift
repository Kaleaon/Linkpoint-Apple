// Linkpoint for iOS — structured localized message descriptor.
//
// Mirrors linkpoint-base `LocalizedMessage` (base 1d7b1ed6,
// src/commonMain/kotlin/app/linkpoint/core/i18n/LocalizedMessage.kt):
// a canonical string-catalog key plus named `{variable}`
// substitution arguments. Core subsystems that do not hold a
// session emit descriptors so the shell can render plain-language
// copy in the active language, while raw protocol or HTTP details
// stay in separate diagnostic properties and never reach the user.
//
// iOS parameters: resolution goes through `AppLocalization`
// (Localizable.xcstrings, en/fr/ja) with the caller's `Locale`
// (SwiftUI environment or bridge locale), never the OS process
// locale, so live language switching applies. Pure Swift and
// Foundation-only: no UIKit, no linkpoint_base dependency, so
// LinkpointCore and `swift test` keep building everywhere.

import Foundation

/// A structured user-facing message: catalog key + named args.
struct LocalizedMessage: Equatable, Hashable, Sendable {
    /// Canonical `Localizable.xcstrings` / base StringKeys key.
    let key: String

    /// Named `{variable}` substitution arguments.
    let args: [String: String]

    init(key: String, args: [String: String] = [:]) {
        self.key = key
        self.args = args
    }

    /// Convenience factory mirroring base `LocalizedMessage.of`.
    static func of(
        _ key: String,
        _ args: (String, String)...
    ) -> LocalizedMessage {
        LocalizedMessage(
            key: key,
            args: Dictionary(args, uniquingKeysWith: { _, last in last })
        )
    }

    /// Resolves this message in `locale` through the catalog,
    /// applying `{variable}` substitution for `args`. Unknown
    /// placeholders stay literal; argument values are never
    /// re-scanned (see `AppLocalization.substitutePlaceholders`).
    func resolve(
        locale: Locale = Locale(identifier: "en"),
        bundle: Bundle = .main
    ) -> String {
        AppLocalization.string(
            key,
            locale: locale,
            bundle: bundle,
            placeholders: args
        )
    }

    /// Renders an already-resolved catalog template with `args`.
    /// Split from `resolve` so template rendering is testable
    /// without a bundle, matching the base test vectors.
    func rendered(template: String) -> String {
        AppLocalization.substitutePlaceholders(template, values: args)
    }

    /// Protocol/core jargon that must never appear in resolved
    /// user-facing copy (base LocalizedMessageTest forbidden list).
    static let protocolJargonTerms: [String] = [
        "ProvisionVoiceAccountRequest",
        "ParcelVoiceInfoRequest",
        "VoiceSignalingRequest",
        "EventQueueGet",
        "UpdateAgentLanguage",
        "ICE",
        "WebRTC",
        "in core",
    ]

    /// True when `text` exposes any forbidden jargon term.
    static func containsProtocolJargon(_ text: String) -> Bool {
        protocolJargonTerms.contains { text.contains($0) }
    }
}


/// Session 2016: raw-error classification for user-facing copy,
/// mirroring Android `classifyRawErrorMessageResId` +
/// `Throwable.toUserFacingError` (LocalizedCoreMessages.kt,
/// estate/material routing 10fd2b2e). Raw exception text, UUIDs,
/// capability names, and HTTP status codes never reach the user:
/// a raw message maps to a plain localized catalog key, or to
/// the caller's fallback when nothing classifies. Category
/// order is Android's exactly: timeout, not-connected,
/// capability, server, offline, fallback.
enum UserFacingErrorCategory: Equatable, Sendable {
    case timeout
    case notConnected
    case capabilityUnavailable
    case serverRequestFailed
    case offline
    case fallback

    /// Catalog key (Android `R.string` name) for classified
    /// categories; nil for `.fallback`, where the caller's
    /// fallback key or literal governs.
    var messageKey: String? {
        switch self {
        case .timeout: return "core_error_timeout"
        case .notConnected: return "core_notice_not_connected"
        case .capabilityUnavailable:
            return "core_error_capability_unavailable"
        case .serverRequestFailed:
            return "core_error_server_request_failed"
        case .offline: return "core_error_offline"
        case .fallback: return nil
        }
    }
}

/// What a caller should show for a raw error: a catalog key to
/// resolve, or an already-localized literal fallback.
enum UserFacingErrorResolution: Equatable, Sendable {
    case catalogKey(String)
    case literal(String)
}

enum UserFacingErrorClassifier {
    /// Android `R.string.core_error_generic`.
    static let genericKey = "core_error_generic"

    /// Android `HTTP_STATUS_ERROR_PATTERN`:
    /// `\b(?:http|status)\s*[:=]?\s*[45]\d{2}\b`, case-insensitive.
    private static let httpStatusPattern: NSRegularExpression? =
        try? NSRegularExpression(
            pattern: "\\b(?:http|status)\\s*[:=]?\\s*[45]\\d{2}\\b",
            options: [.caseInsensitive]
        )

    static func category(
        rawMessage: String?
    ) -> UserFacingErrorCategory {
        guard let rawMessage else { return .fallback }
        let msg = rawMessage.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !msg.isEmpty else { return .fallback }
        let lower = msg.lowercased()
        if lower.contains("timed out") || lower.contains("timeout") {
            return .timeout
        }
        if lower.contains("not connected")
            || lower.contains("disconnected") {
            return .notConnected
        }
        if lower.contains("no capability")
            || (lower.contains("capability")
                && (lower.contains("unavailable")
                    || lower.contains("not available")
                    || lower.contains("missing")))
            || lower.contains("missing scriptresourcesummary")
            || lower.contains("scriptresourcedetails")
            || lower.contains("fetchinventorydescendents2")
            || lower.contains("fetchlibdescendents2") {
            return .capabilityUnavailable
        }
        if hasHttpStatusCode(msg)
            || lower.contains("byte limit")
            || lower.contains("empty response")
            || lower.contains("unrecognized") {
            return .serverRequestFailed
        }
        if lower.contains("unable to resolve host")
            || lower.contains("network is unreachable")
            || lower.contains("connection refused")
            || lower.contains("connection reset")
            || lower.contains("no route to host") {
            return .offline
        }
        return .fallback
    }

    private static func hasHttpStatusCode(_ msg: String) -> Bool {
        guard let httpStatusPattern else { return false }
        let range = NSRange(msg.startIndex..., in: msg)
        return httpStatusPattern.firstMatch(
            in: msg, range: range
        ) != nil
    }

    /// Android `classifyRawErrorMessageResId(raw, fallbackResId)`:
    /// the classified key, else the caller's fallback key.
    static func messageKey(
        rawMessage: String?,
        fallbackKey: String = genericKey
    ) -> String {
        category(rawMessage: rawMessage).messageKey ?? fallbackKey
    }

    /// Android `toUserFacingError(context, fallbackMessage)`:
    /// a classified key wins; otherwise the non-blank literal
    /// fallback; a blank fallback degrades to the generic key.
    /// The literal is returned untrimmed, as on Android.
    static func resolve(
        rawMessage: String?,
        fallbackMessage: String
    ) -> UserFacingErrorResolution {
        if let key = category(rawMessage: rawMessage).messageKey {
            return .catalogKey(key)
        }
        let trimmed = fallbackMessage.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty
            ? .catalogKey(genericKey)
            : .literal(fallbackMessage)
    }
}

extension Error {
    /// Session 2016: `Throwable.toUserFacingError` counterpart.
    /// Classifies `localizedDescription` without ever surfacing
    /// it; callers resolve the returned key through the catalog.
    /// Diagnostic logging stays with the caller (Android logs
    /// under its `logTag` before classifying).
    func userFacingMessageKey(
        fallbackKey: String = UserFacingErrorClassifier.genericKey
    ) -> String {
        UserFacingErrorClassifier.messageKey(
            rawMessage: localizedDescription,
            fallbackKey: fallbackKey
        )
    }
}

// MARK: - Mirror cycle 1109: URLError arm + invariant formatting

// s2016 (68fc54e1) landed the raw-message classifier mid-leg;
// this cycle adds the arms it left owed from Android 10fd2b2e:
// the throwable-type classification translated to iOS
// `URLError` codes, cancellation suppression (Android material
// sites rethrow CancellationException instead of reporting
// it), the Locale.ROOT hex/UV invariant formatting, and a
// guard against Android's material save/load fallback
// conflation. No raw text is surfaced by any of these.

extension UserFacingErrorClassifier {
    /// iOS-parameter throwable-type arm: Android
    /// SocketTimeout/Timeout -> timeout; UnknownHost/Connect/
    /// NoRoute/Socket/SSL -> offline. `URLError` equivalents:
    /// timedOut -> timeout, notConnectedToInternet ->
    /// notConnected, host/connect/DNS/TLS -> offline.
    /// Cancellation returns nil (surface nothing); unmapped
    /// codes return `.fallback` so the caller can still try
    /// raw-message classification.
    static func category(
        urlErrorCode: URLError.Code
    ) -> UserFacingErrorCategory? {
        switch urlErrorCode {
        case .cancelled:
            return nil
        case .timedOut:
            return .timeout
        case .notConnectedToInternet:
            return .notConnected
        case .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .networkConnectionLost,
             .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired:
            return .offline
        default:
            return .fallback
        }
    }

    /// Catalog key for a `URLError`, or nil when cancelled
    /// (surface nothing). Fallback/unmapped codes yield the
    /// caller's fallback key, matching `messageKey(rawMessage:)`.
    static func messageKey(
        urlErrorCode: URLError.Code,
        fallbackKey: String = genericKey
    ) -> String? {
        guard let category = category(urlErrorCode: urlErrorCode)
        else { return nil }
        return category.messageKey ?? fallbackKey
    }

    /// Material fallback guard: Android 10fd2b2e routes
    /// material save failures through the load-failed string,
    /// so a save error reports that loading failed. Here the
    /// save key must differ from the load key; conflated or
    /// blank keys return nil so the host must supply a real
    /// save string instead of silently misreporting.
    static func materialFallbackKey(
        isSave: Bool,
        loadKey: String,
        saveKey: String
    ) -> String? {
        if isSave {
            if saveKey.isEmpty || saveKey == loadKey { return nil }
            return saveKey
        }
        return loadKey.isEmpty ? nil : loadKey
    }
}

/// Locale-invariant material field formatting (Android
/// Locale.US -> Locale.ROOT arm of 10fd2b2e): hex colour and
/// UV numeric fields are parsed back, so they must never
/// follow the user's locale (comma decimals, localised
/// digits). Origin defects not copied: Android accepts
/// unbounded decimals and formats non-finite values as
/// "NaN"/"Infinity", which do not parse back; here decimals
/// clamp to 0...6 and non-finite values format as zero.
enum MaterialInvariantFormat {
    /// "#RRGGBB", channels clamped to 0...1, scaled by 255
    /// and rounded; non-finite channels clamp to 0.
    static func hexColor(
        red: Float, green: Float, blue: Float
    ) -> String {
        func channel(_ value: Float) -> Int {
            guard value.isFinite else { return 0 }
            let clamped = min(max(value, 0), 1)
            return min(max(Int((clamped * 255).rounded()), 0), 255)
        }
        return String(
            format: "#%02X%02X%02X",
            locale: Locale(identifier: "en_US_POSIX"),
            channel(red), channel(green), channel(blue)
        )
    }

    /// Dot-decimal numeric field, POSIX locale, decimals
    /// clamped to 0...6; non-finite values format as zero.
    static func uvNumber(value: Float, decimals: Int = 2) -> String {
        let places = min(max(decimals, 0), 6)
        let safe = value.isFinite ? value : 0
        return String(
            format: "%.*f",
            locale: Locale(identifier: "en_US_POSIX"),
            places, Double(safe)
        )
    }
}

// MARK: - Session s2016: authoring/estate error specs

// Android d7141451 (in f016491c..7be14e1c) localizes material,
// pathfinding and region-debug-console errors through typed
// error -> LocalizedStringSpec mapping
// (LocalizedCoreAuthoringAndEstateMessages.kt). The iOS shell
// had the raw-message classifier (above) but no typed spec
// layer and none of the 43 catalog keys. This is that layer:
// each typed error resolves to a LocalizedMessage (catalog key
// + named args) with Android's exact branch rules - a trimmed
// non-blank name/detail selects the named/detail variant,
// otherwise the plain variant; an HTTP status selects the
// status variant. Host call sites (material editor, estate
// pathfinding tab, region debug console) adopt these specs
// instead of surfacing raw error text; diagnostic logging
// stays with the host under the Android log tags below.

/// Android `MaterialAuthoringError` cases.
enum MaterialAuthoringErrorKind: Equatable, Sendable {
    case unresolvedItem
    case notAMaterial
    case libraryMaterialReadOnly
    case materialInTrash
    case noModifyPermission
    case libraryFolderReadOnly
    case trashFolderReadOnly
    case capabilityUnavailable
    case updateRequestHttpError
    case malformedUpdateResponse
    case uploadDeniedByRegion
    case uploadHttpError
    case saveFailedState
    case invalidAssetId
    case createTimeout

    /// Android fallback for untyped material failures
    /// (`R.string.material_editor_save_failed`) and the
    /// diagnostic log tag for the raw error.
    static let fallbackKey = "material_editor_save_failed"
    static let logTag = "MaterialEditor"

    func spec(
        itemName: String? = nil,
        httpStatus: Int? = nil,
        detail: String? = nil
    ) -> LocalizedMessage {
        let name = itemName?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let cleanName = (name?.isEmpty == false) ? name : nil
        let rawDetail = detail?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let cleanDetail = (rawDetail?.isEmpty == false)
            ? rawDetail : nil
        switch self {
        case .unresolvedItem:
            return .of("material_editor_error_unresolved_item")
        case .notAMaterial:
            if let cleanName {
                return .of(
                    "material_editor_error_not_a_material_named",
                    ("name", cleanName)
                )
            }
            return .of("material_editor_error_not_a_material")
        case .libraryMaterialReadOnly:
            return .of("material_editor_error_library_read_only")
        case .materialInTrash:
            return .of("material_editor_error_in_trash")
        case .noModifyPermission:
            if let cleanName {
                return .of(
                    "material_editor_error_no_modify_named",
                    ("name", cleanName)
                )
            }
            return .of("material_editor_error_no_modify")
        case .libraryFolderReadOnly:
            return .of(
                "material_editor_error_library_folder_read_only"
            )
        case .trashFolderReadOnly:
            return .of(
                "material_editor_error_trash_folder_read_only"
            )
        case .capabilityUnavailable:
            return .of(
                "material_editor_error_capability_unavailable"
            )
        case .updateRequestHttpError:
            if let httpStatus {
                return .of(
                    "material_editor_error_update_request_http_status",
                    ("status", String(httpStatus))
                )
            }
            return .of(
                "material_editor_error_update_request_http"
            )
        case .malformedUpdateResponse:
            return .of("material_editor_error_malformed_response")
        case .uploadDeniedByRegion:
            if let cleanDetail {
                return .of(
                    "material_editor_error_upload_denied_detail",
                    ("detail", cleanDetail)
                )
            }
            return .of("material_editor_error_upload_denied")
        case .uploadHttpError:
            if let httpStatus {
                return .of(
                    "material_editor_error_upload_http_status",
                    ("status", String(httpStatus))
                )
            }
            return .of("material_editor_error_upload_http")
        case .saveFailedState:
            if let cleanDetail {
                return .of(
                    "material_editor_error_save_failed_state_detail",
                    ("detail", cleanDetail)
                )
            }
            return .of("material_editor_error_save_failed_state")
        case .invalidAssetId:
            return .of("material_editor_error_invalid_asset_id")
        case .createTimeout:
            if let cleanName {
                return .of(
                    "material_editor_error_create_timeout_named",
                    ("name", cleanName)
                )
            }
            return .of("material_editor_error_create_timeout")
        }
    }
}

/// Android `PathfindingError` cases.
enum PathfindingErrorKind: Equatable, Sendable {
    case unavailableInRegion
    case permissionDeniedNavMesh
    case permissionDeniedTerrain
    case capabilityUnavailable(capabilityName: String)
    case invalidLinksetUseType
    case httpError(capabilityName: String, statusCode: Int)
    case agentStateLoadFailed
    case navMeshStatusLoadFailed
    case refreshFailed
    case rebakeFailed
    case linksetUpdateFailed
    case terrainWalkabilityUpdateFailed

    /// Android build-studio fallback key and log tag.
    static let linksetUpdateFailedKey =
        "settings_estate_pathfinding_linkset_update_failed"
    static let logTag = "Pathfinding"

    var spec: LocalizedMessage {
        switch self {
        case .unavailableInRegion:
            return .of(
                "settings_estate_pathfinding_error_unavailable_in_region"
            )
        case .permissionDeniedNavMesh:
            return .of(
                "settings_estate_pathfinding_error_permission_denied_navmesh"
            )
        case .permissionDeniedTerrain:
            return .of(
                "settings_estate_pathfinding_error_permission_denied_terrain"
            )
        case .capabilityUnavailable(let capabilityName):
            return .of(
                "settings_estate_pathfinding_error_capability_unavailable",
                ("capability", capabilityName)
            )
        case .invalidLinksetUseType:
            return .of(
                "settings_estate_pathfinding_error_invalid_linkset_use_type"
            )
        case .httpError(let capabilityName, let statusCode):
            return .of(
                "settings_estate_pathfinding_error_http",
                ("capability", capabilityName),
                ("status", String(statusCode))
            )
        case .agentStateLoadFailed:
            return .of(
                "settings_estate_pathfinding_error_agent_state_load_failed"
            )
        case .navMeshStatusLoadFailed:
            return .of(
                "settings_estate_pathfinding_error_navmesh_status_load_failed"
            )
        case .refreshFailed:
            return .of(
                "settings_estate_pathfinding_error_refresh_failed"
            )
        case .rebakeFailed:
            return .of(
                "settings_estate_pathfinding_error_rebake_failed"
            )
        case .linksetUpdateFailed:
            return .of(
                "settings_estate_pathfinding_error_linkset_update_failed"
            )
        case .terrainWalkabilityUpdateFailed:
            return .of(
                "settings_estate_pathfinding_error_terrain_walkability_update_failed"
            )
        }
    }

    /// Android `resolveBuildStudioPathfindingErrorMessage`:
    /// a non-blank host message wins verbatim, else the last
    /// typed error's spec key, else the linkset fallback key.
    static func buildStudioResolution(
        message: String,
        lastError: PathfindingErrorKind?
    ) -> UserFacingErrorResolution {
        if !message.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            return .literal(message)
        }
        if let lastError {
            return .catalogKey(lastError.spec.key)
        }
        return .catalogKey(linksetUpdateFailedKey)
    }
}

/// Android `RegionDebugConsoleError` cases.
enum RegionDebugConsoleErrorKind: Equatable, Sendable {
    case notConnected
    case permissionDenied
    case capabilityUnavailable
    case httpError(capabilityName: String, statusCode: Int)
    case requestFailed(detail: String?)
    case unknown

    var spec: LocalizedMessage {
        switch self {
        case .notConnected:
            return .of("region_debug_console_error_not_connected")
        case .permissionDenied:
            return .of("region_debug_console_error_permission_denied")
        case .capabilityUnavailable:
            return .of(
                "region_debug_console_error_capability_unavailable"
            )
        case .httpError(let capabilityName, let statusCode):
            return .of(
                "region_debug_console_error_http",
                ("capability", capabilityName),
                ("status", String(statusCode))
            )
        case .requestFailed(let detail):
            let clean = detail?.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if let clean, !clean.isEmpty {
                return .of(
                    "region_debug_console_error_request_failed_detail",
                    ("detail", clean)
                )
            }
            return .of("region_debug_console_error_request_failed")
        case .unknown:
            return .of("region_debug_console_error_unknown")
        }
    }
}
