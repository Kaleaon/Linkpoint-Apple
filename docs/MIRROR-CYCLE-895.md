# Mirror cycle 895 (iOS) - mouselook visibility store

Apple 444e73e4..49f4f792 is s1735 SharedMedia guard
(iOS-origin, contract out). Android 21ca6c1c..fb33affa
compare/commit reads hit RemoteDisconnected repeatedly,
so this leg advanced the queued s1734 visibility stage
instead of inventing a delta.

Landed MouselookSelfVisibilityStore (Android @02c81807
Prefs.mouselookSelfVisibility): canonical
mouselook_self_visibility wins even if unknown
(-> hideAll), else legacy hide_self_in_mouselook
true->hideAll / false->showAll, else hideAll; save
writes both keys. storageKey/fromKey verbatim Android
(storageKey or enum name, case-insensitive). The c880
pick filter now loads the store instead of hardcoded
.hideAll, so a stored showAll/hideHeadOnly takes effect
in touch mouselook (single-window iOS parameters).
4 XCTest. Controls selector + 7
settings_mouselook_self_visibility_* catalog keys x11
still owed, disclosed - no label invented.
UNVERIFIED-ON-APPLE (no Xcode).
