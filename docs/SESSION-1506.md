# Session 1506 (iOS): group-notice event cue

CI on s1505's 80b05631: Lint 50280823946 SUCCESS,
Swift Lint & Format 50280823922 / Appetize
50280823955 FAILURE -- the pre-existing layers.
Mirror cycle 743 landed 095ef509 (region-restart
handshake, disjoint files) mid-session; this chunk
chains on it.

## Chunk

`groupNotice` was one of the remaining unwired
`UiSoundEffect` cues, deferred since s1504 because
fetched old notices enter the same notices map as
live ones, so a newly appearing id alone is not
news. This session adds the freshness rule that
separates them:

- `UiSoundEventCuePolicy.effectForNewGroupNotice`:
  cues only a notice that appears after the silent
  first-emission seed, was not already seen, and
  is timestamped within a 900 s freshness window
  (300 s future clock-skew allowance). A missing
  or zero timestamp never cues -- freshness cannot
  be shown. Fetched backlog notices are far older
  than the window and stay silent.
- `SessionBridge` group-notices flow wired: one
  cue per emission, bounded seen-id set (>1024
  intersects the current map; the freshness rule
  still silences old reappearances), reset on
  logout. Settings gate/cooldown stay in
  `UiInteractionCuePlayer.playEffect`.
- 1 XCTest covering fresh/boundary/skew cues and
  seed/seen/backlog/future/missing silence.

Known limit: the notice row carries no sender id,
so a notice the user just sent themselves cannot
be distinguished here and would cue like any
fresh arrival. Sender-id plumbing is a separate
chunk if that proves annoying on device.

Remaining unwired cues: inventoryUnpacked,
snapshotShutter, alert, keywordAlert.

## Verification

swift_balance ([], 0) on all three edited Swift
files (vectors.py import), Python replica of the
policy decision table PASS, no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode here;
the XCTest runs only on Apple CI/device.
