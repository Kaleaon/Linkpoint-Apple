# Session 1530 — host multi-clipboard + bulk-bar Copy/Paste

Cycle 755 landed the multi-item clipboard policy
(captureSelection / pasteCopyEntries / pasteLinkPayloads /
prune) with no host. This session wires it:

- `CommerceInventoryStore.inventoryClipboardItems` +
  `inventoryClipboardEntries` (multi when populated, else the
  legacy single entry; single mirrors the first multi entry so
  the action sheet is unchanged). Single Copy, clear, item
  removal (`pruneOnItemsDeleted`), folder removal/purge
  (`pruneOnFolderDeleted` on the pre-delete snapshot) and
  session teardown all keep the two in sync — survivors stay
  pasteable instead of the old clear-outright.
- `copySelectionToInventoryClipboard` captures via the policy;
  bulk bar gains a Copy button (shown when the selection
  captures at least one item, folders skipped) that captures,
  notices, and exits multi-select.
- Toolbar Paste / Paste as Link gates use new multi overloads
  (any-entry); handlers paste sequentially
  (`pasteClipboardItems` / `pasteClipboardAsLinks`, clipboard
  order, failures don't stop later entries, one refresh).
- 3 plural notice keys x11 locales
  (`copied_many_to_clipboard_notice`,
  `pasted_many_into_folder_notice`,
  `pasted_link_many_into_folder_notice`, machine-quality);
  single-entry notices unchanged.

CI at audit: 56368145 (1529) Swift/Appetize pending, Lint
queued; f1b11f05 (c755) Lint SUCCESS, Swift/Appetize cancelled
(superseded).

Verification: anchor assertions, swift_balance, catalog
parse-parity, replica. UNVERIFIED-ON-APPLE (Linux, no Xcode).
