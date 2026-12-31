package io.github.a91453.railwaygame

/*
 * Decision 2119 (iOS decision 1486, MULTI-REGION-THROUGH-FARE-SETTLEMENT-SPEC):
 * the value types a through journey across the regions of Japan is priced and
 * its takings split in, and the game's fare tables for them.
 *
 * A 1:1 port of GameCore's `MultiRegionFareSettlementSpec.swift`. Pure
 * values: nothing in the game reads them yet and no save holds them. Whole
 * numbers only: distances in tenths of an operating kilometre, amounts in
 * whole yen, rates in thousandths of a yen per tenth of a kilometre.
 *
 * The tables are the game's balance values, shaped like the Japanese railways'
 * published fares; they are not anyone's official fare table and are not kept
 * up to date with one. Regions, portals and the JSON the values are written in
 * are in `MultiRegionDemandODSpec.kt`. Change iOS first: the tests read the
 * Swift sources.
 */

/** An amount of the game's money, in cents (GameCore `Money`). Adding past a `Long` throws, as it traps in Swift. */
internal data class Money(val amount: Long) : Comparable<Money>, MultiRegionEncodable {
    override fun compareTo(other: Money): Int = amount.compareTo(other.amount)

    operator fun plus(other: Money): Money = Money(Math.addExact(amount, other.amount))

    operator fun minus(other: Money): Money = Money(Math.subtractExact(amount, other.amount))

    override fun toJson(): JsonValue = MultiRegionJson.number(amount)

    companion object {
        val ZERO = Money(0L)

        fun fromJson(json: JsonValue): Money = Money(MultiRegionJson.asLong(json))
    }
}

/**
 * A through-service corridor: the operators and regions whose trains run
 * through onto each other's lines on one ticket.
 */
internal data class RailOperatorCorridor(
    /** Its name, `corridor-<lines>`. */
    val id: String,
    /** Its name in Japanese. */
    val nameJa: String,
    val kind: Kind,
    /** The operators whose legs it takes, as [ThroughJourneyLeg.operatorCode]. */
    val operatorCodes: List<String>,
    /** The regions its lines run in. */
    val regions: List<RegionID>,
) : MultiRegionEncodable {
    /** Whether it is a Shinkansen trunk line or a private railway and metro through service. */
    enum class Kind(override val rawValue: String) : MultiRegionRawValue {
        SHINKANSEN_TRUNK("shinkansenTrunk"),
        PRIVATE_THROUGH_SERVICE("privateThroughService"),
    }

    /** Whether every leg of [legs] is run by one of its operators in one of its regions (and there is at least one leg). */
    fun admits(legs: List<ThroughJourneyLeg>): Boolean =
        legs.isNotEmpty() && legs.all { it.operatorCode in operatorCodes && it.region in regions }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.text(id),
        "nameJa" to MultiRegionJson.text(nameJa),
        "kind" to kind.toJson(),
        "operatorCodes" to MultiRegionJson.texts(operatorCodes),
        "regions" to MultiRegionJson.array(regions),
    )

    companion object {
        /** The corridors the game knows, the Shinkansen first. */
        val catalog: List<RailOperatorCorridor> = listOf(
            RailOperatorCorridor(
                id = "corridor-tokaido-sanyo-shinkansen",
                nameJa = "東海道・山陽新幹線",
                kind = Kind.SHINKANSEN_TRUNK,
                operatorCodes = listOf("jr-central", "jr-west"),
                regions = listOf(RegionID.JP_TOKYO, RegionID.JP_NAGOYA, RegionID.JP_KANSAI, RegionID.JP_SANYO, RegionID.FUKUOKA),
            ),
            RailOperatorCorridor(
                id = "corridor-hankyu-kyoto-sakaisuji",
                nameJa = "阪急京都線・大阪メトロ堺筋線",
                kind = Kind.PRIVATE_THROUGH_SERVICE,
                operatorCodes = listOf("hankyu", "osaka-metro"),
                regions = listOf(RegionID.JP_KANSAI),
            ),
            RailOperatorCorridor(
                id = "corridor-midosuji-kita-osaka-kyuko",
                nameJa = "大阪メトロ御堂筋線・北大阪急行",
                kind = Kind.PRIVATE_THROUGH_SERVICE,
                operatorCodes = listOf("osaka-metro", "kita-osaka-kyuko"),
                regions = listOf(RegionID.JP_KANSAI),
            ),
            RailOperatorCorridor(
                id = "corridor-hanshin-namba-kintetsu-nara",
                nameJa = "阪神なんば線・近鉄奈良線",
                kind = Kind.PRIVATE_THROUGH_SERVICE,
                operatorCodes = listOf("hanshin", "kintetsu"),
                regions = listOf(RegionID.JP_KANSAI),
            ),
        )

        fun fromJson(json: JsonValue): RailOperatorCorridor = MultiRegionJsonObject(json).let {
            RailOperatorCorridor(it.text("id"), it.text("nameJa"), it.enum("kind"), it.texts("operatorCodes"), it.enums("regions"))
        }
    }
}

