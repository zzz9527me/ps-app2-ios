import Foundation
import Testing
@testable import PhotoDomain

private struct ScriptedCamera: Sendable {
    struct Object: Sendable {
        let format: UInt16
        let associationType: UInt16
        let name: String
        let date: String
        let bytes: [UInt8]
    }

    let objects: [UInt32:Object]
    let children: [UInt32:[UInt32]]
    let openResponse: UInt16
    let rejectPartial: Bool
    let pictureControls: [UInt32:Data]
    let activePictureControl: UInt32?

    var deviceInfo: Data {
        let operations: [UInt16] = [
            PTPOperation.open.rawValue, PTPOperation.storage.rawValue, PTPOperation.list.rawValue,
            PTPOperation.info.rawValue, PTPOperation.object.rawValue, PTPOperation.thumbnail.rawValue,
            PTPOperation.partial.rawValue, PTP.getPictureControl, PTP.setPictureControl
        ]
        var data = PTP.le(UInt16(100)) + PTP.le(UInt32(0x10000)) + PTP.le(UInt16(0))
        data += PTP.string("standard")
        data += PTP.le(UInt16(0)) + PTP.le(UInt32(operations.count))
        for operation in operations { data += PTP.le(operation) }
        for _ in 0..<4 { data += PTP.le(UInt32(0)) }
        data += PTP.string("NIKON CORPORATION") + PTP.string("NIKON Z 50_2")
        data += PTP.string("C 1.11") + PTP.string("1234567")
        return data
    }

    func objectInfo(_ object: Object) -> Data {
        var data = PTP.le(UInt32(0x00010001)) + PTP.le(object.format) + PTP.le(UInt16(0))
        data += PTP.le(UInt32(object.bytes.count)) + PTP.le(UInt16(0))
        data += Data(repeating: 0, count: 12)
        data += PTP.le(UInt32(5568)) + PTP.le(UInt32(3712)) + PTP.le(UInt32(14)) + PTP.le(UInt32(0))
        data += PTP.le(object.associationType) + PTP.le(UInt32(0)) + PTP.le(UInt32(0))
        data += PTP.string(object.name) + PTP.string(object.date)
        return data
    }

    static func z50II(openResponse: UInt16 = PTP.responseOK, rejectPartial: Bool = false,
                      pictureControls: [UInt32:Data] = [:], activePictureControl: UInt32? = nil) -> ScriptedCamera {
        let dcim: UInt32 = 10, folder: UInt32 = 100, old: UInt32 = 20
        let heif: UInt32 = 30, raw: UInt32 = 40, movie: UInt32 = 99
        let objects: [UInt32:Object] = [
            dcim: .init(format: 0x3001, associationType: 1, name: "DCIM", date: "", bytes: []),
            folder: .init(format: 0x3001, associationType: 1, name: "100NZ50", date: "", bytes: []),
            old: .init(format: 0x3801, associationType: 0, name: "DSC_0100.JPG",
                       date: "20261226T181000", bytes: Array("old-jpeg".utf8)),
            heif: .init(format: 0x3000, associationType: 0, name: "DSC_0101.HIF",
                        date: "20261226T191000", bytes: Array("new-heif".utf8)),
            raw: .init(format: 0x3000, associationType: 0, name: "DSC_0102.NEF",
                       date: "20261226T185500", bytes: Array("middle-raw".utf8)),
            movie: .init(format: 0x300D, associationType: 0, name: "DSC_0103.MOV",
                         date: "20261226T200000", bytes: Array(repeating: 1, count: 16))
        ]
        let children: [UInt32:[UInt32]] = [
            PTP.rootParent: [dcim],
            dcim: [old, folder, movie],
            folder: [heif, raw]
        ]
        return ScriptedCamera(objects: objects, children: children, openResponse: openResponse,
                              rejectPartial: rejectPartial, pictureControls: pictureControls,
                              activePictureControl: activePictureControl)
    }
}

/// In-process responder for the read-only PTP/IP surface. It exercises the real
/// CameraSession framing, transaction IDs and data packets without a camera.
private final class ScriptedPipe: CameraPipe, @unchecked Sendable {
    enum Role { case command, events }
    private let role: Role
    private let camera: ScriptedCamera
    private let lock = NSLock()
    private var input = Data()
    private var cancelled = false
    private var operations = [(PTPOperation, UInt32)]()
    private var loggedInSessions = [UInt32]()
    private var eventPackets = [UInt32]()
    private var slots: [UInt32:Data]
    private var activeControl: UInt32?
    private var vendorOperations = [UInt16]()
    private var pendingVendor: (opcode: UInt16, transaction: UInt32, parameters: [UInt32])?
    private var pendingTransfer: (transaction: UInt32, length: Int)?

