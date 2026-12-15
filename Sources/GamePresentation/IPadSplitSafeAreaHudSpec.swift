// IPAD-SPLIT-SAFE-AREA-HUD-SPEC (decision 1528): the iPad window sizes the
// game must lay its HUD out in (full screen in both orientations, Split View
// at 2/3, 1/2 and 1/3, Slide Over and Stage Manager windows), the safe-area
// insets of each, the five HUD groups, and the rules that keep them apart,
// keep every control at least 44 × 44 pt and keep at least 520‰ of the safe
// area showing the map.
//
// Rules and data only, in whole points (`pt`), square points (`pt2`) and
// per-mille (`permille`); a rectangle is `[x, y, w, h]`. Nothing here draws
// a view: the app's SwiftUI HUD is untouched and has no caller of this yet.
// Decision 1513 owns Dynamic Type and line widths inside a panel; this
// decision owns the window's size class, where each panel's rectangle goes,
// and which panel folds away first. The engine is
// IPadSplitSafeAreaHudEngine.swift; tools/ui-checks/
// ipad_split_safe_area_hud_audit.py recomputes the sixteen standard cases
// from this file with the same integer formulas.
//
// Every value carries where it comes from: `exactMath` (a unit, a hard
// geometric relation, Apple's 44 pt minimum touch target), `publicSpec`
// (a published screen size in points) or `gameDefault` (a representative
// value no device measurement has tuned yet; the audit's `--pending` lists
// all of them).

import Foundation

/// Where a value comes from (decision 1528).
enum IPadHudValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit, a geometric relation, or Apple's minimum touch target.
    case exactMath
    /// A published screen size in points.
    case publicSpec
    /// A representative value still to be tuned on devices.
    case gameDefault
}

/// A named whole-number constant of the layout rules.
struct IPadHudConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    /// `pt`, `pt2` or `permille`.
    let unit: String
    let source: IPadHudValueSource
}

/// An axis-aligned rectangle in whole points, coded as `[x, y, w, h]`.
struct IntRect: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
    let x: Int
    let y: Int
    let w: Int
    let h: Int

    init(x: Int, y: Int, w: Int, h: Int) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Int.self)
        let y = try container.decode(Int.self)
        let w = try container.decode(Int.self)
        let h = try container.decode(Int.self)
        guard container.isAtEnd, w >= 0, h >= 0 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "IntRect must be [x, y, w, h] with w, h >= 0"))
        }
        self.init(x: x, y: y, w: w, h: h)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(w)
        try container.encode(h)
    }

    var maxX: Int { x + w }
    var maxY: Int { y + h }
    var area: Int { w > 0 && h > 0 ? w * h : 0 }
    var description: String { "[\(x),\(y),\(w),\(h)]" }

    /// The common part, or nil when the two share no area (touching edges
    /// share none).
    func intersection(_ other: IntRect) -> IntRect? {
        let left = Swift.max(x, other.x)
        let top = Swift.max(y, other.y)
        let right = Swift.min(maxX, other.maxX)
        let bottom = Swift.min(maxY, other.maxY)
        guard right > left, bottom > top else { return nil }
        return IntRect(x: left, y: top, w: right - left, h: bottom - top)
    }

    func intersectionArea(_ other: IntRect) -> Int {
        intersection(other)?.area ?? 0
    }

    /// The smallest rectangle holding both.
    func boundingUnion(_ other: IntRect) -> IntRect {
        let left = Swift.min(x, other.x)
        let top = Swift.min(y, other.y)
        return IntRect(x: left, y: top, w: Swift.max(maxX, other.maxX) - left, h: Swift.max(maxY, other.maxY) - top)
    }

    func contains(_ other: IntRect) -> Bool {
        other.x >= x && other.y >= y && other.maxX <= maxX && other.maxY <= maxY
    }

    /// Spacing between two rectangles that share no area: the larger of the
    /// horizontal and vertical clearances (negative or zero when they
    /// overlap or touch).
    func gap(to other: IntRect) -> Int {
        let dx = Swift.max(other.x - maxX, x - other.maxX)
        let dy = Swift.max(other.y - maxY, y - other.maxY)
        return Swift.max(dx, dy)
    }

    /// Area of the union of `rects`, each first cut to `clip`, by
    /// coordinate compression: exact, no double counting.
    static func unionArea(of rects: [IntRect], clippedTo clip: IntRect) -> Int {
        let pieces = rects.compactMap { $0.intersection(clip) }
        guard !pieces.isEmpty else { return 0 }
        let xs = Array(Set(pieces.flatMap { [$0.x, $0.maxX] })).sorted()
        let ys = Array(Set(pieces.flatMap { [$0.y, $0.maxY] })).sorted()
        var total = 0
        for i in 0..<(xs.count - 1) {
            for j in 0..<(ys.count - 1) {
                let cell = IntRect(x: xs[i], y: ys[j], w: xs[i + 1] - xs[i], h: ys[j + 1] - ys[j])
                if pieces.contains(where: { $0.contains(cell) }) {
                    total += cell.area
                }
            }
        }
        return total
    }
}

