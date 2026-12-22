import AppKit
import XCTest
@testable import PlynnKit

@MainActor
final class IndicatorPanelTests: XCTestCase {
    func testPanelCanReturnToEverySpace() {
        let panel = IndicatorPanel(model: IndicatorModel())
        XCTAssertTrue(panel.collectionBehavior.isSuperset(
            of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        XCTAssertFalse(panel.collectionBehavior.contains(.stationary))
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
