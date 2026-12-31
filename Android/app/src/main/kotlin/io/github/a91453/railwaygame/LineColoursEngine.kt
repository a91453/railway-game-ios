package io.github.a91453.railwaygame

import java.util.Collections
import kotlin.math.abs

/*
 * Decision 2470 (Android 1:1 port of iOS decision 2452 `Sources/GamePresentation/LineColours.swift`
 * together with the palette and colour-allocation primitives it builds on in
 * `Sources/GamePresentation/LineBadge.swift` and `Sources/GamePresentation/LineConfirmation.swift`):
 *
 * A line keeps one colour everywhere. Every screen asks here for the colour a
 * line is drawn in: the player's own or the app's automatic pick from its ID,
 * passed through `LinePalette`. Under the colour-blind-safe palette
 * (`LinePalette.COLOUR_BLIND_SAFE`), `SafeLineColours` remembers the latest
 * networks so opening, removing or recolouring one line never causes existing
 * unchanged lines to jump colours.
 *
 * Pure Kotlin domain layer: zero `android.*` imports, deterministic `StrictMath`
 * CIEDE2000 & WCAG luminance, deterministic `LinkedHashMap`/`LinkedHashSet`
 * iteration, zero `!!` / `.single()`. Swift remains authoritative; change iOS
 * first (`LineColoursEngineTest` locks the Swift source SHA-256).
 */

internal object LineColoursEngine {
    // region Constants (1:1 with LineColours.swift, LineBadge.swift, ServiceLine.swift)

    /** `LinePalette.key` (`@AppStorage` / preference key). */
    const val LINE_PALETTE_KEY: String = "linePalette"

    /** `LinePalette.lightTrackRGB` (light map track colour for track-contrast outline checks). */
    const val LIGHT_TRACK_RGB: Int = 0x10917F

    /** `LineBadge.lightLandRGB` (light map land colour for WCAG 1.4.11 casing checks). */
    const val LIGHT_LAND_RGB: Int = 0xECEEF6

    /** `SafeLineColours.most`: maximum remembered recent networks (map, 3D map, Undo stack). */
    const val SAFE_LINE_COLOURS_MOST: Int = 16

    /** `LineBadge.automaticColors`: blue, green, amber, purple, cyan, red (light map form). */
    val AUTOMATIC_COLORS: List<Int> = listOf(
        0x1273E0, 0x219E5C, 0xE08514, 0x7A47D1, 0x0D99B8, 0xD93D3D,
    )

    /**
     * `LineBadge.spareColors`: `LineColor.presets` farthest from [AUTOMATIC_COLORS] first
     * (pink, brown, yellow, teal, light green, indigo, grey; never white).
     */
    val SPARE_COLORS: List<Int> = listOf(
        0xEC407A, 0xA1887F, 0xFFCC02, 0x26A69A, 0xAED581, 0x5C6BC0, 0x78909C,
    )

    /** `LineColor.presets` (20 preset RGBs from `ServiceLine.swift`). */
    val PRESET_COLOR_RGBS: List<Int> = listOf(
        0xF5F5F5, 0xEF5350, 0xFF7043, 0xFFD54F, 0xAED581,
        0x66BB6A, 0x26A69A, 0x4DD0E1, 0x42A5F5, 0x5C6BC0,
        0xAB47BC, 0xEC407A, 0xFF80AB, 0xA1887F, 0x78909C,
        0xFFCC02, 0xFF6E40, 0x00E5FF, 0x69F0AE, 0xEEFF41,
    )

    /** `LineColor.presets` as [GameWorldEngine.LineColor] values. */
    val PRESET_COLORS: List<GameWorldEngine.LineColor> =
        PRESET_COLOR_RGBS.mapNotNull(GameWorldEngine.LineColor::of)

