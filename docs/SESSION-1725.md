# Session 1725 (iOS) - outfit updating-folder status i18n

Android 0a6abbae..9bc695a1 (139 commits, mostly Stitch
merges) carries one i18n contract: 6a13428b localizes
the outfit busy loaders' polite status as the new
outfits_updating_folder_status ("Updating {name}...",
x11, English unchanged) in the lookbook and saved-
outfit cards, and the outfit-folder syncing row now
reuses its already-localized syncing string instead of
hardcoded English.

iOS gap: there is no per-folder busy loader yet.
OutfitsView's toolbar spinner is global
(controller.isBusy, no folder name) and already
announces the localized generic updatingOutfit in the
in-app locale; the syncing outcome already resolves
the localized syncInProgress. Naming the active folder
on the global spinner would misattribute the busy
state, so no caller was invented.

Mirrored the string contract: catalog
shell.outfits.updating_folder_status 1 key x11
verbatim Android @6a13428b (%1$s -> {name},
6195->6196, pre-existing entries unchanged), typed
L10n.Shell.Outfits.updatingFolderStatus + allKeys,
and OutfitUpdatingFolderStatusLabels in
OutfitActionPolicy.swift (per-field English
degradation on blank / raw-key / Android-key /
placeholder-less / %-template / control-character
values) for the per-folder loader when it lands.
4 XCTest. UNVERIFIED-ON-APPLE.
