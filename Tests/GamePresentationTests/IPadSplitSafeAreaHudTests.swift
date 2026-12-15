import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1528: the iPad window matrix, safe areas, HUD panel avoidance,
/// touch targets and the map floor (IPadSplitSafeAreaHudSpec.swift and
/// IPadSplitSafeAreaHudEngine.swift).
final class IPadSplitSafeAreaHudTests: XCTestCase {
    private typealias Registry = IPadSplitSafeAreaHudRegistry
    private typealias Engine = IPadHudLayoutEngine

    /// The sixteen outputs exactly as decision 1528's table and the audit
    /// tool (tools/ui-checks/ipad_split_safe_area_hud_audit.py) hold them.
    private static let pythonOutputs: [String: String] = [
        "C01": "regular shown=trainInspectorDrawer+timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=651 core=[328,76,700,700]",
        "C02": "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:overlapL1,trainInspectorDrawer:overlapL2 drawer=peek dock=7/7 touch=44 map=618 core=[0,444,585,288]",
        "C03": "compact shown=timetableBoardSheet collapsed=minimapAndCameraControls:compactAuto,trainInspectorDrawer:compactExclusive drawer=full dock=3/7+more touch=44 map=546 core=[0,76,405,554]",
        "C04": "compact shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=652 core=[0,84,320,404]",
        "C05": "regular shown=timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=571 core=[0,84,552,400]",
        "C06": "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=720 core=[0,76,832,656]",
        "C07": "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=683 core=[0,76,396,969]",
        "C08": "regular shown=timetableBoardSheet collapsed=trainInspectorDrawer:overlapL2 drawer=full dock=7/7 touch=44 map=630 core=[0,684,511,604]",
        "C09": "compact shown=trainInspectorDrawer collapsed=timetableBoardSheet:compactExclusive drawer=peek dock=3/7+more touch=44 map=656 core=[0,76,320,412]",
        "C10": "regular shown=trainInspectorDrawer+timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1 drawer=full dock=7/7 touch=44 map=542 core=[328,76,315,868]",
        "C11": "transitional shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=624 core=[0,84,480,320]",
        "C12": "compact shown=timetableBoardSheet collapsed=none drawer=full dock=3/7+more touch=44 map=555 core=[0,84,375,667]",
        "C13": "regular shown=trainInspectorDrawer collapsed=minimapAndCameraControls:mapRatioL1,timetableBoardSheet:mapRatioL2 drawer=full dock=7/7 touch=44 map=733 core=[328,76,852,656]",
        "C14": "FAIL outside=topStatusBar,bottomToolDock,trainInspectorDrawer overlap=trainInspectorDrawer/minimapAndCameraControls=24320 gap=none smallTouch=7 minTouch=34 map=55<520",
        "C15": "FAIL outside=topStatusBar overlap=none gap=none smallTouch=0 minTouch=44 map=577>=520",
        "C16": "FAIL outside=topStatusBar,bottomToolDock overlap=trainInspectorDrawer/timetableBoardSheet=54600;trainInspectorDrawer/minimapAndCameraControls=12160 gap=none smallTouch=0 minTouch=44 map=137<520",
    ]

    private static let expandable: [HudPanelId] = [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]

    /// Every order of every subset of the three panels a player can open.
    private static var allOpenOrders: [[HudPanelId]] {
        var orders: [[HudPanelId]] = [[]]
        for first in expandable {
            orders.append([first])
            for second in expandable where second != first {
                orders.append([first, second])
                for third in expandable where third != first && third != second {
                    orders.append([first, second, third])
                }
            }
        }
        return orders
    }

    private func window(_ id: String) throws -> IPadWindowEntry {
        try XCTUnwrap(Registry.window(id), id)
    }

    private func arrange(_ windowId: String, _ order: [HudPanelId]) throws -> HudArrangement {
        Engine.arrange(window: try window(windowId), openOrder: order)
    }

