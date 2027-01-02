package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.StringsAndWiringTestSources.source
import io.github.a91453.railwaygame.ui.components.photoLightTitle
import io.github.a91453.railwaygame.ui.components.photoTipTakesTheRows
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** Decision 2325: where the photo mode's button stands, how it is left, its words, and that the map and the screen use it. */
class PhotoModeWiringTest {
    // Where the button stands

    private data class Box(val name: String, val left: Dp, val top: Dp, val right: Dp, val bottom: Dp) {
        fun meets(o: Box) = left < o.right && o.left < right && top < o.bottom && o.top < bottom
    }

    private data class Window(
        val width: Dp, val height: Dp, val scale: Float = 1f, val follows: Boolean = false,
        val fold: FoldPostureInfo = FoldPostureInfo(), val rtl: Boolean = false,
    ) {
        val mode = resolveHudLayoutMode(width, height, scale)
    }

    private fun place(w: Window, panel: HudPanel = HudPanel.NONE) =
        resolvePhotoEntryPlacement(w.mode, panel, w.follows, w.width, w.height, w.scale, w.fold, w.rtl)

    private fun boxOf(w: Window, p: PhotoEntryPlacement): Box {
        val top = if (p.fromBottom) w.height - p.verticalMargin - 48.dp else p.verticalMargin
        return Box("photo mode", p.startMargin, top, p.startMargin + 48.dp, top + 48.dp)
    }

    /** What else is drawn round the map, from the start edge. */
    private fun hud(w: Window, panel: HudPanel): List<Box> {
        val top = topHudReserveDp(w.mode, resolveNarrowTopHudLayout(w.width, w.scale), w.width.value, w.scale).dp
        val out = mutableListOf(Box("clock, place and credit", 0.dp, 0.dp, w.width, top + 48.dp))
        val dock = when (w.mode) {
            HudLayoutMode.NARROW_BOTTOM_SHEET -> if (isLargeFontScale(w.scale)) 100.dp else 84.dp
            HudLayoutMode.PHONE_LANDSCAPE_RAIL -> 0.dp
            HudLayoutMode.TABLET_FOLDABLE_DOCK -> 82.dp
        }
        if (dock > 0.dp) out += Box("dock", 0.dp, w.height - dock, w.width, w.height)
        if (w.mode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) out += Box("rail", w.width - 60.dp, 56.dp, w.width, w.height)
        if (panel != HudPanel.NONE && w.mode != HudLayoutMode.NARROW_BOTTOM_SHEET) {
            val wide = if (w.mode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) computePhoneLandscapePanelWidth(w.width, w.scale) + 68.dp
            else computeSidePanelWidth(w.width, w.fold, w.rtl, w.scale) + 14.dp
            out += Box("panel", w.width - wide, 0.dp, w.width, w.height)
        }
        if (w.follows) out += Box("followed train", 0.dp, w.height - dock - followCardReserve(w.scale), w.width / 2, w.height)
        resolveMap3DCompassPlacement(w.mode, panel, w.width, w.height, w.scale, w.fold, w.rtl).let {
            if (it.visible) out += Box("compass", it.startMargin, it.topMargin, it.startMargin + 48.dp, it.topMargin + 48.dp)
        }
        val small = resolveMiniMap3DPlacement(
            w.mode, panel, hudHidden = false, isFollowingTrain = w.follows, maxWidth = w.width, maxHeight = w.height,
            fontScale = w.scale, foldPosture = w.fold, isRtl = w.rtl,
        )
        if (small.visible) {
            val left = if (small.corner == MiniMap3DCorner.BOTTOM_START) small.horizontalMargin else w.width - small.horizontalMargin - small.longestSide
            val from = if (small.corner == MiniMap3DCorner.TOP_END) small.verticalMargin else w.height - small.verticalMargin - small.longestSide
            out += Box("small map", left, from, left + small.longestSide, from + small.longestSide)
        }
        if (w.fold.isTabletop) out += Box("hinge", 0.dp, w.fold.hingeBoundsTopDp, w.width, w.fold.hingeBoundsBottomDp)
        return out
    }

    private fun assertClear(w: Window, panel: HudPanel): Boolean {
        val p = place(w, panel)
        if (!p.visible) return false
        val button = boxOf(w, p)
        assertTrue("$w $panel: on the screen", button.left >= 0.dp && button.top >= 0.dp && button.right <= w.width && button.bottom <= w.height)
        for (other in hud(w, panel)) assertFalse("$w $panel: over the ${other.name}", button.meets(other))
        return true
    }

