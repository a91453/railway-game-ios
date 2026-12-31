package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DSkylineBeaconsEngine as Beacons
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2371: the sums `Android/materials/map3d_vertex.mat` shares with iOS's
 * `Map3DShaders.metal`, and the marks in the vertices by which it knows whose air to
 * work out. No test here runs a shader: the two sources are compared word for word,
 * and the same sums are done in 32 bits with the numbers each source holds.
 */
class Map3DOwnAirShaderTest {
    private val material by lazy { StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText() }
    private val metal by lazy { StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/Map3D/Map3DShaders.metal").readText() }

    // region The two sources

    /** The body of the function that begins with [head], without its remarks and its spaces. */
    private fun body(source: String, head: String): String {
        assertEquals(head, 1, source.split(head).size - 1)
        var at = source.indexOf(head) + head.length
        val from = at
        var depth = 1
        while (depth > 0) when (source[at++]) {
            '{' -> depth += 1
            '}' -> depth -= 1
        }
        return source.substring(from, at - 1).replace(Regex("//[^\n]*"), "").replace(Regex("\\bhighp\\b"), "").replace(Regex("\\s+"), "")
    }

    private fun glsl(metalBody: String) = metalBody.replace("float2", "vec2").replace("float3", "vec3")

    /** The numbers of [name] = {…} or vec4(…) or alone. */
    private fun numbers(source: String, name: String): List<Float> {
        val line = Regex("(?:const|constant) [\\w ]*\\b$name = ([^;]+);").find(source)
        assertNotNull(name, line)
        return line!!.groupValues[1].substringAfter('(').substringAfter('{').trimEnd(')', '}').split(",").map { it.trim().toFloat() }
    }

    @Test fun theHashAndTheRoadsPoolsAreIosWordForWord() {
        assertEquals(glsl(body(metal, "float hash12(float2 p) {")), body(material, "float hash12(vec2 p) {"))
        assertEquals(numbers(metal, "roadPoolCut"), numbers(material, "ROAD_POOL_CUT"))
        assertEquals(listOf(0.005842f), numbers(material, "ROAD_POOL_CUT"))
        val pool = numbers(metal, "roadPool")
        assertEquals(listOf(0.08f, 1.6f, 28f), pool)
        assertEquals(listOf(24f), numbers(metal, "roadPoolCell"))
        assertEquals(numbers(metal, "patternWrap"), numbers(material, "PATTERN_WRAP"))
        val ios = glsl(body(metal, "float map3dRoadPool(float2 at) {"))
            .replace("vec2g=at/roadPoolCell,cell=floor(g-0.5);", "vec2g=at/24.0;vec2cell=floor(g-0.5);")
            .replace("map3dWrappedCell(c,patternWrap/roadPoolCell)", "c-cellsARepeat*floor(c/cellsARepeat)")
            .replace("(roadPoolCell*roadPoolCell)", "576.0").replace("roadPoolCut", "ROAD_POOL_CUT")
            .replace("roadPool.x", "0.08").replace("roadPool.y", "1.6").replace("roadPool.z", "28.0")
        val android = body(material, "float roadPoolAt(highp vec2 at) {")
        assertEquals("constfloatcellsARepeat=PATTERN_WRAP/24.0;$ios", android)
        assertTrue("for(inti=0;i<=1;i++){for(intj=0;j<=1;j++){" in android)
    }

    @Test fun theSkylinesAirIsIosWordForWord() {
        assertEquals(numbers(metal, "skylineAir"), numbers(material, "SKYLINE_AIR"))
        assertEquals(numbers(metal, "skylineFoot"), numbers(material, "SKYLINE_FOOT"))
        assertEquals(listOf(Beacons.CLEAR_TO, Beacons.AIR_SCALE, Beacons.FADES_FROM, Beacons.FARTHEST), numbers(material, "SKYLINE_AIR"))
        assertEquals(listOf(Beacons.MIST_SLOPE, Beacons.OWN_AIR_FROM, Beacons.OWN_AIR_WHOLE), numbers(material, "SKYLINE_FOOT"))
        val ios = body(metal, "static inline float map3dSkylineFog(float land, float far, float rayY, float visibility) {")
            .replace(Regex("\\bfar\\b"), "away").replace("skylineAir", "SKYLINE_AIR").replace("skylineFoot", "SKYLINE_FOOT")
            .replace("floatseen=far/visibility", "floatseen=away/visibility")
        assertEquals(ios, body(material, "float skylineFog(float land, highp float away, highp float rayY, highp float visibility) {"))
        val fog = Map3DShaderContract
        assertEquals(listOf(fog.FOG_DISTANCE, fog.FOG_DENSITY, fog.FOG_HEIGHT, fog.FOG_HEIGHT_FALLOFF), numbers(material, "VIEW_FOG"))
        assertTrue("const int MARK_MOUNTAIN = ${Map3DHorizonRingsEngine.MARKER};" in material)
        assertTrue("const int MARK_SKYLINE = ${Beacons.MARK};" in material)
    }

    // endregion
    // region The roads' pools of light, in numbers

    private fun fract(x: Float) = x - floor(x)

    private fun hash12(x: Float, y: Float): Float {
        var a = fract(x * 0.1031f)
        var b = fract(y * 0.1031f)
        var c = a
        val more = a * (b + 33.33f) + b * (c + 33.33f) + c * (a + 33.33f)
        a += more
        b += more
        c += more
        return fract((a + b) * c)
    }

    /** `roadPoolAt` over the squares [around], [back] of a square back, less [cut], with [spread] and the pool's numbers. */
    private fun pool(x: Float, z: Float, around: IntRange, back: Float, cut: Float, numbers: List<Float>, cell: Float, wrap: Float): Float {
        val cells = wrap / cell
        val gx = x / cell
        val gz = z / cell
        var nearest = 1e30f
        for (i in around) for (j in around) {
            val cx = floor(gx - back) + i
            val cz = floor(gz - back) + j
            val ownX = cx - cells * floor(cx / cells)
            val ownZ = cz - cells * floor(cz / cells)
            // As the shaders have it: hash12(own + 3.1) is of both, 3.1 on each.
            val offX = gx - (cx + hash12(ownX + 3.1f, ownZ + 3.1f))
            val offZ = gz - (cz + hash12(ownX + 7.7f, ownZ + 7.7f))
            nearest = min(nearest, offX * offX + offZ * offZ)
        }
        return numbers[0] + numbers[1] * max(exp(-nearest * (cell * cell) / numbers[2]) - cut, 0f)
    }

    private fun android(x: Float, z: Float) =
        pool(x, z, 0..1, 0.5f, numbers(material, "ROAD_POOL_CUT")[0], listOf(0.08f, 1.6f, 28f), 24f, numbers(material, "PATTERN_WRAP")[0])

    private fun ios(x: Float, z: Float) = pool(
        x, z, 0..1, 0.5f, numbers(metal, "roadPoolCut")[0], numbers(metal, "roadPool"), numbers(metal, "roadPoolCell")[0], numbers(metal, "patternWrap")[0],
    )

    /** What Android drew before decision 2371: the nine squares round it, with nothing cut off. */
    private fun before(x: Float, z: Float) = pool(x, z, -1..1, 0f, 0f, listOf(0.08f, 1.6f, 28f), 24f, 7_488f)

    @Test fun ninePlacesUnderTheStreetLights() {
        for ((x, z) in listOf(
            0f to 0f, 12f to 12f, 23.9f to 0.1f, 137.25f to 402.5f, -5f to -17f, -1_203.4f to 88.8f,
            // Each side of where the pattern repeats.
            7_487.9f to 100f, 7_488f to 7_488f, 7_500f to -7_488f,
        )) {
            assertEquals("$x, $z", ios(x, z), android(x, z), 1e-6f)
            assertEquals("$x, $z: as it was", before(x, z), android(x, z), 0.0094f)
        }
        // One repeat on, the same light.
        for ((x, z) in listOf(5f to 9f, 60f to 700f)) assertEquals(android(x, z), android(x + 7_488f, z - 7_488f), 2e-3f)
    }

    @Test fun overAWholeBlockNoPoolIsLost() {
        var most = 0f
        var brightest = 0f
        for (base in listOf(0f, 7_452f)) for (a in 0 until 288) for (b in 0 until 288) {
            val x = base + a / 4f
            val z = base + b / 4f
            most = max(most, abs(before(x, z) - android(x, z)))
            brightest = max(brightest, android(x, z))
        }
        println("Road pools: 4 squares for 9, at most $most of $brightest apart")
        assertTrue("$most", most <= 0.0094f)
        assertTrue("$brightest", brightest > 1.5f)
    }

    // endregion
    // region The skyline's air, in numbers

    private fun smoothstep(low: Float, high: Float, x: Float): Float {
        val t = ((x - low) / (high - low)).coerceIn(0f, 1f)
        return t * t * (3 - 2 * t)
    }

    /** The material's `skylineFog`, line by line, with the numbers in it. */
    private fun skylineFog(land: Float, away: Float, rayY: Float, visibility: Float): Float {
        val air = numbers(material, "SKYLINE_AIR")
        val foot = numbers(material, "SKYLINE_FOOT")
        if (visibility <= 0f) return land
        val seen = away / visibility
        var clear = exp(-max(seen - air[0], 0f) / air[1]) * (1 - smoothstep(air[2], air[3], seen))
        clear *= 1 - smoothstep(0f, foot[0], -rayY)
        return land - max(land - (1 - clear), 0f) * smoothstep(foot[1], foot[2], away)
    }

    /** The material's `viewFog`, line by line. */
    private fun viewFog(eyeHeight: Float, up: Float, away: Float, most: Float): Float {
        val fog = numbers(material, "VIEW_FOG")
        val fall = fog[3] * up
        val atEye = -fog[3] * (eyeHeight - fog[2])
        var thick = fog[1] * exp(atEye)
        if (abs(fall) > 0.00125f) thick = (thick - fog[1] * exp(atEye - fall)) / fall
        return min(1 - exp(-thick * max(away - fog[0], 0f)), most)
    }

    @Test fun thirtyThreeRaysThroughTheAirAreIos() {
        val rows = Map3DSkylineBeaconsEngineTest().goldenAir
        assertEquals(33, rows.size)
        for ((row, values) in rows.withIndex()) {
            assertEquals("$row", values[5], skylineFog(0.95f, values[0], values[1], Beacons.visibility(values[2])), 1e-4f)
        }
    }

    @Test fun theViewsFogIsFilaments() {
        assertTrue("getUserWorldFromWorldMatrix()" in material)
        for (eye in listOf(2f, 60f, 140f, 900f, 2_500f)) for (up in listOf(-2_400f, -300f, -1f, -0.1f, 0f, 0.1f, 200f, 900f)) for (away in listOf(500f, 2_400f, 6_000f, 11_500f)) {
            val here = viewFog(eye, up, away, 0.96f)
            assertEquals("$eye $up $away", here, Beacons.viewFog(eye, up, away, 0.96f), 1e-6f)
            assertTrue("$eye $up $away: $here", here in 0f..0.96f)
            // Summed bit by bit along the ray, as the closed sum stands for it.
            val fog = numbers(material, "VIEW_FOG").map { it.toDouble() }
            val steps = 2_000
            val thick = (0 until steps).sumOf { fog[1] * exp(-fog[3] * (eye + up * (it + 0.5) / steps - fog[2])) } / steps
            assertEquals("$eye $up $away", min(1 - exp(-thick * max(away - fog[0], 0.0)), 0.96), here.toDouble(), 1e-3)
        }
        // Filament leaves out the thinning of a nearly level ray: a step no eye sees.
        assertEquals(viewFog(60f, 0.1562f, 8_000f, 1f), viewFog(60f, 0.1563f, 8_000f, 1f), 5e-4f)
    }

    /**
     * Why a landmark is given the land's real edge, not none (`edgeFade.z` of 0): seen from high up, over the
     * haze, only the land's own fades take it, and without its edge a far tower stands where there is no land.
     */
    @Test fun aFarLandmarkGoesWithTheLandsEdge() {
        val eye = 1_300f
        val metres = 9_500f
        val up = 250f - eye
        val slope = up / metres
        fun air(reach: Float): Float {
            val land = Beacons.Land(0.0, 0.0, reach, 2_600f, 6_200f, pitchBoost = 0f, fogMaxOpacity = 0.92f)
            return skylineFog(Beacons.landFog(land, 0.0, -metres.toDouble(), metres, metres, up, eye), metres, slope, 1f)
        }
        assertEquals("gone with the land", 1f, air(Map3DEdgeFade.BUILT_REACH), 1e-5f)
        assertTrue("it would hang there: ${air(0f)}", air(0f) < 0.95f)
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("if (airMaterial != null) return applyHorizonAndClay(inst)" in map)
    }

    // endregion
    // region The marks

    private fun assertUnmarked(name: String, vertices: ByteBuffer) {
        val stride = Scene3DAsset.VERTEX_STRIDE_BYTES
        val count = vertices.limit() / stride
        assertTrue(name, count > 0 && vertices.limit() % stride == 0)
        for (vertex in 0 until count) {
            val alpha = vertices.get(vertex * stride + Scene3DAsset.VERTEX_ALPHA_AT).toInt() and 0xFF
            assertEquals("$name, vertex $vertex", 255, alpha)
        }
    }

    private fun built(path: String): ByteArray {
        val file = StringsAndWiringTestSources.mainDir().absoluteFile.parentFile!!.parentFile!!.resolve("build/generated/$path")
        assertTrue("$path is made by the build", file.isFile)
        return file.readBytes()
    }

    @Test fun nothingButAMountainOrALandmarkCarriesAMark() {
        assertEquals("the last byte of the colour", 3 * 4 + 4 * 2 + 3, Scene3DAsset.VERTEX_ALPHA_AT)
        val pack = Scene3DAsset.loadPack(File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}"))
        assertTrue(pack.isNotEmpty())
        for ((name, mesh) in pack) assertUnmarked(name, mesh.vertices)
        assertUnmarked("sleigh", checkNotNull(SantaSleighMesh.decode(built("santaSleigh/${SantaSleighMesh.ASSET}"))).vertices)
        val street = checkNotNull(StreetVehicleMeshes.decode(built("streetVehicles/${StreetVehicleMeshes.ASSET}")))
        for (index in 0 until Map3DStreetLifeEngine.MESHES) assertUnmarked("street $index", street.mesh(index, street.paintOf(index, 0x336699)).vertices)
        assertUnmarked("flow posts", FlowPostMesh.build().vertices)
    }

    /** Every other place that packs a vertex's colour, GameCore's land and the packs' among them, writes 255. */
    @Test fun everyPackedColourIsWhole() {
        val kotlin = "0xFF shl 24"
        for (file in listOf("PlatformScreenDoors3D.kt", "NewYearFireworkScene3DBatch.kt", "RailTracks3D.kt", "SantaSleighMesh.kt")) {
            val source = StringsAndWiringTestSources.source(file)
            assertTrue(file, kotlin in source)
            assertEquals(file, Regex("shl 24").findAll(source).count(), source.split(kotlin).size - 1)
        }
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        assertTrue("return r | (g << 8) | (b << 16) | 0xFF00_0000" in scene)
        // In the map's own file, only the two marks.
        assertEquals(setOf(253, 254), setOf(Map3DHorizonRingsEngine.MARKER, Beacons.MARK))
    }

    @Test fun onlyTheLandmarksOwnTrianglesAreMarked() {
        val mesh = Scene3DAsset.loadPack(File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")).getValue("taipei_landmarks")
        val before = ByteArray(mesh.vertices.limit()) { mesh.vertices.get(it) }
        val apart = Beacons.bundled(mesh)
        for (part in apart.parts) Beacons.mark(mesh, part.run)
        fun alphas(run: Beacons.Run) = (run.offset until run.offset + run.count).map {
            mesh.vertices.get(mesh.indices.getInt(it * 4) * Scene3DAsset.VERTEX_STRIDE_BYTES + Scene3DAsset.VERTEX_ALPHA_AT).toInt() and 0xFF
        }.toSet()
        for (part in apart.parts) assertEquals(part.beacon.id, setOf(254), alphas(part.run))
        for (run in apart.rest) assertEquals(setOf(255), alphas(run))
        // Nothing else of it is touched.
        for (at in before.indices) if (at % 36 != Scene3DAsset.VERTEX_ALPHA_AT) assertEquals(before[at], mesh.vertices.get(at))
    }

    @Test fun aWallsColourIsItsUprightFaces() {
        val vertices = ByteBuffer.allocateDirect(6 * 36).order(ByteOrder.nativeOrder())
        fun corner(x: Float, y: Float, z: Float, colour: Int) {
            vertices.putFloat(x).putFloat(y).putFloat(z).putLong(0).putInt(colour).putLong(0).putInt(0)
        }
        val wall = (0xFF shl 24) or 0x0000FF
        val roof = (0xFF shl 24) or 0xFF0000
        corner(0f, 0f, 0f, wall); corner(10f, 0f, 0f, wall); corner(0f, 10f, 0f, wall)
        corner(0f, 10f, 0f, roof); corner(90f, 10f, 0f, roof); corner(0f, 10f, 90f, roof)
        vertices.flip()
        val indices = ByteBuffer.allocateDirect(24).order(ByteOrder.nativeOrder())
        for (index in 0 until 6) indices.putInt(index)
        indices.flip()
        val mesh = PackedMesh3D("walls", 6, 6, 0f, 0f, 0f, 90f, 10f, 90f, vertices, indices)
        assertEquals(Map3DHorizonTriple(1.0, 0.0, 0.0), Beacons.wallColour(mesh))
        assertEquals("no wall at all", Map3DHorizonTriple(0.5, 0.5, 0.5), Beacons.wallColour(mesh, Beacons.Run(3, 3)))
        assertEquals("nothing", Map3DHorizonTriple(0.5, 0.5, 0.5), Beacons.wallColour(mesh, Beacons.Run(0, 0)))
    }

    // endregion
}
