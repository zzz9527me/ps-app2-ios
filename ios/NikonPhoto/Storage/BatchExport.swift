import Foundation
import Observation
import PhotoDomain
import ImageCore

struct ExportProject: Identifiable, Sendable {
    let project: Design
    let shot: Shot
    var id: UUID { project.id }
    var layout: PhotoDomain.Layout { project.frame.layout(shot.info.width, shot.info.height) }

    func options(_ base: OutputOptions, percent: Int) -> OutputOptions {
        var result = base
        result.width = max(1, Int(layout.canvas.width) * percent / 100)
        return result
    }

    // A batch record can outlive a project or its original. Always use the current saved design.
    static func available(in catalog: Catalog, batch: BatchPlan?) -> (projects: [Self], missing: Int) {
        let shots = Dictionary(uniqueKeysWithValues: catalog.shots.map { ($0.id, $0) })
        let saved = catalog.designs.filter { $0.source != nil }
        let records: [Design]
        var missing = 0
        if let batch {
            let byID = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
            let created = batch.rows.filter { $0.state == .created }
            records = created.compactMap { row in
                guard let project = byID[row.id], project.source == row.shot.id else { return nil }
                return project
            }
            missing = created.count - records.count
        } else {
            records = saved
        }
        let projects = records.compactMap { project -> Self? in
            guard let id = project.source, let shot = shots[id] else { return nil }
            return Self(project: project, shot: shot)
        }
        return (projects, missing + records.count - projects.count)
    }
}

enum ExportDestination: Sendable {
    case album
    case folder(URL)
}

/// A single writer owns each temporary file until Photos or the chosen provider has accepted it.
actor BatchWriter {
    func write(_ item: ExportProject, options: OutputOptions, to destination: ExportDestination) async throws -> String {
        try Task.checkCancellation()
        let url = try await Painter(item.shot).export(item.project.frame, options: options)
        defer { try? FileManager.default.removeItem(at: url) }
        try Task.checkCancellation()
        switch destination {
        case .album:
            try await Album.addAuthorized(url)
            return "已存入系统相册"
        case .folder(let folder):
            return try copy(url, name: item.project.name, into: folder)
        }
    }

    private func copy(_ url: URL, name: String, into folder: URL) throws -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let stem = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let base = String((stem.isEmpty ? "Photo" : stem).unicodeScalars.prefix(48)) + "-相框"
        let fm = FileManager.default
        var coordinationError: NSError?
        var result: Result<String, Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: .forMerging, error: &coordinationError) { directory in
            result = Result {
                var index = 1
                while true {
                    try Task.checkCancellation()
                    let suffix = index == 1 ? "" : "-\(index)"
                    let target = directory.appendingPathComponent(base + suffix + "." + url.pathExtension)
                    if !fm.fileExists(atPath: target.path) {
                        // copyItem itself also refuses an existing file if another writer wins the race.
                        try fm.copyItem(at: url, to: target)
                        return target.lastPathComponent
                    }
                    index += 1
                }
            }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw StudioError("无法写入所选文件夹，请重新选择。")
    }
}

@MainActor @Observable final class BatchExport {
    let items: [ExportProject]
    let unavailable: Int
    var selected: Set<UUID>
    var options = OutputOptions(width: 1)
    var percent = 100
    var toFiles = false
    private(set) var saved = [UUID: String]()
    private(set) var failures = [UUID: String]()
    private(set) var current: ExportProject?
    private(set) var running = false
    private(set) var stopped = false
    private(set) var completed = 0
    private(set) var total = 0
    var error: String?

    init(catalog: Catalog, batch: BatchPlan? = nil) {
        let result = ExportProject.available(in: catalog, batch: batch)
        items = result.projects
        unavailable = result.missing
        selected = batch == nil ? [] : Set(result.projects.map(\.id))
    }

    var pending: [ExportProject] { items.filter { selected.contains($0.id) && saved[$0.id] == nil } }
    var available: Set<UUID> { Set(items.lazy.map(\.id).filter { self.saved[$0] == nil }) }
    var oversized: Int { pending.filter { !$0.options(options, percent: percent).fits($0.layout) }.count }

    func toggleAll() {
        selected = selected == available ? [] : available
    }

    func run(to destination: ExportDestination) async {
        let queue = pending
        guard !running, !queue.isEmpty, oversized == 0 else { return }
        guard !Task.isCancelled else { stopped = true; return }
        let base = options, scale = percent
        running = true
        stopped = false
        error = nil
        total = queue.count
        completed = 0
        defer { running = false; current = nil }
        var scoped: URL?
        defer { scoped?.stopAccessingSecurityScopedResource() }
        switch destination {
        case .album:
            do { try await Album.requestAccess() }
            catch { self.error = error.localizedDescription; return }
        case .folder(let folder):
            if folder.startAccessingSecurityScopedResource() { scoped = folder }
        }
        let writer = BatchWriter()
        for item in queue {
            if Task.isCancelled { stopped = true; break }
            current = item
            failures[item.id] = nil
            do {
                let settings = item.options(base, percent: scale)
                let result = try await writer.write(item, options: settings, to: destination)
                // A completed save counts even when Stop was tapped while Photos was committing it.
                saved[item.id] = result
                selected.remove(item.id)
            } catch {
                if Task.isCancelled { stopped = true; break }
                failures[item.id] = error.localizedDescription
            }
            completed += 1
        }
    }
}
