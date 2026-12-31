package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Base64

/** Decision 2376: the letters as they are packed into the APK, and the meshes made of them. */
class TrainBoardGlyphFileTest {
    companion object {
        private val build = StringsAndWiringTestSources.mainDir().absoluteFile.parentFile!!.parentFile!!.resolve("build/generated/boardGlyphs")
        private val packed by lazy { build.resolve(TrainBoardGlyphFile.ASSET).readBytes() }

        /** The letters the app itself reads. */
        internal val glyphs by lazy { checkNotNull(TrainBoardGlyphFile.decode(packed)) }

        internal val ios: List<List<String>> by lazy {
            checkNotNull(TrainBoardGlyphFileTest::class.java.classLoader?.getResource("train_board_ios.txt")).readText()
                .split("\n").filter { it.isNotEmpty() }.map { it.split("\t") }
        }

        private fun digest(bytes: ByteArray): String {
            var hash = 0xCBF29CE484222325uL
            for (byte in bytes) hash = (hash xor byte.toUByte().toULong()) * 0x100000001B3uL
            return hash.toString(16).padStart(16, '0')
        }

        /** The dots [mesh] covers, put on a sign's own [Map3DTrainBoardText.COLUMNS] by 16, each told by its middle. */
        private fun dots(mesh: PackedMesh3D, width: Int): ByteArray {
            val out = ByteArray(Map3DTrainBoardText.COLUMNS * Map3DTrainBoardText.ROWS)
            val vertices = mesh.vertices.slice().order(ByteOrder.nativeOrder())
            val left = (Map3DTrainBoardText.COLUMNS - width) / 2
            for (quad in 0 until mesh.vertexCount / 4) {
                fun at(corner: Int, axis: Int) = vertices.getFloat((quad * 4 + corner) * 36 + axis * 4)
                for (y in 0 until 16) for (x in 0 until width) {
                    val px = x + 0.5f - width / 2f
                    val py = 8 - (y + 0.5f)
                    if (px > at(0, 0) && px < at(2, 0) && py > at(0, 1) && py < at(2, 1)) out[y * Map3DTrainBoardText.COLUMNS + left + x] = -1
                }
            }
            return out
        }
    }

