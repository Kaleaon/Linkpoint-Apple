// Linkpoint for iOS — Root session prompt priority router.
//
// Pure-Swift state machine backing `SessionPromptPresenter` so live
// teleport, SLurl confirmation, L$ payment, and script dialog prompts
// are ordered deterministically and never silently dropped when a
// secondary tool sheet is open or the user is browsing Settings.

import Foundation

/// Live session prompt kinds routed at the root above the tabbed shell,
/// ordered from highest to lowest presentation priority.
enum SessionPromptKind: String, CaseIterable, Codable, Equatable, Hashable, Identifiable {
    case teleportProgress
    case externalTeleportConfirm
    case payment
    case scriptDialog

    var id: String { rawValue }

    /// Lower numeric rank = higher priority.
    var priorityRank: Int {
        switch self {
        case .teleportProgress: return 0
        case .externalTeleportConfirm: return 1
        case .payment: return 2
        case .scriptDialog: return 3
        }
    }

    /// True when the prompt presents as a full-screen modal cover;
    /// false when it presents as a confirmation alert.
    var usesFullScreenCover: Bool {
        switch self {
        case .teleportProgress, .payment, .scriptDialog:
            return true
        case .externalTeleportConfirm:
            return false
        }
    }
}

/// Snapshot of live prompt signals published by `SessionBridge`.
struct SessionPromptSignals: Equatable {
    var hasTeleportSession: Bool
    var hasPendingTeleportPrompt: Bool
    var hasPaymentTarget: Bool
    var hasScriptDialog: Bool

    static let empty = SessionPromptSignals(
        hasTeleportSession: false,
        hasPendingTeleportPrompt: false,
        hasPaymentTarget: false,
        hasScriptDialog: false
    )

    /// Ordered priority queue of all currently pending prompt kinds.
    var orderedQueue: [SessionPromptKind] {
        var queue: [SessionPromptKind] = []
        if hasTeleportSession { queue.append(.teleportProgress) }
        if hasPendingTeleportPrompt { queue.append(.externalTeleportConfirm) }
        if hasPaymentTarget { queue.append(.payment) }
        if hasScriptDialog { queue.append(.scriptDialog) }
        return queue
    }

    /// Highest-priority pending prompt, or nil when the queue is empty.
    var nextPrompt: SessionPromptKind? {
        orderedQueue.first
    }
}

/// Action returned by `SessionPromptRouter.resolve` telling the SwiftUI
/// root presenter whether to dismiss an active secondary tool sheet first
/// or present a prompt immediately.
enum SessionPromptPresentationAction: Equatable {
    /// No prompt is queued.
    case idle
    /// A secondary tool sheet is currently presented and must be
    /// dismissed before UIKit can present the queued prompt.
    case yieldActiveToolSheet(pending: SessionPromptKind)
    /// Safe to present the highest-priority prompt immediately.
    case present(SessionPromptKind)
}

/// Pure-Swift priority router for root session prompts.
struct SessionPromptRouter: Equatable {
    private(set) var queue: [SessionPromptKind] = []
    private(set) var activePrompt: SessionPromptKind?
    private(set) var suspendedToolSheetId: String?

    /// Update the priority queue from the latest bridge signals and
    /// return the presentation action for the root presenter.
    mutating func resolve(
        signals: SessionPromptSignals,
        activeToolSheetId: String?,
        isWaitingForToolSheetDismiss: Bool
    ) -> SessionPromptPresentationAction {
        queue = signals.orderedQueue
        guard let next = queue.first else {
            activePrompt = nil
            return .idle
        }
        if let sheetId = activeToolSheetId {
            suspendedToolSheetId = sheetId
            activePrompt = nil
            return .yieldActiveToolSheet(pending: next)
        }
        if isWaitingForToolSheetDismiss {
            activePrompt = nil
            return .yieldActiveToolSheet(pending: next)
        }
        activePrompt = next
        return .present(next)
    }

    /// Consume and clear the suspended tool-sheet id once all prompts
    /// have drained, if the caller wants to restore it.
    mutating func takeSuspendedToolSheetId() -> String? {
        guard queue.isEmpty else { return nil }
        let sheetId = suspendedToolSheetId
        suspendedToolSheetId = nil
        return sheetId
    }

    /// Number of queued prompts waiting behind `activePrompt`.
    var remainingQueuedCount: Int {
        max(0, queue.count - (activePrompt == nil ? 0 : 1))
    }
}
