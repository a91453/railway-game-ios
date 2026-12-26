import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2238: network overview real-device UX, population heatmap
/// legibility, camera-cone visibility and 60 fps performance invariants.
final class NetworkOverviewUXAndPerfTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    private func block(startingWith opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    // MARK: - 1. Landscape compact layout & >= 65% visible canvas share

    func testLandscapeCompactHeightsKeepAtLeastSixtyFivePercentCanvasVisible() {
        XCTAssertTrue(NetworkOverviewLayout.isCompactCanvasHeight(210))
        XCTAssertTrue(NetworkOverviewLayout.isCompactCanvasHeight(359))
        XCTAssertFalse(NetworkOverviewLayout.isCompactCanvasHeight(360))
        XCTAssertFalse(NetworkOverviewLayout.isCompactCanvasHeight(0))
        XCTAssertFalse(NetworkOverviewLayout.isCompactCanvasHeight(.nan))

        XCTAssertTrue(NetworkOverviewLayout.usesCompactChrome(canvasHeight: 420, isCompactVerticalSizeClass: true))
        XCTAssertTrue(NetworkOverviewLayout.usesCompactChrome(canvasHeight: 280, isCompactVerticalSizeClass: false))
        XCTAssertFalse(NetworkOverviewLayout.usesCompactChrome(canvasHeight: 420, isCompactVerticalSizeClass: false))

        XCTAssertLessThan(
            NetworkOverviewLayout.layerRowVerticalPadding(compact: true),
            NetworkOverviewLayout.layerRowVerticalPadding(compact: false)
        )

        // Typical iPhone landscape side-panel heights (iPhone SE to Pro Max).
        for panelHeight in [290.0, 300.0, 320.0, 350.0] {
            XCTAssertGreaterThanOrEqual(
                NetworkOverviewLayout.mapCanvasHeightShare(panelHeight: panelHeight, compact: true),
                0.70,
                "panel \(panelHeight) pt should dedicate >= 70% to the map canvas"
            )
            XCTAssertGreaterThanOrEqual(
                NetworkOverviewLayout.unobstructedCanvasShare(panelHeight: panelHeight, showsCredit: true, compact: true),
                0.65,
                "panel \(panelHeight) pt should keep >= 65% unobstructed above the single-line credit"
            )
        }

        // Expanded legend maxHeight stays >= 44 pt and leaves room for the credit strip.
        XCTAssertEqual(NetworkOverviewLayout.legendMaxHeight(canvasHeight: 210, showsCredit: true, compact: true), 188)
        XCTAssertEqual(NetworkOverviewLayout.legendMaxHeight(canvasHeight: 40, showsCredit: true, compact: true), 44)
    }

    // MARK: - 2. Population layer opacity, zoom ceiling & over-heatmap contrast

    func testPopulationOverviewUsesGentlerOpacityWhile2DAndSliderRangeStayUnchanged() {
        for compact in [false, true] {
            let popOpacity = NetworkOverviewLayers.defaultOpacity(for: .population, compactWidth: compact)
            XCTAssertGreaterThanOrEqual(popOpacity, 0.45)
            XCTAssertLessThanOrEqual(popOpacity, 0.50)
            XCTAssertEqual(PopTravel.baseOpacity(for: .population, compactWidth: compact), 0.72, "2D map contract unchanged")

            let covOpacity = NetworkOverviewLayers.defaultOpacity(for: .coverage, compactWidth: compact)
            XCTAssertGreaterThanOrEqual(covOpacity, 0.45)
            XCTAssertLessThanOrEqual(covOpacity, 0.60)
            XCTAssertEqual(NetworkOverviewLayers.defaultOpacity(for: .sectionFlow, compactWidth: compact), 1.0)
        }
        XCTAssertEqual(PopTravel.opacityRange, 0.1...1.0, "player slider still reaches 100%")
        XCTAssertTrue(NetworkOverviewLayers.isAreaLayer(.population))
        XCTAssertTrue(NetworkOverviewLayers.isAreaLayer(.coverage))
        XCTAssertFalse(NetworkOverviewLayers.isAreaLayer(.sectionFlow))
        XCTAssertFalse(NetworkOverviewLayers.isAreaLayer(nil))
    }

    func testPopulationZoomLimitPreventsSingleCensusCellFromFillingCompactPanel() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 120_000 * Self.metre, maxY: 120_000 * Self.metre)
        let compactPanel = ScreenSize(width: 280, height: 210)
        var zoomedIn = NetworkOverviewProjection(region: region, size: compactPanel)
        for _ in 0..<30 { zoomedIn = zoomedIn.zoomed(by: NetworkOverviewProjection.zoomStep) }
        XCTAssertEqual(1 / (zoomedIn.pointsPerUnit * Self.metre), 1.0, accuracy: 1e-6)

        // Turning Population on pulls back to >= 4 m/pt so a 230 m cell never swallows the panel.
        let popLimit = NetworkOverviewLayers.closestMetresPerPoint(for: .population)
        XCTAssertEqual(popLimit, NetworkOverviewProjection.areaLayerClosestMetresPerPoint)
        var popView = zoomedIn.withMinimumMetresPerPoint(popLimit)
        XCTAssertEqual(1 / (popView.pointsPerUnit * Self.metre), popLimit, accuracy: 1e-6)
        XCTAssertFalse(popView.canZoomIn)
        let visibleWidthMetres = popView.visibleRegion.width / Self.metre
        XCTAssertGreaterThanOrEqual(visibleWidthMetres / 230.0, 4.0, "at least 4 census cells across at max zoom")

        // Resizing keeps the population zoom floor.
        let resized = popView.resized(to: ScreenSize(width: 320, height: 240))
        XCTAssertEqual(resized.minimumMetresPerPoint, popLimit, accuracy: 1e-9)

        // Turning Population off restores the 1 m/pt zoom capability.
        popView = popView.withMinimumMetresPerPoint(NetworkOverviewLayers.closestMetresPerPoint(for: nil))
        XCTAssertTrue(popView.canZoomIn)
    }

    func testOverlayGeographyColoursStandOutOverDeepPopulationCells() {
        let deepPopCells = [0x08306B, 0x041F4A]
        for isDark in [false, true] {
            let style = NetworkOverviewBackdropStyle(isDark: isDark, isQuiet: false)
            for cell in deepPopCells {
                XCTAssertGreaterThanOrEqual(
                    LineBadge.contrastRatio(style.overlayRiver, cell),
                    3.0,
                    "river overlay must stay readable over #\(String(cell, radix: 16)) (dark=\(isDark))"
                )
                XCTAssertGreaterThanOrEqual(
                    LineBadge.contrastRatio(style.overlayMotorway, cell),
                    3.0,
                    "motorway overlay must stay readable over #\(String(cell, radix: 16)) (dark=\(isDark))"
                )
                if !isDark {
                    XCTAssertGreaterThanOrEqual(
                        LineBadge.contrastRatio(style.overlayRiverCasing, cell),
                        10.0,
                        "light river casing separates waterways from deep navy cells"
                    )
                }
            }
        }
    }

    // MARK: - 3. Static-layer caching & zero-tick-rebuild performance invariants

    func testRealWorldPopulationLayerKeyNeverInvalidatesOnClockTicks() throws {
        var world = GameWorld.newWholeTaiwanGame()
        let initial = NetworkOverviewLayerKey(mode: .population, world: world, commandRevision: 5, hasPopulation: true)
        XCTAssertFalse(NetworkOverviewLayerKey.refreshesWithClock(mode: .population, hasGeoAnchor: true))
        XCTAssertTrue(NetworkOverviewLayerKey.refreshesWithClock(mode: .population, hasGeoAnchor: false))
        XCTAssertTrue(NetworkOverviewLayerKey.refreshesWithClock(mode: .sectionFlow, hasGeoAnchor: true))
        XCTAssertFalse(NetworkOverviewLayerKey.refreshesWithClock(mode: nil, hasGeoAnchor: true))

        // Advance well past 24 game hours (would rebuild every 14.4 s at 6000x before decision 2238).
        let flowBefore = NetworkOverviewLayerKey(mode: .sectionFlow, world: world, commandRevision: 5, hasPopulation: true)
        world.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + 48 * GameTime.secondsPerHour), speed: .fast)
        let afterTwoDays = NetworkOverviewLayerKey(mode: .population, world: world, commandRevision: 5, hasPopulation: true)
        XCTAssertEqual(afterTwoDays, initial, "static census heatmap must not rebuild when the clock advances")
        XCTAssertNotEqual(
            NetworkOverviewLayerKey(mode: .sectionFlow, world: world, commandRevision: 5, hasPopulation: true),
            flowBefore,
            "sectionFlow still refreshes across 6-hour windows"
        )

        // Structural / land expansion commandRevision still invalidates immediately.
        let afterEdit = NetworkOverviewLayerKey(mode: .population, world: world, commandRevision: 6, hasPopulation: true)
        XCTAssertNotEqual(afterEdit, initial)
    }

    func testStaticCanvasKeyIgnoresNonFlowHoursAndCarriesNoLiveMotionFields() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 20_000 * Self.metre, maxY: 20_000 * Self.metre)
        let projection = NetworkOverviewProjection(region: region, size: ScreenSize(width: 280, height: 210))
        func makeKey(
            mode: PopTravelMode? = .population,
            hour: Int = 8,
            opacity: Double = 0.46,
            isDark: Bool = true,
            networkVersion: Int = 1,
            backdropVersion: Int = 2,
            layerVersion: Int = 3
        ) -> NetworkOverviewCanvasKey {
            NetworkOverviewCanvasKey(
                projection: projection,
                networkVersion: networkVersion,
                backdropVersion: backdropVersion,
                layerVersion: layerVersion,
                mode: mode,
                hour: hour,
                opacity: opacity,
                focus: nil,
                lineColours: [:],
                outlinesLines: false,
                quietsBackdrop: false,
                strengthensCoast: false,
                hasAreaOverlay: mode == .population || mode == .coverage,
                language: .traditionalChinese,
                isDark: isDark
            )
        }

        let pop8 = makeKey(mode: .population, hour: 8)
        let pop17 = makeKey(mode: .population, hour: 17)
        XCTAssertEqual(pop8, pop17, "timeline hour must not invalidate non-flow layers")

        let flow8 = makeKey(mode: .sectionFlow, hour: 8)
        let flow17 = makeKey(mode: .sectionFlow, hour: 17)
        XCTAssertNotEqual(flow8, flow17, "sectionFlow must redraw when the hour changes")

        // Appearance, layer, backdrop, opacity and network version changes still invalidate cleanly.
        XCTAssertNotEqual(pop8, makeKey(mode: .population, isDark: false))
        XCTAssertNotEqual(pop8, makeKey(mode: .population, opacity: 0.72))
        XCTAssertNotEqual(pop8, makeKey(mode: .population, networkVersion: 2))
        XCTAssertNotEqual(pop8, makeKey(mode: .population, backdropVersion: 3))
        XCTAssertNotEqual(pop8, makeKey(mode: .population, layerVersion: 4))

        // Static canvas key must never include moving trains, clock ticks, camera poses or selection.
        let labels = Mirror(reflecting: pop8).children.compactMap(\.label)
        XCTAssertFalse(labels.isEmpty)
        for label in labels {
            for forbidden in ["train", "clock", "tick", "camera", "selected", "track", "map"] {
                XCTAssertFalse(
                    label.lowercased().contains(forbidden),
                    "NetworkOverviewCanvasKey.\(label) must not depend on \(forbidden)"
                )
            }
        }
    }

    // MARK: - 4. Opening focus includes current 3D camera & view contracts

    func testOpeningFocusIncludesCurrentCameraWithoutBreakingLineFocus() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 100_000 * Self.metre, maxY: 100_000 * Self.metre)
        let line = LineID(rawValue: 1)
        let osakaA = MiniMap.WorldPoint(x: 20_000 * Self.metre, y: 70_000 * Self.metre)
        let osakaB = MiniMap.WorldPoint(x: 30_000 * Self.metre, y: 75_000 * Self.metre)
        let kyotoUkyo = MiniMap.WorldPoint(x: 65_000 * Self.metre, y: 25_000 * Self.metre)
        let map = MiniMap(
            region: region,
            track: [.init(from: osakaA, to: osakaB)],
            lines: [.init(id: line, color: nil, stops: [osakaA, osakaB])],
            stationMarks: [
                .init(id: StationID(rawValue: 1), name: "Osaka", point: osakaA),
                .init(id: StationID(rawValue: 2), name: "Namba", point: osakaB),
            ],
            lineNames: [line: "Main"]
        )

        // Without camera: unchanged network bounds.
        let networkOnly = map.overviewFocus()
        XCTAssertEqual(networkOnly, WorldRegion(minX: osakaA.x, minY: osakaA.y, maxX: osakaB.x, maxY: osakaB.y))

        // With camera in Kyoto Ukyo-ku: expanded so both network and camera cone appear on open.
        let withCamera = map.overviewFocus(line: nil, including: kyotoUkyo)
        XCTAssertLessThanOrEqual(withCamera.minX, osakaA.x)
        XCTAssertGreaterThanOrEqual(withCamera.maxX, kyotoUkyo.x)
        XCTAssertLessThanOrEqual(withCamera.minY, kyotoUkyo.y)
        XCTAssertGreaterThanOrEqual(withCamera.maxY, osakaB.y)

        // When focusing a specific line, keep that line framed tightly.
        XCTAssertEqual(map.overviewFocus(line: line, including: kyotoUkyo), networkOnly)

        // Non-finite camera points are ignored safely; out-of-region camera clamps to region.
        XCTAssertEqual(map.overviewFocus(line: nil, including: .init(x: .nan, y: 0)), networkOnly)
        let clamped = map.overviewFocus(line: nil, including: .init(x: 999_999 * Self.metre, y: -5_000 * Self.metre))
        XCTAssertEqual(clamped.maxX, region.maxX)
        XCTAssertEqual(clamped.minY, region.minY)
    }

    func testSwiftUIViewsHonorPerfIsolationCompactLayoutAndContrastContracts() throws {
        let miniMap = try source("MiniMapView.swift")
        let mapStruct = try block(startingWith: "private struct NetworkOverviewMap: View {", in: miniMap)
        let loaderStruct = try block(startingWith: "private struct NetworkOverviewLayerLoader: View {", in: miniMap)
        let canvasStruct = try block(startingWith: "private struct NetworkOverviewCanvas: View, Equatable {", in: miniMap)
        let coneStruct = try block(startingWith: "private struct MiniMapCameraConeOverlay: View {", in: miniMap)
        let cameraStruct = try block(startingWith: "private struct NetworkOverviewCamera: View {", in: miniMap)
        let focusedCapsule = try block(startingWith: "private struct FocusedLineCapsule: ViewModifier {", in: miniMap)

        // Credit reads static backdrop.anchor, never session.map3DWorld in body.
        XCTAssertTrue(mapStruct.contains("at: backdrop.anchor"))
        XCTAssertFalse(mapStruct.contains("session.map3DWorld.geoAnchor"))
        XCTAssertTrue(mapStruct.contains(".lineLimit(1)"))
        XCTAssertTrue(mapStruct.contains(".minimumScaleFactor(0.75)"))

        // No nested live Liquid Glass inside the overview map card.
        XCTAssertFalse(mapStruct.contains(".glassBackground("))
        XCTAssertFalse(focusedCapsule.contains(".glassBackground("))
        XCTAssertTrue(mapStruct.contains("usesFlatSurface: true"))
        XCTAssertTrue(mapStruct.contains("isCompactFolded: compact"))

        // Trains isolated via observable model, never causing NetworkOverviewMap.body redraws.
        XCTAssertTrue(mapStruct.contains("NetworkOverviewTrainsModel"))
        XCTAssertFalse(mapStruct.contains("session.selectedStationID"))

        // Layer loader never reads session.map3DWorld in body directly (only inside .task).
        let loaderTaskStart = try XCTUnwrap(loaderStruct.range(of: ".task(id:"))
        let loaderBodyBeforeTask = String(loaderStruct[..<loaderTaskStart.lowerBound])
        XCTAssertFalse(loaderBodyBeforeTask.contains("session.map3DWorld"))

        // Opaque offscreen-cached static canvas with O(1) key equality and over-heatmap geography.
        XCTAssertTrue(canvasStruct.contains("lhs.key == rhs.key"))
        XCTAssertTrue(canvasStruct.contains("Canvas(opaque: true)"))
        XCTAssertTrue(canvasStruct.contains(".drawingGroup(opaque: true)"))
        let drawBase = try XCTUnwrap(canvasStruct.range(of: "MapArt.drawBase("))
        let overHeatmap = try XCTUnwrap(canvasStruct.range(of: "NetworkOverviewBackdropArt.drawOverHeatmap("))
        let drawNames = try XCTUnwrap(canvasStruct.range(of: "NetworkOverviewBackdropArt.drawNames("))
        XCTAssertLessThan(drawBase.lowerBound, overHeatmap.lowerBound)
        XCTAssertLessThan(overHeatmap.lowerBound, drawNames.lowerBound)
        XCTAssertTrue(canvasStruct.contains("withPlate: hasAreaOverlay"))

        // Prominent white-cased camera cone + opening camera delivery.
        XCTAssertTrue(coneStruct.contains("Color.white"))
        XCTAssertTrue(cameraStruct.contains("MiniMapCameraConeOverlay(cone: cone, prominent: true)"))
        XCTAssertTrue(cameraStruct.contains("deliverInitialCameraPoint"))

        // Backdrop view caches layer pieces and exposes drawOverHeatmap.
        let backdropView = try source("NetworkOverviewBackdropView.swift")
        XCTAssertTrue(backdropView.contains("cachedLayer"))
        XCTAssertTrue(backdropView.contains("static func drawOverHeatmap("))

        // PopulationLegendView supports compact folded single-row pill and flat surface.
        let legend = try source("PopulationLegendView.swift")
        XCTAssertTrue(legend.contains("var isCompactFolded = false"))
        XCTAssertTrue(legend.contains("var usesFlatSurface = false"))
        XCTAssertTrue(legend.contains("private var compactFoldedPill: some View"))
    }
}
