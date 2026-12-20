# Mirror cycle 804 (iOS) — chat-log channel/author labels

Android b6765983 localized ChatLogHistorySheet labels (9 social_logs_*
keys x11). Apple head 9555a89a (c803 slash landed; s1621 in flight,
heads.py audit — staged only, zero push) still hardcodes in
ChatLogHistoryView: initial cachedChannels label "All" (:62),
selectedChannelLabel "All Channels" (:94), channelChipTitle
"All (\(count))" (:320); ChatLogStore.channels label "All" (:663)
and formatPlainTextExport outgoing "You" (:734).

Staged: ChatLogChannelLabelPolicy + 6 XCTest +
chatlog-labels.xcstrings-fragment.json (4 wired keys x11 verbatim
Android b6765983, %1$d -> {count} to match chatlog.* placeholder
convention). Queued, no iOS surface: author_incoming/outgoing row
badges, export_open_failed (fileExporter), share_chooser_title
(ShareLink; subject already chatlog.export_subject, a11y already
shell.ui.share_chat_logs).

Landed s1622 on f231ba7f: policy+tests (+pbxproj A1B2C3D4E5F6900A/B,
C470470470479006/7), fragment merged into Localizable.xcstrings
sorted (4699->4703, pre-existing unchanged), channelChipTitle /
selectedChannelLabel / channels allLabel wired via
AppLocalization.string with environment locale, localized
authorYou passed into formatPlainTextExport and the ShareLink
transferable (English defaults keep existing tests), stored
channel labels/keys verbatim. UNVERIFIED-ON-APPLE.

Other Android 274eda7a..c5e2ceba: Land/Estate Experiences tabs
(35fa92dd/ba4a2637, 33 keys + protocol) queued as its own slice;
c5e2ceba poser-export/sell-land labels queued; 201517a6 decompose
refactor N/A. Catch-up also: 14 slash kinds, radar pose/HUD,
composer wiring, mention ranking, object-detail.
