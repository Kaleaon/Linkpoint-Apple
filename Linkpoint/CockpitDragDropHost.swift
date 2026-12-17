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
        extension View {
            /// Inventory row drag source. Inert unless the
            /// caller gate (split width, single-select,
            /// idle) and the payload both allow the drag.
            @ViewBuilder
            func cockpitInventoryDragSource(
                payload: CockpitDragDropPolicy.Payload,
                enabled: Bool
            ) -> some View {
                if enabled, payload.isValid {
                    draggable(payload) {
                        Text(payload.name)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(
                                    cornerRadius: 10,
                                    style: .continuous
                                )
                                .fill(.regularMaterial)
                            )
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
        }

        /// Apple Pencil hover reticle over the world
        /// viewport (G-702-1). `onContinuousHover`
        /// (iOS 16+) reports Pencil/trackpad hover
        /// location without intercepting touch; the
        /// cycle-702 policy throttles re-targeting to
        /// <= 30 Hz past 3 pt of movement, and
        /// VoiceOver exploration suppresses the
        /// reticle entirely. Squeeze / double-tap
        /// primary action stays queued: it needs the
        /// context-menu host, not invented here.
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
