package io.github.a91453.railwaygame

/*
 * Decision 2096: iOS decision 1544's rules (`HkFiExtremeOpsEngine.swift`),
 * ported one to one: Hong Kong's typhoon and black rainstorm operations and
 * Finland's extreme cold point-heater and snowplow guard. Every function is
 * pure and works on `Int` alone; division truncates toward zero, as Swift's
 * `/` and Kotlin's `/` both do. Where Swift's `+` or `*` would stop the
 * program on overflow, `Math.addExact` and `Math.multiplyExact` throw.
 */

/** The overall state of a segment's service. */
enum class HkFiExtremeStatusCode(val rawValue: String) {
    NORMAL("normal"),

    /** Slower or sparser, but running (T8, black rainstorm). */
    REDUCED_SERVICE("reducedService"),

    /** T9 or T10: only the tunnels keep a short-formation shuttle. */
    UNDERGROUND_CORE_ONLY("undergroundCoreOnly"),

    /** T9 or T10 on open track: clear the train at this station and run to shelter. */
    SHELTER_WITHDRAWAL("shelterWithdrawal"),

    /** Finland: cold, points or snow degrade the service. */
    WINTER_DEGRADED("winterDegraded"),

    /** Finland: snow too deep to run; wait for the plow. */
    SNOW_STANDBY("snowStandby"),

    /** The readings contradict each other; nothing is decided. */
    REJECTED_SENSOR_CONFLICT("rejectedSensorConflict"),
}

/** Which part of the network the segment's trains may serve. */
enum class HkFiServiceScope(val rawValue: String) {
    FULL_NETWORK("fullNetwork"),
    LIMITED_SERVICE("limitedService"),
    UNDERGROUND_SHUTTLE_ONLY("undergroundShuttleOnly"),
    WITHDRAW_TO_SHELTER("withdrawToShelter"),

    /** Points locked: trains keep to the through road, no change of track. */
    MAIN_LINE_THROUGH_ONLY("mainLineThroughOnly"),
    STANDBY_FOR_SNOWPLOW("standbyForSnowplow"),
    HELD_PENDING_VERIFICATION("heldPendingVerification"),
}

/** Everything the rules noticed, in this order. */
enum class HkFiExtremeFlag(val rawValue: String) {
    T3_STANDBY("t3Standby"),
    T8_REDUCED_SERVICE("t8ReducedService"),
    OPEN_AIR_WITHDRAWAL("openAirWithdrawal"),
    DISCHARGE_AT_CURRENT_STATION("dischargeAtCurrentStation"),
    PROCEED_TO_SHELTER("proceedToShelter"),
    UNDERGROUND_CORE_RETAINED("undergroundCoreRetained"),
    SHORT_FORMATION_SHUTTLE("shortFormationShuttle"),
    BLACK_RAINSTORM("blackRainstorm"),
    FLOODGATE_CLOSURE_ADVISED("floodgateClosureAdvised"),
    LOW_LYING_TUNNEL_SPEED_CAP("lowLyingTunnelSpeedCap"),
    EXTREME_COLD("extremeCold"),
    POINT_HEATER_FAILED("pointHeaterFailed"),
    HEATER_OVERWHELMED("heaterOverwhelmed"),
    POINTS_LOCKED_MAIN_LINE("pointsLockedMainLine"),
    DIVERGING_ROUTE_REFUSED("divergingRouteRefused"),
    POINTS_FROZEN_LIMIT("pointsFrozenLimit"),
    SNOW_OVER_SAFETY_LIMIT("snowOverSafetyLimit"),
    SNOWPLOW_LEADS("snowplowLeads"),
    STANDBY_FOR_SNOWPLOW("standbyForSnowplow"),
    REJECT_INVALID_SIGNAL_CODE("rejectInvalidSignalCode"),
    REJECT_NEGATIVE_READING("rejectNegativeReading"),
    REJECT_TEMPERATURE_OUT_OF_RANGE("rejectTemperatureOutOfRange"),
    REJECT_SNOW_IN_HONG_KONG("rejectSnowInHongKong"),
    REJECT_SIGNAL_OUTSIDE_HONG_KONG("rejectSignalOutsideHongKong"),
    REJECT_SNOW_ABOVE_MELT_POINT("rejectSnowAboveMeltPoint"),
    REJECT_INVALID_LINE_SPEED("rejectInvalidLineSpeed"),
    REJECT_EMPTY_LINE_LENGTH("rejectEmptyLineLength"),
    ;

    /** A reason to refuse the readings. */
    val isRejection: Boolean get() = rawValue.startsWith("reject")
}

