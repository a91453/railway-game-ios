package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2484: cross-platform verification of `DeadlockBridge.kt` against the
 * golden JSON snapshots emitted by `Sources/GameCoreC/DeadlockBridge.swift`
 * (`DeadlockBridgeTests.swift` holds `resources/deadlock/` byte for byte),
 * plus defensive parsing, deterministic ordering, scope filtering, and JNI/header
 * parity checks.
 */
class DeadlockBridgeTest {
    private fun sample(name: String): ByteArray =
        requireNotNull(javaClass.getResourceAsStream("/deadlock/$name.json")) { name }.use { it.readBytes() }

    private fun parseSample(name: String): SignalAlertsSnapshot =
        requireNotNull(SignalAlertsSnapshot.parse(sample(name))) { "failed to parse $name.json" }

    // MARK: - Golden fixture parity

    @Test fun emptyWorldSnapshotHasZeroAlerts() {
        val snap = parseSample("empty")
        assertEquals(25_200L, snap.clockSeconds)
        assertTrue(snap.trafficControlEnabled)
        assertEquals(0, snap.clearedCount)
        assertEquals(0, snap.waitingCount)
        assertEquals(0, snap.deadlockedCount)
        assertEquals(0, snap.heldDepartureCount)
        assertTrue(snap.routeWaits.isEmpty())
        assertTrue(snap.heldDepartures.isEmpty())
        assertTrue(snap.strandedTrainIds.isEmpty())
        assertTrue(snap.deadlockedTrains.isEmpty())
        assertTrue(snap.signalWaitingTrains.isEmpty())
        assertTrue(snap.stuckTrains.isEmpty())
        assertFalse(snap.hasCriticalDeadlock)
        assertFalse(snap.hasStuckAlert)
        assertFalse(snap.hasAnyAlert)
        assertNull(snap.alertForTrain(1L))
        assertNull(snap.heldDepartureForTrain(1L))
        assertTrue(snap.alertsForLine(1L).isEmpty)
        assertTrue(snap.alertsForStation(1L).isEmpty)
    }

    @Test fun singleTrackDeadlockSnapshotMatchesGameCoreFieldByField() {
        val snap = parseSample("deadlock")
        assertEquals(240L, snap.clockSeconds)
        assertTrue(snap.trafficControlEnabled)
        assertEquals(0, snap.clearedCount)
        assertEquals(0, snap.waitingCount)
        assertEquals(2, snap.deadlockedCount)
        assertEquals(0, snap.heldDepartureCount)
        assertTrue(snap.hasCriticalDeadlock)
        assertTrue(snap.hasStuckAlert)
        assertTrue(snap.hasAnyAlert)
        assertEquals(listOf(1L, 2L), snap.deadlockedTrains.map { it.trainId })
        assertTrue(snap.signalWaitingTrains.isEmpty())

        val shuttle = requireNotNull(snap.alertForTrain(1L))
        assertEquals("Local 1", shuttle.trainName)
        assertEquals(1L, shuttle.lineId)
        assertEquals("Shuttle", shuttle.lineName)
        assertEquals(2L, shuttle.holderTrainId)
        assertEquals("Express 2", shuttle.holderTrainName)
        assertEquals(2L, shuttle.holderLineId)
        assertEquals("Through", shuttle.holderLineName)
        assertTrue(shuttle.isDeadlocked)
        assertTrue(shuttle.isStuck)
        assertFalse(shuttle.isAtPassingPlace)
        assertEquals(RouteWaitReason.DEADLOCK, shuttle.reason)
        assertNull(shuttle.holderStandingStill)
        assertEquals(3L, shuttle.stationId)
        assertEquals("B", shuttle.stationName)
        assertEquals(32_768L, shuttle.location?.worldX)
        assertEquals(4_096L, shuttle.location?.worldY)
        assertNull(shuttle.location?.latitude)
        assertNull(shuttle.location?.longitude)
        assertEquals(21_504L, shuttle.focusLocation?.worldX)
        assertEquals(2, shuttle.contested.size)
        val firstSpan = shuttle.contested[0] as ContestedResource.Span
        assertEquals(1L, firstSpan.edgeId)
        assertEquals(1_024L, firstSpan.startUnits)
        assertEquals(3_072L, firstSpan.endUnits)
        assertEquals(2_048L, firstSpan.lengthUnits)
        assertEquals(2L, firstSpan.stationId)
        assertEquals("A", firstSpan.stationName)

        val through = requireNotNull(snap.alertForTrain(2L))
        assertEquals("Express 2", through.trainName)
        assertEquals(2L, through.lineId)
        assertEquals("Through", through.lineName)
        assertEquals(1L, through.holderTrainId)
        assertEquals("Local 1", through.holderTrainName)
        assertEquals(2L, through.stationId)
        assertEquals("A", through.stationName)

        // Line and station scoping
        val line1 = snap.alertsForLine(1L)
        assertEquals(listOf(1L), line1.routeWaits.map { it.trainId })
        assertTrue(line1.hasCriticalDeadlock)
        assertEquals(1, line1.deadlockedCount)
        assertEquals(0, line1.waitingCount)

        val stationA = snap.alertsForStation(2L)
        assertEquals("both Train 1 (contesting A) and Train 2 (standing at A)", listOf(1L, 2L), stationA.routeWaits.map { it.trainId })
        assertTrue(stationA.hasCriticalDeadlock)

        val stationC = snap.alertsForStation(1L)
        assertTrue(stationC.isEmpty)
    }

