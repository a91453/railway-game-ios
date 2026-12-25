package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreA11yTrilingualLayoutRegistry as Registry

/*
 * Decision 2103: the Android copy of iOS's decision 1513 engine
 * (`Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift`).
 * Whole numbers only: lengths in centipoints, scales in permille, colours
 * through a lookup table. Every formula matches Swift (with 64-bit `Long`
 * intermediates where Swift's 64-bit `Int` exceeds 32 bits) and the Python
 * audit (`tools/ui-checks/a11y_trilingual_layout_audit.py`), reaching the exact
 * same strings and FNV-1a 64 matrix digest.
 */

/** Lays out, measures and checks the contract's controls. */
internal object AppStoreA11yTrilingualLayoutEngine {
    /** WCAG 2.1 relative luminance weights, × 10 000. */
    const val LUMINANCE_RED_PERMYRIAD: Int = 2_126
    const val LUMINANCE_GREEN_PERMYRIAD: Int = 7_152
    const val LUMINANCE_BLUE_PERMYRIAD: Int = 722

    /** WCAG 2.1's 0.05 flare term at the luminance's 10^8 scale. */
    const val FLARE_OFFSET_SCALED: Int = 5_000_000

    /** FNV-1a 64. */
    const val DIGEST_OFFSET_BASIS: ULong = 0xCBF2_9CE4_8422_2325uL
    const val DIGEST_PRIME: ULong = 0x0000_0100_0000_01B3uL

    // Text width

    /** `a / b` rounded up, for `a >= 0` and `b > 0`. */
    internal fun ceilDiv(a: Int, b: Int): Int = ceilDiv(a.toLong(), b.toLong()).toInt()

    private fun ceilDiv(a: Long, b: Long): Long = (a + b - 1L) / b

    /**
     * Whether a Unicode scalar is set one em wide: CJK ideographs, kana,
     * Hangul, CJK punctuation and full-width forms.
     */
    internal fun isWide(value: Int): Boolean =
        value in 0x2E80..0x9FFF || value in 0xAC00..0xD7AF ||
            value in 0xF900..0xFAFF || value in 0xFE30..0xFE4F ||
            value in 0xFF00..0xFF60 || value in 0xFFE0..0xFFE6

    /** Whether a Unicode scalar is an ASCII space or punctuation mark. */
    internal fun isNarrow(value: Int): Boolean =
        value in 0x20..0x2F || value in 0x3A..0x40 ||
            value in 0x5B..0x60 || value in 0x7B..0x7E

    /** A character's width, permille of the font size. */
    internal fun widthPermille(value: Int): Int {
        if (isWide(value)) return Registry.CJK_CHAR_WIDTH_PERMILLE
        if (isNarrow(value)) return Registry.SPACE_WIDTH_PERMILLE
        return Registry.LATIN_CHAR_WIDTH_PERMILLE
    }

    /**
     * A text's width and its widest run that cannot be broken (a run of
     * anything but spaces and CJK, which break anywhere), in permille-em.
     */
    data class TextMeasure(
        val units: Int,
        val longestRunUnits: Int,
    )

    fun measure(text: String): TextMeasure {
        var units = 0
        var run = 0
        var longest = 0
        var i = 0
        while (i < text.length) {
            val scalar = text.codePointAt(i)
            val width = widthPermille(scalar)
            units += width
            if (scalar == 0x20 || isWide(scalar)) {
                run = 0
            } else {
                run += width
                longest = maxOf(longest, run)
            }
            i += Character.charCount(scalar)
        }
        return TextMeasure(units = units, longestRunUnits = longest)
    }

    /** The text style's size at a Dynamic Type size, cpt, rounded up. */
    fun fontSizeCPT(base: Int, level: AppStoreDynamicTypeLevel): Int =
        ceilDiv(base.toLong() * level.scalePermille.toLong(), 1_000L).toInt()

    // Geometry

    /** Where a control's label can go on a window. */
    data class SlotGeometry(
        /** The row's width inside its margins. */
        val rowWidthCPT: Int,
        /** One control's width when the row's controls stand side by side. */
        val horizontalItemWidthCPT: Int,
        /** The label's width inside that control. */
        val horizontalLabelWidthCPT: Int,
        /** The label's width when the row becomes a column. */
        val stackedLabelWidthCPT: Int,
    )