    /**
     * `LinePalette.safeColors`: Okabe–Ito seven colours (orange, sky blue, bluish green,
     * yellow, blue, vermillion, reddish purple) + Paul Tol pale grey (`#BBBBBB`).
     */
    val SAFE_COLORS: List<Int> = listOf(
        0xE69F00, 0x56B4E9, 0x009E73, 0xF0E442, 0x0072B2, 0xD55E00, 0xCC79A7, 0xBBBBBB,
    )

    /** `LineConfirmation.colors`: the 8 colour-blind-safe choices offered on the new line card. */
    val CONFIRMATION_COLORS: List<GameWorldEngine.LineColor> =
        SAFE_COLORS.mapNotNull(GameWorldEngine.LineColor::of)

    /** `LineBadge.namedCodes`: badge letter codes for all 20 presets + 6 automatic colours. */
    val NAMED_CODES: Map<Int, String> = Collections.unmodifiableMap(
        LinkedHashMap<Int, String>(32).apply {
            // LineColor.presets, in order.
            put(0xF5F5F5, "W"); put(0xEF5350, "R"); put(0xFF7043, "O"); put(0xFFD54F, "Y"); put(0xAED581, "LG")
            put(0x66BB6A, "G"); put(0x26A69A, "T"); put(0x4DD0E1, "LB"); put(0x42A5F5, "BL"); put(0x5C6BC0, "IN")
            put(0xAB47BC, "P"); put(0xEC407A, "PK"); put(0xFF80AB, "PK"); put(0xA1887F, "BR"); put(0x78909C, "GY")
            put(0xFFCC02, "Y"); put(0xFF6E40, "O"); put(0x00E5FF, "LB"); put(0x69F0AE, "LG"); put(0xEEFF41, "LG")
            // automaticColors.
            put(0x1273E0, "BL"); put(0x219E5C, "G"); put(0xE08514, "O"); put(0x7A47D1, "P"); put(0x0D99B8, "LB"); put(0xD93D3D, "R")
        },
    )

    private val OFFERED_MENU_COLORS: List<GameWorldEngine.LineColor> =
        PRESET_COLORS + CONFIRMATION_COLORS.filter { it !in PRESET_COLORS }

    private val AUTOMATIC_AND_SPARE_COLORS: List<Int> = AUTOMATIC_COLORS + SPARE_COLORS

    // endregion

    // region LineBadge colour selection & contrast helpers

    /** `LineBadge.automaticColor(of:)`: deterministic automatic RGB from line ID. */
    fun automaticColor(id: GameWorldEngine.LineID): Int = automaticColor(id.rawValue)

    /** `LineBadge.automaticColor(of:)` over a raw 64-bit line ID. */
    fun automaticColor(idRaw: Long): Int =
        AUTOMATIC_COLORS[abs(idRaw % AUTOMATIC_COLORS.size).toInt()]

    /** `LineBadge.ownColor(of line:)`: player's custom colour or automatic colour from ID. */
    fun ownColor(line: GameWorldEngine.ServiceLine): Int = ownColor(line.id, line.color)

    /** `LineBadge.ownColor(of:custom:)`: custom RGB if set, else automatic colour from [id]. */
    fun ownColor(id: GameWorldEngine.LineID, custom: GameWorldEngine.LineColor?): Int =
        custom?.rgb ?: automaticColor(id)

    /**
     * `LineBadge.nextAutomaticColor(in:)`: colour the next opened line gets when the player
     * picks none — its ID's automatic colour if unused, else the first unused colour from
     * `[AUTOMATIC_COLORS] + [SPARE_COLORS]`, else its ID's own colour once all 13 are taken.
     */
    fun nextAutomaticColor(world: GameWorldEngine.GameWorld): Int =
        nextAutomaticColor(
            nextLineId = GameWorldEngine.LineID(world.lineIDsHandedOut),
            existingLines = world.lines,
        )