    @Test fun signalWaitAndStoppedHolderSnapshotsMatchIOSAndDecodeGeoCoords() {
        val moving = parseSample("signal-wait")
        assertEquals(120L, moving.clockSeconds)
        assertEquals(1, moving.clearedCount)
        assertEquals(1, moving.waitingCount)
        assertEquals(0, moving.deadlockedCount)
        assertFalse(moving.hasCriticalDeadlock)
        assertFalse(moving.hasStuckAlert)
        assertTrue(moving.hasAnyAlert)
        assertTrue(moving.deadlockedTrains.isEmpty())
        assertEquals(listOf(2L), moving.signalWaitingTrains.map { it.trainId })

        val wait = moving.signalWaitingTrains.single()
        assertEquals("Westbound 102", wait.trainName)
        assertNull(wait.lineId)
        assertNull(wait.lineName)
        assertEquals(1L, wait.holderTrainId)
        assertEquals("Eastbound 101", wait.holderTrainName)
        assertFalse(wait.isDeadlocked)
        assertFalse(wait.isStuck)
        assertEquals(RouteWaitReason.ROUTE, wait.reason)
        assertNull(wait.holderStandingStill)
        assertEquals(2L, wait.stationId)
        assertEquals("M", wait.stationName)

        // Contested resources include both a junction node and track spans in canonical order.
        assertEquals(3, wait.contested.size)
        val node = wait.contested[0] as ContestedResource.Node
        assertEquals(2L, node.nodeId)
        val span1 = wait.contested[1] as ContestedResource.Span
        assertEquals(1L, span1.edgeId)
        val span4 = wait.contested[2] as ContestedResource.Span
        assertEquals(4L, span4.edgeId)

        // Geo-anchored Taipei coordinates and 3D scene metres decode accurately.
        val loc = requireNotNull(wait.location)
        assertEquals(208.0, loc.sceneXMetres, 1e-6)
        assertEquals(-32.0, loc.sceneZMetres, 1e-6)
        assertEquals(25.0485450, requireNotNull(loc.latitude), 1e-6)
        assertEquals(121.5138047, requireNotNull(loc.longitude), 1e-6)

        // Same setup with player-stopped holder: still non-deadlocked, but marked stuck.
        val stopped = parseSample("signal-wait-stopped-holder")
        assertFalse(stopped.hasCriticalDeadlock)
        assertTrue(stopped.hasStuckAlert)
        assertEquals(listOf(2L), stopped.stuckTrains.map { it.trainId })
        val stoppedWait = stopped.signalWaitingTrains.single()
        assertFalse(stoppedWait.isDeadlocked)
        assertTrue(stoppedWait.isStuck)
        assertEquals(HolderStandingStillReason.STOPPED_BY_PLAYER, stoppedWait.holderStandingStill)
    }

