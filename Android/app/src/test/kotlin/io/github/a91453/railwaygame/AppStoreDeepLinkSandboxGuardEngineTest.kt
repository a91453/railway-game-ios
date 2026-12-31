package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import io.github.a91453.railwaygame.AppStoreDeepLinkSandboxGuardEngine as Engine
import io.github.a91453.railwaygame.AppStoreDeepLinkSandboxGuardRegistry as Registry

/**
 * Decision 2104: Android 1:1 parity tests for [AppStoreDeepLinkSandboxGuardRegistry]
 * and [AppStoreDeepLinkSandboxGuardEngine] (ported from iOS Decision 1565 / 1653,
 * `Tests/GamePresentationTests/AppStoreDeepLinkSandboxGuardTests.swift`), plus
 * cross-platform zero-drift checks reading the Swift Spec, Engine, IAP Spec, and
 * Decision 1653 directly.
 */
class AppStoreDeepLinkSandboxGuardEngineTest {

    private val today = Registry.REFERENCE_TODAY_DAY_INDEX

    private fun reason(raw: String): DeepLinkSandboxRejection? =
        (Engine.sanitize(raw, todayDayIndex = today) as? DeepLinkSandboxLinkVerdict.Rejected)?.reason

    private fun route(raw: String): DeepLinkSandboxRoute {
        val verdict = Engine.sanitize(raw, todayDayIndex = today)
        if (verdict !is DeepLinkSandboxLinkVerdict.Accepted) {
            fail("rejected: $raw ($verdict)")
        }
        return (verdict as DeepLinkSandboxLinkVerdict.Accepted).route
    }

    private fun assertThrowsScriptError(block: () -> Unit) {
        try {
            block()
            fail("expected DeepLinkSandboxScriptException")
        } catch (_: DeepLinkSandboxScriptException) {
            // expected
        }
    }

    private fun repoText(relativePath: String): String =
        StringsAndWiringTestSources.repositoryFile(relativePath).readText()

