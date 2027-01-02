import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2353: the postcard with the route map: which map it shows, how
/// the card is laid out for it, and what its canvas draws. Android's
/// `PostcardSchematicPosterTest.kt` checks the same rules.
final class PostcardSchematicPosterTests: XCTestCase {
    private typealias Input = PostcardSchematicInput

    private func input(_ places: [(Double, Double)], isDepot: Bool = false) -> Input {
        Input(
            stations: places.enumerated().map { Input.Station(id: $0.offset + 1, name: "S\($0.offset + 1)", x: $0.element.0, y: $0.element.1, isDepot: isDepot) },
            lines: places.count > 1 ? [Input.Line(id: 1, code: "BL", rgb: 0x1273E0, stops: Array(1...places.count))] : []
        )
    }

    private func stroke(_ points: [(Double, Double)], radii: [Double], isClosed: Bool = false) -> PostcardSchematic.Stroke {
        PostcardSchematic.Stroke(
            line: 1, rgb: 0, width: 4, points: points.map { ScreenPoint(x: $0.0, y: $0.1) }, cornerRadii: radii, isClosed: isClosed
        )
    }

    // MARK: - The choice

    func testTheRouteMapIsWhatAPlayerWhoNeverChoseSees() {
        XCTAssertEqual(PostcardMapStyle.standard, .schematic)
        XCTAssertEqual(PostcardMapStyle.allCases, [.schematic, .geographic])
        // Kept on the device by these words.
        XCTAssertEqual(PostcardMapStyle.allCases.map(\.rawValue), ["schematic", "geographic"])
    }

    func testTheWordsInThreeLanguages() {
        func words(_ language: DisplayLanguage) -> [String] {
            PostcardMapStyle.allCases.map { $0.title(in: language) }
                + [PostcardMapStyle.choiceTitle(in: language), PostcardSchematicPoster.emptyNote(in: language)]
        }
        XCTAssertEqual(words(.english), ["Diagram", "Map", "Map style", "Build a station and it appears here."])
        XCTAssertEqual(words(.traditionalChinese), ["路線圖", "地理圖", "地圖樣式", "蓋好車站，就會畫在這裡。"])
        XCTAssertEqual(words(.japanese), ["路線図", "地図", "地図のスタイル", "駅を建てると、ここに描かれます。"])
    }

    // MARK: - The card's shape

    func testTheCardStandsAsTheDrawingAsks() {
        let tall = PostcardSchematicPoster(input: input([(0, 0), (100, 9_000), (0, 18_000)]), hasLegend: false)
        XCTAssertEqual(tall.shape, .tall)
        let wide = PostcardSchematicPoster(input: input([(0, 0), (9_000, 100), (18_000, 0)]), hasLegend: false)
        XCTAssertEqual(wide.shape, .wide)
        // Lying more north to south than across, drawn as a slant as wide as
        // it is high: the drawing's word counts, not the land's.
        let slant = input([(0, 0), (8_000, 10_000)])
        let drawn = PostcardSchematicPoster(input: slant, hasLegend: false)
        XCTAssertEqual(drawn.shape, .wide)
        XCTAssertEqual(drawn.drawing, PostcardSchematic(input: slant, size: PostcardSchematicPoster.mapSize(.wide, hasLegend: false)))
        XCTAssertEqual(tall.drawing, PostcardSchematic(input: input([(0, 0), (100, 9_000), (0, 18_000)]), size: PostcardSchematicPoster.mapSize(.tall, hasLegend: false)))
    }

    func testTheMapFillsItsPlaceOnTheCard() {
        // The sizes decision 2350 measured its networks at.
        XCTAssertEqual(PostcardSchematicPoster.mapSize(.tall, hasLegend: true), ScreenSize(width: 250, height: 384))
        XCTAssertEqual(PostcardSchematicPoster.mapSize(.wide, hasLegend: true), ScreenSize(width: 372, height: 302))
        for shape in [NetworkPostcard.Shape.tall, .wide] {
            for legend in [0, 2, 9] {
                for figures in 0...3 {
                    let map = PostcardLayout.schematicParts(shape: shape, legend: legend, figures: figures).map
                    XCTAssertEqual(ScreenSize(width: map.width, height: map.height), PostcardSchematicPoster.mapSize(shape, hasLegend: legend > 0))
                }
            }
        }
    }

