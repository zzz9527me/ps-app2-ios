import Foundation
import XCTest

final class LaunchConfigurationTests: XCTestCase {
    func testHostedInIPhoneApplication() {
        XCTAssertEqual(Bundle.main.bundleURL.pathExtension, "app")
        XCTAssertEqual(Bundle.main.infoDictionary?["UIDeviceFamily"] as? [Int], [1])
    }

    func testPurposeStringsAreLocalizedAndAddOnly() throws {
        let app = Bundle.main
        let required = ["NSLocalNetworkUsageDescription", "NSPhotoLibraryAddUsageDescription"]
        XCTAssertNil(app.infoDictionary?["NSPhotoLibraryUsageDescription"])
        XCTAssertNil(app.infoDictionary?["NSBluetoothAlwaysUsageDescription"])
        for key in required {
            let fallback = try XCTUnwrap(app.infoDictionary?[key] as? String)
            XCTAssertFalse(fallback.isEmpty)
        }
        for language in ["en", "zh-Hans"] {
            let path = try XCTUnwrap(app.path(forResource: language, ofType: "lproj"))
            let localized = try XCTUnwrap(Bundle(path: path))
            for key in required {
                let message = localized.localizedString(forKey: key, value: nil, table: "InfoPlist")
                XCTAssertFalse(message.isEmpty)
                XCTAssertNotEqual(message, key)
            }
        }
    }
}
