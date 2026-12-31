package io.github.a91453.railwaygame

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs

/*
 * Decision 2110: the Android 1:1 port of iOS decision 1390
 * (`Sources/GamePresentation/RealLineQuadBindingPlanner.swift`,
 * QUAD-TRACK-PHASE2B-A5-BINDING-PLANNER): which of a four-track corridor's
 * tracks is which, stretch by stretch and station by station, as one plain
 * value a later save can carry and check.
 *
 * Reads decision 1358's station table (`tools/kansai-map/quad_jrwest_a.json`)
 * into a [QuadBindingPlan]: each stretch's slots (their index across the way,
 * role, way of running, range along the corridor and the group they share a
 * side with), each station's own tracks (the six of Takatsuki and Ashiya, the
 * five of Koshien-guchi and Kobe), and each platform face with the rule for
 * boarding at it. [QuadBindingPlanValidator] refuses a plan whose slots,
 * ranges, faces or groups contradict one another, and
 * [QuadBindingPlan.planDigest] (FNV-1a, 64 bits, over the plan's fields in a
 * fixed order) gives the same number on every platform, whatever key order
 * JSON used.
 *
 * Pure Kotlin, zero `org.json` (reuses [StyleJson] from
 * `TrainMapStyleRewriter.kt`), zero GameCore coupling. Change iOS first:
 * `RealLineQuadBindingPlannerTest` reads the Swift source and holds every
 * constant, enum, struct field, and source hash lock to it.
 */

