package io.github.a91453.railwaygame

import kotlin.math.abs
import io.github.a91453.railwaygame.TraCarriageDoorPlatformRegistry as Registry

/*
 * Decision 2100: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/TraCarriageDoorPlatformEngine.swift (decision 1529,
 * TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC).
 *
 * `TraPlatformFitChecker` lays a formation along a platform and answers
 * whether every door opens, whether only the middle cars open (selective
 * door operation) or whether the train must not stop there, and where the
 * accessible door and the 騰雲座艙 car land. `TraBoardingCrowdModel` spreads
 * the boarding and alighting passengers over the open doors, with and
 * without the platform car guide, and finds the slowest door.
 * `TraDoorStandardCaseRunner` formats the sixteen standard cases exactly as
 * the registry, decision 1529 and the audit tool hold them.
 *
 * Whole numbers only (64-bit `Long` for quantities, matching Swift's 64-bit
 * `Int`): centimetres, doors, passengers (in nano-passengers while they are
 * being shared out), seconds and permille. Every division of a value that can
 * be negative is a floor division, as Swift's `floorDiv` and Python's `//`.
 */

/** What a stop at a platform allows. */
enum class TraStopVerdict(val rawValue: String) {
    /** The whole train fits: every passenger door opens on the platform. */
    ALL_DOORS_OPEN("allDoorsOpen"),

    /**
     * The train is longer than the platform but overhangs at most one
     * vehicle at each end: only the cars whose doors are all on the
     * platform open, the others stay shut and passengers are told to move
     * to the middle cars.
     */
    SELECTIVE_DOOR_OPERATION("selectiveDoorOperation"),

    /** The train must not be scheduled to stop here. */
    REJECTED("rejected"),
}

/** Why a stop is rejected. */
enum class TraRejectReason(val rawValue: String) {
    /** More than one vehicle overhangs an end of the platform. */
    OVERHANG("overhang"),

    /** The accessible (無障礙／親子推車) car would stand off the platform. */
    ACCESSIBLE_OFF("accessibleOff"),
}

/** Where the accessible door stands. */
enum class TraAccessibleDoorState(val rawValue: String) {
    /** Wholly inside the platform's ramp zone. */
    RAMP("ramp"),

    /** On the platform, outside the ramp zone. */
    LEVEL("level"),

    /** Its car does not open on the platform. */
    OFF("off"),
}

/** Whether the 騰雲座艙 car opens. */
enum class TraBusinessCarState(val rawValue: String) {
    ON("on"),
    OFF("off"),
}

/** What a platform car guide sign marks. */
enum class TraGuideSignKind(val rawValue: String) {
    REGULAR("regular"),
    BUSINESS("business"),
    ACCESSIBLE("accessible"),
}

/** One vehicle laid along the platform, cm from the platform's front end. */
data class TraPlacedCar(
    /** From 1, locomotives included. */
    val number: Int,
    val typeID: String,
    val startCm: Long,
    val endCm: Long,
    val doorCentresCm: List<Long>,
    val doorWidthCm: Long,
    val isLocomotive: Boolean,
) {
    val centreCm: Long get() = TraPlatformFitChecker.floorDiv(startCm + endCm, 2L)
    val hasPassengerDoors: Boolean get() = doorCentresCm.isNotEmpty()
}

/** A platform car guide sign (月台車廂引導牌): a queue mark at one open door. */
data class TraPlatformGuideSign(
    val car: Int,
    val doorIndex: Int,
    val positionCm: Long,
    val kind: TraGuideSignKind,
)

