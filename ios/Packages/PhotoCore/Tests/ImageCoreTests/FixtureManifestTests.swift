import Foundation
import ImageCore
import PhotoDomain
import Testing

private struct FixtureManifest: Decodable {
    struct Chart: Decodable {
        let file: String
        let width: Int
        let height: Int
        let storedWidth: Int
        let storedHeight: Int
        let orientation: Int
        let sha256: String
    }

    struct Requirement: Decodable {
        let id: String
        let status: String
        let references: [String]
    }

    let version: Int
    let synthetic: [Chart]
    let controlled: [Requirement]
    let colorPatchCount: Int
    let maxMeanDeltaE00: Int
    let maxPositionErrorPixels: Int
}

private func loadManifest() throws -> FixtureManifest {
    let url = try #require(Bundle.module.url(forResource: "manifest", withExtension: "json"))
    return try JSONDecoder().decode(FixtureManifest.self, from: Data(contentsOf: url))
}

@Test func syntheticChartsCoverAllOrientationsRatiosAndStressInputs() throws {
    let charts = try loadManifest().synthetic
    #expect(Set(charts.map(\.file)).count == charts.count)
    #expect(Set(charts.map(\.orientation)) == Set(1...8))
    for chart in charts {
        #expect(chart.sha256.count == 64 && chart.sha256.allSatisfy(\.isHexDigit))
        #expect(chart.file.hasPrefix("synthetic-") && !chart.file.contains("/"))
    }
    for (x, y) in [(3, 2), (2, 3), (1, 1), (4, 3)] {
        let matches = charts.filter { $0.width * y == $0.height * x }
        #expect(Set(matches.map(\.width)).count >= 2)
    }
    let stress = charts.filter { $0.width == 6000 && $0.height == 4000 }
    #expect(Set(stress.map(\.sha256)).count == 10)
}

@Test func orientationMatchesIndependentlyDecodedJPEGDimensions() throws {
    for chart in try loadManifest().synthetic {
        let stored = try #require(PixelSize(width: chart.storedWidth, height: chart.storedHeight))
        let displayed = try #require(PixelSize(width: chart.width, height: chart.height))
        #expect(orientedSize(of: stored, exifOrientation: chart.orientation) == displayed)
    }
}

@Test func realSampleGroupsAndAcceptanceThresholdsAreExplicit() throws {
    let manifest = try loadManifest()
    #expect(manifest.version == 1)
    #expect(manifest.colorPatchCount == 10)
    #expect(manifest.maxMeanDeltaE00 == 2)
    #expect(manifest.maxPositionErrorPixels == 1)
    let required: Set<String> = [
        "Z50-JPEG", "Z50-HIF", "Z50-NEF", "SDR", "GAIN-MAP", "EXIF", "CORRUPT",
        "FRAME", "STRESS", "R-OFFICIAL", "R-REVIEWED"
    ]
    #expect(required.isSubset(of: Set(manifest.controlled.map(\.id))))
    for group in manifest.controlled {
        #expect(["blocked", "approved"].contains(group.status))
        if group.status == "approved" {
            #expect(!group.references.isEmpty)
        }
        for reference in group.references {
            #expect(!reference.isEmpty && !reference.hasPrefix("synthetic-"))
            #expect(reference.allSatisfy { $0.isLetter || $0.isNumber || "-_".contains($0) })
        }
    }
}