/// The representative iPads.
enum IPadModel: String, Sendable, Equatable, Codable, CaseIterable {
    /// iPad mini 6 and 7, 744 × 1133 pt.
    case ipadMini
    /// iPad Air 11-inch, 820 × 1180 pt.
    case ipadAir11
    /// iPad Pro 13-inch, 1032 × 1376 pt.
    case ipadPro13
}

/// A screen size in points, portrait way up.
struct IPadDeviceSpec: Sendable, Equatable, Codable {
    let device: IPadModel
    let name: String
    let portraitWidthPt: Int
    let portraitHeightPt: Int
    let source: IPadHudValueSource
}

enum IPadOrientation: String, Sendable, Equatable, Codable, CaseIterable {
    case landscape
    case portrait
}

/// The five iPadOS window arrangements the game is laid out for.
enum IPadWindowConfiguration: String, Sendable, Equatable, Codable, CaseIterable {
    case fullScreenLandscape
    case fullScreenPortrait
    case splitTwoThirds
    case splitOneHalf
    case splitOneThirdOrSlideOver
}

/// What sits across the top of a window.
enum IPadWindowChrome: String, Sendable, Equatable, Codable, CaseIterable {
    /// The system status bar (full screen and Split View).
    case statusBar
    /// A Slide Over or Stage Manager window's grab handle.
    case windowHandle
}

/// The width class a window's HUD is laid out for.
enum IPadSizeClass: String, Sendable, Equatable, Codable, CaseIterable {
    /// At most `compactMaxWidthPt` wide.
    case compact
    /// Between the two bounds; laid out with the compact rules.
    case transitional
    /// At least `regularMinWidthPt` wide.
    case regular
}

/// One window of the geometry matrix.
struct IPadWindowEntry: Sendable, Equatable, Codable {
    let id: String
    let device: IPadModel
    let orientation: IPadOrientation
    let configuration: IPadWindowConfiguration
    let widthPt: Int
    let heightPt: Int
    let topChrome: IPadWindowChrome
    /// The window's bottom edge is the screen's, above the Home indicator.
    let reachesHomeIndicator: Bool
    /// A Stage Manager window (its size is the player's, not the system's).
    let isStageManager: Bool
    let source: IPadHudValueSource
}

/// The five HUD groups of the game screen.
enum HudPanelId: String, Sendable, Equatable, Codable, CaseIterable {
    /// Money, clock and speed: always shown.
    case topStatusBar
    /// Build, buy train and cancel: always shown.
    case bottomToolDock
    /// The selected train's details.
    case trainInspectorDrawer
    /// A station's or the whole line's timetable.
    case timetableBoardSheet
    /// The minimap and the 3D camera switch.
    case minimapAndCameraControls
}

/// A HUD group and the order it folds away in (0 never; 1 first).
struct HudPanelSpec: Sendable, Equatable, Codable {
    let panel: HudPanelId
    let title: String
    let isPinned: Bool
    let collapseLevel: Int
}

/// A button of the bottom tool dock.
struct HudDockButton: Sendable, Equatable, Codable {
    let id: String
    let title: String
    /// Primary buttons always stay in the row; secondary ones may move into
    /// the overflow menu.
    let isPrimary: Bool
}

/// One of the twelve window situations.
struct IPadHudScenarioEntry: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let window: String
    /// The panels the player has open, oldest first; the last is the one
    /// just opened.
    let openOrder: [HudPanelId]
}

/// How a standard case is computed.
enum IPadHudCaseMode: String, Sendable, Equatable, Codable, CaseIterable {
    /// The engine's guarded arrangement.
    case arrange
    /// A naive layout (no safe area, no size class, no guard) put through
    /// the same validator, to show what the guard prevents.
    case naiveAudit
}

/// One of the sixteen standard cases, with its exact expected output.
struct IPadHudStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    let mode: IPadHudCaseMode
    /// Open the scenario's panels in the reverse order.
    let reverseOpenOrder: Bool
    let expected: String
}

