package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldEngine.LineColor
import io.github.a91453.railwaygame.GameWorldEngine.LineID
import io.github.a91453.railwaygame.GameWorldEngine.ServiceLine
import io.github.a91453.railwaygame.LineColoursEngine.LineColourVision
import io.github.a91453.railwaygame.LineColoursEngine.LinePalette
import io.github.a91453.railwaygame.LineColoursEngine.SafeLineColours
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2470: Android 1:1 parity suite for [LineColoursEngine]
 * (`Sources/GamePresentation/LineColours.swift`, iOS decision 2452).
 *
 * Covers:
 * - Raw & bare SHA-256 locks against `Sources/GamePresentation/LineColours.swift`
 *   (and constant/palette parity with `LineBadge.swift`, `ServiceLine.swift`, `LineConfirmation.swift`)
 * - Pure Kotlin domain isolation (zero `android.*` / `androidx.*` imports, single top-level object,
 *   deterministic `StrictMath` & ordered collections, zero `!!` / `.single()`)
 * - Empty maps, single-pass colour-blind-safe stability, deleting/recolouring lines without
 *   colour jumps, switching to an unrelated save (re-allocation), LRU eviction bound (`MOST = 16`),
 *   automatic colour collision avoidance, menu colours, confirmation card preview, and
 *   `LineColourVision` change notification.
 */
class LineColoursEngineTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/$path").readText()

    private fun sha256(text: String): String {
        val hex = "0123456789abcdef"
        val digest = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        val out = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    private fun ids(colours: List<Int>): Map<LineID, Int> {
        val out = LinkedHashMap<LineID, Int>(colours.size)
        for (index in colours.indices) out[LineID(index.toLong() + 1L)] = colours[index]
        return out
    }

    private fun serviceLine(id: Long, rgb: Int? = null): ServiceLine = ServiceLine(
        id = LineID(id),
        name = "L$id",
        stops = listOf(StationID(1L), StationID(2L)),
        color = rgb?.let { checkNotNull(LineColor.of(it)) },
    )

    private fun worldWithLines(count: Int, nextLineId: Long = count.toLong() + 1L): GameWorld = GameWorld(
        bounds = CatalogWorldBounds(16_384L, 6_144L),
        economy = GameEconomy(balance = Money(1_000_000L)),
        clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
        lines = MutableList(count) { index -> serviceLine(index.toLong() + 1L) },
        nextLineID = nextLineId,
    )

    // Same 10-line Kansai stress palette from Tests/GamePresentationTests/LineColoursTests.swift.
    private val kansai = listOf(
        0x0065AF, 0xE4002B, 0x0073BC, 0xC0392B, 0x3AA76D,
        0x0072BC, 0xF8981D, 0x008C60, 0x1E5FAF, 0xD8262C,
    )

    // region 1. Swift SHA-256 lock, constants & pure Kotlin isolation guards

    @Test
    fun swiftLineColoursSource_matchesRawAndBareSha256Locks() {
        val raw = swift("GamePresentation/LineColours.swift")
        assertEquals(
            "LineColours.swift raw SHA-256 drifted; update LineColoursEngine.kt before bumping lock",
            "1f6110423789718c155ffd77ccaf27b7e1e03d310899860cc8ab69fe744b161b",
            sha256(raw),
        )
        val bare = raw.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals(
            "LineColours.swift bare SHA-256 drifted; update LineColoursEngine.kt before bumping lock",
            "89a12d39d6301556b705f604fce4d7b67254899af0db9298ba5a06cbf0159e66",
            sha256(bare),
        )
    }

    @Test
    fun constantsAndPalettes_matchSwiftSourcesBitForBit() {
        fun hexList(source: String, anchor: String): List<Int> {
            val slice = source.substringAfter(anchor).substringBefore("]")
            return Regex("""0x([0-9A-Fa-f]{6})""").findAll(slice)
                .map { it.groupValues[1].toInt(16) }
                .toList()
        }

        val lineColoursSwift = swift("GamePresentation/LineColours.swift")
        val lineBadgeSwift = swift("GamePresentation/LineBadge.swift")
        val serviceLineSwift = swift("GameCore/Railway/ServiceLine.swift")

        assertEquals(hexList(lineBadgeSwift, "static let automaticColors = ["), LineColoursEngine.AUTOMATIC_COLORS)
        assertEquals(hexList(lineColoursSwift, "static let spareColors = ["), LineColoursEngine.SPARE_COLORS)
        assertEquals(hexList(lineBadgeSwift, "static let safeColors = ["), LineColoursEngine.SAFE_COLORS)
        assertEquals(hexList(serviceLineSwift, "static let presets: [LineColor] = ["), LineColoursEngine.PRESET_COLOR_RGBS)
        assertEquals(LineColoursEngine.PRESET_COLOR_RGBS, ServiceLineEngine.LineColor.PRESETS.map { it.rgb })
        assertEquals(LineBadge.AUTOMATIC_COLORS, LineColoursEngine.AUTOMATIC_COLORS)

        assertTrue("""static let most = ${SafeLineColours.MOST}""" in lineColoursSwift)
        assertTrue("""static let key = "${LinePalette.KEY}"""" in lineBadgeSwift)
        assertTrue("""static let lightTrackRGB = 0x${"%06X".format(LinePalette.LIGHT_TRACK_RGB)}""" in lineBadgeSwift)
        assertTrue("""static let lightLandRGB = 0x${"%06X".format(LineColoursEngine.LIGHT_LAND_RGB)}""" in lineBadgeSwift)
    }

    @Test
    fun engineIsPureKotlinSingleObject_withNoAndroidOrDriftingApi() {
        val raw = StringsAndWiringTestSources.source("LineColoursEngine.kt")
        assertFalse("must not import android.*", Regex("""^import\s+android\.""", RegexOption.MULTILINE).containsMatchIn(raw))
        assertFalse("must not import androidx.*", Regex("""^import\s+androidx\.""", RegexOption.MULTILINE).containsMatchIn(raw))

        val code = raw
            .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
            .replace(Regex("//.*"), "")
        val topLevel = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:\w+\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        assertEquals(listOf("LineColoursEngine"), topLevel.findAll(code).map { it.groupValues[1] }.toList())
        assertTrue("\ninternal object LineColoursEngine {" in code)

        val drifting = Regex(
            """\b(HashMap|HashSet|hashMapOf|hashSetOf|UUID|LocalDate|LocalDateTime|Instant|Random)\b|java\.time|java\.util\.Locale""",
        )
        assertNull("no drifting API", drifting.find(code)?.value)
        val inexact = Regex("""(?<!Strict)\bMath\.(sin|cos|tan|atan|atan2|asin|acos|exp|log|pow|cbrt|sqrt)\b|kotlin\.math\.(sin|cos|pow|sqrt)""")
        assertNull("use StrictMath only", inexact.find(code)?.value)
        assertFalse("no non-null assertion !!", "!!" in code)
        assertFalse("no .single()", ".single(" in code)
    }

    // endregion

    // region 2. Empty map & standard palette

    @Test
    fun emptyMap_returnsEmptyColours_andFirstAutomaticColorForNextLine() {
        val emptyWorld = worldWithLines(0)
        val colours = SafeLineColours()
        assertEquals(emptyMap<LineID, Int>(), colours.colours(emptyList()))
        assertEquals(emptyMap<LineID, Int>(), colours.colours(emptyMap()))
        assertEquals(emptyMap<LineID, Int>(), LinePalette.COLOUR_BLIND_SAFE.mapColours(emptyList(), colours))
        assertEquals(emptyMap<LineID, Int>(), LinePalette.STANDARD.mapColours(emptyList(), colours))
        assertEquals(emptyList<Int>(), LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(emptyList<Int>()))
        assertEquals(emptyMap<LineID, Int>(), LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(emptyList<ServiceLine>()))
        assertEquals(emptyMap<LineID, Int>(), LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(emptyMap()))

        assertEquals(LineColoursEngine.automaticColor(LineID(1L)), LineColoursEngine.nextAutomaticColor(emptyWorld))
        assertNull(LineColoursEngine.colorToOpenIn(null, emptyWorld))
        assertEquals(
            LineColor.of(LineColoursEngine.automaticColor(LineID(1L))),
            LineColoursEngine.automaticLineConfirmationColor(emptyWorld, LinePalette.STANDARD, colours),
        )
        assertEquals(
            LineColor.of(LinePalette.safeColor(LineColoursEngine.automaticColor(LineID(1L)))),
            LineColoursEngine.automaticLineConfirmationColor(emptyWorld, LinePalette.COLOUR_BLIND_SAFE, colours),
        )
    }

    @Test
    fun standardPalette_drawsEachLinesOwnColour() {
        val world = worldWithLines(7)
        val cache = SafeLineColours()
        assertEquals(emptyMap<LineID, Int>(), LinePalette.STANDARD.mapColours(world.lines, cache))
        assertEquals(emptyMap<LineID, Int>(), LinePalette.STANDARD.mapColours(ids(kansai), cache))
        for (line in world.lines) {
            assertEquals(
                LineColoursEngine.automaticColor(line.id),
                LinePalette.STANDARD.drawnColor(line.id, custom = null, among = world.lines, cache = cache),
            )
        }
        assertEquals(
            0x123456,
            LinePalette.STANDARD.drawnColor(LineID(3L), custom = LineColor.of(0x123456), cache = cache),
        )
        assertEquals(LinePalette.COLOUR_BLIND_SAFE, LinePalette.STANDARD.effective(differentiateWithoutColor = true))
        assertEquals(LinePalette.STANDARD, LinePalette.STANDARD.effective(differentiateWithoutColor = false))
    }

    // endregion

    // region 3. Single-pass safe colour stability & SafeLineColours memory

    @Test
    fun openingNewLines_neverChangesExistingLinesSafeColour() {
        for (count in 1 until kansai.size) {
            val before = LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(ids(kansai.take(count)))
            val after = LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(ids(kansai.take(count + 1)))
            for ((id, colour) in before) {
                assertEquals("line ${id.rawValue} with ${count + 1} lines", colour, after[id])
            }
        }
        // Matches iOS LineColoursTests.testALineOpenedChangesNoOtherLinesColour exact expectation:
        // two reds take vermillion then reddish purple; adding purple next does not steal reddish purple.
        val two = LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(listOf(0xE4002B, 0xC0392B))
        val three = LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(listOf(0xE4002B, 0xC0392B, 0x7A47D1))
        assertEquals(listOf(0xD55E00, 0xCC79A7), two)
        assertEquals("purple no longer takes the second red's colour", two, three.take(2))
        assertEquals(3, three.toSet().size)
    }

    @Test
    fun removingOrRecolouringALine_neverChangesOtherLinesSafeColour() {
        val colours = SafeLineColours()
        val all = ids(kansai.take(8))
        val first = colours.colours(all)
        assertEquals("a game just opened", LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(all), first)
        assertEquals(8, first.values.toSet().size)

        for (gone in all.keys.sorted()) {
            val fewer = LinkedHashMap(all).apply { remove(gone) }
            val after = colours.colours(fewer)
            for ((id, colour) in after) {
                assertEquals("line ${id.rawValue} without ${gone.rawValue}", first[id], colour)
            }
            val recoloured = LinkedHashMap(all).apply { put(gone, 0x7A47D1) }
            for ((id, colour) in colours.colours(recoloured)) {
                if (id != gone) {
                    assertEquals("line ${id.rawValue} with ${gone.rawValue} purple", first[id], colour)
                }
            }
            // Undone, all are back as they were.
            assertEquals(first, colours.colours(all))
        }

        // Opened in the place of one removed, it takes the safe colour left free.
        val replaced = LinkedHashMap(all).apply { remove(LineID(2L)) }
        assertEquals(7, colours.colours(replaced).size)
        replaced[LineID(9L)] = 0xE4002B
        val after = colours.colours(replaced)
        assertEquals(first[LineID(2L)], after[LineID(9L)])
        assertEquals(8, after.values.toSet().size)
    }

    @Test
    fun switchingToAnotherSave_startsFreshWithoutLeakingPreviousColours() {
        val colours = SafeLineColours()
        assertEquals(2, colours.colours(ids(listOf(0xE4002B, 0xC0392B))).size)
        // Different network (lines 1 & 2 changed simultaneously + line 3 added): not one change.
        val other = ids(listOf(0x0065AF, 0x0073BC, 0xC0392B))
        assertEquals(LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(other), colours.colours(other))

        // Unrelated disjoint IDs (another save): starts fresh too.
        val disjoint = mapOf(LineID(101L) to 0xE4002B, LineID(102L) to 0xC0392B)
        assertEquals(LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(disjoint), colours.colours(disjoint))

        // Mutating the caller's map after passing it in never corrupts cached snapshots.
        val mutable = LinkedHashMap(disjoint)
        val snap = colours.colours(mutable)
        mutable[LineID(101L)] = 0x0072B2
        assertEquals(snap[LineID(101L)], colours.colour(LineID(101L), 0xE4002B))
    }

    @Test
    fun aloneScreen_drawsLineAsLastDrawnOnMap_orNearestFallback() {
        val colours = SafeLineColours()
        val second = LineID(2L)
        assertEquals("nothing drawn yet: nearest", 0xD55E00, colours.colour(second, own = 0xC0392B))
        val drawn = colours.colours(ids(listOf(0xE4002B, 0xC0392B)))
        assertEquals(drawn[second], colours.colour(second, own = 0xC0392B))
        assertNotEquals(0xD55E00, drawn[second])

        // Palette.drawnColor agrees with mapColours both with and without `among`.
        val lines = listOf(serviceLine(1L, 0xE4002B), serviceLine(2L, 0xC0392B))
        val fromMap = LinePalette.COLOUR_BLIND_SAFE.drawnColor(second, LineColor.of(0xC0392B), among = lines, cache = colours)
        val alone = LinePalette.COLOUR_BLIND_SAFE.drawnColor(second, LineColor.of(0xC0392B), among = null, cache = colours)
        assertEquals(drawn[second], fromMap)
        assertEquals(fromMap, alone)

        // Different own colour or unknown ID falls back to nearest safe colour.
        assertEquals(0x0072B2, colours.colour(second, own = 0x0065AF))
        assertEquals(0x0072B2, colours.colour(LineID(77L), own = 0x0065AF))
    }

    @Test
    fun lruEviction_capsRememberedNetworksAtMost16() {
        val colours = SafeLineColours()
        // Network 0: line 2 is pushed off vermillion to reddish purple.
        val net0 = mapOf(LineID(1L) to 0xE4002B, LineID(2L) to 0xC0392B)
        val first = colours.colours(net0)
        assertEquals(0xCC79A7, first[LineID(2L)])

        // Push 16 unrelated networks so net0 is evicted past MOST = 16.
        for (i in 1..SafeLineColours.MOST) {
            val base = (i * 100).toLong()
            assertEquals(2, colours.colours(mapOf(LineID(base) to 0x0065AF, LineID(base + 1L) to 0x0073BC)).size)
        }
        // net0 is no longer remembered, so querying line 2 alone returns its nearest safe colour (vermillion).
        assertEquals(0xD55E00, colours.colour(LineID(2L), own = 0xC0392B))
    }

    @Test
    fun pastEightLines_overflowUsesFewestUsedNearestSafeColour() {
        val allTen = LinePalette.COLOUR_BLIND_SAFE.distinctSafeColors(kansai)
        assertEquals(10, allTen.size)
        assertEquals("first 8 use all 8 safe colours", 8, allTen.take(8).toSet().size)
        assertTrue("all 10 belong to SAFE_COLORS", allTen.all { it in LinePalette.SAFE_COLORS })
        val counts = allTen.groupingBy { it }.eachCount()
        assertEquals("at most 2 lines share any safe colour among 10 lines", 2, counts.values.max())
        assertEquals("every safe colour used at least once", 1, counts.values.min())
    }

    // endregion

    // region 4. Collision-free automatic colour selection & menu colours

    @Test
    fun nextAutomaticColor_usesIdsOwnWhileFree_thenSpares_thenCyclesBack() {
        for (count in 0 until 6) {
            val world = worldWithLines(count)
            assertEquals(
                LineColoursEngine.automaticColor(LineID(count.toLong() + 1L)),
                LineColoursEngine.nextAutomaticColor(world),
            )
            assertNull("nothing written on the line", LineColoursEngine.colorToOpenIn(null, world))
        }

        // With 6 lines using all 6 automatic colours, the next 7 lines each pick a unique spare colour.
        val world = worldWithLines(6)
        val seen = world.lines.mapTo(LinkedHashSet()) { LineColoursEngine.ownColor(it) }
        assertEquals(6, seen.size)
        for (spare in LineColoursEngine.SPARE_COLORS) {
            val next = LineColoursEngine.nextAutomaticColor(world)
            assertEquals(spare, next)
            assertTrue("unique colour ${next.toString(16)}", seen.add(next))
            val openedColor = LineColoursEngine.colorToOpenIn(null, world)
            assertEquals(LineColor.of(next), openedColor)
            val id = world.nextLineID
            world.lines += serviceLine(id, openedColor?.rgb ?: next)
            world.nextLineID = id + 1L
        }

        // All 13 (6 automatic + 7 spare) taken: falls back to the ID's own colour and writes nil.
        val fallback = LineColoursEngine.automaticColor(LineID(world.lineIDsHandedOut))
        assertEquals(fallback, LineColoursEngine.nextAutomaticColor(world))
        assertNull(LineColoursEngine.colorToOpenIn(null, world))
    }

    @Test
    fun removedLines_skipIdCollision_andPickFreedAutomaticColor() {
        // Lines 2..6 removed; only line 1 (green 0x219E5C) remains, nextLineID = 7 (also 7 % 6 == 1 -> green).
        val world = GameWorld(
            bounds = CatalogWorldBounds(16_384L, 6_144L),
            economy = GameEconomy(balance = Money(1_000_000L)),
            clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
            lines = mutableListOf(serviceLine(1L)),
            nextLineID = 7L,
        )
        assertEquals(LineColoursEngine.automaticColor(LineID(7L)), LineColoursEngine.ownColor(world.lines[0]))
        assertEquals(0x1273E0, LineColoursEngine.nextAutomaticColor(world))
        assertEquals(LineColor.of(0x1273E0), LineColoursEngine.colorToOpenIn(null, world))

        // Player's explicit pick is always kept verbatim.
        val picked = LineColoursEngine.PRESET_COLORS[4]
        assertEquals(picked, LineColoursEngine.colorToOpenIn(picked, world))
    }

    @Test
    fun spareColors_areAllPresetsWithDistinctBadgeLetters() {
        assertTrue(LineColoursEngine.SPARE_COLORS.all { rgb -> rgb in LineColoursEngine.PRESET_COLOR_RGBS })
        val letters = (LineColoursEngine.AUTOMATIC_COLORS + LineColoursEngine.SPARE_COLORS)
            .map(LineColoursEngine::automaticCode)
        assertEquals(letters.size, letters.toSet().size)
    }

    @Test
    fun menuColors_includesAllPresetsAndConfirmationSafeColors_andPrependsCustom() {
        val offered = LineColoursEngine.menuColors(current = null)
        assertEquals(offered.size, offered.toSet().size)
        assertEquals(LineColoursEngine.PRESET_COLORS, offered.take(LineColoursEngine.PRESET_COLORS.size))
        assertTrue(LineColoursEngine.CONFIRMATION_COLORS.all { it in offered })
        for (color in offered) {
            assertEquals(offered, LineColoursEngine.menuColors(current = color))
        }
        val real = checkNotNull(LineColor.of(0xE3002C))
        assertEquals(listOf(real) + offered, LineColoursEngine.menuColors(current = real))
    }

    // endregion

    // region 5. Safe colour families, CIEDE2000, contrast & LineColourVision

    @Test
    fun safeColorMapping_andAutomaticCodeParity_matchSwiftLineBadge() {
        assertEquals(8, LinePalette.SAFE_COLORS.size)
        val safeSet = LinePalette.SAFE_COLORS.toSet()
        for (rgb in LineColoursEngine.PRESET_COLOR_RGBS + LineColoursEngine.AUTOMATIC_COLORS + listOf(0x123456, 0xFAFAFA)) {
            assertTrue(rgb.toString(16), LinePalette.safeColor(rgb) in safeSet)
            assertEquals(rgb, LinePalette.STANDARD.color(rgb))
            assertEquals(DisplayTextEngine.automaticLineColorCode(rgb), LineColoursEngine.automaticCode(rgb))
        }
        assertEquals(6, LineColoursEngine.AUTOMATIC_COLORS.map(LinePalette::safeColor).toSet().size)
        assertEquals(safeSet, LineColoursEngine.PRESET_COLOR_RGBS.map(LinePalette::safeColor).toSet())
        assertEquals(0xE69F00, LinePalette.safeColor(0xDB5009)) // THSR orange -> safe orange, never brown/grey
        assertEquals(0x56B4E9, LinePalette.safeColor(0x42A5F5)) // light preset blue -> sky blue
        assertEquals(0x0072B2, LinePalette.safeColor(0x1273E0)) // deep automatic blue -> deep safe blue

        // CIEDE2000 symmetry, identity and track-contrast check
        assertEquals(0.0, LinePalette.ciede2000(0x1273E0, 0x1273E0), 1e-12)
        assertEquals(
            LinePalette.ciede2000(0xE4002B, 0x0065AF),
            LinePalette.ciede2000(0x0065AF, 0xE4002B),
            1e-12,
        )
        assertTrue(LinePalette.needsTrackContrastOutline(LinePalette.LIGHT_TRACK_RGB))
        assertFalse(LinePalette.needsTrackContrastOutline(0xE4002B))
        assertTrue(LineColoursEngine.wantsDarkMark(0xFFD54F))
        assertFalse(LineColoursEngine.wantsDarkMark(0x1273E0))
        assertTrue(LineColoursEngine.needsLightMapContrastCasing(0xF0E442))
        assertFalse(LineColoursEngine.needsLightMapContrastCasing(0x1273E0))
    }

    @Test
    fun lineColourVision_notifiesOnlyWhenValueChanges_andSupportsUnsubscribe() {
        val vision = LineColourVision()
        var told = 0
        val unsubscribe = vision.addObserver { told += 1 }
        assertFalse(vision.differentiatesWithoutColor)

        vision.differentiatesWithoutColor = false
        assertEquals("no change", 0, told)

        vision.differentiatesWithoutColor = true
        assertEquals(1, told)
        assertTrue(vision.differentiatesWithoutColor)

        vision.differentiatesWithoutColor = true
        assertEquals("still true", 1, told)

        unsubscribe()
        vision.differentiatesWithoutColor = false
        assertEquals("unsubscribed", 1, told)
        assertFalse(vision.differentiatesWithoutColor)
    }

    // endregion
}
