package io.github.a91453.railwaygame

// Decision 2107: the Android copy of iOS decision 1528,
// `Sources/GamePresentation/IPadSplitSafeAreaHudSpec.swift`: the window sizes a
// large screen gives the game (full screen, split, slide-over, free-form), the
// safe area of each, the five HUD groups, and the numbers that keep them apart,
// keep every control at least 44 × 44 and keep at least 520‰ of the safe area
// showing the map.
//
// Rules and data only, in whole points; on Android one point is one dp. Names,
// order and texts are iOS's; each enum keeps the iOS case name in `rawValue`.
// IPadSplitSafeAreaHudEngineTest reads the Swift file and fails when the two
// differ. No screen uses this yet: AdaptiveHudPolicy still lays the game out.

/** Where a value comes from. */
enum class IPadHudValueSource(val rawValue: String) {
    /** A unit, a geometric relation, or the minimum touch target. */
    EXACT_MATH("exactMath"),
    /** A published screen size in points. */
    PUBLIC_SPEC("publicSpec"),
    /** A representative value still to be tuned on devices. */
    GAME_DEFAULT("gameDefault"),
}

/** A named whole-number constant; [unit] is `pt`, `pt2` or `permille`. */
data class IPadHudConstant(val name: String, val value: Int, val unit: String, val source: IPadHudValueSource)

/**
 * An axis-aligned rectangle in whole points: iOS's `IntRect`, renamed because
 * Compose has a class of that name with other fields. Areas are [Long], as wide
 * as Swift's `Int`: a large window's area in per mille does not fit 32 bits.
 */
data class HudIntRect(val x: Int, val y: Int, val w: Int, val h: Int) {
    val maxX: Int get() = x + w
    val maxY: Int get() = y + h
    val area: Long get() = if (w > 0 && h > 0) w.toLong() * h else 0

    /** `[x,y,w,h]`, which is also how iOS encodes it. */
    override fun toString(): String = "[$x,$y,$w,$h]"

    /** The common part, or null when the two share no area (touching edges share none). */
    fun intersection(other: HudIntRect): HudIntRect? {
        val left = maxOf(x, other.x)
        val top = maxOf(y, other.y)
        val right = minOf(maxX, other.maxX)
        val bottom = minOf(maxY, other.maxY)
        return if (right > left && bottom > top) HudIntRect(left, top, right - left, bottom - top) else null
    }

    fun intersectionArea(other: HudIntRect): Long = intersection(other)?.area ?: 0

    /** The smallest rectangle holding both. */
    fun boundingUnion(other: HudIntRect): HudIntRect {
        val left = minOf(x, other.x)
        val top = minOf(y, other.y)
        return HudIntRect(left, top, maxOf(maxX, other.maxX) - left, maxOf(maxY, other.maxY) - top)
    }

    fun contains(other: HudIntRect): Boolean =
        other.x >= x && other.y >= y && other.maxX <= maxX && other.maxY <= maxY

    /** The larger of the horizontal and vertical clearances; zero or less when the two touch or overlap. */
    fun gap(to: HudIntRect): Int = maxOf(maxOf(to.x - maxX, x - to.maxX), maxOf(to.y - maxY, y - to.maxY))

    companion object {
        /** Reads iOS's coded form: exactly `[x, y, w, h]`, with neither side negative. */
        fun fromCoded(values: List<Int>): HudIntRect {
            require(values.size == 4 && values[2] >= 0 && values[3] >= 0) { "A rectangle must be [x, y, w, h] with w, h >= 0" }
            return HudIntRect(values[0], values[1], values[2], values[3])
        }

        /** Area of the union of [of], each first cut to [clippedTo]: exact, nothing counted twice. */
        fun unionArea(of: List<HudIntRect>, clippedTo: HudIntRect): Long {
            val pieces = of.mapNotNull { it.intersection(clippedTo) }
            val xs = pieces.flatMap { listOf(it.x, it.maxX) }.distinct().sorted()
            val ys = pieces.flatMap { listOf(it.y, it.maxY) }.distinct().sorted()
            var total = 0L
            for ((left, right) in xs.zipWithNext()) {
                for ((top, bottom) in ys.zipWithNext()) {
                    val cell = HudIntRect(left, top, right - left, bottom - top)
                    if (pieces.any { it.contains(cell) }) total += cell.area
                }
            }
            return total
        }
    }
}