    @Test fun heldDepartureNoRouteAndDepotFullSnapshotsMatchDecision1270() {
        val noRoute = parseSample("held-no-route")
        assertEquals(1_920L, noRoute.clockSeconds)
        assertEquals(0, noRoute.deadlockedCount)
        assertEquals(0, noRoute.waitingCount)
        assertEquals(1, noRoute.heldDepartureCount)
        assertEquals(listOf(2L), noRoute.strandedTrainIds)
        assertFalse(noRoute.hasCriticalDeadlock)
        assertTrue(noRoute.hasStuckAlert)
        assertTrue(noRoute.hasAnyAlert)

        val item = requireNotNull(noRoute.heldDepartureForTrain(2L))
        assertEquals("Stranded 9", item.trainName)
        assertEquals(HeldDepartureReason.NO_ROUTE, item.reason)
        assertEquals(2L, item.targetStationId)
        assertEquals("M", item.targetStationName)
        assertEquals(4L, item.atStationId)
        assertEquals("F", item.atStationName)
        assertFalse(item.blockingOtherTrains)
        assertTrue(item.isStranded)
        assertTrue(item.showsOnMap)
        assertEquals(listOf(item), noRoute.mapVisibleHeldDepartures)
        assertEquals(listOf(item), noRoute.alertsForStation(2L).heldDepartures)
        assertEquals(listOf(item), noRoute.alertsForStation(4L).heldDepartures)

        // Depot full without blocking others: hidden from map bubbles (decision 1270), visible on train/line cards.
        val depotFull = parseSample("held-depot-full")
        assertEquals(37_800L, depotFull.clockSeconds)
        assertEquals(1, depotFull.heldDepartureCount)
        assertFalse(depotFull.hasCriticalDeadlock)
        assertFalse(depotFull.hasStuckAlert)
        assertTrue(depotFull.hasAnyAlert)
        assertTrue(depotFull.mapVisibleHeldDepartures.isEmpty())

        val depotItem = requireNotNull(depotFull.heldDepartureForTrain(3L))
        assertEquals("T2", depotItem.trainName)
        assertEquals(2L, depotItem.lineId)
        assertEquals("Down", depotItem.lineName)
        assertEquals(HeldDepartureReason.DEPOT_FULL, depotItem.reason)
        assertEquals(3L, depotItem.targetStationId)
        assertEquals("Depot", depotItem.targetStationName)
        assertEquals(2L, depotItem.atStationId)
        assertEquals("A", depotItem.atStationName)
        assertFalse(depotItem.blockingOtherTrains)
        assertFalse(depotItem.isStranded)
        assertFalse(depotItem.showsOnMap)
        assertEquals(listOf(depotItem), depotFull.alertsForLine(2L).heldDepartures)
        assertTrue(depotFull.alertsForLine(1L).isEmpty)
    }

    // MARK: - Deterministic ordering & prioritization

