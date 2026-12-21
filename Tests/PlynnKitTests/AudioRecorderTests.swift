import XCTest
@testable import PlynnKit

final class AudioRecorderTests: XCTestCase {
    /// Each quick tap opens the microphone. When that blocked the thread the
    /// taps arrive on, the third one landed outside the tap window and the
    /// meeting never started.
    func testTripleTapStartsMeetingWhileMicrophoneIsSlowToOpen() async {
        var session = Session()
        var recorder: AudioRecorder?
        for _ in 0..<3 {
            for event in [Session.Event.fnDown, .fnUp] {
                for effect in session.handle(event, at: .now) {
                    switch effect {
                    case .startRecording:
                        recorder = AudioRecorder(openDevice: { usleep(600_000) })
                        recorder?.start { _ in }
                    case .discardRecording:
                        let discarded = recorder
                        Task { await discarded?.stop() }
                    default:
                        break
                    }
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        XCTAssertEqual(session.state, .meeting)
    }

    func testStoppedRecorderNeverOpensTheMicrophone() async {
        let blocker = AudioRecorder(openDevice: { usleep(200_000) })
        blocker.start { _ in }
        let opened = expectation(description: "opened")
        opened.isInverted = true
        let recorder = AudioRecorder(openDevice: { opened.fulfill() })
        recorder.start { _ in }
        let samples = await recorder.stop()
        XCTAssertTrue(samples.isEmpty)
        await fulfillment(of: [opened], timeout: 0.1)
    }

    func testReportsAMicrophoneThatFailsTwice() async {
        let failed = expectation(description: "failed")
        let recorder = AudioRecorder(openDevice: { throw AudioError.noInputFormat })
        recorder.start { _ in failed.fulfill() }
        await fulfillment(of: [failed], timeout: 2)
    }
}