    @Test
    fun theApksLettersAreTheStationBoardsByteForByte() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DBoardGlyphsData.swift").readText()
        val own = Base64.getMimeDecoder().decode(source.substringAfter("\"\"\"").substringBefore("\"\"\""))
        assertArrayEquals(own, packed.copyOfRange(12, packed.size))
        assertEquals(Regex("""// (\d+) glyphs""").find(source)!!.groupValues[1].toInt(), glyphs.count)
    }

    /** Every text iOS wrote down, by the bytes in the APK, as a picture and as the mesh that is drawn. */
    @Test
    fun everyDotOfTheApksLettersIsIosOwn() {
        val text = Map3DTrainBoardText(glyphs)
        val rows = ios.filter { it[0] == "T" }
        assertTrue(rows.size > 5)
        var drawn = 0
        for (row in rows) {
            val bitmap = text.bitmap(row[1])
            assertEquals(row[1], row[2].toInt(), text.width(row[1]))
            assertEquals(row[1], row[3], digest(bitmap))
            val line = glyphs.layout(row[1])
            if (Map3DTrainBoardText.runs(line.width) || line.rectangles.isEmpty()) continue
            assertArrayEquals(row[1], bitmap, dots(TrainBoardMesh.letters(line), line.width))
            drawn += 1
        }
        assertTrue("$drawn", drawn > 5)
    }

    @Test
    fun aFileThatIsNotOneIsNotRead() {
        assertNull(TrainBoardGlyphFile.decode(ByteArray(0)))
        assertNull(TrainBoardGlyphFile.decode(packed.copyOf(8)))
        assertNull("cut short", TrainBoardGlyphFile.decode(packed.copyOf(packed.size - 1)))
        for (at in listOf(0, 4, 6)) assertNull("byte $at", TrainBoardGlyphFile.decode(packed.copyOf().also { it[at] = (it[at] + 1).toByte() }))
    }

    /** The build stops rather than pack letters that are not whole. */
    @Test
    fun theBuildRefusesWrongLetters() {
        val tool = StringsAndWiringTestSources.repositoryFile("Android/glyphs/pack_board_glyphs.py")
        val folder = File.createTempFile("glyphs", "").also { it.delete() }.apply { mkdirs() }
        try {
            fun pack(source: File): Int = ProcessBuilder("python3", "-I", tool.path, source.path, folder.resolve("out.bin").path)
                .redirectErrorStream(true).start().run { inputStream.bufferedReader().use { reader -> reader.forEachLine { } }; waitFor() }
            val good = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DBoardGlyphsData.swift")
            assertEquals(0, pack(good))
            assertArrayEquals(packed, folder.resolve("out.bin").readBytes())
            val text = good.readText()
            val start = text.indexOf("\"\"\"") + 4
            val wrong = mapOf(
                "none" to "let nothing = 0\n",
                "cut" to text.replaceRange(start, start + 400, ""),
                "miscounted" to text.replace(Regex("""// (\d+) glyphs"""), "// 7 glyphs"),
            )
            for ((name, source) in wrong) assertNotEquals(name, 0, pack(folder.resolve("$name.swift").apply { writeText(source) }))
        } finally {
            folder.deleteRecursively()
        }
    }

    /** 36 bytes a vertex as `buildVertexBuffer` reads them, opaque, glowing, amber, and facing the reader. */
    @Test
    fun aSignsMeshesAreInTheMapsOwnVertices() {
        assertEquals(GameCoreNative.VERTEX_3D_BYTES, Scene3DAsset.VERTEX_STRIDE_BYTES)
        for (mesh in listOf(TrainBoardMesh.box(), TrainBoardMesh.letters(glyphs.layout("台北 Taipei")))) {
            val vertices: ByteBuffer = mesh.vertices.slice().order(ByteOrder.nativeOrder())
            val indices = mesh.indices.slice().order(ByteOrder.nativeOrder())
            assertEquals(mesh.vertexCount * 36, vertices.remaining())
            assertEquals(mesh.indexCount * 4, indices.remaining())
            for (vertex in 0 until mesh.vertexCount) {
                assertEquals(0xFF.toByte(), vertices.get(vertex * 36 + Scene3DAsset.VERTEX_ALPHA_AT))
                assertEquals(Map3DShaderContract.SURF_GLOWING, vertices.getInt(vertex * 36 + 32))
            }
            assertEquals(listOf(0xFF, 0xA0, 0x00), (20..22).map { vertices.get(it).toInt() and 0xFF })
            for (triangle in 0 until mesh.indexCount / 3) {
                val p = List(3) { n -> List(3) { axis -> vertices.getFloat(indices.getInt((triangle * 3 + n) * 4) * 36 + axis * 4) } }
                val at = indices.getInt(triangle * 12) * 36 + 12
                val (x, y, w) = listOf(0, 2, 6).map { vertices.getShort(at + it) / 32_767f }
                val normal = listOf(2 * w * y, -2 * w * x, 1 - 2 * (x * x + y * y))
                fun e(n: Int, axis: Int) = p[n][axis] - p[0][axis]
                val cross = listOf(e(1, 1) * e(2, 2) - e(1, 2) * e(2, 1), e(1, 2) * e(2, 0) - e(1, 0) * e(2, 2), e(1, 0) * e(2, 1) - e(1, 1) * e(2, 0))
                assertTrue("${mesh.name} $triangle is seen from its own side", cross.zip(normal).sumOf { (a, b) -> (a * b).toDouble() } > 0)
            }
        }
        val material = StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText()
        // What a sign's brightness rests on (`TrainBoardHand`).
        for (line in listOf(
            "const int SURF_GLOWING            = ${Map3DShaderContract.SURF_GLOWING};", "emissive += lin * (1.3 * lights);",
            "lin *= mix(materialParams.colourGrade.rgb, vec3(1.0), kept * 0.45);", "material.emissive = vec4(emissive, 0.0);",
        )) assertTrue(line, line in material)
    }
}
