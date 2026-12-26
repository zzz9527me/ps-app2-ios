import Foundation
import Testing
@testable import PhotoDomain

@Test func acceptsOnlyUserSuppliedLocalCameraAddresses() {
    for s in ["192.168.1.1","10.20.1.1","172.16.2.254","172.31.1.23"] { #expect(CameraPolicy.local(s)) }
    for s in ["", "0.0.0.0", "192.168.1.255","10.0.0.-2", "10.0.0.001", "172.32.0.1", "127.0.0.1", "8.8.8.8", "site", "10.0.0.2:80"] {
        #expect(!CameraPolicy.local(s))
    }
}

@Test func rawIsModelSpecificAndExposureSurvivesUndoAndStorage() throws {
    #expect(CameraPolicy.z50II("NIKON Z 50_2"))
    #expect(CameraPolicy.z50II("NIKON Z50II"))
    for name in ["Z 50", "Z 5II", "Z 50 II demo", "Z fc", ""] { #expect(!CameraPolicy.z50II(name)) }
    var frame = Frame()
    let bytes = try JSONEncoder().encode(frame)
    #expect(try JSONDecoder().decode(Frame.self, from: bytes).rawExposure == nil)
    var edits = Timeline(frame)
    frame.rawExposure = -1.2
    edits.commit(frame)
    edits.undo()
    #expect(edits.value.rawExposure == nil)
    edits.redo()
    let data = try JSONEncoder().encode(edits.value)
    #expect(try JSONDecoder().decode(Frame.self, from: data).rawExposure == -1.2)
}

@Test func onlyReadOperationsAreSupportedAndLengthsAreBounded() throws {
    #expect(Set(PTPOperation.allCases.map(\.rawValue)) == [0x1001,0x1002,0x1003,0x1004,0x1007,0x1008,0x1009,0x100A])
    let packet = PTP.request(.object, transaction: 3, parameters: [35])
    #expect(Array(packet) == [22,0,0,0, 6,0,0,0, 1,0,0,0, 9,16, 3,0,0,0, 35,0,0,0])
    #expect(try PTP.handles(Data([2,0,0,0, 7,0,0,0, 9,0,0,0])) == [7,9])
    for bad in [[255,255,255,255], [1,0,0,0, 12], [0,0,0,0, 9], [2,0,0,0, 7,0,0,0, 7,0,0,0]] as [[UInt8]] {
        #expect(throws: (any Error).self) { try PTP.handles(Data(bad)) }
    }
}

@Test func transferNeedsMatchingTransactionLengthAndFinalResponse() throws {
    var stream = PTPTransfer(transaction: 9, limit: 30, expected: 5)
    let start = Data([9,0,0,0, 5,0,0,0,0,0,0,0])
    let end = Data([9,0,0,0])
    let ok = Data([1,32, 9,0,0,0])
    #expect(throws: (any Error).self) { try stream.accept(type: 7, prefix: ok, payload: 0) }
    #expect(throws: (any Error).self) { try stream.accept(type: 9, prefix: Data([9,0,0,0, 4,0,0,0,0,0,0,0]), payload: 0) }
    try stream.accept(type: 9, prefix: start, payload: 0)
    try stream.accept(type: 10, prefix: end, payload: 2)
    for count in [1,4] {
        #expect(throws: (any Error).self) { try stream.accept(type: 12, prefix: end, payload: count) }
    }
    #expect(throws: (any Error).self) { try stream.accept(type: 12, prefix: Data([8,0,0,0]), payload: 3) }
    try stream.accept(type: 12, prefix: end, payload: 3)
    #expect(!stream.complete)
    #expect(throws: (any Error).self) { try stream.accept(type: 7, prefix: Data([25,32,9,0,0,0]), payload: 0) }
    try stream.accept(type: 7, prefix: ok, payload: 0)
    #expect(stream.complete)
    #expect(throws: (any Error).self) { try stream.accept(type: 7, prefix: ok, payload: 0) }
}

@Test func rejectMalformedObjectAndWrongStorage() throws {
    var info = Data([1,0,1,0, 1,56, 0,0, 42,0,0,0]) + Data(repeating: 0, count: 40)
    info.append(PTP.string("DSC_001.JPG"))
    info.append(PTP.string("20261226T191000"))
    let item = try PTPPhoto(id: 17, storage: 65537, bytes: info)
    #expect(item.name == "DSC_001.JPG" && item.size == 42 && item.format == "JPEG")
    #expect(throws: (any Error).self) { try PTPPhoto(id: 17, storage: 123, bytes: info) }
    for i in 0..<info.count {
        #expect(throws: (any Error).self) { try PTPPhoto(id: 17, storage: 65537, bytes: info.prefix(i)) }
    }
}
