import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1285: rain and snow on the 3D map's surfaces
/// (`Map3DWeather.Surface`, `Map3DSurfaceWeather`, `Map3DWetSurface`), the
/// depth map lent as the rain's shelter (`Map3DShelter`) and the streaks
/// kept out from under a roof (`Map3DRain.reach`): the rules, the numbers
/// the shader holds beside them, and the wiring of `Map3DShaders.metal`
/// and `Map3DMetalView.swift` read as text (Metal is not built on Linux,
/// so these say the wiring is whole, not that it draws).
final class Map3DSurfaceWeatherTests: XCTestCase {
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func shader() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
    }

    private func metalView() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
    }

    /// The numbers of the shader's `constant <type> <name> = …;`.
    private func constant(_ name: String, in source: String) throws -> [Float] {
        let pattern = try NSRegularExpression(pattern: "constant float[234]? \(name) = ([^;]+);")
        let match = try XCTUnwrap(pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)), name)
        let text = String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))])
        return text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
    }

    /// The signature and the body of the shader's function that starts `head`.
    private func function(_ head: String, in source: String) throws -> (signature: String, body: String) {
        let start = try XCTUnwrap(source.range(of: head), head)
        let open = try XCTUnwrap(source.range(of: "{", range: start.upperBound..<source.endIndex))
        var depth = 0
        var index = open.lowerBound
        while index < source.endIndex {
            if source[index] == "{" { depth += 1 } else if source[index] == "}" {
                depth -= 1
                if depth == 0 { return (String(source[start.lowerBound..<open.lowerBound]), String(source[open.lowerBound...index])) }
            }
            index = source.index(after: index)
        }
        XCTFail("no end of \(head)")
        return ("", "")
    }

    private let clear = Map3DRain.none
    private let rain = Map3DRain(MapWeather(sky: .rain))
    private let snow = Map3DRain(MapWeather(sky: .rain), snow: true)
    private typealias Surface = Map3DWeather.Surface

    // MARK: Wet and dry

    /// Rain, a thunderstorm and a typhoon wet the ground through; on a map
    /// under snow the same day covers it and does not wet it; a clear day
    /// leaves it dry, on a map under snow too.
    func testWhatEachDayBringsTheGroundTo() {
        XCTAssertEqual(Surface.settled(under: clear), .dry)
        XCTAssertEqual(Surface.settled(under: Map3DRain(.clear, snow: true)), .dry)
        for sky in [MapWeather.Sky.rain, .thunderstorm, .typhoon] {
            XCTAssertEqual(Surface.settled(under: Map3DRain(MapWeather(sky: sky))), Surface(wetness: 1, snowCover: 0))
            XCTAssertEqual(Surface.settled(under: Map3DRain(MapWeather(sky: sky), snow: true)), Surface(wetness: 0, snowCover: 1))
        }
        XCTAssertTrue(Surface.dry.isDry)
        XCTAssertFalse(Surface(wetness: 0.01, snowCover: 0).isDry)
        XCTAssertFalse(Surface(wetness: 0, snowCover: 0.01).isDry)
        XCTAssertEqual(Surface(wetness: 3, snowCover: -1), Surface(wetness: 1, snowCover: 0), "kept within 0 and 1")
    }

    /// The ground wets as the rain goes on and dries after it, at a steady
    /// pace with no step, shown eased at both ends; the light's two
    /// seconds are not the ground's.
    func testTheGroundWetsAndDriesSmoothly() {
        var surface = Surface.dry
        let goal = Surface.settled(under: rain)
        var frames = 0, lastShown: Float = 0
        while surface.wetness < 1, frames < 10_000 {
            let next = surface.advanced(toward: goal, seconds: 1.0 / 60)
            XCTAssertGreaterThan(next.wetness, surface.wetness)
            XCTAssertLessThanOrEqual(next.wetness - surface.wetness, Float(1.0 / 60 / Surface.wettingSeconds) + 1e-6)
            XCTAssertLessThan(next.shown.wetness - lastShown, 0.001, "no step on the screen")
            XCTAssertEqual(next.snowCover, 0)
            lastShown = next.shown.wetness
            surface = next
            frames += 1
        }
        XCTAssertEqual(Double(frames) / 60, Surface.wettingSeconds, accuracy: 0.1)
        XCTAssertEqual(surface.advanced(toward: goal, seconds: 1), goal, "and stays wet")
        XCTAssertGreaterThan(Surface.wettingSeconds, Map3DWeather.changeSeconds * 5, "slower than the light turns")
        frames = 0
        while surface.wetness > 0, frames < 10_000 {
            let next = surface.advanced(toward: .dry, seconds: 1.0 / 60)
            XCTAssertLessThan(next.wetness, surface.wetness)
            XCTAssertLessThan(lastShown - next.shown.wetness, 0.001)
            lastShown = next.shown.wetness
            surface = next
            frames += 1
        }
        XCTAssertEqual(Double(frames) / 60, Surface.dryingSeconds, accuracy: 0.1)
        XCTAssertTrue(surface.isDry)
        XCTAssertGreaterThan(Surface.dryingSeconds, Surface.wettingSeconds, "it dries more slowly than it wets")
        // Eased: nothing at either end, half way at the middle.
        XCTAssertEqual(Surface(wetness: 0, snowCover: 1).shown, Surface(wetness: 0, snowCover: 1))
        XCTAssertEqual(Surface(wetness: 0.5, snowCover: 0.5).shown, Surface(wetness: 0.5, snowCover: 0.5))
        XCTAssertLessThan(Surface(wetness: 0.1, snowCover: 0).shown.wetness, 0.05)
        XCTAssertGreaterThan(Surface(wetness: 0.9, snowCover: 0).shown.wetness, 0.95)
    }

    /// Snow settles and melts the same way, more slowly; rain coming on a
    /// map that has been under snow is not this rule's (a map under snow
    /// has none), but the two numbers move apart all the same.
    func testSnowSettlesAndMelts() {
        var surface = Surface.dry
        for _ in 0..<Int(Surface.settlingSeconds * 60 / 2) { surface = surface.advanced(toward: Surface.settled(under: snow), seconds: 1.0 / 60) }
        XCTAssertEqual(surface.snowCover, 0.5, accuracy: 0.01)
        XCTAssertEqual(surface.wetness, 0)
        for _ in 0..<Int(Surface.settlingSeconds * 60) { surface = surface.advanced(toward: Surface.settled(under: snow), seconds: 1.0 / 60) }
        XCTAssertEqual(surface.snowCover, 1)
        for _ in 0..<Int(Surface.meltingSeconds * 60 / 4) { surface = surface.advanced(toward: .dry, seconds: 1.0 / 60) }
        XCTAssertEqual(surface.snowCover, 0.75, accuracy: 0.01)
        let both = Surface(wetness: 1, snowCover: 0).advanced(toward: Surface(wetness: 0, snowCover: 1), seconds: 0.5)
        XCTAssertLessThan(both.wetness, 1)
        XCTAssertGreaterThan(both.snowCover, 0)
    }

    /// The game's clock hurries it: at a fast speed the ground is wet 20
    /// game minutes into the rain and dry 90 after it, so a rain that
    /// ends at midnight has dried before sunrise; a frame after a long
    /// wait (the map left and opened again) is half a second at most.
    func testTheGamesClockHurriesIt() {
        let goal = Surface.settled(under: rain)
        XCTAssertEqual(Surface.dry.advanced(toward: goal, seconds: 1.0 / 60, gameSeconds: Surface.wettingGameSeconds), goal)
        XCTAssertEqual(Surface.dry.advanced(toward: goal, seconds: 1.0 / 60, gameSeconds: Surface.wettingGameSeconds / 2).wetness, 0.5, accuracy: 1e-5)
        XCTAssertEqual(goal.advanced(toward: .dry, seconds: 1.0 / 60, gameSeconds: Surface.dryingGameSeconds), .dry)
        XCTAssertLessThanOrEqual(Surface.dryingGameSeconds, 5 * 3_600.0, "dry before a summer sunrise")
        XCTAssertEqual(Surface.dry.advanced(toward: goal, seconds: 1.0 / 60, gameSeconds: 1.0 / 60).wetness, Float(1.0 / 60 / Surface.wettingSeconds),
                       accuracy: 1e-7, "at 1× the screen's seconds set the pace")
        XCTAssertEqual(Surface.dry.advanced(toward: goal, seconds: 3_600).wetness, Float(Surface.longestStep / Surface.wettingSeconds), accuracy: 1e-6)
        XCTAssertEqual(Surface.dry.advanced(toward: goal, seconds: -5, gameSeconds: -5), .dry, "time does not run back")
    }

    /// The first frame shows the day as it is by now (a map opened on a
    /// day of rain is wet, not wetting); paused, the ground neither wets
    /// nor dries; the game's clock set back (a save loaded) moves nothing.
    func testTheViewsStateFromFrameToFrame() {
        var weather = Map3DSurfaceWeather()
        XCTAssertEqual(weather.surface, .dry)
        weather.advance(to: 100, rain: rain, gameSecond: 5_000, paused: false, reduceMotion: false, drawnLooksDown: nil)
        XCTAssertEqual(weather.surface, Surface(wetness: 1, snowCover: 0))
        XCTAssertEqual(Array(weather.rows(mapDrawn: true)[..<4]), [1, 0, 0, 0], "wet, and no shelter until the map is drawn for it")
        XCTAssertTrue(weather.shelter.looksDown)
        // The rain ends; paused, nothing dries.
        for frame in 1...120 { weather.advance(to: 100 + Double(frame) / 60, rain: clear, gameSecond: 5_000, paused: true, reduceMotion: false, drawnLooksDown: true) }
        XCTAssertEqual(weather.surface.wetness, 1)
        weather.advance(to: 103, rain: clear, gameSecond: 5_000, paused: false, reduceMotion: false, drawnLooksDown: true)
        XCTAssertLessThan(weather.surface.wetness, 1)
        XCTAssertGreaterThan(weather.surface.wetness, 0.99, "one frame's worth, however long the pause")
        let before = weather.surface
        weather.advance(to: 103, rain: clear, gameSecond: 1_000, paused: false, reduceMotion: false, drawnLooksDown: true)
        XCTAssertEqual(weather.surface, before, "the clock set back, no time passed")
        weather.advance(to: 103.01, rain: clear, gameSecond: 1_000 + Int64(Surface.dryingGameSeconds), paused: false, reduceMotion: false, drawnLooksDown: true)
        XCTAssertTrue(weather.surface.isDry, "the game's clock ran on")
        // Reduce Motion stills the trees, not the weather.
        var reduced = Map3DSurfaceWeather()
        reduced.advance(to: 0, rain: clear, gameSecond: 0, paused: false, reduceMotion: true, drawnLooksDown: nil)
        for frame in 1...60 { reduced.advance(to: Double(frame) / 60, rain: rain, gameSecond: 0, paused: false, reduceMotion: true, drawnLooksDown: nil) }
        XCTAssertGreaterThan(reduced.surface.wetness, 0)
        // With no game clock (a preview) the screen's seconds alone.
        var preview = Map3DSurfaceWeather()
        preview.advance(to: 0, rain: clear, gameSecond: nil, paused: false, reduceMotion: false, drawnLooksDown: nil)
        preview.advance(to: 0.5, rain: rain, gameSecond: nil, paused: false, reduceMotion: false, drawnLooksDown: nil)
        XCTAssertEqual(preview.surface.wetness, Float(0.5 / Surface.wettingSeconds), accuracy: 1e-6)
    }

    /// A clear, dry day is drawn exactly as before this decision: nothing
    /// on the surfaces, no shelter, the sun's rows and the soft shadows'
    /// strength untouched to the last bit.
    func testAClearDayIsAsItWas() throws {
        var weather = Map3DSurfaceWeather()
        let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: Map3DPoint(0.4, 0.8, 0.3), size: 2_048))
        let lighting = Map3DLighting(minute: 13 * 60)
        let rows = Map3DSunShadow.rows(region, lighting: lighting)
        for frame in 0..<300 {
            weather.advance(to: Double(frame) / 60, rain: clear, gameSecond: Int64(frame) * 10, paused: frame % 50 > 40, reduceMotion: false,
                            drawnLooksDown: frame < 5 ? nil : false)
            XCTAssertEqual(weather.rows(mapDrawn: true), [Float](repeating: 0, count: 12))
            XCTAssertEqual(weather.shelter, Map3DShelter())
            XCTAssertEqual(weather.shelter.sunRows(rows), rows)
            XCTAssertEqual(weather.shelter.blobStrength(alone: Map3DSunShadow.blobStrength(lighting, drawn: false),
                                                        withSun: Map3DSunShadow.blobStrength(lighting, drawn: true)),
                           Map3DSunShadow.blobStrength(lighting, drawn: true))
            XCTAssertFalse(Map3DSurfaceWeather.wantsShelter(rain: clear, surface: weather.surface))
        }
        XCTAssertEqual(Map3DShelter().sunShare, 1)
        XCTAssertFalse(Map3DShelter().looksDown)
    }

    // MARK: The shelter

    /// The one depth map changes hands with no frame that reads it for the
    /// wrong use: the sun's shadows fade out first, the map is then asked
    /// to look down, and the shelter is trusted only once the map drawn
    /// does; after the rain, the other way round once the ground has dried.
    func testTheMapChangesHands() {
        var weather = Map3DSurfaceWeather()
        var drawn: Bool? = false          // what the view's map holds: the sun's
        var time = 0.0
        var second: Int64 = 0
        var sawSunFade = false, sawShelter = false
        func frame(_ rain: Map3DRain, redrawAfter frames: Int = 6) {
            time += 1.0 / 60
            second += 1
            weather.advance(to: time, rain: rain, gameSecond: second, paused: false, reduceMotion: false, drawnLooksDown: drawn)
            let shelter = weather.shelter
            XCTAssertFalse(shelter.sunShare > 0 && shelter.shelterShare > 0, "never both")
            if shelter.shelterShare > 0 { XCTAssertEqual(drawn, true, "the shelter only from a map drawn from above") }
            if shelter.sunShare > 0 { XCTAssertFalse(shelter.looksDown, "the sun's shadows only while the map is asked for the sun") }
            XCTAssertEqual(weather.rows(mapDrawn: true)[2], shelter.shelterShare)
            XCTAssertEqual(weather.rows(mapDrawn: false)[2], 0, "no map this frame, no shelter")
        }
        frame(clear)
        XCTAssertEqual(weather.shelter.sunShare, 1)
        // The rain comes: the shadows fade over fadeSeconds, the map still the sun's.
        var frames = 0
        while !weather.shelter.looksDown, frames < 600 {
            let was = weather.shelter.sunShare
            frame(rain)
            XCTAssertLessThan(weather.shelter.sunShare, was)
            XCTAssertEqual(weather.shelter.shelterShare, 0)
            sawSunFade = sawSunFade || (weather.shelter.sunShare > 0 && weather.shelter.sunShare < 1)
            frames += 1
        }
        XCTAssertEqual(Double(frames) / 60, Map3DShelter.fadeSeconds, accuracy: 0.05)
        XCTAssertTrue(sawSunFade)
        // The view has not drawn it again yet (its interval): nothing sheltered.
        for _ in 0..<10 { frame(rain) }
        XCTAssertEqual(weather.shelter.shelterShare, 0)
        XCTAssertEqual(weather.shelter.sunShare, 0)
        // Drawn from above: the shelter fades in.
        drawn = true
        frames = 0
        while weather.shelter.shelterShare < 1, frames < 600 {
            frame(rain)
            sawShelter = sawShelter || (weather.shelter.shelterShare > 0 && weather.shelter.shelterShare < 1)
            frames += 1
        }
        XCTAssertEqual(Double(frames) / 60, Map3DShelter.fadeSeconds, accuracy: 0.05)
        XCTAssertTrue(sawShelter)
        // The camera goes underground and back: no map, nothing sheltered, then again.
        drawn = nil
        frame(rain)
        XCTAssertEqual(weather.shelter.shelterShare, 0)
        drawn = true
        for _ in 0..<60 { frame(rain) }
        XCTAssertEqual(weather.shelter.shelterShare, 1)
        // The rain goes on until the ground is wet through; then it ends:
        // the shelter stays while the ground is wet.
        second += Int64(Surface.wettingGameSeconds)
        frame(rain)
        XCTAssertEqual(weather.surface.wetness, 1)
        for _ in 0..<120 { frame(clear) }
        XCTAssertEqual(weather.shelter.shelterShare, 1, "the dry patch under the canopy stays while the ground beside it is wet")
        XCTAssertGreaterThan(weather.surface.wetness, 0.9)
        second += Int64(Surface.dryingGameSeconds)
        frame(clear)
        XCTAssertTrue(weather.surface.isDry)
        frames = 0
        while weather.shelter.looksDown, frames < 600 { frame(clear); frames += 1 }
        XCTAssertEqual(weather.shelter.shelterShare, 0)
        XCTAssertEqual(weather.shelter.sunShare, 0, "the map still looks down: no sun shadows from it")
        for _ in 0..<10 { frame(clear) }
        XCTAssertEqual(weather.shelter.sunShare, 0)
        // Drawn for the sun again: its shadows fade in.
        drawn = false
        for _ in 0..<60 { frame(clear) }
        XCTAssertEqual(weather.shelter, Map3DShelter())
        // By night no map is drawn for the sun: the share is ready all the same.
        var night = Map3DShelter(wantsShelter: true)
        night.advance(wantsShelter: true, drawnLooksDown: true, elapsed: 1)
        XCTAssertEqual(night.shelterShare, 1)
        night.advance(wantsShelter: false, drawnLooksDown: true, elapsed: 1)
        night.advance(wantsShelter: false, drawnLooksDown: true, elapsed: 1)
        XCTAssertEqual(night.sunShare, 0)
        night.advance(wantsShelter: false, drawnLooksDown: nil, elapsed: 1)
        XCTAssertEqual(night.sunShare, 1)
    }

    /// The shelter's map looks straight down, exactly: its depth runs down
    /// alone, which is how the shader knows it (`map3dLooksDown`) and how
    /// the view does; the sun's own never is, at its lowest or overhead.
    func testTheSheltersMapLooksStraightDown() throws {
        XCTAssertEqual(Map3DShelter.overhead, .up)
        let down = try XCTUnwrap(Map3DSunShadow.region(camera: Map3DCamera(target: Map3DPoint(1_234, 0, -987), distance: 300), sun: Map3DShelter.overhead,
                                                       size: 2_048))
        XCTAssertTrue(Map3DShelter.looksDown(down))
        let matrix = down.matrix.columns
        XCTAssertEqual(matrix[2], 0, "the depth takes nothing from x")
        XCTAssertEqual(matrix[10], 0, "nor from z")
        XCTAssertLessThan(matrix[6], 0, "deeper as it goes down")
        // A place under another is deeper in the map; beside it, the same.
        func depth(_ x: Float, _ y: Float, _ z: Float) -> Float { matrix[2] * x + matrix[6] * y + matrix[10] * z + matrix[14] }
        XCTAssertGreaterThan(depth(1_234, 0, -987), depth(1_234, 6, -987))
        XCTAssertEqual(depth(1_200, 3, -950), depth(1_260, 3, -1_000))
        XCTAssertTrue((0...1).contains(depth(1_234, 0, -987)) && (0...1).contains(depth(1_234, 40, -987)), "a canopy and the ground under it, both in the map")
        for sun in [Map3DPoint(0.4, 0.8, 0.3), Map3DPoint(1, 0.01, 0), Map3DPoint(0.001, 1, 0), Map3DPoint(0, 1, 0.0005)] {
            let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 300, sun: sun, size: 2_048))
            XCTAssertFalse(Map3DShelter.looksDown(region), "\(sun)")
            let columns = region.matrix.columns
            XCTAssertTrue(columns[2] != 0 || columns[10] != 0, "\(sun)")
        }
    }

    /// While the map is the shelter's the sun's rows keep the matrix and
    /// the bias (the shelter reads them) and lose only the strength; the
    /// soft shadows under things are then as on a day with no sun map.
    func testTheSunsRowsWhileTheMapIsLent() throws {
        let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: Map3DShelter.overhead, size: 2_048))
        let lighting = Map3DLighting(minute: 13 * 60)
        let rows = Map3DSunShadow.rows(region, lighting: lighting)
        XCTAssertEqual(rows.count, 20)
        XCTAssertGreaterThan(rows[16], 0)
        var shelter = Map3DShelter(wantsShelter: true)
        XCTAssertEqual(shelter.sunShare, 0)
        var lent = shelter.sunRows(rows)
        XCTAssertEqual(lent[16], 0)
        XCTAssertEqual(Array(lent[..<16]), Array(rows[..<16]))
        XCTAssertEqual(Array(lent[17...]), Array(rows[17...]))
        XCTAssertGreaterThan(lent[19], 0, "the depth's bias, which the shelter reads")
        XCTAssertEqual(shelter.blobStrength(alone: 0.5, withSun: 0.2), 0.5)
        shelter = Map3DShelter()
        shelter.advance(wantsShelter: true, drawnLooksDown: false, elapsed: Map3DShelter.fadeSeconds / 2)
        lent = shelter.sunRows(rows)
        XCTAssertEqual(lent[16], rows[16] * 0.5, accuracy: 1e-6)
        XCTAssertEqual(shelter.blobStrength(alone: 0.5, withSun: 0.2), 0.35, accuracy: 1e-6)
        XCTAssertEqual(Map3DShelter().sunRows([1, 2, 3]), [1, 2, 3], "too short to be the sun's rows")
        XCTAssertTrue(Map3DSurfaceWeather.wantsShelter(rain: rain, surface: .dry))
        XCTAssertTrue(Map3DSurfaceWeather.wantsShelter(rain: clear, surface: Surface(wetness: 0.2, snowCover: 0)))
        XCTAssertTrue(Map3DSurfaceWeather.wantsShelter(rain: clear, surface: Surface(wetness: 0, snowCover: 0.2)))
    }

    // MARK: How a wet face is drawn

    /// Smooth faces darken more and take the sheen; porous ones only
    /// darken; after dark what the night keeps lit (the player's track
    /// bed) is not darkened at all and the rest by half, so the line is no
    /// harder to see in the rain than on a dry night.
    func testHowMuchDarkerAWetFaceIs() {
        typealias Wet = Map3DWetSurface
        XCTAssertEqual(Wet.darkening(.smooth, wet: 1, night: 0, kept: 0), Wet.smoothDarkening)
        XCTAssertEqual(Wet.darkening(.porous, wet: 1, night: 0, kept: 0), Wet.porousDarkening)
        XCTAssertGreaterThan(Wet.smoothDarkening, Wet.porousDarkening)
        XCTAssertLessThanOrEqual(Wet.smoothDarkening, 0.4, "darker, not black")
        XCTAssertEqual(Wet.darkening(.none, wet: 1, night: 0, kept: 0), 0)
        XCTAssertEqual(Wet.darkening(.smooth, wet: 0, night: 0.5, kept: 0), 0)
        XCTAssertEqual(Wet.darkening(.smooth, wet: 0.5, night: 0, kept: 0), Wet.smoothDarkening / 2)
        for kind in [Wet.Kind.smooth, .porous] {
            XCTAssertEqual(Wet.darkening(kind, wet: 1, night: 1, kept: 1), 0, "the track bed by night: as dry")
            XCTAssertEqual(Wet.darkening(kind, wet: 1, night: 1, kept: 0), Wet.darkening(kind, wet: 1, night: 0, kept: 0) * Wet.nightShare, accuracy: 1e-6)
            XCTAssertEqual(Wet.darkening(kind, wet: 1, night: 0, kept: 1), Wet.darkening(kind, wet: 1, night: 0, kept: 0), "by day the bed is wet as the rest")
            var last = Wet.darkening(kind, wet: 1, night: 0, kept: 1)
            for step in 1...10 {
                let now = Wet.darkening(kind, wet: 1, night: Float(step) / 10, kept: 1)
                XCTAssertLessThan(now, last, "less and less as the night falls")
                last = now
            }
        }
        XCTAssertEqual(Wet.kind(of: .paving), .smooth)
        XCTAssertEqual(Wet.kind(of: .roof), .smooth)
        XCTAssertEqual(Wet.kind(of: .ballast), .porous)
        XCTAssertEqual(Wet.kind(of: .grass), .porous)
        XCTAssertEqual(Wet.railTop, Map3DPalette.railTop)
    }

    /// The sheen is soft: next to nothing looked at from above, at most a
    /// little over half a mirror at the edge of sight, none when dry.
    func testTheSheenIsSoft() {
        typealias Wet = Map3DWetSurface
        XCTAssertEqual(Wet.sheen(wet: 1, cosine: 1), Wet.sheenHeadOn * Wet.sheenShare, accuracy: 1e-7)
        XCTAssertLessThan(Wet.sheen(wet: 1, cosine: 1), 0.02)
        XCTAssertLessThan(Wet.sheen(wet: 1, cosine: 0.7), 0.03, "the usual view from over the map: hardly any")
        XCTAssertEqual(Wet.sheen(wet: 1, cosine: 0), Wet.sheenShare, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(Wet.sheenShare, 0.6)
        XCTAssertEqual(Wet.sheen(wet: 0, cosine: 0.1), 0)
        var last = Wet.sheen(wet: 1, cosine: 1)
        for step in 1...20 {
            let now = Wet.sheen(wet: 1, cosine: 1 - Float(step) / 20)
            XCTAssertGreaterThan(now, last)
            last = now
        }
        XCTAssertEqual(Wet.sheen(wet: 0.5, cosine: 0.3), Wet.sheen(wet: 1, cosine: 0.3) / 2, accuracy: 1e-7)
        XCTAssertEqual(Wet.sheen(wet: 1, cosine: -0.4), Wet.sheen(wet: 1, cosine: 0))
    }

    /// The shader holds the same numbers, and tells the smooth surfaces by
    /// the same list.
    func testTheShaderHoldsTheSameNumbers() throws {
        typealias Wet = Map3DWetSurface
        let source = try shader()
        XCTAssertEqual(try constant("wetDarkening", in: source), [Wet.smoothDarkening, Wet.porousDarkening])
        XCTAssertEqual(try constant("wetSaturation", in: source), [Wet.porousSaturation])
        XCTAssertEqual(try constant("wetWall", in: source), [Wet.wallShare])
        XCTAssertEqual(try constant("wetSheen", in: source), [Wet.sheenHeadOn, Wet.sheenShare])
        XCTAssertEqual(try constant("wetNight", in: source), [Wet.nightShare])
        XCTAssertEqual(try constant("snowHeld", in: source), [Wet.snowOnGround, Wet.snowOnPaving, Wet.snowOnRoad, Wet.snowOnTrackBed])
        func channels(_ hex: UInt32) -> [Float] { [Float(hex >> 16 & 0xFF) / 255, Float(hex >> 8 & 0xFF) / 255, Float(hex & 0xFF) / 255] }
        for (name, hex) in [("snowColour", Wet.snowColour), ("railTop", UInt32(0xC9CED4))] {
            let held = try constant(name, in: source)
            XCTAssertEqual(held.count, 3)
            for (one, other) in zip(held, channels(hex)) { XCTAssertEqual(one, other, accuracy: 1e-6, name) }
        }
        XCTAssertEqual(Map3DPalette.railTop, Map3DColor.rgb(0xC9CED4), "the colour the shader knows a rail's top by")
        XCTAssertTrue(Map3DLook.kept.contains(Map3DPalette.railTop), "and the model look keeps it")
        XCTAssertGreaterThan(Wet.snowOnGround, Wet.snowOnPaving)
        XCTAssertGreaterThan(Wet.snowOnPaving, Wet.snowOnRoad)
        XCTAssertGreaterThan(Wet.snowOnRoad, Wet.snowOnTrackBed, "the line shows on the white")
        let smooth = Map3DSurface.allCases.filter { Wet.kind(of: $0) == .smooth }.map(\.rawValue)
        XCTAssertEqual(smooth, [1, 3, 4, 12, 22, 23])
        let weathered = try function("static inline Map3DWeathered map3dWeathered(", in: source).body
        XCTAssertTrue(weathered.contains(
            "if (surface == 1u || surface == 3u || surface == 4u || surface == 12u || surface == 22u || surface == 23u) { glossy = 1.0; }"))
        XCTAssertEqual(Map3DSurface.ballast.rawValue, 2)
        XCTAssertTrue(weathered.contains(
            "held = surface == 2u ? snowHeld.w : (surface == 22u || surface == 23u) ? snowHeld.z : surface == 1u ? snowHeld.y : snowHeld.x;"))
        for line in [
            "float wet = wetness * reached * smoothstep(-0.2, 0.0, normal.y) * mix(wetWall, 1.0, smoothstep(0.25, 0.8, normal.y));",
            "float darkening = mix(wetDarkening.y, wetDarkening.x, glossy) * wet * (1.0 - kept * night) * mix(1.0, wetNight, night);",
            "colour = mix(float3(grey), colour, 1.0 + wetSaturation * wet * (1.0 - glossy)) * (1.0 - darkening);",
            "float share = (wetSheen.x + (1.0 - wetSheen.x) * away * away * away * away * away) * wetSheen.y * wet * uniforms.mirror.x;",
            "float snow = snowCover * reached * held * smoothstep(0.35, 0.8, normal.y);",
        ] {
            XCTAssertTrue(weathered.contains(line), line)
        }
    }

    /// In the shader: a clear day returns at once with the face as it was;
    /// a train, glass, water and lamps are never touched; the sheen only on
    /// smooth faces that look up, where reflections are drawn; nothing
    /// under a roof; and the near city and the far one are both weathered,
    /// after every light of their own was worked out from the dry colour.
    func testWhatTheShaderLeavesAlone() throws {
        let source = try shader()
        let weathered = try function("static inline Map3DWeathered map3dWeathered(", in: source).body
        let early = try XCTUnwrap(weathered.range(of: "if (wetness + snowCover <= 0.0 || lit > 0.5) { return weathered; }"))
        let first = try XCTUnwrap(weathered.range(of: "float glossy"))
        XCTAssertLessThan(early.lowerBound, first.lowerBound, "before anything is worked out")
        XCTAssertTrue(weathered.contains("Map3DWeathered weathered = { base, mirrored };"))
        // Glass (−5, −10, −13, −15, −16, −17), water (−3), a lamp's head (−2), a floodlit face (−12) and steel (−14) fall to the last branch.
        XCTAssertTrue(weathered.contains("""
            } else {
                return weathered;
            }
        """))
        XCTAssertTrue(weathered.contains("if (sheen && glossy > 0.0 && normal.y > 0.5 && uniforms.mirror.x > 0.0) {"))
        XCTAssertTrue(weathered.contains("if (share > float(weathered.mirrored.a)) {"), "never less of a mirror than it was")
        let open = try XCTUnwrap(weathered.range(of: "float reached = map3dOpenSky(world, uniforms, sunShadow, enableSunShadow);"))
        let dry = try XCTUnwrap(weathered.range(of: "if (reached <= 0.0) { return weathered; }"))
        XCTAssertLessThan(open.lowerBound, dry.lowerBound)
        XCTAssertTrue(weathered.contains("kept = 1.0;"), "a rail's top is the line: not darkened after dark")

        XCTAssertEqual(source.components(separatedBy: "map3dWeathered(").count - 1, 3, "the rule, the near city and the far")
        let near = try function("static inline half4 map3dShadeCore(", in: source).body
        let lights = try XCTUnwrap(near.range(of: "glow += base * stockLit * in.lit * map3dNightFall(lights);"))
        let call = try XCTUnwrap(near.range(of: """
            Map3DWeathered weathered = map3dWeathered(base, mirrored, in.layer, in.lit, kept, normal, in.world, toEye, uniforms, sunShadow,
                                                      enableSunShadow, enableReflections);
        """))
        let lit = try XCTUnwrap(near.range(of: "return map3dLit(base, glow, mirrored, normal, in.world, sunSeen, uniforms, true, kept, skyline);"))
        XCTAssertLessThan(lights.lowerBound, call.lowerBound, "the lamps' pools and the track's light from the dry colour")
        XCTAssertLessThan(call.lowerBound, lit.lowerBound)
        XCTAssertEqual(near.components(separatedBy: "return map3dLit(").count - 1, 1)
        let far = try function("half4 map3dFarShade(", in: source).body
        XCTAssertTrue(far.contains("""
            Map3DWeathered weathered = map3dWeathered(base, mirrored, in.layer, 0.0, 0.0, normal, in.world, float3(0.0, 1.0, 0.0), uniforms, sunShadow,
                                                      kEnableSunShadow, false);
        """))
    }

    /// The shelter in the shader: everything is open to the sky unless
    /// the map is the shelter's and trusted; the sun's shadows read the
    /// same map as before; a glass roof is drawn into the map only when
    /// it looks straight down (it keeps the rain off but casts no shadow).
    func testTheShelterInTheShader() throws {
        let source = try shader()
        let open = try function("static inline float map3dOpenSky(", in: source).body
        XCTAssertTrue(open.contains("float trusted = uniforms.surface.z;"))
        XCTAssertTrue(open.contains("if (!enableSunShadow || trusted <= 0.0) { return 1.0; }"))
        XCTAssertTrue(open.contains("if (edge >= 1.0 || at.z <= 0.0 || at.z >= 1.0) { return 1.0; }"), "past the map, open")
        XCTAssertTrue(open.contains("float4 at = uniforms.sunMatrix * float4(world, 1.0);"))
        XCTAssertEqual(open.components(separatedBy: "sample_compare(").count - 1, 1, "one look-up")
        XCTAssertTrue(source.contains("""
        static inline bool map3dLooksDown(float4x4 sun) {
            return sun[0].z == 0.0 && sun[2].z == 0.0;
        }
        """))
        for head in ["vertex float4 map3dSunDepthVertex(", "vertex float4 map3dCompactSunDepthVertex(", "vertex float4 map3dSunDepthInstancedVertex("] {
            let body = try function(head, in: source).body
            XCTAssertTrue(body.contains(") && !map3dLooksDown(sun)) { return float4(2.0, 2.0, 2.0, 1.0); }"), head)
        }
        XCTAssertEqual(source.components(separatedBy: "!map3dLooksDown(sun)").count - 1, 3)
        // The sun's own shadows are read as they were.
        XCTAssertTrue(source.contains("return map3dSunSeenImpl(world, normal, uniforms, sunShadow, kEnableSunShadow, kShadowSingleTap);"))
        // Decision 1299 adds a fifth `uniforms.surface.z` read in `map3dRoadPoolOverhead`.
        // Decision 2326 reads the snow twice more: a road's pools of light and a lamp's.
        // Decision 2419: whether the map lies under snow once, and the snow on a road twice (`map3dRoadSnow`).
        XCTAssertEqual(source.components(separatedBy: "uniforms.surface.").count - 1, 10,
                       "wet, snow, shelter trust on ground/rain, road-pool bridge occlusion, the lamps' light on snow, and a map under snow")
    }

    /// The Metal view: the map is asked for from above while the shelter
    /// wants it, by night too; a tree is no roof; the rows go in after the
    /// sun's, and nothing is sheltered on a frame with no map.
    func testTheViewLendsTheMap() throws {
        let view = try metalView()
        for line in [
            "let down = surfaceWeather.shelter.looksDown",
            "guard sunDrawing != nil, let plan = sunPlan, down || Map3DSunShadow.strength(shown) > 0, let device,",
            "let wanted = Map3DSunShadow.region(camera: camera, sun: down ? Map3DShelter.overhead : shown.sunDirection, size: plan.size)",
            "if !sunSceneChanged, !drawn.isStale(for: wanted), Map3DShelter.looksDown(drawn) == down { return (drawn, nil) }",
            "let redrawInterval = Map3DShelter.redrawsAtOnce(drawn: drawn, wanted: wanted)",
            "? 0 : Map3DShelter.redrawInterval(planInterval: plan.interval, looksDown: down, sunStrength: Map3DSunShadow.strength(shown))",
            "if drawn.size == wanted.size, drawn.extent == wanted.extent, now - sunDrawnAt < redrawInterval { return (drawn, nil) }",
            "let shelters = Map3DShelter.looksDown(region)",
            "if shelters, Map3DFoliage.models[run.model] != nil { continue }",
            "+ surfaceWeather.shelter.sunRows(Map3DSunShadow.rows(sun, lighting: shown, taps: sunPlan?.taps ?? Map3DSunShadow.taps))",
            "+ surfaceWeather.rows(mapDrawn: sun != nil)",
            "+ [surfaceWeather.shelter.blobStrength(alone: Map3DSunShadow.blobStrength(shown, drawn: false),",
            "withSun: Map3DSunShadow.blobStrength(shown, drawn: sun != nil)),",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
        let sun = try XCTUnwrap(view.range(of: "+ surfaceWeather.shelter.sunRows("))
        let surface = try XCTUnwrap(view.range(of: "+ surfaceWeather.rows(mapDrawn: sun != nil)"))
        let grade = try XCTUnwrap(view.range(of: "+ Map3DNightGlow.grade(for: shown).floats"))
        XCTAssertLessThan(sun.lowerBound, surface.lowerBound)
        XCTAssertLessThan(surface.lowerBound, grade.lowerBound)
        let advanced = try XCTUnwrap(view.range(of: "surfaceWeather.advance(to: start,"))
        let wanted = try XCTUnwrap(view.range(of: "wantedSunRegion(at: start)"))
        XCTAssertLessThan(advanced.lowerBound, wanted.lowerBound, "the frame's state before the map is asked for")
    }

    /// Decision 1295: night-only overhead shelter maps redraw at most once per
    /// `Map3DSunShadow.loweredInterval` (1.0 s) while panning, whereas daytime
    /// sun-shadow plans keep their own cadence (0.25 s) and already-throttled
    /// plans are never sped up.
    func testNightShelterRedrawIntervalThrottlesOnlyAtNight() {
        XCTAssertEqual(
            Map3DShelter.redrawInterval(planInterval: Map3DSunShadow.interval, looksDown: true, sunStrength: 0),
            Map3DSunShadow.loweredInterval
        )
        XCTAssertEqual(
            Map3DShelter.redrawInterval(planInterval: Map3DSunShadow.interval, looksDown: true, sunStrength: 0.4),
            Map3DSunShadow.interval
        )
        XCTAssertEqual(
            Map3DShelter.redrawInterval(planInterval: Map3DSunShadow.interval, looksDown: false, sunStrength: 0),
            Map3DSunShadow.interval
        )
        XCTAssertEqual(
            Map3DShelter.redrawInterval(planInterval: 2.0, looksDown: true, sunStrength: 0),
            2.0
        )
    }

    // MARK: No rain under a roof

    /// Each streak is taken to fall at a place of its own, 1.5 to 12 m
    /// from the eye along the line of sight through its head, spread
    /// evenly by ratio; the camera's rows are the sky's own first four.
    func testWhereAStreakFalls() {
        let seeds = Map3DRain(MapWeather(sky: .typhoon)).seeds(.full)
        XCTAssertGreaterThan(seeds.count, 400)
        var near = 0, far = 0
        for index in stride(from: 0, to: seeds.count, by: 4) {
            let reach = Map3DRain.reach(x: seeds[index], y: seeds[index + 1])
            XCTAssertGreaterThanOrEqual(reach, Map3DRain.nearestReach)
            XCTAssertLessThan(reach, Map3DRain.farthestReach)
            if reach < 3 { near += 1 }
            if reach > 6 { far += 1 }
        }
        let count = seeds.count / 4
        XCTAssertEqual(Double(near) / Double(count), 1.0 / 3, accuracy: 0.08, "a third within 3 m (by ratio)")
        XCTAssertEqual(Double(far) / Double(count), 1.0 / 3, accuracy: 0.08, "a third past 6 m")
        XCTAssertEqual(Map3DRain.reach(x: 0, y: 0), Map3DRain.nearestReach)

        var camera = Map3DCamera(target: Map3DPoint(500, 0, -200), distance: 80, heading: 0.7, viewport: (1_194, 834))
        camera.framingShift = CameraFramingShift(x: 0.2, y: -0.1)
        let rows = Map3DRain.cameraRows(camera)
        XCTAssertEqual(rows.count, 16)
        XCTAssertEqual(rows, Array(Map3DSky(Map3DLighting(minute: 720)).floats(camera: camera).prefix(16)), "the sky's own rows")
        // The middle of the picture (moved aside by the framing shift): straight along the way the camera looks.
        let middleX = (1 + rows[14]) / 2 * 1_194, middleY = (1 - rows[15]) / 2 * 834
        let middle = Map3DRain.place(headX: middleX, headY: middleY, width: 1_194, height: 834, seedX: 0.37, seedY: 0.81, cameraRows: rows, eye: camera.eye)
        let reach = Map3DRain.reach(x: 0.37, y: 0.81)
        let along = middle - camera.eye
        XCTAssertEqual(along.length, reach, accuracy: 1e-3)
        XCTAssertEqual(along.dot(Map3DPoint(rows[0], rows[1], rows[2])), reach, accuracy: 1e-3)
        // Any head: its place is on the screen where its head is.
        for (x, y) in [(100.0, 80.0), (1_100, 700), (597, 30)] as [(Float, Float)] {
            let place = Map3DRain.place(headX: x, headY: y, width: 1_194, height: 834, seedX: 0.11, seedY: 0.52, cameraRows: rows, eye: camera.eye)
            let distance = (place - camera.eye).length
            XCTAssertEqual(distance, Map3DRain.reach(x: 0.11, y: 0.52), accuracy: 1e-3)
            let clip = camera.viewProjection.project(place)
            XCTAssertEqual(clip?.x ?? .nan, x / 1_194 * 2 - 1, accuracy: 2e-3)
            XCTAssertEqual(clip?.y ?? .nan, 1 - y / 834 * 2, accuracy: 2e-3)
        }
    }

    /// The rain in the shader and the view: the streaks read the frame's
    /// uniforms, the camera's rows and the shelter map, are tested against
    /// the scene's depth, and are left out under a roof; the lightning is
    /// nearest of all, so the test never hides it.
    func testTheRainStaysOutFromUnderARoof() throws {
        let source = try shader()
        XCTAssertEqual(try constant("rainReach", in: source), [Map3DRain.nearestReach, Map3DRain.farthestReach])
        XCTAssertEqual(try constant("rainReachHash", in: source), [Map3DRain.reachHash.x, Map3DRain.reachHash.y])
        let rain = try function("vertex Map3DRainOut map3dRainVertex(", in: source)
        for part in ["constant Map3DUniforms &uniforms [[buffer(1)]]", "const device float4 *seeds [[buffer(2)]]",
                     "constant Map3DRainUniforms &rain [[buffer(3)]]", "constant Map3DRainCamera &camera [[buffer(4)]]",
                     "depth2d<float> sunShadow [[texture(1)]]"] {
            XCTAssertTrue(rain.signature.contains(part), part)
        }
        for line in [
            "out.position = float4(c, 1.0, 1.0);",
            "float2 screen = float2(head.x / size.x * 2.0 - 1.0, 1.0 - head.y / size.y * 2.0) - camera.lens.zw;",
            "float3 way = normalize(camera.look.xyz + camera.side.xyz * (screen.x * camera.lens.x) + camera.up.xyz * (screen.y * camera.lens.y));",
            "float3 place = uniforms.eye.xyz + way * (rainReach.x * pow(rainReach.y / rainReach.x, fract(dot(seed.xy, rainReachHash))));",
            "float depth = clamp(clip.z / max(clip.w, 1e-6), 0.0, 1.0);",
            "out.position = float4(p.x / size.x * 2.0 - 1.0, 1.0 - p.y / size.y * 2.0, depth, 1.0);",
            "if (uniforms.surface.z > 0.5) {",
            "if (sunShadow.sample(s, uv, level(0)) < at.z - uniforms.sunShadow.w) { out.position = float4(0.0, 0.0, -1.0, 1.0); }",
        ] {
            XCTAssertTrue(rain.body.contains(line), line)
        }
        XCTAssertTrue(source.contains("""
        struct Map3DRainCamera {
            float4 look;
            float4 side;
            float4 up;
            float4 lens;
        };
        """))
        // The rain's own sixteen floats are as they were.
        XCTAssertTrue(source.contains("""
        struct Map3DRainUniforms {
            float4 screen;
            float4 colour;
            float4 flash;
            float4 line;
        };
        """))
        XCTAssertEqual(Map3DRain(MapWeather(sky: .rain)).uniforms(seconds: 1, width: 400, height: 800, night: 0, flash: 0, count: 10).count, 16)

        let view = try metalView()
        XCTAssertTrue(view.contains("rainDepth.depthCompareFunction = .greaterEqual"))
        XCTAssertTrue(view.contains("rainDepth.isDepthWriteEnabled = false"))
        let drawn = try XCTUnwrap(view.range(of: "encoder.setRenderPipelineState(rainPipeline.pipeline)"))
        let end = try XCTUnwrap(view.range(of: "encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances)",
                                           range: drawn.upperBound..<view.endIndex))
        let binding = String(view[drawn.upperBound..<end.lowerBound])
        for line in [
            "encoder.setVertexBuffer(rainBuffer, offset: 0, index: 2)",
            "encoder.setVertexBytes(base, length: bytes.count, index: 1)",
            "Map3DRain.cameraRows(camera).withUnsafeBytes { bytes in",
            "encoder.setVertexBytes(base, length: bytes.count, index: 4)",
            "encoder.setVertexTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)",
            "encoder.setVertexBytes(base, length: bytes.count, index: 3)",
        ] {
            XCTAssertTrue(binding.contains(line), line)
        }
    }
}
