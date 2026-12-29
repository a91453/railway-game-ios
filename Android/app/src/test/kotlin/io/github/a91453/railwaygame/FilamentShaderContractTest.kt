package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1702: the 3D material's source (`Android/materials/map3d_vertex.mat`),
 * its compiled asset (`map3d_vertex.filamat`) and [FilamentTaipeiController]'s
 * parameters agree. Rebuild the asset with Filament 1.82.0's `matc` whenever the
 * source changes (the command is in decision 1702).
 */
class FilamentShaderContractTest {
    private val materialSource: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText()
    }
    private val filamat: ByteArray by lazy {
        java.io.File(StringsAndWiringTestSources.mainDir(), "assets/materials/map3d_vertex.filamat").readBytes()
    }

    // The version chunk's payload: what the engine compares before it loads the package.
    private fun materialVersion(compiled: ByteArray): Int =
        (compiled[12].toInt() and 0xFF) or ((compiled[13].toInt() and 0xFF) shl 8)

    private fun surfaceConstant(name: String): Int? =
        Regex("""const int $name\s*=\s*(\d+);""").find(materialSource)?.groupValues?.get(1)?.toInt()

    @Test fun deadNightFactorIsGone() {
        assertFalse(materialSource.contains("nightFactor"))
        assertFalse(StringsAndWiringTestSources.source("FilamentMap3D.kt").contains("\"nightFactor\""))
    }

    @Test fun surfaceCodesMatchTheController() {
        assertEquals(Map3DShaderContract.SURF_TRAIN_GLASS, surfaceConstant("SURF_TRAIN_GLASS"))
        assertEquals(Map3DShaderContract.SURF_TRAIN_GLASS_LIT, surfaceConstant("SURF_TRAIN_GLASS_LIT"))
        assertEquals(Map3DShaderContract.SURF_ROAD_MARKING, surfaceConstant("SURF_ROAD_MARKING"))
        assertEquals(Map3DShaderContract.SURF_ICE, surfaceConstant("SURF_ICE"))
        // Every SURF_* code is its own: no two layers share a code.
        val codes = Regex("""const int SURF_\w+\s*=\s*(\d+);""").findAll(materialSource).map { it.groupValues[1] }.toList()
        assertEquals(18, codes.size)
        assertEquals(codes.size, codes.toSet().size)
    }

    @Test fun patternWrapHorizonFadeAndClayAreDeclared() {
        assertTrue(materialSource.contains("const highp float PATTERN_WRAP = 7488.0;"))
        assertEquals(7488f, Map3DShaderContract.PATTERN_WRAP)
        assertTrue(materialSource.contains("mod(userAt.xz, PATTERN_WRAP)"))
        assertTrue(materialSource.contains("rippleSlope(wrappedXZ"))
        assertTrue(materialSource.contains("roadPoolAt(wrappedXZ)"))
        assertTrue(materialSource.contains("{ type : float4, name : horizonFade }"))
        assertTrue(materialSource.contains("{ type : float,  name : clayMode }"))
        assertTrue(Map3DShaderContract.HORIZON_FADE_INNER < Map3DShaderContract.HORIZON_FADE_OUTER)
        assertTrue(Map3DShaderContract.FOG_MAX_OPACITY_DAY <= Map3DShaderContract.FOG_MAX_OPACITY_NIGHT)
    }

    // Decision 2380: Filament's world stands on the eye, so a place on the map is getUserWorldPosition(), in 32 bits.
    @Test fun placesOnTheMapAreNeverMeasuredFromTheEye() {
        val code = materialSource.replace(Regex("//[^\n]*"), "")
        for (old in listOf("""mod\(\s*wp\b""", """abs\(\s*wp\.xz""", """roadPoolAt\(\s*wp\b""", """rippleSlope\(\s*wp\b""")) {
            assertFalse(old, Regex(old).containsMatchIn(code))
        }
        for (line in listOf(
            "highp vec3 userAt = getUserWorldPosition();",
            "highp vec2 wrappedXZ = mod(userAt.xz, PATTERN_WRAP);",
            "highp vec4 builtLand = materialParams.edgeFade;",
            "highp vec2 fromMiddle = abs(userAt.xz - builtLand.xy);",
        )) assertEquals(line, 1, code.split(line).size - 1)
        // The same line in both packages: asked for once, outside every #if.
        assertEquals(1, Regex("""getUserWorldPosition\(\)""").findAll(code).count())
        assertTrue("abs(userAt.xz - builtLand.xy)" in withoutOwnAir(code.substringAfter("fragment {")))
        // What is measured from the eye, or from one pixel to the next, still is.
        for (line in listOf("fwidth(wp.xz)", "dFdx(wp.xz)", "dFdy(wp.xz)", "normalize(getWorldCameraPosition() - wp)")) {
            assertTrue(line, line in code)
        }
    }

    /** A parameter or a variable without a precision is 16 bits in a phone's fragment shader: 4 m steps from 4 km on. */
    @Test fun thePatternsReadPlacesIn32Bits() {
        for (head in listOf("vec2 rippleWave(highp vec2 bent,", "vec2 rippleSlope(highp vec2 p,", "float roadPoolAt(highp vec2 at) {")) {
            assertTrue(head, head in materialSource)
        }
        fun body(head: String) = materialSource.substringAfter(head).substringBefore("\n    }")
        val declared = mapOf(
            "vec2 rippleWave(" to listOf("vec2 runs"),
            "vec2 rippleSlope(" to listOf("float rippleStep", "float bend", "vec2 bent"),
            "float roadPoolAt(" to listOf("float cellsARepeat", "vec2 g", "vec2 cell", "float nearest", "vec2 c", "vec2 own", "vec2 off"),
        )
        for ((head, names) in declared) for (name in names) assertTrue("$head $name", "highp $name = " in body(head))
    }

    @Test fun controllerParametersAreAllDeclaredInTheMaterial() {
        val declared = Regex("""name\s*:\s*(\w+)\s*\}""").findAll(materialSource).map { it.groupValues[1] }.toSet()
        for (name in Map3DShaderContract.PARAMETERS) {
            assertTrue("material lacks parameter $name", name in declared)
        }
        val controller = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        val set = Regex("""setParameter\("(\w+)"""").findAll(controller).map { it.groupValues[1] }.toSet()
        assertEquals(Map3DShaderContract.PARAMETERS.toSet(), set)
    }

    // Decision 1982: the numbers of the track's rhythm are one in the material, here and in iOS.
    @Test fun theTracksRhythmIsIosDecision1966s() {
        val contract = Map3DShaderContract
        for (line in listOf(
            "{ type : float4, name : trackSpeed }",
            "const vec3 TRACK_BEAT_PERIODS = vec3(${contract.TRACK_BEAT_SLEEPERS}, ${contract.TRACK_BEAT_SLABS}, ${contract.TRACK_BEAT_RINGS});",
            "const float TRACK_BEAT_STRENGTH = ${contract.TRACK_BEAT_STRENGTH};",
            "const vec2 TRACK_BEAT_FADE = vec2(${contract.TRACK_BEAT_FADE_FROM}, ${contract.TRACK_BEAT_FADE_TO});",
            "const vec2 TRACK_SHUTTER_HOLDS = vec2(${contract.TRACK_SHUTTER_HOLDS_FROM}, ${contract.TRACK_SHUTTER_HOLDS_TO});",
            "const vec4 SLEEPER_HARMONICS = vec4(0.8, 0.2, 0.0, 0.0);",
            "const vec4 JOINT_HARMONICS = vec4(0.34, 0.28, 0.22, 0.16);",
            // The metres along a track in 32 bits: the default in a phone's fragment shader is 16.
            "highp vec2 uv = getUV0();",
            "highp vec2 duv = fwidth(uv);",
            "int beat = int(floor(meta.z * 255.0 + 0.5));",
            "beat > 0 && materialParams.trackSpeed.z > 0.0",
        )) assertTrue(line, materialSource.contains(line))
        // On the face's colour, before the night's light is laid on it.
        val beat = materialSource.indexOf("srgb *= trackBeat(")
        assertTrue(beat in 1 until materialSource.indexOf("vec3 lin = srgbToLinear(srgb);"))

        val sense = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DSpeedSense.swift").readText()
        fun swift(name: String) = Regex("(?:let|case) $name(?:: \\S+)? = (.+)").find(sense)!!.groupValues[1]
        assertEquals(contract.TRACK_BEAT_SLEEPERS, swift("sleepers").toFloat(), 0f)
        assertEquals(contract.TRACK_BEAT_SLABS, swift("slabs").toFloat(), 0f)
        assertEquals(contract.TRACK_BEAT_RINGS, swift("rings").toFloat(), 0f)
        assertEquals(contract.TRACK_BEAT_STRENGTH, swift("beatStrength").toFloat(), 0f)
        assertEquals(contract.TRACK_BEAT_RAIL_LEVEL, swift("lowCabBeat").toFloat(), 0f)
        assertEquals(contract.TRACK_BEAT_FAR, swift("farBeat").toFloat(), 0f)
        assertEquals("1 / 45", swift("shutter"))
        assertEquals(1f / 45f, contract.TRACK_SHUTTER_SECONDS, 0f)
        assertEquals("${contract.TRACK_SHUTTER_HOLDS_FROM}...${contract.TRACK_SHUTTER_HOLDS_TO}", swift("shutterHolds"))
        val metal = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/Map3D/Map3DShaders.metal").readText()
        for (line in listOf(
            "constant float2 trackBeatFade = {${contract.TRACK_BEAT_FADE_FROM}, ${contract.TRACK_BEAT_FADE_TO}};",
            "constant float4 sleeperHarmonics = {0.8, 0.2, 0.0, 0.0};",
            "constant float4 jointHarmonics = {0.34, 0.28, 0.22, 0.16};",
        )) assertTrue(line, metal.contains(line))
        // The mesh's marks, in the periods' order.
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        for (line in listOf("case sleepers = 1", "case slabs = 2", "case rings = 3")) assertTrue(line, scene.contains(line))
    }

    @Test fun litGlassGlowsAndCabGlassStaysDark() {
        assertTrue(materialSource.contains("const vec3 SALOON_LIN = vec3(1.0, 0.846873, 0.539479);"))
        assertTrue(materialSource.contains("emissive += pane * (1.3 * lights);"))
        assertTrue(materialSource.contains("material.emissive = vec4(emissive, 0.0);"))
        // The old warm glow on every train glass is gone.
        assertFalse(materialSource.contains("windowWarmLin * (0.45 * lights)"))
    }

    @Test fun compiledMaterialIsAFilamentPackageOfTheSameParameters() {
        assertTrue(filamat.size > 10_000)
        // Filament packages start with the material version chunk tag ("SREV_TAM").
        assertEquals("SREV_TAM", String(filamat.copyOfRange(0, 8), Charsets.US_ASCII))
        assertEquals(MATERIAL_VERSION, materialVersion(filamat))
        val text = String(filamat, Charsets.ISO_8859_1)
        assertTrue(text.contains("Map3DVertex"))
        for (name in Map3DShaderContract.PARAMETERS) {
            assertTrue("compiled material lacks parameter $name; rebuild it with matc", text.contains(name))
        }
        assertFalse("compiled material is stale (nightFactor); rebuild it with matc", text.contains("nightFactor"))
    }

    // Decision 2371: one source, two packages. Both are built by .github/workflows/android-materials.yml.
    private fun packaged(name: String): ByteArray {
        val file = java.io.File(StringsAndWiringTestSources.mainDir(), "assets/materials/$name.filamat")
        assertTrue("$name.filamat is not here yet: android-materials.yml builds it from map3d_vertex.mat", file.isFile)
        return file.readBytes()
    }

    /** The material's name, `MAT_NAME`'s payload up to its 0: one name is the other's beginning. */
    private fun materialName(compiled: ByteArray): String {
        val buffer = java.nio.ByteBuffer.wrap(compiled).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        while (buffer.remaining() >= 12) {
            val tag = String(ByteArray(8).also(buffer::get), Charsets.US_ASCII).reversed()
            val size = buffer.getInt()
            if (tag == "MAT_NAME") return String(ByteArray(size).also(buffer::get), Charsets.US_ASCII).substringBefore('\u0000')
            buffer.position(buffer.position() + size)
        }
        error("No name in the package")
    }

    @Test fun theAirPackageIsTheSameMaterialUnderItsOwnName() {
        assertEquals("materials/map3d_vertex_air.filamat", Scene3DAsset.AIR_MATERIAL_PATH)
        val air = packaged("map3d_vertex_air")
        assertEquals("SREV_TAM", String(air.copyOfRange(0, 8), Charsets.US_ASCII))
        assertEquals(MATERIAL_VERSION, materialVersion(air))
        assertEquals("Map3DVertexAir", materialName(air))
        assertEquals("Map3DVertex", materialName(filamat))
        // One controller sets both, so what one declares the other does.
        assertEquals(16, Map3DShaderContract.PARAMETERS.toSet().size)
        for ((name, compiled) in listOf("map3d_vertex" to filamat, "map3d_vertex_air" to air)) {
            val text = String(compiled, Charsets.ISO_8859_1)
            for (parameter in Map3DShaderContract.PARAMETERS) assertTrue("$name lacks $parameter; rebuild it with matc", parameter in text)
        }
    }

    @Test fun theSourceDeclaresOwnAirAndDefinesItsCodeOnlyForTheAirPackage() {
        for (line in listOf("name : Map3DVertex,", "postLightingBlending : transparent,", "{ type : float4, name : ownAir }")) {
            assertTrue(line, line in materialSource)
        }
        assertTrue("Google Filament 1.82.0" in materialSource)
        assertFalse("1.81.1" in materialSource)
        // Without the define nothing reads the parameter or writes what the light has no part in.
        val land = withoutOwnAir(materialSource.substringAfter("fragment {"))
        for (word in listOf("ownAir", "postLighting", "skyline", "MARK_MOUNTAIN", "MARK_SKYLINE", "viewFog", "getUserWorldFromWorldMatrix")) assertFalse(word, word in land)
        val air = materialSource.substringAfter("void material(inout MaterialInputs material) {")
        val prepared = air.indexOf("prepareMaterial(material);")
        assertTrue(prepared in 1 until air.indexOf("if (mark == MARK_MOUNTAIN) {"))
        assertEquals("one way out before the end, a mountain's", 1, Regex("""\breturn;""").findAll(air).count())
        assertTrue(air.indexOf("return;") in air.indexOf("MARK_MOUNTAIN") until air.indexOf("bool skyline"))
        assertTrue("srgbToLinear(getColor().rgb) * materialParams.ownAir.y, 1.0)" in air)
        // How high the eye is comes from the map, not from the shader's world, which stands on the eye.
        assertTrue("highp vec3 eyeOnMap = (getUserWorldFromWorldMatrix() * vec4(getWorldCameraPosition(), 1.0)).xyz;" in air)
        assertTrue("viewFog(eyeOnMap.y, ray.y, away)" in air)
    }

    /** What the land's own package is compiled from: every `#if defined(MAP3D_OWN_AIR)` left out, its `#else` kept. */
    private fun withoutOwnAir(source: String): String {
        val out = StringBuilder()
        var inside = false
        var kept = true
        for (line in source.lines()) when (line.trim()) {
            "#if defined(MAP3D_OWN_AIR)" -> { assertFalse(inside); inside = true; kept = false }
            "#else" -> { assertTrue(inside); kept = true }
            "#endif" -> { assertTrue(inside); inside = false; kept = true }
            else -> if (kept) out.appendLine(line)
        }
        assertFalse(inside)
        return out.toString()
    }

    @Test fun theAirMaterialMayBeMissing() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        for (line in listOf(
            "airMaterial = loadAirMaterial(context)",
            "if (Map3DShaderContract.PARAMETERS.all(made::hasParameter)) made else null",
            "of = airMaterial ?: material",
            "val air = airMaterial ?: return null",
            "val drawsMountains: Boolean get() = airMaterial != null",
            "if (landReadsAir || inst.material === airMaterial) inst.setParameter(\"ownAir\", visibility, sky, mostFog, clay)",
            "if (airMaterial != null) return applyHorizonAndClay(inst)",
        )) assertTrue(line, line in map)
        // What is marked is drawn with the material that knows the mark, or not marked.
        assertEquals(3, Regex("""Map3DSkylineBeaconsEngine\.mark\(""").findAll(map).count())
        assertEquals(3, Regex("""if \((?:beacon != null && )?airMaterial != null\) (?:for \(part in apart\.parts\) )?Map3DSkylineBeaconsEngine\.mark\(""").findAll(map).count())
    }

    // Decision 1853: the station cutaway's material, its compiled asset and its renderer agree.
    private val cutawaySource: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_cutaway.mat").readText()
    }

    @Test fun theCutawayMaterialIsUnlitGlassWithAClipPlane() {
        for (line in listOf(
            "shadingModel : unlit,", "blending : transparent,", "depthWrite : false,", "culling : none,",
            "{ type : float4, name : ${CutawayShaderContract.CLIP_PLANE}, precision : high }",
        )) assertTrue(line, cutawaySource.contains(line))
        // What lies before the plane is dropped (ClipPlane.vector), and the colour is premultiplied by its alpha.
        assertTrue(cutawaySource.contains("dot(materialParams.clipPlane, vec4(at, 1.0)) < 0.0"))
        assertTrue(cutawaySource.contains("discard;"))
        assertTrue(cutawaySource.contains("srgbToLinear(colour.rgb) * colour.a, colour.a"))
        assertEquals(listOf(0f, 0f, 0f, 1f), CutawayShaderContract.NO_CUT.toList())
    }

    @Test fun theCutawayAssetIsBuiltFromItsSource() {
        val compiled = java.io.File(StringsAndWiringTestSources.mainDir(), "assets/${CutawayShaderContract.MATERIAL_PATH}")
            .readBytes()
        assertEquals(MATERIAL_VERSION, materialVersion(compiled))
        val text = compiled.toString(Charsets.ISO_8859_1)
        assertTrue(text.contains("Map3DCutaway"))
        assertTrue(text.contains(CutawayShaderContract.CLIP_PLANE))
    }

    @Test fun theCutawayRendererOrdersAndClipsItself_andTheMapStandsStill() {
        val renderer = StringsAndWiringTestSources.source("StationCutawayRenderer.kt")
        for (line in listOf(
            ".globalBlendOrderEnabled(0, true)", "setBlendOrderAt(instance, 0, command.blendOrder)",
            "setPriority(instance, command.priority)", "setDepthWrite(writesDepth)",
            "setDepthCulling(false)", "ValueAnimator.areAnimatorsEnabled()",
        )) assertTrue(line, renderer.contains(line))
        val set = Regex("""setParameter\((\S+?),""").findAll(renderer).map { it.groupValues[1] }.toSet()
        assertEquals(setOf("CutawayShaderContract.CLIP_PLANE"), set)
        assertTrue(StringsAndWiringTestSources.source("GameScreen.kt").contains("suspended = stationCutawayOpen || networkOverviewFull,"))
    }

    private companion object {
        /** filament-android 1.82.0's: the engine refuses a package of another material version (decision 1875). */
        const val MATERIAL_VERSION = 82
    }
}
