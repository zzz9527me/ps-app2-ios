import Foundation
import PhotoDomain
import ImageCore

enum CollectionFrame {
    static func make(_ motif: FrameMotif, info: ImageInfo) -> Frame {
        let cream = "FFF8E8", ink = "222327", black = "101116", white = "FFFFFF"
        let serif = "Georgia", italic = "Georgia-Italic", mono = "Menlo-Regular"
        let heavy = "HelveticaNeue-Bold", script = "SnellRoundhand-Bold"
        func cleaned(_ text: String, fallback: String, max count: Int) -> String {
            let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return clean.isEmpty ? fallback : String(clean.prefix(count))
        }
        let camera = cleaned(info.camera, fallback: "PHOTO  /  " + info.format, max: 19)
        let exposure = cleaned(info.exposure, fallback: info.dimensions + " px", max: 40)
        let date = cleaned(info.date, fallback: "PHOTO DIARY", max: 10).replacingOccurrences(of: ":", with: ".")
        func line(_ body: String, _ font: String, _ size: Double, _ hex: String, y: Double = 50,
                  x: Double = 50, on side: EdgeSide = .bottom, spacing: Double = 0) -> Mark {
            var m = Mark(kind: .text, body: body)
            m.side = side
            m.size = size
            m.hex = hex
            m.font = font
            m.y = y
            m.x = x
            m.tracking = spacing
            m.width = 96
            if side == .right || side == .left { m.rotation = side == .right ? 90 : -90 }
            return m
        }
        func frame(_ hex: String, _ inset: Int, bottom: Int? = nil, top: Int? = nil,
                   left: Int? = nil, right: Int? = nil, blur: PhotoBackdrop? = nil,
                   _ layers: [Mark] = []) -> Frame {
            var f = Frame()
            f.motif = motif
            f.backdrop = blur
            f.layers = layers
            for side in EdgeSide.allCases {
                let thickness: Int? = switch side {
                case .top: top
                case .bottom: bottom
                case .left: left
                case .right: right
                }
                f.setThickness(thickness ?? inset, on: side)
                f[side].hex = hex
            }
            f.linked = bottom == nil && top == nil && left == nil && right == nil
            return f
        }
        switch motif {
        case .shutter:
            return frame(white, 240, bottom: 1620, [
                line(camera, heavy, 3.8, ink, y: 33, x: 55),
                line(exposure, mono, 2.25, "515256", y: 70, x: 55)])
        case .split:
            let brand = CameraEmblem.allCases.first { !$0.isBadge && info.camera.localizedCaseInsensitiveContains($0.word) }
            var title = line(brand?.rawValue ?? camera, heavy, 3.5, white, x: 18)
            if brand != nil { title.kind = .icon }
            else { title.body = info.camera.isEmpty ? info.format : String(camera.prefix(10)) }
            return frame(white, 0, bottom: 1370, [
                title, line(String(exposure.prefix(36)), mono, 2.25, ink, x: 68)])
        case .ruler:
            return frame("292D30", 340, right: 1300, [
                line(camera + "   /   " + String(exposure.prefix(24)), mono, 2.3, white, x: 65, on: .right)])
        case .target:
            return frame("191B20", 760, bottom: 1360, [line(camera, heavy, 3.7, white, spacing: 0.06)])
        case .time:
            return frame("211B1F", 420, bottom: 1220, [line(date, mono, 4.6, "FF9D55", x: 76)])
        case .dots:
            return frame(white, 550, bottom: 1660)
        case .strip:
            return frame("F8F5EE", 0, bottom: 1310, [line("COLOR  STUDY", mono, 2.7, ink, y: 70, spacing: 0.23)])
        case .chips:
            return frame("EEE9DD", 530, right: 1900)
        case .fade:
            return frame("BDA690", 1300)
        case .tones:
            return frame("191B20", 250, bottom: 1880, [line("PALETTE", heavy, 3.3, white, x: 22, spacing: 0.16)])
        case .ink:
            return frame("FFFDF7", 620, bottom: 2600, [line("Memories", script, 9.6, "3A3634", y: 48)])
        case .tape:
            return frame("E8D7B9", 940, bottom: 1860, [line("今天的风景", serif, 4.0, "5A4639", spacing: 0.18)])
        case .pocket:
            return frame("415951", 1020, bottom: 2130, [line(date, mono, 3.2, cream, spacing: 0.18)])
        case .lace:
            return frame("FFF9F0", 810, bottom: 1760, [line("With love", italic, 5.4, "923B50", y: 42)])
        case .tiny:
            return frame("FFFDF6", 450, bottom: 2360, [line("PHOTO BOOTH", heavy, 2.7, ink, x: 22)])
        case .negative:
            return frame("211F20", 840, bottom: 1080, top: 370,
                         [line("35 mm     ·     FRAME 01", mono, 3, "EEA446")])
        case .subtitles:
            return frame("08090B", 0, bottom: 1660, top: 1170, [
                line("当光落下，故事开始。", heavy, 4.1, white, y: 36),
                line("Where light falls, a story begins.", italic, 2.6, "E9DAB9", y: 72)])
        case .slate:
            return frame("1C2226", 370, bottom: 1390, top: 640,
                         [line("SCENE   01      /      TAKE   01", mono, 3.4, white)])
        case .burn:
            return frame("25111D", 750, bottom: 1320, [line("AFTERGLOW", italic, 3.5, cream, spacing: 0.22)])
        case .vhs:
            return frame("242338", 510, bottom: 1090, top: 1100, [
                line("PLAY   ▶", mono, 3.2, white, x: 19, on: .top), line(date, mono, 3.2, white, x: 74)])
        case .glass:
            return frame(white, 1230, bottom: 2460, blur: .init(strength: 72, light: 16),
                         [line(camera, heavy, 4.2, ink), line(exposure, mono, 2.3, ink, y: 71)])
        case .prism:
            return frame("314157", 1350, blur: .init(strength: 38, light: -28))
        case .bokeh:
            return frame(black, 1560, blur: .init(strength: 96, light: -52))
        case .echo:
            return frame(white, 1720, blur: .init(strength: 63, light: 45))
        case .mirror:
            return frame("1A2631", 0, bottom: 3260)
        case .wood:
            return frame("F4EBDD", 1360)
        case .bronze:
            return frame("282120", 1230)
        case .mat:
            return frame("F2F0EA", 1460, bottom: 2360, [line("GALLERY   /   01", serif, 2.8, "57564E", y: 62, spacing: 0.14)])
        case .deco:
            return frame("0C3133", 1180)
        case .linen:
            return frame("CFC1AC", 1010)
        case .lavender:
            return frame("F2ECF7", 1180, bottom: 1880, [line("Lavender", italic, 5.5, "574174")])
        case .rose:
            return frame("F6DDE0", 1160, bottom: 1720, [line("La vie en rose", script, 6.4, "982745")])
        case .citrus:
            return frame("FFFADE", 1240, bottom: 1920, [line("SUMMER CLUB", heavy, 4.6, "196648", spacing: 0.09)])
        case .autumn:
            return frame("5B2C23", 1230, bottom: 2040, [line("秋日拾光", serif, 5.1, "F8D5A2", spacing: 0.31)])
        case .daisy:
            return frame("91BDA9", 1070)
        case .coast:
            return frame("E9F2EC", 510, bottom: 2340, [line("SEA BREEZE", serif, 3.4, "165670", y: 27, spacing: 0.24)])
        case .trail:
            return frame("F5EFDE", 630, bottom: 2720, [line("THE GREAT OUTDOORS", heavy, 3.5, "23453E", y: 22, spacing: 0.14)])
        case .plane:
            return frame("F4F3EA", 360, bottom: 2200, [line("BOARDING PASS", heavy, 4.2, "193552", y: 37, x: 44),
                line(date, mono, 2.8, "475976", y: 69, x: 44)])
        case .stamp:
            return frame("F5E2C5", 640, bottom: 2300, [line("Bon voyage", script, 7.2, "624331", x: 40)])
        case .atlas:
            return frame("D6E3DA", 950, bottom: 1610, [line("远方来信", serif, 4.0, "315654", spacing: 0.32)])
        case .news:
            return frame("F5F1E4", 440, bottom: 1100, top: 1790, [
                line("The Daily Light", "Georgia-Bold", 8.6, ink, on: .top),
                line(date, mono, 2.9, ink)])
        case .cover:
            return frame("FAE8E1", 360, bottom: 1210, top: 1960, [
                line("MUSE", "TimesNewRomanPS-BoldMT", 15, "992635", on: .top, spacing: 0.16),
                line("ART   &   LIFE", heavy, 3, ink, x: 26)])
        case .poster:
            return frame(white, 740, bottom: 1770, left: 1560, [
                line("IN FOCUS", heavy, 8, ink, on: .left), line("PHOTO  SERIES    /    01", mono, 3.4, ink)])
        case .wall:
            return frame("EE653F", 1150, bottom: 2210, [line("WANDER", heavy, 9.1, "FFF4CD", spacing: 0.06)])
        case .vinyl:
            return frame("28252E", 530, bottom: 2060, right: 2050, [
                line("Side A", italic, 6, cream, x: 35), line("STEREO", mono, 2.6, cream, x: 75)])
        case .grid:
            return frame("FCF9EE", 1070, bottom: 2070, [line("今日随记", serif, 4.6, "34436B", spacing: 0.18)])
        case .letter:
            return frame("EBE3D0", 740, bottom: 2120, [line("Dear future me,", mono, 3.8, "624331", y: 40)])
        case .heart:
            return frame("FFE4DF", 1060, bottom: 1950, [line("All my love", script, 7.6, "AC354B")])
        case .stars:
            return frame("182446", 1430, bottom: 2250, [line("星夜漫游", serif, 4.5, cream, spacing: 0.29)])
        case .holiday:
            return frame("9E2D32", 990, bottom: 2080, [line("Warm wishes", italic, 5.8, cream)])
        }
    }
}