    /** `LineBadge.nextAutomaticColor(in:)` from an explicit next ID and existing lines. */
    fun nextAutomaticColor(
        nextLineId: GameWorldEngine.LineID,
        existingLines: List<GameWorldEngine.ServiceLine>,
    ): Int {
        val taken = LinkedHashSet<Int>(existingLines.size * 2)
        for (line in existingLines) taken += ownColor(line)
        return nextAutomaticColor(nextLineId, taken)
    }

    /** `LineBadge.nextAutomaticColor(in:)` from an explicit next ID and already-taken own RGBs. */
    fun nextAutomaticColor(nextLineId: GameWorldEngine.LineID, takenOwnColors: Set<Int>): Int {
        val own = automaticColor(nextLineId)
        if (own !in takenOwnColors) return own
        return AUTOMATIC_AND_SPARE_COLORS.firstOrNull { it !in takenOwnColors } ?: own
    }

    /**
     * `LineBadge.colorToOpenIn(_:in:)`: colour written on a newly opened line — [chosen] if
     * picked, else `null` when the ID's own colour is free (preserving legacy behaviour), else
     * the collision-avoidance colour wrapped as [GameWorldEngine.LineColor].
     */
    fun colorToOpenIn(
        chosen: GameWorldEngine.LineColor?,
        world: GameWorldEngine.GameWorld,
    ): GameWorldEngine.LineColor? = colorToOpenIn(
        chosen = chosen,
        nextLineId = GameWorldEngine.LineID(world.lineIDsHandedOut),
        existingLines = world.lines,
    )

    /** `LineBadge.colorToOpenIn(_:in:)` from an explicit next ID and existing lines. */
    fun colorToOpenIn(
        chosen: GameWorldEngine.LineColor?,
        nextLineId: GameWorldEngine.LineID,
        existingLines: List<GameWorldEngine.ServiceLine>,
    ): GameWorldEngine.LineColor? {
        if (chosen != null) return chosen
        val next = nextAutomaticColor(nextLineId, existingLines)
        return if (next == automaticColor(nextLineId)) null else GameWorldEngine.LineColor.of(next)
    }

    /**
     * `LineBadge.menuColors(current:)`: `PRESET_COLORS` followed by `CONFIRMATION_COLORS` not
     * already present, prepending [current] when non-null and outside the offered list.
     */
    fun menuColors(current: GameWorldEngine.LineColor?): List<GameWorldEngine.LineColor> {
        if (current == null || current in OFFERED_MENU_COLORS) return OFFERED_MENU_COLORS
        return buildList(OFFERED_MENU_COLORS.size + 1) {
            add(current)
            addAll(OFFERED_MENU_COLORS)
        }
    }

    /**
     * `GameSession.automaticLineConfirmationColor(palette:)` (decision 2452,
     * `LineConfirmation.swift`): colour previewed on the new line card's Automatic choice
     * under [palette] among the world's existing lines.
     */
    fun automaticLineConfirmationColor(
        world: GameWorldEngine.GameWorld,
        palette: LinePalette,
        cache: SafeLineColours = SafeLineColours.shared,
    ): GameWorldEngine.LineColor? {
        val id = GameWorldEngine.LineID(world.lineIDsHandedOut)
        val next = nextAutomaticColor(world)
        if (palette != LinePalette.COLOUR_BLIND_SAFE) return GameWorldEngine.LineColor.of(next)
        val own = LinkedHashMap<GameWorldEngine.LineID, Int>(world.lines.size + 1)
        for (line in world.lines) {
            if (line.id !in own) own[line.id] = ownColor(line)
        }
        own[id] = next
        val drawn = palette.mapColours(byLine = own, cache = cache)[id] ?: next
        return GameWorldEngine.LineColor.of(drawn)
    }

    /** `LineBadge.automaticCode(rgb:)`: badge letters for [rgb] from [NAMED_CODES] or HSL hue. */
    fun automaticCode(rgb: Int): String = NAMED_CODES[rgb] ?: hueCode(rgb)

