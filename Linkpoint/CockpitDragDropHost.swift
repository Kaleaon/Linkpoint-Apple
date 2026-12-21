// Cockpit drag-and-drop host, iOS (mirror cycle 703).
//
// G-702-1 first host slice: inventory rows become SwiftUI
// drag sources in the wide split cockpit, carrying the
// typed cycle-702 payload. Drop destinations for the
// world viewport and chat reuse the same modifier here;
// their verb hosts (rez / wear / share) stay queued, so
// no drop silently invents an action.
//
// iOS parameters: touch drag with a name preview, regular
// width only through the caller's gate, VoiceOver keeps
// the row's tap and custom actions (drag is an addition,
// never the only route). The payload type is exported
// under the app's own UTType so item identity never
// leaves as plain text or generic data.

#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
    import CoreTransferable
    import SwiftUI
    import UniformTypeIdentifiers

    #if os(iOS)
        import UIKit
    #endif

    extension UTType {
        static let linkpointInventoryItem = UTType(
            exportedAs: "app.linkpoint.inventory-item"
        )
    }

    extension CockpitDragDropPolicy.Payload: Transferable {
        static var transferRepresentation: some TransferRepresentation {
            CodableRepresentation(contentType: .linkpointInventoryItem)
        }
    }

    #if os(iOS)
        private struct CockpitInventoryDragPreview: View {
            let name: String
            @Environment(\.linkpointTheme) private var theme
            @Environment(\.linkpointReduceTransparency) private var reduceTransparency

            var body: some View {
                Text(name)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                        .fill(
                            theme.translucentSurfaceStyle(
                                .regularMaterial,
                                reduceTransparency: reduceTransparency
                            )
                        )
                    )
            }
        }

        extension View {
            /// Inventory row drag source. Inert unless the
            /// caller gate (split width, single-select,
            /// idle) and the payload both allow the drag.
            @ViewBuilder
            func cockpitInventoryDragSourceHost(
                payload: CockpitDragDropPolicy.Payload,
                enabled: Bool
            ) -> some View {
                if enabled, payload.isValid {
                    draggable(payload) {
                        CockpitInventoryDragPreview(name: payload.name)
                    }
                } else {
                    self
                }
            }

            /// World/chat drop destination over the same
            /// typed payload. Invalid payloads are dropped
            /// before the caller's routing policy runs.
            /// Targeted drop-zone highlight (cycle 704):
            /// accent stroke inside the safe area, never
            /// intercepting touch or VoiceOver. Shared by
            /// the chat host now and the world host next.
            func cockpitDropZoneOverlay(
                isTargeted: Bool
            ) -> some View {
                overlay {
                    if isTargeted {
                        RoundedRectangle(
                            cornerRadius: 12,
                            style: .continuous
                        )
                        .strokeBorder(
                            Color.accentColor,
                            lineWidth: 3
                        )
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }

            func cockpitInventoryDropDestination(
                isTargeted: Binding<Bool>,
                onDrop: @escaping (
                    [CockpitDragDropPolicy.Payload]
                ) -> Bool
            ) -> some View {
                dropDestination(
                    for: CockpitDragDropPolicy.Payload.self
                ) { items, _ in
                    onDrop(items.filter(\.isValid))
                } isTargeted: { targeted in
                    isTargeted.wrappedValue = targeted
                }
            }

            /// Pencil hover reticle host (session 1441,
            /// G-702-1): iOS-only modifier behind the
            /// unconditional `cockpitPencilHoverHost()`.
            func cockpitPencilHoverReticleHost() -> some View {
                modifier(CockpitPencilHoverReticle())
            }

            /// Pencil squeeze host (session 1443,
            /// G-702-1): iOS 17.5+ squeeze behind the
            /// unconditional `cockpitPencilPrimaryHost()`;
            /// inert below 17.5, where the API is absent.
            @ViewBuilder
            func cockpitPencilSqueezeHost(
                onPrimaryAction: @escaping () -> Void
            ) -> some View {
                if #available(iOS 17.5, *) {
                    modifier(
                        CockpitPencilSqueezeHost(
                            onPrimaryAction: onPrimaryAction
                        )
                    )
                } else {
                    self
                }
            }

            /// Pencil double-tap host (cycle 707,
            /// G-702-1): iOS-only modifier behind the
            /// unconditional `cockpitPencilPrimaryHost()`.
            func cockpitPencilDoubleTapHost(
                onPrimaryAction: @escaping () -> Void
            ) -> some View {
                modifier(
                    CockpitPencilDoubleTapHost(
                        onPrimaryAction: onPrimaryAction
                    )
                )
            }
        }

        /// Apple Pencil hover reticle over the world
        /// viewport (G-702-1). `onContinuousHover`
        /// (iOS 16+) reports Pencil/trackpad hover
        /// location without intercepting touch; the
        /// cycle-702 policy throttles re-targeting to
        /// <= 30 Hz past 3 pt of movement, and
        /// VoiceOver exploration suppresses the
        /// reticle entirely. The squeeze and
        /// double-tap primary actions live in
        /// `CockpitPencilSqueezeHost` and
        /// `CockpitPencilDoubleTapHost` below.
        struct CockpitPencilHoverReticle: ViewModifier {
            @Environment(\.accessibilityVoiceOverEnabled)
            private var voiceOverEnabled
            @State private var hoverPoint: CGPoint?
            @State private var lastRetargetAt: Date?

            func body(content: Content) -> some View {
                content
                    .overlay {
                        if let hoverPoint {
                            reticle.position(hoverPoint)
                        }
                    }
                    .onContinuousHover { phase in
                        handle(phase)
                    }
            }

            private var reticle: some View {
                ZStack {
                    Circle()
                        .strokeBorder(
                            Color.accentColor,
                            lineWidth: 2
                        )
                        .frame(width: 28, height: 28)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 4, height: 4)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            private func handle(_ phase: HoverPhase) {
                switch phase {
                case .active(let location):
                    let now = Date()
                    let elapsedMs = lastRetargetAt.map {
                        now.timeIntervalSince($0) * 1000
                    } ?? .infinity
                    let delta = hoverPoint.map {
                        hypot(
                            location.x - $0.x,
                            location.y - $0.y
                        )
                    } ?? 0
                    let retarget =
                        CockpitDragDropPolicy.shouldRetargetHover(
                            voiceOverExploring: voiceOverEnabled,
                            elapsedMs: elapsedMs,
                            deltaPoints: delta,
                            hasTarget: hoverPoint != nil
                        )
                    guard retarget else {
                        if voiceOverEnabled {
                            hoverPoint = nil
                            lastRetargetAt = nil
                        }
                        return
                    }
                    hoverPoint = location
                    lastRetargetAt = now
                case .ended:
                    hoverPoint = nil
                    lastRetargetAt = nil
                }
            }
        }

        /// Apple Pencil squeeze primary action
        /// (session 1443, G-702-1). Squeeze is the
        /// primary-button analogue: it opens the
        /// caller's contextual surface on its rising
        /// edge only, per the cycle-702 policy, and
        /// only when the user's system squeeze
        /// preference is the contextual palette — any
        /// other preference (eraser, shortcut, ignore)
        /// is the user's, never overridden here.
        @available(iOS 17.5, *)
        struct CockpitPencilSqueezeHost: ViewModifier {
            let onPrimaryAction: () -> Void

            @Environment(\.preferredPencilSqueezeAction)
            private var preferredAction
            @State private var wasPressed = false

            func body(content: Content) -> some View {
                content.onPencilSqueeze { phase in
                    handle(phase)
                }
            }

            private func handle(
                _ phase: PencilSqueezeGesturePhase
            ) {
                guard preferredAction == .showContextualPalette else {
                    wasPressed = false
                    return
                }
                // SwiftUI's squeeze phase is discrete:
                // `.ended` is the only phase it reports
                // (no began/cancelled), so the ended
                // event is the rising edge.
                if case .ended = phase {
                    let opens = CockpitDragDropPolicy
                        .primaryActionOpensContextMenu(
                            wasPressed: wasPressed,
                            isPressed: true
                        )
                    wasPressed = false
                    if opens {
                        onPrimaryAction()
                    }
                }
            }
        }

        /// Apple Pencil double-tap primary action
        /// (cycle 707, G-702-1), the Pencil 2 / Pro
        /// analogue of the squeeze host above for
        /// hardware without squeeze. SwiftUI has no
        /// double-tap modifier, so a UIKit
        /// `UIPencilInteraction` rides in the
        /// background, hit-testing off: touch, drag,
        /// and VoiceOver routes are untouched, and
        /// if the interaction is not delivered the
        /// host is simply inert. It fires only when
        /// the user's system double-tap preference
        /// is the contextual palette (iOS 17.5+;
        /// earlier preferences have no contextual
        /// case, so they are never overridden) and
        /// only through the cycle-702 rising-edge
        /// policy: a double-tap is discrete, so
        /// each tap is its own rising edge.
        struct CockpitPencilDoubleTapHost: ViewModifier {
            let onPrimaryAction: () -> Void

            func body(content: Content) -> some View {
                content.background {
                    CockpitPencilDoubleTapView(
                        onPrimaryAction: onPrimaryAction
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }

        struct CockpitPencilDoubleTapView: UIViewRepresentable {
            let onPrimaryAction: () -> Void

            func makeCoordinator() -> Coordinator {
                Coordinator(onPrimaryAction: onPrimaryAction)
            }

            func makeUIView(context: Context) -> UIView {
                let view = UIView()
                view.backgroundColor = .clear
                view.isUserInteractionEnabled = false
                let interaction = UIPencilInteraction()
                interaction.delegate = context.coordinator
                view.addInteraction(interaction)
                return view
            }

            func updateUIView(
                _ uiView: UIView,
                context: Context
            ) {
                context.coordinator.onPrimaryAction =
                    onPrimaryAction
            }

            final class Coordinator: NSObject,
                UIPencilInteractionDelegate {
                var onPrimaryAction: () -> Void

                init(onPrimaryAction: @escaping () -> Void) {
                    self.onPrimaryAction = onPrimaryAction
                }

                func pencilInteractionDidTap(
                    _ interaction: UIPencilInteraction
                ) {
                    handleTap()
                }

                @available(iOS 17.5, *)
                func pencilInteraction(
                    _ interaction: UIPencilInteraction,
                    didReceiveTap tap: UIPencilInteraction.Tap
                ) {
                    handleTap()
                }

                private func handleTap() {
                    guard #available(iOS 17.5, *) else {
                        return
                    }
                    guard UIPencilInteraction
                        .preferredTapAction
                        == .showContextualPalette
                    else {
                        return
                    }
                    let opens = CockpitDragDropPolicy
                        .primaryActionOpensContextMenu(
                            wasPressed: false,
                            isPressed: true
                        )
                    if opens {
                        onPrimaryAction()
                    }
                }
            }
        }
    #endif

    extension View {
        /// Pencil hover host (session 1441): the
        /// iOS reticle behind one unconditional
        /// modifier, inert off iOS, same rule as
        /// the world drop host below — no `#if`
        /// inside a caller's modifier chain.
        func cockpitPencilHoverHost() -> some View {
            #if os(iOS)
                cockpitPencilHoverReticleHost()
            #else
                self
            #endif
        }

        /// Pencil primary-action host (session 1443,
        /// double-tap cycle 707): the iOS squeeze and
        /// double-tap hosts behind one unconditional
        /// modifier, inert off iOS, same rule as the
        /// hover and world drop hosts — no `#if`
        /// inside a caller's modifier chain.
        func cockpitPencilPrimaryHost(
            onPrimaryAction: @escaping () -> Void
        ) -> some View {
            #if os(iOS)
                cockpitPencilSqueezeHost(
                    onPrimaryAction: onPrimaryAction
                )
                .cockpitPencilDoubleTapHost(
                    onPrimaryAction: onPrimaryAction
                )
            #else
                self
            #endif
        }

        /// Inventory drag source (session 1609): the iOS
        /// row drag behind one unconditional modifier,
        /// inert off iOS, same rule as the hover and
        /// world drop hosts — InventoryView calls it
        /// unconditionally, and macOS failed to compile
        /// while only the iOS implementation existed.
        @ViewBuilder
        func cockpitInventoryDragSource(
            payload: CockpitDragDropPolicy.Payload,
            enabled: Bool
        ) -> some View {
            #if os(iOS)
                cockpitInventoryDragSourceHost(
                    payload: payload,
                    enabled: enabled
                )
            #else
                self
            #endif
        }

        /// World drop host (session 1440): the iOS
        /// drop destination plus targeted overlay
        /// behind one unconditional modifier, inert
        /// off iOS. Callers must not put `#if` inside
        /// a modifier chain: SwiftFormat's indent rule
        /// then cascades over every following line
        /// (cycle 705, WorldViewportHostView
        /// 552-680). The platform branch lives here,
        /// inside a function body, instead.
        func cockpitWorldDropHost(
            isTargeted: Binding<Bool>,
            onDrop: @escaping (
                [CockpitDragDropPolicy.Payload]
            ) -> Bool
        ) -> some View {
            #if os(iOS)
                cockpitInventoryDropDestination(
                    isTargeted: isTargeted,
                    onDrop: onDrop
                )
                .cockpitDropZoneOverlay(
                    isTargeted: isTargeted.wrappedValue
                )
            #else
                self
            #endif
        }
    }
#endif
