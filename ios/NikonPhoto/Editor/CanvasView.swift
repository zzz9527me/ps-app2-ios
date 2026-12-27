import SwiftUI
import PhotoDomain
import ImageCore

struct Checkerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let unit = 10.0
            var squares = Path()
            for i in 0...Int(size.width/unit) {
                for j in stride(from: i%2, through: Int(size.height/unit), by: 2) {
                    squares.addRect(CGRect(x: CGFloat(i)*unit, y: CGFloat(j)*unit, width: unit, height: unit))
                }
            }
            ctx.fill(squares, with: .color(.white.opacity(0.11)))
        }.background(Color.panel)
    }
}

struct CanvasView: View {
    let draft: Draft
    @State private var zoom = 1.0
    @GestureState private var magnification = 1.0
    @State private var offset = CGSize.zero
    @State private var lastOffset = CGSize.zero
    @State private var moving: Mark?
    var body: some View {
        GeometryReader { geo in
            // Resize the canvas and its selection handles with the bitmap, never ahead of it.
            let displayed = draft.rendered ?? draft.frame
            let layout = displayed.layout(draft.shot.info.width, draft.shot.info.height)
            let fit = min(max(1,geo.size.width-30)/layout.canvas.width, max(1,geo.size.height-36)/layout.canvas.height)
            let scale = fit * min(5, max(1,zoom*magnification))
            let size = CGSize(width: layout.canvas.width*scale, height: layout.canvas.height*scale)
            let origin = CGPoint(x: (geo.size.width-size.width)/2+offset.width,
                                 y: (geo.size.height-size.height)/2+offset.height)
            ZStack {
                Color.night
                if let output = draft.preview {
                    ZStack(alignment: .topLeading) {
                        Checkerboard()
                        Image(decorative: output.image, scale: 1).resizable()
                        ForEach(displayed.layers) { layer in
                            if let rect = output.rectangles[layer.id], layer.id == draft.selected || output.conflicts[layer.id] != nil {
                                let warning = output.conflicts[layer.id] != nil
                                Rectangle().fill(Color.red.opacity(warning ? 0.19 : 0))
                                    .overlay(Rectangle().stroke(warning ? Color.red : Color.gold, lineWidth: 1.6))
                                    .frame(width: rect.width*scale+5, height: rect.height*scale+5)
                                    .position(x: rect.midX*scale, y: rect.midY*scale)
                            }
                        }
                    }.frame(width: size.width, height: size.height)
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                        .position(x: origin.x + size.width/2, y: origin.y + size.height/2)
                } else { ProgressView() }
            }
            .contentShape(Rectangle())
            .gesture(drag(origin, scale, size, geo.size))
            .simultaneousGesture(MagnifyGesture()
                .updating($magnification) { v, state, _ in state = v.magnification }
                .onEnded { v in
                    zoom = min(5,max(1,zoom*v.magnification))
                    offset = .zero; lastOffset = .zero
                })
            .onTapGesture(count: 2) {
                zoom = zoom > 1 ? 1 : 2
                offset = .zero; lastOffset = .zero
            }
            .onTapGesture { location in
                draft.select(hit(location, origin, scale)?.id)
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if zoom > 1 {
                    Button("适屏") { zoom = 1; offset = .zero; lastOffset = .zero }
                        .font(.caption.bold()).padding(10).background(.black.opacity(0.7), in: Capsule()).padding(6)
                }
            }
        }
    }
    private func hit(_ p: CGPoint, _ origin: CGPoint, _ scale: CGFloat) -> Mark? {
        let location = CGPoint(x: (p.x-origin.x)/scale, y: (p.y-origin.y)/scale)
        return draft.frame.layers.reversed().first { layer in
            guard let rect = draft.preview?.rectangles[layer.id] else { return false }
            return rect.insetBy(dx: -max(5/scale, (36/scale-rect.width)/2),
                                dy: -max(5/scale, (36/scale-rect.height)/2)).contains(location)
        }
    }
    private func drag(_ origin: CGPoint, _ scale: CGFloat, _ image: CGSize, _ viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4).onChanged { value in
            if moving == nil && !draft.editing {
                moving = hit(value.startLocation, origin, scale).map { draft.freePosition($0) }
                if let moving { draft.select(moving.id) }
                draft.editingChanged(true)
            }
            if let moving {
                let rect = draft.layout.band(moving.side)
                guard !rect.isEmpty else { return }
                draft.modify {
                    $0.bandPosition = nil
                    $0.x = min(100,max(0, moving.x + value.translation.width/scale/rect.width*100))
                    $0.y = min(100,max(0, moving.y + value.translation.height/scale/rect.height*100))
                }
            } else if zoom > 1 {
                let dx = max(0,(image.width-viewport.width)/2 + 18)
                let dy = max(0,(image.height-viewport.height)/2 + 18)
                offset.width = min(dx, max(-dx, lastOffset.width + value.translation.width))
                offset.height = min(dy, max(-dy, lastOffset.height + value.translation.height))
            }
        }.onEnded { _ in
            lastOffset = offset
            moving = nil
            draft.editingChanged(false)
        }
    }
}