    fun geometry(slot: AppStoreA11yLayoutSlot, viewport: AppStoreViewportTier): SlotGeometry {
        val row = (viewport.widthCPT.toLong() * slot.widthPermille.toLong() / 1_000L - slot.horizontalInsetCPT.toLong()).toInt()
        val items = maxOf(1, slot.itemsPerRow)
        val item = ((row.toLong() - (items - 1).toLong() * slot.itemGapCPT.toLong()) / items.toLong()).toInt()
        return SlotGeometry(
            rowWidthCPT = row,
            horizontalItemWidthCPT = item,
            horizontalLabelWidthCPT = item - 2 * slot.itemPaddingCPT,
            stackedLabelWidthCPT = row - 2 * slot.itemPaddingCPT,
        )
    }

    // Truncation guard

    /** What the layout did with a label. */
    data class LayoutResult(
        val disposition: AppStoreLayoutDisposition,
        val lines: Int,
        /** The width of the label used (the short one after a fallback), cpt. */
        val textWidthCPT: Int,
        /** The width it was laid in, cpt. */
        val availableWidthCPT: Int,
    ) {
        val summary: String
            get() = "${disposition.rawValue};lines=$lines;text=$textWidthCPT;avail=$availableWidthCPT"
    }

    private data class Fit(
        val fits: Boolean,
        val lines: Int,
        val width: Int,
    )

    private fun fit(text: String, font: Int, available: Int, maxLines: Int): Fit {
        val measure = measure(text)
        val width = ceilDiv(measure.units.toLong() * font.toLong(), 1_000L).toInt()
        val run = ceilDiv(measure.longestRunUnits.toLong() * font.toLong(), 1_000L).toInt()
        if (available <= 0) return Fit(fits = false, lines = 0, width = width)
        val lines = maxOf(1, ceilDiv(width.toLong(), available.toLong()).toInt())
        return Fit(fits = lines <= maxLines && run <= available, lines = lines, width = width)
    }

    /**
     * Lays out a label in a control: one line side by side; else wrapped
     * within the control's lines (a row that cannot become a column); else,
     * for a row that can, a column (always so at the accessibility sizes);
     * else the short label; else a violation.
     */
    fun layout(
        slot: AppStoreA11yLayoutSlot,
        full: String,
        short: String,
        viewport: AppStoreViewportTier,
        level: AppStoreDynamicTypeLevel,
    ): LayoutResult {
        val font = fontSizeCPT(base = slot.baseFontSizeCPT, level = level)
        val shape = geometry(slot, viewport = viewport)
        val horizontal = shape.horizontalLabelWidthCPT
        val stackForced = slot.stackable && level.scalePermille >= Registry.STACK_THRESHOLD_PERMILLE
        if (!stackForced) {
            val single = fit(full, font = font, available = horizontal, maxLines = 1)
            if (single.fits) {
                return LayoutResult(
                    disposition = AppStoreLayoutDisposition.FITS_SINGLE_LINE,
                    lines = single.lines,
                    textWidthCPT = single.width,
                    availableWidthCPT = horizontal,
                )
            }
            if (!slot.stackable) {
                val wrapped = fit(full, font = font, available = horizontal, maxLines = slot.maxLines)
                if (wrapped.fits) {
                    return LayoutResult(
                        disposition = AppStoreLayoutDisposition.WRAPS_WITHIN_LINE_LIMIT,
                        lines = wrapped.lines,
                        textWidthCPT = wrapped.width,
                        availableWidthCPT = horizontal,
                    )
                }
            }
        }
        var available = horizontal
        if (slot.stackable) {
            available = shape.stackedLabelWidthCPT
            val stacked = fit(full, font = font, available = available, maxLines = slot.maxLines)
            if (stacked.fits) {
                return LayoutResult(
                    disposition = AppStoreLayoutDisposition.SWITCH_TO_VERTICAL_STACK,
                    lines = stacked.lines,
                    textWidthCPT = stacked.width,
                    availableWidthCPT = available,
                )
            }
        }
        val shortened = fit(short, font = font, available = available, maxLines = slot.maxLines)
        return LayoutResult(
            disposition = if (shortened.fits) {
                AppStoreLayoutDisposition.USE_SHORT_LABEL_FALLBACK
            } else {
                AppStoreLayoutDisposition.TRUNCATED_VIOLATION
            },
            lines = shortened.lines,
            textWidthCPT = shortened.width,
            availableWidthCPT = available,
        )
    }

    fun layout(
        slot: AppStoreA11yLayoutSlot,
        language: AppStoreLayoutLanguage,
        viewport: AppStoreViewportTier,
        level: AppStoreDynamicTypeLevel,
    ): LayoutResult {
        val label = slot.label(language)
        return layout(slot, full = label.full, short = label.short, viewport = viewport, level = level)
    }

    // Tap targets

