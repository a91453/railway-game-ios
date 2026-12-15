// IPAD-SPLIT-SAFE-AREA-HUD-SPEC (decision 1528): the layout engine.
//
// Given one window of IPadSplitSafeAreaHudRegistry and the panels the player
// has open, it works out the window's size class and safe area, puts the
// five HUD groups into whole-point rectangles, and folds panels away until
// the layout is clean: every panel inside the safe area, no two panels
// sharing any area or closer than `panelGapPt`, every control at least
// 44 × 44 pt, and at least `minClearMapPermille` of the safe area left to
// the map. Integer arithmetic only; the same input always gives the same
// rectangles. tools/ui-checks/ipad_split_safe_area_hud_audit.py holds the
// same formulas line for line.

import Foundation

/// A placed HUD group.
struct HudPanelRect: Sendable, Equatable, Codable {
    let panel: HudPanelId
    let rect: IntRect
}

/// A control a finger must reach.
struct HudTouchTarget: Sendable, Equatable, Codable {
    let id: String
    let rect: IntRect
}

/// How far the shown drawer or sheet is pulled out.
enum HudDrawerState: String, Sendable, Equatable, Codable, CaseIterable {
    case none
    case full
    /// Shortened to `compactSheetPeekPt` (bottom sheet) or
    /// `sidePanelPeekHeightPt` (side panel): the guard's third level.
    case peek
}

/// A panel the engine folded away, and why: `compactAuto` (the minimap in a
/// compact window), `compactExclusive` (the older drawer in a compact
/// window), or `<trigger>L<level>` from the guard, the trigger being
/// `overlap` (a collision, a narrow gap or a panel outside the safe area)
/// or `mapRatio` (less than the map floor left).
struct HudCollapse: Sendable, Equatable, Codable {
    let panel: HudPanelId
    let reason: String
}

/// The bottom dock's row.
struct HudDockPlan: Sendable, Equatable, Codable {
    /// Action buttons in the row.
    let visibleActions: Int
    /// The overflow ("more") button holds the rest.
    let showsOverflow: Bool
    let buttonPt: Int
}

/// What the validator found.
struct HudLayoutValidation: Sendable, Equatable, Codable {
    let outside: [HudPanelId]
    /// `a/b=area`, in panel order.
    let overlaps: [String]
    /// `a/b=gap`, in panel order.
    let gaps: [String]
    let smallTouchCount: Int
    let minTouchSidePt: Int
    /// Safe area minus the union of the HUD rectangles, per mille of the
    /// safe area, rounded down.
    let clearMapRatioPermille: Int
}

/// The engine's guarded layout of one window.
struct HudArrangement: Sendable, Equatable, Codable {
    let windowId: String
    let sizeClass: IPadSizeClass
    let safeArea: IntRect
    /// Open panels still shown, in the order they were opened.
    let shown: [HudPanelId]
    let collapsed: [HudCollapse]
    let drawer: HudDrawerState
    let dock: HudDockPlan
    let panels: [HudPanelRect]
    let touchTargets: [HudTouchTarget]
    let validation: HudLayoutValidation
}

enum IPadHudLayoutEngine {
    static let formulaVersion = "ipad-split-safe-area-hud-v1"

    private typealias Registry = IPadSplitSafeAreaHudRegistry
    private static let canonical = HudPanelId.allCases
    private static let drawers: [HudPanelId] = [.trainInspectorDrawer, .timetableBoardSheet]
    private static let minimap = HudPanelId.minimapAndCameraControls

    // MARK: - Window

    static func sizeClass(widthPt width: Int) -> IPadSizeClass {
        let regularMin = Registry.constant("regularMinWidthPt")
        let compactMax = Registry.constant("compactMaxWidthPt")
        if width >= regularMin {
            return .regular
        }
        if width <= compactMax {
            return .compact
        }
        return .transitional
    }

