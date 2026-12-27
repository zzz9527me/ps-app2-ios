import Foundation

/// Stable layer identifiers, separate from text typed by the user.
public enum CameraEmblem: String, Sendable, CaseIterable {
    case nikon = "camera.nikon", fuji = "camera.fuji", canon = "camera.canon", sony = "camera.sony"
    case nikonBadge = "badge.nikon", fujiBadge = "badge.fuji", canonBadge = "badge.canon", sonyBadge = "badge.sony"

    public var word: String {
        switch self {
        case .nikon, .nikonBadge: "Nikon"
        case .fuji, .fujiBadge: "FUJIFILM"
        case .canon, .canonBadge: "Canon"
        case .sony, .sonyBadge: "SONY"
        }
    }
    public var label: String {
        let brand = switch self {
        case .nikon, .nikonBadge: "尼康"
        case .fuji, .fujiBadge: "富士"
        case .canon, .canonBadge: "佳能"
        case .sony, .sonyBadge: "索尼"
        }
        return brand + (isBadge ? "相机徽章" : "字标")
    }
    public var isBadge: Bool { rawValue.hasPrefix("badge.") }
    public var accent: String {
        switch self {
        case .nikon, .nikonBadge: "FFDC27"
        case .fuji, .fujiBadge: "30BB8B"
        case .canon, .canonBadge: "F14E48"
        case .sony, .sonyBadge: "FF8C42"
        }
    }
    public var aspect: Double {
        if isBadge { return 4.4 }
        switch self {
        case .nikon: return 3.95
        case .fuji: return 5.7
        case .canon: return 4.2
        default: return 4.1
        }
    }
}
extension Mark {
    public var emblem: CameraEmblem? { kind == .icon ? CameraEmblem(rawValue: body) : nil }
    public var displayName: String {
        if let photoField, isMissingPhotoInfo { return photoField.title + " · 已隐藏" }
        return emblem?.label ?? body
    }
}
