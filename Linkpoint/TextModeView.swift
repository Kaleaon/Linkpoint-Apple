// Linkpoint for iOS — text-mode view (U-60, design §14).
//
// The text shell's verb UI over a connected session: the no-asset-
// fetch toggle, the nearby-object list with touch / grab / release,
// landmarks (create + teleport), gestures + animations, and the
// Radegast World-menu verbs (sit, stand, teleport home). This is
// the text-mode PIECE, not the full native SwiftUI text shell —
// that shell (Chat / Friends / Groups / Inventory / Search / Map
// tabs, File + World menus, TTS/STT + screen-reader navigation)
// is the follow-up; this view is the settings mirror + verb adapter
// made tappable.
//
// iOS parameters honoured:
// - Touch-first: every verb is a large touch target; the move verb
//   takes numeric steppers (a text shell's honest equivalent of a
//   3D drag — there is no Filament pick to drag from yet).
// - Single-window: presented as a sheet over the connected view,
//   like the /lua console (see MacroConsoleView).
// - VoiceOver: every button is a labelled text button (labels
//   largely free from native controls — the accessibility point of
//   the text shell); the object rows carry explicit accessibility
//   labels because a bare local id reads poorly.
// - No names are ever shown for objects: an ObjectUpdate carries
//   no object name, so rows read "Object <local id>" — the view
//   never invents one (see docs/TEXT-MODE-IOS.md).
//
// The lists are pulled snapshots, refreshed on appear and by the
// Refresh button — a live StateFlow collector is the follow-up
// (same standing item as the voice gate's `refreshVoiceAvailability`).
// Every verb is a no-op while disconnected; this view only exists
// while the bridge reports a connected session.

import SwiftUI