    @Test fun outOfOrderEntriesAreDeterministicallySortedAndPrioritized() {
        val raw = """
            {
              "schema": 1,
              "second": 500,
              "trafficControlEnabled": true,
              "clearedCount": 2,
              "waitingCount": 2,
              "deadlockedCount": 1,
              "heldDepartureCount": 2,
              "strandedTrainIds": [9, 3],
              "routeWaits": [
                {
                  "trainId": 30, "trainName": "NormalWait", "lineId": 1, "lineName": "L1",
                  "holderTrainId": 1, "holderTrainName": "Lead", "holderLineId": 1, "holderLineName": "L1",
                  "isDeadlocked": false, "isStuck": false, "isAtPassingPlace": false,
                  "reason": "following", "holderStandingStill": null,
                  "stationId": null, "stationName": null, "location": null, "focusLocation": null,
                  "contested": [
                    {"kind": "unknownFuture", "stationId": 5, "stationName": "S5", "location": null},
                    {"kind": "span", "edgeId": 3, "start": 100, "end": 200, "stationId": null, "stationName": null, "location": null},
                    {"kind": "station", "stationId": 4, "stationName": "S4", "location": null},
                    {"kind": "node", "nodeId": 7, "location": null}
                  ]
                },
                {
                  "trainId": 20, "trainName": "Deadlocked", "lineId": 2, "lineName": "L2",
                  "holderTrainId": 21, "holderTrainName": "Peer", "holderLineId": 2, "holderLineName": "L2",
                  "isDeadlocked": true, "isStuck": true, "isAtPassingPlace": false,
                  "reason": "deadlock", "holderStandingStill": null,
                  "stationId": 2, "stationName": "M", "location": null, "focusLocation": null,
                  "contested": []
                },
                {
                  "trainId": 10, "trainName": "StuckBehindIdle", "lineId": 1, "lineName": "L1",
                  "holderTrainId": 2, "holderTrainName": "Idle", "holderLineId": null, "holderLineName": null,
                  "isDeadlocked": false, "isStuck": true, "isAtPassingPlace": true,
                  "reason": "standAside", "holderStandingStill": "onNoLine",
                  "stationId": 2, "stationName": "M", "location": null, "focusLocation": null,
                  "contested": []
                }
              ],
              "heldDepartures": [
                {
                  "trainId": 9, "trainName": "H9", "lineId": 1, "lineName": "L1",
                  "reason": "depotFull", "targetStationId": 8, "targetStationName": "D",
                  "atStationId": 2, "atStationName": "M", "blockingOtherTrains": true, "isStranded": false, "location": null
                },
                {
                  "trainId": 3, "trainName": "H3", "lineId": 1, "lineName": "L1",
                  "reason": "noRoute", "targetStationId": 5, "targetStationName": "E",
                  "atStationId": 1, "atStationName": "W", "blockingOtherTrains": false, "isStranded": true, "location": null
                }
              ]
            }
        """.trimIndent().encodeToByteArray()

        val snap = requireNotNull(SignalAlertsSnapshot.parse(raw))
        assertEquals("routeWaits sorted by trainId ascending", listOf(10L, 20L, 30L), snap.routeWaits.map { it.trainId })
        assertEquals("prioritized: deadlocked -> stuck -> normal", listOf(20L, 10L, 30L), snap.prioritizedRouteWaits.map { it.trainId })
        assertEquals("heldDepartures sorted by trainId ascending", listOf(3L, 9L), snap.heldDepartures.map { it.trainId })
        assertEquals("strandedTrainIds sorted ascending", listOf(3L, 9L), snap.strandedTrainIds)
        assertEquals("depotFull blocking others is map-visible", listOf(3L, 9L), snap.mapVisibleHeldDepartures.map { it.trainId })

        val contested = requireNotNull(snap.alertForTrain(30L)).contested
        assertTrue(contested[0] is ContestedResource.Node)
        assertTrue(contested[1] is ContestedResource.Span)
        assertTrue(contested[2] is ContestedResource.Station)
        val unknown = contested[3] as ContestedResource.Unknown
        assertEquals("unknownFuture", unknown.rawKind)
        assertEquals(5L, unknown.stationId)
        assertEquals("S5", unknown.stationName)
    }

    // MARK: - Defensive parsing: unknown kinds, huge 64-bit IDs, huge names, malformed JSON

