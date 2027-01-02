package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/*
 * Decision 2504: pure Kotlin presentation, priority ordering, anti-flicker
 * debouncing, 2D map marker projection (with coincident-point spreading and
 * south-positive Y-axis alignment), and line/station panel summaries for
 * real-time signal waits, deadlocks and held departures read from
 * [DeadlockBridge] (decision 2484).
 *
 * Zero `android.*` / `androidx.*` imports and zero non-null assertion operators
 * so every rule is deterministic and exhaustively verified on the JVM.
 */

/**
 * Operational alert priority tier (lower [rank] wins in HUD and lists):
 * 0. [DEADLOCK]: mutual blocking ring under traffic control (red, immediate).
 * 1. [LONG_ROUTE_WAIT]: train waiting on a standing-still holder (immediate)
 *    or waiting continuously for a route past [SignalAlertPresenter.LONG_WAIT_THRESHOLD_SECONDS] (amber).
 * 2. [HELD_DEPARTURE]: train held by missing route or blocking depot-full (amber).
 */
internal enum class SignalAlertCategory(val rank: Int) {
    DEADLOCK(0),
    LONG_ROUTE_WAIT(1),
    HELD_DEPARTURE(2),
}

/** Visual severity for HUD capsule, map markers and panel cards. */
internal enum class SignalAlertTone {
    /** Red high-contrast critical alert (active deadlock). */
    CRITICAL,
    /** Amber warning alert (prolonged/stuck route wait or held departure). */
    WARNING,
}

/** Short reason badge aligned 1:1 with iOS `TrafficOverlay.WaitReason` and `ServiceText`. */
internal enum class SignalAlertBadgeKind {
    DEADLOCK,
    MEET,
    STAND_ASIDE,
    FOLLOWING,
    ROUTE,
    WAITING_TO_LEAVE,
}

/** Structured standing-still cause of a holder train (1:1 with iOS `ServiceText.StandingStill`). */
internal sealed interface HolderStandingStillSpec {
    data object StoppedByPlayer : HolderStandingStillSpec
    data object OnNoLine : HolderStandingStillSpec
    data object OutOfHours : HolderStandingStillSpec
    data class NoRoute(val stationName: String?) : HolderStandingStillSpec
    data class DepotFull(val depotName: String?) : HolderStandingStillSpec
    data object Unknown : HolderStandingStillSpec
}

/**
 * Pure structured description mapped 1:1 to verbatim iOS trilingual resources
 * in `strings_signal_alerts.xml` without embedding player prose in Kotlin.
 */
internal sealed interface SignalAlertTextSpec {
    data class DeadlockedWith(val holderTrainName: String) : SignalAlertTextSpec
    data class MeetAtStation(val stationName: String, val holderTrainName: String) : SignalAlertTextSpec
    data class StandAsideFor(val stationName: String, val holderTrainName: String) : SignalAlertTextSpec
    data class StandAsideUntilClear(val stationName: String, val holderTrainName: String) : SignalAlertTextSpec
    data class Following(val holderTrainName: String) : SignalAlertTextSpec
    data class ClearRoute(val holderTrainName: String) : SignalAlertTextSpec
    data class PlatformQueue(val holderTrainName: String, val stationName: String) : SignalAlertTextSpec
    data class YieldTurn(val holderTrainName: String) : SignalAlertTextSpec
    data class WithHolderStill(
        val base: SignalAlertTextSpec,
        val holderTrainName: String,
        val still: HolderStandingStillSpec,
    ) : SignalAlertTextSpec

    data class HeldNoRoute(val targetStationName: String) : SignalAlertTextSpec
    data class HeldDepotFull(val depotName: String) : SignalAlertTextSpec
    data class HeldUnknown(val trainName: String) : SignalAlertTextSpec
}

/**
 * Resolved camera & panel focus target for tapping a HUD alert, expanded list
 * row, 2D map marker, or line/station summary row.
 */
internal data class SignalAlertFocusTarget(
    val trainId: Long,
    val trainName: String,
    val lineId: Long?,
    val lineIndex: Int?,
    val stationId: Long?,
    val stationIndex: Int?,
    val stationName: String?,
    /** WGS-84 latitude in `[-85.0, 85.0]` for 2D MapLibre framing (`null` if unanchored). */
    val latitude: Double?,
    /** WGS-84 longitude in `[-180.0, 180.0]` for 2D MapLibre framing (`null` if unanchored). */
    val longitude: Double?,
    /** 3D scene X in metres (+East), `null` if unavailable. */
    val sceneXMetres: Double?,
    /** 3D scene Z in metres (+South), `null` if unavailable. */
    val sceneZMetres: Double?,
)

/** One prioritized signal-alert entry shown in the HUD capsule list or a panel card. */
internal data class SignalAlertItem(
    val id: String,
    val trainId: Long,
    val trainName: String,
    val category: SignalAlertCategory,
    val tone: SignalAlertTone,
    val badge: SignalAlertBadgeKind,
    val isStuck: Boolean,
    val text: SignalAlertTextSpec,
    val focusTarget: SignalAlertFocusTarget,
)