struct TextModeView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var objects: [TextModeObject] = []
    @State private var landmarks: [TextModeLandmark] = []
    @State private var gestures: [TextModeGesture] = []
    @State private var animations: [TextModeAnimation] = []
    @State private var selectedLocalId: Int64?
    @State private var inspectedObject: TextModeObject?
    @State private var paymentTarget: PaymentTarget?
    @State private var moveX: Double = 0
    @State private var moveY: Double = 0
    @State private var moveZ: Double = 0
    @State private var landmarkName = ""
    @State private var landmarkDescription = ""
    @State private var togglingGestureId: UUID?
    @State private var status: String?

    var body: some View {
        List {
            if let textModeError = lifecycleStore.textModeErrorNotice {
                Section(LocalizedStringKey("shell.notice.error_title")) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(textModeError.message)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(LocalizedStringKey("common.dismiss")) {
                            lifecycleStore.dismissViewerNotices(in: .textMode)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                    }
                    .accessibilityIdentifier("text_mode_inline_error")
                }
            }
            settingsSection
            objectsSection
            markersSection
            moveSection
            landmarksSection
            gesturesSection
            animationsSection
            worldSection
            if let status {
                Section {
                    Text(status)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(status)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointPoliteStatus(status)
        .navigationTitle(L10n.Shell.Connected.textMode.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.Shell.Common.refresh.key) { refresh() }
                    .accessibilityLabel(L10n.Shell.Ui.refreshNearbyObjectsLandmarksGesturesAnd.key)
            }
        }
        .onAppear { refresh() }
        .onChange(of: commerceInventoryStore.activeGestureIds) { _, _ in
            gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
        }
        .onChange(of: socialChatStore.gestureTriggers) { _, _ in
            gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
        }
        // Confirmed L$ payment (mirror cycle 77): the sheet is
        // presented from inside Text Mode, not from
        // ConnectedView — iOS shows one modal at a time, and a
        // payment sheet mounted on the presenter would not
        // surface while this sheet is up (the teleport-progress
        // note in LinkpointApp). The bridge's `paymentTarget`
        // stays the API for entries that live outside sheets
        // (People/profile when it lands).
        .sheet(item: $paymentTarget) { target in
            LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
        }
        .sheet(item: $inspectedObject) { object in
            ObjectInteractionSheetView(object: object)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Connected.textMode,
            showsDismissButton: false
        )
        .teleportProgressOverlay()
    }

    // MARK: - Settings

    /// The no-asset-fetch toggle. On: the session downloads no
    /// textures, meshes, materials, animations, sounds or gestures
    /// — the low-resource pitch. Off: the full client. The nearby
    /// list keeps flowing either way (D60.4); gesture play needs
    /// the fetch, so it fails while this is on — the gesture
    /// section says so rather than hiding it.
    private var settingsSection: some View {
        Section {
            AccessibleSwitchRow(
                title: L10n.Shell.TextMode.skipSceneAssetDownloads.localized(in: locale),
                isOn: Binding(
                    get: { socialChatStore.textModePreferences.noAssetFetch },
                    set: { newValue in
                        socialChatStore.updateTextModePreferences(
                            TextModePreferences(noAssetFetch: newValue)
                        )
                        status = newValue
                            ? "Text mode on: no textures, meshes, materials, animations, sounds or gestures will download. Nearby objects, chat and landmarks keep working."
                            : "Text mode off: scene assets download normally."
                    }
                ),
                summary: L10n.Shell.TextMode.takesEffectAtOnceNo.localized(in: locale),
                accessibilityHint: "When on, the viewer downloads no textures, meshes, materials, animations, sounds or gestures. Nearby objects and chat keep working."
            )
        } header: {
            Text(L10n.Shell.Connected.textMode.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.TextMode.radegastStyleTextClientEverything.key)
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Nearby objects

    private var objectsSection: some View {
        Section {
            if objects.isEmpty {
                Text(L10n.Shell.TextMode.noObjectsInTheRegion.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(objects) { object in
                AccessibleActionRow(customActions: objectCustomActions(for: object)) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(objectLabel(object))
                                .linkpointFont(.body)
                            Spacer()
                            if object.isAvatar {
                                Text(L10n.Shell.TextMode.avatar.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if object.isAnimeshRoot {
                                Text(L10n.Shell.TextMode.animesh.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(accessibilityLabel(object))

                        WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                            let label = objectLabel(object)

                            Button(L10n.Shell.TextMode.touch.key) {
                                touchObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .linkpointEntityActionLabel(
                                action: L10n.Shell.TextMode.touch.localized(in: locale),
                                entity: label,
                                fallbackEntity: "object"
                            )

                            Button(L10n.Shell.TextMode.grab.key) {
                                grabObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .linkpointEntityActionLabel(
                                action: L10n.Shell.TextMode.grab.localized(in: locale),
                                entity: label,
                                fallbackEntity: "object"
                            )

                            Button(L10n.Shell.TextMode.release.key) {
                                releaseObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .linkpointEntityActionLabel(
                                action: L10n.Shell.TextMode.release.localized(in: locale),
                                entity: label,
                                fallbackEntity: "object"
                            )

                            Button(selectedLocalId == object.localId ? "Selected ✓" : "Select") {
                                selectObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel(L10n.Shell.Ui.selectObjectForMoving.formatted(in: locale, ["v1": "\(object.localId)"]))

                            // Pay L$ (mirror cycle 77): opens the
                            // CONFIRMED payment sheet — never a direct
                            // pay verb on a tap. Shown only when the
                            // object's full id has arrived (a UUID
                            // string); without it there is no payment
                            // target to open, and none is invented.
                            // Avatars pay as residents, objects as
                            // in-world objects; the name is "" until
                            // the grid sends one — the sheet shows "—".
                            Button(L10n.Shell.Docked.inspect.key) {
                                inspectedObject = object
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel(L10n.Shell.Ui.inspectBuyOrViewContentsOf.formatted(in: locale, ["v1": "\(object.localId)"]))

                            if let fullId = object.fullId, let uuid = UUID(uuidString: fullId) {
                                Button(L10n.Shell.TextMode.pay.key) {
                                    payObject(object, uuid: uuid)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel(L10n.Shell.Ui.payLToObject.formatted(in: locale, ["v1": "\(object.localId)"]))
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
        } header: {
            Text(LocalizedStringKey("more_objects_label"))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.TextMode.objectsHaveNoNamesHere.key)
                .linkpointFont(.footnote)
        }
    }

    private func touchObject(_ object: TextModeObject) {
        commerceInventoryStore.touchObject(localId: object.localId)
        status = "Touched object \(object.localId)."
    }

    private func grabObject(_ object: TextModeObject) {
        commerceInventoryStore.grabObject(localId: object.localId)
        selectedLocalId = object.localId
        status = "Grabbed object \(object.localId). Release it below, or move it with the controls in the next section."
    }

    private func releaseObject(_ object: TextModeObject) {
        commerceInventoryStore.releaseGrab(localId: object.localId)
        if selectedLocalId == object.localId { selectedLocalId = nil }
        status = "Released object \(object.localId)."
    }

    private func selectObject(_ object: TextModeObject) {
        selectedLocalId = object.localId
        status = "Selected object \(object.localId) for moving."
    }

    private func payObject(_ object: TextModeObject, uuid: UUID) {
        paymentTarget = object.isAvatar
            ? .resident(id: uuid, name: "")
            // Mirror cycle 86 (PR #18): the
            // target goes through the
            // zero-UUID owner fallback — the
            // base SimObject carries no owner
            // id yet, so both ids are nil
            // today (BF-86-2); the rule is
            // vector-pinned in the factory.
            : PaymentTarget.objectTarget(
                id: uuid, name: "", localId: object.localId,
                knownOwnerId: nil, objectOwnerId: nil
            )
    }

    private func objectCustomActions(for object: TextModeObject) -> [AccessibleRowAction] {
        var actions: [AccessibleRowAction] = [
            AccessibleRowAction(name: "Touch") { touchObject(object) },
            AccessibleRowAction(name: "Grab") { grabObject(object) },
            AccessibleRowAction(name: "Release") { releaseObject(object) },
            AccessibleRowAction(name: "Select") { selectObject(object) },
        ]
        if let fullId = object.fullId, let uuid = UUID(uuidString: fullId) {
            actions.append(AccessibleRowAction(name: "Pay") { payObject(object, uuid: uuid) })
        }
        return actions
    }

    private func objectLabel(_ object: TextModeObject) -> String {
        if let fullId = object.fullId {
            return "Object \(object.localId) · \(String(fullId.prefix(8)))…"
        }
        return "Object \(object.localId)"
    }

    private func accessibilityLabel(_ object: TextModeObject) -> String {
        var parts = ["Object \(object.localId)"]
        if object.isAvatar { parts.append("avatar") }
        if object.isAnimeshRoot { parts.append("animesh root") }
        return parts.joined(separator: ", ")
    }

    /// The MARKERS section (U-79 §10, mirror cycle 44): the
    /// waypoint row + one row per marker with distance + bearing
    /// as numbers — the text-mode form of the minimap. No
    /// drawing, nothing invented as ASCII art. The rows reuse
    /// the nearby list's line format. The section appears only
    /// while connected; while disconnected it shows the honest
    /// `Not connected` line.
    private var markersSection: some View {
        Section {
            if let snapshot = teleportStore.minimapSnapshot {
                if let row = snapshot.waypointRowText(locale: locale) {
                    Text(row)
                        .linkpointFont(.body)
                        .accessibilityLabel(L10n.Shell.Ui.waypoint.formatted(in: locale, ["v1": "\(row)"]))
                } else {
                    Text(L10n.Shell.Minimap.noWaypointPromoteAPing.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshot.markers) { marker in
                    if let row = marker.textModeRow(locale: locale) {
                        Text(row)
                            .linkpointFont(.body)
                            .accessibilityLabel(row)
                    }
                }
            } else {
                Text(L10n.Shell.Minimap.notConnected.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Shell.Minimap.markers.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Move grabbed object

    /// The text-shell equivalent of dragging a grabbed object: the
    /// grab position as three region-space numbers. The sim caps
    /// the time since the last update at 100 ms; the bridge sends
    /// 50 ms per tap — one step per tap, never a flood.
    private var moveSection: some View {
        Section {
            if let selectedLocalId {
                Stepper(L10n.Shell.Ui.x.formatted(in: locale, ["v1": String(format: "%.2f", moveX)]), value: $moveX, in: -256 ... 256, step: 0.5)
                Stepper(L10n.Shell.Ui.y.formatted(in: locale, ["v1": String(format: "%.2f", moveY)]), value: $moveY, in: -256 ... 256, step: 0.5)
                Stepper(L10n.Shell.Ui.z.formatted(in: locale, ["v1": String(format: "%.2f", moveZ)]), value: $moveZ, in: 0 ... 4096, step: 0.5)
                Button(L10n.Shell.Ui.moveGrabbedObject.formatted(in: locale, ["v1": "\(selectedLocalId)"])) {
                    let moved = commerceInventoryStore.moveGrabbedObject(
                        localId: selectedLocalId,
                        offset: [0, 0, 0],
                        position: [Float(moveX), Float(moveY), Float(moveZ)],
                        timeSinceLastMs: 50
                    )
                    status = moved
                        ? "Moved object \(selectedLocalId) to (\(moveX), \(moveY), \(moveZ))."
                        : "Could not move object \(selectedLocalId) — it has no full id yet (wait for a full update) or it left the region."
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Ui.moveGrabbedObjectToThePosition.formatted(in: locale, ["v1": "\(selectedLocalId)"]))
            } else {
                Text(L10n.Shell.TextMode.selectAnObjectAboveAfter.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Shell.TextMode.moveGrabbedObject.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Landmarks

    private var landmarksSection: some View {
        Section {
            AccessibleLabeledTextField(
                L10n.Shell.TextMode.landmarkName.key,
                text: $landmarkName
            )
            .textInputAutocapitalization(.words)
            AccessibleLabeledTextField(
                L10n.Shell.TextMode.descriptionOptional.key,
                text: $landmarkDescription
            )
            Button(L10n.Shell.TextMode.createLandmarkHere.key) {
                let name = landmarkName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else {
                    status = "Give the landmark a name first."
                    return
                }
                let created = commerceInventoryStore.createLandmark(name: name, description: landmarkDescription)
                if created {
                    lifecycleStore.dismissViewerNotices(in: .textMode)
                    status = "Landmark “\(name)” requested — its id is assigned by the simulator and appears here after the next inventory fetch."
                    landmarkName = ""
                    landmarkDescription = ""
                } else {
                    status = ViewerNoticeKey.inventoryLandmarksUnknown.localizedMessage(locale: locale)
                }
            }
            .buttonStyle(.bordered)
            if landmarks.isEmpty {
                Text(L10n.Shell.TextMode.noLandmarksInTheLandmarks.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(landmarks) { landmark in
                HStack {
                    Text(landmark.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button(L10n.Screen.teleport.key) {
                        navigation.teleportToLandmark(id: landmark.id, name: landmark.name)
                        status = "Teleporting to “\(landmark.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel(L10n.Shell.Ui.teleportToLandmark.formatted(in: locale, ["v1": "\(landmark.name)"]))
                }
            }
        } header: {
            Text(L10n.Shell.TextMode.landmarks.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Gestures & animations

    private var gesturesSection: some View {
        Section {
            if socialChatStore.textModePreferences.noAssetFetch {
                Text(L10n.Shell.Gestures.gesturePlayNeedsTheAsset.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            if gestures.isEmpty {
                Text(L10n.Shell.Gestures.noGesturesInTheLoaded.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(gestures) { gesture in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(gesture.name)
                            .linkpointFont(.body)
                        if gesture.isActive {
                            AccessibleStatusBadge(
                                label: L10n.Shell.Common.active.localized(in: locale),
                                tone: .positive
                            )
                        }
                        Spacer(minLength: 8)
                    }
                    if !gesture.trigger.isEmpty || !gesture.replaceText.isEmpty {
                        HStack(spacing: 6) {
                            if !gesture.trigger.isEmpty {
                                Text(gesture.trigger)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !gesture.replaceText.isEmpty {
                                Text("→ \(gesture.replaceText)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Button(
                            gesture.isActive
                                ? L10n.Shell.Gestures.deactivate.key
                                : L10n.Shell.Gestures.activate.key
                        ) {
                            toggleGestureActive(gesture)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .disabled(gesture.itemId == nil || togglingGestureId == gesture.itemId)
                        .accessibilityLabel(
                            gesture.isActive
                                ? L10n.Shell.Gestures.deactivateGestureA11y.formatted(in: locale, ["v1": gesture.name])
                                : L10n.Shell.Gestures.activateGestureA11y.formatted(in: locale, ["v1": gesture.name])
                        )

                        Button(L10n.Shell.Common.play.key) {
                            let played = commerceInventoryStore.playGesture(itemId: gesture.id)
                            if played {
                                lifecycleStore.dismissViewerNotices(in: .textMode)
                                status = "Playing gesture “\(gesture.name)”."
                            } else {
                                status = ViewerNoticeKey.gestureFetchFailed.localizedMessage(locale: locale)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": "\(gesture.name)"]))
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L10n.Shell.Connected.gestures.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func toggleGestureActive(_ gesture: TextModeGesture) {
        guard let itemId = gesture.itemId else { return }
        let targetActive = !gesture.isActive
        togglingGestureId = itemId
        commerceInventoryStore.setGestureActive(itemId: itemId, active: targetActive) { error in
            togglingGestureId = nil
            if let error {
                status = error.localizedDescription
                return
            }
            if !targetActive {
                socialChatStore.upsertGestureTrigger(
                    itemId: itemId,
                    trigger: "",
                    replaceWith: "",
                    active: false
                )
            }
            status = targetActive
                ? "Activated gesture “\(gesture.name)”."
                : "Deactivated gesture “\(gesture.name)”."
            gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
        }
    }

    private var animationsSection: some View {
        Section {
            if animations.isEmpty {
                Text(L10n.Shell.TextMode.noAnimationsInTheLoaded.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(animations) { animation in
                HStack {
                    Text(animation.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button(L10n.Shell.Ui.start.key) {
                        commerceInventoryStore.startAnimation(id: animation.id)
                        status = "Started animation “\(animation.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel(L10n.Shell.Ui.startAnimation.formatted(in: locale, ["v1": "\(animation.name)"]))
                    Button(L10n.Shell.Common.stop.key) {
                        commerceInventoryStore.stopAnimation(id: animation.id)
                        status = "Stopped animation “\(animation.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel(L10n.Shell.Ui.stopAnimation.formatted(in: locale, ["v1": "\(animation.name)"]))
                }
            }
            Button(L10n.Shell.TextMode.stopAllAnimations.key, role: .destructive) {
                commerceInventoryStore.stopAllAnimations()
                status = "Stopped all animations."
            }
            .buttonStyle(.bordered)
        } header: {
            Text(L10n.Shell.TextMode.animations.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - World menu

    private var worldSection: some View {
        Section {
            HStack(spacing: 12) {
                Button(L10n.Shell.TextMode.sitOnGround.key) {
                    commerceInventoryStore.sitOnGround()
                    status = "Sitting on the ground."
                }
                .buttonStyle(.bordered)
                Button(L10n.Shell.TextMode.standUp.key) {
                    commerceInventoryStore.standUp()
                    status = "Standing up."
                }
                .buttonStyle(.bordered)
                Button(L10n.Teleport.teleportHome.key) {
                    navigation.teleportHome()
                    status = "Teleporting home."
                }
                .buttonStyle(.bordered)
            }
        } header: {
            Text(L10n.Shell.TextMode.world.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.TextMode.radegastSWorldMenuVerbs.key)
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Refresh

    private func refresh() {
        objects = commerceInventoryStore.nearbyObjects()
        landmarks = commerceInventoryStore.landmarks()
        if !socialChatStore.textModePreferences.noAssetFetch {
            commerceInventoryStore.refreshGestureTriggers()
        }
        gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
        animations = commerceInventoryStore.animations()
        if selectedLocalId != nil && !objects.contains(where: { $0.localId == selectedLocalId }) {
            selectedLocalId = nil
        }
    }
}