/** The class a passenger rides in, cheapest first. */
internal enum class FareCabinClass(override val rawValue: String) : MultiRegionRawValue {
    /** A local or rapid train: the fare only. */
    LOCAL("local"),

    /** A limited express on a conventional line. */
    LIMITED_EXPRESS("limitedExpress"),

    /** A Shinkansen's non-reserved cars. */
    SHINKANSEN_NON_RESERVED("shinkansenNonReserved"),

    /** A Shinkansen's reserved seats. */
    SHINKANSEN_RESERVED("shinkansenReserved"),

    /** A Shinkansen's Green Car. */
    SHINKANSEN_GREEN("shinkansenGreen"),
    ;

    /** Whether it is a class of a Shinkansen. */
    val isShinkansen: Boolean
        get() = when (this) {
            LOCAL, LIMITED_EXPRESS -> false
            SHINKANSEN_NON_RESERVED, SHINKANSEN_RESERVED, SHINKANSEN_GREEN -> true
        }

    /**
     * Whether a Nozomi or Mizuho charges its supplement in it: only on a
     * reserved or Green seat; its non-reserved cars cost what a Hikari's do.
     */
    val paysNozomiSupplement: Boolean get() = this == SHINKANSEN_RESERVED || this == SHINKANSEN_GREEN
}

/**
 * One step of a distance fare: each tenth of a kilometre from [fromTenthsKm]
 * up to the next step's start costs [milliYenPerTenthKm] thousandths of a yen;
 * the last step has no end.
 */
internal data class DistanceFareBracket(val fromTenthsKm: Long, val milliYenPerTenthKm: Long) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "fromTenthsKm" to MultiRegionJson.number(fromTenthsKm),
        "milliYenPerTenthKm" to MultiRegionJson.number(milliYenPerTenthKm),
    )

    companion object {
        fun fromJson(json: JsonValue): DistanceFareBracket =
            MultiRegionJsonObject(json).let { DistanceFareBracket(it.long("fromTenthsKm"), it.long("milliYenPerTenthKm")) }
    }
}

/**
 * One step of a charge by distance: a trip up to and including [upToTenthsKm]
 * pays [yen]; the last step (`null`) takes every longer trip.
 */
internal data class ExpressSurchargeStep(val upToTenthsKm: Long?, val yen: Long) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "upToTenthsKm" to upToTenthsKm?.let(MultiRegionJson::number),
        "yen" to MultiRegionJson.number(yen),
    )

    companion object {
        fun fromJson(json: JsonValue): ExpressSurchargeStep = MultiRegionJsonObject(json).let {
            ExpressSurchargeStep(it.optional("upToTenthsKm")?.let(MultiRegionJson::asLong), it.long("yen"))
        }
    }
}