/** A four-track corridor's binding plan (iOS decision 1390). */
internal data class QuadBindingPlan(
    val realLineID: String,
    val layoutVersion: String,
    val arrangement: Arrangement,
    val expressSide: ExpressSide,
    /** The four main tracks between stations, slot 0 first. */
    val lineOrder: List<SlotRole>,
    val segments: List<SegmentPlan>,
    val stations: List<StationPlan>,
    val faces: List<FacePlan>,
) {
    /** The lane a slot's trains keep to. Raw values match GameCore's `RunLane`. */
    enum class Lane(val rawValue: String) {
        LOCAL("local"),
        EXPRESS("express"),
        ;

        companion object {
            fun fromRaw(raw: String): Lane? = entries.firstOrNull { it.rawValue == raw }
        }
    }

    /** How the four tracks are shared out (`TrackArrangement`). */
    enum class Arrangement(val rawValue: String) {
        DIRECTIONAL("directional"),
        BY_LINE("byLine"),
        ;

        companion object {
            fun fromRaw(raw: String): Arrangement? = entries.firstOrNull { it.rawValue == raw }
        }
    }

    /** Which pair the fast trains run on (`ExpressSide`). */
    enum class ExpressSide(val rawValue: String) {
        OUTER("outer"),
        INNER("inner"),
        ;

        companion object {
            fun fromRaw(raw: String): ExpressSide? = entries.firstOrNull { it.rawValue == raw }
        }
    }

    /** What a track is for. */
    enum class SlotKind(val rawValue: String) {
        MAIN("main"),
        STOPPING_BRANCH("stoppingBranch"),
        PASSING_LOOP("passingLoop"),
        TURNBACK("turnback"),
        DEPOT_LEAD("depotLead"),
        ;

        companion object {
            fun fromRaw(raw: String): SlotKind? = entries.firstOrNull { it.rawValue == raw }
        }
    }

    /** A track by the station table's key (`trackRoles`). */
    enum class SlotRole(val rawValue: String) {
        ED("ED"),
        LD("LD"),
        LU("LU"),
        EU("EU"),
        ED_STOP("ED_STOP"),
        EU_STOP("EU_STOP"),
        LD_LOOP("LD_LOOP"),
        LU_LOOP("LU_LOOP"),
        ED_LOOP("ED_LOOP"),
        EU_LOOP("EU_LOOP"),
        TURNBACK_U("TURNBACK_U"),
        TURNBACK_D("TURNBACK_D"),
        DEPOT_L("DEPOT_L"),
        ;

        /** The main track it leaves and rejoins (itself for a main track). */
        val main: SlotRole
            get() = when (this) {
                ED, ED_STOP, ED_LOOP -> ED
                EU, EU_STOP, EU_LOOP -> EU
                LD, LD_LOOP, TURNBACK_D, DEPOT_L -> LD
                LU, LU_LOOP, TURNBACK_U -> LU
            }

        val lane: Lane
            get() = if (main == ED || main == EU) Lane.EXPRESS else Lane.LOCAL

        /**
         * Whether its trains run up the corridor (toward its last station,
         * Kobe): the table's direction `D`.
         */
        val up: Boolean
            get() = main == ED || main == LD

        val kind: SlotKind
            get() = when (this) {
                ED, LD, LU, EU -> SlotKind.MAIN
                ED_STOP, EU_STOP -> SlotKind.STOPPING_BRANCH
                LD_LOOP, LU_LOOP, ED_LOOP, EU_LOOP -> SlotKind.PASSING_LOOP
                TURNBACK_U, TURNBACK_D -> SlotKind.TURNBACK
                DEPOT_L -> SlotKind.DEPOT_LEAD
            }

        /**
         * The group of tracks it shares a side of the way with: by direction
         * on a directional line, by line on one by line.
         */
        fun supportGroup(arrangement: Arrangement): String = when (arrangement) {
            Arrangement.DIRECTIONAL -> if (up) "D" else "U"
            Arrangement.BY_LINE -> if (lane == Lane.EXPRESS) "E" else "L"
        }

        companion object {
            fun fromRaw(raw: String): SlotRole? = entries.firstOrNull { it.rawValue == raw }

            /**
             * The orders the four main tracks may stand in, from the left of
             * the corridor's way (slot 0) to its right, as `QuadTrackOrder`
             * lists them.
             */
            fun lineOrders(arrangement: Arrangement, express: ExpressSide): List<List<SlotRole>> =
                when (arrangement) {
                    Arrangement.DIRECTIONAL -> when (express) {
                        ExpressSide.OUTER -> listOf(listOf(ED, LD, LU, EU))
                        ExpressSide.INNER -> listOf(listOf(LD, ED, EU, LU))
                    }
                    Arrangement.BY_LINE -> listOf(
                        listOf(ED, EU, LD, LU),
                        listOf(LD, LU, ED, EU),
                    )
                }
        }
    }

    /** Whether passengers board at a face. */
    enum class BoardRule(val rawValue: String) {
        /** All day. */
        OPEN("open"),

        /** Never: no platform, a fence, or a use not yet verified. */
        CLOSED("closed"),

        /** At the peaks only, never as the daytime rule. */
        PEAK_ONLY("peakOnly"),
        ;

        companion object {
            fun fromRaw(raw: String): BoardRule? = entries.firstOrNull { it.rawValue == raw }

            /**
             * The station table's `boardRule`: `unverified` boards no one until
             * it is checked (decision 1358).
             */
            fun fromTable(table: String): BoardRule? = when (table) {
                "open" -> OPEN
                "peak_only" -> PEAK_ONLY
                "closed", "unverified" -> CLOSED
                else -> null
            }
        }
    }

    /** A stretch of the corridor, in millimetres from its first station. */
    data class CorridorRange(
        val startMillimetres: Long,
        val endMillimetres: Long,
    ) {
        /** `start` in world units, rounded down; `null` past 64-bit integer range. */
        val startWorldUnits: Long? get() = worldUnits(startMillimetres)
        val endWorldUnits: Long? get() = worldUnits(endMillimetres)

        /** Whether [other] lies within it. */
        fun contains(other: CorridorRange): Boolean =
            startMillimetres <= other.startMillimetres && other.endMillimetres <= endMillimetres

        companion object {
            fun worldUnits(millimetres: Long): Long? {
                val product = try {
                    Math.multiplyExact(millimetres, UNITS_PER_METRE)
                } catch (_: ArithmeticException) {
                    return null
                }
                val quotient = product / 1_000L
                val remainder = product % 1_000L
                return if (remainder < 0L) quotient - 1L else quotient
            }
        }
    }

    /** One track of a stretch. */
    data class SlotPlan(
        /** Its place across the way, from the left (0). */
        val slotIndex: Int,
        val role: SlotRole,
        /** Whether its trains run against the corridor's way (toward its first station). */
        val reversed: Boolean,
        val corridorRange: CorridorRange,
        val supportGroup: String,
    )

    /** The tracks between two neighbouring stations. */
    data class SegmentPlan(
        val segmentID: String,
        val fromCode: String,
        val toCode: String,
        val arrangement: Arrangement,
        val expressSide: ExpressSide,
        val corridorGroup: String,
        val corridorRange: CorridorRange,
        val slotCount: Int,
        val slots: List<SlotPlan>,
    )

    /** One track at a station. */
    data class StationSlotPlan(
        val slotIndex: Int,
        val role: SlotRole,
        val reversed: Boolean,
        val supportGroup: String,
        /** The slot of the stretches' main track it leaves and rejoins. */
        val lineSlot: Int,
        /**
         * A main track the stopping trains leave for a branch of their own
         * (Ashiya's ED and EU): it has no platform.
         */
        val throughOnly: Boolean,
    )

    /** A station's tracks. */
    data class StationPlan(
        val code: String,
        val stationName: String,
        val positionMillimetres: Long,
        val sectionCode: String,
        val slotCount: Int,
        val slots: List<StationSlotPlan>,
    )

    /** A platform face, by its station's name and the station slot it stands beside. */
    data class FacePlan(
        val stationName: String,
        val faceID: String,
        val slotIndex: Int,
        val boardRule: BoardRule,
        val islandID: String,
        val maxCars: Int,
        /** Whether it is a stop of the daytime timetable. */
        val daytimeBoarding: Boolean,
    )

    // Digest

    /**
     * FNV-1a, 64 bits, over every field in a fixed order with each string's
     * length before it: the same plan gives the same number on every platform
     * and run, whatever its JSON's key order.
     */
    val planDigest: ULong
        get() {
            val hash = QuadPlanHasher()
            hash.string("QuadBindingPlan")
            hash.int(FORMAT_VERSION)
            hash.string(realLineID)
            hash.string(layoutVersion)
            hash.string(arrangement.rawValue)
            hash.string(expressSide.rawValue)
            hash.int(lineOrder.size)
            for (role in lineOrder) hash.string(role.rawValue)
            hash.int(segments.size)
            for (segment in segments) {
                hash.string(segment.segmentID)
                hash.string(segment.fromCode)
                hash.string(segment.toCode)
                hash.string(segment.arrangement.rawValue)
                hash.string(segment.expressSide.rawValue)
                hash.string(segment.corridorGroup)
                hash.range(segment.corridorRange)
                hash.int(segment.slotCount)
                hash.int(segment.slots.size)
                for (slot in segment.slots) {
                    hash.int(slot.slotIndex)
                    hash.string(slot.role.rawValue)
                    hash.bool(slot.reversed)
                    hash.range(slot.corridorRange)
                    hash.string(slot.supportGroup)
                }
            }
            hash.int(stations.size)
            for (station in stations) {
                hash.string(station.code)
                hash.string(station.stationName)
                hash.int(station.positionMillimetres)
                hash.string(station.sectionCode)
                hash.int(station.slotCount)
                hash.int(station.slots.size)
                for (slot in station.slots) {
                    hash.int(slot.slotIndex)
                    hash.string(slot.role.rawValue)
                    hash.bool(slot.reversed)
                    hash.string(slot.supportGroup)
                    hash.int(slot.lineSlot)
                    hash.bool(slot.throughOnly)
                }
            }
            hash.int(faces.size)
            for (face in faces) {
                hash.string(face.stationName)
                hash.string(face.faceID)
                hash.int(face.slotIndex)
                hash.string(face.boardRule.rawValue)
                hash.string(face.islandID)
                hash.int(face.maxCars)
                hash.bool(face.daytimeBoarding)
            }
            return hash.value
        }

    /** [planDigest] as sixteen hexadecimal digits. */
    val planDigestHex: String
        get() = planDigest.toString(16).padStart(16, '0')

    /** Serialises this plan as JSON via [StyleJson], optionally sorting object keys. */
    fun encodeToJson(sortedKeys: Boolean = false): String {
        fun obj(vararg entries: Pair<String, Any?>): Map<String, Any?> {
            val map = LinkedHashMap<String, Any?>(entries.size)
            val ordered = if (sortedKeys) entries.sortedBy { it.first } else entries.toList()
            for ((k, v) in ordered) map[k] = v
            return map
        }

        fun rangeObj(range: CorridorRange): Map<String, Any?> = obj(
            "startMillimetres" to range.startMillimetres,
            "endMillimetres" to range.endMillimetres,
        )

        val root = obj(
            "realLineID" to realLineID,
            "layoutVersion" to layoutVersion,
            "arrangement" to arrangement.rawValue,
            "expressSide" to expressSide.rawValue,
            "lineOrder" to lineOrder.map { it.rawValue },
            "segments" to segments.map { segment ->
                obj(
                    "segmentID" to segment.segmentID,
                    "fromCode" to segment.fromCode,
                    "toCode" to segment.toCode,
                    "arrangement" to segment.arrangement.rawValue,
                    "expressSide" to segment.expressSide.rawValue,
                    "corridorGroup" to segment.corridorGroup,
                    "corridorRange" to rangeObj(segment.corridorRange),
                    "slotCount" to segment.slotCount,
                    "slots" to segment.slots.map { slot ->
                        obj(
                            "slotIndex" to slot.slotIndex,
                            "role" to slot.role.rawValue,
                            "reversed" to slot.reversed,
                            "corridorRange" to rangeObj(slot.corridorRange),
                            "supportGroup" to slot.supportGroup,
                        )
                    },
                )
            },
            "stations" to stations.map { station ->
                obj(
                    "code" to station.code,
                    "stationName" to station.stationName,
                    "positionMillimetres" to station.positionMillimetres,
                    "sectionCode" to station.sectionCode,
                    "slotCount" to station.slotCount,
                    "slots" to station.slots.map { slot ->
                        obj(
                            "slotIndex" to slot.slotIndex,
                            "role" to slot.role.rawValue,
                            "reversed" to slot.reversed,
                            "supportGroup" to slot.supportGroup,
                            "lineSlot" to slot.lineSlot,
                            "throughOnly" to slot.throughOnly,
                        )
                    },
                )
            },
            "faces" to faces.map { face ->
                obj(
                    "stationName" to face.stationName,
                    "faceID" to face.faceID,
                    "slotIndex" to face.slotIndex,
                    "boardRule" to face.boardRule.rawValue,
                    "islandID" to face.islandID,
                    "maxCars" to face.maxCars,
                    "daytimeBoarding" to face.daytimeBoarding,
                )
            },
        )
        return StyleJson.write(root)
    }

    companion object {
        /** The plan's own format, part of its digest. */
        const val FORMAT_VERSION: Int = 1

        /**
         * World units in a metre: GameCore's `WorldCoordinate.unitsPerMetre`,
         * kept here so the plan names no GameCore type (a test holds the two
         * equal).
         */
        const val UNITS_PER_METRE: Long = 64L

        /** The longest train a face may take. */
        const val MAXIMUM_CARS: Int = 16

        /** Decodes a [QuadBindingPlan] from JSON without running validation. */
        fun decodeFromJson(json: String): QuadBindingPlan {
            val root = quadJsonObject(StyleJson.parse(json), "QuadBindingPlan")

            fun parseRange(value: Any?, owner: String): CorridorRange {
                val map = quadJsonObject(value, owner)
                return CorridorRange(
                    startMillimetres = quadJsonLong(map, "startMillimetres"),
                    endMillimetres = quadJsonLong(map, "endMillimetres"),
                )
            }

            fun parseRole(raw: String): SlotRole =
                SlotRole.fromRaw(raw) ?: throw IllegalArgumentException("Unknown SlotRole: $raw")

            val arrangementRaw = quadJsonString(root, "arrangement")
            val arrangement = Arrangement.fromRaw(arrangementRaw)
                ?: throw IllegalArgumentException("Unknown Arrangement: $arrangementRaw")
            val expressRaw = quadJsonString(root, "expressSide")
            val expressSide = ExpressSide.fromRaw(expressRaw)
                ?: throw IllegalArgumentException("Unknown ExpressSide: $expressRaw")

            val lineOrder = quadJsonStringList(root, "lineOrder").map(::parseRole)
            val segments = quadJsonList(root, "segments").map { entry ->
                val map = quadJsonObject(entry, "SegmentPlan")
                val segArrRaw = quadJsonString(map, "arrangement")
                val segArr = Arrangement.fromRaw(segArrRaw)
                    ?: throw IllegalArgumentException("Unknown Arrangement: $segArrRaw")
                val segExpRaw = quadJsonString(map, "expressSide")
                val segExp = ExpressSide.fromRaw(segExpRaw)
                    ?: throw IllegalArgumentException("Unknown ExpressSide: $segExpRaw")
                SegmentPlan(
                    segmentID = quadJsonString(map, "segmentID"),
                    fromCode = quadJsonString(map, "fromCode"),
                    toCode = quadJsonString(map, "toCode"),
                    arrangement = segArr,
                    expressSide = segExp,
                    corridorGroup = quadJsonString(map, "corridorGroup"),
                    corridorRange = parseRange(map["corridorRange"], "SegmentPlan.corridorRange"),
                    slotCount = quadJsonInt(map, "slotCount"),
                    slots = quadJsonList(map, "slots").map { slotEntry ->
                        val sm = quadJsonObject(slotEntry, "SlotPlan")
                        SlotPlan(
                            slotIndex = quadJsonInt(sm, "slotIndex"),
                            role = parseRole(quadJsonString(sm, "role")),
                            reversed = quadJsonBoolean(sm, "reversed"),
                            corridorRange = parseRange(sm["corridorRange"], "SlotPlan.corridorRange"),
                            supportGroup = quadJsonString(sm, "supportGroup"),
                        )
                    },
                )
            }
            val stations = quadJsonList(root, "stations").map { entry ->
                val map = quadJsonObject(entry, "StationPlan")
                StationPlan(
                    code = quadJsonString(map, "code"),
                    stationName = quadJsonString(map, "stationName"),
                    positionMillimetres = quadJsonLong(map, "positionMillimetres"),
                    sectionCode = quadJsonString(map, "sectionCode"),
                    slotCount = quadJsonInt(map, "slotCount"),
                    slots = quadJsonList(map, "slots").map { slotEntry ->
                        val sm = quadJsonObject(slotEntry, "StationSlotPlan")
                        StationSlotPlan(
                            slotIndex = quadJsonInt(sm, "slotIndex"),
                            role = parseRole(quadJsonString(sm, "role")),
                            reversed = quadJsonBoolean(sm, "reversed"),
                            supportGroup = quadJsonString(sm, "supportGroup"),
                            lineSlot = quadJsonInt(sm, "lineSlot"),
                            throughOnly = quadJsonBoolean(sm, "throughOnly"),
                        )
                    },
                )
            }
            val faces = quadJsonList(root, "faces").map { entry ->
                val map = quadJsonObject(entry, "FacePlan")
                val ruleRaw = quadJsonString(map, "boardRule")
                val boardRule = BoardRule.fromRaw(ruleRaw)
                    ?: throw IllegalArgumentException("Unknown BoardRule: $ruleRaw")
                FacePlan(
                    stationName = quadJsonString(map, "stationName"),
                    faceID = quadJsonString(map, "faceID"),
                    slotIndex = quadJsonInt(map, "slotIndex"),
                    boardRule = boardRule,
                    islandID = quadJsonString(map, "islandID"),
                    maxCars = quadJsonInt(map, "maxCars"),
                    daytimeBoarding = quadJsonBoolean(map, "daytimeBoarding"),
                )
            }
            return QuadBindingPlan(
                realLineID = quadJsonString(root, "realLineID"),
                layoutVersion = quadJsonString(root, "layoutVersion"),
                arrangement = arrangement,
                expressSide = expressSide,
                lineOrder = lineOrder,
                segments = segments,
                stations = stations,
                faces = faces,
            )
        }

        /**
         * The plan read back from [json] and checked: throws
         * [QuadBindingPlanValidator.Failure] when anything is wrong.
         */
        fun decodedValidated(json: String): QuadBindingPlan {
            val plan = decodeFromJson(json)
            QuadBindingPlanValidator.validate(plan)
            return plan
        }
    }
}

