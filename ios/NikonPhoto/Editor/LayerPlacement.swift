import SwiftUI
import PhotoDomain

/// These controls move an entire layer within the selected band, independently of paragraph alignment.
struct LayerPlacement: View {
    let draft: Draft
    let mark: Mark

    private var shortcuts: [BandPosition] {
        mark.side == .top || mark.side == .bottom ? [.left, .center, .right] : [.top, .center, .bottom]
    }
    private func align(_ position: BandPosition) {
        draft.modify { $0.bandPosition = position }
    }

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Section("所在边框") {
                    ForEach(EdgeSide.allCases, id: \.self) { side in
                        Button {
                            draft.modify { $0.side = side }
                            draft.side = side
                        } label: {
                            if side == mark.side { Label(side.name + "边", systemImage: "checkmark") }
                            else { Text(side.name + "边") }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(mark.side.name + "边")
                    Image(systemName: "chevron.down").font(.caption2)
                }.frame(minWidth: 52, minHeight: 42)
            }.accessibilityIdentifier("layer.side")
            HStack(spacing: 3) {
                ForEach(shortcuts, id: \.self) { position in
                    let active = mark.bandPosition == position
                    Button { align(position) } label: {
                        Text(position.title).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(active ? Color.black : Color.white)
                            .background(active ? Color.gold : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("align." + position.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }.padding(3).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            Menu {
                Section("相对" + mark.side.name + "边的位置") {
                    ForEach(BandPosition.allCases, id: \.self) { position in
                        Button { align(position) } label: {
                            if mark.bandPosition == position { Label(position.title, systemImage: "checkmark") }
                            else { Text(position.title) }
                        }
                    }
                }
                Button("自由定位", systemImage: "arrow.up.and.down.and.arrow.left.and.right") {
                    draft.modify { $0 = draft.freePosition($0) }
                }.disabled(mark.bandPosition == nil)
            } label: {
                Image(systemName: "square.grid.3x3").font(.title3).frame(width: 40, height: 42)
                    .foregroundStyle(mark.bandPosition == nil ? Color.secondary : Color.gold)
            }
            .accessibilityLabel("边框内对齐")
            .accessibilityValue(mark.bandPosition?.title ?? "自由定位")
            .accessibilityIdentifier("align.more")
        }.font(.subheadline.weight(.medium))
    }
}