/** Top HUD capsule state; `null` when nothing warrants interrupting the map. */
internal data class SignalAlertHudState(
    val tone: SignalAlertTone,
    val primaryCategory: SignalAlertCategory,
    val deadlockedCount: Int,
    val waitingCount: Int,
    val heldDepartureCount: Int,
    val clearedCount: Int,
    val primaryItem: SignalAlertItem,
    val items: List<SignalAlertItem>,
) {
    val totalCount: Int get() = items.size
}

/** One geo-projected alert marker rendered on 2D `TrainMap`. */
internal data class SignalAlertMapMarker(
    val id: String,
    val trainId: Long,
    val category: SignalAlertCategory,
    val tone: SignalAlertTone,
    val badge: SignalAlertBadgeKind,
    /** Marker latitude in degrees (Web Mercator clamped to `[-85.0, 85.0]`). */
    val latitude: Double,
    /** Marker longitude in degrees (wrapped into `[-180.0, 180.0]`). */
    val longitude: Double,
    /** ASCII symbol drawn over the ring: `"!"` for deadlocks and stuck/held alerts, `""` for normal route waits. */
    val symbolText: String,
    val focusTarget: SignalAlertFocusTarget,
)

/** Combined HUD + 2D map output produced per throttled telemetry tick. */
internal data class SignalAlertPresentationState(
    val hud: SignalAlertHudState? = null,
    val mapMarkers: List<SignalAlertMapMarker> = emptyList(),
) {
    val hasCriticalDeadlock: Boolean get() = hud?.tone == SignalAlertTone.CRITICAL

    companion object {
        val EMPTY = SignalAlertPresentationState()
    }
}

/** Scoped summary card state embedded in a line or station detail panel. */
internal data class SignalAlertPanelSummary(
    val tone: SignalAlertTone,
    val deadlockedCount: Int,
    val waitingCount: Int,
    val heldDepartureCount: Int,
    val items: List<SignalAlertItem>,
) {
    val isEmpty: Boolean get() = items.isEmpty()
}

/**
 * Pure placement geometry (in dp floats) for the top signal-alert capsule so it
 * avoids the active top bar, any visible [InsolvencyBanner], and trailing side
 * panels or tool rails on tablets and foldables.
 */
internal data class SignalAlertCapsulePlacement(
    val topPaddingDp: Float,
    val startPaddingDp: Float,
    val endPaddingDp: Float,
    val maxWidthDp: Float,
)

/**
 * Pure Kotlin presentation engine translating [SignalAlertsSnapshot] into:
 * 1. Prioritized HUD capsule state (Deadlock > Long/stuck route wait > Held departure).
 * 2. Geo-projected 2D map markers with south-positive Y-axis alignment and coincident-point spreading.
 * 3. Line-scoped and station-scoped summary entries.
 */
internal object SignalAlertPresenter {
    /**
     * Continuous game-time wait duration before an ordinary (non-deadlocked,
     * non-stuck) route wait escalates into the top HUD capsule. Prevents
     * transient 5–30 second block clearances from flickering the HUD.
     */
    const val LONG_WAIT_THRESHOLD_SECONDS: Long = 60L

    /** Consecutive clean snapshots required before hiding a visible HUD alert. */
    const val CLEAR_HYSTERESIS_SAMPLES: Int = 2

    /** Matches iOS `MapProblems.waitMarkLimit` (decision 210). */
    const val MAX_MAP_MARKERS: Int = 12

    /** Maximum items kept in the HUD dropdown list so the list stays compact. */
    const val MAX_HUD_ITEMS: Int = 16

    /** Maximum rows shown inside a line/station detail summary card. */
    const val MAX_PANEL_ITEMS: Int = 6

    private const val MAX_MERCATOR_LATITUDE = 85.0
    private const val EARTH_RADIUS_METRES = 6_378_137.0
    private const val OVERLAP_DISTANCE_METRES = 15.0
    private const val SPREAD_RADIUS_METRES = 22.0
    private const val MIN_COS_LATITUDE = 0.087

