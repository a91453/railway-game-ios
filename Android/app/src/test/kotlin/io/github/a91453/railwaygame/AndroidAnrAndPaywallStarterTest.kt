package io.github.a91453.railwaygame

import android.app.Activity
import java.io.File
import java.util.Properties
import java.util.concurrent.Callable
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2593 (AUD-07 + AUD-08):
 * - AUD-07: [SaveSlotRepository] performs zero disk I/O in its constructor (deferring
 *   `recoverInterruptedWrites()` to the first synchronized access off the main thread),
 *   and [ActivityShutdownWaitBudget] caps combined `onStop + onDestroy` main-thread
 *   blocking well below Android's 5 s ANR ceiling.
 * - AUD-08: [SaveSlotStarterInference] infers Layer 4 (`earliestRealWorldSave`) from
 *   existing saves off the main thread and feeds [PlayBillingCoordinator.applyStarterEvidence],
 *   and `GameScreen.kt` routes `onStartTaiwanNewGame` through `startRegionNewGame`.
 */
class AndroidAnrAndPaywallStarterTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private class SimulatedCrash : RuntimeException("simulated kill")

    private fun savesDir(root: File) = File(root, SaveSlotRepository.SAVES_FOLDER)

    private fun tmpFiles(root: File): List<String> =
        savesDir(root).list().orEmpty().filter { it.endsWith(SaveSlotRepository.STAGED_EXT) }

    private fun saveJson(latE7: Long?, lonE7: Long?, extra: String = ""): ByteArray {
        val geo = if (latE7 != null && lonE7 != null) {
            """{"latitude":$latE7,"longitude":$lonE7}"""
        } else {
            "null"
        }
        return """{"saveVersion":131,"world":{"accounts":{"days":[]},"geoAnchor":$geo$extra}}""".toByteArray(Charsets.UTF_8)
    }

    private fun writeSealedAutosaveCutAtCommit(root: File, tag: String) {
        val writer = SaveSlotRepository(root)
        writer.saveSlot("Autosave", true, "world:before".toByteArray(Charsets.UTF_8), 1, 0L, 1, 2, 1)
        writer.afterStep = { step ->
            if (step == "stage-seal") throw SimulatedCrash()
        }
        try {
            writer.saveSlot("Autosave", true, "world:$tag".toByteArray(Charsets.UTF_8), 2, 50L, 1, 2, 1)
            fail("expected simulated crash at stage-seal")
        } catch (_: SimulatedCrash) {
            // Expected: leaves sealed .tmp set on disk.
        }
    }

    // MARK: AUD-07A — Deferred synchronized SaveSlotRepository recovery

    @Test
    fun constructor_doesNotCreateFolderOrTouchTmpFiles_untilFirstAccess() {
        val freshRoot = tempDir.newFolder("fresh")
        val freshRepo = SaveSlotRepository(freshRoot)
        assertFalse("constructor must not call mkdirs() on main thread", savesDir(freshRoot).exists())
        assertTrue(freshRepo.listSlots().isEmpty())

        val crashedRoot = tempDir.newFolder("crashed")
        writeSealedAutosaveCutAtCommit(crashedRoot, "recovered")
        File(savesDir(crashedRoot), "stray.tmp").writeText("orphan")
        val stagedBefore = tmpFiles(crashedRoot)
        assertTrue("expected staged .tmp files before reopening", stagedBefore.isNotEmpty())

        // Construction alone must not scan or move .tmp files.
        val reopened = SaveSlotRepository(crashedRoot)
        assertEquals(stagedBefore.sorted(), tmpFiles(crashedRoot).sorted())

        // First synchronized readSlot() recovers the sealed write and removes stray .tmp files.
        val payload = reopened.readSlot(SaveSlotRepository.AUTOSAVE_ID)
        assertNotNull(payload)
        assertEquals("world:recovered", payload?.save?.toString(Charsets.UTF_8))
        assertEquals(emptyList<String>(), tmpFiles(crashedRoot))
    }

    @Test
    fun firstDeleteOrBeginColdStart_triggersInitialRecovery_andRunsOnlyOnce() {
        val deleteRoot = tempDir.newFolder("delete-first")
        writeSealedAutosaveCutAtCommit(deleteRoot, "v2")
        val deleteRepo = SaveSlotRepository(deleteRoot)
        assertTrue(tmpFiles(deleteRoot).isNotEmpty())
        assertTrue(deleteRepo.deleteSlot(SaveSlotRepository.AUTOSAVE_ID))
        assertEquals(emptyList<String>(), tmpFiles(deleteRoot))
        // Previous autosave was preserved during recovery of the sealed commit before deletion.
        assertEquals(
            "world:before",
            deleteRepo.readSlot(SaveSlotRepository.AUTOSAVE_PREVIOUS_ID)?.save?.toString(Charsets.UTF_8),
        )

        val coldRoot = tempDir.newFolder("cold-first")
        writeSealedAutosaveCutAtCommit(coldRoot, "v3")
        val coldRepo = SaveSlotRepository(coldRoot)
        assertTrue(tmpFiles(coldRoot).isNotEmpty())
        assertTrue(coldRepo.beginColdStart().isEmpty())
        assertEquals(emptyList<String>(), tmpFiles(coldRoot))
        assertEquals(
            "world:v3",
            coldRepo.readSlot(SaveSlotRepository.AUTOSAVE_ID)?.save?.toString(Charsets.UTF_8),
        )

        // Initial recovery runs once per repository instance: later listSlots/readSlot do not rescan .tmp.
        val lateTemp = File(savesDir(coldRoot), "later.tmp").apply { writeText("pending") }
        assertTrue(coldRepo.listSlots().isNotEmpty())
        assertNotNull(coldRepo.readSlot(SaveSlotRepository.AUTOSAVE_ID))
        assertTrue("subsequent reads must not re-run initial recovery", lateTemp.exists())
    }

    @Test
    fun clearInterruptedLoading_doesNotTriggerSaveRecoveryOnMainThread() {
        val root = tempDir.newFolder("clear-loading")
        writeSealedAutosaveCutAtCommit(root, "pending")
        val stagedBefore = tmpFiles(root)
        assertTrue(stagedBefore.isNotEmpty())

        val reopened = SaveSlotRepository(root)
        reopened.clearInterruptedLoading()
        assertEquals(
            "clearInterruptedLoading must not run .tmp recovery on the main thread",
            stagedBefore.sorted(),
            tmpFiles(root).sorted(),
        )
    }

    @Test
    fun concurrentFirstAccess_recoversCleanlyExactlyOnceAcrossThreads() {
        val root = tempDir.newFolder("concurrent")
        writeSealedAutosaveCutAtCommit(root, "concurrent-ok")
        File(savesDir(root), "stray.tmp").writeText("garbage")
        val reopened = SaveSlotRepository(root)
        assertTrue(tmpFiles(root).isNotEmpty())

        val threads = 8
        val pool = Executors.newFixedThreadPool(threads)
        val ready = CountDownLatch(threads)
        val go = CountDownLatch(1)
        try {
            val futures = (0 until threads).map { idx ->
                pool.submit(
                    Callable {
                        ready.countDown()
                        assertTrue(go.await(5, TimeUnit.SECONDS))
                        if (idx % 2 == 0) {
                            reopened.listSlots().map { it.id }
                        } else {
                            val text = reopened.readSlot(SaveSlotRepository.AUTOSAVE_ID)?.save?.toString(Charsets.UTF_8)
                            listOfNotNull(text)
                        }
                    },
                )
            }
            assertTrue(ready.await(5, TimeUnit.SECONDS))
            go.countDown()
            futures.forEachIndexed { idx, future ->
                val result = future.get(10, TimeUnit.SECONDS)
                if (idx % 2 == 0) {
                    assertEquals(
                        listOf(SaveSlotRepository.AUTOSAVE_ID, SaveSlotRepository.AUTOSAVE_PREVIOUS_ID),
                        result,
                    )
                } else {
                    assertEquals(listOf("world:concurrent-ok"), result)
                }
            }
            assertEquals(emptyList<String>(), tmpFiles(root))
        } finally {
            pool.shutdownNow()
        }
    }

    // MARK: AUD-07B — MainActivity onStop / onDestroy ANR budget

    @Test
    fun shutdownWaitBudget_staysWellBelowAndroidAnrLimit() {
        assertEquals(1_200L, ActivityShutdownWaitBudget.AUTOSAVE_WAIT_MILLIS)
        assertEquals(1_200L, ActivityShutdownWaitBudget.closeWaitMillis(autosaveTimedOut = false))
        assertEquals(800L, ActivityShutdownWaitBudget.closeWaitMillis(autosaveTimedOut = true))

        val worstCaseAfterTimeout =
            ActivityShutdownWaitBudget.AUTOSAVE_WAIT_MILLIS + ActivityShutdownWaitBudget.closeWaitMillis(autosaveTimedOut = true)
        val worstCaseNormal =
            ActivityShutdownWaitBudget.AUTOSAVE_WAIT_MILLIS + ActivityShutdownWaitBudget.closeWaitMillis(autosaveTimedOut = false)
        assertTrue("timed-out onStop + onDestroy ($worstCaseAfterTimeout ms) must stay << 5000 ms", worstCaseAfterTimeout <= 2_500L)
        assertTrue("normal onStop + onDestroy ($worstCaseNormal ms) must stay << 5000 ms", worstCaseNormal <= 3_000L)
    }

    // MARK: AUD-08A — Earliest real-world save starter inference

    @Test
    fun regionMapping_matchesAllFiveLaunchRegions_andExcludesRovaniemiAndUnknowns() {
        for (region in LaunchRegions.FALLBACK) {
            val anchor = GeoAnchor.create(region.anchorLatE7, region.anchorLonE7)
            assertNotNull("valid anchor for ${region.regionId}", anchor)
            if (anchor != null) {
                assertEquals(region.regionId, SaveSlotStarterInference.regionIdForAnchor(anchor))
                assertEquals(region.paidRegion, SaveSlotStarterInference.paidRegionForAnchor(anchor))
            }
        }
        val rovaniemi = GeoAnchor.create(665_512_574L, 264_000_000L)
        assertNotNull(rovaniemi)
        if (rovaniemi != null) {
            assertEquals("rovaniemi", SaveSlotStarterInference.regionIdForAnchor(rovaniemi))
            assertNull("Rovaniemi is always free and never consumes starter", SaveSlotStarterInference.paidRegionForAnchor(rovaniemi))
        }
        val london = GeoAnchor.create(515_073_500L, -1_277_580L)
        assertNotNull(london)
        if (london != null) {
            assertNull(SaveSlotStarterInference.regionIdForAnchor(london))
            assertNull(SaveSlotStarterInference.paidRegionForAnchor(london))
        }
    }

    @Test
    fun earliestRealWorldSave_ordersByWriteOrderImmuneToClockRollback_andSkipsBlankDamagedRovaniemi() {
        val root = tempDir.newFolder("infer-order")
        var clock = 10_000_000L
        val repo = SaveSlotRepository(root) { clock }

        // Write 1: blank map (no geoAnchor) — skipped, does NOT consume real-world scan cap.
        repo.saveSlot("Blank", false, saveJson(null, null), 1, 0L, 0, 0, 0)
        clock += 1_000L
        // Write 2: damaged save (seal corrupted below) — skipped, does NOT consume real-world scan cap.
        val damaged = repo.saveSlot("Damaged", false, saveJson(250_414_751L, 1_213_111_694L), 1, 0L, 0, 0, 0)
        clock += 1_000L
        // Write 3: Rovaniemi (always free) — real-world scan #1, skipped.
        repo.saveSlot("Rovaniemi", false, saveJson(665_512_574L, 264_000_000L), 1, 0L, 0, 0, 0)
        clock += 1_000L
        // Write 4: Kansai — real-world scan #2, EARLIEST paid real-world save!
        repo.saveSlot("Kansai", false, saveJson(349_791_555L, 1_357_300_000L), 1, 0L, 0, 0, 0)
        // Clock jumps backwards before Write 5 (Hong Kong).
        clock -= 5_000_000L
        repo.saveSlot("HongKong", true, saveJson(223_543_496L, 1_141_375_000L), 1, 0L, 0, 0, 0)

        // Corrupt Write 2 on disk so its CRC32 seal fails.
        File(savesDir(root), "${damaged.id}${SaveSlotRepository.SAVE_EXT}").writeText("corrupted")

        assertEquals(IapRegion.KANSAI, SaveSlotStarterInference.earliestRealWorldSave(repo))
    }

    @Test
    fun earliestRealWorldSave_respectsThreeRealWorldSaveScanLimit_andHandlesLegacyUnorderedSaves() {
        val cappedRoot = tempDir.newFolder("infer-cap")
        val cappedRepo = SaveSlotRepository(cappedRoot)
        // Three Rovaniemi saves consume the 3-save scan cap (matching iOS defaultMaxRealWorldSavesToScan = 3).
        repeat(3) { idx ->
            cappedRepo.saveSlot("Rov $idx", false, saveJson(665_512_574L, 264_000_000L), 1, 0L, 0, 0, 0)
        }
        cappedRepo.saveSlot("Taiwan 4th", false, saveJson(250_414_751L, 1_213_111_694L), 1, 0L, 0, 0, 0)
        assertNull(SaveSlotStarterInference.earliestRealWorldSave(cappedRepo))

        // Legacy saves (pre-decision-1419, writeOrder == 0) sort before counted saves, earliest positive savedAt first.
        val legacyRoot = tempDir.newFolder("infer-legacy")
        val dir = savesDir(legacyRoot).apply { mkdirs() }
        fun writeLegacy(id: String, savedAt: Long, latE7: Long, lonE7: Long) {
            File(dir, "$id${SaveSlotRepository.SAVE_EXT}").writeBytes(saveJson(latE7, lonE7))
            File(dir, "$id${SaveSlotRepository.META_EXT}").outputStream().use { out ->
                Properties().apply {
                    setProperty("name", id)
                    setProperty("isAutosave", (id.startsWith("autosave")).toString())
                    setProperty("savedAt", savedAt.toString())
                }.store(out, null)
            }
        }
        writeLegacy("slot_missing_ts", 0L, 250_414_751L, 1_213_111_694L)
        writeLegacy("slot_later", 2_000L, 223_543_496L, 1_141_375_000L)
        writeLegacy("slot_earliest", 1_000L, 328_594_971L, 1_307_950_000L)
        val legacyRepo = SaveSlotRepository(legacyRoot)
        // Add a newer counted Taiwan save on top.
        legacyRepo.saveSlot("Newer Taiwan", true, saveJson(250_414_751L, 1_213_111_694L), 1, 0L, 0, 0, 0)
        assertEquals(IapRegion.KYUSHU_YAMAGUCHI, SaveSlotStarterInference.earliestRealWorldSave(legacyRepo))
    }

    @Test
    fun readGeoAnchor_readsRealSaveFixturesWithoutFullAst_andSurvivesMalformedJson() {
        val fixtures = listOf(
            "SaveFixtures/v107-terminal-platform-wait.json" to IapRegion.TAIWAN,
            "SaveFixtures/v107-full-end-south-island.json" to IapRegion.HONG_KONG,
            "SaveFixtures/v130-kansai-shinkansen-bought.json" to IapRegion.KANSAI,
        )
        for ((path, expected) in fixtures) {
            val bytes = StringsAndWiringTestSources.repositoryFile(path).readBytes()
            val anchor = SaveSlotStarterInference.readGeoAnchor(bytes)
            assertNotNull("geoAnchor in $path", anchor)
            if (anchor != null) {
                assertEquals(path, expected, SaveSlotStarterInference.paidRegionForAnchor(anchor))
            }
        }
        for (bad in listOf(
            "",
            "{not json",
            """{"saveVersion":131}""",
            """{"saveVersion":131,"world":{"geoAnchor":{"latitude":999999999999,"longitude":0}}}""",
            """{"saveVersion":131,"world":{"geoAnchor":{"latitude":25.0,"longitude":121.0}}}""",
            """{"saveVersion":131,"world":{"geoAnchor":"taiwan"}}""",
        )) {
            assertNull(bad, SaveSlotStarterInference.readGeoAnchor(bad.toByteArray(Charsets.UTF_8)))
        }
    }

    // MARK: AUD-08B — PlayBillingCoordinator background starter evidence delivery

    private fun testBillingCoordinator(
        paywallEnabled: Boolean = true,
        initialRecord: String? = null,
        purchases: List<PlayPurchaseSummary> = emptyList(),
        log: MutableList<String> = ArrayList(),
        onSave: (String) -> Unit = {},
    ): PlayBillingCoordinator {
        val config = PlayStoreConfiguration(
            allRegionsProductId = PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID,
            isPaywallEnabled = paywallEnabled,
            licensingPublicKey = if (paywallEnabled) TEST_LICENSING_KEY else "",
        )
        return PlayBillingCoordinator(
            configuration = config,
            storage = object : PlayEntitlementStorage {
                override fun load(): String? {
                    log += "load"
                    return initialRecord
                }

                override suspend fun save(record: String) {
                    log += "save"
                    onSave(record)
                }
            },
            gatewayFactory = { _ ->
                log += "connect"
                object : PlayBillingGateway {
                    override suspend fun queryProduct(productId: String) = PlayProductAnswer.Unreachable
                    override suspend fun queryPurchases(): PlayQueryAnswer {
                        log += "query"
                        return PlayQueryAnswer.Listed(purchases)
                    }

                    override suspend fun launchPurchase(
                        activity: Activity?,
                        productId: String,
                        isStillWanted: () -> Boolean,
                    ): PlayPurchaseAnswer? = null

                    override suspend fun acknowledge(purchaseToken: String) = true
                    override fun close() {
                        log += "close"
                    }
                }
            },
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
            nowSec = { 10_000L },
        )
    }

    @Test
    fun applyStarterEvidence_latchesEarliestSave_persistsWithoutExtraQuery_andRespectsPrecedence() {
        val log = ArrayList<String>()
        var stored: String? = null
        val billing = testBillingCoordinator(log = log, onSave = { stored = it })
        billing.start()
        assertTrue(billing.snapshot.value.needsStarterSelection)
        assertNull(billing.snapshot.value.starterRegion)
        log.clear()

        // Background inference delivers Layer 4 earliestRealWorldSave = KANSAI.
        billing.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.KANSAI))
        assertEquals(IapRegion.KANSAI, billing.snapshot.value.starterRegion)
        assertFalse(billing.snapshot.value.needsStarterSelection)
        assertEquals("must persist without firing a redundant query", listOf("save"), log)
        assertNotNull(stored)

        // NewRegionPicker immediately recognizes KANSAI as owned and locks Taiwan (including legacy entry).
        val entitlement = RegionEntitlement(
            chosenFreeMap = billing.snapshot.value.starterRegion,
            unlockedAll = billing.snapshot.value.unlockedAll,
            paywallActive = true,
            storeLedger = billing.snapshot.value.ledger,
        )
        assertEquals(RegionLaunchDecision.Launch("jp-kansai", null), NewRegionPicker.decide("jp-kansai", entitlement))
        assertEquals(RegionLaunchDecision.Locked, NewRegionPicker.decide("taiwan", entitlement))

        // Late conflicting save inference never overwrites the latched starter.
        log.clear()
        billing.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertEquals(IapRegion.KANSAI, billing.snapshot.value.starterRegion)
        assertEquals(emptyList<String>(), log)

        // Next launch restores the latched starter directly from persisted backup.
        val reopened = testBillingCoordinator(initialRecord = stored)
        reopened.start()
        assertEquals(IapRegion.KANSAI, reopened.snapshot.value.starterRegion)
        assertFalse(reopened.snapshot.value.needsStarterSelection)
    }

    @Test
    fun applyStarterEvidence_ignoresWhenExplicitStarterOrPurchaseExists_orPaywallOffOrClosed() {
        // Explicit Layer 1 preference always wins over Layer 4.
        val withPref = testBillingCoordinator()
        withPref.start(IapStarterFallbackInput(launcherPreferencesFreeMap = IapRegion.HONG_KONG))
        withPref.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertEquals(IapRegion.HONG_KONG, withPref.snapshot.value.starterRegion)

        // Purchased bundle ignores Layer 4.
        val activePurchase = PlayPurchaseSummary(
            productIds = listOf(PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID),
            purchaseToken = "tok-active",
            purchaseTimeMillis = 1_000_000L,
            state = PlayPurchaseState.PURCHASED,
            isAcknowledged = true,
            isSignatureValid = true,
        )
        val paid = testBillingCoordinator(purchases = listOf(activePurchase))
        paid.start()
        paid.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertNull(paid.snapshot.value.starterRegion)
        assertTrue(paid.snapshot.value.unlockedAll)

        // Refunded purchase record prevents Layer 4 from turning history into a free starter.
        val refundedRecord = PlayEntitlementCodec.encode(
            PlayEntitlementState(
                purchases = listOf(
                    PlayTrackedPurchase(
                        tokenHash = 99L,
                        generation = 0,
                        key = IapTransactionKey(99L, 1_000L),
                        isRefunded = true,
                        isAcknowledged = true,
                    ),
                ),
            ),
        )
        val refunded = testBillingCoordinator(initialRecord = refundedRecord)
        refunded.start()
        refunded.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertNull(refunded.snapshot.value.starterRegion)
        assertFalse(refunded.snapshot.value.needsStarterSelection)

        // Paywall off: complete no-op.
        val offLog = ArrayList<String>()
        val off = testBillingCoordinator(paywallEnabled = false, log = offLog)
        off.start()
        off.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertEquals(emptyList<String>(), offLog)

        // Closed coordinator: safe no-op.
        val closedLog = ArrayList<String>()
        val closed = testBillingCoordinator(log = closedLog)
        closed.start()
        closed.close()
        closedLog.clear()
        closed.applyStarterEvidence(IapStarterFallbackInput(earliestRealWorldSave = IapRegion.TAIWAN))
        assertEquals(emptyList<String>(), closedLog)
    }

    // MARK: AUD-07 + AUD-08 Static Wiring & Zero-`!!` Checks

    @Test
    fun wiring_eliminatesMainThreadSaveRecovery_capsShutdownWaits_andUnifiesTaiwanEntry() {
        val repo = StringsAndWiringTestSources.source("SaveSlotRepository.kt")
        assertFalse("SaveSlotRepository must not call recoverInterruptedWrites in init", Regex("""init\s*\{""").containsMatchIn(repo))
        assertFalse("savesDir property must not call mkdirs() during construction", repo.contains("File(filesRootDir, SAVES_FOLDER).apply"))
        assertTrue(repo.contains("private fun ensureInitialRecovery()"))

        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        val onCreate = activity.substring(activity.indexOf("override fun onCreate("), activity.indexOf("override fun onConfigurationChanged("))
        assertTrue(onCreate.contains("SaveSlotStarterInference.earliestRealWorldSave(saveRepository)"))
        assertTrue(onCreate.contains("billing.snapshot.value.isPaywallActive && billing.snapshot.value.needsStarterSelection"))
        assertTrue(onCreate.contains("coordinator.applyStarterEvidence("))
        assertTrue(onCreate.contains("""thread(name = "StarterSaveInference", isDaemon = true)"""))
        val onStart = activity.substring(activity.indexOf("override fun onStart("), activity.indexOf("override fun onResume("))
        assertTrue(onStart.contains("lastAutosaveTimedOut = false"))
        val onStop = activity.substring(activity.indexOf("override fun onStop("), activity.indexOf("override fun onDestroy("))
        assertTrue(onStop.contains("lastAutosaveTimedOut = !session.autosaveIfChanged(waitMillis = AUTOSAVE_WAIT_MILLIS)"))
        val onDestroy = activity.substring(activity.indexOf("override fun onDestroy("), activity.indexOf("override fun onTrimMemory("))
        assertTrue(onDestroy.contains("session.close(waitMillis = ActivityShutdownWaitBudget.closeWaitMillis(lastAutosaveTimedOut))"))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("onStartTaiwanNewGame = { label, managementMode ->\n                            startRegionNewGame(label, \"taiwan\", managementMode)"))
        assertFalse("legacy Taiwan bypass must be removed from GameScreen", screen.contains("PendingWorldSwitch.TaiwanNewGame"))
        assertFalse("GameScreen must not call session.startTaiwanNewGame directly", screen.contains("session.startTaiwanNewGame("))

        // Decision 2593 hard rule: zero `!!` in newly introduced helper and modified files where forbidden.
        for (file in listOf("SaveSlotStarterInference.kt", "PlayBillingCoordinator.kt", "SaveSlotRepository.kt", "MainActivity.kt")) {
            assertFalse("$file must contain zero !!", StringsAndWiringTestSources.source(file).contains("!!"))
        }
    }
}