/** The answer of a stop. */
data class TraStopResult(
    val formation: TraFormationID,
    val platformLengthCm: Long,
    /** Where car 1's front stands, cm from the platform's front end. */
    val headCm: Long,
    val cars: List<TraPlacedCar>,
    val verdict: TraStopVerdict,
    val reasons: List<TraRejectReason>,
    /** The cars whose doors open, by number; empty when rejected. */
    val openCars: List<Int>,
    /** Vehicles with passenger doors. */
    val passengerCars: Int,
    val openDoors: Int,
    val totalDoors: Int,
    /** Passenger cars kept shut under selective door operation. */
    val lockedCars: List<Int>,
    val frontOverhangCm: Long,
    val rearOverhangCm: Long,
    val accessibleCar: Int,
    val accessibleState: TraAccessibleDoorState,
    val accessibleDoorCentreCm: Long,
    /** Distance from the accessible door to the nearest elevator, null when the platform has none. */
    val elevatorGapCm: Long?,
    /** 0 when the formation has no business car. */
    val businessCar: Int,
    val businessState: TraBusinessCarState?,
) {
    /** The standard cases' exact text. */
    val formatted: String
        get() {
            val verdictText: String
            val closedText: String
            when (verdict) {
                TraStopVerdict.REJECTED -> {
                    verdictText = "rejected(" + reasons.joinToString(",") { it.rawValue } + ")"
                    closedText = "all"
                }
                TraStopVerdict.ALL_DOORS_OPEN, TraStopVerdict.SELECTIVE_DOOR_OPERATION -> {
                    verdictText = verdict.rawValue
                    closedText = if (lockedCars.isEmpty()) "-" else lockedCars.joinToString(",")
                }
            }
            val gapText = elevatorGapCm?.toString() ?: "-"
            val businessText = businessState?.let { "$businessCar:${it.rawValue}" } ?: "-"
            return "$verdictText vehicles=${cars.size} openCars=${openCars.size}/$passengerCars " +
                "doors=$openDoors/$totalDoors closed=$closedText " +
                "overhang=$frontOverhangCm/$rearOverhangCm accessible=$accessibleCar:${accessibleState.rawValue} " +
                "gap=$gapText business=$businessText"
        }
}

/** Lays a formation along a platform and checks the stop. */
object TraPlatformFitChecker {
    const val FORMULA_VERSION: String = "tra-carriage-door-platform-v1"

    /** Floor division for a positive divisor, as Swift's `floorDiv` and Python's `//`. */
    fun floorDiv(value: Long, divisor: Long): Long {
        val quotient = value / divisor
        return if (value % divisor != 0L && value < 0L) quotient - 1L else quotient
    }

    /** Ceiling division of a non-negative value by a positive divisor. */
    fun ceilDiv(value: Long, divisor: Long): Long = -floorDiv(-value, divisor)

    /** Whether a door of [width] centred at [centre] lies wholly in `[low, high]` (flush counts). */
    fun doorWithin(centre: Long, width: Long, low: Long, high: Long): Boolean {
        val half = width / 2L
        return centre - half >= low && centre + half <= high
    }

    /** The formation's length over couplers, cm. */
    fun length(formation: TraFormation): Long =
        formation.cars.sumOf { Registry.carType(it)?.lengthCm ?: 0L }

    /** The vehicles laid from [head], car 1 first. */
    fun layout(formation: TraFormation, head: Long): List<TraPlacedCar> {
        val cars = mutableListOf<TraPlacedCar>()
        var position = head
        for ((index, typeID) in formation.cars.withIndex()) {
            val type = Registry.carType(typeID) ?: continue
            val start = position
            position += type.lengthCm
            cars.add(
                TraPlacedCar(
                    number = index + 1,
                    typeID = typeID,
                    startCm = start,
                    endCm = position,
                    doorCentresCm = type.doorOffsetsCm.map { start + it },
                    doorWidthCm = type.doorWidthCm,
                    isLocomotive = type.isLocomotive,
                ),
            )
        }
        return cars
    }

    /** The front's position for a policy: centred is floor((platform - train) / 2). */
    fun head(formation: TraFormation, platformLengthCm: Long, policy: TraStopPolicy, headCm: Long): Long = when (policy) {
        TraStopPolicy.CENTERED -> floorDiv(platformLengthCm - length(formation), 2L)
        TraStopPolicy.HEAD_AT -> headCm
    }

