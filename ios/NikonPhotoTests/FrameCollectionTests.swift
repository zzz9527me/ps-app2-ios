import XCTest
import Foundation
import PhotoDomain
import ImageCore
@testable import NikonPhoto

@MainActor final class FrameCollectionTests: XCTestCase {
    func testPresetGeometryAndPhotographicProject() async throws {
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let original = try Data(contentsOf: source)
        let store = try await Vault.open()
        let (shot, _) = try await store.ingest(source, name: "sample.jpg")
        let choices = FramePresets.choices(for: shot)
        XCTAssertEqual(Set(choices.map(\.name)).count, 14)
        XCTAssertEqual(choices.filter { $0.frame.backdrop != nil }.count, 2)
        XCTAssertEqual(Set(choices.compactMap(\.category)), Set(FramePresets.groups))
        for design in choices {
            for (w,h) in [(2400,1600), (1600,2400), (1200,1200), (900,1600), (3600,1200)] {
                let layout = design.frame.layout(w,h)
                XCTAssertTrue(Studio.issues(design.frame, layout: layout).isEmpty, "\(design.name) \(w)x\(h)")
            }
        }
        let draft = Draft(Session(shot: shot))
        let preset = try XCTUnwrap(choices.first { $0.frame.trim == .lift })
        draft.apply(preset)
        draft.cancelTemplate()
        XCTAssertEqual(draft.frame, Frame())
        draft.change { $0.usePhotoBackground(true) }
        draft.add(.icon, body: CameraEmblem.nikonBadge.rawValue)
        draft.undo()
        XCTAssertTrue(draft.frame.layers.isEmpty)
        draft.undo(true)
        await draft.draw()
        XCTAssertTrue(draft.ready)
        let design = Design(name: "柔焦徽章", source: shot.id, frame: draft.frame, ratio: 1.5)
        try await store.save(design, image: draft.preview?.image)
        let catalog = try await store.catalog()
        XCTAssertTrue(catalog.designs.contains(design))
        for jpeg in [true, false] {
            let result = try await draft.painter.export(draft.frame, options: OutputOptions(jpeg: jpeg, width: 870))
            defer { try? FileManager.default.removeItem(at: result) }
            let info = try Studio.info(result)
            XCTAssertEqual(info.width, 870)
            XCTAssertEqual(info.height, 620)
            XCTAssertEqual(info.format, jpeg ? "JPEG" : "PNG")
        }
        XCTAssertEqual(try Data(contentsOf: shot.original), original)
    }
}
