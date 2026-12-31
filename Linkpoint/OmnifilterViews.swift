// Linkpoint for iOS — Omnifilter editor + filter log + CmdLine
// settings (U-65, design §14).
//
// The SwiftUI translation of the WinUI 3 shell spec
// (u65-omnifilter-spec.md §§1–2, 4, 7) — translated to iOS
// parameters, never copied from the WinUI form: a sheet (not a child
// window — iOS has no child windows), a segmented Rules / Filter Log
// picker (not a `TabView` floater tab), touch-first rows, Dynamic
// Type, safe areas. No LCARS screen code — a sheet, not a screen
// (D-U65-3, the K-U64-5 precedent: no canonical code exists for
// account creation either; none is invented here).
//
// Milestone scope — NOT M2 (D-U65-1): in M2 nothing
// Omnifilter/CmdLine exists anywhere in the shell — no editor, no
// filter log, no CmdLine words; typed words are sent as chat
// (D-U65-4). The two Settings toggles are the only M2-visible pieces,
// visible-but-disabled with honest lines, on the voice-processing
// precedent. This sheet ships with the U-65 core (base 679aebeb), so
// its toggles are live here; the M2 lines live in docs/OMNIFILTER-IOS.md
// for the milestone that precedes this one.
//
// The §14 flag, with teeth (survey): automatic script-dialog replies
// touch U-24 and the RLVa enforcement duty — scope it to the user's
// own explicit rules, never silent automation; bulk/rate limits apply.
// The shell enforces its half: rules ship OFF (D-U65-2), auto-replies
// fire only on the user's own explicit rules (D-U65-5), every
// auto-reply is logged in the visible filter log (§4), one reply per
// incoming message, first match only, delay caps at 3 s (D-U65-6),
// and the RLVa gate sits beside the match in the core, never in the
// UI (D-U65-7).

import SwiftUI

