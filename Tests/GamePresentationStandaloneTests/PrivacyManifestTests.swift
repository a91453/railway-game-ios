import Foundation
import XCTest

/// Decision 1361. GameBrandTests checks the reasons under each category.
/// Check the other direction too, including categories we don't use yet.
final class PrivacyManifestTests: XCTestCase {
    private let categories = [
        "UserDefaults": ["UserDefaults", "NSUserDefaults", "AppStorage"],
        "SystemBootTime": ["systemUptime", "mach_absolute_time", "CACurrentMediaTime"],
        "FileTimestamp": [
            "creationDate", "creationDateKey", "modificationDate", "fileModificationDate",
            "contentModificationDate", "contentModificationDateKey", "attributeModificationDateKey",
            "stat", "fstat", "fstatat", "lstat", "getattrlist", "getattrlistat", "getattrlistbulk", "fgetattrlist",
        ],
        "DiskSpace": [
            "volumeAvailableCapacity", "volumeAvailableCapacityKey", "volumeTotalCapacity", "volumeTotalCapacityKey",
            "volumeAvailableCapacityForImportantUsage", "volumeAvailableCapacityForImportantUsageKey",
            "volumeAvailableCapacityForOpportunisticUsage", "volumeAvailableCapacityForOpportunisticUsageKey",
            "systemFreeSize", "systemSize", "statfs", "fstatfs", "statvfs", "fstatvfs",
        ],
        "ActiveKeyboards": ["activeInputModes"],
    ]

    func testReleaseSourcesDeclareRequiredAPIUsage() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/PrivacyInfo.xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        let entries = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let declared = Set(entries.compactMap { row -> String? in
            guard let reasons = row["NSPrivacyAccessedAPITypeReasons"] as? [String], !reasons.isEmpty else { return nil }
            return row["NSPrivacyAccessedAPIType"] as? String
        })
        let names = categories.values.flatMap { $0 }.filter { $0 != "stat" }.joined(separator: "|")
        // The inspector also has a stat(title, value) view. Only count the
        // system call with an output buffer (or a qualified Darwin.stat).
        let api = try NSRegularExpression(pattern: #"\b("# + names + #"|(?<=Darwin\.)stat|stat(?=\s*\([^,]*,\s*&))\b"#)
        for folder in ["RailwayGameApp", "Sources"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles], errorHandler: { _, error in
                    XCTFail("Could not scan sources: \(error)")
                    return false
                }
            ))
            var scanned = 0
            for case let url as URL in files where url.pathExtension == "swift" {
                guard !url.pathComponents.dropFirst(root.pathComponents.count).contains(where: { $0.hasSuffix("Tests") }),
                      !url.lastPathComponent.hasSuffix("Tests.swift") else { continue }
                scanned += 1
                let source = try String(contentsOf: url, encoding: .utf8)
                guard api.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) != nil else { continue }
                let code = releaseCode(source)
                let hits = Set(api.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
                    Range($0.range, in: code).map { String(code[$0]) }
                })
                for (category, keys) in categories {
                    let used = hits.intersection(keys)
                    if !used.isEmpty {
                        let required = "NSPrivacyAccessedAPICategory" + category
                        XCTAssertTrue(declared.contains(required), "\(url.lastPathComponent) uses \(used.sorted()) but PrivacyInfo.xcprivacy lacks \(required)")
                    }
                }
            }
            XCTAssertGreaterThan(scanned, 0, "No Swift sources scanned in \(folder)")
        }
    }

    /// Decision 2569: the manifest's one file timestamp reason, C617.1, is
    /// for files in the app's, its App Group's or its iCloud container. A
    /// new file reading timestamps fails here until someone checks whose
    /// files it reads, and whether it shows their dates (DDA9.1) or reads
    /// ones the player picked (3B52.1).
    func testFileTimestampsAreReadOnlyWhereC617Covers() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let names = try XCTUnwrap(categories["FileTimestamp"]).filter { $0 != "stat" }.joined(separator: "|")
        let api = try NSRegularExpression(pattern: #"\b("# + names + #"|(?<=Darwin\.)stat|stat(?=\s*\([^,]*,\s*&))\b"#)
        var readers: Set<String> = []
        for folder in ["RailwayGameApp", "Sources"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ))
            for case let url as URL in files where url.pathExtension == "swift" {
                guard !url.pathComponents.dropFirst(root.pathComponents.count).contains(where: { $0.hasSuffix("Tests") }) else { continue }
                let source = try String(contentsOf: url, encoding: .utf8)
                guard api.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) != nil else { continue }
                let code = releaseCode(source)
                if api.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil { readers.insert(url.lastPathComponent) }
            }
        }
        XCTAssertEqual(readers, ["MapPackDownloader.swift", "MapPackDownloads.swift", "SaveLibrary.swift"])
    }

    /// Keep both sides of platform checks. Only discard branches known to
    /// be inactive for a Release archive, including nested debug code.
    private func releaseCode(_ source: String) -> String {
        let uncommented = source.replacingOccurrences(of: #"(?s)/\*.*?\*/|//[^\n]*"#, with: "", options: .regularExpression)
        var stack: [(parent: Bool, taken: Bool)] = []
        var include = true
        var code = ""
        for line in uncommented.split(separator: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("#if ") || text.hasPrefix("#elseif ") {
                if text.hasPrefix("#if ") { stack.append((include, false)) }
                guard let enclosing = stack.last else { continue }
                let condition = text.drop(while: { $0 != " " }).filter { !$0.isWhitespace }
                let debugOnly = ["DEBUG", "DEBUG||QA_HARNESS", "QA_HARNESS"].contains(condition)
                    || (condition.hasPrefix("DEBUG&&") && !condition.contains("||"))
                include = enclosing.parent && !enclosing.taken && !debugOnly
                if condition == "!DEBUG" { stack[stack.count - 1].taken = true }
            } else if text == "#else", let enclosing = stack.last {
                include = enclosing.parent && !enclosing.taken
            } else if text == "#endif", let enclosing = stack.popLast() {
                include = enclosing.parent
            } else if include {
                code += line + "\n"
            }
        }
        return code
    }

    func testDebugOnlyReferencesAreIgnoredButReleaseBranchesRemain() {
        let source = """
        #if DEBUG || QA_HARNESS
          #if os(iOS)
          activeInputModes
          #endif
        #else
          systemUptime // systemFreeSize
        #endif
        #if DEBUG && os(iOS)
          activeInputModes
        #elseif canImport(Foundation)
          modificationDate
        #endif
        #if !DEBUG
          UserDefaults
        #else
          volumeTotalCapacity
        #endif
        """
        XCTAssertEqual(releaseCode(source).split(whereSeparator: \.isWhitespace), ["systemUptime", "modificationDate", "UserDefaults"])
    }
}