/** The representative tablets. */
enum class IPadModel(val rawValue: String) {
    /** 744 × 1133. */
    IPAD_MINI("ipadMini"),
    /** 820 × 1180. */
    IPAD_AIR11("ipadAir11"),
    /** 1032 × 1376. */
    IPAD_PRO13("ipadPro13"),
}

/** A screen size in points, portrait way up. */
data class IPadDeviceSpec(
    val device: IPadModel,
    val name: String,
    val portraitWidthPt: Int,
    val portraitHeightPt: Int,
    val source: IPadHudValueSource,
)

enum class IPadOrientation(val rawValue: String) {
    LANDSCAPE("landscape"),
    PORTRAIT("portrait"),
}

/** The five window arrangements the game is laid out for. */
enum class IPadWindowConfiguration(val rawValue: String) {
    FULL_SCREEN_LANDSCAPE("fullScreenLandscape"),
    FULL_SCREEN_PORTRAIT("fullScreenPortrait"),
    SPLIT_TWO_THIRDS("splitTwoThirds"),
    SPLIT_ONE_HALF("splitOneHalf"),
    SPLIT_ONE_THIRD_OR_SLIDE_OVER("splitOneThirdOrSlideOver"),
}

/** What sits across the top of a window. */
enum class IPadWindowChrome(val rawValue: String) {
    /** The system status bar (full screen and split). */
    STATUS_BAR("statusBar"),
    /** The grab handle of a slide-over or free-form window. */
    WINDOW_HANDLE("windowHandle"),
}

/** The width class a window's HUD is laid out for. */
enum class IPadSizeClass(val rawValue: String) {
    /** At most `compactMaxWidthPt` wide. */
    COMPACT("compact"),
    /** Between the two bounds; laid out with the compact rules. */
    TRANSITIONAL("transitional"),
    /** At least `regularMinWidthPt` wide. */
    REGULAR("regular"),
}

/** One window of the geometry matrix. */
data class IPadWindowEntry(
    val id: String,
    val device: IPadModel,
    val orientation: IPadOrientation,
    val configuration: IPadWindowConfiguration,
    val widthPt: Int,
    val heightPt: Int,
    val topChrome: IPadWindowChrome,
    /** The window's bottom edge is the screen's, above the gesture bar. */
    val reachesHomeIndicator: Boolean,
    /** A free-form window: its size is the player's, not the system's. */
    val isStageManager: Boolean,
    val source: IPadHudValueSource,
)

/** The five HUD groups of the game screen, in the order they are listed and drawn. */
enum class HudPanelId(val rawValue: String) {
    /** Money, clock and speed: always shown. */
    TOP_STATUS_BAR("topStatusBar"),
    /** Build, buy train and cancel: always shown. */
    BOTTOM_TOOL_DOCK("bottomToolDock"),
    /** The selected train's details. */
    TRAIN_INSPECTOR_DRAWER("trainInspectorDrawer"),
    /** A station's or the whole line's timetable. */
    TIMETABLE_BOARD_SHEET("timetableBoardSheet"),
    /** The minimap and the 3D camera switch. */
    MINIMAP_AND_CAMERA_CONTROLS("minimapAndCameraControls"),
    ;

    /** The top status bar and the bottom dock: always shown. */
    val isPinnedGroup: Boolean get() = this == TOP_STATUS_BAR || this == BOTTOM_TOOL_DOCK
}

/** A HUD group and the order it folds away in (0 never; 1 first). */
data class HudPanelSpec(val panel: HudPanelId, val title: String, val isPinned: Boolean, val collapseLevel: Int)

/** A button of the bottom tool dock. Primary ones always stay in the row; the others may move into the overflow menu. */
data class HudDockButton(val id: String, val title: String, val isPrimary: Boolean)

/** One of the twelve window situations. */
data class IPadHudScenarioEntry(
    val id: String,
    val title: String,
    val window: String,
    /** The panels the player has open, oldest first; the last is the one just opened. */
    val openOrder: List<HudPanelId>,
)

/** How a standard case is computed. */
enum class IPadHudCaseMode(val rawValue: String) {
    /** The engine's guarded arrangement. */
    ARRANGE("arrange"),
    /** A naive layout put through the same validator, to show what the guard prevents. */
    NAIVE_AUDIT("naiveAudit"),
}

/** One of the sixteen standard cases, with its exact expected output. */
data class IPadHudStandardCase(
    val id: String,
    val scenario: String,
    val mode: IPadHudCaseMode,
    /** Open the scenario's panels in the reverse order. */
    val reverseOpenOrder: Boolean,
    val expected: String,
)

/** Decision 1528's registry. */
object IPadSplitSafeAreaHudRegistry {
    const val DECISION: Int = 1528

