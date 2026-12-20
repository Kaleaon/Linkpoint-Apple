# Mirror cycle 815 (iOS leg)

Android 11bfb72d..52625c64 (19 commits, PR #2197): capture-dialog
hardening 48008e5e + mic playback async 70e8a5f8 queued; taken
ae0ffcbd web-link chat title i18n. Apple 0d9381e8..3de8f8e0 was
iOS-origin (Dependabot merges, s1636 upload-summary, s1637
login-failure), nothing to mirror back in.

Landed: `ChatWebLinkLabels` (english/localized/title with
blank/raw-key degrade) in ChatLinkUnreadPolicy, caution record
title via labels (default English, existing tests unchanged),
`SocialChatStore.openWebLinkCaution(locale:)` plumbing
(explicit app locale wins, default system locale), typed
`L10n.Shell.Notifications.webLinkInChat` + allKeys, catalog
`shell.notifications.web_link_in_chat` +1 key x11 verbatim
Android (4759 -> 4760, pre-existing unchanged, sorted), XCTest.

Traveller fallback half of ae0ffcbd queued: no iOS offline-world
display-name fallback surface exists yet (grep clean), so no
unwired key was added. Capture-dialog/mic slices queued.

UNVERIFIED-ON-APPLE (no Xcode here; disk below floor, light
replica + swift_balance only).
