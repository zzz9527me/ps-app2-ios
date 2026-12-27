import XCTest
import PhotoDomain
import Foundation
@testable import NikonPhoto

@MainActor final class PreviewPerformanceTests: XCTestCase {
    func testBorderUpdatesDuringContinuousInput() async throws {
        try await exercise("border", initial: .signature) { frame, tick in
            frame.setThickness(1300 + tick * 10, on: .bottom)
        }
    }

    func testCornersUpdateDuringContinuousInput() async throws {
        try await exercise("corners", initial: .signature) { frame, tick in
            frame.photoCornerPercent = Double(tick) * 0.4
        }
    }

    func testCornersUpdateOverBlurredBackground() async throws {
        var frame = Frame.signature
        frame.usePhotoBackground(true)
        try await exercise("blur", initial: frame) { frame, tick in
            frame.photoCornerPercent = Double(tick) * 0.4
        }
    }

    func testBorderUpdatesOverBlurredBackground() async throws {
        var frame = Frame.signature
        frame.usePhotoBackground(true)
        try await exercise("blur-border", initial: frame) { frame, tick in
            frame.setThickness(1300 + tick * 10, on: .bottom)
        }
    }

    func testReleaseRequiresFullPreviewEvenIfLastSliderValueWasDisplayed() async throws {
        let store = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await store.ingest(url, name: nil)
        let draft = Draft(Session(shot: shot, initial: .signature))
        await draft.draw()
        let original = try XCTUnwrap(draft.preview?.image)
        draft.editingChanged(true)
        draft.change { $0.photoCornerPercent = 12 }
        await draft.draw()
        let intermediate = try XCTUnwrap(draft.preview?.image)
        XCTAssertLessThan(intermediate.width, original.width)
        XCTAssertEqual(draft.rendered, draft.frame)
        draft.editingChanged(false)
        draft.requestExport()
        XCTAssertFalse(draft.ready)
        XCTAssertFalse(draft.exporting)
        await draft.draw()
        XCTAssertTrue(draft.ready)
        XCTAssertTrue(draft.exporting)
        XCTAssertEqual(draft.preview?.image.width, original.width)
        XCTAssertEqual(draft.preview?.image.height, original.height)
    }

    func testExportCommitsInterruptedSliderAndWakesIdlePreview() async throws {
        let store = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await store.ingest(url, name: nil)
        let draft = Draft(Session(shot: shot, initial: .signature))
        await draft.draw()
        let original = draft.frame
        let job = Task { await draft.updatePreview() }
        defer { job.cancel() }
        draft.editingChanged(true)
        draft.change { $0.photoCornerPercent = 25 }
        try await waitUntil { draft.rendered == draft.frame }
        XCTAssertFalse(draft.ready)
        draft.requestExport()
        try await waitUntil { draft.exporting }
        XCTAssertTrue(draft.ready)
        draft.editingChanged(false)
        draft.undo()
        XCTAssertEqual(draft.frame, original)
    }

    private func waitUntil(_ completed: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !completed() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertTrue(completed())
    }

    private func exercise(_ label: String, initial: Frame, change: (inout Frame, Int) -> Void) async throws {
        let store = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await store.ingest(url, name: nil)
        let draft = Draft(Session(shot: shot, initial: initial))
        await draft.draw()
        XCTAssertTrue(draft.ready)

        let job = Task { await draft.updatePreview() }
        defer { job.cancel() }

        var last = draft.rendered
        var lastImage = draft.preview?.image
        var updates = 0
        var first = Duration.zero
        draft.editingChanged(true)
        let start = ContinuousClock.now
        for tick in 1...100 {
            draft.change { change(&$0, tick) }
            try await Task.sleep(for: .milliseconds(12))
            if draft.rendered != last, let image = draft.preview?.image, image !== lastImage {
                if updates == 0 { first = start.duration(to: .now) }
                updates += 1
                last = draft.rendered
                lastImage = image
            }
        }
        let released = ContinuousClock.now
        draft.editingChanged(false)
        draft.requestExport()
        try await waitUntil { draft.exporting }
        let settled = released.duration(to: .now)
        print("PREVIEW_METRIC \(label) updates=\(updates)/100 first=\(first) drag=\(start.duration(to: released)) settle=\(settled)")
        // Allow for varying simulator load. A stalled preview only renders after release.
        XCTAssertGreaterThanOrEqual(updates, 15)
        XCTAssertTrue(draft.ready)
        XCTAssertTrue(draft.exporting)
        XCTAssertEqual(draft.rendered, draft.frame)
        let final = try XCTUnwrap(draft.preview)
        let reference = try await Painter(shot).draw(draft.frame)
        XCTAssertEqual(final.image.width, reference.image.width)
        XCTAssertEqual(final.image.height, reference.image.height)
        XCTAssertEqual(final.rectangles, reference.rectangles)
        XCTAssertEqual(final.conflicts, reference.conflicts)
        let pixels = try XCTUnwrap(final.image.dataProvider?.data)
        let expected = try XCTUnwrap(reference.image.dataProvider?.data)
        XCTAssertTrue(CFEqual(pixels, expected))
        draft.undo()
        XCTAssertEqual(draft.frame, initial)
    }
}
