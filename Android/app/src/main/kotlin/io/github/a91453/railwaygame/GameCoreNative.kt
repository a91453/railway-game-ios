package io.github.a91453.railwaygame

import java.nio.ByteBuffer

/**
 * GameCore (Swift) through its C interface: `Sources/GameCoreJNI/GameCoreJNI.c`
 * registers each of these when the library loads, and each calls the `rg_`
 * function of `Sources/GameCoreJNI/include/GameCoreC.h`.
 *
 * A world is a handle; one thread at a time uses it ([GameSession] keeps it
 * on its own thread).
 */
object GameCoreNative {
    /** How many doubles [trains] writes for a train: `RG_TRAIN_STRIDE`. */
    const val TRAIN_STRIDE = 5
    /** How many floats [trains3d] writes for a train: `RG_TRAIN_3D_STRIDE`. */
    const val TRAIN_3D_STRIDE = 8
    /** Byte stride of one Filament-ready vertex from [sceneMeshCopy]: `RG_VERTEX_3D_BYTES`. */
    const val VERTEX_3D_BYTES = 36
    /** Float count written by [lighting3d]: `RG_LIGHTING_3D_FLOATS`. */
    const val LIGHTING_3D_FLOATS = 32

    init {
        System.loadLibrary("GameCoreC")
    }

    /** A save file's world. Throws [IllegalArgumentException] with GameCore's reason. */
    @JvmStatic external fun load(save: ByteArray): Long

    @JvmStatic external fun free(world: Long)

    /** Tenths of a game second a tick is: 0 (paused), 1, 10, 60, 600, 1200 or 6000. */
    @JvmStatic external fun setSpeed(world: Long, tenthsPerTick: Int): Boolean

    @JvmStatic external fun advance(world: Long, ticks: Int): Boolean

    /** Game time, in seconds since the game's first midnight. */
    @JvmStatic external fun seconds(world: Long): Long

    /** Simulation time of day in seconds since midnight `[0, 86400)`, including sub-second tenths. */
    @JvmStatic external fun timeOfDay(world: Long): Double

    /** Writes [LIGHTING_3D_FLOATS] floats of solar, ambient hemisphere, sky/fog, night and colour-grade state into [out]. */
    @JvmStatic external fun lighting3d(world: Long, out: FloatArray): Boolean

    /** The middle of the map: longitude, latitude. `null` for a blank map. */
    @JvmStatic external fun anchor(world: Long): DoubleArray?

    /**
     * Writes the trains on the track into [buffer] (direct, in the machine's
     * byte order), [TRAIN_STRIDE] doubles each: number, longitude, latitude,
     * bearing, state. How many trains there are, which may be more than fit.
     */
    @JvmStatic external fun trains(world: Long, buffer: ByteBuffer): Int

    /** Every piece of track: its point count, then each point's longitude and latitude. */
    @JvmStatic external fun tracks(world: Long): DoubleArray

    @JvmStatic external fun stationCount(world: Long): Int

    /**
     * Station [index]'s name in UTF-8; fills [place] with its longitude,
     * latitude and kind (1 station, 2 depot). `null` when there is none.
     */
    @JvmStatic external fun station(world: Long, index: Int, place: DoubleArray): ByteArray?

    /**
     * Decision 1184 (Android Spike 3): writes trains in 3D scene metres into
     * [buffer] (direct, native byte order), [TRAIN_3D_STRIDE] floats each:
     * id, x (east), y (up), z (south), yawRadians, state, cars, carPitchMetres.
     */
    @JvmStatic external fun trains3d(world: Long, buffer: ByteBuffer): Int

    /**
     * Builds (or reuses cached) static 3D Taipei/corridor scene mesh centred at
     * ([centerX], [centerZ]) with detail [radius] metres, returning
     * `[vertexCount, indexCount]`.
     */
    const val ECONOMY_SUMMARY_STRIDE = 16
    const val LINE_INFO_STRIDE = 20
    const val LINE_STOP_STRIDE = 6
    const val STATION_DETAIL_STRIDE = 16
    const val STATION_ARRIVAL_STRIDE = 8
    const val CATALOG_LINE_STRIDE = 8
    const val LINE_DISPATCH_STRIDE = 8

