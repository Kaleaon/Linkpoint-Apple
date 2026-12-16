# Mirror cycle 677 — iOS leg

Origin: Android 59167024..400e4663 (PR #1178 recipient-first
inventory share picker from IM/profile/friends + PR #1189 gradle
CI fix, Android-only). Apple 60772092..7073195e is a 62-commit
Stitch burst already on iOS — origin, nothing mirrored out.

iOS already had inventory-first give + bulk-share recipient
picker; the recipient-first direction was the genuine gap.
Landed in iOS parameters (SwiftUI sheet, single window, 48pt
rows, safe areas, VoiceOver-readable blocked reasons):

- `InventorySharePickerPolicy` (pure, SwiftPM-tested): recipient
  gate (connected / non-zero / not self), browse + global search
  filtering, item evaluation (Library / Current Outfit / Trash /
  link / transfer, no-copy confirm), folder evaluation (system /
  Trash / COF, subtree link + non-transferable scan, no-copy and
  unloaded-subtree flags). Library detection walks to the
  parentless non-root ancestor (snapshot has no libraryRootId).
- `InventorySharePickerSheetView`: searchable sheet, folder
  navigation + breadcrumb, per-folder share button, item rows
  with blocked/no-copy captions, folder/no-copy confirmation,
  unloaded-subtree verification fetch before dispatch, dispatch
  via `CommerceInventoryStore.shareInventoryTarget`.
- Resident profile "Share Inventory" entry (canonical profile
  sheet every Friends/IM/nearby surface routes through).
- `InventorySharePickerPolicyTests` mirroring Android's
  `InventorySharePickerLogicTest`.

Catch-up G-677-1: direct IM and friend-row entries (Android has
all three), feedback into the IM thread, G-676-1 CI/Appetize
verdicts, Places drawer, Xcode/on-device proof.
UNVERIFIED-ON-APPLE (no Xcode in sandbox).
