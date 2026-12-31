package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DistrictStationPassportJournalSpec as Spec

/*
 * Decision 2087: the arithmetic of the passport's district and local-food pages, rule
 * by rule the same as iOS's
 * (Sources/GamePresentation/DistrictStationPassportJournalEngine.swift). Every
 * function is pure and works on whole numbers alone, so it may be called from any
 * thread. A finished line earns a badge and nothing else: no money and no game rule
 * is touched here.
 *
 * The file on disk is iOS's alone for now (StationPassportJournalStore.swift).
 */

/** One ride to a station, as the caller watched it. */
internal data class RideLegQualification(
    /** The player looked out of the window or from the cab. */
    val isWindowOrCabView: Boolean,
    /** The ride began at the stop before this one, or earlier. */
    val boardedAtPreviousStop: Boolean,
    /** The player stayed on the train all the way. */
    val isContinuous: Boolean,
    /** The train stopped at this station and opened its doors. */
    val doorsOpenedOnArrival: Boolean,
    /** Between the two stops. */
    val distanceM: Long,
    val elapsedSec: Long,
) {
    /** Whether it is a whole ride, and not a jump into a train at the platform. */
    val isQualified: Boolean
        get() = isWindowOrCabView && boardedAtPreviousStop && isContinuous && doorsOpenedOnArrival &&
            (distanceM >= Spec.MINIMUM_RIDE_DISTANCE_M || elapsedSec >= Spec.MINIMUM_RIDE_ELAPSED_SEC)
}

/** A station the player's trains served, and when it was first known. */
internal data class PassportServiceStamp(
    val region: PassportRegionCode,
    /** The key of its stamp. */
    val stationKey: String,
    val earnedAtEpochSec: Long,
)

/** When each step of one page was first done. */
internal data class PassportJournalRecord(
    val entryID: String,
    val openedAtEpochSec: Long?,
    val foodAtEpochSec: Long?,
    val colorAtEpochSec: Long?,
) {
    val isEmpty: Boolean get() = openedAtEpochSec == null && foodAtEpochSec == null && colorAtEpochSec == null

    /** The earlier of each time. */
    fun mergedWith(other: PassportJournalRecord) = PassportJournalRecord(
        entryID,
        earlier(openedAtEpochSec, other.openedAtEpochSec),
        earlier(foodAtEpochSec, other.foodAtEpochSec),
        earlier(colorAtEpochSec, other.colorAtEpochSec),
    )

    private fun earlier(a: Long?, b: Long?): Long? = if (a == null) b else if (b == null) a else minOf(a, b)
}

/** The order of the UTF-8 bytes, as Swift's `utf8` has it: not `String`'s own, which is UTF-16's. */
private val byBytes = Comparator<String> { a, b ->
    val x = a.toByteArray()
    val y = b.toByteArray()
    val at = (0 until minOf(x.size, y.size)).firstOrNull { x[it] != y[it] }
    if (at == null) x.size.compareTo(y.size) else x[at].toUByte().compareTo(y[at].toUByte())
}

/**
 * What is kept of the passport: one record a page, in the order of the bytes of their
 * IDs, whatever order they came in. Records of pages this build does not know are kept
 * too. A later save version may hold it as it is.
 */
internal class PassportJournalSavePayload(
    records: List<PassportJournalRecord> = emptyList(),
    val schemaVersion: Long = Spec.CURRENT_SCHEMA_VERSION,
) {
    val records: List<PassportJournalRecord> = normalized(records)

    override fun equals(other: Any?) =
        other is PassportJournalSavePayload && other.schemaVersion == schemaVersion && other.records == records

    override fun hashCode() = 31 * schemaVersion.hashCode() + records.hashCode()

    private companion object {
        fun normalized(records: List<PassportJournalRecord>): List<PassportJournalRecord> {
            val result = mutableListOf<PassportJournalRecord>()
            for (record in records.filter { !it.isEmpty }.sortedWith(compareBy(byBytes) { it.entryID })) {
                val last = result.lastOrNull()
                if (last != null && last.entryID == record.entryID) {
                    result[result.lastIndex] = last.mergedWith(record)
                } else {
                    result += record
                }
            }
            return result
        }
    }
}

