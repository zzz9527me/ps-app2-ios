import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Persist the source and presentation of a caption, independent of its current value.
public enum PhotoField: String, Sendable, Codable {
    case fileName, camera, lens, exposure, date
    case journalCamera, journalExposure, journalDate, diaryDate, postcardDate
    case compactCamera, compactExposure, splitBrand, splitExposure, cameraAndExposure

    public static let insertable: [PhotoField] = [.fileName, .camera, .lens, .exposure, .date]
    public var title: String {
        switch self {
        case .fileName: "文件名"
        case .camera, .journalCamera, .compactCamera, .splitBrand: "机型"
        case .lens: "镜头"
        case .exposure, .journalExposure, .compactExposure, .splitExposure: "拍摄参数"
        case .date, .diaryDate, .journalDate, .postcardDate: "拍摄日期"
        case .cameraAndExposure: "机型与参数"
        }
    }
}

public enum BandPosition: String, Sendable, Codable, CaseIterable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    public var title: String {
        switch self {
        case .topLeft: "左上角"
        case .top: "上对齐"
        case .topRight: "右上角"
        case .left: "左对齐"
        case .center: "居中"
        case .right: "右对齐"
        case .bottomLeft: "左下角"
        case .bottom: "下对齐"
        case .bottomRight: "右下角"
        }
    }
    var direction: CGPoint {
        let x: CGFloat = switch self {
        case .topLeft, .left, .bottomLeft: -1
        case .topRight, .right, .bottomRight: 1
        default: 0
        }
        let y: CGFloat = switch self {
        case .topLeft, .top, .topRight: -1
        case .bottomLeft, .bottom, .bottomRight: 1
        default: 0
        }
        return CGPoint(x: x, y: y)
    }
}

extension Mark {
    public var isMissingPhotoInfo: Bool { photoField != nil && body.isEmpty }
    public mutating func editText(_ text: String) {
        guard text != body else { return }
        body = text
        photoField = nil
    }
}

extension Frame {
    public var missingInfoMessage: String? {
        let names = layers.filter(\.isMissingPhotoInfo).compactMap { $0.photoField?.title }
        guard !names.isEmpty else { return nil }
        return "照片缺少" + names.joined(separator: "、") + "，已隐藏"
    }

    /// Only the template thumbnail needs the source photo's rendered values.
    public var templateSnapshot: Frame {
        var copy = self
        copy.rawExposure = nil
        for i in copy.layers.indices where copy.layers[i].photoField != nil {
            copy.layers[i].body = ""
        }
        return copy
    }
}
