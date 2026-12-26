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
        XCTAssertEqual(Set(choices.map(\.name)).count, 64)
        XCTAssertEqual(Set(choices.map(\.presetKey)).count, 64)
        XCTAssertEqual(choices.prefix(14).filter { $0.frame.backdrop != nil }.count, 2)
        XCTAssertEqual(choices.compactMap(\.frame.motif), FrameMotif.allCases)
        XCTAssertEqual(choices.filter { $0.matchesPreset("取色 色卡") }.count, 5)
        XCTAssertEqual(choices.filter { $0.matchesPreset("胶带") }.first?.name, "胶带时光")
        for g in FramePresets.groups.prefix(10) {
            XCTAssertEqual(choices.filter { $0.category == g }.count, 5)
        }
        let encoded = try JSONEncoder().encode(choices)
        XCTAssertEqual(try JSONDecoder().decode([Design].self, from: encoded), choices)
        XCTAssertEqual(Set(choices.compactMap(\.category)), Set(FramePresets.groups))
        for (index, design) in choices.enumerated() {
            let batch = FramePresets.chosenFrame(index, for: shot)
            XCTAssertEqual(batch.motif, design.frame.motif)
            XCTAssertEqual(batch.layers.map(\.body), design.frame.layers.map(\.body))
            XCTAssertEqual(batch.layout(2400,1600).canvas, design.frame.layout(2400,1600).canvas)
            for (w,h) in [(2400,1600), (1600,2400), (1200,1200), (900,1600), (3600,1200)] {
                let layout = design.frame.layout(w,h)
                XCTAssertTrue(Studio.issues(design.frame, layout: layout).isEmpty, "\(design.name) \(w)x\(h)")
            }
        }
        let draft = Draft(Session(shot: shot))
        for design in choices.dropFirst(14) {
            let output = try await draft.painter.export(design.frame, options: OutputOptions(jpeg: false, width: 360))
            defer { try? FileManager.default.removeItem(at: output) }
            XCTAssertEqual(try Studio.info(output).width, 360)
        }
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
