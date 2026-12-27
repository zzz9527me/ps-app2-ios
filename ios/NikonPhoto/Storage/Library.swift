import Foundation
import SwiftData
import CryptoKit
import PhotoDomain
import ImageCore
import CoreGraphics

struct Shot: Identifiable, Sendable, Codable, Equatable {
    let id: String
    let name: String
    let info: ImageInfo
    let bytes: Int
    var imported = Date()
    var favorite = false
    var albumCopy = false
    var original: URL {
        let ext = info.format == "NEF" ? "nef" : info.format == "JPEG" ? "jpg" : info.format == "HEIF" ? "heic" : "png"
        return Vault.directory.appendingPathComponent(id).appendingPathExtension(ext)
    }
    var thumb: URL { Vault.directory.appendingPathComponent(id + "-thumb.jpg") }
}
struct Design: Identifiable, Sendable, Codable, Equatable {
    var id = UUID()
    var name: String
    var source: String?
    var frame: Frame
    var ratio: Double
    var updated = Date()
    var category: String?
    var starred: Bool?
    var lastUsed: Date?
    func duplicate() -> Design {
        var copy = self
        copy.id = UUID()
        copy.name = String(name.prefix(75)) + " 副本"
        copy.updated = Date()
        copy.lastUsed = nil
        copy.starred = false
        return copy
    }
    var preview: URL { Vault.directory.appendingPathComponent(id.uuidString + ".jpg") }
}
struct Recovery: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let source: String
    let name: String
    var frame: Frame
    var revision: Int
    var updated = Date()
}

struct Catalog: Codable, Sendable {
    var shots = [Shot]()
    var designs = [Design]()
    var recipes = [Recipe]()
    var controls = [SavedControl]()
    var recoveries = [Recovery]()
    var batches = [BatchPlan]()
    var imports = [ImportReceipt]()
}

@Model final class LibraryEntry {
    @Attribute(.unique) var key: String
    var content: Data
    init(key: String, content: Data) { self.key = key; self.content = content }
}

