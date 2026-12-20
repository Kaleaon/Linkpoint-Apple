import Foundation
#if canImport(SafariServices)
    import SafariServices
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif

/// Where a Shop Marketplace entry point is rendered. Each placement carries a
/// distinct accessibility identifier so UI tests and VoiceOver never see
/// duplicate control identifiers.
enum MarketplacePlacement: Equatable, Sendable {
    case inventoryReceivedHeader
    case inventoryReceivedEmptyState
    case balanceSheet
    case moreHub

    var accessibilityIdentifier: String {
        switch self {
        case .inventoryReceivedHeader:
            return "inventory_received_marketplace_button"
        case .inventoryReceivedEmptyState:
            return "inventory_received_empty_marketplace_button"
        case .balanceSheet:
            return "balance_dialog_marketplace_button"
        case .moreHub:
            return "more_item_marketplace"
        }
    }
}

/// A validated Shop Marketplace offer ready to render.
struct MarketplaceOffer: Equatable, Sendable {
    let url: URL
    let placement: MarketplacePlacement
    let label: String
    let symbolName: String
    let minTouchHeight: Double
    let accessibilityIdentifier: String
    let accessibilityHint: String
}

/// Single-flight presentation decision for tapping a Marketplace entry point.
enum MarketplaceLaunchDecision: Equatable, Sendable {
    case present(URL)
    case ignoreDuplicateTap
    case unavailable
}

/// Post-dismissal refresh plan after the resident closes the Marketplace Safari
/// sheet. Refreshes both L$ balance and the Received Items folder without
/// manual polling or auto-submitting any pending transaction.
struct MarketplaceReturnPlan: Equatable, Sendable {
    let refreshBalance: Bool
    let refreshReceivedItems: Bool
}

/// Identifiable URL wrapper for `.sheet(item:onDismiss:content:)`.
struct MarketplaceSheetURL: Identifiable, Equatable, Sendable {
    let url: URL

    var id: String { url.absoluteString }
}

/// Grid-scoped Marketplace URL resolution and Safari sheet policy.
///
/// Second Life grids (`agni` and `aditi`) resolve to
/// `https://marketplace.secondlife.com/`. Custom and OpenSim grids only expose
/// Marketplace entry points when explicitly configured with a valid HTTPS URL
/// and never fall back to `secondlife.com`.
enum MarketplacePolicy {
    static let label = "Shop Marketplace"
    static let symbolName = "bag"
    static let minTouchHeight: Double = 44
    static let accessibilityHint =
        "Opens the grid Marketplace in an in-app Safari sheet"
    static let secondLifeMarketplaceURLString =
        "https://marketplace.secondlife.com/"
    static let secondLifeGridKeys: Set<String> = ["agni", "aditi"]

    static let returnPlan = MarketplaceReturnPlan(
        refreshBalance: true,
        refreshReceivedItems: true
    )

    /// Validate a Marketplace URL using the same HTTPS-only, non-blank host,
    /// no-whitespace, no-userinfo rules as `BuyLindenShortfallPolicy.validatedURL(raw:)`.
    static func validatedURL(raw: String?) -> URL? {
        BuyLindenShortfallPolicy.validatedURL(raw: raw)
    }

