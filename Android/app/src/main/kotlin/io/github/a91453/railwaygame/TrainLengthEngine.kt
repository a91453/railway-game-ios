package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of Phase 4.5 Stage S2 and decision 227): the
 * train car pitch and body length rules of
 * `Sources/GameCore/Railway/TrainLength.swift`, rule for rule.
 *
 * A train's position is the centre of its first car; its length is the
 * distance from its first car's centre to its last car's (`(cars - 1) *
 * carPitch`), 0 for one car. Each built-in train type's real car length is
 * derived from decision 2126's [RollingStockType.carDecimetres] using
 * `TrainTypeSpec.worldUnits(metres:tenths:)`, reusing the existing catalog
 * without duplicating type definitions.
 *
 * Pure values, exact 64-bit integers. Where Swift traps on integer overflow
 * this throws [ArithmeticException]. GameCore stays the one authority for a
 * running game; nothing in the app reads this yet. Change iOS first: the tests
 * lock the Swift source.
 */

/** Train car count limits, car pitch and length rules (`TrainLength.swift`, Stage S2 & decision 227). */
internal object TrainLengthEngine {
    /** Default distance between two cars' centres in world units: 1,024 (16 m, `Train.carLength`). */
    const val CAR_LENGTH: Long = 1_024L

    /** Fewest cars a train may have (`Train.minimumCars`). */
    const val MINIMUM_CARS: Int = 1

    /** Most cars a train may have (`Train.maximumCars`). */
    const val MAXIMUM_CARS: Int = 16

    /** Standard car length in a world with real car lengths: 1,280 (20 m, `Train.realStandardCarLength`). */
    const val REAL_STANDARD_CAR_LENGTH: Long = 1_280L

    /**
     * Converts `metres.tenths` metres into world units (64 per metre), rounded
     * to nearest (`TrainTypeSpec.worldUnits(metres:tenths:)`).
     */
    fun worldUnits(metres: Long, tenths: Long): Long {
        val decimetres = Math.addExact(Math.multiplyExact(metres, 10L), tenths)
        return Math.addExact(Math.multiplyExact(decimetres, WorldCoordinate.UNITS_PER_METRE), 5L) / 10L
    }

    /** Real coupler pitch of [type] in world units (`TrainType.carLength`). */
    fun carLength(type: RollingStockType): Long =
        Math.addExact(Math.multiplyExact(type.carDecimetres.toLong(), WorldCoordinate.UNITS_PER_METRE), 5L) / 10L

    /**
     * How far apart the cars of a train of [type] stand when bought or changed
     * (`Train.carPitch(of:real:)`): its type's real length (or
     * [REAL_STANDARD_CAR_LENGTH] without a type) when [real], else [CAR_LENGTH].
     */
    fun carPitch(of: RollingStockType?, real: Boolean): Long {
        if (!real) return CAR_LENGTH
        return of?.let(::carLength) ?: REAL_STANDARD_CAR_LENGTH
    }

    /**
     * Whether [pitch] is a valid car pitch: [CAR_LENGTH],
     * [REAL_STANDARD_CAR_LENGTH], or one of the built-in train types' lengths
     * (`Train.isCarPitch(_:)`).
     */
    fun isCarPitch(pitch: Long): Boolean =
        pitch == CAR_LENGTH ||
            pitch == REAL_STANDARD_CAR_LENGTH ||
            RollingStockType.entries.any { carLength(it) == pitch }

    /**
     * Train length in world units from first car centre to last car centre:
     * `(cars - 1) * carPitch`, 0 for one car (`Train.length`).
     */
    fun length(cars: Int, carPitch: Long): Long = length(cars.toLong(), carPitch)

    fun length(cars: Long, carPitch: Long): Long =
        Math.multiplyExact(Math.subtractExact(cars, 1L), carPitch)
}
