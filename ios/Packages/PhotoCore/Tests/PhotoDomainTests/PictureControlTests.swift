import Foundation
import Testing
@testable import PhotoDomain

@Test func pictureControlWireValidatesNamesAndReadbackStatusBit() {
    var bytes = [UInt8](repeating: 0, count: PictureControlWire.fullLength)
    bytes[0] = 2
    for (index, byte) in Array("Night Film".utf8).enumerated() { bytes[2 + index] = byte }
    bytes[23] = 0
    let sent = Data(bytes)
    #expect(PictureControlWire.isValid(sent))
    #expect(PictureControlWire.name(in: sent) == "Night Film")
    bytes[23] = 1
    #expect(PictureControlWire.verified(written: sent, readback: Data(bytes)))
    bytes[100] ^= 1
    #expect(!PictureControlWire.verified(written: sent, readback: Data(bytes)))
    #expect(!PictureControlWire.isValid(Data(bytes.prefix(613))))
    var wrongBase = bytes
    wrongBase[0] = 0
    #expect(!PictureControlWire.isValid(Data(wrongBase)))
}

@Test func setPictureControlRequestAdvertisesDataOutAndVendorParameters() throws {
    let packet = PTP.request(opcode: PTP.setPictureControl, transaction: 17, parameters: [202, 0], dataOut: true)
    var reader = PTPReader(packet)
    #expect(try reader.take(UInt32.self) == UInt32(packet.count))
    #expect(try reader.take(UInt32.self) == 6)
    #expect(try reader.take(UInt32.self) == 2)
    #expect(try reader.take(UInt16.self) == 0x90CD)
    #expect(try reader.take(UInt32.self) == 17)
    #expect(try reader.take(UInt32.self) == 202)
    #expect(try reader.take(UInt32.self) == 0)
    #expect(reader.remaining == 0)
}

@Test func payloadDecodesSignedParametersCurveAndPreviewLut() throws {
    var bytes = [UInt8](repeating: 0, count: PictureControlWire.fullLength)
    bytes[0] = 2
    for (index, byte) in Array("TEST-LOOK".utf8).enumerated() { bytes[2 + index] = byte }
    bytes[0x18] = UInt8(bitPattern: Int8(1))    // quick sharpening +1
    bytes[0x19] = UInt8(bitPattern: Int8(8))    // sharpening +2
    bytes[0x1A] = UInt8(bitPattern: Int8(4))    // mid-range +1
    bytes[0x1B] = UInt8(bitPattern: Int8(-2))   // clarity -0.5
    bytes[0x1E] = UInt8(bitPattern: Int8(-10))  // saturation -2.5
    bytes[0x2F..<0x37] = [51, 40, 102, 100, 153, 170, 204, 220]
    for index in 0..<256 {
        let value = UInt16(index * 128)
        bytes[0x66 + index * 2] = UInt8(value >> 8)
        bytes[0x66 + index * 2 + 1] = UInt8(value & 0xff)
    }
    let spec = try #require(PictureControlSpec(Data(bytes)))
    #expect(spec.name == "TEST-LOOK")
    #expect(spec.quickSharpening == 1 && spec.sharpening == 2 && spec.midRangeSharpening == 1)
    #expect(spec.clarity == -0.5 && spec.saturation == -2.5)
    #expect(spec.controlPoints.first == PictureControlPoint(x: 51, y: 40))
    #expect(spec.toneCurve.count == 256)
    #expect(spec.output(for: 0) == 0 && spec.output(for: 128) == 128 && spec.output(for: 255) == 254)
}