    const val STATUS_OK = 0
    const val STATUS_ALREADY_OWNED = 1
    const val STATUS_INSUFFICIENT_FUNDS = 2
    const val STATUS_INVALID_TARGET = 3
    const val STATUS_FAILED = 4
    const val STATUS_LOCKED = 5
    /** Decision 2441: the station's shops are at their top level, or stand already where new ones were asked for. */
    const val STATUS_COMMERCE_MAXED_OUT = 6
    /** Decision 2441: the station has no shops to upgrade or demolish. */
    const val STATUS_NO_COMMERCE = 7
    /** Decision 2475: the terms shown are no longer the ones in force. */
    const val STATUS_STALE_QUOTE = 8
    /** Decision 2475: a fare, price, amount or term GameCore does not take, or more than the bank lends. */
    const val STATUS_INVALID_AMOUNT = 9
    /** Decision 2475: free play borrows nothing. */
    const val STATUS_NEEDS_MANAGEMENT = 10
    /** Decision 2475: not with unlimited funds. */
    const val STATUS_NEEDS_LIMITED_FUNDS = 11
    /** Decision 2515: the station has had both expansions. */
    const val STATUS_EXPANSION_MAXED_OUT = 12
    /** Decision 2515: too few people went through the station yesterday. */
    const val STATUS_STATION_TOO_QUIET = 13
    /** Decision 2515: the station has not been full on enough of the last days. */
    const val STATUS_STATION_NOT_FULL = 14
    /** Decision 2520: both government contracts the company may hold are in hand. */
    const val STATUS_CONTRACTS_FULL = 15
    /** Decision 2520: the game has no deeper economy, freight or building materials. */
    const val STATUS_NOT_ENABLED = 16
    /** Decision 2520: a train is still on the line. */
    const val STATUS_TRAIN_ON_LINE = 17

    /** Decision 2534: what a station's freight yard sends ([setStationFreightProduct]). */
    const val FREIGHT_GOODS = 0
    const val FREIGHT_MATERIALS = 1

    @JvmStatic external fun sceneMeshCounts(world: Long, centerX: Float, centerZ: Float, radius: Float): IntArray?

    /**
     * Copies the cached 3D scene mesh into direct [vertices] (`36 B × vertexCount`)
     * and [indices] (`4 B × indexCount`) buffers.
     */
    @JvmStatic external fun sceneMeshCopy(
        world: Long, centerX: Float, centerZ: Float, radius: Float,
        vertices: ByteBuffer, indices: ByteBuffer,
    ): Boolean

    /** Decision 2403: the tunnels round there, which the mesh leaves out, as [Tunnels3D.of] reads them. */
    @JvmStatic external fun tunnels3D(world: Long, centerX: Float, centerZ: Float, radius: Float): FloatArray?

    /** Decision 2461: where every tunnel opens: x, y, z of the rails there, metres from the origin of [sceneMeshCopy]; empty with none. */
    @JvmStatic external fun tunnelOpenings(world: Long): FloatArray?

    /**
     * Decision 2289: the station landmarks standing on the drawn land ([StationLandmark.pack]),
     * in place of those told before: [sceneMeshCounts] then leaves out what they take the place
     * of. 1 when they are others than before, 0 when the same, -1 when they could not be read
     * (nothing changes). A world just made has none; never saved.
     */
    @JvmStatic external fun setSuppressedStations(world: Long, landmarks: DoubleArray): Int

    /** For each of them, in their order, the scene height of the drawn rails its own go on; NaN where it stands on the ground. */
    @JvmStatic external fun suppressedStationRails(world: Long): FloatArray?

    @JvmStatic external fun economySummary(world: Long): LongArray?
    @JvmStatic external fun stationsScenePos(world: Long): FloatArray?
    @JvmStatic external fun lineCount(world: Long): Int
    @JvmStatic external fun lineInfo(world: Long, index: Int, outMetrics: LongArray): ByteArray?
    @JvmStatic external fun lineStops(world: Long, lineIndex: Int): LongArray?
    @JvmStatic external fun stationDetail(
        world: Long,
        stationIndex: Int,
        outMetrics: LongArray,
        outSceneXyz: FloatArray?,
    ): Boolean
    @JvmStatic external fun stationLines(world: Long, stationIndex: Int): IntArray?
    @JvmStatic external fun stationArrivals(world: Long, stationIndex: Int, maxArrivals: Int): LongArray?

    /** Encodes the world as a standard `SavedGame` JSON byte array. */
    @JvmStatic external fun saveWorld(world: Long): ByteArray?

    /** Creates a fresh Taipei–Taoyuan Taiwan `GameWorld` handle. */
    @JvmStatic external fun createTaiwanNewWorld(managementMode: Boolean): Long