/** The engine's answer for one segment. */
data class HkFiExtremeDecisionResult(
    val statusCode: HkFiExtremeStatusCode,
    /** The highest speed allowed on the segment, km/h; 0 when nothing runs. */
    val maxAllowedSpeedKmh: Int,
    val serviceScope: HkFiServiceScope,
    /** The service headway against normal, ‰; 0 when the segment carries no passengers. */
    val headwayMultiplierPermille: Int,
    /** The line's tunnel length as a share of its length, ‰. */
    val undergroundSharePermille: Int,
    /** The line's retained capacity against normal, ‰: retained share × 1000 / headway. */
    val retainedCapacityPermille: Int,
    /** In [HkFiExtremeFlag.entries] order, each once. */
    val flags: List<HkFiExtremeFlag>,
)

object HkFiExtremeOpsEngine {
    private val spec = HkFiExtremeOpsSpec

    /** The reasons to refuse the readings; empty when they hang together. */
    fun rejectionReasons(input: HkFiExtremeOpsInput): List<HkFiExtremeFlag> {
        val reasons = ArrayList<HkFiExtremeFlag>()
        if (input.signalCode !in spec.validSignalCodes) reasons.add(HkFiExtremeFlag.REJECT_INVALID_SIGNAL_CODE)
        val smallest = minOf(
            minOf(input.rainfallMmPerHour, input.stationWaterDepthMm, input.snowDepthCm),
            minOf(input.undergroundLengthM, input.openAirLengthM),
        )
        if (smallest < 0) reasons.add(HkFiExtremeFlag.REJECT_NEGATIVE_READING)
        if (input.tempC !in HkFiExtremeOpsSpec.MIN_PLAUSIBLE_TEMP_C..HkFiExtremeOpsSpec.MAX_PLAUSIBLE_TEMP_C) {
            reasons.add(HkFiExtremeFlag.REJECT_TEMPERATURE_OUT_OF_RANGE)
        }
        if (input.region == HkFiExtremeRegion.HONG_KONG && input.snowDepthCm > 0) {
            reasons.add(HkFiExtremeFlag.REJECT_SNOW_IN_HONG_KONG)
        }
        if (input.region == HkFiExtremeRegion.FINLAND && input.signalCode != 0) {
            reasons.add(HkFiExtremeFlag.REJECT_SIGNAL_OUTSIDE_HONG_KONG)
        }
        if (input.snowDepthCm > 0 && input.tempC >= HkFiExtremeOpsSpec.SNOW_MELT_CONTRADICTION_TEMP_C) {
            reasons.add(HkFiExtremeFlag.REJECT_SNOW_ABOVE_MELT_POINT)
        }
        if (input.lineSpeedKmh !in 1..HkFiExtremeOpsSpec.MAX_LINE_SPEED_KMH) reasons.add(HkFiExtremeFlag.REJECT_INVALID_LINE_SPEED)
        if (Math.addExact(input.undergroundLengthM, input.openAirLengthM) <= 0) reasons.add(HkFiExtremeFlag.REJECT_EMPTY_LINE_LENGTH)
        return reasons
    }

