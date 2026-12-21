# Mirror cycle 845 (iOS): declutter slice 4 side pane opt-in

Android e2997c0d slice 4 mirrored: SidePaneOptInPolicy
(collapsed by default, 48 pt toggle rail, pane cycling
only while visible) in AdaptiveSplitCockpit.swift, with
catalog keys shell.side_pane_show/hide x11 verbatim
Android shell_side_pane_show/hide and typed
LocalizedStrings.Shell.SidePane keys. iOS parameters:
regular-width iPad single window only, compact width has
no rail/pane, per-scene persistence at the call site.
Slice 9 landed s1674; slice 12 remains queued.
UNVERIFIED-ON-APPLE.
