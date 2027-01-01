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

public struct PictureControlPoint: Sendable, Equatable {
    public let x, y: Int
    public var xFraction: Double { Double(x) / 255 }
    public var yFraction: Double { Double(y) / 255 }
    public init(x: Int, y: Int) { self.x = x; self.y = y }
}

/// Values decoded from the actual 614-byte payload sent to the camera. The
/// parameter bytes are authoritative even when the source catalogue omits them.
public struct PictureControlSpec: Sendable, Equatable {
    public let name: String
    public let quickSharpening, sharpening, midRangeSharpening, clarity: Double
    public let contrast, brightness, saturation: Double
    public let controlPoints: [PictureControlPoint]
    public let toneCurve: [UInt8]

    public init?(_ data: Data) {
        guard PictureControlWire.isValid(data) else { return nil }
        let bytes = [UInt8](data)
        name = PictureControlWire.name(in: data)
        func signed(_ offset: Int, step: Double) -> Double {
            Double(Int8(bitPattern: bytes[offset])) * step
        }
        quickSharpening = signed(0x18, step: 1)
        sharpening = signed(0x19, step: 0.25)
        midRangeSharpening = signed(0x1A, step: 0.25)
        clarity = signed(0x1B, step: 0.25)
        contrast = signed(0x1C, step: 0.25)
        brightness = signed(0x1D, step: 0.25)
        saturation = signed(0x1E, step: 0.25)
        if bytes.count == PictureControlWire.fullLength {
            controlPoints = stride(from: 0x2F, to: 0x37, by: 2).map {
                PictureControlPoint(x: Int(bytes[$0]), y: Int(bytes[$0 + 1]))
            }
            toneCurve = (0..<256).map { index in
                let offset = 0x66 + index * 2
                let value = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
                return UInt8(clamping: Int((Double(value) / 32_767 * 255).rounded()))
            }
        } else {
            controlPoints = []
            toneCurve = []
        }
    }

    public func output(for input: Int) -> Int {
        guard !toneCurve.isEmpty else { return input }
        return Int(toneCurve[max(0, min(255, input))])
    }
}