/** The game's fare tables for Japan. */
internal data class JapanFareSchedule(
    /**
     * The fare on conventional lines and the private railways' through
     * services: dear for the first kilometres, cheaper the further.
     */
    val conventionalBase: List<DistanceFareBracket>,
    val conventionalMinimumYen: Long,
    /**
     * The fare when the journey rides a Shinkansen: counted through over every
     * leg (the connecting conventional legs too) on the trunk table.
     */
    val shinkansenBase: List<DistanceFareBracket>,
    val shinkansenMinimumYen: Long,
    /** The limited-express charge on a conventional line. */
    val limitedExpress: List<ExpressSurchargeStep>,
    /** The Shinkansen express charge for a non-reserved seat. */
    val shinkansenNonReserved: List<ExpressSurchargeStep>,
    /** What a reserved seat adds to the non-reserved charge. */
    val reservedSeatYen: Long,
    /** The Green Car charge, on top of the non-reserved charge. */
    val green: List<ExpressSurchargeStep>,
    /** The Nozomi and Mizuho supplement on a reserved or Green seat. */
    val nozomiSupplement: List<ExpressSurchargeStep>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "conventionalBase" to MultiRegionJson.array(conventionalBase),
        "conventionalMinimumYen" to MultiRegionJson.number(conventionalMinimumYen),
        "shinkansenBase" to MultiRegionJson.array(shinkansenBase),
        "shinkansenMinimumYen" to MultiRegionJson.number(shinkansenMinimumYen),
        "limitedExpress" to MultiRegionJson.array(limitedExpress),
        "shinkansenNonReserved" to MultiRegionJson.array(shinkansenNonReserved),
        "reservedSeatYen" to MultiRegionJson.number(reservedSeatYen),
        "green" to MultiRegionJson.array(green),
        "nozomiSupplement" to MultiRegionJson.array(nozomiSupplement),
    )

    companion object {
        /** The game's tables (balance values, not an official fare table). */
        val STANDARD = JapanFareSchedule(
            conventionalBase = JapanFareTables.conventionalBase,
            conventionalMinimumYen = JapanFareTables.CONVENTIONAL_MINIMUM_YEN,
            shinkansenBase = JapanFareTables.shinkansenBase,
            shinkansenMinimumYen = JapanFareTables.SHINKANSEN_MINIMUM_YEN,
            limitedExpress = JapanFareTables.limitedExpress,
            shinkansenNonReserved = JapanFareTables.shinkansenNonReserved,
            reservedSeatYen = JapanFareTables.RESERVED_SEAT_YEN,
            green = JapanFareTables.green,
            nozomiSupplement = JapanFareTables.nozomiSupplement,
        )

        fun fromJson(json: JsonValue): JapanFareSchedule = MultiRegionJsonObject(json).let {
            JapanFareSchedule(
                conventionalBase = it.list("conventionalBase", DistanceFareBracket::fromJson),
                conventionalMinimumYen = it.long("conventionalMinimumYen"),
                shinkansenBase = it.list("shinkansenBase", DistanceFareBracket::fromJson),
                shinkansenMinimumYen = it.long("shinkansenMinimumYen"),
                limitedExpress = it.list("limitedExpress", ExpressSurchargeStep::fromJson),
                shinkansenNonReserved = it.list("shinkansenNonReserved", ExpressSurchargeStep::fromJson),
                reservedSeatYen = it.long("reservedSeatYen"),
                green = it.list("green", ExpressSurchargeStep::fromJson),
                nozomiSupplement = it.list("nozomiSupplement", ExpressSurchargeStep::fromJson),
            )
        }
    }
}

/**
 * The game's fare tables for Japan, written out to be read: game balance
 * values shaped like the published fares, not an official or live table.
 */
internal object JapanFareTables {
    /**
     * Conventional and private-railway fare: 2.40 yen a tenth of a kilometre
     * for the first 10 km, 1.90 to 40 km, 1.62 to 300 km, 1.285 to 600 km,
     * 0.705 beyond.
     */
    val conventionalBase: List<DistanceFareBracket> = listOf(
        DistanceFareBracket(fromTenthsKm = 0L, milliYenPerTenthKm = 2_400L),
        DistanceFareBracket(fromTenthsKm = 100L, milliYenPerTenthKm = 1_900L),
        DistanceFareBracket(fromTenthsKm = 400L, milliYenPerTenthKm = 1_620L),
        DistanceFareBracket(fromTenthsKm = 3_000L, milliYenPerTenthKm = 1_285L),
        DistanceFareBracket(fromTenthsKm = 6_000L, milliYenPerTenthKm = 705L),
    )
    const val CONVENTIONAL_MINIMUM_YEN = 150L

    /**
     * Shinkansen connection (trunk) fare, counted through: 1.62 yen a tenth of
     * a kilometre to 300 km, 1.285 to 600 km, 0.705 beyond.
     */
    val shinkansenBase: List<DistanceFareBracket> = listOf(
        DistanceFareBracket(fromTenthsKm = 0L, milliYenPerTenthKm = 1_620L),
        DistanceFareBracket(fromTenthsKm = 3_000L, milliYenPerTenthKm = 1_285L),
        DistanceFareBracket(fromTenthsKm = 6_000L, milliYenPerTenthKm = 705L),
    )
    const val SHINKANSEN_MINIMUM_YEN = 200L

