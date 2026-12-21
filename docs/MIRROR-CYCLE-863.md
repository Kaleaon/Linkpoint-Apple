# Mirror cycle 863 (iOS) - posture catalog x11

Lands the c862 iOS stage. Apple head stable at
7d59f73d (PR #500 Animation Explorer) since c862;
no s1696 START/completion line and heads.py untouched
since 03:51 CST, gap re-verified absent at head, so
the stage was not a duplicate. Android 5f39b633
verify-only since c862; values verbatim from Android
strings_world.xml (pt-BR/zh-Hans mapped).

world_posture_controls_cd added to Localizable.xcstrings
(5931 -> 5932 keys, 11 locales), registered as
L10n.Shell.QuickPrefs.postureControlsCd + allKeys, and
the c861 posture expander chip now uses it instead of
the hardcoded English label. accessibilityId
world_posture_expander and >=48pt touch frame
unchanged (iOS touch/safe-area parameters).
always_run already existed as
shell.quick_prefs.always_run x11 - no duplicate added.
UNVERIFIED-ON-APPLE (no Xcode here).
