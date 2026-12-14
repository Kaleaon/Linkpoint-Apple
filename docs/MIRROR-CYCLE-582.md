# Mirror cycle 582 (iOS) — modal-only overlay gating

Target: Android PR #645 (merge 906752ac, head f96e0097,
4 files +133/-4), newest in e63c6fe3..906752ac (range
also carries #619 login-draft/language a11y — queued,
not folded in). Unshipped: merged 2026-12-14T17:28Z,
direct v2.0.0.575/576/577 tag lookups 404.

## Semantics mirrored

- anyOverlayOpen gates a tool only on MODAL_SHEET;
  camControlsExpanded dropped. Docked tools and Camera
  Controls keep hardware keyboard + gamepad locomotion.
- Five modal tools: tools menu, voice mixer, RLVA
  audit, Lovense control, avatar health (the last was
  missing from iOS DockedWorldTool — added).
- Thirteen blocking surfaces retained verbatim:
  selected pick, shared media, HUD menu, HUD edit
  layout, chat mini-feed, snapshot preview, 360
  capture, teleport prompt, chat-command prompt, group
  inspector, parcel inspector, active teleport, error.
- Focus in panel: navigation keys pass through; text
  field suppresses keyboard+gamepad; modal opening
  clears held axes; viewport tap restores movement.

## iOS parameters / defects not copied

Single window, touch joystick gated like gamepad,
viewport focus defaults false (surface tap gains it),
gamepad bypasses only viewport focus, safe-area and
software-keyboard geometry shell-owned (cycle 569).
Camera not double-counted (tool + expanded flag);
Android source-grep tests not mirrored. Prior credit:
569 classification, 572 AO docked, 573 collapse/focus,
WorldInput overlayOpen gate. No macOS code/settings.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE.

## Catch-ups

- G-582-1 live wiring: world shell feeds resolver into
  WorldInputFocusController.overlayOpen; #619 queued.
- G-582-2 Xcode/Appetize verdict.