    enum class TouchViolation(val rawValue: String) {
        TOUCH_TARGET_TOO_SMALL("touchTargetTooSmall"),
        TOUCH_GAP_TOO_SMALL("touchGapTooSmall"),
    }

    data class TouchResult(
        val violations: List<TouchViolation>,
        val widthCPT: Int,
        val heightCPT: Int,
        val gapCPT: Int,
    ) {
        val summary: String
            get() {
                val verdict = if (violations.isEmpty()) "touchPass" else violations.joinToString("+") { it.rawValue }
                return "$verdict;width=$widthCPT;height=$heightCPT;gap=$gapCPT"
            }
    }

    /** A row of [count] tap targets, each [widthCPT] × [heightCPT], [gapCPT] apart. */
    fun touch(widthCPT: Int, heightCPT: Int, count: Int, gapCPT: Int): TouchResult {
        val violations = mutableListOf<TouchViolation>()
        if (widthCPT < Registry.MIN_TOUCH_TARGET_CPT || heightCPT < Registry.MIN_TOUCH_TARGET_CPT) {
            violations.add(TouchViolation.TOUCH_TARGET_TOO_SMALL)
        }
        if (count > 1 && gapCPT < Registry.MIN_TOUCH_GAP_CPT) {
            violations.add(TouchViolation.TOUCH_GAP_TOO_SMALL)
        }
        return TouchResult(
            violations = violations,
            widthCPT = widthCPT,
            heightCPT = heightCPT,
            gapCPT = if (count > 1) gapCPT else 0,
        )
    }

    /**
     * A control's tap targets as [layout] arranges them: a stackable row whose
     * label is not on one line side by side is a column, which gives each
     * control the row's full width.
     */
    fun touch(
        slot: AppStoreA11yLayoutSlot,
        viewport: AppStoreViewportTier,
        level: AppStoreDynamicTypeLevel,
        language: AppStoreLayoutLanguage,
    ): TouchResult {
        val shape = geometry(slot, viewport = viewport)
        val stacked = slot.stackable &&
            layout(slot, language = language, viewport = viewport, level = level).disposition != AppStoreLayoutDisposition.FITS_SINGLE_LINE
        val width = if (stacked) shape.rowWidthCPT else shape.horizontalItemWidthCPT
        return touch(widthCPT = width, heightCPT = slot.controlHeightCPT, count = slot.itemsPerRow, gapCPT = slot.itemGapCPT)
    }

    // Contrast

    /** WCAG 2.1 relative luminance of an opaque 0xRRGGBB, × 10^8. */
    fun relativeLuminanceScaled(rgb: Int): Int {
        val table = Registry.SRGB_LINEAR_PERMYRIAD
        val red = table[(rgb ushr 16) and 0xFF]
        val green = table[(rgb ushr 8) and 0xFF]
        val blue = table[rgb and 0xFF]
        return LUMINANCE_RED_PERMYRIAD * red + LUMINANCE_GREEN_PERMYRIAD * green + LUMINANCE_BLUE_PERMYRIAD * blue
    }

    data class ContrastResult(
        /** The contrast ratio × 100, rounded down. */
        val ratioX100: Int,
        val minimumX100: Int,
    ) {
        val passes: Boolean get() = ratioX100 >= minimumX100

        val summary: String
            get() = "${if (passes) "contrastPass" else "contrastViolation"};ratio=$ratioX100;min=$minimumX100"
    }

    fun contrast(foregroundRGB: Int, backgroundRGB: Int, textClass: AppStoreTextContrastClass): ContrastResult {
        val first = relativeLuminanceScaled(foregroundRGB).toLong()
        val second = relativeLuminanceScaled(backgroundRGB).toLong()
        val flare = FLARE_OFFSET_SCALED.toLong()
        val ratio = ((100L * (maxOf(first, second) + flare)) / (minOf(first, second) + flare)).toInt()
        val minimum = if (textClass == AppStoreTextContrastClass.NORMAL_TEXT) {
            Registry.NORMAL_TEXT_MIN_CONTRAST_X100
        } else {
            Registry.LARGE_TEXT_MIN_CONTRAST_X100
        }
        return ContrastResult(ratioX100 = ratio, minimumX100 = minimum)
    }

    // Language hygiene

    enum class HygieneViolation(val rawValue: String) {
        MISSING_TRANSLATION("missingTranslation"),
        PLACEHOLDER_LEAK("placeholderLeak"),
        INTERNAL_IDENTIFIER("internalIdentifier"),
        UNTRANSLATED_LATIN("untranslatedLatin"),
    }

    private fun isLetter(value: Int): Boolean = value in 0x41..0x5A || value in 0x61..0x7A

