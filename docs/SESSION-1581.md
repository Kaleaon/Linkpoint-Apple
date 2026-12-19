# Session 1581 — MCP approval sheet moves to the root modal coordinator

CI on 35e24c51 (s1580): Lint workflows SUCCESS, static guardrails
SUCCESS, Swift Lint FAILURE (pre-existing), Appetize FAILURE —
simulator 4645 tests / 1 failure: `SessionModalCoordinatorTests.
testSingleRootSheetModifierAcrossSessionContainers` (AppContent
DispatcherView attached its own `.sheet` for MCP tool approval).
macOS/visionOS/device still fail on the base XCFramework.

Fix: MCP approval becomes a system prompt on the single root sheet,
same pattern as script permission / Linden payment:

- `SessionModalDestination.mcpApproval(McpPendingToolApproval)`,
  prompt priority 2 (script debit caution > Linden payment > MCP
  approval > script permission > script dialog > notification
  drawer; lower prompts renumbered, relative order unchanged).
- `SessionShellContainer` observes `mcpCoordinator?.pendingApproval`
  and enqueues/removes/dismisses the prompt exactly like the other
  backing-store prompts; `modalView` renders `McpApprovalSheetView`
  with the same approve-once / approve-session / deny callbacks.
- Swipe-down dismissal still denies: `handleModalDismiss` denies a
  still-pending approval (the old dispatcher binding nil-setter rule).
  Button choices clear `pendingApproval` first, so no double-deny.
- `AppContentDispatcherView` loses its competing `.sheet`; the kill
  switch chip and its environment read stay.
- New coordinator test: MCP prompt queues between payment and script
  dialog, duplicate enqueue ignored, id format pinned.

Approval queued behind a user sheet now waits its turn instead of
competing with it (UIKit dropped concurrent presentations — the
reason for the single-root rule); it can also be answered from the
MCP Control Center pending-approval section meanwhile.

UNVERIFIED-ON-APPLE (no Xcode in sandbox; Linux-side replica only:
struct-slice sheet counts, swift_balance).