    @Test
    fun theButtonCoversNothing_inAnyWindow() {
        var shown = 0
        for (width in 240..1400 step 40) for (height in 240..1400 step 40) for (scale in listOf(1f, 1.3f, 2f)) for (follows in listOf(false, true)) {
            for (panel in listOf(HudPanel.NONE, HudPanel.LINES, HudPanel.SETTINGS)) {
                if (assertClear(Window(width.dp, height.dp, scale, follows), panel)) shown += 1
            }
        }
        assertTrue("$shown", shown > 5_000)
        for (width in 700..1200 step 50) for (height in 600..1100 step 50) for (follows in listOf(false, true)) for (rtl in listOf(false, true)) {
            val fold = FoldPostureInfo(isSeparating = true, isTabletop = true, hingeBoundsTopDp = height.dp / 2 - 4.dp, hingeBoundsBottomDp = height.dp / 2 + 4.dp)
            assertClear(Window(width.dp, height.dp, 1f, follows, fold, rtl), HudPanel.NONE)
        }
    }

    @Test
    fun onEveryUsualScreenItIsThere_andOnAnUprightPhoneUnderTheThumb() {
        for ((width, height) in listOf(393 to 820, 360 to 640, 866 to 393, 780 to 360, 1280 to 800, 800 to 1200, 720 to 760)) {
            assertTrue("$width x $height", place(Window(width.dp, height.dp)).visible)
        }
        for (follows in listOf(false, true)) {
            val phone = Window(393.dp, 820.dp, follows = follows)
            val p = place(phone)
            assertTrue(p.visible && p.fromBottom)
            assertTrue("in the lower half", boxOf(phone, p).top > phone.height / 2)
        }
        assertFalse("under an open drawer", place(Window(393.dp, 820.dp), HudPanel.LINES).visible)
    }

    @Test
    fun aLowWindowGivesTheRowsToAnOpenTip() {
        assertTrue(photoTipTakesTheRows(393.dp, isTipOpen = true))
        assertFalse(photoTipTakesTheRows(393.dp, isTipOpen = false))
        assertFalse(photoTipTakesTheRows(820.dp, isTipOpen = true))
    }

    // Back

    @Test
    fun backBringsTheButtonsBackFirst_andThenLeaves() {
        val open = BackNavigationState(photoModeOpen = true, hudHidden = true, followingTrain = true)
        assertEquals(BackAction.SHOW_PHOTO_CONTROLS, resolveBackAction(open.copy(photoControlsHidden = true)))
        assertEquals(BackAction.CLOSE_PHOTO_MODE, resolveBackAction(open))
        assertEquals("not left behind", BackAction.SHOW_HUD, resolveBackAction(open.copy(photoModeOpen = false, photoControlsHidden = true)))
        assertEquals(BackAction.CANCEL_MAP_DRAFT, resolveBackAction(open.copy(hasMapDraft = true)))
        assertEquals(null, resolveBackAction(open.copy(windowFocused = false)))
    }

    // Words

    private val folders = listOf("values", "values-zh-rTW", "values-ja")