/** A page of the passport as a screen shows it. */
internal data class PassportStationState(
    val entry: PassportStationEntrySpec,
    val stage: PassportUnlockStage,
    /** `null` where nothing of it is collected. */
    val record: PassportJournalRecord?,
) {
    val id: String get() = entry.id

    /** The steps there are: 3 with an indoor walk, 2 without. */
    val totalSteps: Int get() = if (entry.hasIndoorWalk) 3 else 2
    val doneSteps: Int get() = stage.rawValue
    val isComplete: Boolean get() = doneSteps == totalSteps
}

/** A line's badge: all its active stations complete. */
internal data class PassportLineBadge(val lineGroupID: String, val completed: Int, val total: Int) {
    val isEarned: Boolean get() = completed == total
}

internal data class PassportJournal(
    /**
     * Every active page of the regions asked for, and the retired ones the player has,
     * in the catalogue's order.
     */
    val stations: List<PassportStationState>,
    /** Of the active pages. */
    val completedStations: Int,
    val totalStations: Int,
    /**
     * Every food the player has, each once, in the order of the bytes of their IDs; a
     * retired page's too.
     */
    val collectedFoodIDs: List<String>,
    /** Of the foods of the active pages. */
    val completedFoods: Int,
    val totalFoods: Int,
    /** The lines with an active page, in the catalogue's order. */
    val lineBadges: List<PassportLineBadge>,
)

internal object DistrictStationPassportJournalEngine {
    /**
     * The two passports as one: the earlier of each page's three times. The order and
     * the number of times they are merged make no difference.
     */
    fun merge(lhs: PassportJournalSavePayload, rhs: PassportJournalSavePayload) =
        PassportJournalSavePayload(lhs.records + rhs.records, maxOf(lhs.schemaVersion, rhs.schemaVersion))

    /** Opens the pages of the stations served. All the stamps there are may be given every time. */
    fun recordService(
        payload: PassportJournalSavePayload,
        stamps: List<PassportServiceStamp>,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: List<PassportStationEntrySpec> = Spec.stations,
    ): PassportJournalSavePayload = adding(
        entries.filter { isCollectable(it, activeRegions) }.flatMap { entry ->
            stamps.filter { it.region == entry.region && it.stationKey == entry.stationKey }
                .map { PassportJournalRecord(entry.id, it.earnedAtEpochSec, null, null) }
        },
        payload,
    )

    /**
     * Opens a station's food page for a whole ride there; the page itself too, as a
     * train that stops there serves it.
     */
    fun recordRide(
        payload: PassportJournalSavePayload,
        entryID: String,
        leg: RideLegQualification,
        atEpochSec: Long,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: List<PassportStationEntrySpec> = Spec.stations,
    ): PassportJournalSavePayload {
        val entry = entries.firstOrNull { it.id == entryID }
        if (!leg.isQualified || entry == null || !isCollectable(entry, activeRegions)) return payload
        return adding(listOf(PassportJournalRecord(entry.id, atEpochSec, atEpochSec, null)), payload)
    }

    /**
     * Colours a station's stamp at the desk inside. Before the ride there it is kept,
     * and counts once the ride is done.
     */
    fun recordWalk(
        payload: PassportJournalSavePayload,
        entryID: String,
        atEpochSec: Long,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: List<PassportStationEntrySpec> = Spec.stations,
    ): PassportJournalSavePayload {
        val entry = entries.firstOrNull { it.id == entryID }
        if (entry == null || !entry.hasIndoorWalk || !isCollectable(entry, activeRegions)) return payload
        return adding(listOf(PassportJournalRecord(entry.id, atEpochSec, null, atEpochSec)), payload)
    }

    private fun isCollectable(entry: PassportStationEntrySpec, regions: Set<PassportRegionCode>) =
        entry.lifecycle == PassportEntryLifecycle.ACTIVE && entry.region in regions

    private fun adding(records: List<PassportJournalRecord>, payload: PassportJournalSavePayload) =
        PassportJournalSavePayload(payload.records + records, payload.schemaVersion)

    /**
     * How far a page is open. The steps go in order: the colour waits for the ride, and
     * there is none without an indoor walk.
     */
    fun stage(record: PassportJournalRecord?, hasIndoorWalk: Boolean): PassportUnlockStage = when {
        record == null || record.isEmpty -> PassportUnlockStage.LOCKED
        record.foodAtEpochSec == null -> PassportUnlockStage.OPENED_BY_SERVICE
        hasIndoorWalk && record.colorAtEpochSec != null -> PassportUnlockStage.COLOR_BY_WALK
        else -> PassportUnlockStage.FOOD_BY_RIDE
    }

