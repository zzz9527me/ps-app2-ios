#if canImport(CoreImage)
import Foundation
import CoreGraphics
import PhotoDomain

extension Artwork {
    // Sample at a fixed cost, group by brightness, and average each group in sRGB for the color chips.
    static func swatches(_ image: CGImage) -> [String] {
        let n = 40
        guard let ctx = CGContext(data: nil,width: n,height: n,bitsPerComponent: 8,bytesPerRow: n*4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                CGBitmapInfo.byteOrder32Big.rawValue), let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self)
            else { return ["222222","555555","888888","BBBBBB","EEEEEE"] }
        ctx.interpolationQuality = .high
        let rect = CGRect(x: 0,y: 0,width: n,height: n)
        ctx.setFillColor(color("FFFFFF"))
        ctx.fill(rect)
        ctx.draw(image,in: rect)
        var samples = [(l: Int,r: Int,g: Int,b: Int)]()
        for i in stride(from: 0,to: n*n*4,by: 4) {
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            samples.append((r*3+g*6+b,r,g,b))
        }
        samples.sort { $0.l < $1.l }
        let length = samples.count/5
        return (0..<5).map { group in
            var r = 0, g = 0, b = 0
            for pixel in samples[(group*length)..<((group+1)*length)] {
                r += pixel.r; g += pixel.g; b += pixel.b
            }
            return String(format: "%02X%02X%02X", r/length, g/length, b/length)
        }
    }

    func palette(_ motif: FrameMotif, _ image: CGImage) {
        let colors = Self.swatches(image)
        if motif == .fade {
            graduated(colors)
            stroke(p.insetBy(dx: -0.7,dy: -0.7),"FFFFFF",1.4,0.9)
            return
        }
        for (i,hex) in colors.enumerated() {
            let t = CGFloat(i)
            switch motif {
            case .dots:
                let x = w/2+(t-2)*11
                dot(x,by,3.8,hex)
                ring(x,by,3.8,"BDBDBD",0.1)
            case .strip:
                fill(CGRect(x: w*t/5,y: p.maxY,width: w/5+0.02,height: bottom*0.4),hex)
            case .chips:
                let x = (p.maxX+w)/2
                let y = p.midY + (t-2)*16
                fill(CGRect(x: x-6,y: y-7,width: 12,height: 14),"FFFFFF")
                fill(CGRect(x: x-5.3,y: y-6.3,width: 10.6,height: 10.4),hex)
                line(x-5,y+5.6,x-2.5,y+5.6,"303030",0.35)
            case .tones:
                let x = w*0.65+(t-2)*7
                dot(x,by,5.7,hex)
                ring(x,by,5.7,"191B20",0.54)
                ring(x,by,5.1,"FFFFFF",0.18)
            default: break
            }
        }
    }

    private func leaf(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ angle: CGFloat, _ hex: String) {
        place(x,y,angle: angle) {
            c.setFillColor(color(hex))
            c.move(to: .zero)
            c.addQuadCurve(to: CGPoint(x: size,y: 0),control: CGPoint(x: size*0.4,y: -size*0.46))
            c.addQuadCurve(to: .zero,control: CGPoint(x: size*0.6,y: size*0.46))
            c.fillPath()
            line(0,0,size*0.8,0,"FFF7D6",0.16,0.72)
        }
    }
    private func petals(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: String, _ count: Int) {
        for k in 0..<count {
            place(x,y,angle: CGFloat(k)*2 * .pi/CGFloat(count)) {
                c.setFillColor(color(hex))
                c.fillEllipse(in: CGRect(x: r*0.1,y: -r*0.24,width: r*0.9,height: r*0.48))
            }
        }
        dot(x,y,r*0.34,"F6B544")
    }
    func garden(_ motif: FrameMotif) {
        switch motif {
        case .lavender:
            corners {
                for j in 0..<3 {
                    place(5.5,28,angle: CGFloat(j-1)*0.19) {
                        line(0,0,0,-20,"687E53",0.3)
                        leaf(0,-3,5,-1.1,"789476")
                        for k in 0...8 {
                            let y = -10-CGFloat(k)*1.23
                            dot(k%2 == 0 ? -0.55 : 0.55,y,1.04,k%3 == 0 ? "876498" : "AC8AC4")
                        }
                    }
                }
            }
            edge(1.6,"947AA9",0.2)
        case .rose:
            edge(4.2,"B78A68",0.28)
            corners {
                leaf(8,7,11,-0.2,"748962")
                leaf(7,8,10,1.78,"4D705B")
                for k in 0..<5 {
                    let r = CGFloat(6-k)
                    dot(6.8+sin(CGFloat(k)),7+cos(CGFloat(k)),r,
                        ["B54759","EA7D8E","C1556B","F6ADB1","9B364E"][k])
                }
                petals(18,5,3.6,"FFFCED",6)
            }
        case .citrus:
            corners {
                for x in [CGFloat(7),29] {
                    leaf(x+1,6,9,-0.37,"639643")
                    dot(x,6.5,5.1,"F1AB20"); dot(x,6.5,4.45,"FFFBDF"); dot(x,6.5,3.9,"FFCF32")
                    for i in 0..<8 {
                        place(x,6.5,angle: CGFloat(i) * .pi/4) { line(0,0,4,0,"FFFCDF",0.36) }
                    }
                }
                leaf(6,12,9,1.77,"397454")
            }
        case .autumn:
            for x in [CGFloat(5.7),w-5.7] {
                repeatAlong(h,pitch: 16) { y,i in
                    place(x,y,angle: i%2 == 0 ? 0.16 : -0.36) {
                        let hex = ["F7AF46","BD5430","E48833"][i%3]
                        for k in -2...2 { leaf(0,2,8-CGFloat(abs(k)),CGFloat(k)*0.61-1.57,hex) }
                        line(0,2,0,5,"ECC69A",0.35)
                    }
                }
            }
        case .daisy:
            for x in [CGFloat(5.4),w-5.4] {
                repeatAlong(h-19,pitch: 13.5) { y,_ in petals(x,y+9.5,4,"FFFDF6",9) }
            }
            repeatAlong(w,pitch: 13.5) { x,_ in
                petals(x,5.35,4,"FFFDF6",9); petals(x,h-5.35,4,"FFFDF6",9)
            }
        default: break
        }
    }

    private func barcode(_ x: CGFloat, _ y: CGFloat, _ hex: String) {
        for i in 0..<24 {
            let t = CGFloat(i)*0.65
            line(x+t,y-3.7,x+t,y+3.7,hex,i%5 == 1 || i%3 == 0 ? 0.59 : 0.21)
        }
    }

    func travel(_ motif: FrameMotif) {
        switch motif {
        case .coast:
            dot(w*0.77,by+1,5.5,"F19D58")
            for (i,hex) in ["83C9CD","469499","226178"].enumerated() {
                var points: [(CGFloat,CGFloat)] = [(0,h)]
                for k in 0...180 {
                    let t = CGFloat(k)/180
                    let y = by+2.3+CGFloat(i)*2.9+1.6*sin(t*20+CGFloat(i)*1.4)
                    points.append((w*t,y))
                }
                shape(points+[(w,h)],hex)
            }
        case .trail:
            dot(w*0.19,by,5,"F3A662")
            for i in 0...2 {
                var points: [(CGFloat,CGFloat)] = [(0,h)]
                for k in 0...16 {
                    let y = by+3+CGFloat(i)*3+sin(CGFloat(k*5+i*2))*3.8
                    points.append((w*CGFloat(k)/16, y))
                }
                shape(points+[(w,h)],["A1B49A","587966","274840"][i])
            }
        case .plane:
            let navy = "203F63"
            fill(CGRect(x: 0,y: p.maxY,width: w*0.19,height: bottom),navy)
            place(w*0.095,by,angle: -0.45) {
                shape([(-6,-2),(-4,-2),(-2,-0.8),(0,-0.8),(-2,-6),(0,-6),(3,-0.8),(6,0),
                    (3,0.8),(0,6),(-2,6),(0,0.8),(-2,0.8),(-4,2),(-6,2),(-4,0)],"FFF6DD")
            }
            barcode(w*0.86-8,by,navy)
            c.setLineDash(phase: 0,lengths: [1.1,0.9])
            line(w*0.72,p.maxY,w*0.72,h,navy,0.34)
        case .stamp:
            let ink = "AB553D"
            place(w*0.8,by,angle: -0.22) {
                ring(0,0,8.6,ink,0.52); ring(0,0,7.3,ink)
                for y in [-3,0,3] {
                    line(-17,CGFloat(y),5,CGFloat(y),ink,0.37)
                }
                for k in 0..<8 { dot(CGFloat(k)-3.5,-5,0.24,ink) }
            }
            edge(2.2,"83593C",0.16)
        case .atlas:
            repeatAlong(w,pitch: 5) { x,_ in line(x,0,x,h,"416963",0.13,0.35) }
            repeatAlong(h,pitch: 5) { y,_ in line(0,y,w,y,"416963",0.13,0.35) }
            place(w*0.17,by,angle: 0.5) {
                ring(0,0,5.7,"416963",0.37)
                shape([(-1.7,0),(0,-6.8),(1.7,0)],"B84733")
                shape([(-1.7,0),(0,6.8),(1.7,0)],"305654")
            }
        default: break
        }
    }

    func printArt(_ motif: FrameMotif) {
        let ink = "222224"
        switch motif {
        case .news:
            for y in [CGFloat(2.5),p.minY-2] {
                line(4,y,w-4,y,ink,0.44); line(4,y+0.9,w-4,y+0.9,ink,0.14)
            }
            line(4,by,w*0.32,by,ink); line(w*0.68,by,w-4,by,ink)
        case .cover:
            barcode(w*0.9-9,by,ink)
            line(w*0.5,by,w*0.71,by,"992635",0.31)
        case .poster:
            line(p.minX,p.maxY+3,p.maxX,p.maxY+3,ink,0.93)
            for i in 0..<4 { dot(w*0.85+CGFloat(i)*2.3,by+1,0.75,ink) }
        case .wall:
            for k in 0...55 {
                let x = w*CGFloat(k)/55
                let length = CGFloat((k*17)%11)*0.54
                shape([(x-2,0),(x+2,0),(x,4.5+length)],"FFF0C1")
            }
            corners { line(3,3,7,7,ink,0.43); line(7,3,3,7,ink,0.43) }
        case .vinyl:
            let x = p.maxX-16, y = p.midY
            dot(x,y,34,"121115")
            for n in 0..<22 { ring(x,y,17+CGFloat(n)*0.75,"45414A",0.16) }
            dot(x,y,18,"D97040")
            dot(x,y,17,"F4B059")
            for i in 0..<3 { line(w*0.08,by+CGFloat(i)*1.4,w*0.19,by+CGFloat(i)*1.4,"E67446",0.44) }
        default: break
        }
    }

    func journal(_ motif: FrameMotif) {
        switch motif {
        case .grid:
            repeatAlong(w,pitch: 4.8) { x,_ in line(x,0,x,h,"5E8DAC",0.15,0.56) }
            repeatAlong(h,pitch: 4.8) { y,_ in line(0,y,w,y,"5E8DAC",0.15,0.56) }
            repeatAlong(h,pitch: 9.5) { y,_ in dot(4.4,y,1.4,"4C504A") }
            fill(CGRect(x: w/2-18,y: by-4.3,width: 36,height: 8.6),"E5B45D",0.64)
        case .letter:
            for i in 0..<3 {
                let y = by+1.2+CGFloat(i)*3.2
                line(8,y,w-8,y,"9D8C78",0.17)
            }
            line(6,0,6,h,"AE6053",0.25)
            line(4.9,0,4.9,h,"AE6053",0.14)
        case .heart:
            corners {
                for i in 0..<3 {
                    place(6+CGFloat(i)*10,5.2,angle: i%2 == 0 ? -0.27 : 0.24) {
                        let hex = ["CA4757","E48889","EBA3A6"][i]
                        dot(-1.43,-1,1.94,hex); dot(1.43,-1,1.94,hex)
                        shape([(-3.2,-0.3),(0,3.6),(3.2,-0.3)],hex)
                    }
                }
            }
        case .stars:
            for i in 0..<95 {
                let x = CGFloat((i*43)%97)/97*w, y = CGFloat((i*61)%101)/101*h
                dot(x,y,0.19+CGFloat(i%5)*0.13,"FFEDB8",0.8)
            }
            corners {
                shape([(7,1),(8,6),(13,7),(8,8),(7,13),(6,8),(1,7),(6,6)],"FDE9A2")
            }
            dot(w*0.22,by,5,"FFE4A4")
            dot(w*0.22+2,by-1.3,4.6,"182446")
        case .holiday:
            edge(1.6,"F7CC85",0.4)
            corners {
                for i in 0..<3 {
                    place(7+CGFloat(i)*10,6) {
                        for k in 0..<6 {
                            place(0,0,angle: CGFloat(k) * .pi/3) {
                                line(0,0,3.4,0,"FFF8DD",0.32)
                                line(1.7,0,2.6,1,"FFF8DD",0.28)
                                line(1.7,0,2.6,-1,"FFF8DD",0.28)
                            }
                        }
                    }
                }
            }
        default: break
        }
    }
}
#endif
