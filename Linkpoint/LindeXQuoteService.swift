import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif

/// Parsed LindeX currency quote returned by Second Life's XML-RPC
/// `getCurrencyQuote` endpoint (`llcurrencyuimanager.cpp`).
struct LindeXCurrencyQuote: Equatable, Sendable {
    /// Requested or quoted Linden dollar amount.
    let lindenAmount: Int
    /// Estimated USD cost in integer cents (`estimatedCost` from XML-RPC).
    let estimatedCostCents: Int
    /// Optional localized cost string (`estimatedLocalCost`) when returned.
    let estimatedLocalCost: String?

    /// Display-ready USD string (e.g. `"$4.10"`). Prefers `estimatedLocalCost`
    /// when provided and non-empty; otherwise formats `estimatedCostCents`.
    var formattedUSD: String {
        if let local = estimatedLocalCost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !local.isEmpty {
            return local
        }
        return Self.formatCentsUSD(estimatedCostCents)
    }

    static func formatCentsUSD(_ cents: Int) -> String {
        let clamped = max(0, cents)
        let dollars = clamped / 100
        let remainder = clamped % 100
        let remainderText = remainder < 10 ? "0\(remainder)" : "\(remainder)"
        return "$\(dollars).\(remainderText)"
    }
}

/// UI state for an inline LindeX quote preview.
enum LindeXQuoteState: Equatable, Sendable {
    case idle
    case loading(lindenAmount: Int)
    case quoted(LindeXCurrencyQuote)
    case unavailable(reason: String)

    /// Inline caption shown next to `BuyLindenShortfallButton`.
    var inlineSummaryText: String? {
        switch self {
        case .idle:
            return nil
        case .loading(let amount):
            return "Estimating USD cost for L$ \(amount)…"
        case .quoted(let quote):
            return "Est. \(quote.formattedUSD) USD for L$ \(quote.lindenAmount) on LindeX"
        case .unavailable:
            return "LindeX USD estimate unavailable — you can still Buy L$ in Safari."
        }
    }
}

/// XML-RPC builder and safe SAX parser for Second Life's `getCurrencyQuote`
/// endpoint (`indra/newview/llcurrencyuimanager.cpp:L148-L216`).
enum LindeXQuoteXMLRPC {
    static let methodName = "getCurrencyQuote"
    static let maxResponseBytes = 64 * 1024

    static func buildRequestBody(
        agentId: UUID,
        sessionId: UUID,
        currencyBuy: Int
    ) -> Data {
        let clampedAmount = max(0, currencyBuy)
        let agent = xmlEscape(agentId.uuidString.lowercased())
        let session = xmlEscape(sessionId.uuidString.lowercased())
        let xml = """
        <?xml version="1.0"?>
        <methodCall>
          <methodName>\(methodName)</methodName>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>agentId</name><value><string>\(agent)</string></value></member>
                  <member><name>secureSessionId</name><value><string>\(session)</string></value></member>
                  <member><name>currencyBuy</name><value><int>\(clampedAmount)</int></value></member>
                  <member><name>estimatedCost</name><value><int>0</int></value></member>
                </struct>
              </value>
            </param>
          </params>
        </methodCall>
        """
        return Data(xml.utf8)
    }

