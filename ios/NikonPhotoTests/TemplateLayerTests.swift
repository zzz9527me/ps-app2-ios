import Foundation
import CoreGraphics
import ImageIO
import XCTest
import PhotoDomain
import ImageCore
@testable import NikonPhoto

@MainActor final class TemplateLayerTests: XCTestCase {
    private func fixture(_ store: Vault, number: Int, metadata: Bool = true) async throws -> Shot {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 800, height: 500, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0.2, green: CGFloat(number) / 10, blue: 0.65, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 500))
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        let exif: [CFString: Any] = [
            kCGImagePropertyExifLensModel: "NIKKOR \(number)0mm",
            kCGImagePropertyExifDateTimeOriginal: "2025:03:0\(number) 11:15:32",
            kCGImagePropertyExifISOSpeedRatings: [number * 100],
            kCGImagePropertyExifFNumber: 2.8
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: number == 1 ? "NIKON Z 8" : "SONY ILCE-7"],
            kCGImagePropertyExifDictionary: exif
        ]
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), metadata ? properties as CFDictionary : nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let (shot, _) = try await store.ingest(url, name: "shot-\(number).jpg")
        return shot
    }

    func testTemplateFieldsFollowSingleBatchAndMissingMetadata() async throws {
        let vault = try await Vault.open()
        let first = try await fixture(vault, number: 1)
        let second = try await fixture(vault, number: 2)
        let missing = try await fixture(vault, number: 3, metadata: false)
        let original = try Data(contentsOf: second.original)
        var frame = Frame()
        frame.setThickness(4000, on: .bottom)
        let source = Draft(Session(shot: first, initial: frame))
        for (index, field) in PhotoField.insertable.enumerated() {
            source.add(.text, body: "", field: field)
            source.modify {
                $0.size = 2.5
                $0.x = 50
                $0.y = 12 + Double(index) * 18
                if field == .fileName { $0.bandPosition = .topRight }
            }
        }
        source.add(.text, body: first.info.camera)
        source.modify { $0.size = 2; $0.bandPosition = .bottomLeft }
        await source.draw()
        XCTAssertTrue(source.ready)
        let template = Design(name: "相机信息", source: nil, frame: source.frame, ratio: 1.6)
        try await vault.save(template, image: source.preview?.image)
        let catalog = try await vault.catalog()
        let saved = try XCTUnwrap(catalog.designs.first { $0.id == template.id })
        XCTAssertTrue(saved.frame.layers.prefix(5).allSatisfy { $0.body.isEmpty })
        XCTAssertEqual(saved.frame.layers.last?.body, "NIKON Z 8")
        let target = Draft(Session(shot: second))
        target.apply(saved)
        await target.draw()
        XCTAssertTrue(target.ready)
        let expected = ["shot-2.jpg", "SONY ILCE-7", "NIKKOR 20mm", second.info.exposure, "2025:03:02", "NIKON Z 8"]
        XCTAssertTrue(second.info.exposure.contains("ISO 200"))
        XCTAssertEqual(target.frame.layers.map(\.body), expected)
        XCTAssertEqual(target.frame.layers.first?.bandPosition, .topRight)
        let file = try await target.painter.export(target.frame, options: OutputOptions(width: 800))
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try Studio.info(file).height, 700)
        let project = Design(name: "应用后", source: second.id, frame: target.frame, ratio: 1.6)
        try await vault.save(project, image: target.preview?.image)
        let updated = try await vault.catalog()
        XCTAssertEqual(updated.designs.first { $0.id == project.id }?.frame, target.frame)
        target.cancelTemplate()
        XCTAssertEqual(target.frame, Frame())
        let (row, _) = try await BatchTarget(shot: second, frame: saved.frame).preview()
        XCTAssertEqual(row.frame.layers.map(\.body), expected)
        XCTAssertEqual(row.state, .ready)
        let (empty, _) = try await BatchTarget(shot: missing, frame: saved.frame).preview()
        XCTAssertEqual(empty.state, .ready)
        XCTAssertTrue(empty.detail.contains("镜头"))
        XCTAssertEqual(empty.frame.layers.filter(\.isMissingPhotoInfo).count, 4)
        XCTAssertEqual(empty.frame.layers.map(\.body), ["shot-3.jpg", "", "", "", "", "NIKON Z 8"])
        let restored = empty.frame.templateSnapshot.applyingPhotoInfo(second.info, fileName: second.name)
        XCTAssertEqual(restored.layers.map(\.body), expected)
        XCTAssertEqual(try Data(contentsOf: second.original), original)
        XCTAssertEqual(source.frame.layers.first?.body, first.name)

        let oldPresets = FramePresets.choices(for: first)
        for (old, new) in zip(oldPresets, FramePresets.choices(for: second)) {
            let rebound = old.frame.templateSnapshot.applyingPhotoInfo(second.info, fileName: second.name)
            XCTAssertEqual(rebound.layers.map(\.body), new.frame.layers.map(\.body), old.name)
            XCTAssertEqual(rebound.layers.map(\.kind), new.frame.layers.map(\.kind), old.name)
        }
    }

    func testBandAlignmentReflowsAndManualPositionStartsAtVisibleCenter() async throws {
        let vault = try await Vault.open()
        let shot = try await fixture(vault, number: 2)
        var initial = Frame()
        initial.linked = true
        initial.setThickness(2500, on: .bottom)
        let draft = Draft(Session(shot: shot, initial: initial))
        draft.add(.text, body: "A")
        draft.modify { $0.alignment = 0; $0.bandPosition = .right }
        for text in ["A", "A longer caption"] {
            draft.modify { $0.editText(text) }
            await draft.draw()
            let mark = try XCTUnwrap(draft.mark)
            let box = try XCTUnwrap(draft.preview?.rectangles[mark.id])
            XCTAssertEqual(box.maxX, draft.layout.canvas.maxX - 10, accuracy: 0.01)
            XCTAssertEqual(box.midY, draft.layout.band(.bottom).midY, accuracy: 0.01)
            XCTAssertEqual(mark.alignment, 0)
        }
        let x = draft.positionBinding(\.x).wrappedValue
        XCTAssertGreaterThan(x, 60)
        draft.positionBinding(\.y).wrappedValue = 65
        XCTAssertNil(draft.mark?.bandPosition)
        XCTAssertEqual(try XCTUnwrap(draft.mark?.x), x, accuracy: 0.01)
        draft.undo()
        XCTAssertEqual(draft.mark?.bandPosition, .right)
        draft.undo(true)
        XCTAssertEqual(draft.mark?.y, 65)
        draft.add(.icon, body: CameraEmblem.nikon.rawValue)
        draft.modify { $0.side = .left; $0.rotation = -90; $0.bandPosition = .top }
        await draft.draw()
        XCTAssertTrue(draft.ready)
        let icon = try XCTUnwrap(draft.mark)
        let rect = try XCTUnwrap(draft.preview?.rectangles[icon.id])
        let strip = draft.layout.band(.left)
        XCTAssertTrue(strip.contains(rect))
        XCTAssertEqual(rect.minY, strip.minY + 10, accuracy: 0.01)
        XCTAssertEqual(rect.midX, strip.midX, accuracy: 0.01)
        let free = draft.freePosition(icon)
        XCTAssertNil(free.bandPosition)
        XCTAssertEqual(Studio.bounds(free, layout: draft.layout).midY, rect.midY, accuracy: 0.01)
    }
}
