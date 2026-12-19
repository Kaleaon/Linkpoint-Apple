# Session 1598 - ParcelInfo label fix + c788 EEP l10n landed

CI: 83e2817b Lint workflows SUCCESS, Swift Lint FAILURE
pre-existing, Appetize pending at audit. 51c76142 finished:
Lint workflows SUCCESS, Swift Lint FAILURE pre-existing,
visionOS infra, device/simulator/macOS all failure with
exactly ParcelInfoView:630/632/634 'buildExpression'
unavailable - the sell-land Button label assigned a
let labelKey inside its ViewBuilder, which is not a View;
s1596's section split exposed it past the old type-check
timeout. Fixed with the same ternary shape the cancel-sale
label below it already uses; strings/behaviour unchanged.

Also landed queued mirror cycle 788 (Android 5cea9ecc):
29 keys x 11 locales - 26 EEP slider labels + day-length
{hours} in EepEditorDrawerView, login-URL/invite-code
entity subjects in LocalRegionView, typed L10n keys +
allKeys, +5 XCTest. Re-anchored over c785.
UNVERIFIED-ON-APPLE.
