# Mirror cycle 700 (iOS): commerce-confirmation contract

Origin: Android 72a653c3..896ee84b (34 commits, 3 PRs).

- PR #1252 cockpit drag-and-drop + stylus hover: large
  desktop/tablet surface; queued for iOS (Pencil hover is
  iPad-only, drag-and-drop needs its own design pass).
- PR #1474 (02915c14) ThemedCommerceConfirmationDialog:
  the four irreversible L$ flows (BuyLand, SellLand,
  LindenPayment, ObjectBuy) never dismiss on backdrop tap
  or phone swipe-down; Back/Escape only when canDismiss;
  2dp warning top border + warning icon; phone / 440dp
  tablet / 460dp desktop widths; ledger card itemizes
  Amount / Current Balance / Projected Balance.
- PR #1546 preserve metered-audio overrides + until-relog
  group snoozes on auto-reconnect: queued (iOS session
  layer has no equivalent override store yet).
- a7eb3db7/896ee84b: test race + Spotless, internal.

## iOS translation

- `CommerceConfirmationPolicy`: dismissal resolution
  (swipe/backdrop never; explicit/Escape only when
  canDismiss and not submitting), content width cap
  (phone full-width in system safe-area insets, 440pt at
  regular width, 440 unknown — no 460pt desktop measure
  and no copied 24dp margin on iOS), signed L$ formatting
  (`-L$ X` negative), and ledger-row derivation
  (amount clamped, current/projected error flags,
  unknown balance stays unknown).
- `linkpointCommerceConfirmation` host modifier:
  `interactiveDismissDisabled` (swipe-down is the iOS
  backdrop analogue) + 2pt semantic-orange warning top
  border, decorative only (VoiceOver-hidden, no hit
  testing, no layout/lifecycle change).
- Wired into `ObjectBuySheetView`, the iOS commerce flow
  that exists today; its close button now disables while
  a purchase is submitting (Cancel already did).

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM): swift_balance
via vectors.py import, Python replica of the policy
vectors, tree readback after push. Swipe-dismiss and
VoiceOver behaviour on a simulator/device are still owed.

## Catch-up

- G-700-1: adopt the modifier in BuyLand/SellLand/
  LindenPayment iOS surfaces when they land; render the
  full three-row ledger card (needs Amount/Projected
  catalog keys in 11 locales — no literals invented);
  Escape-key host wiring; Xcode run.
- G-699-1 (SheetPaneTitle in SheetChromeModifier /
  remaining sheets), G-698-1/G-698-2, PR #1252 and
  PR #1546 iOS analogues remain open.
