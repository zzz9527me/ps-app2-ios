import Foundation
import CryptoKit
import PhotoDomain
import ImageCore

struct SavedControl: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title, origin: String
    let saved: Date
    let bytes: Data
    var exported: String?
    var checked: Date?

    init(_ control: ControlFile, origin: String) {
        id = Self.digest(control.bytes)
        title = control.name
        bytes = control.bytes
        saved = Date()
        self.origin = origin
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    func validate() throws {
        guard try ControlFile(data: bytes).name == title, Self.digest(bytes) == id else {
            throw StudioError("本地优化校准文件已损坏，请重新获取。")
        }
    }
}

private final class DirectFileOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum ControlDownload {
    static func get(_ url: URL, configuration: URLSessionConfiguration = .ephemeral) async throws -> SavedControl {
        guard let url = ControlFile.downloadURL(url.absoluteString), let host = url.host else {
            throw StudioError("请选择来自尼康网站的 HTTPS 文件直链。")
        }
        let config = configuration
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 45
        let session = URLSession(configuration: config, delegate: DirectFileOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.mimeType != "text/html", http.expectedContentLength <= Int64(ControlFile.limit) else {
            throw StudioError("未能取得原文件。若需登录或跳转，请在尼康官方页面完成操作。")
        }
        var data = Data()
        for try await byte in stream {
            guard data.count < ControlFile.limit else { throw StudioError("文件过大，已停止。") }
            data.append(byte)
            if data.count.isMultiple(of: 4096) { try Task.checkCancellation() }
        }
        guard http.expectedContentLength < 0 || http.expectedContentLength == data.count else {
            throw StudioError("下载不完整，请重新下载。")
        }
        try Task.checkCancellation()
        return try SavedControl(ControlFile(data: data), origin: host)
    }
}

extension Vault {
    func localControl(_ url: URL) throws -> SavedControl {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "np3" else { throw StudioError("请选择原始 NP3 文件。") }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: ControlFile.limit + 1) ?? Data()
        guard try handle.read(upToCount: 1)?.isEmpty != false else { throw StudioError("文件过大。") }
        return try SavedControl(ControlFile(data: data), origin: "本地文件")
    }

    func addControl(_ file: SavedControl) throws {
        try file.validate()
        guard try entry("n"+file.id) == nil else { throw StudioError("同一份文件已在本地库中。") }
        try store("n"+file.id, file)
    }

    func removeControl(_ file: SavedControl) throws {
        try store("n"+file.id, Optional<SavedControl>.none)
    }
    func markChecked(_ file: SavedControl) throws {
        try requireCurrent(file)
        guard file.exported != nil else { throw StudioError("请先导出并在机身上确认。") }
        var saved = file
        saved.checked = Date()
        try store("n"+file.id, saved)
    }
    private func requireCurrent(_ file: SavedControl) throws {
        guard let record = try entry("n"+file.id), try JSONDecoder().decode(SavedControl.self, from: record.content) == file
        else { throw StudioError("本地文件已更新，请重新打开。") }
        try file.validate()
    }

    /// The user picks the card root. Writes are limited to a new Picture Control
    /// under NIKON/CUSTOMPC. This code is never used by the camera read session.
    func exportControl(_ file: SavedControl, root: URL) throws -> String {
        try requireCurrent(file)
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        func folder(_ parent: URL, _ name: String, create: Bool) throws -> URL {
            let path = parent.appendingPathComponent(name, isDirectory: true)
            if create && !fm.fileExists(atPath: path.path) {
                try fm.createDirectory(at: path, withIntermediateDirectories: false)
            }
            let props = try path.resourceValues(forKeys: [.isDirectoryKey,.isSymbolicLinkKey])
            guard props.isDirectory == true, props.isSymbolicLink != true,
                  path.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path ==
                    parent.resolvingSymlinksInPath().standardizedFileURL.path else {
                throw StudioError("请选择存储卡的根目录。")
            }
            return path
        }
        guard (try? folder(root, "DCIM", create: false)) != nil else {
            throw StudioError("所选目录内没有 DCIM。请返回上一级，选择存储卡根目录。")
        }
        try Task.checkCancellation()
        let nikon = try folder(root, "NIKON", create: true)
        let destination = try folder(nikon, "CUSTOMPC", create: true)
        let names = try fm.contentsOfDirectory(atPath: destination.path)
        let reserved = Set(names.map { ($0 as NSString).deletingPathExtension.uppercased() })
        for name in names where name.lowercased().hasSuffix(".np3") {
            let url = destination.appendingPathComponent(name)
            let props = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard props.isRegularFile == true, props.isSymbolicLink != true else { continue }
            if props.fileSize == file.bytes.count, try Data(contentsOf: url) == file.bytes {
                throw StudioError("卡中已有相同文件 \(name)，请直接在机身载入。")
            }
        }
        guard let stem = (1...99).map({ String(format: "PICCON%02d",$0) }).first(where: { !reserved.contains($0) }) else {
            throw StudioError("卡内没有空闲的优化校准文件编号。")
        }
        let path = destination.appendingPathComponent(stem + ".NP3")
        try Task.checkCancellation()
        try file.bytes.write(to: path, options: .withoutOverwriting)
        guard try Data(contentsOf: path) == file.bytes else { throw StudioError("写入后回读不符，请在读卡器中检查，暂勿在机身载入。") }
        var saved = file
        saved.exported = path.lastPathComponent
        saved.checked = nil
        do { try store("n"+file.id, saved) }
        catch { throw StudioError("已写入 \(path.lastPathComponent)，但记录未保存。请先核对卡片。") }
        return path.lastPathComponent
    }
}
