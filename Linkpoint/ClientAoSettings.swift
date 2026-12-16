import SwiftUI

// MARK: - Client-side AO settings (D261) — iOS shell side

//
// The "Animation Overrider" sheet: the master toggle,
// the set picker + create / delete, the stand-cycle
// stepper + shuffle + override-sits, the 13-slot picker
// with the assigned animations and inline "Playing now"
// feedback, and the live runtime read-out.
// Touch-first, per-account persistence. The sheet reads
// the app-level client-AO store + adapter; its
// mutations re-evaluate the live session through the
// adapter (the LOD `lodFactor` pattern): until a session
// exists the values persist only, and the adapter pushes
// them on attach / on change.
//
// THIS SHEET IS NOT THE U-52 ANIMATION OVERRIDE PANE.
// iOS has no U-52 pane — only citations (`Poser.swift`
// cites `BuiltInAnimations`, `AnimationOverride.kt:
// 101-117`; `CmdLinePreferences.swift` has the `cao`
// command). This sheet drives the D261 client-side AO
// the Android trunk landed in a60b1d1c: 13 locomotion
// slots, named sets, AoCodec line records. The footer
// below says so in plain words.
//
// iOS parameters: this is a SwiftUI SHEET presented
// from the connected view's settings buttons (see the
// `LinkpointApp.swift` patch in the landing note),
// following the `WorldInputSettingsView` sheet pattern
// (`LinkpointApp.swift:516`) — there are no
// Settings-window tabs on iOS and no menu bar. The
// trunk's drawer shape (420 dp max width, TopStart
// anchored, `ActiveWorldTool.AO`, toolbar chip "AO ·
// <slot>") has no iOS equivalent and is not copied:
// there is no floatPanel / drag / minimise on iOS, and
// the entry point is this sheet, not a toolbar chip.
// Every row is at least 48 pt tall (spec S16 / trap
// T1, the iOS 48 pt touch floor). The inventory
// animation picker is follow-up — the sheet adds by
// asset UUID today (the TextMode UUID-entry precedent)
// and says so, rather than faking a picker.

struct ClientAoSettingsView: View {
    var store: ClientAoStore
    var adapter: ClientAoSessionAdapter
    var embeddedInNavigationStack: Bool = false
    var onStopAllAnimations: (() -> Void)?
    @Environment(\.locale) private var locale