    private fun swiftUnescape(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (ch != '\\') {
                out.append(ch)
                i += 1
                continue
            }
            val nxt = text[i + 1]
            when (nxt) {
                '\\', '"', '\'' -> {
                    out.append(nxt)
                    i += 2
                }
                'n' -> {
                    out.append('\n')
                    i += 2
                }
                'u' -> {
                    val end = text.indexOf('}', i)
                    val codePoint = text.substring(i + 3, end).toInt(16)
                    out.append(codePoint.toChar())
                    i = end + 1
                }
                else -> error("Unsupported Swift escape \\$nxt")
            }
        }
        return out.toString()
    }

    private fun stripSwiftCommentsAndSpace(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        while (i < source.length) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append(c)
                    i += 1
                    while (i < source.length) {
                        val ch = source[i]
                        out.append(ch)
                        if (ch == '\\' && i + 1 < source.length) {
                            out.append(source[i + 1])
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '/' -> {
                    i += 2
                    while (i < source.length && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < source.length && depth > 0) {
                        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < source.length && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                }
                c.isWhitespace() -> i += 1
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    // MARK: - Registry (ported 1:1 from AppStoreDeepLinkSandboxGuardTests.swift)

    @Test
    fun testRegistryIsComplete() {
        assertEquals(1565L, Registry.DECISION_NUMBER)
        assertEquals(1653L, Registry.ALIGNED_DECISION_NUMBER)
        assertEquals(
            listOf(
                DeepLinkSandboxAction.OPEN_REGION,
                DeepLinkSandboxAction.OPEN_LINE,
                DeepLinkSandboxAction.OPEN_DAILY_CHALLENGE,
                DeepLinkSandboxAction.OPEN_STORE_PACK,
            ),
            Registry.actions,
        )
        assertEquals(
            listOf(
                DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE,
                DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA,
                DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX,
                DeepLinkSandboxEnvironment.APP_REVIEW_DEMO,
            ),
            Registry.environments,
        )
        assertEquals(listOf("taiwan", "hongKong", "kyushuYamaguchi", "kansai"), Registry.allowedRegionIDs)
        assertEquals(IapEntitlementRegistry.regions.map { it.rawValue }, Registry.allowedRegionIDs)
        assertEquals(listOf("allRegionsBundle"), Registry.allowedPackIDs)
        assertEquals(IapEntitlementRegistry.storeProductKinds.map { it.rawValue }, Registry.allowedPackIDs)
        assertEquals(listOf(IapProduct.BUNDLE.key), Registry.allowedPackIDs)
        assertEquals(listOf(DeepLinkSandboxRejectedFallback.IGNORE_SILENTLY), DeepLinkSandboxRejectedFallback.entries)
        assertEquals(1024L, Registry.MAX_URL_CHARS)
        assertEquals(128L, Registry.MAX_QUERY_VALUE_CHARS)
        assertEquals(4_294_967_295L, Registry.SEED_MAXIMUM)
        assertEquals(1_000_000L, Registry.MICRO_DEGREES_PER_DEGREE)

        assertEquals(12, Registry.standardScenarios.size)
        assertEquals(
            (1..12).map { n -> "S${if (n < 10) "0" else ""}$n" },
            Registry.standardScenarios.map { it.id },
        )
        assertEquals(18, Registry.standardAuditCases.size)
        val ids = Registry.standardAuditCases.map { it.id }
        assertEquals(18, ids.toSet().size)
        val covered = Registry.standardScenarios.flatMap { it.caseIDs }.toSet()
        assertEquals("every case belongs to a scenario and every scenario names real cases", ids.toSet(), covered)
        assertEquals(emptyList<String>(), Engine.selfCheck())
    }

    @Test
    fun testConstantsSeparateExactMathFromGameDefaults() {
        val exact = Registry.constants
            .filter { it.source == DeepLinkSandboxValueSource.EXACT_MATH }
            .map { it.name }
            .toSet()
        assertEquals(
            setOf("microDegreesPerDegree", "latitudeLimitMicroDegrees", "longitudeLimitMicroDegrees", "uuidLength", "seedMaximum"),
            exact,
        )
        val defaults = Registry.constants.filter { it.source == DeepLinkSandboxValueSource.GAME_DEFAULT }
        assertEquals(11, defaults.size)
        val pending = Registry.pendingAssumptions.associateBy { it.key }
        for (constant in defaults) {
            val item = pending[constant.name]
            if (item != null) {
                assertEquals(constant.name, constant.value.toString(), item.gameDefault)
            }
        }
        for (key in listOf("customScheme", "universalLinkHost", "maxURLChars", "maxQueryValueChars", "forbiddenShareMarkers")) {
            assertNotNull(key, pending[key])
        }
        assertEquals(Registry.UNIVERSAL_LINK_HOST, pending["universalLinkHost"]?.gameDefault)
        assertTrue(Registry.pendingAssumptions.all { it.gameDefault.isNotEmpty() })
    }

    // MARK: - The eighteen reference lines

    @Test
    fun testStandardCasesMatchTheirExpectedLines() {
        for (item in Registry.standardAuditCases) {
            assertEquals(item.id, item.expected, Engine.runCase(item))
        }
        val lines = Engine.referenceLines()
        assertEquals(18, lines.size)
        assertEquals(Registry.STANDARD_CASES_DIGEST_FNV1A64, Engine.fnv1a64(lines.joinToString("\n")))
        assertEquals(0xef65_0fad_131c_a384uL, Registry.STANDARD_CASES_DIGEST_FNV1A64)
        assertEquals(0xCBF2_9CE4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xAF63_DC4C_8601_EC8CuL, Engine.fnv1a64("a"))
    }

    @Test
    fun testEachScenarioHoldsWhatItsTitleSays() {
        val lines = Registry.standardAuditCases.associate { it.id to Engine.runCase(it) }
        fun line(id: String): String = lines[id] ?: ""

        assertTrue(line("dl-01-cold-start-region").contains("verdict=accepted"))
        assertTrue(line("dl-02-universal-line-zoom-clamp").contains("line:osaka-loop,region:kansai,zoom:16 clamped=zoom"))
        assertTrue(line("dl-03-daily-future-day-clamp").contains("day:730,seed:20261215 clamped=day"))
        assertTrue(line("dl-04-store-pack-page-only").contains("params=pack:allRegionsBundle clamped=none landing=storePageAwaitingTap purchase=false"))
        assertTrue(line("dl-10-silent-buy-rejected").contains("reason=forbiddenSideEffect"))
        assertTrue(line("dl-12-unlaunched-region-rejected").contains("verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none"))
        assertTrue(line("dl-13-retired-pack-rejected").contains("verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none"))
        for (id in listOf("dl-05-dotdot-traversal", "dl-06-nul-byte", "dl-07-double-slash")) {
            assertTrue(id, line(id).contains("reason=pathTraversal"))
        }
        assertTrue(line("dl-08-foreign-host").contains("reason=unknownHost"))
        assertTrue(line("dl-09-value-129-chars").contains("reason=valueTooLong"))
        assertTrue(line("dl-11-seed-out-of-range").contains("reason=outOfRange"))
        assertTrue(line("sb-01-production-normal").contains("revenueSent=1"))
        assertTrue(line("sb-02-storekit-sandbox-isolated").contains("mainWrites=0 previewWrites=3"))
        assertTrue(line("sb-03-review-demo-latched").contains("demoUnlock=true exportable=false"))
        assertTrue(line("sb-03-review-demo-latched").contains("relatchRejected=1"))
        for (item in Registry.standardAuditCases) {
            if (item.kind == DeepLinkSandboxCaseKind.DEEP_LINK) {
                assertTrue(item.id, line(item.id).contains("purchase=false saveWrite=false"))
            }
        }
    }

    // MARK: - Deep links

    @Test
    fun testApprovedLinksAreNormalizedAndNeverBuyOrWrite() {
        for (regionID in listOf("taiwan", "hongKong", "kyushuYamaguchi", "kansai")) {
            val openRegionVerdict = Engine.sanitize("alongtheline://openRegion?region=$regionID", todayDayIndex = today)
            assertEquals(regionID, DeepLinkSandboxLanding.MAP_CAMERA_ONLY, openRegionVerdict.landing)
            assertNull(regionID, openRegionVerdict.rejectedFallback)
            assertFalse(regionID, openRegionVerdict.purchaseTriggered)
            assertFalse(regionID, openRegionVerdict.saveSlotWritten)

            val regionRoute = route("alongtheline://openRegion?region=$regionID")
            assertEquals(DeepLinkSandboxAction.OPEN_REGION, regionRoute.action)
            assertEquals(regionID, regionRoute.value(DeepLinkSandboxParameter.REGION))
            assertNull(regionRoute.value(DeepLinkSandboxParameter.ZOOM))

            val lineRoute = route("https://alongtheline.example/link/openLine?region=$regionID&line=main-line-1")
            assertEquals(DeepLinkSandboxAction.OPEN_LINE, lineRoute.action)
            assertEquals(regionID, lineRoute.value(DeepLinkSandboxParameter.REGION))
            assertEquals(DeepLinkSandboxLanding.MAP_CAMERA_ONLY, lineRoute.landing)
        }

        val universal = route("HTTPS://AlongTheLine.Example/link/openLine?zoom=1&line=west-coast-2&region=taiwan")
        assertEquals(
            listOf(DeepLinkSandboxParameter.LINE, DeepLinkSandboxParameter.REGION, DeepLinkSandboxParameter.ZOOM),
            universal.parameters.map { it.parameter },
        )
        assertEquals(Registry.MIN_ZOOM_LEVEL.toString(), universal.value(DeepLinkSandboxParameter.ZOOM))
        assertEquals(listOf(DeepLinkSandboxParameter.ZOOM), universal.clampedParameters)

        val daily = route("alongtheline://openDailyChallenge/")
        assertEquals(today.toString(), daily.value(DeepLinkSandboxParameter.DAY))
        assertEquals(DeepLinkSandboxLanding.CHALLENGE_SANDBOX_SLOT, daily.landing)

        val old = route("alongtheline://openDailyChallenge?day=0&seed=0")
        assertEquals((today - Registry.DAILY_CHALLENGE_ARCHIVE_DAYS + 1L).toString(), old.value(DeepLinkSandboxParameter.DAY))
        assertEquals("0", old.value(DeepLinkSandboxParameter.SEED))
        assertEquals("4294967295", route("alongtheline://openDailyChallenge?seed=4294967295").value(DeepLinkSandboxParameter.SEED))

        val store = route("alongtheline://openStorePack?pack=allRegionsBundle")
        assertEquals(DeepLinkSandboxLanding.STORE_PAGE_AWAITING_TAP, store.landing)
        assertEquals("allRegionsBundle", store.value(DeepLinkSandboxParameter.PACK))

        val universalStore = route("https://alongtheline.example/link/openStorePack?pack=allRegionsBundle")
        assertEquals(DeepLinkSandboxLanding.STORE_PAGE_AWAITING_TAP, universalStore.landing)
        for (accepted in listOf(universal, daily, old, store, universalStore)) {
            assertFalse(accepted.purchaseTriggered)
            assertFalse(accepted.saveSlotWritten)
        }
    }

    @Test
    fun testRetiredAndUnlaunchedDeepLinksAreRejectedWithSafeFallback() {
        val retiredOrUnlaunched = listOf(
            "alongtheline://openRegion?region=japanTokyo",
            "alongtheline://openRegion?region=japanNagoya",
            "alongtheline://openRegion?region=japanKansai",
            "alongtheline://openRegion?region=rovaniemi",
            "https://alongtheline.example/link/openLine?region=japanTokyo&line=yamanote&zoom=10",
            "https://alongtheline.example/link/openLine?region=japanNagoya&line=higashiyama&zoom=10",
            "https://alongtheline.example/link/openLine?region=japanKansai&line=osaka-loop&zoom=10",
            "alongtheline://openStorePack?pack=regionPack.taiwan",
            "alongtheline://openStorePack?pack=regionPack.hongKong",
            "alongtheline://openStorePack?pack=regionPack.kyushuYamaguchi",
            "alongtheline://openStorePack?pack=regionPack.kansai",
            "alongtheline://openStorePack?pack=regionPack.japanKansai",
            "alongtheline://openStorePack?pack=regionPack.japanTokyo",
            "alongtheline://openStorePack?pack=regionPack.japanNagoya",
            "https://alongtheline.example/link/openStorePack?pack=regionPack.taiwan",
            "alongtheline://openStorePack?pack=starterFreeRegion.taiwan",
            "alongtheline://openStorePack?pack=starterFreeRegion.hongKong",
            "alongtheline://openStorePack?pack=starterFreeRegion.kyushuYamaguchi",
            "alongtheline://openStorePack?pack=starterFreeRegion.kansai",
            "alongtheline://openStorePack?pack=allRegionsBundle.taiwan",
            "alongtheline://openStorePack?pack=directPurchase",
        )
        for (raw in retiredOrUnlaunched) {
            val verdict = Engine.sanitize(raw, todayDayIndex = today)
            assertEquals(raw, DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE), verdict)
            assertNull(raw, verdict.landing)
            assertEquals(raw, DeepLinkSandboxRejectedFallback.IGNORE_SILENTLY, verdict.rejectedFallback)
            assertFalse(raw, verdict.purchaseTriggered)
            assertFalse(raw, verdict.saveSlotWritten)
            val formatted = Engine.format(verdict, id = "probe", raw = raw)
            assertTrue(
                raw,
                formatted.contains("verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none purchase=false saveWrite=false"),
            )
        }
        for (sideEffect in listOf(
            "alongtheline://openStorePack?pack=allRegionsBundle&autoBuy=1",
            "alongtheline://openStorePack?pack=allRegionsBundle&purchase=1",
            "alongtheline://openStorePack?pack=allRegionsBundle&restore=1",
        )) {
            val verdict = Engine.sanitize(sideEffect, todayDayIndex = today)
            assertEquals(sideEffect, DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT), verdict)
            assertNull(sideEffect, verdict.landing)
            assertEquals(sideEffect, DeepLinkSandboxRejectedFallback.IGNORE_SILENTLY, verdict.rejectedFallback)
            assertFalse(sideEffect, verdict.purchaseTriggered)
            assertFalse(sideEffect, verdict.saveSlotWritten)
        }
    }

    @Test
    fun testMaliciousLinksAreRejected() {
        val cases = listOf(
            "" to DeepLinkSandboxRejection.EMPTY_INPUT,
            "alongtheline:openRegion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_SCHEME,
            "http://alongtheline.example/link/openRegion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_SCHEME,
            "javascript://openRegion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_SCHEME,
            "alongtheline://openRegion?region=../taiwan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=%2E%2Etaiwan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai%00wan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai\u0000wan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai\\wan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai%5Cwan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion//?region=taiwan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai%2Fwan" to DeepLinkSandboxRejection.PATH_TRAVERSAL,
            "alongtheline://openRegion?region=tai wan" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "alongtheline://openRegion?region=taiwan#frag" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "alongtheline://openRegion?region=taïwan" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "alongtheline://openRegion?region=taiwan%20" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "https://user@alongtheline.example/link/openRegion?region=taiwan" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "https://alongtheline.example:443/link/openRegion?region=taiwan" to DeepLinkSandboxRejection.DISALLOWED_CHARACTER,
            "https://evil.test/link/openRegion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_HOST,
            "https://alongtheline.example/openRegion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_PATH,
            "https://alongtheline.example/link/openRegion/extra?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_PATH,
            "https://alongtheline.example/link/" to DeepLinkSandboxRejection.UNKNOWN_PATH,
            "alongtheline://openRegion/extra?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_PATH,
            "alongtheline://wipeSaves" to DeepLinkSandboxRejection.UNKNOWN_ACTION,
            "alongtheline://openregion?region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_ACTION,
            "alongtheline://openRegion?region=taiwan?zoom=3" to DeepLinkSandboxRejection.MALFORMED_QUERY,
            "alongtheline://openRegion?region" to DeepLinkSandboxRejection.MALFORMED_QUERY,
            "alongtheline://openRegion?region=" to DeepLinkSandboxRejection.MALFORMED_QUERY,
            "alongtheline://openRegion?region=taiwan&" to DeepLinkSandboxRejection.MALFORMED_QUERY,
            "alongtheline://openRegion?region=a=b" to DeepLinkSandboxRejection.MALFORMED_QUERY,
            "alongtheline://openStorePack?pack=allRegionsBundle&purchase=1" to DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT,
            "alongtheline://openDailyChallenge?saveSlot=1" to DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT,
            "alongtheline://openDailyChallenge?OVERWRITE=1" to DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT,
            "alongtheline://openStorePack?pack=allRegionsBundle&restore=1" to DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT,
            "alongtheline://openRegion?region=taiwan&seed=5" to DeepLinkSandboxRejection.UNKNOWN_PARAMETER,
            "alongtheline://openRegion?Region=taiwan" to DeepLinkSandboxRejection.UNKNOWN_PARAMETER,
            "alongtheline://openRegion?region=taiwan&region=hongKong" to DeepLinkSandboxRejection.DUPLICATE_PARAMETER,
            "alongtheline://openLine?region=taiwan" to DeepLinkSandboxRejection.MISSING_PARAMETER,
            "alongtheline://openStorePack" to DeepLinkSandboxRejection.MISSING_PARAMETER,
            "alongtheline://openRegion?region=osaka" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openLine?region=taiwan&line=West" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openLine?region=taiwan&line=1west" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openStorePack?pack=starterFreeRegion.taiwan" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openRegion?region=taiwan&zoom=08" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openRegion?region=taiwan&zoom=-1" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openDailyChallenge?seed=12345678901" to DeepLinkSandboxRejection.INVALID_VALUE,
            "alongtheline://openDailyChallenge?seed=4294967296" to DeepLinkSandboxRejection.OUT_OF_RANGE,
        )
        for ((raw, expected) in cases) {
            assertEquals(raw, expected, reason(raw))
        }
    }

    @Test
    fun testLengthLimitsAreExact() {
        val base = "alongtheline://openLine?region=taiwan&line="
        val atValueLimit = base + "a" + "b".repeat(Registry.MAX_QUERY_VALUE_CHARS.toInt() - 1)
        assertEquals(
            "128 chars pass the length check; a 48-char slug limit then applies",
            DeepLinkSandboxRejection.INVALID_VALUE,
            reason(atValueLimit),
        )
        assertEquals(DeepLinkSandboxRejection.VALUE_TOO_LONG, reason(atValueLimit + "b"))
        val fill = Registry.MAX_URL_CHARS.toInt() - Engine.charCount(base).toInt()
        assertEquals(DeepLinkSandboxRejection.VALUE_TOO_LONG, reason(base + "a".repeat(fill)))
        assertEquals(DeepLinkSandboxRejection.URL_TOO_LONG, reason(base + "a".repeat(fill + 1)))
        val nine = (0 until 9).joinToString("&") { "zoom=3" }
        assertEquals(DeepLinkSandboxRejection.TOO_MANY_PARAMETERS, reason("alongtheline://openRegion?$nine"))
        val slug = "a".repeat(Registry.MAX_LINE_ID_CHARS.toInt())
        assertEquals(slug, route("alongtheline://openLine?region=taiwan&line=$slug").value(DeepLinkSandboxParameter.LINE))
        assertEquals(DeepLinkSandboxRejection.INVALID_VALUE, reason("alongtheline://openLine?region=taiwan&line=${slug}a"))
    }

    @Test
    fun testComparisonIsByScalarNotCanonicalEquivalence() {
        assertEquals(DeepLinkSandboxRejection.DISALLOWED_CHARACTER, reason("alongtheline://openRegion?region=taiwan&zoom=\u212A"))
        assertEquals(DeepLinkSandboxRejection.DISALLOWED_CHARACTER, reason("https://alongtheline.example/link/openRegion?region=taiwan\u0301"))
        assertEquals(DeepLinkSandboxRejection.DISALLOWED_CHARACTER, reason("alongtheline://openRegion?region=taiwan.\u0301."))
        assertEquals(DeepLinkSandboxRejection.PATH_TRAVERSAL, reason("alongtheline://openRegion?region=taiwan.."))
    }

    // MARK: - Environments

    @Test
    fun testEnvironmentResolution() {
        fun resolve(
            channel: DeepLinkSandboxBuildChannel,
            store: DeepLinkSandboxStoreEnvironment,
            demo: Boolean,
        ): DeepLinkSandboxEnvironment = Engine.resolveEnvironment(
            DeepLinkSandboxLaunchSignals(buildChannel = channel, storeEnvironment = store, reviewDemoRequested = demo),
        )

        for (channel in DeepLinkSandboxBuildChannel.entries) {
            assertEquals(
                "a demo request never changes production",
                DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE,
                resolve(channel, DeepLinkSandboxStoreEnvironment.PRODUCTION, true),
            )
            assertEquals(
                DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE,
                resolve(channel, DeepLinkSandboxStoreEnvironment.PRODUCTION, false),
            )
        }
        assertEquals(
            DeepLinkSandboxEnvironment.APP_REVIEW_DEMO,
            resolve(DeepLinkSandboxBuildChannel.APP_STORE_RELEASE, DeepLinkSandboxStoreEnvironment.SANDBOX, true),
        )
        assertEquals(
            DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX,
            resolve(DeepLinkSandboxBuildChannel.APP_STORE_RELEASE, DeepLinkSandboxStoreEnvironment.SANDBOX, false),
        )
        assertEquals(
            DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA,
            resolve(DeepLinkSandboxBuildChannel.TEST_FLIGHT_BETA, DeepLinkSandboxStoreEnvironment.SANDBOX, false),
        )
        assertEquals(
            DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA,
            resolve(DeepLinkSandboxBuildChannel.TEST_FLIGHT_BETA, DeepLinkSandboxStoreEnvironment.SANDBOX, true),
        )
        assertEquals(
            DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX,
            resolve(DeepLinkSandboxBuildChannel.DEBUG, DeepLinkSandboxStoreEnvironment.XCODE, true),
        )
        assertEquals(
            DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX,
            resolve(DeepLinkSandboxBuildChannel.DEBUG, DeepLinkSandboxStoreEnvironment.SANDBOX, false),
        )
    }

    @Test
    fun testSandboxAndReviewNeverTouchTheMainSaveOrRealNumbers() {
        for (environment in listOf(DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX, DeepLinkSandboxEnvironment.APP_REVIEW_DEMO)) {
            val rule = Engine.policy(environment)
            assertFalse(environment.rawValue, rule.revenueAnalyticsAllowed)
            assertFalse(environment.rawValue, rule.leaderboardUploadAllowed)
            assertEquals(environment.rawValue, DeepLinkSandboxSaveTarget.PREVIEW_SLOT, rule.saveTarget)
            assertFalse(environment.rawValue, rule.exportableToMainSave)
        }
        assertTrue(Engine.policy(DeepLinkSandboxEnvironment.APP_REVIEW_DEMO).demoShowcaseUnlocked)
        assertFalse(Engine.policy(DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX).demoShowcaseUnlocked)
        assertEquals(
            "until launch the most restrictive policy holds",
            Engine.policy(DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX),
            Engine.policy(null),
        )
        val production = Engine.policy(DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE)
        assertTrue(production.revenueAnalyticsAllowed && production.leaderboardUploadAllowed && production.exportableToMainSave)
        assertEquals(DeepLinkSandboxSaveTarget.MAIN_SAVE, production.saveTarget)
        val beta = Engine.policy(DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA)
        assertFalse(beta.revenueAnalyticsAllowed)
        assertEquals(DeepLinkSandboxSaveTarget.MAIN_SAVE, beta.saveTarget)

        val sandbox = Engine.runSandboxScript("launch debug sandbox 0;save*5;revenue*3;board*2;export*2")
        assertEquals(0L, sandbox.mainSaveWrites)
        assertEquals(5L, sandbox.previewWrites)
        assertEquals(0L, sandbox.revenueSent + sandbox.leaderboardSent + sandbox.exports)
        assertEquals(3L, sandbox.revenueBlocked)
        assertEquals(2L, sandbox.leaderboardBlocked)
        assertEquals(2L, sandbox.exportsRejected)

        val early = Engine.runSandboxScript("save;revenue;launch appStoreRelease production 0;save")
        assertEquals("a write before launch goes to the preview slot", 1L, early.previewWrites)
        assertEquals(1L, early.revenueBlocked)
        assertEquals(1L, early.mainSaveWrites)

        val latched = Engine.runSandboxScript("launch appStoreRelease sandbox 1;launch appStoreRelease production 0;launch testFlightBeta sandbox 0;export")
        assertEquals(DeepLinkSandboxEnvironment.APP_REVIEW_DEMO, latched.environment)
        assertEquals(2L, latched.relatchRejected)
        assertEquals(1L, latched.exportsRejected)

        assertThrowsScriptError { Engine.runSandboxScript("launch debug moon 0") }
        assertThrowsScriptError { Engine.runSandboxScript("save extra") }
        assertThrowsScriptError { Engine.runSandboxScript("fly") }
        assertThrowsScriptError { Engine.runSandboxScript("save*0") }
    }

    // MARK: - Share cards

    @Test
    fun testShareCardRedactsBeforeAndAfter() {
        val before = DeepLinkSandboxShareCardInput(
            text = "Line at 22.6273,120.3014 file:///private/var/a.json /home/p/x 3F2504E0-4F89-11D3-9A0C-0305E82C3301 " +
                "udid=abc deadbeef0123 me@mail.test Simulator v1.2 ok/fine",
            regionName = "",
            latitudeMicroDegrees = 22_627_300L,
            longitudeMicroDegrees = 120_301_400L,
        )
        val after = Engine.redact(before)
        assertEquals("Line at [loc] [path] [path] [id] [id] [id] [email] [word] v1.2 ok/fine", after.text)
        assertEquals("~22N120E", after.area)
        assertEquals(DeepLinkSandboxCoordinateHandling.COARSENED, after.coordinate)
        assertEquals(listOf(2L, 1L, 3L, 1L, 1L), listOf(after.pathCount, after.emailCount, after.idCount, after.locCount, after.wordCount))
        assertEquals(8L, after.totalRedactions)
        for (leak in listOf("22627300", "120301400", "22.6273", "3F2504E0", "private", "home", "mail.test", "Simulator")) {
            assertFalse(leak, after.text.contains(leak) || after.area.contains(leak))
        }

        val named = Engine.redact(
            DeepLinkSandboxShareCardInput(
                text = "Hello",
                regionName = "Kaohsiung",
                latitudeMicroDegrees = 22_627_300L,
                longitudeMicroDegrees = 120_301_400L,
            ),
        )
        assertEquals("Kaohsiung", named.area)
        assertEquals(DeepLinkSandboxCoordinateHandling.DROPPED_FOR_REGION_NAME, named.coordinate)
        assertEquals("Hello", named.text)

        val south = Engine.redact(
            DeepLinkSandboxShareCardInput(text = "", latitudeMicroDegrees = -999_999L, longitudeMicroDegrees = -180_000_000L),
        )
        assertEquals("~0S180W", south.area)

        val broken = Engine.redact(
            DeepLinkSandboxShareCardInput(text = "x", latitudeMicroDegrees = Long.MIN_VALUE, longitudeMicroDegrees = 0L),
        )
        assertEquals("none", broken.area)
        assertEquals(DeepLinkSandboxCoordinateHandling.INVALID_DROPPED, broken.coordinate)

        val halfCoordinate = Engine.redact(DeepLinkSandboxShareCardInput(text = "x", latitudeMicroDegrees = 1L))
        assertEquals(DeepLinkSandboxCoordinateHandling.INVALID_DROPPED, halfCoordinate.coordinate)
        assertEquals(DeepLinkSandboxCoordinateHandling.NONE, Engine.redact(DeepLinkSandboxShareCardInput(text = "x")).coordinate)

        val long = Engine.redact(DeepLinkSandboxShareCardInput(text = "車".repeat(400)))
        assertEquals(Registry.MAX_SHARE_TEXT_CHARS, Engine.charCount(long.text))

        // Supplementary Unicode scalars truncate cleanly by scalar count without splitting surrogate pairs.
        val supplementary = Engine.redact(DeepLinkSandboxShareCardInput(text = "\uD83D\uDE86".repeat(300)))
        assertEquals(Registry.MAX_SHARE_TEXT_CHARS, Engine.charCount(supplementary.text))
        assertEquals(Registry.MAX_SHARE_TEXT_CHARS.toInt() * 2, supplementary.text.length)

        assertEquals("spaces are kept as they were", "a  b", Engine.redact(DeepLinkSandboxShareCardInput(text = "a  b")).text)
        assertEquals("/x 0.12 [word]", Engine.redact(DeepLinkSandboxShareCardInput(text = "/x 0.12 DEBUG")).text)
        assertEquals("\u212A", Engine.redact(DeepLinkSandboxShareCardInput(text = "\u212A")).text)
    }

    @Test
    fun testShareScriptsParse() {
        val card = Engine.parseShareScript("region=Tainan;lat=-1;lon=2;text=a;b")
        assertEquals(
            DeepLinkSandboxShareCardInput(text = "a;b", regionName = "Tainan", latitudeMicroDegrees = -1L, longitudeMicroDegrees = 2L),
            card,
        )
        assertThrowsScriptError { Engine.parseShareScript("region=Tainan") }
        assertThrowsScriptError { Engine.parseShareScript("lat=x;text=a") }
        assertThrowsScriptError { Engine.parseShareScript("height=3;text=a") }
    }

    // MARK: - Decision text and determinism

    @Test
    fun testReferenceLinesAreInTheDecisionVerbatim() {
        val decision = repoText("docs/decisions/1653.md")
        assertTrue(
            decision.startsWith("### 1653. App Store 1.0 深層連結淨化白名單對齊 IAP-0 四區與單一全地圖解鎖（APPSTORE-DEEPLINK-SANDBOX-GUARD-ALIGN）\n"),
        )
        val block = decision.substringAfter("```text\n").substringBefore("```")
        assertEquals(Engine.referenceLines(), block.split("\n").filter { it.isNotEmpty() })
        for (boundary in listOf("舊版功能與既有契約邊界", "1522", "1526", "1535", "1560", "1565", "1649")) {
            assertTrue(boundary, decision.contains(boundary))
        }
    }

    @Test
    fun testDeterministicEqualityAndHashable() {
        assertEquals(Engine.referenceLines(), Engine.referenceLines())
        assertEquals(Registry.standardScenarios.size, Registry.standardScenarios.toSet().size)
        assertEquals(Registry.standardAuditCases.size, Registry.standardAuditCases.toSet().size)
        assertEquals(Registry.constants.size, Registry.constants.toSet().size)
        assertEquals(1, DeepLinkSandboxRejectedFallback.entries.toSet().size)
        val reviewCase = Registry.standardAuditCases.first { it.id == "sb-03-review-demo-latched" }
        val ledger1 = Engine.runSandboxScript(reviewCase.input)
        val ledger2 = Engine.runSandboxScript(reviewCase.input)
        assertEquals(ledger1, ledger2)
        assertEquals(ledger1.hashCode(), ledger2.hashCode())
        val accepted = route("alongtheline://openRegion?region=taiwan&zoom=99")
        val verdicts = setOf<DeepLinkSandboxLinkVerdict>(
            DeepLinkSandboxLinkVerdict.Accepted(accepted),
            DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.PATH_TRAVERSAL),
            DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.PATH_TRAVERSAL),
        )
        assertEquals(2, verdicts.size)
    }

    // MARK: - Cross-platform zero-drift checks against original Swift source files

    @Test
    fun swiftSpecConstantsTablesEnumsAndDigestMatchKotlinByteForByte() {
        val specSource = repoText("Sources/GamePresentation/AppStoreDeepLinkSandboxGuardSpec.swift")
        val engineSource = repoText("Sources/GamePresentation/AppStoreDeepLinkSandboxGuardEngine.swift")
        val iapSpecSource = repoText("Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift")
        val str = "\"((?:[^\"\\\\]|\\\\.)*)\""

        fun parseEnumCases(source: String, name: String): List<String> {
            val block = Regex("""public enum $name: String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
                .find(source)!!.groupValues[1]
            return Regex("""(?m)^ {4}case (\w+)$""").findAll(block).map { it.groupValues[1] }.toList()
        }

        // 1. All 13 Swift String enums match Kotlin enums in exact order and rawValue
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxValueSource"), DeepLinkSandboxValueSource.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxAction"), DeepLinkSandboxAction.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxParameter"), DeepLinkSandboxParameter.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxLanding"), DeepLinkSandboxLanding.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxRejection"), DeepLinkSandboxRejection.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxRejectedFallback"), DeepLinkSandboxRejectedFallback.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxEnvironment"), DeepLinkSandboxEnvironment.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxStoreEnvironment"), DeepLinkSandboxStoreEnvironment.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxBuildChannel"), DeepLinkSandboxBuildChannel.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxSaveTarget"), DeepLinkSandboxSaveTarget.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxRedactionKind"), DeepLinkSandboxRedactionKind.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxCoordinateHandling"), DeepLinkSandboxCoordinateHandling.entries.map { it.rawValue })
        assertEquals(parseEnumCases(specSource, "DeepLinkSandboxCaseKind"), DeepLinkSandboxCaseKind.entries.map { it.rawValue })

        // 2. All 19 Int64 constants match Kotlin Long constants
        val swiftInts = Regex("""(?m)public static let (\w+): Int64 = (-?[0-9_]+)\s*$""")
            .findAll(specSource)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        val kotlinInts = mapOf(
            "decisionNumber" to Registry.DECISION_NUMBER,
            "alignedDecisionNumber" to Registry.ALIGNED_DECISION_NUMBER,
            "microDegreesPerDegree" to Registry.MICRO_DEGREES_PER_DEGREE,
            "latitudeLimitMicroDegrees" to Registry.LATITUDE_LIMIT_MICRO_DEGREES,
            "longitudeLimitMicroDegrees" to Registry.LONGITUDE_LIMIT_MICRO_DEGREES,
            "uuidLength" to Registry.UUID_LENGTH,
            "seedMaximum" to Registry.SEED_MAXIMUM,
            "maxURLChars" to Registry.MAX_URL_CHARS,
            "maxQueryValueChars" to Registry.MAX_QUERY_VALUE_CHARS,
            "maxQueryItems" to Registry.MAX_QUERY_ITEMS,
            "maxNumberDigits" to Registry.MAX_NUMBER_DIGITS,
            "maxLineIDChars" to Registry.MAX_LINE_ID_CHARS,
            "minZoomLevel" to Registry.MIN_ZOOM_LEVEL,
            "maxZoomLevel" to Registry.MAX_ZOOM_LEVEL,
            "dailyChallengeArchiveDays" to Registry.DAILY_CHALLENGE_ARCHIVE_DAYS,
            "maxShareTextChars" to Registry.MAX_SHARE_TEXT_CHARS,
            "deviceHexRunMinimum" to Registry.DEVICE_HEX_RUN_MINIMUM,
            "coordinateFractionDigits" to Registry.COORDINATE_FRACTION_DIGITS,
            "referenceTodayDayIndex" to Registry.REFERENCE_TODAY_DAY_INDEX,
        )
        assertEquals(19, swiftInts.size)
        assertEquals(swiftInts, kotlinInts)

        // 3. All 4 String constants and 4 [String] lists match Swift verbatim
        fun swiftStringConst(name: String): String =
            swiftUnescape(Regex("""public static let $name: String = $str""").find(specSource)!!.groupValues[1])

        assertEquals(swiftStringConst("customScheme"), Registry.CUSTOM_SCHEME)
        assertEquals(swiftStringConst("universalLinkScheme"), Registry.UNIVERSAL_LINK_SCHEME)
        assertEquals(swiftStringConst("universalLinkHost"), Registry.UNIVERSAL_LINK_HOST)
        assertEquals(swiftStringConst("universalLinkPathPrefix"), Registry.UNIVERSAL_LINK_PATH_PREFIX)

        fun swiftStringList(name: String): List<String> {
            val block = Regex("""(?m)public static let $name: \[String] = \[(.*?)]\s*$""", RegexOption.DOT_MATCHES_ALL)
                .find(specSource)!!.groupValues[1]
            return Regex(str).findAll(block).map { swiftUnescape(it.groupValues[1]) }.toList()
        }
        assertEquals(swiftStringList("forbiddenSideEffectKeys"), Registry.forbiddenSideEffectKeys)
        assertEquals(swiftStringList("traversalMarkers"), Registry.traversalMarkers)
        assertEquals(swiftStringList("deviceKeys"), Registry.deviceKeys)
        assertEquals(swiftStringList("forbiddenShareMarkers"), Registry.forbiddenShareMarkers)

        // 4. Single-source-of-truth derivation of allowedRegionIDs & allowedPackIDs
        assertTrue(specSource.contains("public static let allowedRegionIDs: [String] = AppStoreIAPEntitlementRegistry.regions.map(\\.rawValue)"))
        assertTrue(specSource.contains("public static let allowedPackIDs: [String] = AppStoreIAPEntitlementRegistry.storeKitProductKinds.map(\\.rawValue)"))
        val swiftIapRegions = parseEnumCases(iapSpecSource, "IAPRegion")
        assertEquals(swiftIapRegions, Registry.allowedRegionIDs)
        val kotlinSpecSource = StringsAndWiringTestSources.source("AppStoreDeepLinkSandboxGuardSpec.kt")
        assertTrue(kotlinSpecSource.contains("IapEntitlementRegistry.regions.map"))
        assertTrue(kotlinSpecSource.contains("IapEntitlementRegistry.storeProductKinds.map"))

        // 5. requiredParameters, optionalParameters, and landing tables match Swift
        fun parseParamTable(fnName: String): Map<String, List<String>> {
            val body = Regex("""func $fnName\(of action: DeepLinkSandboxAction\)[^{]*\{(.*?)\n {4}}""", RegexOption.DOT_MATCHES_ALL)
                .find(specSource)!!.groupValues[1]
            return Regex("""case \.(\w+): return \[([^\]]*)]""").findAll(body).associate { m ->
                m.groupValues[1] to Regex("""\.(\w+)""").findAll(m.groupValues[2]).map { it.groupValues[1] }.toList()
            }
        }
        assertEquals(
            parseParamTable("requiredParameters"),
            DeepLinkSandboxAction.entries.associate { action ->
                action.rawValue to Registry.requiredParameters(action).map { it.rawValue }
            },
        )
        assertEquals(
            parseParamTable("optionalParameters"),
            DeepLinkSandboxAction.entries.associate { action ->
                action.rawValue to Registry.optionalParameters(action).map { it.rawValue }
            },
        )
        val landingBody = Regex("""func landing\(of action: DeepLinkSandboxAction\)[^{]*\{(.*?)\n {4}}""", RegexOption.DOT_MATCHES_ALL)
            .find(specSource)!!.groupValues[1]
        val swiftLanding = LinkedHashMap<String, String>()
        for (m in Regex("""case ([.\w, ]+): return \.(\w+)""").findAll(landingBody)) {
            val target = m.groupValues[2]
            for (actionMatch in Regex("""\.(\w+)""").findAll(m.groupValues[1])) {
                swiftLanding[actionMatch.groupValues[1]] = target
            }
        }
        assertEquals(
            swiftLanding,
            DeepLinkSandboxAction.entries.associate { it.rawValue to Registry.landing(it).rawValue },
        )

        // 6. Constants table (16), pending assumptions (16), scenarios (12), and audit cases (18)
        val swiftConstRows = Regex("""DeepLinkSandboxConstant\(name: "(\w+)", value: (\w+), source: \.(\w+), note: $str\)""")
            .findAll(specSource).map { m ->
                DeepLinkSandboxConstant(
                    name = m.groupValues[1],
                    value = swiftInts.getValue(m.groupValues[2]),
                    source = DeepLinkSandboxValueSource.fromRaw(m.groupValues[3])!!,
                    note = swiftUnescape(m.groupValues[4]),
                )
            }.toList()
        assertEquals(16, swiftConstRows.size)
        assertEquals(swiftConstRows, Registry.constants)

        val swiftPendingRows = Regex(
            """DeepLinkSandboxPendingAssumption\(key: $str, gameDefault: $str, source: \.(\w+), note: $str\)""",
        ).findAll(specSource).map { m ->
            DeepLinkSandboxPendingAssumption(
                key = swiftUnescape(m.groupValues[1]),
                gameDefault = swiftUnescape(m.groupValues[2]),
                source = DeepLinkSandboxValueSource.fromRaw(m.groupValues[3])!!,
                note = swiftUnescape(m.groupValues[4]),
            )
        }.toList()
        assertEquals(16, swiftPendingRows.size)
        assertEquals(swiftPendingRows, Registry.pendingAssumptions)

        val swiftScenarios = Regex(
            """DeepLinkSandboxScenario\(id: $str, title: $str, guideline: $str, caseIDs: \[([^\]]*)]\)""",
        ).findAll(specSource).map { m ->
            DeepLinkSandboxScenario(
                id = swiftUnescape(m.groupValues[1]),
                title = swiftUnescape(m.groupValues[2]),
                guideline = swiftUnescape(m.groupValues[3]),
                caseIDs = Regex(str).findAll(m.groupValues[4]).map { swiftUnescape(it.groupValues[1]) }.toList(),
            )
        }.toList()
        assertEquals(12, swiftScenarios.size)
        assertEquals(swiftScenarios, Registry.standardScenarios)

        val swiftCases = Regex(
            """DeepLinkSandboxAuditCase\(id: $str, kind: \.(\w+), input: $str, expected: $str\)""",
        ).findAll(specSource).map { m ->
            DeepLinkSandboxAuditCase(
                id = swiftUnescape(m.groupValues[1]),
                kind = DeepLinkSandboxCaseKind.fromRaw(m.groupValues[2])!!,
                input = swiftUnescape(m.groupValues[3]),
                expected = swiftUnescape(m.groupValues[4]),
            )
        }.toList()
        assertEquals(18, swiftCases.size)
        assertEquals(swiftCases, Registry.standardAuditCases)

        // 7. FNV-1a 64 digest pin in Swift Spec matches Kotlin constant and live computation
        val swiftDigestHex = Regex("""public static let standardCasesDigestFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)""")
            .find(specSource)!!.groupValues[1].replace("_", "").lowercase()
        assertEquals(swiftDigestHex, Engine.hex16Lower(Registry.STANDARD_CASES_DIGEST_FNV1A64))
        assertEquals(swiftDigestHex, Engine.hex16Lower(Engine.fnv1a64(Engine.referenceLines().joinToString("\n"))))

        // 8. Source hash lock on both Swift files (catches any formula or table edit on iOS)
        assertEquals(
            "AppStoreDeepLinkSandboxGuardSpec.swift changed — port the change to Kotlin before updating this lock",
            "e0bec20a1e26348a",
            Engine.hex16Lower(Engine.fnv1a64(stripSwiftCommentsAndSpace(specSource))),
        )
        assertEquals(
            "AppStoreDeepLinkSandboxGuardEngine.swift changed — port the change to Kotlin before updating this lock",
            "2d9391c1cef127df",
            Engine.hex16Lower(Engine.fnv1a64(stripSwiftCommentsAndSpace(engineSource))),
        )
    }

    private fun stripKotlinCommentsAndStrings(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        while (i < source.length) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append("\"\"")
                    i += 1
                    while (i < source.length) {
                        val ch = source[i]
                        if (ch == '\\' && i + 1 < source.length) {
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '/' -> {
                    i += 2
                    while (i < source.length && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < source.length && depth > 0) {
                        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < source.length && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            if (source[i] == '\n') out.append('\n')
                            i += 1
                        }
                    }
                }
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    @Test
    fun bothKotlinFilesArePureIntegerWithoutPlatformImports() {
        for (name in listOf("AppStoreDeepLinkSandboxGuardSpec.kt", "AppStoreDeepLinkSandboxGuardEngine.kt")) {
            val code = stripKotlinCommentsAndStrings(StringsAndWiringTestSources.source(name))
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("kotlin.math.", "io.github.a91453.railwaygame.AppStoreDeepLinkSandboxGuard")
            assertTrue("$name imports $imports", imports.all { imp -> allowed.any(imp::startsWith) })
            assertFalse("$name has floating-point", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|(?<![0-9a-fA-FxX_])\d[\d_]*[fF]\b""").containsMatchIn(code))
            assertFalse("$name names platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }
}
