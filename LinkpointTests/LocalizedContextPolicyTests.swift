// Mirror cycle 572 — XCTest vectors for LocalizedContextPolicy
// (Android PR #572 localized-context principle, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalizedContextPolicyTests: XCTestCase {
    func testCanonicalTag() {
        XCTAssertEqual(LocalizedContextPolicy.canonicalTag("EN-us"), "en-US")
        XCTAssertEqual(LocalizedContextPolicy.canonicalTag("zh_hans_cn"), "zh-Hans-CN")
        XCTAssertEqual(LocalizedContextPolicy.canonicalTag(" es-419 "), "es-419")
        XCTAssertNil(LocalizedContextPolicy.canonicalTag(""))
        XCTAssertNil(LocalizedContextPolicy.canonicalTag("e"))
        XCTAssertNil(LocalizedContextPolicy.canonicalTag("english-US"))
        XCTAssertNil(LocalizedContextPolicy.canonicalTag("en-!"))
        XCTAssertNil(LocalizedContextPolicy.canonicalTag("en-toolongsubtag"))
    }

    func testNormalizeStoredTags() {
        let empty = LocalizedContextPolicy.normalizeStoredTags(nil)
        XCTAssertEqual(empty.selection, .followSystem)
        XCTAssertTrue(empty.invalid.isEmpty)
        let blank = LocalizedContextPolicy.normalizeStoredTags(" , ,")
        XCTAssertEqual(blank.selection, .followSystem)
        let mixed = LocalizedContextPolicy.normalizeStoredTags(
            "fr, FR-ca, garbage!, fr"
        )
        XCTAssertEqual(mixed.selection, .explicit(tags: ["fr", "fr-CA"]))
        XCTAssertEqual(mixed.invalid, ["garbage!"])
    }

    func testMatchRules() {
        XCTAssertEqual(LocalizedContextPolicy.match("de")?.tag, "de")
        XCTAssertEqual(LocalizedContextPolicy.match("de")?.byLanguageOnly, false)
        XCTAssertEqual(LocalizedContextPolicy.match("pt-BR")?.tag, "pt")
        XCTAssertEqual(LocalizedContextPolicy.match("pt-BR")?.byLanguageOnly, true)
        XCTAssertEqual(LocalizedContextPolicy.match("es-419")?.tag, "es")
        XCTAssertEqual(LocalizedContextPolicy.match("zh-Hans-CN")?.tag, "zh-Hans")
        // Script conflict never collapses to the other script.
        XCTAssertNil(LocalizedContextPolicy.match("zh-Hant"))
        XCTAssertNil(LocalizedContextPolicy.match("zh-Hant-TW"))
        XCTAssertNil(LocalizedContextPolicy.match("it"))
        XCTAssertNil(LocalizedContextPolicy.match("!!"))
    }

    func testResolvePrecedence() {
        let stored = LocalizedContextPolicy.resolve(
            selection: .explicit(tags: ["ja"]),
            systemPreferred: ["fr-FR"]
        )
        XCTAssertEqual(stored.tag, "ja")
        XCTAssertEqual(stored.source, .storedSelection)
        let system = LocalizedContextPolicy.resolve(
            selection: .followSystem,
            systemPreferred: ["it-IT", "ko-KR"]
        )
        XCTAssertEqual(system.tag, "ko")
        XCTAssertEqual(system.source, .systemPreferred)
        XCTAssertTrue(system.matchedByLanguageOnly)
        let fallback = LocalizedContextPolicy.resolve(
            selection: .explicit(tags: ["zh-Hant"]),
            systemPreferred: ["it"]
        )
        XCTAssertEqual(fallback.tag, "en")
        XCTAssertEqual(fallback.source, .developmentFallback)
    }

    func testRightToLeft() {
        let ar = LocalizedContextPolicy.resolve(
            selection: .explicit(tags: ["ar-EG"]),
            systemPreferred: []
        )
        XCTAssertEqual(ar.tag, "ar")
        XCTAssertTrue(ar.isRightToLeft)
        XCTAssertFalse(LocalizedContextPolicy.isRightToLeft(tag: "en"))
    }

    func testRefreshOwedOnlyOnChange() {
        let en = LocalizedContextPolicy.resolve(
            selection: .followSystem, systemPreferred: ["en-US"]
        )
        let enAgain = LocalizedContextPolicy.resolve(
            selection: .explicit(tags: ["en"]),
            systemPreferred: ["fr"]
        )
        let fr = LocalizedContextPolicy.resolve(
            selection: .explicit(tags: ["fr"]),
            systemPreferred: ["en"]
        )
        XCTAssertFalse(LocalizedContextPolicy.refreshOwed(
            previous: en, next: enAgain
        ))
        XCTAssertTrue(LocalizedContextPolicy.refreshOwed(
            previous: en, next: fr
        ))
    }

    func testRefreshPlanSceneGating() {
        let active = LocalizedContextPolicy.refreshPlan(sceneIsActive: true)
        XCTAssertEqual(active.count, 5)
        XCTAssertTrue(active.allSatisfy { !$0.deferredUntilSceneActive })
        XCTAssertTrue(active.allSatisfy { $0.continueOnFailure })
        let background = LocalizedContextPolicy.refreshPlan(
            sceneIsActive: false
        )
        let deferred = background.filter { $0.deferredUntilSceneActive }
            .map { $0.surface }
        XCTAssertEqual(deferred, [.liveActivities, .appShortcuts])
    }

    func testRefreshSummaryRecordsFailures() {
        let summary = LocalizedContextPolicy.summariseRefresh([
            .init(surface: .notificationCategories,
                  succeeded: true, deferred: false),
            .init(surface: .widgetTimelines,
                  succeeded: false, deferred: false),
            .init(surface: .liveActivities,
                  succeeded: false, deferred: true),
        ])
        XCTAssertEqual(summary.succeeded, 1)
        XCTAssertEqual(summary.failed, [.widgetTimelines])
        XCTAssertEqual(summary.deferred, 1)
    }

    func testPlaceholderSignatures() {
        XCTAssertEqual(
            LocalizedContextPolicy.placeholderSignature(
                "Recent Teleport History (%1$d)"
            ),
            ["1:d"]
        )
        XCTAssertEqual(
            LocalizedContextPolicy.placeholderSignature(
                "%2$s exported %1$d entries %%"
            ),
            ["1:d", "2:s"]
        )
        XCTAssertTrue(LocalizedContextPolicy.translationMatchesSource(
            source: "Exported logs to %1$s",
            translation: "Journaux exportés vers %1$@"
        ))
        XCTAssertFalse(LocalizedContextPolicy.translationMatchesSource(
            source: "Entries: %1$d", translation: "Entrées"
        ))
        XCTAssertFalse(LocalizedContextPolicy.translationMatchesSource(
            source: "Entries: %1$d", translation: "Entrées : %1$s"
        ))
    }

    func testPluralValidation() {
        XCTAssertTrue(LocalizedContextPolicy.pluralIsValid(
            source: "%1$d entries",
            forms: ["one": "%1$d entry", "other": "%1$d entries"]
        ))
        XCTAssertFalse(LocalizedContextPolicy.pluralIsValid(
            source: "%1$d entries",
            forms: ["other": "%1$d entries"]
        ))
        XCTAssertFalse(LocalizedContextPolicy.pluralIsValid(
            source: "%1$d entries",
            forms: ["one": "one entry", "other": "%1$d entries"]
        ))
    }

    func testStringKeyCatalogues() {
        XCTAssertEqual(LocalizedContextPolicy.shellStringKeys.count, 17)
        XCTAssertEqual(LocalizedContextPolicy.socialStringKeys.count, 5)
        XCTAssertEqual(
            Set(LocalizedContextPolicy.shellStringKeys).count, 17
        )
        XCTAssertTrue(LocalizedContextPolicy.shellStringKeys
            .allSatisfy { $0.contains(".") })
    }
}
