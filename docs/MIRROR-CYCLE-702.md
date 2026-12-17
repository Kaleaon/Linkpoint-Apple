# Mirror cycle 702 — iOS leg

Newest Android delta `084bb47d..879a2f03` is PR #1554
(UI localization sweep, ratchets to zero) plus
wall-clock polling removal from four unit tests. iOS
already carries its localization catalog ratchet and
typed accessors, so there is no genuine slice to mirror
from that delta; this cycle lands the queued Android
PR #1252 remainder instead.

PR #1252 added cross-pane cockpit drag-and-drop
(Inventory / World / Chat) with a stylus hover reticle
and primary side-button context menu. Landed here in
iOS parameters:

- `CockpitDragDropPolicy` (pure Foundation): drag
  sources only in the split cockpit, never in
  multi-select or while busy; typed payload (item id,
  asset kind, name, all required); world routing
  (object rez, texture only onto modifiable prims,
  wearable wear) with independent RLVa gates
  (rez / edit / addoutfit / addattach); chat routing
  (landmark SLURL insert, transferable + copyable item
  share confirmation, RLVa share gate, active thread
  required); pending chat drop cleared on disconnect,
  logout, or account switch.
- Pencil hover contract: re-target throttled to
  <= 30 Hz (34 ms) with 3 pt minimum delta, VoiceOver
  exploration suppresses hover targeting, and the
  Pencil primary action (squeeze / double-tap) opens
  the context menu on its rising edge only.
- Host gate wired in `AdaptiveSplitCockpitGeometry`:
  inventory drag enabled only at wide (>= 840 pt)
  docked width, so compact/phone layouts keep tap,
  long-press, and sheet workflows unchanged.
- 6 XCTest cases; pbxproj entries
  `A1B2C3D4E5F702A1`–`A4`.

Catch-up G-702-1: SwiftUI drag source / drop
destination hosts on inventory rows, world viewport,
and chat; Pencil hover reticle rendering and squeeze
host; drop-zone overlay; Xcode/VoiceOver proof.

UNVERIFIED-ON-APPLE: no Xcode on this VM.
