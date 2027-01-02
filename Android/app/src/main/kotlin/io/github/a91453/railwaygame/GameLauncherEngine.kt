package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.MapPackDownloadsEngine.OverseasMap
import io.github.a91453.railwaygame.SaveLibraryEngine.Entry
import io.github.a91453.railwaygame.SaveLibraryEngine.Kind
import io.github.a91453.railwaygame.SaveLibraryEngine.NewsLogData
import io.github.a91453.railwaygame.SaveLibraryEngine.SaveError
import io.github.a91453.railwaygame.SaveLibraryEngine.SaveLibrary
import io.github.a91453.railwaygame.SaveLibraryEngine.SaveLibraryException
import io.github.a91453.railwaygame.SaveLibraryEngine.SavedMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/** Decision 2217. GameLauncher.swift, rule for rule. The launcher itself belongs to one thread, as the
 * Swift one to the main actor; its two [Queue]s may be run on others. Dates are epoch seconds. The
 * host makes the worlds, reads the files and plays the sounds. */
internal object GameLauncherEngine {
    const val autosaveInterval = 900L
    const val meterIntervalMillis = 250L
    const val loadingScreenDelayMillis = 300L
    const val preferencesFileName = "launcher-preferences.data"
    /** `SharedNetwork.maximumBytes`. */
    const val maximumSaveBytes = 64 shl 20
    val highStartCostRealLineRegions = setOf(OverseasMap.FUKUOKA.rawValue, OverseasMap.KANSAI.rawValue)

    private fun integer(s: String): Long? =
        if (s.drop(if (s.startsWith('+') || s.startsWith('-')) 1 else 0).all { it in '0'..'9' })
            s.toLongOrNull() else null

    fun secondOfDay(time: String): Long? {
        if (time.length != 5 || time[2] != ':') return null
        val hour = integer(time.take(2)) ?: return null
        val minute = integer(time.takeLast(2)) ?: return null
        return if (hour in 0..23 && minute in 0..59) hour * 3600 + minute * 60 else null
    }

    data class DemoTime(val fastTicks: Long, val x10Ticks: Long, val paused: Boolean)
    fun demoTime(time: String, paused: Boolean) = secondOfDay(time)?.let { DemoTime(it / 600, it % 600, paused) }

    fun withFreePlayFunds(world: GameWorld): GameWorld {
        if (world.accounts.mode != EconomyMode.FREE || world.accounts.openedAt == null || world.economy.unlimitedFunds) return world
        return world.deepCopy().apply { economy = economy.copy(unlimitedFunds = true) }
    }

    fun achievementScope(id: String?) = if (id == "history.pingxi") setOf("challengeGold", "pingxi") else null

    /** `WholeTaiwan.anchor` and `WholeTaiwan.bounds`. */
    val wholeTaiwanAnchor = requireNotNull(GeoAnchor.create(236_116_811, 1_206_500_000))
    val wholeTaiwanBounds = CatalogWorldBounds(18_278_391, 24_938_704)
    fun isWholeTaiwan(world: GameWorld) = world.geoAnchor == wholeTaiwanAnchor && world.bounds == wholeTaiwanBounds

    /** Decision 2599: realistic-rule cap for a whole-Taiwan game (Taipei urban baseline, 37.0%). */
    const val wholeTaiwanModeShiftCap = 370L

    /** Decision 2599: realistic-rule cap for an overseas map; stays on the national fallback until regional surveys are added. */
    fun overseasModeShiftCap(city: OverseasMap): Long = when (city) {
        OverseasMap.HONG_KONG, OverseasMap.ROVANIEMI, OverseasMap.FUKUOKA, OverseasMap.KANSAI, OverseasMap.TOKYO ->
            ModeShift.NATIONAL_SHARE
    }

    /** `OverseasMap.partFolder(forStartIndex:)`: the part the chosen start lies in. */
    fun partFolder(city: OverseasMap, start: Int): String? = when (city) {
        OverseasMap.KANSAI -> listOf("kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama")
        OverseasMap.TOKYO -> city.partFolders
        OverseasMap.FUKUOKA -> listOf("fukuoka-saga", "fukuoka-kumamoto", "fukuoka-nagasaki", "fukuoka-kagoshima",
            "fukuoka-yamaguchi", "fukuoka-oita", "fukuoka-miyazaki")
        else -> emptyList()
    }.getOrNull(start - 1)

    /** The ids of `Tutorial.standardSteps`, which a step to start at is looked up in, not lesson 1's guide. */
    val tutorialSteps = listOf(
        "build.network", "map.move", "track.draw", "track.build", "station.mode", "station.first.site",
        "station.first.build", "station.second.site", "station.second.build", "build.done", "line.open",
        "line.stations", "line.create", "line.staff", "time.play", "first.fare", "line.card.open",
        "line.card.read", "station.select", "station.ridership", "end",
    )

    data class Lesson(val id: String, val number: Int, val guide: List<String> = emptyList())
    /** `Lesson.all`: ids, numbers and the ids of each guide's steps. */
    val allLessons = listOf(
        Lesson("lesson.1", 1, listOf(
            "build.network", "map.move", "track.draw", "track.build", "station.mode", "station.first.site",
            "station.first.build", "station.second.site", "station.second.build", "build.done", "line.open",
            "line.stations", "line.create", "time.play", "first.fare",
        )),
        Lesson("lesson.2", 2, listOf(
            "lesson.extend", "lesson.2.track", "track.build", "station.mode", "lesson.2.site",
            "station.first.build", "lesson.2.done", "lesson.2.station", "lesson.2.lines", "lesson.2.add",
            "line.card.open", "line.card.read", "station.select", "station.ridership",
        )),
        Lesson("lesson.3", 3, listOf("lesson.3.lines", "lesson.addTrain", "lesson.3.loop", "time.play")),
        Lesson("lesson.4", 4, listOf(
            "lesson.4", "lesson.4.track", "track.build", "station.mode", "lesson.4.site",
            "station.first.build", "lesson.4.done", "line.open", "lesson.4.stations", "line.create",
            "time.play",
        )),
        Lesson("lesson.5", 5, listOf("lesson.5", "lesson.5.double", "lesson.5.build", "time.play")),
        Lesson("lesson.6", 6, listOf(
            "lesson.6", "lesson.6.advanced", "lesson.6.hours", "lesson.6.headway", "lesson.6.pattern",
            "time.play",
        )),
        Lesson("lesson.7", 7, listOf(
            "lesson.7", "lesson.7.mode", "lesson.7.end", "lesson.7.build", "lesson.7.done", "lesson.7.lines",
            "lesson.7.depot", "lesson.7.hours", "time.play",
        )),
        Lesson("lesson.8", 8, listOf(
            "lesson.8", "lesson.8.panel", "lesson.8.yard", "lesson.8.second", "lesson.8.panel2",
            "lesson.8.yard2", "line.open", "lesson.8.stations", "lesson.8.freight", "time.play",
        )),
        Lesson("lesson.9", 9, listOf(
            "lesson.9", "lesson.9.track", "track.build", "station.mode", "lesson.9.site",
            "station.first.build", "lesson.9.done", "line.open", "lesson.9.stations", "line.create",
            "lesson.9.buildings", "lesson.9.hotel", "lesson.9.site.hotel", "lesson.9.put", "time.play",
        )),
        Lesson("lesson.10", 10, listOf("lesson.10", "time.play")),
    )

    data class LessonPlay(val seconds: Long = 0, val passedAfter: Long? = null, val step: String? = null, val starts: Long = 0)
    data class Preferences(
        val hasLaunched: Boolean = false,
        val tutorialCompleted: Boolean = false,
        val firstGameCardDismissed: Boolean = false,
        val tutorialStepToResume: String? = null,
        val lessonStars: Map<String, Int> = emptyMap(),
        val lessonPlays: Map<String, LessonPlay> = emptyMap(),
        val whatsNewSeen: String? = null,
        val firstLineGuide: String? = null,
        val airRoutesOpened: List<String>? = null,
        val freeMap: String? = null,
        val airRouteBest: Map<String, Long>? = null,
        val airMapsChosen: Boolean? = null,
        val taiwanPlusEnabled: Boolean? = null,
        val christmasLiveries: Map<String, List<Long>> = emptyMap(),
        val openingLiveries: Map<String, List<Long>> = emptyMap(),
        val trainPaints: Map<String, Map<String, Map<String, String>>> = emptyMap(),
        val newGameOptions: Options = Options(),
    )

    data class Options(val realGround: Boolean = true, val buysMap: Boolean = true, val settings: Map<String, String> = emptyMap())
    data class StarterEvidence(val freeMap: String?, val opened: List<String>, val candidates: List<Entry>)
    enum class Access { OPEN, NEEDS_FREE_PICK, LOCKED }

    /** `IAPStarterClaimFlowResult`, as `takeMap` tells them apart. */
    sealed interface Claim {
        data class Claimed(val mapID: String) : Claim
        data class StorageUnavailable(val message: String) : Claim
        data object Blocked : Claim
    }
    data class Paywall(
        val region: (String) -> AppStoreIAPRegion?,
        val canStart: (AppStoreIAPRegion) -> Boolean,
        val claimable: Set<AppStoreIAPRegion>,
        val claim: (AppStoreIAPRegion) -> Claim,
        val confirmTitle: (AppStoreIAPRegion) -> String,
        val confirmOK: (AppStoreIAPRegion) -> String,
        val confirmBody: String,
        val cancel: String,
        /** `canReadStarterRegion`: why it is not known if a free region was chosen already, or `null`. Claims nothing. */
        val unreadable: () -> String? = { null },
        /** `MapUnlockCopy.settingsStatus`, said when a map closed while it was built. */
        val status: () -> String = { "" },
    )

    /** The flights between maps (`AirRoutes`) while there is no paywall. */
    interface AirMaps {
        fun canStart(id: String): Boolean = true
        fun howToOpen(id: String): String = ""
        /** The region's name while `id` would be the player's first map, or `null`. */
        fun firstMapName(id: String): String? = null
        /** `checkAirRoutes(of:)`: opens what the session's flights earned. */
        fun check(session: Session) = Unit
        /** Hands the session what is open now, the map it is on kept. */
        fun sync(session: Session) = Unit
    }

    enum class Reason { NOT_READ, NOT_DOWNLOADED, UNREADABLE, OUTDATED }
    data class UnplayableMap(val city: OverseasMap, val reason: Reason)
    data class Place(val city: OverseasMap, val holds: (SavedMap) -> Boolean) {
        companion object {
            fun fromManifest(city: OverseasMap, bytes: ByteArray): Place? {
                val layout = OverseasMapsEngine.Layout.fromManifest(bytes) ?: return null
                return Place(city) { layout.holds(MapRulesWorld(it.bounds, it.geoAnchor, it.geoAnchorBounds)) }
            }
        }
    }
    data class Ground(
        val place: Place,
        val covers: (GeoAnchor) -> Boolean,
        val grow: (GameWorld) -> GameWorld? = { null },
        val needed: (GameWorld) -> Set<String> = { emptySet() },
        val activeParts: Set<String>? = null,
        val layers: Map<String, Any> = emptyMap(),
    ) {
        val city get() = place.city
    }

