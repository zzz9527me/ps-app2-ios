import XCTest
import ImageCore
import CoreImage
import CoreGraphics
import CryptoKit
import PhotoDomain
@testable import NikonPhoto

@MainActor final class CameraTrialTests: XCTestCase {
    func testSimulatorRawPipelineOnPinnedZ50Files() async throws {
        let bundle = Bundle(for: CameraTrialTests.self)
        let vault = try await Vault.open()
        var count = 0
        for mode in ["lossless","he-star","he"] {
            guard let sample = bundle.url(forResource: mode+"-sample", withExtension: "dat") else { continue }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".NEF")
            defer { try? FileManager.default.removeItem(at: url) }
            try FileManager.default.copyItem(at: sample, to: url)
            let digest = SHA256.hash(data: try Data(contentsOf: url))
            guard CIRAWFilter(imageURL: url)?.outputImage != nil else {
                XCTAssertThrowsError(try Studio.info(url, allowRaw: true))
                print("TRIAL iOS system decoder unavailable for \(mode)")
                continue
            }
            let (shot, _) = try await vault.ingest(url, name: mode+".NEF", expectedFormat: "NEF", allowRaw: true)
            XCTAssertEqual(shot.info.width, 5568)
            XCTAssertEqual(shot.original.pathExtension, "nef")
            let draft = Draft(Session(shot: shot))
            draft.change { $0.rawExposure = -0.7 }
            await draft.draw()
            XCTAssertTrue(draft.ready)
            let project = Design(name: mode, source: shot.id, frame: draft.frame, ratio: 1.5)
            try await vault.save(project, image: nil)
            let reopened = try await vault.catalog()
            XCTAssertEqual(reopened.designs.first(where: { $0.id == project.id })?.frame.rawExposure, -0.7)
            let output = try await draft.painter.export(draft.frame, options: OutputOptions(width: 1200))
            defer { try? FileManager.default.removeItem(at: output) }
            XCTAssertEqual(try Studio.info(output).width, 1200)
            XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: shot.original)), digest)
            try await vault.delete(project)
            try await vault.delete(shot)
            count += 1
            print("TRIAL iOS verified \(mode) import project exposure export original")
        }
        if count == 0 { throw XCTSkip("No decodable external camera samples on this host") }
    }

    func testRejectsMislabelledRawAndMismatchedCardObjectWithoutPublishing() async throws {
        let vault = try await Vault.open()
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let original = try Data(contentsOf: source)
        let thumb = try XCTUnwrap(Studio.cameraThumbnail(original))
        XCTAssertLessThanOrEqual(thumb.width, 384)
        XCTAssertNil(Studio.cameraThumbnail(Data([0,1,2])))
        for (name, expected) in [("Z.NEF",nil as String?), ("Z.HIF","HEIF")] {
            do {
                _ = try await vault.ingest(source, name: name, expectedFormat: expected, allowRaw: true)
                XCTFail("File type mismatch should stop import")
            } catch is StudioError {}
        }
        let catalog = try await vault.catalog()
        XCTAssertTrue(catalog.shots.isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), original)
        let corrupt = Vault.directory.appendingPathComponent(UUID().uuidString + ".nef")
        defer { try? FileManager.default.removeItem(at: corrupt) }
        try Data([0x49,0x49,0x2a,0,8,0,0,0,1]).write(to: corrupt)
        XCTAssertThrowsError(try Studio.info(corrupt, allowRaw: true))
        XCTAssertThrowsError(try Studio.decode(corrupt, limit: 120, rawExposure: 1))
    }

    func testScriptedTransferBecomesEditablePhotoAndDeduplicates() async throws {
        let vault = try await Vault.open()
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let (shot, _) = try await vault.ingest(source, name: "DSC_0101.JPG", expectedFormat: "JPEG", allowRaw: true)
        let (next, duplicate) = try await vault.ingest(source, name: "DSC_0102.JPG", expectedFormat: "JPEG")
        XCTAssertTrue(duplicate)
        XCTAssertEqual(shot.id, next.id)
        let draft = Draft(Session(shot: shot))
        await draft.draw()
        XCTAssertTrue(draft.ready)
        try await vault.delete(shot)
    }
}
