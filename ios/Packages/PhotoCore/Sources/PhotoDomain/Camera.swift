import Foundation

public enum CameraPolicy {
    public static let defaultHost = "192.168.1.1"
    public static let transferChunkSize = 4 * 1_024 * 1_024
    public static func local(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard octets.count == 4, octets.map({ String($0) }).joined(separator: ".") == host,
              (1...254).contains(octets[3]) else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
    public static func z50II(_ model: String) -> Bool {
        var name = model.uppercased().replacingOccurrences(of: " ", with: "")
        if name.hasPrefix("NIKON") { name.removeFirst(5) }
        return ["Z50II","Z50_2"].contains(name)
    }
}

public struct CameraError: LocalizedError, Sendable {
    public let errorDescription: String?
    public let responseCode: UInt16?
    public init(_ message: String = "相机返回的数据不完整或格式错误，请重新连接。", responseCode: UInt16? = nil) {
        errorDescription = message
        self.responseCode = responseCode
    }
}

public enum CameraResponse: LocalizedError, Sendable {
    case unavailablePreview
    public var errorDescription: String? { "机身没有可读取的缩略图。" }
}

public enum PTPOperation: UInt16, Sendable, CaseIterable {
    case device = 0x1001, open, close, storage
    case list = 0x1007, info, object, thumbnail
    case partial = 0x101B
}

public struct PTPReader {
    private let bytes: Data
    private var index: Int
    public init(_ data: Data) { bytes = data; index = data.startIndex }
    public var remaining: Int { bytes.endIndex - index }
    public mutating func take<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
        let count = MemoryLayout<T>.size
        guard remaining >= count else { throw CameraError() }
        defer { index += count }
        return bytes.withUnsafeBytes {
            T(littleEndian: $0.loadUnaligned(fromByteOffset: index - bytes.startIndex, as: T.self))
        }
    }
    mutating func string() throws -> String {
        let length = Int(try take(UInt8.self))
        if length == 0 { return "" }
        var units = [UInt16]()
        for _ in 1..<length { units.append(try take(UInt16.self)) }
        guard try take(UInt16.self) == 0, !units.contains(0) else { throw CameraError() }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func codes() throws -> Set<UInt16> {
        let n = try take(UInt32.self)
        guard n <= 65536, Int(n)*2 <= remaining else { throw CameraError() }
        var result = Set<UInt16>()
        for _ in 0..<n { result.insert(try take(UInt16.self)) }
        return result
    }
}

public enum PTP {
    public static let responseOK: UInt16 = 0x2001
    public static let responseSessionAlreadyOpen: UInt16 = 0x201E
    public static let rootParent: UInt32 = 0xFFFFFFFF
    public static let ping: UInt32 = 13
    public static let pong: UInt32 = 14
    public static let getDeviceProperty: UInt16 = 0x1015
    public static let setDeviceProperty: UInt16 = 0x1016
    public static let getPictureControl: UInt16 = 0x90CC
    public static let setPictureControl: UInt16 = 0x90CD
    public static let activePictureControl: UInt16 = 0xD200
    public static func le<T: FixedWidthInteger>(_ number: T) -> Data {
        withUnsafeBytes(of: number.littleEndian) { Data($0) }
    }
    static func string(_ value: String) -> Data {
        let units = value.utf16.prefix(254)
        var data = Data([UInt8(units.count+1)])
        for unit in units { data.append(le(unit)) }
        return data + Data([0,0])
    }
    public static func packet(_ type: UInt32, _ body: Data = Data()) -> Data {
        le(UInt32(body.count + 8)) + le(type) + body
    }
    public static func handshake(_ id: UUID) -> Data {
        var payload = withUnsafeBytes(of: id.uuid) { Data($0) }
        payload.append(string("NikonPhoto").dropFirst())
        payload.append(le(UInt32(0x10000)))
        return packet(1, payload)
    }
    public static func request(_ op: PTPOperation, transaction: UInt32, parameters: [UInt32]) -> Data {
        request(opcode: op.rawValue, transaction: transaction, parameters: parameters)
    }
    public static func request(opcode: UInt16, transaction: UInt32, parameters: [UInt32], dataOut: Bool = false) -> Data {
        var payload = le(UInt32(dataOut ? 2 : 1)) + le(opcode) + le(transaction)
        for p in parameters { payload.append(le(p)) }
        return packet(6, payload)
    }
    public static func handles(_ data: Data) throws -> [UInt32] {
        var input = PTPReader(data)
        let n = Int(try input.take(UInt32.self))
        guard n <= 250_000, n*4 == input.remaining else { throw CameraError() }
        let values = try (0..<n).map { _ in try input.take(UInt32.self) }
        guard Set(values).count == n, !values.contains(0), !values.contains(.max) else { throw CameraError() }
        return values
    }
}

public struct PTPDevice: Sendable, Equatable {
    public let model, firmware: String
    public let thumbnails: Bool
    public let supportsPartial: Bool
    public let supportedOperations: Set<UInt16>
    public var supportsPictureControlWrite: Bool {
        supportedOperations.contains(PTP.getPictureControl) && supportedOperations.contains(PTP.setPictureControl)
    }
    private let serial: String
    public var suffix: String { String(serial.suffix(4)) }
    public init(_ data: Data) throws {
        var reader = PTPReader(data)
        _ = try reader.take(UInt16.self)
        _ = try reader.take(UInt32.self)
        _ = try reader.take(UInt16.self)
        _ = try reader.string()
        _ = try reader.take(UInt16.self)
        let ops = try reader.codes()
        for _ in 0..<4 { _ = try reader.codes() }
        let maker = try reader.string()
        model = try reader.string()
        firmware = try reader.string()
        serial = try reader.string()
        guard maker.uppercased().contains("NIKON"), CameraPolicy.z50II(model),
              !firmware.isEmpty, !serial.isEmpty else {
            throw CameraError("无法确认 Z50II 机身、固件或序列号，已断开。")
        }
        for op in [PTPOperation.open,.storage,.list,.info,.object] where !ops.contains(op.rawValue) {
            throw CameraError("相机没有公布完整的原片读取能力。")
        }
        thumbnails = ops.contains(PTPOperation.thumbnail.rawValue)
        supportsPartial = ops.contains(PTPOperation.partial.rawValue)
        supportedOperations = ops
    }
}

public struct PTPPhoto: Identifiable, Sendable, Equatable {
    public let id, storage: UInt32
    public let size: Int
    public let name, date, format: String
    public let width, height: UInt32
    public let isAssociation: Bool
    private let metadata: Data
    public init(id: UInt32, storage: UInt32, bytes: Data) throws {
        self.id = id
        self.storage = storage
        metadata = bytes
        var r = PTPReader(bytes)
        guard try r.take(UInt32.self) == storage else { throw CameraError("存储卡已变更，请重新选择。") }
        let code = try r.take(UInt16.self)
        _ = try r.take(UInt16.self)
        size = Int(try r.take(UInt32.self))
        _ = try r.take(UInt16.self)
        for _ in 0..<3 { _ = try r.take(UInt32.self) }
        width = try r.take(UInt32.self)
        height = try r.take(UInt32.self)
        _ = try r.take(UInt32.self)
        _ = try r.take(UInt32.self)
        let associationType = try r.take(UInt16.self)
        _ = try r.take(UInt32.self)
        _ = try r.take(UInt32.self)
        name = try r.string()
        date = try r.string()
        guard !name.contains("/"), !name.contains("\\"), !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw CameraError("相机文件名无效。")
        }
        isAssociation = code == 0x3001 || associationType != 0
        if isAssociation {
            format = ""
        } else {
            switch (name as NSString).pathExtension.lowercased() {
            case "jpeg", "jpg": format = "JPEG"
            case "heic", "heif", "hif": format = "HEIF"
            case "nef": format = "NEF"
            default: format = ""
            }
        }
    }
    public var eligible: Bool { !isAssociation && !format.isEmpty && (1...160_000_000).contains(size) }
}

