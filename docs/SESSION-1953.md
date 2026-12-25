# Session 1953 - wave42 gate-fix corrections (iOS)

Android delta audited: 4b275535..b8c6698d (2 commits:
57b77063 group_name tag on clickable row + ru plural,
b8c6698d wave42 gate fixes). Taken the two corrections
to policies iOS landed in s1949/s1950:

- DesktopCameraHudWidthPolicy: +2pt panel border inset
  in both minWidthPt grid term and hardMinWidthPt, so
  weighted buttons keep the full scaled touch target
  at 0.75x instead of landing 1pt short. Grid-wins
  values move 212->214, 0.75x 168->170; the 200pt base
  at 1x is unchanged.
- PhototoolsCompactBodyPolicy: compact min body
  160->112pt. At a 380pt panel the 160 floor unpinned
  the capture footer; 112 keeps it pinned and leaves
  a 24pt tab viewport at the floor. tabViewportHeightPt
  is unchanged (160pt slot still yields the 72pt usable
  ideal); shouldUnpinChrome now triggers under 112.

Owed from the same Android delta: group row
accessibility identifier on the clickable row
(57b77063 analogue), chat wireframe/Pip-Boy border
exact-token colour, stargate strip exact 10pt height,
HUD preview merged semantics, panel-width host call
sites, M3-rail/liquid-glass start-inset, compact-dock
surface, wave36 remainder, phototools/pie/radar/
entity-header/crush/quick-actions hosts, on-device.

Verification (Linux, no Xcode): swift_balance, Python
replica, readback. UNVERIFIED-ON-APPLE. Mac camera-HUD
border-inset and phototools-floor seams owed at the
staged-only gate.
