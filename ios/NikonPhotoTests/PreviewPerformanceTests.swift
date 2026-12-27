import XCTest
import PhotoDomain
import Foundation
@testable import NikonPhoto

// Mirror the editor's existing task identity and entry point for the baseline run.
private extension Draft {
    var previewRequest: Frame? { frame }
    func updatePreview() async { await draw() }
}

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

    private func exercise(_ label: String, initial: Frame, change: (inout Frame, Int) -> Void) async throws {
        let store = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await store.ingest(url, name: nil)
        let draft = Draft(Session(shot: shot, initial: initial))
        await draft.updatePreview()
        XCTAssertTrue(draft.ready)

        // Reproduce SwiftUI task(id:) cancellation when the observed input changes.
        var previous = draft.previewRequest
        var job: Task<Void, Never>?
        defer { job?.cancel() }
        func refresh() {
            let next = draft.previewRequest
            guard previous != next else { return }
            previous = next
            job?.cancel()
            job = Task { await draft.updatePreview() }
        }

        var last = draft.rendered
        var lastImage = draft.preview?.image
        var updates = 0
        var first = Duration.zero
        draft.editingChanged(true)
        let start = ContinuousClock.now
        for tick in 1...100 {
            draft.change { change(&$0, tick) }
            refresh()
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
        refresh()
        draft.requestExport()
        await job?.value
        let settled = released.duration(to: .now)
        print("PREVIEW_METRIC \(label) updates=\(updates)/100 first=\(first) drag=\(start.duration(to: released)) settle=\(settled)")
        // Allow for varying simulator load. A stalled preview only renders after release.
        XCTAssertGreaterThanOrEqual(updates, 3)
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