/// The Omnifilter editor sheet. Presented from `ConnectedView`
/// ("Message rules"). The sheet lives here until the iOS shell grows
/// a unified Settings screen and a CHAT · 2010 screen — the same
/// placeholder pattern as Camera and Text Mode.
struct OmnifilterSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    var showMuteListSyncNote: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var tab: Tab = .rules
    @State private var draft: OmnifilterPreferences?
    @State private var selectedRuleName: String?
    @State private var ruleDraft: OmnifilterRuleValue?
    @State private var ruleAction: RuleAction = .chatReplace
    @State private var delaySeconds: Double = 0
    @State private var newSetName = ""
    @State private var errorText: String?
    @State private var importName = ""
    @State private var importBody = ""
    @State private var exportBody: String?
    @State private var cmdLineDraft: CmdLinePreferences?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private enum Tab: String, CaseIterable {
        case rules = "Rules"
        case filterLog = "Filter log"
        case chatCommands = "Chat commands"

        var labelKey: L10nKey {
            switch self {
            case .rules: return L10n.Shell.Omnifilter.tabRules
            case .filterLog: return L10n.Shell.Omnifilter.tabFilterLog
            case .chatCommands: return L10n.Shell.Omnifilter.tabChatCommands
            }
        }
    }

    /// The editor's action choice. The core model has no single
    /// `action` field — it stores the three reply fields and derives
    /// the action from the hook path — so the editor tracks the
    /// chosen action in view state and writes the matching field
    /// (clearing the other two) on save.
    private enum RuleAction: String, CaseIterable {
        case chatReplace = "Chat Replace"
        case buttonReply = "Button Reply"
        case textReply = "Text Box Reply"

        var labelKey: L10nKey {
            switch self {
            case .chatReplace: return L10n.Shell.Omnifilter.actionChatReplace
            case .buttonReply: return L10n.Shell.Omnifilter.actionButtonReply
            case .textReply: return L10n.Shell.Omnifilter.actionTextReply
            }
        }
    }

    var body: some View {
        content
            .linkpointSheetChrome(
                title: showMuteListSyncNote
                    ? L10n.Shell.Omnifilter.blockedAndMessageRulesTitle
                    : L10n.Shell.Omnifilter.messageRulesTitle,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
    }

    private var content: some View {
        VStack(spacing: 0) {
            if showMuteListSyncNote {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey("omnifilter.mute_list_sync_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .accessibilityIdentifier("omnifilter_mute_list_sync_note")
            }
            Picker(L10n.Shell.Omnifilter.section.key, selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.labelKey.key).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel(L10n.Shell.Omnifilter.sectionA11y.key)
            .padding()
            switch tab {
            case .rules: rulesTab
            case .filterLog: filterLogTab
            case .chatCommands: chatCommandsTab
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(
            showMuteListSyncNote
                ? L10n.Shell.Omnifilter.blockedAndMessageRulesTitle.key
                : L10n.Shell.Omnifilter.messageRulesTitle.key
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
        }
        .onAppear {
            if draft == nil { draft = socialChatStore.omnifilterPreferences }
            if cmdLineDraft == nil { cmdLineDraft = socialChatStore.cmdLinePreferences }
            socialChatStore.refreshFilterLog()
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - Rules tab

    private var rulesTab: some View {
        Form {
            masterToggleSection
            ruleSetSection
            ruleListSection
            if ruleDraft != nil {
                ruleEditorSection()
            }
            importExportSection
            if let errorText {
                Section {
                    AccessibleErrorBanner(message: errorText)
                }
            }
        }
    }

    private var masterToggleSection: some View {
        Section {
            if let draft {
                AccessibleSwitchRow(
                    title: L10n.Shell.Omnifilter.messageRulesOmnifilter.localized(in: locale),
                    isOn: Binding(
                        get: { draft.enabled },
                        set: { newValue in
                            var copy = draft
                            copy.enabled = newValue
                            self.draft = copy
                            socialChatStore.updateOmnifilterPreferences(copy)
                        }
                    ),
                    summary: draft.enabled
                        ? L10n.Shell.Omnifilter.rulesRunOnIncomingChat.localized(in: locale)
                        : L10n.Shell.Omnifilter.offEveryMessageIsDelivered.localized(in: locale)
                )
            }
        } header: {
            Text(L10n.Shell.Omnifilter.omnifilter.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Omnifilter.rulesShipOffAnAuto.key)
                .linkpointFont(.footnote)
        }
    }

    private var ruleSetSection: some View {
        Section {
            if let draft {
                Picker(L10n.Shell.Omnifilter.ruleSet.key, selection: Binding(
                    get: { draft.selectedRuleSet },
                    set: { newValue in
                        var copy = draft
                        copy.selectedRuleSet = newValue
                        self.draft = copy
                        selectedRuleName = nil
                        ruleDraft = nil
                        socialChatStore.updateOmnifilterPreferences(copy)
                    }
                )) {
                    ForEach(draft.ruleSets) { set in
                        Text(set.name).tag(set.name)
                    }
                }
                HStack(alignment: .bottom) {
                    // Bevel per-field adoption
                    // (c1245): the omnifilter
                    // new-rule-set name well
                    // takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself; the Add
                    // button gate is separate),
                    // host on the field
                    // control, caption label
                    // outside the overlay, per
                    // field not to the form
                    // body. The s2063 gate
                    // keeps non-skeuomorph
                    // packs unchanged (host
                    // nil on shipped packs,
                    // G-544-1); the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label and binding
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Ao.newSetName.key,
                        text: $newSetName,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    Button(L10n.Shell.Omnifilter.addSet.key) {
                        let name = newSetName.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else {
                            errorText = L10n.Shell.Omnifilter.ruleSetNeedsName.localized(in: locale)
                            return
                        }
                        guard !draft.ruleSets.contains(where: { $0.name == name }) else {
                            errorText = L10n.Shell.Omnifilter.ruleSetAlreadyExists.formatted(in: locale, values: ["name": name])
                            return
                        }
                        var copy = draft
                        copy = copy.withRuleSet(OmnifilterRuleSetValue(name: name, rules: []))
                        copy.selectedRuleSet = name
                        self.draft = copy
                        newSetName = ""
                        errorText = nil
                        socialChatStore.updateOmnifilterPreferences(copy)
                    }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(newSetName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if draft.selectedRuleSet != OmnifilterPreferences.defaultSetName {
                    let setName = draft.selectedRuleSet
                    Button(L10n.Shell.Omnifilter.deleteSetButton.formatted(in: locale, values: ["name": setName]), role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: L10n.Shell.Omnifilter.deleteSetTitle.formatted(in: locale, values: ["name": setName]),
                            message: L10n.Shell.Omnifilter.deleteSetMessage.formatted(in: locale, values: ["name": setName]),
                            confirmLabel: L10n.Shell.Omnifilter.deleteSetConfirm.localized(in: locale),
                            confirmAccessibilityLabel: L10n.Shell.Omnifilter.deleteSetConfirmA11y.formatted(in: locale, values: ["name": setName]),
                            onConfirm: {
                                guard var copy = self.draft else { return }
                                copy = copy.withoutRuleSet(setName)
                                self.draft = copy
                                selectedRuleName = nil
                                ruleDraft = nil
                                socialChatStore.updateOmnifilterPreferences(copy)
                            }
                        )
                    }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                } else {
                    Text(L10n.Shell.Omnifilter.defaultAlwaysExistsAndCannot.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.Shell.Omnifilter.ruleSetHeader.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var ruleListSection: some View {
        Section {
            if let draft {
                let rules = draft.selectedRules()
                if rules.isEmpty {
                    Text(L10n.Shell.Omnifilter.noRulesInThisSet.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    HStack {
                        AccessibleInlineToggle(
                            isOn: Binding(
                                get: { rule.enabled },
                                set: { newValue in
                                    var copy = draft
                                    copy = copyByReplacingRule(in: copy, rule, enabled: newValue)
                                    self.draft = copy
                                    socialChatStore.updateOmnifilterPreferences(copy)
                                }
                            ),
                            accessibilityLabel: L10n.Shell.Omnifilter.enableRuleA11y.formatted(in: locale, values: ["name": rule.displayName])
                        )
                        Button {
                            selectedRuleName = rule.name
                            ruleDraft = rule
                            ruleAction = actionFor(rule)
                            delaySeconds = rule.replyDelaySeconds
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.displayName).linkpointFont(.body)
                                Text(rule.summary)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                Text(ruleActionLabel(for: rule))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selectedRuleName == rule.name ? [.isButton, .isSelected] : .isButton)
                        .accessibilityHint(L10n.Shell.Omnifilter.editsMessageRuleHint.key)
                        Spacer()
                        if rule.order > 0 {
                            Button(L10n.Shell.Common.up.key) { moveRule(rule, by: -1) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel(L10n.Shell.Omnifilter.moveRuleUpA11y.formatted(in: locale, values: ["name": rule.displayName]))
                        }
                        if rule.order < rules.count - 1 {
                            Button(L10n.Shell.Common.down.key) { moveRule(rule, by: 1) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel(L10n.Shell.Omnifilter.moveRuleDownA11y.formatted(in: locale, values: ["name": rule.displayName]))
                        }
                    }
                }
                Button(L10n.Shell.Omnifilter.addRule.key) {
                    let order = (draft.selectedRules().map { $0.order }.max() ?? -1) + 1
                    let fresh = OmnifilterRuleValue.fresh(order: order)
                    ruleDraft = fresh
                    selectedRuleName = fresh.name
                    ruleAction = .chatReplace
                    delaySeconds = 0
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                if let selected = selectedRuleName, !selected.isEmpty {
                    Button(L10n.Shell.Omnifilter.deleteRuleButton.formatted(in: locale, values: ["name": selected]), role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: L10n.Shell.Omnifilter.deleteRuleTitle.formatted(in: locale, values: ["name": selected]),
                            message: L10n.Shell.Omnifilter.deleteRuleMessage.formatted(in: locale, values: ["name": selected]),
                            confirmLabel: L10n.Shell.Omnifilter.deleteRuleConfirm.localized(in: locale),
                            confirmAccessibilityLabel: L10n.Shell.Omnifilter.deleteRuleConfirmA11y.formatted(in: locale, values: ["name": selected]),
                            onConfirm: {
                                guard var updated = self.draft else { return }
                                var set = updated.selected()
                                set.rules.removeAll { $0.name == selected }
                                updated = updated.withRuleSet(set)
                                self.draft = updated
                                selectedRuleName = nil
                                ruleDraft = nil
                                socialChatStore.updateOmnifilterPreferences(updated)
                            }
                        )
                    }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                }
            }
        } header: {
            Text(L10n.Shell.Omnifilter.rules.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Omnifilter.theListIsThePriority.key)
                .linkpointFont(.footnote)
        }
    }

    private func copyByReplacingRule(
        in prefs: OmnifilterPreferences, _ rule: OmnifilterRuleValue, enabled: Bool
    ) -> OmnifilterPreferences {
        var set = prefs.selected()
        set.rules = set.rules.map { $0.name == rule.name ? withEnabled($0, enabled) : $0 }
        return prefs.withRuleSet(set)
    }

    private func withEnabled(_ rule: OmnifilterRuleValue, _ enabled: Bool) -> OmnifilterRuleValue {
        var copy = rule
        copy.enabled = enabled
        return copy
    }

    private func moveRule(_ rule: OmnifilterRuleValue, by delta: Int) {
        guard var draft else { return }
        var set = draft.selected()
        var rules = set.orderedRules
        guard let index = rules.firstIndex(where: { $0.name == rule.name }) else { return }
        let target = index + delta
        guard rules.indices.contains(target) else { return }
        rules.swapAt(index, target)
        for i in rules.indices { rules[i].order = i }
        set.rules = rules
        draft = draft.withRuleSet(set)
        self.draft = draft
        socialChatStore.updateOmnifilterPreferences(draft)
    }

    private func actionFor(_ rule: OmnifilterRuleValue) -> RuleAction {
        if !rule.buttonReply.isEmpty { return .buttonReply }
        if !rule.textBoxReply.isEmpty { return .textReply }
        // An empty textbox reply is a real action (submit blank) —
        // the editor cannot tell it from "no action" by value, so a
        // rule with no reply field set defaults to Chat Replace here
        // and the save writes the chosen action explicitly.
        return .chatReplace
    }

    private func ruleActionLabel(for rule: OmnifilterRuleValue) -> String {
        switch actionFor(rule) {
        case .chatReplace:
            return rule.chatReplace.isEmpty ? "DROP" : "REPLACE"
        case .buttonReply:
            return "REPLY \"\(rule.buttonReply)\""
        case .textReply:
            return rule.textBoxReply.isEmpty ? "TEXT REPLY (blank)" : "TEXT REPLY"
        }
    }

    // MARK: - Rule editor pane (one rule)

    private func ruleEditorSection() -> some View {
        Section {
            // Bevel per-field adoption
            // (s2215): the omnifilter
            // rule-editor name well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Common.name.key,
                text: Binding(
                    get: { ruleDraft?.name ?? "" },
                    set: { ruleDraft?.name = $0 }
                ),
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Common.enabled.localized(in: locale),
                isOn: Binding(
                    get: { ruleDraft?.enabled ?? false },
                    set: { ruleDraft?.enabled = $0 }
                )
            )
            // Sender — the "Aa" checkbox means CASE SENSITIVE when
            // checked (K-U65-3): the stored flag is case_insensitive,
            // so the checkbox is its negation. Sender regex is a FULL
            // match (K-U65-4).
            // Bevel per-field adoption
            // (mirror c1246): the
            // omnifilter rule-editor
            // sender well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Omnifilter.sender.key,
                text: Binding(
                    get: { ruleDraft?.sender ?? "" },
                    set: { ruleDraft?.sender = $0 }
                ),
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            Picker(L10n.Shell.Omnifilter.senderMatch.key, selection: Binding(
                get: { ruleDraft?.senderMatch ?? .substring },
                set: { ruleDraft?.senderMatch = $0 }
            )) {
                ForEach(OmnifilterMatchKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            AccessibleSwitchRow(
                title: L10n.Shell.Omnifilter.aaCaseSensitive.localized(in: locale),
                isOn: Binding(
                    get: { !(ruleDraft?.senderCaseInsensitive ?? true) },
                    set: { ruleDraft?.senderCaseInsensitive = !$0 }
                ),
                summary: L10n.Shell.Omnifilter.regexMatchesTheWholeSender.localized(in: locale),
                accessibilityLabelOverride: L10n.Shell.Omnifilter.senderCaseSensitiveA11y.localized(in: locale)
            )
            // Content — content regex is a partial/search match (K-U65-4).
            // Bevel per-field adoption
            // (s2216): the omnifilter
            // rule-editor content well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Omnifilter.content.key,
                text: Binding(
                    get: { ruleDraft?.content ?? "" },
                    set: { ruleDraft?.content = $0 }
                ),
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            Picker(L10n.Shell.Omnifilter.contentMatch.key, selection: Binding(
                get: { ruleDraft?.contentMatch ?? .substring },
                set: { ruleDraft?.contentMatch = $0 }
            )) {
                ForEach(OmnifilterMatchKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            AccessibleSwitchRow(
                title: L10n.Shell.Omnifilter.aaCaseSensitive.localized(in: locale),
                isOn: Binding(
                    get: { !(ruleDraft?.contentCaseInsensitive ?? true) },
                    set: { ruleDraft?.contentCaseInsensitive = !$0 }
                ),
                summary: L10n.Shell.Omnifilter.regexMatchesAnywhereInThe.localized(in: locale),
                accessibilityLabelOverride: L10n.Shell.Omnifilter.contentCaseSensitiveA11y.localized(in: locale)
            )
            // Bevel per-field adoption
            // (s2217): the omnifilter
            // rule-editor region well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Omnifilter.regionExactEmptyAny.key,
                text: Binding(
                    get: { ruleDraft?.region ?? "" },
                    set: { ruleDraft?.region = $0 }
                ),
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            // Bevel per-field adoption
            // (mirror c1247): the
            // omnifilter rule-editor
            // owner-UUID well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Omnifilter.ownerUuidEmptyAny.key,
                text: Binding(
                    get: { ruleDraft?.ownerId ?? "" },
                    set: { ruleDraft?.ownerId = $0 }
                ),
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            if !(ruleDraft?.isOwnerValid ?? true) {
                AccessibleErrorBanner(message: L10n.Shell.Omnifilter.ownerMustBeAUuid.localized(in: locale))
            }
            Text(L10n.Shell.Omnifilter.theOwnerNeedleMatchesThe.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            // Source types — the 13 live types, in Firestorm's order.
            // Error is NOT rendered: ScriptError has an enum value +
            // UI toggle in Firestorm but NO hook assigns it (D65.2).
            ForEach(OmnifilterSourceType.allCases, id: \.self) { type in
                AccessibleSwitchRow(
                    title: type.displayName,
                    isOn: Binding(
                        get: { ruleDraft?.types.contains(type) ?? false },
                        set: { newValue in
                            guard var draft = ruleDraft else { return }
                            if newValue {
                                if !draft.types.contains(type) { draft.types.append(type) }
                            } else {
                                draft.types.removeAll { $0 == type }
                            }
                            ruleDraft = draft
                        }
                    )
                )
            }
            Text(L10n.Shell.Omnifilter.noTypeCheckedMeansAny.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Picker(L10n.Shell.Omnifilter.action.key, selection: $ruleAction) {
                ForEach(RuleAction.allCases, id: \.self) { Text($0.labelKey.key).tag($0) }
            }
            switch ruleAction {
            case .chatReplace:
                // Bevel per-field adoption
                // (session 2218): the
                // omnifilter rule-editor
                // replacement-text well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the form body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label and binding
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Omnifilter.replacementTextEmptyDropsThe.key,
                    text: Binding(
                        get: { ruleDraft?.chatReplace ?? "" },
                        set: { ruleDraft?.chatReplace = $0 }
                    ),
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Text(L10n.Shell.Omnifilter.emptyReplacementDropsTheMessage.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            case .buttonReply:
                // Bevel per-field adoption
                // (mirror c1248): the
                // omnifilter rule-editor
                // button-label well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the form body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label and binding
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Omnifilter.buttonLabelEGIgnore.key,
                    text: Binding(
                        get: { ruleDraft?.buttonReply ?? "" },
                        set: { ruleDraft?.buttonReply = $0 }
                    ),
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Text(L10n.Shell.Omnifilter.answersTheDialogButtonWith.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            case .textReply:
                // Bevel per-field adoption
                // (session 2219): the
                // omnifilter rule-editor
                // reply-text well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the form body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // vertical axis untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Omnifilter.replyTextEmptySubmitsBlank.key,
                    text: Binding(
                        get: { ruleDraft?.textBoxReply ?? "" },
                        set: { ruleDraft?.textBoxReply = $0 }
                    ),
                    axis: .vertical,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Text(L10n.Shell.Omnifilter.emptySubmitsBlankNotIgnore.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            if ruleAction != .chatReplace {
                AccessibleLabeledSlider(
                    label: L10n.Shell.Omnifilter.replyDelay.localized(in: locale),
                    value: $delaySeconds,
                    range: 0 ... 3,
                    step: 0.1,
                    unit: .seconds,
                    summary: L10n.Shell.Omnifilter.aChatReplaceHasNo.localized(in: locale)
                )
            }
            if let draft = ruleDraft, draft.matchesEverything {
                AccessibleErrorBanner(message: L10n.Shell.Omnifilter.thisRuleMatchesEverything.localized(in: locale))
            }
            if let draft = ruleDraft,
               draft.types.contains(.tpLure) && ruleAction == .buttonReply {
                AccessibleErrorBanner(message: L10n.Shell.Omnifilter.thisRuleCanTeleportYou.localized(in: locale))
            }
            Button(L10n.Shell.Omnifilter.saveRule.key) {
                saveRuleDraft()
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(!(ruleDraft?.isOwnerValid ?? false))
        } header: {
            Text(L10n.Shell.Omnifilter.editRuleHeader.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func saveRuleDraft() {
        guard var draft, var rule = ruleDraft else { return }
        guard rule.isOwnerValid else {
            errorText = L10n.Shell.Omnifilter.ownerMustBeAUuid.localized(in: locale)
            return
        }
        // The chosen action owns its field; the other two are
        // cleared so the rule never carries two actions.
        switch ruleAction {
        case .chatReplace:
            rule.buttonReply = ""
            rule.textBoxReply = ""
        case .buttonReply:
            rule.chatReplace = ""
            rule.textBoxReply = ""
        case .textReply:
            rule.chatReplace = ""
            rule.buttonReply = ""
        }
        rule.replyDelayMs = ruleAction == .chatReplace ? 0 : Int((delaySeconds * 1000).rounded())
        // A new rule is created enabled (the editor was open on it);
        // an existing rule keeps its own flag.
        if selectedRuleName == nil || selectedRuleName?.isEmpty == true {
            rule.enabled = true
        }
        var set = draft.selected()
        if let index = set.rules.firstIndex(where: { $0.name == rule.name && $0.name != "" }) {
            set.rules[index] = rule
        } else if let index = set.rules.firstIndex(where: { $0.order == rule.order }) {
            set.rules[index] = rule
        } else {
            set.rules.append(rule)
        }
        draft = draft.withRuleSet(set)
        self.draft = draft
        selectedRuleName = rule.name
        errorText = nil
        socialChatStore.updateOmnifilterPreferences(draft)
    }

    // MARK: - Import / export (notecards)

    private var importExportSection: some View {
        Section {
            Text(L10n.Shell.Omnifilter.ruleSetsTravelAsInventory.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            if let draft {
                Button(L10n.Shell.Omnifilter.exportRuleSetButton.formatted(in: locale, values: ["name": draft.selectedRuleSet])) {
                    exportBody = socialChatStore.exportOmnifilterRuleSet(name: draft.selectedRuleSet)
                    if exportBody == nil {
                        errorText = L10n.Shell.Omnifilter.noRuleSetNamed.formatted(in: locale, values: ["name": draft.selectedRuleSet])
                    }
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                if let exportBody {
                    TextEditor(text: .constant(exportBody))
                        .frame(minHeight: 120)
                        .linkpointFont(.caption)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel(L10n.Shell.Omnifilter.exportedNotecardA11y.key)
                    ShareLink(L10n.Shell.Omnifilter.shareNotecardText.key, item: exportBody)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                }
            }
            // Bevel per-field adoption
            // (session 2220): the
            // omnifilter import-as
            // rule-set name well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the form body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Omnifilter.importAsRuleSetNamed.key,
                text: $importName,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            TextEditor(text: $importBody)
                .frame(minHeight: 120)
                .linkpointFont(.caption)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel(L10n.Shell.Omnifilter.notecardTextToImportA11y.key)
            Button(L10n.Shell.Omnifilter.importNotecard.key) {
                let name = importName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else {
                    errorText = L10n.Shell.Omnifilter.nameRuleSetToImport.localized(in: locale)
                    return
                }
                socialChatStore.importOmnifilterRuleSet(name: name, body: importBody) { result in
                    switch result {
                    case .imported:
                        draft = socialChatStore.omnifilterPreferences
                        importName = ""
                        importBody = ""
                        errorText = nil
                    case .rejected(let reason):
                        errorText = reason
                    }
                }
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(importName.trimmingCharacters(in: .whitespaces).isEmpty || importBody.isEmpty)
        } header: {
            Text(L10n.Shell.Omnifilter.importExportHeader.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Filter log tab

    private var filterLogTab: some View {
        Form {
            Section {
                Text(L10n.Shell.Omnifilter.everyRuleActionIsLogged.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button(L10n.Shell.Common.refresh.key) { socialChatStore.refreshFilterLog() }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel(L10n.Shell.Omnifilter.refreshFilterLogA11y.key)
                Button(L10n.Shell.Omnifilter.clearLog.key, role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction(
                        title: L10n.Shell.Omnifilter.clearFilterLogTitle.localized(in: locale),
                        message: L10n.Shell.Omnifilter.clearFilterLogMessage.localized(in: locale),
                        confirmLabel: L10n.Shell.Omnifilter.clearLog.localized(in: locale),
                        confirmAccessibilityLabel: L10n.Shell.Omnifilter.clearLog.localized(in: locale),
                        onConfirm: {
                            socialChatStore.clearFilterLog()
                        }
                    )
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            Section {
                if socialChatStore.filterLogEntries.isEmpty {
                    Text(L10n.Shell.Omnifilter.noFilterActionsYetThis.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(socialChatStore.filterLogEntries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(entry.timeText).linkpointFont(.caption).monospacedDigit()
                            Text(entry.displayRuleName).linkpointFont(.body)
                        }
                        Text(entry.action)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(L10n.Shell.Omnifilter.entriesHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    // MARK: - Chat commands tab (Settings rows)

    private var chatCommandsTab: some View {
        Form {
            Section {
                if let cmdLineDraft {
                    AccessibleSwitchRow(
                        title: L10n.Shell.Omnifilter.chatCommandsCmdline.localized(in: locale),
                        isOn: Binding(
                            get: { cmdLineDraft.enabled },
                            set: { newValue in
                                var copy = cmdLineDraft
                                copy.enabled = newValue
                                self.cmdLineDraft = copy
                                socialChatStore.updateCmdLinePreferences(copy)
                            }
                        ),
                        summary: cmdLineDraft.enabled
                            ? L10n.Shell.Omnifilter.theChatBarIsA.localized(in: locale)
                            : L10n.Shell.Omnifilter.offTheComposerSkipsThe.localized(in: locale)
                    )
                }
            } header: {
                Text(L10n.Shell.Omnifilter.cmdline.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Omnifilter.shipsOnInM2This.key)
                    .linkpointFont(.footnote)
            }
            Section {
                ForEach(CmdLineCommandValue.allCases, id: \.self) { command in
                    if let cmdLineDraft {
                        HStack {
                            Text(command.defaultWord)
                                .linkpointFont(.body)
                                .monospaced()
                            Spacer()
                            Text(cmdLineDraft.word(for: command) == command.defaultWord
                                ? command.rawValue
                                : L10n.Shell.Omnifilter.renamedWord.formatted(in: locale, values: ["word": cmdLineDraft.word(for: command)]))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(L10n.Shell.Omnifilter.renamingAWordIsA.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Omnifilter.wordsHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }
            Section {
                Text(L10n.Shell.Omnifilter.rezplatMediaMusicZoffsetTrkpos.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Omnifilter.notInV1Header.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}
