# Mirror cycle 827 - iOS leg (origin audit)

Apple delta `02d10712..fb6d615c` verified: compare ahead 2 /
behind 0, linear ancestry `02d10712 -> 0315f064 -> fb6d615c`,
9 files. Both commits are iOS-origin; nothing to mirror into
iOS from this delta. Genuine contracts for other legs:

- `0315f064` (s1652, Android `60d6af71`): cache bucket
  items/hits-misses are CLDR plural variations x11 (category
  driven by hits for hits/misses), `AppLocalization.plural`
  gained `additionalArguments` for the second quantity, and
  hits/misses quantities are `Int64` end to end (the device/
  macOS compile fix). This supersedes the staged cycle-826
  cache-plural slice, which must not be landed as a duplicate;
  `bg_queued` still has no iOS surface.
- `fb6d615c` (s1653): AO controller per-slot cycling and
  transport (shuffle-aware next/previous, explicit select),
  per-slot cycle config on the fallback-resolved slot
  (cycle-off holds), HUD-AO yield, mouselook stand disable
  (no iOS mouselook source yet, defaults false), three-mode
  sit override via `resolvedSitOverrideMode` (legacy
  off/always unchanged), and simulator-state invalidation.
  Adapter pass-through defaults stay false/nil - no faked
  sources. AO drawer/settings UI remains queued.

Queued-item audit at `fb6d615c`: Traveller fallback and
web-link labels, Privacy Shield redacted spoken labels, and
PiP `didStart` are already landed as policy/labels with no
iOS call-site surface yet, so no duplicate slice was landed
this cycle. UNVERIFIED-ON-APPLE (no Xcode on this VM).
