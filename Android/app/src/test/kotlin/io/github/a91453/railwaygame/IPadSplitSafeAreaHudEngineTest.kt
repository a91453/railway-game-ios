package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.HudPanelId.BOTTOM_TOOL_DOCK
import io.github.a91453.railwaygame.HudPanelId.MINIMAP_AND_CAMERA_CONTROLS
import io.github.a91453.railwaygame.HudPanelId.TIMETABLE_BOARD_SHEET
import io.github.a91453.railwaygame.HudPanelId.TOP_STATUS_BAR
import io.github.a91453.railwaygame.HudPanelId.TRAIN_INSPECTOR_DRAWER
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.IPadHudLayoutEngine as Engine
import io.github.a91453.railwaygame.IPadSplitSafeAreaHudRegistry as Registry

/**
 * Decision 2107: the Android copy of iOS's decision 1528. First iOS's own cases
 * (`Tests/GamePresentationTests/IPadSplitSafeAreaHudTests.swift`), then Android's:
 * the Swift files read as text and held to the Kotlin tables, and a checksum of
 * what the independent audit tool answers to 10,000 random windows.
 */
class IPadSplitSafeAreaHudEngineTest {
    private val expandable = listOf(TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)

    /** Every order of every subset of the three panels a player can open, shortest first. */
    private val allOpenOrders: List<List<HudPanelId>> =
        (1..3).runningFold(listOf(emptyList<HudPanelId>())) { orders, _ -> orders.flatMap { order -> (expandable - order.toSet()).map { order + it } } }.flatten()

    private fun window(id: String): IPadWindowEntry = requireNotNull(Registry.window(id)) { id }

    private fun arrange(windowId: String, vararg order: HudPanelId) = Engine.arrange(window(windowId), order.toList())

    private fun rect(arrangement: HudArrangement, panel: HudPanelId): HudIntRect? = arrangement.panels.firstOrNull { it.panel == panel }?.rect

    private fun ids(prefix: String, count: Int) = (1..count).map { prefix + it.toString().padStart(2, '0') }

    // iOS: registry

    @Test
    fun constantsKeepTheirContract() {
        assertEquals(1528, Registry.DECISION)
        assertEquals("ipad-split-safe-area-hud-v1", Engine.FORMULA_VERSION)
        assertEquals(Registry.constants.size, Registry.constants.map { it.name }.toSet().size)
        assertEquals(44, Registry.constant("minTouchTargetPt"))
        assertEquals(0, Registry.constant("maxOverlapAreaPt2"))
        assertEquals(1000, Registry.constant("permilleDenominator"))
        assertTrue(Registry.constant("topHandleClearancePt") >= 24)
        assertEquals(20, Registry.constant("bottomHomeInsetPt"))
        assertTrue(Registry.constant("panelGapPt") >= 8)
        assertEquals(440, Registry.constant("compactMaxWidthPt"))
        assertEquals(504, Registry.constant("regularMinWidthPt"))
        assertEquals(520, Registry.constant("minClearMapPermille"))
        assertEquals(650, Registry.constant("fullScreenDualTargetPermille"))
        assertEquals(0, Registry.constant("no such constant"))
        assertEquals(
            listOf("minTouchTargetPt", "maxOverlapAreaPt2", "permilleDenominator"),
            Registry.constants.filter { it.source == IPadHudValueSource.EXACT_MATH }.map { it.name },
        )
        for (name in listOf("statusBarInsetPt", "topHandleClearancePt", "bottomHomeInsetPt", "minClearMapPermille")) {
            assertEquals(name, IPadHudValueSource.GAME_DEFAULT, Registry.constants.first { it.name == name }.source)
        }
    }

