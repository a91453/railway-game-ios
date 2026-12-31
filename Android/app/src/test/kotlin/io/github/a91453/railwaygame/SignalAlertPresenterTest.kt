package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.maplibre.geojson.Point
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2504: pure JVM tests for [SignalAlertPresenter], [SignalAlertDebouncer],
 * [SignalAlertMarkersGate], [signalAlertFeatures], SFX transition routing,
 * verbatim iOS trilingual strings (`strings_signal_alerts.xml`), and Android UI wiring.
 */
class SignalAlertPresenterTest {
    private fun sample(name: String): SignalAlertsSnapshot {
        val bytes = requireNotNull(javaClass.getResourceAsStream("/deadlock/$name.json")) { name }.use { it.readBytes() }
        return requireNotNull(SignalAlertsSnapshot.parse(bytes)) { "failed to parse $name.json" }
    }

    private fun testLine(index: Int, id: Long, name: String): LineSummary = LineSummary(
        index = index,
        id = id,
        name = name,
        code = "L$id",
        colorRgb = 0x0070BD,
        isRing = false,
        isFreight = false,
        isHighSpeed = false,
        hasRuns = true,
        isOpenNow = true,
        stopCount = 3,
        assignedTrains = 2,
        activeTrains = 2,
        lateTrains = 0,
        maxLatenessSeconds = 0L,
        headwayMinutes = 10L,
        currentRiders = 0L,
        waitingAlongLine = 0L,
        todayBoardings = 0L,
        todayRevenueCents = 0L,
        todayCostCents = 0L,
        yesterdayBoardings = 0L,
        yesterdayRevenueCents = 0L,
        yesterdayCostCents = 0L,
        recordedPunctualityPermille = -1L,
        runCount = 1,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun geoLocation(
        lat: Double,
        lon: Double,
        worldX: Long = 10_000L,
        worldY: Long = 4_000L,
        sceneXMm: Long = 100_000L,
        sceneZMm: Long = -20_000L,
    ): SignalLocation = SignalLocation(
        worldX = worldX,
        worldY = worldY,
        sceneXMm = sceneXMm,
        sceneZMm = sceneZMm,
        latitudeE7 = (lat * 10_000_000.0).toLong(),
        longitudeE7 = (lon * 10_000_000.0).toLong(),
    )

    private fun waitAlert(
        trainId: Long,
        trainName: String = "Train $trainId",
        lineId: Long? = 1L,
        holderTrainId: Long = trainId + 100L,
        holderTrainName: String = "Holder $holderTrainId",
        isDeadlocked: Boolean = false,
        isStuck: Boolean = isDeadlocked,
        isAtPassingPlace: Boolean = false,
        reason: RouteWaitReason = if (isDeadlocked) RouteWaitReason.DEADLOCK else RouteWaitReason.ROUTE,
        holderStandingStill: HolderStandingStillReason? = null,
        stationId: Long? = 2L,
        stationName: String? = "M",
        location: SignalLocation? = geoLocation(25.048, 121.514),
        contested: List<ContestedResource> = emptyList(),
    ): RouteWaitAlert = RouteWaitAlert(
        trainId = trainId,
        trainName = trainName,
        lineId = lineId,
        lineName = lineId?.let { "Line $it" },
        holderTrainId = holderTrainId,
        holderTrainName = holderTrainName,
        holderLineId = null,
        holderLineName = null,
        isDeadlocked = isDeadlocked,
        isStuck = isStuck,
        isAtPassingPlace = isAtPassingPlace,
        reason = reason,
        holderStandingStill = holderStandingStill,
        stationId = stationId,
        stationName = stationName,
        location = location,
        focusLocation = location,
        contested = contested,
    )

    private fun heldAlert(
        trainId: Long,
        trainName: String = "Held $trainId",
        lineId: Long? = 1L,
        reason: HeldDepartureReason = HeldDepartureReason.NO_ROUTE,
        targetStationId: Long = 3L,
        targetStationName: String = "Terminus",
        atStationId: Long? = 2L,
        atStationName: String? = "Origin",
        blockingOtherTrains: Boolean = false,
        isStranded: Boolean = reason == HeldDepartureReason.NO_ROUTE,
        location: SignalLocation? = geoLocation(25.049, 121.516),
    ): HeldDepartureAlert = HeldDepartureAlert(
        trainId = trainId,
        trainName = trainName,
        lineId = lineId,
        lineName = lineId?.let { "Line $it" },
        reason = reason,
        targetStationId = targetStationId,
        targetStationName = targetStationName,
        atStationId = atStationId,
        atStationName = atStationName,
        blockingOtherTrains = blockingOtherTrains,
        isStranded = isStranded,
        location = location,
    )

    private fun snapshot(
        clockSeconds: Long = 1_000L,
        waits: List<RouteWaitAlert> = emptyList(),
        held: List<HeldDepartureAlert> = emptyList(),
        clearedCount: Int = 0,
    ): SignalAlertsSnapshot {
        val sortedWaits = waits.sortedBy { it.trainId }
        val sortedHeld = held.sortedBy { it.trainId }
        val deadlocked = sortedWaits.count { it.isDeadlocked }
        return SignalAlertsSnapshot(
            clockSeconds = clockSeconds,
            trafficControlEnabled = true,
            clearedCount = clearedCount,
            waitingCount = sortedWaits.size - deadlocked,
            deadlockedCount = deadlocked,
            heldDepartureCount = sortedHeld.size,
            strandedTrainIds = sortedHeld.filter { it.isStranded }.map { it.trainId },
            routeWaits = sortedWaits,
            heldDepartures = sortedHeld,
        )
    }

    // region Empty & null safety

    @Test
    fun nullAndEmptySnapshotsProduceHiddenHudAndZeroMarkers() {
        assertEquals(SignalAlertPresentationState.EMPTY, SignalAlertPresenter.present(null))
        assertNull(SignalAlertPresenter.summarizeForLine(null, 1L))
        assertNull(SignalAlertPresenter.summarizeForStation(null, 1L))
        assertNull(SignalAlertPresenter.lineOverviewTone(null, 1L))

        val empty = sample("empty")
        val state = SignalAlertPresenter.present(empty)
        assertNull(state.hud)
        assertTrue(state.mapMarkers.isEmpty())
        assertFalse(state.hasCriticalDeadlock)
        assertNull(SignalAlertPresenter.summarizeForLine(empty, 1L))
        assertNull(SignalAlertPresenter.summarizeForStation(empty, 1L))

        // Zero native handle degrades cleanly to empty presentation through debouncer.
        val debouncer = SignalAlertDebouncer()
        assertEquals(SignalAlertPresentationState.EMPTY, debouncer.update(DeadlockBridge.signalAlerts(0L)))
    }

    // endregion

    // region Priority ordering, deadlocks, waits & held departures

    @Test
    fun goldenDeadlockFixturePrioritizesDeadlocksResolvesFocusTargetsAndOmitsUnanchored2DMarkers() {
        val snap = sample("deadlock")
        val stations = listOf(
            StationPlace("C", 0.0, 0.0, false, sceneX = 0f, sceneZ = 0f, index = 0, id = 1L),
            StationPlace("A", 0.0, 0.0, false, sceneX = 272f, sceneZ = -32f, index = 1, id = 2L),
            StationPlace("B", 0.0, 0.0, false, sceneX = 464f, sceneZ = -32f, index = 2, id = 3L),
        )
        val lines = listOf(testLine(0, 1L, "Shuttle"), testLine(1, 2L, "Through"))

        val presented = SignalAlertPresenter.present(snap, stations, lines)
        val hud = requireNotNull(presented.hud)
        assertEquals(SignalAlertTone.CRITICAL, hud.tone)
        assertEquals(SignalAlertCategory.DEADLOCK, hud.primaryCategory)
        assertEquals(2, hud.deadlockedCount)
        assertEquals(0, hud.waitingCount)
        assertEquals(0, hud.heldDepartureCount)
        assertEquals(listOf(1L, 2L), hud.items.map { it.trainId })
        assertEquals(SignalAlertTextSpec.DeadlockedWith("Express 2"), hud.primaryItem.text)
        assertEquals(SignalAlertBadgeKind.DEADLOCK, hud.primaryItem.badge)

        // Focus target resolves exact line index, station index, and 3D scene coords.
        val focus = hud.primaryItem.focusTarget
        assertEquals(1L, focus.trainId)
        assertEquals(0, focus.lineIndex)
        assertEquals(2, focus.stationIndex)
        assertEquals("B", focus.stationName)
        assertEquals(464.0, requireNotNull(focus.sceneXMetres), 1e-6)
        assertEquals(-32.0, requireNotNull(focus.sceneZMetres), 1e-6)
        // Blank map (no geo anchor): never emits bogus (0.0, 0.0) 2D markers.
        assertNull(focus.latitude)
        assertNull(focus.longitude)
        assertTrue("blank map emits no 2D lat/lon markers", presented.mapMarkers.isEmpty())

        // Line and station panel summaries reflect scoped deadlocks.
        val line1Summary = requireNotNull(SignalAlertPresenter.summarizeForLine(snap, 1L, stations, lines))
        assertEquals(SignalAlertTone.CRITICAL, line1Summary.tone)
        assertEquals(listOf(1L), line1Summary.items.map { it.trainId })
        assertEquals(SignalAlertTone.CRITICAL, SignalAlertPresenter.lineOverviewTone(snap, 1L))

        val stationASummary = requireNotNull(SignalAlertPresenter.summarizeForStation(snap, 2L, stations, lines))
        assertEquals(SignalAlertTone.CRITICAL, stationASummary.tone)
        assertEquals(listOf(1L, 2L), stationASummary.items.map { it.trainId })
        assertNull(SignalAlertPresenter.summarizeForStation(snap, 1L, stations, lines))
    }

    @Test
    fun priorityOrderRanksDeadlockBeforeLongRouteWaitBeforeHeldDepartureAndHidesNonBlockingDepotFull() {
        val snap = snapshot(
            clockSeconds = 500L,
            waits = listOf(
                waitAlert(trainId = 30L, isDeadlocked = false, isStuck = false, reason = RouteWaitReason.FOLLOWING),
                waitAlert(trainId = 20L, isDeadlocked = true, reason = RouteWaitReason.DEADLOCK),
                waitAlert(
                    trainId = 10L,
                    isDeadlocked = false,
                    isStuck = true,
                    reason = RouteWaitReason.ROUTE,
                    holderStandingStill = HolderStandingStillReason.STOPPED_BY_PLAYER,
                ),
            ),
            held = listOf(
                heldAlert(trainId = 5L, reason = HeldDepartureReason.NO_ROUTE),
                heldAlert(trainId = 6L, reason = HeldDepartureReason.DEPOT_FULL, blockingOtherTrains = false),
                heldAlert(trainId = 7L, reason = HeldDepartureReason.DEPOT_FULL, blockingOtherTrains = true),
            ),
        )

        val state = SignalAlertPresenter.present(snap)
        val hud = requireNotNull(state.hud)
        assertEquals(SignalAlertTone.CRITICAL, hud.tone)
        assertEquals(SignalAlertCategory.DEADLOCK, hud.primaryCategory)
        assertEquals(1, hud.deadlockedCount)
        assertEquals(2, hud.waitingCount)
        assertEquals(2, hud.heldDepartureCount)
        // Strict order: Deadlock (20) -> Stuck wait (10) -> Normal wait (30) -> Held (5, 7); non-blocking depotFull (6) excluded!
        assertEquals(listOf(20L, 10L, 30L, 5L, 7L), hud.items.map { it.trainId })
        assertEquals(listOf(20L, 10L, 5L, 7L, 30L), state.mapMarkers.map { it.trainId })

        // Decision 1270: golden held-depot-full fixture stays off HUD & map, appears in line/station card.
        val depotSnap = sample("held-depot-full")
        val depotState = SignalAlertPresenter.present(depotSnap)
        assertNull("non-blocking depotFull stays off HUD", depotState.hud)
        assertTrue("non-blocking depotFull stays off 2D map", depotState.mapMarkers.isEmpty())
        val lineSummary = requireNotNull(SignalAlertPresenter.summarizeForLine(depotSnap, 2L))
        assertEquals(SignalAlertTone.WARNING, lineSummary.tone)
        assertEquals(1, lineSummary.heldDepartureCount)
        assertEquals(SignalAlertTextSpec.HeldDepotFull("Depot"), lineSummary.items.single().text)
    }

    @Test
    fun allRouteWaitHeldDepartureAndHolderStandingStillReasonsMapToVerbatimSpecs() {
        val holderNoRoute = heldAlert(trainId = 200L, reason = HeldDepartureReason.NO_ROUTE, targetStationName = "Keelung")
        val holderDepotFull = heldAlert(trainId = 201L, reason = HeldDepartureReason.DEPOT_FULL, targetStationName = "Shulin Yard")
        val waits = listOf(
            waitAlert(1L, isDeadlocked = true, holderTrainName = "Exp 1"),
            waitAlert(2L, reason = RouteWaitReason.MEET, stationName = "Ruifang", holderTrainName = "Local 2"),
            waitAlert(3L, reason = RouteWaitReason.MEET, stationName = null, holderTrainName = "Local 3"),
            waitAlert(4L, reason = RouteWaitReason.STAND_ASIDE, stationName = "Qidu", isAtPassingPlace = false, holderTrainName = "Taroko 4"),
            waitAlert(5L, reason = RouteWaitReason.STAND_ASIDE, stationName = "Qidu", isAtPassingPlace = true, holderTrainName = "Puyuma 5"),
            waitAlert(6L, reason = RouteWaitReason.FOLLOWING, holderTrainName = "Local 6"),
            waitAlert(7L, reason = RouteWaitReason.ROUTE, holderTrainName = "Express 7"),
            waitAlert(
                8L,
                reason = RouteWaitReason.PLATFORM_QUEUE,
                stationName = "Taipei",
                holderTrainName = "Commuter 8",
                contested = listOf(ContestedResource.Station(stationId = 9L, stationName = "Banqiao", location = null)),
            ),
            waitAlert(9L, reason = RouteWaitReason.YIELD_TURN, holderTrainName = "Local 9"),
            waitAlert(10L, reason = RouteWaitReason.UNKNOWN, holderTrainName = "Freight 10"),
            waitAlert(11L, reason = RouteWaitReason.ROUTE, holderTrainName = "Stopped 11", isStuck = true, holderStandingStill = HolderStandingStillReason.STOPPED_BY_PLAYER),
            waitAlert(12L, reason = RouteWaitReason.ROUTE, holderTrainName = "Idle 12", isStuck = true, holderStandingStill = HolderStandingStillReason.ON_NO_LINE),
            waitAlert(13L, reason = RouteWaitReason.ROUTE, holderTrainName = "Night 13", isStuck = true, holderStandingStill = HolderStandingStillReason.OUT_OF_HOURS),
            waitAlert(14L, reason = RouteWaitReason.ROUTE, holderTrainId = 200L, holderTrainName = "Blocked 14", isStuck = true, holderStandingStill = HolderStandingStillReason.NO_ROUTE),
            waitAlert(15L, reason = RouteWaitReason.ROUTE, holderTrainId = 201L, holderTrainName = "DepotWait 15", isStuck = true, holderStandingStill = HolderStandingStillReason.DEPOT_FULL),
            waitAlert(16L, reason = RouteWaitReason.ROUTE, holderTrainName = "Mystery 16", isStuck = true, holderStandingStill = HolderStandingStillReason.UNKNOWN),
        )
        val snap = snapshot(waits = waits, held = listOf(holderNoRoute, holderDepotFull, heldAlert(202L, trainName = "Weird 202", reason = HeldDepartureReason.UNKNOWN)))

        assertEquals(SignalAlertTextSpec.DeadlockedWith("Exp 1"), SignalAlertPresenter.textForRouteWait(waits[0], snap))
        assertEquals(SignalAlertTextSpec.MeetAtStation("Ruifang", "Local 2"), SignalAlertPresenter.textForRouteWait(waits[1], snap))
        assertEquals(SignalAlertTextSpec.ClearRoute("Local 3"), SignalAlertPresenter.textForRouteWait(waits[2], snap))
        assertEquals(SignalAlertTextSpec.StandAsideFor("Qidu", "Taroko 4"), SignalAlertPresenter.textForRouteWait(waits[3], snap))
        assertEquals(SignalAlertTextSpec.StandAsideUntilClear("Qidu", "Puyuma 5"), SignalAlertPresenter.textForRouteWait(waits[4], snap))
        assertEquals(SignalAlertTextSpec.Following("Local 6"), SignalAlertPresenter.textForRouteWait(waits[5], snap))
        assertEquals(SignalAlertTextSpec.ClearRoute("Express 7"), SignalAlertPresenter.textForRouteWait(waits[6], snap))
        assertEquals(SignalAlertTextSpec.PlatformQueue("Commuter 8", "Banqiao"), SignalAlertPresenter.textForRouteWait(waits[7], snap))
        assertEquals(SignalAlertTextSpec.YieldTurn("Local 9"), SignalAlertPresenter.textForRouteWait(waits[8], snap))
        assertEquals(SignalAlertTextSpec.ClearRoute("Freight 10"), SignalAlertPresenter.textForRouteWait(waits[9], snap))
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("Stopped 11"), "Stopped 11", HolderStandingStillSpec.StoppedByPlayer),
            SignalAlertPresenter.textForRouteWait(waits[10], snap),
        )
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("Idle 12"), "Idle 12", HolderStandingStillSpec.OnNoLine),
            SignalAlertPresenter.textForRouteWait(waits[11], snap),
        )
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("Night 13"), "Night 13", HolderStandingStillSpec.OutOfHours),
            SignalAlertPresenter.textForRouteWait(waits[12], snap),
        )
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("Blocked 14"), "Blocked 14", HolderStandingStillSpec.NoRoute("Keelung")),
            SignalAlertPresenter.textForRouteWait(waits[13], snap),
        )
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("DepotWait 15"), "DepotWait 15", HolderStandingStillSpec.DepotFull("Shulin Yard")),
            SignalAlertPresenter.textForRouteWait(waits[14], snap),
        )
        assertEquals(
            SignalAlertTextSpec.WithHolderStill(SignalAlertTextSpec.ClearRoute("Mystery 16"), "Mystery 16", HolderStandingStillSpec.Unknown),
            SignalAlertPresenter.textForRouteWait(waits[15], snap),
        )

        // Held departure unknown degrades to `<train>: stuck`.
        val heldUnknown = SignalAlertPresenter.present(snapshot(held = listOf(heldAlert(202L, trainName = "Weird 202", reason = HeldDepartureReason.UNKNOWN))))
        assertEquals(SignalAlertTextSpec.HeldUnknown("Weird 202"), requireNotNull(heldUnknown.hud).primaryItem.text)
    }

    // endregion

    // region Debouncer anti-flicker & world-swap reset

    @Test
    fun debouncerSuppressesTransientNormalWaitsEscalatesLongWaitsAndHoldsClearHysteresis() {
        val debouncer = SignalAlertDebouncer(longWaitThresholdSeconds = 60L, clearHysteresisSamples = 2)
        val normalWait = waitAlert(trainId = 2L, isDeadlocked = false, isStuck = false)

        // t = 100s: transient route wait appears on 2D map, suppressed from top HUD.
        val s1 = debouncer.update(snapshot(clockSeconds = 100L, waits = listOf(normalWait)))
        assertNull("short route wait must not flash HUD", s1.hud)
        assertEquals(1, s1.mapMarkers.size)

        // t = 159s: still below 60s threshold.
        val s2 = debouncer.update(snapshot(clockSeconds = 159L, waits = listOf(normalWait)))
        assertNull(s2.hud)

        // t = 160s: 60s continuous wait -> escalates to amber HUD capsule!
        val s3 = debouncer.update(snapshot(clockSeconds = 160L, waits = listOf(normalWait)))
        val hud3 = requireNotNull(s3.hud)
        assertEquals(SignalAlertTone.WARNING, hud3.tone)
        assertEquals(SignalAlertCategory.LONG_ROUTE_WAIT, hud3.primaryCategory)

        // Single clean sample: HUD held by hysteresis (no flicker), map markers cleared immediately.
        val clean1 = debouncer.update(snapshot(clockSeconds = 165L))
        assertNotNull("clear hysteresis holds banner for 1 transient tick", clean1.hud)
        assertTrue("map markers clear immediately when train clears", clean1.mapMarkers.isEmpty())

        // Second consecutive clean sample: HUD hides cleanly.
        val clean2 = debouncer.update(snapshot(clockSeconds = 170L))
        assertNull(clean2.hud)

        // Deadlock appears -> immediate onset (0s delay), then reset() clears instantaneously on world swap.
        val dl = debouncer.update(snapshot(clockSeconds = 171L, waits = listOf(waitAlert(1L, isDeadlocked = true))))
        assertEquals(SignalAlertTone.CRITICAL, requireNotNull(dl.hud).tone)
        debouncer.reset()
        val afterSwap = debouncer.update(snapshot(clockSeconds = 10L))
        assertNull("world swap must never carry stale banner", afterSwap.hud)
    }

    @Test
    fun debouncerEscalatesStuckWaitAndHeldDepartureImmediatelyWithoutDelay() {
        val debouncer = SignalAlertDebouncer()
        val stoppedHolder = sample("signal-wait-stopped-holder")
        val stuckState = debouncer.update(stoppedHolder)
        assertEquals(SignalAlertTone.WARNING, requireNotNull(stuckState.hud).tone)
        assertEquals(SignalAlertCategory.LONG_ROUTE_WAIT, requireNotNull(stuckState.hud).primaryCategory)
        assertEquals(1, stuckState.mapMarkers.size)

        debouncer.reset()
        val noRoute = sample("held-no-route")
        val heldState = debouncer.update(noRoute)
        assertEquals(SignalAlertTone.WARNING, requireNotNull(heldState.hud).tone)
        assertEquals(SignalAlertCategory.HELD_DEPARTURE, requireNotNull(heldState.hud).primaryCategory)
        assertEquals(1, heldState.mapMarkers.size)
        assertEquals(SignalAlertTextSpec.HeldNoRoute("M"), requireNotNull(heldState.hud).primaryItem.text)
    }

    // endregion

    // region Coordinate math, Y-axis south alignment, overlap spreading & GeoJSON gate

    @Test
    fun goldenSignalWaitVerifiesSouthPositiveYAxisAndGeoJsonLngLatOrder() {
        val waitSnap = sample("signal-wait")
        val presented = SignalAlertPresenter.present(waitSnap)
        val marker = presented.mapMarkers.single()
        assertEquals(25.0485450, marker.latitude, 1e-6)
        assertEquals(121.5138047, marker.longitude, 1e-6)
        assertEquals(208.0, requireNotNull(marker.focusTarget.sceneXMetres), 1e-6)
        assertEquals(-32.0, requireNotNull(marker.focusTarget.sceneZMetres), 1e-6)

        // Verify GameCore +Y / +sceneZ = South = decreasing latitude against golden node2 vs train2.
        val wait = waitSnap.routeWaits.single()
        val nodeLoc = requireNotNull(wait.contested.first().location)
        val trainLoc = requireNotNull(wait.location)
        assertTrue("train worldY > node worldY (further south)", trainLoc.worldY > nodeLoc.worldY)
        assertTrue("train sceneZ > node sceneZ (further south)", trainLoc.sceneZMetres > nodeLoc.sceneZMetres)
        assertTrue("southward motion decreases latitude", requireNotNull(trainLoc.latitude) < requireNotNull(nodeLoc.latitude))

        // Verify offsetLatLonByMetres obeys exact same Y-axis sign (+south => -lat, +east => +lon).
        val (southLat, southLon) = SignalAlertPresenter.offsetLatLonByMetres(25.0485450, 121.5138047, eastMetres = 0.0, southMetres = 100.0)
        assertTrue("positive southMetres decreases latitude", southLat < 25.0485450)
        assertEquals(121.5138047, southLon, 1e-9)

        val (eastLat, eastLon) = SignalAlertPresenter.offsetLatLonByMetres(25.0485450, 121.5138047, eastMetres = 100.0, southMetres = 0.0)
        assertEquals(25.0485450, eastLat, 1e-9)
        assertTrue("positive eastMetres increases longitude", eastLon > 121.5138047)

        // Verify MapLibre GeoJSON feature uses Point.fromLngLat(longitude, latitude).
        val fc = signalAlertFeatures(presented.mapMarkers)
        val features = requireNotNull(fc.features())
        assertEquals(1, features.size)
        val pt = features.single().geometry() as Point
        assertEquals(marker.longitude, pt.longitude(), 1e-6)
        assertEquals(marker.latitude, pt.latitude(), 1e-6)
        assertEquals(1, features.single().getNumberProperty("severity").toInt())
    }

    @Test
    fun overlappingDeadlocksSpreadDeterministicallyAcrossEquatorialAndHighLatitudeRegions() {
        // Two deadlocks at identical Taipei coordinates + one at Rovaniemi (66.5 deg N) + antimeridian wrap.
        val taipeiLoc = geoLocation(25.0478, 121.5171)
        val snap = snapshot(
            waits = listOf(
                waitAlert(1L, isDeadlocked = true, location = taipeiLoc),
                waitAlert(2L, isDeadlocked = true, location = taipeiLoc),
                waitAlert(3L, isDeadlocked = true, location = taipeiLoc),
            ),
        )
        val markers = SignalAlertPresenter.present(snap).mapMarkers
        assertEquals(3, markers.size)
        for (i in markers.indices) {
            for (j in (i + 1) until markers.size) {
                val dist = SignalAlertPresenter.approxDistanceMetres(
                    markers[i].latitude,
                    markers[i].longitude,
                    markers[j].latitude,
                    markers[j].longitude,
                )
                assertTrue("overlapping markers $i and $j spread >= 25m (was $dist m)", dist >= 25.0)
            }
        }

        // High-latitude Rovaniemi (66.5 N) and antimeridian (+179.9999 E) boundary safety.
        val (_, wrappedLon) = SignalAlertPresenter.offsetLatLonByMetres(66.498, 179.99995, eastMetres = 200.0, southMetres = 0.0)
        assertTrue("antimeridian wrap stays in [-180, 180], got $wrappedLon", wrappedLon in -180.0..180.0 && wrappedLon < 0.0)
        val (clampedNorth, _) = SignalAlertPresenter.offsetLatLonByMetres(85.0, 25.7, eastMetres = 0.0, southMetres = -10_000.0)
        assertEquals(85.0, clampedNorth, 1e-9)

        // Cap at MAX_MAP_MARKERS (12), deadlocks first.
        val many = snapshot(
            waits = (1L..20L).map { id ->
                waitAlert(
                    trainId = id,
                    isDeadlocked = id > 15L,
                    location = geoLocation(25.0 + id * 0.01, 121.5 + id * 0.01),
                )
            },
        )
        val capped = SignalAlertPresenter.present(many).mapMarkers
        assertEquals(SignalAlertPresenter.MAX_MAP_MARKERS, capped.size)
        assertTrue("all 5 deadlocks kept first", capped.take(5).all { it.category == SignalAlertCategory.DEADLOCK })
    }

    @Test
    fun geoFrameFallbackConvertsUnanchoredSceneCoordsWithSouthPositiveZ() {
        val region = WorldRegionInfo(
            regionId = "taiwan",
            isJapan = false,
            isOpenForGameplay = true,
            boundsWidth = 6_400_000L,
            boundsHeight = 6_400_000L,
            anchorLatitudeE7 = 250_478_000L,
            anchorLongitudeE7 = 1_215_171_000L,
            portalCount = 0,
            neighbourCount = 0,
        )
        val stations = listOf(
            StationPlace("Taipei", 121.5171, 25.0478, false, sceneX = 0f, sceneZ = 0f, index = 0, id = 1L),
        )
        val geoFrame = requireNotNull(SceneGeoFrame.of(region, stations))
        val unanchoredSouth = SignalLocation(
            worldX = 0L,
            worldY = 6_400L,
            sceneXMm = 100_000L,
            sceneZMm = 200_000L, // +200 m South
            latitudeE7 = null,
            longitudeE7 = null,
        )
        val snap = snapshot(waits = listOf(waitAlert(1L, isDeadlocked = true, stationId = null, stationName = null, location = unanchoredSouth)))
        val marker = SignalAlertPresenter.present(snap, stations, emptyList(), geoFrame).mapMarkers.single()
        assertTrue("+sceneZ south maps to latitude < origin", marker.latitude < 25.0478)
        assertTrue("+sceneX east maps to longitude > origin", marker.longitude > 121.5171)
    }

    @Test
    fun signalAlertMarkersGateSkipsEmptyNoOpsClearsOnceAndResetsOnStyleReload() {
        val gate = SignalAlertMarkersGate()
        val styleSource1 = Any()
        val styleSource2 = Any()
        val marker = SignalAlertPresenter.present(sample("signal-wait")).mapMarkers

        assertFalse("empty on fresh source is zero-overhead no-op", gate.isDue(styleSource1, emptyList()))
        assertFalse("repeated empty stays no-op", gate.isDue(styleSource1, emptyList()))
        assertTrue("first non-empty draws", gate.isDue(styleSource1, marker))
        assertFalse("identical emission skipped", gate.isDue(styleSource1, marker))
        assertTrue("non-empty -> empty clears once", gate.isDue(styleSource1, emptyList()))
        assertFalse("second empty after clear skipped", gate.isDue(styleSource1, emptyList()))
        assertTrue("new style source with markers draws", gate.isDue(styleSource2, marker))
        assertFalse("new style source with empty markers is no-op", gate.isDue(Any(), emptyList()))

        // Invalid coordinates filtered defensively by signalAlertFeatures.
        val invalid = marker.single().copy(latitude = Double.NaN)
        assertEquals(0, requireNotNull(signalAlertFeatures(listOf(invalid)).features()).size)
    }

    // endregion

    // region Responsive placement & SFX edge triggers

    @Test
    fun responsivePlacementAvoidsSidePanelsAndInsolvencyBanner() {
        val tabletBare = SignalAlertPresenter.resolveCapsulePlacement(
            layoutMode = HudLayoutMode.TABLET_FOLDABLE_DOCK,
            narrowTopLayout = NarrowTopHudLayout.SINGLE_ROW,
            maxWidthDp = 1280f,
            fontScale = 1f,
            insolvencyBannerVisible = false,
            hasOpenSidePanel = false,
            sidePanelWidthDp = 380f,
        )
        val tabletWithPanel = SignalAlertPresenter.resolveCapsulePlacement(
            layoutMode = HudLayoutMode.TABLET_FOLDABLE_DOCK,
            narrowTopLayout = NarrowTopHudLayout.SINGLE_ROW,
            maxWidthDp = 1280f,
            fontScale = 1f,
            insolvencyBannerVisible = false,
            hasOpenSidePanel = true,
            sidePanelWidthDp = 380f,
        )
        val tabletWithInsolvency = SignalAlertPresenter.resolveCapsulePlacement(
            layoutMode = HudLayoutMode.TABLET_FOLDABLE_DOCK,
            narrowTopLayout = NarrowTopHudLayout.SINGLE_ROW,
            maxWidthDp = 1280f,
            fontScale = 1f,
            insolvencyBannerVisible = true,
            hasOpenSidePanel = false,
            sidePanelWidthDp = 380f,
        )
        assertEquals(68f, tabletBare.topPaddingDp, 0.01f)
        assertTrue("open side panel increases trailing clearance", tabletWithPanel.endPaddingDp > tabletBare.endPaddingDp)
        assertTrue("insolvency banner pushes capsule down without overlap", tabletWithInsolvency.topPaddingDp > tabletBare.topPaddingDp + 100f)

        val phoneLandscape = SignalAlertPresenter.resolveCapsulePlacement(
            layoutMode = HudLayoutMode.PHONE_LANDSCAPE_RAIL,
            narrowTopLayout = NarrowTopHudLayout.SINGLE_ROW,
            maxWidthDp = 840f,
            fontScale = 1f,
            insolvencyBannerVisible = false,
            hasOpenSidePanel = false,
            sidePanelWidthDp = 296f,
        )
        assertTrue("landscape rail reserves trailing rail clearance", phoneLandscape.endPaddingDp >= 68f)
    }

    @Test
    fun sfxCueRouterFiresOnlyOnNewOrIncreasedCriticalDeadlocks() {
        val warningHud = requireNotNull(SignalAlertPresenter.present(sample("held-no-route")).hud)
        val dl1Hud = requireNotNull(SignalAlertPresenter.present(snapshot(waits = listOf(waitAlert(1L, isDeadlocked = true)))).hud)
        val dl2Hud = requireNotNull(SignalAlertPresenter.present(sample("deadlock")).hud)

        assertNull("normal warning does not beep", SfxCueRouter.cueForSignalAlertTransition(null, warningHud))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForSignalAlertTransition(null, dl1Hud))
        assertNull("steady deadlock does not repeat", SfxCueRouter.cueForSignalAlertTransition(dl1Hud, dl1Hud))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForSignalAlertTransition(dl1Hud, dl2Hud))
        assertNull("decreasing deadlocks does not beep", SfxCueRouter.cueForSignalAlertTransition(dl2Hud, dl1Hud))
        assertNull("clearing deadlock does not beep", SfxCueRouter.cueForSignalAlertTransition(dl1Hud, null))
    }

    // endregion

    // region Verbatim iOS trilingual strings lock, wiring & hygiene

    private data class ParsedResources(
        val strings: Map<String, String>,
        val plurals: Map<String, Map<String, String>>,
    )

    private fun parseResources(file: File): ParsedResources {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val strings = LinkedHashMap<String, String>()
        val sNodes = doc.getElementsByTagName("string")
        for (i in 0 until sNodes.length) {
            val el = sNodes.item(i) as Element
            strings[el.getAttribute("name")] = el.textContent
        }
        val plurals = LinkedHashMap<String, Map<String, String>>()
        val pNodes = doc.getElementsByTagName("plurals")
        for (i in 0 until pNodes.length) {
            val el = pNodes.item(i) as Element
            val items = el.getElementsByTagName("item")
            plurals[el.getAttribute("name")] = (0 until items.length).associate { idx ->
                val item = items.item(idx) as Element
                item.getAttribute("quantity") to item.textContent
            }
        }
        return ParsedResources(strings, plurals)
    }

    @Test
    fun stringsSignalAlertsMatchIosVerbatimInAllThreeLanguagesAndAreAllUsed() {
        val mainDir = StringsAndWiringTestSources.mainDir()
        val folders = listOf("values", "values-zh-rTW", "values-ja")
        val tables = folders.associateWith { folder -> parseResources(File(mainDir, "res/$folder/strings_signal_alerts.xml")) }
        val en = tables.getValue("values")
        val zh = tables.getValue("values-zh-rTW")
        val ja = tables.getValue("values-ja")

        assertEquals(28, en.strings.size)
        assertEquals(2, en.plurals.size)
        for (folder in folders.drop(1)) {
            val table = tables.getValue(folder)
            assertEquals("$folder strings keys", en.strings.keys, table.strings.keys)
            assertEquals("$folder plurals keys", en.plurals.keys, table.plurals.keys)
        }

        // Verify verbatim alignment with iOS Swift & Japanese translation shards (0 invented prose).
        val serviceText = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/ServiceText.swift").readText()
        val trafficOverlay = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TrafficOverlay.swift").readText()
        val trafficDetail = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/TrafficOverlayOperationalDetail.swift").readText()
        val mapAlerts = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapAlerts.swift").readText()
        val mapBubbles = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/MapAlertBubbles.swift").readText()
        val mapClutter = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapClutter.swift").readText()
        val guardrail = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/HighSpeedGuardrail.swift").readText()
        val manualDriveUi = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/ManualDriveChallengeUIState.swift").readText()
        val jaDK = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_D_K.swift").readText()
        val jaLO = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_L_O.swift").readText()
        val jaPS = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_P_S.swift").readText()
        val jaTZ = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_T_Z.swift").readText()
        val jaOther = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_Other.swift").readText()

        // Short badges & counts
        assertTrue(trafficOverlay.contains("\"Deadlock\", \"死結\""))
        assertTrue(jaDK.contains("Deadlock\tデッドロック"))
        assertTrue(trafficOverlay.contains("\"Meet\", \"等交會\""))
        assertTrue(jaLO.contains("Meet\t行き違い"))
        assertTrue(trafficOverlay.contains("\"Stand aside\", \"待避\""))
        assertTrue(jaPS.contains("Stand aside\t待避"))
        assertTrue(trafficOverlay.contains("\"Following\", \"跟車\""))
        assertTrue(jaDK.contains("Following\t追従中"))
        assertTrue(trafficOverlay.contains("\"Route\", \"等進路\""))
        assertTrue(jaPS.contains("Route\t進路待ち"))
        assertTrue(manualDriveUi.contains("\"Waiting to leave\", \"等候發車\""))
        assertTrue(jaTZ.contains("Waiting to leave\t発車待ち"))
        assertTrue(trafficOverlay.contains("\"\\(deadlocked) deadlocked\", \"\\(deadlocked) 列死結\""))
        assertTrue(jaOther.contains("{0} deadlocked\tデッドロック {0} 本"))
        assertTrue(trafficDetail.contains("\\(trains) \\(trains == 1 ? \"train\" : \"trains\") waiting"))
        assertTrue(trafficDetail.contains("\\(trains) 列等候"))
        assertTrue(trafficDetail.contains("\\(trains)本待ち"))
        assertTrue(mapAlerts.contains("\"\\(subject ?? \"Train\"): stuck\", \"\\(subject ?? \"列車\")：卡住了\""))
        assertTrue(jaOther.contains("{0}: stuck\t{0}：立ち往生"))
        assertTrue(mapClutter.contains("\"1 alert\", \"1 則提醒\"") && mapClutter.contains("\"\\(count) alerts\", \"\\(count) 則提醒\""))
        assertTrue(jaOther.contains("{0} alerts\t通知 {0}件"))

        // ServiceText route waits, held departures & holder standing still
        assertTrue(serviceText.contains("\"Deadlocked with \\(name)\", \"與 \\(name) 互相卡住（死結）\""))
        assertTrue(jaDK.contains("Deadlocked with {0}\t{0}と互いに動けません"))
        assertTrue(serviceText.contains("\"Waiting at \\(station) to meet \\(name)\", \"在 \\(station) 等候 \\(name) 交會\""))
        assertTrue(jaTZ.contains("Waiting at {0} to meet {1}\t{0}で{1}と行き違い待ち"))
        assertTrue(serviceText.contains("\"Standing aside at \\(station) for \\(name)\", \"在 \\(station) 待避 \\(name)\""))
        assertTrue(jaPS.contains("Standing aside at {0} for {1}\t{0}で{1}の通過待ち"))
        assertTrue(serviceText.contains("\"Standing aside at \\(station) until \\(name) clears the route\", \"在 \\(station) 待避，等待 \\(name) 讓出進路\""))
        assertTrue(jaPS.contains("Standing aside at {0} until {1} clears the route\t{0}で通過待ち（{1}が進路を空けるまで）"))
        assertTrue(serviceText.contains("\"Following \\(name)\", \"跟在 \\(name) 後面\""))
        assertTrue(jaDK.contains("Following {0}\t{0}に続行"))
        assertTrue(serviceText.contains("\"Waiting for \\(name) to clear the route\", \"等待 \\(name) 讓出進路\""))
        assertTrue(jaTZ.contains("Waiting for {0} to clear the route\t{0}が進路を空けるのを待機"))
        assertTrue(serviceText.contains("\"Queued behind \\(name) for a platform at \\(station)\", \"排在 \\(name) 後面等 \\(station) 的月台\""))
        assertTrue(jaPS.contains("Queued behind {0} for a platform at {1}\t{1}のホーム待ちで{0}の後ろに待機"))
        assertTrue(serviceText.contains("\"Letting \\(name) go first\", \"讓 \\(name) 先走\""))
        assertTrue(jaLO.contains("Letting {0} go first\t{0}を先に行かせています"))
        assertTrue(serviceText.contains("\"No way on to \\(name): check the track to it\", \"沒有路可以開到 \\(name)：檢查往那裡的軌道\""))
        assertTrue(jaLO.contains("No way on to {0}: check the track to it\t{0}へ進めません：そこまでの線路を確認してください"))
        assertTrue(serviceText.contains("\"No free siding at \\(name): waiting here\", \"\\(name) 沒有空的停車股道，在這裡等\""))
        assertTrue(jaLO.contains("No free siding at {0}: waiting here\t{0}に空き留置線なし：ここで待機"))
        assertTrue(serviceText.contains("\"stopped by you\", \"被你停下了\"") && jaPS.contains("stopped by you\t手動で停止中"))
        assertTrue(serviceText.contains("\"on no line\", \"沒有派給任何路線\"") && jaLO.contains("on no line\t路線未割当"))
        assertTrue(serviceText.contains("\"parked until its line opens\", \"停著等路線開始營運\"") && jaPS.contains("parked until its line opens\t路線開業まで留置"))
        assertTrue(serviceText.contains("\"no way on to \\(station)\", \"沒有路可以開到 \\(station)\"") && jaLO.contains("no way on to {0}\t{0}へ進めない"))
        assertTrue(serviceText.contains("\"\\(depot) has no free siding\", \"\\(depot) 沒有空的停車股道\"") && jaOther.contains("{0} has no free siding\t{0}に空き留置線なし"))
        assertTrue(jaOther.contains("{0} ({1}: {2})\t{0}（{1}：{2}）"))

        // Navigation & accessibility strings
        assertTrue(guardrail.contains("\"Go to Train\", \"前往列車\"") && jaDK.contains("Go to Train\t列車を見る"))
        assertTrue(mapBubbles.contains("\"Goes to it.\", \"前往處理。\"") && jaDK.contains("Goes to it.\tそこへ移動します。"))
        assertTrue(mapBubbles.contains("\"Lists what needs you.\", \"列出需要處理的事。\"") && jaLO.contains("Lists what needs you.\t対応が必要なことを一覧にします。"))
        assertTrue(mapBubbles.contains("\"Hides the list.\", \"收起清單。\"") && jaDK.contains("Hides the list.\t一覧を隠します。"))

        // Exact format placeholder parity across all 3 locales.
        val argPattern = Regex("""%\d+\$[sd]""")
        for (folder in folders.drop(1)) {
            val table = tables.getValue(folder)
            for ((key, enVal) in en.strings) {
                assertNotEquals("$folder/$key blank", "", table.strings.getValue(key).trim())
                assertEquals(
                    "$folder/$key format args",
                    argPattern.findAll(enVal).map { it.value }.sorted().toList(),
                    argPattern.findAll(table.strings.getValue(key)).map { it.value }.sorted().toList(),
                )
            }
            for ((key, enItems) in en.plurals) {
                assertEquals(
                    "$folder/$key plural args",
                    argPattern.findAll(enItems.getValue("other")).map { it.value }.sorted().toList(),
                    argPattern.findAll(table.plurals.getValue(key).getValue("other")).map { it.value }.sorted().toList(),
                )
            }
        }

        // Every XML resource key is actively referenced by production Kotlin (0 unused resources).
        val uiSources = StringsAndWiringTestSources.source("ui/components/SignalAlertOverlay.kt") +
            StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        for (key in en.strings.keys) {
            assertTrue("R.string.$key is unused", "R.string.$key" in uiSources)
        }
        for (key in en.plurals.keys) {
            assertTrue("R.plurals.$key is unused", "R.plurals.$key" in uiSources)
        }
    }

    @Test
    fun pureKotlinHygieneZeroBangBangAndEndToEndWiringContractsHold() {
        val presenterSrc = StringsAndWiringTestSources.source("SignalAlertPresenter.kt")
        assertFalse("SignalAlertPresenter must not import android.*", "import android." in presenterSrc)
        assertFalse("SignalAlertPresenter must not import androidx.*", "import androidx." in presenterSrc)

        for (file in listOf("SignalAlertPresenter.kt", "ui/components/SignalAlertOverlay.kt")) {
            val text = StringsAndWiringTestSources.source(file)
            assertFalse("$file must not contain !!", "!!" in text)
        }

        val sessionSrc = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("GameSession reads DeadlockCore", "deadlockCore.signalAlerts(world)" in sessionSrc)
        assertTrue("GameSession exposes signalAlertState", "internal val signalAlertState: StateFlow<SignalAlertPresentationState>" in sessionSrc)
        assertTrue("GameSession exposes signalAlertMarkers2D", "internal val signalAlertMarkers2D: StateFlow<List<SignalAlertMapMarker>>" in sessionSrc)
        assertTrue("GameSession resets debouncer on world swap", "signalAlertDebouncer.reset()" in sessionSrc)

        val screenSrc = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("GameScreen mounts SignalAlertHudSlot", "SignalAlertHudSlot(" in screenSrc)
        assertTrue("GameScreen passes 2D alert markers to TrainMap", "signalAlertMarkersFlow = session.signalAlertMarkers2D" in screenSrc)
        assertTrue("GameScreen wires 2D alert tap", "onSignalAlertTap = focusSignalAlert" in screenSrc)
        assertTrue("GameScreen wires deadlock SFX", "SfxCueRouter.cueForSignalAlertTransition(" in screenSrc)

        val mapSrc = StringsAndWiringTestSources.source("TrainMap.kt")
        assertTrue("TrainMap registers signal-alerts layer", "\"signal-alerts-ring\"" in mapSrc)
        assertTrue("TrainMap gates empty signal alert lists", "signalAlertMarkersGate.isDue(source, markers)" in mapSrc)

        val opsSrc = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue("LineDetail renders SignalAlertSummaryCard", "SignalAlertPresenter.summarizeForLine(" in opsSrc)
        assertTrue("StationDetail renders SignalAlertSummaryCard", "SignalAlertPresenter.summarizeForStation(" in opsSrc)
    }

    // endregion
}
