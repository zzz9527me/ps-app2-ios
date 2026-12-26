import Foundation

public protocol CameraPipe: Sendable {
    func write(_ data: Data) async throws
    /// Exactly count bytes or an error. No implementation is allowed to return a short read.
    func read(_ count: Int) async throws -> Data
    func waitForEventHeader() async throws -> Data
    func cancel()
}

public extension CameraPipe {
    func waitForEventHeader() async throws -> Data { try await read(8) }
}

private extension CameraPipe {
    func header() async throws -> (UInt32, Int) {
        var reader = PTPReader(try await read(8))
        let length = try reader.take(UInt32.self)
        let kind = try reader.take(UInt32.self)
        guard length >= 8 else { throw CameraError() }
        return (kind, Int(length)-8)
    }
}

/// One connection per sheet. Never reuse a failed connection or retain objects across reconnects.
public actor CameraSession {
    let command, events: any CameraPipe
    private var busy = false
    private var connected = false
    private var transaction: UInt32 = 0
    private var storage: UInt32 = 0
    private var handles = [UInt32]()
    private var loaded = [UInt32:PTPPhoto]()
    private var cursor = 0

    public init(command: any CameraPipe, events: any CameraPipe) {
        self.command = command
        self.events = events
    }
    public nonisolated func cancel() { command.cancel(); events.cancel() }

    private func begin() throws {
        guard connected, !busy else { throw CameraError("请先连接相机并等待当前操作完成。") }
        busy = true
    }

    public func connect(id: UUID) async throws -> PTPDevice {
        guard !connected, !busy else { throw CameraError() }
        busy = true
        defer { busy = false }
        do {
            try await command.write(PTP.handshake(id))
            let (type, length) = try await command.header()
            guard type == 2, (26...2048).contains(length) else { throw CameraError("机身未接受标准 PTP/IP 连接，请检查连接模式和机身提示。") }
            let ack = try await command.read(length)
            try await events.write(PTP.packet(3, Data(ack.prefix(4))))
            let (kind, size) = try await events.header()
            guard kind == 4, size == 0 else { throw CameraError() }
            let device = try PTPDevice(await execute(.device))
            try await execute(.open, [1], limit: 0)
            connected = true
            return device
        } catch { cancel(); throw error }
    }

    /// Keep the event channel alive while the photographer chooses files.
    /// A card change or a lost event channel invalidates the entire selection.
    public func monitorStorage() async throws {
        guard connected else { throw CameraError() }
        defer { connected = false; cancel() }
        while !Task.isCancelled {
            var header = PTPReader(try await events.waitForEventHeader())
            let length = try header.take(UInt32.self)
            let type = try header.take(UInt32.self)
            if type == 13 && length == 8 {
                try await events.write(PTP.packet(14))
                continue
            }
            guard type == 8, (14...26).contains(length), (length - 14).isMultiple(of: 4) else { throw CameraError() }
            var body = PTPReader(try await events.read(Int(length)-8))
            switch try body.take(UInt16.self) {
            case 0x4003,0x4004,0x4005,0x4007,0x4008,0x400B:
                throw CameraError("机身、存储卡或文件已变化，请重新连接并选择照片。")
            default: continue
            }
        }
    }

    public func browse() async throws -> Int {
        try begin()
        defer { busy = false }
        let cards = try PTP.handles(await execute(.storage))
        guard cards.count == 1, let card = cards.first, card & 0xffff != 0 else {
            throw CameraError("请确认已插入一张可读取的存储卡。")
        }
        storage = card
        handles = try PTP.handles(await execute(.list, [card,0,0], limit: 1_000_004)).reversed()
        cursor = 0
        loaded.removeAll()
        return handles.count
    }

    public func next() async throws -> [PTPPhoto] {
        try begin()
        defer { busy = false }
        var page = [PTPPhoto]()
        for handle in handles.dropFirst(cursor).prefix(24) {
            let item = try await info(handle)
            loaded[handle] = item
            page.append(item)
            cursor += 1
        }
        return page
    }
    private func info(_ handle: UInt32) async throws -> PTPPhoto {
        try PTPPhoto(id: handle, storage: storage, bytes: await execute(.info, [handle], limit: 8192))
    }
    public func thumbnail(_ item: PTPPhoto) async throws -> Data {
        try begin()
        defer { busy = false }
        guard loaded[item.id] == item else { throw CameraError() }
        return try await execute(.thumbnail, [item.id], limit: 2_097_152)
    }
    public func fetch(_ item: PTPPhoto, to url: URL, progress: @Sendable (Int) -> Void) async throws {
        try begin()
        defer { busy = false }
        guard loaded[item.id] == item, item.eligible,
              try PTP.handles(await execute(.storage)) == [storage],
              try await info(item.id) == item else { throw CameraError("存储卡或原片已变化，请重新选择。") }
        try Data().write(to: url, options: .withoutOverwriting)
        var success = false
        defer { if !success { try? FileManager.default.removeItem(at: url) } }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try await execute(.object, [item.id], limit: item.size, output: handle, progress: progress)
        try handle.synchronize()
        guard try handle.offset() == UInt64(item.size), try await info(item.id) == item, connected else {
            throw CameraError("文件传输期间原片已变化，已丢弃临时副本。")
        }
        try Task.checkCancellation()
        success = true
    }
    @discardableResult
    private func execute(_ op: PTPOperation, _ params: [UInt32] = [], limit: Int = 262_144,
                         output: FileHandle? = nil, progress: @Sendable (Int) -> Void = { _ in }) async throws -> Data {
        try Task.checkCancellation()
        if connected { transaction += 1 }
        try await command.write(PTP.request(op, transaction: transaction, parameters: params))
        var transfer = PTPTransfer(transaction: transaction, limit: limit, expected: output == nil ? nil : limit)
        var data = Data()
        var total = 0
        while !transfer.complete {
            try Task.checkCancellation()
            let (kind, size) = try await command.header()
            if kind == 13 && size == 0 { try await command.write(PTP.packet(14)); continue }
            let chunk = kind == 10 || kind == 12
            guard chunk ? size >= 4 : size <= 26 else { throw CameraError() }
            let prefix = try await command.read(chunk ? 4 : size)
            var remaining = chunk ? size-4 : 0
            try transfer.accept(type: kind, prefix: prefix, payload: remaining)
            while remaining > 0 {
                try Task.checkCancellation()
                let count = min(remaining, 128*1024)
                let bytes = try await command.read(count)
                guard bytes.count == count else { throw CameraError() }
                if let output {
                    try output.write(contentsOf: bytes)
                    total += count
                    progress(total)
                } else { data.append(bytes) }
                remaining -= count
            }
        }
        return data
    }
}