    fun check(
        formation: TraFormation,
        platform: TraPlatform,
        platformLengthCm: Long? = null,
        policy: TraStopPolicy,
        headCm: Long = 0L,
    ): TraStopResult {
        val platformLength = platformLengthCm ?: platform.effectiveLengthCm
        val total = length(formation)
        val head = head(formation, platformLength, policy, headCm)
        val cars = layout(formation, head)
        val front = maxOf(0L, -head)
        val rear = maxOf(0L, head + total - platformLength)
        val limit = Registry.maxOverhangVehicles.toInt()
        val firstLength = cars.take(limit).sumOf { it.endCm - it.startCm }
        val lastLength = cars.takeLast(limit).sumOf { it.endCm - it.startCm }
        val passenger = cars.filter { it.hasPassengerDoors }
        val onPlatform = passenger.filter { car ->
            car.doorCentresCm.all { doorWithin(it, car.doorWidthCm, 0L, platformLength) }
        }.map { it.number }

        val accessible = cars[formation.accessibleCar - 1]
        val accessibleDoor = accessible.doorCentresCm[formation.accessibleDoorIndex]
        val accessibleState = when {
            accessible.number !in onPlatform -> TraAccessibleDoorState.OFF
            doorWithin(accessibleDoor, accessible.doorWidthCm, platform.rampStartCm, platform.rampEndCm) -> TraAccessibleDoorState.RAMP
            else -> TraAccessibleDoorState.LEVEL
        }
        val elevators = platform.accessPoints.filter { it.kind == TraAccessKind.ELEVATOR }.map { it.positionCm }
        val gap = elevators.minOfOrNull { abs(accessibleDoor - it) }

        val reasons = mutableListOf<TraRejectReason>()
        if (front > firstLength || rear > lastLength) reasons.add(TraRejectReason.OVERHANG)
        if (accessibleState == TraAccessibleDoorState.OFF) reasons.add(TraRejectReason.ACCESSIBLE_OFF)

        val business = formation.businessCar
        val businessState: TraBusinessCarState? = if (business == 0) {
            null
        } else if (business in onPlatform && reasons.isEmpty()) {
            TraBusinessCarState.ON
        } else {
            TraBusinessCarState.OFF
        }
        val totalDoors = passenger.sumOf { it.doorCentresCm.size }

        val verdict: TraStopVerdict
        val openCars: List<Int>
        val locked: List<Int>
        if (reasons.isNotEmpty()) {
            verdict = TraStopVerdict.REJECTED
            openCars = emptyList()
            locked = passenger.map { it.number }
        } else {
            openCars = onPlatform
            locked = passenger.map { it.number }.filter { it !in onPlatform }
            verdict = if (locked.isEmpty()) TraStopVerdict.ALL_DOORS_OPEN else TraStopVerdict.SELECTIVE_DOOR_OPERATION
        }
        val openDoors = passenger.filter { it.number in openCars }.sumOf { it.doorCentresCm.size }
        return TraStopResult(
            formation = formation.id,
            platformLengthCm = platformLength,
            headCm = head,
            cars = cars,
            verdict = verdict,
            reasons = reasons,
            openCars = openCars,
            passengerCars = passenger.size,
            openDoors = openDoors,
            totalDoors = totalDoors,
            lockedCars = locked,
            frontOverhangCm = front,
            rearOverhangCm = rear,
            accessibleCar = formation.accessibleCar,
            accessibleState = accessibleState,
            accessibleDoorCentreCm = accessibleDoor,
            elevatorGapCm = gap,
            businessCar = business,
            businessState = businessState,
        )
    }

    /**
     * The car guide signs of a stop: one queue mark at each open door, a
     * locomotive never has one.
     */
    fun guideSigns(result: TraStopResult, formation: TraFormation): List<TraPlatformGuideSign> {
        val signs = mutableListOf<TraPlatformGuideSign>()
        for (car in result.cars) {
            if (car.number !in result.openCars) continue
            for ((index, centre) in car.doorCentresCm.withIndex()) {
                val kind = when {
                    car.number == formation.businessCar -> TraGuideSignKind.BUSINESS
                    car.number == formation.accessibleCar && index == formation.accessibleDoorIndex -> TraGuideSignKind.ACCESSIBLE
                    else -> TraGuideSignKind.REGULAR
                }
                signs.add(TraPlatformGuideSign(car = car.number, doorIndex = index, positionCm = centre, kind = kind))
            }
        }
        return signs
    }
}