    @Test fun huge64BitIdsLongNamesAndUnknownReasonsDegradeSafely() {
        val longName = "列車".repeat(5_000)
        val maxId = Long.MAX_VALUE
        val holderId = Long.MAX_VALUE - 1L
        val raw = """
            {
              "schema": 1,
              "second": 1000,
              "trafficControlEnabled": true,
              "clearedCount": 0,
              "waitingCount": 1,
              "deadlockedCount": 0,
              "heldDepartureCount": 1,
              "strandedTrainIds": [$maxId],
              "routeWaits": [
                {
                  "trainId": $maxId,
                  "trainName": "$longName",
                  "lineId": $maxId,
                  "lineName": "$longName",
                  "holderTrainId": $holderId,
                  "holderTrainName": "$longName",
                  "holderLineId": $holderId,
                  "holderLineName": "$longName",
                  "isDeadlocked": false,
                  "isStuck": true,
                  "isAtPassingPlace": false,
                  "reason": "futureSignalAspect",
                  "holderStandingStill": "futureHoldReason",
                  "stationId": $maxId,
                  "stationName": "$longName",
                  "location": null,
                  "focusLocation": null,
                  "contested": [
                    {"kind": "futureLevelCrossing", "stationId": $maxId, "stationName": "$longName", "location": null}
                  ]
                }
              ],
              "heldDepartures": [
                {
                  "trainId": $maxId,
                  "trainName": "$longName",
                  "lineId": $maxId,
                  "lineName": "$longName",
                  "reason": "futureInfraReason",
                  "targetStationId": $holderId,
                  "targetStationName": "$longName",
                  "atStationId": $maxId,
                  "atStationName": "$longName",
                  "blockingOtherTrains": false,
                  "isStranded": true,
                  "location": null
                }
              ]
            }
        """.trimIndent().encodeToByteArray()

        val snap = requireNotNull(SignalAlertsSnapshot.parse(raw))
        val wait = snap.routeWaits.single()
        assertEquals(maxId, wait.trainId)
        assertEquals(holderId, wait.holderTrainId)
        assertEquals(longName.length, wait.trainName.length)
        assertEquals(RouteWaitReason.UNKNOWN, wait.reason)
        assertEquals(HolderStandingStillReason.UNKNOWN, wait.holderStandingStill)
        val unknownRes = wait.contested.single() as ContestedResource.Unknown
        assertEquals("futureLevelCrossing", unknownRes.rawKind)
        assertEquals(maxId, unknownRes.stationId)

        val held = snap.heldDepartures.single()
        assertEquals(maxId, held.trainId)
        assertEquals(HeldDepartureReason.UNKNOWN, held.reason)
        assertTrue(held.showsOnMap)
    }

