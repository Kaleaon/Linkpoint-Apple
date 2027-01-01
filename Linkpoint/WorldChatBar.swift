// WorldChatBar.swift — Floating bottom-center 3D viewport local chat bar
// with collapsible 12-line mini-feed, Say/Shout/Whisper range toggle,
// NavChrome styling from `WorldChatBarGeometry`, and `SocialChatStore` binding.

#if canImport(SwiftUI)
    import SwiftUI

    /// Bottom-center 3D viewport local chat bar bound to `SocialChatStore`.
    struct WorldChatBar: View {
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(ChatAutoReplaceStore.self) private var injectedAutoReplaceStore: ChatAutoReplaceStore?
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTextScale) private var textScale

        @State private var draftText = ""
        @State private var recalledText: String?
        @State private var range: WorldChatRange = .say
        @State private var feedExpanded = false
        @State private var statusMessage: String?
        /// Measured bar-row width; 0 until first layout, which
        /// reads compact (badge hidden) rather than crushing
        /// the input for one frame (Android 15db9287).
        @State private var barWidth: CGFloat = 0
        @State private var autoReplaceController = ChatAutoReplaceController()
        @FocusState private var isInputFocused: Bool

        private var autoReplaceStore: ChatAutoReplaceStore {
            injectedAutoReplaceStore ?? .shared
        }

        /// Synchronizes `WorldInputFocusController.textInputFocused` while typing
        /// so viewport keyboard movement shortcuts pause cleanly.
        var onTextInputFocusChanged: (Bool) -> Void = { _ in }
        /// Fires after a line is accepted (`.sent`, `.consumed`, or `.macro`) so
        /// the host can return focus to the 3D viewport.
        var onMessageSent: () -> Void = {}
        /// Optional callback to open the full local chat screen from the mini-feed header.
        var onOpenFullChat: (() -> Void)?

        private var recentEntries: [LocalChatEntry] {
            WorldChatBarGeometry.recentEntries(
                from: socialChatStore.localChatEntries,
                limit: WorldChatBarGeometry.recentLineLimit
            )
        }

        private var canSend: Bool {
            !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var body: some View {
            let navChrome = theme.layout.navChrome
            let pack = theme.layout
            let scheme = theme.scheme
            let channelLabels =
                WorldChatChannelLabels.localized(in: locale)
            let fill = WorldChatBarGeometry.containerFill(navChrome: navChrome, scheme: scheme)
            let border = WorldChatBarGeometry.border(
                navChrome: navChrome,
                scheme: scheme,
                focused: isInputFocused
            )
            let barShape = WorldChatBarGeometry.barCornerRadii(navChrome: navChrome, pack: pack).shape()
            let feedShape = WorldChatBarGeometry.feedCornerRadii(navChrome: navChrome, pack: pack).shape()
            let elevation = WorldChatBarGeometry.tonalElevation(navChrome: navChrome)

            VStack(alignment: .leading, spacing: 6) {
                if feedExpanded {
                    miniFeedView(
                        scheme: scheme,
                        fill: fill,
                        border: border,
                        feedShape: feedShape
                    )
                }

                if let statusMessage {
                    Text(statusMessage)
                        .linkpointFont(.caption)
                        .foregroundStyle(scheme.onSurfaceVariant.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(fill.color, in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .linkpointPoliteStatus(statusMessage)
                }

                if let edit = autoReplaceController.pendingUndo {
                    ChatAutoReplaceUndoBanner(edit: edit) {
                        if let restored = autoReplaceController.undo() {
                            draftText = restored
                        }
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        feedExpanded.toggle()
                    } label: {
                        Image(systemName: feedExpanded ? "chevron.down" : "text.bubble.fill")
                            .foregroundStyle(scheme.onSurface.color)
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.linkpointFocusable)
                    .accessibilityLabel(feedExpanded ? "Hide nearby chat" : "Show nearby chat")
                    .accessibilityIdentifier(WorldChatBarGeometry.historyToggleTestTag)

                    rangeToggleButton(scheme: scheme)

                    // Channel badge yields when compact
                    // (Android 15db9287): it is decorative
                    // (accessibility-hidden; the channel is
                    // in the input description), and below
                    // 680 pt it crushes the input under its
                    // 160 pt floor. Range stays inline —
                    // iOS has no overflow host for it yet.
                    if !AdaptiveComposerPolicy
                        .chatComposerIsCompact(
                            maxWidth: barWidth,
                            fontScale: textScale)
                    {
                        Text(
                            WorldChatChannelLabelPolicy
                                .channelLabel(
                                    raw: draftText,
                                    labels: channelLabels
                                )
                        )
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(
                            scheme.onSurfaceVariant.color)
                        .frame(minHeight: 48)
                        .accessibilityHidden(true)
                    }

                    TextField(range.placeholder, text: $draftText)
                        .focused($isInputFocused)
                        .submitLabel(.send)
                        .onSubmit {
                            sendCurrentLine()
                        }
                        .onKeyPress(.upArrow) {
                            handleHistoryKey(stepUp: true)
                        }
                        .onKeyPress(.downArrow) {
                            handleHistoryKey(stepUp: false)
                        }
                        .linkpointFont(.body)
                        .foregroundStyle(scheme.onSurface.color)
                        .frame(
                            minWidth: AdaptiveComposerPolicy
                                .minComposerInputWidth,
                            minHeight: 48)
                        .accessibilityLabel(
                            WorldChatChannelLabelPolicy.inputDescription(
                                raw: draftText, range: range,
                                labels: channelLabels
                            )
                        )
                        .accessibilityIdentifier(WorldChatBarGeometry.inputTestTag)

                    if !socialChatStore.localChatInputHistory.isEmpty {
                        recentLinesMenu(scheme: scheme)
                    }

                    Button {
                        sendCurrentLine()
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .foregroundStyle(
                                canSend ? scheme.primary.color : scheme.onSurfaceVariant.color.opacity(0.5)
                            )
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel(L10n.Shell.Chat.sendLocalChatA11y.key)
                    .accessibilityIdentifier(WorldChatBarGeometry.sendTestTag)
                }
                .padding(.horizontal, 6)
                .background(fill.color, in: barShape)
                .overlay(
                    barShape
                        .stroke(border.color, lineWidth: border.width)
                )
                .shadow(
                    color: elevation > 0 ? scheme.scrim.color.opacity(0.2) : .clear,
                    radius: elevation,
                    y: elevation > 0 ? 2 : 0
                )
                .accessibilityIdentifier(WorldChatBarGeometry.barTestTag)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onChange(
                                of: proxy.size.width,
                                initial: true
                            ) { _, width in
                                barWidth = width
                            }
                    }
                }
            }
            .frame(maxWidth: WorldChatBarGeometry.maxWidth)
            .onChange(of: draftText) { oldValue, newValue in
                let effectiveText: String
                if let replaced = autoReplaceController.handleTextChange(
                    from: oldValue,
                    to: newValue,
                    store: autoReplaceStore,
                    isLocalChat: true,
                    commandLineEnabled: socialChatStore.cmdLinePreferences.enabled,
                    isViewerCommandInput: { isViewerCommandInput($0) }
                ) {
                    draftText = replaced
                    effectiveText = replaced
                } else {
                    effectiveText = newValue
                }
                cancelHistoryRecallIfEdited(effectiveText)
                socialChatStore.setLocalChatTyping(
                    !effectiveText.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                    .isEmpty
                )
            }
            .onChange(of: isInputFocused) { _, focused in
                onTextInputFocusChanged(focused)
                if !focused {
                    socialChatStore.setLocalChatTyping(false)
                }
            }
            .onDisappear {
                socialChatStore.setLocalChatTyping(false)
                if isInputFocused {
                    onTextInputFocusChanged(false)
                }
            }
        }

        private func rangeToggleButton(scheme: LinkpointScheme) -> some View {
            let accent = WorldChatBarGeometry.rangeAccent(range: range, scheme: scheme)
            return Button {
                range = range.next()
            } label: {
                Text(range.shortLabel)
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(accent.foreground.color)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 48, minHeight: 48)
                    .background(accent.background.color, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.Shell.Chat.chatRangeA11y.formatted(in: locale, values: ["range": range.shortLabel])
            )
            .accessibilityHint(L10n.Shell.Chat.chatRangeCycleHint.key)
            .accessibilityIdentifier(WorldChatBarGeometry.rangeToggleTestTag)
        }

        private func miniFeedView(
            scheme: LinkpointScheme,
            fill: ChromeFill,
            border: ChromeBorder,
            feedShape: AnyChromeShape
        ) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(L10n.Shell.Chat.nearbyChat.key)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(scheme.onSurface.color)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if let onOpenFullChat {
                        Button(L10n.Shell.Chat.fullChat.key) {
                            onOpenFullChat()
                        }
                        .linkpointFont(.caption)
                        .foregroundStyle(scheme.primary.color)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier(WorldChatBarGeometry.openFullChatTestTag)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    scheme.surfaceContainerHighest.color.opacity(
                        WorldChatBarGeometry.feedHeaderBackgroundAlpha
                    )
                )

                if recentEntries.isEmpty {
                    Text(WorldChatBarGeometry.emptyFeedText)
                        .linkpointFont(.caption)
                        .foregroundStyle(scheme.onSurfaceVariant.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(recentEntries) { entry in
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text("\(WorldChatBarGeometry.displaySender(for: entry)):")
                                            .linkpointFont(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(scheme.primary.color)
                                        Text(entry.text)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(scheme.onSurface.color)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .id(entry.id)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                        }
                        .frame(maxHeight: WorldChatBarGeometry.feedMaxHeight)
                        .onChange(of: recentEntries.last?.id) { _, lastId in
                            if let lastId {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .background(fill.color, in: feedShape)
            .clipShape(feedShape)
            .overlay(
                feedShape
                    .stroke(border.color, lineWidth: border.width)
            )
            .accessibilityIdentifier(WorldChatBarGeometry.feedTestTag)
        }

        private func recentLinesMenu(scheme: LinkpointScheme) -> some View {
            Menu {
                ForEach(
                    Array(socialChatStore.localChatInputHistory.recentLines.enumerated()),
                    id: \.offset
                ) { _, line in
                    Button {
                        applyRecentLine(line)
                    } label: {
                        Text(verbatim: line)
                    }
                }
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(scheme.onSurface.color)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Shell.Chat.recentLinesA11y.key)
            .accessibilityIdentifier(WorldChatBarGeometry.recentLinesTestTag)
        }

        private func applyRecentLine(_ line: String) {
            socialChatStore.localChatInputHistory.noteManualEdit()
            recalledText = nil
            autoReplaceController.syncExternalText(line)
            draftText = line
            isInputFocused = true
        }

        private func recallPreviousLine() -> Bool {
            guard let recalled = socialChatStore.localChatInputHistory.stepUp(currentDraft: draftText) else {
                return false
            }
            recalledText = recalled
            autoReplaceController.syncExternalText(recalled)
            draftText = recalled
            return true
        }

        private func recallNextLine() -> Bool {
            guard let recalled = socialChatStore.localChatInputHistory.stepDown() else {
                return false
            }
            recalledText = socialChatStore.localChatInputHistory.isNavigating ? recalled : nil
            autoReplaceController.syncExternalText(recalled)
            draftText = recalled
            return true
        }

        private func handleHistoryKey(stepUp: Bool) -> KeyPress.Result {
            guard ChatInputHistoryBuffer.shouldHandleHistoryKey(
                text: draftText,
                isControlPressed: false
            ) else {
                return .ignored
            }
            let handled = stepUp ? recallPreviousLine() : recallNextLine()
            return handled ? .handled : .ignored
        }

        private func cancelHistoryRecallIfEdited(_ effective: String) {
            guard socialChatStore.localChatInputHistory.isNavigating,
                  let recalledText,
                  effective != recalledText
            else {
                return
            }
            socialChatStore.localChatInputHistory.noteManualEdit()
            self.recalledText = nil
        }

        private func isViewerCommandInput(_ raw: String) -> Bool {
            let first = ChatAutoReplaceEngine.firstWord(raw)
            guard !first.isEmpty else { return false }
            return socialChatStore.cmdLinePreferences.commandForWord(first) != nil
        }

        private func sendCurrentLine() {
            let expanded = autoReplaceController.expandForSend(
                draftText,
                store: autoReplaceStore,
                isLocalChat: true,
                commandLineEnabled: socialChatStore.cmdLinePreferences.enabled,
                isViewerCommandInput: { isViewerCommandInput($0) }
            )
            let trimmed = expanded.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            socialChatStore.sendChatLine(trimmed, speechRange: range.speechRange, channel: 0) { outcome in
                switch outcome {
                case .sent, .consumed, .macro, .navigationHandled, .navigationNotice:
                    socialChatStore.localChatInputHistory.record(trimmed)
                    recalledText = nil
                case .notConnected, .empty:
                    break
                }
                switch outcome {
                case .sent:
                    draftText = ""
                    autoReplaceController.resetTransientState()
                    statusMessage = nil
                    isInputFocused = false
                    onMessageSent()
                case .consumed:
                    draftText = ""
                    autoReplaceController.resetTransientState()
                    statusMessage = L10n.Shell.Typed.Status.chatCommandRan.localized(in: locale)
                    isInputFocused = false
                    onMessageSent()
                case .macro:
                    draftText = ""
                    autoReplaceController.resetTransientState()
                    statusMessage = L10n.Shell.Typed.Status.chatMacroRan.localized(in: locale)
                    isInputFocused = false
                    onMessageSent()
                case .navigationHandled(let notice):
                    draftText = ""
                    autoReplaceController.resetTransientState()
                    statusMessage = notice ?? "Command ran."
                    isInputFocused = false
                    onMessageSent()
                case .navigationNotice(let message):
                    draftText = ""
                    autoReplaceController.resetTransientState()
                    statusMessage = message
                    isInputFocused = false
                    onMessageSent()
                case .notConnected:
                    statusMessage = L10n.Shell.Typed.Status.chatNotConnected.localized(in: locale)
                case .empty:
                    break
                }
            }
        }
    }
#endif
