import Foundation
@testable import GamePresentation
import XCTest

/// Decision 891: the 3D map's colours come from ``Map3DPalette``. The
/// owner's old models brought into the game are drawn in its colours, and
/// no colour written in GamePresentation outside it may be new: those
/// there were on 2026-11-20 are listed in `tools/palette-guard/baseline.txt`,
/// which may only shrink.
final class Map3DPaletteGuardTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let sources = root.appendingPathComponent("Sources/GamePresentation")
    static let baselineFile = root.appendingPathComponent("tools/palette-guard/baseline.txt")

    /// Each source file's name and text, GamePresentation's and those of
    /// Map3DKit (the palette's module since decision 2508), sorted by name.
    static func sourceFiles() throws -> [(name: String, text: String)] {
        try [sources, sources.appendingPathComponent("Map3DKit")].flatMap { folder in
            try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
                .map { (name: $0, text: try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8)) }
        }.sorted { $0.name < $1.name }
    }

    /// The `enum Map3DPalette { … }` and `extension Map3DPalette { … }`
    /// blocks of `text`, their braces matched.
    static func paletteBlocks(_ text: String) -> [Range<String.Index>] {
        var blocks: [Range<String.Index>] = []
        let pattern = try! NSRegularExpression(pattern: #"(public )?(enum|extension) Map3DPalette \{"#)
        let whole = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            var depth = 1
            var index = range.upperBound
            while depth > 0, index < text.endIndex {
                if text[index] == "{" { depth += 1 } else if text[index] == "}" { depth -= 1 }
                index = text.index(after: index)
            }
            blocks.append(range.lowerBound..<index)
        }
        return blocks
    }

    static func hexes(_ pattern: String, in text: Substring) -> [String] {
        let expression = try! NSRegularExpression(pattern: pattern)
        let string = String(text)
        return expression.matches(in: string, range: NSRange(string.startIndex..., in: string)).compactMap {
            Range($0.range(at: 1), in: string).map { string[$0].uppercased() }
        }
    }

    /// Every colour (`0xRRGGBB`) written in a ``Map3DPalette`` block.
    static func paletteHexes(_ files: [(name: String, text: String)]) -> Set<String> {
        var palette = Set<String>()
        for file in files {
            for block in paletteBlocks(file.text) {
                palette.formUnion(hexes(#"0x([0-9A-Fa-f]{6})\b"#, in: file.text[block]))
            }
        }
        return palette
    }

    /// "File.swift RRGGBB" for each colour written as `rgb(0x…)` or
    /// `rgbColor(0x…)` outside the palette's blocks and not the palette's.
    static func looseColours(_ files: [(name: String, text: String)], palette: Set<String>) -> Set<String> {
        var loose = Set<String>()
        for file in files {
            var rest = file.text
            for block in paletteBlocks(file.text).reversed() { rest.removeSubrange(block) }
            for hex in hexes(#"\brgb(?:Color)?\(0x([0-9A-Fa-f]{6})\)"#, in: rest[...]) where !palette.contains(hex) {
                loose.insert("\(file.name) \(hex)")
            }
        }
        return loose
    }

    func testNoColourOutsideThePaletteIsNew() throws {
        let files = try Self.sourceFiles()
        XCTAssertGreaterThan(files.count, 100)
        let palette = Self.paletteHexes(files)
        XCTAssertGreaterThan(palette.count, 100)
        let loose = Self.looseColours(files, palette: palette)
        let baseline = Set(try String(contentsOf: Self.baselineFile, encoding: .utf8)
            .split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") })
        let added = loose.subtracting(baseline).sorted()
        XCTAssertEqual(added, [], """
            Colours not in Map3DPalette: use one of its colours, or add the colour to \
            Map3DPalette with its reason (decision 891). Never add them to tools/palette-guard/baseline.txt.
            """)
        let gone = baseline.subtracting(loose).sorted()
        XCTAssertEqual(gone, [], "No longer in the sources: remove these lines from tools/palette-guard/baseline.txt.")
    }

    /// The owner's old models in the game (decision 891's list) are drawn
    /// in the palette's colours only.
    func testTheOldModelsAreInThePalette() throws {
        let palette = Set(Self.paletteHexes(try Self.sourceFiles()).map { Map3DColor.rgb(UInt32($0, radix: 16)!) })
        func check(_ colours: [UInt32], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
            let off = colours.filter { !palette.contains($0) }.map { String($0, radix: 16) }
            XCTAssertEqual(off, [], "\(what): colours not in Map3DPalette", file: file, line: line)
        }
        // The Keikyu New 1000 (decision 956); its glass and headlamps are
        // the trains' own.
        check(Map3DRedCommuter.meshPalette.filter { $0 != Map3DTrainStyle.glass && $0 != Map3DTrainStyle.headlamp }, "Keikyu New 1000")
        // The Kyushu Shinkansen's N700 (decision 977), likewise.
        check(Map3DKyushuN700.meshPalette.filter { $0 != Map3DTrainStyle.glass && $0 != Map3DTrainStyle.headlamp }, "Kyushu Shinkansen N700")
        check(Map3DSunMoonLandmark.materialColours, "Sun Moon Lake landmarks")
        check(Map3DOldIslandModule.parts.map(\.colour), "old island module and platform furniture")
        check([Map3DPlatformProps.nameBoardGreen], "platform name board")
        check(Map3DHongKongLandmark.materialColours, "Hong Kong landmark materials")
        // Decision 895: Fukuoka Tower, and every registered landmark.
        // Decision 931: M+'s and the Palace Museum's dark glass is the
        // depots', trains' and street vehicles' own (#26313D, older than
        // the palette), as the red commuter car's.
        check(Map3DLandmarkRegistry.landmarks.flatMap(\.palette).filter { $0 != Map3DDepotFacilities.glass }, "registered landmarks")
        typealias Prop = Map3DSceneryProp
        check([Prop.bunkerBrick, Prop.bunkerStone, Prop.bunkerSteel, Prop.bunkerCoal, Prop.bunkerWood], "coal bunker")
        check(Map3DGarbageTruck.meshPalette, "garbage and recycling trucks")
        check(Prop.BusStopPole.palette, "Taiwan bus stop pole")
        check(Map3DWaterfowl.meshPalette, "calm-water waterfowl")
        check(Map3DJapanCars.meshPalette.map { $0 | 0xFF00_0000 }, "Japanese kei vehicles")
        check(Map3DNatureTrees.meshPalette, "studio nature trees and shrubs")
        check(Map3DStreetFurnitureWaveA1.meshPalette, "Wave A1 street furniture")
        check(Map3DMarketParkWorksWaveA2.meshPalette, "Wave A2 market, park and works props")
    }

    /// Universal architectural palette slots exist, are pairwise distinct,
    /// and stay inside the stylized miniature building CIELAB gamut
    /// (`L* ∈ [20, 95]`, `C* ≤ 45`).
    func testUniversalArchitecturalPaletteSlotsAreDistinctAndInBuildingGamut() {
        func cielab(_ color: UInt32) -> (l: Double, c: Double) {
            func linear(_ channel: UInt32) -> Double {
                let v = Double(channel & 0xFF) / 255.0
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            func labF(_ t: Double) -> Double {
                t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116.0
            }
            let r = linear(color), g = linear(color >> 8), b = linear(color >> 16)
            let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
            let y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.00000
            let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
            let fx = labF(x), fy = labF(y), fz = labF(z)
            let l = 116.0 * fy - 16.0
            let a = 500.0 * (fx - fy)
            let bStar = 200.0 * (fy - fz)
            return (l, hypot(a, bStar))
        }

        let slots: [(name: String, color: UInt32, hex: UInt32)] = [
            ("paneSky", Map3DPalette.paneSky, 0x7A93A6),
            ("heritageBrick", Map3DPalette.heritageBrick, 0x9E5846),
            ("patinaGreen", Map3DPalette.patinaGreen, 0x6D8E82),
            ("limestoneWarm", Map3DPalette.limestoneWarm, 0xDDD2BE),
            ("slateRoofTile", Map3DPalette.slateRoofTile, 0x4F5660),
            ("terracottaTile", Map3DPalette.terracottaTile, 0xB56A4C),
        ]
        XCTAssertEqual(Set(slots.map(\.color)).count, slots.count, "architectural slots must be distinct")
        for slot in slots {
            XCTAssertEqual(slot.color, Map3DColor.rgb(slot.hex), slot.name)
            let (l, c) = cielab(slot.color)
            XCTAssertGreaterThanOrEqual(l, 20.0, "\(slot.name) L*=\(l) below building gamut floor 20")
            XCTAssertLessThanOrEqual(l, 95.0, "\(slot.name) L*=\(l) above building gamut ceiling 95")
            XCTAssertLessThanOrEqual(c, 45.0, "\(slot.name) C*=\(c) above building gamut max 45")
        }
    }

    func testCleanedUpPaletteReferencesMatchOriginalExactRGBBytes() {
        // 1. CableParts.Paint (10 constants)
        let cablePairs: [(String, UInt32, UInt32)] = [
            ("white", CableParts.Paint.white, Map3DColor.rgb(0xEDEFF0)),
            ("blue", CableParts.Paint.blue, Map3DColor.rgb(0x5F8BC0)),
            ("red", CableParts.Paint.red, Map3DColor.rgb(0xC65A4E)),
            ("green", CableParts.Paint.green, Map3DColor.rgb(0x5E8F86)),
            ("steel", CableParts.Paint.steel, Map3DColor.rgb(0x6E747B)),
            ("dark", CableParts.Paint.dark, Map3DColor.rgb(0x26385C)),
            ("deck", CableParts.Paint.deck, Map3DColor.rgb(0xDCD6C8)),
            ("glass", CableParts.Paint.glass, Map3DColor.rgb(0x9DB3C2)),
            ("warm", CableParts.Paint.warm, Map3DColor.rgb(0xFFE2A6)),
            ("wood", CableParts.Paint.wood, Map3DColor.rgb(0x8E6E52)),
        ]
        for (name, actual, expected) in cablePairs {
            XCTAssertEqual(actual, expected, name)
        }

        // 2. Map3DLook.kept played colours + waterTankShades
        let expectedPlayed: [UInt32] = [
            0xFFC86B, 0xFFE2A6, 0x26385C,
            0x6E7379, 0xC9CED4,
            0xDCD6C8, 0xF2C94C, 0x2F6DB5,
            0xCFCBC2, 0x8E9CA8, 0x9DB07E,
            0x3B7DD8, 0x285491, 0x2C5DA1, 0x326BB8, 0x3774C8,
        ].map(Map3DColor.rgb)
        for colour in expectedPlayed {
            XCTAssertTrue(Map3DLook.kept.contains(colour), String(colour, radix: 16))
        }
        XCTAssertEqual(Map3DPalette.waterTankShades, [0x285491, 0x2C5DA1, 0x326BB8, 0x3774C8].map(Map3DColor.rgb))

        // 3. Map3DTaipeiMRTStation.materialColours (15 entries)
        let expectedMRT: [UInt32] = [
            0xF2C94C, 0xDADCDD, 0xE3DCCB, 0xE3002C, 0x8A9099,
            0x2B2F36, 0xCFCBC2, 0xC9CCD5, 0xC8CDD2, 0xC4C8D6,
            0xBFC8B4, 0x2B2F36, 0xF2C94C, 0xE3DCCB, 0xDAE2E6,
        ].map(Map3DColor.rgb)
        XCTAssertEqual(Map3DTaipeiMRTStation.materialColours, expectedMRT)

        // 4. Map3DCommercialKitGeometry comm* colours (exact UInt32 bytes)
        let commPalettePairs: [(String, UInt32, UInt32, UInt32)] = [
            ("commCrimson", StationKitBuilder.commCrimson, Map3DPalette.commCrimson, 0xFFA0241E),
            ("commMint", StationKitBuilder.commMint, Map3DPalette.commMint, 0xFF48A878),
            ("commBusGreen", StationKitBuilder.commBusGreen, Map3DPalette.commBusGreen, 0xFF28854E),
            ("commCyan", StationKitBuilder.commCyan, Map3DPalette.commCyan, 0xFF2292A4),
            ("commOrange", StationKitBuilder.commOrange, Map3DPalette.commOrange, 0xFFF06520),
            ("commWarmWhite", StationKitBuilder.commWarmWhite, Map3DPalette.commWarmWhite, 0xFFFAF6EE),
            ("commDarkRoof", StationKitBuilder.commDarkRoof, Map3DPalette.commDarkRoof, Map3DColor.rgb(0x454A52)),
            ("commWarmWood", StationKitBuilder.commWarmWood, Map3DPalette.commWarmWood, 0xFFB87842),
            ("commDarkWood", StationKitBuilder.commDarkWood, Map3DPalette.commDarkWood, 0xFF4A2E18),
            ("commTatungGreen", StationKitBuilder.commTatungGreen, Map3DPalette.commTatungGreen, 0xFF1B6B46),
            ("commChrome", StationKitBuilder.commChrome, Map3DPalette.commChrome, 0xFFE0E6ED),
            ("commWarmGlow", StationKitBuilder.commWarmGlow, Map3DPalette.commWarmGlow, 0xFFFFEA88),
            ("commDarkGlass", StationKitBuilder.commDarkGlass, Map3DPalette.commDarkGlass, 0xFF1C222C),
            ("commPanelGlass", StationKitBuilder.commPanelGlass, Map3DPalette.commPanelGlass, Map3DColor.rgb(0xAFC6D2)),
        ]
        for (name, kitValue, paletteValue, expected) in commPalettePairs {
            XCTAssertEqual(kitValue, expected, name)
            XCTAssertEqual(paletteValue, expected, name)
        }
        let commSharedPairs: [(String, UInt32, UInt32)] = [
            ("commBlue", StationKitBuilder.commBlue, Map3DColor.rgb(0x2F6DB5)),
            ("commYellow", StationKitBuilder.commYellow, Map3DColor.rgb(0xF2C94C)),
            ("commRed", StationKitBuilder.commRed, Map3DColor.rgb(0xC64C36)),
            ("commDark", StationKitBuilder.commDark, Map3DColor.rgb(0x26385C)),
            ("commConcrete", StationKitBuilder.commConcrete, Map3DColor.rgb(0xCFCBC2)),
            ("commBrick", StationKitBuilder.commBrick, Map3DColor.rgb(0x8E6E52)),
        ]
        for (name, actual, expected) in commSharedPairs {
            XCTAssertEqual(actual, expected, name)
        }

        // 5. Cross-file checks
        XCTAssertEqual(Map3DStreetModel.headlamp, Map3DColor.rgb(0xFFF4D6))
        XCTAssertEqual(Map3DStreetModel.headlamp, Map3DTrainStyle.headlamp)
        XCTAssertEqual(Map3DScene.Builder.walkwayGreen, Map3DColor.rgb(0x4E9E3E))
        XCTAssertNotEqual(Map3DScene.Builder.walkwayGreen, Map3DProp.greens[1])
        XCTAssertEqual(Map3DScene.Builder.Airfield.terminalRoof, Map3DColor.rgb(0x6F86A6))
        XCTAssertNotEqual(Map3DScene.Builder.Airfield.terminalRoof, Map3DPalette.paneSky)
        XCTAssertEqual(Map3DPalette.hankyuMaroon, Map3DColor.rgb(0x561A29))
    }
}