    /** Conventional limited-express charge by distance. */
    val limitedExpress: List<ExpressSurchargeStep> = listOf(
        ExpressSurchargeStep(upToTenthsKm = 500L, yen = 760L),
        ExpressSurchargeStep(upToTenthsKm = 1_000L, yen = 1_150L),
        ExpressSurchargeStep(upToTenthsKm = 1_500L, yen = 1_580L),
        ExpressSurchargeStep(upToTenthsKm = 2_000L, yen = 1_910L),
        ExpressSurchargeStep(upToTenthsKm = 3_000L, yen = 2_240L),
        ExpressSurchargeStep(upToTenthsKm = 4_000L, yen = 2_460L),
        ExpressSurchargeStep(upToTenthsKm = 6_000L, yen = 2_680L),
        ExpressSurchargeStep(upToTenthsKm = null, yen = 2_900L),
    )

    /** Shinkansen non-reserved express charge by distance. */
    val shinkansenNonReserved: List<ExpressSurchargeStep> = listOf(
        ExpressSurchargeStep(upToTenthsKm = 500L, yen = 1_000L),
        ExpressSurchargeStep(upToTenthsKm = 1_000L, yen = 1_500L),
        ExpressSurchargeStep(upToTenthsKm = 1_500L, yen = 2_000L),
        ExpressSurchargeStep(upToTenthsKm = 2_000L, yen = 2_400L),
        ExpressSurchargeStep(upToTenthsKm = 3_000L, yen = 2_800L),
        ExpressSurchargeStep(upToTenthsKm = 4_000L, yen = 3_100L),
        ExpressSurchargeStep(upToTenthsKm = 6_000L, yen = 3_500L),
        ExpressSurchargeStep(upToTenthsKm = 8_000L, yen = 3_900L),
        ExpressSurchargeStep(upToTenthsKm = 10_000L, yen = 4_200L),
        ExpressSurchargeStep(upToTenthsKm = null, yen = 4_500L),
    )

    /** What a reserved seat adds. */
    const val RESERVED_SEAT_YEN = 530L

    /** Green Car charge by distance. */
    val green: List<ExpressSurchargeStep> = listOf(
        ExpressSurchargeStep(upToTenthsKm = 1_000L, yen = 1_300L),
        ExpressSurchargeStep(upToTenthsKm = 2_000L, yen = 2_800L),
        ExpressSurchargeStep(upToTenthsKm = 4_000L, yen = 4_190L),
        ExpressSurchargeStep(upToTenthsKm = 6_000L, yen = 5_400L),
        ExpressSurchargeStep(upToTenthsKm = 8_000L, yen = 6_600L),
        ExpressSurchargeStep(upToTenthsKm = null, yen = 7_790L),
    )

    /** Nozomi and Mizuho supplement by distance, reserved and Green seats. */
    val nozomiSupplement: List<ExpressSurchargeStep> = listOf(
        ExpressSurchargeStep(upToTenthsKm = 2_000L, yen = 210L),
        ExpressSurchargeStep(upToTenthsKm = 4_000L, yen = 320L),
        ExpressSurchargeStep(upToTenthsKm = 6_000L, yen = 530L),
        ExpressSurchargeStep(upToTenthsKm = 8_000L, yen = 750L),
        ExpressSurchargeStep(upToTenthsKm = 10_000L, yen = 860L),
        ExpressSurchargeStep(upToTenthsKm = null, yen = 1_050L),
    )
}

/**
 * One leg of a through journey: the part of it in one region on one
 * operator's line.
 *
 * Its fields are taken as given; [MultiRegionFareSettlementEngine] checks them
 * (a distance above zero, an operator, a region of Japan, a region next to the
 * leg before, no player's train in a region not open to the player) and
 * refuses the journey otherwise.
 */
internal data class ThroughJourneyLeg(
    val region: RegionID,
    /** The operator running it (`jr-central`, `hankyu`), not empty. */
    val operatorCode: String,
    /** Its operating distance in tenths of a kilometre, above zero. */
    val distanceTenthsKm: Long,
    /** Whether the player's company runs it. */
    val isPlayerOperated: Boolean,
    /** Whether its region is open to the player. */
    val isUnlockedRegion: Boolean,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "region" to region.toJson(),
        "operatorCode" to MultiRegionJson.text(operatorCode),
        "distanceTenthsKm" to MultiRegionJson.number(distanceTenthsKm),
        "isPlayerOperated" to JsonValue.Bool(isPlayerOperated),
        "isUnlockedRegion" to JsonValue.Bool(isUnlockedRegion),
    )

    companion object {
        fun fromJson(json: JsonValue): ThroughJourneyLeg = MultiRegionJsonObject(json).let {
            ThroughJourneyLeg(
                region = it.enum("region"),
                operatorCode = it.text("operatorCode"),
                distanceTenthsKm = it.long("distanceTenthsKm"),
                isPlayerOperated = it.bool("isPlayerOperated"),
                isUnlockedRegion = it.bool("isUnlockedRegion"),
            )
        }
    }
}

