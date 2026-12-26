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
        let ext = info.format == "JPEG" ? "jpg" : info.format == "HEIF" ? "heic" : "png"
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
    var preview: URL { Vault.directory.appendingPathComponent(id.uuidString + ".jpg") }
}
struct Catalog: Codable, Sendable {
    var shots = [Shot]()
    var designs = [Design]()
    var recipes = [Recipe]()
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
    static let directory: URL = {
        let base = testRun ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                           : URL.applicationSupportDirectory
        return base.appendingPathComponent("Library-v1", isDirectory: true)
    }()
    static func open() async throws -> Vault {
        try await Task.detached {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let config = ModelConfiguration(isStoredInMemoryOnly: testRun)
            let container = try ModelContainer(for: LibraryEntry.self, configurations: config)
            return Vault(modelContainer: container)
        }.value
    }
    func catalog() throws -> Catalog {
        var result = Catalog()
        let decoder = JSONDecoder()
        for entry in try modelContext.fetch(FetchDescriptor<LibraryEntry>()) {
            switch entry.key.first {
            case "p": result.shots.append(try decoder.decode(Shot.self, from: entry.content))
            case "d": result.designs.append(try decoder.decode(Design.self, from: entry.content))
            case "r": result.recipes.append(try decoder.decode(Recipe.self, from: entry.content))
            default: break
            }
        }
        result.shots.sort { $0.imported > $1.imported }
        result.designs.sort { $0.updated > $1.updated }
        result.recipes.sort { $0.modified > $1.modified }
        return result
    }
    private func entry(_ key: String) throws -> LibraryEntry? {
        let request = FetchDescriptor<LibraryEntry>(predicate: #Predicate { $0.key == key })
        return try modelContext.fetch(request).first
    }
    private func store(_ key: String, _ value: (some Encodable)?) throws {
        let found = try entry(key)
        if let value {
            let bytes = try JSONEncoder().encode(value)
            if let found { found.content = bytes }
            else { modelContext.insert(LibraryEntry(key: key, content: bytes)) }
        } else if let found { modelContext.delete(found) }
        do { try modelContext.save() } catch { modelContext.rollback(); throw error }
    }
    func save(_ shot: Shot) throws { try store("p"+shot.id, shot) }
    func save(_ recipe: Recipe, remove: Bool = false) throws {
        guard recipe.valid || remove else { throw StudioError("请检查名称、参数和备注长度。") }
        try store("r"+recipe.id.uuidString, remove ? nil : recipe)
    }
    func save(_ design: Design, image: CGImage?) throws {
        let temp = Self.directory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: temp) }
        if let image { try Studio.write(image, to: temp, jpegQuality: 85, metadataFrom: nil) }
        try store("d"+design.id.uuidString, design)
        if image != nil {
            if FileManager.default.fileExists(atPath: design.preview.path) {
                _ = try FileManager.default.replaceItemAt(design.preview, withItemAt: temp)
            } else { try FileManager.default.moveItem(at: temp, to: design.preview) }
        }
    }
    func delete(_ design: Design) throws {
        try store("d"+design.id.uuidString, Optional<Design>.none)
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
    func ingest(_ url: URL, name: String?) throws -> (Shot, Bool) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let temp = Self.directory.appendingPathComponent(UUID().uuidString + ".part")
        defer { try? fm.removeItem(at: temp) }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if let free = try Self.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, Int64(size) + 8_000_000 > free {
            throw StudioError("可用空间不足，请清理存储空间后重试。")
        }
        try Task.checkCancellation()
        try fm.copyItem(at: url, to: temp)
        let info = try Studio.info(temp)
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
