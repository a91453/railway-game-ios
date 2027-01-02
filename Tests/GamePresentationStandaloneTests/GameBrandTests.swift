import Foundation
@testable import GamePresentation
import XCTest

/// The public repository carries only the neutral brand (GameBrand): the
/// released game's is put into a working copy before a release build
/// (tools/brand/apply_brand.py) and must never be committed.
final class GameBrandTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp")

    private func text(_ path: String) throws -> String {
        try String(contentsOf: Self.app.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheCommittedBrandIsTheNeutralOne() throws {
        let data = try Data(contentsOf: Self.app.appendingPathComponent("Resources/GameBrand.json"))
        XCTAssertEqual(try JSONDecoder().decode(GameBrand.self, from: data), .neutral,
                       "GameBrand.json holds an applied brand: restore it (tools/brand/README.md)")
    }

    func testTheCommittedInfoPlistIsNeutral() throws {
        let info = try text("Info.plist")
        XCTAssertEqual(info.components(separatedBy: "<string>Railway Game Save</string>").count - 1, 2)
        XCTAssertEqual(info.components(separatedBy: "<string>\(GameBrand.neutral.saveExtension)</string>").count - 1, 1)
        XCTAssertTrue(try text("Resources/en.lproj/InfoPlist.strings").contains(#""CFBundleDisplayName" = "Railway Game";"#))
        XCTAssertTrue(try text("Resources/zh-Hant.lproj/InfoPlist.strings").contains(#""CFBundleDisplayName" = "鐵道遊戲";"#))
        XCTAssertTrue(try text("Resources/zh-Hant.lproj/InfoPlist.strings").contains(#""Railway Game Save" = "鐵道遊戲存檔";"#))
        // Decision 1034: the Japanese name, which apply_brand.py replaces too.
        XCTAssertTrue(try text("Resources/ja.lproj/InfoPlist.strings").contains(#""CFBundleDisplayName" = "鉄道ゲーム";"#))
        XCTAssertTrue(try text("Resources/ja.lproj/InfoPlist.strings").contains(#""Railway Game Save" = "鉄道ゲームのセーブデータ";"#))
    }

    /// Decision 2551: the released Android application ID is put in by
    /// apply_brand.py too, and never into what the iOS app carries.
    func testTheCommittedAndroidApplicationIDIsNeutral() throws {
        let gradle = try String(contentsOf: Self.app.deletingLastPathComponent()
            .appendingPathComponent("Android/app/build.gradle.kts"), encoding: .utf8)
        XCTAssertEqual(gradle.components(separatedBy: "applicationId = \"").count - 1, 1)
        XCTAssertEqual(gradle.components(separatedBy: #"applicationId = "io.github.a91453.railwaygame""#).count - 1, 1,
                       "build.gradle.kts holds an applied brand: restore it (tools/brand/README.md)")
        XCTAssertFalse(try text("Resources/GameBrand.json").contains("androidApplicationId"))
    }

    /// Decision 2555: the released iOS bundle ID, and the App Group, iCloud
    /// container and save type made from it, are put in by apply_brand.py.
    /// The counts are its IOS_IDENTIFIERS: when one changes here, change it
    /// there too, or a release stops at the brand.
    func testTheCommittedIOSIdentifiersAreNeutral() throws {
        let id = "io.github.a91453.RailwayGame"
        let forms: [String: [(String, Int)]] = [
            "project.yml": [
                ("PRODUCT_BUNDLE_IDENTIFIER: \(id)\n", 1), ("PRODUCT_BUNDLE_IDENTIFIER: \(id).MapPackDownloader\n", 1),
                ("PRODUCT_BUNDLE_IDENTIFIER: \(id)UITests\n", 1), ("PRODUCT_BUNDLE_IDENTIFIER", 3),
                ("- iCloud.\(id)\n", 2), ("- iCloud.", 2), ("- group.\(id)\n", 2), ("- group.", 2), (id, 7),
            ],
            "RailwayGame.xcodeproj/project.pbxproj": [
                ("PRODUCT_BUNDLE_IDENTIFIER = \(id);", 2), ("PRODUCT_BUNDLE_IDENTIFIER = \(id).MapPackDownloader;", 2),
                ("PRODUCT_BUNDLE_IDENTIFIER = \(id)UITests;", 2), ("PRODUCT_BUNDLE_IDENTIFIER", 6), (id, 6),
            ],
            "App/RailwayGame.entitlements": [
                ("<string>iCloud.\(id)</string>", 2), ("<string>iCloud.", 2),
                ("<string>group.\(id)</string>", 1), ("<string>group.", 1), (id, 3),
            ],
            "MapPackDownloader/MapPackDownloader.entitlements": [
                ("<string>group.\(id)</string>", 1), ("<string>group.", 1), (id, 1),
            ],
            "Info.plist": [
                ("<string>group.\(id)</string>", 1), ("<string>group.", 1),
                ("<string>\(id).save</string>", 2), (".save</string>", 2), (id, 3),
            ],
        ]
        for (path, expected) in forms {
            let file = try text(path)
            for (form, count) in expected {
                XCTAssertEqual(file.components(separatedBy: form).count - 1, count,
                               "\(path), \(form): an applied brand (restore it, tools/brand/README.md), or apply_brand.py needs the new count")
            }
        }
        XCTAssertFalse(try text("Resources/GameBrand.json").contains("iosBundleId"))
    }

    /// Decision 2555: the save type the app uses is the one its Info.plist declares.
    func testTheSaveTypeIsTheOneTheInfoPlistDeclares() throws {
        let data = try Data(contentsOf: Self.app.appendingPathComponent("Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(SharedNetwork.declaredTypeIdentifier(in: info), SharedNetwork.neutralTypeIdentifier)
        XCTAssertEqual(SharedNetwork.typeIdentifier, SharedNetwork.neutralTypeIdentifier)
        func declaring(_ types: [[String: Any]]) -> [String: Any] { ["UTExportedTypeDeclarations": types] }
        let released = ["UTTypeIdentifier": "com.example.railwaygame.save"]
        XCTAssertEqual(SharedNetwork.declaredTypeIdentifier(in: declaring([released])), "com.example.railwaygame.save")
        XCTAssertNil(SharedNetwork.declaredTypeIdentifier(in: nil))
        XCTAssertNil(SharedNetwork.declaredTypeIdentifier(in: [:]))
        XCTAssertNil(SharedNetwork.declaredTypeIdentifier(in: declaring([])))
        XCTAssertNil(SharedNetwork.declaredTypeIdentifier(in: declaring([["UTTypeIdentifier": ""]])))
        XCTAssertNil(SharedNetwork.declaredTypeIdentifier(in: declaring([released, released])))
    }

    func testATestBuildIsNeutral() {
        XCTAssertEqual(GameBrand.current, .neutral)
        XCTAssertEqual(SharedNetwork.fileExtension, GameBrand.neutral.saveExtension)
        XCTAssertNil(GameWebsite.home)
        XCTAssertNil(GameWebsite.privacyPolicy)
        XCTAssertNil(GameWebsite.support)
        XCTAssertNil(GameBrand.neutral.privacyPolicy)
        XCTAssertNil(GameBrand.neutral.support)
    }

    func testPrivacyManifestDeclaresRequiredReasons() throws {
        let data = try Data(contentsOf: Self.app.appendingPathComponent("Resources/PrivacyInfo.xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        let manifest = try XCTUnwrap(plist as? [String: Any])
        let entries = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        func reasons(for category: String) throws -> Set<String> {
            let entry = try XCTUnwrap(entries.first {
                $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategory" + category
            })
            return Set(try XCTUnwrap(entry["NSPrivacyAccessedAPITypeReasons"] as? [String]))
        }
        XCTAssertEqual(try reasons(for: "DiskSpace"), ["85F4.1", "E174.1"])
        XCTAssertEqual(try reasons(for: "UserDefaults"), ["CA92.1"])
        XCTAssertEqual(try reasons(for: "FileTimestamp"), ["C617.1"])
        XCTAssertEqual(try reasons(for: "SystemBootTime"), ["35F9.1", "3D61.1"])
    }

    func testABrandReadsBackAndChecksItsFields() throws {
        let brand = GameBrand(english: "Test", chinese: "測試", saveExtension: "test1", website: "www.railway.example", contactEmail: "hi@railway.example")
        let decoded = try JSONDecoder().decode(GameBrand.self, from: JSONEncoder().encode(brand))
        XCTAssertEqual(decoded, brand)
        XCTAssertTrue(brand.isValid)
        XCTAssertTrue(GameBrand.neutral.isValid)
        XCTAssertEqual(brand.websiteName, "railway.example")
        XCTAssertEqual(brand.privacyPolicy, "https://www.railway.example/privacy")
        XCTAssertEqual(brand.support, "https://www.railway.example/support")
        XCTAssertEqual(brand.name(in: .traditionalChinese), "測試")
        // Decision 1034: a brand with no Japanese name shows its English one.
        XCTAssertEqual(brand.name(in: .japanese), "Test")
        XCTAssertEqual(GameBrand.neutral.name(in: .japanese), "鉄道ゲーム")
        XCTAssertFalse(GameBrand(english: "A", chinese: "B", japanese: "", saveExtension: "ab").isValid)
        XCTAssertFalse(GameBrand(english: "A", chinese: "B", saveExtension: "a.b").isValid)
        XCTAssertFalse(GameBrand(english: "A", chinese: "B", saveExtension: "ab", website: "https://x").isValid)
        XCTAssertFalse(GameBrand(english: "", chinese: "B", saveExtension: "ab").isValid)
    }
}