    val constants: List<IPadHudConstant> = listOf(
        IPadHudConstant(name = "minTouchTargetPt", value = 44, unit = "pt", source = IPadHudValueSource.EXACT_MATH),
        IPadHudConstant(name = "maxOverlapAreaPt2", value = 0, unit = "pt2", source = IPadHudValueSource.EXACT_MATH),
        IPadHudConstant(name = "permilleDenominator", value = 1000, unit = "permille", source = IPadHudValueSource.EXACT_MATH),
        IPadHudConstant(name = "statusBarInsetPt", value = 24, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "topHandleClearancePt", value = 32, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "bottomHomeInsetPt", value = 20, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "panelGapPt", value = 8, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "compactMaxWidthPt", value = 440, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "regularMinWidthPt", value = 504, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "minClearMapPermille", value = 520, unit = "permille", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "fullScreenDualTargetPermille", value = 650, unit = "permille", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "topBarHeightPt", value = 44, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "topBarMaxWidthPt", value = 600, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "dockHeightPt", value = 60, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "dockButtonPt", value = 52, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "inspectorWidthPt", value = 320, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "timetableWidthPt", value = 340, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "sidePanelMaxHeightPt", value = 600, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "sidePanelPeekHeightPt", value = 360, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "minimapSizePt", value = 160, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "compactSheetHeightPermille", value = 400, unit = "permille", source = IPadHudValueSource.GAME_DEFAULT),
        IPadHudConstant(name = "compactSheetPeekPt", value = 160, unit = "pt", source = IPadHudValueSource.GAME_DEFAULT),
    )

