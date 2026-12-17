// Linkpoint for iOS — RTL-aware directional SF Symbol helpers.
//
// Centralizes directional icons so navigation chevrons, sign-out/detach arrows,
// external-link arrows, incoming-call indicators, and terminal prefixes mirror
// cleanly when `\.layoutDirection` is `.rightToLeft` (such as Arabic).

import SwiftUI

/// Semantic directional SF Symbols that mirror cleanly in right-to-left layouts.
public enum DirectionalSymbol: String, CaseIterable, Equatable, Sendable {
    /// Forward navigation chevron (disclosure indicator, breadcrumb separator, terminal prefix).
    case chevronForward
    /// Backward navigation chevron (back / up-one-folder button).
    case chevronBackward
    /// Sign-out or detach exit arrow.
    case signOut
    /// External link open-in-browser arrow.
    case externalLink
    /// Incoming voice call indicator.
    case incomingCall

    /// SF Symbol name. Semantic `chevron.forward` / `chevron.backward` mirror
    /// automatically in SwiftUI; fixed directional symbols pair with
    /// `.flipsForRightToLeftLayoutDirection(true)`.
    public var systemName: String {
        switch self {
        case .chevronForward: return "chevron.forward"
        case .chevronBackward: return "chevron.backward"
        case .signOut: return "rectangle.portrait.and.arrow.right"
        case .externalLink: return "arrow.up.right.square"
        case .incomingCall: return "phone.arrow.down.left.fill"
        }
    }

    /// Whether SwiftUI requires `.flipsForRightToLeftLayoutDirection(true)`
    /// because the SF Symbol uses a fixed `.left` or `.right` orientation.
    public var requiresExplicitRTLFlip: Bool {
        switch self {
        case .chevronForward, .chevronBackward:
            return false
        case .signOut, .externalLink, .incomingCall:
            return true
        }
    }
}

/// A directional SF Symbol `Image` that mirrors cleanly in right-to-left layouts.
public struct DirectionalIcon: View {
    public let symbol: DirectionalSymbol

    public init(_ symbol: DirectionalSymbol) {
        self.symbol = symbol
    }

    public var body: some View {
        Image(systemName: symbol.systemName)
            .flipsForRightToLeftLayoutDirection(symbol.requiresExplicitRTLFlip)
    }
}
