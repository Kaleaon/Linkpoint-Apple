# Session 1604 - InventoryView type-check splits

CI audit: d6bfac22 (c792) Lint workflows SUCCESS, guardrails
SUCCESS, Swift Lint FAILURE pre-existing, visionOS infra,
device/macOS/simulator in progress at audit; 76c5afa5 and
3e6de836 Appetize cancelled (superseded), Lint SUCCESS;
8d1c9a20 failures were the unbraced unicode escapes s1603
fixed; a0a34d9c device + simulator SUCCESS, macOS FAILURE
with exactly two errors, both InventoryView type-check
timeouts: body (215:25) and entryList (1696:16).

Landed: body staged bodyStage1-5 through AnyView boundaries
(s1595 hostLifecycle shape) at sheet/alert modifier seams,
order unchanged; entryList now delegates to entryListContent
(list + modifier chain, proxy passed through) with folderRows
and itemRows as separate @ViewBuilder expressions. Every
original line is preserved (multiset check in the land
script); no behaviour, identifier, or modifier change.
UNVERIFIED-ON-APPLE (no Xcode on this VM); macOS CI is the
proof for the timeouts.
