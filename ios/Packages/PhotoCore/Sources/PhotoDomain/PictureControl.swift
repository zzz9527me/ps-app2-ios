import Foundation

/// Nikon's in-camera Picture Control wire payload used by `0x90CD SetPicCtrlData`.
/// A short payload is 36 bytes; a payload with a custom tone curve is 614 bytes.
public enum PictureControlWire {
    public static let shortLength = 36
    public static let fullLength = 614

    public static func isValid(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        guard bytes.count == shortLength || bytes.count == fullLength else { return false }
        return (1...6).contains(bytes[0])
    }

    /// The camera stores a short ASCII name at bytes 2..<22.
    public static func name(in data: Data) -> String {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { return "CUSTOM" }
        let chars = bytes[2..<22].prefix(while: { $0 != 0 }).filter { (32...126).contains($0) }
        let result = String(bytes: chars, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
        return result.isEmpty ? "CUSTOM" : result
    }

    /// Byte 23 is a mutable status bit. Nikon otherwise returns the stored wire
    /// payload byte-for-byte when read back with `0x90CC`.
    public static func verified(written: Data, readback: Data) -> Bool {
        let original = [UInt8](written), stored = [UInt8](readback)
        guard isValid(written), isValid(readback), original.count == stored.count else { return false }
        return original.indices.allSatisfy { $0 == 23 || original[$0] == stored[$0] }
    }
}

public struct CameraPictureControlSlot: Identifiable, Sendable, Equatable {
    public let slot: Int
    public let populated: Bool
    public let active: Bool
    public let name: String?
    public let wire: Data?
    public var id: Int { slot }
    public var code: String { "C\(slot)" }
    public init(slot: Int, populated: Bool, active: Bool, name: String?, wire: Data?) {
        self.slot = slot
        self.populated = populated
        self.active = active
        self.name = name
        self.wire = wire
    }
}

public struct PictureControlWriteResult: Sendable, Equatable {
    public let verified: Bool
    public let active: Bool
    public init(verified: Bool, active: Bool) {
        self.verified = verified
        self.active = active
    }
}
