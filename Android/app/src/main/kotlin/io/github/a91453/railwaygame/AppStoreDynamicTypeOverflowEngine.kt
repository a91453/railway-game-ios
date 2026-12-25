package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreDynamicTypeOverflowRegistry as Registry

/*
 * Decision 2104: Android 1:1 deterministic engine of iOS Decision 1561
 * (`Sources/GamePresentation/AppStoreDynamicTypeOverflowEngine.swift`).
 *
 * Whole-number layout, glyph width classification, deterministic greedy line
 * breaking (with CJK kinsoku), vertical-stack fallback, trilingual expansion
 * table and FNV-1a 64-bit matrix digest. Zero floating-point numbers and zero
 * Android/Java platform dependencies.
 */

/** Why a layout request is refused before anything is measured. */
internal enum class DynamicTypeOverflowError(val rawValue: String) {
    UNKNOWN_COMPONENT("unknownComponent"),
    UNKNOWN_TERM("unknownTerm"),
    NON_POSITIVE_VIEWPORT_WIDTH("nonPositiveViewportWidth"),
    INVALID_MAX_LINES("invalidMaxLines"),
    EMPTY_TEXT("emptyText"),
    ;

    companion object {
        fun fromRaw(raw: String): DynamicTypeOverflowError? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The outcome of laying one text out in one component. */
internal data class DynamicTypeOverflowResult(
    val disposition: DynamicTypeOverflowDisposition,
    /** The lines the text takes in the chosen layout (0 when there is no room). */
    val lines: Long,
    /** The text's width on one line, milli-points, rounded up. */
    val textMilliPt: Long,
    /** The width the text gets in the chosen layout, milli-points. */
    val availableMilliPt: Long,
    /** The text block's height: lines times line height, plus padding. */
    val heightMilliPt: Long,
    /** The text's width against all the room its line budget gives, permille. */
    val riskPermille: Long,
) {
    /** The form the decision, the tests and the audit compare. */
    val summary: String
        get() = "${disposition.rawValue};lines=$lines;text=$textMilliPt;avail=$availableMilliPt;height=$heightMilliPt;risk=$riskPermille"
}

/** Typed outcome of [AppStoreDynamicTypeOverflowEngine.layout] (Swift `Result`). */
internal sealed interface DynamicTypeOverflowLayoutOutcome {
    data class Success(val value: DynamicTypeOverflowResult) : DynamicTypeOverflowLayoutOutcome
    data class Failure(val error: DynamicTypeOverflowError) : DynamicTypeOverflowLayoutOutcome

    fun getOrNull(): DynamicTypeOverflowResult? = when (this) {
        is Success -> value
        is Failure -> null
    }
}

/**
 * How many lines a text takes at one width, and whether a word or a glued
 * CJK cluster wider than the line had to be split glyph by glyph.
 */
internal data class DynamicTypeOverflowWrap(
    val lines: Long,
    val splitUnbreakable: Boolean,
)

/** One standard case's comparison. */
internal data class DynamicTypeOverflowAuditOutcome(
    val id: String,
    val expected: String,
    val actual: String,
) {
    val passed: Boolean get() = expected == actual
}

/** A place the line breaker may break before: the spaces before it and its glyphs. */
internal data class DynamicTypeOverflowBreakUnit(
    val spaceBeforeEm: Long,
    val glyphEm: MutableList<Long>,
    val isCJK: Boolean,
) {
    val widthEm: Long get() = glyphEm.sum()
}

internal object AppStoreDynamicTypeOverflowEngine {
    private const val SPACE_SCALAR = 0x20

    private val noBreakBefore: Set<Int> = unicodeScalars(Registry.NO_BREAK_BEFORE_SCALARS).toSet()
    private val latinNarrow: Set<Int> = unicodeScalars(Registry.LATIN_NARROW_SCALARS).toSet()
    private val latinWide: Set<Int> = unicodeScalars(Registry.LATIN_WIDE_SCALARS).toSet()

    // Unicode scalar helpers (pure Kotlin UTF-16 -> UTF-32 code points, no Java/Android imports)

    internal fun unicodeScalars(text: String): IntArray {
        val out = ArrayList<Int>(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c.isHighSurrogate() && i + 1 < text.length && text[i + 1].isLowSurrogate()) {
                val hi = c.code - 0xD800
                val lo = text[i + 1].code - 0xDC00
                out.add(0x10000 + (hi shl 10) + lo)
                i += 2
            } else {
                out.add(c.code)
                i += 1
            }
        }
        return IntArray(out.size) { out[it] }
    }

    // Glyph widths

    fun isCJK(scalar: Int): Boolean =
        Registry.cjkScalarRanges.any { scalar in it }

    /** A glyph's width in thousandths of an em. */
    fun glyphEmMillipoints(scalar: Int): Long {
        if (scalar == SPACE_SCALAR) return Registry.value("width.space")
        if (isCJK(scalar)) return Registry.value("width.cjkFullWidth")
        if (scalar in latinNarrow) return Registry.value("width.latinNarrow")
        if (scalar in latinWide) return Registry.value("width.latinWide")
        return when (scalar) {
            in 0x30..0x39 -> Registry.value("width.digit")
            in 0x41..0x5A -> Registry.value("width.latinUpper")
            in 0x61..0x7A -> Registry.value("width.latinLower")
            else -> Registry.value("width.other")
        }
    }

    /**
     * Splits a text where a line may break: between CJK glyphs (but never
     * before a kinsoku mark) and at spaces between Latin words.
     */
    internal fun breakUnits(text: String): List<DynamicTypeOverflowBreakUnit> {
        val units = ArrayList<DynamicTypeOverflowBreakUnit>()
        var pendingSpace = 0L
        var open = false
        for (scalar in unicodeScalars(text)) {
            val em = glyphEmMillipoints(scalar)
            if (scalar == SPACE_SCALAR) {
                open = false
                pendingSpace += em
                continue
            }
            if (isCJK(scalar)) {
                if (scalar in noBreakBefore && open && units.isNotEmpty()) {
                    units.last().glyphEm.add(em)
                    continue
                }
                units.add(DynamicTypeOverflowBreakUnit(spaceBeforeEm = pendingSpace, glyphEm = mutableListOf(em), isCJK = true))
                open = true
                pendingSpace = 0L
                continue
            }
            if (open && units.isNotEmpty() && !units.last().isCJK) {
                units.last().glyphEm.add(em)
                continue
            }
            units.add(DynamicTypeOverflowBreakUnit(spaceBeforeEm = pendingSpace, glyphEm = mutableListOf(em), isCJK = false))
            open = true
            pendingSpace = 0L
        }
        return units
    }

    /**
     * The text's width on one line, thousandths of an em, leading and
     * trailing spaces left out.
     */
    fun naturalWidthEm(text: String): Long = naturalWidthEm(breakUnits(text))

    internal fun naturalWidthEm(units: List<DynamicTypeOverflowBreakUnit>): Long {
        var total = 0L
        for (index in units.indices) {
            val unit = units[index]
            if (index > 0) total += unit.spaceBeforeEm
            total += unit.widthEm
        }
        return total
    }

    // Line breaking

    /**
     * Greedy line breaking: each unit goes on the current line when it fits
     * with its spaces, else starts a new line; a unit wider than a whole
     * line is split glyph by glyph and reported.
     */
    fun wrapLineCount(text: String, fontMilliPt: Long, availableMilliPt: Long): DynamicTypeOverflowWrap =
        wrap(breakUnits(text), fontMilliPt = fontMilliPt, availableMicroPt = availableMilliPt * 1_000L)

    internal fun wrap(
        units: List<DynamicTypeOverflowBreakUnit>,
        fontMilliPt: Long,
        availableMicroPt: Long,
    ): DynamicTypeOverflowWrap {
        var lines = 0L
        var current = 0L
        var openLine = false
        var split = false
        for (unit in units) {
            val width = unit.widthEm * fontMilliPt
            val space = unit.spaceBeforeEm * fontMilliPt
            if (openLine && current + space + width <= availableMicroPt) {
                current += space + width
                continue
            }
            if (width <= availableMicroPt) {
                lines += 1L
                current = width
                openLine = true
                continue
            }
            split = true
            lines += 1L
            current = 0L
            for (glyph in unit.glyphEm) {
                val glyphWidth = glyph * fontMilliPt
                if (current > 0L && current + glyphWidth > availableMicroPt) {
                    lines += 1L
                    current = glyphWidth
                } else {
                    current += glyphWidth
                }
            }
            openLine = true
        }
        return DynamicTypeOverflowWrap(lines = lines, splitUnbreakable = split)
    }

    // Geometry

    /** The font size at a Dynamic Type size, milli-points (exact). */
    fun fontMilliPt(basePt: Long, size: DynamicTypeOverflowSize): Long =
        basePt * size.scalePermille

    /** One line's height, milli-points, rounded up. */
    fun lineHeightMilliPt(fontMilliPt: Long): Long =
        ceilDiv(fontMilliPt * Registry.value("metrics.lineHeightPermille"), 1_000L)

    /**
     * The width a text gets, milli-points; 0 when the row has no room left.
     * Side by side, the accessories, the gaps and the other items take
     * their share first; stacked, the text has the whole row.
     */
    fun availableMilliPt(
        component: DynamicTypeOverflowComponent,
        viewportPt: Long,
        scalePermille: Long,
        stacked: Boolean,
    ): Long {
        val row = viewportPt * component.widthPermille - 2L * component.horizontalInsetPt * 1_000L
        if (stacked) {
            return maxOf(0L, row - 2L * component.itemPaddingPt * 1_000L)
        }
        val accessoryScale = if (component.accessoryScales) scalePermille else 1_000L
        val accessories = (component.leadingAccessoryPt + component.trailingAccessoryPt) * accessoryScale
        val gaps = (component.itemsPerRow - 1L) +
            (if (component.leadingAccessoryPt > 0L) 1L else 0L) +
            (if (component.trailingAccessoryPt > 0L) 1L else 0L)
        val free = row - accessories - gaps * component.itemGapPt * 1_000L
        if (free <= 0L) return 0L
        return maxOf(0L, free / component.itemsPerRow - 2L * component.itemPaddingPt * 1_000L)
    }

    // Layout

    /**
     * Lays a text out: one line side by side, wrapped side by side within
     * the budget, stacked within the budget, or a violation. A stackable row
     * skips the side-by-side tries from `layout.forceStackFromPermille` on.
     */
    fun layout(
        componentID: String,
        text: String,
        viewportPt: Long,
        size: DynamicTypeOverflowSize,
        maxLines: Long,
    ): DynamicTypeOverflowLayoutOutcome {
        val component = Registry.component(componentID)
            ?: return DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.UNKNOWN_COMPONENT)
        if (viewportPt <= 0L) {
            return DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.NON_POSITIVE_VIEWPORT_WIDTH)
        }
        if (maxLines < 1L) {
            return DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.INVALID_MAX_LINES)
        }
        if (unicodeScalars(text).all { it == SPACE_SCALAR }) {
            return DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.EMPTY_TEXT)
        }

        val scale = size.scalePermille
        val font = component.basePt * scale
        val units = breakUnits(text)
        val textMicro = naturalWidthEm(units) * font
        val forceStack = component.stackable && scale >= Registry.value("layout.forceStackFromPermille")

        data class Attempt(val available: Long, val lines: Long, val split: Boolean)

        fun attempt(stacked: Boolean): Attempt {
            val available = availableMilliPt(
                component = component,
                viewportPt = viewportPt,
                scalePermille = scale,
                stacked = stacked,
            )
            if (available <= 0L) return Attempt(available, 0L, true)
            val wrapped = wrap(units, fontMilliPt = font, availableMicroPt = available * 1_000L)
            return Attempt(available, wrapped.lines, wrapped.splitUnbreakable)
        }

        var chosenDisposition: DynamicTypeOverflowDisposition? = null
        var chosenAvailable = 0L
        var chosenLines = 0L

        if (!forceStack) {
            val side = attempt(stacked = false)
            if (side.available > 0L && side.lines == 1L && !side.split) {
                chosenDisposition = DynamicTypeOverflowDisposition.FITS_SINGLE_LINE
                chosenAvailable = side.available
                chosenLines = side.lines
            } else if (side.available > 0L && side.lines <= maxLines && !side.split) {
                chosenDisposition = DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET
                chosenAvailable = side.available
                chosenLines = side.lines
            }
        }
        if (chosenDisposition == null && component.stackable) {
            val stack = attempt(stacked = true)
            if (stack.available > 0L && stack.lines <= maxLines && !stack.split) {
                chosenDisposition = DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK
                chosenAvailable = stack.available
                chosenLines = stack.lines
            }
        }
        if (chosenDisposition == null) {
            val last = attempt(stacked = component.stackable)
            chosenDisposition = DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION
            chosenAvailable = last.available
            chosenLines = last.lines
        }

        val height = chosenLines * lineHeightMilliPt(font) + 2L * Registry.value("metrics.verticalPaddingPt") * 1_000L
        val cap = Registry.value("math.riskCapPermille")
        val risk = if (chosenAvailable <= 0L) cap else minOf(cap, ceilDiv(textMicro, chosenAvailable * maxLines))
        return DynamicTypeOverflowLayoutOutcome.Success(
            DynamicTypeOverflowResult(
                disposition = chosenDisposition,
                lines = chosenLines,
                textMilliPt = ceilDiv(textMicro, 1_000L),
                availableMilliPt = chosenAvailable,
                heightMilliPt = height,
                riskPermille = risk,
            ),
        )
    }

    /** The line budget of a component's container kind; 0 for an unknown component. */
    fun maxLines(componentID: String): Long =
        Registry.component(componentID)?.kind?.maxLines ?: 0L

    /** A layout as the compared string: the summary, or `rejected;<reason>`. */
    fun summary(
        componentID: String,
        text: String,
        viewportPt: Long,
        size: DynamicTypeOverflowSize,
        maxLines: Long,
    ): String = when (val outcome = layout(componentID, text, viewportPt, size, maxLines)) {
        is DynamicTypeOverflowLayoutOutcome.Success -> outcome.value.summary
        is DynamicTypeOverflowLayoutOutcome.Failure -> "rejected;${outcome.error.rawValue}"
    }

    fun termSummary(
        term: DynamicTypeOverflowTerm,
        language: DynamicTypeOverflowLanguage,
        viewport: DynamicTypeOverflowViewport,
        size: DynamicTypeOverflowSize,
    ): String = summary(
        componentID = term.componentID,
        text = term.text(language),
        viewportPt = viewport.widthPt,
        size = size,
        maxLines = maxLines(term.componentID),
    )

    fun evaluate(auditCase: DynamicTypeOverflowAuditCase): String = when (val input = auditCase.input) {
        is DynamicTypeOverflowCaseInput.Term -> {
            val term = Registry.term(input.id)
                ?: return "rejected;${DynamicTypeOverflowError.UNKNOWN_TERM.rawValue}"
            termSummary(term, input.language, input.viewport, input.size)
        }
        is DynamicTypeOverflowCaseInput.Custom -> summary(
            componentID = input.componentID,
            text = input.text,
            viewportPt = input.viewportPt,
            size = input.size,
            maxLines = input.maxLines,
        )
    }

    /**
     * What happens to each language of a scenario; a refused layout counts
     * as a violation.
     */
    fun dispositions(
        scenario: DynamicTypeOverflowScenario,
    ): Map<DynamicTypeOverflowLanguage, DynamicTypeOverflowDisposition> {
        val out = LinkedHashMap<DynamicTypeOverflowLanguage, DynamicTypeOverflowDisposition>(3)
        val texts = listOf(
            DynamicTypeOverflowLanguage.ZH_HANT to scenario.zhHant,
            DynamicTypeOverflowLanguage.JA to scenario.ja,
            DynamicTypeOverflowLanguage.EN to scenario.en,
        )
        for ((language, text) in texts) {
            val outcome = layout(
                componentID = scenario.componentID,
                text = text,
                viewportPt = scenario.viewport.widthPt,
                size = scenario.size,
                maxLines = maxLines(scenario.componentID),
            )
            out[language] = when (outcome) {
                is DynamicTypeOverflowLayoutOutcome.Success -> outcome.value.disposition
                is DynamicTypeOverflowLayoutOutcome.Failure -> DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION
            }
        }
        return out
    }

    fun expectedDispositions(
        scenario: DynamicTypeOverflowScenario,
    ): Map<DynamicTypeOverflowLanguage, DynamicTypeOverflowDisposition> = linkedMapOf(
        DynamicTypeOverflowLanguage.ZH_HANT to scenario.expectedZhHant,
        DynamicTypeOverflowLanguage.JA to scenario.expectedJa,
        DynamicTypeOverflowLanguage.EN to scenario.expectedEn,
    )

    // Trilingual matrix

    /**
     * Every registry term in every window, size and language:
     * `term|viewport|size|language|summary`.
     */
    fun matrixLines(): List<String> {
        val lines = ArrayList<String>(
            Registry.terms.size *
                DynamicTypeOverflowViewport.entries.size *
                DynamicTypeOverflowSize.entries.size *
                DynamicTypeOverflowLanguage.entries.size,
        )
        for (term in Registry.terms) {
            for (viewport in DynamicTypeOverflowViewport.entries) {
                for (size in DynamicTypeOverflowSize.entries) {
                    for (language in DynamicTypeOverflowLanguage.entries) {
                        val result = termSummary(term, language, viewport, size)
                        lines.add("${term.id}|${viewport.rawValue}|${size.rawValue}|${language.rawValue}|$result")
                    }
                }
            }
        }
        return lines
    }

    /** FNV-1a 64 of the lines joined by newlines, UTF-8. */
    fun digest(lines: List<String>): ULong {
        var value = 0xCBF2_9CE4_8422_2325uL
        for (byte in lines.joinToString("\n").encodeToByteArray()) {
            value = (value xor (byte.toInt() and 0xFF).toULong()) * 0x0000_0100_0000_01B3uL
        }
        return value
    }

    /** Lower-case 16-hex-digit formatting helper for ULong digests. */
    fun hex16Upper(value: ULong): String = value.toString(16).uppercase().padStart(16, '0')

    /** Matrix lines in which a registry term would be cut off or refused. */
    fun trilingualViolations(): List<String> = matrixLines().filter { line ->
        line.contains("|${DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION.rawValue};") ||
            line.contains("|rejected;")
    }

    /**
     * Each term on an iPhone Pro at the default size: the three widths in
     * milli-points, Japanese and English against Traditional Chinese in
     * permille, and the widest language (the earlier one on a tie).
     */
    fun expansionRows(): List<String> = Registry.terms.map { term ->
        val widths = LinkedHashMap<DynamicTypeOverflowLanguage, Long>(3)
        var widest = DynamicTypeOverflowLanguage.ZH_HANT
        for (language in DynamicTypeOverflowLanguage.entries) {
            val outcome = layout(
                componentID = term.componentID,
                text = term.text(language),
                viewportPt = DynamicTypeOverflowViewport.IPHONE_PRO_393.widthPt,
                size = DynamicTypeOverflowSize.LARGE,
                maxLines = maxLines(term.componentID),
            )
            val width = outcome.getOrNull()?.textMilliPt ?: 0L
            widths[language] = width
            if (width > (widths[widest] ?: 0L)) widest = language
        }
        val zh = maxOf(1L, widths[DynamicTypeOverflowLanguage.ZH_HANT] ?: 1L)
        val ja = widths[DynamicTypeOverflowLanguage.JA] ?: 0L
        val en = widths[DynamicTypeOverflowLanguage.EN] ?: 0L
        "${term.id}|zh=$zh|ja=$ja|en=$en|jaPermille=${ceilDiv(ja * 1_000L, zh)}|enPermille=${ceilDiv(en * 1_000L, zh)}|widest=${widest.rawValue}"
    }

    // Audits

    /** Every standard case, computed against its expected string. */
    fun auditStandardCases(): List<DynamicTypeOverflowAuditOutcome> =
        Registry.standardAuditCases.map { auditCase ->
            DynamicTypeOverflowAuditOutcome(
                id = auditCase.id,
                expected = auditCase.expected,
                actual = evaluate(auditCase),
            )
        }

    /** Problems in the registry itself; empty when it is sound. */
    fun registryIssues(): List<String> {
        val issues = ArrayList<String>()
        val keys = Registry.constants.map { it.key }
        if (keys.toSet().size != keys.size) issues.add("duplicate constant key")

        val scales = DynamicTypeOverflowSize.entries.map { it.scalePermille }
        if (scales.zipWithNext().any { (a, b) -> b <= a }) {
            issues.add("Dynamic Type scales are not strictly increasing")
        }

        val fixed = listOf(
            DynamicTypeOverflowSize.EXTRA_SMALL to 820L,
            DynamicTypeOverflowSize.LARGE to 1_000L,
            DynamicTypeOverflowSize.ACCESSIBILITY_1 to 1_650L,
            DynamicTypeOverflowSize.ACCESSIBILITY_5 to 3_100L,
        )
        for ((size, expectedValue) in fixed) {
            if (size.scalePermille != expectedValue) {
                issues.add("${size.rawValue} is ${size.scalePermille}, the contract fixes $expectedValue")
            }
        }
        for (viewport in DynamicTypeOverflowViewport.entries) {
            if (viewport.widthPt <= 0L) issues.add("${viewport.rawValue} has no width")
        }
        for (kind in DynamicTypeOverflowContainerKind.entries) {
            if (kind.maxLines < 1L) issues.add("${kind.rawValue} has no line budget")
        }
        val componentIDs = Registry.components.map { it.id }
        if (componentIDs.toSet().size != componentIDs.size) issues.add("duplicate component id")
        for (component in Registry.components) {
            if (component.itemsPerRow < 1L || component.basePt < 1L || component.widthPermille < 1L || component.widthPermille > 1_000L) {
                issues.add("component ${component.id} has invalid geometry")
            }
        }
        val termIDs = Registry.terms.map { it.id }
        if (termIDs.toSet().size != termIDs.size) issues.add("duplicate term id")
        if (termIDs.size !in 8..10) issues.add("${termIDs.size} terms, the contract has 8 to 10")
        for (term in Registry.terms) {
            if (Registry.component(term.componentID) == null) {
                issues.add("term ${term.id} names unknown component ${term.componentID}")
            }
        }
        for (mark in unicodeScalars("、。」ーっゃゅょッャュョ")) {
            if (mark !in noBreakBefore) {
                issues.add("kinsoku mark ${mark.toChar()} may start a line")
            }
        }
        for (scalar in unicodeScalars("、あア漢！")) {
            if (!isCJK(scalar)) {
                issues.add("${scalar.toChar()} is not measured as CJK")
            }
        }
        if (Registry.standardScenarios.size != 12) {
            issues.add("${Registry.standardScenarios.size} scenarios, the contract has 12")
        }
        if (Registry.standardAuditCases.size != 16) {
            issues.add("${Registry.standardAuditCases.size} cases, the contract has 16")
        }
        return issues
    }

    // Arithmetic

    /** Rounds up a non-negative quotient. */
    internal fun ceilDiv(numerator: Long, denominator: Long): Long =
        (numerator + denominator - 1L) / denominator
}