    static func parseResponse(
        data: Data,
        requestedAmount: Int
    ) -> LindeXQuoteState {
        guard !data.isEmpty, data.count <= maxResponseBytes else {
            return .unavailable(reason: "Empty or oversized LindeX quote response.")
        }
        let delegate = XMLRPCQuoteParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.abortedForSecurity else {
            return .unavailable(reason: "Unable to parse LindeX quote response.")
        }
        if let fault = delegate.faultString, !fault.isEmpty {
            return .unavailable(reason: fault)
        }
        if let success = delegate.successFlag, !success {
            let reason = delegate.errorMessage ?? "LindeX quote request was declined."
            return .unavailable(reason: reason)
        }
        guard let estimatedCost = delegate.estimatedCostCents, estimatedCost >= 0 else {
            let reason = delegate.errorMessage ?? "LindeX quote did not include an estimated cost."
            return .unavailable(reason: reason)
        }
        let quotedAmount = (delegate.quotedCurrencyBuy ?? requestedAmount) > 0
            ? (delegate.quotedCurrencyBuy ?? requestedAmount)
            : requestedAmount
        return .quoted(
            LindeXCurrencyQuote(
                lindenAmount: quotedAmount,
                estimatedCostCents: estimatedCost,
                estimatedLocalCost: delegate.estimatedLocalCost
            )
        )
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private final class XMLRPCQuoteParserDelegate: NSObject, XMLParserDelegate {
    private var elementStack: [String] = []
    private var memberNameStack: [String] = []
    private var currentMemberName: String?
    private var currentText = ""
    private var insideFault = false

    private(set) var abortedForSecurity = false
    private(set) var successFlag: Bool?
    private(set) var estimatedCostCents: Int?
    private(set) var estimatedLocalCost: String?
    private(set) var quotedCurrencyBuy: Int?
    private(set) var errorMessage: String?
    private(set) var faultString: String?

    func parser(
        _ parser: XMLParser,
        foundElementDeclarationWithName _: String,
        model _: String
    ) {
        abortedForSecurity = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundInternalEntityDeclarationWithName _: String,
        value _: String?
    ) {
        abortedForSecurity = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundExternalEntityDeclarationWithName _: String,
        publicID _: String?,
        systemID _: String?
    ) {
        abortedForSecurity = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundNotationDeclarationWithName _: String,
        publicID _: String?,
        systemID _: String?
    ) {
        abortedForSecurity = true
        parser.abortParsing()
    }

    func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes _: [String: String] = [:]
    ) {
        elementStack.append(elementName)
        currentText = ""
        if elementName == "fault" {
            insideFault = true
        } else if elementName == "member" {
            memberNameStack.append("")
        }
    }

    func parser(_: XMLParser, foundCharacters string: String) {
        currentText.append(string)
    }

    func parser(
        _: XMLParser,
        didEndElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "name", !memberNameStack.isEmpty {
            memberNameStack[memberNameStack.count - 1] = trimmed
            currentMemberName = trimmed
        } else if ["int", "i4", "string", "boolean", "double"].contains(elementName),
                  let key = memberNameStack.last, !key.isEmpty {
            recordValue(trimmed, forKey: key)
        } else if elementName == "value",
                  !trimmed.isEmpty,
                  let key = memberNameStack.last, !key.isEmpty {
            // Bare `<value>text</value>` without explicit type tag.
            recordValue(trimmed, forKey: key)
        } else if elementName == "member", !memberNameStack.isEmpty {
            memberNameStack.removeLast()
            currentMemberName = memberNameStack.last
        } else if elementName == "fault" {
            insideFault = false
        }

        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
        currentText = ""
    }

    private func recordValue(_ value: String, forKey key: String) {
        if insideFault {
            if key == "faultString", !value.isEmpty {
                faultString = value
            }
            return
        }
        switch key {
        case "success":
            if value == "1" || value.lowercased() == "true" {
                successFlag = true
            } else if value == "0" || value.lowercased() == "false" {
                successFlag = false
            }
        case "estimatedCost":
            if let cents = Int(value) {
                estimatedCostCents = cents
            } else if let doubleVal = Double(value) {
                estimatedCostCents = Int(doubleVal.rounded())
            }
        case "estimatedLocalCost":
            if !value.isEmpty {
                estimatedLocalCost = value
            }
        case "currencyBuy":
            if let amount = Int(value) {
                quotedCurrencyBuy = amount
            }
        case "errorMessage", "errorDescription":
            if !value.isEmpty {
                errorMessage = value
            }
        default:
            break
        }
    }
}

/// Async LindeX currency quote client for Second Life (`agni` / `aditi`)
/// sessions with brief per-amount caching and non-blocking offline degradation.
///
/// Never initiates currency purchases; used strictly for read-only USD cost
/// previews before the resident taps Buy L$ to open external Safari via `openURL`.
actor LindeXQuoteService {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    typealias Clock = @Sendable () -> Date

    static let defaultCacheTTL: TimeInterval = 60
    static let requestTimeoutSeconds: TimeInterval = 10
    /// Transport cap mirrors the parser cap: an oversized quote
    /// reply is cancelled while streaming, not buffered whole
    /// and rejected only after download (mirror cycle 967).
    static let maxTransportResponseBytes =
        LindeXQuoteXMLRPC.maxResponseBytes
    /// Reference L$ amount displayed on `BalanceAndPaymentsView` when there is
    /// no active shortfall target.
    static let referenceQuoteAmount = 1_000

    static let agniEndpointURLString = "https://secondlife.com/xmlrpc/currency.php"
    static let aditiEndpointURLString = "https://aditi.secondlife.com/xmlrpc/currency.php"

    private struct CacheKey: Hashable {
        let gridKey: String
        let amount: Int
    }

    private struct CacheEntry {
        let quote: LindeXCurrencyQuote
        let fetchedAt: Date
    }

    private let transport: Transport
    private let clock: Clock
    private let cacheTTL: TimeInterval
    private var cache: [CacheKey: CacheEntry] = [:]

    init(
        transport: Transport? = nil,
        clock: @escaping Clock = { Date() },
        cacheTTL: TimeInterval = LindeXQuoteService.defaultCacheTTL
    ) {
        self.transport = transport ?? Self.defaultTransport
        self.clock = clock
        self.cacheTTL = cacheTTL
    }

    /// Returns the LindeX XML-RPC endpoint for Second Life grids (`agni` /
    /// `aditi`), or `nil` for OpenSim/custom grids so LindeX is never called
    /// on non-Second Life grids.
    static func endpointURL(forGridKey gridKey: String?) -> URL? {
        let normalized = (gridKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "agni":
            return BuyLindenShortfallPolicy.validatedURL(raw: agniEndpointURLString)
        case "aditi":
            return BuyLindenShortfallPolicy.validatedURL(raw: aditiEndpointURLString)
        default:
            return nil
        }
    }

    /// True when `gridKey` is a Second Life grid (`agni` or `aditi`) that
    /// supports LindeX quotes.
    static func supportsGrid(_ gridKey: String?) -> Bool {
        endpointURL(forGridKey: gridKey) != nil
    }

    /// Fetches (or returns a cached) LindeX USD quote for `amount` L$.
    ///
    /// - Returns `.idle` on non-Second Life grids or non-positive amounts.
    /// - Returns `.unavailable` cleanly when unauthenticated, offline, or when
    ///   the endpoint returns an error — never blocking external Buy L$.
    func quote(
        gridKey: String?,
        amount: Int,
        agentId: UUID?,
        sessionId: UUID?
    ) async -> LindeXQuoteState {
        guard amount > 0, let endpoint = Self.endpointURL(forGridKey: gridKey) else {
            return .idle
        }
        let normalizedGrid = (gridKey ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let key = CacheKey(gridKey: normalizedGrid, amount: amount)
        let now = clock()
        if let entry = cache[key], now.timeIntervalSince(entry.fetchedAt) < cacheTTL {
            return .quoted(entry.quote)
        }

        guard let agentId, let sessionId else {
            return .unavailable(reason: "Sign in to Second Life to preview LindeX rates.")
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeoutSeconds
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = LindeXQuoteXMLRPC.buildRequestBody(
            agentId: agentId,
            sessionId: sessionId,
            currencyBuy: amount
        )

        do {
            let (data, response) = try await transport(request)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                return .unavailable(reason: "LindeX quote server returned HTTP \(http.statusCode).")
            }
            let parsed = LindeXQuoteXMLRPC.parseResponse(data: data, requestedAmount: amount)
            if case .quoted(let quote) = parsed {
                cache[key] = CacheEntry(quote: quote, fetchedAt: clock())
            }
            return parsed
        } catch {
            return .unavailable(reason: "LindeX quote request failed.")
        }
    }

    func clearCache() {
        cache.removeAll()
    }

    private static let defaultTransport: Transport = { request in
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeoutSeconds
        config.timeoutIntervalForResource = requestTimeoutSeconds
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        return try await session.boundedData(
            for: request,
            maxResponseBytes: maxTransportResponseBytes
        )
    }
}

#if canImport(SwiftUI)
    /// Compact inline LindeX USD cost preview rendered beside or above
    /// `BuyLindenShortfallButton`. Non-blocking when offline or unavailable.
    struct LindeXQuoteInlineView: View {
        let state: LindeXQuoteState
        let accessibilityIdentifier: String

        init(
            state: LindeXQuoteState,
            accessibilityIdentifier: String = "lindex_quote_inline"
        ) {
            self.state = state
            self.accessibilityIdentifier = accessibilityIdentifier
        }

        var body: some View {
            if let summary = state.inlineSummaryText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: symbolName)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(summary)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(accessibilityIdentifier)
            }
        }

        private var symbolName: String {
            switch state {
            case .quoted:
                return "dollarsign.circle"
            case .loading:
                return "clock"
            case .unavailable:
                return "info.circle"
            case .idle:
                return "info.circle"
            }
        }
    }
#endif
