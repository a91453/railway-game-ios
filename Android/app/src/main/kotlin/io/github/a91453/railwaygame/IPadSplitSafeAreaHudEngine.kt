package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.HudPanelId.BOTTOM_TOOL_DOCK
import io.github.a91453.railwaygame.HudPanelId.MINIMAP_AND_CAMERA_CONTROLS
import io.github.a91453.railwaygame.HudPanelId.TIMETABLE_BOARD_SHEET
import io.github.a91453.railwaygame.HudPanelId.TOP_STATUS_BAR
import io.github.a91453.railwaygame.HudPanelId.TRAIN_INSPECTOR_DRAWER
import io.github.a91453.railwaygame.IPadSplitSafeAreaHudRegistry as Registry

// Decision 2107: the Android copy of iOS decision 1528,
// `Sources/GamePresentation/IPadSplitSafeAreaHudEngine.swift`.
//
// Given one window and the panels the player has open, it works out the window's
// size class and safe area, puts the five HUD groups into whole-point
// rectangles, and folds panels away until the layout is clean: every panel
// inside the safe area, no two sharing any area or closer than `panelGapPt`,
// every control at least 44 × 44, and at least `minClearMapPermille` of the safe
// area left to the map. Integers only; the same input always gives the same
// rectangles.

/** A placed HUD group. */
data class HudPanelRect(val panel: HudPanelId, val rect: HudIntRect)

/** A control a finger must reach. */
data class HudTouchTarget(val id: String, val rect: HudIntRect)

/** How far the shown drawer or sheet is pulled out. */
enum class HudDrawerState(val rawValue: String) {
    NONE("none"),
    FULL("full"),
    /** Shortened to `compactSheetPeekPt` (bottom sheet) or `sidePanelPeekHeightPt` (side panel). */
    PEEK("peek"),
}

/**
 * A panel the engine folded away, and why: `compactAuto` (the minimap in a
 * compact window), `compactExclusive` (the older drawer in a compact window), or
 * `<trigger>L<level>` from the guard, the trigger being `overlap` (a collision, a
 * narrow gap, a small control or a panel outside the safe area) or `mapRatio`.
 */
data class HudCollapse(val panel: HudPanelId, val reason: String)

/** The bottom dock's row. */
data class HudDockPlan(
    /** Action buttons in the row. */
    val visibleActions: Int,
    /** The overflow ("more") button holds the rest. */
    val showsOverflow: Boolean,
    val buttonPt: Int,
)

/** What the validator found. */
data class HudLayoutValidation(
    val outside: List<HudPanelId>,
    /** `a/b=area`, in panel order. */
    val overlaps: List<String>,
    /** `a/b=gap`, in panel order. */
    val gaps: List<String>,
    val smallTouchCount: Int,
    val minTouchSidePt: Int,
    /** Safe area minus the union of the HUD rectangles, per mille of the safe area, rounded down. */
    val clearMapRatioPermille: Int,
)

/** The engine's guarded layout of one window. */
data class HudArrangement(
    val windowId: String,
    val sizeClass: IPadSizeClass,
    val safeArea: HudIntRect,
    /** Open panels still shown, in the order they were opened. */
    val shown: List<HudPanelId>,
    val collapsed: List<HudCollapse>,
    val drawer: HudDrawerState,
    val dock: HudDockPlan,
    val panels: List<HudPanelRect>,
    val touchTargets: List<HudTouchTarget>,
    val validation: HudLayoutValidation,
)

object IPadHudLayoutEngine {
    const val FORMULA_VERSION: String = "ipad-split-safe-area-hud-v1"

    private val drawers = listOf(TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET)

    // Window

    fun sizeClass(widthPt: Int): IPadSizeClass = when {
        widthPt >= Registry.constant("regularMinWidthPt") -> IPadSizeClass.REGULAR
        widthPt <= Registry.constant("compactMaxWidthPt") -> IPadSizeClass.COMPACT
        else -> IPadSizeClass.TRANSITIONAL
    }

    fun safeArea(window: IPadWindowEntry): HudIntRect {
        val top = Registry.constant(if (window.topChrome == IPadWindowChrome.STATUS_BAR) "statusBarInsetPt" else "topHandleClearancePt")
        val bottom = if (window.reachesHomeIndicator) Registry.constant("bottomHomeInsetPt") else 0
        return HudIntRect(x = 0, y = top, w = window.widthPt, h = window.heightPt - top - bottom)
    }

    // Dock

    fun dockWidth(count: Int, button: Int): Int {
        val gap = Registry.constant("panelGapPt")
        return count * button + (count - 1) * gap + 2 * gap
    }

