import XCTest
import ImageCore
import PhotoDomain
@testable import NikonPhoto

@MainActor final class CameraTrialTests: XCTestCase {
    func testRejectsMislabelledRawAndMismatchedCardObjectWithoutPublishing() async throws {
        let vault = try await Vault.open()
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"))
        let original = try Data(contentsOf: source)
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