    static func safeArea(for window: IPadWindowEntry) -> IntRect {
        let top = window.topChrome == .statusBar
            ? Registry.constant("statusBarInsetPt")
            : Registry.constant("topHandleClearancePt")
        let bottom = window.reachesHomeIndicator ? Registry.constant("bottomHomeInsetPt") : 0
        return IntRect(x: 0, y: top, w: window.widthPt, h: window.heightPt - top - bottom)
    }

    // MARK: - Dock

    static func dockWidth(count: Int, button: Int) -> Int {
        let gap = Registry.constant("panelGapPt")
        return count * button + (count - 1) * gap + 2 * gap
    }

    static func dockPlan(safe: IntRect, compactRules: Bool) -> HudDockPlan {
        let gap = Registry.constant("panelGapPt")
        let button = Registry.constant("dockButtonPt")
        let total = Registry.dockButtons.count
        let primaries = Registry.dockButtons.filter(\.isPrimary).count
        let room = safe.w - 2 * gap
        if compactRules {
            return HudDockPlan(visibleActions: primaries, showsOverflow: total > primaries, buttonPt: button)
        }
        if dockWidth(count: total, button: button) <= room {
            return HudDockPlan(visibleActions: total, showsOverflow: false, buttonPt: button)
        }
        var visible = primaries
        while visible + 1 < total && dockWidth(count: visible + 2, button: button) <= room {
            visible += 1
        }
        return HudDockPlan(visibleActions: visible, showsOverflow: true, buttonPt: button)
    }

    // MARK: - Placement

    static func place(safe: IntRect, compactRules: Bool, shown: [HudPanelId], drawer: HudDrawerState,
                      dock: HudDockPlan) -> (panels: [HudPanelRect], targets: [HudTouchTarget]) {
        let gap = Registry.constant("panelGapPt")
        let touch = Registry.constant("minTouchTargetPt")
        let denominator = Registry.constant("permilleDenominator")
        let topWidth = min(safe.w - 2 * gap, Registry.constant("topBarMaxWidthPt"))
        let top = IntRect(x: safe.x + (safe.w - topWidth) / 2, y: safe.y + gap, w: topWidth,
                          h: Registry.constant("topBarHeightPt"))
        let count = dock.visibleActions + (dock.showsOverflow ? 1 : 0)
        let dockW = dockWidth(count: count, button: dock.buttonPt)
        let dockH = Registry.constant("dockHeightPt")
        let dockRect = IntRect(x: safe.x + (safe.w - dockW) / 2, y: safe.y + safe.h - gap - dockH, w: dockW, h: dockH)
        let upper = top.maxY + gap
        let lower = dockRect.y - gap
        var rects: [HudPanelId: IntRect] = [.topStatusBar: top, .bottomToolDock: dockRect]
        if compactRules {
            let sheetPermille = Registry.constant("compactSheetHeightPermille")
            for panel in drawers where shown.contains(panel) {
                let height = drawer == .full ? safe.h * sheetPermille / denominator : Registry.constant("compactSheetPeekPt")
                rects[panel] = IntRect(x: safe.x + gap, y: lower - height, w: safe.w - 2 * gap, h: height)
            }
        } else {
            let cap = drawer == .full ? Registry.constant("sidePanelMaxHeightPt") : Registry.constant("sidePanelPeekHeightPt")
            let height = min(lower - upper, cap)
            if shown.contains(.trainInspectorDrawer) {
                rects[.trainInspectorDrawer] = IntRect(x: safe.x + gap, y: upper, w: Registry.constant("inspectorWidthPt"),
                                                       h: height)
            }
            let timetableWidth = Registry.constant("timetableWidthPt")
            if shown.contains(.timetableBoardSheet) {
                rects[.timetableBoardSheet] = IntRect(x: safe.maxX - gap - timetableWidth, y: upper, w: timetableWidth,
                                                      h: height)
            }
            if shown.contains(minimap) {
                let right = rects[.timetableBoardSheet].map { $0.x - gap } ?? safe.maxX - gap
                let size = Registry.constant("minimapSizePt")
                rects[minimap] = IntRect(x: right - size, y: lower - size, w: size, h: size)
            }
        }
        let panels = canonical.compactMap { panel in rects[panel].map { HudPanelRect(panel: panel, rect: $0) } }
        var targets = [HudTouchTarget(id: "speedButton", rect: IntRect(x: top.maxX - touch, y: top.y, w: touch, h: top.h))]
        for index in 0..<count {
            targets.append(HudTouchTarget(id: "dock\(index)",
                                          rect: IntRect(x: dockRect.x + gap + index * (dock.buttonPt + gap),
                                                        y: dockRect.y + gap, w: dock.buttonPt, h: dockRect.h - 2 * gap)))
        }
        for panel in drawers + [minimap] {
            if let rect = rects[panel] {
                targets.append(HudTouchTarget(id: "\(panel.rawValue).button",
                                              rect: IntRect(x: rect.maxX - touch, y: rect.y, w: touch, h: touch)))
            }
        }
        return (panels, targets)
    }

