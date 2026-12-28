// SessionModalCoordinator.swift — Centralized @Observable session modal
// coordinator with dismissal handoff and deterministic prompt priority queue.
//
// Owned by `SessionShellContainer` and injected into the SwiftUI environment
// for both `SessionShellHost` (six-tab) and `DockedSessionHost` (docked).
// Replaces competing sibling `.sheet` stacks with one root `.sheet(item:onDismiss:)`
// so UIKit never drops concurrent presentations.

import Foundation
import Observation

/// Every modal tool sheet reachable from the connected session shell
/// (top header, World banner, `AccountHubSheet`, or `MoreHubView` / grouped hubs).
enum SessionToolSheet: String, Identifiable, Equatable, Hashable {
    case macroConsole
    case textMode
    case gestures
    case minimap
    case camera
    case quickPrefs
    case director
    case lodSettings
    case voiceMixer
    case voiceModeration
    case soundSettings
    case privacy
    case motionSmoothing
    case language
    case accessibility
    case controls
    case clientAo
    case shadowDetail
    case graphicsSettings
    case glow
    case assetStreaming
    case cache
    case omnifilter
    case bugReports
    case diagnostics
    case helpAndAbout
    case localRegion
    case dockedLayout
    case appearance
    case updates
    case balance
    case spendGuardrails
    case groups
    case savedAccounts
    case chatLogs
    case notifications
    case inventory
    case outfits
    case avatarHealth
    case assetUpload
    case presenceSettings
    case backgroundSession
    case developerSettings
    case calendarComposer
    case contacts
    case parcelInfo
    case experiences
    case regionEstate
    case pathfinding
    case objects
    case areaSearch
    case blocked
    case mcpAgent
    case marketplaceListings
    case scriptDebugConsole
    case scriptInfo

    var id: String { rawValue }
}

/// Grouped hub sheets opened from `MoreHubView` when a `MoreScreen`
/// destination aggregates multiple live iOS tools or settings panes.
enum SessionHubSheet: String, Identifiable, Equatable, Hashable, CaseIterable {
    case settings
    case controls
    case diagnostics

    var id: String { rawValue }
}

/// Unified destination presented by `SessionShellContainer`'s single root
/// `.sheet(item:onDismiss:)` modifier.
enum SessionModalDestination: Identifiable, Equatable {
    // MARK: - User modals

    case accountHub
    case residentProfile(ResidentProfileTarget)
    case viewerUriGroupProfile(ViewerUriGroupProfilePresentation)
    case viewerUriExperienceProfile(ViewerUriExperienceProfilePresentation)
    case viewerUriDetail(ViewerUriDetailPresentation)
    case messages
    case gridSearch
    case areaSearch
    case outfits
    case marketplace(URL)
    case voiceControls(SplitCockpitHeaderPolicy.VoiceHeaderPlan)
    case tool(SessionToolSheet)
    case hub(SessionHubSheet)
    case unavailable(UnavailableFeatureNotice)

    // MARK: - System prompts (ordered by `promptPriority`)

    case scriptDebitCaution(ScriptPermissionPrompt)
    case lindenPayment(PaymentTarget)
    case mcpApproval(McpPendingToolApproval)
    case scriptPermission(ScriptPermissionPrompt)
    case scriptDialog(id: String)
    case notificationDrawer

    var id: String {
        switch self {
        case .accountHub:
            return "user_account_hub"
        case .residentProfile(let target):
            return "user_resident_profile_\(target.id.uuidString)"
        case .viewerUriGroupProfile(let presentation):
            return "user_viewer_uri_group_\(presentation.id.uuidString)"
        case .viewerUriExperienceProfile(let presentation):
            return "user_viewer_uri_experience_\(presentation.id.uuidString)"
        case .viewerUriDetail(let detail):
            return "user_\(detail.id)"
        case .messages:
            return "user_messages"
        case .gridSearch:
            return "user_grid_search"
        case .areaSearch:
            return "user_area_search"
        case .outfits:
            return "user_outfits"
        case .marketplace(let url):
            return "user_marketplace_\(url.absoluteString)"
        case .voiceControls:
            return "user_voice_controls"
        case .tool(let tool):
            return "user_tool_\(tool.id)"
        case .hub(let hub):
            return "user_hub_\(hub.id)"
        case .unavailable(let notice):
            return "user_unavailable_\(notice.id)"
        case .scriptDebitCaution(let prompt):
            return "prompt_script_debit_caution_\(prompt.id)"
        case .lindenPayment(let target):
            return "prompt_linden_payment_\(target.id)"
        case .mcpApproval(let approval):
            return "prompt_mcp_approval_\(approval.id.uuidString)"
        case .scriptPermission(let prompt):
            return "prompt_script_permission_\(prompt.id)"
        case .scriptDialog(let dialogId):
            return "prompt_script_dialog_\(dialogId)"
        case .notificationDrawer:
            return "prompt_notification_drawer"
        }
    }

