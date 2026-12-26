import Foundation

/// Deterministic inputs for test targets only. No production service or real account is involved.
enum FixtureCatalog: CaseIterable, Sendable {
    case cameraInterruption, partialCatalog, restrictedAccess, offline, diskFull

    enum Source: Sendable { case official, thirdParty }
    enum Access: Sendable { case bluetooth, localNetwork, addToPhotos }

    enum Event: Equatable, Sendable {
        case connected(deviceID: String)
        case card(generation: Int, files: [String])
        case disconnected
        case catalog(Source, ids: [String])
        case unavailable(Source)
        case permission(Access, Bool)
        case rights(Source, display: Bool, download: Bool, offline: Bool)
        case internet(Bool)
        case availableBytes(Int64)
    }

    var origin: String { "synthetic" }

    func replay() -> [Event].Iterator {
        let events: [Event] = switch self {
        case .cameraInterruption:
            [.connected(deviceID: "test-camera-1"),
             .card(generation: 1, files: ["DSC_0001.JPG", "DSC_0002.HIF"]), .disconnected]
        case .partialCatalog:
            [.catalog(.official, ids: ["sample-1", "sample-2"]), .unavailable(.thirdParty)]
        case .restrictedAccess:
            [.permission(.bluetooth, true), .permission(.localNetwork, true),
             .permission(.addToPhotos, false),
             .rights(.official, display: true, download: true, offline: true),
             .rights(.thirdParty, display: true, download: false, offline: false)]
        case .offline:
            [.internet(true), .internet(false)]
        case .diskFull:
            [.availableBytes(4096), .availableBytes(0)]
        }
        return events.makeIterator()
    }

    /// Only remove the private directory created for this invocation.
    static func withWorkspace<Result>(_ body: (URL) throws -> Result) throws -> Result {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("NikonPhotoTests-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        let result: Result
        do {
            result = try body(root)
        } catch {
            try? manager.removeItem(at: root)
            throw error
        }
        try manager.removeItem(at: root)
        return result
    }
}