    // MARK: - Validation

    static func validate(safe: IntRect, panels: [HudPanelRect], targets: [HudTouchTarget]) -> HudLayoutValidation {
        let gap = Registry.constant("panelGapPt")
        let maxOverlap = Registry.constant("maxOverlapAreaPt2")
        let touch = Registry.constant("minTouchTargetPt")
        let denominator = Registry.constant("permilleDenominator")
        let outside = panels.filter { !safe.contains($0.rect) }.map(\.panel)
        var overlaps: [String] = []
        var gaps: [String] = []
        for first in 0..<panels.count {
            for second in (first + 1)..<max(first + 1, panels.count) {
                let a = panels[first]
                let b = panels[second]
                let shared = a.rect.intersectionArea(b.rect)
                let name = "\(a.panel.rawValue)/\(b.panel.rawValue)"
                if shared > maxOverlap {
                    overlaps.append("\(name)=\(shared)")
                } else if shared == 0 && a.rect.gap(to: b.rect) < gap {
                    gaps.append("\(name)=\(a.rect.gap(to: b.rect))")
                }
            }
        }
        let sides = targets.map { min($0.rect.w, $0.rect.h) }
        let net = safe.area - IntRect.unionArea(of: panels.map(\.rect), clippedTo: safe)
        return HudLayoutValidation(outside: outside, overlaps: overlaps, gaps: gaps,
                                   smallTouchCount: sides.filter { $0 < touch }.count,
                                   minTouchSidePt: sides.min() ?? 0,
                                   clearMapRatioPermille: net * denominator / safe.area)
    }

    static func hasCollision(_ validation: HudLayoutValidation) -> Bool {
        !validation.outside.isEmpty || !validation.overlaps.isEmpty || !validation.gaps.isEmpty
            || validation.smallTouchCount > 0
    }

    static func isClean(_ validation: HudLayoutValidation) -> Bool {
        !hasCollision(validation) && validation.clearMapRatioPermille >= Registry.constant("minClearMapPermille")
    }

    // MARK: - Guarded arrangement

