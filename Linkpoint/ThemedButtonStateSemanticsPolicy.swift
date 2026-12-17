// Linkpoint for iOS — themed button state semantics policy.
//
// Mirror cycle 690: Android PR #1263 (9533af2b + 46311940, in
// 9d5c8129..123faef7) gave ThemedButton/ThemedIconButton/
// ThemedDropdownMenuItem optional checked/selected/
// stateDescription/role semantics (WCAG 2.2 SC 4.1.2), rejecting
// checked+selected together, with an active-container treatment
// for icon toggles so state never relies on tint alone
// (SC 1.4.1). iOS has AccessibleControls rows but no unified
// optional state-semantics builder for themed buttons, icon
// toggles, and menu items; this is that builder, translated to
// iOS parameters — VoiceOver traits/value, 44pt minimum target
// (Android 48dp), touch single-window shell. Pure policy first;
// the SwiftUI modifier below is the binding, call-site adoption
// is G-690-1.

import Foundation

/// Assistive role a themed button can claim. SwiftUI has no
/// radio trait; a radio button renders as button + selected
/// trait, matching AccessibleRadioRow.
enum ThemedButtonSemanticsRole: Equatable {
    case button
    case radioButton
}

/// Optional state semantics for one themed button. Build via
/// `make`: all-nil state builds nothing (the control keeps its
/// plain button semantics, Android's null), and checked +
/// selected together is rejected (Android's require) because a
/// control is a toggle or a selection, never both.
struct ThemedButtonStateSemantics: Equatable {
    let checked: Bool?
    let selected: Bool?
    let stateDescription: String?
    let role: ThemedButtonSemanticsRole?

    static func isConflicting(checked: Bool?, selected: Bool?) -> Bool {
        checked != nil && selected != nil
    }

    static func make(
        checked: Bool? = nil,
        selected: Bool? = nil,
        stateDescription: String? = nil,
        role: ThemedButtonSemanticsRole? = nil
    ) -> ThemedButtonStateSemantics? {
        if isConflicting(checked: checked, selected: selected) {
            return nil
        }
        if checked == nil, selected == nil, stateDescription == nil, role == nil {
            return nil
        }
        return ThemedButtonStateSemantics(
            checked: checked,
            selected: selected,
            stateDescription: stateDescription,
            role: role
        )
    }

    /// Menu items offer selection/state only, never toggle
    /// (Android ThemedDropdownMenuItem).
    static func menuItem(
        selected: Bool? = nil,
        stateDescription: String? = nil
    ) -> ThemedButtonStateSemantics? {
        make(selected: selected, stateDescription: stateDescription)
    }

    /// A checked control is a toggle (VoiceOver .isToggle).
    var isToggle: Bool {
        checked != nil
    }

    /// Only a true selection adds the selected trait; an
    /// unselected radio/menu item must not claim it.
    var addsSelectedTrait: Bool {
        selected == true
    }

    /// VoiceOver value: an explicit state description wins
    /// (disclosure/filter state); otherwise a toggle reports
    /// on/off, following AccessibleCheckboxRow. Selection alone
    /// carries no value — the trait says it.
    var accessibilityValue: String? {
        if let stateDescription {
            return stateDescription
        }
        if let checked {
            return checked ? "On" : "Off"
        }
        return nil
    }
}

/// Active-container treatment for a themed icon toggle: tonal
/// fill + outline so active state is not tint alone. Active
/// defaults to checked, an explicit override wins either way
/// (non-boolean filter triggers), and the outline dims to
/// 0.38 opacity while disabled (Android 46311940).
struct ThemedIconButtonActiveContainer: Equatable {
    let isActive: Bool
    let borderOpacity: Double
    /// iOS minimum touch target, points.
    let minimumTarget: Double

    /// Tonal fill strength while active; inactive is clear so
    /// the container never paints over a plain icon button.
    var fillOpacity: Double {
        isActive ? 0.14 : 0
    }

    static func make(
        checked: Bool? = nil,
        activeContainer: Bool? = nil,
        enabled: Bool = true
    ) -> ThemedIconButtonActiveContainer {
        let active = activeContainer ?? (checked == true)
        return ThemedIconButtonActiveContainer(
            isActive: active,
            borderOpacity: active ? (enabled ? 1.0 : 0.38) : 0,
            minimumTarget: 44
        )
    }
}

#if canImport(SwiftUI)
    import SwiftUI

    extension View {
        /// Applies themed-button state semantics when present;
        /// nil leaves the control's plain semantics untouched.
        @ViewBuilder
        func themedButtonStateSemantics(_ semantics: ThemedButtonStateSemantics?) -> some View {
            if let semantics {
                accessibilityAddTraits(semantics.voiceOverTraits)
                    .modifier(ThemedButtonStateValueModifier(value: semantics.accessibilityValue))
            } else {
                self
            }
        }
    }

    extension ThemedButtonStateSemantics {
        var voiceOverTraits: AccessibilityTraits {
            var traits: AccessibilityTraits = [.isButton]
            if isToggle {
                traits.insert(.isToggle)
            }
            if addsSelectedTrait {
                traits.insert(.isSelected)
            }
            return traits
        }
    }

    extension View {
        /// Renders the active-container treatment: tonal fill +
        /// outline at the policy opacities and the 44pt minimum
        /// target, so icon-toggle state is never tint alone
        /// (G-690-1; Android ThemedIconButton 46311940).
        func themedIconButtonActiveContainer(
            _ container: ThemedIconButtonActiveContainer,
            tint: Color,
            cornerRadius: CGFloat = 12
        ) -> some View {
            modifier(
                ThemedIconButtonActiveContainerModifier(
                    container: container,
                    tint: tint,
                    cornerRadius: cornerRadius
                )
            )
        }
    }

    private struct ThemedIconButtonActiveContainerModifier: ViewModifier {
        let container: ThemedIconButtonActiveContainer
        let tint: Color
        let cornerRadius: CGFloat

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(
                cornerRadius: cornerRadius,
                style: .continuous
            )
            content
                .frame(
                    minWidth: container.minimumTarget,
                    minHeight: container.minimumTarget
                )
                .background(tint.opacity(container.fillOpacity), in: shape)
                .overlay {
                    shape.strokeBorder(
                        tint.opacity(container.borderOpacity),
                        lineWidth: 1
                    )
                }
        }
    }

    private struct ThemedButtonStateValueModifier: ViewModifier {
        let value: String?

        @ViewBuilder
        func body(content: Content) -> some View {
            if let value {
                content.accessibilityValue(value)
            } else {
                content
            }
        }
    }
#endif