    @Test
    fun windowMatrixCoversSixScreensAndFiveConfigurations() {
        assertEquals(
            mapOf(IPadModel.IPAD_MINI to (744 to 1133), IPadModel.IPAD_AIR11 to (820 to 1180), IPadModel.IPAD_PRO13 to (1032 to 1376)),
            Registry.devices.associate { it.device to (it.portraitWidthPt to it.portraitHeightPt) },
        )
        assertTrue(Registry.devices.all { it.source == IPadHudValueSource.PUBLIC_SPEC })
        assertEquals(Registry.windows.size, Registry.windows.map { it.id }.toSet().size)
        assertEquals(IPadWindowConfiguration.entries.toSet(), Registry.windows.map { it.configuration }.toSet())
        val fullScreens = Registry.windows.filter {
            it.configuration == IPadWindowConfiguration.FULL_SCREEN_LANDSCAPE || it.configuration == IPadWindowConfiguration.FULL_SCREEN_PORTRAIT
        }
        assertEquals(6, fullScreens.size)
        for (entry in fullScreens) {
            val device = Registry.device(entry.device)!!
            val sides = listOf(device.portraitWidthPt, device.portraitHeightPt).sorted()
            val expected = if (entry.orientation == IPadOrientation.LANDSCAPE) sides.reversed() else sides
            assertEquals(entry.id, expected, listOf(entry.widthPt, entry.heightPt))
        }
        for (entry in Registry.windows.filter { it.configuration == IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER }) {
            assertTrue(entry.id, entry.widthPt in 320..375)
        }
        assertTrue(Registry.windows.any { it.widthPt == 320 && it.topChrome == IPadWindowChrome.WINDOW_HANDLE })
        assertTrue(Registry.windows.any { it.isStageManager })
    }

    @Test
    fun panelsAndDock() {
        assertEquals(HudPanelId.entries, Registry.panels.map { it.panel })
        assertEquals(listOf(TOP_STATUS_BAR, BOTTOM_TOOL_DOCK), Registry.panels.filter { it.isPinned }.map { it.panel })
        assertEquals(Registry.panels.filter { it.isPinned }.map { it.panel }, HudPanelId.entries.filter { it.isPinnedGroup })
        assertEquals(1, Registry.panels.first { it.panel == MINIMAP_AND_CAMERA_CONTROLS }.collapseLevel)
        assertEquals(listOf("build", "buyTrain", "cancel"), Registry.dockButtons.filter { it.isPrimary }.map { it.id })
        assertEquals(ids("S", 12), Registry.scenarios.map { it.id })
        assertEquals(ids("C", 16), Registry.standardCases.map { it.id })
    }

    // iOS: geometry

    @Test
    fun intRectGeometryIsExact() {
        val a = HudIntRect(0, 0, 100, 50)
        val b = HudIntRect(60, 20, 100, 100)
        val wide = HudIntRect(0, 0, 1000, 1000)
        assertEquals(HudIntRect(60, 20, 40, 30), a.intersection(b))
        assertEquals(1200L, a.intersectionArea(b))
        assertEquals(5000L + 10_000 - 1200, HudIntRect.unionArea(of = listOf(a, b), clippedTo = wide))
        assertEquals(5000L, HudIntRect.unionArea(of = listOf(a, a), clippedTo = wide))
        assertEquals(1200L, HudIntRect.unionArea(of = listOf(b), clippedTo = a))
        val touching = HudIntRect(100, 0, 10, 10)
        assertNull(a.intersection(touching))
        assertEquals(0, a.gap(to = touching))
        assertEquals(20, a.gap(to = HudIntRect(108, 70, 10, 10)))
        assertEquals(HudIntRect(0, 0, 160, 120), a.boundingUnion(b))
        assertTrue(b.boundingUnion(a).contains(a))
        assertEquals("[60,20,100,100]", "$b")
        assertEquals(b, HudIntRect.fromCoded(listOf(60, 20, 100, 100)))
        assertThrows(IllegalArgumentException::class.java) { HudIntRect.fromCoded(listOf(0, 0, -1, 4)) }
        assertThrows(IllegalArgumentException::class.java) { HudIntRect.fromCoded(listOf(0, 0, 1)) }
        // Not among iOS's assertions.
        assertThrows(IllegalArgumentException::class.java) { HudIntRect.fromCoded(listOf(0, 0, 1, -4)) }
        assertThrows(IllegalArgumentException::class.java) { HudIntRect.fromCoded(listOf(0, 0, 1, 4, 5)) }
        assertEquals(0L, HudIntRect.unionArea(of = emptyList(), clippedTo = wide))
        assertEquals(0L, HudIntRect.unionArea(of = listOf(touching), clippedTo = a))
        assertEquals("both sides negative is no area", 0L, HudIntRect(0, 0, -5, -5).area)
        for (inside in listOf(a, HudIntRect(1, 1, 98, 48))) assertTrue(a.contains(inside))
        for (outside in listOf(HudIntRect(-1, 0, 9, 9), HudIntRect(0, -1, 9, 9), HudIntRect(92, 0, 9, 9), HudIntRect(0, 42, 9, 9))) {
            assertFalse(a.contains(outside))
        }
    }