/// Decision 1528's registry.
enum IPadSplitSafeAreaHudRegistry {
    static let decision = 1528

    static let constants: [IPadHudConstant] = [
        IPadHudConstant(name: "minTouchTargetPt", value: 44, unit: "pt", source: .exactMath),
        IPadHudConstant(name: "maxOverlapAreaPt2", value: 0, unit: "pt2", source: .exactMath),
        IPadHudConstant(name: "permilleDenominator", value: 1000, unit: "permille", source: .exactMath),
        IPadHudConstant(name: "statusBarInsetPt", value: 24, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "topHandleClearancePt", value: 32, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "bottomHomeInsetPt", value: 20, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "panelGapPt", value: 8, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "compactMaxWidthPt", value: 440, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "regularMinWidthPt", value: 504, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "minClearMapPermille", value: 520, unit: "permille", source: .gameDefault),
        IPadHudConstant(name: "fullScreenDualTargetPermille", value: 650, unit: "permille", source: .gameDefault),
        IPadHudConstant(name: "topBarHeightPt", value: 44, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "topBarMaxWidthPt", value: 600, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "dockHeightPt", value: 60, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "dockButtonPt", value: 52, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "inspectorWidthPt", value: 320, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "timetableWidthPt", value: 340, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "sidePanelMaxHeightPt", value: 600, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "sidePanelPeekHeightPt", value: 360, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "minimapSizePt", value: 160, unit: "pt", source: .gameDefault),
        IPadHudConstant(name: "compactSheetHeightPermille", value: 400, unit: "permille", source: .gameDefault),
        IPadHudConstant(name: "compactSheetPeekPt", value: 160, unit: "pt", source: .gameDefault),
    ]

    static let devices: [IPadDeviceSpec] = [
        IPadDeviceSpec(device: .ipadMini, name: "iPad mini 6/7", portraitWidthPt: 744, portraitHeightPt: 1133, source: .publicSpec),
        IPadDeviceSpec(device: .ipadAir11, name: "iPad Air 11", portraitWidthPt: 820, portraitHeightPt: 1180, source: .publicSpec),
        IPadDeviceSpec(device: .ipadPro13, name: "iPad Pro 13", portraitWidthPt: 1032, portraitHeightPt: 1376, source: .publicSpec),
    ]

    static let windows: [IPadWindowEntry] = [
        IPadWindowEntry(id: "mini-full-l", device: .ipadMini, orientation: .landscape, configuration: .fullScreenLandscape, widthPt: 1133, heightPt: 744, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "mini-full-p", device: .ipadMini, orientation: .portrait, configuration: .fullScreenPortrait, widthPt: 744, heightPt: 1133, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "mini-23-l", device: .ipadMini, orientation: .landscape, configuration: .splitTwoThirds, widthPt: 803, heightPt: 744, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "mini-12-l", device: .ipadMini, orientation: .landscape, configuration: .splitOneHalf, widthPt: 561, heightPt: 744, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "mini-12-p", device: .ipadMini, orientation: .portrait, configuration: .splitOneHalf, widthPt: 367, heightPt: 1133, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "mini-13-l", device: .ipadMini, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 320, heightPt: 744, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "mini-so-l", device: .ipadMini, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 320, heightPt: 744, topChrome: .windowHandle, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "air-full-l", device: .ipadAir11, orientation: .landscape, configuration: .fullScreenLandscape, widthPt: 1180, heightPt: 820, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "air-full-p", device: .ipadAir11, orientation: .portrait, configuration: .fullScreenPortrait, widthPt: 820, heightPt: 1180, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "air-23-l", device: .ipadAir11, orientation: .landscape, configuration: .splitTwoThirds, widthPt: 795, heightPt: 820, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "air-12-l", device: .ipadAir11, orientation: .landscape, configuration: .splitOneHalf, widthPt: 585, heightPt: 820, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "air-12-p", device: .ipadAir11, orientation: .portrait, configuration: .splitOneHalf, widthPt: 405, heightPt: 1180, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "air-13-l", device: .ipadAir11, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 375, heightPt: 820, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "air-sm", device: .ipadAir11, orientation: .landscape, configuration: .splitOneHalf, widthPt: 480, heightPt: 640, topChrome: .windowHandle, reachesHomeIndicator: false, isStageManager: true, source: .gameDefault),
        IPadWindowEntry(id: "pro-full-l", device: .ipadPro13, orientation: .landscape, configuration: .fullScreenLandscape, widthPt: 1376, heightPt: 1032, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "pro-full-p", device: .ipadPro13, orientation: .portrait, configuration: .fullScreenPortrait, widthPt: 1032, heightPt: 1376, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),
        IPadWindowEntry(id: "pro-23-l", device: .ipadPro13, orientation: .landscape, configuration: .splitTwoThirds, widthPt: 991, heightPt: 1032, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "pro-12-l", device: .ipadPro13, orientation: .landscape, configuration: .splitOneHalf, widthPt: 683, heightPt: 1032, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "pro-12-p", device: .ipadPro13, orientation: .portrait, configuration: .splitOneHalf, widthPt: 511, heightPt: 1376, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "pro-13-l", device: .ipadPro13, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 375, heightPt: 1032, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "pro-so-p", device: .ipadPro13, orientation: .portrait, configuration: .splitOneThirdOrSlideOver, widthPt: 375, heightPt: 1376, topChrome: .windowHandle, reachesHomeIndicator: true, isStageManager: false, source: .gameDefault),
        IPadWindowEntry(id: "pro-sm", device: .ipadPro13, orientation: .landscape, configuration: .splitTwoThirds, widthPt: 900, heightPt: 720, topChrome: .windowHandle, reachesHomeIndicator: false, isStageManager: true, source: .gameDefault),
    ]

