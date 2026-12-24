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
        assertTrue(materialSource.contains("const float PATTERN_WRAP = 7488.0;"))
        assertEquals(7488f, Map3DShaderContract.PATTERN_WRAP)
        assertTrue(materialSource.contains("mod(wp.xz, PATTERN_WRAP)"))
        assertTrue(materialSource.contains("rippleSlope(wrappedXZ"))
        assertTrue(materialSource.contains("roadPoolAt(wrappedXZ)"))
        assertTrue(materialSource.contains("{ type : float4, name : horizonFade }"))
        assertTrue(materialSource.contains("{ type : float,  name : clayMode }"))
        assertTrue(Map3DShaderContract.HORIZON_FADE_INNER < Map3DShaderContract.HORIZON_FADE_OUTER)
        assertTrue(Map3DShaderContract.FOG_MAX_OPACITY_DAY <= Map3DShaderContract.FOG_MAX_OPACITY_NIGHT)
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
