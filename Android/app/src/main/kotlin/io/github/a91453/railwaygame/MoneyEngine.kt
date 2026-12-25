package io.github.a91453.railwaygame

/*
 * Decision 2164 (iOS decisions 36 and 499): reading amounts of money. What
 * was still missing here of GameCore's `Economy/Money.swift`: the amount
 * itself, its order, its sums and its JSON are decision 2119's [Money]
 * (`MultiRegionFareSettlementSpec.kt`), not declared again.
 *
 * iOS multiplies every amount it decodes by the task's `decodingScale`: 1,
 * except while a save from before version 76, whose amounts were dollars, is
 * read at 3 to 1. Here the scale is an argument, so nothing is kept between
 * one read and the next. Change iOS first: the tests read the Swift source.
 */
internal object MoneyEngine {
    /** What an amount is multiplied by as it is read, but for an old save (iOS `Money.decodingScale`). */
    const val DECODING_SCALE: Long = 1L

    /** Reads an amount, times [scale], refusing one the scale would carry past a `Long`. */
    fun fromJson(json: JsonValue, scale: Long = DECODING_SCALE): Money {
        val amount = MultiRegionJson.asLong(json)
        return try {
            Money(Math.multiplyExact(amount, scale))
        } catch (_: ArithmeticException) {
            throw MultiRegionDecodingException("The amount is too large to convert.")
        }
    }

    /** The amount of [key], which must be there (Swift's `decode`). */
    fun required(members: MultiRegionJsonObject, key: String, scale: Long): Money = fromJson(members.value(key), scale)

    /** The amount of [key], or nothing when it is missing or null (Swift's `decodeIfPresent(…) ?? .zero`). */
    fun ifPresent(members: MultiRegionJsonObject, key: String, scale: Long): Money =
        members.optional(key)?.let { fromJson(it, scale) } ?: Money.ZERO

    /** The amount of [key], or nothing when it is missing; a null is refused (Swift's `contains` and `decode`). */
    fun ifContained(members: MultiRegionJsonObject, key: String, scale: Long): Money =
        if (key in members.keys) required(members, key, scale) else Money.ZERO

    /** The amount's JSON, or `null`, which leaves it out, for nothing. */
    fun unlessZero(amount: Money): JsonValue? = if (amount == Money.ZERO) null else amount.toJson()
}