    /// Lower numeric priority = higher urgency. Non-prompt user modals return `nil`.
    var promptPriority: Int? {
        switch self {
        case .scriptDebitCaution:
            return 0
        case .lindenPayment:
            return 1
        case .mcpApproval:
            return 2
        case .scriptPermission:
            return 3
        case .scriptDialog:
            return 4
        case .notificationDrawer:
            return 5
        case .accountHub, .residentProfile, .viewerUriGroupProfile, .viewerUriExperienceProfile,
             .viewerUriDetail, .messages, .gridSearch,
             .areaSearch, .outfits, .marketplace, .voiceControls, .tool, .hub, .unavailable:
            return nil
        }
    }

    var isSystemPrompt: Bool {
        promptPriority != nil
    }
}

/// Centralized modal coordinator for a connected session.
///
/// Guarantees that at most one modal sheet is presented at any moment:
/// - `transition(to:)` closes any active sheet first, records `pendingTransition`,
///   and promotes it inside `handleDismiss()` once UIKit finishes dismissal.
/// - `enqueuePrompt(_:)` queues background system prompts in deterministic
///   priority order (script debit caution > Linden payment > MCP tool approval >
///   script permission > script dialog > notification drawer) when a sheet is active or dismissing,
///   and promotes the highest-priority prompt in `handleDismiss()` when no
///   `pendingTransition` is waiting.
@MainActor
@Observable
final class SessionModalCoordinator {
    /// Currently presented modal bound to the single root `.sheet(item:onDismiss:)`.
    private(set) var activeModal: SessionModalDestination?

    /// Next user-requested modal waiting for the current sheet's dismissal to finish.
    private(set) var pendingTransition: SessionModalDestination?

    /// Background system prompts waiting in deterministic priority order.
    private(set) var promptQueue: [SessionModalDestination] = []

    /// True between clearing `activeModal` and UIKit invoking `handleDismiss()`.
    private(set) var isDismissing: Bool = false

    /// Optional `SettingsDestination.rawValue` to push immediately when
    /// presenting `.hub(.settings)` from a `MoreHubView` search result.
    private(set) var pendingSettingsDestinationId: String?

    @ObservationIgnored private var dismissingModal: SessionModalDestination?

    init() {}

    /// Present `UnifiedSettingsHubView` optionally pushed directly to a
    /// `SettingsDestination` raw value (e.g. from `MoreHubView` search).
    func presentSettings(destinationId: String? = nil) {
        pendingSettingsDestinationId = destinationId
        present(.hub(.settings))
    }

    /// Present a modal immediately when idle, or hand off cleanly via
    /// `transition(to:)` if another modal is currently active or dismissing.
    func present(_ destination: SessionModalDestination) {
        if activeModal == destination && !isDismissing {
            return
        }
        if pendingTransition == destination {
            return
        }
        if activeModal == nil && !isDismissing {
            activeModal = destination
        } else {
            transition(to: destination)
        }
    }

    /// Transition cleanly to `destination`.
    ///
    /// When a sheet is currently active, records `pendingTransition` and sets
    /// `activeModal = nil` so UIKit completes dismissal before `handleDismiss()`
    /// promotes `pendingTransition`.
    func transition(to destination: SessionModalDestination) {
        if activeModal == destination && !isDismissing {
            return
        }
        if let current = activeModal {
            dismissingModal = current
            pendingTransition = destination
            isDismissing = true
            activeModal = nil
        } else if isDismissing {
            pendingTransition = destination
        } else {
            activeModal = destination
        }
    }

