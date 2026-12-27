#if canImport(CoreImage)
import Foundation
import PhotoDomain

extension PhotoField {
    /// The five explicit fields never fall back to unrelated values. Built-in designs
    /// retain their original typography, abbreviations and neutral fallback captions.
    public func value(in info: ImageInfo, fileName: String) -> String {
        let camera = info.camera.trimmingCharacters(in: .whitespacesAndNewlines)
        let exposure = info.exposure.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = String(info.date.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        func compact(_ value: String, limit: Int, fallback: String) -> String {
            let clean = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return clean.isEmpty ? fallback : String(clean.prefix(limit))
        }
        func shortCamera() -> String { compact(camera, limit: 19, fallback: "PHOTO  /  " + info.format) }
        func shortExposure() -> String { compact(exposure, limit: 40, fallback: info.dimensions + " px") }
        switch self {
        case .fileName: return fileName
        case .camera: return camera
        case .lens: return info.lens.trimmingCharacters(in: .whitespacesAndNewlines)
        case .exposure: return exposure
        case .date: return date
        case .journalCamera: return camera.isEmpty ? "M E M O R I E S" : String(camera.prefix(24))
        case .journalExposure: return exposure.isEmpty ? info.dimensions + "   /   " + info.format : exposure
        case .journalDate:
            return date.isEmpty ? "PHOTO  JOURNAL" : date.replacingOccurrences(of: ":", with: "  /  ")
        case .postcardDate, .diaryDate:
            let day = date.isEmpty ? "PHOTO DIARY" : date.replacingOccurrences(of: ":", with: ".")
            return self == .postcardDate ? "POSTCARD   /   " + day : day
        case .compactCamera: return shortCamera()
        case .compactExposure: return shortExposure()
        case .splitBrand:
            if let brand = CameraEmblem.allCases.first(where: { !$0.isBadge && camera.localizedCaseInsensitiveContains($0.word) }) {
                return brand.rawValue
            }
            return camera.isEmpty ? info.format : String(shortCamera().prefix(10))
        case .splitExposure: return String(shortExposure().prefix(36))
        case .cameraAndExposure: return shortCamera() + "   /   " + String(shortExposure().prefix(24))
        }
    }
}

extension Mark {
    public mutating func bind(_ field: PhotoField, info: ImageInfo, fileName: String) {
        photoField = field
        body = field.value(in: info, fileName: fileName)
        kind = field == .splitBrand && CameraEmblem(rawValue: body) != nil ? .icon : .text
    }
}

extension Frame {
    public func applyingPhotoInfo(_ info: ImageInfo, fileName: String) -> Frame {
        var result = self
        for i in result.layers.indices {
            if let field = result.layers[i].photoField {
                result.layers[i].bind(field, info: info, fileName: fileName)
            }
        }
        return result
    }
}
#endif
