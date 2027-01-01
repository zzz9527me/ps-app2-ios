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
