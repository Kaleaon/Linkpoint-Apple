# Session 1442 — SwiftFormat conformance + Escape host

CI on `0fe9bcfd` (cycle 706) and `a0d7bff4` (session
1441): Lint green, Appetize pending/in progress, Swift
Lint & Format failing at the SwiftFormat step with four
errors — `CockpitDragDropHost.swift:105` indent (hover
host doc comment), `MessagesView.swift:558` braces
(confirm-share `if let` brace on its own line),
`CockpitDragDropPolicyTests.swift:192-193` wrapArguments
+ indent (split `restrictions:` argument). All four fixed
with semantics unchanged.

G-701-1 Escape host: `CommerceConfirmationModifier` now
binds Escape (hardware keyboard) to the sheet's dismiss
action through a hidden, hit-test-free, accessibility-
hidden button, disabled unless
`CommerceConfirmationPolicy.dismissal(...).allowsEscapeDismiss`
— so Escape works exactly when explicit dismissal does
and never while a purchase is submitting. This wires the
policy half landed in cycle 700/701; BuyLand/SellLand
adoption still waits on those iOS surfaces.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, and CI on the landed head.
