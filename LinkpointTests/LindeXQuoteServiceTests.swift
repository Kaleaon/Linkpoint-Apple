import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LindeXQuoteServiceTests: XCTestCase {
    private let agentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let sessionId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

    func testEndpointURLResolvesOnlyAgniAndAditi() {
        XCTAssertEqual(
            LindeXQuoteService.endpointURL(forGridKey: "agni")?.absoluteString,
            "https://secondlife.com/xmlrpc/currency.php"
        )
        XCTAssertEqual(
            LindeXQuoteService.endpointURL(forGridKey: "ADITI")?.absoluteString,
            "https://aditi.secondlife.com/xmlrpc/currency.php"
        )
        XCTAssertTrue(LindeXQuoteService.supportsGrid("agni"))
        XCTAssertTrue(LindeXQuoteService.supportsGrid("aditi"))

        for other in [nil, "", "osgrid", "custom:1234", "local"] {
            XCTAssertNil(LindeXQuoteService.endpointURL(forGridKey: other))
            XCTAssertFalse(LindeXQuoteService.supportsGrid(other))
        }
    }

    func testBuildRequestBodyEncodesGetCurrencyQuote() {
        let data = LindeXQuoteXMLRPC.buildRequestBody(
            agentId: agentId,
            sessionId: sessionId,
            currencyBuy: 500
        )
        let xml = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<methodName>getCurrencyQuote</methodName>"))
        XCTAssertTrue(xml.contains(agentId.uuidString.lowercased()))
        XCTAssertTrue(xml.contains(sessionId.uuidString.lowercased()))
        XCTAssertTrue(xml.contains("<name>currencyBuy</name><value><int>500</int></value>"))
    }

    func testParseResponseExtractsNestedCurrencyEstimatedCostAndLocalCost() {
        let xml = """
        <?xml version="1.0"?>
        <methodResponse>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>success</name><value><boolean>1</boolean></value></member>
                  <member>
                    <name>currency</name>
                    <value>
                      <struct>
                        <member><name>estimatedCost</name><value><int>410</int></value></member>
                        <member><name>estimatedLocalCost</name><value><string>$4.10</string></value></member>
                        <member><name>currencyBuy</name><value><int>1000</int></value></member>
                      </struct>
                    </value>
                  </member>
                </struct>
              </value>
            </param>
          </params>
        </methodResponse>
        """
        let state = LindeXQuoteXMLRPC.parseResponse(data: Data(xml.utf8), requestedAmount: 1_000)
        XCTAssertEqual(
            state,
            .quoted(
                LindeXCurrencyQuote(
                    lindenAmount: 1_000,
                    estimatedCostCents: 410,
                    estimatedLocalCost: "$4.10"
                )
            )
        )
        XCTAssertEqual(state.inlineSummaryText, "Est. $4.10 USD for L$ 1000 on LindeX")
    }

    func testParseResponseFormatsCentsWhenLocalCostOmitted() {
        let xml = """
        <?xml version="1.0"?>
        <methodResponse>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>success</name><value><boolean>1</boolean></value></member>
                  <member><name>estimatedCost</name><value><i4>205</i4></value></member>
                </struct>
              </value>
            </param>
          </params>
        </methodResponse>
        """
        let state = LindeXQuoteXMLRPC.parseResponse(data: Data(xml.utf8), requestedAmount: 500)
        guard case .quoted(let quote) = state else {
            XCTFail("Expected quoted state, got \(state)")
            return
        }
        XCTAssertEqual(quote.formattedUSD, "$2.05")
        XCTAssertEqual(quote.lindenAmount, 500)
    }

    func testParseResponseHandlesDeclinedFaultAndMalformedXML() {
        let declined = """
        <?xml version="1.0"?>
        <methodResponse>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>success</name><value><boolean>0</boolean></value></member>
                  <member><name>errorMessage</name><value><string>Session expired</string></value></member>
                </struct>
              </value>
            </param>
          </params>
        </methodResponse>
        """
        XCTAssertEqual(
            LindeXQuoteXMLRPC.parseResponse(data: Data(declined.utf8), requestedAmount: 500),
            .unavailable(reason: "Session expired")
        )

        let fault = """
        <?xml version="1.0"?>
        <methodResponse>
          <fault>
            <value>
              <struct>
                <member><name>faultString</name><value><string>Internal RPC error</string></value></member>
              </struct>
            </value>
          </fault>
        </methodResponse>
        """
        XCTAssertEqual(
            LindeXQuoteXMLRPC.parseResponse(data: Data(fault.utf8), requestedAmount: 500),
            .unavailable(reason: "Internal RPC error")
        )

        let malformed = Data("<methodResponse><broken".utf8)
        if case .unavailable = LindeXQuoteXMLRPC.parseResponse(data: malformed, requestedAmount: 500) {
            // Expected non-blocking unavailable fallback.
        } else {
            XCTFail("Expected .unavailable for malformed XML")
        }
    }

    func testParseResponseRejectsDoctypeAndEntityPayloads() {
        let xxe = """
        <?xml version="1.0"?>
        <!DOCTYPE methodResponse [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <methodResponse>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>success</name><value><boolean>1</boolean></value></member>
                  <member><name>estimatedCost</name><value><int>410</int></value></member>
                  <member><name>estimatedLocalCost</name><value><string>&xxe;</string></value></member>
                </struct>
              </value>
            </param>
          </params>
        </methodResponse>
        """
        if case .unavailable = LindeXQuoteXMLRPC.parseResponse(data: Data(xxe.utf8), requestedAmount: 1_000) {
            // Expected hardenedParser rejection.
        } else {
            XCTFail("Expected .unavailable for DOCTYPE/ENTITY XML-RPC payload")
        }

        let lowercaseDoctype = "<!doctype methodResponse><methodResponse/>"
        if case .unavailable = LindeXQuoteXMLRPC.parseResponse(
            data: Data(lowercaseDoctype.utf8),
            requestedAmount: 1_000
        ) {
            // Expected hardenedParser rejection.
        } else {
            XCTFail("Expected .unavailable for lowercase DOCTYPE XML-RPC payload")
        }
    }

    func testQuoteServiceCachesPerAmountAndSkipsNonSecondLifeGrids() async {
        final class Counter: @unchecked Sendable {
            var count = 0
            var now = Date(timeIntervalSince1970: 1_000)
        }
        let counter = Counter()
        let xml = """
        <?xml version="1.0"?>
        <methodResponse>
          <params>
            <param>
              <value>
                <struct>
                  <member><name>success</name><value><boolean>1</boolean></value></member>
                  <member><name>estimatedCost</name><value><int>199</int></value></member>
                </struct>
              </value>
            </param>
          </params>
        </methodResponse>
        """
        let service = LindeXQuoteService(
            transport: { request in
                counter.count += 1
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(xml.utf8), response)
            },
            clock: { counter.now },
            cacheTTL: 60
        )

        // OpenSim/custom grids must skip network calls completely.
        let opensimState = await service.quote(
            gridKey: "custom:opensim",
            amount: 500,
            agentId: agentId,
            sessionId: sessionId
        )
        XCTAssertEqual(opensimState, .idle)
        XCTAssertEqual(counter.count, 0)

        // First call on Agni hits transport.
        let first = await service.quote(
            gridKey: "agni",
            amount: 500,
            agentId: agentId,
            sessionId: sessionId
        )
        XCTAssertEqual(
            first,
            .quoted(LindeXCurrencyQuote(lindenAmount: 500, estimatedCostCents: 199, estimatedLocalCost: nil))
        )
        XCTAssertEqual(counter.count, 1)

        // Second call within TTL uses cache.
        counter.now = Date(timeIntervalSince1970: 1_030)
        let cached = await service.quote(
            gridKey: "agni",
            amount: 500,
            agentId: agentId,
            sessionId: sessionId
        )
        XCTAssertEqual(cached, first)
        XCTAssertEqual(counter.count, 1)

        // Call after TTL expires re-fetches.
        counter.now = Date(timeIntervalSince1970: 1_070)
        let refreshed = await service.quote(
            gridKey: "agni",
            amount: 500,
            agentId: agentId,
            sessionId: sessionId
        )
        XCTAssertEqual(refreshed, first)
        XCTAssertEqual(counter.count, 2)
    }

    func testQuoteServiceDegradesCleanlyWhenUnauthenticatedOrOffline() async {
        let offlineService = LindeXQuoteService(
            transport: { _ in
                throw URLError(.notConnectedToInternet)
            }
        )

        let unauth = await offlineService.quote(
            gridKey: "agni",
            amount: 250,
            agentId: nil,
            sessionId: nil
        )
        if case .unavailable = unauth {
            XCTAssertNotNil(unauth.inlineSummaryText)
        } else {
            XCTFail("Expected .unavailable when unauthenticated")
        }

        let offline = await offlineService.quote(
            gridKey: "agni",
            amount: 250,
            agentId: agentId,
            sessionId: sessionId
        )
        if case .unavailable = offline {
            XCTAssertNotNil(offline.inlineSummaryText)
        } else {
            XCTFail("Expected .unavailable when offline")
        }
    }

    func testTransportCapMirrorsParserCap() {
        XCTAssertEqual(
            LindeXQuoteService.maxTransportResponseBytes,
            LindeXQuoteXMLRPC.maxResponseBytes
        )
        XCTAssertEqual(
            LindeXQuoteService.maxTransportResponseBytes, 64 * 1024
        )
    }
}
