// Linkpoint for iOS — general ViewerNotice model and queue (U-63 O-U63-5).
//
// Pure-Swift Foundation model (compiled in both LinkpointCore/SwiftPM and
// the iOS app target) closing the 20-key surface gap recorded in
// docs/I18N-IOS.md:L122-L136:
// - Session / disconnect / circuit / caps (4 keys)
// - Chat session / invite (5 keys)
// - Group invite (3 keys)
// - Camera preset errors (3 keys -> banner + CameraView inline slot)
// - Gesture playback errors (4 keys -> banner + TextModeView inline slot)
// - Inventory landmarks unknown (1 key -> banner + TextModeView inline slot)

import Foundation

/// Surface routing category for a `ViewerNotice`.
enum ViewerNoticeCategory: String, Equatable, CaseIterable {
    case session
    case chat
    case group
    case camera
    case textMode
    case general
}

/// The 20 previously unwired core `ViewerNotice` keys from
/// `docs/I18N-IOS.md:L122-L136`. Every key exists in
/// `Localizable.xcstrings` with complete `en`, `fr`, and `ja` translations.
enum ViewerNoticeKey: String, Equatable, CaseIterable {
    // Session / disconnect / circuit / caps (4)
    case sessionDisconnectedBySimulator = "session.disconnected.by_simulator"
    case sessionDisconnectedNoResponse = "session.disconnected.no_response"
    case sessionCircuitNoAnswer = "session.circuit.no_answer"
    case sessionCapsUnreachable = "session.caps.unreachable"

    // Chat session / invite (5)
    case chatSessionClosed = "chat.session.closed"
    case chatSessionClosedReason = "chat.session.closed_reason"
    case chatSessionNoCap = "chat.session.no_cap"
    case chatInviteFailed = "chat.invite.failed"
    case chatInviteRefused = "chat.invite.refused"

    // Group invite (3)
    case groupInviteFailed = "group.invite.failed"
    case groupInviteNoCap = "group.invite.no_cap"
    case groupInviteRefused = "group.invite.refused"

    // Camera preset (3)
    case cameraPresetBuiltinLocked = "camera.preset.builtin_locked"
    case cameraPresetNeedsName = "camera.preset.needs_name"
    case cameraPresetNotFound = "camera.preset.not_found"

    // Gesture (4)
    case gestureFetchFailed = "gesture.fetch_failed"
    case gestureNoAsset = "gesture.no_asset"
    case gestureNotInInventory = "gesture.not_in_inventory"
    case gesturePlayFailed = "gesture.play_failed"

    // Inventory landmarks (1)
    case inventoryLandmarksUnknown = "inventory.landmarks.unknown"

    var category: ViewerNoticeCategory {
        switch self {
        case .sessionDisconnectedBySimulator,
             .sessionDisconnectedNoResponse,
             .sessionCircuitNoAnswer,
             .sessionCapsUnreachable:
            return .session
        case .chatSessionClosed,
             .chatSessionClosedReason,
             .chatSessionNoCap,
             .chatInviteFailed,
             .chatInviteRefused:
            return .chat
        case .groupInviteFailed,
             .groupInviteNoCap,
             .groupInviteRefused:
            return .group
        case .cameraPresetBuiltinLocked,
             .cameraPresetNeedsName,
             .cameraPresetNotFound:
            return .camera
        case .gestureFetchFailed,
             .gestureNoAsset,
             .gestureNotInInventory,
             .gesturePlayFailed,
             .inventoryLandmarksUnknown:
            return .textMode
        }
    }

    var isDisconnect: Bool {
        switch self {
        case .sessionDisconnectedBySimulator, .sessionDisconnectedNoResponse:
            return true
        default:
            return false
        }
    }

    var defaultEnglish: String {
        switch self {
        case .sessionDisconnectedBySimulator:
            return "You were disconnected by the simulator"
        case .sessionDisconnectedNoResponse:
            return "The simulator stopped responding"
        case .sessionCircuitNoAnswer:
            return "The simulator did not answer the circuit request"
        case .sessionCapsUnreachable:
            return "Could not reach the region's capabilities: {reason}"
        case .chatSessionClosed:
            return "The chat session was closed"
        case .chatSessionClosedReason:
            return "The chat session was closed: {reason}"
        case .chatSessionNoCap:
            return "This region does not offer chat session requests"
        case .chatInviteFailed:
            return "Could not answer the chat invitation: {reason}"
        case .chatInviteRefused:
            return "The chat invitation answer was refused (HTTP {status})"
        case .groupInviteFailed:
            return "Could not answer the group invitation: {reason}"
        case .groupInviteNoCap:
            return "This region cannot answer an offline group invitation"
        case .groupInviteRefused:
            return "The group invitation answer was refused (HTTP {status})"
        case .cameraPresetBuiltinLocked:
            return "Built-in camera presets can't be deleted — reset restores the defaults"
        case .cameraPresetNeedsName:
            return "Camera preset needs a name"
        case .cameraPresetNotFound:
            return "No camera preset named \"{name}\""
        case .gestureFetchFailed:
            return "Could not fetch that gesture"
        case .gestureNoAsset:
            return "That gesture has no asset to play"
        case .gestureNotInInventory:
            return "That gesture is not in the loaded inventory"
        case .gesturePlayFailed:
            return "Could not play that gesture: {reason}"
        case .inventoryLandmarksUnknown:
            return "The Landmarks folder is not known yet — fetch inventory first"
        }
    }