/** FNV-1a, 64 bits, fed little-endian integers and length-prefixed UTF-8. */
internal class QuadPlanHasher {
    var value: ULong = OFFSET_BASIS
        private set

    fun byte(byte: UByte) {
        value = value xor byte.toULong()
        value *= PRIME
    }

    fun int(number: Long) {
        var bits = number.toULong()
        repeat(8) {
            byte((bits and 0xFFuL).toUByte())
            bits = bits shr 8
        }
    }

    fun int(number: Int) = int(number.toLong())

    fun bool(flag: Boolean) = byte(if (flag) 1u else 0u)

    fun string(text: String) {
        val bytes = text.encodeToByteArray()
        int(bytes.size)
        for (each in bytes) byte(each.toUByte())
    }

    fun range(range: QuadBindingPlan.CorridorRange) {
        int(range.startMillimetres)
        int(range.endMillimetres)
    }

    companion object {
        const val OFFSET_BASIS: ULong = 0xcbf2_9ce4_8422_2325uL
        const val PRIME: ULong = 0x0000_0100_0000_01b3uL
    }
}

// The station table

/**
 * The part of a four-track station table (`tools/kansai-map/quad_jrwest_a.json`,
 * decision 1358) the planner reads; its other keys are left alone.
 */
internal data class QuadCorridorSource(
    val realLineID: String,
    val layoutVersion: String,
    val arrangement: String,
    val expressSide: String,
    val defaultSlotOrder: List<String>,
    val trackRoles: Map<String, Role>,
    val orderedStopCodes: List<String>,
    val stations: List<Station>,
    val sections: List<Section>,
) {
    data class Role(
        val lane: String,
        val direction: String,
        val up: Boolean,
        val kind: String,
    )

    data class Face(
        val faceID: String,
        val trackKey: String,
        val islandID: String,
        val boardRule: String,
        val daytimeEnabled: Boolean,
        val maxCars: Int,
    )

    data class Station(
        val code: String,
        val zh: String,
        val dKm: Double,
        val sectionCode: String,
        val trackKeys: List<String>,
        val faces: List<Face>,
    )

    data class Section(
        val fromCode: String,
        val toCode: String,
        val lengthKm: Double,
        val arrangement: String,
        val expressSide: String,
        val slotOrder: List<String>,
        val corridorGroup: String,
    )

    companion object {
        fun decode(json: String): QuadCorridorSource {
            val root = quadJsonObject(StyleJson.parse(json), "QuadCorridorSource")
            val rolesObj = quadJsonObject(root["trackRoles"], "trackRoles")
            val trackRoles = LinkedHashMap<String, Role>(rolesObj.size)
            for ((key, value) in rolesObj) {
                val roleMap = quadJsonObject(value, "trackRoles.$key")
                trackRoles[key] = Role(
                    lane = quadJsonString(roleMap, "lane"),
                    direction = quadJsonString(roleMap, "direction"),
                    up = quadJsonBoolean(roleMap, "up"),
                    kind = quadJsonString(roleMap, "kind"),
                )
            }
            val stations = quadJsonList(root, "stations").map { entry ->
                val map = quadJsonObject(entry, "Station")
                Station(
                    code = quadJsonString(map, "code"),
                    zh = quadJsonString(map, "zh"),
                    dKm = quadJsonDouble(map, "dKm"),
                    sectionCode = quadJsonString(map, "sectionCode"),
                    trackKeys = quadJsonStringList(map, "trackKeys"),
                    faces = quadJsonList(map, "faces").map { faceEntry ->
                        val fm = quadJsonObject(faceEntry, "Face")
                        Face(
                            faceID = quadJsonString(fm, "faceID"),
                            trackKey = quadJsonString(fm, "trackKey"),
                            islandID = quadJsonString(fm, "islandID"),
                            boardRule = quadJsonString(fm, "boardRule"),
                            daytimeEnabled = quadJsonBoolean(fm, "daytimeEnabled"),
                            maxCars = quadJsonInt(fm, "maxCars"),
                        )
                    },
                )
            }
            val sections = quadJsonList(root, "sections").map { entry ->
                val map = quadJsonObject(entry, "Section")
                Section(
                    fromCode = quadJsonString(map, "fromCode"),
                    toCode = quadJsonString(map, "toCode"),
                    lengthKm = quadJsonDouble(map, "lengthKm"),
                    arrangement = quadJsonString(map, "arrangement"),
                    expressSide = quadJsonString(map, "expressSide"),
                    slotOrder = quadJsonStringList(map, "slotOrder"),
                    corridorGroup = quadJsonString(map, "corridorGroup"),
                )
            }
            return QuadCorridorSource(
                realLineID = quadJsonString(root, "realLineID"),
                layoutVersion = quadJsonString(root, "layoutVersion"),
                arrangement = quadJsonString(root, "arrangement"),
                expressSide = quadJsonString(root, "expressSide"),
                defaultSlotOrder = quadJsonStringList(root, "defaultSlotOrder"),
                trackRoles = trackRoles,
                orderedStopCodes = quadJsonStringList(root, "orderedStopCodes"),
                stations = stations,
                sections = sections,
            )
        }
    }
}

