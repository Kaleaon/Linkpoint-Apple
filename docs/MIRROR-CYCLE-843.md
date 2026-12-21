# Mirror cycle 843 (iOS) — QuickTouch dispatch wired

Apple d002ea1f..b7d64511: s1671 script-caution +
group-notice i18n, s1672 declutter bar-gating (iOS
origin, contract out). Head then moved to 38b0d18e via
Stitch merges #502/#519 (beacons, group Land & L$);
touch anchors unchanged. Android cd66523e..e3e2b16a:
e2997c0d declutter slices 4+9+12 (queued for iOS
split/More/Settings), e3e2b16a object-buy next-owner
permission labels (queued). cd66523e camera decode-
failure i18n has no iOS camera-texture surface.

Landed staged c842 QuickTouch dispatch: QuickTouch-
DispatchPolicy beside c841 QuickTouchRlvaFeedback-
Policy, wired through TextModeView.touchObject (both
the Touch button and the VoiceOver row action).
Connected + allowed dispatches via CommerceInventory-
Store then fires UINotificationFeedbackGenerator
.success (dispatch acknowledgement; the verb is
fire-and-forget, no simulator confirmation claimed).
Disconnected is silent: no dispatch, no haptic, no
blame, status untouched. Blocked presents the c841
catalog key localized in the in-app locale in the
status section (polite-announced) without dispatch
or haptic; text mode has no RLVa reach pre-check
(world pick owns the far-touch gate), so no blocked
verdict is produced yet — disclosed, not faked.

iOS parameters: touch, single-window sheet, safe-area
status section, VoiceOver polite announcement, strict
lifecycle (no queued touch on disconnect). No macOS
shell/settings. UNVERIFIED-ON-APPLE (no Xcode here).