    @State private var selectedSlot: ClientAoSlot = .stand
    @State private var newSetName: String = ""
    @State private var newAnimName: String = ""
    @State private var newAnimAssetId: String = ""
    @State private var stopAnimationsStatusMessage: String?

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
        let activeSet = store.profile.activeSet()
        return Form {
            Section(L10n.Shell.Ao.animationOverrider.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Ao.enableClientSideAo.localized(in: locale),
                    isOn: Binding(
                        get: { store.profile.enabled },
                        set: { newValue in
                            store.setEnabled(newValue)
                            adapter.reevaluate(profile: store.profile)
                        }
                    )
                )
                .help("Replace the built-in locomotion animations with this set's animations. Off by default; a fresh account plays the standard animations until you turn this on.")
                Text(liveSubtitle)
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("AO status: \(liveSubtitle)")
                if let error = store.lastError ?? adapter.lastError {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section(L10n.Shell.Ao.aoSets.key) {
                Picker(L10n.Shell.Ao.set.key, selection: Binding(
                    get: { store.profile.activeSetId },
                    set: { newValue in
                        store.selectSet(id: newValue)
                        adapter.reevaluate(profile: store.profile)
                    }
                )) {
                    ForEach(store.profile.sets, id: \.id) { set in
                        Text("\(set.name) (\(set.totalAnimationCount()))").tag(set.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 48)
                .help("The AO set to play. Sets are named collections of slot assignments; the default set is \"Default AO\" with empty slots.")
                HStack(alignment: .bottom) {
                    AccessibleLabeledTextField(
                        L10n.Shell.Ao.newSetName.key,
                        text: $newSetName,
                        minHeight: 48
                    )
                    .onSubmit { createSet() }
                    Button(L10n.Shell.Common.create.key) { createSet() }
                        .frame(minHeight: 48)
                        .disabled(newSetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Create a set with this name and make it active.")
                    if store.profile.sets.count > 1 {
                        Button(L10n.Shell.Ao.deleteSet.key) {
                            store.deleteSet(id: activeSet.id)
                            adapter.reevaluate(profile: store.profile)
                        }
                        .frame(minHeight: 48)
                        .help("Delete the active set. The last set cannot be deleted.")
                    }
                }
            }

            Section(L10n.Shell.Ao.standCycling.key) {
                HStack {
                    Button(L10n.Shell.Ao.nextStand.key) {
                        adapter.cycleStandNow(profile: store.profile)
                    }
                    .frame(minHeight: 48)
                    .disabled(!store.profile.enabled || activeSet.animationsFor(.stand).count <= 1)
                    .help("Advance to the next stand animation now (only while standing with more than one stand animation).")
                    AccessibleInlineToggle(
                        title: L10n.Shell.Ao.shuffleStands.localized(in: locale),
                        isOn: Binding(
                            get: { activeSet.randomizeStands },
                            set: { newValue in
                                store.updateActiveSetOptions(randomizeStands: newValue)
                                adapter.reevaluate(profile: store.profile)
                            }
                        ),
                        accessibilityLabel: L10n.Shell.Ao.shuffleStands.localized(in: locale)
                    )
                    .help("Pick the next stand animation at random instead of in order.")
                }
                Stepper(value: Binding(
                    get: { activeSet.standCycleSeconds },
                    set: { newValue in
                        store.updateActiveSetOptions(standCycleSeconds: newValue)
                        adapter.reevaluate(profile: store.profile)
                    }
                ), in: 5 ... 180, step: 5) {
                    Text(AppLocalization.string("ao.stand_cycle_seconds", locale: locale, placeholders: ["seconds": "\(activeSet.standCycleSeconds)"]))
                }
                .frame(minHeight: 48)
                .help("How long each stand animation plays before cycling to the next (5–180 seconds).")
                AccessibleSwitchRow(
                    title: L10n.Shell.Ao.overrideFurnitureSits.localized(in: locale),
                    isOn: Binding(
                        get: { activeSet.overrideSits },
                        set: { newValue in
                            store.updateActiveSetOptions(overrideSits: newValue)
                            adapter.reevaluate(profile: store.profile)
                        }
                    )
                )
                .help("On, your SIT animation plays when seated. Off, the AO yields cleanly to chairs and poseballs when seated.")
            }

            Section(L10n.Shell.Ao.animationSlots.key) {
                Picker(L10n.Shell.Ao.slot.key, selection: $selectedSlot) {
                    ForEach(ClientAoSlot.allCases, id: \.self) { slot in
                        let count = activeSet.animationsFor(slot).count
                        Text(count > 0 ? "\(slot.shortLabel) (\(count))" : slot.shortLabel).tag(slot)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 48)
                .help("The locomotion slot these animations override. Falling and typing slots are not supported.")
                let assigned = activeSet.animationsFor(selectedSlot)
                Text("\(selectedSlot.label) (\(assigned.count))")
                    .linkpointFont(.headline)
                    .linkpointHeading(.h3)
                if assigned.isEmpty {
                    Text(AppLocalization.string("ao.slot_empty_hint", locale: locale, placeholders: ["slot": selectedSlot.label.lowercased()]))
                        .linkpointFont(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(assigned, id: \.assetId) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .lineLimit(1)
                                if adapter.runtime.enabled && adapter.runtime.playingAssetId == entry.assetId {
                                    Text(L10n.Shell.Ao.playingNow.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(L10n.Shell.Common.remove.key) {
                                store.removeAnimation(slot: selectedSlot, assetId: entry.assetId)
                                adapter.reevaluate(profile: store.profile)
                            }
                            .frame(minHeight: 48)
                            .linkpointEntityActionLabel(
                                action: L10n.Shell.Common.remove.localized(in: locale),
                                entity: entry.name,
                                fallbackEntity: "animation"
                            )
                            .help("Remove \(entry.name) from \(selectedSlot.label).")
                        }
                        .frame(minHeight: 48)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    AccessibleLabeledTextField(
                        L10n.Shell.Ao.animationName.key,
                        text: $newAnimName,
                        minHeight: 48
                    )
                    AccessibleLabeledTextField(
                        L10n.Shell.Ao.assetUuid.key,
                        text: $newAnimAssetId,
                        minHeight: 48
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { addAnimation() }
                    Button(L10n.Shell.Common.add.key) { addAnimation() }
                        .frame(minHeight: 48)
                        .disabled(!canAddAnimation)
                        .help("Add this animation to the selected slot. The asset UUID is the animation asset; without an inventory item in hand the item id falls back to the asset id.")
                }
            }

            Section(L10n.Shell.Ao.nowPlaying.key) {
                if adapter.isConnected {
                    Text(AppLocalization.string("ao.runtime.slot_value", locale: locale, placeholders: ["slot": adapter.runtime.detectedSlot.shortLabel]))
                    Text(AppLocalization.string("ao.runtime.playing_value", locale: locale, placeholders: ["name": adapter.runtime.playingName ?? "—"]))
                } else {
                    Text(L10n.Shell.Ao.notConnectedTheAoApplies.key)
                        .foregroundStyle(.secondary)
                }
            }

            if let onStopAllAnimations {
                Section {
                    Button(L10n.Shell.Docked.stopAllAnimations.key) {
                        onStopAllAnimations()
                        stopAnimationsStatusMessage = L10n.Shell.Docked.stoppedAllAnimations.localized(in: locale)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("ao_stop_all_animations_button")

                    if let stopAnimationsStatusMessage {
                        Text(stopAnimationsStatusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(stopAnimationsStatusMessage)
                    }
                } header: {
                    Text(L10n.Shell.Docked.liveControls.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                Button(L10n.Shell.Ao.resetToViewerDefaults.key) {
                    store.resetToViewerDefaults()
                    adapter.reevaluate(profile: store.profile)
                }
                .frame(minHeight: 48)
                .help("Turn the AO off and restore the single empty \"Default AO\" set.")
            } footer: {
                Text(L10n.Shell.Ao.thisIsTheD261Client.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle("Animation Overrider")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The live subtitle, mirroring the trunk drawer's
    /// `liveSubtitle` (`WorldAoDrawer.kt:92`).
    private var liveSubtitle: String {
        let activeSet = store.profile.activeSet()
        if !store.profile.enabled {
            return "Off · \(activeSet.name) (\(activeSet.totalAnimationCount()) anims)"
        }
        if !adapter.isConnected {
            return "On · \(activeSet.name) (\(activeSet.totalAnimationCount()) anims) — applies on connect"
        }
        let runtime = adapter.runtime
        if let playingName = runtime.playingName {
            return "\(runtime.detectedSlot.shortLabel) · \(playingName)"
        }
        if runtime.detectedSlot == .sit && !activeSet.overrideSits {
            return "Paused on furniture sit"
        }
        return "Active · \(runtime.detectedSlot.shortLabel) (no override assigned)"
    }

    private var canAddAnimation: Bool {
        !newAnimName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && UUID(uuidString: newAnimAssetId.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    private func createSet() {
        guard store.createSet(name: newSetName) != nil else { return }
        newSetName = ""
        adapter.reevaluate(profile: store.profile)
    }

    private func addAnimation() {
        guard canAddAnimation,
              let assetId = UUID(uuidString: newAnimAssetId.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let name = newAnimName.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addAnimation(slot: selectedSlot, itemId: nil, assetId: assetId, name: name)
        newAnimName = ""
        newAnimAssetId = ""
        adapter.reevaluate(profile: store.profile)
    }
}