// Planner

/**
 * Turns a station table into a [QuadBindingPlan] (iOS decision 1390):
 * the same table always gives the same plan.
 */
internal object QuadBindingPlanner {
    sealed class Failure : Exception() {
        data class UnknownArrangement(val name: String) : Failure()
        data class UnknownExpressSide(val name: String) : Failure()
        data class UnknownTrackKey(val owner: String, val key: String) : Failure()
        data class RoleDisagrees(val key: String) : Failure()
        data object LineOrderNotMains : Failure()
        data object StationOrder : Failure()
        data class InvalidDistance(val code: String) : Failure()
        data class MissingMainTrack(val station: String, val key: String) : Failure()
        data class FaceTrackMissing(val faceID: String) : Failure()
        data class UnknownBoardRule(val face: String, val rule: String) : Failure()
        data class SectionChain(val index: Int) : Failure()
        data class SectionLength(val index: Int) : Failure()
    }

    /**
     * The table's kilometres in whole millimetres: `null` when not a distance a
     * corridor can have. Matches Swift's `(kilometres * 1_000_000).rounded()`
     * (round half away from zero).
     */
    fun millimetres(kilometres: Double): Long? {
        if (!kilometres.isFinite() || kilometres < 0.0 || kilometres >= 100_000.0) return null
        val scaled = kilometres * 1_000_000.0
        return BigDecimal(scaled).setScale(0, RoundingMode.HALF_UP).longValueExact()
    }

