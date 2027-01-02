import Foundation
import GameCore
@testable import GamePresentation
import XCTest
#if canImport(CoreFoundation)
import CoreFoundation
#endif

/// Decision 2084: pure-static App Store Connect pre-submission CI guards
/// covering four recurring rejection vectors without touching any production
/// target or requiring macOS-only UI frameworks:
/// 1. ITMS-90717: zero alpha channel / `tRNS` transparency on `.appiconset/*.png`
///    and opaque canvas fills on `.icon` bundles across app + extension targets.
/// 2. ITMS-90626: AppIntents / Siri / AppShortcutsProvider metadata scan for
///    high-risk Apple device/OS/framework terms and missing `\.applicationName`.
/// 3. Full-target `PrivacyInfo.xcprivacy` Property List validity, required keys,
///    Apple required-reason API category/code allowlists, and extension coverage.
/// 4. `Info.plist`, `project.yml`, `InfoPlist.strings`, and `Localizable.xcstrings`
///    hygiene: no placeholder tokens, no private local paths, and complete
///    non-empty display name and permission usage descriptions.
///
/// Decision 2408 adds: no on-demand resources; the privacy manifest names
/// every required-reason API the shipped code uses; no private path in any
/// shipped file; and Taiwan's 3D buildings credited to no government.
///
/// Decision 2587 adds App Review Guideline 2.3.10: no text the app shows names
/// another mobile platform or its store.
final class AppStoreSubmissionGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let appRoot = root.appendingPathComponent("RailwayGameApp")

    // MARK: - 1. ITMS-90717 AppIcon Zero Alpha Channel

    private enum PNGInspectionResult: Equatable, Sendable {
        case opaque(width: UInt32, height: UInt32, colorType: UInt8)
        case alphaChannel(colorType: UInt8)
        case transparencyChunk(colorType: UInt8)
        case invalid(String)
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset]) << 24
        let b1 = UInt32(data[offset + 1]) << 16
        let b2 = UInt32(data[offset + 2]) << 8
        let b3 = UInt32(data[offset + 3])
        return b0 | b1 | b2 | b3
    }

    private static func inspectPNG(_ data: Data) -> PNGInspectionResult {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard data.count >= 33 else {
            return .invalid("file too short (\(data.count) bytes)")
        }
        for i in 0..<8 where data[i] != signature[i] {
            return .invalid("missing PNG signature")
        }

        var offset = 8
        var ihdr: (width: UInt32, height: UInt32, colorType: UInt8)?
        var hasTRNS = false
        var sawIEND = false

        while offset < data.count {
            guard offset <= data.count - 12 else {
                return .invalid("truncated chunk header at byte \(offset)")
            }
            let length = Int(readUInt32BE(data, at: offset))
            guard length >= 0, offset <= data.count - 12 - length else {
                return .invalid("truncated chunk payload at byte \(offset)")
            }
            let typeData = data[(offset + 4)..<(offset + 8)]
            guard let chunkType = String(bytes: typeData, encoding: .ascii) else {
                return .invalid("non-ASCII chunk type at byte \(offset)")
            }
            let payloadStart = offset + 8

            if ihdr == nil {
                guard chunkType == "IHDR", length == 13 else {
                    return .invalid("first chunk must be 13-byte IHDR, got \(chunkType) (\(length) bytes)")
                }
                let width = readUInt32BE(data, at: payloadStart)
                let height = readUInt32BE(data, at: payloadStart + 4)
                let colorType = data[payloadStart + 9]
                guard width > 0, height > 0 else {
                    return .invalid("zero image dimensions \(width)x\(height)")
                }
                guard [0, 2, 3, 4, 6].contains(colorType) else {
                    return .invalid("unknown PNG color type \(colorType)")
                }
                ihdr = (width, height, colorType)
            } else if chunkType == "tRNS" {
                hasTRNS = true
            } else if chunkType == "IEND" {
                sawIEND = true
                break
            }

            offset += 12 + length
        }

        guard let header = ihdr else {
            return .invalid("missing IHDR chunk")
        }
        guard sawIEND else {
            return .invalid("missing IEND chunk")
        }
        if header.colorType == 4 || header.colorType == 6 {
            return .alphaChannel(colorType: header.colorType)
        }
        if hasTRNS {
            return .transparencyChunk(colorType: header.colorType)
        }
        return .opaque(width: header.width, height: header.height, colorType: header.colorType)
    }

    private static func makeSyntheticPNG(
        width: UInt32 = 1024,
        height: UInt32 = 1024,
        bitDepth: UInt8 = 8,
        colorType: UInt8,
        includeTRNS: Bool = false
    ) -> Data {
        func appendUInt32BE(_ value: UInt32, to buffer: inout Data) {
            buffer.append(UInt8((value >> 24) & 0xFF))
            buffer.append(UInt8((value >> 16) & 0xFF))
            buffer.append(UInt8((value >> 8) & 0xFF))
            buffer.append(UInt8(value & 0xFF))
        }
        func appendChunk(type: String, payload: Data, to buffer: inout Data) {
            appendUInt32BE(UInt32(payload.count), to: &buffer)
            buffer.append(contentsOf: type.utf8)
            buffer.append(payload)
            // Zero CRC placeholder is sufficient for header/chunk structure inspection.
            appendUInt32BE(0, to: &buffer)
        }

        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var ihdr = Data()
        appendUInt32BE(width, to: &ihdr)
        appendUInt32BE(height, to: &ihdr)
        ihdr.append(bitDepth)
        ihdr.append(colorType)
        ihdr.append(0) // compression
        ihdr.append(0) // filter
        ihdr.append(0) // interlace
        appendChunk(type: "IHDR", payload: ihdr, to: &png)

        if includeTRNS {
            appendChunk(type: "tRNS", payload: Data([0x00]), to: &png)
        }
        appendChunk(type: "IEND", payload: Data(), to: &png)
        return png
    }

    private static func parseIconColorAlpha(_ colorString: String) -> Double? {
        guard let colonIndex = colorString.firstIndex(of: ":") else { return nil }
        let components = colorString[colorString.index(after: colonIndex)...]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard components.count == 4, let alpha = Double(components[3]) else { return nil }
        return alpha
    }

    private static func validateIconFillSpecialization(_ fill: [String: Any], bundle: String) -> [String] {
        guard let value = fill["value"] as? [String: Any] else {
            return ["\(bundle): fill-specialization missing value object"]
        }
        if let solid = value["solid"] as? String {
            guard let alpha = parseIconColorAlpha(solid) else {
                return ["\(bundle): unable to parse RGBA alpha from fill color '\(solid)'"]
            }
            if alpha < 1.0 {
                return ["\(bundle): ITMS-90717 risk: non-opaque solid background fill '\(solid)'"]
            }
            return []
        }
        if let gradient = value["linear-gradient"] as? [String] {
            if gradient.isEmpty {
                return ["\(bundle): empty linear-gradient background fill"]
            }
            var errors: [String] = []
            for stop in gradient {
                guard let alpha = parseIconColorAlpha(stop) else {
                    errors.append("\(bundle): unable to parse RGBA alpha from gradient stop '\(stop)'")
                    continue
                }
                if alpha < 1.0 {
                    errors.append("\(bundle): ITMS-90717 risk: non-opaque gradient fill stop '\(stop)'")
                }
            }
            return errors
        }
        if let autoGrad = value["automatic-gradient"] as? String {
            guard let alpha = parseIconColorAlpha(autoGrad) else {
                return ["\(bundle): unable to parse RGBA alpha from automatic-gradient '\(autoGrad)'"]
            }
            if alpha < 1.0 {
                return ["\(bundle): ITMS-90717 risk: non-opaque automatic-gradient fill '\(autoGrad)'"]
            }
            return []
        }
        return ["\(bundle): fill-specialization lacks solid/gradient opaque color"]
    }

    /// Scans every `.appiconset` under `RailwayGameApp/` (main app + any
    /// extension targets) and verifies that every AppIcon PNG is valid and
    /// carries zero alpha channel (color type != 4, != 6) and no `tRNS` chunk.
    func testAppIconSetsHaveZeroAlphaChannelITMS90717() throws {
        let fm = FileManager.default
        let enumerator = try XCTUnwrap(
            fm.enumerator(
                at: Self.appRoot,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        )

        var appIconSets: [URL] = []
        var layeredIcons: [URL] = []
        for case let url as URL in enumerator {
            if url.pathExtension == "appiconset" {
                appIconSets.append(url)
            } else if url.pathExtension == "icon" {
                layeredIcons.append(url)
            }
        }
        appIconSets.sort { $0.path < $1.path }
        layeredIcons.sort { $0.path < $1.path }

        XCTAssertFalse(
            appIconSets.isEmpty && layeredIcons.isEmpty,
            "Expected at least one .appiconset or .icon bundle under RailwayGameApp/"
        )

        for iconSet in appIconSets {
            let contentsURL = iconSet.appendingPathComponent("Contents.json")
            XCTAssertTrue(
                fm.fileExists(atPath: contentsURL.path),
                "\(relativePath(iconSet)) is missing Contents.json"
            )
            let contentsData = try Data(contentsOf: contentsURL)
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: contentsData) as? [String: Any],
                "\(relativePath(contentsURL)) is not a JSON object"
            )
            let images = try XCTUnwrap(
                json["images"] as? [[String: Any]],
                "\(relativePath(contentsURL)) lacks images array"
            )
            for entry in images {
                if let filename = entry["filename"] as? String {
                    let imageURL = iconSet.appendingPathComponent(filename)
                    XCTAssertTrue(
                        fm.fileExists(atPath: imageURL.path),
                        "\(relativePath(contentsURL)) references missing file \(filename)"
                    )
                }
            }

            let setEnum = try XCTUnwrap(
                fm.enumerator(at: iconSet, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            )
            var pngs: [URL] = []
            for case let fileURL as URL in setEnum where fileURL.pathExtension.lowercased() == "png" {
                pngs.append(fileURL)
            }
            pngs.sort { $0.path < $1.path }
            XCTAssertFalse(pngs.isEmpty, "\(relativePath(iconSet)) has no PNG icons")
            for pngURL in pngs {
                let data = try Data(contentsOf: pngURL)
                let result = Self.inspectPNG(data)
                switch result {
                case .opaque:
                    break
                case .alphaChannel(let colorType):
                    XCTFail("ITMS-90717 violation: \(relativePath(pngURL)) has PNG alpha channel (colorType=\(colorType))")
                case .transparencyChunk(let colorType):
                    XCTFail("ITMS-90717 violation: \(relativePath(pngURL)) contains tRNS transparency chunk (colorType=\(colorType))")
                case .invalid(let reason):
                    XCTFail("Invalid AppIcon PNG \(relativePath(pngURL)): \(reason)")
                }
            }
        }
    }

    /// Decision 680 / 855 replaced `AppIcon.appiconset` with the iOS 26 layered
    /// `RailwayGameApp/Resources/AppIcon.icon` bundle. Verify every `.icon`
    /// bundle under `RailwayGameApp/` declares opaque background
    /// `fill-specializations` (alpha == 1.0), targets iOS, references only
    /// existing non-empty asset files, and is wired as `AppIcon`.
    func testLayeredAppIconBundleHasOpaqueBackgroundAndValidAssetsITMS90717() throws {
        let fm = FileManager.default
        let enumerator = try XCTUnwrap(
            fm.enumerator(at: Self.appRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        )
        var iconBundles: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "icon" {
            iconBundles.append(url)
        }
        iconBundles.sort { $0.path < $1.path }
        XCTAssertTrue(
            iconBundles.contains(where: { relativePath($0) == "RailwayGameApp/Resources/AppIcon.icon" }),
            "Missing RailwayGameApp/Resources/AppIcon.icon"
        )

        var fillErrors: [String] = []
        for iconURL in iconBundles {
            let rel = relativePath(iconURL)
            let iconJSONURL = iconURL.appendingPathComponent("icon.json")
            let iconData = try Data(contentsOf: iconJSONURL)
            let manifest = try XCTUnwrap(
                JSONSerialization.jsonObject(with: iconData) as? [String: Any],
                "\(rel)/icon.json must be a JSON object"
            )

            let platforms = try XCTUnwrap(manifest["supported-platforms"] as? [String: Any])
            let squares = try XCTUnwrap(platforms["squares"] as? [String])
            XCTAssertTrue(squares.contains("iOS"), "\(rel) must support iOS squares")

            let fills = try XCTUnwrap(
                manifest["fill-specializations"] as? [[String: Any]],
                "\(rel) must define fill-specializations for an opaque canvas"
            )
            XCTAssertFalse(fills.isEmpty, "\(rel) fill-specializations must not be empty")
            XCTAssertTrue(
                fills.contains(where: { $0["appearance"] == nil }),
                "\(rel) must declare a default (light) background fill"
            )
            for fill in fills {
                fillErrors.append(contentsOf: Self.validateIconFillSpecialization(fill, bundle: rel))
            }

            let groups = try XCTUnwrap(manifest["groups"] as? [[String: Any]])
            XCTAssertFalse(groups.isEmpty, "\(rel) must have at least one layer group")
            var checkedLayers = 0
            for group in groups {
                let layers = try XCTUnwrap(group["layers"] as? [[String: Any]])
                for layer in layers {
                    let imageName = try XCTUnwrap(layer["image-name"] as? String)
                    XCTAssertFalse(imageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    let assetURL = iconURL.appendingPathComponent("Assets").appendingPathComponent(imageName)
                    XCTAssertTrue(
                        fm.fileExists(atPath: assetURL.path),
                        "\(rel) references missing asset Assets/\(imageName)"
                    )
                    let assetData = try Data(contentsOf: assetURL)
                    XCTAssertGreaterThan(assetData.count, 0, "\(rel) asset Assets/\(imageName) is empty")
                    checkedLayers += 1
                }
            }
            XCTAssertGreaterThan(checkedLayers, 0)
        }
        XCTAssertEqual(fillErrors, [], "Layered AppIcon fill violations:\n\(fillErrors.joined(separator: "\n"))")

        let pbxproj = try readText("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj")
        XCTAssertTrue(
            pbxproj.contains("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;"),
            "Xcode project must bind ASSETCATALOG_COMPILER_APPICON_NAME to AppIcon"
        )
    }

    func testPNGAlphaInspectorAndIconFillValidatorRejectTransparency() {
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 2)),
            .opaque(width: 1024, height: 1024, colorType: 2)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 0)),
            .opaque(width: 1024, height: 1024, colorType: 0)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 3)),
            .opaque(width: 1024, height: 1024, colorType: 3)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 6)),
            .alphaChannel(colorType: 6)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 4)),
            .alphaChannel(colorType: 4)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 3, includeTRNS: true)),
            .transparencyChunk(colorType: 3)
        )
        XCTAssertEqual(
            Self.inspectPNG(Self.makeSyntheticPNG(colorType: 2, includeTRNS: true)),
            .transparencyChunk(colorType: 2)
        )
        if case .invalid = Self.inspectPNG(Data("not-a-png".utf8)) {
            // Expected.
        } else {
            XCTFail("Expected invalid PNG result for non-PNG bytes")
        }

        let translucentFill: [String: Any] = ["value": ["solid": "srgb:0.9,0.9,0.9,0.5"]]
        XCTAssertFalse(Self.validateIconFillSpecialization(translucentFill, bundle: "Bad.icon").isEmpty)
        let opaqueFill: [String: Any] = ["value": ["solid": "srgb:0.9,0.9,0.9,1.0"]]
        XCTAssertEqual(Self.validateIconFillSpecialization(opaqueFill, bundle: "Good.icon"), [])
    }

    // MARK: - 2. ITMS-90626 AppIntents / Siri / Shortcuts Metadata Guard

    private static let appIntentsForbiddenTerms: [String] = [
        // Apple hardware / OS / brand terms flagged in AppIntents / Siri metadata review
        "iPhone", "iPad", "iPod", "Apple Watch", "Apple Vision Pro", "MacBook", "iMac",
        "iOS", "iPadOS", "watchOS", "macOS", "visionOS", "Siri", "App Store", "TestFlight",
        // Apple framework / SDK names that must never leak into user-facing intent metadata
        "WeatherKit", "MapKit", "CoreLocation", "HealthKit", "HomeKit", "StoreKit",
        "CloudKit", "WidgetKit", "ActivityKit", "SwiftUI", "UIKit", "AppIntents",
        "BackgroundAssets", "MetalKit", "SpriteKit", "GameKit",
    ]

    /// Strips `//` and `/* ... */` comments while preserving single-line,
    /// multiline, and raw (`#"..."#`) string literals intact, and drops
    /// `#if DEBUG` / `#if TEST_SWITCHES` / `#if QA_HARNESS` blocks.
    private static func stripCommentsAndDebugBranches(_ source: String) -> String {
        let chars = Array(source)
        let n = chars.count
        var i = 0
        var out = ""
        out.reserveCapacity(n)

        func matchesHashes(at index: Int, count: Int) -> Bool {
            guard count > 0, index + count <= n else { return count == 0 }
            for k in 0..<count where chars[index + k] != "#" { return false }
            return true
        }

        while i < n {
            let c = chars[i]
            // Raw string prefix #+"..."#+ or #+"\"\"...\"\""#+
            if c == "#" {
                var hashCount = 0
                while i + hashCount < n, chars[i + hashCount] == "#" { hashCount += 1 }
                let quoteStart = i + hashCount
                if quoteStart < n, chars[quoteStart] == "\"" {
                    for _ in 0..<hashCount { out.append("#") }
                    i = quoteStart
                    if i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                        out.append("\"\"\"")
                        i += 3
                        while i < n {
                            if chars[i] == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"",
                               matchesHashes(at: i + 3, count: hashCount) {
                                out.append("\"\"\"")
                                for _ in 0..<hashCount { out.append("#") }
                                i += 3 + hashCount
                                break
                            }
                            out.append(chars[i])
                            i += 1
                        }
                    } else {
                        out.append("\"")
                        i += 1
                        while i < n {
                            if chars[i] == "\"", matchesHashes(at: i + 1, count: hashCount) {
                                out.append("\"")
                                for _ in 0..<hashCount { out.append("#") }
                                i += 1 + hashCount
                                break
                            }
                            out.append(chars[i])
                            if chars[i] == "\n" {
                                i += 1
                                break
                            }
                            i += 1
                        }
                    }
                    continue
                }
            }
            // Multiline string literal """..."""
            if c == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                out.append("\"\"\"")
                i += 3
                while i < n {
                    if chars[i] == "\\", i + 1 < n {
                        out.append(chars[i])
                        out.append(chars[i + 1])
                        i += 2
                        continue
                    }
                    if chars[i] == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                        out.append("\"\"\"")
                        i += 3
                        break
                    }
                    out.append(chars[i])
                    i += 1
                }
                continue
            }
            // Single-line string literal "..."
            if c == "\"" {
                out.append(c)
                i += 1
                while i < n {
                    let sc = chars[i]
                    out.append(sc)
                    i += 1
                    if sc == "\\", i < n {
                        out.append(chars[i])
                        i += 1
                    } else if sc == "\"" || sc == "\n" {
                        break
                    }
                }
                continue
            }
            // Line comment //
            if c == "/", i + 1 < n, chars[i + 1] == "/" {
                i += 2
                while i < n, chars[i] != "\n" { i += 1 }
                continue
            }
            // Nested block comment /* ... */
            if c == "/", i + 1 < n, chars[i + 1] == "*" {
                var depth = 1
                i += 2
                while i < n, depth > 0 {
                    if chars[i] == "/", i + 1 < n, chars[i + 1] == "*" {
                        depth += 1
                        i += 2
                    } else if chars[i] == "*", i + 1 < n, chars[i + 1] == "/" {
                        depth -= 1
                        i += 2
                    } else {
                        if chars[i] == "\n" { out.append("\n") }
                        i += 1
                    }
                }
                continue
            }
            out.append(c)
            i += 1
        }

        var stack: [(parent: Bool, taken: Bool)] = []
        var include = true
        var result = ""
        for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") || trimmed.hasPrefix("#elseif ") {
                if trimmed.hasPrefix("#if ") { stack.append((include, false)) }
                guard let enclosing = stack.last else { continue }
                let cond = trimmed.drop(while: { $0 != " " }).filter { !$0.isWhitespace }
                let debugOnly = [
                    "DEBUG", "TEST_SWITCHES", "QA_HARNESS",
                    "DEBUG||TEST_SWITCHES", "TEST_SWITCHES||DEBUG",
                    "DEBUG||QA_HARNESS", "QA_HARNESS||DEBUG",
                ].contains(cond)
                include = enclosing.parent && !enclosing.taken && !debugOnly
                if cond == "!DEBUG" || cond == "!TEST_SWITCHES" {
                    stack[stack.count - 1].taken = true
                }
            } else if trimmed == "#else", let enclosing = stack.last {
                include = enclosing.parent && !enclosing.taken
            } else if trimmed == "#endif", let enclosing = stack.popLast() {
                include = enclosing.parent
            } else if include {
                result += line + "\n"
            }
        }
        return result
    }

    private static func extractStringLiterals(from snippet: String) -> [String] {
        let chars = Array(snippet)
        let n = chars.count
        var i = 0
        var literals: [String] = []

        func matchesHashes(at index: Int, count: Int) -> Bool {
            guard count > 0, index + count <= n else { return count == 0 }
            for k in 0..<count where chars[index + k] != "#" { return false }
            return true
        }

        while i < n {
            if chars[i] == "#" {
                var hashCount = 0
                while i + hashCount < n, chars[i + hashCount] == "#" { hashCount += 1 }
                let quoteStart = i + hashCount
                if quoteStart < n, chars[quoteStart] == "\"" {
                    i = quoteStart
                    if i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                        i += 3
                        var buf = ""
                        while i < n {
                            if chars[i] == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"",
                               matchesHashes(at: i + 3, count: hashCount) {
                                i += 3 + hashCount
                                break
                            }
                            buf.append(chars[i])
                            i += 1
                        }
                        literals.append(buf)
                    } else {
                        i += 1
                        var buf = ""
                        while i < n {
                            if chars[i] == "\"", matchesHashes(at: i + 1, count: hashCount) {
                                i += 1 + hashCount
                                break
                            }
                            if chars[i] == "\n" {
                                i += 1
                                break
                            }
                            buf.append(chars[i])
                            i += 1
                        }
                        literals.append(buf)
                    }
                    continue
                }
            }
            if chars[i] == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                i += 3
                var buf = ""
                while i < n {
                    if chars[i] == "\\", i + 1 < n {
                        buf.append(chars[i])
                        buf.append(chars[i + 1])
                        i += 2
                        continue
                    }
                    if chars[i] == "\"", i + 2 < n, chars[i + 1] == "\"", chars[i + 2] == "\"" {
                        i += 3
                        break
                    }
                    buf.append(chars[i])
                    i += 1
                }
                literals.append(buf)
                continue
            }
            if chars[i] == "\"" {
                i += 1
                var buf = ""
                while i < n {
                    if chars[i] == "\\", i + 1 < n {
                        buf.append(chars[i])
                        buf.append(chars[i + 1])
                        i += 2
                        continue
                    }
                    if chars[i] == "\"" {
                        i += 1
                        break
                    }
                    if chars[i] == "\n" { break }
                    buf.append(chars[i])
                    i += 1
                }
                literals.append(buf)
                continue
            }
            i += 1
        }
        return literals
    }

    /// Extracts balanced delimited content starting after a regex match whose
    /// capture group 1 ends right before the opening delimiter (`(` or `[`).
    private static func extractBalancedBlocks(
        in code: String,
        prefixPattern: String,
        open: Character,
        close: Character
    ) throws -> [String] {
        let regex = try NSRegularExpression(pattern: prefixPattern)
        let matches = regex.matches(in: code, range: NSRange(code.startIndex..., in: code))
        guard !matches.isEmpty else { return [] }

        let chars = Array(code)
        let n = chars.count
        var utf16ToChar: [Int: Int] = [:]
        var utf16Pos = 0
        for (idx, ch) in chars.enumerated() {
            utf16ToChar[utf16Pos] = idx
            utf16Pos += ch.utf16.count
        }
        utf16ToChar[utf16Pos] = n

        var blocks: [String] = []
        for match in matches {
            let afterMatchUTF16 = match.range.location + match.range.length
            guard var i = utf16ToChar[afterMatchUTF16] else { continue }
            while i < n, chars[i].isWhitespace { i += 1 }
            guard i < n, chars[i] == open else { continue }
            let start = i + 1
            var depth = 1
            i = start
            while i < n, depth > 0 {
                let c = chars[i]
                if c == "\"" {
                    i += 1
                    while i < n {
                        if chars[i] == "\\", i + 1 < n {
                            i += 2
                            continue
                        }
                        if chars[i] == "\"" || chars[i] == "\n" {
                            i += 1
                            break
                        }
                        i += 1
                    }
                    continue
                }
                if c == open {
                    depth += 1
                } else if c == close {
                    depth -= 1
                    if depth == 0 {
                        blocks.append(String(chars[start..<i]))
                        break
                    }
                }
                i += 1
            }
        }
        return blocks
    }

    private static func findForbiddenAppIntentsTerms(in literal: String) throws -> [String] {
        let cleaned = literal.replacingOccurrences(
            of: #"\\\([^)]*\)"#,
            with: " ",
            options: .regularExpression
        )
        var found: [String] = []
        for term in appIntentsForbiddenTerms {
            let escaped = NSRegularExpression.escapedPattern(for: term)
            let regex = try NSRegularExpression(
                pattern: #"(?<![A-Za-z0-9_])"# + escaped + #"(?![A-Za-z0-9_])"#,
                options: [.caseInsensitive]
            )
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            if regex.firstMatch(in: cleaned, range: range) != nil {
                found.append(term)
            }
        }
        return found
    }

    private static func scanAppIntentsSource(_ source: String, file: String) throws -> [String] {
        let intentMarker = try NSRegularExpression(
            pattern: #"\b(AppIntent|AppShortcutsProvider|IntentDescription|AppShortcut|LocalizedStringResource|AppIntents|AppEntity|AppEnum)\b"#
        )
        // Fast path: skip files that do not reference any AppIntents / Shortcuts symbols.
        guard intentMarker.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) != nil else {
            return []
        }

        let code = stripCommentsAndDebugBranches(source)
        guard intentMarker.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil else {
            return []
        }

        var violations: [String] = []

        // 1. Inspect every AppShortcut phrases: [...] array (balanced brackets).
        for phraseBlock in try extractBalancedBlocks(in: code, prefixPattern: #"\bphrases\s*:"#, open: "[", close: "]") {
            let phrases = extractStringLiterals(from: phraseBlock)
            for phrase in phrases {
                if !phrase.contains(#"\(.applicationName)"#) {
                    violations.append(
                        "\(file): ITMS-90626 AppShortcut phrase missing \\(.applicationName): \"\(phrase)\""
                    )
                }
                for term in try findForbiddenAppIntentsTerms(in: phrase) {
                    violations.append(
                        "\(file): ITMS-90626 forbidden term '\(term)' in AppShortcut phrase \"\(phrase)\""
                    )
                }
            }
        }

        // 2. Inspect balanced calls: IntentDescription(...), LocalizedStringResource(...), @Parameter(...).
        for callPrefix in [#"\bIntentDescription\b"#, #"\bLocalizedStringResource\b"#, #"@Parameter\b"#] {
            for argBlock in try extractBalancedBlocks(in: code, prefixPattern: callPrefix, open: "(", close: ")") {
                for literal in extractStringLiterals(from: argBlock) {
                    for term in try findForbiddenAppIntentsTerms(in: literal) {
                        violations.append(
                            "\(file): ITMS-90626 forbidden term '\(term)' in AppIntents metadata \"\(literal)\""
                        )
                    }
                }
            }
        }

        // 3. Inspect title/description/shortTitle assignments.
        let linePatterns = [
            #"\b(?:static\s+var|var|let)\s+(?:title|description)\b[^\n=]*=\s*([^\n]+)"#,
            #"\bshortTitle\s*:\s*([^,\)\n]+)"#,
        ]
        for pattern in linePatterns {
            let regex = try NSRegularExpression(pattern: pattern)
            for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let captureRange = Range(match.range(at: 1), in: code) else { continue }
                for literal in extractStringLiterals(from: String(code[captureRange])) {
                    for term in try findForbiddenAppIntentsTerms(in: literal) {
                        violations.append(
                            "\(file): ITMS-90626 forbidden term '\(term)' in AppIntents metadata \"\(literal)\""
                        )
                    }
                }
            }
        }

        return Array(Set(violations)).sorted()
    }

    /// Scans all production Swift files in `RailwayGameApp/` and `Sources/`
    /// for `AppIntent` / `AppShortcutsProvider` / `IntentDescription` /
    /// `LocalizedStringResource` metadata and asserts zero `ITMS-90626`
    /// forbidden device/framework terms or invalid shortcut phrases.
    func testAppIntentsAndShortcutsMetadataContainNoForbiddenTermsITMS90626() throws {
        let fm = FileManager.default
        var scannedCount = 0
        var violations: [String] = []

        for folder in ["RailwayGameApp", "Sources"] {
            let base = Self.root.appendingPathComponent(folder)
            let enumerator = try XCTUnwrap(
                fm.enumerator(
                    at: base,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
            )
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let rel = relativePath(url)
                if rel.contains("Map3DMeshData/") { continue }
                let components = rel.split(separator: "/")
                if components.contains(where: { $0.hasSuffix("Tests") }) || url.lastPathComponent.hasSuffix("Tests.swift") {
                    continue
                }
                scannedCount += 1
                let source = try String(contentsOf: url, encoding: .utf8)
                violations.append(contentsOf: try Self.scanAppIntentsSource(source, file: rel))
            }
        }

        XCTAssertGreaterThan(scannedCount, 100, "Expected to scan >100 Swift source files")
        XCTAssertEqual(violations, [], "Found ITMS-90626 AppIntents metadata violations:\n\(violations.joined(separator: "\n"))")
    }

    func testAppIntentsScannerCatchesForbiddenTermsNestedParensAndMissingApplicationName() throws {
        let badIntent = ##"""
        import AppIntents

        struct InspectWeatherIntent: AppIntent {
            static var title: LocalizedStringResource = #"Open map on iPhone"#
            static var description = IntentDescription(
                "Inspect forecast (powered by WeatherKit)",
                categoryName: LocalizedStringResource("MapKit on iPad")
            )

            func perform() async throws -> some IntentResult { .result() }
        }

        struct BadShortcuts: AppShortcutsProvider {
            static var appShortcuts: [AppShortcut] {
                AppShortcut(
                    intent: InspectWeatherIntent(),
                    phrases: [
                        "Open timetable",
                        "Show trains [live] in \(.applicationName) on iPhone"
                    ],
                    shortTitle: "Siri Timetable",
                    systemImageName: "tram"
                )
            }
        }
        """##
        let violations = try Self.scanAppIntentsSource(badIntent, file: "BadIntent.swift")
        XCTAssertTrue(violations.contains(where: { $0.contains("'iPhone'") && $0.contains("Open map on iPhone") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("'WeatherKit'") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("'MapKit'") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("'iPad'") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("'Siri'") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("missing \\(.applicationName)") && $0.contains("Open timetable") }), "\(violations)")
        XCTAssertTrue(violations.contains(where: { $0.contains("'iPhone'") && $0.contains("AppShortcut phrase") }), "\(violations)")

        let cleanIntent = """
        import AppIntents

        // Comments mentioning iPhone, iPad, WeatherKit, MapKit must be ignored.
        /* Block comment with Siri and App Store must be ignored too. */
        struct OpenTimetableIntent: AppIntent {
            static var title: LocalizedStringResource = "Open Timetable"
            static var description = IntentDescription("Shows today's departures (all lines).")

            func perform() async throws -> some IntentResult { .result() }
        }

        struct CleanShortcuts: AppShortcutsProvider {
            static var appShortcuts: [AppShortcut] {
                AppShortcut(
                    intent: OpenTimetableIntent(),
                    phrases: [
                        "Show timetable in \\(.applicationName)"
                    ],
                    shortTitle: "Timetable",
                    systemImageName: "clock"
                )
            }
        }
        """
        XCTAssertEqual(try Self.scanAppIntentsSource(cleanIntent, file: "CleanIntent.swift"), [])
    }

    // MARK: - 3. Full-Target PrivacyInfo.xcprivacy Integrity

    private struct PrivacyManifestSchema: Decodable {
        struct AccessedAPIType: Decodable {
            let type: String
            let reasons: [String]

            enum CodingKeys: String, CodingKey {
                case type = "NSPrivacyAccessedAPIType"
                case reasons = "NSPrivacyAccessedAPITypeReasons"
            }
        }

        struct CollectedDataType: Decodable {
            let dataType: String
            let linked: Bool
            let tracking: Bool
            let purposes: [String]

            enum CodingKeys: String, CodingKey {
                case dataType = "NSPrivacyCollectedDataType"
                case linked = "NSPrivacyCollectedDataTypeLinked"
                case tracking = "NSPrivacyCollectedDataTypeTracking"
                case purposes = "NSPrivacyCollectedDataTypePurposes"
            }
        }

        let tracking: Bool
        let trackingDomains: [String]
        let collectedDataTypes: [CollectedDataType]
        let accessedAPITypes: [AccessedAPIType]

        enum CodingKeys: String, CodingKey {
            case tracking = "NSPrivacyTracking"
            case trackingDomains = "NSPrivacyTrackingDomains"
            case collectedDataTypes = "NSPrivacyCollectedDataTypes"
            case accessedAPITypes = "NSPrivacyAccessedAPITypes"
        }
    }

    private static let allowedPrivacyTopLevelKeys: Set<String> = [
        "NSPrivacyTracking",
        "NSPrivacyTrackingDomains",
        "NSPrivacyCollectedDataTypes",
        "NSPrivacyAccessedAPITypes",
    ]

    private static let allowedAccessedAPIRowKeys: Set<String> = [
        "NSPrivacyAccessedAPIType",
        "NSPrivacyAccessedAPITypeReasons",
    ]

    /// Official Apple Required-Reason API categories and their approved reason codes.
    private static let officialRequiredReasonAPICodes: [String: Set<String>] = [
        "NSPrivacyAccessedAPICategoryFileTimestamp": ["DDA9.1", "C617.1", "3B52.1", "0A2A.1"],
        "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1", "8FFB.1", "3D61.1"],
        "NSPrivacyAccessedAPICategoryDiskSpace": ["85F4.1", "E174.1", "7D9E.1", "B728.1"],
        "NSPrivacyAccessedAPICategoryActiveKeyboards": ["3EC4.1", "54BD.1"],
        "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1", "1C8F.1", "C56D.1", "AC6B.1"],
    ]

    private static func isStrictBoolean(_ value: Any) -> Bool {
        #if canImport(CoreFoundation)
        guard let num = value as? NSNumber else { return false }
        return CFGetTypeID(num) == CFBooleanGetTypeID()
        #else
        return value is Bool
        #endif
    }

    private static func validatePrivacyManifest(
        data: Data,
        path: String,
        requireDeclaredAPIs: Bool
    ) -> [String] {
        var errors: [String] = []

        let rawObject: Any
        do {
            rawObject = try PropertyListSerialization.propertyList(from: data, format: nil)
        } catch {
            return ["\(path): invalid Property List (\(error.localizedDescription))"]
        }

        guard let rootDict = rawObject as? [String: Any] else {
            return ["\(path): root Property List object must be a dictionary"]
        }

        let presentKeys = Set(rootDict.keys)
        for key in allowedPrivacyTopLevelKeys.subtracting(presentKeys).sorted() {
            errors.append("\(path): missing required top-level key \(key)")
        }
        for key in presentKeys.subtracting(allowedPrivacyTopLevelKeys).sorted() {
            errors.append("\(path): unknown top-level key \(key)")
        }

        if let rawTracking = rootDict["NSPrivacyTracking"], !isStrictBoolean(rawTracking) {
            errors.append("\(path): NSPrivacyTracking must be a Boolean (<true/> or <false/>)")
        }

        if let rawRows = rootDict["NSPrivacyAccessedAPITypes"] as? [[String: Any]] {
            for (index, row) in rawRows.enumerated() {
                for key in Set(row.keys).subtracting(allowedAccessedAPIRowKeys).sorted() {
                    errors.append("\(path): NSPrivacyAccessedAPITypes[\(index)] contains unknown key \(key)")
                }
            }
        }

        let manifest: PrivacyManifestSchema
        do {
            manifest = try PropertyListDecoder().decode(PrivacyManifestSchema.self, from: data)
        } catch {
            errors.append("\(path): schema type mismatch (\(error))")
            return errors
        }

        if manifest.tracking && manifest.trackingDomains.isEmpty {
            errors.append("\(path): NSPrivacyTracking is true but NSPrivacyTrackingDomains is empty")
        }
        for domain in manifest.trackingDomains {
            let trimmed = domain.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed != domain || domain.contains("://") || domain.contains(where: \.isWhitespace) {
                errors.append("\(path): invalid NSPrivacyTrackingDomains entry '\(domain)'")
            }
        }

        for (index, item) in manifest.collectedDataTypes.enumerated() {
            if item.dataType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(path): NSPrivacyCollectedDataTypes[\(index)] has empty NSPrivacyCollectedDataType")
            }
            if item.purposes.isEmpty {
                errors.append("\(path): NSPrivacyCollectedDataTypes[\(index)] has empty NSPrivacyCollectedDataTypePurposes")
            }
            for purpose in item.purposes where purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(path): NSPrivacyCollectedDataTypes[\(index)] contains empty purpose string")
            }
        }

        if requireDeclaredAPIs && manifest.accessedAPITypes.isEmpty {
            errors.append("\(path): NSPrivacyAccessedAPITypes must not be empty for the app manifest")
        }

        var seenCategories: Set<String> = []
        for (index, entry) in manifest.accessedAPITypes.enumerated() {
            if entry.type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(path): NSPrivacyAccessedAPITypes[\(index)] has empty NSPrivacyAccessedAPIType")
                continue
            }
            if !seenCategories.insert(entry.type).inserted {
                errors.append("\(path): duplicate NSPrivacyAccessedAPIType \(entry.type)")
            }
            guard let validReasons = officialRequiredReasonAPICodes[entry.type] else {
                errors.append("\(path): unrecognized NSPrivacyAccessedAPIType \(entry.type)")
                continue
            }
            if entry.reasons.isEmpty {
                errors.append("\(path): \(entry.type) has an invalid empty NSPrivacyAccessedAPITypeReasons array")
                continue
            }
            var seenReasons: Set<String> = []
            for reason in entry.reasons {
                if !seenReasons.insert(reason).inserted {
                    errors.append("\(path): \(entry.type) lists duplicate reason \(reason)")
                }
                if !validReasons.contains(reason) {
                    errors.append("\(path): \(entry.type) has unapproved reason code '\(reason)'")
                }
            }
        }

        return errors
    }

    /// Scans every `PrivacyInfo.xcprivacy` across `RailwayGameApp/` and
    /// `Sources/` (app + extensions + package resources), verifies strict Apple
    /// schema conformance, confirms the app manifest is wired into the Xcode
    /// project, and verifies extension targets cannot silently call
    /// required-reason APIs without their own manifest.
    func testAllPrivacyManifestsAcrossTargetsAreValidAndComplete() throws {
        let fm = FileManager.default
        var manifests: [URL] = []

        for folder in ["RailwayGameApp", "Sources"] {
            let base = Self.root.appendingPathComponent(folder)
            let enumerator = try XCTUnwrap(
                fm.enumerator(at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            )
            for case let url as URL in enumerator where url.lastPathComponent == "PrivacyInfo.xcprivacy" {
                manifests.append(url)
            }
        }
        manifests.sort { $0.path < $1.path }

        let mainManifestRelative = "RailwayGameApp/Resources/PrivacyInfo.xcprivacy"
        XCTAssertTrue(
            manifests.contains(where: { relativePath($0) == mainManifestRelative }),
            "Missing main app privacy manifest at \(mainManifestRelative)"
        )

        var allErrors: [String] = []
        for url in manifests {
            let rel = relativePath(url)
            let data = try Data(contentsOf: url)
            let isMainApp = (rel == mainManifestRelative)
            allErrors.append(
                contentsOf: Self.validatePrivacyManifest(
                    data: data,
                    path: rel,
                    requireDeclaredAPIs: isMainApp
                )
            )
        }
        XCTAssertEqual(allErrors, [], "PrivacyInfo.xcprivacy validation errors:\n\(allErrors.joined(separator: "\n"))")

        let pbxproj = try readText("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj")
        XCTAssertTrue(
            pbxproj.contains("PrivacyInfo.xcprivacy in Resources"),
            "Xcode project must bundle PrivacyInfo.xcprivacy into app Resources"
        )

        // Extension targets (e.g. MapPackDownloader, or any future Widget/Watch/LiveActivity):
        // if an extension target's Release code uses a required-reason API, it must carry
        // its own PrivacyInfo.xcprivacy beside its Info.plist or Sources.
        let extensionInfos = try findInfoPlists().filter { relativePath($0) != "RailwayGameApp/Info.plist" }
        let requiredReasonAPI = try NSRegularExpression(
            pattern: #"\b(UserDefaults|NSUserDefaults|AppStorage|systemUptime|mach_absolute_time|CACurrentMediaTime|creationDate|modificationDate|fileModificationDate|contentModificationDate|volumeAvailableCapacity|volumeTotalCapacity|systemFreeSize|systemSize|activeInputModes)\b"#
        )
        for infoURL in extensionInfos {
            let extDir = infoURL.deletingLastPathComponent()
            let extEnum = try XCTUnwrap(
                fm.enumerator(at: extDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            )
            var extUsesAPI = false
            var extHasManifest = false
            for case let fileURL as URL in extEnum {
                if fileURL.lastPathComponent == "PrivacyInfo.xcprivacy" {
                    extHasManifest = true
                } else if fileURL.pathExtension == "swift" {
                    let src = Self.stripCommentsAndDebugBranches(try String(contentsOf: fileURL, encoding: .utf8))
                    if requiredReasonAPI.firstMatch(in: src, range: NSRange(src.startIndex..., in: src)) != nil {
                        extUsesAPI = true
                    }
                }
            }
            if extUsesAPI {
                XCTAssertTrue(
                    extHasManifest,
                    "Extension target \(relativePath(extDir)) uses a required-reason API but lacks its own PrivacyInfo.xcprivacy"
                )
            }
        }
    }

    func testPrivacyManifestValidatorRejectsInvalidSchemaAndEmptyReasonArrays() {
        let invalidXML = Data("<plist><broken".utf8)
        XCTAssertFalse(
            Self.validatePrivacyManifest(data: invalidXML, path: "broken.xcprivacy", requireDeclaredAPIs: true).isEmpty
        )

        let emptyReasonsPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>NSPrivacyTracking</key><false/>
            <key>NSPrivacyTrackingDomains</key><array/>
            <key>NSPrivacyCollectedDataTypes</key><array/>
            <key>NSPrivacyAccessedAPITypes</key>
            <array>
                <dict>
                    <key>NSPrivacyAccessedAPIType</key>
                    <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
                    <key>NSPrivacyAccessedAPITypeReasons</key>
                    <array/>
                </dict>
            </array>
        </dict></plist>
        """
        let emptyReasonErrors = Self.validatePrivacyManifest(
            data: Data(emptyReasonsPlist.utf8),
            path: "empty-reasons.xcprivacy",
            requireDeclaredAPIs: true
        )
        XCTAssertTrue(
            emptyReasonErrors.contains(where: { $0.contains("empty NSPrivacyAccessedAPITypeReasons") }),
            "\(emptyReasonErrors)"
        )

        let wrongReasonAndUnknownKeyPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>NSPrivacyTracking</key><true/>
            <key>NSPrivacyTrackingDomains</key><array/>
            <key>NSPrivacyCollectedDataTypes</key>
            <array>
                <dict>
                    <key>NSPrivacyCollectedDataType</key><string>NSPrivacyCollectedDataTypeCrashData</string>
                    <key>NSPrivacyCollectedDataTypeLinked</key><false/>
                    <key>NSPrivacyCollectedDataTypeTracking</key><false/>
                    <key>NSPrivacyCollectedDataTypePurposes</key><array/>
                </dict>
            </array>
            <key>NSPrivacyAccessedAPITypes</key>
            <array>
                <dict>
                    <key>NSPrivacyAccessedAPIType</key>
                    <string>NSPrivacyAccessedAPICategoryDiskSpace</string>
                    <key>NSPrivacyAccessedAPITypeReasons</key>
                    <array><string>CA92.1</string></array>
                </dict>
            </array>
            <key>NSPrivacyUnexpectedKey</key><string>bad</string>
        </dict></plist>
        """
        let badErrors = Self.validatePrivacyManifest(
            data: Data(wrongReasonAndUnknownKeyPlist.utf8),
            path: "bad.xcprivacy",
            requireDeclaredAPIs: true
        )
        XCTAssertTrue(badErrors.contains(where: { $0.contains("unknown top-level key NSPrivacyUnexpectedKey") }), "\(badErrors)")
        XCTAssertTrue(badErrors.contains(where: { $0.contains("NSPrivacyTracking is true") }), "\(badErrors)")
        XCTAssertTrue(badErrors.contains(where: { $0.contains("empty NSPrivacyCollectedDataTypePurposes") }), "\(badErrors)")
        XCTAssertTrue(badErrors.contains(where: { $0.contains("unapproved reason code 'CA92.1'") }), "\(badErrors)")

        let intTrackingPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>NSPrivacyTracking</key><integer>0</integer>
            <key>NSPrivacyTrackingDomains</key><array/>
            <key>NSPrivacyCollectedDataTypes</key><array/>
            <key>NSPrivacyAccessedAPITypes</key>
            <array>
                <dict>
                    <key>NSPrivacyAccessedAPIType</key>
                    <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
                    <key>NSPrivacyAccessedAPITypeReasons</key>
                    <array><string>CA92.1</string></array>
                </dict>
            </array>
        </dict></plist>
        """
        let intErrors = Self.validatePrivacyManifest(
            data: Data(intTrackingPlist.utf8),
            path: "int-tracking.xcprivacy",
            requireDeclaredAPIs: true
        )
        XCTAssertTrue(
            intErrors.contains(where: { $0.contains("must be a Boolean") }),
            "\(intErrors)"
        )
    }

    // MARK: - 4. Info.plist / InfoPlist.strings / Localizable.xcstrings Hygiene

    // Built from pieces so this guard test itself never contains raw forbidden tokens.
    private static let placeholderWordPatterns: [String] = [
        "TO" + "DO",
        "FIX" + "ME",
        "T" + "BD",
        "YOUR_" + "KEY",
        "YOUR_" + "API_KEY",
        "REPLACE_" + "ME",
        "PLACE" + "HOLDER",
    ]

    private static let privatePathSubstrings: [String] = [
        "/" + "Users/",
        "/" + "home/",
        "/" + "Volumes/",
        "C:\\" + "Users\\",
    ]

    private static func findHygieneViolations(in text: String, context: String) throws -> [String] {
        var violations: [String] = []

        for token in placeholderWordPatterns {
            let escaped = NSRegularExpression.escapedPattern(for: token)
            let regex = try NSRegularExpression(
                pattern: #"(?<![A-Za-z0-9_])"# + escaped + #"(?![A-Za-z0-9_])"#,
                options: [.caseInsensitive]
            )
            if regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                violations.append("\(context): contains placeholder token '\(token)'")
            }
        }

        let xcodePlaceholder = try NSRegularExpression(pattern: "<" + "#[^#]+#" + ">")
        if xcodePlaceholder.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            violations.append("\(context): contains Xcode editor placeholder token")
        }

        for pathMarker in privatePathSubstrings {
            if text.contains(pathMarker) {
                violations.append("\(context): contains private local machine path '\(pathMarker)'")
            }
        }

        return violations
    }

    /// Strict cross-platform parser for `.strings` files (`"key" = "value";`),
    /// avoiding macOS-vs-Linux differences in OpenStep plist parsing.
    private static func parseStringsFile(_ content: String, file: String) throws -> [String: String] {
        let stripped = stripCommentsAndDebugBranches(content)
        let chars = Array(stripped)
        let n = chars.count
        var i = 0
        var entries: [String: String] = [:]

        func skipWhitespace() {
            while i < n, chars[i].isWhitespace { i += 1 }
        }

        func readQuotedString() throws -> String {
            guard i < n, chars[i] == "\"" else {
                throw NSError(domain: "StringsParser", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "\(file): expected '\"' at index \(i)",
                ])
            }
            i += 1
            var value = ""
            while i < n {
                let c = chars[i]
                i += 1
                if c == "\\" {
                    guard i < n else {
                        throw NSError(domain: "StringsParser", code: 2, userInfo: [
                            NSLocalizedDescriptionKey: "\(file): unterminated escape sequence",
                        ])
                    }
                    let esc = chars[i]
                    i += 1
                    switch esc {
                    case "n": value.append("\n")
                    case "r": value.append("\r")
                    case "t": value.append("\t")
                    case "\"": value.append("\"")
                    case "\\": value.append("\\")
                    default: value.append(esc)
                    }
                } else if c == "\"" {
                    return value
                } else {
                    value.append(c)
                }
            }
            throw NSError(domain: "StringsParser", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "\(file): unterminated string literal",
            ])
        }

        while true {
            skipWhitespace()
            if i >= n { break }
            let key = try readQuotedString()
            skipWhitespace()
            guard i < n, chars[i] == "=" else {
                throw NSError(domain: "StringsParser", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "\(file): expected '=' after key '\(key)'",
                ])
            }
            i += 1
            skipWhitespace()
            let value = try readQuotedString()
            skipWhitespace()
            guard i < n, chars[i] == ";" else {
                throw NSError(domain: "StringsParser", code: 5, userInfo: [
                    NSLocalizedDescriptionKey: "\(file): expected ';' after value for '\(key)'",
                ])
            }
            i += 1
            if entries[key] != nil {
                throw NSError(domain: "StringsParser", code: 6, userInfo: [
                    NSLocalizedDescriptionKey: "\(file): duplicate key '\(key)'",
                ])
            }
            entries[key] = value
        }

        return entries
    }

    private static func extractInfoPlistKeysFromProjectSpec(_ yaml: String) -> [(key: String, value: String)] {
        let lines = yaml.components(separatedBy: .newlines)
        var results: [(key: String, value: String)] = []
        var idx = 0
        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("INFOPLIST_KEY_"), let colon = trimmed.firstIndex(of: ":") {
                let key = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: "INFOPLIST_KEY_".count)..<colon])
                var rawValue = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if rawValue == ">-" || rawValue == ">" || rawValue == "|-" || rawValue == "|" {
                    let baseIndent = line.prefix(while: { $0 == " " }).count
                    var folded: [String] = []
                    idx += 1
                    while idx < lines.count {
                        let nextLine = lines[idx]
                        let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                        if nextTrimmed.isEmpty {
                            idx += 1
                            continue
                        }
                        let nextIndent = nextLine.prefix(while: { $0 == " " }).count
                        if nextIndent <= baseIndent { break }
                        folded.append(nextTrimmed)
                        idx += 1
                    }
                    rawValue = folded.joined(separator: " ")
                    results.append((key, rawValue))
                    continue
                }
                if rawValue.hasPrefix("\""), rawValue.hasSuffix("\""), rawValue.count >= 2 {
                    rawValue = String(rawValue.dropFirst().dropLast())
                }
                results.append((key, rawValue))
            }
            idx += 1
        }
        return results
    }

    private func inspectPlistObject(
        _ value: Any,
        path: String,
        violations: inout [String]
    ) throws {
        if let stringValue = value as? String {
            violations.append(contentsOf: try Self.findHygieneViolations(in: stringValue, context: path))
        } else if let array = value as? [Any] {
            for (index, element) in array.enumerated() {
                try inspectPlistObject(element, path: "\(path)[\(index)]", violations: &violations)
            }
        } else if let dict = value as? [String: Any] {
            for key in dict.keys.sorted() {
                let entryPath = "\(path).\(key)"
                if key == "CFBundleDisplayName" || (key.hasPrefix("NS") && key.hasSuffix("UsageDescription")) {
                    let text = (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if text.isEmpty {
                        violations.append("\(entryPath): required Info.plist string key is empty")
                    }
                }
                if let nested = dict[key] {
                    try inspectPlistObject(nested, path: entryPath, violations: &violations)
                }
            }
        }
    }

    private func inspectStringCatalogLocalization(
        _ object: Any,
        context: String,
        keyIsNonEmpty: Bool,
        violations: inout [String]
    ) throws {
        guard let dict = object as? [String: Any] else { return }
        if let unit = dict["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            if keyIsNonEmpty && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                violations.append("\(context): empty localized string value")
            }
            violations.append(contentsOf: try Self.findHygieneViolations(in: value, context: context))
        }
        if let variations = dict["variations"] as? [String: Any] {
            for varKind in variations.keys.sorted() {
                if let branches = variations[varKind] as? [String: Any] {
                    for branch in branches.keys.sorted() {
                        try inspectStringCatalogLocalization(
                            branches[branch] as Any,
                            context: "\(context).variations.\(varKind).\(branch)",
                            keyIsNonEmpty: keyIsNonEmpty,
                            violations: &violations
                        )
                    }
                }
            }
        }
    }

    /// Checks every `Info.plist` and `RailwayGameApp/project.yml` for valid
    /// structure, zero placeholder tokens, zero private local paths, export
    /// compliance declaration, and non-empty `CFBundleDisplayName` and
    /// `NS*UsageDescription` values.
    func testAllInfoPlistsAndProjectSpecPassSubmissionHygiene() throws {
        let infoPlists = try findInfoPlists()
        let relPaths = infoPlists.map(relativePath)
        XCTAssertTrue(relPaths.contains("RailwayGameApp/Info.plist"), "Missing main app Info.plist")
        XCTAssertTrue(relPaths.contains("RailwayGameApp/MapPackDownloader/Info.plist"), "Missing extension Info.plist")

        var violations: [String] = []
        for url in infoPlists {
            let rel = relativePath(url)
            let data = try Data(contentsOf: url)
            let rawText = try String(contentsOf: url, encoding: .utf8)
            violations.append(contentsOf: try Self.findHygieneViolations(in: rawText, context: rel))

            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            let dict = try XCTUnwrap(plist as? [String: Any], "\(rel) root must be a dictionary")
            try inspectPlistObject(dict, path: rel, violations: &violations)

            if rel == "RailwayGameApp/Info.plist" {
                let rawExport = try XCTUnwrap(dict["ITSAppUsesNonExemptEncryption"], "\(rel) lacks ITSAppUsesNonExemptEncryption")
                XCTAssertTrue(Self.isStrictBoolean(rawExport), "\(rel) ITSAppUsesNonExemptEncryption must be a Boolean")
            } else if rel == "RailwayGameApp/MapPackDownloader/Info.plist" {
                let attrs = try XCTUnwrap(dict["EXAppExtensionAttributes"] as? [String: Any])
                let point = try XCTUnwrap(attrs["EXExtensionPointIdentifier"] as? String)
                XCTAssertFalse(point.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        let projectYML = try readText("RailwayGameApp/project.yml")
        violations.append(contentsOf: try Self.findHygieneViolations(in: projectYML, context: "RailwayGameApp/project.yml"))

        let generatedKeys = Self.extractInfoPlistKeysFromProjectSpec(projectYML)
        let displayNames = generatedKeys.filter { $0.key == "CFBundleDisplayName" }
        XCTAssertGreaterThanOrEqual(
            displayNames.count,
            2,
            "Expected INFOPLIST_KEY_CFBundleDisplayName for both app and extension targets"
        )
        for entry in displayNames {
            XCTAssertFalse(
                entry.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "INFOPLIST_KEY_CFBundleDisplayName must not be empty"
            )
            violations.append(
                contentsOf: try Self.findHygieneViolations(
                    in: entry.value,
                    context: "project.yml INFOPLIST_KEY_CFBundleDisplayName"
                )
            )
        }

        let usageDescriptions = generatedKeys.filter { $0.key.hasPrefix("NS") && $0.key.hasSuffix("UsageDescription") }
        let usageKeySet = Set(usageDescriptions.map(\.key))
        XCTAssertTrue(usageKeySet.contains("NSLocationWhenInUseUsageDescription"))
        XCTAssertTrue(usageKeySet.contains("NSPhotoLibraryAddUsageDescription"))
        for entry in usageDescriptions {
            let trimmed = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertGreaterThanOrEqual(
                trimmed.count,
                10,
                "INFOPLIST_KEY_\(entry.key) is empty or too brief to pass App Review: '\(entry.value)'"
            )
            violations.append(
                contentsOf: try Self.findHygieneViolations(
                    in: entry.value,
                    context: "project.yml INFOPLIST_KEY_\(entry.key)"
                )
            )
        }

        let versionRegex = try NSRegularExpression(pattern: #"(?m)^\s*MARKETING_VERSION:\s*"?(\d+\.\d+(?:\.\d+)?)"?\s*$"#)
        XCTAssertNotNil(
            versionRegex.firstMatch(in: projectYML, range: NSRange(projectYML.startIndex..., in: projectYML)),
            "project.yml must define a valid semantic MARKETING_VERSION"
        )
        let buildRegex = try NSRegularExpression(pattern: #"(?m)^\s*CURRENT_PROJECT_VERSION:\s*"?([1-9]\d*)"?\s*$"#)
        XCTAssertNotNil(
            buildRegex.firstMatch(in: projectYML, range: NSRange(projectYML.startIndex..., in: projectYML)),
            "project.yml must define a positive integer CURRENT_PROJECT_VERSION"
        )

        XCTAssertEqual(violations, [], "Info.plist / project.yml hygiene violations:\n\(violations.joined(separator: "\n"))")
    }

    /// Checks every `*.lproj/InfoPlist.strings` for valid syntax, no duplicate
    /// keys, non-empty `CFBundleDisplayName`, complete coverage of every
    /// `NS*UsageDescription` declared in `project.yml`, and zero placeholders or
    /// private local paths.
    func testAllLocalizedInfoPlistStringsHaveCompleteDisplayNameAndUsageDescriptions() throws {
        let projectYML = try readText("RailwayGameApp/project.yml")
        let requiredUsageKeys = Set(
            Self.extractInfoPlistKeysFromProjectSpec(projectYML)
                .map(\.key)
                .filter { $0.hasPrefix("NS") && $0.hasSuffix("UsageDescription") }
        )
        XCTAssertFalse(requiredUsageKeys.isEmpty)

        let fm = FileManager.default
        let resourcesDir = Self.appRoot.appendingPathComponent("Resources")
        let enumerator = try XCTUnwrap(
            fm.enumerator(at: resourcesDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        )
        var infoPlistStringsFiles: [URL] = []
        for case let url as URL in enumerator where url.lastPathComponent == "InfoPlist.strings" {
            infoPlistStringsFiles.append(url)
        }
        infoPlistStringsFiles.sort { $0.path < $1.path }

        let locales = Set(infoPlistStringsFiles.map { $0.deletingLastPathComponent().lastPathComponent })
        XCTAssertTrue(locales.isSuperset(of: ["en.lproj", "zh-Hant.lproj", "ja.lproj"]), "Found locales: \(locales)")

        var violations: [String] = []
        for url in infoPlistStringsFiles {
            let rel = relativePath(url)
            let raw = try String(contentsOf: url, encoding: .utf8)
            violations.append(contentsOf: try Self.findHygieneViolations(in: raw, context: rel))

            let entries = try Self.parseStringsFile(raw, file: rel)
            let displayName = entries["CFBundleDisplayName"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            XCTAssertFalse(displayName.isEmpty, "\(rel) is missing non-empty CFBundleDisplayName")

            for usageKey in requiredUsageKeys.sorted() {
                let description = entries[usageKey]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                XCTAssertGreaterThanOrEqual(
                    description.count,
                    10,
                    "\(rel) is missing or has overly brief \(usageKey): '\(description)'"
                )
            }

            for (key, value) in entries {
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    violations.append("\(rel): key '\(key)' has empty value")
                }
            }
        }

        XCTAssertEqual(violations, [], "InfoPlist.strings violations:\n\(violations.joined(separator: "\n"))")
    }

    /// Scans every `.xcstrings` String Catalog under `RailwayGameApp/` for valid
    /// JSON, non-empty localized values, zero placeholders, and zero private
    /// local machine paths.
    func testLocalizableStringCatalogsHaveNoPlaceholdersLocalPathsOrEmptyValues() throws {
        let fm = FileManager.default
        let enumerator = try XCTUnwrap(
            fm.enumerator(at: Self.appRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        )
        var catalogs: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "xcstrings" {
            catalogs.append(url)
        }
        catalogs.sort { $0.path < $1.path }

        XCTAssertTrue(
            catalogs.contains(where: { relativePath($0) == "RailwayGameApp/Resources/Localizable.xcstrings" }),
            "Missing RailwayGameApp/Resources/Localizable.xcstrings"
        )

        var violations: [String] = []
        for catalogURL in catalogs {
            let rel = relativePath(catalogURL)
            let data = try Data(contentsOf: catalogURL)
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data) as? [String: Any],
                "\(rel) must be a JSON object"
            )
            let sourceLang = try XCTUnwrap(json["sourceLanguage"] as? String)
            XCTAssertFalse(sourceLang.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(rel) lacks sourceLanguage")

            let strings = try XCTUnwrap(json["strings"] as? [String: Any], "\(rel) lacks strings dictionary")
            XCTAssertGreaterThan(strings.count, 100, "\(rel) unexpectedly has too few string entries")

            for key in strings.keys.sorted() {
                violations.append(contentsOf: try Self.findHygieneViolations(in: key, context: "\(rel) key[\(key)]"))
                guard let entry = strings[key] as? [String: Any] else { continue }
                if let comment = entry["comment"] as? String {
                    violations.append(contentsOf: try Self.findHygieneViolations(in: comment, context: "\(rel) comment[\(key)]"))
                }
                guard let localizations = entry["localizations"] as? [String: Any] else { continue }
                let nonEmptyKey = !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                for lang in localizations.keys.sorted() {
                    try inspectStringCatalogLocalization(
                        localizations[lang] as Any,
                        context: "\(rel)[\(key)][\(lang)]",
                        keyIsNonEmpty: nonEmptyKey,
                        violations: &violations
                    )
                }
            }
        }

        XCTAssertEqual(violations, [], "Localizable.xcstrings hygiene violations:\n\(violations.joined(separator: "\n"))")
    }

    func testSubmissionHygieneScannerCatchesPlaceholdersLocalPathsAndEmptyPermissions() throws {
        let dirtySample = [
            "TO" + "DO: fill permission copy",
            "FIX" + "ME later",
            "apiKey = YOUR_" + "KEY",
            "<" + "#Enter description#" + ">",
            "file at /" + "Users/dev/secret.txt",
            "linux path /" + "home/runner/workspace",
        ].joined(separator: "\n")

        let found = try Self.findHygieneViolations(in: dirtySample, context: "synthetic")
        XCTAssertTrue(found.contains(where: { $0.contains("TO" + "DO") }), "\(found)")
        XCTAssertTrue(found.contains(where: { $0.contains("FIX" + "ME") }), "\(found)")
        XCTAssertTrue(found.contains(where: { $0.contains("YOUR_" + "KEY") }), "\(found)")
        XCTAssertTrue(found.contains(where: { $0.contains("Xcode editor placeholder") }), "\(found)")
        XCTAssertTrue(found.contains(where: { $0.contains("/" + "Users/") }), "\(found)")
        XCTAssertTrue(found.contains(where: { $0.contains("/" + "home/") }), "\(found)")

        // Ensure normal words do not false-positive.
        let cleanSample = "Automatic doors open smoothly; photograph your keyframe at the station."
        XCTAssertEqual(try Self.findHygieneViolations(in: cleanSample, context: "clean"), [])

        // Ensure empty Info.plist display name & permission descriptions are rejected.
        var plistViolations: [String] = []
        let badPlist: [String: Any] = [
            "CFBundleDisplayName": "   ",
            "NSLocationWhenInUseUsageDescription": "",
        ]
        try inspectPlistObject(badPlist, path: "SyntheticInfo.plist", violations: &plistViolations)
        XCTAssertEqual(plistViolations.count, 2, "\(plistViolations)")

        // Ensure .strings parser rejects duplicate keys and parses escaped quotes.
        let dupStrings = """
        "CFBundleDisplayName" = "First";
        "CFBundleDisplayName" = "Second";
        """
        XCTAssertThrowsError(try Self.parseStringsFile(dupStrings, file: "dup.strings"))

        let validStrings = """
        /* Localized name */
        "CFBundleDisplayName" = "Railway \\"Express\\"";
        // Permission description
        "NSPhotoLibraryAddUsageDescription" = "Saves your railway photo to Photos.";
        """
        let parsed = try Self.parseStringsFile(validStrings, file: "valid.strings")
        XCTAssertEqual(parsed["CFBundleDisplayName"], "Railway \"Express\"")
        XCTAssertEqual(parsed["NSPhotoLibraryAddUsageDescription"], "Saves your railway photo to Photos.")
    }

    // MARK: - 5. Decision 2408: What the App Must Not Carry

    /// Every shipped file under `folders` whose extension is one of
    /// `extensions`, sorted; the UI tests are no part of the app.
    private func shippedFiles(in folders: [String], extensions: Set<String>) throws -> [URL] {
        var files: [URL] = []
        for folder in folders {
            let base = Self.root.appendingPathComponent(folder)
            let enumerator = try XCTUnwrap(
                FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            )
            for case let url as URL in enumerator where extensions.contains(url.pathExtension) {
                if !relativePath(url).hasPrefix("RailwayGameApp/UITests/") { files.append(url) }
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Those of `tokens` that `data` holds, looked for as bytes: the app's
    /// text files are some 170 MB.
    private static func tokens(_ tokens: [String], in data: Data) -> [String] {
        tokens.filter { data.range(of: Data($0.utf8)) != nil }
    }

    /// On-demand resources, which iOS 27 no longer serves: the maps come by
    /// Background Assets (decision 1118).
    private static let onDemandResourceTokens = [
        "NSBundleResourceRequest", "ON_DEMAND_RESOURCES", "onDemandResources", "on-demand-resource-tags",
        "beginAccessingResources", "KnownAssetTags", "ASSET_TAGS", "assetTags",
        "ON_DEMAND_INSTALL_TAGS", "EMBED_ASSET_PACKS_IN_PRODUCT_BUNDLE",
    ]

    private static func findOnDemandResources(in data: Data, context: String) -> [String] {
        var found = tokens(onDemandResourceTokens, in: data)
        // A comment that says why there are none is no use of them.
        if !found.isEmpty, context.hasSuffix(".swift"), let text = String(data: data, encoding: .utf8) {
            found = tokens(found, in: Data(stripCommentsAndDebugBranches(text).utf8))
        }
        return found.map { "\(context): uses on-demand resources ('\($0)')" }
    }

    func testNothingUsesOnDemandResources() throws {
        var files = try shippedFiles(in: ["RailwayGameApp", "Sources"], extensions: ["swift", "plist", "yml", "pbxproj"])
        // Asset catalogs name their tags in `Contents.json`.
        files += try shippedFiles(in: ["RailwayGameApp"], extensions: ["json"]).filter { $0.lastPathComponent == "Contents.json" }
        XCTAssertGreaterThan(files.count, 500)
        let found = try files.flatMap { Self.findOnDemandResources(in: try Data(contentsOf: $0, options: .mappedIfSafe), context: relativePath($0)) }
        XCTAssertEqual(found, [], "On-demand resources:\n\(found.joined(separator: "\n"))")
        XCTAssertTrue(
            try readText("RailwayGameApp/App/MapPackDownloader.swift").contains("import BackgroundAssets"),
            "the maps come by Background Assets"
        )
    }

    /// The required-reason API categories and what in the source uses each.
    private static let requiredReasonAPIUses: [(category: String, tokens: [String])] = [
        ("NSPrivacyAccessedAPICategoryFileTimestamp", [
            "creationDate", "modificationDate", "ModificationDate", "getattrlist", "fstatat", "lstat(", "fstat(",
        ]),
        ("NSPrivacyAccessedAPICategorySystemBootTime", ["systemUptime", "mach_absolute_time", "CACurrentMediaTime"]),
        ("NSPrivacyAccessedAPICategoryDiskSpace", [
            "volumeAvailableCapacity", "volumeTotalCapacity", "systemFreeSize", ".systemSize", "statfs(", "statvfs(",
        ]),
        ("NSPrivacyAccessedAPICategoryActiveKeyboards", ["activeInputModes"]),
        ("NSPrivacyAccessedAPICategoryUserDefaults", ["UserDefaults", "@AppStorage"]),
    ]

    /// The categories `source` uses, its comments and debug branches aside.
    private static func requiredReasonCategories(in source: String) -> Set<String> {
        let shipped = Data(stripCommentsAndDebugBranches(source).utf8)
        return Set(requiredReasonAPIUses.filter { !tokens($0.tokens, in: shipped).isEmpty }.map(\.category))
    }

    /// What is wrong between the categories the app `uses` and those its
    /// manifest declares.
    private static func privacyManifestGaps(manifest data: Data, uses: Set<String>) throws -> [String] {
        let declared = Set(try PropertyListDecoder().decode(PrivacyManifestSchema.self, from: data).accessedAPITypes.map(\.type))
        return uses.subtracting(declared).sorted().map { "used but not declared: \($0)" }
            + declared.subtracting(uses).sorted().map { "declared but not used: \($0)" }
    }

    /// The manifest names each category the shipped code uses, and no other:
    /// four, each for the reasons its comment gives.
    func testThePrivacyManifestNamesEveryRequiredReasonAPITheAppUses() throws {
        let all = Self.requiredReasonAPIUses.flatMap(\.tokens)
        var uses: Set<String> = []
        for url in try shippedFiles(in: ["RailwayGameApp/App", "RailwayGameApp/Views", "Sources"], extensions: ["swift", "c", "h", "m", "mm"]) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe), found = Self.tokens(all, in: data)
            // One use of each is enough to look for: the source is parsed
            // only where it may tell of another.
            guard Self.requiredReasonAPIUses.contains(where: { !uses.contains($0.category) && !Set($0.tokens).isDisjoint(with: found) }) else { continue }
            uses.formUnion(Self.requiredReasonCategories(in: String(decoding: data, as: UTF8.self)))
        }
        let manifest = try Data(contentsOf: Self.appRoot.appendingPathComponent("Resources/PrivacyInfo.xcprivacy"))
        XCTAssertEqual(try Self.privacyManifestGaps(manifest: manifest, uses: uses), [])
        let reasons = Dictionary(uniqueKeysWithValues: try PropertyListDecoder().decode(PrivacyManifestSchema.self, from: manifest)
            .accessedAPITypes.map { ($0.type, Set($0.reasons)) })
        XCTAssertEqual(reasons, [
            "NSPrivacyAccessedAPICategoryDiskSpace": ["85F4.1", "E174.1"],
            "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"],
            "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1"],
            "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1", "3D61.1"],
        ])
    }

    /// Paths of someone's own computer in `data`, not a part of a web
    /// address (`example.org/home/`).
    private static func findPrivatePaths(in data: Data, context: String) -> [String] {
        privatePathSubstrings.filter { marker in
            var from = data.startIndex
            while let hit = data.range(of: Data(marker.utf8), in: from..<data.endIndex) {
                let before = hit.lowerBound == data.startIndex ? nil : data[hit.lowerBound - 1]
                let isPartOfAnAddress = before.map { byte in
                    (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte == 0x2D || byte == 0x2E
                } ?? false
                if !isPartOfAnAddress { return true }
                from = hit.upperBound
            }
            return false
        }.map { "\(context): contains private local machine path '\($0)'" }
    }

    func testNoShippedFileNamesAPathOnSomeonesComputer() throws {
        let files = try shippedFiles(in: ["RailwayGameApp", "Sources"], extensions: [
            "swift", "c", "h", "metal", "json", "geojson", "plist", "strings", "xcstrings", "xcprivacy", "storekit", "yml", "txt", "md", "pbxproj",
        ])
        XCTAssertGreaterThan(files.count, 1_000)
        let found = try files.flatMap { Self.findPrivatePaths(in: try Data(contentsOf: $0, options: .mappedIfSafe), context: relativePath($0)) }
        XCTAssertEqual(found, [], "Private paths:\n\(found.joined(separator: "\n"))")
    }

    // MARK: - 6. Decision 2408: Whose Taiwan's 3D Buildings Are

    /// Taiwan's 3D buildings are the game's own models. Japan's 3D city
    /// models (Project PLATEAU) are of Japan's maps alone, whose credits
    /// must name them; the National Land Surveying and Mapping Center is
    /// credited for railway lines alone, never for a building.
    ///
    /// `ofTaiwan`: `text` is about Taiwan whether it says so or not.
    private static func findTaiwanSourceClaims(in text: String, ofTaiwan: Bool, context: String) -> [String] {
        func names(_ words: [String]) -> Bool { words.contains { text.range(of: $0, options: .caseInsensitive) != nil } }
        var found: [String] = []
        let isOfTaiwan = ofTaiwan || names(["Taiwan", "Taipei", "Taichung", "Tainan", "Kaohsiung", "台灣", "臺灣", "台湾", "台北", "臺北", "台中", "臺中", "台南", "臺南", "高雄"])
        // The project's name, not a plateau of land.
        if isOfTaiwan, text.contains("PLATEAU") {
            found.append("\(context): says Taiwan's are PLATEAU's: \(text.prefix(120))")
        }
        if names(["NLSC", "National Land Surveying and Mapping", "國土測繪", "国土測絵"]),
           names(["building", "3D", "white model", "landmark", "建物", "建築", "白模", "模型", "地標", "モデル", "ランドマーク"]) {
            found.append("\(context): says a building is the National Land Surveying and Mapping Center's: \(text.prefix(120))")
        }
        return found
    }

    func testTaiwansBuildingsAreCreditedToNoGovernment() throws {
        var found: [String] = [], plateau: Set<String> = []
        let taiwan = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.04, longitudeDegrees: 121.51))
        let japan = try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.59, longitudeDegrees: 130.42))
        for language in DisplayLanguage.allCases {
            let own = Set(DataSourceCredits.taiwanSections(in: language).map(\.id))
            for section in DataSourceCredits.sections(in: language) {
                for credit in section.credits {
                    for text in [credit.title, credit.detail, credit.notice] + credit.links.map(\.title) {
                        if text.contains("PLATEAU") { plateau.insert(section.id) }
                        found += Self.findTaiwanSourceClaims(in: text, ofTaiwan: own.contains(section.id), context: "\(section.id)/\(credit.id) \(language)")
                    }
                }
            }
            found += Self.findTaiwanSourceClaims(in: DataSourceCredits.map3DPhoto(at: taiwan, in: language), ofTaiwan: true, context: "map3DPhoto \(language)")
            // Where the name belongs it stays.
            XCTAssertTrue(DataSourceCredits.map3DPhoto(at: japan, in: language).contains("PLATEAU"))
        }
        XCTAssertEqual(plateau.count, 2, "Japan's two maps credit PLATEAU: \(plateau.sorted())")

        // And whatever else the app says: every line of code that names
        // either, comments aside.
        for url in try shippedFiles(in: ["RailwayGameApp", "Sources/GamePresentation", "Sources/GameCore"], extensions: ["swift", "xcstrings", "strings"]) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard !Self.tokens(["PLATEAU", "NLSC", "National Land Surveying", "國土測繪", "国土測絵"], in: data).isEmpty else { continue }
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                let line = line.trimmingCharacters(in: .whitespaces)
                if !line.hasPrefix("//") { found += Self.findTaiwanSourceClaims(in: line, ofTaiwan: false, context: relativePath(url)) }
            }
        }
        XCTAssertEqual(found, [], "Taiwan's 3D buildings credited to a government:\n\(found.joined(separator: "\n"))")
    }

    // MARK: - 7. Decision 2408: Each Guard Stops a Breach

    func testTheGuardsOfDecision2408StopABreach() throws {
        func bytes(_ text: String) -> Data { Data(text.utf8) }
        XCTAssertEqual(Self.findOnDemandResources(in: bytes("let request = NSBundleResourceRequest(tags: [\"kansai\"])"), context: "Bad.swift").count, 1)
        XCTAssertEqual(Self.findOnDemandResources(in: bytes("ENABLE_ON_DEMAND_RESOURCES = YES;"), context: "project.pbxproj").count, 1)
        XCTAssertEqual(Self.findOnDemandResources(in: bytes("// NSBundleResourceRequest is gone.\nlet x = 1"), context: "Good.swift"), [])

        for (use, category) in [
            ("let at = attributes[.modificationDate]", "FileTimestamp"), ("let now = ProcessInfo.processInfo.systemUptime", "SystemBootTime"),
            ("let left = attributes[.systemFreeSize]", "DiskSpace"), ("let modes = UITextInputMode.activeInputModes", "ActiveKeyboards"),
            ("@AppStorage(\"sound\") var sound = true", "UserDefaults"),
        ] {
            XCTAssertEqual(Self.requiredReasonCategories(in: use), ["NSPrivacyAccessedAPICategory" + category])
            XCTAssertEqual(Self.requiredReasonCategories(in: "// " + use), [])
        }
        let manifest = bytes("""
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict>
            <key>NSPrivacyTracking</key><false/>
            <key>NSPrivacyTrackingDomains</key><array/>
            <key>NSPrivacyCollectedDataTypes</key><array/>
            <key>NSPrivacyAccessedAPITypes</key>
            <array><dict>
                <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryUserDefaults</string>
                <key>NSPrivacyAccessedAPITypeReasons</key><array><string>CA92.1</string></array>
            </dict></array>
        </dict></plist>
        """)
        let defaults = "NSPrivacyAccessedAPICategoryUserDefaults", disk = "NSPrivacyAccessedAPICategoryDiskSpace"
        XCTAssertEqual(try Self.privacyManifestGaps(manifest: manifest, uses: [defaults]), [])
        XCTAssertEqual(try Self.privacyManifestGaps(manifest: manifest, uses: [defaults, disk]), ["used but not declared: \(disk)"])
        XCTAssertEqual(try Self.privacyManifestGaps(manifest: manifest, uses: []), ["declared but not used: \(defaults)"])

        for path in ["/" + "Users/someone/model.glb", "file:///" + "home/someone/x", "\"/" + "Volumes/Disk/x\""] {
            XCTAssertEqual(Self.findPrivatePaths(in: bytes(path), context: "bad").count, 1, path)
        }
        XCTAssertEqual(Self.findPrivatePaths(in: bytes("https://example.org/" + "home/page"), context: "good"), [])

        for claim in ["Taiwan's buildings: Project PLATEAU", "臺北的白模取自 PLATEAU", "Buildings by the National Land Surveying and Mapping Center",
                      "台灣 3D 建物白模：內政部國土測繪中心", "NLSC 3D building models"] {
            XCTAssertEqual(Self.findTaiwanSourceClaims(in: claim, ofTaiwan: false, context: "bad").count, 1, claim)
        }
        XCTAssertEqual(Self.findTaiwanSourceClaims(in: "© OpenStreetMap · PLATEAU", ofTaiwan: true, context: "bad").count, 1)
        for fair in ["Project PLATEAU: Osaka City (2025)", "Taiwan's Linkou plateau", "內政部國土測繪中心 2026 年臺灣鐵路、高速鐵路、捷運"] {
            XCTAssertEqual(Self.findTaiwanSourceClaims(in: fair, ofTaiwan: false, context: "good"), [], fair)
        }
    }

    // MARK: - 8. Decision 2587: No Other Mobile Platform (Guideline 2.3.10)

    /// The lines of `text` that name another mobile platform or its store.
    /// Chinese and Japanese put no space before a Latin word, so a word's
    /// start is told by the letter before it, not by `\b`.
    private static func findOtherPlatforms(in text: String, context: String) -> [String] {
        let names = #"android|安卓|アンドロイド|google\s*play|(?<![a-z])play\s*store"#
        func isNamed<T: StringProtocol>(in text: T) -> Bool { text.range(of: names, options: [.regularExpression, .caseInsensitive]) != nil }
        // The whole first: nearly every file names none.
        guard isNamed(in: text) else { return [] }
        return text.split(whereSeparator: \.isNewline)
            .filter { isNamed(in: $0) }
            .map { "\(context): \($0.trimmingCharacters(in: .whitespaces).prefix(200))" }
    }

    /// The "What's New" card lists every release, so each line counts, in
    /// each language, and so do those waiting for the next release.
    func testTheReleaseNotesNameNoOtherPlatform() throws {
        XCTAssertFalse(WhatsNew.entries.isEmpty)
        var found: [String] = []
        for entry in WhatsNew.entries {
            for line in entry.items + entry.fixes {
                for language in DisplayLanguage.allCases {
                    found += Self.findOtherPlatforms(in: line.text(in: language), context: "WhatsNew \(entry.id) \(language)")
                }
            }
        }
        for url in try shippedFiles(in: ["Sources/GamePresentation/WhatsNewNext"], extensions: ["txt"]) {
            found += Self.findOtherPlatforms(in: try String(contentsOf: url, encoding: .utf8), context: relativePath(url))
        }
        XCTAssertEqual(found, [], "Guideline 2.3.10, other platforms named:\n\(found.joined(separator: "\n"))")
    }

    /// The rest of what the app says: its string catalogs and `.strings`
    /// files (a catalog's `comment` is the translator's, never shown), and
    /// every string literal of its code, the Japanese table's among them.
    func testNoTextOfTheAppNamesAnotherPlatform() throws {
        let strings = try shippedFiles(in: ["RailwayGameApp"], extensions: ["xcstrings", "strings"])
        XCTAssertTrue(strings.contains { relativePath($0) == "RailwayGameApp/Resources/Localizable.xcstrings" })
        var found: [String] = []
        for url in strings {
            let shown = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("\"comment\"") }
            found += Self.findOtherPlatforms(in: shown.joined(separator: "\n"), context: relativePath(url))
        }
        let sources = try shippedFiles(in: ["RailwayGameApp", "Sources/GamePresentation", "Sources/GameCore"], extensions: ["swift"])
        XCTAssertGreaterThan(sources.count, 500)
        for url in sources {
            // Parsed only where the plain text has a name at all.
            let source = try String(contentsOf: url, encoding: .utf8)
            guard !Self.findOtherPlatforms(in: source, context: "").isEmpty else { continue }
            for literal in Self.extractStringLiterals(from: Self.stripCommentsAndDebugBranches(source)) {
                found += Self.findOtherPlatforms(in: literal, context: relativePath(url))
            }
        }
        XCTAssertEqual(found, [], "Guideline 2.3.10, other platforms named:\n\(found.joined(separator: "\n"))")
    }

    func testTheOtherPlatformGuardStopsABreach() {
        for breach in ["On Android, a station can now have shops.", "ANDROID 版可以開店了", "也能在Google Play下載", "到Play Store更新", "アンドロイド版", "安卓版"] {
            XCTAssertEqual(Self.findOtherPlatforms(in: "ok\n" + breach, context: "bad").count, 1, breach)
        }
        for fair in ["Display stores", "App Store", "Your other iPhone or iPad"] {
            XCTAssertEqual(Self.findOtherPlatforms(in: fair, context: "good"), [], fair)
        }
        // A literal in the code counts, a comment does not.
        let source = "// Android's is elsewhere.\nlet title = \"On Android\"\n"
        let literals = Self.extractStringLiterals(from: Self.stripCommentsAndDebugBranches(source))
        XCTAssertEqual(literals.flatMap { Self.findOtherPlatforms(in: $0, context: "code") }, ["code: On Android"])
    }

    // MARK: - Helpers

    private func readText(_ relativePath: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func relativePath(_ url: URL) -> String {
        let rootPath = Self.root.standardizedFileURL.path
        let targetPath = url.standardizedFileURL.path
        if targetPath.hasPrefix(rootPath + "/") {
            return String(targetPath.dropFirst(rootPath.count + 1))
        }
        return targetPath
    }

    private func findInfoPlists() throws -> [URL] {
        let fm = FileManager.default
        let enumerator = try XCTUnwrap(
            fm.enumerator(at: Self.appRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        )
        var plists: [URL] = []
        for case let url as URL in enumerator {
            if url.path.contains(".xcodeproj/") { continue }
            if url.lastPathComponent.hasSuffix("Info.plist") {
                plists.append(url)
            }
        }
        return plists.sorted { $0.path < $1.path }
    }
}