    /// Structured descriptor for this notice (G-685-1): the six
    /// session/chat keys covered by the c684 factories emit through
    /// them, so key and argument names stay canonical base
    /// StringKeys; the remaining keys carry their substitutions
    /// verbatim under their own catalog key.
    func descriptor(
        substitutions: [String: String] = [:]
    ) -> LocalizedMessage {
        switch self {
        case .sessionCapsUnreachable:
            return .sessionCapsUnreachable(
                reason: substitutions["reason"] ?? ""
            )
        case .sessionCircuitNoAnswer:
            return .sessionCircuitNoAnswer
        case .sessionDisconnectedBySimulator:
            return .sessionDisconnectedBySimulator
        case .sessionDisconnectedNoResponse:
            return .sessionDisconnectedNoResponse
        case .chatSessionClosedReason:
            return .chatSessionClosed(
                reason: substitutions["reason"] ?? ""
            )
        case .chatInviteFailed:
            return .chatInviteFailed(
                reason: substitutions["reason"] ?? ""
            )
        default:
            return LocalizedMessage(key: rawValue, args: substitutions)
        }
    }

    /// Plain-language fallback for the jargon guard: the resolved
    /// template with its placeholder clauses removed, so a
    /// substituted diagnostic never reaches the user while the
    /// localized sentence itself survives.
    func plainFallback(template: String) -> String {
        var fallback = template
        for name in ["reason", "status", "name"] {
            fallback = fallback.replacingOccurrences(
                of: " (HTTP {\(name)})",
                with: ""
            )
            fallback = fallback.replacingOccurrences(
                of: " : {\(name)}",
                with: ""
            )
            fallback = fallback.replacingOccurrences(
                of: ": {\(name)}",
                with: ""
            )
            fallback = fallback.replacingOccurrences(
                of: ":\u{FF1A}{\(name)}",
                with: ""
            )
            fallback = fallback.replacingOccurrences(
                of: "\"{\(name)}\"",
                with: "that name"
            )
            fallback = fallback.replacingOccurrences(
                of: "{\(name)}",
                with: ""
            )
        }
        return fallback.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }

    /// Resolves this key in `locale` and substitutes shell-side placeholders
    /// (`{name}`, `{reason}`, `{status}`, etc.) through the
    /// `LocalizedMessage` descriptor, applying the base
    /// protocol-jargon guard at the surface (G-685-1).
    func localizedMessage(
        locale: Locale = .current,
        substitutions: [String: String] = [:],
        resolver: ((_ key: String, _ locale: Locale) -> String?)? = nil
    ) -> String {
        let template: String
        if let resolver, let resolved = resolver(rawValue, locale), !resolved.isEmpty {
            template = resolved
        } else {
            let localized = LocalizedStrings.resolve(
                L10nKey(rawValue: rawValue),
                locale: locale
            )
            template = localized == rawValue ? defaultEnglish : localized
        }
        return descriptor(substitutions: substitutions)
            .userFacingRendered(
                template: template,
                fallback: plainFallback(template: template)
            )
    }
}

/// One surfaced `ViewerNotice` displayed by `ViewerNoticeBannerView` and/or
/// sheet-level inline error slots (`CameraView`, `TextModeView`).
struct ViewerNoticeItem: Identifiable, Equatable {
    let id: UUID
    let key: String?
    let category: ViewerNoticeCategory
    let message: String
    let isDisconnect: Bool
    let receivedAt: Date

    init(
        id: UUID = UUID(),
        key: String? = nil,
        category: ViewerNoticeCategory = .general,
        message: String,
        isDisconnect: Bool = false,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.key = key
        self.category = category
        self.message = message
        self.isDisconnect = isDisconnect
        self.receivedAt = receivedAt
    }
}

/// Bounded, deduplicating queue of active `ViewerNoticeItem`s.
final class ViewerNoticeQueue {
    static let maxItems = 20

    private(set) var items: [ViewerNoticeItem] = []

    @discardableResult
    func enqueue(_ item: ViewerNoticeItem) -> ViewerNoticeItem {
        let trimmed = item.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return item }
        items.removeAll { $0.category == item.category && $0.message == trimmed }
        let normalized = ViewerNoticeItem(
            id: item.id,
            key: item.key,
            category: item.category,
            message: trimmed,
            isDisconnect: item.isDisconnect,
            receivedAt: item.receivedAt
        )
        items.insert(normalized, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        return normalized
    }

    func dismiss(id: UUID) {
        items.removeAll { $0.id == id }
    }

    func dismiss(category: ViewerNoticeCategory) {
        items.removeAll { $0.category == category }
    }

    func clear() {
        items.removeAll()
    }

    func latest(in category: ViewerNoticeCategory) -> ViewerNoticeItem? {
        items.first { $0.category == category }
    }
}