    /**
     * Stateless projection of [snapshot] into HUD state and 2D map markers.
     *
     * When [waitDurationsSeconds] is `null` (direct stateless query), all route
     * waits qualify for the HUD in strict priority order (Deadlock > Route wait >
     * map-visible Held departure). When provided by [SignalAlertDebouncer],
     * ordinary non-stuck route waits enter the HUD only once their continuous
     * wait duration reaches [LONG_WAIT_THRESHOLD_SECONDS], while deadlocks,
     * stuck waits (`isStuck == true`) and map-visible held departures qualify
     * immediately.
     */
    fun present(
        snapshot: SignalAlertsSnapshot?,
        stations: List<StationPlace> = emptyList(),
        lines: List<LineSummary> = emptyList(),
        geoFrame: SceneGeoFrame? = null,
        waitDurationsSeconds: Map<Long, Long>? = null,
    ): SignalAlertPresentationState {
        if (snapshot == null || !snapshot.hasAnyAlert) return SignalAlertPresentationState.EMPTY

        val stationIndex = StationLookup.of(stations)
        val lineIndexById = lines.associate { it.id to it.index }

        val allMapCandidates = ArrayList<Pair<SignalAlertItem, Pair<Double, Double>?>>()
        val hudItems = ArrayList<SignalAlertItem>()

        // 1. Deadlocks and route waits (prioritized: deadlocked -> stuck -> trainId).
        for (wait in snapshot.prioritizedRouteWaits) {
            val item = buildRouteWaitItem(wait, snapshot, stationIndex, lineIndexById, geoFrame)
            val coords = item.focusTarget.let { target ->
                if (target.latitude != null && target.longitude != null) target.latitude to target.longitude else null
            }
            allMapCandidates.add(item to coords)

            val qualifiesForHud = when {
                wait.isDeadlocked -> true
                wait.isStuck -> true
                waitDurationsSeconds == null -> true
                else -> (waitDurationsSeconds[wait.trainId] ?: 0L) >= LONG_WAIT_THRESHOLD_SECONDS
            }
            if (qualifiesForHud) {
                hudItems.add(item)
            }
        }

        // 2. Map-visible held departures (decision 1270: non-blocking depot-full
        // stays off the map & top HUD, appearing only on its line/station card).
        val seenRouteWaitTrains = snapshot.routeWaits.mapTo(HashSet()) { it.trainId }
        for (held in snapshot.mapVisibleHeldDepartures) {
            if (held.trainId in seenRouteWaitTrains) continue
            val item = buildHeldDepartureItem(held, stationIndex, lineIndexById, geoFrame)
            val coords = item.focusTarget.let { target ->
                if (target.latitude != null && target.longitude != null) target.latitude to target.longitude else null
            }
            allMapCandidates.add(item to coords)
            hudItems.add(item)
        }

        // Deterministic HUD ordering: Deadlock (0) > Long/stuck route wait (1) > Held departure (2),
        // then stuck before normal within route waits, then ascending trainId.
        val sortedHudItems = hudItems
            .sortedWith(ITEM_COMPARATOR)
            .take(MAX_HUD_ITEMS)

        val hudState = sortedHudItems.firstOrNull()?.let { primary ->
            val deadlocked = sortedHudItems.count { it.category == SignalAlertCategory.DEADLOCK }
            val waiting = sortedHudItems.count { it.category == SignalAlertCategory.LONG_ROUTE_WAIT }
            val heldCount = sortedHudItems.count { it.category == SignalAlertCategory.HELD_DEPARTURE }
            SignalAlertHudState(
                tone = if (deadlocked > 0) SignalAlertTone.CRITICAL else SignalAlertTone.WARNING,
                primaryCategory = primary.category,
                deadlockedCount = deadlocked,
                waitingCount = waiting,
                heldDepartureCount = heldCount,
                clearedCount = snapshot.clearedCount,
                primaryItem = primary,
                items = sortedHudItems,
            )
        }

        // 2D map markers: include all geo-anchored route waits and map-visible held departures,
        // capped at MAX_MAP_MARKERS (iOS MapProblems.waitMarkLimit = 12), deadlocks first.
        val rawMarkers = allMapCandidates
            .mapNotNull { (item, coords) ->
                val (lat, lon) = coords ?: return@mapNotNull null
                SignalAlertMapMarker(
                    id = item.id,
                    trainId = item.trainId,
                    category = item.category,
                    tone = item.tone,
                    badge = item.badge,
                    latitude = lat,
                    longitude = lon,
                    symbolText = if (item.category == SignalAlertCategory.DEADLOCK || item.isStuck || item.category == SignalAlertCategory.HELD_DEPARTURE) {
                        "!"
                    } else {
                        ""
                    },
                    focusTarget = item.focusTarget,
                )
            }
            .sortedWith(
                compareByDescending<SignalAlertMapMarker> { it.category == SignalAlertCategory.DEADLOCK }
                    .thenByDescending { it.symbolText.isNotEmpty() }
                    .thenBy { it.category.rank }
                    .thenBy { it.trainId },
            )
            .take(MAX_MAP_MARKERS)

        val spreadMarkers = spreadOverlappingMarkers(rawMarkers)
        return SignalAlertPresentationState(hud = hudState, mapMarkers = spreadMarkers)
    }

    /** Line-scoped summary (includes non-blocking depot-full holds per decision 1270). */
    fun summarizeForLine(
        snapshot: SignalAlertsSnapshot?,
        lineId: Long,
        stations: List<StationPlace> = emptyList(),
        lines: List<LineSummary> = emptyList(),
        geoFrame: SceneGeoFrame? = null,
    ): SignalAlertPanelSummary? {
        if (snapshot == null) return null
        val scope = snapshot.alertsForLine(lineId)
        if (scope.isEmpty) return null
        return buildPanelSummary(scope, snapshot, stations, lines, geoFrame)
    }