    /** Number of real lines in the build catalog for [world]'s map. */
    @JvmStatic external fun catalogCount(world: Long): Int

    /**
     * Writes [CATALOG_LINE_STRIDE] metrics into [outMetrics] and returns NUL-delimited
     * UTF-8 bytes `"key\u0000name\u0000code"`, or `null` when out of bounds.
     */
    @JvmStatic external fun catalogInfo(world: Long, index: Int, outMetrics: LongArray): ByteArray?

    /**
     * Atomically constructs & buys the catalog line identified by [key].
     * Returns `[statusCode, spentCents, lineIndex]`.
     */
    @JvmStatic external fun buyLine(world: Long, key: String): LongArray?

    /** Writes [LINE_DISPATCH_STRIDE] dispatch & fleet metrics for [lineIndex]. */
    @JvmStatic external fun lineDispatchInfo(world: Long, lineIndex: Int): LongArray?

    /** Suspends (`false`) or resumes (`true`) service on [lineIndex]. Returns status code. */
    @JvmStatic external fun lineSetOperating(world: Long, lineIndex: Int, operating: Boolean): Int

    /** Purchases, places, and assigns one consist to [lineIndex]. Returns `[statusCode, costCents]`. */
    @JvmStatic external fun lineAddTrain(world: Long, lineIndex: Int): LongArray?

    /** Unassigns, unplaces, and sells one consist from [lineIndex]. Returns `[statusCode, refundCents]`. */
    @JvmStatic external fun lineRemoveTrain(world: Long, lineIndex: Int): LongArray?

    /** Sets target headway in minutes (`2..60`) on a headway-based line. Returns status code. */
    @JvmStatic external fun lineSetHeadway(world: Long, lineIndex: Int, headwayMinutes: Int): Int

    // Decision 1283 (Android Phase 5A bridge).

    /** [suspendedImport]: the file is not a paused lines' file, or holds a value GameCore refuses. */
    const val SUSPENDED_UNREADABLE = -1
    /** [suspendedImport]: the file was written beside another save. */
    const val SUSPENDED_OTHER_SAVE = -2
    /** How many doubles [trainFollow] writes: `RG_TRAIN_FOLLOW_STRIDE`. */
    const val TRAIN_FOLLOW_STRIDE = 16
    /**
     * Decision 1980: how many it writes for the followed train, with the turnouts it has
     * crossed: `RG_TRAIN_FOLLOW_COUNTED_STRIDE`.
     */
    const val TRAIN_FOLLOW_COUNTED_STRIDE = 17
    /** No train's number: [trainFollow] with it ends the followed train's count. */
    const val NO_TRAIN = -1L
    /** How many longs [region] writes: `RG_REGION_INFO_STRIDE`. */
    const val REGION_INFO_STRIDE = 9
    /** How many doubles [regionPortal] writes: `RG_REGION_PORTAL_STRIDE`. */
    const val REGION_PORTAL_STRIDE = 8

    /**
     * The paused lines' file (JSON) of the world as [saveWorld] saves it now: call it
     * right after [saveWorld], before the world changes, and keep it beside that save.
     * Returns `null` when no line is paused (decision 1296) or the world cannot be saved.
     */
    @JvmStatic external fun suspendedExport(world: Long): ByteArray?

    /**
     * Reads a paused lines' file into a world just read with [load] from the save it
     * lay beside. How many paused lines it holds now, or [SUSPENDED_UNREADABLE] /
     * [SUSPENDED_OTHER_SAVE], when the world is left as it was.
     */
    @JvmStatic external fun suspendedImport(world: Long, sidecar: ByteArray): Int

    /** How many paused lines keep the service they resume to. */
    @JvmStatic external fun suspendedCount(world: Long): Int

    /** Whether the line at [lineIndex] is paused and keeps the service it resumes to. */
    @JvmStatic external fun lineSuspended(world: Long, lineIndex: Int): Boolean

    /**
     * Writes [TRAIN_FOLLOW_STRIDE] doubles of train [trainId] for a following camera
     * into [out] ([TrainFollowState.fromFields] reads them); 0 for no such placed train.
     *
     * Decision 1980: an [out] of [TRAIN_FOLLOW_COUNTED_STRIDE] is for the followed train
     * alone. It counts the turnouts that train crosses from one call to the next, from 0
     * when the train is another; a train that is not there ([NO_TRAIN]) ends the count.
     */
    @JvmStatic external fun trainFollow(world: Long, trainId: Long, out: DoubleArray): Int

