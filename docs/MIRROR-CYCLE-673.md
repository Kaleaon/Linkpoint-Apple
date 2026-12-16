# Mirror cycle 673 (iOS): Phototools camera-preset naming + overwrite

Origin: Android 57444d6d..d70978d5 (37 commits past the PR #1093
Places-drawer merge; R8 removal withdrawn/not mirrored, GLES shadow
shaders and exposure/mirror clipping are renderer chunks queued
separately). Genuine shell delta taken: 3a35000e (PR #1156) —
Phototools camera preset name input + overwrite action. Base
4e6fe177 (PR #42) is a rigging/bounds helper extraction in
commonMain, no iOS shell surface this cycle.

Landed in `Linkpoint/CameraBookmarkPolicy.swift` (+ tests):

- `sanitizeName` — trim, collapse internal whitespace, cap 64
  (Android `CameraBookmarkCodec.sanitizeName`); `sanitize` now
  uses it, so stored names collapse the same way.
- `resolvePresetName` — typed name wins sanitized; blank input
  falls back to the first free `Shot #n (fov°, ±roll°)` label,
  reusing a deleted #1 without colliding with a surviving #2.
- `capturePreset` — capture the current pose under a name,
  preserving an existing preset's id + name on overwrite.
- `addOrReplace` (pure + UserDefaults store verb) — replaces by
  sanitized name, replacement moves to the end, overflow keeps
  the newest 50 (oldest drops, never the just-saved preset);
  blank name is a no-op.

iOS parameters: policy half only. The single-window touch
Phototools drawer (name field capped at 64 for the on-screen
keyboard, overwrite button per saved preset, safe-area drawer
host) binds to these verbs when the live rig seam (U-66) lands;
no drawer view is claimed here. Places drawer itself remains
absent on iOS (queued since cycle 670/671).

Verification: swift_balance via vectors.py import, python
replica of naming/replace/cap rules. UNVERIFIED-ON-APPLE —
Appetize/Xcode verdict owed (G-672-1 runs on d59e5828 and
6f680803 were still queued at cycle start).