    fun parseArrangement(name: String): QuadBindingPlan.Arrangement = when (name) {
        "directional" -> QuadBindingPlan.Arrangement.DIRECTIONAL
        "byLine", "by_line" -> QuadBindingPlan.Arrangement.BY_LINE
        else -> throw Failure.UnknownArrangement(name)
    }

    fun parseExpressSide(name: String): QuadBindingPlan.ExpressSide =
        QuadBindingPlan.ExpressSide.fromRaw(name) ?: throw Failure.UnknownExpressSide(name)

    fun parseKind(name: String): QuadBindingPlan.SlotKind? = when (name) {
        "main" -> QuadBindingPlan.SlotKind.MAIN
        "stopping_branch" -> QuadBindingPlan.SlotKind.STOPPING_BRANCH
        "passing_loop" -> QuadBindingPlan.SlotKind.PASSING_LOOP
        "turnback" -> QuadBindingPlan.SlotKind.TURNBACK
        "depot_lead" -> QuadBindingPlan.SlotKind.DEPOT_LEAD
        else -> null
    }

    fun slotRole(key: String, owner: String): QuadBindingPlan.SlotRole =
        QuadBindingPlan.SlotRole.fromRaw(key) ?: throw Failure.UnknownTrackKey(owner = owner, key = key)

    fun plan(source: QuadCorridorSource): QuadBindingPlan {
        val arrangement = parseArrangement(source.arrangement)
        val express = parseExpressSide(source.expressSide)
        val lineOrder = source.defaultSlotOrder.map { slotRole(it, owner = "defaultSlotOrder") }
        val expectedMains = QuadBindingPlan.SlotRole.entries
            .filter { it.kind == QuadBindingPlan.SlotKind.MAIN }
            .toSet()
        if (lineOrder.size != 4 || lineOrder.toSet() != expectedMains) {
            throw Failure.LineOrderNotMains
        }
        // The table's roles must say what the planner's do.
        for (key in source.trackRoles.keys.sorted()) {
            val entry = source.trackRoles[key] ?: continue
            val role = slotRole(key, owner = "trackRoles")
            if (entry.lane != role.lane.rawValue ||
                entry.up != role.up ||
                entry.direction != (if (role.up) "D" else "U") ||
                parseKind(entry.kind) != role.kind
            ) {
                throw Failure.RoleDisagrees(key)
            }
        }
        if (source.orderedStopCodes != source.stations.map { it.code }) {
            throw Failure.StationOrder
        }

        val stations = ArrayList<QuadBindingPlan.StationPlan>(source.stations.size)
        val faces = ArrayList<QuadBindingPlan.FacePlan>()
        for (station in source.stations) {
            val position = millimetres(station.dKm) ?: throw Failure.InvalidDistance(station.code)
            val roles = station.trackKeys.map { slotRole(it, owner = station.code) }
            val slots = ArrayList<QuadBindingPlan.StationSlotPlan>(roles.size)
            for ((index, role) in roles.withIndex()) {
                val lineSlot = lineOrder.indexOf(role.main)
                if (lineSlot < 0) {
                    throw Failure.MissingMainTrack(station = station.code, key = role.rawValue)
                }
                val branched = roles.any { it.kind == QuadBindingPlan.SlotKind.STOPPING_BRANCH && it.main == role }
                slots.add(
                    QuadBindingPlan.StationSlotPlan(
                        slotIndex = index,
                        role = role,
                        reversed = !role.up,
                        supportGroup = role.supportGroup(arrangement),
                        lineSlot = lineSlot,
                        throughOnly = role.kind == QuadBindingPlan.SlotKind.MAIN && branched,
                    ),
                )
            }
            stations.add(
                QuadBindingPlan.StationPlan(
                    code = station.code,
                    stationName = station.zh,
                    positionMillimetres = position,
                    sectionCode = station.sectionCode,
                    slotCount = slots.size,
                    slots = slots,
                ),
            )
            for (face in station.faces) {
                val slot = station.trackKeys.indexOf(face.trackKey)
                if (slot < 0) throw Failure.FaceTrackMissing(face.faceID)
                val rule = QuadBindingPlan.BoardRule.fromTable(face.boardRule)
                    ?: throw Failure.UnknownBoardRule(face = face.faceID, rule = face.boardRule)
                faces.add(
                    QuadBindingPlan.FacePlan(
                        stationName = station.zh,
                        faceID = face.faceID,
                        slotIndex = slot,
                        boardRule = rule,
                        islandID = face.islandID,
                        maxCars = face.maxCars,
                        daytimeBoarding = face.daytimeEnabled,
                    ),
                )
            }
        }

        if (source.sections.size + 1 != stations.size) {
            throw Failure.SectionChain(source.sections.size)
        }
        val segments = ArrayList<QuadBindingPlan.SegmentPlan>(source.sections.size)
        for ((index, section) in source.sections.withIndex()) {
            val from = stations[index]
            val to = stations[index + 1]
            if (section.fromCode != from.code || section.toCode != to.code) {
                throw Failure.SectionChain(index)
            }
            val length = millimetres(section.lengthKm)
            if (length == null || to.positionMillimetres - from.positionMillimetres != length) {
                throw Failure.SectionLength(index)
            }
            val segmentArrangement = parseArrangement(section.arrangement)
            val segmentExpress = parseExpressSide(section.expressSide)
            val range = QuadBindingPlan.CorridorRange(
                startMillimetres = from.positionMillimetres,
                endMillimetres = to.positionMillimetres,
            )
            val id = "${from.code}/${to.code}"
            val slots = section.slotOrder.mapIndexed { slotIdx, key ->
                val role = slotRole(key, owner = id)
                QuadBindingPlan.SlotPlan(
                    slotIndex = slotIdx,
                    role = role,
                    reversed = !role.up,
                    corridorRange = range,
                    supportGroup = role.supportGroup(segmentArrangement),
                )
            }
            segments.add(
                QuadBindingPlan.SegmentPlan(
                    segmentID = id,
                    fromCode = from.code,
                    toCode = to.code,
                    arrangement = segmentArrangement,
                    expressSide = segmentExpress,
                    corridorGroup = section.corridorGroup,
                    corridorRange = range,
                    slotCount = slots.size,
                    slots = slots,
                ),
            )
        }
        return QuadBindingPlan(
            realLineID = source.realLineID,
            layoutVersion = source.layoutVersion,
            arrangement = arrangement,
            expressSide = express,
            lineOrder = lineOrder,
            segments = segments,
            stations = stations,
            faces = faces,
        )
    }
}