    /**
     * Writes [REGION_INFO_STRIDE] longs of the world's region into [out] and gives its
     * id in UTF-8 (empty for none); `null` without a world ([WorldRegionInfo.from]).
     */
    @JvmStatic external fun region(world: Long, out: LongArray): ByteArray?

    /**
     * Writes [REGION_PORTAL_STRIDE] doubles of border portal [index] of the world's
     * region into [out] and gives `"id\u0000toRegion"` in UTF-8; `null` for none
     * ([RegionPortalInfo.from]).
     */
    @JvmStatic external fun regionPortal(world: Long, index: Int, out: DoubleArray): ByteArray?

    // Decision 1378 + Decision 1670: versioned per-car 3D pose stream (`rg_world_car_poses_3d_v1`).

    /** Record format version of [carPoses3DV1]: `RG_CAR_POSE_3D_V1_VERSION`. */
    const val CAR_POSE_3D_V1_VERSION = 1
    /** Byte size of one snapshot header: `RG_CAR_POSE_HEADER_V1_BYTES`. */
    const val CAR_POSE_HEADER_V1_BYTES = 48
    /** Byte size of one car pose record: `RG_CAR_POSE_3D_V1_BYTES`. */
    const val CAR_POSE_3D_V1_BYTES = 36
    /** Long count written into `outMeta` (`[requiredCarCount, snapshotSeq]`): `RG_CAR_POSES_META_STRIDE`. */
    const val CAR_POSES_META_STRIDE = 2

    /** [carPoses3DV1] status: invalid world handle, region, buffer, or array. */
    const val CAR_POSES_STATUS_INVALID = 0
    /** [carPoses3DV1] status: counted (`posesBuffer == null`) or copied (`posesBuffer != null`). */
    const val CAR_POSES_STATUS_OK = 1
    /** [carPoses3DV1] status: `posesBuffer` holds fewer cars than required; check `outMeta[0]`. */
    const val CAR_POSES_STATUS_INSUFFICIENT_CAPACITY = 2
    /** [carPoses3DV1] status: `expectedSnapshotSeq` no longer matches the current snapshot; re-count. */
    const val CAR_POSES_STATUS_STALE = 3

    /** Scene 3D asset region codes for [carPoses3DV1]: `RG_SCENE3D_REGION_*`. */
    const val SCENE3D_REGION_TAIPEI_DEMO = 0
    const val SCENE3D_REGION_KANSAI_QUAD = 1

    /**
     * Decision 1378 + Decision 1670: two-phase count + copy per-car 3D pose bridge
     * (`rg_world_car_poses_3d_v1`).
     *
     * - Count phase (`posesBuffer == null`): writes the 48-byte header into direct
     *   [headerBuffer] (when non-null) and `[requiredCarCount, snapshotSeq]` into
     *   [outMeta] (when non-null, length >= [CAR_POSES_META_STRIDE]).
     * - Copy phase (`posesBuffer != null`): copies 36-byte per-car records straight
     *   into direct [posesBuffer] only when [expectedSnapshotSeq] (non-zero) matches
     *   the current snapshot and capacity suffices.
     *
     * Returns one of `CAR_POSES_STATUS_*`.
     */
    @JvmStatic external fun carPoses3DV1(
        world: Long,
        quadTrainIds: IntArray?,
        region: Int,
        expectedSnapshotSeq: Long,
        headerBuffer: ByteBuffer?,
        posesBuffer: ByteBuffer?,
        outMeta: LongArray?,
    ): Int

    // Decision 1736 + Decision 1741: read-only advisor snapshots, UTF-8 JSON of
    // schema 1 ([AdvisorTelemetryJson] reads them). `null` for no world or an
    // index out of range.

    /** Line [lineIndex]'s capacity snapshot (`rg_world_line_capacity_json`). */
    @JvmStatic external fun lineCapacityJson(world: Long, lineIndex: Int): ByteArray?

    /** Station [stationIndex]'s dwell snapshot (`rg_world_station_dwell_json`). */
    @JvmStatic external fun stationDwellJson(world: Long, stationIndex: Int): ByteArray?

    /** Every bus route's summary (`rg_world_bus_routes_json`). */
    @JvmStatic external fun busRoutesJson(world: Long): ByteArray?

    /** Airports, air routes and freight lines (`rg_world_air_freight_json`). */
    @JvmStatic external fun airFreightJson(world: Long): ByteArray?

    // Decision 1738 + Decision 1741: a new game on any of the five launch maps.