    data class Issue(val file: String, val reason: String)
    data class RealWorldData(
        val layers: Map<String, Any> = emptyMap(),
        val overseas: List<Ground> = emptyList(),
        val awaited: List<Place> = emptyList(),
        val unreadable: List<Place> = emptyList(),
        val issues: List<Issue> = emptyList(),
    ) {
        fun ground(map: SavedMap) = overseas.firstOrNull { it.place.holds(map) }
        fun water(map: SavedMap, waiting: List<Place> = emptyList()): Any? {
            val ground = ground(map)
            if (ground != null) return ground.layers["water"]
            return if (waiting.any { it.holds(map) }) null else layers["water"]
        }

        companion object {
            /** Decoders attach child grids to their parent. A failed optional road-level grid is silent. */
            fun load(
                cities: Set<OverseasMap> = MapPackDownloadsEngine.OPEN_CITIES,
                grid: (file: String, parent: Any?) -> Any,
                addNoBuild: (OverseasMap, Any?) -> Unit,
                railways: () -> Pair<Any?, List<Issue>>,
                hasPack: (OverseasMap) -> Boolean,
                readGround: (OverseasMap) -> Ground,
                manifest: (OverseasMap, Boolean) -> Place?,
            ): RealWorldData {
                val layers = mutableMapOf<String, Any>()
                val issues = mutableListOf<Issue>()
                fun read(key: String, file: String, parent: String? = null, silent: Boolean = false) {
                    if (parent != null && parent !in layers) return
                    try {
                        layers[key] = grid(file, layers[parent])
                    } catch (error: Exception) {
                        if (!silent) issues.add(Issue(file, error.toString()))
                    }
                }
                val ordered = OverseasMap.entries.filter { it in cities }
                read("population", "taiwan_population.json")
                read("places", "taiwan_places.json")
                read("noBuild", "taiwan_no_build.json", "places")
                read("houses", "taiwan_registry_houses.dat", "noBuild")
                ordered.forEach { addNoBuild(it, layers["places"]) }
                read("water", "taiwan_water.json")
                read("heights", "taiwan_heights.dat")
                read("levels", "taiwan_road_levels.dat", "heights", true)
                read("coverage", "taiwan_coverage.dat")
                read("landPrice", "taiwan_land_price.dat", "coverage")
                read("placeNames", "taiwan_place_names.json")
                read("landmarks", "taiwan_station_landmarks.json", "placeNames")
                val (rails, errors) = railways()
                if (rails != null) layers["railways"] = rails
                val grounds = mutableListOf<Ground>()
                val awaited = mutableListOf<Place>()
                val unreadable = mutableListOf<Place>()
                for (city in ordered) {
                    if (!hasPack(city)) {
                        manifest(city, false)?.let(awaited::add)
                        continue
                    }
                    try {
                        grounds.add(readGround(city))
                    } catch (error: Exception) {
                        issues.add(Issue("MapPacks/${city.packFolder}/pack.json", error.toString()))
                        manifest(city, true)?.let(unreadable::add)
                    }
                }
                read("realBuses", "real_buses_index.json")
                read("coaches", "coach_network.json")
                read("sightVisitors", "taiwan_sight_visitors.json")
                val reported = (issues + errors).filter { issue -> awaited.none { issue.file == "MapPacks/${it.city.packFolder}" } }
                // The issues are taken before this last file is read, so its own is never listed, as in Swift.
                read("landCover", "taiwan_landcover.dat")
                return RealWorldData(layers, grounds, awaited, unreadable, reported)
            }
        }
    }

    enum class Step { COUNTING_PEOPLE, LAYING_OUT_MAP, SHAPING_GROUND, READING_ROADS, LAYING_LINE, READING_SAVE }

    /** What the loading screen shows (`RealWorldLoading`). */
    data class RealWorldLoading(
        val place: String?, val steps: List<Step>, val backToGame: Boolean = false, val done: Int = 0, val stepShare: Double = 0.0,
    ) {
        val isDone get() = done == steps.size
        val fraction get() = if (steps.isEmpty()) 0.0 else minOf(1.0, (done + stepShare.coerceIn(0.0, 1.0)) / steps.size)
        fun advanced() = copy(done = minOf(done + 1, steps.size), stepShare = 0.0)
        fun counting(share: Double) = copy(stepShare = maxOf(stepShare, share.coerceIn(0.0, 1.0)))
    }

    /** One loading; [share] and [cancelled] are shared with the step running on another thread (`LoadingMeter`). */
    class LoadingRun(loading: RealWorldLoading, val undo: () -> Unit = {}) {
        var loading = loading
            private set
        @Volatile var cancelled = false
            private set
        @Volatile var share = 0.0
        fun cancel() {
            cancelled = true
        }
        fun advance(): Boolean {
            if (!cancelled) loading = loading.advanced()
            return !cancelled
        }
        /** Shows the share of the running step, looked at every [meterIntervalMillis]. */
        fun count() {
            if (!cancelled) loading = loading.counting(share)
        }
    }

    enum class Layout { STANDARD, EXPANSION, ON_DEMAND, WHOLE_TAIWAN, OVERSEAS }
    data class WorldPlan(
        val layout: Layout, val options: Options, val anchor: GeoAnchor? = null,
        val ground: Ground? = null, val wholeMap: Boolean = false, val start: Int = 0,
        val ridersStep: Long? = null, val buysMap: Boolean = false,
        val land: List<CityLandCell>? = null, val water: List<LandBlockPosition> = emptyList(),
        val steep: List<LandBlockPosition> = emptyList(),
    )
    interface WorldBuilder {
        fun ridersStep(anchor: GeoAnchor, data: RealWorldData): Long
        /** `null` where no one lives or works (`LandImport.cells`). */
        fun land(anchor: GeoAnchor, population: Any, places: Any?, water: Any?): List<CityLandCell>?
        fun cover(anchor: GeoAnchor, cells: List<CityLandCell>, coverage: Any): List<CityLandCell>
        fun water(anchor: GeoAnchor, grid: Any): List<LandBlockPosition>
        fun steep(anchor: GeoAnchor, grid: Any): List<LandBlockPosition>
        fun setLandLocations(world: GameWorld, anchor: GeoAnchor, prices: Any)
        fun applyOptions(world: GameWorld, options: Options, anchor: GeoAnchor?, placeNames: Any?, modeShiftCap: Long? = null)
        fun layOut(plan: WorldPlan, data: RealWorldData): GameWorld
        fun mapGround(world: GameWorld, heights: Any)
        fun starterLoan(world: GameWorld, plan: WorldPlan, demo: Boolean): String?
    }

    data class StatusMessage(val success: Boolean, val text: String)
    data class Network(val world: GameWorld, val news: NewsLogData, val company: String?)
    data class Appearance(val values: Map<String, String> = emptyMap(), val allowsWriteBack: Boolean = true)
    interface AppearanceStore {
        fun load(row: String?): Appearance
        fun save(row: String?, appearance: Appearance)
        fun clear(row: String)
    }

    /** What the launcher sees of a `GameSession`. */
    class Session(var world: GameWorld, var news: NewsLogData, val lesson: Lesson?) {
        var message: StatusMessage? = null
        var running = false
        var tutorial = false
        /** The step the tutorial was started at, and the one kept to be taken up again. */
        var tutorialStep: String? = null
        var tutorialStepToResume: String? = null
        var layers: Map<String, Any> = emptyMap()
        var city: OverseasMap? = null
        var christmas = emptySet<Long>()
        var opening = emptySet<Long>()
        var paints = emptyMap<Long, Map<String, String>>()
        var appearance = Appearance()
        var christmasAvailable = false
        var openingAvailable = false
        var postcard = false
        val ordinary get() = !news.isDemo && !tutorial && lesson == null
        val competitive get() = ordinary && !moneyRulesCountNoFeats(world)
    }

    /** Unlimited funds or money rules easier than standard count no achievements and no rank (decision 2257). */
    fun moneyRulesCountNoFeats(world: GameWorld): Boolean = world.economy.unlimitedFunds || with(world.ruleModifiers) {
        noCosts || revenueMultiplierPermille > 1_000L || constructionCostMultiplierPermille < 1_000L || maintenanceCostMultiplierPermille < 1_000L
    }

    enum class CloudSaveMark { ONLY_ON_DEVICE, IN_ICLOUD, WAITING, DOWNLOADING, NEEDS_UPDATE }
    data class SyncOutcome(
        val marks: Map<String, CloudSaveMark> = emptyMap(), val movedRows: Map<String, String> = emptyMap(),
        val keptBoth: List<String> = emptyList(), val downloaded: List<String> = emptyList(), val deleted: List<String> = emptyList(),
        val isIncomplete: Boolean = false, val downloading: Int = 0, val needsUpdate: Int = 0,
    )
    sealed interface CloudSaves {
        data object Off : CloudSaves
        data object CloudOff : CloudSaves
        data object Syncing : CloudSaves
        data class Synced(val at: Double) : CloudSaves
        data class Waiting(val uploads: Int, val downloads: Int, val needsUpdate: Int) : CloudSaves
        data object Incomplete : CloudSaves

        companion object {
            fun after(outcome: SyncOutcome?, date: Double): CloudSaves {
                if (outcome == null) return CloudOff
                if (outcome.isIncomplete) return Incomplete
                fun count(mark: CloudSaveMark) = outcome.marks.values.count { it == mark }
                val uploads = count(CloudSaveMark.WAITING)
                val downloads = outcome.downloading + count(CloudSaveMark.DOWNLOADING)
                val needsUpdate = outcome.needsUpdate + count(CloudSaveMark.NEEDS_UPDATE)
                return if (uploads > 0 || downloads > 0 || needsUpdate > 0) Waiting(uploads, downloads, needsUpdate) else Synced(date)
            }
            fun keptTwiceText(count: Int, language: DisplayLanguage): String {
                val name = language.pick("From another device", "另一台裝置的進度", "他の端末から")
                return if (count == 1) language.pick(
                    "A save was changed on this device and another, so both are kept: “$name” is the other device's.",
                    "這台和另一台裝置都改過同一個存檔，所以兩份都留著：「$name」是另一台裝置的。",
                    "この端末と他の端末で同じセーブデータが変更されたため、両方を残しました：「${name}」が他の端末のものです。",
                ) else language.pick(
                    "$count saves were changed on this device and another, so both of each are kept: the other device's are in Saves.",
                    "有 $count 個存檔在這台和另一台裝置都改過，所以每個都留了兩份：另一台裝置的在「存檔」裡。",
                    "${count}件のセーブデータがこの端末と他の端末で変更されたため、それぞれ両方を残しました：他の端末のものは「セーブデータ」にあります。",
                )
            }
        }
    }
    data class SyncRequest(val date: Double, val keepingDevice: Boolean, val gameOpen: () -> Boolean, val yielding: () -> Boolean)

    enum class Keep { CURRENT_SLOT, APART, LATEST_SLOT, NONE }
    fun keepDecision(current: Boolean, newest: Boolean, main: Boolean, exists: Boolean, holding: Boolean, inTurn: Boolean): Keep {
        if (current) return Keep.CURRENT_SLOT
        val apart = holding || !inTurn
        if (newest && (main || !exists || !apart)) return Keep.NONE
        return if (apart) Keep.APART else Keep.LATEST_SLOT
    }

    /** Whether a game is open, or a save being loaded, as a round on the saves' queue asks it. */
    class GameOpenFlag {
        @Volatile var isOpen = false
        /** The loadings under way, each its own token (decision 2560). */
        private val loads = ConcurrentHashMap.newKeySet<LoadingRun>()
        val value get() = isOpen || loads.isNotEmpty()
        fun beginLoading(run: LoadingRun) {
            loads.add(run)
        }
        /** [run] ended, or was stopped: only its own hold goes, and ending it twice changes nothing. */
        fun endLoading(run: LoadingRun) {
            loads.remove(run)
        }
    }

    /**
     * Jobs one after another, in the order asked, on whichever thread calls [run]; how each went is
     * then handed to the launcher's thread by [deliver]. [waiting] counts the saves queued and not
     * yet begun (`SavesWaiting`).
     */
    class Queue {
        private val lock = Any()
        private val serial = Any()
        private val jobs = ArrayDeque<() -> Unit>()
        private val callbacks = ArrayDeque<() -> Unit>()
        private val counted = AtomicInteger()
        val waiting get() = counted.get()

        /** Tell the host there is a job to [run], or a callback to [deliver]. */
        var onJob: () -> Unit = {}
        var onCallback: () -> Unit = {}