    /**
     * The passport as a screen shows it. Nothing of a region outside [activeRegions] is
     * in it, whatever the payload has.
     */
    fun journal(
        payload: PassportJournalSavePayload,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: List<PassportStationEntrySpec> = Spec.stations,
    ): PassportJournal {
        val records = payload.records.associateBy { it.entryID }
        val stations = entries.filter { it.region in activeRegions }
            .map { PassportStationState(it, stage(records[it.id], it.hasIndoorWalk), records[it.id]) }
            .filter { it.entry.lifecycle == PassportEntryLifecycle.ACTIVE || it.stage > PassportUnlockStage.LOCKED }
        val active = stations.filter { it.entry.lifecycle == PassportEntryLifecycle.ACTIVE }
        val collected = stations.filter { it.stage >= PassportUnlockStage.FOOD_BY_RIDE }.map { it.entry.foodItemID }.toSet()
        val foods = active.map { it.entry.foodItemID }.toSet()
        return PassportJournal(
            stations = stations,
            completedStations = active.count { it.isComplete },
            totalStations = active.size,
            collectedFoodIDs = collected.sortedWith(byBytes),
            completedFoods = foods.intersect(collected).size,
            totalFoods = foods.size,
            lineBadges = active.groupBy { it.entry.lineGroupID }
                .map { (line, onLine) -> PassportLineBadge(line, onLine.count { it.isComplete }, onLine.size) },
        )
    }

    /** `v1{id=opened/food/color;…}`, with `-` for a time there is none of. */
    fun line(payload: PassportJournalSavePayload): String =
        payload.records.joinToString(";", "v${payload.schemaVersion}{", "}") {
            "${it.entryID}=${it.openedAtEpochSec ?: "-"}/${it.foodAtEpochSec ?: "-"}/${it.colorAtEpochSec ?: "-"}"
        }

    /**
     * The pages with something on them (`+` complete, `~` retired), the counts, the
     * foods and the line badges (`+` earned).
     */
    fun line(journal: PassportJournal): String {
        val open = journal.stations.filter { it.stage > PassportUnlockStage.LOCKED }.joinToString(" ") {
            "${it.id}=${it.doneSteps}/${it.totalSteps}${if (it.isComplete) "+" else ""}" +
                if (it.entry.lifecycle == PassportEntryLifecycle.RETIRED) "~" else ""
        }
        val lines = journal.lineBadges.joinToString(" ") { "${it.lineGroupID}=${it.completed}/${it.total}${if (it.isEarned) "+" else ""}" }
        return "shown=${journal.stations.size} open=[$open]" +
            " done=${journal.completedStations}/${journal.totalStations}" +
            " food=${journal.completedFoods}/${journal.totalFoods}[${journal.collectedFoodIDs.joinToString(" ")}]" +
            " lines=[$lines]"
    }

    /** The answer to one of the worked cases. */
    fun answer(question: PassportStandardCase): String {
        val entries = if (question.usesCatalogue) Spec.stations else Spec.caseStations
        val regions = question.activeRegions
        val payloads = question.payloads.map { PassportJournalSavePayload(it) }
        val empty = PassportJournalSavePayload()
        var payload = payloads.fold(empty) { sum, next -> merge(sum, next) }
        // The same passports the other way round, grouped from the right, and each
        // merged twice.
        val commutes = payloads.fold(empty) { sum, next -> merge(next, sum) } == payload
        val associates = payloads.foldRight(empty) { next, sum -> merge(next, sum) } == payload
        val idempotent = merge(payload, payload) == payload && payloads.fold(payload) { sum, next -> merge(sum, next) } == payload
        for (event in question.events) {
            payload = when (event) {
                is PassportStandardCase.Event.Service ->
                    recordService(payload, listOf(PassportServiceStamp(event.region, event.stationKey, event.atEpochSec)), regions, entries)
                is PassportStandardCase.Event.Ride -> recordRide(payload, event.entryID, event.leg, event.atEpochSec, regions, entries)
                is PassportStandardCase.Event.Walk -> recordWalk(payload, event.entryID, event.atEpochSec, regions, entries)
            }
        }
        return "${question.id} ${line(payload)} ${line(journal(payload, regions, entries))} merge=$commutes,$associates,$idempotent"
    }
}
