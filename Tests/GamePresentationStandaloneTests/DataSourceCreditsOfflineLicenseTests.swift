import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1763: the licence texts the app carries open offline, the
/// Geospatial Information Authority of Japan's terms are named as PDL 1.0,
/// the Japanese maps say who processed the government's data, and the
/// statutory citations stay on the page.
final class DataSourceCreditsOfflineLicenseTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func everySection(in language: DisplayLanguage) -> [DataSourceSection] {
        DataSourceCredits.sections(in: language, overseas: Set(OverseasMap.allCases))
    }

    func testEveryBundledLicenceIsInTheAppsResourcesAndNotEmpty() throws {
        XCTAssertEqual(DataSourceCredits.bundledLicences.map(\.title), ["MapLibre Native", "Noto Sans", "earcut", "Mini Tokyo 3D, ImmersiveMap, Slop New York"])
        let folder = Self.root.appendingPathComponent("RailwayGameApp/Resources/Licenses")
        for licence in DataSourceCredits.bundledLicences {
            let url = folder.appendingPathComponent("\(licence.resource).\(licence.fileExtension)")
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, licence.resource)
            XCTAssertGreaterThan(DataSourceCredits.paragraphs(of: text).count, 1, licence.resource)
        }
        let mapLibre = try String(contentsOf: folder.appendingPathComponent("MapLibre-iOS-LICENSE.md"), encoding: .utf8)
        XCTAssertTrue(mapLibre.contains("MapLibre contributors"))
        let noto = try String(contentsOf: folder.appendingPathComponent("NotoSans-OFL.txt"), encoding: .utf8)
        XCTAssertTrue(noto.contains("SIL OPEN FONT LICENSE"))
        let earcut = try String(contentsOf: folder.appendingPathComponent("earcut-ISC.txt"), encoding: .utf8)
        XCTAssertTrue(earcut.hasPrefix("ISC License\n\nCopyright (c) 2016, Mapbox\n"))
        XCTAssertTrue(earcut.contains("provided that the above copyright notice\nand this permission notice appear in all copies."))
        XCTAssertTrue(earcut.contains("THE SOFTWARE IS PROVIDED \"AS IS\""))
        let earcutPort = try String(contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/Earcut.swift"), encoding: .utf8)
        XCTAssertTrue(earcutPort.contains("//   Copyright (c) 2016, Mapbox"))
    }

    /// Decision 1869: the MIT License asks for its copyright notice and its
    /// text in every copy, so the three ported projects' travel with the app.
    func testTheMITNoticesNameEveryPortedProjectAndCarryTheWholeLicence() throws {
        let licence = try XCTUnwrap(DataSourceCredits.bundledLicences.first { $0.resource == "MIT-notices" })
        XCTAssertEqual(licence.fileExtension, "txt")
        let text = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/Licenses/MIT-notices.txt"), encoding: .utf8)
        let paragraphs = DataSourceCredits.paragraphs(of: text)
        for notice in [
            "Mini Tokyo 3D, https://github.com/nagix/mini-tokyo-3d\nCopyright (c) 2019-2026 Akihiko Kusanagi",
            "ImmersiveMap, https://github.com/artembobkin/ImmersiveMap\nCopyright (c) 2025-2026 ImmersiveMap contributors\nCopyright (c) 2025-2026 Artem Bobkin",
            "Slop New York, https://github.com/mrdoob/slop-newyork\nCopyright (c) 2026 Mr.doob",
        ] {
            XCTAssertTrue(paragraphs.contains(notice), notice)
            let name = try XCTUnwrap(notice.split(separator: ",").first)
            XCTAssertTrue(licence.title.contains(name), licence.title)
        }
        // The licence word for word, its lines joined.
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for paragraph in [
            "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:",
            "The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.",
            "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.",
        ] {
            XCTAssertTrue(words.contains(paragraph), paragraph)
        }
        // The notices in the ported code are the ones the file carries.
        let follow = try String(contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/Map3DFollow.swift"), encoding: .utf8)
        XCTAssertTrue(follow.contains("// Copyright (c) 2019-2026 Akihiko Kusanagi"))
    }

    func testTheProjectCopiesTheLicencesIntoTheApp() throws {
        XCTAssertTrue(DataSourceCredits.bundledLicences.contains { $0.resource == "MIT-notices" })
        let project = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"), encoding: .utf8)
        for licence in DataSourceCredits.bundledLicences {
            XCTAssertTrue(project.contains("\(licence.resource).\(licence.fileExtension) in Resources"), licence.resource)
        }
    }

    func testParagraphsSplitAtBlankLines() {
        XCTAssertEqual(DataSourceCredits.paragraphs(of: "a\nb\n\n  \nc\n"), ["a\nb", "c"])
        XCTAssertEqual(DataSourceCredits.paragraphs(of: ""), [])
    }

    func testTheLicenceListHasATitleInEveryLanguage() {
        let titles = DisplayLanguage.allCases.map { DataSourceCredits.bundledLicencesTitle(in: $0) }
        XCTAssertEqual(Set(titles).count, DisplayLanguage.allCases.count)
        XCTAssertEqual(DataSourceCredits.bundledLicencesTitle(in: .traditionalChinese), "隨附授權條款全文")
    }

    func testGSILinksNamePDL10AndKeepTheirAddress() throws {
        let expected: [DisplayLanguage: String] = [
            .english: "GSI Terms of Use (PDL 1.0)",
            .traditionalChinese: "國土地理院使用條款（PDL 1.0）",
            .japanese: "国土地理院コンテンツ利用規約（PDL1.0）",
        ]
        for language in DisplayLanguage.allCases {
            for id in ["fukuokaRailways", "kansaiRailways"] {
                let section = try XCTUnwrap(everySection(in: language).first { $0.id == id })
                let gsi = section.credits.flatMap(\.links).filter { $0.url.contains("gsi.go.jp") }
                XCTAssertFalse(gsi.isEmpty, "\(language) \(id)")
                for link in gsi {
                    XCTAssertEqual(link.url, "https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html")
                    XCTAssertEqual(link.title, expected[language], "\(language) \(id)")
                }
            }
            let titles = everySection(in: language).flatMap(\.credits).flatMap(\.links).map(\.title)
            XCTAssertFalse(titles.contains("GSI terms of use"), "\(language)")
        }
    }

    func testTheJapaneseMapsSayWhoProcessedTheData() throws {
        for language in DisplayLanguage.allCases {
            for id in ["fukuokaRailways", "kansaiRailways"] {
                let section = try XCTUnwrap(everySection(in: language).first { $0.id == id })
                XCTAssertTrue(section.credits.contains { $0.notice.contains("を加工して作成") }, "\(language) \(id)")
                let footer = try XCTUnwrap(section.footer, "\(language) \(id)")
                XCTAssertTrue(footer.contains("を加工して作成"), footer)
                XCTAssertTrue(footer.contains(GameBrand.current.name(in: language)) || footer.contains(GameBrand.current.english), footer)
            }
        }
        // The sections with no processed Japanese data carry no such note.
        let others = everySection(in: .english).filter { !["fukuokaRailways", "kansaiRailways"].contains($0.id) }
        XCTAssertFalse(others.contains { $0.footer?.contains("を加工して作成") == true })
    }

    func testTheMapSectionNamesNaturalEarth() throws {
        for language in DisplayLanguage.allCases {
            let map = try XCTUnwrap(everySection(in: language).first { $0.id == "map" })
            XCTAssertTrue(map.footer?.contains("Natural Earth") == true, "\(language)")
        }
    }

    func testTheStatutoryCitationsStay() {
        let english = everySection(in: .english).flatMap(\.credits).map { "\($0.title) \($0.detail) \($0.notice) \($0.links.map(\.title).joined(separator: " "))" }.joined(separator: "\n")
        for phrase in [
            "Open Government Data License, version 1.0",
            "Copernicus",
            "DATA.GOV.HK",
            "CSDI",
            "Ministry of Land, Infrastructure, Transport and Tourism",
            "Geospatial Information Authority of Japan",
            "Project PLATEAU",
            "e-Stat",
            "Fintraffic",
            "Digitraffic",
            "National Land Survey of Finland",
        ] {
            XCTAssertTrue(english.contains(phrase), phrase)
        }
        let japanese = everySection(in: .english).flatMap(\.credits).map(\.notice).joined(separator: "\n")
        for phrase in ["国土数値情報", "国土地理院", "3D都市モデル（Project PLATEAU）", "政府統計の総合窓口（e-Stat）"] {
            XCTAssertTrue(japanese.contains(phrase), phrase)
        }
    }

    /// Decision 1799: Digitraffic uses its official "license CC 4.0 BY"
    /// spelling, MML's 2 m elevation model states its release month (`08/2023`
    /// / `2023 年 8 月`, same Kapsi mirror batch as the 10 m model), and the
    /// Japanese translation table matches the updated keys.
    func testRovaniemiDigitrafficSpellingAndMML2mDeliveryDate() throws {
        for language in DisplayLanguage.allCases {
            let section = try XCTUnwrap(everySection(in: language).first { $0.id == "rovaniemiRailways" }, "\(language)")
            let vr = try XCTUnwrap(section.credits.first { $0.id == "rovaniemiVR" })
            let streets = try XCTUnwrap(section.credits.first { $0.id == "rovaniemiStreetLevels" })
            if language == .traditionalChinese {
                XCTAssertTrue(streets.notice.contains("2 公尺高程模型 2023 年 8 月"), streets.notice)
            } else {
                XCTAssertTrue(vr.notice.contains("Source: Fintraffic / digitraffic.fi, license CC 4.0 BY"), "\(language): \(vr.notice)")
                XCTAssertFalse(vr.notice.contains("licence CC 4.0 BY"), "\(language): \(vr.notice)")
                XCTAssertTrue(streets.notice.contains("Elevation model 2 m, 08/2023"), "\(language): \(streets.notice)")
            }
            if language == .japanese {
                XCTAssertTrue(vr.notice.contains("駅コード、駅名：Source: Fintraffic / digitraffic.fi, license CC 4.0 BY"), vr.notice)
                XCTAssertTrue(streets.notice.contains("各道路に沿って平滑化しています"), streets.notice)
            }
        }
    }
}
