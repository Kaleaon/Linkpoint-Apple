# Mirror cycle 682 (iOS)

Follow-up to cycle 681 (`b918bb62`, LindenSpendGuardrailPolicy):
G-681-1 sheet binding + per-account persistence, iOS parameters
(touch, single-window sheet, safe areas, 44 pt targets).

- `SpendGuardrailSheetGate` (in `LindenSpendGuardrailPolicy.swift`):
  pure presentation gate over one evaluation — banner lines for
  daily cap / single threshold / rapid duplicate, a hard-block
  instruction, and `canSend` (never while hard-blocked; a soft
  warning or duplicate needs explicit acknowledgement; a
  duplicate alone never hard-blocks, matching Android).
- `LindenSpendGuardrailStore`: per-account config persistence
  through the existing `AccountUserDefaults` format (domain
  `linden_spend_guardrails_v1`, Android JSON keys inside).
  Unscoped load = default config, unscoped save = no-op.
- `LindenPaymentView` wiring: config loaded per signed-in
  account in `load()`, live evaluation against the session
  payment notices, warning banner on entry and confirm steps,
  44 pt acknowledgement toggle on confirm (keyed to the amount,
  reset on Back / target change), Confirm disabled while the
  gate forbids sending, and a defence-in-depth re-check in
  `confirmSend`. UI-only gate — no protocol behaviour changed.

Queued (G-682-1): settings UI to edit the persisted config,
persisted L$ ledger store (session notices are the ledger for
now), CI/Appetize verdicts on this head; G-678-1 outfit UI and
G-679-1 remain. UNVERIFIED-ON-APPLE: no Xcode here;
swift_balance + python replica only.