    fun dockPlan(safe: HudIntRect, compactRules: Boolean): HudDockPlan {
        val button = Registry.constant("dockButtonPt")
        val total = Registry.dockButtons.size
        val primaries = Registry.dockButtons.count { it.isPrimary }
        val room = safe.w - 2 * Registry.constant("panelGapPt")
        if (compactRules) return HudDockPlan(primaries, showsOverflow = total > primaries, buttonPt = button)
        if (dockWidth(total, button) <= room) return HudDockPlan(total, showsOverflow = false, buttonPt = button)
        var visible = primaries
        while (visible + 1 < total && dockWidth(visible + 2, button) <= room) visible += 1
        return HudDockPlan(visible, showsOverflow = true, buttonPt = button)
    }

    // Placement

    fun place(
        safe: HudIntRect, compactRules: Boolean, shown: List<HudPanelId>, drawer: HudDrawerState, dock: HudDockPlan,
    ): Pair<List<HudPanelRect>, List<HudTouchTarget>> {
        val gap = Registry.constant("panelGapPt")
        val touch = Registry.constant("minTouchTargetPt")
        val topWidth = minOf(safe.w - 2 * gap, Registry.constant("topBarMaxWidthPt"))
        val top = HudIntRect(safe.x + (safe.w - topWidth) / 2, safe.y + gap, topWidth, Registry.constant("topBarHeightPt"))
        val count = dock.visibleActions + if (dock.showsOverflow) 1 else 0
        val dockW = dockWidth(count, dock.buttonPt)
        val dockH = Registry.constant("dockHeightPt")
        val dockRect = HudIntRect(safe.x + (safe.w - dockW) / 2, safe.y + safe.h - gap - dockH, dockW, dockH)
        val upper = top.maxY + gap
        val lower = dockRect.y - gap
        val rects = mutableMapOf(TOP_STATUS_BAR to top, BOTTOM_TOOL_DOCK to dockRect)
        if (compactRules) {
            val height = if (drawer == HudDrawerState.FULL) {
                (safe.h.toLong() * Registry.constant("compactSheetHeightPermille") / Registry.constant("permilleDenominator")).toInt()
            } else {
                Registry.constant("compactSheetPeekPt")
            }
            for (panel in drawers) {
                if (panel in shown) rects[panel] = HudIntRect(safe.x + gap, lower - height, safe.w - 2 * gap, height)
            }
        } else {
            val cap = Registry.constant(if (drawer == HudDrawerState.FULL) "sidePanelMaxHeightPt" else "sidePanelPeekHeightPt")
            val height = minOf(lower - upper, cap)
            if (TRAIN_INSPECTOR_DRAWER in shown) {
                rects[TRAIN_INSPECTOR_DRAWER] = HudIntRect(safe.x + gap, upper, Registry.constant("inspectorWidthPt"), height)
            }
            if (TIMETABLE_BOARD_SHEET in shown) {
                val width = Registry.constant("timetableWidthPt")
                rects[TIMETABLE_BOARD_SHEET] = HudIntRect(safe.maxX - gap - width, upper, width, height)
            }
            if (MINIMAP_AND_CAMERA_CONTROLS in shown) {
                val right = (rects[TIMETABLE_BOARD_SHEET]?.x ?: safe.maxX) - gap
                val size = Registry.constant("minimapSizePt")
                rects[MINIMAP_AND_CAMERA_CONTROLS] = HudIntRect(right - size, lower - size, size, size)
            }
        }
        val panels = HudPanelId.entries.mapNotNull { panel -> rects[panel]?.let { HudPanelRect(panel, it) } }
        val targets = mutableListOf(HudTouchTarget("speedButton", HudIntRect(top.maxX - touch, top.y, touch, top.h)))
        for (index in 0 until count) {
            val x = dockRect.x + gap + index * (dock.buttonPt + gap)
            targets += HudTouchTarget("dock$index", HudIntRect(x, dockRect.y + gap, dock.buttonPt, dockRect.h - 2 * gap))
        }
        for (panel in drawers + MINIMAP_AND_CAMERA_CONTROLS) {
            val rect = rects[panel] ?: continue
            targets += HudTouchTarget("${panel.rawValue}.button", HudIntRect(rect.maxX - touch, rect.y, touch, touch))
        }
        return panels to targets
    }

    // Validation

