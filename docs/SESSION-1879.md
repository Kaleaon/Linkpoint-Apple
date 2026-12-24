# Session 1879 - ask before installing

CI 2ec27564 pending x3; 5fe26d2a Lint queued,
Swift Lint + Appetize cancelled. Android
d89a4e53..f64ce4e9 ahead 1, genuine: "Ask before
installing a verified self-update download" -- a
foreground download previously launched the system
installer as soon as SHA-256 + signer checks
passed; the verified APK now always waits in
ReadyToInstall and only an explicit Install tap
(or tapped ready notification) launches it, per
Joe's order: check, show, download, verify
signature, ask, install.

iOS audit @2ec27564: no in-app download/installer
(App Store owns download + signature verify), and
checks already only reach `.available` -- the
ReadyToInstall analogue -- with openAppStore()
called solely from the gate alert's Update-now
button and the Settings sheet's Open App Store
button. But nothing enforced that: any future
caller could open the hand-off the moment a check
succeeded, recreating the Android bug.

Landed the Android `userConfirmedInstall` gate in
iOS parameters: `AppUpdateController
.mayOpenAppStore(state:userConfirmedInstall:)`
(pure, nonisolated) and
`openAppStore(userConfirmedInstall:)` defaulting
to false / fail-closed; both explicit-tap callers
pass true. Automatic (onAppear) and manual checks
never confirm. 2 XCTest
Session1879AskBeforeInstallTests pin available-
waits-for-tap and no-other-state-opens.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
below the 55 GB floor, source-only, no downloads.
Catch-up: LSL include-resolver consumer
(lslIncludeRefusal unused), baked-upload client,
hop deep-link/QR, deselect base-first, scene
hooks, bump-core, world-Places mount, on-device.