    static let panels: [HudPanelSpec] = [
        HudPanelSpec(panel: .topStatusBar, title: "資金／時鐘／速率", isPinned: true, collapseLevel: 0),
        HudPanelSpec(panel: .bottomToolDock, title: "建造／買車／取消工具列", isPinned: true, collapseLevel: 0),
        HudPanelSpec(panel: .trainInspectorDrawer, title: "列車詳細抽屜", isPinned: false, collapseLevel: 2),
        HudPanelSpec(panel: .timetableBoardSheet, title: "車站／全線時刻表", isPinned: false, collapseLevel: 2),
        HudPanelSpec(panel: .minimapAndCameraControls, title: "小地圖／3D 視角切換", isPinned: false, collapseLevel: 1),
    ]

    static let dockButtons: [HudDockButton] = [
        HudDockButton(id: "build", title: "建造", isPrimary: true),
        HudDockButton(id: "buyTrain", title: "買車", isPrimary: true),
        HudDockButton(id: "cancel", title: "取消", isPrimary: true),
        HudDockButton(id: "demolish", title: "拆除", isPrimary: false),
        HudDockButton(id: "signal", title: "號誌", isPrimary: false),
        HudDockButton(id: "depot", title: "機廠", isPrimary: false),
        HudDockButton(id: "layers", title: "圖層", isPrimary: false),
    ]