    /** `LineBadge.hueCode(rgb:)`: HSL hue/lightness/chroma classification (decision 1903). */
    internal fun hueCode(rgb: Int): String {
        val r = ((rgb ushr 16) and 0xFF).toDouble() / 255.0
        val g = ((rgb ushr 8) and 0xFF).toDouble() / 255.0
        val b = (rgb and 0xFF).toDouble() / 255.0
        val high = maxOf(r, g, b)
        val low = minOf(r, g, b)
        val lightness = (high + low) / 2.0
        val chroma = high - low
        if (chroma <= 0.12) {
            return when {
                lightness > 0.85 -> "W"
                lightness < 0.2 -> "K"
                else -> "GY"
            }
        }
        var hue = when {
            high == r -> (g - b) / chroma
            high == g -> (b - r) / chroma + 2.0
            else -> (r - g) / chroma + 4.0
        }
        hue *= 60.0
        if (hue < 0.0) hue += 360.0
        return when {
            hue < 15.0 -> "R"
            hue < 45.0 -> if (lightness < 0.45 && high < 0.8) "BR" else "O"
            hue < 70.0 -> "Y"
            hue < 160.0 -> "G"
            hue < 185.0 -> "T"
            hue < 200.0 -> "LB"
            hue < 255.0 -> "BL"
            hue < 300.0 -> "P"
            hue < 345.0 -> "PK"
            else -> "R"
        }
    }

    /** `LineBadge.relativeLuminance(rgb:)`: WCAG 2 relative luminance in `[0, 1]`. */
    fun relativeLuminance(rgb: Int): Double =
        0.2126 * linearChannel(rgb, 16) + 0.7152 * linearChannel(rgb, 8) + 0.0722 * linearChannel(rgb, 0)

    /** `LineBadge.contrastRatio(_:_:)`: symmetric WCAG 2 contrast ratio in `[1, 21]`. */
    fun contrastRatio(a: Int, b: Int): Double {
        val la = relativeLuminance(a)
        val lb = relativeLuminance(b)
        return (maxOf(la, lb) + 0.05) / (minOf(la, lb) + 0.05)
    }

    /** `LineBadge.wantsDarkMark(on:)`: true when white on [rgb] falls below 3:1 contrast. */
    fun wantsDarkMark(rgb: Int): Boolean = 1.05 / (relativeLuminance(rgb) + 0.05) < 3.0

    /** `LineBadge.needsLightMapContrastCasing(rgb:)`: dark casing check on the light map. */
    fun needsLightMapContrastCasing(rgb: Int): Boolean =
        contrastRatio(rgb, LIGHT_LAND_RGB) < 3.0 || LinePalette.needsTrackContrastOutline(rgb)

    private fun linearChannel(rgb: Int, shift: Int): Double {
        val c = ((rgb ushr shift) and 0xFF).toDouble() / 255.0
        return if (c <= 0.04045) c / 12.92 else StrictMath.pow((c + 0.055) / 1.055, 2.4)
    }

    // endregion

    // region LinePalette (LineBadge.swift + LineColours.swift)

    /** `LinePalette`: standard player colours vs colour-blind-safe Okabe–Ito + Tol palette. */
    enum class LinePalette(val rawValue: String) {
        STANDARD("standard"),
        COLOUR_BLIND_SAFE("colourBlindSafe"),
        ;

        /** `LinePalette.color(for:)`: single-colour mapping without network context. */
        fun color(rgb: Int): Int = when (this) {
            STANDARD -> rgb
            COLOUR_BLIND_SAFE -> safeColor(rgb)
        }

        /** `LinePalette.effective(differentiateWithoutColor:)`. */
        fun effective(differentiateWithoutColor: Boolean): LinePalette =
            if (differentiateWithoutColor) COLOUR_BLIND_SAFE else this

        /** `LinePalette.distinctSafeColors(for rgbs:)`: single-pass allocation in order. */
        fun distinctSafeColors(rgbs: List<Int>): List<Int> = when (this) {
            STANDARD -> rgbs.toList()
            COLOUR_BLIND_SAFE -> allocateSafeColors(rgbs)
        }

