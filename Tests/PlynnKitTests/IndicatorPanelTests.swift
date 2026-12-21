import AppKit
import XCTest
@testable import PlynnKit

@MainActor
final class IndicatorPanelTests: XCTestCase {
    /// macOS strands a hidden `.stationary` window on one Space when a
    /// full-screen Space closes, and the next show is invisible everywhere else.
    func testStationaryOnlyWhileShown() async throws {
        let panel = IndicatorPanel(model: IndicatorModel())
        XCTAssertFalse(panel.collectionBehavior.contains(.stationary), "before the first show")

        for _ in 1...3 {
            panel.show()
            XCTAssertTrue(panel.isVisible)
            XCTAssertTrue(panel.collectionBehavior.isSuperset(
                of: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]))

            panel.hide()
            try await Task.sleep(for: .seconds(IndicatorPanel.exitDuration + 0.2))
            XCTAssertFalse(panel.isVisible)
            XCTAssertTrue(panel.collectionBehavior.isSuperset(
                of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
            XCTAssertFalse(panel.collectionBehavior.contains(.stationary), "while hidden")
        }
    }

    func testShowDuringExitAnimationStaysVisible() async throws {
        let panel = IndicatorPanel(model: IndicatorModel())
        for _ in 1...20 {
            panel.show()
            panel.hide()
        }
        panel.show()
        try await Task.sleep(for: .seconds(IndicatorPanel.exitDuration + 0.2))
        XCTAssertTrue(panel.isVisible)
        panel.orderOut(nil)
    }
}