    @Test
    fun sizeClassBoundaries() {
        for ((width, expected) in listOf(
            320 to IPadSizeClass.COMPACT, 440 to IPadSizeClass.COMPACT, 441 to IPadSizeClass.TRANSITIONAL,
            503 to IPadSizeClass.TRANSITIONAL, 504 to IPadSizeClass.REGULAR,
        )) {
            assertEquals("$width", expected, Engine.sizeClass(width))
        }
        for (entry in Registry.windows) {
            val expected = when (entry.configuration) {
                IPadWindowConfiguration.SPLIT_ONE_THIRD_OR_SLIDE_OVER -> IPadSizeClass.COMPACT
                IPadWindowConfiguration.SPLIT_ONE_HALF -> continue
                else -> IPadSizeClass.REGULAR
            }
            assertEquals(entry.id, expected, Engine.sizeClass(entry.widthPt))
        }
        assertEquals(IPadSizeClass.REGULAR, Engine.sizeClass(window("air-12-l").widthPt))
        assertEquals(IPadSizeClass.COMPACT, Engine.sizeClass(window("air-12-p").widthPt))
        assertEquals(IPadSizeClass.REGULAR, Engine.sizeClass(window("pro-12-p").widthPt))
        assertEquals(IPadSizeClass.TRANSITIONAL, Engine.sizeClass(window("air-sm").widthPt))
    }

    @Test
    fun safeAreaInsets() {
        assertEquals(HudIntRect(0, 24, 1376, 988), Engine.safeArea(window("pro-full-l")))
        assertEquals(HudIntRect(0, 32, 320, 692), Engine.safeArea(window("mini-so-l")))
        assertEquals(HudIntRect(0, 32, 900, 688), Engine.safeArea(window("pro-sm")))
        for (entry in Registry.windows) {
            val safe = Engine.safeArea(entry)
            assertTrue(entry.id, safe.y >= 24)
            assertEquals(entry.id, if (entry.reachesHomeIndicator) 20 else 0, entry.heightPt - safe.maxY)
        }
    }

    // iOS: the contract on every window

    @Test
    fun everyWindowAndOpenOrderGivesACleanLayout() {
        assertEquals(16, allOpenOrders.toSet().size)
        val gap = Registry.constant("panelGapPt")
        for (entry in Registry.windows) {
            for (order in allOpenOrders) {
                val result = Engine.arrange(entry, order)
                val label = "${entry.id} $order"
                assertTrue(label, Engine.isClean(result.validation))
                for ((index, first) in result.panels.withIndex()) {
                    assertTrue(label, result.safeArea.contains(first.rect))
                    for (second in result.panels.drop(index + 1)) {
                        assertEquals(label, 0L, first.rect.intersectionArea(second.rect))
                        assertTrue(label, first.rect.gap(to = second.rect) >= gap)
                    }
                }
                for (target in result.touchTargets) assertTrue("$label ${target.id}", target.rect.w >= 44 && target.rect.h >= 44)
                assertTrue(label, result.validation.clearMapRatioPermille >= 520)
                assertTrue("$label: the dock row wraps", rect(result, BOTTOM_TOOL_DOCK)!!.w <= result.safeArea.w - 2 * gap)
                assertNotNull(label, rect(result, TOP_STATUS_BAR))
                if (result.sizeClass != IPadSizeClass.REGULAR) {
                    assertFalse(label, MINIMAP_AND_CAMERA_CONTROLS in result.shown)
                    assertTrue(label, result.shown.size <= 1)
                    assertTrue(label, result.dock.showsOverflow)
                }
                val lastDrawer = order.lastOrNull { it != MINIMAP_AND_CAMERA_CONTROLS }
                assertTrue("$label: the panel just opened was dropped", lastDrawer == null || lastDrawer in result.shown)
            }
        }
    }

    // iOS: situations

