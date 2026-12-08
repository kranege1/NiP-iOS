//
//  AnswerMatchingTests.swift
//  NiPTests
//

import XCTest
@testable import NiP

@MainActor
final class AnswerMatchingTests: XCTestCase {
    func testNormalizedRemovesCasePunctuationDiacriticsAndArticles() {
        XCTAssertEqual(
            HostServer.normalized("Ein Meßgerät!"),
            HostServer.normalized("ein messgerat")
        )
        XCTAssertEqual(HostServer.normalized("Der große Bär"), "grosse bar")
        XCTAssertEqual(HostServer.normalized("The Eiffel Tower"), "eiffel tower")
    }

    func testLevenshteinAndSimilarity() {
        XCTAssertEqual(HostServer.levenshtein("", ""), 0)
        XCTAssertEqual(HostServer.similarity("", ""), 1.0)
        XCTAssertEqual(HostServer.levenshtein("paris", "paris"), 0)
        XCTAssertGreaterThanOrEqual(HostServer.similarity("mondlandung", "mondlandung"), 1.0)
        XCTAssertGreaterThanOrEqual(HostServer.similarity("leonardo da vinci", "leonardo da vinic"), 0.85)
        XCTAssertLessThan(HostServer.similarity("berlin", "tokio"), 0.5)
    }

    func testContainsWordRequiresAtLeastThreeCharactersAndWholeWord() {
        XCTAssertTrue(HostServer.containsWord("1969 in paris", "1969"))
        XCTAssertTrue(HostServer.containsWord("1969 in paris", "paris"))
        XCTAssertFalse(HostServer.containsWord("1969 in paris", "in"))
        XCTAssertFalse(HostServer.containsWord("1969 in paris", "par"))
    }

    func testAreAllExpectedCompletedIgnoresExtraHostOrOfflineSubmissions() {
        // Host (*Hias) + Bots haben geantwortet, Web-Gast (Max) fehlt noch -> darf NICHT weiterschalten.
        XCTAssertFalse(
            HostServer.areAllExpectedCompleted(
                expectedNames: ["Max", "#Bot1"],
                completedNames: ["*Hias", "#Bot1"]
            )
        )
        // Erst wenn alle erwarteten Gäste/Bots da sind, ist die Runde bereit.
        XCTAssertTrue(
            HostServer.areAllExpectedCompleted(
                expectedNames: ["Max", "#Bot1"],
                completedNames: ["*Hias", "#Bot1", "Max"]
            )
        )
        // Ohne erwartete Spieler nicht vorzeitig weiterschalten.
        XCTAssertFalse(
            HostServer.areAllExpectedCompleted(
                expectedNames: [],
                completedNames: ["*Hias"]
            )
        )
    }
}
