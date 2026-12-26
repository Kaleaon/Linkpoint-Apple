# Session 2016 — user-facing error classifier

Android 10fd2b2e routed the last estate/material raw
`err.message` sites through `Throwable.toUserFacingError`
(LocalizedCoreMessages.kt); iOS had no counterpart at all
(code search: `toUserFacingError` / `userFacingError`, 0 hits),
and raw `error.localizedDescription` reaches user copy in
dozens of files.

Landed in `Linkpoint/LocalizedMessage.swift` (no new
`*Policy.swift`, so the policy-reachability ratchet is
untouched):

- `UserFacingErrorCategory` — timeout / notConnected /
  capabilityUnavailable / serverRequestFailed / offline /
  fallback, with Android `R.string` names as catalog keys.
- `UserFacingErrorClassifier.category(rawMessage:)` — exact
  Android `classifyRawErrorMessageResId` arms and order,
  including the `\b(?:http|status)\s*[:=]?\s*[45]\d{2}\b`
  pattern and the capability-name arms.
- `messageKey(rawMessage:fallbackKey:)` — classified key or
  caller fallback key (estate/material callers pass their
  existing localized fallback, as Android now does).
- `resolve(rawMessage:fallbackMessage:)` — Android
  fallback-message overload: classified key wins, else the
  non-blank literal (untrimmed), else `core_error_generic`.
- `Error.userFacingMessageKey(fallbackKey:)` — classifies
  `localizedDescription` without surfacing it.

Not copied / owed: Android's throwable-type arms
(SocketTimeout/UnknownHost/SSL/InventoryFetch status) and
inventory-guard reason have no iOS error taxonomy yet;
diagnostic `logTag` logging stays with callers; catalog
entries for the `core_error_*` keys and migrating raw
`localizedDescription` call sites (estate/material first,
matching Android 10fd2b2e) are the next chunk. The
Locale.ROOT hex/UV formatting arm of 10fd2b2e has no iOS
counterpart site yet (material editor is a docked host stub).

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode. Verified by
swift_balance, a Python replica of the classifier, and
readback.
