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
    private let eventSettle: Duration
    private let keepAliveInterval: Duration
    private var busy = false
    private var connected = false
    private var transaction: UInt32 = 0
    private var storage: UInt32 = 0
    private var handles = [UInt32]()
    private var discovered = [UInt32:PTPPhoto]()
    private var visited = Set<UInt32>()
    private var loaded = [UInt32:PTPPhoto]()
    private var cursor = 0
    private var canReadPartially = false
    private var canManagePictureControls = false

    public init(command: any CameraPipe, events: any CameraPipe,
                eventSettle: Duration = .milliseconds(650), keepAliveInterval: Duration = .seconds(20)) {
        self.command = command
        self.events = events
        self.eventSettle = eventSettle
        self.keepAliveInterval = keepAliveInterval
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
            if type == 5 {
                var failure = PTPReader(try await command.read(length))
                let code = (try? failure.take(UInt32.self)) ?? 0
                let message = code == 1
                    ? "相机仍在处理上一条连接。请让相机停留在 Wi‑Fi 连接画面，等待约 10 秒后再试，期间不要连续点击。"
                    : String(format: "相机拒绝了连接（InitFail 0x%08X）。请等待约 10 秒，让相机释放上一条连接后重试。", code)
                throw CameraError(message)
            }
            guard type == 2, (26...2048).contains(length) else { throw CameraError("机身未接受标准 PTP/IP 连接，请检查连接模式和机身提示。") }
            let ack = try await command.read(length)
            // Smart-device AP firmware resets an event socket that is opened too soon.
            try await Task.sleep(for: eventSettle)
            try await events.write(PTP.packet(3, Data(ack.prefix(4))))
            let (kind, size) = try await events.header()
            guard kind == 4, size == 0 else {
                throw CameraError("相机没有接受事件通道。请保持在 Wi‑Fi 连接画面，等待约 10 秒后重试。")
            }
            // The event channel must be primed immediately after its acknowledgement.
            try await events.write(PTP.packet(PTP.ping))
            let sessionID = UInt32.random(in: 1...0x7FFF_FFFF)
            try await execute(.open, [sessionID], limit: 0,
                              acceptedResponses: [PTP.responseOK, PTP.responseSessionAlreadyOpen])
            connected = true
            let device = try PTPDevice(await execute(.device))
            canReadPartially = device.supportsPartial
            canManagePictureControls = device.supportsPictureControlWrite
            return device
        } catch {
            connected = false
            canReadPartially = false
            canManagePictureControls = false
            cancel()
            throw error
        }
    }

    /// Keep the event channel alive while the photographer chooses files.
    /// A card change or a lost event channel invalidates the entire selection.
    public func monitorStorage() async throws {
        guard connected else { throw CameraError() }
        let events = self.events
        let interval = keepAliveInterval
        let keepAlive = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) }
                catch { return }
                do { try await events.write(PTP.packet(PTP.ping)) }
                catch { events.cancel(); return }
            }
        }
        defer { keepAlive.cancel(); connected = false; cancel() }
        while !Task.isCancelled {
            var header = PTPReader(try await events.waitForEventHeader())
            let length = try header.take(UInt32.self)
            let type = try header.take(UInt32.self)
            if type == PTP.ping && length == 8 {
                try await events.write(PTP.packet(PTP.pong))
                continue
            }
            if (type == 4 || type == PTP.pong) && length == 8 { continue }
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
        cursor = 0
        discovered.removeAll()
        visited.removeAll()
        loaded.removeAll()
        _ = try await discover(parent: PTP.rootParent, storage: card, depth: 0)
        handles = discovered.values.sorted { ($0.date,$0.id) > ($1.date,$1.id) }.map(\.id)
        return handles.count
    }

    /// Z50II may expose only a DCIM association at the storage root. Follow every
    /// association with a strict depth bound and reject repeated or implausible trees.
    private func discover(parent: UInt32, storage: UInt32, depth: Int) async throws -> [UInt32] {
        guard depth <= 16 else { throw CameraError("相机目录层级异常，已停止读取。") }
        let children = try PTP.handles(await execute(.list, [storage, 0, parent], limit: 1_000_004))
        var found = [UInt32]()
        for id in children {
            guard visited.insert(id).inserted else { continue }
            guard visited.count <= 250_000 else { throw CameraError("相机目录项目过多，已停止读取。") }
            let item = try PTPPhoto(id: id, storage: storage,
                                    bytes: await execute(.info, [id], limit: 8192))
            if item.isAssociation {
                found.append(contentsOf: try await discover(parent: id, storage: storage, depth: depth + 1))
            } else if item.eligible {
                discovered[id] = item
                found.append(id)
            }
        }
        return found
    }

    public func next() async throws -> [PTPPhoto] {
        try begin()
        defer { busy = false }
        var page = [PTPPhoto]()
        for handle in handles.dropFirst(cursor).prefix(24) {
            guard let item = discovered[handle] else { throw CameraError("照片目录已变化，请重新连接。") }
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
        var offset = 0
        if canReadPartially {
            do {
                while offset < item.size {
                    try Task.checkCancellation()
                    let count = min(CameraPolicy.transferChunkSize, item.size - offset)
                    let bytes = try await execute(.partial, [item.id, UInt32(offset), UInt32(count)],
                                                   limit: count, expected: count)
                    guard bytes.count == count else { throw CameraError("相机返回的分块长度不正确。") }
                    try handle.write(contentsOf: bytes)
                    offset += count
                    progress(offset)
                }
            } catch let error as CameraError where offset == 0 &&
                        (error.responseCode == 0x2005 || error.responseCode == 0x201D) {
                // Some bodies advertise only part of their read surface. A full
                // streaming transaction is safe here because no bytes were written.
                canReadPartially = false
            }
        }
        if offset == 0 {
            try await execute(.object, [item.id], limit: item.size, output: handle, progress: progress)
        }
        try handle.synchronize()
        guard try handle.offset() == UInt64(item.size), try await info(item.id) == item, connected else {
            throw CameraError("文件传输期间原片已变化，已丢弃临时副本。")
        }
        try Task.checkCancellation()
        success = true
    }

    // MARK: - In-camera custom Picture Controls (C1–C9)

    /// Read the nine custom slots advertised by Nikon operation codes 0x90CC/0x90CD.
    public func pictureControlSlots() async throws -> [CameraPictureControlSlot] {
        guard canManagePictureControls else {
            throw CameraError("此机身或固件没有公布自定义优化校准读写能力。")
        }
        try begin()
        defer { busy = false }
        let active = try? await activePictureControlID()
        var result = [CameraPictureControlSlot]()
        for slot in 1...9 {
            let profile = UInt32(200 + slot)
            if let raw = try? await execute(opcode: PTP.getPictureControl, [profile, 0], limit: 2_048),
               PictureControlWire.isValid(raw) {
                result.append(CameraPictureControlSlot(
                    slot: slot, populated: true, active: active == profile,
                    name: PictureControlWire.name(in: raw), wire: raw
                ))
            } else {
                result.append(CameraPictureControlSlot(
                    slot: slot, populated: false, active: active == profile, name: nil, wire: nil
                ))
            }
        }
        return result
    }

    /// Write C1–C9 with 0x90CD and require a matching 0x90CC read-back. Activation
    /// through 0xD200 is optional and is confirmed by reading the property back.
    public func writePictureControl(_ payload: Data, to slot: Int, activate: Bool = false) async throws -> PictureControlWriteResult {
        guard canManagePictureControls else {
            throw CameraError("此机身或固件没有公布自定义优化校准读写能力，可改用存储卡导入。")
        }
        guard (1...9).contains(slot) else { throw CameraError("请选择相机 C1–C9 中的一个槽位。") }
        guard PictureControlWire.isValid(payload) else {
            throw CameraError("这份方案不是相机可直接写入的 36 或 614 字节标准优化校准。")
        }
        try begin()
        defer { busy = false }
        let profile = UInt32(200 + slot)
        _ = try await execute(opcode: PTP.setPictureControl, [profile, 0], limit: 0, dataOut: payload)
        var verified = false
        for attempt in 0..<2 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(250)) }
            if let readback = try? await execute(opcode: PTP.getPictureControl, [profile, 0], limit: 2_048),
               PictureControlWire.verified(written: payload, readback: readback) {
                verified = true
                break
            }
        }
        var active = false
        if verified && activate {
            let value = PTP.le(UInt16(profile))
            _ = try await execute(opcode: PTP.setDeviceProperty, [UInt32(PTP.activePictureControl)], limit: 0, dataOut: value)
            active = try await activePictureControlID() == profile
        }
        return PictureControlWriteResult(verified: verified, active: active)
    }

    private func activePictureControlID() async throws -> UInt32? {
        let raw = try await execute(opcode: PTP.getDeviceProperty, [UInt32(PTP.activePictureControl)], limit: 16)
        let bytes = [UInt8](raw)
        if bytes.count >= 2 { return UInt32(bytes[0]) | UInt32(bytes[1]) << 8 }
        if let first = bytes.first { return UInt32(first) }
        return nil
    }

    @discardableResult
    private func execute(_ op: PTPOperation, _ params: [UInt32] = [], limit: Int = 262_144,
                         expected: Int? = nil, acceptedResponses: Set<UInt16> = [PTP.responseOK],
                         output: FileHandle? = nil, progress: @Sendable (Int) -> Void = { _ in }) async throws -> Data {
        try await execute(opcode: op.rawValue, params, limit: limit, expected: expected,
                          acceptedResponses: acceptedResponses, output: output, progress: progress)
    }

    @discardableResult
    private func execute(opcode: UInt16, _ params: [UInt32] = [], limit: Int = 262_144,
                         expected: Int? = nil, acceptedResponses: Set<UInt16> = [PTP.responseOK],
                         dataOut: Data? = nil, output: FileHandle? = nil,
                         progress: @Sendable (Int) -> Void = { _ in }) async throws -> Data {
        try Task.checkCancellation()
        transaction = transaction == .max ? 1 : transaction + 1
        let tx = transaction
        try await command.write(PTP.request(opcode: opcode, transaction: tx, parameters: params, dataOut: dataOut != nil))
        if let dataOut {
            try await command.write(PTP.packet(9, PTP.le(tx) + PTP.le(UInt64(dataOut.count))))
            try await command.write(PTP.packet(12, PTP.le(tx) + dataOut))
        }
        var transfer = PTPTransfer(transaction: transaction, limit: limit,
                                   expected: output == nil ? expected : limit,
                                   acceptedResponses: acceptedResponses)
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
