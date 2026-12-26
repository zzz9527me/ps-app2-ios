import Foundation
import CoreGraphics
import XCTest
import PhotoDomain
import ImageCore
@testable import NikonPhoto

@MainActor final class BatchTemplatesContractTests: XCTestCase {
    func testTwentyPhotoMixedBatchAndRetry() async throws {
        guard Vault.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path) else {
            return XCTFail("Fixtures must use temporary storage")
        }
        let vault = try await Vault.open()
        var plan = BatchPlan(name: "手记")
        var images = [UUID: CGImage]()
        let format = [(160,90), (120,180), (120,120), (180,120)]
        var originals = [URL]()
        defer { for url in originals { try? FileManager.default.removeItem(at: url) } }
        for i in 0..<20 {
            let (w,h) = format[i % 4]
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setFillColor(red: CGFloat(i)/21, green: 0.4, blue: 0.2, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            originals.append(url)
            try Studio.write(try XCTUnwrap(ctx.makeImage()), to: url, jpegQuality: nil, metadataFrom: nil)
            let (shot, _) = try await vault.ingest(url, name: "目标 \(i)")
            var frame = FramePresets.choices(for: shot)[1].frame
            if i == 16 || i == 17 {
                var mark = Mark(kind: .icon, body: "★")
                mark.x = 0
                frame.layers = [mark]
            }
            if i >= 18 { try await vault.delete(shot) }
            var row = BatchTarget(shot: shot, frame: frame)
            do {
                let (next, image) = try await row.preview()
                row = next
                images[row.id] = image
            } catch { row.state = .failed }
            plan.rows.append(row)
        }
        let before = try await vault.catalog()
        XCTAssertTrue(before.designs.isEmpty)
        XCTAssertEqual(plan.count(.ready), 16)
        XCTAssertEqual(plan.count(.conflict), 2)
        XCTAssertEqual(plan.count(.failed), 2)
        XCTAssertEqual(plan.count(.skipped), 0)
        plan.confirmed = true
        let originalPlan = plan
        for i in plan.rows.indices where plan.rows[i].state == .ready {
            plan = try await vault.create(plan, index: i, image: XCTUnwrap(images[plan.rows[i].id]))
        }
        let partial = try await vault.catalog()
        XCTAssertEqual(partial.designs.count, 16)
        XCTAssertEqual(partial.batches.first?.count(.created), 16)
        let snapshot = try XCTUnwrap(partial.batches.first)
        XCTAssertEqual(snapshot.rows.map(\.id), plan.rows.map(\.id))
        plan = snapshot
        for i in 16..<20 {
            if i >= 18 { _ = try await vault.ingest(originals[i], name: nil) }
            else { plan.rows[i].frame.layers[0].x = 50 }
            let (ready, image) = try await plan.rows[i].preview()
            plan.rows[i] = ready
            plan = try await vault.create(plan, index: i, image: image)
        }
        _ = try await vault.create(originalPlan, index: 0, image: XCTUnwrap(images[plan.rows[0].id]))
        let final = try await vault.catalog()
        XCTAssertEqual(final.designs.count, 20)
        XCTAssertEqual(Set(final.designs.compactMap(\.source)).count, 20)
        XCTAssertTrue(partial.designs.allSatisfy { final.designs.contains($0) })
        XCTAssertEqual(final.batches.first?.count(.created), 20)
        XCTAssertEqual(plan.outstanding, 0)
        try await vault.storeBatch(plan, remove: true)
        for item in final.designs { try await vault.delete(item) }
        for shot in final.shots { try await vault.delete(shot) }
    }
}
