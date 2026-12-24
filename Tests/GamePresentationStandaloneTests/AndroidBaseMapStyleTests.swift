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

    /// A JSON value, a number by its value. Read with `JSONDecoder`,
    /// which gives the same on a Mac and on Linux; `JSONSerialization`
    /// writes 1.0 as `1` on a Mac and its numbers and booleans come back
    /// as different types on each.
    private indirect enum Value: Decodable, Equatable {
        case null
        case bool(Bool)
        case number(Double)
        case string(String)
        case array([Value])
        case object([String: Value])

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
            } else if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode(Double.self) {
                self = .number(value)
            } else if let value = try? container.decode(String.self) {
                self = .string(value)
            } else if let value = try? container.decode([Value].self) {
                self = .array(value)
            } else {
                self = .object(try container.decode([String: Value].self))
            }
        }
    }

    /// Where two values first differ, for the failure's message.
    private static func difference(_ a: Value, _ b: Value, at path: String = "") -> String? {
        switch (a, b) {
        case (.object(let a), .object(let b)):
            for key in Set(a.keys).union(b.keys).sorted() {
                guard let left = a[key], let right = b[key] else { return "\(path)/\(key) is in one only" }
                if let found = difference(left, right, at: "\(path)/\(key)") { return found }
            }
            return nil
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return "\(path) has \(a.count) and \(b.count)" }
            for (index, pair) in zip(a, b).enumerated() {
                if let found = difference(pair.0, pair.1, at: "\(path)/\(index)") { return found }
            }
            return nil
        default:
            return a == b ? nil : "\(path): \(a) and \(b)"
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
            let written = try JSONDecoder().decode(Value.self, from: Data(contentsOf: file))
            let wanted = try JSONDecoder().decode(Value.self, from: expected)
            guard case .object(let style) = wanted, case .array(let layers)? = style["layers"] else { return XCTFail("no layers") }
            XCTAssertGreaterThan(layers.count, 20)
            XCTAssertNil(Self.difference(written, wanted), "\(file.lastPathComponent) is not BaseMapStyle's: write it again with ANDROID_STYLE_WRITE=1")
        }
    }
}
