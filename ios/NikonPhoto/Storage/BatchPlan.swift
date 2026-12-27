import Foundation
import ImageCore
import PhotoDomain
import CoreGraphics

struct BatchTarget: Identifiable, Sendable, Codable {
    enum State: String, Codable, Sendable {
        case waiting = "准备中", ready = "可创建", created = "已创建", conflict = "待调整", skipped = "已跳过", failed = "失败"
    }
    var id = UUID()
    let shot: Shot
    var frame: Frame
    var state = State.waiting
    var detail = ""
    var manual = false

    func preview() async throws -> (BatchTarget, CGImage) {
        var row = self
        let painter = Painter(shot)
        if !manual {
            let resolved = frame.applyingPhotoInfo(shot.info, fileName: shot.name)
            row.frame = try await painter.fit(resolved)
        }
        let preview = try await painter.draw(row.frame, background: "262628", maxPixels: 480)
        let conflict = row.frame.layers.compactMap { preview.conflicts[$0.id] }.first
        row.detail = conflict ?? row.frame.missingInfoMessage ?? ""
        row.state = conflict == nil ? .ready : .conflict
        return (row, preview.image)
    }
}

struct BatchPlan: Identifiable, Codable, Sendable {
    var id = UUID()
    var name = ""
    var templateID: UUID?
    var rows = [BatchTarget]()
    var updated = Date()
    var confirmed = false

    func count(_ state: BatchTarget.State) -> Int { rows.filter { $0.state == state }.count }
    var outstanding: Int { rows.count - count(.created) - count(.skipped) }
}

extension Vault {
    /// The recorded project ID also serves as the batch target's idempotency key.
    func create(_ plan: BatchPlan, index: Int, image: CGImage) throws -> BatchPlan {
        guard plan.confirmed, plan.rows.indices.contains(index), plan.rows[index].state == .ready else { return plan }
        let row = plan.rows[index]
        let shot = row.shot
        guard FileManager.default.fileExists(atPath: shot.original.path) else {
            throw StudioError("请重新导入同一份照片后重试。")
        }
        let layout = row.frame.layout(shot.info.width, shot.info.height)
        guard Studio.issues(row.frame, layout: layout).isEmpty else { throw StudioError("需要手动调整布局。") }
        let title = (shot.name as NSString).deletingPathExtension
        let design = Design(id: row.id, name: String("\(plan.name) · \(title)".prefix(80)),
                            source: shot.id, frame: row.frame, ratio: Double(shot.info.width)/Double(shot.info.height))
        var next = plan
        next.rows[index].state = .created
        next.updated = Date()
        try save(design, image: image, using: plan.templateID, batch: next)
        return next
    }
}
