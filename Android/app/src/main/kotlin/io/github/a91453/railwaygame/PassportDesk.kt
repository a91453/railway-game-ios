package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine.Geo
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** A station of the running game as the passport asks of it. */
internal data class PassportStation(
    val name: String,
    val latitude: Double,
    val longitude: Double,
    /** [SightStation.takesVisitors]. */
    val takesVisitors: Boolean = false,
    /** Passengers boarded or alighted here yesterday, and it takes them still (iOS's station stamps). */
    val servedYesterday: Boolean = false,
    /** GameCore's number for it, which the trip log names it by. */
    val id: Long = 0,
    /** The people who got on or off here yesterday. */
    val passengersYesterday: Long = 0,
)

/**
 * Decision 2314: the passport of the game in play: the sights its trains reach, the districts'
 * pages and food in [store], (decision 2323) the city stamps and postcards in [railStore], and
 * (decision 2507) the station stamps and exploration missions in [stampStore].
 * Called on the GameCore thread; the screen reads [state]. Without a store (a look at the bundled
 * game) nothing is collected, as in iOS's demo. The game itself is never changed by it.
 */
internal class PassportDesk(
    private val store: StationPassportJournalStore?,
    private val railStore: RailPassportStore? = null,
    private val stampStore: StationStampRecordsStore? = null,
    private val now: () -> Long = { System.currentTimeMillis() / 1_000L },
) {
    data class State(
        /** The sights reached, by id; empty where the map has none. */
        val reached: Set<String> = emptySet(),
        val payload: PassportJournalSavePayload = PassportJournalSavePayload(),
        val notice: StationPassportJournalStore.Notice? = null,
        /** The railway passport; `null` until it is first read. */
        val rail: RailPassportStore.Opened? = null,
        /** Decision 2507: the station stamps and missions; `null` until first read, and where nothing is collected. */
        val stamps: StationStampRecordsStore.Opened? = null,
        /** The stamps collected last, those of one moment together, until the next are. */
        val news: List<StationStampRecord> = emptyList(),
        /** The game as the missions look at it. */
        val world: ExplorationBountyWorldSnapshot? = null,
        /** The real stations of the map in play, collected or not; empty while they are not read yet. */
        val stations: List<StationStampRecord> = emptyList(),
    )

    /**
     * Decision 2507: the real stations served on a day that has ended, whose stops are still to be
     * counted: each by GameCore's number, with the people who got on or off there.
     */
    class Tally(val places: Map<Long, Pair<StationPassportRegion, String>>, val passengers: Map<Pair<StationPassportRegion, String>, Long>)

    /** The real stations of the map called [regionId]. */
    private class Known(val regionId: String?, val real: RealStationIndex)

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state
    private val rides = PassportRideLegTracker()
    private var known: Known? = null

    /**
     * Takes in the stations of a map GameCore calls [regionId], as the passport is opened and once a
     * game day. [real] are that map's real stations, `null` while they are not read yet. Returns
     * whose stops of yesterday are worth counting, `null` for none.
     */
    fun look(
        regionId: String?,
        anchorLatitude: Double,
        stations: List<PassportStation>,
        real: RealStationIndex? = null,
        world: ExplorationBountyWorldSnapshot? = null,
    ): Tally? {
        val reached = if (!SightsPassportEngine.hasSights(regionId)) emptySet() else {
            SightsPassportEngine.reached(stations.map { SightStation(it.latitude, it.longitude, it.takesVisitors) }, anchorLatitude)
        }
        known = real?.let { Known(regionId, it) }
        _state.value = _state.value.copy(reached = reached, world = world, stations = real?.stamps.orEmpty())
        val calls = stations.filter { it.servedYesterday }
        val at = now()
        val served = if (real == null) emptyList() else calls.mapNotNull { call ->
            StationStampRecord.of(call.name, Geo(call.latitude, call.longitude), real, at)?.let { call to it }
        }
        collect(served.map { it.second }, at)
        // Decision 2323: at the same moment, the city each of them stands in.
        keep(if (real == null) RailPassportProgress.EMPTY else RailPassportStationMapper.progress(calls, real))
        val gold = _state.value.stamps?.records?.stamps.orEmpty()
            .filter { it.stops >= StationPassportLevel.GOLD.requiredStops }.mapTo(HashSet()) { it.place }
        val counted = served.filter { (_, stamp) -> stamp.place !in gold }
        if (stampStore == null || counted.isEmpty()) return null
        return Tally(
            counted.associate { (call, stamp) -> call.id to stamp.place },
            counted.groupBy({ it.second.place }, { it.first.passengersYesterday }).mapValues { (_, people) -> people.sum() },
        )
    }

    /** Decision 2507: adds a day's [stops], by GameCore's station number, and its passengers to the stamps of [tally]. */
    fun count(tally: Tally, stops: Map<Long, Long>) {
        val made = HashMap<Pair<StationPassportRegion, String>, Long>()
        for ((id, place) in tally.places) made[place] = (made[place] ?: 0) + (stops[id] ?: 0)
        openStamps { it.counting(tally.passengers.mapValues { (place, people) -> (made[place] ?: 0L) to people }) }
    }

    /**
     * Decision 2507: collects [found], brings the missions up to date, and opens the districts' page
     * of every station with a stamp, so that a page is never behind its stamp, even where its own
     * file was damaged.
     */
    private fun collect(found: List<StationStampRecord>, at: Long) {
        openStamps { records ->
            val all = records.collecting(found)
            all.merging(StationStampRecords(missions = StationMissions.reached(_state.value.world, all, at)))
        }
        val stamps = _state.value.stamps?.records?.stamps ?: found
        val served = stamps.mapNotNull { stamp -> pages(stamp.region)?.let { PassportServiceStamp(it, stamp.key, stamp.earnedAtEpochSec) } }
        record { DistrictStationPassportJournalEngine.recordService(it, served) }
    }

    /** The stamps' file with what [adding] makes of it, and with what could not be written before. */
    private fun openStamps(adding: (StationStampRecords) -> StationStampRecords) {
        val store = stampStore ?: return
        val held = _state.value.stamps
        var before = emptySet<Pair<StationPassportRegion, String>>()
        val opened = store.open { file ->
            val records = held?.records?.merging(file) ?: file
            before = records.stamps.mapTo(HashSet()) { it.place }
            adding(records)
        }
        // That it began again is told until the app is opened anew, as the food's is.
        val notice = opened.notice ?: held?.notice?.takeIf { it == StationPassportJournalStore.Notice.STARTED_AGAIN }
        // Where the file cannot be read, whether a stamp is new is not known.
        val isKnown = opened.notice != StationPassportJournalStore.Notice.NEWER_VERSION && opened.notice != StationPassportJournalStore.Notice.UNREADABLE
        val news = if (isKnown) opened.records.stamps.filter { it.place !in before } else emptyList()
        _state.value = _state.value.let { it.copy(stamps = opened.copy(notice = notice), news = news.ifEmpty { it.news }) }
    }

    /** The districts' region of a stamp's; `null` for one without pages. */
    private fun pages(region: StationPassportRegion): PassportRegionCode? = when (region) {
        StationPassportRegion.TAIWAN -> PassportRegionCode.TAIWAN
        StationPassportRegion.HONG_KONG -> PassportRegionCode.HONG_KONG
        StationPassportRegion.KYUSHU_YAMAGUCHI -> PassportRegionCode.KYUSHU
        StationPassportRegion.KANSAI -> PassportRegionCode.KANSAI
        StationPassportRegion.ROVANIEMI -> PassportRegionCode.ROVANIEMI
    }

    /**
     * Adds [calls] to the railway passport and its file. Most days bring nothing new, and the file is
     * then left alone; what could not be kept before is tried again. A city's stamp, a region or the
     * whole passport completed stays in [RailPassportStore.Opened.events] for the page to say until
     * the next one is.
     */
    private fun keep(calls: RailPassportProgress) {
        val held = _state.value.rail
        val isKept = held != null && (held.notice == null || held.notice == RailPassportStore.Notice.STARTED_AGAIN)
        if (held != null && isKept && held.progress.holds(calls)) return
        val opened = railStore?.open(held?.progress?.merging(calls) ?: calls) ?: RailPassportStore.Opened(RailPassportProgress.EMPTY)
        // That it began again is told until the app is opened anew, as the food's is.
        val notice = opened.notice ?: held?.notice?.takeIf { it == RailPassportStore.Notice.STARTED_AGAIN }
        val news = opened.events.filter { it.isMilestone }.ifEmpty { held?.events.orEmpty() }
        _state.value = _state.value.copy(rail = opened.copy(notice = notice, events = news))
    }

    /** Decision 2325: whether this game fills the railway passport; a look at the bundled game does not. */
    val keepsPostcards: Boolean get() = railStore != null

    /**
     * Decision 2325: keeps the postcards [ids] a picture just taken is, at once. What the file had
     * already is no news, so a landmark taken again is celebrated once only; `null` where nothing is
     * collected.
     */
    fun keepPostcards(ids: List<String>): RailPassportStore.SaveResult? {
        val store = railStore ?: return null
        // The passport first, if it was not read yet: with it, whether its file was damaged.
        if (_state.value.rail == null) keep(RailPassportProgress.EMPTY)
        val held = _state.value.rail
        val saved = store.save(ids.fold(held?.progress ?: RailPassportProgress.EMPTY) { progress, id -> progress.recording(id) })
        val notice = when (val status = saved.status) {
            RailPassportStore.SaveStatus.Written, RailPassportStore.SaveStatus.Unchanged ->
                held?.notice?.takeIf { it == RailPassportStore.Notice.STARTED_AGAIN }
            is RailPassportStore.SaveStatus.ReadOnly ->
                if (status.reason is RailPassportStore.LoadStatus.NewerVersion) RailPassportStore.Notice.NEWER_VERSION
                else RailPassportStore.Notice.UNREADABLE
            RailPassportStore.SaveStatus.Failed -> RailPassportStore.Notice.NOT_SAVED
        }
        val news = saved.events.filter { it.isMilestone }.ifEmpty { held?.events.orEmpty() }
        _state.value = _state.value.copy(rail = RailPassportStore.Opened(saved.progress, notice, news))
        return saved
    }

    /**
     * The followed train this moment, `null` when none is: [isInside] while the player rides at rail
     * level, [stop] the station it stands at. A whole ride there collects the station's stamp at once
     * (decision 2507) and unlocks its food. An empty run or a goods train ([carriesPassengers]) does
     * neither, as nobody can ride it.
     */
    fun observe(regionId: String?, train: Long?, isInside: Boolean, carriesPassengers: Boolean = true, stop: () -> Pair<Int, PassportStation>?) {
        if (store == null && stampStore == null) return
        var stands: PassportStation? = null
        val sighting = train?.takeIf { carriesPassengers }?.let {
            val at = stop()
            stands = at?.second
            PassportRideLegTracker.Sighting(
                it, isInside, at?.let { (index, place) -> PassportRideLegTracker.Stop(index, place.latitude, place.longitude) }, now(),
            )
        }
        val ride = rides.observe(sighting)?.takeIf { it.leg.isQualified } ?: return
        val place = stands ?: return
        // Where the real stations are not read yet there is none to tell it from the player's own.
        val real = known?.takeIf { it.regionId == regionId }?.real ?: return
        val stamp = StationStampRecord.of(place.name, Geo(place.latitude, place.longitude), real, ride.atEpochSec) ?: return
        collect(listOf(stamp), ride.atEpochSec)
        val region = pages(stamp.region) ?: return
        val entry = DistrictStationPassportJournalSpec.stations.firstOrNull { it.region == region && it.stationKey == stamp.key } ?: return
        record { DistrictStationPassportJournalEngine.recordRide(it, entry.id, ride.leg, ride.atEpochSec) }
    }

    private fun record(adding: (PassportJournalSavePayload) -> PassportJournalSavePayload) {
        // With what could not be written before.
        val opened = store?.open { adding(DistrictStationPassportJournalEngine.merge(it, _state.value.payload)) } ?: return
        // That it began again is told until the app is opened anew; the next reading finds nothing wrong.
        val notice = opened.notice ?: _state.value.notice?.takeIf { it == StationPassportJournalStore.Notice.STARTED_AGAIN }
        _state.value = _state.value.copy(payload = opened.payload, notice = notice)
    }
}
