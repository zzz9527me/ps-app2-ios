import SwiftUI
import PhotoDomain

enum FramePresets {
    static func choices(for shot: Shot) -> [Design] {
        let info = shot.info
        func design(_ name: String, _ frame: Frame) -> Design {
            Design(name: name, source: nil, frame: frame, ratio: Double(info.width)/Double(info.height))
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
        return [design("拍摄手记", label), design("纯白留边", gallery), design("宽银幕", cinema), design("暖调印相", print)]
    }
}

struct PresetStrip: View {
    let draft: Draft
    @State private var designs: [Design] = []
    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(designs) { design in
                    Button { draft.apply(design) } label: {
                        VStack(spacing: 6) {
                            PresetThumbnail(draft: draft, design: design).frame(width: 102, height: 80)
                            Text(design.name).font(.caption.weight(.medium)).foregroundStyle(.white)
                        }
                    }.accessibilityIdentifier("preset."+design.name)
                }
            }
        }
        .scrollIndicators(.hidden)
        .onAppear { if designs.isEmpty { designs = FramePresets.choices(for: draft.shot) } }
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
