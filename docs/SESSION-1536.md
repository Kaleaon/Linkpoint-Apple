# Session 1536 — Shell.Typed ref fix + parcel-audio reopen policy (c756)

CI verdicts at audit: 8d7275bf (1535) Lint FAILURE
(localization lint: 4 unknown constants
L10n.Typed.WorldAction.* — Typed nests inside Shell in
LocalizedStrings.swift, so the correct path is
L10n.Shell.Typed.WorldAction.*; the s1535 refs would
also not have compiled), Swift/Appetize pending;
e5c9e55c (1534) Lint FAILURE (ratchet, fixed in 1535),
Swift/Appetize cancelled.

Fix: WorldMovementPad (x4) and LocalizedStringsTests
(x2) now reference L10n.Shell.Typed.WorldAction.*.

Chunk: land mirror cycle 756's staged
ParcelAudioStreamReopenPolicy (Android 0e41149a
same-endpoint reopen parity): reopening the same parcel
stream endpoint drops track/artist/raw ICY title, keeps
the station. Wired in
ParcelAudioPlayerController.startPlayer(for:) after
tearDownPlayer, before the new AVPlayerItem; first
start is a no-op (.empty), background resume with a
live player keeps its track. 6 XCTest mirroring the
Android cases with an iOS surface; pbxproj entries for
both files.

Verification: anchor assertions, swift_balance,
pbxproj reference counts. UNVERIFIED-ON-APPLE
(Linux, no Xcode).
