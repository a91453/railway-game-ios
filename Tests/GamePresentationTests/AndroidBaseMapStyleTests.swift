import Foundation
import GamePresentation
import XCTest

/// The Android app's base map (decision 1117): the style files it carries
/// (`Android/app/src/main/assets/basemap/style-*.json`) are what
/// ``BaseMapStyle`` gives for Taiwan's bundled tiles at the addresses of
/// the app's assets, so the two platforms draw one map. After a change to
/// `BaseMapStyle`, write them again with `ANDROID_STYLE_WRITE=1`.
final class AndroidBaseMapStyleTests: XCTestCase {
    /// Where the Android build puts `Resources/BaseMap` (`Android/app/build.gradle.kts`).
    static let assets = "asset://basemap"

    private static func style(dark: Bool) throws -> Data {
        try BaseMapStyle.json(
            tiles: .bundled(pmtiles: "\(assets)/taiwan.pmtiles"), dark: dark,
            glyphs: "\(assets)/fonts/{fontstack}/{range}.pbf", terrain: "\(assets)/taiwan_terrain.pmtiles"
        )
    }

    func testTheAndroidStyleFilesAreBaseMapStyles() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Android/app/src/main/assets/basemap")
        for dark in [false, true] {
            let file = folder.appendingPathComponent("style-\(dark ? "dark" : "light").json")
            let expected = try Self.style(dark: dark)
            if ProcessInfo.processInfo.environment["ANDROID_STYLE_WRITE"] != nil {
                try expected.write(to: file)
            }
            // Compared as values: Foundation writes numbers and slashes a little differently on each platform.
            let written = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
            let wanted = try XCTUnwrap(JSONSerialization.jsonObject(with: expected) as? NSDictionary)
            XCTAssertEqual(written, wanted, "\(file.lastPathComponent) is not BaseMapStyle's: write it again with ANDROID_STYLE_WRITE=1")
        }
    }
}