        /** `LinePalette.distinctSafeColors(for lines:automaticColor:)`: ordered by line ID. */
        fun distinctSafeColors(
            lines: List<GameWorldEngine.ServiceLine>,
            automaticColor: (GameWorldEngine.LineID) -> Int = LineColoursEngine::automaticColor,
        ): Map<GameWorldEngine.LineID, Int> {
            val own = LinkedHashMap<GameWorldEngine.LineID, Int>(lines.size)
            for (line in lines) {
                if (line.id !in own) own[line.id] = line.color?.rgb ?: automaticColor(line.id)
            }
            return distinctSafeColors(own)
        }

        /** `LinePalette.distinctSafeColors(byLine:)`: ordered by ascending [GameWorldEngine.LineID]. */
        fun distinctSafeColors(byLine: Map<GameWorldEngine.LineID, Int>): Map<GameWorldEngine.LineID, Int> {
            if (byLine.isEmpty()) return emptyMap()
            val ordered = byLine.entries.sortedBy { it.key }
            val colours = distinctSafeColors(ordered.map { it.value })
            val out = LinkedHashMap<GameWorldEngine.LineID, Int>(ordered.size)
            for (index in ordered.indices) out[ordered[index].key] = colours[index]
            return Collections.unmodifiableMap(out)
        }

        /**
         * `LinePalette.mapColours(for:)`: remembered safe colours for [lines] under
         * [COLOUR_BLIND_SAFE], or an empty map under [STANDARD].
         */
        fun mapColours(
            lines: List<GameWorldEngine.ServiceLine>,
            cache: SafeLineColours = SafeLineColours.shared,
        ): Map<GameWorldEngine.LineID, Int> =
            if (this == COLOUR_BLIND_SAFE) cache.colours(lines) else emptyMap()

        /**
         * `LinePalette.mapColours(byLine:)`: remembered safe colours keyed by line ID under
         * [COLOUR_BLIND_SAFE], or an empty map under [STANDARD].
         */
        fun mapColours(
            byLine: Map<GameWorldEngine.LineID, Int>,
            cache: SafeLineColours = SafeLineColours.shared,
        ): Map<GameWorldEngine.LineID, Int> =
            if (this == COLOUR_BLIND_SAFE) cache.colours(byLine) else emptyMap()

        /**
         * `LinePalette.drawnColor(of:custom:among:)`: colour line [id] is drawn in — using
         * [among] when supplied, else its last remembered colour in [cache], else nearest safe colour.
         */
        fun drawnColor(
            id: GameWorldEngine.LineID,
            custom: GameWorldEngine.LineColor?,
            among: List<GameWorldEngine.ServiceLine>? = null,
            cache: SafeLineColours = SafeLineColours.shared,
        ): Int {
            val own = ownColor(id, custom)
            if (this != COLOUR_BLIND_SAFE) return own
            if (among != null) {
                val safe = cache.colours(among)[id]
                if (safe != null) return safe
            }
            return cache.colour(id, own)
        }

