#if canImport(CoreImage)
import Foundation
import PhotoDomain

extension Studio {
    /// Work in source pixels, keeping normalized anchors, type, aspect and ordering intact.
    /// Never reuse permission to overlap a different photograph.
    public static func fitted(_ input: Frame, width: Int, height: Int) throws -> Frame {
        var result = input
        for i in result.layers.indices { result.layers[i].approved = false }
        // A little extra room on unusually thin bands preserves legibility before scaling down.
        for edge in EdgeSide.allCases where result[edge].enabled && result[edge].thickness > 0 {
            let largest = result.layers.filter { $0.side == edge && !$0.isMissingPhotoInfo }.map(\.size).max() ?? 0
            let target = min(700, Int((largest * 13).rounded(.up)) * 10)
            if target > result[edge].thickness, !result.linked {
                result.setThickness(target, on: edge)
            }
        }
        let layout = result.layout(width, height)
        for i in result.layers.indices {
            try Task.checkCancellation()
            let item = result.layers[i]
            let band = layout.band(item.side)
            guard !band.isEmpty, !item.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !band.contains(bounds(item, layout: layout)) else { continue }
            // Typesetting may reflow at each size. Keep the original if a readable fit is impossible.
            var candidate = item
            let floorSize = min(item.size, item.kind == .text ? 1.6 : 1.2)
            while candidate.size > floorSize {
                try Task.checkCancellation()
                candidate.size = max(floorSize, (candidate.size * 9).rounded(.down) / 10)
                if band.contains(bounds(candidate, layout: layout)) {
                    result.layers[i] = candidate
                    break
                }
            }
        }
        return result
    }
}
#endif
