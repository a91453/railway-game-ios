package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DQuadTrackPlatformsOverheadEngine as Stations
import io.github.a91453.railwaygame.Map3DQuadTrackRenderEngine as Render
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Barrier
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.BoardRule
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.LayoutSpec
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Platform
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformFace
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.TrackSlot
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Vec3
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.ExpressSide
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadSection
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackOrder
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class QuadTrackRenderAndOverheadEnginesTest {
    private val station = StationID(1)
    private val order = QuadTrackOrder.Directional(ExpressSide.OUTER)
    private val edges = (1L..4L).map(::TrackEdgeID)
    private val slots = order.slots.zip(edges) { role, edge -> TrackSlot(role, listOf(edge)) }
    private val geometry = edges.mapIndexed { i, edge ->
        val unit = WorldCoordinate.UNITS_PER_METRE
        val z = (200 + 11 * i) * unit
        edge to requireNotNull(TrackGeometry.of(WorldCoordinate(100 * unit, z, 12 * unit), WorldCoordinate(300 * unit, z, 12 * unit)))
    }.toMap()

    private fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test
    fun originalSwiftSources() {
        fun check(file: String, expected: String) {
            val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file.swift")
            assertEquals(file, expected, sha256(source.readBytes()))
        }
        check("Map3DQuadTrackRender", "c8dbf27a020c846937cd549b17082e47a57f8b22cfe3491dcd44ca774b27f5e3")
        check("Map3DQuadTrackPlatformsOverhead", "528dcc5bf3ae277bda9eb2946f395c7f77258dbd063c079057c7d7905ce0dd06")
    }

    private fun group(k: Int): Render.Group {
        val faces = listOf(
            PlatformFace("a", edges[0], BoardRule.PeakOnly(k % 2 == 0), chainageRange = 20.0..160.0),
            PlatformFace("b", edges[1], railSide = -1f, chainageRange = 40.0..180.0),
        )
        val island = Platform(station, islandID = "I", structure = TrackProfileStructure.ELEVATED,
            faces = if (k % 5 == 0) faces.take(1) else faces)
        val spec = LayoutSpec("駅", section = QuadSection.entries[k % 4], tracks = slots,
            barrier = if (k % 2 == 0) Barrier.PARAPET else Barrier.NOISE_BARRIER, platforms = listOf(island))
        return Render.Group(spec, Render.Viaduct.entries[k % 3])
    }

    private fun Float.bits() = toRawBits().toUInt()

    /** Swift 6.4.4, unmodified Builder, 2000 x 500 m empty world, origin zero, first station at (200,210).
     * Rows follow Swift print order, Float.bitPattern in decimal and LF after each row. */
    @Test
    fun swiftSweep() {
        val rows = StringBuilder()
        fun row(vararg values: Any) {
            rows.append(values.joinToString(" ")).append('\n')
        }
        for (k in 0 until 48) {
            val group = group(k)
            val scene = Stations.Scene(alignments = geometry)
            val render = Render.Scene()
            val suppressed = if (k % 7 == 0) mapOf(station to Stations.Suppression.ALL) else emptyMap()
            scene.addQuadPlatforms(Render.Index(listOf(group)), suppressed)
            val kind = if (k % 5 == 1) TrackSectionKind.BRIDGE else TrackSectionKind.VIADUCT
            val spans = edges.mapIndexed { i, edge ->
                val z = 200f + i * (if (k % 3 == 0) 5 else 11)
                val y = if (k % 4 == 2 && i == 3) 20f else 12f
                val line = listOf(Vec3(k.toFloat(), y, z), Vec3(60f, y, z), Vec3(121f + k * 3, y, z))
                Render.Span(group, i, edge, if (i == 2) line.reversed() else line, kind)
            }
            render.pending += spans
            render.addQuadViaducts()
            scene.addQuadOverheadLines(spans)
            row("Q|G", k, station.rawValue, "edge(1)", Render.fingerprint(group))
            for (p in scene.builtPlatforms) {
                row("Q|P", p.startMetres.bits(), p.endMetres.bits(), p.minWidth.bits(), p.maxWidth.bits(),
                    p.edgeClearance.bits(), p.platformHeight.bits(), p.slabEmitted, p.platformLinesRecorded,
                    p.openFaceGuideCount, p.closedFaceFenceCount)
            }
            for (run in render.builtRuns) {
                val r = run.deck
                row("Q|R", r.slotIndices, r.minDeckWidth.bits(), r.maxDeckWidth.bits(), r.barrier.height.bits(),
                    r.girderCount, run.pierRowCount, run.pierLegCount, run.shadowStripCount, r.isDetached)
            }
            for (o in scene.builtOverheads) {
                row("Q|O", o.slotIndices, o.contactWireTrackCount, o.messengerWireTrackCount, o.portalCount,
                    o.maxPortalSpacing.bits(), o.portalGlobalS.map { it.bits() }, o.mastLateralOffsets.map { it.bits() },
                    o.mastPositions.map { it.y.bits() }, o.edgeMastCount, o.islandMastCount, o.wallOverlaps)
            }
        }
        assertEquals("a40575da962c9a7c8ee6e2ded12dd15c1c4c0efd665002f7c71f9e8ac1ae7518", sha256(rows.toString().encodeToByteArray()))
    }

    @Test
    fun localPrecedenceAuxiliaryAndSignature() {
        val edge = TrackEdgeID(9)
        val g = group(0)
        val spec = g.spec.copy(auxiliaryEdges = setOf(edge), slabEdges = setOf(edge))
        val local = g.copy(spec = spec)
        val registry = Render.Registry(listOf(local), listOf(g.spec, spec.copy(id = "shared", auxiliaryEdges = emptySet())))
        assertEquals(listOf("駅", "shared"), registry.resolvedInjected.map { it.spec.id })
        assertNull(registry.index(emptySet()))
        val index = requireNotNull(registry.index(setOf(edge)))
        assertTrue(index.owns(edge))
        assertEquals(local, index.groupForAuxiliary(edge))
        assertEquals(Render.TrackKind.SLAB, index.explicitTrackKind(edge))
        assertTrue(index.covers(station, edges.first()))
        assertEquals(listOf(Render.fingerprint(local)), registry.signature(setOf(edge)))
        assertNotEquals(Render.fingerprint(local), Render.fingerprint(local.copy(viaduct = Render.Viaduct.METRO)))
        assertNull(Render.Group.from(order.slots, emptyList(), local))
        assertEquals(local, Render.Group.from(order.slots, edges.map { listOf(it) }, local))
        // Swift's presentation signature ignores a change of platform side.
        val reversed = spec.platforms.single().copy(faces = listOf(
            PlatformFace("a", edges.first(), BoardRule.PeakOnly(true), railSide = -1f, chainageRange = 20.0..160.0),
        ))
        assertEquals(Render.fingerprint(local), Render.fingerprint(local.copy(spec = spec.copy(platforms = listOf(reversed)))))
    }

    private fun point(x: Float, z: Float = 0f) = Vec3(x, 12f, z)

    @Test
    fun flushCarsAndDiamondGapsOnlyOnOuterGauge() {
        val cars = listOf(emptyList(), listOf(point(1f), point(0f)), listOf(point(12f), point(2f)))
        val pose = Render.carPoses(TrainID(8), cars, { it }, { 14f }).single()
        assertEquals(2, pose.carIndex)
        assertEquals(Vec3(7f, 14f, 0f), pose.centre)
        assertEquals(0f, pose.lateralOffset)
        val member = requireNotNull(Render.Index(listOf(group(1))).member(edges[0]))
        val crossing = Render.Diamond(point(0f), Vec3(1f, 0f, 0f), Vec3(0f, 0f, 1f))
        val scene = Render.Scene(diamonds = listOf(crossing), drawnGround = { _, _ -> 3f })
        scene.addQuadTrackElevatedSpan(listOf(point(0f), point(256f), point(300f)), member, edges[0],
            TrackSectionKind.VIADUCT, Render.Viaduct.RAILWAY, Render.TrackKind.SLAB, listOf(1.435f, 1.067f))
        assertEquals(listOf(6, 4), scene.beds.map { it.rails.size })
        val rails = scene.beds.first().rails
        assertEquals(.05f, rails[1].line.first().x - rails[0].line.last().x, .00001f)
        assertEquals(256f, rails[2].line.last().x)
        assertEquals(3, scene.beds.first().nearDetails.size)
        scene.addQuadViaducts()
        scene.addQuadViaducts()
        val run = scene.builtRuns.single()
        assertEquals(2, run.pieces.size)
        assertEquals(1, run.shadowStripCount)
        assertEquals(3.4f, run.pieces.first().shadowRows.first().first().y)
        assertTrue(run.pieces.all { it.ribs.isNotEmpty() })
    }

    @Test
    fun piersSlideOneMetreThenTryDetachedPortal() {
        val span = Render.Span(group(0), 0, edges.first(), listOf(point(0f), point(32f)), TrackSectionKind.VIADUCT)
        fun solve(scene: Render.Scene): List<QuadSceneLayoutEngine.PierRow> {
            scene.pending += span
            scene.addQuadViaducts()
            return scene.builtRuns.single().deck.piers
        }
        assertEquals(17f, solve(Render.Scene(roadBlocks = { p, _, _, _ -> p.x == 16f })).single().s)
        val lower = listOf(Vec3(0f, 0f, 0f), Vec3(32f, 0f, 0f))
        val row = solve(Render.Scene(lowerTracks = listOf(lower))).single()
        assertTrue(row.isPortal)
        assertEquals(listOf(-4f, 4f), row.legFeet.map { it.z })
        assertTrue(solve(Render.Scene(excluded = { true })).isEmpty())
        assertTrue(solve(Render.Scene(hangsFromCables = { _, _ -> true })).isEmpty())
    }

    @Test
    fun suppressedAndSignalPlatformsStillClaimTheirKeys() {
        val g = group(1)
        val index = Render.Index(listOf(g, g))
        val scene = Stations.Scene(alignments = geometry)
        val keys = scene.addQuadPlatforms(index, mapOf(station to Stations.Suppression.ELEVATED))
        scene.addQuadPlatforms(index)
        assertEquals(2, keys.size)
        assertEquals(3, scene.builtPlatforms.size)
        assertTrue(scene.fences.isEmpty() && scene.laid.isEmpty())
        val result = scene.quadStationLandmarkAlignment(station, TrackProfileStructure.ELEVATED, "L",
            Stations.Suppression.ELEVATED, listOf(g))
        assertEquals(0, result.slabsEmitted)
        assertEquals(4, result.platformLinesRecorded)
        assertEquals(2, result.openFaceGuidesRecorded)
        assertEquals(0, result.closedFaceGuidesRecorded)
        val signal = Stations.Scene(alignments = geometry, signals = setOf(station))
        assertEquals(keys, signal.addQuadPlatforms(index))
        assertTrue(signal.builtPlatforms.isEmpty())
        assertEquals(4, signal.addQuadStationRoomClearance(index, point(100f, 200f), point(300f, 220f)).size)
        assertTrue(signal.addQuadStationRoomClearance(index, point(0f), point(10f)).isEmpty())
    }

    @Test
    fun tunnelEndsAndLoweredWiresDoNotCreatePortals() {
        val line = listOf(point(0f), point(80f))
        val span = Render.Span(group(0), 0, edges.first(), line, TrackSectionKind.TUNNEL)
        val tunnel = Stations.Scene()
        tunnel.addQuadOverheadLines(listOf(span))
        assertEquals(listOf(3f, 40f, 77f), tunnel.hangers.map { it.point.x })
        assertEquals(6, tunnel.wires.size)
        assertTrue(tunnel.builtOverheads.isEmpty())
        val upper = Stations.TrackLine(line.map { it.copy(y = 19f) }, TrackSectionKind.VIADUCT)
        val scene = Stations.Scene(tracks = listOf(upper))
        scene.addQuadOverheadLines(listOf(span.copy(kind = TrackSectionKind.SURFACE, lineIndex = 1)))
        assertEquals(0, scene.builtOverheads.single().portalCount)
        assertEquals(3, scene.hangers.size)
        assertEquals(16.55f, scene.wires.first().from.y, .00001f)
        assertTrue(scene.hangers.all { it.roof < 17f })
    }

    @Test
    fun curvedSpineSubdividesAndReversedPiecesStitch() {
        val scene = Stations.Scene(originX = 10.0 * WorldCoordinate.UNITS_PER_METRE)
        val span = Render.Span(group(0), 0, edges[0], listOf(point(0f), point(20f, 4f)), TrackSectionKind.VIADUCT)
        scene.addQuadOverheadLines(listOf(span, span.copy(points = listOf(point(40f), point(20f, 4f)))))
        val run = scene.builtOverheads.single()
        assertTrue(run.portalGlobalS.size > 3)
        assertTrue(40f in run.portalGlobalS)
        assertEquals(10f, run.portalGlobalS.first())
        assertEquals(0, run.wallOverlaps)
    }

    @Test
    fun snapshotFallbackAndInferredSideKeepSeparateCaches() {
        val a = PlatformFace("left", edges[0], railSide = -1f)
        val b = PlatformFace("right", edges[1])
        val platform = Platform(station, islandID = "A", structure = TrackProfileStructure.SURFACE, faces = listOf(a, b))
        val index = Render.Index(listOf(Render.Group(group(0).spec.copy(platforms = listOf(platform)))))
        fun snapshot(i: Int, end: Float): Stations.SnapshotPlatform {
            val z = 200f + i * 11f
            return Stations.SnapshotPlatform(Stations.Key(station, edges[i]), listOf(point(120f, z), point(end, z)), platform.structure)
        }
        val scene = Stations.Scene(alignments = geometry, platforms = listOf(snapshot(0, 180f), snapshot(1, 180f), snapshot(0, 290f)))
        assertEquals(1f, scene.quadPlatformSides(edges[0], index)?.first()?.side)
        assertNull(scene.quadPlatformSides(edges[3], index))
        scene.addQuadPlatforms(index)
        val slab = scene.builtPlatforms.single()
        assertEquals(80f, slab.endMetres)
        assertEquals(2, slab.ends.size)
        assertTrue(slab.drops!!.left.all { it > 12f })
        val clearance = scene.addQuadStationRoomClearance(index, point(100f, 200f), point(300f, 220f))
        assertEquals(290f, clearance.first().line.last().x)
        assertTrue(scene.laid.all { it.island && !it.outside })
    }

    @Test
    fun onlyEnabledUnguidedTracksEnterOverheadQueue() {
        val scene = Stations.Scene()
        val g = group(0)
        val span = Render.Span(g, 0, edges.first(), listOf(point(0f), point(80f)), TrackSectionKind.SURFACE)
        scene.registerOverhead(span, guided = true)
        scene.registerOverhead(span.copy(group = g.copy(spec = g.spec.copy(overheadEnabled = false))))
        assertTrue(scene.overheadLineIndices.isEmpty())
        scene.registerOverhead(span)
        scene.addQuadOverheadLines()
        assertEquals(setOf(0), scene.overheadLineIndices)
        assertEquals(3, scene.builtOverheads.single().portalCount)
        assertEquals(6, scene.boxes.size)
        assertEquals(12, scene.steel.size)
    }

    @Test
    fun inclusiveHeightAndGapThresholdsAndMixedBridgeStyles() {
        fun slotsAt(gap: Float, rise: Float, style: Render.Viaduct): List<List<Int>> {
            val scene = Render.Scene()
            val line = listOf(point(0f), point(60f))
            scene.pending += Render.Span(group(0), 0, edges[0], line, TrackSectionKind.VIADUCT)
            scene.pending += Render.Span(group(0), 1, edges[1], line.map { it.copy(y = it.y + rise, z = gap) },
                TrackSectionKind.VIADUCT, viaduct = style)
            scene.addQuadViaducts()
            return scene.builtRuns.map { it.deck.slotIndices }
        }
        val split = listOf(listOf(0), listOf(1))
        assertEquals(listOf(listOf(0, 1)), slotsAt(18f, .5f, Render.Viaduct.RAILWAY))
        assertEquals(split, slotsAt(18.01f, .5f, Render.Viaduct.RAILWAY))
        assertEquals(split, slotsAt(18f, .51f, Render.Viaduct.RAILWAY))
        assertEquals(split, slotsAt(5f, 0f, Render.Viaduct.HIGH_SPEED))
    }

    @Test
    fun roadSoffitLowersOnlyItsSupportAndChangesAdjacentSag() {
        val scene = Stations.Scene(roadSoffit = { p -> if (p.x == 40f) 16f else null })
        val span = Render.Span(group(0), 0, edges.first(), listOf(point(0f), point(80f)), TrackSectionKind.VIADUCT)
        scene.addQuadOverheadLines(listOf(span))
        val run = scene.builtOverheads.single()
        assertEquals(listOf(0f, 80f), run.portalGlobalS)
        assertEquals(80f, run.maxPortalSpacing)
        assertEquals(16.2f, scene.hangers.single().contact.y, .00001f)
        assertEquals((17.9f + 16.4f) / 2 - .1f, scene.wires[1].to.y, .00001f)
    }

    /** Second Swift 6.4.4 sweep. Compare even the two half-spans of each messenger by endpoint bits. */
    @Test
    fun swiftCurvesAndTunnelWires() {
        val rows = StringBuilder()
        fun row(vararg values: Any) {
            rows.append(values.joinToString(" ")).append('\n')
        }
        val g = Render.Group(LayoutSpec("C", tracks = emptyList()))
        for (k in 0 until 32) {
            val render = Render.Scene()
            val scene = Stations.Scene(originX = k * WorldCoordinate.UNITS_PER_METRE.toDouble())
            val kind = when (k % 4) {
                0 -> TrackSectionKind.TUNNEL
                1 -> TrackSectionKind.SURFACE
                else -> TrackSectionKind.VIADUCT
            }
            for (i in 0..k % 4) {
                val y = 10f + i * (k % 3) * .5f
                val z = 200f + 5 * i
                val line = listOf(Vec3(0f, y, z), Vec3(32f, y, z + k % 7), Vec3(64f, y + 1, z - k % 5), Vec3(96f, y, z))
                for (piece in listOf(line.take(3), line.takeLast(2).reversed())) {
                    val span = Render.Span(g, i, edges[i], piece, kind)
                    scene.registerOverhead(span)
                    if (kind == TrackSectionKind.VIADUCT) render.pending += span
                }
            }
            render.addQuadViaducts()
            scene.addQuadOverheadLines()
            row("C|G", k)
            for (run in render.builtRuns) {
                val deck = run.deck
                row("C|R", deck.slotIndices, deck.minDeckWidth.bits(), deck.maxDeckWidth.bits(), deck.piers.size, run.pierLegCount)
            }
            for (o in scene.builtOverheads) {
                row("C|O", o.slotIndices, o.portalGlobalS.map { it.bits() }, o.mastLateralOffsets.map { it.bits() })
            }
            for ((a, b) in scene.wires) {
                row("C|W", a.x.bits(), a.y.bits(), a.z.bits(), b.x.bits(), b.y.bits(), b.z.bits())
            }
        }
        assertEquals("379a79b1df4ca7db21b9a37f929b39fc20c2663b068f0311367c31dbcea97d57", sha256(rows.toString().encodeToByteArray()))
    }
}
