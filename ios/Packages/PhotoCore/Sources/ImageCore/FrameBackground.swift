#if canImport(CoreImage)
import CoreImage
import PhotoDomain
import Foundation

/// One soft layer owned by the preview's rendering actor. Tint, borders and the
/// rounded mask are composited separately and do not invalidate this image.
public final class PreviewBackdropCache {
    private var entry: (source: CGImage, canvas: CGSize, output: CGSize, strength: Double, image: CGImage)?

    public init() {}

    func blurred(_ source: CGImage, settings: PhotoBackdrop, canvas: CGSize, output: CGSize,
                 interactive: Bool) throws -> CGImage {
        if let entry, entry.source === source, entry.canvas == canvas, entry.strength == settings.strength,
           entry.output == output || (interactive && entry.output.width >= output.width &&
                                      entry.output.height >= output.height) {
            return entry.image
        }
        let image = try FrameBackground.blurred(source, settings, output: output)
        entry = (source, canvas, output, settings.strength, image)
        return image
    }
}

enum FrameBackground {
    // A CIContext can render on multiple threads. Each render builds its own immutable filter graph.
    private static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
        .workingFormat: CIFormat.RGBAh.rawValue, .cacheIntermediates: false
    ])

    static func draw(_ image: CGImage, frame: Frame, layout: Layout,
                     in ctx: CGContext, output: CGSize, previewCache: PreviewBackdropCache?,
                     interactive: Bool) throws {
        let edges = EdgeSide.allCases.filter { !frame[$0].transparent && !layout.band($0).isEmpty }
        guard !edges.isEmpty else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Extend the adjacent band under each arc. The foreground supplies the single
        // antialiased boundary, so the join has no translucent seam.
        var areas = edges.map { ($0, layout.band($0)) }
        let r = layout.photoRadius
        if r > 0 {
            for horizontal in [EdgeSide.top, .bottom] {
                for vertical in [EdgeSide.left, .right] {
                    let side = layout.band(horizontal).isEmpty ? vertical : horizontal
                    guard edges.contains(side) else { continue }
                    let x = vertical == .left ? layout.photo.minX : layout.photo.maxX - r
                    let y = horizontal == .top ? layout.photo.minY : layout.photo.maxY - r
                    areas.append((side, CGRect(x: x, y: y, width: r, height: r)))
                }
            }
        }
        ctx.addRects(areas.map { $0.1 })
        ctx.clip()
        if let settings = frame.backdrop {
            try Task.checkCancellation()
            let backdrop = try previewCache?.blurred(image, settings: settings, canvas: layout.canvas.size,
                                                     output: output, interactive: interactive)
                ?? blurred(image, settings, output: output)
            try Task.checkCancellation()
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.translateBy(x: 0, y: layout.canvas.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(backdrop, in: layout.canvas)
            ctx.restoreGState()
            let tint = min(1, abs(settings.light) / 100)
            if tint > 0 {
                ctx.setFillColor(color(settings.light < 0 ? "000000" : "FFFFFF", alpha: tint))
                ctx.fill(layout.canvas)
            }
        } else {
            for (edge, rect) in areas {
                ctx.setFillColor(color(frame[edge].hex))
                ctx.fill(rect)
            }
        }
        if let motif = frame.motif {
            try Task.checkCancellation()
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            Artwork(ctx, layout).paint(motif, image: image)
            ctx.restoreGState()
        }
        if let trim = frame.trim {
            ctx.setShouldAntialias(true)
            decorate(trim, layout, in: ctx)
        }
    }

    fileprivate static func blurred(_ source: CGImage, _ settings: PhotoBackdrop, output: CGSize) throws -> CGImage {
        // Cap only the soft layer. Use a relative radius at preview, thumbnail and export sizes.
        let factor = min(1, 1600 / max(output.width, output.height))
        let w = max(1, (output.width * factor).rounded())
        let h = max(1, (output.height * factor).rounded())
        let ratio = max(w / CGFloat(source.width), h / CGFloat(source.height))
        let input = CIImage(cgImage: source)
        let scaled = input.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio),
                                       highQualityDownsample: true)
        let rect = CGRect(x: scaled.extent.midX - w/2, y: scaled.extent.midY - h/2,
                          width: w, height: h)
        let radius = max(0.5, min(w, h) * min(100, max(1, settings.strength)) / 1400)
        let softened = scaled.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: rect)
            .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        guard let result = context.createCGImage(softened, from: CGRect(x: 0, y: 0, width: w, height: h),
                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw StudioError("无法生成模糊背景，请减小尺寸或切换到纯色。")
        }
        return result
    }

    private static func decorate(_ trim: FrameTrim, _ layout: Layout, in ctx: CGContext) {
        let u = layout.short / 100
        let canvas = layout.canvas, photo = layout.photo
        func strokePhoto(outset: CGFloat, width: CGFloat) {
            if layout.photoRadius > 0 {
                ctx.addPath(layout.roundedPhoto(outset: outset))
                ctx.setLineWidth(width)
                ctx.strokePath()
            } else {
                ctx.stroke(photo.insetBy(dx: -outset, dy: -outset), width: width)
            }
        }
        switch trim {
        case .lift:
            ctx.setShadow(offset: CGSize(width: 0, height: -u * abs(ctx.ctm.d) * 0.65),
                          blur: 2.3 * u * abs(ctx.ctm.d), color: color("10121C", alpha: 0.48))
            ctx.setFillColor(color("FFFFFF"))
            if layout.photoRadius > 0 {
                ctx.addPath(layout.roundedPhoto(outset: 0.55*u))
                ctx.fillPath()
            } else {
                ctx.fill(photo.insetBy(dx: -0.55*u, dy: -0.55*u))
            }
        case .stripe:
            let band = layout.band(.bottom)
            let colors = ["E47252", "EAA940", "EBD266", "73AB91", "6083B5"]
            let length = min(band.height * 0.22, 4*u)
            for (i, hex) in colors.enumerated() {
                ctx.setFillColor(color(hex))
                ctx.fill(CGRect(x: band.midX + (CGFloat(i)-2.5)*length, y: band.minY + band.height*0.22,
                                width: length, height: length*0.45))
            }
        case .film:
            ctx.setFillColor(color("EDDCC0"))
            let count = max(2, Int((canvas.width / (7*u)).rounded()))
            let pitch = canvas.width / CGFloat(count)
            for band in [layout.band(.top), layout.band(.bottom)] where !band.isEmpty {
                let h = min(2.8*u, band.height*0.43)
                for i in 0..<count {
                    let box = CGRect(x: (CGFloat(i)+0.5)*pitch-1.8*u, y: band.midY-h/2,
                                     width: 3.6*u, height: h)
                    ctx.addPath(CGPath(roundedRect: box, cornerWidth: h*0.19, cornerHeight: h*0.19, transform: nil))
                }
                ctx.fillPath()
            }
        case .post:
            ctx.setLineWidth(1.5*u)
            for (i, hex) in ["A6453D", "335777"].enumerated() {
                ctx.setStrokeColor(color(hex))
                ctx.setLineDash(phase: CGFloat(i)*6*u, lengths: [3.8*u, 8.2*u])
                ctx.stroke(canvas.insetBy(dx: 2*u, dy: 2*u))
            }
        case .gold:
            ctx.setStrokeColor(color("D4B680"))
            strokePhoto(outset: 1.3*u, width: 0.25*u)
            ctx.stroke(canvas.insetBy(dx: 1.5*u, dy: 1.5*u), width: 0.12*u)
        case .finder:
            ctx.setStrokeColor(color("FCF6E9"))
            ctx.setLineWidth(0.55*u)
            for x in [CGFloat(-1), 1] {
                for y in [CGFloat(-1), 1] {
                    let corner = CGPoint(x: photo.midX + x*(photo.width/2+2*u),
                                         y: photo.midY + y*(photo.height/2+2*u))
                    ctx.move(to: CGPoint(x: corner.x-x*7*u, y: corner.y))
                    ctx.addLine(to: corner)
                    ctx.addLine(to: CGPoint(x: corner.x, y: corner.y-y*7*u))
                    ctx.strokePath()
                }
            }
        case .outline:
            ctx.setStrokeColor(color("FFFFFF", alpha: 0.90))
            strokePhoto(outset: 1.4*u, width: 0.5*u)
        }
    }
}
#endif
