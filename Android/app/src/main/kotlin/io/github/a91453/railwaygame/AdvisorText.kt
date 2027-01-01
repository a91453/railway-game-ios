package io.github.a91453.railwaygame

/**
 * Decision 1720: what the three operations advisors ported from iOS share to
 * write their text: the game's three display languages (iOS `DisplayLanguage`),
 * whole numbers with grouped thousands (iOS `groupedText`) and New Taiwan
 * dollar amounts as iOS writes them (`Money.moneyText`, `Money.compactText`,
 * `TrainRoster.shortMoney`, all in TWD, the only currency Android shows).
 * Pure Kotlin: no Android, no GameCore call, no locale.
 */
enum class AdvisorLanguage {
    ENGLISH,
    TRADITIONAL_CHINESE,
    JAPANESE,
    ;

    /** The text in this language. */
    fun pick(english: String, chinese: String, japanese: String): String = when (this) {
        ENGLISH -> english
        TRADITIONAL_CHINESE -> chinese
        JAPANESE -> japanese
    }
}

/** The map's region (iOS `RailDiscoveryRegion`); `null` where one is asked for means a map outside them. */
enum class AdvisorRailRegion { TAIWAN, KYUSHU, KANSAI, HONG_KONG, ROVANIEMI }

object AdvisorText {
    /** "1,234,567", "-1,428": iOS `groupedText`, ASCII digits, no locale. */
    fun grouped(value: Long): String {
        val digits = if (value == Long.MIN_VALUE) "9223372036854775808" else kotlin.math.abs(value).toString()
        val out = StringBuilder()
        if (value < 0) out.append('-')
        digits.forEachIndexed { index, digit ->
            if (index > 0 && (digits.length - index) % 3 == 0) out.append(',')
            out.append(digit)
        }
        return out.toString()
    }

    fun grouped(value: Int): String = grouped(value.toLong())

    /** TWD cents to whole dollars, half a dollar rounded up (iOS `DisplayCurrency.wholeUnits`, TWD). */
    fun wholeDollars(cents: Long): Long {
        val remainder = cents % 100 + 50
        return cents / 100 + if (remainder >= 100) 1 else if (remainder < 0) -1 else 0
    }

    /** "NT$ 0.55": iOS `Money.centsText(in: .twd)`, dollars and cents exactly. */
    fun centsText(cents: Long): String {
        val magnitude = if (cents == Long.MIN_VALUE) Long.MAX_VALUE else kotlin.math.abs(cents)
        val rest = magnitude % 100
        return "NT$ " + (if (cents < 0) "-" else "") + grouped(magnitude / 100) + "." + (if (rest < 10) "0" else "") + rest
    }

    /** "NT$ 87,488": iOS `Money.moneyText(in: .twd)`. */
    fun moneyText(cents: Long): String = "NT$ " + grouped(wholeDollars(cents))

    /** "NT$120", inside a sentence: iOS `Money.wholeText(in: .twd)`. */
    fun wholeText(cents: Long): String = "NT$" + grouped(wholeDollars(cents))

    /**
     * iOS `Money.decimalText`: `value` with its last `places` digits after a
     * point, thousands grouped, trailing zeros after the point dropped.
     */
    fun decimalText(value: Long, places: Int): String {
        var unit = 1L
        repeat(places) { unit *= 10 }
        var fraction = (value % unit).toString().padStart(places, '0')
        fraction = fraction.trimEnd('0')
        return grouped(value / unit) + if (fraction.isEmpty()) "" else ".$fraction"
    }

    /** iOS `Money.compactText(in:currency: .twd)`: 萬 and 億 in Chinese from NT$ 10,000. */
    fun compactText(cents: Long, language: AdvisorLanguage): String {
        val dollars = wholeDollars(cents)
        val size = kotlin.math.abs(dollars)
        if (language != AdvisorLanguage.TRADITIONAL_CHINESE || size < 10_000) return moneyText(cents)
        val sign = if (dollars < 0) "-" else ""
        val thousands = (size + 500) / 1_000
        val figure = if (thousands < 100_000) {
            decimalText(thousands, 1) + " 萬"
        } else {
            decimalText((size + 500_000) / 1_000_000, 2) + " 億"
        }
        return "NT$ $sign$figure"
    }

    /** iOS `TrainRoster.shortMoney(_:in:currency: .twd)`: "NT$13.4k", "NT$1.3萬". */
    fun shortMoney(cents: Long, language: AdvisorLanguage): String {
        if (language == AdvisorLanguage.TRADITIONAL_CHINESE) {
            val compact = compactText(cents, language).filter { it != ' ' }
            val minus = compact.indexOf('-')
            if (minus < 0) return compact
            return "-" + compact.removeRange(minus, minus + 1)
        }
        val dollars = cents / 100
        val sign = if (dollars < 0) "-" else ""
        val size = kotlin.math.abs(dollars)
        if (size < 1_000) return "${sign}NT$$size"
        if (size < 999_950) return "${sign}NT$${tenths(size, 1_000)}k"
        return "${sign}NT$${tenths(size, 1_000_000)}M"
    }

    /** `value / unit` to one decimal, rounded half up; "12" once it reaches ten. */
    private fun tenths(value: Long, unit: Long): String {
        val scaled = (value * 10 + unit / 2) / unit
        return if (scaled >= 100) "${scaled / 10}" else "${scaled / 10}.${scaled % 10}"
    }
}