// Validator

/**
 * What is wrong with a [QuadBindingPlan] (iOS decision 1390); a plan the
 * planner made from a sound table has nothing.
 */
internal object QuadBindingPlanValidator {
    sealed class Issue {
        abstract val description: String

        override fun toString(): String = description

        data object LineOrder : Issue() {
            override val description: String = "the main tracks do not stand in an order their arrangement allows"
        }

        data class DuplicateStation(val name: String) : Issue() {
            override val description: String get() = "$name is listed twice"
        }

        data class StationsOutOfOrder(val name: String) : Issue() {
            override val description: String get() = "$name does not stand beyond the station before it"
        }

        data class StationMainOrder(val code: String) : Issue() {
            override val description: String get() = "$code's main tracks do not stand in the line's order"
        }

        data class LineSlotMismatch(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner slot $slot names the wrong main track"
        }

        data class ThroughOnlyMismatch(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner slot $slot is marked through-only wrongly"
        }

        data class DuplicateSegment(val id: String) : Issue() {
            override val description: String get() = "$id is listed twice"
        }

        data class SegmentsNotContiguous(val id: String) : Issue() {
            override val description: String get() = "$id does not start where the stretch before it ends"
        }

        data class SegmentOffStation(val id: String) : Issue() {
            override val description: String get() = "$id does not run from its first station to its last"
        }

        data class SlotOrder(val id: String) : Issue() {
            override val description: String get() = "$id's tracks do not stand in an order its arrangement allows"
        }

        data class SlotCountMismatch(val owner: String, val declared: Int, val actual: Int) : Issue() {
            override val description: String get() = "$owner declares $declared slots and has $actual"
        }

        data class SlotOutOfRange(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner has slot $slot outside its slots"
        }

        data class DuplicateSlot(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner has slot $slot twice"
        }

        data class DuplicateRole(val owner: String, val role: QuadBindingPlan.SlotRole) : Issue() {
            override val description: String get() = "$owner has ${role.rawValue} twice"
        }

        data class ReversedMismatch(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner slot $slot runs the wrong way for its role"
        }

        data class SupportGroupMismatch(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner slot $slot is in the wrong group"
        }

        data class CrossGroupSameSide(val owner: String, val first: String, val second: String) : Issue() {
            override val description: String get() = "$owner: groups $first and $second share a side"
        }

        data class InvertedRange(val owner: String, val slot: Int?) : Issue() {
            override val description: String get() = "$owner${slot?.let { " slot $it" } ?: ""} ends before it starts"
        }

        data class EmptyRange(val owner: String, val slot: Int?) : Issue() {
            override val description: String get() = "$owner${slot?.let { " slot $it" } ?: ""} has no length"
        }

        data class RangeOutsideSegment(val owner: String, val slot: Int) : Issue() {
            override val description: String get() = "$owner slot $slot runs beyond its stretch"
        }

        data class DuplicateFace(val id: String) : Issue() {
            override val description: String get() = "face $id is listed twice"
        }

        data class UnknownStation(val face: String, val station: String) : Issue() {
            override val description: String get() = "face $face names $station, not a station of the plan"
        }

        data class FaceSlotOutOfRange(val face: String, val slot: Int) : Issue() {
            override val description: String get() = "face $face stands at slot $slot, not a track of its station"
        }

        data class SlotHasTwoFaces(val station: String, val slot: Int) : Issue() {
            override val description: String get() = "$station slot $slot has two faces"
        }

        data class FaceOnThroughOnlySlot(val id: String) : Issue() {
            override val description: String get() = "face $id boards on a through-only track"
        }

        data class ClosedFaceBoards(val id: String) : Issue() {
            override val description: String get() = "closed face $id takes passengers"
        }

        data class PeakOnlyFaceBoardsAllDay(val id: String) : Issue() {
            override val description: String get() = "peak-only face $id boards all day"
        }

        data class OpenFaceNotBoarding(val id: String) : Issue() {
            override val description: String get() = "open face $id is not a daytime stop"
        }

        data class CarsOutOfRange(val face: String, val cars: Int) : Issue() {
            override val description: String get() = "face $face takes $cars cars"
        }

        data class IslandOverfull(val station: String, val island: String) : Issue() {
            override val description: String get() = "$station island $island has more than two faces"
        }