    fun validate(safe: HudIntRect, panels: List<HudPanelRect>, targets: List<HudTouchTarget>): HudLayoutValidation {
        val gap = Registry.constant("panelGapPt")
        val maxOverlap = Registry.constant("maxOverlapAreaPt2")
        val touch = Registry.constant("minTouchTargetPt")
        val overlaps = mutableListOf<String>()
        val gaps = mutableListOf<String>()
        for ((index, a) in panels.withIndex()) {
            for (b in panels.drop(index + 1)) {
                val shared = a.rect.intersectionArea(b.rect)
                val name = "${a.panel.rawValue}/${b.panel.rawValue}"
                if (shared > maxOverlap) {
                    overlaps += "$name=$shared"
                } else if (shared == 0L && a.rect.gap(to = b.rect) < gap) {
                    gaps += "$name=${a.rect.gap(to = b.rect)}"
                }
            }
        }
        val sides = targets.map { minOf(it.rect.w, it.rect.h) }
        val net = safe.area - HudIntRect.unionArea(panels.map { it.rect }, clippedTo = safe)
        return HudLayoutValidation(
            outside = panels.filter { !safe.contains(it.rect) }.map { it.panel }, overlaps = overlaps, gaps = gaps,
            smallTouchCount = sides.count { it < touch }, minTouchSidePt = sides.minOrNull() ?: 0,
            clearMapRatioPermille = (net * Registry.constant("permilleDenominator") / safe.area).toInt(),
        )
    }

    fun hasCollision(validation: HudLayoutValidation): Boolean =
        validation.outside.isNotEmpty() || validation.overlaps.isNotEmpty() || validation.gaps.isNotEmpty() || validation.smallTouchCount > 0

    fun isClean(validation: HudLayoutValidation): Boolean =
        !hasCollision(validation) && validation.clearMapRatioPermille >= Registry.constant("minClearMapPermille")

    // Guarded arrangement

    fun arrange(window: IPadWindowEntry, openOrder: List<HudPanelId>): HudArrangement {
        val sizeClass = sizeClass(window.widthPt)
        val compactRules = sizeClass != IPadSizeClass.REGULAR
        val safe = safeArea(window)
        val shown = openOrder.filterTo(mutableListOf()) { !it.isPinnedGroup }
        val collapsed = mutableListOf<HudCollapse>()
        if (compactRules) {
            if (shown.remove(MINIMAP_AND_CAMERA_CONTROLS)) collapsed += HudCollapse(MINIMAP_AND_CAMERA_CONTROLS, "compactAuto")
            for (panel in shown.filter { it in drawers }.dropLast(1)) {
                shown.removeAll { it == panel }
                collapsed += HudCollapse(panel, "compactExclusive")
            }
        }
        var drawer = if (shown.any { it in drawers }) HudDrawerState.FULL else HudDrawerState.NONE
        val dock = dockPlan(safe, compactRules)
        while (true) {
            val (panels, targets) = place(safe, compactRules, shown, drawer, dock)
            val validation = validate(safe, panels, targets)
            val open = shown.filter { it in drawers }
            if (isClean(validation) || (open.isEmpty() && MINIMAP_AND_CAMERA_CONTROLS !in shown)) {
                return HudArrangement(window.id, sizeClass, safe, shown.toList(), collapsed, drawer, dock, panels, targets, validation)
            }
            val trigger = if (hasCollision(validation)) "overlap" else "mapRatio"
            if (shown.remove(MINIMAP_AND_CAMERA_CONTROLS)) {
                collapsed += HudCollapse(MINIMAP_AND_CAMERA_CONTROLS, "${trigger}L1")
            } else if (open.size >= 2) {
                shown.removeAll { it == open[0] }
                collapsed += HudCollapse(open[0], "${trigger}L2")
            } else if (drawer == HudDrawerState.FULL) {
                drawer = HudDrawerState.PEEK
            } else {
                shown.removeAll { it == open[0] }
                collapsed += HudCollapse(open[0], "${trigger}L3")
                drawer = HudDrawerState.NONE
            }
        }
    }

    /**
     * The largest rectangle of the safe area no panel covers (the map's central
     * working area). Candidate edges are the safe area's and the panels'; the
     * first largest in (top, bottom, left, right) order wins.
     */
    fun largestClearRect(panels: List<HudIntRect>, safe: HudIntRect): HudIntRect {
        val pieces = panels.mapNotNull { it.intersection(safe) }
        val xs = (listOf(safe.x, safe.maxX) + pieces.flatMap { listOf(it.x, it.maxX) }).distinct().sorted()
        val ys = (listOf(safe.y, safe.maxY) + pieces.flatMap { listOf(it.y, it.maxY) }).distinct().sorted()
        var best = HudIntRect(safe.x, safe.y, 0, 0)
        for ((a, top) in ys.withIndex()) {
            for (bottom in ys.drop(a + 1)) {
                for ((c, left) in xs.withIndex()) {
                    for (right in xs.drop(c + 1)) {
                        val candidate = HudIntRect(left, top, right - left, bottom - top)
                        if (candidate.area > best.area && pieces.none { candidate.intersectionArea(it) > 0 }) best = candidate
                    }
                }
            }
        }
        return best
    }

