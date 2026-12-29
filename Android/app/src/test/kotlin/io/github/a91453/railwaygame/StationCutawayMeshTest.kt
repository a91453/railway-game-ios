package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Decision 1853: the demonstration station's model as the build packs it and the view takes it. */
class StationCutawayMeshTest {
    private val plan = StationCutaway.Plan.MINQUAN_WEST
    private val raw = File(
        StringsAndWiringTestSources.mainDir(), "../../build/generated/stationCutaway/${CutawayMeshes.ASSET}",
    ).readBytes()
    private val groups = CutawayMeshes.decode(raw)
    private val meshes = CutawayMeshes.pieces(groups, plan)

    @Test fun everyGroupOfTheModelIsThere() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/Map3DMeshData/Map3DMinquanWestMesh.swift").readText()
        // Decision 2374: once the meshes are in a pack, the Swift file keeps `("name", vertices, triangles)`.
        val places = Regex("""\("([^"]+)", (\d+), (\d+)\)""").findAll(swift).map { it.destructured }.toList()
        if (places.isNotEmpty()) {
            assertEquals(
                places.map { (name, points, triangles) -> Triple(name, points.toInt(), triangles.toInt()) },
                groups.map { Triple("${it.storey}|${it.part}|${it.material}", it.points.size, it.triangles.size / 3) },
            )
            return
        }
        val names = Regex("""\("([^"]+)", ""\"""").findAll(swift).map { it.groupValues[1] }.toList()
        assertEquals(names, groups.map { "${it.storey}|${it.part}|${it.material}" })
        val counts = Regex("""// (\d+) vertices, (\d+) triangles\.""").findAll(swift).map { it.groupValues[1].toInt() to it.groupValues[2].toInt() }
        assertEquals(counts.toList(), groups.map { it.points.size to it.triangles.size / 3 })
    }

    @Test fun everyMaterialHasTheColourOfTheMap() {
        for (group in groups) assertTrue(group.material, group.material in CutawayMeshes.COLOURS)
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DMinquanWestStation.swift").readText()
        val palette = swift.substringAfter("static let palette").substringBefore("\n    ]")
        assertEquals(Regex(""""(\w+)":""").findAll(palette).map { it.groupValues[1] }.toSet(), CutawayMeshes.COLOURS.keys)
    }

    @Test fun noTriangleIsLostButTheTrackAndTheTunnels() {
        val taken = groups.filter { StationCutaway.Part.ofModel(it.part) != null }
        assertEquals(setOf("track", "tunnel"), (groups - taken.toSet()).map { it.part }.toSet())
        assertEquals(taken.sumOf { it.triangles.size }, meshes.sumOf { it.indexCount })
        for (mesh in meshes) {
            assertEquals(mesh.vertexCount * CutawayMeshes.VERTEX_BYTES, mesh.vertices.remaining())
            assertEquals(mesh.indexCount * 2, mesh.indices.remaining())
            for (at in 0 until mesh.indexCount) assertTrue((mesh.indices.getShort(at * 2).toInt() and 0xFFFF) < mesh.vertexCount)
        }
    }

    @Test fun everyPieceStandsInItsStoreyWithItsOwnOpacity() {
        assertEquals(plan.storeys.map { it.id }.toSet(), meshes.map { it.piece.storey }.toSet())
        for (mesh in meshes) {
            val storey = plan.storey(mesh.piece.storey)!!.bounds
            val (low, high) = mesh.piece.bounds.minimum to mesh.piece.bounds.maximum
            val name = "${mesh.piece.storey.code} ${mesh.piece.part}"
            // A sign may hang a little outside what the storey's box was measured by.
            assertTrue(name, low.x >= storey.minimum.x - 1 && high.x <= storey.maximum.x + 1)
            assertTrue(name, low.y >= storey.minimum.y - 0.01f && high.y <= storey.maximum.y + 0.01f)
            assertTrue(name, low.z >= storey.minimum.z - 1 && high.z <= storey.maximum.z + 1)
            val alpha = mesh.vertices.get(15).toInt() and 0xFF
            assertEquals(mesh.piece.opacity, alpha / 255f, 0.003f)
        }
        // The shell and the covers are looked through, the floors are not.
        for (mesh in meshes) when (mesh.piece.part) {
            StationCutaway.Part.WALL, StationCutaway.Part.CEILING -> assertTrue(mesh.piece.isTranslucent)
            StationCutaway.Part.SLAB, StationCutaway.Part.PLATFORM, StationCutaway.Part.COLUMN -> assertTrue(!mesh.piece.isTranslucent)
            else -> {}
        }
    }

    @Test fun oneStoreyAloneIsOpenAndTheStationIsLightEnoughToDraw() {
        val pieces = meshes.map { it.piece }
        for (storey in plan.storeys) {
            val shown = plan.drawOrder(pieces, StationCutaway.State(solo = storey.id), StationCutaway.Point(0f, 200f, 100f))
            assertTrue(shown.isNotEmpty())
            assertTrue(shown.none { pieces[it.piece].part.isCover })
        }
        assertTrue("${meshes.size} pieces", meshes.size <= 128)
        assertTrue(meshes.sumOf { it.indexCount } / 3 < 20_000)
    }

    @Test fun aBrokenFileIsRefused() {
        assertThrows(IllegalArgumentException::class.java) { CutawayMeshes.decode(ByteArray(3)) }
        assertThrows(IllegalArgumentException::class.java) { CutawayMeshes.decode(raw + 0) }
        assertThrows(IllegalArgumentException::class.java) { CutawayMeshes.decode(raw.copyOf().also { it[4] = 9 }) }
        assertThrows(Exception::class.java) { CutawayMeshes.decode(raw.copyOf(raw.size / 2)) }
    }

    @Test fun theWalkIsARodAlongEveryLeg() {
        for (route in plan.routes.indices) {
            val line = plan.routeLine(StationCutaway.State(route = route, explode = 0.55f))!!
            val legs = line.points.size - 1
            val vertices = CutawayMeshes.legVertices(line, 0.6f, 0x0D766A)
            assertEquals(legs * CutawayMeshes.LEG_VERTICES * CutawayMeshes.VERTEX_BYTES, vertices.remaining())
            for (leg in 0 until legs) for (corner in 0 until CutawayMeshes.LEG_VERTICES) {
                val at = (leg * CutawayMeshes.LEG_VERTICES + corner) * CutawayMeshes.VERTEX_BYTES
                val p = StationCutaway.Point(vertices.getFloat(at), vertices.getFloat(at + 4), vertices.getFloat(at + 8))
                val end = if (corner < 4) line.points[leg] else line.points[leg + 1]
                // The corners of a box 0.6 m to each side: √3 · 0.6 from its end.
                assertEquals(1.039f, (p - end).length, 0.01f)
            }
            assertEquals(legs * CutawayMeshes.LEG_INDICES * 2, CutawayMeshes.legIndices(legs).remaining())
        }
        val (ball, indices) = CutawayMeshes.ball(2.4f, 0xFFC86B)
        val corners = ball.remaining() / CutawayMeshes.VERTEX_BYTES
        for (at in 0 until corners) {
            val p = StationCutaway.Point(ball.getFloat(at * 16), ball.getFloat(at * 16 + 4), ball.getFloat(at * 16 + 8))
            assertEquals(2.4f, p.length, 1e-4f)
        }
        for (at in 0 until indices.remaining() / 2) assertTrue(indices.getShort(at * 2) < corners)
    }
}
