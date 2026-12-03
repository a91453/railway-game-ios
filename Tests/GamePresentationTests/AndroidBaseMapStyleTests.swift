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

    /// Whether two JSON values are the same, a number by its value:
    /// Foundation writes 1.0 as `1` on a Mac and reads that back as a
    /// whole number on Linux, which its own comparison calls different.
    private static func same(_ a: Any, _ b: Any) -> Bool {
        switch (a, b) {
        case (let a as [String: Any], let b as [String: Any]):
            return a.count == b.count && a.allSatisfy { key, value in b[key].map { same(value, $0) } ?? false }
        case (let a as [Any], let b as [Any]):
            return a.count == b.count && zip(a, b).allSatisfy { same($0, $1) }
        case (let a as String, let b as String):
            return a == b
        case (let a as NSNumber, let b as NSNumber):
            return a.doubleValue == b.doubleValue
        case (is NSNull, is NSNull):
            return true
        default:
            return false
        }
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
            let written = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
            let wanted = try JSONSerialization.jsonObject(with: expected)
            XCTAssertTrue(Self.same(written, wanted), "\(file.lastPathComponent) is not BaseMapStyle's: write it again with ANDROID_STYLE_WRITE=1")
        }
    }
}
