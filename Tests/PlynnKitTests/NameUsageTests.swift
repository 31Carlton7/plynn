import XCTest
@testable import PlynnKit

final class NameUsageTests: XCTestCase {
    private func term(_ text: String) -> PersonalStore.Term {
        PersonalStore.Term(id: 1, text: text, aliases: [])
    }

    private func correct(_ text: String, _ names: String...) -> String {
        DictionaryCorrector.correct(text, terms: names.map(term))
    }

    func testOrdinaryWordStaysLowercase() {
        XCTAssertEqual(correct("I will go tomorrow.", "Will"), "I will go tomorrow.")
        XCTAssertEqual(
            correct("Please mark the date and pay the bill.", "Mark", "Bill"),
            "Please mark the date and pay the bill.")
    }

    func testNameIsCapitalized() {
        XCTAssertEqual(correct("Ask will to go.", "Will"), "Ask Will to go.")
        XCTAssertEqual(correct("I sent it to grace.", "Grace"), "I sent it to Grace.")
    }

    func testBothInOneSentence() {
        XCTAssertEqual(
            correct("I will ask will if he will come.", "Will"),
            "I will ask Will if he will come.")
    }

    func testCapitalsAlreadyThereAreKept() {
        XCTAssertEqual(correct("Will it rain?", "Will"), "Will it rain?")
        XCTAssertEqual(correct("She told me Will left.", "Will"), "She told me Will left.")
    }

    func testBrandAfterAnArticle() {
        XCTAssertEqual(correct("Open the versed app.", "Versed"), "Open the Versed app.")
        XCTAssertEqual(correct("She is well versed in law.", "Versed"), "She is well versed in law.")
    }

    func testOtherTermsAlwaysTakeTheirSpelling() {
        // "neo" and "kerry" are in the system word list, but nobody says them
        // as words. "sid" is only there as a name.
        XCTAssertEqual(
            correct("The neo plan, a kerry idea and the sid file on github.", "Neo", "Kerry", "Sid", "GitHub"),
            "The Neo plan, a Kerry idea and the Sid file on GitHub.")
        XCTAssertEqual(correct("the Zelle link", "zelle"), "the zelle link")
    }

    func testPolishIsOnlyToldAboutTheName() {
        let will = [term("Will")]
        XCTAssertEqual(DictionaryCorrector.relevantTerms(for: "I will go tomorrow", terms: will), [])
        XCTAssertEqual(DictionaryCorrector.relevantTerms(for: "Will it rain today?", terms: will), [])
        XCTAssertEqual(DictionaryCorrector.relevantTerms(for: "I will ask Will to go", terms: will), ["Will"])
    }

    /// Every word as a dictionary term, heard in lowercase, over sentences that
    /// use it both ways.
    func testLabelledSentences() throws {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "names-and-words", withExtension: "txt", subdirectory: "Fixtures"))
        var names = (right: 0, total: 0)
        var words = (right: 0, total: 0)
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        where !line.hasPrefix("#") {
            let parts = line.split(separator: ":", maxSplits: 1)
            let word = String(parts[0])
            let expected = parts[1].dropFirst()
            let opening = expected.prefix(1)
            let heard = opening + expected.dropFirst()
                .replacingOccurrences(of: "\\b\(word.capitalized)\\b", with: word, options: .regularExpression)
            let corrected = correct(String(heard), word.capitalized)

            let uses = expected.ranges(of: try Regex("\\b\(word)\\b").ignoresCase())
            for use in uses where use.lowerBound != expected.startIndex {
                let start = expected.distance(from: expected.startIndex, to: use.lowerBound)
                let written = corrected.dropFirst(start).prefix(word.count)
                let isRight = written == expected[use]
                if expected[use] == word {
                    words.total += 1
                    words.right += isRight ? 1 : 0
                } else {
                    names.total += 1
                    names.right += isRight ? 1 : 0
                }
                if !isRight { print("wrong: \(expected)") }
            }
        }
        print("names \(names.right)/\(names.total), words \(words.right)/\(words.total)")
        XCTAssertGreaterThan(Double(names.right) / Double(names.total), 0.95)
        XCTAssertGreaterThan(Double(words.right) / Double(words.total), 0.87)
    }
}