    static func arrange(window: IPadWindowEntry, openOrder: [HudPanelId]) -> HudArrangement {
        let sizeClass = sizeClass(widthPt: window.widthPt)
        let compactRules = sizeClass != .regular
        let safe = safeArea(for: window)
        var shown = openOrder.filter { !$0.isPinnedGroup }
        var collapsed: [HudCollapse] = []
        if compactRules {
            if let index = shown.firstIndex(of: minimap) {
                shown.remove(at: index)
                collapsed.append(HudCollapse(panel: minimap, reason: "compactAuto"))
            }
            let open = shown.filter { drawers.contains($0) }
            for panel in open.dropLast() {
                shown.removeAll { $0 == panel }
                collapsed.append(HudCollapse(panel: panel, reason: "compactExclusive"))
            }
        }
        var drawer: HudDrawerState = shown.contains(where: { drawers.contains($0) }) ? .full : .none
        let dock = dockPlan(safe: safe, compactRules: compactRules)
        var placed = place(safe: safe, compactRules: compactRules, shown: shown, drawer: drawer, dock: dock)
        var validation = validate(safe: safe, panels: placed.panels, targets: placed.targets)
        while !isClean(validation) {
            let trigger = hasCollision(validation) ? "overlap" : "mapRatio"
            let open = shown.filter { drawers.contains($0) }
            if let index = shown.firstIndex(of: minimap) {
                shown.remove(at: index)
                collapsed.append(HudCollapse(panel: minimap, reason: "\(trigger)L1"))
            } else if open.count >= 2 {
                shown.removeAll { $0 == open[0] }
                collapsed.append(HudCollapse(panel: open[0], reason: "\(trigger)L2"))
            } else if drawer == .full && !open.isEmpty {
                drawer = .peek
            } else if !open.isEmpty {
                shown.removeAll { $0 == open[0] }
                collapsed.append(HudCollapse(panel: open[0], reason: "\(trigger)L3"))
                drawer = .none
            } else {
                break
            }
            placed = place(safe: safe, compactRules: compactRules, shown: shown, drawer: drawer, dock: dock)
            validation = validate(safe: safe, panels: placed.panels, targets: placed.targets)
        }
        return HudArrangement(windowId: window.id, sizeClass: sizeClass, safeArea: safe, shown: shown,
                              collapsed: collapsed, drawer: drawer, dock: dock, panels: placed.panels,
                              touchTargets: placed.targets, validation: validation)
    }

    /// The largest rectangle of the safe area no panel covers (the map's
    /// central working area). Candidate edges are the safe area's and the
    /// panels'; the first largest in (top, bottom, left, right) order wins.
    static func largestClearRect(panels: [IntRect], safe: IntRect) -> IntRect {
        let pieces = panels.compactMap { $0.intersection(safe) }
        let xs = Array(Set([safe.x, safe.maxX] + pieces.flatMap { [$0.x, $0.maxX] })).sorted()
        let ys = Array(Set([safe.y, safe.maxY] + pieces.flatMap { [$0.y, $0.maxY] })).sorted()
        var best = IntRect(x: safe.x, y: safe.y, w: 0, h: 0)
        for a in 0..<ys.count {
            for b in (a + 1)..<max(a + 1, ys.count) {
                for c in 0..<xs.count {
                    for d in (c + 1)..<max(c + 1, xs.count) {
                        let candidate = IntRect(x: xs[c], y: ys[a], w: xs[d] - xs[c], h: ys[b] - ys[a])
                        if candidate.area > best.area && pieces.allSatisfy({ candidate.intersectionArea($0) == 0 }) {
                            best = candidate
                        }
                    }
                }
            }
        }
        return best
    }

    // MARK: - Naive layout (what the guard prevents)

    /// A layout with no safe area, no size class and no guard, every dock
    /// button squeezed into one row, checked against the real safe area.
    static func naiveValidation(window: IPadWindowEntry, openOrder: [HudPanelId]) -> HudLayoutValidation {
        let gap = Registry.constant("panelGapPt")
        let bounds = IntRect(x: 0, y: 0, w: window.widthPt, h: window.heightPt)
        let total = Registry.dockButtons.count
        let room = bounds.w - 2 * gap
        let button = min(Registry.constant("dockButtonPt"), (room - 2 * gap - (total - 1) * gap) / total)
        let placed = place(safe: bounds, compactRules: false, shown: openOrder.filter { !$0.isPinnedGroup },
                           drawer: .full, dock: HudDockPlan(visibleActions: total, showsOverflow: false, buttonPt: button))
        return validate(safe: safeArea(for: window), panels: placed.panels, targets: placed.targets)
    }