        fun <T> enqueue(counts: Boolean = true, work: () -> T, done: (Result<T>) -> Unit) {
            if (counts) counted.incrementAndGet()
            synchronized(lock) {
                jobs.addLast {
                    if (counts) counted.decrementAndGet()
                    val result = runCatching(work)
                    synchronized(lock) { callbacks.addLast { done(result) } }
                    onCallback()
                }
            }
            onJob()
        }
        fun run() = synchronized(serial) {
            while (true) (synchronized(lock) { jobs.removeFirstOrNull() } ?: break)()
        }
        /** Waits here for the jobs queued before, then runs [work] (`afterSaves`). */
        fun <T> sync(work: () -> T): T {
            counted.incrementAndGet()
            return synchronized(serial) {
                run()
                counted.decrementAndGet()
                work()
            }
        }
        fun deliver(): Boolean {
            val callback = synchronized(lock) { callbacks.removeFirstOrNull() } ?: return false
            callback()
            return true
        }
    }

    class GameLauncher(
        val library: SaveLibrary,
        val language: DisplayLanguage,
        val now: () -> Double,
        initial: Preferences? = null,
        val edition: String? = null,
        val lessons: List<Lesson> = allLessons,
        val downloads: MapPackDownloadsEngine.Store = MapPackDownloadsEngine.Store(),
        val persist: (Preferences) -> Unit = {},
    ) {
        private val advisor = language.toAdvisorLanguage()
        private fun text(en: String, zh: String, ja: String) = language.pick(en, zh, ja)
        private fun failure(s: String) = StatusMessage(false, s)
        private fun success(s: String) = StatusMessage(true, s)
        private fun failure(e: Throwable): StatusMessage {
            if (e !is SaveLibraryException) throw e
            return failure(e.error.playerMessage(language))
        }

        /** The saves' queue, and the work done off the launcher's thread apart from it. */
        val saves = Queue()
        val background = Queue()
        private val gameIsOpen = GameOpenFlag()

        /** Runs everything asked for here, until nothing is left: for the tests and tools. */
        fun drain() {
            do {
                saves.run()
                background.run()
            } while (saves.deliver() || background.deliver())
        }

        var session: Session? = null
            private set
        var message: StatusMessage? = null
        var entries = library.entries()
            private set
        val isFirstLaunch = initial == null
        private var stored = initial ?: Preferences()
        var preferences: Preferences
            get() = stored
            private set(value) {
                stored = value
                persist(value)
            }
        var isDemoMode = false
        var showsFirstLineOffer = true
        var gameRow: String? = null
            private set
        var isActive = false
            private set
        private var gamesBegun = 0L
        private var listRead = 0L
        private var lastSlotWorld: GameWorld? = null
        private var nextSlot: Double? = null

        init {
            if (preferences.airMapsChosen != true) {
                val before = preferences.airRoutesOpened.orEmpty()
                val opened = if (preferences.hasLaunched && "taiwan" !in before) listOf("taiwan") + before else before
                preferences = preferences.copy(airRoutesOpened = opened, airMapsChosen = true)
            }
            if (!preferences.hasLaunched) {
                preferences = preferences.copy(hasLaunched = true, whatsNewSeen = if (isFirstLaunch) edition else preferences.whatsNewSeen)
            }
        }

        private fun update(value: Preferences) {
            if (value != preferences) preferences = value
        }
        var newGameOptions: Options
            get() = preferences.newGameOptions
            set(value) = update(preferences.copy(newGameOptions = value))
        var configureOverlay: (Boolean) -> Unit = {}
        fun setTaiwanPlusEnabled(enabled: Boolean) {
            if (enabled != (preferences.taiwanPlusEnabled == true)) preferences = preferences.copy(taiwanPlusEnabled = enabled)
            configureOverlay(enabled)
        }
        val showsFirstGameCard get() = !preferences.tutorialCompleted && !preferences.firstGameCardDismissed && entries.isEmpty()
        fun dismissFirstGameCard() = update(preferences.copy(firstGameCardDismissed = true))
        val showsWhatsNew get() = edition != null && preferences.whatsNewSeen != edition
        fun dismissWhatsNew() {
            if (showsWhatsNew) preferences = preferences.copy(whatsNewSeen = edition)
        }
        fun noteTutorialCompleted() = update(preferences.copy(tutorialCompleted = true))
        fun noteTutorialStepToResume(step: String?) {
            update(preferences.copy(tutorialStepToResume = step))
        }
        private fun noteLessonStep(step: String?) {
            val id = session?.lesson?.id ?: return
            val play = playOf(id)
            if (play.step != step) keepPlay(id, play.copy(step = step))
        }
        /** The session's `onTutorialStepToResume`. */
        fun tutorialStepChanged(step: String?) {
            noteTutorialStepToResume(step)
            noteLessonStep(step)
        }
        fun rememberAirRoutes(maps: List<String>) {
            val opened = preferences.airRoutesOpened.orEmpty().toMutableList()
            for (map in maps) if (map !in opened) opened.add(map)
            if (opened != preferences.airRoutesOpened.orEmpty()) preferences = preferences.copy(airRoutesOpened = opened)
        }
        fun rememberFreeMap(id: String) = update(preferences.copy(freeMap = id))
        fun rememberAirRouteBest(best: Map<String, Long>) {
            if (best != preferences.airRouteBest.orEmpty()) preferences = preferences.copy(airRouteBest = best.toMap())
        }
        fun setAirMapsForScreenshot(asked: String) {
            val parts = asked.split(',').map { it.split('=').filter(String::isNotEmpty) }
            val best = parts.mapNotNull { p -> if (p.size == 2) integer(p[1])?.let { p[0] to it } else null }.toMap()
            stored = preferences.copy(airRoutesOpened = parts.mapNotNull { it.singleOrNull() }, airRouteBest = best)
        }

        var paywall: Paywall? = null
        var pendingUnlock: AppStoreIAPRegion? = null
        var airMaps: AirMaps = object : AirMaps {}
        val isPaywallActive get() = paywall != null
        fun starterEvidence() = StarterEvidence(preferences.freeMap, preferences.airRoutesOpened.orEmpty(), entries)
        fun newGameAccess(id: String): Access {
            val gate = paywall ?: return Access.OPEN
            val region = gate.region(id) ?: return Access.OPEN
            return when {
                gate.canStart(region) -> Access.OPEN
                region in gate.claimable -> Access.NEEDS_FREE_PICK
                else -> Access.LOCKED
            }
        }
        /** Decision 2552: whether a new game on map [id] may begin. It only asks: nothing is claimed or kept. */
        private fun canTakeMap(id: String): Boolean {
            val gate = paywall
            if (gate == null) {
                if (airMaps.canStart(id)) return true
                message = failure(airMaps.howToOpen(id))
                return false
            }
            if (newGameAccess(id) == Access.NEEDS_FREE_PICK) gate.unreadable()?.let {
                message = failure(it)
                return false
            }
            if (newGameAccess(id) != Access.LOCKED) return true
            pendingUnlock = gate.region(id)
            return false
        }
        /** As the game begins ([begin] alone): the first map is kept, or the free region claimed. */
        private fun takeMap(id: String): Boolean {
            if (!canTakeMap(id)) return false
            val gate = paywall
            if (gate == null) {
                if (!isDemoMode && airMaps.firstMapName(id) != null) rememberAirRoutes(listOf(id))
                return true
            }
            val region = gate.region(id) ?: return true
            if (newGameAccess(id) != Access.NEEDS_FREE_PICK) return true
            return when (val claim = gate.claim(region)) {
                is Claim.Claimed -> {
                    rememberFreeMap(claim.mapID)
                    true
                }
                is Claim.StorageUnavailable -> {
                    message = failure(claim.message)
                    false
                }
                Claim.Blocked -> {
                    pendingUnlock = region
                    false
                }
            }
        }
        private fun sayMapNotTaken() {
            val gate = paywall
            if (pendingUnlock != null && gate != null) {
                pendingUnlock = null
                message = failure(gate.status())
            }
            session?.message = message
        }
        fun firstMapConfirmation(id: String): String? {
            paywall?.let { gate ->
                if (newGameAccess(id) != Access.NEEDS_FREE_PICK) return null
                return gate.region(id)?.let(gate.confirmTitle)
            }
            if (isDemoMode) return null
            val name = airMaps.firstMapName(id) ?: return null
            if (id in highStartCostRealLineRegions) return text(
                "Start in $name on your first real-world map? Real lines here cost more than starting cash, so you'll need to build your own line or borrow first, or start with Taiwan, Hong Kong, or Rovaniemi (always available).",
                "要選${name}作為第一張實景地圖嗎？這一區的真實路線需要較高資金，開局要先自己鋪線賺錢或借款，也可以先選台灣、香港或隨時可玩的羅瓦涅米。",
                "最初の実在の地図に${name}を選びますか？この地域の実在路線は初期資金より高額なため、最初は自前で路線を敷くか融資を受ける必要があります。台湾・香港や、いつでも遊べるロヴァニエミから始めることもできます。",
            )
            return text("Start in $name on your first real-world map?", "要選${name}作為第一張實景地圖嗎？", "最初の実在の地図に${name}を選びますか？")
        }
        fun firstMapConfirmationMessage() = paywall?.confirmBody ?: text(
            "Other regions unlock when flights begin. Rovaniemi is always available.",
            "其他地區要等航線開航後才能玩。羅瓦涅米隨時可玩。",
            "ほかの地域は航空路線が開通すると遊べます。ロヴァニエミはいつでも遊べます。")
        fun firstMapConfirmationConfirmLabel(id: String) = paywall?.let { it.region(id)?.let(it.confirmOK) } ?: text("Start", "開始", "開始")
        fun firstMapConfirmationCancelLabel() = paywall?.cancel ?: text("Cancel", "取消", "キャンセル")

        var data = RealWorldData()
            private set
        var isLoadingRealWorldData = false
            private set
        private var knownPlaces: List<Place>? = null
        var carriedManifest: () -> List<Place> = {
            OverseasMap.entries.filter { it in MapPackDownloadsEngine.OPEN_CITIES }.mapNotNull { city ->
                downloads.carriedManifests.carriedManifest(city)?.let { Place.fromManifest(city, it) }
            }
        }
            set(value) {
                knownPlaces = null
                field = value
            }
        var isExpansion: (GeoAnchor) -> Boolean = { false }
        var unplayableGame: UnplayableMap? = null
            private set
        val holdsUnplayableGame get() = unplayableGame != null
        val realWorldLoadingHint get() = text("Loading the map… This usually takes a few seconds.", "實景地圖載入中（約需幾秒）。", "地図を読み込んでいます（通常は数秒かかります）。")
        fun outdatedCity(map: SavedMap): OverseasMap? {
            if (data.ground(map) != null) return null
            val known = knownPlaces ?: carriedManifest().also { knownPlaces = it }
            known.firstOrNull { it.holds(map) }?.let { return it.city }
            val anchor = map.geoAnchor ?: return null
            return data.overseas.firstOrNull { it.covers(anchor) }?.city
        }
        fun awaitedCity(map: SavedMap) = data.awaited.firstOrNull { it.holds(map) }?.city
            ?: data.unreadable.firstOrNull { it.holds(map) }?.city ?: outdatedCity(map)

        fun unplayable(map: SavedMap, loading: Boolean = isLoadingRealWorldData): UnplayableMap? {
            data.unreadable.firstOrNull { it.holds(map) }?.let { return UnplayableMap(it.city, Reason.UNREADABLE) }
            data.awaited.firstOrNull { it.holds(map) }?.let { return UnplayableMap(it.city, Reason.NOT_DOWNLOADED) }
            return outdatedCity(map)?.let { UnplayableMap(it, if (loading) Reason.NOT_READ else Reason.OUTDATED) }
        }
        fun unplayable(world: GameWorld) = unplayable(SavedMap.fromWorld(world))
        fun paywallMapID(world: GameWorld): String? {
            val map = SavedMap.fromWorld(world)
            (data.ground(map)?.city ?: awaitedCity(map))?.let { return it.rawValue }
            val anchor = map.geoAnchor ?: return null
            return if (anchor == wholeTaiwanAnchor || isExpansion(anchor)) "taiwan" else null
        }
        fun layersFor(map: SavedMap): Map<String, Any> {
            val ground = data.ground(map)
            val keys = setOf("population", "water", "heights", "landCover", "placeNames")
            val regional = when {
                ground != null -> ground.layers
                awaitedCity(map) != null -> emptyMap()
                else -> data.layers
            }
            return (data.layers - keys) + regional.filterKeys { it in keys }
        }

        private var mapPackMessage: Pair<UnplayableMap, String>? = null
        private fun say(problem: UnplayableMap) {
            val city = problem.city
            val line = when (problem.reason) {
                Reason.NOT_READ -> return
                Reason.NOT_DOWNLOADED -> city.notDownloadedText(advisor, downloads, downloads.carriedManifests)
                Reason.UNREADABLE -> city.unreadableText(advisor)
                Reason.OUTDATED -> city.outdatedText(advisor)
            }
            message = failure(line)
            mapPackMessage = if (problem.reason == Reason.OUTDATED) null else problem to line
        }
        fun refreshMapPackMessage() {
            val (held, line) = mapPackMessage ?: return
            val city = held.city
            if (message?.text != line) {
                mapPackMessage = null
            } else if (data.overseas.any { it.city == city }) {
                mapPackMessage = null
                val reopen = unplayableGame?.city == city
                message = success(if (reopen) city.downloadedReopenText(advisor) else city.downloadedText(advisor))
                if (reopen) session?.message = message
            } else if (held.reason != Reason.UNREADABLE || downloads.status(city) == MapPackDownloadsEngine.MapPackStatus.Downloading) {
                if (city.notDownloadedText(advisor, downloads, downloads.carriedManifests) != line)
                    say(UnplayableMap(city, Reason.NOT_DOWNLOADED))
            }
        }
        var removedParts = emptySet<String>()
        fun askForMapPackParts(ground: Ground, folders: Iterable<String>): Boolean {
            var coming = false
            for (folder in folders) {
                if (folder !in ground.city.partFolders || folder in removedParts) continue
                downloads.ask(MapPackDownloadsEngine.MapPackPart(ground.city, folder))
                if (ground.activeParts != null && folder !in ground.activeParts) coming = true
            }
            return coming
        }
        var attachLand: (Session, Any?) -> Unit = { _, _ -> }
        var coachStops: (GameWorld, Any) -> GameWorld = { world, _ -> world }
        var appearanceAccess: (Session, String?) -> Unit = { _, _ -> }
        fun syncSessionAirRoutes() {
            val s = session ?: return
            airMaps.sync(s)
            appearanceAccess(s, paywallMapID(s.world))
        }
        private fun attach(s: Session, roads: Any?, reload: Boolean): Ground? {
            val map = SavedMap.fromWorld(s.world)
            val ground = data.ground(map)
            s.city = ground?.city
            s.layers = layersFor(map)
            if (reload) appearanceAccess(s, paywallMapID(s.world))
            attachLand(s, roads)
            return ground
        }
        private fun parts(s: Session, ground: Ground?, starting: String?, reload: Boolean) {
            if (ground == null || !ground.city.supportsPartDownloads) return
            val needed = ground.needed(s.world) + listOfNotNull(starting)
            if (askForMapPackParts(ground, needed.sorted()) && (!reload || !holdsUnplayableGame))
                s.message = success(ground.city.partsStillComingText(advisor))
        }
        /** The first read and the ones after it, one at a time in the order asked. */
        private val reads = ArrayDeque<Pair<Boolean, () -> RealWorldData>>()
        private var isReadingData = false
        private var firstRead = false
        private var firstReadDone = false
        private val afterFirstRead = mutableListOf<() -> Unit>()

        /** Reads once; `false`, nothing asked, when it was asked before. */
        fun loadRealWorldData(read: () -> RealWorldData): Boolean {
            if (firstRead) return false
            firstRead = true
            isLoadingRealWorldData = true
            reads.addLast(true to read)
            readNext()
            return true
        }
        fun reloadRealWorldData(read: () -> RealWorldData) {
            reads.addLast(false to read)
            readNext()
        }
        private fun readNext() {
            if (isReadingData) return
            val (isFirst, read) = reads.removeFirstOrNull() ?: return
            isReadingData = true
            background.enqueue(false, read) { result ->
                val value = result.getOrThrow()
                val world = session?.world?.deepCopy()
                background.enqueue(false, {
                    world?.let {
                        val water = value.water(SavedMap.fromWorld(it), value.awaited + value.unreadable)
                        roadsReadAhead(it, value, water, null)
                    }
                }) { roads ->
                    install(value, roads.getOrThrow())
                    isReadingData = false
                    if (isFirst) {
                        firstReadDone = true
                        val waiting = afterFirstRead.toList()
                        afterFirstRead.clear()
                        waiting.forEach { it() }
                    }
                    readNext()
                }
            }
        }
        /** Runs [work] once the first read, if one was asked for, is done. */
        private fun whenDataIsRead(work: () -> Unit) {
            if (firstRead && !firstReadDone) afterFirstRead.add(work) else work()
        }

        fun install(value: RealWorldData, roads: Any? = null) {
            data = value
            data.unreadable.forEach { downloads.noteUnreadable(it.city) }
            session?.let { s ->
                data.layers["coaches"]?.let { s.world = coachStops(s.world, it) }
                val ground = attach(s, roads, true)
                airMaps.check(s)
                val found = unplayable(SavedMap.fromWorld(s.world), false)
                if (found != null) {
                    if (found.reason == Reason.NOT_DOWNLOADED) downloads.ask(found.city)
                    unplayableGame = found
                    s.running = false
                    say(found)
                } else {
                    val held = unplayableGame
                    if (held?.reason == Reason.NOT_READ) unplayableGame = null
                    else if (held != null && data.overseas.any { it.city == held.city }) {
                        message = success(held.city.downloadedReopenText(advisor))
                        s.message = message
                        mapPackMessage = null
                    }
                    parts(s, ground, null, true)
                }
            }
            isLoadingRealWorldData = false
            refreshMapPackMessage()
        }

        private var shownRun: LoadingRun? = null
        val realWorldLoading get() = shownRun?.loading
        var isOpeningADemo = false
            private set
        fun cancelLoading() {
            val run = shownRun ?: return
            run.cancel()
            shownRun = null
            run.undo()
        }
        private class Built<T>(val value: T)
        /** The steps queued in the [background] and not yet handed back. */
        private var stepsRunning = 0
        /**
         * Runs one step off this thread and marks it finished; [stopped] instead once the loading was.
         * Decision 2560 (`BuildLine`): the [background] runs one at a time, so a step waits for that of a
         * loading stopped before it. One stopped while it waited never begins, and what one stopped
         * part way made is thrown away there, before the next begins.
         */
        private fun <T> step(run: LoadingRun, work: (LoadingRun) -> T, stopped: () -> Unit = {}, then: (T) -> Unit) {
            if (run.cancelled) return stopped()
            run.share = 0.0
            stepsRunning++
            background.enqueue(false, {
                if (run.cancelled) null else Built(work(run)).takeUnless { run.cancelled }
            }) {
                stepsRunning--
                if (run.advance()) then(requireNotNull(it.getOrThrow()).value) else stopped()
            }
        }
        /** Calls [next] once the steps queued so far have ended; at once without one (`BuildLine.finished`). */
        private fun afterSteps(next: () -> Unit) {
            if (stepsRunning > 0) background.enqueue(false, {}) { next() } else next()
        }
        private fun finishLoading(run: LoadingRun): Boolean {
            if (run.cancelled) return false
            if (shownRun === run) shownRun = null
            return true
        }
        private fun grounded(world: GameWorld, real: Boolean, heights: Any?, builder: WorldBuilder) {
            if (!real || heights == null) return
            try {
                builder.mapGround(world, heights)
            } catch (_: Exception) {
                // Swift uses try? and keeps the original ground.
            }
        }
        private fun build(plan: WorldPlan, builder: WorldBuilder, source: RealWorldData, demo: Boolean): GameWorld {
            val anchor = plan.anchor
            val layers = source.layers
            val local = plan.layout == Layout.STANDARD
            val prepared = when {
                local && anchor != null -> {
                    val grid = layers["water"]
                    val coverage = layers["coverage"]
                    val cells = layers["population"]?.let { builder.land(anchor, it, layers["places"], grid) }
                    plan.copy(
                        land = if (cells != null && coverage != null) builder.cover(anchor, cells, coverage) else cells,
                        water = grid?.let { builder.water(anchor, it) }.orEmpty(),
                        steep = grid?.let { builder.steep(anchor, it) }.orEmpty(),
                    )
                }
                plan.layout == Layout.ON_DEMAND -> plan.copy(land = emptyList())
                else -> plan
            }
            val world = builder.layOut(prepared, source)
            if (plan.layout == Layout.ON_DEMAND) world.landBlocks = mutableListOf()
            val prices = layers["landPrice"]
            if (local && anchor != null && prices != null && world.land.cells.isNotEmpty()) {
                try {
                    builder.setLandLocations(world, anchor, prices)
                } catch (_: Exception) {
                    // Location data is optional in layOutWorld.
                }
            }
            val modeShiftCap = when (plan.layout) {
                Layout.WHOLE_TAIWAN -> wholeTaiwanModeShiftCap
                Layout.OVERSEAS -> plan.ground?.city?.let(::overseasModeShiftCap) ?: ModeShift.NATIONAL_SHARE
                Layout.STANDARD, Layout.EXPANSION, Layout.ON_DEMAND -> null
            }
            builder.applyOptions(world, plan.options, anchor, if (anchor != null) layers["placeNames"] else null, modeShiftCap)
            if (demo) world.economy = world.economy.copy(unlimitedFunds = true)
            return world
        }
        /** What a new game's world is built from, taken when it is asked for. */
        private inner class NewWorld(val builder: WorldBuilder, val anchor: GeoAnchor?) {
            val source = data
            val demo = isDemoMode
            val options = newGameOptions
            val layout = when {
                anchor == null || "population" !in source.layers || !isExpansion(anchor) -> Layout.STANDARD
                demo -> Layout.ON_DEMAND
                else -> Layout.EXPANSION
            }
            val counts = layout == Layout.EXPANSION
            val shapes = anchor != null && options.realGround && "heights" in source.layers
            fun ridersStep() = if (counts) builder.ridersStep(requireNotNull(anchor), source) else null
            fun layOut(riders: Long?) = build(
                WorldPlan(layout, options, anchor, ridersStep = riders, buysMap = anchor == null && options.buysMap && !demo),
                builder, source, demo,
            )
            fun ground(world: GameWorld) = world.also { if (shapes) grounded(it, true, source.layers["heights"], builder) }
        }
        fun startNewGame(builder: WorldBuilder, anchor: GeoAnchor? = null): Boolean {
            val map = if (anchor != null && isExpansion(anchor)) "taiwan" else null
            if (map != null && !canTakeMap(map)) return false
            val new = NewWorld(builder, anchor)
            return begin(new.ground(new.layOut(new.ridersStep())), true, taking = map)
        }
        /** [startNewGame] on a real-world map, built step by step in the [background] with the loading screen. */
        fun openRealWorldGame(builder: WorldBuilder, anchor: GeoAnchor): Boolean {
            if (realWorldLoading != null || isOpeningADemo) return false
            val map = if (isExpansion(anchor)) "taiwan" else null
            if (map != null && !canTakeMap(map)) return false
            val new = NewWorld(builder, anchor)
            val run = LoadingRun(RealWorldLoading(placeName(anchor), buildList {
                if (new.counts) add(Step.COUNTING_PEOPLE)
                add(Step.LAYING_OUT_MAP)
                if (new.shapes) add(Step.SHAPING_GROUND)
            }))
            shownRun = run
            fun open(world: GameWorld) {
                if (finishLoading(run) && session == null) begin(world, true, isDemo = new.demo, taking = map)
            }
            fun layOut(riders: Long?) = step(run, { new.layOut(riders) }) { world ->
                if (new.shapes) step(run, { new.ground(world) }, then = ::open) else open(world)
            }
            if (new.counts) step(run, { new.ridersStep() }, then = ::layOut) else layOut(null)
            return true
        }
        /** `RealWorldLoading.placeName(near:in:language:)`. */
        var placeName: (GeoAnchor) -> String? = { null }
        fun startWholeTaiwan(builder: WorldBuilder): Boolean {
            if (!canTakeMap("taiwan")) return false
            val plan = WorldPlan(Layout.WHOLE_TAIWAN, newGameOptions)
            val world = build(plan, builder, data, isDemoMode)
            grounded(world, plan.options.realGround, data.layers["heights"], builder)
            return begin(world, true, taking = "taiwan")
        }
        private fun notReady(): Boolean {
            message = failure(text("The real-world data is not ready yet.", "實景資料還沒準備好。", "実地図データがまだ準備できていません。"))
            return false
        }
        var addLoanNews: (Session, String) -> Unit = { _, _ -> }
        /** Only a map open to the player and awaited is asked for (`askForMapPack(of:)`). */
        fun askForMapPack(city: OverseasMap): Boolean {
            if (data.awaited.none { it.city == city }) return false
            val open = if (isPaywallActive) newGameAccess(city.rawValue) != Access.LOCKED else airMaps.canStart(city.rawValue)
            return open && downloads.ask(city)
        }
        fun startOverseasMap(city: OverseasMap, builder: WorldBuilder, wholeMap: Boolean = false, start: Int = 0): Boolean {
            if (newGameAccess(city.rawValue) == Access.LOCKED) {
                pendingUnlock = paywall?.region?.invoke(city.rawValue)
                return false
            }
            val ground = data.overseas.firstOrNull { it.city == city }
            if (ground == null) {
                when {
                    data.awaited.any { it.city == city } -> {
                        askForMapPack(city)
                        say(UnplayableMap(city, Reason.NOT_DOWNLOADED))
                    }
                    data.unreadable.any { it.city == city } -> say(UnplayableMap(city, Reason.UNREADABLE))
                    else -> return notReady()
                }
                return false
            }
            if (!canTakeMap(city.rawValue)) return false
            val plan = WorldPlan(Layout.OVERSEAS, newGameOptions, ground = ground, wholeMap = wholeMap || isDemoMode, start = start)
            val world = build(plan, builder, data, isDemoMode)
            val loan = builder.starterLoan(world, plan, isDemoMode)
            val part = if (plan.wholeMap) null else partFolder(city, start)
            grounded(world, plan.options.realGround, ground.layers["heights"], builder)
            if (!begin(world, true, startingPart = part, taking = city.rawValue)) return false
            if (loan != null) session?.let {
                addLoanNews(it, loan)
                if (it.message == null) it.message = success(loan)
            }
            return true
        }

        enum class Challenge { BLANK, PINGXI, LIU_MINGCHUAN, BRANCH_LINE, WEEKLY }
        fun startWeeklyChallenge(date: Double = now(), make: (Double) -> GameWorld) = begin(make(date), true)
        /** [make] builds the challenge's map, its towns read in; `null` without the branch line asked for. */
        fun startChallenge(kind: Challenge, builder: WorldBuilder, make: () -> GameWorld?, readRoads: (GameWorld, LoadingRun) -> Unit): Boolean {
            val historic = kind == Challenge.LIU_MINGCHUAN || kind == Challenge.BRANCH_LINE
            if (kind == Challenge.PINGXI && "railways" !in data.layers) return notReady()
            if (historic && "population" !in data.layers) return notReady()
            val world = make() ?: return notReady()
            if (kind == Challenge.PINGXI) return beginReadingRoads(world, text("Pingxi Line", "平溪線", "平渓線"), false, readRoads)
            if (historic) grounded(world, true, data.layers["heights"], builder)
            return begin(world, true)
        }

        enum class Demo { HIGH_SPEED, TRA }
        private var openingLine: Demo? = null
        val isOpeningHighSpeedDemo get() = openingLine == Demo.HIGH_SPEED
        val isOpeningTRADemo get() = openingLine == Demo.TRA
        fun openRealWorldDemo(world: GameWorld, read: (GameWorld, LoadingRun) -> Unit) =
            beginReadingRoads(world, text("Real-World Demo", "實景示範", "実地図デモ"), true, read)
        private fun showDemoLoading(place: String, line: Demo?, vararg steps: Step): LoadingRun {
            isOpeningADemo = true
            openingLine = line
            return LoadingRun(RealWorldLoading(place, steps.toList())) { demoOpened() }.also { shownRun = it }
        }
        private fun demoOpened() {
            isOpeningADemo = false
            openingLine = null
        }
        private fun beginReadingRoads(world: GameWorld, place: String, isDemo: Boolean, read: (GameWorld, LoadingRun) -> Unit): Boolean {
            if (isOpeningADemo || realWorldLoading != null) return false
            val run = showDemoLoading(place, null, Step.READING_ROADS)
            val playing = session
            step(run, { read(world, it) }) {
                if (finishLoading(run)) {
                    demoOpened()
                    if (session === playing) begin(world, true, isDemo = isDemo)
                }
            }
            return true
        }
        fun openHighSpeedDemo(make: () -> GameWorld, read: (GameWorld, LoadingRun) -> Unit) = openLine(
            Demo.HIGH_SPEED, text("Taiwan High Speed Rail", "台灣高鐵", "台湾高速鉄道"),
            text("The High Speed Rail could not be built from the real-world data.", "無法用實景資料蓋出高鐵。", "実地図データから高鉄を建設できませんでした。"),
            make, read)
        fun openTRADemo(make: () -> GameWorld, read: (GameWorld, LoadingRun) -> Unit) = openLine(
            Demo.TRA, text("Yilan Line", "宜蘭線", "宜蘭線"),
            text("The Yilan Line could not be built from the real-world data.", "無法用實景資料蓋出宜蘭線。", "実地図データから宜蘭線を建設できませんでした。"),
            make, read)
        /** Lays a demo's line, then reads its roads; a line that cannot be laid skips the roads and says so. */
        private fun openLine(line: Demo, place: String, failed: String, make: () -> GameWorld, read: (GameWorld, LoadingRun) -> Unit): Boolean {
            if (isOpeningADemo || realWorldLoading != null) return false
            val run = showDemoLoading(place, line, Step.LAYING_LINE, Step.READING_ROADS)
            fun open(world: GameWorld?) {
                if (!finishLoading(run)) return
                demoOpened()
                if (world == null) message = failure(failed) else if (session == null) begin(world, true, isDemo = true)
            }
            step(run, {
                try {
                    make()
                } catch (_: Exception) {
                    null
                }
            }) { made ->
                if (made == null) open(null) else step(run, { read(made, it) }) { open(made) }
            }
            return true
        }

        /** The lesson a game is, from its scenario, and the stars it ended with (`LessonResult`). */
        fun lessonOf(world: GameWorld) = world.scenario?.let { state -> lessons.firstOrNull { it.id == state.scenario.id } }
        private fun lessonStars(world: GameWorld) = when (val outcome = world.scenario?.outcome) {
            null -> null
            is GameGoalScenarioOutcome.Failed -> 0
            is GameGoalScenarioOutcome.Completed -> when (outcome.rating) {
                GameGoalScenarioRating.GOLD -> 3
                GameGoalScenarioRating.SILVER -> 2
                GameGoalScenarioRating.BRONZE -> 1
            }
        }
        var makeLesson: (Lesson) -> GameWorld = { error("Lesson world factory required") }
        private var lessonClock: Pair<String, Double>? = null
        private var keptForLesson: Entry? = null
        private var keptByBegin: Entry? = null
        fun stars(lesson: Lesson) = preferences.lessonStars[lesson.id] ?: 0
        val lessonStarTotal get() = lessons.sumOf(::stars)
        val passedEveryLesson get() = lessons.all { stars(it) > 0 }
        fun isOpen(lesson: Lesson) = isDemoMode || lesson.number == 1 || stars(lessons[lesson.number - 2]) > 0
        private fun playOf(id: String) = preferences.lessonPlays[id] ?: LessonPlay()
        private fun keepPlay(id: String, play: LessonPlay) {
            preferences = preferences.copy(lessonPlays = preferences.lessonPlays + (id to play))
        }
        private fun startLessonClock() {
            lessonClock = if (isActive) session?.lesson?.let { it.id to now() } else null
        }
        private fun noteLessonTime() {
            val (id, since) = lessonClock ?: return
            val time = now()
            lessonClock = id to time
            val seconds = (time - since).toLong()
            if (seconds > 0) keepPlay(id, playOf(id).copy(seconds = playOf(id).seconds + seconds))
        }
        private fun stopLessonClock() {
            noteLessonTime()
            lessonClock = null
        }
        fun recordLessonResult(world: GameWorld) {
            val lesson = lessonOf(world) ?: return
            val result = lessonStars(world) ?: return
            if (result > 0) {
                noteLessonTime()
                val play = playOf(lesson.id)
                if (play.passedAfter == null) keepPlay(lesson.id, play.copy(passedAfter = play.seconds))
            }
            if (result <= stars(lesson)) return
            preferences = preferences.copy(
                lessonStars = preferences.lessonStars + (lesson.id to result),
                tutorialCompleted = preferences.tutorialCompleted || lesson.number == 1,
            )
        }
        fun lessonReport(): String? {
            fun minutes(n: Long) = text("${(n + 30) / 60} min", "${(n + 30) / 60} 分", "${(n + 30) / 60}分")
            val parts = lessons.mapNotNull { lesson ->
                val clock = lessonClock?.takeIf { it.first == lesson.id }
                val play = preferences.lessonPlays[lesson.id] ?: if (clock == null) return@mapNotNull null else LessonPlay()
                val seconds = play.seconds + (clock?.let { (now() - it.second).toLong().coerceAtLeast(0) } ?: 0)
                buildString {
                    append("${lesson.number} ★${stars(lesson)} ${minutes(seconds)}")
                    play.passedAfter?.let { append(text(", passed after ${minutes(it)}", "，${minutes(it)} 過關", "、${minutes(it)}でクリア")) }
                    val index = lesson.guide.indexOf(play.step)
                    val count = lesson.guide.size
                    if (index >= 0) append(text(", left at step ${index + 1} of $count", "，停在第 ${index + 1}／$count 步", "、ステップ${index + 1}／${count}で中断"))
                    if (play.starts > 1) append(text(", started ${play.starts} times", "，開始 ${play.starts} 次", "、${play.starts}回開始"))
                }
            }
            return parts.takeIf { it.isNotEmpty() }?.joinToString(text("; ", "；", "；"))
        }
        fun startLesson(lesson: Lesson, waiting: Boolean = false, started: () -> Unit = {}): Boolean =
            keepingGameFirst(waiting) {
                val left = session?.takeIf { canSave }
                val kept = keptForLesson
                if (!begin(makeLesson(lesson), true)) return@keepingGameFirst false
                keptForLesson = when {
                    left == null -> null
                    left.lesson == null -> keptByBegin
                    else -> kept
                }
                val play = playOf(lesson.id)
                keepPlay(lesson.id, play.copy(starts = play.starts + 1))
                if (lesson.guide.isNotEmpty()) session?.let { showGuide(it, null) }
                started()
                true
            }
        /** `GameSession.startTutorial(atStep:)`: the guide from its first step, or from the one given. */
        var startGuide: (Session, String?) -> Unit = { _, _ -> }
        private fun showGuide(s: Session, step: String?) {
            s.tutorialStep = step
            s.tutorial = true
            startGuide(s, step)
        }
        val gameBeforeLesson get() = keptForLesson?.takeIf { kept ->
            session?.lesson != null && entries.any { it.id == kept.row && it.problem == null }
        }
        fun returnToGameBeforeLesson(): Boolean {
            val entry = gameBeforeLesson ?: return false
            val lesson = session ?: return false
            return keepingGameFirst {
                fun back() {
                    if (session !== lesson) return
                    message?.let { lesson.message = it }
                    message = null
                    if (isActive) lesson.running = true
                }
                if (!load(entry, then = ::back)) back()
                true
            }
        }
        fun chooseFirstLineGuide(choice: String) {
            fun keep() = update(preferences.copy(firstLineGuide = choice))
            if (choice == "tutorial") startLesson(lessons.first(), started = ::keep) else keep()
        }
        enum class TutorialAction { NETWORK, TAP, BUILD, PLATFORM, ADD_PLATFORM, CLEAR, SELECT, DRAFT_LAST_TWO, CREATE_LINE }
        data class TutorialCommand(val action: TutorialAction, val x: Long = 0, val y: Long = 0, val reach: Long = 0)
        var tutorialCommand: (Session, TutorialCommand) -> Unit = { _, _ -> }
        fun startTutorial(id: String? = null) = startLesson(lessons.first(), waiting = id != null) {
            val s = session ?: return@startLesson
            if (id == null) return@startLesson
            fun reaches(step: String) = tutorialSteps.indexOf(step) in 0..tutorialSteps.indexOf(id)
            fun send(action: TutorialAction) = tutorialCommand(s, TutorialCommand(action))
            fun tap(x: Long) {
                val bounds = s.world.bounds
                tutorialCommand(s, TutorialCommand(TutorialAction.TAP, bounds.width / 2 + (x - 8) * 1024, bounds.height / 2, 512))
            }
            if (reaches("build.done")) {
                send(TutorialAction.NETWORK)
                tap(2)
                tap(13)
                send(TutorialAction.BUILD)
                send(TutorialAction.PLATFORM)
                for (x in listOf(4L, 11L)) {
                    tap(x)
                    send(TutorialAction.ADD_PLATFORM)
                }
                send(TutorialAction.CLEAR)
                if (reaches("line.open")) send(TutorialAction.SELECT)
                if (reaches("line.create")) send(TutorialAction.DRAFT_LAST_TWO)
                if (reaches("line.staff")) send(TutorialAction.CREATE_LINE)
            }
            showGuide(s, id)
        }

        var challengeRecord: (GameWorld, Double) -> String? = { _, _ -> null }
        /** What Game Center is told: the records, and with [session] how far its world is too. */
        data class GameCenterReport(val date: Double, val session: Session? = null, val scope: Set<String>? = null)
        var reportToGameCenter: (GameCenterReport) -> Unit = {}
        fun gameCenterReport(date: Double = now()) = GameCenterReport(date)
        var unlockAchievements: (Session, Double, Set<String>?) -> Unit = { _, _, _ -> }
        /** Stamps the real stations the session's trains served yesterday, if any. */
        var collectStamps: (Session, Double) -> Unit = { _, _ -> }
        var winterAvailable: (Double) -> Boolean = { false }
        var winterMission: (Double) -> Boolean = { false }
        var earnWinter: (Session, Double) -> Boolean = { _, _ -> false }
        var openingRewards: () -> Pair<Boolean, Boolean> = { false to false }
        var openingEligible: (Double) -> Boolean = { false }
        var earnOpening: (Session, Double, String?) -> List<String> = { _, _, _ -> emptyList() }
        var celebrate: (Session, List<String>) -> Unit = { _, _ -> }
        data class Rank(val previous: Int, val earned: Int, val title: String, val recognized: Boolean = true)
        var rank: (Session) -> Rank? = { null }
        var promote: (Session, String) -> Unit = { _, _ -> }
        fun recordChallengeResult(date: Double = now()) {
            session?.let { recordResult(it, date) }
        }
        fun recordResult(s: Session, date: Double = now()) {
            if (s.news.isDemo) return
            recordLessonResult(s.world)
            val best = challengeRecord(s.world, date) ?: return
            if (s.world.scenario == null) return
            reportToGameCenter(gameCenterReport(date))
            s.message = success(text("New best! $best", "刷新紀錄！$best", "新記録！${best}"))
        }
        fun checkAchievements(s: Session, date: Double = now()) {
            if (!s.competitive || isWholeTaiwan(s.world) || s.world.wholeMapOpen) return
            val scope = achievementScope(s.world.scenario?.scenario?.id)
            unlockAchievements(s, date, scope)
            reportToGameCenter(GameCenterReport(date, s, scope))
        }
        fun checkCompanyRankPromotion(s: Session): String? {
            if (!s.competitive || s.world.scenario != null) return null
            val result = rank(s) ?: return null
            if (!result.recognized || result.earned <= result.previous) return null
            s.news = s.news.copy(highestCompanyTitle = result.title)
            promote(s, result.title)
            return result.title
        }
        fun checkWinterEvent(s: Session, date: Double = now()) {
            s.christmasAvailable = winterAvailable(date)
            if (s.ordinary && winterMission(date) && earnWinter(s, date)) s.christmasAvailable = winterAvailable(date)
        }
        private fun opening(s: Session) {
            val rewards = openingRewards()
            s.openingAvailable = rewards.first
            s.postcard = rewards.second
        }
        fun checkOpeningEvent(s: Session, deed: String? = null, date: Double = now()) {
            if (!openingEligible(date) || isLookingAtSharedNetwork || !s.ordinary) return
            val earned = earnOpening(s, date, deed)
            if (earned.isEmpty()) return
            celebrate(s, earned)
            opening(s)
        }
        fun midnight(s: Session, date: Double = now()) {
            if (s.ordinary && "railways" in s.layers) collectStamps(s, date)
            checkWinterEvent(s, date)
            checkCompanyRankPromotion(s)
            checkAchievements(s, date)
            airMaps.check(s)
        }

        var appearanceStore: AppearanceStore? = null
        private fun attachChoices(s: Session, row: String?) {
            s.christmasAvailable = winterAvailable(now())
            opening(s)
            if (row != null) {
                s.christmas = preferences.christmasLiveries[row].orEmpty().toSet()
                s.opening = preferences.openingLiveries[row].orEmpty().toSet()
                s.paints = preferences.trainPaints[row].orEmpty().mapNotNull { (line, paints) ->
                    integer(line)?.takeIf { paints.isNotEmpty() }?.let { it to paints }
                }.toMap()
            }
            s.appearance = appearanceStore?.load(row) ?: Appearance()
            appearanceAccess(s, paywallMapID(s.world))
            attachLineEras(s, row?.let { "row:$it" })
        }
        /** Where the lines' eras are kept (`attachLineEraPersistence(key:)`); `null` keeps them by the map. */
        var attachLineEras: (Session, String?) -> Unit = { _, _ -> }
        enum class Choice { CHRISTMAS, OPENING, PAINTS, APPEARANCE }
        fun keepChoice(s: Session, choice: Choice, date: Double = now()) {
            if (session !== s || isLookingAtSharedNetwork) return
            val empty = when (choice) {
                Choice.CHRISTMAS -> s.christmas.isEmpty()
                Choice.OPENING -> s.opening.isEmpty()
                Choice.PAINTS -> s.paints.isEmpty()
                Choice.APPEARANCE -> s.appearance.values.isEmpty()
            }
            if (!empty && gameRow == null) gameRow = library.newRow(date)
            if (choice == Choice.APPEARANCE) {
                appearanceStore?.save(gameRow, s.appearance)
                return
            }
            val row = gameRow ?: return
            fun <T> Map<String, T>.replace(value: T) = if (empty) this - row else this + (row to value)
            val p = preferences
            when (choice) {
                Choice.CHRISTMAS -> update(p.copy(christmasLiveries = p.christmasLiveries.replace(s.christmas.sorted())))
                Choice.OPENING -> update(p.copy(openingLiveries = p.openingLiveries.replace(s.opening.sorted())))
                Choice.PAINTS -> update(p.copy(trainPaints = p.trainPaints.replace(s.paints.mapKeys { it.key.toString() })))
                Choice.APPEARANCE -> Unit
            }
        }

        val autosave get() = entries.firstOrNull { it.kind == Kind.AUTOSAVE && it.problem == null }
        val olderAutosaves get() = entries.filter { it.kind == Kind.AUTOSAVE && it.problem == null && it != autosave }
        val otherSaves get() = entries.filter { it.kind == Kind.MANUAL || it.problem != null }
        fun autosavesToGoBackTo(done: (List<Entry>) -> Unit) = saves.enqueue(false, library::autosaves) { read ->
            val result = read.getOrThrow().filter { it.problem == null }
            if (result.isEmpty()) session?.message = failure(text(
                "There is no autosave to go back to yet: one is taken every 15 minutes of play.",
                "還沒有可以回去的自動存檔：遊戲中每 15 分鐘會存一份。",
                "戻れる自動保存がまだありません：プレイ15分ごとに作成されます。"))
            done(result)
        }
        fun earlierVersions(entry: Entry, done: (List<Entry>) -> Unit) =
            saves.enqueue(false, { library.earlierVersions(entry) }) { done(it.getOrThrow()) }
        fun refresh() {
            listRead++
            entries = saves.sync(library::entries)
        }
        fun refreshInBackground() {
            refreshInBackground {}
        }
        private fun refreshInBackground(done: () -> Unit) {
            val read = ++listRead
            saves.enqueue(false, library::entries) {
                if (listRead == read) entries = it.getOrThrow()
                done()
            }
        }
        fun rename(entry: Entry, name: String) = changeSaves { library.rename(entry, name) }
        fun delete(entries: List<Entry>) = changeSaves { library.delete(entries) }
        fun delete(entry: Entry) = delete(listOf(entry))
        private fun changeSaves(change: () -> Unit) {
            val read = ++listRead
            saves.enqueue(work = { runCatching(change).exceptionOrNull() to library.entries() }) {
                val (error, list) = it.getOrThrow()
                message = error?.let(::failure)
                if (listRead == read) entries = list
            }
        }

        var cloudSync: ((SyncRequest) -> SyncOutcome?)? = null
        var cloudSaves: CloudSaves = CloudSaves.Off
            private set
        private var cloudMarks = emptyMap<String, CloudSaveMark>()
        fun cloudMark(entry: Entry) = cloudMarks[entry.id]
        private var latestRound = 0L
        private var keptTwice = 0
        fun syncNow(date: Double = now()) = cloudSaves != CloudSaves.Syncing && syncSaves(date)
        fun syncSaves(date: Double = now()): Boolean {
            val sync = cloudSync ?: return false
            val begun = gamesBegun
            val round = ++latestRound
            val request = SyncRequest(date, session != null, gameIsOpen::value, { saves.waiting > 0 })
            if (cloudSaves != CloudSaves.CloudOff) cloudSaves = CloudSaves.Syncing
            saves.enqueue(false, { sync(request) }) {
                val outcome = it.getOrThrow()
                if (round == latestRound) {
                    cloudSaves = CloudSaves.after(outcome, date)
                    cloudMarks = outcome?.marks.orEmpty().mapKeys { mark -> mark.key + ".json" }
                }
                if (outcome == null) return@enqueue
                val row = gameRow
                if (begun == gamesBegun && row != null) outcome.movedRows[row]?.let { moved -> moveChoices(row, moved) }
                keptTwice += outcome.keptBoth.size
                if (session == null) {
                    if ((outcome.downloaded + outcome.deleted + outcome.keptBoth).isNotEmpty()) refresh()
                    tellOfSavesKeptTwice()
                }
            }
            return true
        }
        private fun moveChoices(row: String, moved: String) {
            gameRow = moved
            fun <T : Any> Map<String, T>.move() = get(row)?.let { (this - row) + (moved to it) } ?: this
            update(preferences.copy(christmasLiveries = preferences.christmasLiveries.move()))
            update(preferences.copy(openingLiveries = preferences.openingLiveries.move()))
            update(preferences.copy(trainPaints = preferences.trainPaints.move()))
            val store = appearanceStore ?: return
            val old = store.load(row)
            if (old.allowsWriteBack && old.values.isNotEmpty()) {
                store.save(moved, old)
                store.clear(row)
            }
        }
        private fun tellOfSavesKeptTwice() {
            if (keptTwice <= 0) return
            message = success(CloudSaves.keptTwiceText(keptTwice, language))
            keptTwice = 0
        }

        var isLookingAtSharedNetwork = false
            private set
        private var lookedAtCompany: String? = null
        var receivedNetwork: Network? = null
            private set
        var isReadingReceivedNetwork = false
            private set
        fun companyNameToShare(own: String?) = if (isLookingAtSharedNetwork) lookedAtCompany else own
        fun lookingIsNotSaved() = text(
            "A friend's network you are only looking at is not saved. Open the file again and start a new game from it to keep it.",
            "只看的朋友路網不會存檔。要留下來，再開一次檔案，選「從這張路網開新的一局」。",
            "見ているだけの友達の路線網は保存されません。残すには、ファイルをもう一度開き、そこからニューゲームを始めてください。")
        private fun report(error: Throwable, playing: Session? = session) {
            val reason = failure(error)
            if (playing != null && playing === session) playing.message = reason else message = reason
        }
        /** Reads the file someone sent in the [background], then offers it. */
        fun receiveNetwork(read: () -> Network) {
            isReadingReceivedNetwork = true
            background.enqueue(false, read, ::received)
        }
        fun received(result: Result<Network>) {
            isReadingReceivedNetwork = false
            receivedNetwork = result.getOrNull()
            result.exceptionOrNull()?.let { report(it) }
        }
        fun dismissReceivedNetwork() {
            receivedNetwork = null
        }
        /** Looks at [network], or, given its [newGame], starts a game of the player's own from it. */
        fun play(network: Network, newGame: (() -> GameWorld)? = null): Boolean {
            receivedNetwork = null
            if (newGame == null) return keepingGameFirst {
                if (!begin(network.world, false, network.news, isDemo = true)) return@keepingGameFirst false
                isLookingAtSharedNetwork = true
                lookedAtCompany = network.company
                session?.message = success(text("You are looking at a friend's network. Nothing here is saved.", "你在看朋友的路網，這裡的一切都不會存檔。", "友達の路線網を見ています。ここでは何も保存されません。"))
                true
            }
            val map = if (isPaywallActive) paywallMapID(network.world) else null
            if (map != null && !canTakeMap(map)) return false
            isReadingReceivedNetwork = true
            background.enqueue(false, newGame) { made ->
                isReadingReceivedNetwork = false
                made.exceptionOrNull()?.let { report(it) }
                made.getOrNull()?.let { world -> gameKept { keepingGameFirst { begin(world, true, isDemo = true, taking = map) } } }
            }
            return true
        }

        /** Gives a session the app's players of sound and music. */
        var connect: (Session) -> Unit = {}
        /** The music back to full, and the running, weather, platform, nature and cabin sounds off. */
        var silence: () -> Unit = {}
        var playTransition: () -> Unit = {}
        var worldToSave: (Session) -> GameWorld = { it.world }
        fun begin(
            input: GameWorld, keepingAutosave: Boolean, news: NewsLogData? = null, isDemo: Boolean = false,
            roads: Any? = null, row: String? = null, autosavingAt: Double? = null, startingPart: String? = null,
            taking: String? = null, autosaved: () -> Unit = {},
        ): Boolean {
            if (leaving != null) {
                saves.sync {}
                if (!settleLeaving()) return false
            }
            val found = unplayable(input)
            if (found != null && found.reason != Reason.NOT_READ) {
                if (found.reason == Reason.NOT_DOWNLOADED) downloads.ask(found.city)
                say(found)
                return false
            }
            // Decision 2552: closed since it was asked for.
            if (taking != null && !canTakeMap(taking)) {
                sayMapNotTaken()
                return false
            }
            val copy = input.deepCopy()
            val grown = data.overseas.firstNotNullOfOrNull { it.grow(copy) } ?: copy
            val world = withFreePlayFunds(data.layers["coaches"]?.let { coachStops(grown, it) } ?: grown)
            val demo = isDemo || (news == null && isDemoMode)
            keptByBegin = null
            if (keepingAutosave) {
                try {
                    keptByBegin = saves.sync(library::archiveAutosave)
                    if (autosavingAt != null) {
                        val saved = world.deepCopy()
                        saves.enqueue(work = { library.save(saved, news, Kind.AUTOSAVE, autosavingAt, row = row) }) { autosaved() }
                    }
                } catch (error: SaveLibraryException) {
                    message = failure(error)
                    return false
                }
            }
            if (taking != null && !takeMap(taking)) {
                sayMapNotTaken()
                refresh()
                return false
            }
            stopLessonClock()
            session?.running = false
            isLookingAtSharedNetwork = false
            lookedAtCompany = null
            val s = Session(world, (news ?: NewsLogData()).copy(isDemo = demo || news?.isDemo == true), lessonOf(world))
            val ground = attach(s, roads, false)
            connect(s)
            silence()
            if (!demo) s.tutorialStepToResume = preferences.tutorialStepToResume
            airMaps.check(s)
            parts(s, ground, startingPart, false)
            session = s
            unplayableGame = found
            gameRow = row
            keptForLesson = null
            attachChoices(s, row)
            gamesBegun++
            gameIsOpen.isOpen = true
            startLessonClock()
            lastSlotWorld = worldToSave(s).deepCopy()
            message = null
            playTransition()
            s.running = isActive
            refresh()
            return true
        }

        fun openDemo(make: () -> GameWorld) = begin(make(), true, isDemo = true)
        fun openDemo(seed: UInt, make: () -> GameWorld, setCityRequests: (GameWorld, UInt) -> Unit) =
            openDemo { make().also { setCityRequests(it, seed) } }

        /** [make] runs the demo on to its time in the [background]; `false` for a time that is not one. */
        fun openDemo(time: String, paused: Boolean, make: (DemoTime) -> GameWorld): Boolean {
            val plan = demoTime(time, paused) ?: return false
            background.enqueue(false, { make(plan) }) { begin(it.getOrThrow(), true, isDemo = true) }
            return true
        }
        /** [lay] lays up to that many lines and says how many it laid. */
        fun openFrameTimeBench(lines: Int, make: () -> GameWorld, lay: (Session, Int, (Int) -> Unit) -> Unit, done: (Session?) -> Unit) {
            if ("railways" !in data.layers || !openDemo(make)) return done(null)
            val s = session ?: return done(null)
            lay(s, lines) { laid ->
                if (laid != lines && session === s) returnToStart()
                done(s.takeIf { laid == lines })
            }
        }
        fun openScreenshotScene(needsData: Boolean, make: (water: Any?) -> GameWorld, prepare: (Session) -> Unit) {
            fun open() {
                val water = data.layers["water"]
                background.enqueue(false, { make(water) }) {
                    begin(it.getOrThrow(), true, isDemo = true)
                    session?.let(prepare)
                }
            }
            if (needsData) whenDataIsRead(::open) else open()
        }

        private data class Read(
            val world: GameWorld, val news: NewsLogData?, val entry: Entry? = null,
            val fallback: Boolean = false, val latest: SaveLibraryEngine.LatestAutosave? = null,
        )
        var readsSavesAtOnce = false
        var isLoadingSave = false
            private set
        /** Decision 2560: the loading [isLoadingSave] stands for (`savingRun`); only it ends it. */
        private var saveRun: LoadingRun? = null
        private var saveScreenDue: Double? = null

        /** `GameSession.roadsReadAhead`: the roads a world will read with this data, given the water on its map. */
        var roadsReadAhead: (GameWorld, RealWorldData, Any?, LoadingRun?) -> Any? = { _, _, _, _ -> null }

        /** Looked at once, [loadingScreenDelayMillis] after the read began. */
        private fun showDelayedLoading(date: Double) {
            if (date < (saveScreenDue ?: return)) return
            saveScreenDue = null
            val run = saveRun ?: return
            if (shownRun == null && !run.cancelled) shownRun = run
        }
        /** Ends the reading of [run]'s save; nothing when it is another's turn (decision 2560). */
        private fun endLoadingSave(run: LoadingRun) {
            gameIsOpen.endLoading(run)
            if (saveRun !== run) return
            saveRun = null
            saveScreenDue = null
            isLoadingSave = false
        }
        /**
         * Reads a save after the saves queued before it, then the roads its game will read. [finish] has
         * the loading (`null` with [readsSavesAtOnce]) and calls its last argument once what it writes is
         * written; [ended] runs however the read ends. Decision 2560: the loading screen, once up, stays
         * until the game opens, over what is written first too.
         */
        private fun open(
            read: () -> Read?, ended: () -> Unit = {}, finish: (Result<Read?>, Any?, LoadingRun?, () -> Unit) -> Unit,
        ): Boolean {
            if (isLoadingSave) return false
            if (readsSavesAtOnce) {
                finish(runCatching { saves.sync(read) }, null, null) {}
                ended()
                return true
            }
            val begun = gamesBegun
            lateinit var run: LoadingRun
            run = LoadingRun(RealWorldLoading(null, listOf(Step.READING_SAVE, Step.READING_ROADS), session != null)) {
                // Stopped on the start screen while the autosaves are being put in order: another save
                // waits for the list to say so.
                if (!run.loading.isDone || session != null) endLoadingSave(run)
            }
            isLoadingSave = true
            saveRun = run
            gameIsOpen.beginLoading(run)
            saveScreenDue = now() + loadingScreenDelayMillis / 1000.0
            fun release() {
                val _ = finishLoading(run)
                endLoadingSave(run)
            }
            fun end() {
                release()
                ended()
            }
            fun opened(result: Result<Read?>, roads: Any?) {
                if (gamesBegun != begun) return end()
                // Until the game opens, no other save is opened meanwhile.
                var waited = false
                finish(result, roads, run) {
                    if (waited && run.cancelled && session == null) refreshInBackground(::end) else end()
                }
                waited = true
                // The game is open already, whatever is still being written.
                if (gamesBegun != begun) release()
            }
            afterSteps {
                if (run.cancelled) return@afterSteps end()
                // One stopped before its turn is not read.
                saves.enqueue(work = { if (run.cancelled) null else read() }) { result ->
                    val world = result.getOrNull()?.world
                    fun readRoads() {
                        val source = data
                        step(run, { meter ->
                            world?.let { roadsReadAhead(it, source, source.water(SavedMap.fromWorld(it)), meter) }
                        }, ::end) { opened(result, it) }
                    }
                    if (!run.advance()) end()
                    else if (world != null && unplayable(world)?.reason == Reason.NOT_READ) whenDataIsRead(::readRoads)
                    else readRoads()
                }
            }
            return true
        }
        fun continueGame(date: Double = now()): Boolean {
            val candidates = entries.filter { it.kind == Kind.AUTOSAVE && it.problem == null }
            if (candidates.isEmpty()) {
                message = failure(text("There is no game to continue.", "沒有可以繼續的遊戲。", "続けられるゲームがありません。"))
                return false
            }
            return loadAutosave(candidates, true, date)
        }
        /** [then] runs once the load is over, however it went; not when none was started (`false`). */
        fun load(entry: Entry, date: Double = now(), then: () -> Unit = {}): Boolean {
            if (entry.kind == Kind.AUTOSAVE) return loadAutosave(listOf(entry), false, date, then)
            return open({ Read(library.load(entry), library.news(entry)) }, then) { result, roads, _, done ->
                val version = entry.id.startsWith(SaveLibraryEngine.VERSIONS_FOLDER + "/")
                val read = result.getOrElse {
                    message = failure(it)
                    null
                }
                val begins = read != null && begin(read.world, true, read.news, roads = roads, row = entry.row,
                    autosavingAt = date.takeIf { version }, autosaved = done)
                if (!begins || !version) done()
            }
        }
        fun importSave(read: () -> ByteArray): Boolean {
            val bytes = runCatching(read).getOrElse {
                message = failure(SaveError.FileSystem.playerMessage(language))
                return false
            }
            return open({
                if (bytes.size > maximumSaveBytes) throw SaveLibraryException(SaveError.TooLarge)
                val (world, news) = SaveLibraryEngine.decodeWithNews(bytes)
                Read(world, news)
            }) { result, roads, _, done ->
                result.onFailure { message = failure(it) }
                result.getOrNull()?.let { begin(it.world, true, it.news, roads = roads) }
                done()
            }
        }
        var timeZoneOffsetSeconds = 0
        private fun loadAutosave(candidates: List<Entry>, fallingBack: Boolean, date: Double, then: () -> Unit = {}): Boolean {
            if (isLoadingSave) return false
            val playing = session
            if (playing != null) recordChallengeResult(date)
            val current = playing?.takeIf { canSave }?.let { worldToSave(it).deepCopy() to it.news }
            val holding = playing != null && holdsUnplayableGame
            val row = gameRow
            fun readCandidates(): Read? {
                var check = current == null && !holding
                for (entry in candidates) {
                    val main = entry.id == SaveLibraryEngine.AUTOSAVE_FILE
                    try {
                        val world = library.load(entry)
                        val latest = if (check) library.latestAutosave(if (main) world else null) else null
                        return Read(world, library.news(entry), entry, entry != candidates.first(), latest)
                    } catch (error: SaveLibraryException) {
                        if (!fallingBack || error.error != SaveError.Damaged) throw error
                        if (main) check = false
                    }
                }
                return null
            }
            return open(::readCandidates, then) { result, roads, run, done ->
                val read = result.getOrElse {
                    report(it, playing)
                    return@open done()
                }
                if (read == null) {
                    message = failure(text("None of the autosaves can be loaded.", "所有自動存檔都讀不了。", "どの自動保存も読み込めません。"))
                    return@open done()
                }
                val entry = requireNotNull(read.entry)
                fun start() = begin(read.world, false, read.news, roads = roads, row = entry.row)
                val problem = unplayable(read.world)
                if (problem != null && problem.reason != Reason.NOT_READ) {
                    start()
                    return@open done()
                }
                val map = (read.latest?.map as? SaveLibraryEngine.SaveOutcome.Success)?.value
                val stamp = if (map != null && unplayable(map) == null) read.latest.stamp else null
                fun keep(): Boolean {
                    val newest = current == null && library.newestAutosave()?.id == entry.id
                    val latest = if (current == null) library.latestAutosaveStamp() else null
                    when (keepDecision(current != null, newest, entry.id == SaveLibraryEngine.AUTOSAVE_FILE,
                        latest != null, holding, stamp != null && stamp == latest)) {
                        Keep.CURRENT_SLOT -> library.saveAutosaveSlot(requireNotNull(current).first, current.second, date, row, entry.id)
                        Keep.APART -> library.keepLatestAutosaveApart()
                        Keep.LATEST_SLOT -> library.keepLatestAutosaveInSlot(entry.id)
                        Keep.NONE -> return false
                    }
                    return true
                }
                val begun = gamesBegun
                fun goOn(kept: Result<Boolean>) {
                    // Decision 2560: nor does one the player stopped open.
                    if (gamesBegun != begun || run?.cancelled == true) return
                    val wentBack = kept.getOrElse { report(it, playing); return }
                    start()
                    if (read.fallback) {
                        val clock = entry.savedAt?.let { SaveLibraryEngine.clockText(it, timeZoneOffsetSeconds) } ?: "–"
                        session?.message = failure(text(
                            "The newest save could not be loaded. Continued from the save of $clock.",
                            "最新的存檔讀不了，已從 $clock 的存檔繼續。",
                            "最新のセーブを読み込めませんでした。${clock}のセーブから続けます。"))
                    }
                    if (wentBack) autosaveInBackground(date)
                }
                if (readsSavesAtOnce) {
                    goOn(runCatching { saves.sync(::keep) })
                    done()
                } else saves.enqueue(work = ::keep) {
                    goOn(it)
                    done()
                }
            }
        }

        private val canSave get() = session != null && !isLookingAtSharedNetwork && !holdsUnplayableGame
        private fun write(s: Session, date: Double, manual: Boolean = false, name: String? = null, slot: GameWorld? = null) {
            val row = gameRow
            val world = (slot ?: worldToSave(s)).deepCopy()
            val news = s.news
            saves.enqueue(work = {
                if (slot != null) library.saveAutosaveSlot(world, news, date, row).entry
                else library.save(world, news, if (manual) Kind.MANUAL else Kind.AUTOSAVE, date, name, row)
            }) { result ->
                result.onFailure { s.message = failure(it) }
                if (manual) {
                    result.onSuccess { entry ->
                        s.message = success(entry.name?.let { text("Saved the game as \"$it\".", "已儲存遊戲：「$it」。", "「${it}」として保存しました。") }
                            ?: text("Saved the game.", "已儲存遊戲。", "保存しました。"))
                    }
                    refresh()
                }
            }
        }
        fun saveCurrentGame(date: Double = now(), name: String? = null) {
            val s = session ?: return
            if (!canSave) {
                s.message = failure(if (isLookingAtSharedNetwork) lookingIsNotSaved() else requireNotNull(unplayableGame).city.notSavedText(advisor))
                return
            }
            if (name != null || gameRow == null) gameRow = library.newRow(date, listOfNotNull(gameRow))
            Choice.entries.forEach { keepChoice(s, it) }
            write(s, date, manual = true, name = name)
        }
        fun autosaveCurrentGame(date: Double = now(), refreshing: Boolean = true): Boolean {
            val s = session ?: return false
            if (!canSave) return true
            recordChallengeResult(date)
            return try {
                saves.sync { library.save(worldToSave(s), s.news, Kind.AUTOSAVE, date, row = gameRow) }
                if (refreshing) refresh()
                true
            } catch (error: SaveLibraryException) {
                s.message = failure(error)
                false
            }
        }
        fun autosaveInBackground(date: Double = now()): Boolean {
            if (!canSave) return false
            recordChallengeResult(date)
            write(requireNotNull(session), date)
            return true
        }
        fun autosaveSlotInBackground(date: Double = now()): Boolean {
            if (!canSave) return false
            val s = requireNotNull(session)
            val world = worldToSave(s)
            if (world == lastSlotWorld) return false
            lastSlotWorld = world.deepCopy()
            recordChallengeResult(date)
            write(s, date, slot = world)
            return true
        }
        /** Calls [done] once every save queued so far is written. */
        fun savesWritten(done: () -> Unit) = saves.enqueue(false, {}) { done() }
        var isKeepingGame = false
            private set
        private val afterKeeping = mutableListOf<() -> Unit>()
        /** Calls [done] once the game being written before another opens is, and the other opened; at once without one. */
        fun gameKept(done: () -> Unit) {
            if (isKeepingGame) afterKeeping.add(done) else done()
        }
        private fun keepingGameFirst(waiting: Boolean = false, next: () -> Boolean): Boolean {
            if (isKeepingGame) return false
            if (!canSave) return next()
            val date = now()
            if (waiting) return autosaveCurrentGame(date, false) && next()
            val s = requireNotNull(session)
            isKeepingGame = true
            s.running = false
            recordChallengeResult(date)
            val world = worldToSave(s).deepCopy()
            val news = s.news
            val row = gameRow
            val begun = gamesBegun
            saves.enqueue(work = { library.save(world, news, Kind.AUTOSAVE, date, row = row) }) { result ->
                isKeepingGame = false
                if (session === s && begun == gamesBegun) {
                    val error = result.exceptionOrNull()
                    if (error == null) {
                        val _ = next()
                    } else {
                        s.message = failure(error)
                        if (isActive) s.running = true
                    }
                }
                val waiting = afterKeeping.toList()
                afterKeeping.clear()
                waiting.forEach { it() }
            }
            return true
        }

        var unsavedLeaving: String? = null
            private set
        private class Leaving(val game: Session, val row: String?, val read: Long) {
            @Volatile var result: Result<List<Entry>>? = null
        }
        private var leaving: Leaving? = null
        val isReturningToStart get() = leaving != null
        fun returnToStart() {
            if (session != null && !autosaveCurrentGame(refreshing = false)) {
                unsavedLeaving = session?.message?.takeUnless { it.success }?.text
                return
            }
            leaveGame()
            refresh()
            afterLeaving()
        }
        fun leaveWithoutSaving() {
            if (unsavedLeaving == null) return
            leaveGame()
            refreshInBackground()
            afterLeaving()
        }
        fun keepPlayingUnsaved() {
            unsavedLeaving = null
        }
        fun tryLeavingAgain() {
            if (unsavedLeaving == null) return
            unsavedLeaving = null
            returnToStartInBackground()
        }
        fun returnToStartInBackground(date: Double = now()): Boolean {
            if (isReturningToStart) return false
            if (!canSave) {
                returnToStart()
                return false
            }
            val s = requireNotNull(session)
            s.running = false
            recordChallengeResult(date)
            val world = worldToSave(s).deepCopy()
            val news = s.news
            val left = Leaving(s, gameRow, ++listRead)
            leaving = left
            saves.enqueue(work = {
                left.result = runCatching {
                    library.save(world, news, Kind.AUTOSAVE, date, row = left.row)
                    library.entries()
                }
            }) { settleLeaving() }
            leaveGame()
            return true
        }
        private fun settleLeaving(): Boolean {
            val left = leaving ?: return true
            val result = left.result ?: return true
            leaving = null
            val list = result.getOrElse {
                val reason = failure(it)
                session = left.game
                gameRow = left.row
                gameIsOpen.isOpen = true
                startLessonClock()
                playTransition()
                if (isActive) left.game.running = true
                left.game.message = reason
                unsavedLeaving = reason.text
                return false
            }
            if (listRead == left.read) entries = list
            afterLeaving()
            return true
        }
        private fun leaveGame() {
            unsavedLeaving = null
            stopLessonClock()
            val left = session
            left?.running = false
            session = null
            unplayableGame = null
            isLookingAtSharedNetwork = false
            lookedAtCompany = null
            gameIsOpen.isOpen = false
            silence()
            message = null
            if (left != null) playTransition()
        }
        private fun afterLeaving() {
            tellOfSavesKeptTwice()
            syncSaves()
        }
        fun setActive(active: Boolean) {
            if (isActive == active) return
            isActive = active
            if (active) {
                startLessonClock()
                syncSaves()
                if (!isKeepingGame && (!holdsUnplayableGame || unplayableGame?.reason == Reason.NOT_READ)) session?.running = true
                nextSlot = now() + autosaveInterval
            } else {
                nextSlot = null
                stopLessonClock()
                session?.running = false
                autosaveInBackground()
                syncSaves()
            }
        }
        /** The host's timer, every [meterIntervalMillis]: the loading screen, and the autosave taken in turn. */
        fun tick(date: Double = now()) {
            showDelayedLoading(date)
            shownRun?.count()
            if (date < (nextSlot ?: return)) return
            nextSlot = date + autosaveInterval
            autosaveSlotInBackground(date)
        }
    }
}
