import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testLaunchOpensLibraryWithoutPermissionPrompts() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["library.empty"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.allElementsBoundByIndex.isEmpty)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(system.alerts.firstMatch.waitForExistence(timeout: 2))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
