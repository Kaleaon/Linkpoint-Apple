// Linkpoint for iOS — chat modernisation (mirror cycle 139,
// linkpoint-pc be19cf5b slice 2, local twin c257520).
//
// The three chat behaviours the modern viewers converged on and
// the bridge lacked: @mentions (official viewer 26.5 /
// Firestorm), per-group snooze (Catznip, where group snoozing
// originated), and torn-off IM conversations (Firestorm-style
// detachable windows). Pure logic here mirrors
// `app/src/main/kotlin/app/linkpoint/pc/ChatModern.kt`
// (blob 264b4427, 8,462 bytes, at c257520 — the same content as
// remote be19cf5b, verified by tree); the wiring lives in
// SessionBridge (group snoozes, detached registry, IM mirror,
// mention flags) and the views (Groups list/session,
// composers, detached sheet).
//
// iOS parameters honoured here (never a copy of the Windows
// shell):
// - Touch-first, single-window phone/tablet: the composer
//   completion is a chip row above the field (no desktop
//   popup list); the snooze control is a Menu in the session
//   header (no JOptionPane dialog); torn-off IM has NO floating
//   desktop window on iOS — the translation is a detached
//   sheet (`DetachedConversationSheet`), presented per
//   conversation, closed by Reattach (D139.5). The sheet is
//   ready and the bridge verbs are live; its host is the
//   Messages view, which does not exist on iOS yet (O-139-4) —
//   nothing here pretends a host exists.
// - Safe areas / Dynamic Type: chips and menus use the
//   platform controls at 44–48 pt targets; no fixed heights
//   on text rows.
// - Lifecycle: snoozes persist per account in the
//   Application Support file (the AppearanceStore pattern);
//   the detached set is in-memory only, exactly like the pc
//   (its tornOffPartners is a plain var, no file).
// - Mention detection runs over the base's existing
//   `ChatEntry` fields (sender name, text, outgoing/history
//   flags — no base change needed); the local-chat call site
//   must add the `kind != .system` gate the pc's Main.kt
//   applies, when the local transcript view lands (F139.6).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written. This file
// compiles under Xcode when the linkpoint-base XCFramework is
// linked — it has never been compiled here. Do not present a
// Linux-side check as an Apple build.

import Foundation
import SwiftUI

// MARK: - Shared character rule

/// A mention-token character: a letter, a digit, `_` or `.` —
/// the pc's `MentionDetector.isWordChar` (ChatModern.kt).
/// A mention may only start/end at a non-word character, so
/// "Kaleaons" never mentions "Kaleaon".
private func isWordChar(_ c: Character) -> Bool {
    c.isLetter || c.isNumber || c == "_" || c == "."
}

// MARK: - @mentions

/// One detected mention: the matched span [start, endExclusive)
/// in the text (character offsets, pc-verbatim).
struct MentionMatch: Equatable {
    let start: Int
    let endExclusive: Int
    let token: String
}

/// @mention detection — a pure-Swift mirror of the pc's
/// `MentionDetector` (ChatModern.kt): whole-token matches
/// (word boundaries, case-insensitive) against the resident's
/// name forms, `@`-prefixed or bare.
enum MentionDetector {

    /// The name forms that count as addressing `fullName`: the
    /// full name, the first name, and the last name when it is
    /// not the generic "Resident" (pc-verbatim, order kept).
    static func nameForms(fullName: String) -> [String] {
        let parts = fullName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.isEmpty { return [] }
        var forms: [String] = []
        var seen = Set<String>()
        func add(_ form: String) {
            if seen.insert(form).inserted { forms.append(form) }
        }
        add(parts.joined(separator: " "))
        add(parts[0])
        if parts.count > 1, parts.last?.lowercased() != "resident" {
            add(parts.last!)
        }
        return forms
    }