        data class IslandNotBetweenNeighbours(val station: String, val island: String) : Issue() {
            override val description: String get() = "$station island $island does not stand between neighbouring tracks"
        }
    }

    data class Failure(val issues: List<Issue>) : Exception(issues.joinToString("; ") { it.description })

    fun validate(plan: QuadBindingPlan) {
        val found = issues(plan)
        if (found.isNotEmpty()) throw Failure(found)
    }

    /** Every issue, in the plan's order. */
    fun issues(plan: QuadBindingPlan): List<Issue> {
        val issues = ArrayList<Issue>()
        if (plan.lineOrder !in QuadBindingPlan.SlotRole.lineOrders(plan.arrangement, plan.expressSide)) {
            issues.add(Issue.LineOrder)
        }
        issues.addAll(stationIssues(plan))
        issues.addAll(segmentIssues(plan))
        issues.addAll(faceIssues(plan))
        return issues
    }

    private data class SlotView(
        val index: Int,
        val role: QuadBindingPlan.SlotRole,
        val reversed: Boolean,
        val group: String,
    )

    private data class GroupSpan(val low: Int, val high: Int, val count: Int)

    /** What is wrong with one stretch's or station's slots. */
    private fun slotIssues(
        owner: String,
        declared: Int,
        slots: List<SlotView>,
        arrangement: QuadBindingPlan.Arrangement,
    ): List<Issue> {
        val issues = ArrayList<Issue>()
        if (declared != slots.size) {
            issues.add(Issue.SlotCountMismatch(owner = owner, declared = declared, actual = slots.size))
        }
        val seen = HashSet<Int>()
        val roles = HashSet<QuadBindingPlan.SlotRole>()
        val spans = LinkedHashMap<String, GroupSpan>()
        for (slot in slots) {
            if (slot.index < 0 || slot.index >= declared) {
                issues.add(Issue.SlotOutOfRange(owner = owner, slot = slot.index))
                continue
            }
            if (!seen.add(slot.index)) issues.add(Issue.DuplicateSlot(owner = owner, slot = slot.index))
            if (!roles.add(slot.role)) issues.add(Issue.DuplicateRole(owner = owner, role = slot.role))
            if (slot.reversed == slot.role.up) issues.add(Issue.ReversedMismatch(owner = owner, slot = slot.index))
            if (slot.group != slot.role.supportGroup(arrangement)) {
                issues.add(Issue.SupportGroupMismatch(owner = owner, slot = slot.index))
            }
            val span = spans[slot.group] ?: GroupSpan(slot.index, slot.index, 0)
            spans[slot.group] = GroupSpan(
                low = minOf(span.low, slot.index),
                high = maxOf(span.high, slot.index),
                count = span.count + 1,
            )
        }
        // Each group keeps to one side of the way: no two groups' spans meet or cross.
        val groups = spans.keys.sorted()
        for (a in groups.indices) {
            val first = groups[a]
            val one = spans[first] ?: continue
            for (b in (a + 1) until groups.size) {
                val second = groups[b]
                val other = spans[second] ?: continue
                if (one.low <= other.high && other.low <= one.high) {
                    issues.add(Issue.CrossGroupSameSide(owner = owner, first = first, second = second))
                }
            }
        }
        return issues
    }

    private fun stationIssues(plan: QuadBindingPlan): List<Issue> {
        val issues = ArrayList<Issue>()
        val names = HashSet<String>()
        val codes = HashSet<String>()
        var previous: Long? = null
        for (station in plan.stations) {
            if (!names.add(station.stationName) || !codes.add(station.code)) {
                issues.add(Issue.DuplicateStation(station.stationName))
            }
            val prev = previous
            if (prev != null && station.positionMillimetres <= prev) {
                issues.add(Issue.StationsOutOfOrder(station.stationName))
            }
            previous = station.positionMillimetres
            issues.addAll(
                slotIssues(
                    owner = station.code,
                    declared = station.slotCount,
                    slots = station.slots.map { SlotView(it.slotIndex, it.role, it.reversed, it.supportGroup) },
                    arrangement = plan.arrangement,
                ),
            )
            for (slot in station.slots) {
                if (slot.lineSlot < 0 ||
                    slot.lineSlot >= plan.lineOrder.size ||
                    plan.lineOrder[slot.lineSlot] != slot.role.main
                ) {
                    issues.add(Issue.LineSlotMismatch(owner = station.code, slot = slot.slotIndex))
                }
                val branched = station.slots.any {
                    it.role.kind == QuadBindingPlan.SlotKind.STOPPING_BRANCH && it.role.main == slot.role
                }
                if (slot.throughOnly != (slot.role.kind == QuadBindingPlan.SlotKind.MAIN && branched)) {
                    issues.add(Issue.ThroughOnlyMismatch(owner = station.code, slot = slot.slotIndex))
                }
            }
            val mains = station.slots.sortedBy { it.slotIndex }
                .map { it.role }
                .filter { it.kind == QuadBindingPlan.SlotKind.MAIN }
            if (mains != plan.lineOrder) issues.add(Issue.StationMainOrder(station.code))
        }
        return issues
    }

    private fun segmentIssues(plan: QuadBindingPlan): List<Issue> {
        val issues = ArrayList<Issue>()
        val positions = LinkedHashMap<String, Long>()
        for (station in plan.stations) {
            if (station.code !in positions) positions[station.code] = station.positionMillimetres
        }
        val ids = HashSet<String>()
        var previous: QuadBindingPlan.SegmentPlan? = null
        for (segment in plan.segments) {
            val id = segment.segmentID
            if (!ids.add(id)) issues.add(Issue.DuplicateSegment(id))
            val range = segment.corridorRange
            if (range.startMillimetres > range.endMillimetres) {
                issues.add(Issue.InvertedRange(owner = id, slot = null))
            } else if (range.startMillimetres == range.endMillimetres) {
                issues.add(Issue.EmptyRange(owner = id, slot = null))
            }
            if (positions[segment.fromCode] != range.startMillimetres ||
                positions[segment.toCode] != range.endMillimetres
            ) {
                issues.add(Issue.SegmentOffStation(id))
            }
            val prev = previous
            if (prev != null &&
                (prev.toCode != segment.fromCode || prev.corridorRange.endMillimetres != range.startMillimetres)
            ) {
                issues.add(Issue.SegmentsNotContiguous(id))
            }
            previous = segment
            val roles = segment.slots.sortedBy { it.slotIndex }.map { it.role }
            if (roles !in QuadBindingPlan.SlotRole.lineOrders(segment.arrangement, segment.expressSide)) {
                issues.add(Issue.SlotOrder(id))
            }
            issues.addAll(
                slotIssues(
                    owner = id,
                    declared = segment.slotCount,
                    slots = segment.slots.map { SlotView(it.slotIndex, it.role, it.reversed, it.supportGroup) },
                    arrangement = segment.arrangement,
                ),
            )
            for (slot in segment.slots) {
                val own = slot.corridorRange
                if (own.startMillimetres > own.endMillimetres) {
                    issues.add(Issue.InvertedRange(owner = id, slot = slot.slotIndex))
                } else if (own.startMillimetres == own.endMillimetres) {
                    issues.add(Issue.EmptyRange(owner = id, slot = slot.slotIndex))
                } else if (!range.contains(own)) {
                    issues.add(Issue.RangeOutsideSegment(owner = id, slot = slot.slotIndex))
                }
            }
        }
        return issues
    }