    @Test fun malformedTruncatedInconsistentOrOverflowingJsonReturnsNull() {
        val brokenInputs = listOf(
            null,
            ByteArray(0),
            "   ".encodeToByteArray(),
            "[]".encodeToByteArray(),
            "{}".encodeToByteArray(),
            "{\"schema\":1}".encodeToByteArray(),
            "{\"schema\":2}".encodeToByteArray(),
        )
        for (input in brokenInputs) {
            assertNull(SignalAlertsSnapshot.parse(input))
        }

        val deadlockText = sample("deadlock").decodeToString()
        assertNotNull(SignalAlertsSnapshot.parse(deadlockText.encodeToByteArray()))
        assertNull("truncated JSON", SignalAlertsSnapshot.parse(deadlockText.dropLast(deadlockText.length / 3).encodeToByteArray()))
        assertNull("wrong schema", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"schema\":1", "\"schema\":2").encodeToByteArray()))
        assertNull("count mismatch", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"deadlockedCount\":2", "\"deadlockedCount\":1").encodeToByteArray()))
        assertNull("negative clearedCount", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"clearedCount\":0", "\"clearedCount\":-1").encodeToByteArray()))
        assertNull("zero trainId", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"trainId\":1", "\"trainId\":0").encodeToByteArray()))
        assertNull("negative trainId", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"trainId\":1", "\"trainId\":-5").encodeToByteArray()))
        assertNull(
            "64-bit overflow trainId",
            SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"trainId\":1", "\"trainId\":99999999999999999999999999").encodeToByteArray()),
        )
        assertNull("duplicate trainId", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"trainId\":2", "\"trainId\":1").encodeToByteArray()))
        assertNull("empty reason", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"reason\":\"deadlock\"", "\"reason\":\"\"").encodeToByteArray()))
        assertNull("empty contested kind", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"kind\":\"span\"", "\"kind\":\"\"").encodeToByteArray()))
        assertNull("invalid span range (end <= start)", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"end\":3072", "\"end\":1024").encodeToByteArray()))

        // Half-present WGS-84 coordinates and out-of-range latitude are rejected.
        val waitText = sample("signal-wait").decodeToString()
        assertNull(
            "lat without lon",
            SignalAlertsSnapshot.parse(waitText.replaceFirst("\"longitudeE7\":1215138047", "\"longitudeE7\":null").encodeToByteArray()),
        )
        assertNull(
            "latitude > 90 deg",
            SignalAlertsSnapshot.parse(waitText.replaceFirst("\"latitudeE7\":250485450", "\"latitudeE7\":900000001").encodeToByteArray()),
        )

        // Removing any required top-level key fails closed.
        for (key in requireNotNull(MiniJson.parseObject(deadlockText)).members.keys) {
            assertNull("missing $key", SignalAlertsSnapshot.parse(deadlockText.replaceFirst("\"$key\":", "\"$key?\":").encodeToByteArray()))
        }
    }

    // MARK: - Null handle guard & JNI / C ABI / pure-Kotlin contracts

    @Test fun zeroWorldHandleReturnsNullWithoutCallingNative() {
        assertNull(DeadlockBridge.signalAlerts(0L))
    }

    @Test fun cHeaderSwiftExportJniAndKotlinSignaturesStayInParity() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/DeadlockBridge.swift").readText()
        val nativeKt = StringsAndWiringTestSources.source("GameCoreNative.kt")

        assertTrue(header.contains("int32_t rg_world_signal_alerts_json(void *world, char *out, int32_t capacity);"))
        assertTrue(swift.contains("@c(rg_world_signal_alerts_json)"))
        assertTrue(nativeKt.contains("@JvmStatic external fun signalAlertsJson(world: Long): ByteArray?"))
        assertTrue(jni.contains("""{"signalAlertsJson", "(J)[B", (void *)signal_alerts_json}"""))

        val fnStart = jni.indexOf("static jbyteArray signal_alerts_json(")
        assertTrue("signal_alerts_json defined in GameCoreJNI.c", fnStart >= 0)
        val fnBody = jni.substring(fnStart, jni.indexOf("\n}\n", fnStart))
        assertTrue(fnBody.contains("rg_world_signal_alerts_json(world_of(world), NULL, 0)"))
        assertTrue(fnBody.contains("char *buf = json_buffer(needed);"))
        assertTrue(fnBody.contains("rg_world_signal_alerts_json(world_of(world), buf, needed + 1)"))
        assertTrue(fnBody.contains("jbyteArray result = json_bytes(env, buf, written, needed + 1);"))
        assertTrue(fnBody.contains("free(buf);"))
    }

    @Test fun bridgeIsPureKotlinWithNoAndroidDependencyAndNoNonNullAssertion() {
        val source = StringsAndWiringTestSources.source("DeadlockBridge.kt")
        assertFalse("no android/androidx dependency", Regex("""\bandroidx?\.""").containsMatchIn(source))
        assertFalse("no !! operator in production bridge", source.contains("!!"))
    }
}
