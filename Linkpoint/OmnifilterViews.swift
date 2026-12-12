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
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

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
    }

    var body: some View {
        if embeddedInNavigationStack {
            content
        } else {
            NavigationStack {
                content
            }
        }
    }

    private var content: some View {
            VStack(spacing: 0) {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel("Message rules section")
                .padding()
                switch tab {
                case .rules: rulesTab
                case .filterLog: filterLogTab
                case .chatCommands: chatCommandsTab
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Message Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embeddedInNavigationStack {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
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
                    title: "Message rules (Omnifilter)",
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
                        ? "Rules run on incoming chat, IMs, dialogs and offers. First enabled rule in user order wins; one reply per message."
                        : "Off: every message is delivered unfiltered and no rule fires."
                )
            }
        } header: {
            Text("Omnifilter")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Rules ship OFF. An auto-reply fires only on a rule you wrote or imported by hand — there is no suggested rule, no built-in rule, no rule imported silently.")
                .linkpointFont(.footnote)
        }
    }

    private var ruleSetSection: some View {
        Section {
            if let draft {
                Picker("Rule set", selection: Binding(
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
                HStack {
                    TextField("New set name", text: $newSetName)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("New rule set name")
                    Button("Add set") {
                        let name = newSetName.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else {
                            errorText = "A rule set needs a name."
                            return
                        }
                        guard !draft.ruleSets.contains(where: { $0.name == name }) else {
                            errorText = "A rule set named '\(name)' already exists."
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
                    Button("Delete set '\(setName)'", role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: "Delete rule set '\(setName)'?",
                            message: "This permanently deletes the rule set '\(setName)' and every rule inside it.",
                            confirmLabel: "Delete set",
                            confirmAccessibilityLabel: "Delete rule set \(setName)",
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
                    Text("\"Default\" always exists and cannot be removed.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Rule set")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var ruleListSection: some View {
        Section {
            if let draft {
                let rules = draft.selectedRules()
                if rules.isEmpty {
                    Text("No rules in this set yet — add one.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    HStack {
                        Toggle("Enable \(rule.displayName)", isOn: Binding(
                            get: { rule.enabled },
                            set: { newValue in
                                var copy = draft
                                copy = copyByReplacingRule(in: copy, rule, enabled: newValue)
                                self.draft = copy
                                socialChatStore.updateOmnifilterPreferences(copy)
                            }
                        ))
                        .labelsHidden()
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("Enable rule \(rule.displayName)")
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
                        .accessibilityHint("Edits this message rule")
                        Spacer()
                        if rule.order > 0 {
                            Button("Up") { moveRule(rule, by: -1) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel("Move rule \(rule.displayName) up")
                        }
                        if rule.order < rules.count - 1 {
                            Button("Down") { moveRule(rule, by: 1) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel("Move rule \(rule.displayName) down")
                        }
                    }
                }
                Button("Add rule") {
                    let order = (draft.selectedRules().map { $0.order }.max() ?? -1) + 1
                    let fresh = OmnifilterRuleValue.fresh(order: order)
                    ruleDraft = fresh
                    selectedRuleName = fresh.name
                    ruleAction = .chatReplace
                    delaySeconds = 0
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                if let selected = selectedRuleName, !selected.isEmpty {
                    Button("Delete rule '\(selected)'", role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction(
                            title: "Delete rule '\(selected)'?",
                            message: "This removes rule '\(selected)' from the active rule set.",
                            confirmLabel: "Delete rule",
                            confirmAccessibilityLabel: "Delete rule \(selected)",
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
            Text("Rules")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("The list IS the priority order — first enabled rule in user order wins. Reorder with Up / Down; drag-and-drop is a follow-up.")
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
        for (i, _) in rules.enumerated() { rules[i].order = i }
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
            TextField("Name", text: Binding(
                get: { ruleDraft?.name ?? "" },
                set: { ruleDraft?.name = $0 }
            ))
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel("Rule name")
            AccessibleSwitchRow(
                title: "Enabled",
                isOn: Binding(
                    get: { ruleDraft?.enabled ?? false },
                    set: { ruleDraft?.enabled = $0 }
                )
            )
            // Sender — the "Aa" checkbox means CASE SENSITIVE when
            // checked (K-U65-3): the stored flag is case_insensitive,
            // so the checkbox is its negation. Sender regex is a FULL
            // match (K-U65-4).
            TextField("Sender", text: Binding(
                get: { ruleDraft?.sender ?? "" },
                set: { ruleDraft?.sender = $0 }
            ))
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel("Sender pattern")
            Picker("Sender match", selection: Binding(
                get: { ruleDraft?.senderMatch ?? .substring },
                set: { ruleDraft?.senderMatch = $0 }
            )) {
                ForEach(OmnifilterMatchKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            AccessibleSwitchRow(
                title: "Aa — case sensitive",
                isOn: Binding(
                    get: { !(ruleDraft?.senderCaseInsensitive ?? true) },
                    set: { ruleDraft?.senderCaseInsensitive = !$0 }
                ),
                summary: "Sender match case sensitivity"
            )
            Text("Regex matches the whole sender name.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            // Content — content regex is a partial/search match (K-U65-4).
            TextField("Content", text: Binding(
                get: { ruleDraft?.content ?? "" },
                set: { ruleDraft?.content = $0 }
            ))
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel("Content pattern")
            Picker("Content match", selection: Binding(
                get: { ruleDraft?.contentMatch ?? .substring },
                set: { ruleDraft?.contentMatch = $0 }
            )) {
                ForEach(OmnifilterMatchKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            AccessibleSwitchRow(
                title: "Aa — case sensitive",
                isOn: Binding(
                    get: { !(ruleDraft?.contentCaseInsensitive ?? true) },
                    set: { ruleDraft?.contentCaseInsensitive = !$0 }
                ),
                summary: "Content match case sensitivity"
            )
            Text("Regex matches anywhere in the message. Empty content matches anything.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            TextField("Region (exact, empty = any)", text: Binding(
                get: { ruleDraft?.region ?? "" },
                set: { ruleDraft?.region = $0 }
            ))
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel("Region name, exact, empty matches any")
            TextField("Owner UUID (empty = any)", text: Binding(
                get: { ruleDraft?.ownerId ?? "" },
                set: { ruleDraft?.ownerId = $0 }
            ))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityLabel("Owner UUID, empty matches any")
            if !(ruleDraft?.isOwnerValid ?? true) {
                AccessibleErrorBanner(message: "Owner must be a UUID or empty.")
            }
            Text("The owner needle matches the dialog/offer's ownerId, never fromId (K-U65-7).")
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
            Text("No type checked means any type. At least one should be checked for a rule that means anything — saving with none checked is allowed but matches everything of every type; the warning below says so.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Picker("Action", selection: $ruleAction) {
                ForEach(RuleAction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            switch ruleAction {
            case .chatReplace:
                TextField("Replacement text (empty drops the message)", text: Binding(
                    get: { ruleDraft?.chatReplace ?? "" },
                    set: { ruleDraft?.chatReplace = $0 }
                ))
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel("Replacement text, empty drops the message")
                Text("Empty replacement drops the message. A non-empty replacement rewrites the delivered line as “Omnifilter Replacement: [text]”.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            case .buttonReply:
                TextField("Button label (e.g. Ignore)", text: Binding(
                    get: { ruleDraft?.buttonReply ?? "" },
                    set: { ruleDraft?.buttonReply = $0 }
                ))
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel("Dialog button label to answer")
                Text("Answers the dialog button with this label, by label — never by assuming button 0 (K-U65-8). A label that matches no button answers nothing and the dialog surfaces normally.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            case .textReply:
                TextField("Reply text (empty submits blank)", text: Binding(
                    get: { ruleDraft?.textBoxReply ?? "" },
                    set: { ruleDraft?.textBoxReply = $0 }
                ), axis: .vertical)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel("Text box reply text, empty submits blank")
                Text("Empty submits blank (not Ignore) — the wire carries it as boolean true, so submitted-blank differs from ignored.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            if ruleAction != .chatReplace {
                AccessibleLabeledSlider(
                    label: "Reply delay",
                    value: Binding(
                        get: { Float(delaySeconds) },
                        set: { delaySeconds = Double($0) }
                    ),
                    range: 0...3,
                    unit: .seconds,
                    step: 0.1
                )
                Text("A Chat Replace has no delay — the rewrite is synchronous with delivery.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let draft = ruleDraft, draft.matchesEverything {
                AccessibleErrorBanner(message: "This rule matches everything.")
            }
            if let draft = ruleDraft,
               draft.types.contains(.tpLure) && ruleAction == .buttonReply {
                AccessibleErrorBanner(message: "This rule can teleport you.")
            }
            Button("Save rule") {
                saveRuleDraft()
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(!(ruleDraft?.isOwnerValid ?? false))
        } header: {
            Text("Edit rule")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func saveRuleDraft() {
        guard var draft, var rule = ruleDraft else { return }
        guard rule.isOwnerValid else {
            errorText = "Owner must be a UUID or empty."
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
            Text("Rule sets travel as inventory notecards named “[Omnifilter] <name>” (header + version ≤ 4 validated on import; duplicate names rejected). The inventory write itself is a follow-up — no notecard-create verb exists in the core yet — so export shows the notecard body text to copy, and import pastes a body.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            if let draft {
                Button("Export '\(draft.selectedRuleSet)' as notecard text") {
                    exportBody = socialChatStore.exportOmnifilterRuleSet(name: draft.selectedRuleSet)
                    if exportBody == nil {
                        errorText = "No rule set named '\(draft.selectedRuleSet)'."
                    }
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                if let exportBody {
                    TextEditor(text: .constant(exportBody))
                        .frame(minHeight: 120)
                        .linkpointFont(.caption)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("Exported notecard text")
                    ShareLink("Share notecard text", item: exportBody)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                }
            }
            TextField("Import as rule set named", text: $importName)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel("Import as rule set name")
            TextEditor(text: $importBody)
                .frame(minHeight: 120)
                .linkpointFont(.caption)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Notecard text to import")
            Button("Import notecard") {
                let name = importName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else {
                    errorText = "Name the rule set to import as."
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
            Text("Import / export")
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Filter log tab

    private var filterLogTab: some View {
        Form {
            Section {
                Text("Every rule action is logged here, visibly: drop, replace, button reply, text-box reply. A dropped line appears here even though it never reaches chat history — the log is the audit trail for drops. A replaced line's original text is NOT logged.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button("Refresh") { socialChatStore.refreshFilterLog() }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel("Refresh filter log")
                Button("Clear log", role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction(
                        title: "Clear filter log?",
                        message: "This removes all logged filter actions from this session's audit trail.",
                        confirmLabel: "Clear log",
                        confirmAccessibilityLabel: "Clear filter log",
                        onConfirm: {
                            socialChatStore.clearFilterLog()
                        }
                    )
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            Section {
                if socialChatStore.filterLogEntries.isEmpty {
                    Text("No filter actions yet this session.")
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
                Text("Entries (newest last, 200 max)")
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
                        title: "Chat commands (CmdLine)",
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
                            ? "The chat bar is a command line: the first word of a line is looked up in the word table below. A match consumes the line and reports as a local chat line; an unknown word is sent as chat."
                            : "Off: the composer skips the command step entirely — every line goes to chat. The /lua check still runs (U-59 is independent of this toggle)."
                    )
                }
            } header: {
                Text("CmdLine")
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text("Ships ON. In M2 this row was visible-but-disabled with the honest line “Chat commands arrive with the U-65 core.” — live since the U-65 core landed (base 679aebeb).")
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
                                 ? command.rawValue : "renamed: \(cmdLineDraft.word(for: command))")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("Renaming a word is a follow-up — the shell renders the defaults; the words are user-configurable settings in Firestorm and the rename UI lands with them.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Words (shipped defaults — Firestorm 7.2.5)")
                    .accessibilityAddTraits(.isHeader)
            }
            Section {
                Text("rezplat, /media, /music, /zoffset*, trkpos and the take/package family are not commands in v1 (D65.14) — each waits on a core verb that does not exist yet. Typed, they are sent as chat.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Not in v1")
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}
