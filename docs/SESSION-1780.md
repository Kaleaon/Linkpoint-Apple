# Session 1780 - Desktop modal overlay views

CI a4b6abc4 in_progress x3 at start; a35a987a Lint /
Swift Lint / Appetize all completed/failure (standing
class). Android 79ed6e15..8618db36 ahead1 MapScreen
dialog extraction, no iOS contract.

Landed the c929-owed modal overlay SwiftUI surfaces,
appended to DockedPanelHostViews.swift (no new file,
no pbxproj change), consuming the s1778/s1779 policy
metrics/identifiers verbatim (Android
DesktopFloatersHost.kt:280-354 read live @8618db36):

- DesktopModalOverlayView: renders only when title +
  dismiss handler + content are all present
  (shouldShowModal all-three gate); scrim tap and
  44pt close button dismiss; card max width 720,
  content max height 680; modal/content identifiers;
  close label caller-localised via policy key
  desktop_floater_modal_close_cd.
- DesktopLoginModalContainerView: centred overlay
  container, backdrop padding 24, card 420-960 wide,
  max height 760, backdrop/container identifiers.
- 2 XCTest pinning the gate truth table and the
  verbatim metrics/identifiers.

Owed: Root wiring of host + modal, menu-bar/taskbar
views, studio-plan wizard sheet, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).