    /**
     * A new game on the map [regionKey] names (`rg_world_create_region_new`): a
     * handle, or `0` for a map the game does not sell or a world GameCore refused,
     * as [createTaiwanNewWorld].
     */
    @JvmStatic external fun createRegionNewWorld(regionKey: String, managementMode: Boolean): Long

    /** The five launch maps as UTF-8 JSON (`rg_world_supported_regions_json`). */
    @JvmStatic external fun supportedRegionsJson(): ByteArray?

    // Decision 1870: a line's timetable by time of day, and its headway in each period.

    /** [lineSetPeriodHeadways]: leave this period as it is (`RG_HEADWAY_KEEP`). */
    const val HEADWAY_KEEP = -1
    /** [lineSetPeriodHeadways]: no target, the trains in service share the round trip (`RG_HEADWAY_AUTOMATIC`). */
    const val HEADWAY_AUTOMATIC = 0

    /** Line [lineIndex]'s timetable by time of day, UTF-8 JSON of schema 1 (`rg_world_line_timetable_json`). */
    @JvmStatic external fun lineTimetableJson(world: Long, lineIndex: Int): ByteArray?

    /**
     * Sets the headway in each period: 2 to 60 minutes, [HEADWAY_AUTOMATIC] or
     * [HEADWAY_KEEP]. A `STATUS_*`: [STATUS_LOCKED] for a line with a real
     * timetable or a paused one.
     */
    @JvmStatic external fun lineSetPeriodHeadways(world: Long, lineIndex: Int, peak: Int, offPeak: Int, low: Int): Int

    // Decision 2441: a station's shops, by the station's own number ([StationDetail.stationId]), not its index.

    /** How many longs [stationCommerceOffer] gives: `RG_STATION_COMMERCE_OFFER_STRIDE`. */
    const val STATION_COMMERCE_OFFER_STRIDE = 4

    /** `[level, nextLevel, nextPriceCents, affordable]` ([StationCommerceOffer.from]); `null` for no such station, a depot or a signal. */
    @JvmStatic external fun stationCommerceOffer(world: Long, stationId: Long): LongArray?

    /** Builds a convenience store there. Returns `[statusCode, priceCents]`. */
    @JvmStatic external fun buildStationCommerce(world: Long, stationId: Long): LongArray?

    /** Builds its shops up a level. Returns `[statusCode, priceCents]`. */
    @JvmStatic external fun upgradeStationCommerce(world: Long, stationId: Long): LongArray?

    /** Demolishes its shops; nothing comes back. Returns status code. */
    @JvmStatic external fun demolishStationCommerce(world: Long, stationId: Long): Int

    // Decision 2515: a station's room to wait, by the station's own number too.

    /** How many longs [stationExpansionOffer] gives: `RG_STATION_EXPANSION_OFFER_STRIDE`. */
    const val STATION_EXPANSION_OFFER_STRIDE = 12

    /** What `rg_world_station_expansion_offer` writes ([StationExpansionOffer.from]); `null` for no such station, a depot or a signal. */
    @JvmStatic external fun stationExpansionOffer(world: Long, stationId: Long): LongArray?

    /** Expands it a step, in the world as it is. Returns `[statusCode, newLevel, priceCents]`. */
    @JvmStatic external fun expandStation(world: Long, stationId: Long): LongArray?

    // Decision 2451: driving a train by hand, by the train's own number. [ManualDriveBridge] reads the JSON.

    /** Whether the train is on the track and runs to a timetable (`rg_can_manual_drive`). */
    @JvmStatic external fun canManualDrive(world: Long, trainId: Long): Boolean

