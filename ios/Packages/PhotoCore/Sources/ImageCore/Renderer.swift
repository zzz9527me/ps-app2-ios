#if canImport(CoreImage)
import CoreGraphics
import CoreText
import Foundation
import PhotoDomain

func color(_ hex: String, alpha: Double = 1) -> CGColor {
    let n = Int(hex, radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat(n >> 16)/255, green: CGFloat(n >> 8 & 255)/255,
                   blue: CGFloat(n & 255)/255, alpha: alpha)
}

extension Layout {
    /// Keep the lifted paper and the inner keylines concentric with the photograph.
    func roundedPhoto(outset: CGFloat = 0) -> CGPath {
        let radius = photoRadius + outset
        return CGPath(roundedRect: photo.insetBy(dx: -outset, dy: -outset),
                      cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}

/// Layout uses full-size, top-left pixel coordinates. Preview and export only change the CTM.
private struct Typeset {
    var lines = [(CTLine, CGFloat, CGFloat)]()
    var width: CGFloat = 0
    var height: CGFloat = 0
    init(_ mark: Mark, _ layout: Layout) {
        let fontSize = max(1, layout.short * mark.size / 100)
        if let emblem = mark.emblem {
            height = fontSize
            width = height * emblem.aspect
            return
        }
        var traits = CTFontSymbolicTraits()
        if mark.bold { traits.insert(.traitBold) }
        if mark.italic { traits.insert(.traitItalic) }
        let base = CTFontCreateWithName(mark.font as CFString, fontSize, nil)
        let font = CTFontCreateCopyWithSymbolicTraits(base, 0, nil, traits, traits) ?? base
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(mark.hex, alpha: mark.opacity),
            NSAttributedString.Key(kCTKernAttributeName as String): mark.tracking * fontSize
        ]
        let box = max(1, layout.canvas.width * mark.width / 100)
        for part in mark.body.components(separatedBy: "\n") {
            let text = NSAttributedString(string: part.isEmpty ? " " : part, attributes: attrs)
            let setter = CTTypesetterCreateWithAttributedString(text)
            var start = 0
            while start < text.length {
                let length = mark.kind == .icon ? text.length : max(1, CTTypesetterSuggestLineBreak(setter, start, box))
                let line = CTTypesetterCreateLine(setter, CFRange(location: start, length: length))
                var up: CGFloat = 0, down: CGFloat = 0
                let span = CGFloat(CTLineGetTypographicBounds(line, &up, &down, nil))
                let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
                let l = ink.isNull ? 0 : min(0, ink.minX)
                let r = ink.isNull ? span : max(span, ink.maxX)
                if !ink.isNull { up = max(up, ink.maxY); down = max(down, -ink.minY) }
                if !lines.isEmpty { height += mark.leading * fontSize }
                lines.append((line, r-l, height+up))
                width = max(width, r-l)
                height += up + down
                start += length
            }
        }
    }
    func bounds(for mark: Mark, layout: Layout) -> CGRect {
        let box = CGRect(x: -width/2, y: -height/2, width: width, height: height)
            .applying(CGAffineTransform(rotationAngle: mark.rotation * .pi / 180))
        let center = layout.center(mark, rotatedSize: box.size)
        return box.offsetBy(dx: center.x, dy: center.y)
    }
    func draw(in ctx: CGContext, mark: Mark) {
        if let emblem = mark.emblem {
            emblem.draw(in: ctx, height: height, hex: mark.hex, opacity: mark.opacity)
            return
        }
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        for (line, span, baseline) in lines {
            let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
            let x = -width/2 + (width-span) * CGFloat(mark.alignment)/2 - (ink.isNull ? 0 : min(0, ink.minX))
            ctx.textPosition = CGPoint(x: x, y: height/2 - baseline)
            CTLineDraw(line, ctx)
        }
    }
}

extension Studio {
    public static func bounds(_ mark: Mark, layout: Layout) -> CGRect {
        guard !mark.isMissingPhotoInfo else { return .null }
        return Typeset(mark, layout).bounds(for: mark, layout: layout)
    }

    public static func issues(_ frame: Frame, layout: Layout) -> [UUID: String] {
        var result = [UUID: String]()
        for m in frame.layers where !m.isMissingPhotoInfo {
            let bounds = bounds(m, layout: layout)
            if layout.band(m.side).isEmpty {
                result[m.id] = "请启用\(m.side.name)边并增加厚度"
            } else if m.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result[m.id] = "请填写文字或删除空图层"
            } else if !layout.canvas.contains(bounds) {
                result[m.id] = "超出画布，请缩小或移动"
            } else if m.kind == .icon && !layout.band(m.side).contains(bounds) {
                result[m.id] = "图标须完整放在边框内"
            } else if !m.approved && bounds.intersection(layout.photo).isEmpty == false {
                result[m.id] = "文字覆盖照片，请调整或确认"
            }
        }
        return result
    }

    public static func render(_ image: CGImage, layout: Layout, frame: Frame, width: Int,
                              background: String? = nil, previewCache: PreviewBackdropCache? = nil,
                              interactive: Bool = false) throws -> CGImage {
        let height = layout.height(for: width)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard width > 0, width <= 65535, height <= 65535, width * height <= 65_000_000,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                  CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw StudioError("当前画布过大，请减小输出尺寸。")
        }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(width)/layout.canvas.width, y: -CGFloat(height)/layout.canvas.height)
        ctx.clear(layout.canvas)
        if let background {
            ctx.setFillColor(color(background))
            ctx.fill(layout.canvas)
        }
        ctx.setShouldAntialias(false)
        try FrameBackground.draw(image, frame: frame, layout: layout, in: ctx,
                                 output: CGSize(width: width, height: height), previewCache: previewCache,
                                 interactive: interactive)
        try Task.checkCancellation()
        ctx.interpolationQuality = interactive ? .medium : .high
        ctx.saveGState()
        if layout.photoRadius > 0 {
            ctx.setShouldAntialias(true)
            ctx.addPath(layout.roundedPhoto())
            ctx.clip()
            // Replace the corner underlay, including where the source PNG itself is transparent.
            ctx.setBlendMode(.copy)
        }
        ctx.translateBy(x: layout.photo.minX, y: layout.photo.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: layout.photo.size))
        ctx.restoreGState()
        if layout.photoRadius > 0, let background {
            ctx.saveGState()
            ctx.setBlendMode(.destinationOver)
            ctx.setFillColor(color(background))
            ctx.fill(layout.photo)
            ctx.restoreGState()
        }
        ctx.setShouldAntialias(true)
        for m in frame.layers where !m.isMissingPhotoInfo {
            try Task.checkCancellation()
            let set = Typeset(m, layout)
            let rect = set.bounds(for: m, layout: layout)
            ctx.saveGState()
            ctx.translateBy(x: rect.midX, y: rect.midY)
            ctx.rotate(by: m.rotation * .pi / 180)
            set.draw(in: ctx, mark: m)
            ctx.restoreGState()
        }
        guard let result = ctx.makeImage() else { throw StudioError("内存不足，请尝试较小的尺寸。") }
        return result
    }
}
#endif
