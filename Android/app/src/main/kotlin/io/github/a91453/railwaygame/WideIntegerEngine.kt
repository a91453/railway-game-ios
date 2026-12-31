package io.github.a91453.railwaygame

/*
 * Decision 2166 (Android port of ARCHITECTURE decision 33): the non-negative
 * 128-bit integer of `Sources/GameCore/Geometry/WideInteger.swift`, rule for
 * rule, for the few exact computations whose products do not fit in 64 bits.
 *
 * Two unsigned 64-bit words and nothing else. The full-width multiply and
 * divide Swift's standard library has are written out here:
 * `Math.unsignedMultiplyHigh` is newer than the JDK 17 the app is built with
 * and than its lowest Android version.
 *
 * Every operation refuses an overflow or a negative result as Swift traps on
 * it: [IllegalArgumentException] where Swift states a precondition,
 * [ArithmeticException] where its own integer operators trap.
 */

/** A non-negative 128-bit integer, `high * 2^64 + low` (iOS `WideInteger`). */
internal data class WideInteger(val high: ULong, val low: ULong) : Comparable<WideInteger> {
    /** The value, which must fit in a [Long] (iOS `int64`). */
    val long: Long
        get() {
            require(high == 0uL && low <= Long.MAX_VALUE.toULong()) { "WideInteger value does not fit in a Long" }
            return low.toLong()
        }

    override fun compareTo(other: WideInteger): Int =
        if (high != other.high) high.compareTo(other.high) else low.compareTo(other.low)

    operator fun plus(other: WideInteger): WideInteger {
        val sum = low + other.low
        val carry = if (sum < low) 1uL else 0uL
        return WideInteger(addExact(addExact(high, other.high), carry), sum)
    }

    /** `this - other`; [other] must not be greater. */
    operator fun minus(other: WideInteger): WideInteger {
        require(other <= this) { NOT_NEGATIVE }
        val borrow = if (low < other.low) 1uL else 0uL
        return WideInteger(high - other.high - borrow, low - other.low)
    }

    /** The value times [factor], exactly. */
    fun multiplied(factor: ULong): WideInteger {
        val lower = product(low, factor)
        val upper = product(high, factor)
        require(upper.high == 0uL) { "WideInteger multiplication overflows" }
        val sum = upper.low + lower.high
        require(sum >= upper.low) { "WideInteger multiplication overflows" }
        return WideInteger(sum, lower.low)
    }

    /** The value times [factor], which must not be negative, exactly. */
    fun multiplied(factor: Long): WideInteger {
        require(factor >= 0) { NOT_NEGATIVE }
        return multiplied(factor.toULong())
    }

    /** The value divided by [divisor], rounded down, by long division in two 64-bit steps. */
    fun dividedRoundingDown(divisor: ULong): WideInteger {
        require(divisor > 0uL) { "WideInteger division needs a positive divisor" }
        return WideInteger(high / divisor, divideFullWidth(high % divisor, low, divisor).quotient)
    }

    /** The value divided by a positive [divisor], rounded down. */
    fun dividedRoundingDown(divisor: Long): WideInteger {
        require(divisor > 0) { "WideInteger division needs a positive divisor" }
        return dividedRoundingDown(divisor.toULong())
    }

    /** The value times 2^[shift], exactly; `0 <= shift < 64`. */
    fun shiftedLeft(shift: Int): WideInteger {
        require(shift in 0..63) { "WideInteger shifts by 0..<64" }
        if (shift == 0) return this
        require(high shr (64 - shift) == 0uL) { "WideInteger shift overflows" }
        return WideInteger((high shl shift) or (low shr (64 - shift)), low shl shift)
    }

    /** The value divided by 2^[shift], rounded down; `0 <= shift < 64`. */
    fun shiftedRight(shift: Int): WideInteger {
        require(shift in 0..63) { "WideInteger shifts by 0..<64" }
        if (shift == 0) return this
        return WideInteger(high shr shift, (low shr shift) or (high shl (64 - shift)))
    }

