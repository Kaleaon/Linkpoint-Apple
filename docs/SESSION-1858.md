# Session 1858 (iOS): inventory undo feedback catalog keys

CI 17d84cec Lint pending; 724c9ec6 queued/pending x3. Android 9c005023..7feaa5cb ahead279 Stitch merge/icon/OpenSim train, no bounded iOS contract taken; took the c989-owed catalog work.

Landed the 7 inventory undo-feedback keys in Localizable.xcstrings (6449 -> 6456 keys, 11 locales each: ar/de/en/es/fr/it/ja/ko/pt-BR/ru/zh-Hans), values verbatim from Android values*/strings.xml at 7feaa5cb with %1$s translated to the catalog {name} placeholder and Android \' unescaped: inventory.undo_applied, redo_applied, undo_target_missing, redo_target_missing, undo_action_rename, undo_action_move, undo_action_trash (the action labels Android localizes via describeUndoCommandAction; iOS had hardcoded English). Typed keys added to L10n.Inventory; InventoryUndoFeedbackPolicy.Feedback now carries actionLabelKey (applied only, nil stale); InventoryView resolves through the pane locale via L10nKey localized/formatted, English fallback on bundle miss. Existing XCTest extended with action-label-key assertions.

Owed: hop controller/panel/HUD/QR/deep-link, deselect verb+signal (base first), scene hooks, on-device. UNVERIFIED-ON-APPLE (no Xcode here). Disk 54 GB below floor, source-only, no downloads. Mirror out: mac undo feedback + catalog keys at gate.