    private fun isDigit(value: Int): Boolean = value in 0x30..0x39

    private fun codePoints(text: String): IntArray {
        val out = IntArray(text.codePointCount(0, text.length))
        var i = 0
        var k = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            out[k++] = cp
            i += Character.charCount(cp)
        }
        return out
    }

    private inline fun runs(scalars: IntArray, member: (Int) -> Boolean): List<IntArray> {
        val result = mutableListOf<IntArray>()
        var start = -1
        for (index in scalars.indices) {
            if (member(scalars[index])) {
                if (start < 0) start = index
            } else if (start >= 0) {
                result.add(scalars.copyOfRange(start, index))
                start = -1
            }
        }
        if (start >= 0) result.add(scalars.copyOfRange(start, scalars.size))
        return result
    }

    private fun string(scalars: IntArray): String = String(scalars, 0, scalars.size)

    /**
     * What is wrong with a string the player would read: empty; a placeholder
     * left in; a program's name; English left in a Chinese or Japanese string.
     */
    fun hygiene(language: AppStoreLayoutLanguage, text: String): List<HygieneViolation> {
        if (text.isEmpty()) return listOf(HygieneViolation.MISSING_TRANSLATION)
        val scalars = codePoints(text)
        val violations = mutableListOf<HygieneViolation>()

        var placeholder = Registry.PLACEHOLDER_MARKERS.any { text.contains(it) } ||
            scalars.any { it == 0x7B || it == 0x7D }
        for (index in scalars.indices) {
            if (scalars[index] == 0x25 && index + 1 < scalars.size) {
                val next = scalars[index + 1]
                if (isLetter(next) || isDigit(next) || next == 0x40 || next == 0x24) {
                    placeholder = true
                }
            }
        }
        if (placeholder) violations.add(HygieneViolation.PLACEHOLDER_LEAK)

        val tokens = runs(scalars) { isLetter(it) || isDigit(it) || it == 0x5F || it == 0x2E }
        val internalName = tokens.any { token ->
            if (string(token) in Registry.LATIN_ALLOWLIST) return@any false
            if (0x5F in token) return@any true
            for (index in 0 until token.size - 1) {
                if (token[index] in 0x61..0x7A && token[index + 1] in 0x41..0x5A) return@any true
                if (index > 0 && token[index] == 0x2E && isLetter(token[index - 1]) && isLetter(token[index + 1])) return@any true
            }
            false
        }
        if (internalName) violations.add(HygieneViolation.INTERNAL_IDENTIFIER)

        if (language != AppStoreLayoutLanguage.EN) {
            val words = runs(scalars, ::isLetter)
            if (words.any { it.size >= 2 && string(it) !in Registry.LATIN_ALLOWLIST }) {
                violations.add(HygieneViolation.UNTRANSLATED_LATIN)
            }
        }
        return violations
    }

    fun hygieneSummary(language: AppStoreLayoutLanguage, text: String): String {
        val violations = hygiene(language = language, text = text)
        return if (violations.isEmpty()) "hygienePass" else violations.joinToString("+") { it.rawValue }
    }

    // Cases, matrix, audit

    /** A case's result, written as its `expected` string is. */
    fun evaluate(input: AppStoreA11yCaseInput): String = when (input) {
        is AppStoreA11yCaseInput.Layout -> {
            val slot = Registry.slot(input.slot) ?: return "unknownSlot;${input.slot}"
            layout(slot, language = input.language, viewport = input.viewport, level = input.level).summary
        }
        is AppStoreA11yCaseInput.LayoutOverride -> {
            val slot = Registry.slot(input.slot) ?: return "unknownSlot;${input.slot}"
            layout(slot, full = input.full, short = input.short, viewport = input.viewport, level = input.level).summary
        }
        is AppStoreA11yCaseInput.TouchRow -> {
            val slot = Registry.slot(input.slot) ?: return "unknownSlot;${input.slot}"
            touch(slot, viewport = input.viewport, level = input.level, language = input.language).summary
        }
        is AppStoreA11yCaseInput.TouchFrame ->
            touch(widthCPT = input.widthCPT, heightCPT = input.heightCPT, count = input.count, gapCPT = input.gapCPT).summary
        is AppStoreA11yCaseInput.Contrast ->
            contrast(foregroundRGB = input.foregroundRGB, backgroundRGB = input.backgroundRGB, textClass = input.textClass).summary
        is AppStoreA11yCaseInput.Hygiene ->
            hygieneSummary(language = input.language, text = input.text)
    }

    /** The standard cases whose result differs from their `expected`. */
    fun standardCaseMismatches(): List<String> = Registry.STANDARD_CASES.mapNotNull { item ->
        val actual = evaluate(item.input)
        if (actual == item.expected) null else "${item.id}: expected ${item.expected}, got $actual"
    }

    /**
     * Every control on every window, size and language, then its colours and
     * the hygiene of its labels: the lines the digest is taken over.
     */
    fun matrixLines(): List<String> {
        val lines = mutableListOf<String>()
        for (slot in Registry.SLOTS) {
            for (viewport in AppStoreViewportTier.entries) {
                for (level in AppStoreDynamicTypeLevel.entries) {
                    for (language in AppStoreLayoutLanguage.entries) {
                        val placed = layout(slot, language = language, viewport = viewport, level = level).summary
                        val tap = if (slot.tappable) {
                            touch(slot, viewport = viewport, level = level, language = language).summary
                        } else {
                            "notTappable"
                        }
                        lines.add("${slot.id};${viewport.rawValue};${level.rawValue};${language.rawValue};$placed;$tap")
                    }
                }
            }
            for ((mode, pair) in listOf("light" to slot.light, "dark" to slot.dark)) {
                val result = contrast(foregroundRGB = pair.foregroundRGB, backgroundRGB = pair.backgroundRGB, textClass = slot.contrastClass)
                lines.add("${slot.id};$mode;${result.summary}")
            }
            for (language in AppStoreLayoutLanguage.entries) {
                val label = slot.label(language)
                lines.add("${slot.id};${language.rawValue};full;${hygieneSummary(language = language, text = label.full)}")
                lines.add("${slot.id};${language.rawValue};short;${hygieneSummary(language = language, text = label.short)}")
            }
        }
        return lines
    }

    /** FNV-1a 64 over the UTF-8 of the matrix lines joined by newlines. */
    fun digest(lines: List<String>): ULong {
        var hash = DIGEST_OFFSET_BASIS
        for (byte in lines.joinToString("\n").encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * DIGEST_PRIME
        }
        return hash
    }

    /** What is wrong with the registry; empty when the release may go. */
    fun registryIssues(): List<String> {
        val issues = mutableListOf<String>()
        val scales = AppStoreDynamicTypeLevel.entries.map { it.scalePermille }
        if (scales.firstOrNull() != 1_000) issues.add("dynamicType: the default size is not 1000")
        if (scales.zipWithNext().any { (a, b) -> a >= b }) issues.add("dynamicType: not strictly increasing")
        val table = Registry.SRGB_LINEAR_PERMYRIAD
        if (table.size != 256) issues.add("sRGB: table is not 256 entries")
        if (table.firstOrNull() != 0 || table.lastOrNull() != 10_000 || table.zipWithNext().any { (a, b) -> a >= b }) {
            issues.add("sRGB: table is not strictly increasing from 0 to 10000")
        }
        val keys = Registry.CONSTANTS.map { it.key }
        if (keys.toSet().size != keys.size) issues.add("constants: duplicate key")
        val ids = Registry.SLOTS.map { it.id }
        if (Registry.SLOTS.size != 12 || ids.toSet().size != ids.size) issues.add("slots: not 12 distinct controls")
        val caseIDs = Registry.STANDARD_CASES.map { it.id }
        if (Registry.STANDARD_CASES.size != 16 || caseIDs.toSet().size != caseIDs.size) issues.add("cases: not 16 distinct cases")
        for (slot in Registry.SLOTS) {
            if (slot.baseFontSizeCPT !in Registry.APPLE_TEXT_STYLE_SIZES_CPT) issues.add("${slot.id}: font size is no Apple text style")
            if (slot.maxLines < 1 || slot.itemsPerRow < 1 || slot.widthPermille !in 1..1_000) {
                issues.add("${slot.id}: geometry out of range")
            }
            for (language in AppStoreLayoutLanguage.entries) {
                val label = slot.label(language)
                if (measure(label.short).units > measure(label.full).units) {
                    issues.add("${slot.id} ${language.rawValue}: short label is longer than the full one")
                }
            }
        }
        for (line in matrixLines()) {
            val fields = line.split(";").filter { it.isNotEmpty() }
            val bad = fields.any { field ->
                field == AppStoreLayoutDisposition.TRUNCATED_VIOLATION.rawValue ||
                    field == "contrastViolation" ||
                    TouchViolation.entries.any { it.rawValue in field } ||
                    HygieneViolation.entries.any { it.rawValue in field }
            }
            if (bad) issues.add("matrix: $line")
        }
        if (digest(matrixLines()) != Registry.MATRIX_DIGEST) issues.add("matrix: digest differs")
        issues.addAll(standardCaseMismatches())
        return issues
    }
}
