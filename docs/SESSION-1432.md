# Session 1432 — c697 conformance fix (iOS)

Clears the two CI layers mirror cycle 697 introduced, plus the
pre-existing LindenPaymentModal localization literal in the same
pass:

- SwiftFormat (6 errors in ParcelEditDraftPolicy.swift):
  blank line after the file MARK, ternary continuation collapsed
  to one line, retryBounds min/max continuations rewritten via
  snapped intermediates. Semantics unchanged.
- Localization lint (7 literals): parcel edit-conflict banner /
  unsaved-switch strings move to new `parcel.edit.*` catalog keys
  (6) with typed `L10n.Parcel.edit*` accessors; the spend-guardrail
  acknowledgement Toggle moves to
  `shell.payment.spend_guardrail_acknowledge` with typed
  `L10n.Shell.Payment.spendGuardrailAcknowledge`. All 7 keys carry
  all 11 locales. Core key count 383 -> 389 (comment + count test).

Apple-internal CI conformance; nothing to mirror (Android already
ships these strings in its own resources). UNVERIFIED-ON-APPLE:
no Xcode on this VM; verified by swift_balance, exact-anchor
asserts, xcstrings JSON parse + locale-parity asserts, and
remote readback.
