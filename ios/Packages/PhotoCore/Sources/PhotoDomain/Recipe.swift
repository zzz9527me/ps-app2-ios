import Foundation

/// Personal reference notes only. The exchange format never includes photo IDs or files.
public struct Recipe: Identifiable, Equatable, Sendable, Codable {
    public var id = UUID()
    public var name = "", category = "日常", camera = "Z50II", profile = "标准"
    public var whiteBalance = "自动", notes = ""
    public var temperature = 5200, amber = 0, green = 0
    public var contrast = 0, saturation = 0, sharpening = 0, clarity = 0
    public var favorite = false
    public var cover: String?
    public var modified = Date()
    public init() {}
    public var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        [name, category, camera, profile, whiteBalance].allSatisfy { $0.count <= 80 } &&
        notes.count <= 4000 && (1000...20000).contains(temperature) &&
        [amber, green, contrast, saturation, sharpening, clarity].allSatisfy { (-12...12).contains($0) }
    }
    private struct Exchange: Codable {
        var format = "NikonPhoto-Personal-1"
        let note: Recipe
    }
    public func exchange() throws -> Data {
        guard valid else { throw CocoaError(.fileWriteUnknown) }
        var copy = self
        copy.favorite = false
        copy.cover = nil
        copy.id = UUID()
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try JSONEncoder().encode(Exchange(note: copy))
    }
    public static func read(_ data: Data) throws -> Recipe {
        guard data.count <= 128 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        let payload = try JSONDecoder().decode(Exchange.self, from: data)
        guard payload.format == "NikonPhoto-Personal-1", payload.note.valid else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var result = payload.note
        result.id = UUID()
        result.cover = nil
        result.favorite = false
        result.modified = Date()
        return result
    }
}
