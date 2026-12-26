import SwiftUI
import PhotoDomain

enum FramePresets {
    static let groups = ["光影", "胶片", "画册", "经典"]

    static func choices(for shot: Shot) -> [Design] {
        let info = shot.info
        func design(_ name: String, _ frame: Frame, _ group: String = "经典") -> Design {
            Design(name: name, source: nil, frame: frame, ratio: Double(info.width)/Double(info.height), category: group)
        }
        var gallery = Frame()
        var cinema = Frame()
        for edge in EdgeSide.allCases {
            gallery.setThickness(650, on: edge)
            gallery[edge].hex = "FFFFFF"
            cinema.setThickness(edge == .top || edge == .bottom ? 820 : 0, on: edge)
            cinema[edge].hex = "16171A"
        }
        var label = Frame()
        for edge in EdgeSide.allCases { label.setThickness(edge == .bottom ? 1600 : 400, on: edge) }
        var title = Mark(kind: .text, body: info.camera.isEmpty ? "M E M O R I E S" : String(info.camera.prefix(24)))
        title.size = 3.7
        title.bold = true
        title.y = 33
        title.width = 94
        var caption = Mark(kind: .text, body: info.exposure.isEmpty ? info.dimensions + "   /   " + info.format : info.exposure)
        caption.size = 2.5
        caption.width = 96
        caption.hex = "5A5754"
        caption.y = 70
        caption.tracking = 0.035
        label.layers = [title,caption]
        var print = Frame()
        for edge in EdgeSide.allCases {
            print[edge].hex = "E7DECF"
            print.setThickness(edge == .bottom ? 1500 : 500, on: edge)
        }
        var stamp = Mark(kind: .text, body: info.date.isEmpty ? "PHOTO  JOURNAL" : String(info.date.prefix(10)).replacingOccurrences(of: ":", with: "  /  "))
        stamp.font = "Georgia"
        stamp.tracking = 0.15
        stamp.hex = "483F36"
        print.layers = [stamp]
        func paper(_ hex: String, inset: Int, bottom: Int? = nil, trim: FrameTrim? = nil,
                   blur: PhotoBackdrop? = nil, marks: [Mark] = []) -> Frame {
            var frame = Frame()
            for edge in EdgeSide.allCases {
                frame[edge].hex = hex
                frame.setThickness(edge == .bottom ? (bottom ?? inset) : inset, on: edge)
            }
            frame.linked = bottom == nil
            frame.backdrop = blur
            frame.trim = trim
            frame.layers = marks
            return frame
        }
        func line(_ text: String, _ font: String, _ size: Double, _ hex: String,
                  y: Double = 50, tracking: Double = 0) -> Mark {
            var item = Mark(kind: .text, body: text)
            item.font = font
            item.size = size
            item.hex = hex
            item.y = y
            item.width = 94
            item.tracking = tracking
            return item
        }
        let date = info.date.isEmpty ? "PHOTO DIARY" : String(info.date.prefix(10)).replacingOccurrences(of: ":", with: ".")
        let instant = paper("FFFCF5", inset: 540, bottom: 2180, trim: .stripe,
                            marks: [line("a good day", "SnellRoundhand-Bold", 6.2, "4D443F", y: 62)])
        let dusk = paper("21232A", inset: 1550, trim: .lift, blur: PhotoBackdrop(strength: 56, light: -23))
        let milk = paper("FFF9EF", inset: 1100, bottom: 2150, trim: .outline,
                         blur: PhotoBackdrop(strength: 82, light: 67),
                         marks: [line("S O F T   L I G H T", "Georgia", 3.6, "322D2A", y: 56)])
        var film = paper("1B1919", inset: 820, trim: .film)
        film.linked = false
        for edge in [EdgeSide.left, .right] { film.setThickness(290, on: edge) }
        let mail = paper("F8F0DC", inset: 680, bottom: 1730, trim: .post,
                         marks: [line("POSTCARD   /   " + date, "Menlo-Regular", 2.8, "76564B", y: 43, tracking: 0.1)])
        var heart = Mark(kind: .icon, body: "♥︎")
        heart.size = 5.4
        heart.hex = "AB465D"
        let rose = paper("F8DEE0", inset: 450, bottom: 1370, marks: [heart])
        let gilded = paper("1B1B1D", inset: 850, bottom: 1700, trim: .gold,
                           marks: [line("COLLECTION", "Georgia", 3.3, "E2C598", tracking: 0.32)])
        let blue = paper("567184", inset: 1000, trim: .finder)
        let forest = paper("233E37", inset: 380, bottom: 2150, marks: [
            line("In the woods", "Georgia-Italic", 5.2, "F7EEDA", y: 36),
            line(date, "Menlo-Regular", 2.4, "B4CBAC", y: 72, tracking: 0.16)
        ])
        var spine = line("P H O T O    /    A R C H I V E", "HelveticaNeue-Bold", 2.8, "613925")
        spine.side = .right
        spine.rotation = 90
        var folio = paper("F5E6D1", inset: 480, marks: [spine])
        folio.linked = false
        folio.setThickness(1540, on: .right)
        folio[.left].hex = "B95937"
        return [
            design("拍摄手记", label), design("纯白留边", gallery), design("宽银幕", cinema), design("暖调印相", print),
            design("暮色柔焦", dusk, "光影"), design("奶油柔光", milk, "光影"), design("晴日拍立得", instant, "光影"),
            design("电影胶片", film, "胶片"), design("旅行信笺", mail, "胶片"), design("樱粉留影", rose, "胶片"),
            design("黑金典藏", gilded, "画册"), design("雾蓝取景", blue, "画册"),
            design("森林日记", forest, "画册"), design("侧栏画册", folio, "画册")
        ]
    }
}

struct PresetStrip: View {
    let draft: Draft
    @State private var designs: [Design] = []
    @State private var group = FramePresets.groups[0]
    var body: some View {
        VStack(spacing: 10) {
            Picker("内置模板", selection: $group) {
                ForEach(FramePresets.groups, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            HStack(alignment: .top, spacing: 8) {
                ForEach(designs.filter { $0.category == group }) { design in
                    Button { draft.apply(design) } label: {
                        VStack(spacing: 6) {
                            PresetThumbnail(draft: draft, design: design).frame(maxWidth: .infinity).frame(height: 72)
                            Text(design.name).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.78).foregroundStyle(.white)
                        }
                    }.accessibilityIdentifier("preset."+design.name)
                }
            }
        }
        .onAppear {
            guard designs.isEmpty else { return }
            designs = FramePresets.choices(for: draft.shot)
            for i in designs.indices { designs[i].frame.rawExposure = draft.frame.rawExposure }
        }
    }
}
private struct PresetThumbnail: View {
    let draft: Draft
    let design: Design
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color.night)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit().padding(5) }
            else { ProgressView() }
        }
        .task {
            do { image = try await draft.painter.draw(design.frame, maxPixels: 330).image }
            catch { if !Task.isCancelled { draft.error = error.localizedDescription } }
        }
    }
}