    // MARK: - Output strings

    static func failureDescription(_ validation: HudLayoutValidation) -> String {
        let floor = Registry.constant("minClearMapPermille")
        let outside = validation.outside.map(\.rawValue).joined(separator: ",")
        let overlaps = validation.overlaps.joined(separator: ";")
        let gaps = validation.gaps.joined(separator: ";")
        let map = validation.clearMapRatioPermille
        return "outside=\(outside.isEmpty ? "none" : outside) overlap=\(overlaps.isEmpty ? "none" : overlaps) "
            + "gap=\(gaps.isEmpty ? "none" : gaps) smallTouch=\(validation.smallTouchCount) "
            + "minTouch=\(validation.minTouchSidePt) map=\(map)\(map < floor ? "<" : ">=")\(floor)"
    }

    static func describe(_ arrangement: HudArrangement) -> String {
        let validation = arrangement.validation
        guard isClean(validation) else {
            return "INVALID " + failureDescription(validation)
        }
        let shown = canonical.dropFirst(2).filter { arrangement.shown.contains($0) }.map(\.rawValue).joined(separator: "+")
        let collapsed = arrangement.collapsed.map { "\($0.panel.rawValue):\($0.reason)" }.joined(separator: ",")
        let core = largestClearRect(panels: arrangement.panels.map(\.rect), safe: arrangement.safeArea)
        let dock = arrangement.dock
        return "\(arrangement.sizeClass.rawValue) shown=\(shown.isEmpty ? "none" : shown) "
            + "collapsed=\(collapsed.isEmpty ? "none" : collapsed) drawer=\(arrangement.drawer.rawValue) "
            + "dock=\(dock.visibleActions)/\(Registry.dockButtons.count)\(dock.showsOverflow ? "+more" : "") "
            + "touch=\(validation.minTouchSidePt) map=\(validation.clearMapRatioPermille) core=\(core)"
    }

    static func naiveDescription(window: IPadWindowEntry, openOrder: [HudPanelId]) -> String {
        let validation = naiveValidation(window: window, openOrder: openOrder)
        return (isClean(validation) ? "PASS " : "FAIL ") + failureDescription(validation)
    }
}

extension HudPanelId {
    /// The top status bar and the bottom dock: always shown.
    var isPinnedGroup: Bool { self == .topStatusBar || self == .bottomToolDock }
}

/// One standard case's result.
struct IPadHudCaseResult: Sendable, Equatable, Codable {
    let id: String
    let expected: String
    let actual: String
    var matches: Bool { expected == actual }
}

/// Runs the sixteen standard cases and checks them against the registry.
enum IPadHudStandardCaseRunner {
    static func output(for standardCase: IPadHudStandardCase) -> String {
        guard let scenario = IPadSplitSafeAreaHudRegistry.scenario(standardCase.scenario) else {
            return "unknownScenario(\(standardCase.scenario))"
        }
        guard let window = IPadSplitSafeAreaHudRegistry.window(scenario.window) else {
            return "unknownWindow(\(scenario.window))"
        }
        let order = standardCase.reverseOpenOrder ? Array(scenario.openOrder.reversed()) : scenario.openOrder
        switch standardCase.mode {
        case .naiveAudit:
            return IPadHudLayoutEngine.naiveDescription(window: window, openOrder: order)
        case .arrange:
            return IPadHudLayoutEngine.describe(IPadHudLayoutEngine.arrange(window: window, openOrder: order))
        }
    }

    static func run() -> [IPadHudCaseResult] {
        IPadSplitSafeAreaHudRegistry.standardCases.map {
            IPadHudCaseResult(id: $0.id, expected: $0.expected, actual: output(for: $0))
        }
    }

    static var allMatch: Bool { run().allSatisfy(\.matches) }
}
