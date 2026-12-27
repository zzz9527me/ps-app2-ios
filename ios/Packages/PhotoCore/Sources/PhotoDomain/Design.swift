import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public func validHex(_ input: String) -> String? {
    var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.first == "#" { value.removeFirst() }
    guard value.count == 6, value.allSatisfy(\.isHexDigit) else { return nil }
    return value.uppercased()
}

public enum EdgeSide: Int, CaseIterable, Codable, Sendable {
    case top, bottom, left, right
    public var name: String { ["上", "下", "左", "右"][rawValue] }
}
public struct Band: Codable, Equatable, Sendable {
    public var enabled = true
    public var thickness: Int
    public var hex = "FCFAF5"
    public var transparent = false
    func pixels(_ short: Int) -> Int {
        enabled ? (short * thickness + 5000) / 10000 : 0
    }
}
public struct Mark: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, icon }
    public var id = UUID()
    public var kind: Kind
    public var body: String
    // Absent on legacy layers, which retain their literal text and percentage coordinates.
    public var photoField: PhotoField?
    public var bandPosition: BandPosition?
    public var side = EdgeSide.bottom
    public var x = 50.0, y = 50.0, size = 4.0, width = 70.0
    public var rotation = 0.0, opacity = 1.0, tracking = 0.0, leading = 0.15
    public var font = "HelveticaNeue", hex = "191A1D"
    public var bold = false, italic = false
    public var alignment = 1
    public var approved = false
    public init(kind: Kind, body: String) { self.kind = kind; self.body = body }
}
/// Values are percentages of visual effect, independent of the preview pixel count.
public struct PhotoBackdrop: Codable, Equatable, Sendable {
    public var strength: Double
    public var light: Double
    public init(strength: Double = 55, light: Double = 0) {
        self.strength = strength
        self.light = light
    }
}

public enum FrameTrim: String, Codable, CaseIterable, Sendable {
    case lift, stripe, film, post, gold, finder, outline
    public var name: String {
        switch self {
        case .lift: "浮影"
        case .stripe: "彩带"
        case .film: "片孔"
        case .post: "航空信"
        case .gold: "金线"
        case .finder: "取景角"
        case .outline: "白线"
        }
    }
}

public struct Frame: Codable, Equatable, Sendable {
    // Optional so designs saved before photo backgrounds decode unchanged.
    public var backdrop: PhotoBackdrop?
    public var trim: FrameTrim?
    public var motif: FrameMotif?
    public var rawExposure: Double?
    // Nil keeps legacy designs square and makes resetting to zero identical to a new frame.
    private var cornerTenths: Int?
    public var photoCornerPercent: Double {
        get { Double(min(500, max(0, cornerTenths ?? 0))) / 10 }
        set {
            guard newValue.isFinite else { return }
            let value = Int((min(50, max(0, newValue)) * 10).rounded())
            cornerTenths = value == 0 ? nil : value
        }
    }
    public var linked = false
    public var layers = [Mark]()
    private var bands = Array(repeating: Band(thickness: 0), count: 4)
    public init() {}
    public static var bare: Frame {
        var result = Frame()
        for e in EdgeSide.allCases { result[e].enabled = false }
        return result
    }
    public subscript(side: EdgeSide) -> Band {
        get { bands[side.rawValue] }
        set { bands[side.rawValue] = newValue }
    }
    public mutating func setThickness(_ amount: Int, on side: EdgeSide) {
        guard (0...5000).contains(amount), amount.isMultiple(of: 10) else { return }
        for item in EdgeSide.allCases where linked || side == item {
            self[item].thickness = amount
        }
    }
    public mutating func usePhotoBackground(_ enabled: Bool) {
        if !enabled { backdrop = nil; return }
        backdrop = backdrop ?? PhotoBackdrop()
        let edges = EdgeSide.allCases.filter { self[$0].enabled && self[$0].thickness > 0 }
        if edges.isEmpty {
            linked = true
            for edge in EdgeSide.allCases {
                self[edge].enabled = true
                self[edge].transparent = false
            }
            setThickness(1200, on: .bottom)
        } else if edges.allSatisfy({ self[$0].transparent }) {
            for edge in edges { self[edge].transparent = false }
        }
    }
    public func layout(_ width: Int, _ height: Int) -> Layout {
        let short = min(width, height)
        let t = self[.top].pixels(short), b = self[.bottom].pixels(short)
        let l = self[.left].pixels(short), r = self[.right].pixels(short)
        return Layout(canvas: CGRect(x: 0, y: 0, width: width+l+r, height: height+t+b),
                      photo: CGRect(x: l, y: t, width: width, height: height),
                      photoRadius: CGFloat(short) * photoCornerPercent / 100)
    }
}
public struct Layout: Sendable {
    public let canvas, photo: CGRect
    public let photoRadius: CGFloat
    public var short: CGFloat { min(photo.width, photo.height) }
    public func band(_ side: EdgeSide) -> CGRect {
        switch side {
        case .top: CGRect(x: 0, y: 0, width: canvas.width, height: photo.minY)
        case .bottom: CGRect(x: 0, y: photo.maxY, width: canvas.width, height: canvas.height - photo.maxY)
        case .left: CGRect(x: 0, y: photo.minY, width: photo.minX, height: photo.height)
        case .right: CGRect(x: photo.maxX, y: photo.minY, width: canvas.width - photo.maxX, height: photo.height)
        }
    }
    public func center(_ mark: Mark, rotatedSize: CGSize) -> CGPoint {
        let rect = band(mark.side)
        guard let position = mark.bandPosition else {
            return CGPoint(x: rect.minX + rect.width * mark.x / 100, y: rect.minY + rect.height * mark.y / 100)
        }
        // Center on an axis when the available space is too small for the normal inset.
        let inset = short * 0.02
        let dx = max(0, (rect.width - rotatedSize.width) / 2 - inset)
        let dy = max(0, (rect.height - rotatedSize.height) / 2 - inset)
        return CGPoint(x: rect.midX + dx * position.direction.x, y: rect.midY + dy * position.direction.y)
    }
    public func height(for width: Int) -> Int {
        max(1, Int((canvas.height * CGFloat(width) / canvas.width).rounded()))
    }
}

public struct Timeline<Value: Equatable & Sendable>: Sendable {
    public private(set) var value: Value
    private var past = [Value](), future = [Value]()
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public init(_ value: Value) { self.value = value }
    public mutating func commit(_ next: Value) {
        guard next != value else { return }
        past.append(value)
        future.removeAll()
        value = next
    }
    public mutating func undo() {
        if let previous = past.popLast() { future.append(value); value = previous }
    }
    public mutating func redo() {
        if let next = future.popLast() { past.append(value); value = next }
    }
}
