# Mirror cycle 781 - iOS leg (landed)

Queued c777 PiP placement landed wired (Android 03008bcd):
PictureInPictureWorldToolsPolicy + 7 XCTest; WorldToolsMenu
.pictureInPicture chip always present after Quick-Touch, label
PiP / PiP \u00B7 ON from host-confirmed pipEnabled, >=44pt;
WorldDrawerMounts forwards state/callback; host toggles the
existing persisted picture_in_picture_enabled setting via
requestedEnabled and re-syncs eligibility. Setting key/default,
eligibility and sample-buffer gate unchanged (hasSampleBufferSource
still false in host - chip reports intent, PiP does not fake-start).
No Graphics-settings PiP toggle existed in GraphicsSettingsView at
738b0e97 to remove. Labels match Android strings; localized PiP
labels remain follow-up with the menu's other hard-coded labels.

cap480 pacing: Android/Linux software-GL surface cap - iOS is
Filament/Metal, no software-GL pacing surface in tree; N/A, not
duplicated. c770 still needs Task-registry slice; c774 swimming
still needs agentZ/waterHeight sources; c769 parcel surface.

UNVERIFIED-ON-APPLE (no Xcode; replica + swift_balance only).
