# Session 1694 - declutter slice 5 header collapse below 840

Apple 1f69a376..ceda81d8 (25 Stitch merges: ARC
evaluator, minimap parcel overlay, Experiences client;
iOS-origin contract out); CI 1f69a376 Swift Lint +
ShellCheck failure class, Appetize cancelled.
Android e7a77a03..b2df7412 (27): genuine HUD
progressive-disclosure clusters 624b7af2 queued for
a later session; the rest merge/CI-fix churn.

Landed queued declutter slice 5 (Android c383a0f6,
#2444): secondary header actions collapse below the
840 wide breakpoint instead of 420, so foldable /
split-view / iPad-portrait widths keep only the
primary row. ReflowOverflowPolicy
collapseWidthThreshold 420 -> 840 (text scale > 1.3
still collapses at any width); boundary tests mirror
Android (420/720/839 collapse, 840 at 1.0 and 1.3
expanded, 1280 expanded).

Live wiring decoupled from isWide: the dispatcher
previously collapsed secondary actions at !isWide
(680, which also drives split layout and stays).
It now resolves collapse from the measured width +
linkpointTextScale through ReflowOverflowPolicy, and
DesignPackHeaderActions moves appearance + account
hub into the overflow menu while collapsed (voice
already did; balance pill stays inline; identifiers
topbar_appearance_button / topbar_account_hub_button /
topbar_overflow_menu_button preserved). iOS has no
mute/notifications anchors in this row, so none are
invented. Tool-panel headers sharing the policy
collapse secondaries below 840 panel width too.

UNVERIFIED-ON-APPLE (no Xcode here).