    /// All mention spans in `text` for `fullName`, in order,
    /// non-overlapping. Longest form first, so "@Kaleaon
    /// Resident" wins over "@Kaleaon" (pc-verbatim).
    static func findMentions(text: String, fullName: String) -> [MentionMatch] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }
        let forms = nameForms(fullName: fullName)
            .flatMap { ["@\($0)", $0] }
            .sorted { $0.count > $1.count }
        // Match on the lowercased text; take the token from the
        // original text at the same character offsets. Lowercasing
        // can change the character count for exotic scripts (e.g.
        // "İ"); when it does, match and tokenise on the lowercased
        // text instead — the spans stay right, only the token's
        // case may differ (F139.7).
        let original = Array(text)
        let lowered = Array(text.lowercased())
        let chars = original.count == lowered.count ? original : lowered
        let lowerForms = forms.map { Array($0.lowercased()) }
        var out: [MentionMatch] = []
        var i = 0
        while i < lowered.count {
            let atBoundary = i == 0 || !isWordChar(lowered[i - 1])
            var matched = false
            if atBoundary {
                for form in lowerForms {
                    guard i + form.count <= lowered.count else { continue }
                    if Array(lowered[i..<(i + form.count)]) == form {
                        let end = i + form.count
                        if end >= lowered.count || !isWordChar(lowered[end]) {
                            out.append(MentionMatch(
                                start: i, endExclusive: end,
                                token: String(chars[i..<end])))
                            i = end
                            matched = true
                            break
                        }
                    }
                }
            }
            if !matched { i += 1 }
        }
        return out
    }

    /// True when a line should be surfaced as a mention of
    /// `fullName`: a live, incoming line (never our own words,
    /// never a history row) whose text mentions the resident
    /// (pc `isMentionFor`, minus the kind gate — the call sites
    /// here are IM-only; the local-chat call site adds
    /// `kind != .system`, F139.6).
    static func isMention(
        text: String, fromName: String, outgoing: Bool,
        history: Bool, fullName: String
    ) -> Bool {
        if outgoing || history { return false }
        if fromName.lowercased() == fullName.lowercased() { return false }
        return !findMentions(text: text, fullName: fullName).isEmpty
    }
}

// MARK: - Mention completion (composer chips)

/// @mention completion for the composers: the trailing
/// "@<partial>" token and its candidates. The pc slice has no
/// composer completion (its detector is receive-side only);
/// this is the iOS translation of the same behaviour — the
/// picker the brief's parameters require, in the platform's
/// own form (a chip row, never a desktop popup).
enum MentionCompletion {
    /// At most this many chips — a phone row, not a list.
    static let maxCandidates = 8

    /// The partial name after the trailing "@", when the text
    /// ends in an "@<word-chars>" token whose "@" sits at a
    /// token boundary. Nil when the text ends mid-word, after
    /// punctuation, or with no "@" at all. A bare trailing "@"
    /// yields "" (every candidate matches).
    static func trailingMentionPrefix(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at != text.startIndex {
            if isWordChar(text[text.index(before: at)]) { return nil }
        }
        let after = text[text.index(after: at)...]
        if after.contains(where: { !isWordChar($0) }) { return nil }
        return String(after)
    }

    /// Candidate names for `prefix`: a name matches when its
    /// full name or its first name starts with the prefix
    /// (case-insensitive); `excluding` (the resident themself)
    /// never matches. Sorted case-insensitively, capped.
    static func candidates(
        prefix: String, names: [String], excluding: String? = nil
    ) -> [String] {
        let lower = prefix.lowercased()
        let filtered = names.filter { name in
            if let excluding, name.lowercased() == excluding.lowercased() {
                return false
            }
            let first = name.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? name
            return name.lowercased().hasPrefix(lower)
                || first.lowercased().hasPrefix(lower)
        }
        return Array(filtered
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .prefix(maxCandidates))
    }

    /// The text with the trailing "@<partial>" token replaced by
    /// "@Full Name " (trailing space, so the resident keeps
    /// typing after the mention).
    static func completed(text: String, fullName: String) -> String {
        guard let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]) + "@\(fullName) "
    }
}

// MARK: - Group snooze (Catznip pattern)

/// Per-group notification snooze — a pure-Swift mirror of the
/// pc's `GroupSnooze` (ChatModern.kt): while a group is snoozed
/// its chat still renders in the transcript, but it does not
/// raise unread / notification surfaces. Durations follow the
/// Catznip pattern: 1 hour, 8 hours, or until turned back on.
enum GroupSnooze {
    /// 1 hour in milliseconds.
    static let oneHourMs: Int64 = 3_600_000
    /// 8 hours in milliseconds.
    static let eightHoursMs: Int64 = 28_800_000
    /// Snoozed with no expiry (until unsnoozed).
    static let indefinite: Int64 = Int64.max

