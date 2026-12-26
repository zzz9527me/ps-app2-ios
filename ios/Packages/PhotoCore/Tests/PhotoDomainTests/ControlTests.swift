import Foundation
import Testing
import PhotoDomain

@Test func onlyExplicitNikonFilesCanBeDownloaded() {
    for s in ["https://download.nikonimglib.com/test.PIC.NP3","https://imagingcloud.nikon.com.cn/a.np3"] {
        #expect(ControlFile.downloadURL(s) != nil)
    }
    for s in ["http://imagingcloud.nikon.com/a.np3","https://imagingcloud.nikon.com.evil.com/a.np3",
              "https://example.com@imagingcloud.nikon.com/a.np3","https://imagingcloud.nikon.com/?file=.np3",
              "https://imagingcloud.nikon.com/a.zip","https://imagingcloud.nikon.com:1234/a.np3","file:///a.NP3"] {
        #expect(ControlFile.downloadURL(s) == nil)
    }
}

@Test func preserveExactFileAndRejectIncompleteRecordsAndWebPages() throws {
    func be(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
    var bytes = Data([78,67,80,0]) + be(256) + be(4) + Data("0310".utf8)
    for id in 2...32 {
        let body = id == 2 ? Data("TEST".utf8) + Data(repeating: 0,count: 16) : Data(repeating: 1, count: id == 31 ? 28 : id == 32 ? 20 : 2)
        bytes.append(be(id*256))
        bytes.append(be(body.count))
        bytes.append(body)
    }
    bytes.append(be(0))
    let control = try ControlFile(data: bytes)
    #expect(control.name == "TEST")
    #expect(control.bytes == bytes)
    for n in 0..<bytes.count {
        #expect(throws: (any Error).self) { try ControlFile(data: bytes.prefix(n)) }
    }
    for invalid in [Data("<html>login</html>".utf8),Data(repeating: 65,count: 1_048_577),bytes+Data([0])] {
        #expect(throws: (any Error).self) { try ControlFile(data: invalid) }
    }
    for index in [0,7,11,12,16,20] {
        var malformed = bytes
        malformed[index] = 255
        #expect(throws: (any Error).self) { try ControlFile(data: malformed) }
    }
}
