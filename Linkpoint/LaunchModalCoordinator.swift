// Linkpoint for iOS — launch modal presentation coordinator.
//
// Serializes root App Store update alerts and root post-crash sheets
// so SwiftUI never attempts to present colliding modals at launch. When
// the active modal dismisses, the coordinator promotes the highest-priority
// queued modal automatically.

import Foundation
import Observation

/// A launch-time or root-level modal managed by `LaunchModalCoordinator`.
enum LaunchModal: Equatable {
    case updateAvailable(release: AppStoreRelease, currentVersion: String)
    case updateFailed(message: String)
    case crashReport(BugReport)
    case firstRunWelcome

    /// Lower numeric value indicates higher presentation priority when
    /// multiple launch modals are waiting in the queue.
    var priority: Int {
        switch self {
        case .updateAvailable:
            return 0
        case .updateFailed:
            return 1
        case .crashReport:
            return 2
        case .firstRunWelcome:
            return 3
        }
    }

    /// Stable deduplication key so repeated `onAppear` / state refreshes
    /// do not double-enqueue the same modal.
    var dedupKey: String {
        switch self {
        case .updateAvailable(let release, _):
            return "updateAvailable:\(release.version)"
        case .updateFailed:
            return "updateFailed"
        case .crashReport(let report):
            return "crashReport:\(report.id)"
        case .firstRunWelcome:
            return "firstRunWelcome"
        }
    }
}

/// Serializes launch-time alerts and sheets so only one modal displays at a
/// time and dismissing one advances the next pending prompt in priority order.
@MainActor
@Observable
final class LaunchModalCoordinator {
    private(set) var activeModal: LaunchModal?
    private(set) var queuedModals: [LaunchModal] = []
    /// Tracks whether a secondary sheet (such as LoginView's settings or
    /// bug reports sheet) is open so root-level automatic prompts wait
    /// until the overlay closes instead of colliding with it.
    private(set) var isExternalOverlayOpen: Bool = false

    func setExternalOverlayOpen(_ isOpen: Bool) {
        guard isExternalOverlayOpen != isOpen else { return }
        isExternalOverlayOpen = isOpen
    }

    /// Enqueue a modal for presentation. If no modal is active, it becomes
    /// active immediately; otherwise it is queued in priority order without
    /// interrupting the currently active modal.
    func enqueue(_ modal: LaunchModal) {
        if let active = activeModal {
            if active.dedupKey == modal.dedupKey {
                return
            }
            if let existingIndex = queuedModals.firstIndex(where: { $0.dedupKey == modal.dedupKey }) {
                queuedModals[existingIndex] = modal
                sortQueue()
                return
            }
            queuedModals.append(modal)
            sortQueue()
        } else {
            activeModal = modal
        }
    }

    /// Dismiss the currently active modal and automatically promote the
    /// highest-priority queued modal, if any.
    func dismissActive() {
        guard activeModal != nil else { return }
        activeModal = nil
        promoteNextIfNeeded()
    }

    /// Dismiss a specific modal whether it is currently active or queued.
    /// If it was active, the next queued modal is promoted automatically.
    func dismiss(_ modal: LaunchModal) {
        if activeModal == modal {
            dismissActive()
        } else {
            queuedModals.removeAll { $0 == modal }
        }
    }

    /// Remove all active or queued modals matching `predicate`. If the active
    /// modal matched, the next queued modal is promoted automatically.
    func cancelAll(where predicate: (LaunchModal) -> Bool) {
        queuedModals.removeAll(where: predicate)
        if let active = activeModal, predicate(active) {
            activeModal = nil
            promoteNextIfNeeded()
        }
    }

    var activeUpdateAvailable: (release: AppStoreRelease, currentVersion: String)? {
        if case .updateAvailable(let release, let currentVersion) = activeModal {
            return (release, currentVersion)
        }
        return nil
    }

    var activeUpdateFailedMessage: String? {
        if case .updateFailed(let message) = activeModal {
            return message
        }
        return nil
    }

    var activeCrashReport: BugReport? {
        if case .crashReport(let report) = activeModal {
            return report
        }
        return nil
    }

    var isFirstRunWelcomeActive: Bool {
        if case .firstRunWelcome = activeModal {
            return true
        }
        return false
    }

    private func sortQueue() {
        queuedModals = queuedModals.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.priority != rhs.element.priority {
                    return lhs.element.priority < rhs.element.priority
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func promoteNextIfNeeded() {
        guard activeModal == nil, !queuedModals.isEmpty else { return }
        activeModal = queuedModals.removeFirst()
    }
}
