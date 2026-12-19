// SessionModalCoordinatorTests.swift — Unit tests for the centralized
// SessionModalCoordinator: dismissal handoff, system prompt priority queue,
// dismissal cleanup, single-sheet My Profile dispatch, and structural
// single-root-sheet guardrails.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class SessionModalCoordinatorTests: XCTestCase {
    // MARK: - Fixtures

    private func makeCautionPrompt(id: String = "caution-1") -> ScriptPermissionPrompt {
        ScriptPermissionPrompt(
            id: id,
            taskId: "task-1",
            itemId: "item-1",
            objectName: "Tip Jar",
            objectOwner: "Owner",
            questions: 0x02,
            receivedAtMs: 1_000
        )
    }

    private func makePaymentTarget(name: String = "Resident Payee") -> PaymentTarget {
        PaymentTarget.resident(id: UUID(), name: name)
    }

    // MARK: - Immediate presentation & transition handoff

    func testPresentWhenIdleSetsActiveModalImmediately() {
        let coordinator = SessionModalCoordinator()

        coordinator.present(.accountHub)

        XCTAssertEqual(coordinator.activeModal, .accountHub)
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertFalse(coordinator.isDismissing)
    }

    func testTransitionFromAccountHubToSavedAccountsHandsOffInOnDismiss() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.accountHub)

        coordinator.transition(to: .tool(.savedAccounts))

        XCTAssertNil(coordinator.activeModal, "Active sheet must clear first so UIKit finishes dismissal")
        XCTAssertEqual(coordinator.pendingTransition, .tool(.savedAccounts))
        XCTAssertTrue(coordinator.isDismissing)

        let dismissed = coordinator.handleDismiss()

        XCTAssertEqual(dismissed, .accountHub)
        XCTAssertEqual(coordinator.activeModal, .tool(.savedAccounts))
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertFalse(coordinator.isDismissing)
    }

    func testTransitionFromAccountHubToPresenceSettingsHandsOffInOnDismiss() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.accountHub)

        coordinator.transition(to: .tool(.presenceSettings))

        XCTAssertNil(coordinator.activeModal)
        XCTAssertEqual(coordinator.pendingTransition, .tool(.presenceSettings))

        let dismissed = coordinator.handleDismiss()

        XCTAssertEqual(dismissed, .accountHub)
        XCTAssertEqual(coordinator.activeModal, .tool(.presenceSettings))
        XCTAssertNil(coordinator.pendingTransition)
    }

    func testTransitionWhileDismissingFromBindingWaitsForOnDismiss() {
        let coordinator = SessionModalCoordinator()
        let profile = ResidentProfileTarget(id: UUID(), name: "Alex")
        coordinator.present(.residentProfile(profile))

        // Simulates ResidentProfileSheet calling @Environment(\.dismiss) then openIm(...)
        coordinator.beginDismissFromBinding()
        coordinator.transition(to: .messages)

        XCTAssertNil(coordinator.activeModal, "Must not present Messages while ResidentProfileSheet is still dismissing")
        XCTAssertEqual(coordinator.pendingTransition, .messages)
        XCTAssertTrue(coordinator.isDismissing)

        let dismissed = coordinator.handleDismiss()

        XCTAssertEqual(dismissed, .residentProfile(profile))
        XCTAssertEqual(coordinator.activeModal, .messages)
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertFalse(coordinator.isDismissing)
    }

    func testPresentActiveDestinationIsNoOp() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.outfits)

        coordinator.present(.outfits)

        XCTAssertEqual(coordinator.activeModal, .outfits)
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertFalse(coordinator.isDismissing)
    }

    // MARK: - Priority queue ordering

    func testSystemPromptsWaitBehindActiveUserSheetAndPromoteInPriorityOrder() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.gridSearch)

        let drawer: SessionModalDestination = .notificationDrawer
        let dialog: SessionModalDestination = .scriptDialog(id: "dialog-1")
        let payment: SessionModalDestination = .lindenPayment(makePaymentTarget())
        let caution: SessionModalDestination = .scriptDebitCaution(makeCautionPrompt())

        // Enqueue in reverse priority order
        coordinator.enqueuePrompt(drawer)
        coordinator.enqueuePrompt(dialog)
        coordinator.enqueuePrompt(payment)
        coordinator.enqueuePrompt(caution)

        // User sheet remains active; all prompts queued in strict priority order
        XCTAssertEqual(coordinator.activeModal, .gridSearch)
        XCTAssertEqual(
            coordinator.promptQueue,
            [caution, payment, dialog, drawer]
        )

        // Dismissing each sheet promotes the next highest-priority prompt
        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), .gridSearch)
        XCTAssertEqual(coordinator.activeModal, caution)

        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), caution)
        XCTAssertEqual(coordinator.activeModal, payment)

        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), payment)
        XCTAssertEqual(coordinator.activeModal, dialog)

        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), dialog)
        XCTAssertEqual(coordinator.activeModal, drawer)

        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), drawer)
        XCTAssertNil(coordinator.activeModal)
        XCTAssertTrue(coordinator.promptQueue.isEmpty)
    }

    func testMcpApprovalPromptQueuesBetweenPaymentAndScriptDialog() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.gridSearch)

        let approval = McpPendingToolApproval(
            id: UUID(),
            toolName: "teleport",
            argumentsSummary: "{}",
            clientName: "test-client",
            requestedAtMs: 1_000
        )
        let mcp: SessionModalDestination = .mcpApproval(approval)
        let dialog: SessionModalDestination = .scriptDialog(id: "dialog-1")
        let payment: SessionModalDestination = .lindenPayment(makePaymentTarget())

        coordinator.enqueuePrompt(dialog)
        coordinator.enqueuePrompt(mcp)
        coordinator.enqueuePrompt(payment)
        coordinator.enqueuePrompt(mcp) // duplicate is ignored

        XCTAssertEqual(coordinator.activeModal, .gridSearch)
        XCTAssertEqual(coordinator.promptQueue, [payment, mcp, dialog])
        XCTAssertTrue(mcp.isSystemPrompt)
        XCTAssertEqual(mcp.id, "prompt_mcp_approval_\(approval.id.uuidString)")

        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), .gridSearch)
        XCTAssertEqual(coordinator.activeModal, payment)
        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), payment)
        XCTAssertEqual(coordinator.activeModal, mcp)
    }

    func testPendingTransitionTakesPrecedenceOverQueuedPrompts() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.accountHub)

        let caution: SessionModalDestination = .scriptDebitCaution(makeCautionPrompt())
        coordinator.enqueuePrompt(caution)
        coordinator.transition(to: .tool(.savedAccounts))

        // First onDismiss promotes the explicit user transition
        XCTAssertEqual(coordinator.handleDismiss(), .accountHub)
        XCTAssertEqual(coordinator.activeModal, .tool(.savedAccounts))
        XCTAssertEqual(coordinator.promptQueue, [caution])

        // Closing Saved Accounts then promotes the queued caution prompt
        coordinator.dismiss()
        XCTAssertEqual(coordinator.handleDismiss(), .tool(.savedAccounts))
        XCTAssertEqual(coordinator.activeModal, caution)
        XCTAssertTrue(coordinator.promptQueue.isEmpty)
    }

    func testEnqueuePromptDeduplicatesAndPreservesFifoWithinSamePriority() {
        let coordinator = SessionModalCoordinator()
        coordinator.present(.messages)

        let dialog1: SessionModalDestination = .scriptDialog(id: "dialog-1")
        let dialog2: SessionModalDestination = .scriptDialog(id: "dialog-2")

        coordinator.enqueuePrompt(dialog1)
        coordinator.enqueuePrompt(dialog1) // duplicate
        coordinator.enqueuePrompt(dialog2)

        XCTAssertEqual(coordinator.promptQueue, [dialog1, dialog2])
    }

    func testRemoveQueuedPromptsAndDismissIfActiveCleanup() {
        let coordinator = SessionModalCoordinator()
        let dialog1: SessionModalDestination = .scriptDialog(id: "d1")
        let dialog2: SessionModalDestination = .scriptDialog(id: "d2")

        coordinator.enqueuePrompt(dialog1)
        coordinator.enqueuePrompt(dialog2)
        XCTAssertEqual(coordinator.activeModal, dialog1)
        XCTAssertEqual(coordinator.promptQueue, [dialog2])

        // Cancel queued non-head dialog before it is shown
        coordinator.removeQueuedPrompts { modal in
            if case .scriptDialog(let id) = modal { return id == "d2" }
            return false
        }
        XCTAssertTrue(coordinator.promptQueue.isEmpty)

        // Dismiss active script dialog
        coordinator.dismissIfActive { modal in
            if case .scriptDialog = modal { return true }
            return false
        }
        XCTAssertNil(coordinator.activeModal)
        XCTAssertTrue(coordinator.isDismissing)
        XCTAssertEqual(coordinator.handleDismiss(), dialog1)
        XCTAssertNil(coordinator.activeModal)
    }

    func testTransitionFromNotificationDrawerToTargetedScriptDialogHandsOffCleanly() {
        let coordinator = SessionModalCoordinator()
        coordinator.enqueuePrompt(.notificationDrawer)
        XCTAssertEqual(coordinator.activeModal, .notificationDrawer)

        coordinator.transition(to: .scriptDialog(id: "dialog-2"))
        XCTAssertNil(coordinator.activeModal)
        XCTAssertEqual(coordinator.pendingTransition, .scriptDialog(id: "dialog-2"))
        XCTAssertTrue(coordinator.isDismissing)

        let dismissed = coordinator.handleDismiss()
        XCTAssertEqual(dismissed, .notificationDrawer)
        XCTAssertEqual(coordinator.activeModal, .scriptDialog(id: "dialog-2"))
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertFalse(coordinator.isDismissing)
    }

    // MARK: - Single-sheet My Profile dispatch

    func testOpenMyProfileFromAccountHubTransitionsToResidentProfileOnly() {
        let coordinator = SessionModalCoordinator()
        let socialChatStore = SocialChatStore()
        let selfId = UUID()

        coordinator.present(.accountHub)
        let target = coordinator.openMyProfile(
            using: socialChatStore,
            selfId: selfId,
            displayName: "Resident Test"
        )

        XCTAssertEqual(target, ResidentProfileTarget(id: selfId, name: "Resident Test", loadState: .unavailable("Not connected to Second Life.")))
        XCTAssertEqual(socialChatStore.profileTarget, target)
        XCTAssertNil(coordinator.activeModal, "AccountHubSheet must dismiss before ResidentProfileSheet presents")
        XCTAssertEqual(coordinator.pendingTransition, target.map { .residentProfile($0) })
        if case .hub = coordinator.pendingTransition {
            XCTFail("My Profile must not transition to a grouped hub sheet")
        }

        let dismissed = coordinator.handleDismiss()
        XCTAssertEqual(dismissed, .accountHub)
        XCTAssertEqual(coordinator.activeModal, target.map { .residentProfile($0) })
        XCTAssertTrue(coordinator.promptQueue.isEmpty)
    }

    func testOpenMyProfileWhenIdlePresentsResidentProfileDirectly() {
        let coordinator = SessionModalCoordinator()
        let socialChatStore = SocialChatStore()
        let selfId = UUID()

        let target = coordinator.openMyProfile(
            using: socialChatStore,
            selfId: selfId,
            displayName: "More Hub User"
        )

        XCTAssertEqual(target, ResidentProfileTarget(id: selfId, name: "More Hub User", loadState: .unavailable("Not connected to Second Life.")))
        XCTAssertEqual(coordinator.activeModal, target.map { .residentProfile($0) })
        XCTAssertNil(coordinator.pendingTransition)
        if case .hub = coordinator.activeModal {
            XCTFail("My Profile must not present a grouped hub sheet")
        }
    }

    func testOpenMyProfileWithoutSelfIdDismissesAccountHubWithoutPresentingHub() {
        let coordinator = SessionModalCoordinator()
        let socialChatStore = SocialChatStore()

        coordinator.present(.accountHub)
        let target = coordinator.openMyProfile(
            using: socialChatStore,
            selfId: nil,
            displayName: nil
        )

        XCTAssertNil(target)
        XCTAssertNil(socialChatStore.profileTarget)
        XCTAssertNil(coordinator.activeModal)
        XCTAssertNil(coordinator.pendingTransition)
        XCTAssertTrue(coordinator.isDismissing)
        XCTAssertEqual(coordinator.handleDismiss(), .accountHub)
        XCTAssertNil(coordinator.activeModal)
    }

    // MARK: - Structural guardrails

    func testSingleRootSheetModifierAcrossSessionContainers() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LinkpointApp.swift"),
            encoding: .utf8
        )
        let dispatcherSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/AppContentDispatcher.swift"),
            encoding: .utf8
        )
        let shellsSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/DesignPackShells.swift"),
            encoding: .utf8
        )

        func sliceStruct(_ name: String, in source: String) -> String {
            guard let start = source.range(of: "struct \(name)") else { return "" }
            let tail = source[start.lowerBound...]
            let lines = tail.components(separatedBy: "\n")
            var depth = 0
            var sawBrace = false
            var collected: [String] = []
            for line in lines {
                collected.append(line)
                for ch in line {
                    if ch == "{" {
                        depth += 1
                        sawBrace = true
                    } else if ch == "}" {
                        depth -= 1
                    }
                }
                if sawBrace && depth == 0 {
                    break
                }
            }
            return collected.joined(separator: "\n")
        }

        let containerBody = sliceStruct("SessionShellContainer", in: appSource)
        let shellHostBody = sliceStruct("SessionShellHost", in: appSource)
        let dockedHostBody = sliceStruct("DockedSessionHost", in: appSource)
        let dispatcherBody = sliceStruct("AppContentDispatcherView", in: dispatcherSource)
        let headerActionsBody = sliceStruct("DesignPackHeaderActions", in: shellsSource)

        XCTAssertFalse(containerBody.isEmpty)
        XCTAssertFalse(shellHostBody.isEmpty)
        XCTAssertFalse(dockedHostBody.isEmpty)
        XCTAssertFalse(dispatcherBody.isEmpty)
        XCTAssertFalse(headerActionsBody.isEmpty)

        func sheetCount(in text: String) -> Int {
            text.components(separatedBy: ".sheet(").count - 1
        }

        XCTAssertEqual(sheetCount(in: containerBody), 1, "SessionShellContainer must own the single root .sheet modifier")
        XCTAssertEqual(sheetCount(in: shellHostBody), 0, "SessionShellHost must not attach its own .sheet modifier")
        XCTAssertEqual(sheetCount(in: dockedHostBody), 0, "DockedSessionHost must not attach its own .sheet modifier")
        XCTAssertEqual(sheetCount(in: dispatcherBody), 0, "AppContentDispatcherView must not attach .sheet modifiers")
        XCTAssertEqual(sheetCount(in: headerActionsBody), 0, "DesignPackHeaderActions must not attach .sheet modifiers")

        XCTAssertTrue(
            containerBody.contains("L10n.Shell.AppShell.teleportToSlurlTitle.key"),
            "External SLurl teleport alert must remain a separate alert presentation on SessionShellContainer"
        )
        XCTAssertFalse(
            shellHostBody.contains(".hub(.accountsAndLogs)"),
            "SessionShellHost must not route My Profile to .hub(.accountsAndLogs)"
        )
    }

    func testSessionHubSheetRetainsOnlyActiveHubs() {
        XCTAssertEqual(SessionHubSheet.allCases, [.settings, .controls, .diagnostics])
    }

    func testPresentSettingsRecordsAndClearsPendingDestinationId() {
        let coordinator = SessionModalCoordinator()

        coordinator.presentSettings(destinationId: "developerSettings")
        XCTAssertEqual(coordinator.activeModal, .hub(.settings))
        XCTAssertEqual(coordinator.pendingSettingsDestinationId, "developerSettings")

        coordinator.dismiss()
        let dismissed = coordinator.handleDismiss()
        XCTAssertEqual(dismissed, .hub(.settings))
        XCTAssertNil(coordinator.pendingSettingsDestinationId)
    }
}
