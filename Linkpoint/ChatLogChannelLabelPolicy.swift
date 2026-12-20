// Linkpoint for iOS — chat-log channel/author labels (mirror cycle 804,
// Android b6765983 social_logs_* i18n, staged c804, landed s1622).
//
// iOS parameters: single-window sheet, touch chips in the safe area,
// environment locale; ShareLink/fileExporter unchanged. Only labels
// with a live iOS surface are wired: All chip, All (count) chip,
// All Channels export header, outgoing "You" in plain-text export.
// Android incoming/outgoing row badges, export-open error and share
// chooser title have no iOS surface (ShareLink subject already uses
// chatlog.export_subject; share a11y already shell.ui.share_chat_logs)
// and stay queued — no unwired keys. Channel keys/labels from records
// are data and never localized; only the synthetic "all" channel is.

import Foundation

enum ChatLogChannelLabelPolicy {
    static let allKey = "chatlog.channel_all"
    private static let allChannelsKey = "chatlog.channel_all_channels"
    private static let allCountKey = "chatlog.channel_all_count"
    static let authorYouKey = "chatlog.author_you"

    private static let englishFallback: [String: String] = [
        allKey: "All",
        allChannelsKey: "All Channels",
        allCountKey: "All ({count})",
        authorYouKey: "You",
    ]

    /// Resolve a catalog value, degrading blank or raw-key results
    /// (missing catalog entry) to the English fallback.
    static func resolve(
        key: String,
        localized: (String) -> String
    ) -> String {
        let value = localized(key).trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if value.isEmpty || value == key {
            return englishFallback[key] ?? key
        }
        return value
    }

    /// Chip title: synthetic All channel gets the counted template;
    /// real channels keep their stored label verbatim.
    static func chipTitle(
        channelKey: String,
        storedLabel: String,
        totalCount: Int,
        localized: (String) -> String
    ) -> String {
        guard channelKey == ChatLogStore.channelAll else {
            return storedLabel
        }
        let template = resolve(key: allCountKey, localized: localized)
        return template.replacingOccurrences(
            of: "{count}", with: String(max(0, totalCount))
        )
    }

    /// Export-header label for the selected channel.
    static func selectedLabel(
        channelKey: String,
        storedLabel: String?,
        localized: (String) -> String
    ) -> String {
        if channelKey == ChatLogStore.channelAll {
            return resolve(key: allChannelsKey, localized: localized)
        }
        if let storedLabel, !storedLabel.isEmpty {
            return storedLabel
        }
        return channelKey
    }

    /// Plain-text export author for outgoing lines; incoming lines
    /// keep the sender name (blank stays the caller's fallback).
    static func exportAuthor(
        outgoing: Bool,
        senderName: String,
        localized: (String) -> String
    ) -> String {
        outgoing
            ? resolve(key: authorYouKey, localized: localized)
            : senderName
    }
}
