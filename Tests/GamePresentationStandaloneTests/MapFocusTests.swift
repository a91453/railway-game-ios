import GameCore
import GamePresentation
import XCTest

/// Decision 106, later: narrower panels beside the map on a phone on its
/// side, and the camera putting the selection in the map they leave.
final class MapFocusTests: XCTestCase {
    private let map = try! WorldBounds(width: 262_144, height: 262_144)
    /// An iPhone 14 Pro on its side, inside the safe area.
    private let phone = ScreenSize(width: 734, height: 372)

    func testAPhoneOnItsSideKeepsAboutTwoThirdsOfTheMap() {
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 734, compactHeight: true), 264)
        XCTAssertEqual(SidePanelWidth.card(screenWidth: 734, compactHeight: true), 257)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 932, compactHeight: true), 300)
        XCTAssertEqual(SidePanelWidth.card(screenWidth: 932, compactHeight: true), 300)
        // On a regular height the details card as before; decision 1260:
        // a panel at most 380 points and 45 % of the width (420 and half
        // before).
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 734, compactHeight: false), 330)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 1_180, compactHeight: false), 380)
        XCTAssertEqual(SidePanelWidth.card(screenWidth: 734, compactHeight: false), 294)
        XCTAssertEqual(SidePanelWidth.card(screenWidth: 1_180, compactHeight: false), 340)
    }

    /// Decision 1260: on every wide window (a regular height, from 680
    /// points: iPads upright and on their sides, their Split View and
    /// Stage Manager windows, an unfolded iPhone Duo on its side) the one
    /// panel beside the map is at most 380 points and never more than
    /// 45 % of the width, the Android app's tablet rule, so the map keeps
    /// more than half of the window; the details card, 340 points and
    /// 40 %, was within it already.
    func testAWidePanelIsAtMost380PointsAnd45PercentOfTheWidth() {
        XCTAssertEqual(SidePanelWidth.trailingMinimumWidth, 680)
        XCTAssertEqual(SidePanelWidth.widePanelMaximum, 380)
        XCTAssertEqual(SidePanelWidth.widePanelShare, 0.45)
        for width in stride(from: 680.0, through: 1_600, by: 1) {
            XCTAssertEqual(SidePanelWidth.placement(screenWidth: width, compactHeight: false), .trailing, "\(width)")
            let panel = SidePanelWidth.panel(screenWidth: width, compactHeight: false)
            XCTAssertLessThanOrEqual(panel, 380, "\(width)")
            XCTAssertLessThanOrEqual(panel, width * 0.45, "\(width)")
            XCTAssertEqual(panel, min(380, (width * 0.45).rounded(.down)), "\(width)")
            XCTAssertGreaterThan(width - panel, width / 2, "the map keeps more than half of \(width)")
            XCTAssertLessThanOrEqual(SidePanelWidth.card(screenWidth: width, compactHeight: false), panel, "\(width)")
        }
        // The Android app's own rows: 680, 768, 802, 1,024, 1,480 dp.
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 680, compactHeight: false), 306)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 768, compactHeight: false), 345)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 802, compactHeight: false), 360)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 1_024, compactHeight: false), 380)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 1_480, compactHeight: false), 380)
        // iPads: a mini upright (744), an 11-inch upright (834) and on its
        // side (1,210), a 13-inch on its side (1,376).
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 744, compactHeight: false), 334)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 834, compactHeight: false), 375)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 1_210, compactHeight: false), 380)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 1_376, compactHeight: false), 380)
        // Under 680 points a drawer, as wide as the window less its margins.
        XCTAssertEqual(SidePanelWidth.placement(screenWidth: 679, compactHeight: false), .bottomDrawer)
        // A phone on its side keeps decision 106's narrower rule, and
        // decision 892's column beside it.
        XCTAssertEqual(SidePanelWidth.placement(screenWidth: 679, compactHeight: true), .trailing)
        XCTAssertEqual(SidePanelWidth.panel(screenWidth: 956, compactHeight: true), 300)
    }

    /// IPHLAND (review L2-2): on a phone on its side a panel page's title
    /// stands under the bar, as wide as the panel, not between the bar's
    /// buttons; elsewhere in the bar's middle, as before. Two lines either
    /// way.
    func testAPanelTitleStandsUnderTheBarOnAPhoneOnItsSide() {
        XCTAssertEqual(PanelTitlePlacement.place(compactHeight: true), .belowBar)
        XCTAssertEqual(PanelTitlePlacement.place(compactHeight: false), .bar)
        XCTAssertEqual(PanelTitlePlacement.place(compactHeight: false, accessibilitySize: true), .belowBar)
        XCTAssertEqual(PanelTitlePlacement.place(compactHeight: true, accessibilitySize: true), .belowBar)
        XCTAssertEqual(PanelTitlePlacement.lineLimit, 2)
    }

    /// Decision 300: on a phone on its side the zoom row stands under a
    /// panel, in the credits' band where it has room; elsewhere as before.
    func testTheZoomRowStandsUnderAPanelOnAPhoneOnItsSide() {
        // In the band the panel keeps its height; above it, it ends higher.
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: true, inBand: true), 0)
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: true, inBand: false), 36)
        XCTAssertEqual(MapCornerRow.panelRaise(underPanel: false, inBand: false), 0)
    }

    /// Decision 350: where the coverage, 3D and zoom buttons stand, the
    /// same rule however the device is held (the owner, 2026-10-22: on an
    /// iPad held upright they were gone; on a phone on its side they stood
    /// in the middle of the map beside the building card, under the lines
    /// or station panel without the coverage button).
    func testTheMapButtonsStandTheSameWayHoweverTheDeviceIsHeld() {
        func place(compactHeight: Bool, cover: Double, width: Double, beside: Bool = true, tutorial: Bool = false) -> MapCornerButtons {
            MapCornerButtons.place(compactHeight: compactHeight, coverWidth: cover, viewportWidth: width, besideCover: beside, tutorialRuns: tutorial)
        }
        // A phone on its side (an iPhone 16 Pro Max, 956 points): under the
        // building card (the first level) as under a panel (the second).
        XCTAssertEqual(place(compactHeight: true, cover: 0, width: 956), .corner)
        XCTAssertEqual(place(compactHeight: true, cover: 300 + 12, width: 956), .underPanel, "Beside the building card")
        XCTAssertEqual(place(compactHeight: true, cover: 300 + 12, width: 956, beside: false), .underPanel, "Under a short card too")
        XCTAssertEqual(place(compactHeight: true, cover: 264 + 12, width: 734), .underPanel)
        XCTAssertEqual(place(compactHeight: true, cover: 264 + 12, width: 734, tutorial: true), .underPanel)
        // An iPad on its side (1,180 points) and upright (820): in the
        // corner beside the panel, which leaves the map room for them.
        XCTAssertEqual(place(compactHeight: false, cover: 0, width: 1_180), .corner)
        XCTAssertEqual(place(compactHeight: false, cover: 380 + 12, width: 1_180), .corner)
        XCTAssertEqual(place(compactHeight: false, cover: 0, width: 820), .corner)
        XCTAssertEqual(place(compactHeight: false, cover: 369 + 12, width: 820), .corner, "Beside the lines panel on an iPad held upright")
        XCTAssertEqual(place(compactHeight: false, cover: 328 + 12, width: 820), .corner, "Beside the details card on an iPad held upright")
        // The narrowest iPad split view (320 points): beside a panel the
        // map has no room for them; a pinch still zooms. Not in the
        // tutorial, which points at them, nor below a short card.
        XCTAssertEqual(place(compactHeight: false, cover: 160 + 12, width: 320), .givesWay)
        XCTAssertEqual(place(compactHeight: false, cover: 160 + 12, width: 320, tutorial: true), .corner)
        XCTAssertEqual(place(compactHeight: false, cover: 160 + 12, width: 320, beside: false), .corner)

        // The coverage button always stands with the 3D button, and the
        // 3D button with the zoom buttons; neither in the tutorial.
        for buttons in [MapCornerButtons.corner, .underPanel] {
            XCTAssertTrue(buttons.showsZoom)
            XCTAssertTrue(buttons.shows3DAndCoverage(tutorialRuns: false))
            XCTAssertFalse(buttons.shows3DAndCoverage(tutorialRuns: true))
        }
        XCTAssertFalse(MapCornerButtons.givesWay.showsZoom)
        XCTAssertFalse(MapCornerButtons.givesWay.shows3DAndCoverage(tutorialRuns: false))
    }

    /// Decision 300: an iPhone 16 Pro on its side (874 points, 62 of safe
    /// area at each side), with OpenStreetMap's credits: the text at the
    /// leading side and the credit button at the trailing one.
    func testTheZoomRowFitsInTheCreditsBandBesideTheCreditButton() {
        let text = ScreenFrame(x: 70, y: 346, width: 260, height: 20)
        let button = ScreenFrame(x: 784, y: 342, width: 28, height: 28)
        XCTAssertEqual(MapCornerRow.bandEnd(rowWidth: 176, viewportWidth: 874, trailingInset: 62, credits: [text, button]), 776)
        // Without credits (a map of the game's own), at the safe area.
        XCTAssertEqual(MapCornerRow.bandEnd(rowWidth: 176, viewportWidth: 874, trailingInset: 62, credits: []), 804)
        // Apple's credit in the middle of the band, reaching under the row.
        let wide = ScreenFrame(x: 300, y: 342, width: 400, height: 20)
        XCTAssertNil(MapCornerRow.bandEnd(rowWidth: 176, viewportWidth: 874, trailingInset: 62, credits: [wide, button]))
        // A short one leaves room.
        let short = ScreenFrame(x: 362, y: 342, width: 150, height: 20)
        XCTAssertEqual(MapCornerRow.bandEnd(rowWidth: 176, viewportWidth: 874, trailingInset: 62, credits: [short, button]), 776)
    }

    func testAStationUnderThePanelMovesToTheMiddleOfTheMapBesideIt() {
        let camera = PlanCamera(bounds: map, viewport: phone).centered(on: WorldCoordinate(x: 131_072, y: 131_072))
        let insets = ScreenInsets(top: 40, trailing: 274)
        // The view's middle (x 367) is left of the panel (from x 460); a
        // point 250 points east of it is under the panel.
        let covered = WorldCoordinate(x: 131_072 + camera.worldDistance(250), y: 131_072)
        XCTAssertFalse(camera.showsClear(covered, of: insets))
        XCTAssertTrue(camera.showsClear(WorldCoordinate(x: 131_072, y: 131_072), of: insets))

        let moved = camera.centered(on: covered, clearOf: insets)
        let middle = moved.clearMiddle(insets)
        XCTAssertEqual(middle.x, 230, accuracy: 0.001)
        XCTAssertEqual(middle.y, 206, accuracy: 0.001)
        let shown = moved.screenPoint(of: covered)
        XCTAssertEqual(shown.x, middle.x, accuracy: 1)
        XCTAssertEqual(shown.y, middle.y, accuracy: 1)
        XCTAssertTrue(moved.showsClear(covered, of: insets))
    }

    func testNoInsetsIsTheViewsMiddle() {
        let camera = PlanCamera(bounds: map, viewport: phone)
        XCTAssertEqual(camera.clearMiddle(ScreenInsets()), ScreenPoint(x: 367, y: 186))
        // Insets that leave nothing count as none.
        XCTAssertEqual(camera.clearMiddle(ScreenInsets(leading: 400, trailing: 400)).x, 367)
    }

    func testALineIsZoomedOutToFitBesideThePanelButNeverIn() {
        let camera = PlanCamera(bounds: map, viewport: phone).centered(on: WorldCoordinate(x: 131_072, y: 131_072))
        let insets = ScreenInsets(trailing: 274)
        let long = WorldRegion(minX: 100_000, minY: 120_000, maxX: 100_000 + camera.worldDistanceDouble(800), maxY: 121_000)
        let fitted = camera.showing(long, clearOf: insets)
        XCTAssertLessThan(fitted.pointsPerUnit, camera.pointsPerUnit)
        for corner in [WorldCoordinate(x: Int64(long.minX), y: Int64(long.minY)), WorldCoordinate(x: Int64(long.maxX), y: Int64(long.maxY))] {
            XCTAssertTrue(fitted.showsClear(corner, of: insets), "\(corner)")
        }
        let short = WorldRegion(minX: 130_000, minY: 130_000, maxX: 130_100, maxY: 130_100)
        XCTAssertEqual(camera.showing(short, clearOf: insets).pointsPerUnit, camera.pointsPerUnit)
    }

    /// Decision 635 (Mac playtest D4): a line's page that leaves only a
    /// strip of the map clear does not zoom the map out to the whole
    /// island to fit the line into that strip; along a side with less than
    /// a fingertip's room the line fits the whole view, as a station keeps
    /// its place there.
    func testAThinStripBesideTheLinesPageDoesNotZoomOutToTheIsland() {
        let camera = PlanCamera(bounds: map, viewport: phone).centered(on: WorldCoordinate(x: 131_072, y: 131_072))
        let line = WorldRegion(minX: 130_000, minY: 130_000, maxX: 130_000 + camera.worldDistanceDouble(200), maxY: 130_000 + camera.worldDistanceDouble(100))
        for insets in [ScreenInsets(top: 330), ScreenInsets(bottom: 340), ScreenInsets(leading: 700)] {
            XCTAssertEqual(camera.showing(line, clearOf: insets).pointsPerUnit, camera.pointsPerUnit, "\(insets)")
        }
        // A strip with room still fits the line in it.
        let tall = WorldRegion(minX: 130_000, minY: 130_000, maxX: 130_100, maxY: 130_000 + camera.worldDistanceDouble(300))
        let fitted = camera.showing(tall, clearOf: ScreenInsets(top: 200))
        XCTAssertLessThan(fitted.pointsPerUnit, camera.pointsPerUnit)
        XCTAssertGreaterThan(fitted.pointsPerUnit, camera.pointsPerUnit / 4)
    }

    /// #593: the zoom buttons in the bottom-trailing corner push in the
    /// side, which leaves more of a phone held sideways; the layer buttons
    /// along the bottom-leading edge push in the bottom.
    func testTheCornersPushInTheEdgeThatLeavesMoreOfTheView() {
        let zoom = ScreenFrame(x: 666, y: 248, width: 68, height: 112)
        let layers = ScreenFrame(x: 12, y: 304, width: 200, height: 56)
        let insets = ScreenInsets(top: 40).clearing([zoom, layers, ScreenFrame(x: 0, y: 0, width: 0, height: 0)], viewport: phone)
        XCTAssertEqual(insets, ScreenInsets(top: 40, leading: 0, bottom: 68, trailing: 68))
        // Never less than the insets already were.
        XCTAssertEqual(ScreenInsets(trailing: 300).clearing([zoom], viewport: phone).trailing, 300)
    }

    /// The PR #627–#646 review: choosing a tile to buy shows the tiles
    /// for sale above the map expansion's pill, which grows along the
    /// bottom from the bottom-leading corner once choosing starts; a
    /// narrow row there would otherwise push in only the side, and the
    /// tile below the land lay under the pill's Done.
    func testTheTilesForSaleShowAboveTheExpansionsRow() {
        let row = ScreenFrame(x: 60, y: 260, width: 56, height: 100)
        let cover = MapCover(edges: ScreenInsets(top: 40, leading: 48), corners: [row])
        XCTAssertEqual(cover.framing(in: phone).bottom, 0, "the row pushes in the side")
        let framing = cover.framing(above: row, in: phone)
        XCTAssertEqual(framing.bottom, 112)
        XCTAssertEqual(framing.leading, cover.framing(in: phone).leading)
        let tiles = WorldRegion(minX: 120_000, minY: 120_000, maxX: 140_000, maxY: 140_000)
        let camera = PlanCamera(bounds: map, viewport: phone, showing: tiles, clearOf: framing)
        let bottom = camera.screenPoint(of: WorldCoordinate(x: 130_000, y: 140_000))
        XCTAssertLessThanOrEqual(bottom.y, row.y, "the bottom tiles end above the row")
        // A row not laid out yet pushes nothing more.
        XCTAssertEqual(cover.framing(above: ScreenFrame(x: 0, y: 0, width: 0, height: 0), in: phone), cover.framing(in: phone))
    }

    /// #593: a game opens with what it has built clear of the corners'
    /// controls, so no station is under the zoom buttons.
    func testTheOpeningCameraKeepsTheFocusClearOfTheControls() {
        let built = WorldRegion(minX: 100_000, minY: 100_000, maxX: 160_000, maxY: 130_000)
        let insets = ScreenInsets(top: 40, leading: 0, bottom: 68, trailing: 68)
        let camera = PlanCamera(bounds: map, viewport: phone, showing: built, clearOf: insets)
        for corner in [(built.minX, built.minY), (built.maxX, built.maxY), (built.minX, built.maxY), (built.maxX, built.minY)] {
            let point = WorldCoordinate(x: Int64(corner.0), y: Int64(corner.1))
            XCTAssertTrue(camera.showsClear(point, of: insets), "\(point)")
        }
        // Without insets it opens as it always did.
        let plain = PlanCamera(bounds: map, viewport: phone, showing: built)
        XCTAssertEqual(PlanCamera(bounds: map, viewport: phone, showing: built, clearOf: ScreenInsets()), plain)
        XCTAssertLessThanOrEqual(camera.pointsPerUnit, plain.pointsPerUnit)

        // A game opens as it always did unless a station it shows would be
        // under the controls.
        let middle = WorldCoordinate(x: 130_000, y: 115_000)
        XCTAssertEqual(PlanCamera.opening(bounds: map, viewport: phone, showing: built, keeping: [middle], clearOf: insets), plain)
        let corner = WorldCoordinate(x: Int64(built.maxX), y: Int64(built.maxY))
        XCTAssertFalse(plain.showsClear(corner, of: insets))
        let modest = ScreenInsets(top: 20, leading: 0, bottom: 40, trailing: 40)
        XCTAssertFalse(plain.showsClear(corner, of: modest))
        let opened = PlanCamera.opening(bounds: map, viewport: phone, showing: built, keeping: [middle, corner], clearOf: modest)
        XCTAssertTrue(opened.showsClear(corner, of: modest))
        // About the same middle, only farther out.
        XCTAssertEqual(opened.centerX, plain.centerX, accuracy: 0.001)
        XCTAssertEqual(opened.centerY, plain.centerY, accuracy: 0.001)
        XCTAssertLessThan(opened.pointsPerUnit, plain.pointsPerUnit)
        // Insets that leave only a small box keep the usual opening, not a
        // network shrunk into a corner.
        let crowded = ScreenInsets(top: 40, leading: 0, bottom: 200, trailing: 400)
        XCTAssertEqual(PlanCamera.opening(bounds: map, viewport: phone, showing: built, keeping: [middle, corner], clearOf: crowded), plain)
    }

    /// A frame still moving in (partly outside the view) or past half of
    /// it pushes nothing.
    func testFramesStillSettlingPushNothing() {
        let outside = ScreenFrame(x: 700, y: 300, width: 120, height: 112)
        let huge = ScreenFrame(x: 300, y: 100, width: 434, height: 272)
        XCTAssertEqual(ScreenInsets(top: 40).clearing([outside, huge], viewport: phone), ScreenInsets(top: 40))
    }

    /// A phone on its side with a layer's legend open in the
    /// bottom-trailing corner. The framing gives the legend the whole band
    /// of the view beside it; a selected station in that band, beside the
    /// legend and not under it, stays where it is (it was moved every time
    /// the details card opened or closed).
    func testAStationBesideACornersControlStaysWhereItIs() throws {
        let camera = PlanCamera(bounds: map, viewport: phone).centered(on: WorldCoordinate(x: 131_072, y: 131_072))
        let legend = ScreenFrame(x: 500, y: 200, width: 222, height: 160)
        let cover = MapCover(edges: ScreenInsets(top: 40), corners: [legend])
        let framing = cover.framing(in: phone)
        XCTAssertEqual(framing, ScreenInsets(top: 40, leading: 0, bottom: 0, trailing: 234))

        let beside = camera.world(at: ScreenPoint(x: 600, y: 120))
        // What the map did: in the legend's band, so moved.
        XCTAssertFalse(camera.showsClear(beside, of: framing))
        XCTAssertFalse(camera.hides(beside, under: cover))
        XCTAssertNil(camera.keepingClear(beside, of: cover))

        // Under the legend itself it moves into the middle of the map the
        // framing leaves.
        let under = camera.world(at: ScreenPoint(x: 600, y: 300))
        XCTAssertTrue(camera.hides(under, under: cover))
        let moved = try XCTUnwrap(camera.keepingClear(under, of: cover))
        XCTAssertEqual(moved.screenPoint(of: under).x, 250, accuracy: 1)
        XCTAssertEqual(moved.screenPoint(of: under).y, 206, accuracy: 1)
        // Once there, opening or closing the card again leaves it.
        XCTAssertNil(moved.keepingClear(under, of: cover))
        XCTAssertNil(moved.keepingClear(under, of: MapCover(edges: ScreenInsets(top: 40, trailing: 257), corners: [legend])))
    }

    /// Where the framing leaves less than a fingertip down (the top
    /// column and the corners' controls on a short phone), a station keeps
    /// its height: one under a panel moves only across, one only under the
    /// top column does not move.
    func testATinyClearBoxKeepsTheStationAlongThatAxis() throws {
        let camera = PlanCamera(bounds: map, viewport: phone).centered(on: WorldCoordinate(x: 131_072, y: 131_072))
        let cover = MapCover(edges: ScreenInsets(top: 200, bottom: 140, trailing: 274))
        let framing = cover.framing(in: phone)

        let underPanel = camera.world(at: ScreenPoint(x: 600, y: 250))
        let moved = try XCTUnwrap(camera.keepingClear(underPanel, of: cover))
        XCTAssertEqual(moved.screenPoint(of: underPanel).x, 230, accuracy: 1)
        XCTAssertEqual(moved.screenPoint(of: underPanel).y, 250, accuracy: 1)
        // What the map did: down into the 32-point strip between them.
        XCTAssertEqual(camera.centered(on: underPanel, clearOf: framing).screenPoint(of: underPanel).y, 216, accuracy: 1)

        let underColumn = camera.world(at: ScreenPoint(x: 300, y: 100))
        XCTAssertFalse(camera.showsClear(underColumn, of: framing))
        XCTAssertNil(camera.keepingClear(underColumn, of: cover))

        // Insets that leave nothing down: the map moved it to the view's
        // middle, under the top column; it keeps its height.
        let crowded = MapCover(edges: ScreenInsets(top: 200, bottom: 200, trailing: 274))
        XCTAssertEqual(camera.centered(on: underPanel, clearOf: crowded.framing(in: phone)).screenPoint(of: underPanel).y, 186, accuracy: 1)
        let kept = try XCTUnwrap(camera.keepingClear(underPanel, of: crowded))
        XCTAssertEqual(kept.screenPoint(of: underPanel).y, 250, accuracy: 1)
        XCTAssertEqual(kept.centerY, camera.centerY, accuracy: 0.001)

        // A station out of the view comes into it: to the view's middle
        // along the axis with no room.
        let away = camera.world(at: ScreenPoint(x: 300, y: 900))
        XCTAssertTrue(camera.hides(away, under: cover))
        let brought = try XCTUnwrap(camera.keepingClear(away, of: cover))
        XCTAssertEqual(brought.screenPoint(of: away).x, 230, accuracy: 1)
        XCTAssertEqual(brought.screenPoint(of: away).y, 186, accuracy: 1)
    }
}

private extension PlanCamera {
    func world(at point: ScreenPoint) -> WorldCoordinate {
        let position = worldPosition(at: point)
        return WorldCoordinate(x: Int64(position.x.rounded()), y: Int64(position.y.rounded()))
    }

    func worldDistanceDouble(_ points: Double) -> Double {
        points / pointsPerUnit
    }
}
