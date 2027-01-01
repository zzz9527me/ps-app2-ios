import Foundation
import Testing
@testable import PhotoDomain

private actor Replay: CameraPipe {
    var bytes: Data
    var commands = [Data]()
    init(_ bytes: Data) { self.bytes = bytes }
    func write(_ data: Data) async throws { commands.append(data) }
    func read(_ count: Int) async throws -> Data {
        guard bytes.count >= count else { throw CameraError() }
        defer { bytes.removeFirst(count) }
        return Data(bytes.prefix(count))
    }
    nonisolated func cancel() {}
}
private func reply(_ id: UInt32, _ body: Data? = nil) -> Data {
    let tx = PTP.le(id)
    var result = Data()
    if let body {
        result.append(PTP.packet(9, tx + PTP.le(UInt64(body.count))))
        result.append(PTP.packet(10, tx + body.prefix(1)))
        result.append(PTP.packet(12, tx + body.dropFirst()))
    }
    return result + PTP.packet(7, Data([1,32]) + tx)
}
private func camera(_ model: String) -> Data {
    var body = Data(repeating: 0, count: 11)
    body.append(PTP.le(UInt32(PTPOperation.allCases.count)))
    for op in PTPOperation.allCases { body.append(PTP.le(op.rawValue)) }
    body.append(Data(repeating: 0, count: 16))
    for s in ["NIKON CORPORATION", model, "1.01", "12345678"] { body.append(PTP.string(s)) }
    return body
}

@Test func scriptedCameraTransfersOnceAndRejectsChangedObjects() async throws {
    let card = Data([1,0,0,0, 1,0,1,0])
    var info = Data([1,0,1,0, 1,56, 0,0, 5,0,0,0]) + Data(repeating: 0, count: 40)
    info.append(PTP.string("Z.JPG"))
    info.append(PTP.string("20261226T100000"))
    let pixels = Data([1,2,3,4,5])
    let ack = PTP.packet(2, PTP.le(UInt32(51)) + Data(repeating: 0, count: 22))
    for changed in [false,true] {
        // Transactions: OpenSession, GetDeviceInfo, GetStorageIDs,
        // GetObjectHandles, GetObjectInfo, then two verification reads before
        // GetPartialObject and one verification read after the transfer.
        var input = ack + reply(1) + reply(2, camera("NIKON Z50II")) + reply(3, card)
        input += reply(4, Data([1,0,0,0, 9,0,0,0])) + reply(5, info)
        input += reply(6, card) + reply(7, info) + reply(8, pixels)
        input += reply(9, changed ? info + Data([1]) : info)
        let pipe = Replay(input)
        let event = Replay(PTP.packet(4) + PTP.packet(PTP.pong) + PTP.packet(13) + PTP.packet(8,Data([5,64,0,0,0,0,1,0,1,0])))
        let session = CameraSession(command: pipe, events: event)
        let device = try await session.connect(id: UUID())
        #expect(device.suffix == "5678")
        let count = try await session.browse()
        #expect(count == 1)
        let page = try await session.next()
        let item = try #require(page.first)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        if changed {
            await #expect(throws: CameraError.self) { try await session.fetch(item, to: file) { _ in } }
            #expect(!FileManager.default.fileExists(atPath: file.path))
        } else {
            try await session.fetch(item, to: file) { _ in }
            #expect(try Data(contentsOf: file) == pixels)
        }
        #expect(await event.commands.first == PTP.packet(3, PTP.le(UInt32(51))))
        await #expect(throws: CameraError.self) { try await session.monitorStorage() }
        #expect(await event.commands.last == PTP.packet(14))
        await #expect(throws: CameraError.self) { try await session.next() }
    }
    #expect(throws: CameraError.self) { try PTPDevice(camera("Z50")) }
}
