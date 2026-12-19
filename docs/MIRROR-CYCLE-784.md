# Mirror cycle 784 (iOS) - PiP chip label localization landed

Lock: s1586 START 09:50 CST held the lock at leg start;
s1586 completed mid-leg (eaf97a84) with heads.py free and
the c783 PiP l10n stage untouched, so this leg lands it
before s1587. Fresh head asserted in heads.py; abort if
moved.

Delta audited (compare API):
- Apple ed772168..10b59473 (3 ahead/0 behind, then
  eaf97a84): s1583/s1584 Swift compile layers, s1585
  theme tokens + accessibilityIdentifier, s1586 picker/
  slider/Filament types - iOS origin, nothing to mirror
  in. Contract out: no raw Color literals in banners/
  icons (scheme/extra tokens), accessibilityIdentifier
  not accessibilityId.
- Android e6a074bd..fc7667de (9 ahead/0 behind): soak
  diagnostics, CI Publish toggles/workflow tests, test
  flake hardening, merges - plus genuine ba431848 UDP
  inventory callback ID collision: link creation now
  draws from the shared nextInventoryCallbackId()
  allocator (separate counter starting at 1 deleted)
  and a callbackId match only resolves a pending link
  request when the transactionId matches or the
  incoming transactionId is NULL_UUID. That allocator
  and pending-link registry live in shared core
  (ViewerSession); the iOS shell has no callbackId
  allocator or pending-link surface (grep-verified), so
  no shell copy is staged - credited to base/Android
  core, not duplicated here.

Landed: queued c782/c783 PiP chip label localization
(Android 6313d525). shell.world_tools.pip /
shell.world_tools.pip_on in Localizable.xcstrings with
Android's exact tier-1 values x11 locales;
PictureInPictureWorldToolsPolicy.labelKey(enabled:);
WorldToolsMenu resolves via the house
AppLocalization.string(policy.labelKey(enabled:),
locale:) with @Environment locale (c783 resolver fix),
>=48pt chip and host-confirmed state unchanged, +1
XCTest. Target files untouched since the c782 stage
base (08e35bb6..eaf97a84 compare), anchors clean; no
pbxproj change (existing files). Touch/single-window/
safe-area/lifecycle parameters unchanged; PiP key/
default/eligibility/sample-buffer gate untouched -
sample-buffer source still missing, no fake start.

UNVERIFIED-ON-APPLE (no Xcode here). Next: PiP
sample-buffer source; c769 parcel surface, c770
texture registry, c774 agentZ/water sources as they
appear; @shownames audit.
