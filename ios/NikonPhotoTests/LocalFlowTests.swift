import XCTest
import SwiftData
import PhotoDomain
import Foundation
@testable import NikonPhoto

@MainActor final class LocalFlowTests: XCTestCase {
    func testImportOriginalAndIndependentProject() async throws {
        guard Vault.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path) else {
            XCTFail("Tests must use a temporary directory")
            return
        }
        let store = try await Vault.open()
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let original = try Data(contentsOf: source)
        let (shot, _) = try await store.ingest(source, name: "测试.jpg")
        XCTAssertTrue(shot.info.width == 2400 && shot.info.height == 1600)
        XCTAssertEqual(try Data(contentsOf: shot.original), original)
        let (same, duplicate) = try await store.ingest(source, name: "另一名称.jpg")
        XCTAssertTrue(duplicate)
        XCTAssertEqual(shot.id, same.id)
        let editor = Draft(Session(shot: shot, initial: .signature))
        await editor.draw()
        XCTAssertTrue(editor.ready)
        for builtIn in FramePresets.choices(for: shot) {
            let proposed = try await editor.painter.draw(builtIn.frame, maxPixels: 420)
            XCTAssertTrue(proposed.conflicts.isEmpty, builtIn.name)
        }
        var note = PhotoDomain.Recipe()
        note.name = "晚霞"
        note.cover = shot.id
        try await store.save(note)
        let notes = try await store.catalog()
        XCTAssertEqual(notes.recipes.first, note)
        try await store.save(note, remove: true)
        let removed = try await store.catalog()
        XCTAssertTrue(removed.recipes.isEmpty)
        let project = Design(name: "测试相框", source: shot.id, frame: editor.frame, ratio: 1.5)
        try await store.save(project, image: editor.preview?.image)
        let saved = try await store.catalog()
        XCTAssertTrue(saved.designs.contains(project))
        let options = OutputOptions(width: 900)
        let file = try await editor.painter.export(editor.frame, options: options)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNotEqual(file, shot.original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: shot.original), original)
        try await store.delete(shot)
        let orphan = try await store.catalog()
        XCTAssertFalse(orphan.shots.contains(shot))
        XCTAssertTrue(orphan.designs.contains(project))
        let (restored, _) = try await store.ingest(source, name: nil)
        XCTAssertEqual(restored.id, project.source)
        XCTAssertEqual(try Data(contentsOf: source), original)
        try await store.delete(project)
        try await store.delete(restored)
    }

    func testContinuousEditsUseOneHistoryStep() async throws {
        guard Vault.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path) else {
            XCTFail("Tests must use a temporary directory")
            return
        }
        let store = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await store.ingest(url, name: nil)
        let draft = Draft(Session(shot: shot))
        let initial = draft.frame
        draft.editingChanged(true)
        for i in 1...40 { draft.change { $0.setThickness(i*10, on: .top) } }
        draft.change { $0.setThickness(1400, on: .top) }
        draft.editingChanged(false)
        XCTAssertTrue(draft.history.canUndo)
        draft.undo()
        XCTAssertTrue(draft.frame == initial)
        XCTAssertFalse(draft.history.canUndo)
        draft.undo(true)
        XCTAssertEqual(draft.frame[.top].thickness, 1400)
        draft.add(.text, body: "光影")
        let withMark = draft.frame
        let preset = try XCTUnwrap(FramePresets.choices(for: shot).first)
        draft.apply(preset)
        XCTAssertEqual(draft.frame, preset.frame)
        draft.cancelTemplate()
        XCTAssertEqual(draft.frame, withMark)
        draft.undo()
        XCTAssertTrue(draft.frame.layers.isEmpty)
        try await store.delete(shot)
    }
}