    private func rect(_ arrangement: HudArrangement, _ panel: HudPanelId) -> IntRect? {
        arrangement.panels.first { $0.panel == panel }?.rect
    }

    // MARK: - Registry

    func testConstantsKeepTheirContract() {
        XCTAssertEqual(Registry.decision, 1528)
        XCTAssertEqual(Engine.formulaVersion, "ipad-split-safe-area-hud-v1")
        XCTAssertEqual(Set(Registry.constants.map(\.name)).count, Registry.constants.count)
        XCTAssertEqual(Registry.constant("minTouchTargetPt"), 44)
        XCTAssertEqual(Registry.constant("maxOverlapAreaPt2"), 0)
        XCTAssertEqual(Registry.constant("permilleDenominator"), 1000)
        XCTAssertGreaterThanOrEqual(Registry.constant("topHandleClearancePt"), 24)
        XCTAssertEqual(Registry.constant("bottomHomeInsetPt"), 20)
        XCTAssertGreaterThanOrEqual(Registry.constant("panelGapPt"), 8)
        XCTAssertEqual(Registry.constant("compactMaxWidthPt"), 440)
        XCTAssertEqual(Registry.constant("regularMinWidthPt"), 504)
        XCTAssertEqual(Registry.constant("minClearMapPermille"), 520)
        XCTAssertEqual(Registry.constant("fullScreenDualTargetPermille"), 650)
        let exact = Registry.constants.filter { $0.source == .exactMath }.map(\.name)
        XCTAssertEqual(exact, ["minTouchTargetPt", "maxOverlapAreaPt2", "permilleDenominator"])
        for name in ["statusBarInsetPt", "topHandleClearancePt", "bottomHomeInsetPt", "minClearMapPermille"] {
            XCTAssertEqual(Registry.constants.first { $0.name == name }?.source, .gameDefault, name)
        }
    }

    func testWindowMatrixCoversSixScreensAndFiveConfigurations() throws {
        let sizes = Dictionary(uniqueKeysWithValues: Registry.devices.map { ($0.device, [$0.portraitWidthPt, $0.portraitHeightPt]) })
        XCTAssertEqual(sizes, [.ipadMini: [744, 1133], .ipadAir11: [820, 1180], .ipadPro13: [1032, 1376]])
        XCTAssertTrue(Registry.devices.allSatisfy { $0.source == .publicSpec })
        XCTAssertEqual(Set(Registry.windows.map(\.id)).count, Registry.windows.count)
        XCTAssertEqual(Set(Registry.windows.map(\.configuration)), Set(IPadWindowConfiguration.allCases))
        let fullScreens = Registry.windows.filter { $0.configuration == .fullScreenLandscape || $0.configuration == .fullScreenPortrait }
        XCTAssertEqual(fullScreens.count, 6)
        for entry in fullScreens {
            let device = try XCTUnwrap(Registry.device(entry.device))
            let long = max(device.portraitWidthPt, device.portraitHeightPt)
            let short = min(device.portraitWidthPt, device.portraitHeightPt)
            let expected = entry.orientation == .landscape ? [long, short] : [short, long]
            XCTAssertEqual([entry.widthPt, entry.heightPt], expected, entry.id)
        }
        for entry in Registry.windows where entry.configuration == .splitOneThirdOrSlideOver {
            XCTAssertTrue((320...375).contains(entry.widthPt), entry.id)
        }
        XCTAssertTrue(Registry.windows.contains { $0.widthPt == 320 && $0.topChrome == .windowHandle })
        XCTAssertTrue(Registry.windows.contains(where: \.isStageManager))
    }