    /** Station-scoped summary (includes trains stopped at, contesting, or bound for [stationId]). */
    fun summarizeForStation(
        snapshot: SignalAlertsSnapshot?,
        stationId: Long,
        stations: List<StationPlace> = emptyList(),
        lines: List<LineSummary> = emptyList(),
        geoFrame: SceneGeoFrame? = null,
    ): SignalAlertPanelSummary? {
        if (snapshot == null || stationId < 1L) return null
        val scope = snapshot.alertsForStation(stationId)
        if (scope.isEmpty) return null
        return buildPanelSummary(scope, snapshot, stations, lines, geoFrame)
    }

    /** Quick severity badge for a line row on the Lines overview list; `null` when healthy. */
    fun lineOverviewTone(snapshot: SignalAlertsSnapshot?, lineId: Long): SignalAlertTone? {
        if (snapshot == null) return null
        val scope = snapshot.alertsForLine(lineId)
        if (scope.isEmpty) return null
        return if (scope.hasCriticalDeadlock) SignalAlertTone.CRITICAL else SignalAlertTone.WARNING
    }

    /**
     * Computes non-overlapping top HUD capsule placement across portrait phones,
     * landscape rails, tablets, foldables, large font scales, open side panels,
     * and simultaneous insolvency banners. Decision 2564: on the 3D map ([belowMapCredit])
     * it is under the map's credit, which has to stay in sight. Pure math (dp floats, zero Compose dependency).
     */
    fun resolveCapsulePlacement(
        layoutMode: HudLayoutMode,
        narrowTopLayout: NarrowTopHudLayout,
        maxWidthDp: Float,
        fontScale: Float,
        insolvencyBannerVisible: Boolean,
        hasOpenSidePanel: Boolean,
        sidePanelWidthDp: Float,
        belowMapCredit: Boolean = false,
        startColumnDp: Float = MAP_TOP_START_COLUMN_DP,
    ): SignalAlertCapsulePlacement {
        val largeFont = isLargeFontScale(fontScale)
        val baseTop = when (layoutMode) {
            HudLayoutMode.TABLET_FOLDABLE_DOCK -> if (maxWidthDp >= 900f) 68f else 112f
            HudLayoutMode.PHONE_LANDSCAPE_RAIL -> 62f
            HudLayoutMode.NARROW_BOTTOM_SHEET -> when (narrowTopLayout) {
                NarrowTopHudLayout.SINGLE_ROW -> 66f
                NarrowTopHudLayout.TWO_ROW -> 118f
                NarrowTopHudLayout.STACKED -> if (largeFont) 136f else 118f
            }
        }
        // Leave vertical clearance when the insolvency banner already occupies TopCenter.
        val insolvencyClearance = if (insolvencyBannerVisible) {
            if (largeFont) 172f else 140f
        } else {
            0f
        }
        val endPadding = when (layoutMode) {
            HudLayoutMode.TABLET_FOLDABLE_DOCK ->
                if (hasOpenSidePanel) (sidePanelWidthDp + 24f).coerceAtMost((maxWidthDp * 0.55f).coerceAtLeast(16f)) else 16f
            HudLayoutMode.PHONE_LANDSCAPE_RAIL ->
                // Decision 2575: a narrow phone's panel with large text takes up to 64 % with the rail.
                if (hasOpenSidePanel) (sidePanelWidthDp + 76f).coerceAtMost((maxWidthDp * 0.65f).coerceAtLeast(68f)) else 68f
            HudLayoutMode.NARROW_BOTTOM_SHEET -> 16f
        }
        val startPadding = if (belowMapCredit) startColumnDp else 16f
        val availableWidth = (maxWidthDp - startPadding - endPadding).coerceAtLeast(if (layoutMode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) 100f else 160f)
        val maxWidth = minOf(if (largeFont) 420f else 380f, availableWidth)
        return SignalAlertCapsulePlacement(
            topPaddingDp = baseTop + (if (belowMapCredit) MAP_CREDIT_ROW_DP else 0f) + insolvencyClearance,
            startPaddingDp = startPadding,
            endPaddingDp = endPadding,
            maxWidthDp = maxWidth,
        )
    }