    /** The square root rounded down, by the digit-by-digit method: the 128-bit form of [FixedPoint.squareRoot]. */
    fun squareRoot(): ULong {
        var remainder = this
        var root = ZERO
        var bit = WideInteger(1uL shl 62, 0uL)
        while (remainder < bit) bit = bit.shiftedRight(2)
        while (bit != ZERO) {
            val candidate = root + bit
            if (remainder >= candidate) {
                remainder -= candidate
                root = root.shiftedRight(1) + bit
            } else {
                root = root.shiftedRight(1)
            }
            bit = bit.shiftedRight(2)
        }
        check(root.high == 0uL) { "a 128-bit square root fits in 64 bits" }
        return root.low
    }

    /** What [divideFullWidth] gives. */
    data class Division(val quotient: ULong, val remainder: ULong)

    companion object {
        private const val NOT_NEGATIVE = "WideInteger holds non-negative values"
        private const val HALF_MASK = 0xFFFF_FFFFuL

        val ZERO = WideInteger(0uL, 0uL)

        fun of(value: ULong): WideInteger = WideInteger(0uL, value)

        /** [value], which must not be negative. */
        fun of(value: Long): WideInteger {
            require(value >= 0) { NOT_NEGATIVE }
            return of(value.toULong())
        }

        /** `a * b`, exactly. */
        fun product(a: ULong, b: ULong): WideInteger {
            // The signed high word, put right for each factor whose top bit is set.
            val x = a.toLong()
            val y = b.toLong()
            val high = Math.multiplyHigh(x, y) + ((x shr 63) and y) + ((y shr 63) and x)
            return WideInteger(high.toULong(), a * b)
        }

        /** `a * b` for non-negative [a] and [b], exactly. */
        fun product(a: Long, b: Long): WideInteger {
            require(a >= 0 && b >= 0) { NOT_NEGATIVE }
            return product(a.toULong(), b.toULong())
        }

        /**
         * `high * 2^64 + low` divided by [divisor] (Swift's
         * `dividingFullWidth`): the quotient must fit in 64 bits, that is
         * [high] be below [divisor]. Long division by 32-bit digits (Knuth's
         * algorithm D for a two-digit divisor).
         */
        fun divideFullWidth(high: ULong, low: ULong, divisor: ULong): Division {
            if (high >= divisor) throw ArithmeticException(if (divisor == 0uL) "/ by zero" else "the quotient does not fit in 64 bits")
            if (high == 0uL) return Division(low / divisor, low % divisor)
            // Shifted so the divisor's top bit is set, a digit is never guessed more than two too high.
            val shift = divisor.countLeadingZeroBits()
            val d = divisor shl shift
            val upper = if (shift == 0) high else (high shl shift) or (low shr (64 - shift))
            val lower = low shl shift
            val first = digit(upper, lower shr 32, d)
            val second = digit(first.remainder, lower and HALF_MASK, d)
            return Division((first.quotient shl 32) or second.quotient, second.remainder shr shift)
        }

        /** The next 32-bit digit of [remainder], below [d], followed by [next], divided by [d], and what is left. */
        private fun digit(remainder: ULong, next: ULong, d: ULong): Division {
            val dHigh = d shr 32
            val dLow = d and HALF_MASK
            var guess = remainder / dHigh
            var rest = remainder % dHigh
            while (guess > HALF_MASK || guess * dLow > ((rest shl 32) or next)) {
                guess -= 1uL
                rest += dHigh
                if (rest > HALF_MASK) break
            }
            // The true remainder is below `d`, so it is right though the products wrap round.
            return Division(guess, ((remainder shl 32) or next) - guess * d)
        }

        private fun addExact(a: ULong, b: ULong): ULong {
            val sum = a + b
            if (sum < a) throw ArithmeticException("WideInteger overflow")
            return sum
        }
    }
}