        companion object {
            const val KEY: String = LINE_PALETTE_KEY
            const val LIGHT_TRACK_RGB: Int = LineColoursEngine.LIGHT_TRACK_RGB
            val SAFE_COLORS: List<Int> = LineColoursEngine.SAFE_COLORS

            /** `LinePalette.safeColor(for:)`: family-mapped nearest colour-blind-safe RGB. */
            fun safeColor(rgb: Int): Int = when (automaticCode(rgb)) {
                "R" -> 0xD55E00
                "O" -> 0xE69F00
                "Y" -> 0xF0E442
                "G", "LG", "T" -> 0x009E73
                "LB" -> 0x56B4E9
                "BL" -> if (rgb == 0x42A5F5) 0x56B4E9 else 0x0072B2
                "IN" -> 0x0072B2
                "P", "PK" -> 0xCC79A7
                else -> 0xBBBBBB
            }

            /**
             * `LinePalette.allocateSafeColors(_:keeping:)` (decision 2452): single-pass allocation
             * in order so lines kept in [keeping] keep their assigned safe colour and newly added
             * lines never displace earlier ones.
             */
            fun allocateSafeColors(rgbs: List<Int>, keeping: List<Int?> = emptyList()): List<Int> {
                require(keeping.isEmpty() || keeping.size == rgbs.size) {
                    "keeping size (${keeping.size}) must be empty or match rgbs size (${rgbs.size})"
                }
                val assigned = Array<Int?>(rgbs.size) { index ->
                    if (keeping.isEmpty()) null else keeping[index]
                }
                val uses = LinkedHashMap<Int, Int>(SAFE_COLORS.size * 2)
                for (colour in assigned) {
                    if (colour != null) uses[colour] = (uses[colour] ?: 0) + 1
                }
                for (index in rgbs.indices) {
                    if (assigned[index] != null) continue
                    val rgb = rgbs[index]
                    var best = safeColor(rgb)
                    if ((uses[best] ?: 0) > 0) {
                        val fewest = SAFE_COLORS.minOf { uses[it] ?: 0 }
                        var bestDistance = Double.POSITIVE_INFINITY
                        for (candidate in SAFE_COLORS) {
                            if ((uses[candidate] ?: 0) != fewest) continue
                            val distance = ciede2000(rgb, candidate)
                            if (distance < bestDistance) {
                                best = candidate
                                bestDistance = distance
                            }
                        }
                    }
                    assigned[index] = best
                    uses[best] = (uses[best] ?: 0) + 1
                }
                return List(assigned.size) { assigned[it] ?: SAFE_COLORS[0] }
            }

            /** `LinePalette.needsTrackContrastOutline(rgb:against:)`. */
            fun needsTrackContrastOutline(rgb: Int, againstTrackRgb: Int = LIGHT_TRACK_RGB): Boolean =
                ciede2000(rgb, againstTrackRgb) < 10.0

            /**
             * `LinePalette.ciede2000(rgbA:rgbB:)`: CIEDE2000 colour difference
             * (Sharma, Wu & Dalal 2005) over D65 CIELAB using deterministic [StrictMath].
             */
            fun ciede2000(rgbA: Int, rgbB: Int): Double {
                val (l1, a1, b1) = lab(rgbA)
                val (l2, a2, b2) = lab(rgbB)
                val meanC = (StrictMath.sqrt(a1 * a1 + b1 * b1) + StrictMath.sqrt(a2 * a2 + b2 * b2)) / 2.0
                val g = 0.5 * (1.0 - StrictMath.sqrt(pow7Ratio(meanC)))
                val a1p = (1.0 + g) * a1
                val a2p = (1.0 + g) * a2
                val c1p = StrictMath.sqrt(a1p * a1p + b1 * b1)
                val c2p = StrictMath.sqrt(a2p * a2p + b2 * b2)
                val h1 = labHueDegrees(b1, a1p)
                val h2 = labHueDegrees(b2, a2p)
                val deltaL = l2 - l1
                val deltaC = c2p - c1p
                val prodC = c1p * c2p
                val deltaH = deltaHueDegrees(h1, h2, prodC)
                val deltaBigH = 2.0 * StrictMath.sqrt(prodC) * StrictMath.sin(deltaH * StrictMath.PI / 360.0)
                val meanL = (l1 + l2) / 2.0
                val meanCp = (c1p + c2p) / 2.0
                val meanH = meanHueDegrees(h1, h2, prodC)
                val t = 1.0 - 0.17 * cosDegrees(meanH - 30.0) + 0.24 * cosDegrees(2.0 * meanH) +
                    0.32 * cosDegrees(3.0 * meanH + 6.0) - 0.20 * cosDegrees(4.0 * meanH - 63.0)
                val deltaTheta = 30.0 * StrictMath.exp(-StrictMath.pow((meanH - 275.0) / 25.0, 2.0))
                val rc = 2.0 * StrictMath.sqrt(pow7Ratio(meanCp))
                val lightness = StrictMath.pow(meanL - 50.0, 2.0)
                val sl = 1.0 + 0.015 * lightness / StrictMath.sqrt(20.0 + lightness)
                val sc = 1.0 + 0.045 * meanCp
                val sh = 1.0 + 0.015 * meanCp * t
                val rt = -StrictMath.sin(2.0 * deltaTheta * StrictMath.PI / 180.0) * rc
                val l = deltaL / sl
                val c = deltaC / sc
                val h = deltaBigH / sh
                return StrictMath.sqrt(maxOf(0.0, l * l + c * c + h * h + rt * c * h))
            }

            /** `LinePalette.lab(_:)`: sRGB `0xRRGGBB` to CIELAB (D65). */
            internal fun lab(rgb: Int): Triple<Double, Double, Double> {
                val r = linearChannel(rgb, 16)
                val g = linearChannel(rgb, 8)
                val b = linearChannel(rgb, 0)
                val x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
                val y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
                val z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b
                val fx = labF(x / 0.95047)
                val fy = labF(y)
                val fz = labF(z / 1.08883)
                return Triple(116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))
            }