    func testEitherMapsCardOfAWorld() {
        for world in [DemoWorld.make(in: .traditionalChinese), LiuMingchuanChallenge.make(), .newGame()] {
            let postcard = NetworkPostcard(world: world, companyName: "", in: .english)
            // The real map's card is what it was.
            XCTAssertEqual(PostcardLayout.parts(of: postcard, style: .geographic, schematic: .tall), PostcardLayout.parts(of: postcard))
            let poster = PostcardSchematicPoster(world: world)
            let parts = PostcardLayout.parts(of: postcard, style: .schematic, schematic: poster.shape)
            XCTAssertEqual(ScreenSize(width: parts.map.width, height: parts.map.height), PostcardSchematicPoster.mapSize(poster.shape, hasLegend: world.lines.count > 1))
            XCTAssertEqual(parts.figures.count, postcard.figures.count)
            // Before it is worked out the card already has a place for it.
            XCTAssertEqual(
                PostcardLayout.parts(of: postcard, style: .schematic, schematic: nil),
                PostcardLayout.parts(of: postcard, style: .schematic, schematic: postcard.shape)
            )
            let map = PostcardLayout.Frame(x: 0, y: 0, width: parts.map.width, height: parts.map.height)
            for frame in poster.drawing.badges.map(\.frame) + poster.drawing.labels.filter({ $0.angle == 0 }).map(\.frame) { XCTAssertTrue(map.contains(frame)) }
            // The credit is owed whichever map is on it.
            XCTAssertEqual(postcard.credit, world.geoAnchor == nil ? "" : DataSourceCredits.mapCorner(baseMap: false, railways: true, at: world.geoAnchor, in: .english))
        }
    }

    func testNothingToDraw() {
        let nothing = [input([]), input([(0, 0), (900, 0)], isDepot: true), input([(.nan, 0), (0, .infinity)])]
        for (index, input) in nothing.enumerated() {
            let poster = PostcardSchematicPoster(input: input, hasLegend: false)
            XCTAssertTrue(poster.isEmpty, "\(index)")
            XCTAssertEqual(poster.shape, .wide)
            XCTAssertEqual(poster.drawing.strokes, [])
        }
        let one = PostcardSchematicPoster(input: input([(500, 500)]), hasLegend: false)
        XCTAssertFalse(one.isEmpty)
        XCTAssertEqual(one.drawing.dots.map(\.center), [ScreenPoint(x: 186, y: 157)])
    }

    // MARK: - What the canvas draws

    /// Where `point` of a plate lands once turned as the canvas turns it: y
    /// runs down, so a positive angle is clockwise.
    private func turned(_ x: Double, _ y: Double, _ degrees: Double) -> (x: Double, y: Double) {
        XCTAssertEqual(abs(degrees), 45)
        let half = 0.5.squareRoot(), sine = degrees < 0 ? -half : half
        return (x * half - y * sine, x * sine + y * half)
    }

    func testASlantedNameClimbsToTheRight() {
        let frame = PostcardLayout.Frame(x: 0, y: 0, width: 40, height: 10)
        let slanted = PostcardSchematic.Label(station: 1, name: "S", frame: frame, angle: 45, leader: nil, isHub: false)
        let end = turned(20, 0, slanted.clockwiseDegrees)
        XCTAssertGreaterThan(end.x, 0)
        XCTAssertLessThan(end.y, 0, "its end is higher than its middle")
        // And so it lies in the zone the engine kept clear for it.
        let zone = SchematicZone(x: 0, y: 0, width: 40, height: 10, isSlanted: true)
        for (x, y) in [(-20.0, -5.0), (20, -5), (20, 5), (-20, 5)] {
            let corner = turned(x, y, slanted.clockwiseDegrees)
            XCTAssertTrue(corner.x + corner.y >= zone.minSum - 1e-9 && corner.x + corner.y <= zone.maxSum + 1e-9)
            XCTAssertTrue(corner.x - corner.y >= zone.minDifference - 1e-9 && corner.x - corner.y <= zone.maxDifference + 1e-9)
        }
        XCTAssertEqual(PostcardSchematic.Label(station: 1, name: "S", frame: frame, angle: 0, leader: nil, isHub: false).clockwiseDegrees, 0)
    }

    func testARightAngleIsRoundedByItsRadius() {
        let bend = stroke([(0, 0), (20, 0), (20, 20)], radii: [0, 4, 0]).outline
        XCTAssertEqual(bend.start, ScreenPoint(x: 0, y: 0))
        XCTAssertEqual(bend.steps.count, 3)
        XCTAssertEqual(bend.steps.last, .line(to: ScreenPoint(x: 20, y: 20)))
        guard case .line(let entry) = bend.steps[0], case .curve(let first, let second, let exit) = bend.steps[1] else { return XCTFail("a line, then a curve") }
        XCTAssertEqual(entry.x, 16, accuracy: 1e-9)
        XCTAssertEqual(exit.y, 4, accuracy: 1e-9)
        // The middle of the curve is a radius from the arc's middle (16, 4).
        let x = (entry.x + 3 * first.x + 3 * second.x + exit.x) / 8, y = (entry.y + 3 * first.y + 3 * second.y + exit.y) / 8
        XCTAssertEqual(((x - 16) * (x - 16) + (y - 4) * (y - 4)).squareRoot(), 4, accuracy: 0.002)
    }

