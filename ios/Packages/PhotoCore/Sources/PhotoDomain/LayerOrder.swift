import Foundation

public enum LayerMove: Sendable { case up, down, front, back }

extension Frame {
    public mutating func moveLayer(_ id: UUID, _ direction: LayerMove) {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return }
        let target: Int
        switch direction {
        case .front: target = layers.count - 1
        case .back: target = 0
        case .up: target = i + 1
        case .down: target = i - 1
        }
        guard layers.indices.contains(target), target != i else { return }
        let item = layers.remove(at: i)
        layers.insert(item, at: target)
    }
}

public enum LetterStyle: String, Sendable, CaseIterable {
    case title = "标题", date = "日期", exposure = "拍摄参数", signature = "签名"
    public func apply(to mark: inout Mark) {
        guard mark.kind == .text else { return }
        mark.bold = self == .title
        mark.italic = self == .signature
        mark.leading = 0.15
        switch self {
        case .title: mark.font = "HelveticaNeue"; mark.size = 5.2; mark.tracking = 0.08
        case .date: mark.font = "Georgia"; mark.size = 3.6; mark.tracking = 0.15
        case .exposure: mark.font = "Menlo-Regular"; mark.size = 2.6; mark.tracking = 0.02
        case .signature: mark.font = "Georgia"; mark.size = 4.2; mark.tracking = 0.04
        }
    }
}