    /// True when `groupId` is snoozed at `nowMs`.
    static func isSnoozed(_ snoozes: [UUID: Int64], groupId: UUID, nowMs: Int64) -> Bool {
        guard let until = snoozes[groupId] else { return false }
        return until == indefinite || nowMs < until
    }

    /// The map with `groupId` snoozed for `durationMs` from
    /// `nowMs`.
    static func snooze(
        _ snoozes: [UUID: Int64], groupId: UUID,
        durationMs: Int64, nowMs: Int64
    ) -> [UUID: Int64] {
        var out = snoozes
        out[groupId] = durationMs == indefinite ? indefinite : nowMs + durationMs
        return out
    }

    /// The map with `groupId`'s snooze removed.
    static func unsnooze(_ snoozes: [UUID: Int64], groupId: UUID) -> [UUID: Int64] {
        var out = snoozes
        out.removeValue(forKey: groupId)
        return out
    }

    /// The map with expired timed snoozes dropped (indefinite
    /// kept).
    static func pruneExpired(_ snoozes: [UUID: Int64], nowMs: Int64) -> [UUID: Int64] {
        snoozes.filter { $0.value == indefinite || nowMs < $0.value }
    }

    /// Serialise as v1 file text (`# linkpoint-group-snooze
    /// v1`, one `uuid=until` line per snooze, sorted by uuid —
    /// pc-verbatim).
    static func serialize(_ snoozes: [UUID: Int64]) -> String {
        var lines = ["# linkpoint-group-snooze v1"]
        for (id, until) in snoozes.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            lines.append("\(id.uuidString)=\(until)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parse v1 file text. Fail-open: a missing/blank file is no
    /// snooze; a bad line is skipped, never fatal (pc-verbatim).
    static func parse(_ text: String?) -> [UUID: Int64] {
        guard let text,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [:]
        }
        var out: [UUID: Int64] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "="),
                  eq != line.startIndex else { continue }
            let idText = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let untilText = String(line[line.index(after: eq)...])
                .trimmingCharacters(in: .whitespaces)
            guard let id = UUID(uuidString: idText),
                  let until = Int64(untilText) else { continue }
            out[id] = until
        }
        return out
    }
}

/// The per-account group-snooze file — the AppearanceStore
/// pattern: Application Support `linkpoint/group-snooze/
/// <grid>_<name>/`, one `group-snooze.txt` per account,
/// sanitized account pieces, atomic writes. The shell owns the
/// file; the format version lives inside it.
enum GroupSnoozeStore {

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-group-snooze
    /// v1`), not in the name.
    static let fileName = "group-snooze.txt"