    init(_ role: Role, camera: ScriptedCamera) {
        self.role = role
        self.camera = camera
        slots = camera.pictureControls
        activeControl = camera.activePictureControl
    }

    func cancel() { lock.withLock { cancelled = true } }

    func write(_ data: Data) async throws {
        guard !lock.withLock({ cancelled }) else { throw CameraError("cancelled") }
        let response = role == .events ? try eventResponse(data) : try commandResponse(data)
        lock.withLock { input.append(response) }
    }

    func read(_ count: Int) async throws -> Data {
        try lock.withLock {
            guard !cancelled, input.count >= count else { throw CameraError("scripted stream ended") }
            let result = Data(input.prefix(count))
            input.removeFirst(count)
            return result
        }
    }

    func recordedOperations() -> [PTPOperation] { lock.withLock { operations.map { $0.0 } } }
    func openedSessions() -> [UInt32] { lock.withLock { loggedInSessions } }
    func recordedEventPackets() -> [UInt32] { lock.withLock { eventPackets } }
    func recordedVendorOperations() -> [UInt16] { lock.withLock { vendorOperations } }

    private func split(_ data: Data) throws -> (UInt32, Data) {
        var reader = PTPReader(data)
        let length = Int(try reader.take(UInt32.self))
        let type = try reader.take(UInt32.self)
        guard length == data.count else { throw CameraError("invalid request length") }
        return (type, Data(data.dropFirst(8)))
    }

    private func eventResponse(_ data: Data) throws -> Data {
        let (type, body) = try split(data)
        lock.withLock { eventPackets.append(type) }
        if type == 3 {
            guard body.count == 4 else { throw CameraError("invalid event handshake") }
            return PTP.packet(4)
        }
        guard type == PTP.ping, body.isEmpty else { throw CameraError("unexpected event packet") }
        return PTP.packet(PTP.pong)
    }

    private func response(_ transaction: UInt32, code: UInt16 = PTP.responseOK,
                          parameters: [UInt32] = []) -> Data {
        var body = PTP.le(code) + PTP.le(transaction)
        for parameter in parameters { body += PTP.le(parameter) }
        return PTP.packet(7, body)
    }

    private func dataResponse(_ transaction: UInt32, payload: Data,
                              parameters: [UInt32] = []) -> Data {
        var packets = PTP.packet(9, PTP.le(transaction) + PTP.le(UInt64(payload.count)))
        if payload.isEmpty {
            packets += response(transaction, parameters: parameters)
            return packets
        }
        let first = payload.count > 3 ? payload.count / 2 : 0
        if first > 0 {
            packets += PTP.packet(10, PTP.le(transaction) + Data(payload.prefix(first)))
            packets += PTP.packet(12, PTP.le(transaction) + Data(payload.dropFirst(first)))
        } else {
            packets += PTP.packet(12, PTP.le(transaction) + payload)
        }
        packets += response(transaction, parameters: parameters)
        return packets
    }

    private func uint32Array(_ values: [UInt32]) -> Data {
        var data = PTP.le(UInt32(values.count))
        for value in values { data += PTP.le(value) }
        return data
    }