    /**
     * The run to the train's next stop, taken over now ([ManualDriveTakeOver]); `null` while it stands at a
     * stop, is under 300 m from its next one, or is no train of this world.
     */
    @JvmStatic external fun manualDriveTakeOverJson(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ByteArray?

    /**
     * Metres from the take-over to where the track kept clear for the run last taken over ends; NaN when it is
     * clear to the stop, or that run was not this train's to stop [stop] of trip [cycle].
     */
    @JvmStatic external fun manualDriveClearEnd(world: Long, trainId: Long, stop: Int, cycle: Long): Double

    /**
     * Settles a run driven by hand, [DrivenRun.toJson]'s bytes, and tells what came of it
     * ([ManualDriveSettleAnswer]). A refusal is final: never asked again.
     */
    @JvmStatic external fun settleDrivenRunJson(world: Long, runJson: ByteArray): ByteArray?

    /** The figures of the driving display ([DriverHudFacts]); `null` for no such train. */
    @JvmStatic external fun driverHudJson(world: Long, trainId: Long, language: String): ByteArray?

    // Decision 2475: the economy panel. Amounts are whole cents. [EconomyBridge] reads the JSON and words the terms.

    /** Longs a step of [setDistanceFares] takes: `RG_FARE_BAND_STRIDE`. */
    const val FARE_BAND_STRIDE = 3

    /** The end of the last step, which has none: `RG_FARE_BAND_OPEN_END`. */
    const val FARE_BAND_OPEN_END = -1L

    /** The company's books ([EconomyDetail]). */
    @JvmStatic external fun economyDetailJson(world: Long): ByteArray?

    /** A term loan of [principal] for each term the bank offers it for ([TermLoanOffers]). */
    @JvmStatic external fun termLoanQuotesJson(world: Long, principal: Long): ByteArray?

    // Each command gives a `STATUS_*`; the world changes only on [STATUS_OK].

    @JvmStatic external fun setFlatFare(world: Long, fare: Long): Int

    /** `[from metres, to metres, fare]` a step. */
    @JvmStatic external fun setDistanceFares(world: Long, bands: LongArray): Int

    /** Sells none when not [onSale], whatever the price. */
    @JvmStatic external fun setDayPass(world: Long, onSale: Boolean, price: Long): Int

    @JvmStatic external fun borrowLoan(world: Long, amount: Long, shownOwed: Long, shownInterest: Long): Int

    @JvmStatic external fun repayLoan(world: Long, amount: Long, shownOwed: Long): Int

    @JvmStatic external fun takeTermLoan(world: Long, principal: Long, years: Long, shownId: Long, shownRate: Long, shownInterest: Long, shownDueDay: Long): Int

    /** [STATUS_INVALID_TARGET] when it is no longer owed. */
    @JvmStatic external fun repayTermLoan(world: Long, id: Long, shownElapsedDays: Long, shownInterest: Long): Int

    // Decision 2484: real-time signal waits, deadlocks and held departures ([DeadlockBridge] reads the JSON).

    /** Signal waits, deadlocks and held departures ([SignalAlertsSnapshot]); `null` for no world. */
    @JvmStatic external fun signalAlertsJson(world: Long): ByteArray?

    // Decision 2520: the world's rules, the government's contracts and freight ([ContractsFreightBridge] reads and words them).

    /** The rules, contracts and freight ([ContractsFreightState]); `null` for no world. */
    @JvmStatic external fun contractsFreightJson(world: Long): ByteArray?

    // Each command gives a `STATUS_*`; the world changes only on [STATUS_OK].

    /** [STATUS_LOCKED] in a scenario. */
    @JvmStatic external fun setRuleModifiers(world: Long, noCosts: Boolean, noVehicleRetirement: Boolean, revenuePermille: Long, constructionPermille: Long, maintenancePermille: Long, refundWindowSeconds: Long, refundPermille: Long): Int

    @JvmStatic external fun acceptGovernmentContract(world: Long, contractId: Long): Int

    /** Turns down a contract on offer, or gives up one in hand. */
    @JvmStatic external fun declineGovernmentContract(world: Long, contractId: Long): Int

    @JvmStatic external fun setStationFreightExpress(world: Long, stationId: Long, enabled: Boolean): Int

    /** [STATUS_TRAIN_ON_LINE] while a train is assigned to it. */
    @JvmStatic external fun setLineFreight(world: Long, lineId: Long, isFreight: Boolean): Int

    // Decision 2527: the deeper economy's switch and a station's freight yard ([ContractsFreightBridge]).

    /** [STATUS_LOCKED] in a scenario, [STATUS_NEEDS_MANAGEMENT] to turn it on outside management mode. */
    @JvmStatic external fun setEconomyDepth(world: Long, enabled: Boolean): Int

    /** [STATUS_ALREADY_OWNED] where there is one, or [STATUS_INSUFFICIENT_FUNDS]. */
    @JvmStatic external fun buildFreightFacility(world: Long, stationId: Long): Int

    /** What waits there is lost. */
    @JvmStatic external fun removeFreightFacility(world: Long, stationId: Long): Int

    // Decision 2534: what a yard sends.

    /** [FREIGHT_GOODS] or [FREIGHT_MATERIALS]; [STATUS_NOT_ENABLED] for building materials in a game without them. */
    @JvmStatic external fun setStationFreightProduct(world: Long, stationId: Long, product: Int): Int
}
