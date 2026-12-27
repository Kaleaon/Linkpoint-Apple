# Mirror cycle 1129 — iOS leg

Origin: Android 53239dab "fix(i18n): chat, conference
and buy-land formatting follow active UI locale"
(86222882..d99a63bb merge train, 162 commits; this
commit is the genuine bounded delta taken). It threads
the active UI locale into chat timestamps, conference
timestamps and participant collation, the settings
chat-display preview timestamp, and buy-land area /
price / balance / projected balance / shortfall amounts.

Apple origin range e12605ca..1cf00085 is iOS's own
(c1128 badge host + s2041 Winamp LED header) —
verified-already, not duplicated. CI at leg time:
e12605ca and 1cf00085 pending/queued; Lint failures on
8d70f061 / 0977a245 standing (noted, not mirrored).

iOS audit at 1cf00085: chat timestamps already render
via SwiftUI `Text(Date, format:)` under the Environment
locale (SharedChatComponents), so that arm is
verified-already. The commerce seam
(`CommerceConfirmationPolicy.formatSignedLinden` /
`ledgerRows`) accepted injected grouping but defaulted
to ungrouped plain interpolation, with no locale-aware
amount policy for buy-land/commerce callers — the
genuine gap.

Landed: `ActiveLocaleAmountPolicy` appended to
`Linkpoint/CommerceConfirmationPolicy.swift` —
`wholeNumber` (Foundation NumberFormatter, decimal,
grouping, explicit passed locale, never the process
default), `signedLinden` (keeps "-L$ X"), and
`ledgerRows` through the existing seam. Caller passes
the SwiftUI Environment locale (iOS active UI locale;
touch single-window sheet). Existing seam/default
unchanged. XCTest x3 in
`LinkpointTests/CommerceConfirmationPolicyTests.swift`
(en_US "12,500" / de_DE "12.500", signed shapes,
ledger + unknown-balance em dash).

Verification: swift_balance ([], 0) x2 files via
vectors.py import, python replica 8/8, trailing
whitespace 0. No Xcode here — UNVERIFIED-ON-APPLE.

Catch-up: buy-land sheet caller adoption (pass
Environment locale into area/price/balance/shortfall),
conference participant collation + settings preview
timestamp audit, tab-strip badge caller adoption for
the e12605ca host, capsule/terrain hosts, on-device.
