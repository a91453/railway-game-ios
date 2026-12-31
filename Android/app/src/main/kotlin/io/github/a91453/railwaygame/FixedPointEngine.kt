package io.github.a91453.railwaygame

/*
 * Decision 2166 (Android port of ARCHITECTURE decision 29): the exact integer
 * arithmetic of the track geometry, `Sources/GameCore/Geometry/FixedPoint.swift`,
 * rule for rule and whole. Every result is the same on every platform: nothing
 * here uses floating point.
 *
 * Earlier ports carry the few of these functions they needed
 * (`WorldCoordFixedPoint`, `TrackClearanceFixedPoint`); the tests hold all of
 * them to the same answers. Where Swift traps on an overflow this throws
 * [ArithmeticException]; where it stops on a precondition,
 * [IllegalArgumentException].
 */

/** Exact integer arithmetic (iOS `FixedPoint`). */
internal object FixedPoint {
    /** The largest integer whose square is at most [n], which is not negative, by the binary digit-by-digit method. */
    fun squareRoot(n: Long): Long {
        require(n >= 0) { "squareRoot needs a non-negative value" }
        var remainder = n
        var root = 0L
        var bit = 1L shl 62
        while (bit > remainder) bit = bit shr 2
        while (bit != 0L) {
            // Below 2^63: `root` holds only bits above `bit`, from 2^62 down.
            if (remainder >= root + bit) {
                remainder -= root + bit
                root = (root shr 1) + bit
            } else {
                root = root shr 1
            }
            bit = bit shr 2
        }
        return root
    }

    /**
     * The square root of [n], which is not negative, rounded to the nearest
     * integer. There is never a tie: it rounds up exactly when n > r² + r,
     * where r is the root rounded down.
     */
    fun roundedSquareRoot(n: Long): Long {
        val root = squareRoot(n)
        return if (n - root * root > root) root + 1 else root
    }

    /**
     * `numerator / 2^shift` rounded to the nearest integer, halves up (toward
     * positive infinity), for either sign; `0 < shift < 63`.
     */
    fun roundedShift(numerator: Long, shift: Int): Long {
        require(shift in 1..62) { "roundedShift needs 0 < shift < 63" }
        return Math.addExact(numerator, 1L shl (shift - 1)) shr shift
    }

    /**
     * `numerator / denominator` rounded to the nearest integer, halves up
     * (toward positive infinity), for either sign of the numerator and a
     * positive denominator.
     */
    fun roundedDivision(numerator: Long, denominator: Long): Long {
        require(denominator > 0) { "roundedDivision needs a positive denominator" }
        val doubled = Math.addExact(Math.multiplyExact(2L, numerator), denominator)
        return Math.floorDiv(doubled, Math.multiplyExact(2L, denominator))
    }

    /**
     * `a * b / c` rounded to the nearest integer, halves up, with the product
     * worked out in 128 bits so it never overflows; neither factor is
     * negative, [c] is positive and the result fits in a [Long].
     */
    fun roundedProduct(a: Long, b: Long, c: Long): Long {
        require(a >= 0 && b >= 0 && c > 0) { "roundedProduct needs non-negative factors and a positive divisor" }
        val divisor = c.toULong()
        val product = WideInteger.product(a.toULong(), b.toULong())
        val (quotient, remainder) = WideInteger.divideFullWidth(product.high, product.low, divisor)
        if (quotient > Long.MAX_VALUE.toULong()) throw ArithmeticException("long overflow")
        // Halves up: add one when the remainder is at least half the divisor.
        return Math.addExact(quotient.toLong(), if (remainder >= divisor - remainder) 1L else 0L)
    }

    /** The greatest common divisor of |[a]| and |[b]|, neither `Long.MIN_VALUE`; 0 only when both are 0. */
    fun greatestCommonDivisor(a: Long, b: Long): Long {
        var x = if (a < 0) Math.negateExact(a) else a
        var y = if (b < 0) Math.negateExact(b) else b
        while (y != 0L) {
            val next = x % y
            x = y
            y = next
        }
        return x
    }
}