    func testASharpCornerTakesNoMoreThanHalfOfALeg() {
        // Back over itself by 45°: its arc would start 2.4 radii off.
        let sharp = stroke([(0, 0), (10, 0), (0, 10)], radii: [0, 5, 0]).outline
        guard case .line(let entry) = sharp.steps[0] else { return XCTFail("a line first") }
        XCTAssertEqual(entry.x, 5, accuracy: 1e-9)
    }

    func testARingClosesAndAStraightLineStaysOne() {
        let ring = stroke([(0, 0), (20, 0), (20, 20), (0, 20)], radii: [4, 4, 4, 4], isClosed: true).outline
        XCTAssertEqual(ring.steps.count, 8)
        guard case .curve(_, _, let end)? = ring.steps.last else { return XCTFail("a curve last") }
        XCTAssertEqual(end, ring.start)
        XCTAssertEqual(ring.start.x, 4, accuracy: 1e-9)
        XCTAssertEqual(ring.start.y, 0, accuracy: 1e-9)

        let straight = stroke([(0, 0), (10, 0), (20, 0)], radii: [0, 4, 0]).outline
        XCTAssertEqual(straight.steps, [.line(to: ScreenPoint(x: 10, y: 0)), .line(to: ScreenPoint(x: 20, y: 0))])
        XCTAssertEqual(stroke([], radii: []).outline.steps, [])
        XCTAssertEqual(stroke([(1, 1)], radii: [0]).outline.steps, [])
        for points in [[(0.0, 0.0), (10, 0), (0, 0)], [(0, 0), (0, 0), (5, 5)]] {
            XCTAssertEqual(stroke(points, radii: [0, 4, 0]).outline.steps.count, 2, "back the same way, or no way at all")
        }
    }

    func testAWorldsStrokesAreDrawnWithinTheMap() {
        let poster = PostcardSchematicPoster(world: DemoWorld.make(in: .traditionalChinese))
        let size = PostcardSchematicPoster.mapSize(poster.shape, hasLegend: true)
        XCTAssertFalse(poster.drawing.strokes.isEmpty)
        for stroke in poster.drawing.strokes {
            for step in stroke.outline.steps {
                let points: [ScreenPoint] = switch step {
                case .line(let end): [end]
                case .curve(let a, let b, let end): [a, b, end]
                }
                for point in points { XCTAssertTrue((0...size.width).contains(point.x) && (0...size.height).contains(point.y)) }
            }
        }
    }

    // MARK: - Colours

    func testEveryBadgesCodeReadsOnItsColour() {
        let navy = 0x262C57
        for rgb in LineBadge.automaticColors + LinePalette.safeColors + LineColor.presets.map(\.rgb) + [0, 0xFFFFFF, 0x808080] {
            let ink = LineBadge.wantsDarkMark(on: rgb) ? navy : 0xFFFFFF
            XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(ink, rgb), 3, String(rgb, radix: 16))
        }
    }

    func testALineFaintOnThePaperHasAnEdgeThatIsNot() {
        XCTAssertTrue(PostcardSchematicPoster.needsEdge(rgb: 0xFFD54F, onDarkPaper: false))
        XCTAssertFalse(PostcardSchematicPoster.needsEdge(rgb: 0xFFD54F, onDarkPaper: true))
        XCTAssertFalse(PostcardSchematicPoster.needsEdge(rgb: 0x0070BD, onDarkPaper: false))
        XCTAssertTrue(PostcardSchematicPoster.needsEdge(rgb: 0x262C57, onDarkPaper: true))
        // The ink, navy on the light paper and pale on the dark one, as the
        // app's `Palette.ink`: the names are written in it.
        XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(0x262C57, PostcardSchematicPoster.lightPaperRGB), 4.5)
        XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(0xECEEF6, PostcardSchematicPoster.darkPaperRGB), 4.5)
        // Two lines side by side, both with one, still leave each other whole.
        XCTAssertLessThanOrEqual(PostcardSchematic.sharedLineWidth + 2 * PostcardSchematicPoster.faintEdge, PostcardSchematic.lineSpacing + 1e-9)
    }
}