    @Test
    fun proLandscapeKeepsBothPanelsAndSixtyFivePercentMap() {
        val result = arrange("pro-full-l", TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)
        assertEquals(IPadSizeClass.REGULAR, result.sizeClass)
        assertEquals(3, result.shown.size)
        assertTrue(result.collapsed.isEmpty())
        assertTrue(result.validation.clearMapRatioPermille >= Registry.constant("fullScreenDualTargetPermille"))
        assertEquals(8, rect(result, TRAIN_INSPECTOR_DRAWER)!!.x)
        assertEquals(1376 - 8, rect(result, TIMETABLE_BOARD_SHEET)!!.maxX)
    }

    @Test
    fun airHalfSplitRotationSwitchesToOneBottomSheet() {
        val landscape = arrange("air-12-l", TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)
        val portrait = arrange("air-12-p", TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)
        assertEquals(IPadSizeClass.REGULAR, landscape.sizeClass)
        assertEquals(IPadSizeClass.COMPACT, portrait.sizeClass)
        assertEquals(listOf(TIMETABLE_BOARD_SHEET), portrait.shown)
        assertEquals(
            listOf(HudCollapse(MINIMAP_AND_CAMERA_CONTROLS, "compactAuto"), HudCollapse(TRAIN_INSPECTOR_DRAWER, "compactExclusive")),
            portrait.collapsed,
        )
        val sheet = rect(portrait, TIMETABLE_BOARD_SHEET)!!
        assertEquals(405 - 16, sheet.w)
        assertEquals(8, rect(portrait, BOTTOM_TOOL_DOCK)!!.y - sheet.maxY)
    }

    @Test
    fun miniSlideOverForcesBottomSheetAndOverflowMenu() {
        val order = listOf(MINIMAP_AND_CAMERA_CONTROLS, TRAIN_INSPECTOR_DRAWER)
        val result = Engine.arrange(window("mini-so-l"), order)
        assertEquals(IPadSizeClass.COMPACT, result.sizeClass)
        assertEquals(HudDrawerState.PEEK, result.drawer)
        assertEquals(HudDockPlan(visibleActions = 3, showsOverflow = true, buttonPt = 52), result.dock)
        assertEquals(44, result.validation.minTouchSidePt)
        val naive = Engine.naiveValidation(window("mini-so-l"), order)
        assertEquals(34, naive.minTouchSidePt)
        assertEquals(7, naive.smallTouchCount)
        assertTrue(naive.clearMapRatioPermille < 520)
    }

    @Test
    fun stageManagerHandleIsAvoided() {
        val result = arrange("pro-sm", TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)
        assertTrue(rect(result, TOP_STATUS_BAR)!!.y >= Registry.constant("topHandleClearancePt"))
        assertTrue(result.panels.all { it.rect.y >= 32 })
        val naive = Engine.naiveValidation(window("pro-sm"), listOf(TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS))
        assertEquals(listOf(TOP_STATUS_BAR), naive.outside)
    }

    @Test
    fun openingTimetableFoldsTheInspectorToKeepTheMapFloor() {
        val opened = arrange("air-full-l", TRAIN_INSPECTOR_DRAWER, MINIMAP_AND_CAMERA_CONTROLS, TIMETABLE_BOARD_SHEET)
        assertEquals(listOf(TIMETABLE_BOARD_SHEET), opened.shown)
        assertEquals(listOf("mapRatioL1", "mapRatioL2"), opened.collapsed.map { it.reason })
        val reversed = arrange("air-full-l", TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS, TRAIN_INSPECTOR_DRAWER)
        assertEquals(listOf(TRAIN_INSPECTOR_DRAWER), reversed.shown)
        val naive = Engine.naiveValidation(window("air-full-l"), listOf(TRAIN_INSPECTOR_DRAWER, MINIMAP_AND_CAMERA_CONTROLS, TIMETABLE_BOARD_SHEET))
        assertEquals(498, naive.clearMapRatioPermille)
    }

    /** iOS's `testLayoutIsDeterministicAndCodable` without the coding: Android stores none of these values. */
    @Test
    fun layoutIsDeterministic() {
        val order = arrayOf(TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET, MINIMAP_AND_CAMERA_CONTROLS)
        assertEquals(arrange("pro-23-l", *order), arrange("pro-23-l", *order))
    }

    // iOS: standard cases