            private const val POW_25_7: Double = 6_103_515_625.0 // 25^7

            private fun pow7Ratio(value: Double): Double {
                val p7 = StrictMath.pow(value, 7.0)
                return p7 / (p7 + POW_25_7)
            }

            private fun labF(t: Double): Double =
                if (t > 216.0 / 24389.0) StrictMath.cbrt(t) else (24389.0 / 27.0 * t + 16.0) / 116.0

            private fun labHueDegrees(b: Double, a: Double): Double {
                if (a == 0.0 && b == 0.0) return 0.0
                val h = StrictMath.atan2(b, a) * 180.0 / StrictMath.PI
                return if (h < 0.0) h + 360.0 else h
            }

            private fun deltaHueDegrees(h1: Double, h2: Double, prodC: Double): Double {
                if (prodC == 0.0) return 0.0
                var d = h2 - h1
                if (d > 180.0) d -= 360.0 else if (d < -180.0) d += 360.0
                return d
            }

            private fun meanHueDegrees(h1: Double, h2: Double, prodC: Double): Double = when {
                prodC == 0.0 -> h1 + h2
                abs(h1 - h2) <= 180.0 -> (h1 + h2) / 2.0
                h1 + h2 < 360.0 -> (h1 + h2 + 360.0) / 2.0
                else -> (h1 + h2 - 360.0) / 2.0
            }

