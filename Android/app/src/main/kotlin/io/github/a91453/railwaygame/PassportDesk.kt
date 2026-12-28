package io.github.a91453.railwaygame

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
)

/**
 * Decision 2314: the passport of the game in play: the sights its trains reach, the districts'
 * pages and food in [store], and (decision 2323) the city stamps and postcards in [railStore].
 * Called on the GameCore thread; the screen reads [state]. Without a store (a look at the bundled
 * game) nothing is collected, as in iOS's demo. The game itself is never changed by it.
 */
internal class PassportDesk(
    private val store: StationPassportJournalStore?,
    private val railStore: RailPassportStore? = null,
    private val now: () -> Long = { System.currentTimeMillis() / 1_000L },
) {
    data class State(
        /** The sights reached, by id; empty where the map has none. */
        val reached: Set<String> = emptySet(),
        val payload: PassportJournalSavePayload = PassportJournalSavePayload(),
        val notice: StationPassportJournalStore.Notice? = null,
        /** The railway passport; `null` until it is first read. */
        val rail: RailPassportStore.Opened? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state
    private val rides = PassportRideLegTracker()

    /**
     * Takes in the stations of a map GameCore calls [regionId], as the passport is opened and once a
     * game day. [real] are that map's real stations, `null` while they are not read yet.
     */
    fun look(regionId: String?, anchorLatitude: Double, stations: List<PassportStation>, real: RealStationIndex? = null) {
        val reached = if (!SightsPassportEngine.hasSights(regionId)) emptySet() else {
            SightsPassportEngine.reached(stations.map { SightStation(it.latitude, it.longitude, it.takesVisitors) }, anchorLatitude)
        }
        _state.value = _state.value.copy(reached = reached)
        val region = DistrictJournalPresenter.homeRegion(regionId)
        val served = if (region == null) emptyList() else stations.filter { it.servedYesterday }.map {
            PassportServiceStamp(region, SeasonalTourismStationKey.stationKey(it.name), now())
        }
        record { DistrictStationPassportJournalEngine.recordService(it, served) }
        // Decision 2323: at the same moment, the city each of them stands in.
        val calls = stations.filter { it.servedYesterday }
        keep(if (real == null) RailPassportProgress.EMPTY else RailPassportStationMapper.progress(calls, real))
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
     * level, [stop] the station it stands at. A whole ride there unlocks the station's food.
     */
    fun observe(regionId: String?, train: Long?, isInside: Boolean, stop: () -> Pair<Int, PassportStation>?) {
        if (store == null) return
        var stands: PassportStation? = null
        val sighting = train?.let {
            val at = stop()
            stands = at?.second
            PassportRideLegTracker.Sighting(
                it, isInside, at?.let { (index, place) -> PassportRideLegTracker.Stop(index, place.latitude, place.longitude) }, now(),
            )
        }
        val ride = rides.observe(sighting)?.takeIf { it.leg.isQualified } ?: return
        val region = DistrictJournalPresenter.homeRegion(regionId) ?: return
        val key = SeasonalTourismStationKey.stationKey(stands?.name ?: return)
        val entry = DistrictStationPassportJournalSpec.stations.firstOrNull { it.region == region && it.stationKey == key } ?: return
        record { DistrictStationPassportJournalEngine.recordRide(it, entry.id, ride.leg, ride.atEpochSec) }
    }

    private fun record(adding: (PassportJournalSavePayload) -> PassportJournalSavePayload) {
        val opened = store?.open(adding) ?: return
        // That it began again is told until the app is opened anew; the next reading finds nothing wrong.
        val notice = opened.notice ?: _state.value.notice?.takeIf { it == StationPassportJournalStore.Notice.STARTED_AGAIN }
        _state.value = _state.value.copy(payload = opened.payload, notice = notice)
    }
}
