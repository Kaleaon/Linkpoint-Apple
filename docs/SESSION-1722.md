# Session 1722 - OAR import open failure i18n

CI 6d13b911 Lint completed/failure, Swift Lint and
Appetize queued at session start; 84aafad7 Lint,
Swift Lint, and Appetize all completed/failure.
Android 040fe0b8..af44e007 (40 commits: audio
policy, map overhaul, diagnostics, shadow filtering,
blocked-list sound mutes, MCP bounds, crowd caps,
merges/CI; one i18n contract a91f8a9f).

Mirrored a91f8a9f: catalog
offlinegrid.oar_import_open_failed 1x11 verbatim
Android shell_dest_oar_import_open_failed
(6180->6181, pre-existing unchanged asserted),
typed L10n.OfflineGrid.oarImportOpenFailed+allKeys,
and OarImportOpenFailureLabels in
SharedStateSimStatsPolicy.swift with per-field
English degradation (English byte-identical:
"Unable to open selected OAR archive"). iOS has the
OAR codec plan and the Import OAR label but no
file-import surface yet (no fileImporter OAR site),
so this is the label seam that surface will bind;
no production caller is claimed, disclosed not
faked. 2 XCTest.

UNVERIFIED-ON-APPLE (no Xcode here).