    func testPanelsAndDock() {
        XCTAssertEqual(Registry.panels.map(\.panel), HudPanelId.allCases)
        XCTAssertEqual(Registry.panels.filter(\.isPinned).map(\.panel), [.topStatusBar, .bottomToolDock])
        XCTAssertEqual(Registry.panels.first { $0.panel == .minimapAndCameraControls }?.collapseLevel, 1)
        XCTAssertEqual(Registry.dockButtons.filter(\.isPrimary).map(\.id), ["build", "buyTrain", "cancel"])
        XCTAssertEqual(Registry.scenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
    }

    // MARK: - Geometry

    func testIntRectGeometryIsExact() throws {
        let a = IntRect(x: 0, y: 0, w: 100, h: 50)
        let b = IntRect(x: 60, y: 20, w: 100, h: 100)
        XCTAssertEqual(a.intersection(b), IntRect(x: 60, y: 20, w: 40, h: 30))
        XCTAssertEqual(a.intersectionArea(b), 1200)
        XCTAssertEqual(IntRect.unionArea(of: [a, b], clippedTo: IntRect(x: 0, y: 0, w: 1000, h: 1000)), 5000 + 10_000 - 1200)
        XCTAssertEqual(IntRect.unionArea(of: [a, a], clippedTo: IntRect(x: 0, y: 0, w: 1000, h: 1000)), 5000)
        XCTAssertEqual(IntRect.unionArea(of: [b], clippedTo: a), 1200)
        let touching = IntRect(x: 100, y: 0, w: 10, h: 10)
        XCTAssertNil(a.intersection(touching))
        XCTAssertEqual(a.gap(to: touching), 0)
        XCTAssertEqual(a.gap(to: IntRect(x: 108, y: 70, w: 10, h: 10)), 20)
        XCTAssertEqual(a.boundingUnion(b), IntRect(x: 0, y: 0, w: 160, h: 120))
        XCTAssertTrue(b.boundingUnion(a).contains(a))
        let data = try JSONEncoder().encode(b)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[60,20,100,100]")
        XCTAssertEqual(try JSONDecoder().decode(IntRect.self, from: data), b)
        XCTAssertThrowsError(try JSONDecoder().decode(IntRect.self, from: Data("[0,0,-1,4]".utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(IntRect.self, from: Data("[0,0,1]".utf8)))
    }

    func testSizeClassBoundaries() throws {
        XCTAssertEqual(Engine.sizeClass(widthPt: 320), .compact)
        XCTAssertEqual(Engine.sizeClass(widthPt: 440), .compact)
        XCTAssertEqual(Engine.sizeClass(widthPt: 441), .transitional)
        XCTAssertEqual(Engine.sizeClass(widthPt: 503), .transitional)
        XCTAssertEqual(Engine.sizeClass(widthPt: 504), .regular)
        for entry in Registry.windows {
            switch entry.configuration {
            case .splitOneThirdOrSlideOver:
                XCTAssertEqual(Engine.sizeClass(widthPt: entry.widthPt), .compact, entry.id)
            case .splitTwoThirds, .fullScreenLandscape, .fullScreenPortrait:
                XCTAssertEqual(Engine.sizeClass(widthPt: entry.widthPt), .regular, entry.id)
            case .splitOneHalf:
                break
            }
        }
        XCTAssertEqual(Engine.sizeClass(widthPt: try window("air-12-l").widthPt), .regular)
        XCTAssertEqual(Engine.sizeClass(widthPt: try window("air-12-p").widthPt), .compact)
        XCTAssertEqual(Engine.sizeClass(widthPt: try window("pro-12-p").widthPt), .regular)
        XCTAssertEqual(Engine.sizeClass(widthPt: try window("air-sm").widthPt), .transitional)
    }

    func testSafeAreaInsets() throws {
        XCTAssertEqual(Engine.safeArea(for: try window("pro-full-l")), IntRect(x: 0, y: 24, w: 1376, h: 988))
        XCTAssertEqual(Engine.safeArea(for: try window("mini-so-l")), IntRect(x: 0, y: 32, w: 320, h: 692))
        XCTAssertEqual(Engine.safeArea(for: try window("pro-sm")), IntRect(x: 0, y: 32, w: 900, h: 688))
        for entry in Registry.windows {
            let safe = Engine.safeArea(for: entry)
            XCTAssertGreaterThanOrEqual(safe.y, 24, entry.id)
            XCTAssertEqual(entry.heightPt - safe.maxY, entry.reachesHomeIndicator ? 20 : 0, entry.id)
        }
    }

    // MARK: - The contract on every window

    func testEveryWindowAndOpenOrderGivesACleanLayout() {
        let gap = Registry.constant("panelGapPt")
        for entry in Registry.windows {
            for order in Self.allOpenOrders {
                let result = Engine.arrange(window: entry, openOrder: order)
                let label = "\(entry.id) \(order.map(\.rawValue))"
                XCTAssertTrue(Engine.isClean(result.validation), label)
                for first in 0..<result.panels.count {
                    XCTAssertTrue(result.safeArea.contains(result.panels[first].rect), label)
                    for second in (first + 1)..<result.panels.count {
                        let a = result.panels[first].rect
                        let b = result.panels[second].rect
                        XCTAssertEqual(a.intersectionArea(b), 0, label)
                        XCTAssertGreaterThanOrEqual(a.gap(to: b), gap, label)
                    }
                }
                for target in result.touchTargets {
                    XCTAssertGreaterThanOrEqual(target.rect.w, 44, "\(label) \(target.id)")
                    XCTAssertGreaterThanOrEqual(target.rect.h, 44, "\(label) \(target.id)")
                }
                XCTAssertGreaterThanOrEqual(result.validation.clearMapRatioPermille, 520, label)
                if let dock = rect(result, .bottomToolDock) {
                    XCTAssertLessThanOrEqual(dock.w, result.safeArea.w - 2 * gap, "\(label): the dock row wraps")
                } else {
                    XCTFail("\(label): no dock")
                }
                XCTAssertNotNil(rect(result, .topStatusBar), label)
                if result.sizeClass != .regular {
                    XCTAssertFalse(result.shown.contains(.minimapAndCameraControls), label)
                    XCTAssertLessThanOrEqual(result.shown.count, 1, label)
                    XCTAssertTrue(result.dock.showsOverflow, label)
                }
                if let lastDrawer = order.last(where: { $0 != .minimapAndCameraControls }) {
                    XCTAssertTrue(result.shown.contains(lastDrawer), "\(label): the panel just opened was dropped")
                }
            }
        }
    }

    // MARK: - Situations

    func testProLandscapeKeepsBothPanelsAndSixtyFivePercentMap() throws {
        let result = try arrange("pro-full-l", [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls])
        XCTAssertEqual(result.sizeClass, .regular)
        XCTAssertEqual(result.shown.count, 3)
        XCTAssertTrue(result.collapsed.isEmpty)
        XCTAssertGreaterThanOrEqual(result.validation.clearMapRatioPermille, Registry.constant("fullScreenDualTargetPermille"))
        let inspector = try XCTUnwrap(rect(result, .trainInspectorDrawer))
        let timetable = try XCTUnwrap(rect(result, .timetableBoardSheet))
        XCTAssertEqual(inspector.x, 8)
        XCTAssertEqual(timetable.maxX, 1376 - 8)
    }

    func testAirHalfSplitRotationSwitchesToOneBottomSheet() throws {
        let order: [HudPanelId] = [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]
        let landscape = try arrange("air-12-l", order)
        let portrait = try arrange("air-12-p", order)
        XCTAssertEqual(landscape.sizeClass, .regular)
        XCTAssertEqual(portrait.sizeClass, .compact)
        XCTAssertEqual(portrait.shown, [.timetableBoardSheet])
        XCTAssertEqual(portrait.collapsed, [
            HudCollapse(panel: .minimapAndCameraControls, reason: "compactAuto"),
            HudCollapse(panel: .trainInspectorDrawer, reason: "compactExclusive"),
        ])
        let sheet = try XCTUnwrap(rect(portrait, .timetableBoardSheet))
        XCTAssertEqual(sheet.w, 405 - 16)
        let dock = try XCTUnwrap(rect(portrait, .bottomToolDock))
        XCTAssertEqual(dock.y - sheet.maxY, 8)
    }

    func testMiniSlideOverForcesBottomSheetAndOverflowMenu() throws {
        let entry = try window("mini-so-l")
        let order: [HudPanelId] = [.minimapAndCameraControls, .trainInspectorDrawer]
        let result = Engine.arrange(window: entry, openOrder: order)
        XCTAssertEqual(result.sizeClass, .compact)
        XCTAssertEqual(result.drawer, .peek)
        XCTAssertEqual(result.dock, HudDockPlan(visibleActions: 3, showsOverflow: true, buttonPt: 52))
        XCTAssertEqual(result.validation.minTouchSidePt, 44)
        let naive = Engine.naiveValidation(window: entry, openOrder: order)
        XCTAssertEqual(naive.minTouchSidePt, 34)
        XCTAssertEqual(naive.smallTouchCount, 7)
        XCTAssertLessThan(naive.clearMapRatioPermille, 520)
    }

    func testStageManagerHandleIsAvoided() throws {
        let entry = try window("pro-sm")
        let result = Engine.arrange(window: entry, openOrder: [.timetableBoardSheet, .minimapAndCameraControls])
        let top = try XCTUnwrap(rect(result, .topStatusBar))
        XCTAssertGreaterThanOrEqual(top.y, Registry.constant("topHandleClearancePt"))
        XCTAssertTrue(result.panels.allSatisfy { $0.rect.y >= 32 })
        let naive = Engine.naiveValidation(window: entry, openOrder: [.timetableBoardSheet, .minimapAndCameraControls])
        XCTAssertEqual(naive.outside, [.topStatusBar])
    }

    func testOpeningTimetableFoldsTheInspectorToKeepTheMapFloor() throws {
        let opened = try arrange("air-full-l", [.trainInspectorDrawer, .minimapAndCameraControls, .timetableBoardSheet])
        XCTAssertEqual(opened.shown, [.timetableBoardSheet])
        XCTAssertEqual(opened.collapsed.map(\.reason), ["mapRatioL1", "mapRatioL2"])
        let reversed = try arrange("air-full-l", [.timetableBoardSheet, .minimapAndCameraControls, .trainInspectorDrawer])
        XCTAssertEqual(reversed.shown, [.trainInspectorDrawer])
        let entry = try window("air-full-l")
        let naive = Engine.naiveValidation(window: entry, openOrder: [.trainInspectorDrawer, .minimapAndCameraControls,
                                                                       .timetableBoardSheet])
        XCTAssertEqual(naive.clearMapRatioPermille, 498)
    }

    func testLayoutIsDeterministicAndCodable() throws {
        let first = try arrange("pro-23-l", [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls])
        let second = try arrange("pro-23-l", [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls])
        XCTAssertEqual(first, second)
        let data = try JSONEncoder().encode(first)
        XCTAssertEqual(try JSONDecoder().decode(HudArrangement.self, from: data), first)
        let registryData = try JSONEncoder().encode(Registry.windows)
        XCTAssertEqual(try JSONDecoder().decode([IPadWindowEntry].self, from: registryData), Registry.windows)
    }

    // MARK: - Standard cases

    func testStandardCasesMatchRegistryAndPython() {
        let results = IPadHudStandardCaseRunner.run()
        XCTAssertEqual(results.count, 16)
        for result in results {
            XCTAssertEqual(result.actual, result.expected, result.id)
            XCTAssertEqual(result.actual, Self.pythonOutputs[result.id], result.id)
        }
        XCTAssertEqual(Set(results.map(\.id)), Set(Self.pythonOutputs.keys))
        XCTAssertTrue(IPadHudStandardCaseRunner.allMatch)
    }
}