    private func commandResponse(_ data: Data) throws -> Data {
        let (type, body) = try split(data)
        if type == 1 {
            // InitCommandAck with the same 26-byte payload shape as the real replay fixture.
            return PTP.packet(2, PTP.le(UInt32(77)) + Data(repeating: 0, count: 22))
        }
        if type == 9 {
            var transfer = PTPReader(body)
            let tx = try transfer.take(UInt32.self)
            let length = Int(try transfer.take(UInt64.self))
            guard transfer.remaining == 0, length <= 4_096 else { throw CameraError("invalid data-out start") }
            lock.withLock { pendingTransfer = (tx, length) }
            return Data()
        }
        if type == 12 {
            var transfer = PTPReader(body)
            let tx = try transfer.take(UInt32.self)
            let payload = Data(body.dropFirst(4))
            let accepted = lock.withLock { () -> Bool in
                guard let waiting = pendingTransfer, waiting.transaction == tx, waiting.length == payload.count,
                      let pending = pendingVendor, pending.transaction == tx else { return false }
                pendingTransfer = nil
                pendingVendor = nil
                if pending.opcode == PTP.setPictureControl, let profile = pending.parameters.first {
                    slots[profile] = payload
                } else if pending.opcode == PTP.setDeviceProperty,
                          pending.parameters.first == UInt32(PTP.activePictureControl), payload.count >= 2 {
                    let bytes = [UInt8](payload)
                    activeControl = UInt32(bytes[0]) | UInt32(bytes[1]) << 8
                }
                return true
            }
            return response(tx, code: accepted ? PTP.responseOK : 0x201D)
        }
        guard type == 6 else { throw CameraError("unexpected packet type \(type)") }
        var reader = PTPReader(body)
        _ = try reader.take(UInt32.self)
        let raw = try reader.take(UInt16.self)
        let transaction = try reader.take(UInt32.self)
        var parameters = [UInt32]()
        while reader.remaining > 0 { parameters.append(try reader.take(UInt32.self)) }
        guard let operation = PTPOperation(rawValue: raw) else {
            lock.withLock { vendorOperations.append(raw) }
            switch raw {
            case PTP.getPictureControl:
                guard let profile = parameters.first else { return response(transaction, code: 0x201D) }
                guard let payload = lock.withLock({ slots[profile] }) else { return response(transaction, code: 0x2005) }
                return dataResponse(transaction, payload: payload)
            case PTP.setPictureControl, PTP.setDeviceProperty:
                lock.withLock { pendingVendor = (raw, transaction, parameters) }
                return Data()
            case PTP.getDeviceProperty:
                guard parameters.first == UInt32(PTP.activePictureControl), let active = lock.withLock({ activeControl }) else {
                    return response(transaction, code: 0x2005)
                }
                return dataResponse(transaction, payload: PTP.le(UInt16(active)))
            default:
                return response(transaction, code: 0x2005)
            }
        }
        lock.withLock { operations.append((operation, transaction)) }

        switch operation {
        case .open:
            lock.withLock { loggedInSessions.append(parameters.first ?? 0) }
            return response(transaction, code: camera.openResponse)
        case .close: return response(transaction)
        case .device: return dataResponse(transaction, payload: camera.deviceInfo)
        case .storage: return dataResponse(transaction, payload: uint32Array([0x00010001]))
        case .list:
            guard parameters.count == 3 else { throw CameraError("invalid list request") }
            return dataResponse(transaction, payload: uint32Array(camera.children[parameters[2]] ?? []))
        case .info:
            guard parameters.count == 1, let object = camera.objects[parameters[0]] else {
                throw CameraError("unknown object")
            }
            return dataResponse(transaction, payload: camera.objectInfo(object))
        case .partial:
            if camera.rejectPartial { return response(transaction, code: 0x2005) }
            guard parameters.count == 3, let object = camera.objects[parameters[0]] else {
                throw CameraError("invalid partial request")
            }
            let offset = Int(parameters[1]), length = Int(parameters[2])
            guard offset >= 0, length > 0, offset <= object.bytes.count else { throw CameraError("invalid range") }
            let end = min(object.bytes.count, offset + length)
            let payload = Data(object.bytes[offset..<end])
            return dataResponse(transaction, payload: payload, parameters: [UInt32(payload.count)])
        case .object:
            guard parameters.count == 1, let object = camera.objects[parameters[0]] else {
                throw CameraError("unknown object")
            }
            return dataResponse(transaction, payload: Data(object.bytes))
        case .thumbnail:
            guard parameters.count == 1, let object = camera.objects[parameters[0]] else {
                throw CameraError("unknown object")
            }
            return dataResponse(transaction, payload: Data(object.bytes))
        }
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries = [Int]()
    func append(_ value: Int) { lock.withLock { entries.append(value) } }
    var values: [Int] { lock.withLock { entries } }
}

private func connectedSession(_ camera: ScriptedCamera)
    async throws -> (CameraSession, ScriptedPipe, ScriptedPipe) {
    let command = ScriptedPipe(.command, camera: camera)
    let events = ScriptedPipe(.events, camera: camera)
    let session = CameraSession(command: command, events: events, eventSettle: .zero,
                                keepAliveInterval: .seconds(3_600))
    _ = try await session.connect(id: UUID())
    return (session, command, events)
}

private func controlWire(_ name: String, marker: UInt8) -> Data {
    var bytes = [UInt8](repeating: 0, count: PictureControlWire.fullLength)
    bytes[0] = 2
    for (index, byte) in Array(name.utf8).prefix(19).enumerated() { bytes[2 + index] = byte }
    bytes[36] = marker
    return Data(bytes)
}

@Test func connectPrimesEventChannelAndOpensSessionBeforeDeviceInfo() async throws {
    let (session, command, events) = try await connectedSession(.z50II(openResponse: PTP.responseSessionAlreadyOpen))
    defer { session.cancel() }
    #expect(Array(command.recordedOperations().prefix(2)) == [.open, .device])
    #expect(events.recordedEventPackets() == [3, PTP.ping])
    let opened = try #require(command.openedSessions().first)
    #expect((1...0x7FFF_FFFF).contains(opened))
}

@Test func browseRecursesFromRootAndReturnsNewestPhotosFirst() async throws {
    let (session, command, _) = try await connectedSession(.z50II())
    defer { session.cancel() }
    let count = try await session.browse()
    #expect(count == 3)
    let page = try await session.next()
    #expect(page.map(\.name) == ["DSC_0101.HIF", "DSC_0102.NEF", "DSC_0100.JPG"])
    #expect(page.map(\.format) == ["HEIF", "NEF", "JPEG"])
    let remaining = try await session.next()
    #expect(remaining.isEmpty)
    #expect(command.recordedOperations().contains(.list))
    #expect(!command.recordedOperations().contains(.object))
    #expect(!command.recordedOperations().contains(.partial))
}

@Test func fetchStreamsPartialChunksAndVerifiesOriginal() async throws {
    let camera = ScriptedCamera.z50II()
    let (session, command, _) = try await connectedSession(camera)
    defer { session.cancel() }
    let count = try await session.browse()
    #expect(count == 3)
    let page = try await session.next()
    let item = try #require(page.first(where: { $0.name == "DSC_0102.NEF" }))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("camera-\(UUID().uuidString).bin")
    defer { try? FileManager.default.removeItem(at: url) }
    let progress = ProgressLog()
    try await session.fetch(item, to: url) { progress.append($0) }
    #expect(try Data(contentsOf: url) == Data(camera.objects[item.id]!.bytes))
    #expect(progress.values == [item.size])
    let reads = command.recordedOperations().filter { $0 == .partial || $0 == .object }
    #expect(reads == [.partial])
}

@Test func fetchFallsBackToWholeObjectWhenPartialReadIsUnsupported() async throws {
    let camera = ScriptedCamera.z50II(rejectPartial: true)
    let (session, command, _) = try await connectedSession(camera)
    defer { session.cancel() }
    let count = try await session.browse()
    #expect(count == 3)
    let page = try await session.next()
    let item = try #require(page.first(where: { $0.name == "DSC_0100.JPG" }))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("camera-\(UUID().uuidString).bin")
    defer { try? FileManager.default.removeItem(at: url) }
    let progress = ProgressLog()
    try await session.fetch(item, to: url) { progress.append($0) }
    #expect(try Data(contentsOf: url) == Data(camera.objects[item.id]!.bytes))
    #expect(progress.values.last == item.size)
    let reads = command.recordedOperations().filter { $0 == .partial || $0 == .object }
    #expect(reads == [.partial, .object])
}

@Test func pictureControlWritesC2WithDataOutAndVerifiesReadbackAndActivation() async throws {
    let old = controlWire("OLD LOOK", marker: 7)
    let replacement = controlWire("NIGHT FILM", marker: 77)
    let camera = ScriptedCamera.z50II(pictureControls: [201: old], activePictureControl: 201)
    let (session, command, _) = try await connectedSession(camera)
    defer { session.cancel() }

    let before = try await session.pictureControlSlots()
    #expect(before.count == 9)
    #expect(before[0].populated && before[0].active && before[0].name == "OLD LOOK")
    #expect(!before[1].populated && !before[1].active)

    let result = try await session.writePictureControl(replacement, to: 2, activate: true)
    #expect(result == PictureControlWriteResult(verified: true, active: true))
    let after = try await session.pictureControlSlots()
    #expect(!after[0].active)
    #expect(after[1].populated && after[1].active && after[1].name == "NIGHT FILM")
    #expect(after[1].wire == replacement)
    let vendor = command.recordedVendorOperations()
    #expect(vendor.contains(PTP.setPictureControl))
    #expect(vendor.contains(PTP.setDeviceProperty))
    #expect(vendor.filter { $0 == PTP.getPictureControl }.count >= 10)
}