    /// Enqueue a background system prompt by urgency.
    ///
    /// Presents immediately when no modal is active, no dismissal is in flight,
    /// and no user `pendingTransition` is waiting; otherwise inserts into
    /// `promptQueue` sorted by ascending `promptPriority` (FIFO within ties).
    func enqueuePrompt(_ destination: SessionModalDestination) {
        if activeModal?.id == destination.id && !isDismissing {
            return
        }
        if pendingTransition?.id == destination.id {
            return
        }
        if promptQueue.contains(where: { $0.id == destination.id }) {
            return
        }
        if activeModal == nil && !isDismissing && pendingTransition == nil {
            activeModal = destination
            return
        }
        insertPromptByPriority(destination)
    }

    /// Remove any queued prompts matching `predicate` (e.g. when a prompt is
    /// answered or cancelled externally before being presented).
    func removeQueuedPrompts(where predicate: (SessionModalDestination) -> Bool) {
        promptQueue.removeAll(where: predicate)
    }

    /// Programmatically dismiss the currently active modal, if any.
    func dismiss() {
        guard let current = activeModal else { return }
        dismissingModal = current
        isDismissing = true
        activeModal = nil
    }

    /// Programmatically dismiss the currently active modal if it matches `predicate`.
    func dismissIfActive(where predicate: (SessionModalDestination) -> Bool) {
        guard let current = activeModal, predicate(current) else { return }
        dismiss()
    }

    /// Called from the root `.sheet(item:)` binding setter when SwiftUI/UIKit
    /// initiates dismissal (interactive swipe-down or `@Environment(\.dismiss)`).
    func beginDismissFromBinding() {
        guard let current = activeModal else { return }
        dismissingModal = current
        isDismissing = true
        activeModal = nil
    }

    /// Called from the root `.sheet(item:onDismiss:)` callback once UIKit
    /// completes dismissal.
    ///
    /// Returns the destination that was just dismissed so the host can clean up
    /// backing store state, then promotes `pendingTransition` (if any) or the
    /// highest-priority queued system prompt.
    @discardableResult
    func handleDismiss() -> SessionModalDestination? {
        let dismissed = dismissingModal ?? activeModal
        dismissingModal = nil
        isDismissing = false
        activeModal = nil

        if dismissed == .hub(.settings), pendingTransition != .hub(.settings) {
            pendingSettingsDestinationId = nil
        }

        if let next = pendingTransition {
            pendingTransition = nil
            activeModal = next
        } else if !promptQueue.isEmpty {
            activeModal = promptQueue.removeFirst()
        }

        return dismissed
    }

    /// Clear all modal state (e.g. on session disconnect).
    func reset() {
        activeModal = nil
        pendingTransition = nil
        promptQueue.removeAll()
        isDismissing = false
        dismissingModal = nil
        pendingSettingsDestinationId = nil
    }

    /// Route a My Profile request through `SocialChatStore.openMyProfile` and
    /// transition cleanly to `.residentProfile(target)` without launching any
    /// competing hub sheet.
    @discardableResult
    func openMyProfile(
        using socialChatStore: SocialChatStore,
        selfId: UUID?,
        displayName: String?
    ) -> ResidentProfileTarget? {
        socialChatStore.openMyProfile(id: selfId, name: displayName)
        guard let target = socialChatStore.profileTarget else {
            if activeModal == .accountHub {
                dismiss()
            }
            return nil
        }
        transition(to: .residentProfile(target))
        return target
    }

    // MARK: - Priority Queue Helpers

    private func insertPromptByPriority(_ destination: SessionModalDestination) {
        let incomingPriority = destination.promptPriority ?? Int.max
        if let insertionIndex = promptQueue.firstIndex(where: {
            ($0.promptPriority ?? Int.max) > incomingPriority
        }) {
            promptQueue.insert(destination, at: insertionIndex)
        } else {
            promptQueue.append(destination)
        }
    }
}
