import XCTest
import Foundation
import PhotoDomain
import ImageCore
@testable import NikonPhoto

@MainActor final class StudioWorkflowTests: XCTestCase {
    func testRecoveryRevisionsAndManualSaveAreIsolated() async throws {
        let vault = try await Vault.open()
        var originals: [Design] = []
        for i in 0..<10 {
            let project = Design(name: "记录 \(i)", source: "shot-\(i)", frame: Frame(), ratio: 1)
            try await vault.save(project, image: nil)
            originals.append(project)
            var latest = Recovery(id: project.id, source: "shot-\(i)", name: project.name,
                                  frame: .signature, revision: 2)
            latest.frame.layers[0].body = "改动 \(i)"
            try await vault.autosave(latest)
            var stale = latest
            stale.revision = 1
            stale.frame = .bare
            do { try await vault.autosave(stale); XCTFail("Accepted a stale write") } catch {}
            var invalid = latest
            invalid.revision = 3
            invalid.frame.layers[0].size = .nan
            do { try await vault.autosave(invalid); XCTFail("Accepted an invalid draft") } catch {}
            let catalog = try await vault.catalog()
            XCTAssertTrue(catalog.designs.contains(project))
            XCTAssertEqual(catalog.recoveries.first { $0.id == project.id }, latest)
        }
        let new = Recovery(id: UUID(), source: "new", name: "新设计", frame: .bare, revision: 1)
        try await vault.autosave(new)
        try await vault.discard(new.id)
        try await vault.discard(originals[0].id)
        var save = originals[1]
        save.frame = .signature
        try await vault.save(save, image: nil, clearing: save.id)
        let result = try await vault.catalog()
        XCTAssertEqual(result.recoveries.count, 8)
        XCTAssertTrue(result.designs.contains(originals[0]))
        XCTAssertTrue(result.designs.contains(save))
        XCTAssertFalse(result.recoveries.contains { $0.id == save.id || $0.id == new.id })
    }

    func testTemplateMetadataAndOlderProjectDecoding() async throws {
        let vault = try await Vault.open()
        let item = Design(name: "光", source: nil, frame: .signature, ratio: 1.5)
        let old = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(Design.self, from: old)
        XCTAssertNil(decoded.category)
        XCTAssertNil(decoded.lastUsed)
        try await vault.save(decoded, image: nil)
        var copy = decoded.duplicate()
        copy.category = "山水"
        copy.starred = true
        try await vault.save(copy, image: nil)
        let project = Design(name: "影", source: "p", frame: copy.frame, ratio: 1.5)
        try await vault.save(project, image: nil, using: copy.id)
        try await vault.delete(project)
        let result = try await vault.catalog()
        XCTAssertTrue(result.designs.contains(decoded))
        XCTAssertNotEqual(decoded.id, copy.id)
        let used = try XCTUnwrap(result.designs.first { $0.id == copy.id })
        XCTAssertNotNil(used.lastUsed)
        XCTAssertEqual(used.category, "山水")
        XCTAssertEqual(used.starred, true)
    }

    func testImportHistoryIsIndependentOfFiles() async throws {
        let vault = try await Vault.open()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await vault.ingest(url, name: "J.jpg")
        let pending = ImportReceipt.Entry(id: UUID(), name: "J.jpg", shotID: nil, result: "等待导入", copied: false)
        var receipt = ImportReceipt(fromPhotos: false, album: true, items: [pending])
        try await vault.record(receipt)
        receipt.items[0].shotID = shot.id
        receipt.items[0].result = "已入库，相册未确认。"
        try await vault.record(receipt)
        let catalog = try await vault.catalog()
        XCTAssertEqual(catalog.imports, [receipt])
        XCTAssertEqual(receipt.stored, 1)
        XCTAssertEqual(receipt.copies, 0)
        try await vault.record(receipt, remove: true)
        let after = try await vault.catalog()
        XCTAssertTrue(after.imports.isEmpty)
        XCTAssertTrue(after.shots.contains(shot))
        XCTAssertEqual(try Data(contentsOf: shot.original), try Data(contentsOf: url))
        try await vault.delete(shot)
    }
}
