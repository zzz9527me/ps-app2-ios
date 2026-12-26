import Foundation

/// An unchanged NX Studio Picture Control, never a complete Imaging Recipe.
/// Accept only the observed 0310 record layout. Structural checks do not
/// establish camera compatibility or ownership of a file.
public struct ControlFile: Sendable {
    public let name: String
    public let bytes: Data
    public static let limit = 1_048_576
    public static let china = URL(string: "https://imagingcloud.nikon.com.cn/")!
    public static let global = URL(string: "https://imagingcloud.nikon.com/")!
    public static func downloadURL(_ input: String) -> URL? {
        let hosts: Set<String> = ["imagingcloud.nikon.com.cn", "imagingcloud.nikon.com",
                                 "download.nikonimglib.com", "www.nikon.com.cn", "www.nikon-image.com", "www.nikonusa.com"]
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil, let host = url.host?.lowercased(), hosts.contains(host),
              url.pathExtension.lowercased() == "np3" else { return nil }
        return url
    }
    public init(data: Data) throws {
        let invalid = CameraError("无法识别完整的 NP3（0310）文件。请检查版本及来源，网页和 JSON 不能导入。")
        guard (48...Self.limit).contains(data.count) else { throw invalid }
        let input = Data(data)
        func integer(_ index: Int) -> Int {
            Int(input.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: index, as: UInt32.self)) })
        }
        guard input.starts(with: [78,67,80,0]), integer(4) == 256, integer(8) == 4,
              input[12..<16] == Data("0310".utf8), integer(input.count-4) == 0 else { throw invalid }
        var cursor = 16
        var expectedTag = 0x200
        var hasCurve = false
        var title = ""
        while cursor < input.count-4 {
            guard cursor <= input.count-12 else { throw invalid }
            let tag = integer(cursor)
            let length = integer(cursor+4)
            cursor += 8
            guard length <= input.count-4-cursor else { throw invalid }
            if expectedTag <= 0x2000 {
                let required = switch expectedTag {
                case 0x200, 0x2000: 20
                case 0x1f00: 28
                default: 2
                }
                guard tag == expectedTag, length == required else { throw invalid }
                expectedTag += 0x100
            } else {
                // A curve is an extra record with a different tag namespace.
                guard tag == 2, !hasCurve, length == 578 else { throw invalid }
                hasCurve = true
            }
            if tag == 0x200 {
                guard length == 20 else { throw invalid }
                let raw = input[cursor..<cursor+length].prefix(while: { $0 != 0 })
                guard raw.allSatisfy({ (32...126).contains($0) }) else { throw invalid }
                title = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            }
            cursor += length
        }
        guard !title.isEmpty, cursor == input.count-4, expectedTag == 0x2100 else { throw invalid }
        name = title
        bytes = input
    }
}