    static let scenarios: [IPadHudScenarioEntry] = [
        IPadHudScenarioEntry(id: "S01", title: "iPad Pro 13 橫屏全螢幕雙面板與小地圖並存", window: "pro-full-l", openOrder: [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S02", title: "iPad Air 11 橫屏 1/2 Split 雙面板", window: "air-12-l", openOrder: [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S03", title: "iPad Air 11 1/2 Split 轉直屏單面板互斥", window: "air-12-p", openOrder: [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S04", title: "iPad mini Slide Over 320 強制底部抽屜", window: "mini-so-l", openOrder: [.minimapAndCameraControls, .trainInspectorDrawer]),
        IPadHudScenarioEntry(id: "S05", title: "iPad Pro 13 Stage Manager 頂部把手避讓", window: "pro-sm", openOrder: [.timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S06", title: "iPad Air 11 全螢幕開時刻表收列車詳情", window: "air-full-l", openOrder: [.trainInspectorDrawer, .minimapAndCameraControls, .timetableBoardSheet]),
        IPadHudScenarioEntry(id: "S07", title: "iPad mini 直屏全螢幕三面板降階", window: "mini-full-p", openOrder: [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S08", title: "iPad Pro 13 直屏 1/2 Split 511 剛過 regular", window: "pro-12-p", openOrder: [.trainInspectorDrawer, .timetableBoardSheet]),
        IPadHudScenarioEntry(id: "S09", title: "iPad mini 1/3 Split 320 時刻表讓位列車詳情", window: "mini-13-l", openOrder: [.timetableBoardSheet, .trainInspectorDrawer]),
        IPadHudScenarioEntry(id: "S10", title: "iPad Pro 13 橫屏 2/3 Split 雙面板", window: "pro-23-l", openOrder: [.trainInspectorDrawer, .timetableBoardSheet, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S11", title: "iPad Air 11 Stage Manager 480 過渡寬度", window: "air-sm", openOrder: [.trainInspectorDrawer, .minimapAndCameraControls]),
        IPadHudScenarioEntry(id: "S12", title: "iPad Pro 13 直屏 Slide Over 375 時刻表", window: "pro-so-p", openOrder: [.timetableBoardSheet]),
    ]

    static let standardCases: [IPadHudStandardCase] = [
        IPadHudStandardCase(id: "C01", scenario: "S01", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=trainInspectorDrawer+timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=651 core=[328,76,700,700]"),
        IPadHudStandardCase(id: "C02", scenario: "S02", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:overlapL1,trainInspectorDrawer:overlapL2 drawer=peek dock=7/7 touch=44 map=618 core=[0,444,585,288]"),
        IPadHudStandardCase(id: "C03", scenario: "S03", mode: .arrange, reverseOpenOrder: false, expected: "compact shown=timetableBoardSheet collapsed=minimapAndCameraControls:compactAuto,trainInspectorDrawer:compactExclusive drawer=full dock=3/7+more touch=44 map=546 core=[0,76,405,554]"),
        IPadHudStandardCase(id: "C04", scenario: "S04", mode: .arrange, reverseOpenOrder: false, expected: "compact shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=652 core=[0,84,320,404]"),
        IPadHudStandardCase(id: "C05", scenario: "S05", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=571 core=[0,84,552,400]"),
        IPadHudStandardCase(id: "C06", scenario: "S06", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=720 core=[0,76,832,656]"),
        IPadHudStandardCase(id: "C07", scenario: "S07", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=683 core=[0,76,396,969]"),
        IPadHudStandardCase(id: "C08", scenario: "S08", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=timetableBoardSheet collapsed=trainInspectorDrawer:overlapL2 drawer=full dock=7/7 touch=44 map=630 core=[0,684,511,604]"),
        IPadHudStandardCase(id: "C09", scenario: "S09", mode: .arrange, reverseOpenOrder: false, expected: "compact shown=trainInspectorDrawer collapsed=timetableBoardSheet:compactExclusive drawer=peek dock=3/7+more touch=44 map=656 core=[0,76,320,412]"),
        IPadHudStandardCase(id: "C10", scenario: "S10", mode: .arrange, reverseOpenOrder: false, expected: "regular shown=trainInspectorDrawer+timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1 drawer=full dock=7/7 touch=44 map=542 core=[328,76,315,868]"),
        IPadHudStandardCase(id: "C11", scenario: "S11", mode: .arrange, reverseOpenOrder: false, expected: "transitional shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=624 core=[0,84,480,320]"),
        IPadHudStandardCase(id: "C12", scenario: "S12", mode: .arrange, reverseOpenOrder: false, expected: "compact shown=timetableBoardSheet collapsed=none drawer=full dock=3/7+more touch=44 map=555 core=[0,84,375,667]"),
        IPadHudStandardCase(id: "C13", scenario: "S06", mode: .arrange, reverseOpenOrder: true, expected: "regular shown=trainInspectorDrawer collapsed=minimapAndCameraControls:mapRatioL1,timetableBoardSheet:mapRatioL2 drawer=full dock=7/7 touch=44 map=733 core=[328,76,852,656]"),
        IPadHudStandardCase(id: "C14", scenario: "S04", mode: .naiveAudit, reverseOpenOrder: false, expected: "FAIL outside=topStatusBar,bottomToolDock,trainInspectorDrawer overlap=trainInspectorDrawer/minimapAndCameraControls=24320 gap=none smallTouch=7 minTouch=34 map=55<520"),
        IPadHudStandardCase(id: "C15", scenario: "S05", mode: .naiveAudit, reverseOpenOrder: false, expected: "FAIL outside=topStatusBar overlap=none gap=none smallTouch=0 minTouch=44 map=577>=520"),
        IPadHudStandardCase(id: "C16", scenario: "S02", mode: .naiveAudit, reverseOpenOrder: false, expected: "FAIL outside=topStatusBar,bottomToolDock overlap=trainInspectorDrawer/timetableBoardSheet=54600;trainInspectorDrawer/minimapAndCameraControls=12160 gap=none smallTouch=0 minTouch=44 map=137<520"),
    ]

    static func constant(_ name: String) -> Int {
        constants.first { $0.name == name }?.value ?? 0
    }

    static func window(_ id: String) -> IPadWindowEntry? {
        windows.first { $0.id == id }
    }

    static func device(_ model: IPadModel) -> IPadDeviceSpec? {
        devices.first { $0.device == model }
    }

    static func scenario(_ id: String) -> IPadHudScenarioEntry? {
        scenarios.first { $0.id == id }
    }
}
