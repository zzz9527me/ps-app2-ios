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

    @MainActor
    func testSampleFrameCanGenerateAFullResolutionFile() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let sample = app.buttons["try.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 12))
        if !sample.isHittable { app.swipeUp() }
        sample.tap()
        let export = app.buttons["export.frame"]
        XCTAssertTrue(export.waitForExistence(timeout: 12))
        XCTAssertTrue(export.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        app.buttons["tool.3"].tap()
        XCTAssertTrue(app.buttons["layer.row"].firstMatch.waitForExistence(timeout: 5))
        export.tap()
        let generate = app.buttons["generate.frame"]
        XCTAssertTrue(generate.waitForExistence(timeout: 8))
        XCTAssertTrue(generate.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        generate.tap()
        XCTAssertTrue(app.buttons["save.album"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["gallery.photo"].firstMatch.waitForExistence(timeout: 10))
    }
}
