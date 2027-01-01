import Foundation
import XCTest
import PhotoDomain
@testable import NikonPhoto

private final class ControlResponse: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url else { return }
        let name = url.deletingPathExtension().lastPathComponent
        let data = ControlResponse.payload()
        let response = HTTPURLResponse(url: url, statusCode: name == "redirect" ? 302 : 200, httpVersion: nil,
            headerFields: ["Content-Type":name == "login" ? "text/html" : "application/octet-stream",
                           "Content-Length":String(data.count + (name == "incomplete" ? 9 : 0))])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    static func payload() -> Data {
        func be(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
        var bytes = Data([78,67,80,0]) + be(256) + be(4) + Data("0310".utf8)
        for id in 2...32 {
            let body = id == 2 ? Data("Test".utf8) + Data(repeating:0,count:16) : Data(repeating: 1, count: id == 31 ? 28 : id == 32 ? 20 : 2)
            bytes.append(be(id*256))
            bytes.append(be(body.count))
            bytes.append(body)
        }
        bytes.append(be(0))
        return bytes
    }
}

@MainActor final class ControlLibraryTests: XCTestCase {
    func testBundledTonalCatalogContainsValidCameraPayloads() throws {
        let catalog = TonalRecipeCollection.bundled
        XCTAssertEqual(catalog.count, 121)
        XCTAssertEqual(catalog.presets.count, 121)
        XCTAssertTrue(catalog.presets.allSatisfy(\.availableForCamera))
        XCTAssertTrue(catalog.presets.contains(where: { $0.id == "soft-portrait" && $0.name == "柔和人像" }))
        XCTAssertEqual(Set(catalog.presets.compactMap { $0.wirePayload?.count }), [614])
    }

    func testDownloadAcceptsOnlyCompletePinnedOriginAndValidContent() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ControlResponse.self]
        let good = ControlFile.global.appendingPathComponent("test.NP3")
        let value = try await ControlDownload.get(good, configuration: config)
        XCTAssertEqual(value.bytes, ControlResponse.payload())
        XCTAssertEqual(value.origin, good.host)
        for path in ["login.NP3","redirect.NP3","incomplete.NP3"] {
            do {
                _ = try await ControlDownload.get(ControlFile.global.appendingPathComponent(path), configuration: config)
                XCTFail("Bad response accepted")
            } catch {}
        }
    }

    func testIndependentFileRoundTripAndCardDoesNotOverwrite() async throws {
        let vault = try await Vault.open()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("trial.NP3")
        let bytes = ControlResponse.payload()
        try bytes.write(to: file)
        let imported = try await vault.localControl(file)
        try await vault.addControl(imported)
        do { try await vault.addControl(imported); XCTFail("duplicate") } catch {}
        let stored = try await vault.catalog()
        XCTAssertEqual(stored.controls, [imported])
        do { _ = try await vault.exportControl(imported, root: root); XCTFail("missing DCIM") } catch {}
        let dcim = root.appendingPathComponent("DCIM")
        try fm.createDirectory(at: dcim, withIntermediateDirectories: true)
        let sentinel = dcim.appendingPathComponent("ORIGINAL.NEF")
        try Data([42]).write(to: sentinel)
        let folder = root.appendingPathComponent("NIKON/CUSTOMPC")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let other = folder.appendingPathComponent("PICCON01.NP3")
        try Data([5]).write(to: other)
        let name = try await vault.exportControl(imported, root: root)
        XCTAssertEqual(name,"PICCON02.NP3")
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), bytes)
        XCTAssertEqual(try Data(contentsOf: other), Data([5]))
        XCTAssertEqual(try Data(contentsOf: sentinel), Data([42]))
        let exported = try await vault.catalog()
        let current = try XCTUnwrap(exported.controls.first)
        XCTAssertNil(current.checked)
        do { _ = try await vault.exportControl(current, root: root); XCTFail("duplicate export") } catch {}
        try await vault.markChecked(current)
        let checked = try await vault.catalog()
        XCTAssertNotNil(checked.controls.first?.checked)
        try await vault.removeControl(current)
        let deleted = try await vault.catalog()
        XCTAssertTrue(deleted.controls.isEmpty)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), bytes)
    }
}