/** One open door's share of a stop's passengers. */
data class TraDoorLoad(
    val car: Int,
    val centreCm: Long,
    val widthCm: Long,
    /** Boarding and alighting passengers, in nano-passengers (`loadScale`). */
    val loadNano: Long,
    val seconds: Long,
)

/** Every open door's load for one crowd concentration. */
data class TraCrowdPass(
    val concentrationPermille: Long,
    val doors: List<TraDoorLoad>,
    val bottleneckSec: Long,
    /** The first car, front to back, holding the slowest door. */
    val bottleneckCar: Int,
    val dwellSec: Long,
    /** Slowest door's load over the mean door load, permille. */
    val overloadPermille: Long,
)

/** A crowd scenario: the stop, then the passes without and with the guide. */
data class TraCrowdResult(
    val stop: TraStopResult,
    val unguided: TraCrowdPass?,
    val guided: TraCrowdPass?,
    val savedSec: Long,
    val improvementPermille: Long,
) {
    val formatted: String
        get() {
            val plain = unguided
            val guide = guided
            if (plain == null || guide == null) {
                return "crowd rejected(" + stop.reasons.joinToString(",") { it.rawValue } + ")"
            }
            return "crowd doors=${plain.doors.size} unguided=${plain.bottleneckSec}s@car${plain.bottleneckCar} " +
                "guided=${guide.bottleneckSec}s@car${guide.bottleneckCar} dwell=${plain.dwellSec}/${guide.dwellSec} " +
                "saved=${savedSec}s improve=${improvementPermille}‰ overload=${plain.overloadPermille}/${guide.overloadPermille}‰"
        }
}

/**
 * Spreads passengers over the open doors. Each access point's regular
 * passengers go `concentration` permille to the doors of the
 * `nearCarsPerAccess` open cars nearest it and the rest evenly to every
 * regular door; the 騰雲座艙 share boards only the business car's doors;
 * alighting passengers leave evenly from every open door.
 */
object TraBoardingCrowdModel {
    private data class OpenDoor(val car: Int, val centre: Long, val width: Long)

    fun pass(
        formation: TraFormation,
        platform: TraPlatform,
        stop: TraStopResult,
        boarding: Long,
        alighting: Long,
        concentration: Long,
    ): TraCrowdPass {
        val per = Registry.permilleDenominator
        val scale = Registry.loadScale
        val openCars = stop.cars.filter { it.number in stop.openCars }
        val business = formation.businessCar
        val doors = mutableListOf<OpenDoor>()
        for (car in openCars) {
            for (centre in car.doorCentresCm) {
                doors.add(OpenDoor(car.number, centre, car.doorWidthCm))
            }
        }
        val businessDoors = doors.indices.filter { doors[it].car == business }
        val regularDoors = doors.indices.filter { doors[it].car != business }
        val regularCars = openCars.filter { it.number != business }
        val share = if (businessDoors.isEmpty()) 0L else Registry.businessSharePermille
        val loads = LongArray(doors.size)
        val pool = boarding * (per - share)
        for (access in platform.accessPoints) {
            val base = pool * access.sharePermille
            val near = regularCars.sortedWith(
                compareBy<TraPlacedCar> { abs(it.centreCm - access.positionCm) }.thenBy { it.number },
            )
            val nearNumbers = near.take(Registry.nearCarsPerAccess.toInt()).map { it.number }.toSet()
            val nearDoors = regularDoors.filter { doors[it].car in nearNumbers }
            for (index in nearDoors) {
                loads[index] += base * concentration / nearDoors.size
            }
            for (index in regularDoors) {
                loads[index] += base * (per - concentration) / regularDoors.size
            }
        }
        for (index in businessDoors) {
            loads[index] += boarding * share * (scale / per) / businessDoors.size
        }
        for (index in doors.indices) {
            loads[index] += alighting * scale / doors.size
        }
        val entries = doors.indices.map { index ->
            TraDoorLoad(
                car = doors[index].car,
                centreCm = doors[index].centre,
                widthCm = doors[index].width,
                loadNano = loads[index],
                seconds = seconds(doors[index].width, loads[index]),
            )
        }
        val worst = entries.maxOfOrNull { it.seconds } ?: 0L
        val car = entries.firstOrNull { it.seconds == worst }?.car ?: 0
        val total = loads.sum()
        val overload = if (total > 0L) (loads.maxOrNull() ?: 0L) * doors.size * per / total else 0L
        return TraCrowdPass(
            concentrationPermille = concentration,
            doors = entries,
            bottleneckSec = worst,
            bottleneckCar = car,
            dwellSec = maxOf(Registry.minimumDwellSec, worst + Registry.doorCycleSec),
            overloadPermille = overload,
        )
    }

