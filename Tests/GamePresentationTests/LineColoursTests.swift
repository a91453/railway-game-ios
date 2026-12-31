import Foundation
import GameCore
@testable import GamePresentation
import Observation
import XCTest

/// Decision 2452: a line is one colour on every screen, the 3D map's trains
/// and buses too, and keeps it while other lines are opened and removed; the
/// colour the next line opens in is the one its card shows and no other
/// line's; a copied line is its original's colour.
@MainActor
final class LineColoursTests: XCTestCase {
    private func ids(_ colours: [Int]) -> [LineID: Int] {
        Dictionary(uniqueKeysWithValues: colours.enumerated().map { (LineID(rawValue: $0.offset + 1), $0.element) })
    }

    private func world(lines: Int) throws -> GameWorld {
        var world = try GamePresentationTests.makeWorld(width: 16_384, height: 6_144, balance: 1_000_000)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 2_560, y: 3_584)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 12_800, y: 3_584)).id
        for number in 0..<lines { try world.createLine(named: "L\(number + 1)", stops: [a, b]) }
        return world
    }

    // MARK: - Safe colours stay put

    private let kansai = [0x0065AF, 0xE4002B, 0x0073BC, 0xC0392B, 0x3AA76D, 0x0072BC, 0xF8981D, 0x008C60, 0x1E5FAF, 0xD8262C]

    func testALineOpenedChangesNoOtherLinesColour() {
        for count in 1..<kansai.count {
            let before = LinePalette.colourBlindSafe.distinctSafeColors(byLine: ids(Array(kansai.prefix(count))))
            let after = LinePalette.colourBlindSafe.distinctSafeColors(byLine: ids(Array(kansai.prefix(count + 1))))
            for (id, colour) in before { XCTAssertEqual(after[id], colour, "line \(id.rawValue) with \(count + 1) lines") }
        }
        // A blue pushed off blue took the red's vermillion's neighbour, and a
        // later line that prefers it does not take it back.
        let two = LinePalette.colourBlindSafe.distinctSafeColors(for: [0xE4002B, 0xC0392B])
        let three = LinePalette.colourBlindSafe.distinctSafeColors(for: [0xE4002B, 0xC0392B, 0x7A47D1])
        XCTAssertEqual(two, [0xD55E00, 0xCC79A7])
        XCTAssertEqual(Array(three.prefix(2)), two, "purple no longer takes the second red's colour")
        XCTAssertEqual(Set(three).count, 3)
    }

    func testALineRemovedOrRecolouredChangesNoOtherLinesColour() {
        let colours = SafeLineColours()
        let all = ids(Array(kansai.prefix(8)))
        let first = colours.colours(byLine: all)
        XCTAssertEqual(first, LinePalette.colourBlindSafe.distinctSafeColors(byLine: all), "a game just opened")
        XCTAssertEqual(Set(first.values).count, 8)
        for gone in all.keys.sorted() {
            var fewer = all
            fewer[gone] = nil
            let after = colours.colours(byLine: fewer)
            for (id, colour) in after { XCTAssertEqual(colour, first[id], "line \(id.rawValue) without \(gone.rawValue)") }
            var recoloured = all
            recoloured[gone] = 0x7A47D1
            for (id, colour) in colours.colours(byLine: recoloured) where id != gone {
                XCTAssertEqual(colour, first[id], "line \(id.rawValue) with \(gone.rawValue) purple")
            }
            // Undone, all are as they were.
            XCTAssertEqual(colours.colours(byLine: all), first)
        }
        // Opened in the place of one removed, it takes the colour left free.
        var replaced = all
        replaced[LineID(rawValue: 2)] = nil
        _ = colours.colours(byLine: replaced)
        replaced[LineID(rawValue: 9)] = 0xE4002B
        let after = colours.colours(byLine: replaced)
        XCTAssertEqual(after[LineID(rawValue: 9)], first[LineID(rawValue: 2)])
        XCTAssertEqual(Set(after.values).count, 8)
    }

    func testAnotherGamesLinesStartAnew() {
        let colours = SafeLineColours()
        _ = colours.colours(byLine: ids([0xE4002B, 0xC0392B]))
        let other = ids([0x0065AF, 0x0073BC, 0xC0392B])
        XCTAssertEqual(colours.colours(byLine: other), LinePalette.colourBlindSafe.distinctSafeColors(byLine: other))
        XCTAssertEqual(colours.colours(byLine: [:]), [:])
    }

    func testAScreenWithTheLineAloneDrawsItAsTheMapDoes() {
        let colours = SafeLineColours()
        let second = LineID(rawValue: 2)
        XCTAssertEqual(colours.colour(of: second, own: 0xC0392B), 0xD55E00, "nothing drawn yet: the nearest")
        let drawn = colours.colours(byLine: ids([0xE4002B, 0xC0392B]))
        XCTAssertEqual(colours.colour(of: second, own: 0xC0392B), drawn[second])
        XCTAssertNotEqual(drawn[second], 0xD55E00)
        // A line of that ID in another colour, or no longer there, is no such line.
        XCTAssertEqual(colours.colour(of: second, own: 0x0065AF), 0x0072B2)
        XCTAssertEqual(colours.colour(of: LineID(rawValue: 77), own: 0x0065AF), 0x0072B2)
    }

    func testTheStandardPaletteDrawsEachLinesOwnColour() throws {
        let world = try world(lines: 7)
        XCTAssertEqual(LinePalette.standard.mapColours(for: world.lines), [:])
        for line in world.lines {
            XCTAssertEqual(LinePalette.standard.drawnColor(of: line.id, custom: nil, among: world.lines), LineBadge.automaticColor(of: line.id))
        }
        XCTAssertEqual(LinePalette.standard.drawnColor(of: LineID(rawValue: 3), custom: LineColor(rgb: 0x123456)), 0x123456)
        XCTAssertEqual(LinePalette.colourBlindSafe.mapColours(for: []), [:])
    }

    // MARK: - The 3D map

    func testATrainOfALineWithNoColourWearsTheAppsOwn() {
        for id in 0..<12 {
            let line = LineID(rawValue: id)
            let own = LineBadge.automaticColor(of: line)
            XCTAssertEqual(Map3DTrains.colours(of: .line(line, nil), palette: .standard).1, Map3DColor.rgb(UInt32(own)))
            XCTAssertEqual(Map3DTrains.colours(of: .line(line, nil), palette: .colourBlindSafe).1,
                           Map3DColor.rgb(UInt32(LinePalette.safeColor(for: own))))
        }
        let line = LineID(rawValue: 2), red = LineColor(rgb: 0xC0392B)
        XCTAssertEqual(Map3DTrains.colours(of: .line(line, red), palette: .standard).1, Map3DColor.rgb(0xC0392B))
        XCTAssertEqual(Map3DTrains.colours(of: .line(line, red), palette: .colourBlindSafe, lineColours: [line: 0xCC79A7]).1,
                       Map3DColor.rgb(0xCC79A7), "as the 2D map draws it, not the nearest")
        XCTAssertEqual(Map3DTrains.colours(of: .plain, palette: .standard).1, Map3DTrains.band, "on no line")
        XCTAssertNil(Map3DTrains.colours(of: .freight, palette: .standard).1)
    }

    func testTheSmallMapTheBandsAndTheTrainsAgree() throws {
        var world = try world(lines: 4)
        for (line, rgb) in zip(world.lines, [0xE4002B, 0xC0392B, 0x7A47D1]) { try world.setLineColor(line.id, to: LineColor(rgb: rgb)) }
        for palette in LinePalette.allCases {
            let map = palette.mapColours(for: world.lines)
            XCTAssertEqual(MiniMap(world: world).lineColours(palette: palette), map)
            XCTAssertEqual(Map3DLineBands(world: world, palette: palette).colours, map)
            for line in world.lines {
                let drawn = palette.drawnColor(of: line.id, custom: line.color, among: world.lines)
                XCTAssertEqual(palette.drawnColor(of: line.id, custom: line.color), drawn, "alone")
                XCTAssertEqual(Map3DTrains.colours(of: .line(line.id, line.color), palette: palette, lineColours: map).1, Map3DColor.rgb(UInt32(drawn)))
            }
        }
    }

    // MARK: - The next line's colour

    func testTheNextLineOpensInItsIDsColourWhileNoLineHasIt() throws {
        for count in 0..<6 {
            let world = try world(lines: count)
            XCTAssertEqual(LineBadge.nextAutomaticColor(in: world), LineBadge.automaticColor(of: LineID(rawValue: count + 1)))
            XCTAssertNil(LineBadge.colorToOpenIn(nil, in: world), "nothing written on the line")
        }
    }

    func testTheSeventhLineIsNoOtherLinesColour() throws {
        var world = try world(lines: 6)
        var seen = Set(world.lines.map(LineBadge.ownColor(of:)))
        XCTAssertEqual(seen.count, 6)
        // Seven more, to the last colour there is.
        for _ in LineBadge.spareColors {
            let next = LineBadge.nextAutomaticColor(in: world)
            XCTAssertTrue(seen.insert(next).inserted, String(next, radix: 16))
            let line = try world.createLine(named: "More", stops: world.lines[0].stops).id
            try world.setLineColor(line, to: LineBadge.colorToOpenIn(nil, in: world) ?? LineColor(rgb: next))
        }
        XCTAssertEqual(LineBadge.nextAutomaticColor(in: world), LineBadge.automaticColor(of: world.nextLineIDPreview), "none left: its ID's")
        XCTAssertNil(LineBadge.colorToOpenIn(nil, in: world))
    }

    func testAnIDSkippedByRemovedLinesTakesAColourLeftFree() throws {
        var world = try world(lines: 6)
        // Lines 2 to 6 gone and one more opened: line 7 has line 1's green by its ID.
        for id in 2...6 { try world.removeLine(LineID(rawValue: id)) }
        XCTAssertEqual(world.nextLineIDPreview, LineID(rawValue: 7), "not the largest and one more")
        XCTAssertEqual(LineBadge.automaticColor(of: LineID(rawValue: 7)), LineBadge.ownColor(of: world.lines[0]))
        XCTAssertEqual(LineBadge.nextAutomaticColor(in: world), 0x1273E0)
        XCTAssertEqual(LineBadge.colorToOpenIn(nil, in: world), LineColor(rgb: 0x1273E0))
        let picked = LineColor.presets[4]
        XCTAssertEqual(LineBadge.colorToOpenIn(picked, in: world), picked, "the player's stays")
    }

    func testTheSpareColoursAreOffersOfTheMenuWithLettersOfTheirOwn() {
        XCTAssertTrue(LineBadge.spareColors.allSatisfy { rgb in LineColor.presets.contains { $0.rgb == rgb } })
        let letters = (LineBadge.automaticColors + LineBadge.spareColors).map(LineBadge.automaticCode(rgb:))
        XCTAssertEqual(Set(letters).count, letters.count)
    }

    // MARK: - The copy and the menu

    func testACopiedLineIsItsOriginalsColour() throws {
        let session = GameSession(world: try world(lines: 2), language: .english)
        session.selectLine(LineID(rawValue: 1))
        session.duplicateSelectedLine()
        let copy = try XCTUnwrap(session.world.lines.last)
        XCTAssertEqual(copy.id, LineID(rawValue: 3))
        XCTAssertEqual(LineBadge.ownColor(of: copy), LineBadge.ownColor(of: session.world.lines[0]))
        XCTAssertNil(session.world.lines[0].color, "the original still has none")
        // Of a line with the player's colour, that one.
        session.setSelectedLineColor(LineColor.presets[3])
        session.duplicateSelectedLine()
        XCTAssertEqual(session.world.lines.last?.color, LineColor.presets[3])
        // One Undo takes the copy away with its colour.
        XCTAssertEqual(session.world.lines.count, 4)
    }

    /// Commands recorded before (a shared game's, a problem report's) have
    /// no colour, and one that needs none writes none.
    func testCommandsRecordedBeforeStillRead() throws {
        let before = [
            #"{"duplicateLine":{"_0":4,"name":"Copy"}}"#: PlayerCommand.Edit.duplicateLine(LineID(rawValue: 4), name: "Copy"),
            #"{"createLine":{"name":"New","stops":[1,2]}}"#: .createLine(name: "New", stops: [1, 2].map(StationID.init(rawValue:)), targets: nil),
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for (text, edit) in before {
            XCTAssertEqual(try JSONDecoder().decode(PlayerCommand.Edit.self, from: Data(text.utf8)), edit)
            XCTAssertEqual(String(decoding: try encoder.encode(edit), as: UTF8.self), text)
        }
        let coloured = PlayerCommand.Edit.duplicateLine(LineID(rawValue: 4), name: "Copy", color: LineColor(rgb: 0x219E5C))
        XCTAssertEqual(try JSONDecoder().decode(PlayerCommand.Edit.self, from: encoder.encode(coloured)), coloured)
    }

    func testTheMenuAlwaysHasTheLinesOwnColour() {
        let offered = LineBadge.menuColors(current: nil)
        XCTAssertEqual(Set(offered).count, offered.count)
        XCTAssertEqual(Array(offered.prefix(LineColor.presets.count)), LineColor.presets)
        XCTAssertTrue(LineConfirmation.colors.allSatisfy(offered.contains), "the new line's card's too")
        for color in offered { XCTAssertEqual(LineBadge.menuColors(current: color), offered) }
        let real = LineColor(rgb: 0xE3002C)!
        XCTAssertEqual(LineBadge.menuColors(current: real), [real] + offered)
    }

    // MARK: - Differentiate Without Colour

    func testAViewThatReadTheSettingIsToldWhenItChanges() {
        let vision = LineColourVision()
        nonisolated(unsafe) var told = 0
        func watch() { withObservationTracking { _ = vision.differentiatesWithoutColor } onChange: { told += 1 } }
        watch()
        vision.differentiatesWithoutColor = false
        XCTAssertEqual(told, 0, "no change")
        vision.differentiatesWithoutColor = true
        XCTAssertEqual(told, 1)
        XCTAssertTrue(vision.differentiatesWithoutColor)
    }

    // MARK: - The app's source (no Linux test can build it)

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The 3D map's frame rate follows the setting, as the 2D map's does.
    func testThe3DFrameRateFollowsTheSetting() throws {
        let screen = try source("RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("@AppStorage(MapAmbienceSettings.frameRateKey) private var showsFrameRate = false"))
        let lines = screen.components(separatedBy: "\n")
        let shown = lines.indices.filter { lines[$0].contains("Map3DStatsButton(state:") }
        XCTAssertEqual(shown.count, 2)
        for index in shown {
            XCTAssertTrue(lines[max(0, index - 2)...index].contains { $0.contains("if !screenshotClean, showsFrameRate,") }, "line \(index + 1)")
        }
    }

    /// Every line's colour takes the system's setting, and the new line's
    /// card shows the colour its line will open in.
    func testTheScreensAskForTheSharedColours() throws {
        XCTAssertTrue(try source("RailwayGameApp/App/RailwayGameApp.swift").contains("LineColourVision.shared.differentiatesWithoutColor = isOn"))
        XCTAssertTrue(try source("RailwayGameApp/Views/Palette.swift")
            .contains(".effective(differentiateWithoutColor: LineColourVision.shared.differentiatesWithoutColor)"))
        XCTAssertTrue(try source("RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift").contains("lineColours = palette.mapColours(for: world.lines)"))
        XCTAssertTrue(try source("RailwayGameApp/Views/LineConfirmationCard.swift").contains("session.automaticLineConfirmationColor(palette: .current)"))
    }
}
