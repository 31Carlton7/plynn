import XCTest
@testable import PlynnKit

final class TranscriberTests: XCTestCase {
    nonisolated(unsafe) static var transcriber: Transcriber!

    override func setUpWithError() throws {
        try TestConfiguration.requireModelIntegration()
    }

    override class func setUp() {
        super.setUp()
        transcriber = Transcriber()
    }

    func fixture(_ name: String) throws -> [Float] {
        try AudioFile.loadSamples16kMono(
            url: Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)!)
    }

    func testTranscribesSentenceFixture() async throws {
        let text = try await Self.transcriber.transcribe(samples: try fixture("hello.wav"))
        let lower = text.lowercased()
        XCTAssertTrue(lower.contains("hello"), "got: \(text)")
        XCTAssertTrue(lower.contains("dictation") || lower.contains("test"), "got: \(text)")
    }

    func testShortUtteranceIsNotEmpty() async throws {
        // The #1 reliability bug in competitor apps (VoiceInk #687/#696): short clips → empty output.
        let text = try await Self.transcriber.transcribe(samples: try fixture("short.wav"))
        XCTAssertTrue(text.lowercased().contains("test"), "got: '\(text)'")
    }

    func testLatencyBudgetOnLongUtterance() async throws {
        let samples = try fixture("long.wav")           // ~20 s of speech
        _ = try await Self.transcriber.transcribe(samples: samples)  // warm-up
        let start = ContinuousClock.now
        _ = try await Self.transcriber.transcribe(samples: samples)
        let elapsed = start.duration(to: .now)
        XCTAssertLessThan(elapsed, .seconds(2), "Parakeet on M4 Pro should be ~100x RT; got \(elapsed)")
    }

    func testClipsJustUnderTwoSecondsTranscribe() async throws {
        let speech = try fixture("hello.wav")
        for count in [30_400, 30_401, 31_200, 31_999, 32_000] {
            let clip = Array(speech.prefix(count))
            let text = try await Self.transcriber.transcribe(samples: clip)
            XCTAssertTrue(text.lowercased().contains("hello"), "\(count) samples, got: '\(text)'")
        }
    }
}

final class TranscriberPaddingTests: XCTestCase {
    func testShortClipsArePaddedToTheFloor() {
        // The 0.1 s lead-in alone takes a clip of 30,400 samples (1.9 s) or more past the floor.
        let paddedCounts = [
            0: 32_000, 24_000: 32_000, 30_399: 32_000, 30_400: 32_000,
            30_401: 32_001, 31_200: 32_800, 31_999: 33_599,
        ]
        for (count, paddedCount) in paddedCounts {
            let clip = [Float](repeating: 0.5, count: count)
            let padded = Transcriber.padded(clip)
            XCTAssertEqual(padded.count, paddedCount, "\(count) samples")
            XCTAssertEqual(Array(padded[1_600..<(1_600 + count)]), clip, "\(count) samples")
        }
    }

    func testClipsOfTwoSecondsOrMoreAreUntouched() {
        for count in [32_000, 32_001, 40_000] {
            let clip = [Float](repeating: 0.5, count: count)
            XCTAssertEqual(Transcriber.padded(clip), clip)
        }
    }
}
