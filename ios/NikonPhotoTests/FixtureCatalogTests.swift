import Foundation
import Testing

@Suite struct FixtureCatalogTests {
    @Test func workspacesAreIndependentEvenWithIdenticalFileNames() throws {
        let root = try FixtureCatalog.withWorkspace { first in
            let file = first.appendingPathComponent("DSC_0001.JPG")
            try Data([1, 2, 3]).write(to: file, options: .withoutOverwriting)
            try FixtureCatalog.withWorkspace { second in
                #expect(first != second)
                let other = second.appendingPathComponent("DSC_0001.JPG")
                #expect(!FileManager.default.fileExists(atPath: other.path))
                try Data([4]).write(to: other, options: .withoutOverwriting)
            }
            let original = try Data(contentsOf: file)
            #expect(original == Data([1, 2, 3]))
            return first
        }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func thrownErrorsStillReleaseTheWorkspace() {
        enum Failure: Error { case injected }
        var directory: URL?
        #expect(throws: Failure.injected) {
            try FixtureCatalog.withWorkspace { root in
                directory = root
                throw Failure.injected
            }
        }
        #expect(directory != nil)
        if let directory {
            #expect(!FileManager.default.fileExists(atPath: directory.path))
        }
    }

    @Test(arguments: FixtureCatalog.allCases)
    func freshReplayAlwaysStartsAtTheSameEvent(_ scenario: FixtureCatalog) {
        #expect(scenario.origin == "synthetic")
        var first = scenario.replay()
        let initial = first.next()
        #expect(initial != nil)
        var second = scenario.replay()
        #expect(second.next() == initial)
        #expect(Array(first) == Array(second))
    }

    @Test func cardHasIndependentOriginalsAndAFailurePoint() {
        let events = Array(FixtureCatalog.cameraInterruption.replay())
        #expect(events.contains(.card(generation: 1, files: ["DSC_0001.JPG", "DSC_0002.HIF"])))
        #expect(events.last == .disconnected)
    }

    @Test func permissionsAreScopedByActionAndSource() {
        let access = Array(FixtureCatalog.restrictedAccess.replay())
        #expect(access.contains(.permission(.addToPhotos, false)))
        #expect(access.contains(.permission(.localNetwork, true)))
        #expect(access.contains(.permission(.bluetooth, true)))
        #expect(access.contains(.rights(.official, display: true, download: true, offline: true)))
        #expect(access.contains(.rights(.thirdParty, display: true, download: false, offline: false)))
    }

    @Test func storageAndNetworkFaultsAreReplayedSeparately() {
        let disconnected = Array(FixtureCatalog.offline.replay())
        #expect(disconnected == [.internet(true), .internet(false)])
        let disk = Array(FixtureCatalog.diskFull.replay())
        #expect(disk == [.availableBytes(4096), .availableBytes(0)])
        let catalog = Array(FixtureCatalog.partialCatalog.replay())
        #expect(catalog.contains(.catalog(.official, ids: ["sample-1", "sample-2"])))
        #expect(catalog.contains(.unavailable(.thirdParty)))
    }
}
