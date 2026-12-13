import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for HTTPS enforcement on grid logins and password recovery links.
final class LoginTransportSecurityTests: XCTestCase {
    // MARK: - Password recovery HTTPS upgrade

    func testUpgradingHTTPToHTTPSRewritesForgotPasswordURL() {
        let upgraded = LoginTransportSecurity.upgradingHTTPToHTTPS(
            "http://secondlife.com/account/request.php"
        )
        XCTAssertEqual(upgraded?.scheme, "https")
        XCTAssertEqual(upgraded?.absoluteString, "https://secondlife.com/account/request.php")
    }

    func testUpgradingHTTPToHTTPSHandlesCaseInsensitiveSchemeAndPreservesHTTPS() {
        let upper = LoginTransportSecurity.upgradingHTTPToHTTPS(
            "HTTP://secondlife.com/account/request.php?lang=en"
        )
        XCTAssertEqual(upper?.scheme, "https")
        XCTAssertEqual(upper?.absoluteString, "https://secondlife.com/account/request.php?lang=en")

        let alreadyHTTPS = LoginTransportSecurity.upgradingHTTPToHTTPS(
            "https://secondlife.com/account/request.php"
        )
        XCTAssertEqual(alreadyHTTPS?.scheme, "https")
        XCTAssertEqual(alreadyHTTPS?.absoluteString, "https://secondlife.com/account/request.php")

        let urlOverload = LoginTransportSecurity.upgradingHTTPToHTTPS(
            URL(string: "http://secondlife.com/account/request.php")!
        )
        XCTAssertEqual(urlOverload.scheme, "https")
        XCTAssertEqual(urlOverload.absoluteString, "https://secondlife.com/account/request.php")
    }

    func testUpgradingHTTPToHTTPSLeavesNonHTTPSchemesUntouched() {
        let custom = LoginTransportSecurity.upgradingHTTPToHTTPS("secondlife:///app/floaterjoin/close")
        XCTAssertEqual(custom?.scheme, "secondlife")
        XCTAssertNil(LoginTransportSecurity.upgradingHTTPToHTTPS("not a valid url"))
    }

    // MARK: - Login URL transport scheme guard

    func testAllowsHTTPSRemoteGrids() {
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
                gridKey: "agni"
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "https://login.aditi.lindenlab.com/cgi-bin/login.cgi",
                gridKey: "aditi"
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "https://login.osgrid.org/",
                gridKey: "osgrid"
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "https://login.kitely.com/",
                gridKey: "kitely"
            ),
            .allow
        )
    }

    func testRejectsUnconsentedCleartextRemoteURLs() {
        let osgrid = LoginTransportSecurity.validateLoginURL(
            "http://login.osgrid.org/",
            gridKey: "osgrid"
        )
        XCTAssertFalse(osgrid.isAllowed)
        if case .rejectInsecureHTTP(let host, let reason) = osgrid {
            XCTAssertEqual(host, "login.osgrid.org")
            XCTAssertFalse(reason.isEmpty)
        } else {
            XCTFail("Expected rejectInsecureHTTP for http://login.osgrid.org/, got \(osgrid)")
        }

        let kitely = LoginTransportSecurity.validateLoginURL(
            "HTTP://login.kitely.com/",
            gridKey: "kitely"
        )
        XCTAssertFalse(kitely.isAllowed)
        if case .rejectInsecureHTTP(let host, _) = kitely {
            XCTAssertEqual(host, "login.kitely.com")
        } else {
            XCTFail("Expected rejectInsecureHTTP for HTTP://login.kitely.com/, got \(kitely)")
        }
    }

    func testAllowsCleartextRemoteURLOnlyWithExplicitOptIn() {
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "http://login.osgrid.org/",
                gridKey: "osgrid",
                allowInsecureHTTP: true
            ),
            .allow
        )
    }

    func testAllowsLoopbackHTTPForLocalRegionAndDebugOpenSim() {
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                LocalRegion.localLoginURL,
                gridKey: LocalRegion.gridKey
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "http://127.0.0.1:9000/",
                gridKey: "opensim-local"
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "http://localhost:9000/",
                gridKey: "opensim-local"
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                "http://[::1]:19000/login",
                gridKey: LocalRegion.gridKey
            ),
            .allow
        )
    }

    func testAllowsPrivateLANHTTPOnlyForLocalRegionGrid() {
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                LocalRegion.loginURL(host: "192.168.1.42"),
                gridKey: LocalRegion.gridKey
            ),
            .allow
        )
        XCTAssertEqual(
            LoginTransportSecurity.validateLoginURL(
                LocalRegion.loginURL(host: "10.0.0.5"),
                gridKey: LocalRegion.gridKey
            ),
            .allow
        )
        // Non-local grids must not silently transmit credentials over LAN HTTP.
        let nonLocalLAN = LoginTransportSecurity.validateLoginURL(
            "http://192.168.1.42:8002/",
            gridKey: "custom"
        )
        XCTAssertFalse(nonLocalLAN.isAllowed)
        // Public IP even with local grid key must be rejected.
        let publicIPWithLocalKey = LoginTransportSecurity.validateLoginURL(
            "http://203.0.113.10:19000/login",
            gridKey: LocalRegion.gridKey
        )
        XCTAssertFalse(publicIPWithLocalKey.isAllowed)
    }

    func testRejectsMalformedAndNonHTTPSchemes() {
        for bad in ["", "   ", "https://", "ftp://login.osgrid.org/", "javascript:alert(1)"] {
            let decision = LoginTransportSecurity.validateLoginURL(bad)
            XCTAssertFalse(decision.isAllowed, "Expected rejection for '\(bad)'")
            if case .rejectInvalidURL = decision {
                // expected
            } else {
                XCTFail("Expected rejectInvalidURL for '\(bad)', got \(decision)")
            }
        }
    }

    // MARK: - App-target integration checks (Xcode LinkpointTests)

    #if !canImport(LinkpointCore)
        func testAccountCreationForgotPasswordUsesHTTPS() {
            XCTAssertEqual(AccountCreationURLs.forgotPassword.scheme?.lowercased(), "https")
            XCTAssertEqual(
                AccountCreationURLs.forgotPassword.absoluteString,
                "https://secondlife.com/account/request.php"
            )
        }

        @MainActor
        func testAllNonLoopbackSessionBridgeGridsUseHTTPS() {
            for grid in SessionBridge.grids {
                guard let components = URLComponents(string: grid.loginUrl),
                      let host = components.host else {
                    XCTFail("Grid '\(grid.key)' has invalid loginUrl: \(grid.loginUrl)")
                    continue
                }
                if !LoginTransportSecurity.isLoopbackHost(host) {
                    XCTAssertEqual(
                        components.scheme?.lowercased(),
                        "https",
                        "Non-loopback grid '\(grid.key)' must use https, got \(grid.loginUrl)"
                    )
                }
                XCTAssertEqual(
                    LoginTransportSecurity.validateLoginURL(grid.loginUrl, gridKey: grid.key),
                    .allow,
                    "Built-in grid '\(grid.key)' should pass transport validation"
                )
            }
        }
    #endif
}
