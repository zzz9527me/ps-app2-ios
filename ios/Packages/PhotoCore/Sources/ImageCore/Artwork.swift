#if canImport(CoreImage)
import Foundation
import CoreGraphics
import PhotoDomain

/// Coordinates are expressed in hundredths of the short side. FrameBackground clips to visible bands.
struct Artwork {
    let c: CGContext
    let p: CGRect
    let w, h: CGFloat
    var bottom: CGFloat { h-p.maxY }
    var by: CGFloat { p.maxY + bottom/2 }
    init(_ context: CGContext, _ layout: Layout) {
        c = context
        let unit = layout.short/100
        c.scaleBy(x: unit, y: unit)
        p = layout.photo.applying(CGAffineTransform(scaleX: 1/unit, y: 1/unit))
        w = layout.canvas.width/unit
        h = layout.canvas.height/unit
    }

    func fill(_ rect: CGRect, _ hex: String, _ opacity: CGFloat = 1) {
        c.setFillColor(color(hex, alpha: opacity))
        c.fill(rect)
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: String, _ opacity: CGFloat = 1) {
        c.setFillColor(color(hex, alpha: opacity))
        c.fillEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
    }
    func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: String, _ width: CGFloat = 0.3) {
        c.setStrokeColor(color(hex))
        c.setLineWidth(width)
        c.strokeEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
    }
    func stroke(_ rect: CGRect, _ hex: String, _ width: CGFloat, _ opacity: CGFloat = 1) {
        c.setStrokeColor(color(hex, alpha: opacity))
        c.stroke(rect, width: width)
    }
    func edge(_ inset: CGFloat, _ hex: String, _ width: CGFloat, _ opacity: CGFloat = 1) {
        stroke(CGRect(x: inset, y: inset, width: w-inset*2, height: h-inset*2), hex, width, opacity)
    }
    func line(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat, _ hex: String,
              _ width: CGFloat = 0.3, _ opacity: CGFloat = 1) {
        c.setStrokeColor(color(hex, alpha: opacity))
        c.setLineWidth(width)
        c.move(to: CGPoint(x: x, y: y))
        c.addLine(to: CGPoint(x: endX, y: endY))
        c.strokePath()
    }
    func shape(_ points: [(CGFloat, CGFloat)], _ hex: String, _ opacity: CGFloat = 1) {
        c.setFillColor(color(hex, alpha: opacity))
        c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        c.closePath()
        c.fillPath()
    }
    func place(_ x: CGFloat, _ y: CGFloat, angle: CGFloat = 0, _ work: () -> Void) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: angle)
        work()
        c.restoreGState()
    }
    // Local positive axes always point into the canvas.
    func corners(_ work: () -> Void) {
        for x in [CGFloat(0),w] {
            for y in [CGFloat(0),h] {
                place(x,y) {
                    c.scaleBy(x: x == 0 ? 1 : -1, y: y == 0 ? 1 : -1)
                    work()
                }
            }
        }
    }
    func repeatAlong(_ span: CGFloat, pitch: CGFloat, _ work: (CGFloat, Int) -> Void) {
        let count = max(1, min(1200, Int((span/pitch).rounded())))
        for i in 0..<count { work((CGFloat(i)+0.5)*span/CGFloat(count), i) }
    }
    func graduated(_ colors: [String], vertical: Bool = false, area: CGRect? = nil) {
        let box = area ?? CGRect(x: 0, y: 0, width: w, height: h)
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: colors.map { color($0) } as CFArray, locations: nil) else { return }
        c.saveGState()
        c.clip(to: box)
        c.drawLinearGradient(g, start: box.origin,
            end: CGPoint(x: vertical ? box.minX : box.maxX, y: box.maxY), options: [])
        c.restoreGState()
    }

    func paint(_ motif: FrameMotif, image: CGImage) {
        let white = "FFFFFF", black = "17181B", brass = "D4B575"
        switch motif {
        case .shutter:
            let x = w * 0.12
            dot(x,by,4.7,black)
            for k in 0..<6 {
                place(x,by,angle: CGFloat(k) * .pi/3) { line(0,-4.6,2,0,white,0.32) }
            }
            line(w*0.21,by-4,w*0.21,by+4,"C4C4C4",0.21)
        case .split:
            fill(CGRect(x: 0, y: p.maxY, width: w*0.36, height: bottom),black)
            line(w*0.36,p.maxY,w*0.36,h,"F6C430",0.8)
        case .ruler:
            repeatAlong(p.height, pitch: 1.6) { t,i in
                line(p.maxX+0.7,p.minY+t,p.maxX+(i.isMultiple(of: 5) ? 4.8 : 2.8),p.minY+t,
                     i.isMultiple(of: 10) ? "FFC041" : white,0.23)
            }
        case .target:
            corners {
                line(3,3,11,3,white,0.38)
                line(3,3,3,11,white,0.38)
            }
            dot(w*0.15,by,1.65,"F64338")
            line(w*0.78,by,w*0.86,by,white,0.35)
        case .time:
            for i in 0..<3 { ring(7+CGFloat(i)*3.6,by,1.2,"FF9D55",0.5) }
            line(w*0.2,by,w*0.49,by,"AB6947",0.18)
        case .dots, .strip, .chips, .fade, .tones:
            palette(motif, image)
        case .ink:
            place(w/2,by+6,angle: -0.04) {
                shape([(-19,0),(-3,-0.45),(16,0.2),(-1,0.25)],"494338")
                line(-6,0.8,11,0.18,"494338",0.13)
            }
        case .tape:
            for (x,y,a) in [(w*0.26,p.minY,-0.15),(w*0.76,p.maxY,-0.09)] {
                place(x,y,angle: a) {
                    fill(CGRect(x: -14,y: -4.3,width: 28,height: 8.6),"FEF7DC",0.82)
                    for i in -6...6 { line(CGFloat(i)*2,-4,CGFloat(i)*2,4,"BB9875",0.22,0.6) }
                }
            }
        case .pocket:
            corners {
                shape([(3,3),(22,3),(3,22)],"E7D9B6")
                line(3,19,19,3,"927A55",0.3)
            }
            stroke(p.insetBy(dx: -1.2, dy: -1.2),white,0.34)
        case .lace:
            repeatAlong(w, pitch: 4.3) { x,_ in
                dot(x,0,1.28,"993F50"); dot(x,h,1.28,"993F50")
            }
            repeatAlong(h, pitch: 4.3) { y,_ in
                dot(0,y,1.28,"993F50"); dot(w,y,1.28,"993F50")
            }
            edge(3.8,"AD7982",0.22)
        case .tiny:
            let size = min(bottom*0.64,w*0.15)
            for i in 0..<3 {
                let cx = w * (0.49 + 0.19*CGFloat(i))
                let width = size * max(1,p.width/p.height), height = size * max(1,p.height/p.width)
                place(cx,by) {
                    c.clip(to: CGRect(x: -size/2,y: -size/2,width: size,height: size))
                    c.scaleBy(x: 1, y: -1)
                    let focal = CGFloat(i)/2
                    c.draw(image, in: CGRect(x: -size/2-(width-size)*focal, y: -size/2-(height-size)*focal,
                                             width: width,height: height))
                }
            }
        case .negative:
            repeatAlong(h,pitch: 7.2) { y,_ in
                for x in [CGFloat(4),w-4] {
                    fill(CGRect(x: x-1.5,y: y-2,width: 3,height: 4),"FBDFB3")
                }
            }
        case .subtitles:
            for x in [w*0.11, w*0.89] { line(x-4,p.minY/2,x+4,p.minY/2,"D6BF91",0.45) }
            shape([(w/2-1.5,4),(w/2+1.5,5.9),(w/2-1.5,7.8)],"D6BF91")
        case .slate:
            repeatAlong(w,pitch: 15) { x,_ in
                shape([(x-6,0),(x+1,0),(x+6,p.minY),(x-1,p.minY)],"E4DFCF")
            }
            for x in [w*0.15,w*0.85] { line(x,by-4,x,by+4,white,0.23) }
        case .burn:
            graduated(["F9CB65","BD3F17","270F22","180E21","7F2729"])
            stroke(p.insetBy(dx: -0.9,dy: -0.9),"FEC765",0.3,0.65)
            dot(0,h*0.3,13,"FF9A47",0.33)
        case .vhs:
            repeatAlong(h,pitch: 0.78) { y,_ in line(0,y,w,y,white,0.16,0.16) }
            for (i,hex) in ["6ED6DB","E68AB4","F0C956"].enumerated() {
                line(w*0.08,by+CGFloat(i)-1,w*0.26,by+CGFloat(i)-1,hex,0.9)
            }
            dot(w*0.9,p.minY/2,1.4,"FF4845")
        case .glass:
            c.setFillColor(color("FFFFFF",alpha: 0.68))
            let panel = CGRect(x: 4,y: 4,width: w-8,height: h-8)
            c.addPath(CGPath(roundedRect: panel, cornerWidth: 4, cornerHeight: 4, transform: nil))
            c.fillPath()
            stroke(p.insetBy(dx: -0.9,dy: -0.9),white,0.35)
        case .prism:
            for (i,hex) in ["FF8478","EDC390","8CE5DB","A0B0FF"].enumerated() {
                let t = CGFloat(i)*0.19*w
                shape([(t,0),(t+w*0.19,0),(t-w*0.18,h),(t-w*0.37,h)],hex,0.33)
            }
            edge(2,white,0.3,0.85)
        case .bokeh:
            for i in 0..<68 {
                let a = CGFloat((i*41)%101)/101, b = CGFloat((i*23)%31)/31
                let hex = ["FDE8AC","B7DBF9","FFA795","FDF9E5"][i%4]
                let x = i%2 == 0 ? w*a : (i%4 == 1 ? 1 : w-14)+13*b
                let y = i%2 == 1 ? h*a : (i%4 == 0 ? 1 : h-14)+13*b
                dot(x,y,1+CGFloat(i%6),hex,0.19+b*0.22)
            }
        case .echo:
            for k in 1...4 {
                let inset = CGFloat(k)*3
                stroke(p.insetBy(dx: -inset,dy: -inset),white,1.3,1-CGFloat(k)*0.19)
            }
        case .mirror:
            c.draw(image, in: CGRect(x: p.minX,y: p.maxY,width: p.width,height: p.height))
            let rect = CGRect(x: 0, y: p.maxY, width: w, height: bottom)
            repeatAlong(bottom,pitch: 0.42) { n,_ in
                line(rect.minX,rect.minY+n,w,rect.minY+n,"102339",0.65,0.14+0.8*n/bottom)
            }
        case .wood:
            for i in 0..<45 {
                edge(0.1+CGFloat(i)*0.14,["503024","6F4731","744633","5A3626","7D5136","633826","855139"][i%7],0.24)
            }
            corners { line(0,0,6.2,6.2,"352218",0.25) }
            edge(6.5,"B89771",0.55)
            stroke(p.insetBy(dx: -0.35,dy: -0.35),"784A33",0.7,0.65)
        case .bronze:
            for (i,hex) in ["422D1E","C3854D","EEC680","936142","613722","AD7044","DEAE6E","875032"].enumerated() {
                edge(CGFloat(i)+0.5,hex,1.12)
            }
            edge(10,brass,0.45)
            corners { dot(4.3,4.3,1.5,"5A3724"); dot(4,4,1,brass) }
        case .mat:
            edge(1,"353530",2)
            stroke(p.insetBy(dx: -2.3,dy: -2.3),white,4.6)
            stroke(p.insetBy(dx: -4.6,dy: -4.6),"958D7D",0.3)
            shape([(p.minX,p.minY),(p.minX-0.8,p.minY-0.8),(p.maxX+0.8,p.minY-0.8),
                   (p.maxX,p.minY)],"BBB6AD")
        case .deco:
            edge(3,brass,0.28)
            edge(4.6,brass,0.5)
            edge(8,brass,0.22)
            corners {
                for i in 0...2 {
                    let d = 8 + CGFloat(i)*3
                    line(0,d,d,0,brass,0.52)
                }
                dot(8,8,1.2,brass)
            }
        case .linen:
            repeatAlong(w,pitch: 0.47) { x,i in line(x,0,x,h,i%2 == 0 ? white : black,0.2,0.15) }
            repeatAlong(h,pitch: 0.44) { y,_ in line(0,y,w,y,"745942",0.17,0.23) }
            c.setLineDash(phase: 0, lengths: [1.5,0.9])
            edge(2.6,white,0.42)
        case .lavender, .rose, .citrus, .autumn, .daisy:
            garden(motif)
        case .coast, .trail, .plane, .stamp, .atlas:
            travel(motif)
        case .news, .cover, .poster, .wall, .vinyl:
            printArt(motif)
        case .grid, .letter, .heart, .stars, .holiday:
            journal(motif)
        }
    }
}
#endif