    // Naive layout (what the guard prevents)

    /**
     * A layout with no safe area, no size class and no guard, every dock button
     * squeezed into one row, checked against the real safe area.
     */
    fun naiveValidation(window: IPadWindowEntry, openOrder: List<HudPanelId>): HudLayoutValidation {
        val gap = Registry.constant("panelGapPt")
        val bounds = HudIntRect(0, 0, window.widthPt, window.heightPt)
        val total = Registry.dockButtons.size
        val room = bounds.w - 2 * gap
        val button = minOf(Registry.constant("dockButtonPt"), (room - 2 * gap - (total - 1) * gap) / total)
        val (panels, targets) = place(
            bounds, compactRules = false, shown = openOrder.filter { !it.isPinnedGroup }, drawer = HudDrawerState.FULL,
            dock = HudDockPlan(total, showsOverflow = false, buttonPt = button),
        )
        return validate(safeArea(window), panels, targets)
    }

    // Output strings

    private fun orNone(items: List<String>, separator: String): String = if (items.isEmpty()) "none" else items.joinToString(separator)

    fun failureDescription(validation: HudLayoutValidation): String {
        val floor = Registry.constant("minClearMapPermille")
        val map = validation.clearMapRatioPermille
        return "outside=${orNone(validation.outside.map { it.rawValue }, ",")} overlap=${orNone(validation.overlaps, ";")} " +
            "gap=${orNone(validation.gaps, ";")} smallTouch=${validation.smallTouchCount} " +
            "minTouch=${validation.minTouchSidePt} map=$map${if (map < floor) "<" else ">="}$floor"
    }

    fun describe(arrangement: HudArrangement): String {
        val validation = arrangement.validation
        if (!isClean(validation)) return "INVALID " + failureDescription(validation)
        val shown = HudPanelId.entries.filter { !it.isPinnedGroup && it in arrangement.shown }.map { it.rawValue }
        val collapsed = arrangement.collapsed.map { "${it.panel.rawValue}:${it.reason}" }
        val core = largestClearRect(arrangement.panels.map { it.rect }, arrangement.safeArea)
        val dock = arrangement.dock
        return "${arrangement.sizeClass.rawValue} shown=${orNone(shown, "+")} " +
            "collapsed=${orNone(collapsed, ",")} drawer=${arrangement.drawer.rawValue} " +
            "dock=${dock.visibleActions}/${Registry.dockButtons.size}${if (dock.showsOverflow) "+more" else ""} " +
            "touch=${validation.minTouchSidePt} map=${validation.clearMapRatioPermille} core=$core"
    }

    fun naiveDescription(window: IPadWindowEntry, openOrder: List<HudPanelId>): String {
        val validation = naiveValidation(window, openOrder)
        return (if (isClean(validation)) "PASS " else "FAIL ") + failureDescription(validation)
    }
}

/** One standard case's result. */
data class IPadHudCaseResult(val id: String, val expected: String, val actual: String) {
    val matches: Boolean get() = expected == actual
}

/** Runs the sixteen standard cases and checks them against the registry. */
object IPadHudStandardCaseRunner {
    fun output(standardCase: IPadHudStandardCase): String {
        val scenario = Registry.scenario(standardCase.scenario) ?: return "unknownScenario(${standardCase.scenario})"
        val window = Registry.window(scenario.window) ?: return "unknownWindow(${scenario.window})"
        val order = if (standardCase.reverseOpenOrder) scenario.openOrder.reversed() else scenario.openOrder
        return when (standardCase.mode) {
            IPadHudCaseMode.NAIVE_AUDIT -> IPadHudLayoutEngine.naiveDescription(window, order)
            IPadHudCaseMode.ARRANGE -> IPadHudLayoutEngine.describe(IPadHudLayoutEngine.arrange(window, order))
        }
    }

    fun run(): List<IPadHudCaseResult> = Registry.standardCases.map { IPadHudCaseResult(it.id, it.expected, output(it)) }

    val allMatch: Boolean get() = run().all { it.matches }
}