    @Test
    fun standardCasesMatchRegistryAndPython() {
        val results = IPadHudStandardCaseRunner.run()
        assertEquals(16, results.size)
        for (result in results) assertEquals(result.id, result.expected, result.actual)
        assertTrue(IPadHudStandardCaseRunner.allMatch)
        // The outputs iOS's own test holds, which are the audit's.
        val held = Regex("\"(C\\d\\d)\": \"([^\"]+)\"").findAll(swift("Tests/GamePresentationTests/IPadSplitSafeAreaHudTests.swift"))
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(held, results.associate { it.id to it.actual })
        val decision = StringsAndWiringTestSources.repositoryFile("docs/decisions/1528.md").readText()
        for (result in results) assertTrue("decision 1528 does not quote ${result.id}", result.actual in decision)
    }

    // Android: paths no iOS case reaches

    @Test
    fun aCaseThatNamesNothingSaysSo() {
        val case = Registry.standardCases[0]
        assertEquals("unknownScenario(S99)", IPadHudStandardCaseRunner.output(case.copy(scenario = "S99")))
        assertNull(Registry.window("no such window"))
    }

    /** Between the compact row and the full one the dock keeps as many buttons as fit beside "more". */
    @Test
    fun theDockKeepsWhatFits() {
        fun plan(width: Int) = Engine.dockPlan(HudIntRect(0, 0, width, 700), compactRules = false)
        for ((width, visible) in listOf(320 to 3, 323 to 3, 324 to 4, 383 to 4, 384 to 5, 443 to 5)) {
            assertEquals("$width", HudDockPlan(visible, showsOverflow = true, buttonPt = 52), plan(width))
        }
        assertEquals(HudDockPlan(7, showsOverflow = false, buttonPt = 52), plan(444))
    }

    /** A window too small for even the two pinned groups: everything folds, and the engine says it is not clean. */
    @Test
    fun aWindowTooSmallFoldsEverythingAndSaysSo() {
        val tiny = window("mini-so-l").copy(id = "tiny", widthPt = 240, heightPt = 200)
        val result = Engine.arrange(tiny, listOf(MINIMAP_AND_CAMERA_CONTROLS, TIMETABLE_BOARD_SHEET, TRAIN_INSPECTOR_DRAWER))
        assertEquals(emptyList<HudPanelId>(), result.shown)
        assertEquals(HudDrawerState.NONE, result.drawer)
        assertEquals(listOf("compactAuto", "compactExclusive", "overlapL3"), result.collapsed.map { it.reason })
        // Safe area 240 × 148. The bar covers 224 × 44; the dock is 248 × 60 at x -4, so 240 × 60 of it counts: 11264 of 35520 are left.
        assertEquals(HudIntRect(-4, 112, 248, 60), rect(result, BOTTOM_TOOL_DOCK))
        assertEquals("INVALID outside=bottomToolDock overlap=none gap=none smallTouch=0 minTouch=44 map=317<520", Engine.describe(result))
    }

    /** Pinned groups in the open order are ignored, and a panel opened twice folds away as one. */
    @Test
    fun theOpenOrderMayRepeatPanelsAndNamePinnedOnes() {
        val order = listOf(TOP_STATUS_BAR, TRAIN_INSPECTOR_DRAWER, BOTTOM_TOOL_DOCK, TIMETABLE_BOARD_SHEET)
        assertEquals(arrange("pro-12-p", TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET), Engine.arrange(window("pro-12-p"), order))
        assertEquals(
            Engine.naiveValidation(window("pro-12-p"), order.filter { !it.isPinnedGroup }), Engine.naiveValidation(window("pro-12-p"), order),
        )
        val twice = arrange("pro-12-p", TRAIN_INSPECTOR_DRAWER, TRAIN_INSPECTOR_DRAWER, TIMETABLE_BOARD_SHEET)
        assertEquals(listOf(TIMETABLE_BOARD_SHEET), twice.shown)
        assertEquals(listOf(HudCollapse(TRAIN_INSPECTOR_DRAWER, "overlapL2")), twice.collapsed)
    }

