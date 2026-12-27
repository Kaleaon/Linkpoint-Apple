# Session 2034 (iOS) - cancellable update check

Android origin: 8041a326 (make self-update download
cancellable). iOS has no in-app download (App Store owns
download + install, F76.5), so the cancellable unit is the
lookup check itself. Apple head aef7c562 discarded the check
Task, swallowed cancellation as .invalid, and dismiss() was
a no-op while .checking -- a hanging check trapped the user
with the Settings button disabled.

Landed:

- AppUpdateInfo: AppStoreLookupResult.cancelled, distinct
  from .invalid, never produced by parseLookupJson.
- AppUpdateChecker: CancellationError / URLError.cancelled
  map to .cancelled via result(for:); a task cancelled
  mid-flight returns .cancelled instead of parsing.
- AppUpdateController: retains checkTask, generation guard
  (shouldApplyCheckResult) so a late result cannot resurrect
  or overwrite state after cancel or a newer check;
  cancelCheck() returns to idle and no-ops when nothing is
  running; dismiss() while checking cancels; .cancelled
  never becomes a failure notice. setStateForTest seam
  (Android parity).
- AppUpdateViews: enabled "Cancel check" button while
  checking in Settings (update_cancel_check_button),
  replacing the disabled-button trap Android removed.
- XCTest x5 appended to CacheUpdatesAndPaymentsTests.

Hosts owed: login-surface update status row (Android
93f0a841; iOS available-after-Later currently dismisses to
idle with no way back except Settings), wearable tint
ec6e03d8, RlvaImGate Linden/group verdict, on-device.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only, CI/Appetize pending).
