import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    private func isolatedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NIKON_UI_LIBRARY"] = UUID().uuidString
        return app
    }

    @MainActor
    func testOfficialAndFileFlowsRemainSeparate() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-cloud"]
        app.launch()
        XCTAssertTrue(app.links["cloud.official"].waitForExistence(timeout: 12) ||
                      app.descendants(matching: .any)["cloud.official"].exists)
        app.segmentedControls.buttons["优化校准文件"].tap()
        XCTAssertTrue(app.buttons["control.import"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["cloud.official"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testCameraDefaultsToDirectAddressAndAdvancedFieldIsOptional() {
        let app = isolatedApp()
        app.launchArguments = ["show-camera"]
        app.launch()
        let connect = app.buttons["camera.connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 12))
        XCTAssertTrue(connect.isEnabled)
        XCTAssertFalse(app.textFields["camera.host"].exists)
        let advanced = app.buttons["camera.advanced"]
        XCTAssertTrue(advanced.exists)
        advanced.tap()
        let host = app.textFields["camera.host"]
        XCTAssertTrue(host.waitForExistence(timeout: 6))
        XCTAssertEqual(host.value as? String, "192.168.1.1")
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists)
    }

    @MainActor
    func testTonalRecipeDetailShowsPreviewParametersAndSync() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-cloud"]
        app.launch()
        let recipe = app.buttons["recipe.library.soft-portrait"]
        XCTAssertTrue(recipe.waitForExistence(timeout: 12))
        recipe.tap()
        XCTAssertTrue(app.buttons["recipe.detail.sync"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["柔和人像"].exists)
        XCTAssertTrue(app.staticTexts["实际写入参数"].exists)
        XCTAssertTrue(app.segmentedControls.buttons["方案效果"].exists)
        let sync = app.buttons["recipe.detail.sync"]
        for _ in 0..<4 where !sync.isHittable { app.swipeUp() }
        XCTAssertTrue(sync.isHittable)
        sync.tap()
        XCTAssertTrue(app.buttons["recipe.sync.connect"].waitForExistence(timeout: 8))
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists)
    }

    @MainActor
    func testLaunchOpensLibraryWithoutPermissionPrompts() {
        let app = isolatedApp()
        app.launch()
        XCTAssertTrue(app.staticTexts["library.empty"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.alerts.allElementsBoundByIndex.isEmpty)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(system.alerts.firstMatch.waitForExistence(timeout: 2))
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testSampleFrameCanGenerateAFullResolutionFile() throws {
        let app = isolatedApp()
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

    @MainActor
    func testPhotoFieldAndLayerAlignmentControls() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-text"]
        app.launch()
        let alignment = app.buttons["align.right"]
        XCTAssertTrue(alignment.waitForExistence(timeout: 15))
        alignment.tap()
        XCTAssertTrue(alignment.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["photo.insert"].tap()
        let fileName = app.buttons["文件名"]
        XCTAssertTrue(fileName.waitForExistence(timeout: 5))
        fileName.tap()
        let left = app.buttons["align.left"]
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        left.tap()
        XCTAssertTrue(left.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["layer.editText"].label.contains("暮色山湖.jpg"))
        app.buttons["photo.source"].tap()
        app.buttons["转为固定文字"].tap()
        app.buttons["tool.2"].tap()
        app.buttons["icon.★"].tap()
        let center = app.buttons["align.center"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        if !center.isHittable { app.swipeUp() }
        center.tap()
        XCTAssertTrue(center.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testBatchExportFromSavedProjects() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-projects"]
        app.launch()
        let open = app.buttons["projects.export"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()
        let start = app.buttons["exports.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(start.isEnabled)
        let all = app.buttons["exports.all"]
        all.tap()
        XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(start.label.contains("3"))
        app.segmentedControls.buttons["PNG · 无损"].tap()
        app.segmentedControls.buttons["50%"].tap()
        app.segmentedControls.buttons["文件夹"].tap()
        XCTAssertTrue(start.label.contains("文件夹"))
        let first = app.buttons["exports.item"].firstMatch
        if !first.isHittable { app.swipeUp() }
        first.tap()
        XCTAssertTrue(start.label.contains("2"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testBatchExportPreselectsJustCreatedProjects() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-batch"]
        app.launch()
        let create = app.buttons["batch.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        XCTAssertTrue(create.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        create.tap()
        let open = app.buttons["batch.export"]
        XCTAssertTrue(open.waitForExistence(timeout: 12))
        open.tap()
        let start = app.buttons["exports.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.isEnabled)
        XCTAssertTrue(start.label.contains("1"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testPhotoCornerControlsUndoResetAndExport() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-studio"]
        app.launch()
        let open = app.buttons["frame.corners"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()
        let square = app.buttons["corners.preset.0"]
        let preset = app.buttons["corners.preset.12"]
        XCTAssertTrue(square.waitForExistence(timeout: 6))
        XCTAssertTrue(square.isSelected)
        preset.tap()
        XCTAssertTrue(preset.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["撤销"].tap()
        XCTAssertTrue(square.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["重做"].tap()
        XCTAssertTrue(preset.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertFalse(preset.isSelected)
        square.tap()
        XCTAssertTrue(square.isSelected)
        preset.tap()
        app.buttons["corners.done"].tap()
        XCTAssertFalse(square.exists)
        let export = app.buttons["export.frame"]
        XCTAssertTrue(export.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        export.tap()
        XCTAssertTrue(app.buttons["generate.frame"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testExportAfterThicknessDragUsesUpdatedCanvas() throws {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-studio"]
        app.launch()
        let export = app.buttons["export.frame"]
        XCTAssertTrue(export.waitForExistence(timeout: 15))
        XCTAssertTrue(export.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        let canvas = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "双指缩放")).firstMatch
        let original = canvas.label
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.65)
        XCTAssertTrue(export.isEnabled)
        let adjusted = canvas.label
        XCTAssertNotEqual(adjusted, original)
        let size = try XCTUnwrap(adjusted.components(separatedBy: " px").first)
        export.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", size + " px")).firstMatch
        XCTAssertTrue(app.buttons["generate.frame"].waitForExistence(timeout: 8))
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBlurCameraFavoritesAndTemplateTrial() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-studio"]
        app.launch()
        let blur = app.segmentedControls.buttons["照片模糊"]
        XCTAssertTrue(blur.waitForExistence(timeout: 15))
        blur.tap()
        XCTAssertTrue(app.staticTexts["模糊"].waitForExistence(timeout: 5))
        app.buttons["tool.2"].tap()
        app.segmentedControls.buttons["相机"].tap()
        let heart = app.buttons["star.badge.fuji"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        if heart.value as? String != "已收藏" { heart.tap() }
        app.segmentedControls.buttons["收藏"].tap()
        let badge = app.buttons["icon.badge.fuji"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        badge.tap()
        XCTAssertTrue(app.staticTexts["富士相机徽章"].waitForExistence(timeout: 5))
        app.buttons["tool.4"].tap()
        let preset = app.buttons["preset.晴日拍立得"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        XCTAssertTrue(app.buttons["确认套用"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        app.buttons["tool.3"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "layer.row").element(boundBy: 1).waitForExistence(timeout: 5))
    }

    @MainActor
    func testFrameLibrarySearchFavoriteAndTrial() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-templates"]
        app.launch()
        let all = app.buttons["presets.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        all.tap()
        let group = app.buttons["presets.group.取色"]
        XCTAssertTrue(group.waitForExistence(timeout: 6))
        group.tap()
        let star = app.buttons["favorite.五色圆点"]
        XCTAssertTrue(star.waitForExistence(timeout: 6))
        star.tap()
        app.buttons["presets.group.收藏"].tap()
        XCTAssertTrue(app.buttons["catalog.五色圆点"].waitForExistence(timeout: 4))
        app.buttons["presets.group.全部"].tap()
        let search = app.textFields["preset.search"]
        search.tap()
        search.typeText("EXIF")
        let first = app.buttons["catalog.光圈手记"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(app.buttons["确认套用"].waitForExistence(timeout: 6))
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["export.frame"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
    }

    @MainActor
    func testStudioRecoveryAfterRelaunch() {
        let app = isolatedApp()
        let language = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchArguments = language + ["show-studio"]
        app.launch()
        let icons = app.buttons["tool.2"]
        XCTAssertTrue(icons.waitForExistence(timeout: 15))
        icons.tap()
        let star = app.buttons["star.★"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        app.buttons["icon.★"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["draft.saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = language
        app.launch()
        let draft = app.buttons["draft.open"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        let restore = app.buttons["draft.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 8))
        restore.tap()
        let layers = app.buttons["tool.3"]
        XCTAssertTrue(layers.waitForExistence(timeout: 10))
        layers.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "layer.row").element(boundBy: 1).waitForExistence(timeout: 6))
    }

    @MainActor
    func testTransferReviewReceivesSelectedFileAndCreatesReceipt() {
        let app = isolatedApp()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "show-review"]
        app.launch()
        let submit = app.buttons["import.confirm"]
        XCTAssertTrue(submit.waitForExistence(timeout: 12))
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "暮色山湖.jpg")).firstMatch.exists)
        submit.tap()
        XCTAssertTrue(app.buttons["import.done"].waitForExistence(timeout: 10))
        app.buttons["import.history"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "入库 1 / 1")).firstMatch.waitForExistence(timeout: 8))
    }
}