    /// The account's snooze directory:
    /// Application Support/linkpoint/group-snooze/<grid>_<name>/.
    static func settingsDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(AppearanceStore.sanitize(gridKey))_\(AppearanceStore.sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("group-snooze", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's settings file URL.
    static func settingsURL(gridKey: String, name: String) -> URL? {
        settingsDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account has a settings file on disk.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's settings file text, or nil when there
    /// is no file (the bridge then snoozes nothing). A file that
    /// cannot be decoded as UTF-8 is treated as absent.
    static func load(gridKey: String, name: String) -> String? {
        guard let url = settingsURL(gridKey: gridKey, name: name) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Save settings text as the account's settings file,
    /// creating the account directory when needed. Returns false
    /// when the save failed — the bridge reports it instead of
    /// pretending the save landed.
    @discardableResult
    static func save(_ text: String, gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let directory = settingsDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Torn-off IM conversations (Firestorm pattern)

/// Bookkeeping for torn-off (detached) IM conversations: the
/// set of partners whose conversation currently lives in its own
/// sheet. Pure set logic here — a mirror of the pc's
/// `TornOffConversations` (ChatModern.kt); the bridge owns the
/// set and the sheet renders the same stitched entries as the
/// Messages pane.
enum TornOffConversations {
    static func detach(_ detached: Set<UUID>, partner: UUID) -> Set<UUID> {
        detached.union([partner])
    }
    static func reattach(_ detached: Set<UUID>, partner: UUID) -> Set<UUID> {
        detached.subtracting([partner])
    }
    static func isDetached(_ detached: Set<UUID>, partner: UUID) -> Bool {
        detached.contains(partner)
    }
    /// Detached partners that still have a conversation (prune on
    /// rebuild).
    static func prune(_ detached: Set<UUID>, livePartners: Set<UUID>) -> Set<UUID> {
        detached.intersection(livePartners)
    }
}

/// One line of a 1-to-1 IM conversation, built from a base
/// `ChatEntry` whose sessionId is the partner id (the group
/// transcript's `GroupChatEntry` is the same shape for groups).
/// The id is the base chat row's id (a chat-row sequence number,
/// NOT a UUID — the trunk's GroupChatEntry.id is a Long for the
/// same reason).
struct ImChatEntry: Identifiable, Equatable {
    let id: Int64
    let partnerId: UUID
    let fromId: UUID?
    let fromName: String
    let text: String
    let outgoing: Bool
    let timestampMs: Int64
    /// True when the grid held the message for offline delivery.
    let offline: Bool
    /// True when this line is a row of the chat service's stored
    /// history (base ChatEntry.history, U-54) — never a mention.
    let history: Bool
    /// True when this live incoming line mentions the signed-in
    /// resident (mirror cycle 139) — the sheet highlights it.
    let isMention: Bool
}

// MARK: - Detached conversation sheet

/// A torn-off IM conversation, in iOS form: a sheet (never a
/// floating desktop window) rendering the same stitched entries
/// as the Messages pane and sending through the same session
/// verb (`SessionBridge.sendInstantMessage`). Reattach returns
/// the conversation to the pane only — the pc's windowClosed
/// arm, in sheet form.
///
/// Host: none yet — the Messages view does not exist on iOS
/// (LinkpointApp.swift: the chat.im builder is deliberately
/// unwired), so nothing presents this sheet today (O-139-4).
/// The sheet, the registry and the verbs are the landable
/// shell-side piece; the host lands with the Messages view.
struct DetachedConversationSheet: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    let partnerId: UUID
    let partnerName: String

    @State private var text = ""

    private var lines: [ImChatEntry] {
        bridge.imChatEntries.filter { $0.partnerId == partnerId }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if lines.isEmpty {
                            Text("No messages with \(partnerName) in this session yet.")
                                .foregroundStyle(.secondary)
                                .padding(12)
                        } else {
                            ForEach(lines) { line in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Button {
                                            bridge.openResidentProfile(
                                                named: line.fromName,
                                                knownId: line.fromId ?? (line.outgoing ? nil : partnerId)
                                            )
                                        } label: {
                                            Text(line.fromName)
                                                .fontWeight(.bold)
                                                .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(line.text)
                                        .fontWeight(line.isMention ? .bold : .regular)
                                        .padding(6)
                                        .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    if line.isMention {
                                        Button {
                                            bridge.openResidentProfile(named: line.fromName, knownId: line.fromId ?? partnerId)
                                        } label: {
                                            Text("\(line.fromName) mentioned you")
                                                .font(.caption)
                                                .fontWeight(.bold)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("\(line.fromName) mentioned you. Tap to open profile.")
                                    }
                                }
                                .id(line.id)
                                .padding(.horizontal, 12)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                if let typing = bridge.typingIndicatorText(for: partnerId, partnerName: partnerName) {
                    HStack(spacing: 6) {
                        Image(systemName: "ellipsis.bubble")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(typing)
                            .font(.caption)
                            .italic()
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("detached_im_typing_indicator")
                }
                HStack(spacing: 8) {
                    TextField("Message \(partnerName)", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { send() }
                    Button("Send") { send() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .navigationTitle(partnerName.isEmpty ? "—" : partnerName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reattach") {
                        bridge.reattachImConversation(partnerId: partnerId)
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("detached_conversation_reattach_button")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        bridge.openResidentProfile(id: partnerId, fallbackName: partnerName)
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("detached_conversation_profile_button")
                    .accessibilityLabel("Open profile for \(partnerName)")
                }
            }
        }
        .accessibilityIdentifier("detached_conversation_sheet")
    }

    private func send() {
        if bridge.sendInstantMessage(partnerId: partnerId, text: text) {
            text = ""
        }
    }
}