    /// Resolve the active grid's validated Marketplace URL.
    ///
    /// - When `configuredRawURL` is provided (even if invalid), validates it
    ///   strictly and never falls back to `secondlife.com`.
    /// - When `configuredRawURL` is `nil`, resolves `agni` and `aditi` to
    ///   `https://marketplace.secondlife.com/` and returns `nil` for all
    ///   custom/OpenSim or unknown grids.
    static func resolvedMarketplaceURL(
        gridKey: String?,
        configuredRawURL: String? = nil
    ) -> URL? {
        if let configuredRawURL {
            return validatedURL(raw: configuredRawURL)
        }
        let normalizedKey = (gridKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard secondLifeGridKeys.contains(normalizedKey) else { return nil }
        return validatedURL(raw: secondLifeMarketplaceURLString)
    }

    /// Build a validated Marketplace offer from an already-resolved URL.
    static func offer(
        url: URL?,
        placement: MarketplacePlacement
    ) -> MarketplaceOffer? {
        guard let validated = validatedURL(raw: url?.absoluteString) else {
            return nil
        }
        return MarketplaceOffer(
            url: validated,
            placement: placement,
            label: label,
            symbolName: symbolName,
            minTouchHeight: minTouchHeight,
            accessibilityIdentifier: placement.accessibilityIdentifier,
            accessibilityHint: accessibilityHint
        )
    }

    /// Build a validated Marketplace offer directly from grid key and optional
    /// configured custom-grid URL.
    static func offer(
        gridKey: String?,
        configuredRawURL: String? = nil,
        placement: MarketplacePlacement
    ) -> MarketplaceOffer? {
        offer(
            url: resolvedMarketplaceURL(
                gridKey: gridKey,
                configuredRawURL: configuredRawURL
            ),
            placement: placement
        )
    }

    /// Single-flight launch decision while a Marketplace sheet is already open.
    static func launchDecision(
        offer: MarketplaceOffer?,
        sheetPresented: Bool
    ) -> MarketplaceLaunchDecision {
        launchDecision(
            url: offer?.url,
            sheetPresented: sheetPresented
        )
    }

    /// Single-flight launch decision for a Marketplace URL while a sheet is open.
    static func launchDecision(
        url: URL?,
        sheetPresented: Bool
    ) -> MarketplaceLaunchDecision {
        guard let validated = validatedURL(raw: url?.absoluteString) else {
            return .unavailable
        }
        if sheetPresented {
            return .ignoreDuplicateTap
        }
        return .present(validated)
    }
}

#if canImport(SwiftUI)
    /// Shared Shop Marketplace button rendered from a validated `MarketplaceOffer`
    /// with 44pt minimum touch height and clear VoiceOver metadata.
    struct MarketplaceShopButton: View {
        let offer: MarketplaceOffer
        let isProminent: Bool
        let isDisabled: Bool
        let onTap: () -> Void

        init(
            offer: MarketplaceOffer,
            isProminent: Bool = false,
            isDisabled: Bool = false,
            onTap: @escaping () -> Void
        ) {
            self.offer = offer
            self.isProminent = isProminent
            self.isDisabled = isDisabled
            self.onTap = onTap
        }

        var body: some View {
            if isProminent {
                buttonContent
                    .buttonStyle(.borderedProminent)
            } else {
                buttonContent
                    .buttonStyle(.bordered)
            }
        }

        private var buttonContent: some View {
            Button(action: onTap) {
                Label(offer.label, systemImage: offer.symbolName)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CGFloat(offer.minTouchHeight)
                    )
            }
            .disabled(isDisabled)
            .accessibilityLabel(offer.label)
            .accessibilityHint(offer.accessibilityHint)
            .accessibilityIdentifier(offer.accessibilityIdentifier)
        }
    }

    /// Cross-platform Marketplace Safari sheet host. Uses in-app
    /// `SFSafariViewController` on iOS/UIKit platforms and falls back to
    /// external browser handoff on non-UIKit platforms.
    struct MarketplaceSafariSheetContainer: View {
        let url: URL
        @Environment(\.dismiss) private var dismiss
        @Environment(\.openURL) private var openURL

        var body: some View {
            #if canImport(SafariServices) && canImport(UIKit)
                MarketplaceSafariSheetView(url: url)
                    .ignoresSafeArea()
            #else
                VStack(spacing: 16) {
                    Text(MarketplacePolicy.label)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h1)
                    Text(url.absoluteString)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Button(MarketplacePolicy.label) {
                        openURL(url)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: CGFloat(MarketplacePolicy.minTouchHeight))
                    Button(L10n.Common.close.key) {
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: CGFloat(MarketplacePolicy.minTouchHeight))
                }
                .padding()
            #endif
        }
    }
#endif

#if canImport(SafariServices) && canImport(UIKit)
    /// In-app `SFSafariViewController` wrapper matching `ParcelInfoView`'s
    /// `SafariMediaSheetView` pattern.
    struct MarketplaceSafariSheetView: UIViewControllerRepresentable {
        let url: URL

        func makeUIViewController(context _: Context) -> SFSafariViewController {
            let config = SFSafariViewController.Configuration()
            config.entersReaderIfAvailable = false
            let controller = SFSafariViewController(url: url, configuration: config)
            controller.dismissButtonStyle = .close
            return controller
        }

        func updateUIViewController(_: SFSafariViewController, context _: Context) {}
    }
#endif
