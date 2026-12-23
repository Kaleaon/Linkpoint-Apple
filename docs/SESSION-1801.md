# Session 1801

CI at probe: Apple 0d1cf99b Lint completed/failure (standing class), Swift Lint + Appetize pending; 7f3fb637 Lint failure, Swift Lint + Appetize queued; base 4ff6978b CI pending, Lint failure. Android e39aeaf1..3115c273 ahead10 (Stitch UI-error guardrail, Art Deco chip, desktop menu-bar localization, outfit extraction) - no bounded iOS contract taken.

Landed always_show_friends pref/toggle/host sync, the caller s1800's engine exemption was missing (updateAlwaysShowFriends had zero callers):

- Catalog world_quick_prefs_always_show_friends_title/summary/summary_unlimited x11 (6342 -> 6345, pre-existing parsed-identical). Android avatar_render_settings_always_show_friends_* @3115c273 is English-only; en values verbatim (%1$s -> %@), non-English are new iOS translations, disclosed not verbatim.
- AlwaysShowFriendsLabels (AccessibleControls): defaultsKey always_show_friends, default off (Android Prefs), arcLabel rounded-k, summary branch maxArc > 0 formatted / else unlimited (Android AvatarRenderSettingsScreen), per-field degradation, placeholder-less template falls back.
- QuickPrefs graphics section title-only switch (Android QuickPrefsDrawer shape, id quick_prefs_always_show_friends, 48pt) and avatar-render exceptions sheet title+summary switch (Android AvatarRenderSettingsScreen shape, id avatar_render_always_show_friends_toggle), both @AppStorage on the shared pref. iOS quickPrefsMaxAvatarComplexity is always positive in the drawer range, so the unlimited summary is policy-complete but not reachable from these surfaces today.
- Host: @AppStorage + onChange + syncHostFromStores updateAlwaysShowFriends, plus UserDefaults initial value at engine creation and store sync.
- 3 XCTest (defaults, summary branches/rounding, degradation).

UNVERIFIED-ON-APPLE (no Xcode; balance + replica only). Owed: wizard coordinator closures (c943 stage), scene adapter/hooks, RLVa lock prune/media filter, base setFlying verb, on-device.