/** What a ticket costs, part by part, in whole yen. */
internal data class FareBreakdown(
    val distanceTenthsKm: Long,
    val cabin: FareCabinClass,
    val isNozomiClass: Boolean,
    /** The fare by distance. */
    val baseFareYen: Long,
    /** The limited-express or Shinkansen charge, with the reserved seat. */
    val expressYen: Long,
    /** The Green Car charge. */
    val greenYen: Long,
    /** The Nozomi and Mizuho supplement. */
    val nozomiSupplementYen: Long,
    /** All of it. */
    val totalYen: Long,
) : MultiRegionEncodable {
    /** Everything but the fare by distance. */
    val surchargeYen: Long get() = Math.subtractExact(totalYen, baseFareYen)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "distanceTenthsKm" to MultiRegionJson.number(distanceTenthsKm),
        "cabin" to cabin.toJson(),
        "isNozomiClass" to JsonValue.Bool(isNozomiClass),
        "baseFareYen" to MultiRegionJson.number(baseFareYen),
        "expressYen" to MultiRegionJson.number(expressYen),
        "greenYen" to MultiRegionJson.number(greenYen),
        "nozomiSupplementYen" to MultiRegionJson.number(nozomiSupplementYen),
        "totalYen" to MultiRegionJson.number(totalYen),
    )

    companion object {
        fun fromJson(json: JsonValue): FareBreakdown = MultiRegionJsonObject(json).let {
            FareBreakdown(
                distanceTenthsKm = it.long("distanceTenthsKm"),
                cabin = it.enum("cabin"),
                isNozomiClass = it.bool("isNozomiClass"),
                baseFareYen = it.long("baseFareYen"),
                expressYen = it.long("expressYen"),
                greenYen = it.long("greenYen"),
                nozomiSupplementYen = it.long("nozomiSupplementYen"),
                totalYen = it.long("totalYen"),
            )
        }
    }
}

/** Whose books a leg's share goes into. */
internal enum class LegRevenueKind(override val rawValue: String) : MultiRegionRawValue {
    /** The player's company ran it in a region open to the player. */
    PLAYER_REVENUE("playerRevenue"),

    /** Another operator ran it in a region open to the player. */
    PARTNER_OPERATOR_REVENUE("partnerOperatorRevenue"),

    /** Its region is not open to the player: a partner's takings, kept out of the player's cash. */
    EXTERNAL_PARTNER_REVENUE("externalPartnerRevenue"),
}

/** One leg's share of a through journey's takings. */
internal data class LegRevenueAllocation(
    /** The leg's place in the journey, from 0. */
    val legIndex: Int,
    val region: RegionID,
    val operatorCode: String,
    val distanceTenthsKm: Long,
    /** Its share of the fare by distance. */
    val baseFareYen: Long,
    /** Its share of the charges. */
    val surchargeYen: Long,
    /** Both. */
    val totalYen: Long,
    val kind: LegRevenueKind,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "legIndex" to MultiRegionJson.number(legIndex.toLong()),
        "region" to region.toJson(),
        "operatorCode" to MultiRegionJson.text(operatorCode),
        "distanceTenthsKm" to MultiRegionJson.number(distanceTenthsKm),
        "baseFareYen" to MultiRegionJson.number(baseFareYen),
        "surchargeYen" to MultiRegionJson.number(surchargeYen),
        "totalYen" to MultiRegionJson.number(totalYen),
        "kind" to kind.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): LegRevenueAllocation = MultiRegionJsonObject(json).let {
            LegRevenueAllocation(
                legIndex = it.int("legIndex"),
                region = it.enum("region"),
                operatorCode = it.text("operatorCode"),
                distanceTenthsKm = it.long("distanceTenthsKm"),
                baseFareYen = it.long("baseFareYen"),
                surchargeYen = it.long("surchargeYen"),
                totalYen = it.long("totalYen"),
                kind = it.enum("kind"),
            )
        }
    }
}