    /** Seconds one door needs for [load] nano-passengers, rounded up. */
    fun seconds(width: Long, load: Long): Long {
        val flow = if (width >= Registry.wideDoorMinimumWidthCm) {
            Registry.wideDoorFlowPerMinute
        } else {
            Registry.narrowDoorFlowPerMinute
        }
        return TraPlatformFitChecker.ceilDiv(load * Registry.secondsPerMinute, flow * Registry.loadScale)
    }

    fun evaluate(
        formation: TraFormation,
        platform: TraPlatform,
        stop: TraStopResult,
        boarding: Long,
        alighting: Long,
    ): TraCrowdResult {
        if (stop.verdict == TraStopVerdict.REJECTED) {
            return TraCrowdResult(stop = stop, unguided = null, guided = null, savedSec = 0L, improvementPermille = 0L)
        }
        val plain = pass(
            formation = formation,
            platform = platform,
            stop = stop,
            boarding = boarding,
            alighting = alighting,
            concentration = Registry.unguidedConcentrationPermille,
        )
        val guide = pass(
            formation = formation,
            platform = platform,
            stop = stop,
            boarding = boarding,
            alighting = alighting,
            concentration = Registry.guidedConcentrationPermille,
        )
        val improvement = if (plain.bottleneckSec > 0L) {
            (plain.bottleneckSec - guide.bottleneckSec) * Registry.permilleDenominator / plain.bottleneckSec
        } else {
            0L
        }
        return TraCrowdResult(
            stop = stop,
            unguided = plain,
            guided = guide,
            savedSec = plain.dwellSec - guide.dwellSec,
            improvementPermille = improvement,
        )
    }
}

/** One standard case's outcome. */
data class TraDoorCaseResult(
    val id: String,
    val expected: String,
    val actual: String,
)

/** Runs the sixteen standard cases. */
object TraDoorStandardCaseRunner {
    fun output(standard: TraDoorStandardCase): String {
        val scenario = Registry.scenario(standard.scenario)
        val formation = scenario?.let { Registry.formation(it.formation) }
        val platform = scenario?.let { Registry.platform(it.platform) }
        if (scenario == null || formation == null || platform == null) {
            return "unknownScenario(${standard.scenario})"
        }
        val stop = TraPlatformFitChecker.check(
            formation = formation,
            platform = platform,
            platformLengthCm = standard.platformLengthOverrideCm,
            policy = scenario.stopPolicy,
            headCm = scenario.headCm,
        )
        return when (scenario.kind) {
            TraDockingKind.STOP -> stop.formatted
            TraDockingKind.CROWD -> TraBoardingCrowdModel.evaluate(
                formation = formation,
                platform = platform,
                stop = stop,
                boarding = standard.boardingOverride ?: scenario.boardingPassengers,
                alighting = scenario.alightingPassengers,
            ).formatted
        }
    }

    fun results(): List<TraDoorCaseResult> =
        Registry.standardCases.map { TraDoorCaseResult(id = it.id, expected = it.expected, actual = output(it)) }

    /** The ids of the cases whose output differs from the registry. */
    fun mismatches(): List<String> = results().filter { it.actual != it.expected }.map { it.id }
}
