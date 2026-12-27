import Foundation
import CoreGraphics
import XCTest
import PhotoDomain
import ImageCore
@testable import NikonPhoto

@MainActor final class BatchExportTests: XCTestCase {
    private func sample() async throws -> Shot {
        let vault = try await Vault.open()
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await vault.ingest(source, name: "sample.jpg")
        return shot
    }
    private func outputFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    func testPhotoCornersSurviveRecoveryTemplateBatchAndExport() async throws {
        let vault = try await Vault.open()
        let src = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await vault.ingest(src, name: "corners.jpg")
        let original = try Data(contentsOf: shot.original)
        let draft = Draft(Session(shot: shot))
        draft.change { $0.photoCornerPercent = 12 }
        draft.editingChanged(true)
        draft.change { $0.photoCornerPercent = 19 }
        draft.change { $0.photoCornerPercent = 24.5 }
        draft.editingChanged(false)
        draft.undo()
        XCTAssertEqual(draft.frame.photoCornerPercent, 12)
        draft.undo(true)
        XCTAssertEqual(draft.frame.photoCornerPercent, 24.5)
        let recovery = Recovery(id: draft.key, source: shot.id, name: "圆角", frame: draft.frame, revision: 1)
        try await vault.autosave(recovery)
        let template = Design(name: "圆角", source: nil, frame: draft.frame, ratio: 1.5)
        try await vault.save(template, image: nil)
        let saved = try await vault.catalog()
        XCTAssertEqual(saved.recoveries.first?.frame, draft.frame)
        let stored = try XCTUnwrap(saved.designs.first { $0.id == template.id })
        let (row, image) = try await BatchTarget(shot: shot, frame: stored.frame).preview()
        XCTAssertEqual(row.frame.photoCornerPercent, 24.5)
        let batch = try await vault.create(BatchPlan(rows: [row], confirmed: true), index: 0, image: image)
        let reopened = try await vault.catalog()
        let job = BatchExport(catalog: reopened, batch: batch)
        XCTAssertEqual(job.pending.first?.project.frame, draft.frame)
        let folder = try outputFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        job.percent = 25
        job.options.jpeg = false
        await job.run(to: .folder(folder))
        let file = folder.appendingPathComponent(try XCTUnwrap(job.saved[row.id]))
        let single = try await draft.painter.export(draft.frame, options: OutputOptions(jpeg: false, width: 600))
        defer { try? FileManager.default.removeItem(at: single) }
        for url in [file, single] {
            let info = try Studio.info(url)
            XCTAssertEqual(info.dimensions, "600 × 400")
            XCTAssertEqual(info.format, "PNG")
            let decoded = try Studio.decode(url, limit: 600)
            let ctx = try XCTUnwrap(CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8,
                bytesPerRow: 2400, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: 600, height: 400))
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertEqual(pixels[3], 0)
            XCTAssertEqual(pixels[200 * 2400 + 300 * 4 + 3], 255)
        }
        XCTAssertEqual(try Data(contentsOf: shot.original), original)
    }

    func testBatchExportUsesOnlyCreatedAndCurrentProjects() async throws {
        let shot = try await sample()
        let template = Design(name: "模板", source: nil, frame: .signature, ratio: 1.5)
        let current = Design(name: "改过的项目", source: shot.id, frame: .signature, ratio: 1.5)
        let other = Design(name: "其他批次", source: shot.id, frame: Frame(), ratio: 1.5)
        let missing = Design(name: "缺少原片", source: "missing", frame: Frame(), ratio: 1.5)
        let catalog = Catalog(shots: [shot], designs: [other, template, current, missing])
        let plan = BatchPlan(rows: [
            BatchTarget(id: current.id, shot: shot, frame: Frame(), state: .created),
            BatchTarget(id: other.id, shot: shot, frame: Frame(), state: .ready),
            BatchTarget(shot: shot, frame: Frame(), state: .skipped),
            BatchTarget(shot: shot, frame: Frame(), state: .failed),
            BatchTarget(shot: shot, frame: Frame(), state: .created)
        ], confirmed: true)
        let batch = BatchExport(catalog: catalog, batch: plan)
        XCTAssertEqual(batch.unavailable, 1)
        XCTAssertEqual(batch.pending.map(\.project), [current])
        let gallery = BatchExport(catalog: catalog)
        XCTAssertTrue(gallery.pending.isEmpty)
        XCTAssertEqual(gallery.unavailable, 1)
        gallery.toggleAll()
        XCTAssertEqual(gallery.pending.map(\.project), [other, current])
        gallery.toggleAll()
        XCTAssertTrue(gallery.selected.isEmpty)
        let large = Frame().layout(12000, 8000)
        XCTAssertFalse(OutputOptions(width: 12000).fits(large))
        XCTAssertTrue(OutputOptions(width: 6000).fits(large))
        XCTAssertFalse(OutputOptions(width: 1).fits(Frame().layout(1, 65536)))
    }

    func testBatchExportWritesSeparateScaledFilesWithoutOverwriting() async throws {
        let shot = try await sample()
        let before = try Data(contentsOf: shot.original)
        let folder = try outputFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("山湖-相框.jpg")
        let sentinel = Data("keep".utf8)
        try sentinel.write(to: original)
        let a = Design(name: "山湖", source: shot.id, frame: .signature, ratio: 1.5)
        let b = Design(name: "山湖", source: shot.id, frame: Frame(), ratio: 1.5)
        let job = BatchExport(catalog: Catalog(shots: [shot], designs: [a, b]))
        job.toggleAll()
        job.percent = 50
        job.options.quality = 85
        await job.run(to: .folder(folder))
        XCTAssertEqual(job.completed, 2)
        XCTAssertEqual(job.saved.count, 2, "\(job.failures)")
        XCTAssertTrue(job.failures.isEmpty)
        XCTAssertFalse(job.running)
        XCTAssertTrue(job.pending.isEmpty)
        XCTAssertEqual(try Data(contentsOf: original), sentinel)
        let first = try Studio.info(folder.appendingPathComponent("山湖-相框-2.jpg"))
        let second = try Studio.info(folder.appendingPathComponent("山湖-相框-3.jpg"))
        XCTAssertEqual(first.format, "JPEG")
        XCTAssertEqual(first.dimensions, "1264 × 936")
        XCTAssertEqual(second.dimensions, "1200 × 800")
        XCTAssertEqual(try Data(contentsOf: shot.original), before)
        await job.run(to: .folder(folder))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
        XCTAssertEqual(job.items.map(\.project), [a, b])
    }

    func testBatchExportCancellationFailureAndRetryDoNotDuplicateSuccess() async throws {
        let shot = try await sample()
        let folder = try outputFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let other = Shot(id: UUID().uuidString, name: "lost.jpg", info: shot.info, bytes: shot.bytes)
        let restored = other.original
        guard restored.path.hasPrefix(FileManager.default.temporaryDirectory.path) else {
            return XCTFail("Only use temporary storage")
        }
        let a = Design(name: "../a:/", source: other.id, frame: .signature, ratio: 1.5)
        let b = Design(name: "b", source: shot.id, frame: Frame(), ratio: 1.5)
        let job = BatchExport(catalog: Catalog(shots: [shot, other], designs: [a, b]))
        job.toggleAll()
        job.percent = 25
        job.options.jpeg = false
        let cancelled = Task { await job.run(to: .folder(folder)) }
        cancelled.cancel()
        await cancelled.value
        XCTAssertTrue(job.stopped)
        XCTAssertTrue(job.saved.isEmpty)
        XCTAssertEqual(job.pending.count, 2)
        await job.run(to: .folder(folder))
        XCTAssertEqual(job.saved.count, 1)
        XCTAssertNotNil(job.failures[a.id])
        XCTAssertEqual(job.pending.map(\.id), [a.id])
        let intact = folder.appendingPathComponent(try XCTUnwrap(job.saved[b.id]))
        let data = try Data(contentsOf: intact)
        try FileManager.default.copyItem(at: shot.original, to: restored)
        defer { try? FileManager.default.removeItem(at: restored) }
        await job.run(to: .folder(folder))
        XCTAssertEqual(job.total, 1)
        XCTAssertTrue(job.failures.isEmpty)
        XCTAssertEqual(job.saved.count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
        XCTAssertEqual(try Data(contentsOf: intact), data)
        let name = try XCTUnwrap(job.saved[a.id])
        XCTAssertFalse(name.contains("/") || name.contains(":"))
        let output = try Studio.info(folder.appendingPathComponent(name))
        XCTAssertEqual(output.format, "PNG")
        XCTAssertEqual(output.dimensions, "632 × 468")
    }
}