    /**
     * Converts a local metric offset `(eastMetres, southMetres)` into a WGS-84
     * `(latitude, longitude)` offset from `(latitude, longitude)`.
     *
     * GameCore +X is East (+longitude) and +Y/+sceneZ is South (-latitude).
     * Clamps latitude to Web Mercator `[-85.0, 85.0]` and wraps longitude into `[-180.0, 180.0]`.
     */
    fun offsetLatLonByMetres(
        latitude: Double,
        longitude: Double,
        eastMetres: Double,
        southMetres: Double,
    ): Pair<Double, Double> {
        val clampedLat = latitude.coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE)
        val latRad = clampedLat * PI / 180.0
        val cosLat = cos(latRad).coerceAtLeast(MIN_COS_LATITUDE)
        val dLat = (-southMetres / EARTH_RADIUS_METRES) * (180.0 / PI)
        val dLon = (eastMetres / (EARTH_RADIUS_METRES * cosLat)) * (180.0 / PI)
        val nextLat = (clampedLat + dLat).coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE)
        val nextLon = wrapLongitude(longitude + dLon)
        return nextLat to nextLon
    }

    /** Wraps any finite longitude into `[-180.0, 180.0]`. */
    fun wrapLongitude(longitude: Double): Double {
        if (!longitude.isFinite()) return 0.0
        var lon = ((longitude + 180.0) % 360.0 + 360.0) % 360.0 - 180.0
        if (lon == -180.0 && longitude > 0.0) lon = 180.0
        return lon
    }

    /** Approximate metric distance between two WGS-84 points (equirectangular, accurate for cluster checks). */
    internal fun approxDistanceMetres(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val meanLatRad = ((lat1 + lat2) * 0.5).coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE) * PI / 180.0
        val cosLat = cos(meanLatRad).coerceAtLeast(MIN_COS_LATITUDE)
        var dLon = lon2 - lon1
        if (dLon > 180.0) dLon -= 360.0 else if (dLon < -180.0) dLon += 360.0
        val dx = (dLon * PI / 180.0) * EARTH_RADIUS_METRES * cosLat
        val dy = ((lat2 - lat1) * PI / 180.0) * EARTH_RADIUS_METRES
        return hypot(dx, dy)
    }

    /**
     * Deterministically spreads markers that land within [OVERLAP_DISTANCE_METRES]
     * of each other in a small metric ring so overlapping deadlocks at the same
     * station or single-track point stay individually visible and tappable.
     */
    internal fun spreadOverlappingMarkers(markers: List<SignalAlertMapMarker>): List<SignalAlertMapMarker> {
        if (markers.size <= 1) return markers
        val parent = IntArray(markers.size) { it }
        fun root(i: Int): Int {
            var cur = i
            while (parent[cur] != cur) cur = parent[cur]
            return cur
        }
        for (a in markers.indices) {
            for (b in (a + 1) until markers.size) {
                val dist = approxDistanceMetres(
                    markers[a].latitude,
                    markers[a].longitude,
                    markers[b].latitude,
                    markers[b].longitude,
                )
                if (dist < OVERLAP_DISTANCE_METRES) {
                    val ra = root(a)
                    val rb = root(b)
                    if (ra != rb) parent[maxOf(ra, rb)] = minOf(ra, rb)
                }
            }
        }
        val groups = LinkedHashMap<Int, MutableList<Int>>()
        for (i in markers.indices) {
            groups.getOrPut(root(i)) { mutableListOf() }.add(i)
        }
        val out = markers.toMutableList()
        for (indices in groups.values) {
            if (indices.size <= 1) continue
            val count = indices.size
            val anchor = markers[indices.first()]
            for ((slot, markerIdx) in indices.withIndex()) {
                val angle = (2.0 * PI * slot) / count.toDouble()
                val eastMetres = SPREAD_RADIUS_METRES * cos(angle)
                val southMetres = SPREAD_RADIUS_METRES * sin(angle)
                val (lat, lon) = offsetLatLonByMetres(anchor.latitude, anchor.longitude, eastMetres, southMetres)
                out[markerIdx] = markers[markerIdx].copy(latitude = lat, longitude = lon)
            }
        }
        return out
    }

    private fun buildPanelSummary(
        scope: SignalAlertsScopeSummary,
        snapshot: SignalAlertsSnapshot,
        stations: List<StationPlace>,
        lines: List<LineSummary>,
        geoFrame: SceneGeoFrame?,
    ): SignalAlertPanelSummary {
        val stationIndex = StationLookup.of(stations)
        val lineIndexById = lines.associate { it.id to it.index }
        val items = ArrayList<SignalAlertItem>(scope.routeWaits.size + scope.heldDepartures.size)
        val seenRouteWaitTrains = HashSet<Long>(scope.routeWaits.size)
        for (wait in scope.routeWaits) {
            seenRouteWaitTrains.add(wait.trainId)
            items.add(buildRouteWaitItem(wait, snapshot, stationIndex, lineIndexById, geoFrame))
        }
        for (held in scope.heldDepartures) {
            if (held.trainId in seenRouteWaitTrains) continue
            items.add(buildHeldDepartureItem(held, stationIndex, lineIndexById, geoFrame))
        }
        val sorted = items.sortedWith(ITEM_COMPARATOR).take(MAX_PANEL_ITEMS)
        val deadlocked = scope.deadlockedCount
        return SignalAlertPanelSummary(
            tone = if (deadlocked > 0) SignalAlertTone.CRITICAL else SignalAlertTone.WARNING,
            deadlockedCount = deadlocked,
            waitingCount = scope.waitingCount,
            heldDepartureCount = scope.heldDepartures.size,
            items = sorted,
        )
    }

    private fun buildRouteWaitItem(
        wait: RouteWaitAlert,
        snapshot: SignalAlertsSnapshot,
        stationIndex: StationLookup,
        lineIndexById: Map<Long, Int>,
        geoFrame: SceneGeoFrame?,
    ): SignalAlertItem {
        val category = if (wait.isDeadlocked) SignalAlertCategory.DEADLOCK else SignalAlertCategory.LONG_ROUTE_WAIT
        val tone = if (wait.isDeadlocked) SignalAlertTone.CRITICAL else SignalAlertTone.WARNING
        val badge = badgeForWait(wait)
        val text = textForRouteWait(wait, snapshot)
        val targetStationId = wait.stationId ?: wait.contested.firstNotNullOfOrNull { it.stationId }
        val targetStationName = wait.stationName ?: wait.contested.firstNotNullOfOrNull { it.stationName }
        val primaryLoc = wait.location ?: wait.focusLocation ?: wait.contested.firstNotNullOfOrNull { it.location }
        val resolvedStation = stationIndex.resolve(targetStationId, targetStationName, primaryLoc)
        val resolvedCoords = resolveCoordinates(primaryLoc, resolvedStation, geoFrame)
        val focus = SignalAlertFocusTarget(
            trainId = wait.trainId,
            trainName = wait.trainName,
            lineId = wait.lineId,
            lineIndex = wait.lineId?.let(lineIndexById::get),
            stationId = targetStationId,
            stationIndex = resolvedStation?.index,
            stationName = targetStationName ?: resolvedStation?.name,
            latitude = resolvedCoords.latitude,
            longitude = resolvedCoords.longitude,
            sceneXMetres = resolvedCoords.sceneXMetres,
            sceneZMetres = resolvedCoords.sceneZMetres,
        )
        return SignalAlertItem(
            id = "wait:${wait.trainId}",
            trainId = wait.trainId,
            trainName = wait.trainName,
            category = category,
            tone = tone,
            badge = badge,
            isStuck = wait.isStuck,
            text = text,
            focusTarget = focus,
        )
    }

    private fun buildHeldDepartureItem(
        held: HeldDepartureAlert,
        stationIndex: StationLookup,
        lineIndexById: Map<Long, Int>,
        geoFrame: SceneGeoFrame?,
    ): SignalAlertItem {
        val targetStationId = held.atStationId ?: held.targetStationId
        val targetStationName = held.atStationName ?: held.targetStationName
        val resolvedStation = stationIndex.resolve(targetStationId, targetStationName, held.location)
            ?: stationIndex.resolve(held.targetStationId, held.targetStationName, held.location)
        val resolvedCoords = resolveCoordinates(held.location, resolvedStation, geoFrame)
        val text = when (held.reason) {
            HeldDepartureReason.NO_ROUTE -> SignalAlertTextSpec.HeldNoRoute(held.targetStationName)
            HeldDepartureReason.DEPOT_FULL -> SignalAlertTextSpec.HeldDepotFull(held.targetStationName)
            HeldDepartureReason.UNKNOWN -> SignalAlertTextSpec.HeldUnknown(held.trainName)
        }
        val focus = SignalAlertFocusTarget(
            trainId = held.trainId,
            trainName = held.trainName,
            lineId = held.lineId,
            lineIndex = held.lineId?.let(lineIndexById::get),
            stationId = targetStationId,
            stationIndex = resolvedStation?.index,
            stationName = targetStationName.ifBlank { resolvedStation?.name },
            latitude = resolvedCoords.latitude,
            longitude = resolvedCoords.longitude,
            sceneXMetres = resolvedCoords.sceneXMetres,
            sceneZMetres = resolvedCoords.sceneZMetres,
        )
        return SignalAlertItem(
            id = "held:${held.trainId}",
            trainId = held.trainId,
            trainName = held.trainName,
            category = SignalAlertCategory.HELD_DEPARTURE,
            tone = SignalAlertTone.WARNING,
            badge = SignalAlertBadgeKind.WAITING_TO_LEAVE,
            isStuck = held.showsOnMap || held.isStranded,
            text = text,
            focusTarget = focus,
        )
    }

    internal fun badgeForWait(wait: RouteWaitAlert): SignalAlertBadgeKind = when {
        wait.isDeadlocked || wait.reason == RouteWaitReason.DEADLOCK -> SignalAlertBadgeKind.DEADLOCK
        wait.reason == RouteWaitReason.MEET -> SignalAlertBadgeKind.MEET
        wait.reason == RouteWaitReason.STAND_ASIDE -> SignalAlertBadgeKind.STAND_ASIDE
        wait.reason == RouteWaitReason.FOLLOWING -> SignalAlertBadgeKind.FOLLOWING
        else -> SignalAlertBadgeKind.ROUTE
    }

    internal fun textForRouteWait(wait: RouteWaitAlert, snapshot: SignalAlertsSnapshot): SignalAlertTextSpec {
        if (wait.isDeadlocked || wait.reason == RouteWaitReason.DEADLOCK) {
            return SignalAlertTextSpec.DeadlockedWith(wait.holderTrainName)
        }
        val stationName = wait.stationName?.takeIf { it.isNotBlank() }
        val platformStation = wait.contested.firstNotNullOfOrNull { it.stationName?.takeIf(String::isNotBlank) } ?: stationName
        val base: SignalAlertTextSpec = when (wait.reason) {
            RouteWaitReason.DEADLOCK -> SignalAlertTextSpec.DeadlockedWith(wait.holderTrainName)
            RouteWaitReason.MEET ->
                if (stationName != null) SignalAlertTextSpec.MeetAtStation(stationName, wait.holderTrainName)
                else SignalAlertTextSpec.ClearRoute(wait.holderTrainName)
            RouteWaitReason.STAND_ASIDE ->
                if (stationName != null) {
                    if (wait.contested.isEmpty() && !wait.isAtPassingPlace) {
                        SignalAlertTextSpec.StandAsideFor(stationName, wait.holderTrainName)
                    } else {
                        SignalAlertTextSpec.StandAsideUntilClear(stationName, wait.holderTrainName)
                    }
                } else {
                    SignalAlertTextSpec.ClearRoute(wait.holderTrainName)
                }
            RouteWaitReason.FOLLOWING -> SignalAlertTextSpec.Following(wait.holderTrainName)
            RouteWaitReason.PLATFORM_QUEUE ->
                if (platformStation != null) SignalAlertTextSpec.PlatformQueue(wait.holderTrainName, platformStation)
                else SignalAlertTextSpec.ClearRoute(wait.holderTrainName)
            RouteWaitReason.YIELD_TURN -> SignalAlertTextSpec.YieldTurn(wait.holderTrainName)
            RouteWaitReason.ROUTE,
            RouteWaitReason.UNKNOWN,
            -> SignalAlertTextSpec.ClearRoute(wait.holderTrainName)
        }
        val stillReason = wait.holderStandingStill ?: return base
        val holderHeld = snapshot.heldDepartureForTrain(wait.holderTrainId)
        val stillSpec: HolderStandingStillSpec = when (stillReason) {
            HolderStandingStillReason.STOPPED_BY_PLAYER -> HolderStandingStillSpec.StoppedByPlayer
            HolderStandingStillReason.ON_NO_LINE -> HolderStandingStillSpec.OnNoLine
            HolderStandingStillReason.OUT_OF_HOURS -> HolderStandingStillSpec.OutOfHours
            HolderStandingStillReason.NO_ROUTE ->
                HolderStandingStillSpec.NoRoute(holderHeld?.targetStationName?.takeIf(String::isNotBlank))
            HolderStandingStillReason.DEPOT_FULL ->
                HolderStandingStillSpec.DepotFull(holderHeld?.targetStationName?.takeIf(String::isNotBlank))
            HolderStandingStillReason.UNKNOWN -> HolderStandingStillSpec.Unknown
        }
        return SignalAlertTextSpec.WithHolderStill(base, wait.holderTrainName, stillSpec)
    }

    private data class ResolvedCoordinates(
        val latitude: Double?,
        val longitude: Double?,
        val sceneXMetres: Double?,
        val sceneZMetres: Double?,
    )

    private fun resolveCoordinates(
        location: SignalLocation?,
        station: StationPlace?,
        geoFrame: SceneGeoFrame?,
    ): ResolvedCoordinates {
        val sceneX = location?.sceneXMetres?.takeIf { it.isFinite() }
            ?: station?.sceneX?.toDouble()?.takeIf { it.isFinite() }
        val sceneZ = location?.sceneZMetres?.takeIf { it.isFinite() }
            ?: station?.sceneZ?.toDouble()?.takeIf { it.isFinite() }

        val locLat = location?.latitude
        val locLon = location?.longitude
        if (locLat != null && locLon != null && locLat.isFinite() && locLon.isFinite() &&
            locLat in -90.0..90.0 && locLon in -180.0..180.0
        ) {
            return ResolvedCoordinates(
                latitude = locLat.coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE),
                longitude = wrapLongitude(locLon),
                sceneXMetres = sceneX,
                sceneZMetres = sceneZ,
            )
        }

        if (geoFrame != null && sceneX != null && sceneZ != null) {
            val lat = geoFrame.latitude(sceneZ)
            val lon = geoFrame.longitude(sceneX)
            if (lat.isFinite() && lon.isFinite()) {
                return ResolvedCoordinates(
                    latitude = lat.coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE),
                    longitude = wrapLongitude(lon),
                    sceneXMetres = sceneX,
                    sceneZMetres = sceneZ,
                )
            }
        }

        if (station != null && station.latitude.isFinite() && station.longitude.isFinite() &&
            (station.latitude != 0.0 || station.longitude != 0.0) &&
            station.latitude in -90.0..90.0 && station.longitude in -180.0..180.0
        ) {
            return ResolvedCoordinates(
                latitude = station.latitude.coerceIn(-MAX_MERCATOR_LATITUDE, MAX_MERCATOR_LATITUDE),
                longitude = wrapLongitude(station.longitude),
                sceneXMetres = sceneX,
                sceneZMetres = sceneZ,
            )
        }

        return ResolvedCoordinates(
            latitude = null,
            longitude = null,
            sceneXMetres = sceneX,
            sceneZMetres = sceneZ,
        )
    }

    private class StationLookup(
        private val byId: Map<Long, StationPlace>,
        private val byName: Map<String, List<StationPlace>>,
    ) {
        fun resolve(stationId: Long?, stationName: String?, location: SignalLocation?): StationPlace? {
            if (stationId != null && stationId > 0L) {
                byId[stationId]?.let { return it }
            }
            val name = stationName?.takeIf { it.isNotBlank() } ?: return null
            val candidates = byName[name] ?: return null
            if (candidates.size == 1 || location == null) return candidates.first()
            val sx = location.sceneXMetres
            val sz = location.sceneZMetres
            return candidates.minByOrNull { hypot(it.sceneX.toDouble() - sx, it.sceneZ.toDouble() - sz) }
        }

        companion object {
            fun of(stations: List<StationPlace>): StationLookup {
                val idMap = HashMap<Long, StationPlace>(stations.size)
                val nameMap = HashMap<String, MutableList<StationPlace>>(stations.size)
                for (st in stations) {
                    if (st.id > 0L) idMap[st.id] = st
                    nameMap.getOrPut(st.name) { mutableListOf() }.add(st)
                }
                return StationLookup(idMap, nameMap)
            }
        }
    }

    private val ITEM_COMPARATOR: Comparator<SignalAlertItem> = compareBy<SignalAlertItem> { it.category.rank }
        .thenByDescending { it.isStuck }
        .thenBy { it.trainId }
}