/// A transaction succeeds only after StartData, the exact payload, EndData and an OK response.
public struct PTPTransfer: Sendable {
    let transaction: UInt32
    let limit: Int
    let expected: Int?
    let acceptedResponses: Set<UInt16>
    private var announced: Int?
    private var received = 0
    private var ended = false
    public private(set) var complete = false
    public init(transaction: UInt32, limit: Int, expected: Int? = nil,
                acceptedResponses: Set<UInt16> = [PTP.responseOK]) {
        self.transaction = transaction
        self.limit = limit
        self.expected = expected
        self.acceptedResponses = acceptedResponses
    }
    public mutating func accept(type: UInt32, prefix: Data, payload: Int) throws {
        guard !complete, payload >= 0 else { throw CameraError() }
        var r = PTPReader(prefix)
        let response = type == 7 ? try r.take(UInt16.self) : 0
        guard try r.take(UInt32.self) == transaction else { throw CameraError("相机会话已改变，请重连。") }
        switch type {
        case 9:
            let size = try r.take(UInt64.self)
            guard payload == 0, r.remaining == 0, announced == nil, size <= limit,
                  expected == nil || Int(size) == expected else { throw CameraError() }
            announced = Int(size)
        case 10,12:
            guard let announced, !ended, r.remaining == 0, payload <= announced-received,
                  type == 12 ? payload == announced-received : payload > 0 else { throw CameraError() }
            received += payload
            ended = type == 12
        case 7:
            guard payload == 0, r.remaining <= 20, r.remaining.isMultiple(of: 4) else { throw CameraError() }
            if response == 0x2010 { throw CameraResponse.unavailablePreview }
            guard acceptedResponses.contains(response) else {
                let message: String
                switch response {
                case 0x2005: message = "相机不支持此读取操作。"
                case 0x200F: message = "相机拒绝了读取权限，请重新连接后再试。"
                case 0x2019: message = "相机正忙，请稍后重试。"
                case 0x201D: message = "相机不接受此读取范围，请重新连接后再试。"
                default: message = String(format: "相机拒绝请求（0x%04X），请检查机身提示。", response)
                }
                throw CameraError(message, responseCode: response)
            }
            guard limit == 0 ? announced == nil : ended else { throw CameraError() }
            complete = true
        default: throw CameraError()
        }
    }
}