    private fun strings(folder: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).map { nodes.item(it) as Element }.associate { it.getAttribute("name") to it.textContent }
    }

    @Test
    fun everyWordIsSaidInThreeLanguages() {
        val tables = folders.map(::strings)
        val names = tables[0].keys.filter { it.startsWith("photo_") }.toSet()
        assertEquals(22, names.size)
        for ((table, folder) in tables.zip(folders)) {
            assertEquals(folder, names, table.keys.filter { it.startsWith("photo_") }.toSet())
            for (name in names) {
                val text = table.getValue(name)
                assertTrue("$folder $name", text.isNotBlank())
                assertEquals("$folder $name", if (name.endsWith("_fmt")) 1 else 0, Regex("%1\\\$s").findAll(text).count())
                for (word in listOf("mm", "MediaStore", "FOV", "Filament", "TODO")) assertFalse("$folder $name", text.contains(word))
            }
        }
        // Noon is written alike in Chinese and Japanese.
        for (name in names - "photo_light_noon") assertEquals("$name is translated", 3, tables.map { it.getValue(name) }.toSet().size)
        val bar = source("ui/components/PhotoModeBar.kt") + source("PhotoModeEntry.kt") + source("GameScreen.kt") + source("PhotoModeHost.kt")
        for (name in names) assertTrue("$name is shown somewhere", bar.contains("R.string.$name"))
        assertEquals(5, PhotoLightingOverride.entries.map(::photoLightTitle).toSet().size)
    }

    @Test
    fun thePassportsPageLeadsToThePhotoMode() {
        val said = folders.map { strings(it).getValue("passport_rail_hint") to strings(it).getValue("photo_mode_title") }
        for ((hint, mode) in said) assertTrue(hint, hint.contains(mode, ignoreCase = true) && hint.contains("3D"))
        for (old in listOf("this version", "這個版本", "還不能", "このバージョン")) assertTrue(old, said.none { it.first.contains(old) })
        assertTrue(source("ui/panels/RailPassportPage.kt").contains("R.string.passport_rail_hint"))
    }

    // Wiring

    @Test
    fun whatDecidesHasNoAndroidInIt() {
        for (file in listOf("PhotoMode.kt", "PhotoLighting3D.kt", "PhotoPostcards.kt", "PhotoCompositionGrid.kt")) {
            assertFalse(file, Regex("import android[.]|import androidx[.]compose[.](ui|foundation)").containsMatchIn(source(file)))
        }
    }

    @Test
    fun thePictureIsTheMapsOwn_withNoButtonInIt() {
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("surfaceView.bitmap?.let { PhotoPicture(it, seen) }"))
        assertTrue("the map draws in a texture of its own", source("FilamentMap3D.kt").contains("TextureView"))
        val screen = source("GameScreen.kt")
        // The rest of the HUD is not there while the mode is open, nor are the lines of speed.
        assertTrue(screen.contains("if (!photoMode.isOpen && !isDriving) CompositionLocalProvider("))
        assertTrue(screen.contains("if (!photoMode.isOpen) SpeedLinesOverlay("))
        val bar = source("ui/components/PhotoModeBar.kt")
        assertTrue("away, no button is drawn", bar.indexOf("if (!mode.showsControls) {") in 1 until bar.indexOf("AlongSafeHudBox {"))
        // Saved whatever is pressed next.
        assertTrue(source("PhotoModeHost.kt").contains("withContext(NonCancellable) { shutter.press() }"))
        assertTrue(source("PhotoPictures.kt").contains("MediaStore.Images.Media.IS_PENDING"))
        val manifest = File(StringsAndWiringTestSources.mainDir(), "AndroidManifest.xml").readText()
        for (permission in listOf("WRITE_EXTERNAL_STORAGE", "READ_MEDIA_IMAGES", "READ_EXTERNAL_STORAGE")) assertFalse(permission, manifest.contains(permission))
    }

    @Test
    fun theGuideIsAskedOffTheMainThread_andTheMapLendsAndTakesBack() {
        val host = source("PhotoModeHost.kt")
        assertTrue(host.contains("mode.guide(withContext(Dispatchers.Default) {"))
        assertTrue(host.contains("delay(PhotoMode.GUIDE_MILLIS)"))
        assertTrue(PhotoMode.GUIDE_MILLIS >= 250)
        assertTrue(host.contains("keep = session::keepPostcards"))
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("PhotoLighting3D.lent(it, photoLight, photoExposure)"))
        assertTrue(map.contains("if (!onPhotoTap() && stationsSnapshot.isNotEmpty())"))
        val end = map.substringAfter("override fun end() {").substringBefore("override fun sight()")
        for (line in listOf("photoOn = false", "photoLens = null", "light(PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.ZERO)")) assertTrue(line, end.contains(line))
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("onDispose { photoMode.mapGone() }"))
        assertTrue(screen.contains("photoMode.worldChanged()"))
        assertTrue(screen.contains("PhotoModeEntryHudSlot("))
    }

    /** Decision 2581: a scenic spot takes the camera from the train followed, and the follow's end does not take it on. */
    @Test
    fun aScenicSpotEndsTheFollowFirst_andTheCameraStaysThere() {
        val host = source("PhotoModeHost.kt").substringAfter("onScenic = {").substringBefore("onShutter = {")
        assertTrue(host.indexOf("leaveTrain()") in 1 until host.indexOf("onLeaveTrain()"))
        assertTrue(host.indexOf("onLeaveTrain()") < host.indexOf("mode.goToScenic(spots, language)"))
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("if (shot == null || staysInPlace) return"))
        assertTrue(source("GameScreen.kt").contains("onLeaveTrain = stopFollow,"))
        val bar = source("ui/components/PhotoModeBar.kt")
        assertTrue("read under the picture, over the buttons", bar.indexOf("caption?.let { Notice(it, Modifier) }") in 1 until bar.indexOf("val guidance = mode.guidance"))
    }

    @Test
    fun itsColoursAndEdgesAreTheThemes() {
        for (file in listOf("ui/components/PhotoModeBar.kt", "PhotoModeEntry.kt", "PhotoModeHost.kt")) {
            val text = source(file)
            for (word in listOf("Color(0x", "Color.White", "Color.Black", ".absolutePadding", "TextAlign.Left", "TextAlign.Right", "AbsoluteAlignment")) {
                assertFalse("$file: $word", text.contains(word))
            }
        }
        assertTrue(source("ui/components/PhotoModeBar.kt").contains("AlongSafeHudBox {"))
        assertTrue(source("PhotoModeEntry.kt").contains("AlongSafeHudBox {"))
    }
}