    /** Areas are 64 bits wide, as Swift's `Int` is: in 32 bits a 1,600 × 1,600 window's per mille would wrap. */
    @Test
    fun aVeryLargeWindowDoesNotOverflow() {
        val huge = window("pro-sm").copy(id = "huge", widthPt = 60_000, heightPt = 60_032)
        val result = Engine.arrange(huge, listOf(TIMETABLE_BOARD_SHEET))
        assertEquals(3_600_000_000L, result.safeArea.area)
        assertEquals(999, result.validation.clearMapRatioPermille)
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. No file read here has `//` in a string. */
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val spec = swift("Sources/GamePresentation/IPadSplitSafeAreaHudSpec.swift")
    private val engine = swift("Sources/GamePresentation/IPadSplitSafeAreaHudEngine.swift")

    /** `ipadMini` is `IPAD_MINI`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** What stands between a type's `{` and its closing brace at the line's start. */
    private fun body(name: String): String =
        Regex("""^(?:enum|struct) $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
            .findAll(spec + "\n" + engine).single().groupValues[1]

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""").findAll(swift("Tests/GamePresentationTests/IPadSplitSafeAreaHudTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertEquals(14, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        // layoutIsDeterministic stands in for it.
        assertEquals(setOf("layoutIsDeterministicAndCodable"), swiftTests - here)
    }

    /** Every row of the seven tables, written out as Swift and compared with the file. */
    @Test
    fun everySwiftRowIsTheSame() {
        fun panels(of: List<HudPanelId>) = of.joinToString { ".${it.rawValue}" }
        val tables = mapOf(
            "constants" to Registry.constants.map {
                "IPadHudConstant(name: \"${it.name}\", value: ${it.value}, unit: \"${it.unit}\", source: .${it.source.rawValue}),"
            },
            "devices" to Registry.devices.map {
                "IPadDeviceSpec(device: .${it.device.rawValue}, name: \"${it.name}\", portraitWidthPt: ${it.portraitWidthPt}, " +
                    "portraitHeightPt: ${it.portraitHeightPt}, source: .${it.source.rawValue}),"
            },
            "windows" to Registry.windows.map {
                "IPadWindowEntry(id: \"${it.id}\", device: .${it.device.rawValue}, orientation: .${it.orientation.rawValue}, " +
                    "configuration: .${it.configuration.rawValue}, widthPt: ${it.widthPt}, heightPt: ${it.heightPt}, topChrome: .${it.topChrome.rawValue}, " +
                    "reachesHomeIndicator: ${it.reachesHomeIndicator}, isStageManager: ${it.isStageManager}, source: .${it.source.rawValue}),"
            },
            "panels" to Registry.panels.map {
                "HudPanelSpec(panel: .${it.panel.rawValue}, title: \"${it.title}\", isPinned: ${it.isPinned}, collapseLevel: ${it.collapseLevel}),"
            },
            "dockButtons" to Registry.dockButtons.map { "HudDockButton(id: \"${it.id}\", title: \"${it.title}\", isPrimary: ${it.isPrimary})," },
            "scenarios" to Registry.scenarios.map {
                "IPadHudScenarioEntry(id: \"${it.id}\", title: \"${it.title}\", window: \"${it.window}\", openOrder: [${panels(it.openOrder)}]),"
            },
            "standardCases" to Registry.standardCases.map {
                "IPadHudStandardCase(id: \"${it.id}\", scenario: \"${it.scenario}\", mode: .${it.mode.rawValue}, " +
                    "reverseOpenOrder: ${it.reverseOpenOrder}, expected: \"${it.expected}\"),"
            },
        )
        val declared = Regex("""static let (\w+): \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).findAll(body("IPadSplitSafeAreaHudRegistry"))
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(declared.keys, tables.keys)
        for ((name, rows) in tables) assertEquals(name, declared[name], rows.joinToString("\n") { "        $it" })
        assertTrue("static let decision = ${Registry.DECISION}\n" in spec)
        assertEquals("a constant or table this test does not know", tables.size + 1, Regex("""\bstatic (let|var)\b""").findAll(spec).count())
        assertTrue("static let formulaVersion = \"${Engine.FORMULA_VERSION}\"\n" in engine)
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = mapOf(
            "IPadHudValueSource" to IPadHudValueSource.entries.map { it.name to it.rawValue },
            "IPadModel" to IPadModel.entries.map { it.name to it.rawValue },
            "IPadOrientation" to IPadOrientation.entries.map { it.name to it.rawValue },
            "IPadWindowConfiguration" to IPadWindowConfiguration.entries.map { it.name to it.rawValue },
            "IPadWindowChrome" to IPadWindowChrome.entries.map { it.name to it.rawValue },
            "IPadSizeClass" to IPadSizeClass.entries.map { it.name to it.rawValue },
            "HudPanelId" to HudPanelId.entries.map { it.name to it.rawValue },
            "IPadHudCaseMode" to IPadHudCaseMode.entries.map { it.name to it.rawValue },
            "HudDrawerState" to HudDrawerState.entries.map { it.name to it.rawValue },
        )
        assertEquals(Regex("""(?m)^enum (\w+): String""").findAll(spec + "\n" + engine).map { it.groupValues[1] }.toList(), kotlin.keys.toList())
        for ((name, cases) in kotlin) {
            val swift = Regex("""(?m)^ {4}case (\w+) *$""").findAll(body(name)).map { it.groupValues[1] }.toList()
            assertEquals(name, swift, cases.map { it.second })
            for ((kotlinCase, rawValue) in cases) assertEquals(kotlinName(rawValue), kotlinCase)
        }
    }

    /** The stored fields of every type, in Swift's order; only `IntRect` has another name here. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val types = listOf(
            IPadHudConstant::class, HudIntRect::class, IPadDeviceSpec::class, IPadWindowEntry::class, HudPanelSpec::class, HudDockButton::class,
            IPadHudScenarioEntry::class, IPadHudStandardCase::class, HudPanelRect::class, HudTouchTarget::class, HudCollapse::class, HudDockPlan::class,
            HudLayoutValidation::class, HudArrangement::class, IPadHudCaseResult::class,
        ).map { it.java }
        val declared = Regex("""(?m)^struct (\w+)""").findAll(spec + "\n" + engine).map { it.groupValues[1] }.toList()
        assertEquals(declared, types.map { if (it == HudIntRect::class.java) "IntRect" else it.simpleName })
        for ((name, type) in declared.zip(types)) {
            val stored = Regex("""(?m)^ {4}let (\w+): [^{\n]+$""").findAll(body(name)).map { it.groupValues[1] }.toList()
            assertEquals(name, stored, type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name })
        }
    }

    private fun fnv1a64(text: String): String = IapEntitlementEngine.fnv1a64(text).toString(16)

    /**
     * What no table shows: the formulas. Without comments and white space the two
     * files have these FNV-1a: when they do not, iOS has changed. Carry the change
     * over, work out [auditAnswers] again (decision 2107 §4) and only then write the
     * new numbers here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals("IPadSplitSafeAreaHudSpec.swift changed: port it, then update this lock", "9cb1f48722e71b3b", lock(spec))
        assertEquals("IPadSplitSafeAreaHudEngine.swift changed: port it, then update this lock", "4ce044653567b1b2", lock(engine))
    }

    // Android: the answers of the independent audit

    /** What `tools/ui-checks/ipad_split_safe_area_hud_audit.py` answers to the windows [theAuditToolGivesTheSameAnswers] draws. */
    private val auditAnswers = "15dcbafb08145f3f"

    @Test
    fun theAuditToolGivesTheSameAnswers() {
        // The generator of the program in decision 2107 §4; the draws come in its order.
        var state = 2107uL
        fun below(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }
        val widths = listOf(320, 375, 440, 504, 561, 700, 1_000, 1_376)
        val reasons = mutableSetOf<String>()
        val drawers = mutableSetOf<HudDrawerState>()
        val lines = StringBuilder()
        repeat(10_000) {
            val width = if (below(2) == 0) widths[below(widths.size)] + below(3) - 1 else 250 + below(1_800)
            val height = 260 + below(1_400)
            val chrome = IPadWindowChrome.entries[below(2)]
            val home = below(2) == 0
            val order = allOpenOrders[below(allOpenOrders.size)]
            val window = Registry.windows[0].copy(id = "random", widthPt = width, heightPt = height, topChrome = chrome, reachesHomeIndicator = home)
            val result = Engine.arrange(window, order)
            result.collapsed.mapTo(reasons) { it.reason }
            drawers += result.drawer
            val rects = result.panels.map { it.rect } + result.touchTargets.map { it.rect }
            lines.append("${Engine.describe(result)} ${rects.joinToString(" ")} ${Engine.naiveDescription(window, order)}\n")
        }
        assertEquals(HudDrawerState.entries.toSet(), drawers)
        val levels = listOf("overlap", "mapRatio").flatMap { trigger -> (1..3).map { "${trigger}L$it" } }
        assertEquals("every way to fold but those no window reaches", (levels + "compactAuto" + "compactExclusive").toSet(), reasons)
        assertEquals(auditAnswers, fnv1a64(lines.toString()))
    }
}