    /** The decision for one segment. */
    fun evaluate(input: HkFiExtremeOpsInput): HkFiExtremeDecisionResult {
        val reasons = rejectionReasons(input)
        if (reasons.isNotEmpty()) {
            return HkFiExtremeDecisionResult(
                statusCode = HkFiExtremeStatusCode.REJECTED_SENSOR_CONFLICT,
                maxAllowedSpeedKmh = 0,
                serviceScope = HkFiServiceScope.HELD_PENDING_VERIFICATION,
                headwayMultiplierPermille = 0,
                undergroundSharePermille = 0,
                retainedCapacityPermille = 0,
                flags = reasons,
            )
        }

        val total = Math.addExact(input.undergroundLengthM, input.openAirLengthM)
        val undergroundShare = Math.multiplyExact(input.undergroundLengthM, HkFiExtremeOpsSpec.PERMILLE_SCALE) / total
        var speed = input.lineSpeedKmh
        var serviceHeadway = HkFiExtremeOpsSpec.NORMAL_HEADWAY_MULTIPLIER_PERMILLE
        var routeSharePermille = HkFiExtremeOpsSpec.PERMILLE_SCALE
        var status = HkFiExtremeStatusCode.NORMAL
        var scope = HkFiServiceScope.FULL_NETWORK
        var carriesPassengers = true
        val flags = HashSet<HkFiExtremeFlag>()
        val openAir = !input.exposure.isUnderground

        when (input.region) {
            HkFiExtremeRegion.HONG_KONG -> {
                // Rule 1: tropical cyclone signals.
                if (input.signalCode == 3) flags.add(HkFiExtremeFlag.T3_STANDBY)
                if (input.signalCode == 8) {
                    flags.add(HkFiExtremeFlag.T8_REDUCED_SERVICE)
                    serviceHeadway = maxOf(serviceHeadway, HkFiExtremeOpsSpec.T8_HEADWAY_MULTIPLIER_PERMILLE)
                    if (input.exposure == HkFiSegmentExposure.SEA_CROSSING_BRIDGE) {
                        speed = minOf(speed, HkFiExtremeOpsSpec.T8_SEA_CROSSING_SPEED_CAP_KMH)
                    } else if (openAir) {
                        speed = minOf(speed, HkFiExtremeOpsSpec.T8_OPEN_AIR_SPEED_CAP_KMH)
                    }
                    status = HkFiExtremeStatusCode.REDUCED_SERVICE
                    scope = HkFiServiceScope.LIMITED_SERVICE
                }
                if (input.signalCode >= 9) {
                    routeSharePermille = undergroundShare
                    val multiplier = if (input.signalCode == 10) {
                        HkFiExtremeOpsSpec.T10_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE
                    } else {
                        HkFiExtremeOpsSpec.T9_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE
                    }
                    serviceHeadway = maxOf(serviceHeadway, multiplier)
                    if (openAir) {
                        flags.add(HkFiExtremeFlag.OPEN_AIR_WITHDRAWAL)
                        flags.add(HkFiExtremeFlag.DISCHARGE_AT_CURRENT_STATION)
                        flags.add(HkFiExtremeFlag.PROCEED_TO_SHELTER)
                        status = HkFiExtremeStatusCode.SHELTER_WITHDRAWAL
                        scope = HkFiServiceScope.WITHDRAW_TO_SHELTER
                        speed = minOf(speed, HkFiExtremeOpsSpec.SHELTER_RUN_SPEED_CAP_KMH)
                        carriesPassengers = false
                    } else {
                        flags.add(HkFiExtremeFlag.UNDERGROUND_CORE_RETAINED)
                        flags.add(HkFiExtremeFlag.SHORT_FORMATION_SHUTTLE)
                        status = HkFiExtremeStatusCode.UNDERGROUND_CORE_ONLY
                        scope = HkFiServiceScope.UNDERGROUND_SHUTTLE_ONLY
                    }
                }
                // Rule 2: black rainstorm and floodgates.
                if (input.rainfallMmPerHour >= HkFiExtremeOpsSpec.BLACK_RAINSTORM_MM_PER_HOUR) {
                    flags.add(HkFiExtremeFlag.BLACK_RAINSTORM)
                    if (input.lowLyingStation && input.stationWaterDepthMm >= HkFiExtremeOpsSpec.FLOOD_ALERT_DEPTH_MM) {
                        flags.add(HkFiExtremeFlag.FLOODGATE_CLOSURE_ADVISED)
                    }
                    serviceHeadway = maxOf(serviceHeadway, HkFiExtremeOpsSpec.BLACK_RAIN_HEADWAY_MULTIPLIER_PERMILLE)
                    if (status != HkFiExtremeStatusCode.SHELTER_WITHDRAWAL) {
                        val lowTunnel = input.exposure == HkFiSegmentExposure.CROSS_HARBOUR_TUNNEL ||
                            (input.exposure == HkFiSegmentExposure.UNDERGROUND_TUNNEL && input.lowLyingStation)
                        if (lowTunnel) {
                            speed = minOf(speed, HkFiExtremeOpsSpec.LOW_LYING_TUNNEL_SPEED_CAP_KMH)
                            flags.add(HkFiExtremeFlag.LOW_LYING_TUNNEL_SPEED_CAP)
                        } else if (openAir) {
                            speed = minOf(speed, HkFiExtremeOpsSpec.BLACK_RAIN_OPEN_AIR_SPEED_CAP_KMH)
                        }
                        if (status == HkFiExtremeStatusCode.NORMAL) {
                            status = HkFiExtremeStatusCode.REDUCED_SERVICE
                            scope = HkFiServiceScope.LIMITED_SERVICE
                        }
                    }
                }
            }
            HkFiExtremeRegion.FINLAND -> {
                // Rule 3: extreme cold, point heaters and snow.
                if (input.tempC <= HkFiExtremeOpsSpec.EXTREME_COLD_TEMP_C) {
                    flags.add(HkFiExtremeFlag.EXTREME_COLD)
                    serviceHeadway = maxOf(serviceHeadway, HkFiExtremeOpsSpec.EXTREME_COLD_HEADWAY_MULTIPLIER_PERMILLE)
                }
                if (openAir) {
                    val snowOver = input.snowDepthCm > HkFiExtremeOpsSpec.SNOW_SAFETY_LIMIT_CM && !input.snowCleared
                    val heaterFailed = !input.pointHeaterOperational
                    val overwhelmed = input.pointHeaterOperational &&
                        input.tempC <= HkFiExtremeOpsSpec.HEATER_OVERWHELMED_TEMP_C && snowOver
                    if (heaterFailed) flags.add(HkFiExtremeFlag.POINT_HEATER_FAILED)
                    if (overwhelmed) flags.add(HkFiExtremeFlag.HEATER_OVERWHELMED)
                    val heaterEffectivelyFailed = heaterFailed || overwhelmed
                    if (heaterEffectivelyFailed && input.tempC < HkFiExtremeOpsSpec.POINT_LOCK_TEMP_C) {
                        flags.add(HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE)
                        scope = HkFiServiceScope.MAIN_LINE_THROUGH_ONLY
                        if (input.divergingRouteRequested) flags.add(HkFiExtremeFlag.DIVERGING_ROUTE_REFUSED)
                        if (input.tempC <= HkFiExtremeOpsSpec.POINT_FREEZE_LIMIT_TEMP_C) {
                            flags.add(HkFiExtremeFlag.POINTS_FROZEN_LIMIT)
                            speed = minOf(speed, HkFiExtremeOpsSpec.FROZEN_POINTS_SPEED_CAP_KMH)
                        }
                    }
                    if (snowOver) {
                        flags.add(HkFiExtremeFlag.SNOW_OVER_SAFETY_LIMIT)
                        if (input.snowDepthCm >= HkFiExtremeOpsSpec.SNOW_STANDBY_LIMIT_CM) {
                            flags.add(HkFiExtremeFlag.STANDBY_FOR_SNOWPLOW)
                            status = HkFiExtremeStatusCode.SNOW_STANDBY
                            scope = HkFiServiceScope.STANDBY_FOR_SNOWPLOW
                            speed = 0
                            routeSharePermille = 0
                            carriesPassengers = false
                        } else {
                            flags.add(HkFiExtremeFlag.SNOWPLOW_LEADS)
                            speed = minOf(speed, HkFiExtremeOpsSpec.SNOW_UNCLEARED_SPEED_CAP_KMH)
                        }
                    }
                }
                if (status == HkFiExtremeStatusCode.NORMAL && flags.isNotEmpty()) status = HkFiExtremeStatusCode.WINTER_DEGRADED
            }
        }

        val capacity = Math.multiplyExact(routeSharePermille, HkFiExtremeOpsSpec.PERMILLE_SCALE) / serviceHeadway
        return HkFiExtremeDecisionResult(
            statusCode = status,
            maxAllowedSpeedKmh = speed,
            serviceScope = scope,
            headwayMultiplierPermille = if (carriesPassengers) serviceHeadway else 0,
            undergroundSharePermille = undergroundShare,
            retainedCapacityPermille = capacity,
            flags = HkFiExtremeFlag.entries.filter { it in flags },
        )
    }

    /** The result as one line of `key=value` words, without the case id. */
    fun canonicalSummary(result: HkFiExtremeDecisionResult): String {
        val flagText = if (result.flags.isEmpty()) "-" else result.flags.joinToString(",") { it.rawValue }
        return "status=${result.statusCode.rawValue} speed=${result.maxAllowedSpeedKmh} " +
            "scope=${result.serviceScope.rawValue} headway=${result.headwayMultiplierPermille} " +
            "underground=${result.undergroundSharePermille} capacity=${result.retainedCapacityPermille} flags=$flagText"
    }

    /** The input's decision as one line. */
    fun canonicalSummary(input: HkFiExtremeOpsInput): String = canonicalSummary(evaluate(input))

    /** A worked case's line: its id, then the summary. */
    fun line(item: HkFiExtremeAuditCase): String = item.id + " " + canonicalSummary(item.input)

    /** The worked cases whose line differs from the registry; empty when all agree. */
    fun auditStandardCases(): List<String> =
        HkFiExtremeOpsSpec.standardAuditCases.mapNotNull { item ->
            val got = line(item)
            if (got == item.expectedLine) null else "${item.id}: expected ${item.expectedLine}, got $got"
        }
}