/**
 * Stateful anti-flicker tracker owned by `GameSession`'s single GameCore thread
 * (or driven deterministically in JVM tests):
 * - Escalates deadlocks, stuck waits, and map-visible held departures immediately.
 * - Tracks continuous wait duration per train so ordinary route waits enter the
 *   HUD only after [longWaitThresholdSeconds] (default 60 game seconds).
 * - Holds the last visible HUD banner for [clearHysteresisSamples] consecutive
 *   clean snapshots (default 2) so brief 1-tick transitions never flicker.
 * - Resets instantaneously on world swap via [reset].
 */
internal class SignalAlertDebouncer(
    private val longWaitThresholdSeconds: Long = SignalAlertPresenter.LONG_WAIT_THRESHOLD_SECONDS,
    private val clearHysteresisSamples: Int = SignalAlertPresenter.CLEAR_HYSTERESIS_SAMPLES,
) {
    private val waitStartClockSeconds = HashMap<Long, Long>()
    private var lastVisibleHud: SignalAlertHudState? = null
    private var consecutiveCleanSamples: Int = 0

    fun update(
        snapshot: SignalAlertsSnapshot?,
        stations: List<StationPlace> = emptyList(),
        lines: List<LineSummary> = emptyList(),
        geoFrame: SceneGeoFrame? = null,
    ): SignalAlertPresentationState {
        if (snapshot == null) {
            waitStartClockSeconds.clear()
            lastVisibleHud = null
            consecutiveCleanSamples = 0
            return SignalAlertPresentationState.EMPTY
        }

        val now = snapshot.clockSeconds
        val activeWaitIds = HashSet<Long>(snapshot.routeWaits.size)
        val durations = HashMap<Long, Long>(snapshot.routeWaits.size)
        for (wait in snapshot.routeWaits) {
            activeWaitIds.add(wait.trainId)
            val startedAt = waitStartClockSeconds[wait.trainId]
            val effectiveStart = if (startedAt == null || now < startedAt) {
                waitStartClockSeconds[wait.trainId] = now
                now
            } else {
                startedAt
            }
            val elapsed = (now - effectiveStart).coerceAtLeast(0L)
            // Normalize against custom threshold so SignalAlertPresenter.present sees >= LONG_WAIT_THRESHOLD_SECONDS.
            durations[wait.trainId] = if (elapsed >= longWaitThresholdSeconds) {
                maxOf(elapsed, SignalAlertPresenter.LONG_WAIT_THRESHOLD_SECONDS)
            } else {
                0L
            }
        }
        waitStartClockSeconds.keys.retainAll(activeWaitIds)

        val candidate = SignalAlertPresenter.present(
            snapshot = snapshot,
            stations = stations,
            lines = lines,
            geoFrame = geoFrame,
            waitDurationsSeconds = durations,
        )

        val resolvedHud = if (candidate.hud != null) {
            lastVisibleHud = candidate.hud
            consecutiveCleanSamples = 0
            candidate.hud
        } else {
            val held = lastVisibleHud
            if (held != null && consecutiveCleanSamples + 1 < clearHysteresisSamples) {
                consecutiveCleanSamples += 1
                held
            } else {
                lastVisibleHud = null
                consecutiveCleanSamples = 0
                null
            }
        }
        return candidate.copy(hud = resolvedHud)
    }

    fun reset() {
        waitStartClockSeconds.clear()
        lastVisibleHud = null
        consecutiveCleanSamples = 0
    }
}