/**
 * A through journey's ticket and how its takings split among its legs. The
 * legs' shares add up to [fare]'s total to the yen, and so do the three kinds'
 * sums.
 */
internal data class ThroughFareSettlementResult(
    /** The ticket, priced over the whole journey's distance. */
    val fare: FareBreakdown,
    /** Each leg's share, in the legs' order. */
    val allocations: List<LegRevenueAllocation>,
    /** The corridor in [RailOperatorCorridor.catalog] that takes every leg, `null` when none does. */
    val corridorID: String?,
    val playerRevenueYen: Long,
    val partnerOperatorRevenueYen: Long,
    val externalPartnerRevenueYen: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "fare" to fare.toJson(),
        "allocations" to MultiRegionJson.array(allocations),
        "corridorID" to corridorID?.let(MultiRegionJson::text),
        "playerRevenueYen" to MultiRegionJson.number(playerRevenueYen),
        "partnerOperatorRevenueYen" to MultiRegionJson.number(partnerOperatorRevenueYen),
        "externalPartnerRevenueYen" to MultiRegionJson.number(externalPartnerRevenueYen),
    )

    companion object {
        fun fromJson(json: JsonValue): ThroughFareSettlementResult = MultiRegionJsonObject(json).let {
            ThroughFareSettlementResult(
                fare = FareBreakdown.fromJson(it.value("fare")),
                allocations = it.list("allocations", LegRevenueAllocation::fromJson),
                corridorID = it.optional("corridorID")?.let(MultiRegionJson::asText),
                playerRevenueYen = it.long("playerRevenueYen"),
                partnerOperatorRevenueYen = it.long("partnerOperatorRevenueYen"),
                externalPartnerRevenueYen = it.long("externalPartnerRevenueYen"),
            )
        }
    }
}

/** One ride on a pass: how far it went in which region. */
internal data class RailPassRide(
    val region: RegionID,
    /** Above zero, in tenths of a kilometre. */
    val distanceTenthsKm: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue =
        MultiRegionJson.obj("region" to region.toJson(), "distanceTenthsKm" to MultiRegionJson.number(distanceTenthsKm))

    companion object {
        fun fromJson(json: JsonValue): RailPassRide =
            MultiRegionJsonObject(json).let { RailPassRide(it.enum("region"), it.long("distanceTenthsKm")) }
    }
}

/** A pass the game sells: its price and where it is good. */
internal data class RailPassProduct(
    val id: String,
    val nameJa: String,
    val priceYen: Long,
    /** The region it is sold in, whose books keep it when it is not ridden. */
    val issuingRegion: RegionID,
    /** The regions it is good in, [issuingRegion] among them. */
    val coveredRegions: List<RegionID>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.text(id),
        "nameJa" to MultiRegionJson.text(nameJa),
        "priceYen" to MultiRegionJson.number(priceYen),
        "issuingRegion" to issuingRegion.toJson(),
        "coveredRegions" to MultiRegionJson.array(coveredRegions),
    )

    companion object {
        /** A day of the Kansai region's lines (game balance value). */
        val kansaiAreaDayPass = RailPassProduct(
            id = "pass-kansai-area-day",
            nameJa = "関西エリア1日乗車券",
            priceYen = 2_800L,
            issuingRegion = RegionID.JP_KANSAI,
            coveredRegions = listOf(RegionID.JP_KANSAI),
        )

        /** The Tokaido and Sanyo Shinkansen from Tokyo to Hakata (game balance value). */
        val tokaidoSanyoCorridorPass = RailPassProduct(
            id = "pass-tokaido-sanyo-corridor",
            nameJa = "東海道・山陽新幹線周遊パス",
            priceYen = 47_000L,
            issuingRegion = RegionID.JP_TOKYO,
            coveredRegions = listOf(RegionID.JP_TOKYO, RegionID.JP_NAGOYA, RegionID.JP_KANSAI, RegionID.JP_SANYO, RegionID.FUKUOKA),
        )

        /** The passes the game knows. */
        val catalog: List<RailPassProduct> = listOf(kansaiAreaDayPass, tokaidoSanyoCorridorPass)

        fun fromJson(json: JsonValue): RailPassProduct = MultiRegionJsonObject(json).let {
            RailPassProduct(it.text("id"), it.text("nameJa"), it.long("priceYen"), it.enum("issuingRegion"), it.enums("coveredRegions"))
        }
    }
}