    private fun faceIssues(plan: QuadBindingPlan): List<Issue> {
        val issues = ArrayList<Issue>()
        val stations = LinkedHashMap<String, QuadBindingPlan.StationPlan>()
        for (station in plan.stations) {
            if (station.stationName !in stations) stations[station.stationName] = station
        }
        val ids = HashSet<String>()
        val taken = HashSet<String>()
        val islands = LinkedHashMap<String, MutableList<Int>>()
        val islandOrder = ArrayList<Pair<String, String>>()
        for (face in plan.faces) {
            if (!ids.add(face.faceID)) issues.add(Issue.DuplicateFace(face.faceID))
            when (face.boardRule) {
                QuadBindingPlan.BoardRule.CLOSED -> {
                    if (face.daytimeBoarding || face.maxCars != 0) {
                        issues.add(Issue.ClosedFaceBoards(face.faceID))
                    }
                }
                QuadBindingPlan.BoardRule.PEAK_ONLY -> {
                    if (face.daytimeBoarding) issues.add(Issue.PeakOnlyFaceBoardsAllDay(face.faceID))
                    if (face.maxCars < 1 || face.maxCars > QuadBindingPlan.MAXIMUM_CARS) {
                        issues.add(Issue.CarsOutOfRange(face = face.faceID, cars = face.maxCars))
                    }
                }
                QuadBindingPlan.BoardRule.OPEN -> {
                    if (!face.daytimeBoarding) issues.add(Issue.OpenFaceNotBoarding(face.faceID))
                    if (face.maxCars < 1 || face.maxCars > QuadBindingPlan.MAXIMUM_CARS) {
                        issues.add(Issue.CarsOutOfRange(face = face.faceID, cars = face.maxCars))
                    }
                }
            }
            val station = stations[face.stationName]
            if (station == null) {
                issues.add(Issue.UnknownStation(face = face.faceID, station = face.stationName))
                continue
            }
            val slot = station.slots.firstOrNull { it.slotIndex == face.slotIndex }
            if (slot == null || face.slotIndex < 0 || face.slotIndex >= station.slotCount) {
                issues.add(Issue.FaceSlotOutOfRange(face = face.faceID, slot = face.slotIndex))
                continue
            }
            if (!taken.add("${station.code}#${face.slotIndex}")) {
                issues.add(Issue.SlotHasTwoFaces(station = face.stationName, slot = face.slotIndex))
            }
            if (slot.throughOnly && face.boardRule != QuadBindingPlan.BoardRule.CLOSED) {
                issues.add(Issue.FaceOnThroughOnlySlot(face.faceID))
            }
            val key = "${station.code}#${face.islandID}"
            if (key !in islands) islandOrder.add(face.stationName to face.islandID)
            islands.getOrPut(key) { ArrayList() }.add(face.slotIndex)
        }
        for ((name, island) in islandOrder) {
            val station = stations[name] ?: continue
            val slots = islands["${station.code}#$island"] ?: continue
            if (slots.size > 2) {
                issues.add(Issue.IslandOverfull(station = name, island = island))
            } else if (slots.size == 2 && abs(slots[0] - slots[1]) != 1) {
                issues.add(Issue.IslandNotBetweenNeighbours(station = name, island = island))
            }
        }
        return issues
    }
}

// StyleJson typed extraction helpers (private to this file).

@Suppress("UNCHECKED_CAST")
private fun quadJsonObject(value: Any?, label: String): Map<String, Any?> =
    value as? Map<String, Any?> ?: throw IllegalArgumentException("Expected JSON object for $label")

private fun quadJsonList(obj: Map<String, Any?>, key: String): List<Any?> =
    obj[key] as? List<*> ?: throw IllegalArgumentException("Expected JSON array for $key")

private fun quadJsonString(obj: Map<String, Any?>, key: String): String =
    obj[key] as? String ?: throw IllegalArgumentException("Expected JSON string for $key")

private fun quadJsonStringList(obj: Map<String, Any?>, key: String): List<String> =
    quadJsonList(obj, key).map { it as? String ?: throw IllegalArgumentException("Expected string in $key") }

private fun quadJsonBoolean(obj: Map<String, Any?>, key: String): Boolean =
    obj[key] as? Boolean ?: throw IllegalArgumentException("Expected JSON boolean for $key")

private fun quadJsonNumberText(obj: Map<String, Any?>, key: String): String = when (val raw = obj[key]) {
    is StyleJsonNumber -> raw.text
    is Number -> raw.toString()
    else -> throw IllegalArgumentException("Expected JSON number for $key")
}

private fun quadJsonInt(obj: Map<String, Any?>, key: String): Int =
    quadJsonNumberText(obj, key).toIntOrNull()
        ?: throw IllegalArgumentException("Expected Int for $key")

private fun quadJsonLong(obj: Map<String, Any?>, key: String): Long =
    quadJsonNumberText(obj, key).toLongOrNull()
        ?: throw IllegalArgumentException("Expected Long for $key")

private fun quadJsonDouble(obj: Map<String, Any?>, key: String): Double =
    quadJsonNumberText(obj, key).toDoubleOrNull()
        ?: throw IllegalArgumentException("Expected Double for $key")
