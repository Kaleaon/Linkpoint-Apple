// Linkpoint for iOS — Gestures sheet (mirror cycle 151,
// Android b5d51ec9 "fix(ci): restore CI #65 — Gestures chip
// wiring, modifier-first lint, procedural pose factoring").
//
// Android added a GESTURES chip to the world HUD that opens the
// existing WorldGesturesSheet — the sheet and its test existed,
// but there was no UI entry point to reach them. The iOS
// translation, in iOS parameters, never a copy:
//
// - Android's world HUD chip → a "Gestures" button on
//   ConnectedView's primary-feature button list, beside "Text
//   mode" (where gestures currently live, buried in TextModeView's
//   Gestures section). iOS has no 3D world view yet and no HUD
//   chip strip to add a chip to; the button list IS the connected
//   view's tool surface until the Filament world view lands.
// - Android's WorldGesturesSheet → this sheet: the same gesture
//   list the text-mode view already shows (bridge.gestures(),
//   inventory asset type 21) with the same Play action
//   (bridge.playGesture(itemId:), core v2 GesturePlayer — the
//   shell never re-parses gesture assets), presented as a
//   single-window sheet over the connected view, like Camera /
//   Text mode / Bug reports. Touch-first rows, safe areas by
//   default (List inside NavigationStack), VoiceOver-labelled
//   Play buttons, no background execution.
// - The no-asset-fetch guard and the play-failure wording are
//   carried verbatim from TextModeView's gestures section, so
//   the two surfaces never disagree about why a gesture cannot
//   play.
//
// What this does NOT do (recorded, not faked): there is still no
// world-view HUD, no gesture trigger / chat-trigger playback,
// and no in-world gesture picker — those need the 3D world view.
// See docs/GESTURES-IOS.md for the full parity spec, including
// the procedural-pose factoring rule and the diagnostics-heading
// items from the same Android commit.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Shape and
// wiring were checked by careful review against SwiftUI
// documentation and the vectors in the Apple goal's hidden_files
// only.

import SwiftUI

/// The Gestures sheet: every gesture in the loaded inventory,
/// with a Play button each. The list refreshes on every open —
/// the inventory may have changed since the last open, and the
/// sheet never caches a stale list.
struct GesturesView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var gestures: [TextModeGesture] = []
    @State private var status: String?
    @State private var statusIsError = false

    var body: some View {
        List {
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
                HStack {
                    Text(gesture.name)
                    Spacer()
                    Button(L10n.Shell.Common.play.key) {
                        let played = commerceInventoryStore.playGesture(itemId: gesture.id)
                        statusIsError = !played
                        status = played
                            ? "Playing gesture “\(gesture.name)”."
                            : "Could not play “\(gesture.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": "\(gesture.name)"]))
                }
            }
            if let status {
                AccessibleStatusBanner(status, role: statusIsError ? .error : .status, font: .footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.refresh.key) { gestures = commerceInventoryStore.gestures() }
                    .accessibilityLabel(L10n.Shell.Ui.refreshGestures.key)
            }
        }
        .onAppear { gestures = commerceInventoryStore.gestures() }
        .linkpointSheetChrome(title: L10n.Shell.Connected.gestures)
    }
}