    val devices: List<IPadDeviceSpec> = listOf(
        IPadDeviceSpec(device = IPadModel.IPAD_MINI, name = "iPad mini 6/7", portraitWidthPt = 744, portraitHeightPt = 1133, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadDeviceSpec(device = IPadModel.IPAD_AIR11, name = "iPad Air 11", portraitWidthPt = 820, portraitHeightPt = 1180, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadDeviceSpec(device = IPadModel.IPAD_PRO13, name = "iPad Pro 13", portraitWidthPt = 1032, portraitHeightPt = 1376, source = IPadHudValueSource.PUBLIC_SPEC),
    )

    val windows: List<IPadWindowEntry> = listOf(
        IPadWindowEntry(id = "mini-full-l", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.FULL_SCREEN_LANDSCAPE, widthPt = 1133, heightPt = 744, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "mini-full-p", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.FULL_SCREEN_PORTRAIT, widthPt = 744, heightPt = 1133, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "mini-23-l", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_TWO_THIRDS, widthPt = 803, heightPt = 744, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "mini-12-l", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 561, heightPt = 744, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "mini-12-p", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 367, heightPt = 1133, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "mini-13-l", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER, widthPt = 320, heightPt = 744, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "mini-so-l", device = IPadModel.IPAD_MINI, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER, widthPt = 320, heightPt = 744, topChrome = IPadWindowChrome.WINDOW_HANDLE, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "air-full-l", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.FULL_SCREEN_LANDSCAPE, widthPt = 1180, heightPt = 820, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "air-full-p", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.FULL_SCREEN_PORTRAIT, widthPt = 820, heightPt = 1180, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "air-23-l", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_TWO_THIRDS, widthPt = 795, heightPt = 820, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "air-12-l", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 585, heightPt = 820, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "air-12-p", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 405, heightPt = 1180, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "air-13-l", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER, widthPt = 375, heightPt = 820, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "air-sm", device = IPadModel.IPAD_AIR11, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 480, heightPt = 640, topChrome = IPadWindowChrome.WINDOW_HANDLE, reachesHomeIndicator = false, isStageManager = true, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-full-l", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.FULL_SCREEN_LANDSCAPE, widthPt = 1376, heightPt = 1032, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "pro-full-p", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.FULL_SCREEN_PORTRAIT, widthPt = 1032, heightPt = 1376, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.PUBLIC_SPEC),
        IPadWindowEntry(id = "pro-23-l", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_TWO_THIRDS, widthPt = 991, heightPt = 1032, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-12-l", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 683, heightPt = 1032, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-12-p", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.SPLIT_ONE_HALF, widthPt = 511, heightPt = 1376, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-13-l", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER, widthPt = 375, heightPt = 1032, topChrome = IPadWindowChrome.STATUS_BAR, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-so-p", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.PORTRAIT, configuration = IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER, widthPt = 375, heightPt = 1376, topChrome = IPadWindowChrome.WINDOW_HANDLE, reachesHomeIndicator = true, isStageManager = false, source = IPadHudValueSource.GAME_DEFAULT),
        IPadWindowEntry(id = "pro-sm", device = IPadModel.IPAD_PRO13, orientation = IPadOrientation.LANDSCAPE, configuration = IPadWindowConfiguration.SPLIT_TWO_THIRDS, widthPt = 900, heightPt = 720, topChrome = IPadWindowChrome.WINDOW_HANDLE, reachesHomeIndicator = false, isStageManager = true, source = IPadHudValueSource.GAME_DEFAULT),
    )

    val panels: List<HudPanelSpec> = listOf(
        HudPanelSpec(panel = HudPanelId.TOP_STATUS_BAR, title = "資金／時鐘／速率", isPinned = true, collapseLevel = 0),
        HudPanelSpec(panel = HudPanelId.BOTTOM_TOOL_DOCK, title = "建造／買車／取消工具列", isPinned = true, collapseLevel = 0),
        HudPanelSpec(panel = HudPanelId.TRAIN_INSPECTOR_DRAWER, title = "列車詳細抽屜", isPinned = false, collapseLevel = 2),
        HudPanelSpec(panel = HudPanelId.TIMETABLE_BOARD_SHEET, title = "車站／全線時刻表", isPinned = false, collapseLevel = 2),
        HudPanelSpec(panel = HudPanelId.MINIMAP_AND_CAMERA_CONTROLS, title = "小地圖／3D 視角切換", isPinned = false, collapseLevel = 1),
    )

    val dockButtons: List<HudDockButton> = listOf(
        HudDockButton(id = "build", title = "建造", isPrimary = true),
        HudDockButton(id = "buyTrain", title = "買車", isPrimary = true),
        HudDockButton(id = "cancel", title = "取消", isPrimary = true),
        HudDockButton(id = "demolish", title = "拆除", isPrimary = false),
        HudDockButton(id = "signal", title = "號誌", isPrimary = false),
        HudDockButton(id = "depot", title = "機廠", isPrimary = false),
        HudDockButton(id = "layers", title = "圖層", isPrimary = false),
    )

    val scenarios: List<IPadHudScenarioEntry> = listOf(
        IPadHudScenarioEntry(id = "S01", title = "iPad Pro 13 橫屏全螢幕雙面板與小地圖並存", window = "pro-full-l", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S02", title = "iPad Air 11 橫屏 1/2 Split 雙面板", window = "air-12-l", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S03", title = "iPad Air 11 1/2 Split 轉直屏單面板互斥", window = "air-12-p", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S04", title = "iPad mini Slide Over 320 強制底部抽屜", window = "mini-so-l", openOrder = listOf(HudPanelId.MINIMAP_AND_CAMERA_CONTROLS, HudPanelId.TRAIN_INSPECTOR_DRAWER)),
        IPadHudScenarioEntry(id = "S05", title = "iPad Pro 13 Stage Manager 頂部把手避讓", window = "pro-sm", openOrder = listOf(HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S06", title = "iPad Air 11 全螢幕開時刻表收列車詳情", window = "air-full-l", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS, HudPanelId.TIMETABLE_BOARD_SHEET)),
        IPadHudScenarioEntry(id = "S07", title = "iPad mini 直屏全螢幕三面板降階", window = "mini-full-p", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S08", title = "iPad Pro 13 直屏 1/2 Split 511 剛過 regular", window = "pro-12-p", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET)),
        IPadHudScenarioEntry(id = "S09", title = "iPad mini 1/3 Split 320 時刻表讓位列車詳情", window = "mini-13-l", openOrder = listOf(HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.TRAIN_INSPECTOR_DRAWER)),
        IPadHudScenarioEntry(id = "S10", title = "iPad Pro 13 橫屏 2/3 Split 雙面板", window = "pro-23-l", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.TIMETABLE_BOARD_SHEET, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S11", title = "iPad Air 11 Stage Manager 480 過渡寬度", window = "air-sm", openOrder = listOf(HudPanelId.TRAIN_INSPECTOR_DRAWER, HudPanelId.MINIMAP_AND_CAMERA_CONTROLS)),
        IPadHudScenarioEntry(id = "S12", title = "iPad Pro 13 直屏 Slide Over 375 時刻表", window = "pro-so-p", openOrder = listOf(HudPanelId.TIMETABLE_BOARD_SHEET)),
    )

    val standardCases: List<IPadHudStandardCase> = listOf(
        IPadHudStandardCase(id = "C01", scenario = "S01", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=trainInspectorDrawer+timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=651 core=[328,76,700,700]"),
        IPadHudStandardCase(id = "C02", scenario = "S02", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:overlapL1,trainInspectorDrawer:overlapL2 drawer=peek dock=7/7 touch=44 map=618 core=[0,444,585,288]"),
        IPadHudStandardCase(id = "C03", scenario = "S03", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "compact shown=timetableBoardSheet collapsed=minimapAndCameraControls:compactAuto,trainInspectorDrawer:compactExclusive drawer=full dock=3/7+more touch=44 map=546 core=[0,76,405,554]"),
        IPadHudStandardCase(id = "C04", scenario = "S04", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "compact shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=652 core=[0,84,320,404]"),
        IPadHudStandardCase(id = "C05", scenario = "S05", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=timetableBoardSheet+minimapAndCameraControls collapsed=none drawer=full dock=7/7 touch=44 map=571 core=[0,84,552,400]"),
        IPadHudStandardCase(id = "C06", scenario = "S06", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=720 core=[0,76,832,656]"),
        IPadHudStandardCase(id = "C07", scenario = "S07", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1,trainInspectorDrawer:mapRatioL2 drawer=full dock=7/7 touch=44 map=683 core=[0,76,396,969]"),
        IPadHudStandardCase(id = "C08", scenario = "S08", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=timetableBoardSheet collapsed=trainInspectorDrawer:overlapL2 drawer=full dock=7/7 touch=44 map=630 core=[0,684,511,604]"),
        IPadHudStandardCase(id = "C09", scenario = "S09", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "compact shown=trainInspectorDrawer collapsed=timetableBoardSheet:compactExclusive drawer=peek dock=3/7+more touch=44 map=656 core=[0,76,320,412]"),
        IPadHudStandardCase(id = "C10", scenario = "S10", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "regular shown=trainInspectorDrawer+timetableBoardSheet collapsed=minimapAndCameraControls:mapRatioL1 drawer=full dock=7/7 touch=44 map=542 core=[328,76,315,868]"),
        IPadHudStandardCase(id = "C11", scenario = "S11", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "transitional shown=trainInspectorDrawer collapsed=minimapAndCameraControls:compactAuto drawer=peek dock=3/7+more touch=44 map=624 core=[0,84,480,320]"),
        IPadHudStandardCase(id = "C12", scenario = "S12", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = false, expected = "compact shown=timetableBoardSheet collapsed=none drawer=full dock=3/7+more touch=44 map=555 core=[0,84,375,667]"),
        IPadHudStandardCase(id = "C13", scenario = "S06", mode = IPadHudCaseMode.ARRANGE, reverseOpenOrder = true, expected = "regular shown=trainInspectorDrawer collapsed=minimapAndCameraControls:mapRatioL1,timetableBoardSheet:mapRatioL2 drawer=full dock=7/7 touch=44 map=733 core=[328,76,852,656]"),
        IPadHudStandardCase(id = "C14", scenario = "S04", mode = IPadHudCaseMode.NAIVE_AUDIT, reverseOpenOrder = false, expected = "FAIL outside=topStatusBar,bottomToolDock,trainInspectorDrawer overlap=trainInspectorDrawer/minimapAndCameraControls=24320 gap=none smallTouch=7 minTouch=34 map=55<520"),
        IPadHudStandardCase(id = "C15", scenario = "S05", mode = IPadHudCaseMode.NAIVE_AUDIT, reverseOpenOrder = false, expected = "FAIL outside=topStatusBar overlap=none gap=none smallTouch=0 minTouch=44 map=577>=520"),
        IPadHudStandardCase(id = "C16", scenario = "S02", mode = IPadHudCaseMode.NAIVE_AUDIT, reverseOpenOrder = false, expected = "FAIL outside=topStatusBar,bottomToolDock overlap=trainInspectorDrawer/timetableBoardSheet=54600;trainInspectorDrawer/minimapAndCameraControls=12160 gap=none smallTouch=0 minTouch=44 map=137<520"),
    )

    fun constant(name: String): Int = constants.firstOrNull { it.name == name }?.value ?: 0

    fun window(id: String): IPadWindowEntry? = windows.firstOrNull { it.id == id }

    fun device(model: IPadModel): IPadDeviceSpec? = devices.firstOrNull { it.device == model }

    fun scenario(id: String): IPadHudScenarioEntry? = scenarios.firstOrNull { it.id == id }
}
