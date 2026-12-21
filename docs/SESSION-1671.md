# Session 1671 — script-caution announcement i18n

CI: d002ea1f (c841 QuickTouch) runs pending; b7a66020
cancelled/superseded, ShellCheck failure class.
Android e38cb9ee..022c3a0e is ThemedDivider UI/CI
internal, no iOS contract. Took queued Android
190ba614 (script-caution announcement + group-notice
fallback): catalog social_script_caution_announcement
and social_info_group_notice_fallback, 2 keys x11
verbatim Android strings_social.xml at 190ba614
(%N$s -> %N$@), typed L10n.Shell.Notifications keys +
allKeys, ScriptCautionAndGroupNoticeLabels
(822/830 degradation, single-pass positional render
so placeholder-looking argument text is never
re-substituted, blank-title fallback helper).

Wiring: ScriptDebitCautionModalView body carries the
announcement as its VoiceOver label in the in-app
locale (Android's assertive alert announcement;
object/owner fall back to the localized
scripted-object/unknown-owner strings, matching the
visible fields). Caution title/body remain the
pre-existing English policy strings. No iOS
group-notice link site exists yet — fallback helper
is policy-only, disclosed.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance via
vectors.py import, catalog assertions, anchor counts.
CI verdict owed.

Next: CI verdicts d002ea1f/this commit; Android delta
since 022c3a0e; bar-gating 256256ab, typed core
reasons 8689bc4b, QuickTouch dispatch wiring, upload
defaults caller locale, minimap halos, on-device.
