import Foundation
import PhotoDomain

struct TonalRecipe: Identifiable, Decodable, Sendable, Hashable {
    let id: String
    let name: String
    let cat: String
    let desc: String
    let cam: String?
    let params: [String: Double]?
    let payload: String

    var wirePayload: Data? { Data(base64Encoded: payload) }
    var spec: PictureControlSpec? { wirePayload.flatMap(PictureControlSpec.init) }
    var availableForCamera: Bool {
        guard let wire = wirePayload else { return false }
        return PictureControlWire.isValid(wire)
    }
}

struct TonalRecipeCollection: Decodable, Sendable {
    let version: Int
    let note: String
    let count: Int
    let presets: [TonalRecipe]

    static let bundled: TonalRecipeCollection = {
        guard let url = Bundle.main.url(forResource: "builtin_presets", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(TonalRecipeCollection.self, from: data),
              catalog.version == 1, catalog.count == catalog.presets.count,
              catalog.presets.allSatisfy(\.availableForCamera) else {
            return TonalRecipeCollection(version: 1, note: "", count: 0, presets: [])
        }
        return catalog
    }()
}