/** One region's share of a pass. */
internal data class RegionPassShare(
    val region: RegionID,
    /** The distance ridden there on the pass, `0` for the issuing region when nothing was ridden. */
    val distanceTenthsKm: Long,
    val yen: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "region" to region.toJson(),
        "distanceTenthsKm" to MultiRegionJson.number(distanceTenthsKm),
        "yen" to MultiRegionJson.number(yen),
    )

    companion object {
        fun fromJson(json: JsonValue): RegionPassShare =
            MultiRegionJsonObject(json).let { RegionPassShare(it.enum("region"), it.long("distanceTenthsKm"), it.long("yen")) }
    }
}

/**
 * How a pass's price splits among the regions ridden on it, in the order of
 * [RegionID]; the shares add up to the price to the yen.
 */
internal data class RailPassAllocationResult(
    val passPriceYen: Long,
    val issuingRegion: RegionID,
    val shares: List<RegionPassShare>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "passPriceYen" to MultiRegionJson.number(passPriceYen),
        "issuingRegion" to issuingRegion.toJson(),
        "shares" to MultiRegionJson.array(shares),
    )

    companion object {
        fun fromJson(json: JsonValue): RailPassAllocationResult = MultiRegionJsonObject(json).let {
            RailPassAllocationResult(it.long("passPriceYen"), it.enum("issuingRegion"), it.list("shares", RegionPassShare::fromJson))
        }
    }
}

/** Why a fare or a split was refused. */
internal sealed class FareSettlementError(
    /** The iOS case's name. */
    val code: String,
) : MultiRegionEncodable {
    /** A distance of zero or less. */
    data object InvalidDistance : FareSettlementError("invalidDistance")

    /** Longer than [MultiRegionFareSettlementEngine.MAXIMUM_DISTANCE_TENTHS_KM]. */
    data object DistanceTooLong : FareSettlementError("distanceTooLong")

    /** A Nozomi or Mizuho asked of a class that is not a Shinkansen's. */
    data object NozomiClassRequiresShinkansen : FareSettlementError("nozomiClassRequiresShinkansen")

    data object NoLegs : FareSettlementError("noLegs")

    /** More than [MultiRegionFareSettlementEngine.MAXIMUM_LEGS]. */
    data object TooManyLegs : FareSettlementError("tooManyLegs")

    data class InvalidLegDistance(val legIndex: Int) : FareSettlementError("invalidLegDistance")

    data class EmptyOperatorCode(val legIndex: Int) : FareSettlementError("emptyOperatorCode")

    data class RegionOutsideJapan(val legIndex: Int) : FareSettlementError("regionOutsideJapan")

    /** The leg's region is neither its predecessor's nor joined to it by a portal ([BorderPortalCatalog]). */
    data class RegionsNotAdjacent(val legIndex: Int) : FareSettlementError("regionsNotAdjacent")

    /** The player's train in a region not open to the player. */
    data class PlayerOperatedInLockedRegion(val legIndex: Int) : FareSettlementError("playerOperatedInLockedRegion")

    /** A pass price below zero or above [MultiRegionFareSettlementEngine.MAXIMUM_PASS_PRICE_YEN]. */
    data object InvalidPassPrice : FareSettlementError("invalidPassPrice")

    data object IssuingRegionOutsideJapan : FareSettlementError("issuingRegionOutsideJapan")

    data class InvalidRideDistance(val rideIndex: Int) : FareSettlementError("invalidRideDistance")

    data class RideRegionOutsideJapan(val rideIndex: Int) : FareSettlementError("rideRegionOutsideJapan")

    /** A ride in a region the pass is not good in. */
    data class RideOutsidePassArea(val rideIndex: Int) : FareSettlementError("rideOutsidePassArea")

    /** The schedule's tables fail [validateBrackets]. */
    data object InvalidFareTables : FareSettlementError("invalidFareTables")

    /** A sum or product would pass a `Long`. */
    data object ArithmeticOverflow : FareSettlementError("arithmeticOverflow")

    /** One key, the case's name, over the values it carries, as Swift writes an enum. */
    override fun toJson(): JsonValue {
        val carried = when (this) {
            is InvalidLegDistance -> "legIndex" to legIndex
            is EmptyOperatorCode -> "legIndex" to legIndex
            is RegionOutsideJapan -> "legIndex" to legIndex
            is RegionsNotAdjacent -> "legIndex" to legIndex
            is PlayerOperatedInLockedRegion -> "legIndex" to legIndex
            is InvalidRideDistance -> "rideIndex" to rideIndex
            is RideRegionOutsideJapan -> "rideIndex" to rideIndex
            is RideOutsidePassArea -> "rideIndex" to rideIndex
            InvalidDistance, DistanceTooLong, NozomiClassRequiresShinkansen, NoLegs, TooManyLegs, InvalidPassPrice,
            IssuingRegionOutsideJapan, InvalidFareTables, ArithmeticOverflow,
            -> null
        }
        val values = carried?.let { (key, index) -> MultiRegionJson.obj(key to MultiRegionJson.number(index.toLong())) }
        return MultiRegionJson.obj(code to (values ?: MultiRegionJson.obj()))
    }

    companion object {
        fun fromJson(json: JsonValue): FareSettlementError {
            val members = MultiRegionJsonObject(json)
            val code = members.keys.singleOrNull() ?: throw MultiRegionDecodingException("An error has one name.")
            val carried = MultiRegionJsonObject(members.value(code))
            return when (code) {
                "invalidDistance" -> InvalidDistance
                "distanceTooLong" -> DistanceTooLong
                "nozomiClassRequiresShinkansen" -> NozomiClassRequiresShinkansen
                "noLegs" -> NoLegs
                "tooManyLegs" -> TooManyLegs
                "invalidLegDistance" -> InvalidLegDistance(carried.int("legIndex"))
                "emptyOperatorCode" -> EmptyOperatorCode(carried.int("legIndex"))
                "regionOutsideJapan" -> RegionOutsideJapan(carried.int("legIndex"))
                "regionsNotAdjacent" -> RegionsNotAdjacent(carried.int("legIndex"))
                "playerOperatedInLockedRegion" -> PlayerOperatedInLockedRegion(carried.int("legIndex"))
                "invalidPassPrice" -> InvalidPassPrice
                "issuingRegionOutsideJapan" -> IssuingRegionOutsideJapan
                "invalidRideDistance" -> InvalidRideDistance(carried.int("rideIndex"))
                "rideRegionOutsideJapan" -> RideRegionOutsideJapan(carried.int("rideIndex"))
                "rideOutsidePassArea" -> RideOutsidePassArea(carried.int("rideIndex"))
                "invalidFareTables" -> InvalidFareTables
                "arithmeticOverflow" -> ArithmeticOverflow
                else -> throw MultiRegionDecodingException("\"$code\" is not a fare settlement error.")
            }
        }
    }
}

