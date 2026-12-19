# Session 1605 - InventoryView indent repair

CI audit: dcb173cc (s1604) Lint workflows SUCCESS,
guardrails SUCCESS, Swift Lint FAILURE, visionOS infra
(unknown platform visionossimulator), device/macOS/
simulator in progress at audit. d6bfac22 (c792) finished:
device + simulator SUCCESS, macOS FAILURE with exactly the
two InventoryView type-check timeouts (215/1696) s1604
split, visionOS infra. Android head moved to 175d781e
(mirror leg's catch-up, untouched here).

The s1604 split introduced 515 new SwiftLint (indent)
errors in InventoryView.swift (repo total 1672 -> 2187,
all 515 in this file): bodyStage2-5 modifier chains kept
base indent after a single-line AnyView(...) where the
linter wants continuation indent, and entryListContent /
folderRows / itemRows kept their old ScrollViewReader/List
nesting depth. Landed: +4 on the four bodyStage chains,
-4 on the entryList blocks, exactly the flagged lines;
stripped-line multiset identical, no token change.
UNVERIFIED-ON-APPLE; Swift Lint CI is the proof.
