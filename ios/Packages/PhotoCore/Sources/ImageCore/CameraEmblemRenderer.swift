#if canImport(CoreImage)
import CoreGraphics
import CoreText
import Foundation
import PhotoDomain

// Original camera badges and typographic signatures. Draw paths and live type at the output resolution.
extension CameraEmblem {
    private var typeface: String {
        switch self {
        case .nikon, .nikonBadge: "HelveticaNeue-BoldItalic"
        case .fuji, .fujiBadge: "HelveticaNeue-CondensedBlack"
        case .canon, .canonBadge: "Georgia-Bold"
        case .sony, .sonyBadge: "TimesNewRomanPS-BoldMT"
        }
    }

    func draw(in ctx: CGContext, height: CGFloat, hex: String, opacity: Double) {
        let width = 100 * aspect
        ctx.translateBy(x: -height * aspect/2, y: -height/2)
        ctx.scaleBy(x: height/100, y: height/100)
        ctx.setAlpha(opacity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        var ink = hex
        var box = CGRect(x: 0, y: 0, width: width, height: 100)
        if isBadge {
            let n = Int(hex, radix: 16) ?? 0
            let brightness = (n >> 16)*299 + (n >> 8 & 255)*587 + (n & 255)*114
            ink = brightness > 143000 ? "14151A" : "FFFFFF"
            ctx.setFillColor(color(hex))
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 18, cornerHeight: 18, transform: nil))
            ctx.fillPath()
            ctx.setFillColor(color(accent))
            ctx.addPath(CGPath(roundedRect: CGRect(x: 19, y: 28, width: 81, height: 53),
                               cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.fillPath()
            ctx.move(to: CGPoint(x: 37, y: 30))
            ctx.addLine(to: CGPoint(x: 46, y: 17))
            ctx.addLine(to: CGPoint(x: 73, y: 17))
            ctx.addLine(to: CGPoint(x: 82, y: 30))
            ctx.fillPath()
            ctx.setFillColor(color("14151A"))
            ctx.fillEllipse(in: CGRect(x: 39, y: 33, width: 41, height: 41))
            ctx.fillEllipse(in: CGRect(x: 84, y: 35, width: 8, height: 8))
            ctx.setStrokeColor(color(accent))
            ctx.setLineWidth(3)
            ctx.strokeEllipse(in: CGRect(x: 46, y: 40, width: 27, height: 27))
            ctx.setFillColor(color("FFFFFF"))
            ctx.fillEllipse(in: CGRect(x: 52, y: 46, width: 7, height: 7))
            ctx.setStrokeColor(color(ink, alpha: 0.35))
            ctx.stroke(CGRect(x: 120, y: 22, width: 1, height: 56), width: 1)
            box = CGRect(x: 140, y: 21, width: width-160, height: 58)
        }
        let text = NSAttributedString(string: word, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(typeface as CFString, 100, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(ink),
            NSAttributedString.Key(kCTKernAttributeName as String): word == "SONY" ? 5.0 : -2.0
        ])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        guard !bounds.isEmpty else { return }
        let w = min(box.width, bounds.width * box.height/bounds.height * 1.15)
        ctx.translateBy(x: box.midX - w/2, y: box.maxY)
        ctx.scaleBy(x: w/bounds.width, y: -box.height/bounds.height)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: -bounds.minX, y: -bounds.minY)
        CTLineDraw(line, ctx)
    }
}

extension Studio {
    public static func emblemPreview(_ emblem: CameraEmblem) -> CGImage? {
        let height = 72
        let width = Int(ceil(emblem.aspect * Double(height)))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
        ctx.translateBy(x: CGFloat(width)/2, y: CGFloat(height)/2)
        ctx.scaleBy(x: 1, y: -1)
        emblem.draw(in: ctx, height: CGFloat(height), hex: emblem.isBadge ? "101114" : "FAFAFA", opacity: 1)
        return ctx.makeImage()
    }
}
#endif