/** What the engine answers: a value, or why it was refused (Swift's `Result`). */
internal sealed interface FareSettlementOutcome<out T> {
    data class Success<T>(val value: T) : FareSettlementOutcome<T>

    data class Failure(val error: FareSettlementError) : FareSettlementOutcome<Nothing>

    /** The value, `null` when it was refused. */
    fun getOrNull(): T? = (this as? Success<T>)?.value

    /** Why it was refused, `null` when it was not. */
    fun errorOrNull(): FareSettlementError? = (this as? Failure)?.error
}

/** What is wrong with a table of a [JapanFareSchedule]. */
internal data class FareTableIssue(
    /** The table's iOS name (`conventionalBase`, `reservedSeatYen`). */
    val table: String,
    /** The row, from 0; `0` for a whole-table problem. */
    val index: Int,
    val problem: Problem,
) : MultiRegionEncodable {
    enum class Problem(override val rawValue: String) : MultiRegionRawValue {
        EMPTY_TABLE("emptyTable"),
        FIRST_BRACKET_NOT_AT_ZERO("firstBracketNotAtZero"),
        BOUNDS_NOT_INCREASING("boundsNotIncreasing"),
        NEGATIVE_RATE("negativeRate"),
        RATE_INCREASES_WITH_DISTANCE("rateIncreasesWithDistance"),
        OPEN_END_NOT_LAST("openEndNotLast"),
        MISSING_OPEN_END("missingOpenEnd"),
        CHARGE_DECREASES_WITH_DISTANCE("chargeDecreasesWithDistance"),
        NEGATIVE_AMOUNT("negativeAmount"),
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "table" to MultiRegionJson.text(table),
        "index" to MultiRegionJson.number(index.toLong()),
        "problem" to problem.toJson(),
    )

    companion object {
        fun fromJson(json: JsonValue): FareTableIssue =
            MultiRegionJsonObject(json).let { FareTableIssue(it.text("table"), it.int("index"), it.enum("problem")) }
    }
}