@ModelActor actor Vault {
    #if DEBUG
    private static let testRun = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #else
    private static let testRun = false
    #endif
    #if DEBUG && targetEnvironment(simulator)
    private static let uiRun = ProcessInfo.processInfo.environment["NIKON_UI_LIBRARY"].flatMap(UUID.init(uuidString:))
    #endif
    static let directory: URL = {
        #if DEBUG && targetEnvironment(simulator)
        // One library per UI test, shared only across launches within that test.
        if let uiRun { return FileManager.default.temporaryDirectory.appendingPathComponent(uiRun.uuidString) }
        #endif
        let base = testRun ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                           : URL.applicationSupportDirectory
        return base.appendingPathComponent("Library-v1", isDirectory: true)
    }()
    static func open() async throws -> Vault {
        try await Task.detached {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var config = ModelConfiguration(isStoredInMemoryOnly: testRun)
            #if DEBUG && targetEnvironment(simulator)
            if uiRun != nil { config = ModelConfiguration(url: directory.appendingPathComponent("UITest.store")) }
            #endif
            let container = try ModelContainer(for: LibraryEntry.self, configurations: config)
            return Vault(modelContainer: container)
        }.value
    }
    func catalog() throws -> Catalog {
        var result = Catalog()
        let decoder = JSONDecoder()
        for entry in try modelContext.fetch(FetchDescriptor<LibraryEntry>()) {
            switch entry.key.first {
            case "a": result.recoveries.append(try decoder.decode(Recovery.self, from: entry.content))
            case "i": result.imports.append(try decoder.decode(ImportReceipt.self, from: entry.content))
            case "b": result.batches.append(try decoder.decode(BatchPlan.self, from: entry.content))
            case "p": result.shots.append(try decoder.decode(Shot.self, from: entry.content))
            case "d": result.designs.append(try decoder.decode(Design.self, from: entry.content))
            case "n":
                if let file = try? decoder.decode(SavedControl.self, from: entry.content),
                   (try? file.validate()) != nil { result.controls.append(file) }
            case "r": result.recipes.append(try decoder.decode(Recipe.self, from: entry.content))
            default: break
            }
        }
        result.recoveries.sort { $0.updated > $1.updated }
        result.imports.sort { $0.date > $1.date }
        result.batches.sort { $0.updated > $1.updated }
        result.shots.sort { $0.imported > $1.imported }
        result.designs.sort { $0.updated > $1.updated }
        result.controls.sort { $0.saved > $1.saved }
        result.recipes.sort { $0.modified > $1.modified }
        return result
    }
    func entry(_ key: String) throws -> LibraryEntry? {
        let request = FetchDescriptor<LibraryEntry>(predicate: #Predicate { $0.key == key })
        return try modelContext.fetch(request).first
    }
    private func stage(_ key: String, _ value: (some Encodable)?) throws {
        let found = try entry(key)
        if let value {
            let bytes = try JSONEncoder().encode(value)
            if let found { found.content = bytes }
            else { modelContext.insert(LibraryEntry(key: key, content: bytes)) }
        } else if let found { modelContext.delete(found) }
    }
    func store(_ key: String, _ value: (some Encodable)?) throws {
        do { try stage(key, value); try modelContext.save() } catch { modelContext.rollback(); throw error }
    }
    func save(_ shot: Shot) throws { try store("p"+shot.id, shot) }
    func save(_ recipe: Recipe, remove: Bool = false) throws {
        guard recipe.valid || remove else { throw StudioError("请检查名称、参数和备注长度。") }
        try store("r"+recipe.id.uuidString, remove ? nil : recipe)
    }
    func autosave(_ recovery: Recovery) throws {
        try Task.checkCancellation()
        let key = "a"+recovery.id.uuidString
        if let previous = try entry(key) {
            let old = try JSONDecoder().decode(Recovery.self, from: previous.content)
            guard old.source == recovery.source && old.revision < recovery.revision else {
                throw StudioError("已有更新的草稿，请重新打开。")
            }
        }
        try store(key, recovery)
    }
    func discard(_ id: UUID) throws {
        try Task.checkCancellation()
        try store("a"+id.uuidString, Optional<Recovery>.none)
    }
    func record(_ receipt: ImportReceipt, remove: Bool = false) throws {
        try store("i"+receipt.id.uuidString, remove ? nil : receipt)
    }
    func storeBatch(_ plan: BatchPlan, remove: Bool = false) throws {
        try store("b"+plan.id.uuidString, remove ? nil : plan)
    }
    func save(_ design: Design, image: CGImage?, clearing: UUID? = nil, using: UUID? = nil,
              batch: BatchPlan? = nil) throws {
        let fm = FileManager.default
        let temp = Self.directory.appendingPathComponent(UUID().uuidString + ".jpg")
        let backup = Self.directory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? fm.removeItem(at: temp); try? fm.removeItem(at: backup) }
        if let image { try Studio.write(image, to: temp, jpegQuality: 85, metadataFrom: nil) }
        var installed = false
        do {
            if let batch {
                // A recovered batch must never write again to a successful project.
                guard try entry("d"+design.id.uuidString) == nil else { return }
                try stage("b"+batch.id.uuidString, batch)
            }
            if let clearing { try stage("a"+clearing.uuidString, Optional<Recovery>.none) }
            if let using, let record = try entry("d"+using.uuidString) {
                var template = try JSONDecoder().decode(Design.self, from: record.content)
                if template.source == nil {
                    template.lastUsed = Date()
                    try stage(record.key, template)
                }
            }
            var stored = design
            if stored.source == nil { stored.frame = design.frame.templateSnapshot }
            try stage("d"+design.id.uuidString, stored)
            if image != nil {
                if fm.fileExists(atPath: design.preview.path) {
                    try fm.copyItem(at: design.preview, to: backup)
                    _ = try fm.replaceItemAt(design.preview, withItemAt: temp)
                } else { try fm.moveItem(at: temp, to: design.preview) }
                installed = true
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            if installed { try? fm.removeItem(at: design.preview) }
            if fm.fileExists(atPath: backup.path) { try? fm.moveItem(at: backup, to: design.preview) }
            throw error
        }
    }
    func duplicate(_ item: Design) throws {
        let image = try? Studio.decode(item.preview, limit: 480)
        try save(item.duplicate(), image: image)
    }
    func delete(_ design: Design) throws {
        do {
            try stage("a"+design.id.uuidString, Optional<Recovery>.none)
            try stage("d"+design.id.uuidString, Optional<Design>.none)
            try modelContext.save()
        } catch { modelContext.rollback(); throw error }
        try? FileManager.default.removeItem(at: design.preview)
    }
    func delete(_ shot: Shot) throws {
        let fm = FileManager.default
        let trash = Self.directory.appendingPathComponent(UUID().uuidString)
        let exists = fm.fileExists(atPath: shot.original.path)
        if exists { try fm.moveItem(at: shot.original, to: trash) }
        do { try store("p"+shot.id, Optional<Shot>.none) }
        catch {
            if exists { try fm.moveItem(at: trash, to: shot.original) }
            throw error
        }
        try? fm.removeItem(at: trash)
        try? fm.removeItem(at: shot.thumb)
    }
    #if CAMERA_TRIAL || DEBUG
    static let trial = true
    #else
    static let trial = false
    #endif
    func ingest(_ url: URL, name: String?, expectedFormat: String? = nil, allowRaw: Bool = false) throws -> (Shot, Bool) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let rawName = (name ?? url.lastPathComponent).lowercased().hasSuffix(".nef")
        let temp = Self.directory.appendingPathComponent(UUID().uuidString + (rawName ? ".nef" : ".part"))
        defer { try? fm.removeItem(at: temp) }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if let free = try Self.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, Int64(size) + 8_000_000 > free {
            throw StudioError("可用空间不足，请清理存储空间后重试。")
        }
        try Task.checkCancellation()
        try fm.copyItem(at: url, to: temp)
        let info = try Studio.info(temp, allowRaw: allowRaw && Self.trial)
        if let expectedFormat, expectedFormat != info.format { throw StudioError("原片实际格式与机身目录不符。") }
        if rawName, info.format != "NEF" {
            throw StudioError("文件不是真实的 NEF 原片。")
        }
        let handle = try FileHandle(forReadingFrom: temp)
        defer { try? handle.close() }
        var hash = SHA256(), bytes = 0
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
            bytes += data.count
        }
        guard bytes > 0, size == 0 || size == bytes else { throw StudioError("文件不完整，请重新连接来源。") }
        let id = hash.finalize().map { String(format: "%02x", $0) }.joined()
        var shot = Shot(id: id, name: name ?? url.lastPathComponent, info: info, bytes: bytes)
        if let existing = try entry("p"+id) {
            shot = try JSONDecoder().decode(Shot.self, from: existing.content)
            if fm.fileExists(atPath: shot.original.path) && fm.fileExists(atPath: shot.thumb.path) {
                return (shot, true)
            }
        }
        let thumbnail = try Studio.decode(temp, limit: 720)
        try Task.checkCancellation()
        if !fm.fileExists(atPath: shot.thumb.path) {
            try Studio.write(thumbnail, to: shot.thumb, jpegQuality: 88, metadataFrom: nil)
        }
        let newFile = !fm.fileExists(atPath: shot.original.path)
        if newFile { try fm.moveItem(at: temp, to: shot.original) }
        do { try save(shot) }
        catch {
            if newFile { try? fm.removeItem(at: shot.original) }
            throw error
        }
        return (shot, false)
    }
    func readNote(_ url: URL) throws -> Recipe {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try Recipe.read(handle.read(upToCount: 131073) ?? Data())
    }
    func shareNote(_ note: Recipe) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Recipe-\(UUID()).json")
        try note.exchange().write(to: url, options: .withoutOverwriting)
        return url
    }
}