            private fun cosDegrees(degrees: Double): Double = StrictMath.cos(degrees * StrictMath.PI / 180.0)
        }
    }

    // endregion

    // region SafeLineColours (LineColours.swift)

    /**
     * `SafeLineColours`: remembers the safe colour assignments of up to [MOST] recent networks
     * so adding lines, removing lines, or recolouring a single line preserves every unchanged
     * line's safe colour, while switching to an unrelated save starts fresh.
     */
    class SafeLineColours {
        private data class Network(
            val own: Map<GameWorldEngine.LineID, Int>,
            val safe: Map<GameWorldEngine.LineID, Int>,
        )

        private val lock = Any()
        private val networks = ArrayList<Network>(MOST + 1)

        /** `SafeLineColours.colours(of lines:)`: safe colour of each line in a world. */
        fun colours(lines: List<GameWorldEngine.ServiceLine>): Map<GameWorldEngine.LineID, Int> {
            val own = LinkedHashMap<GameWorldEngine.LineID, Int>(lines.size)
            for (line in lines) {
                if (line.id !in own) own[line.id] = ownColor(line)
            }
            return colours(own)
        }

        /** `SafeLineColours.colours(byLine:)`: safe colour of each line from its own RGB. */
        fun colours(byLine: Map<GameWorldEngine.LineID, Int>): Map<GameWorldEngine.LineID, Int> {
            if (byLine.isEmpty()) return emptyMap()
            val ownSnapshot = Collections.unmodifiableMap(LinkedHashMap(byLine))
            return synchronized(lock) {
                val existingIndex = networks.indexOfFirst { it.own == ownSnapshot }
                if (existingIndex >= 0) {
                    if (existingIndex > 0) {
                        val hit = networks.removeAt(existingIndex)
                        networks.add(0, hit)
                    }
                    return@synchronized networks[0].safe
                }
                val kept = networks.firstOrNull { isOneChange(from = it.own, to = ownSnapshot) }
                val ordered = ownSnapshot.entries.sortedBy { it.key }
                val keeping = ordered.map { (id, rgb) ->
                    if (kept != null && kept.own[id] == rgb) kept.safe[id] else null
                }
                val colours = LinePalette.allocateSafeColors(ordered.map { it.value }, keeping = keeping)
                val safe = LinkedHashMap<GameWorldEngine.LineID, Int>(ordered.size)
                for (index in ordered.indices) safe[ordered[index].key] = colours[index]
                val safeSnapshot = Collections.unmodifiableMap(safe)
                networks.add(0, Network(own = ownSnapshot, safe = safeSnapshot))
                if (networks.size > MOST) networks.subList(MOST, networks.size).clear()
                safeSnapshot
            }
        }

        /**
         * `SafeLineColours.colour(of:own:)`: safe colour line [id] of own RGB [own] had when last
         * drawn among its network, else its nearest safe colour ([LinePalette.safeColor]).
         */
        fun colour(id: GameWorldEngine.LineID, own: Int): Int = synchronized(lock) {
            networks.firstOrNull { it.own[id] == own }?.safe?.get(id) ?: LinePalette.safeColor(own)
        }

        /** Clears remembered networks (for isolated tests or explicit world resets). */
        fun clear() {
            synchronized(lock) { networks.clear() }
        }

        companion object {
            /** `SafeLineColours.most`: maximum remembered networks (16). */
            const val MOST: Int = SAFE_LINE_COLOURS_MOST

            /** `SafeLineColours.shared`: process-wide remembered colours. */
            val shared: SafeLineColours = SafeLineColours()

            /**
             * `SafeLineColours.isOneChange(from:to:)`: true when [to] is [from] with lines opened,
             * lines removed, or exactly one line recoloured (and not another save's network).
             */
            internal fun isOneChange(
                from: Map<GameWorldEngine.LineID, Int>,
                to: Map<GameWorldEngine.LineID, Int>,
            ): Boolean {
                val (few, many) = if (from.size <= to.size) from to to else to to from
                var recoloured = 0
                for ((id, rgb) in few) {
                    val other = many[id] ?: return false
                    if (other != rgb) recoloured += 1
                }
                return recoloured == 0 || (recoloured == 1 && few.size == many.size)
            }
        }
    }

    // endregion

    // region LineColourVision (LineColours.swift)

    /**
     * `LineColourVision`: observable system "Differentiate Without Colour" state, notifying
     * registered listeners only when its value actually changes.
     */
    class LineColourVision {
        private val lock = Any()
        private var isOn: Boolean = false
        private val observers = LinkedHashSet<() -> Unit>()

        var differentiatesWithoutColor: Boolean
            get() = synchronized(lock) { isOn }
            set(value) {
                val snapshot = synchronized(lock) {
                    if (isOn == value) return
                    isOn = value
                    observers.toList()
                }
                for (observer in snapshot) observer()
            }

        /** Registers [observer] to run on state changes; returns an unsubscribe handle. */
        fun addObserver(observer: () -> Unit): () -> Unit {
            synchronized(lock) { observers += observer }
            return { synchronized(lock) { observers -= observer } }
        }

        companion object {
            /** `LineColourVision.shared`. */
            val shared: LineColourVision = LineColourVision()
        }
    }

    // endregion
}
