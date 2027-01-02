package io.github.a91453.railwaygame

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2592 (AUD-06 + AUD-09): guards Filament surface lifecycle callbacks,
 * swapChain flush ordering, lazy nullable `boardWork` teardown, and road polygon
 * offset wiring across `FilamentMap3D.kt`, `StationCutawayRenderer.kt`,
 * `TrainBoardLayer.kt`, and `NightStreets3D.kt`.
 */
class FilamentLifecycleSafetyTest {
    private fun surfaceBlock(source: String, fileName: String): String {
        val marker = "uiHelper.renderCallback = object : UiHelper.RendererCallback {"
        val start = source.indexOf(marker)
        assertTrue("$fileName must define UiHelper.RendererCallback", start >= 0)
        val end = source.indexOf("uiHelper.attachTo(surfaceView)", start)
        assertTrue("$fileName must attach uiHelper after callback", end > start)
        return source.substring(start, end)
    }

    private fun callbackBody(block: String, methodName: String): String {
        val start = block.indexOf("override fun $methodName(")
        assertTrue("missing callback $methodName", start >= 0)
        val next = block.indexOf("override fun ", start + 1)
        return if (next > start) block.substring(start, next) else block.substring(start)
    }

    @Test
    fun rendererCallbacksGuardDestroyedAndFlushSwapChainOnNativeWindowChange() {
        for (fileName in listOf("FilamentMap3D.kt", "StationCutawayRenderer.kt")) {
            val source = StringsAndWiringTestSources.source(fileName)
            assertFalse("$fileName must not use !!", source.contains("!!"))

            val block = surfaceBlock(source, fileName)
            for (method in listOf("onNativeWindowChanged", "onDetachedFromSurface", "onResized")) {
                val body = callbackBody(block, method)
                val firstStmt = body.substringAfter("{").trimStart()
                assertTrue(
                    "$fileName::$method must guard `if (destroyed) return` at entry",
                    firstStmt.startsWith("if (destroyed) return"),
                )
            }

            val nativeChanged = callbackBody(block, "onNativeWindowChanged")
            val destroyIdx = nativeChanged.indexOf("engine.destroySwapChain(")
            val flushIdx = nativeChanged.indexOf("engine.flushAndWait()")
            val createIdx = nativeChanged.indexOf("engine.createSwapChain(")
            assertTrue("$fileName::onNativeWindowChanged must destroy old swapChain", destroyIdx >= 0)
            assertTrue(
                "$fileName::onNativeWindowChanged must call engine.flushAndWait() after destroying old swapChain and before creating new one",
                flushIdx in (destroyIdx + 1) until createIdx,
            )

            // destroy() sets destroyed = true before uiHelper.detach(), so destroy() must flush swapChain itself.
            val destroyBody = source.substringAfter("fun destroy() {").substringBefore("engine.destroy()")
            assertTrue("$fileName::destroy must flush swapChain before engine.destroy()", destroyBody.contains("engine.flushAndWait()"))
        }
    }

    @Test
    fun boardWorkIsLazyNullableAndGuardsDestroyShutdownRace() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("boardWork must be a nullable var field", map.contains("private var boardWork: ExecutorService? = null"))
        assertFalse("boardWork must not use `by lazy` (which spawns a pool during destroy)", map.contains("private val boardWork: ExecutorService by lazy"))
        assertTrue("destroy() must only shut down boardWork if created", map.contains("boardWork?.shutdownNow()"))
        assertFalse("destroy() must not force-initialize boardWork", map.contains("boardWork.shutdownNow()"))

        val measureSigns = map.substringAfter("private fun measureSigns(").substringBefore("private fun submitBoardWork(")
        assertTrue("measureSigns must check destroyed before submitting work", measureSigns.contains("if (destroyed) return"))

        val submit = map.substringAfter("private fun submitBoardWork(").substringBefore("fun loadTrainBoardLetters(")
        assertTrue("submitBoardWork must check destroyed", submit.contains("if (destroyed) return"))
        assertTrue("submitBoardWork must catch RejectedExecutionException", submit.contains("catch (_: RejectedExecutionException)"))

        val layer = StringsAndWiringTestSources.source("TrainBoardLayer.kt")
        assertFalse("TrainBoardLayer must not use !!", layer.contains("!!"))
        assertTrue("TrainBoardLayer.ask must catch RejectedExecutionException", layer.contains("catch (_: RejectedExecutionException)"))
    }

    @Test
    fun matRoadSetsConservativeNegativePolygonOffset() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        val matRoadInit = map.substringAfter("matRoad = initMaterialInstance(").substringBefore("matTrain = initMaterialInstance(")
        assertTrue(
            "matRoad creation must apply setPolygonOffset with NightStreets3D constants",
            matRoadInit.contains("setPolygonOffset(NightStreets3D.ROAD_POLYGON_OFFSET_SLOPE, NightStreets3D.ROAD_POLYGON_OFFSET_CONSTANT)"),
        )
    }
}
