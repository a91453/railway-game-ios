package io.github.a91453.railwaygame

import android.app.Activity
import java.io.File
import java.security.GeneralSecurityException
import java.security.ProviderException
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2605: offline-safe Android Keystore HMAC-SHA256 integrity layer for
 * the local Play entitlement cache, repackaged FLAG_DEBUGGABLE guard, and R8
 * obfuscation / non-blocking smoke-test invariants.
 */
class EntitlementCacheSignerTest {
    private val pkg = "io.github.a91453.railwaygame"
    private val samplePaidRecord: String by lazy {
        val machine = PlayEntitlementStateMachine(
            PlayStoreConfiguration(
                allRegionsProductId = PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID,
                isPaywallEnabled = true,
                licensingPublicKey = TEST_LICENSING_KEY,
            ),
        )
        val paid = PlayPurchaseSummary(
            productIds = listOf(PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID),
            purchaseToken = "verified-test-token",
            purchaseTimeMillis = 1_700_000_000_000L,
            state = PlayPurchaseState.PURCHASED,
            isAcknowledged = true,
            isSignatureValid = true,
        )
        PlayEntitlementCodec.encode(machine.queryAnswered(PlayEntitlementState(), PlayQueryAnswer.Listed(listOf(paid)), 1_700_000_000L).state)
    }

    /** In-memory HMAC-SHA256 key provider emulating non-exportable Android Keystore semantics on the JVM. */
    private class FakeKeyProvider(
        initialSecret: ByteArray? = null,
    ) : EntitlementHmacKeyProvider {
        private var secret: ByteArray? = initialSecret?.copyOf()
        var failHasKey: Boolean = false
        var failCompute: Boolean = false
        var failWithProviderException: Boolean = false
        var computeCalls: Int = 0
        var ensureCalls: Int = 0

        override fun hasKey(): Boolean {
            if (failHasKey) throwFailure()
            return secret != null
        }

        override fun ensureKey(): Boolean {
            ensureCalls += 1
            if (failCompute) throwFailure()
            if (secret == null) {
                secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
            }
            return true
        }

        override fun computeMac(data: ByteArray): ByteArray {
            computeCalls += 1
            if (failCompute) throwFailure()
            if (secret == null) {
                secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
            }
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(secret, "HmacSHA256"))
            return mac.doFinal(data)
        }

        private fun throwFailure(): Nothing {
            if (failWithProviderException) throw ProviderException("simulated keystore daemon unavailable")
            throw GeneralSecurityException("simulated keystore error")
        }
    }

    /** In-memory SharedPreferences equivalent for JVM tests. */
    private class FakeKeyValueStore : EntitlementKeyValueStore {
        val strings = LinkedHashMap<String, String>()
        val ints = LinkedHashMap<String, Int>()
        val booleans = LinkedHashMap<String, Boolean>()
        var commitCount: Int = 0

        override fun getString(key: String): String? = strings[key]

        override fun getInt(key: String, defaultValue: Int): Int = ints[key] ?: defaultValue

        override fun getBoolean(key: String, defaultValue: Boolean): Boolean = booleans[key] ?: defaultValue

        override fun commit(record: String?, mac: String?, macVersion: Int?, signingEnforced: Boolean) {
            commitCount += 1
            if (record == null) strings.remove(SignedPlayEntitlementStorage.KEY_RECORD) else strings[SignedPlayEntitlementStorage.KEY_RECORD] = record
            if (mac == null) strings.remove(SignedPlayEntitlementStorage.KEY_MAC) else strings[SignedPlayEntitlementStorage.KEY_MAC] = mac
            if (macVersion == null) ints.remove(SignedPlayEntitlementStorage.KEY_MAC_VERSION) else ints[SignedPlayEntitlementStorage.KEY_MAC_VERSION] = macVersion
            booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED] = signingEnforced
        }

        fun cloneForAnotherDevice(): FakeKeyValueStore = FakeKeyValueStore().also { copy ->
            copy.strings.putAll(strings)
            copy.ints.putAll(ints)
            copy.booleans.putAll(booleans)
        }
    }

    private fun fixedKey(seed: Byte): FakeKeyProvider = FakeKeyProvider(ByteArray(32) { (seed + it).toByte() })

    private fun storage(
        store: FakeKeyValueStore = FakeKeyValueStore(),
        keyProvider: FakeKeyProvider = FakeKeyProvider(),
        packageName: String = pkg,
        isDebugBuild: Boolean = false,
        isFlagDebuggable: Boolean = false,
    ) = SignedPlayEntitlementStorage(
        store = store,
        keyProvider = keyProvider,
        packageName = packageName,
        isDebugBuild = isDebugBuild,
        isFlagDebuggable = isFlagDebuggable,
        writeDispatcher = Dispatchers.Unconfined,
    )

    // MARK: - EntitlementCacheSigner (pure crypto / framing)

    @Test
    fun signer_roundTrips_andRejectsPayloadPackageOrKeyTampering() {
        val deviceA = fixedKey(1)
        val deviceB = fixedKey(2)
        val mac = EntitlementCacheSigner.sign(deviceA, pkg, samplePaidRecord)

        assertTrue(EntitlementCacheSigner.verify(deviceA, pkg, samplePaidRecord, mac))
        assertFalse("1-char payload mutation must fail", EntitlementCacheSigner.verify(deviceA, pkg, "$samplePaidRecord ", mac))
        assertFalse("boolean tamper must fail", EntitlementCacheSigner.verify(deviceA, pkg, samplePaidRecord.replace("false", "true"), mac))
        assertFalse("different packageName must fail", EntitlementCacheSigner.verify(deviceA, "com.pirate.clone", samplePaidRecord, mac))
        assertFalse("different device key must fail", EntitlementCacheSigner.verify(deviceB, pkg, samplePaidRecord, mac))
    }

    @Test
    fun signer_messageFramingIsUnambiguous_andMalformedMacsFailClosed() {
        val key = fixedKey(7)
        val msg1 = EntitlementCacheSigner.buildSignedMessage("ab", "c")
        val msg2 = EntitlementCacheSigner.buildSignedMessage("a", "bc")
        assertFalse("length-prefixed framing must separate packageName and payload", msg1.contentEquals(msg2))
        assertNotEquals(EntitlementCacheSigner.sign(key, "ab", "c"), EntitlementCacheSigner.sign(key, "a", "bc"))

        val shortMac = Base64.getEncoder().encodeToString(ByteArray(31))
        val longMac = Base64.getEncoder().encodeToString(ByteArray(33))
        for (bad in listOf("", "   ", "not-valid-base64!!!", shortMac, longMac)) {
            assertFalse("malformed MAC '$bad' must be rejected", EntitlementCacheSigner.verify(key, pkg, samplePaidRecord, bad))
        }

        val noKey = FakeKeyProvider(initialSecret = null)
        val validMac = EntitlementCacheSigner.sign(key, pkg, samplePaidRecord)
        assertFalse("verify must fail without creating a key when none exists", EntitlementCacheSigner.verify(noKey, pkg, samplePaidRecord, validMac))
        assertFalse(noKey.hasKey())
    }

    // MARK: - RuntimeIntegrityPolicy (FLAG_DEBUGGABLE repackaging vs bundletool smoke tests)

    @Test
    fun runtimeIntegrityPolicy_flagsOnlyReleaseWithFlagDebuggable() {
        // Genuine release (Play Store AND local bundletool arm64 smoke test): allowed.
        assertFalse(RuntimeIntegrityPolicy.isRepackagedDebuggable(isDebugBuild = false, isFlagDebuggable = false))
        assertFalse(RuntimeIntegrityPolicy.isGenuineDebugBuild(isDebugBuild = false, isFlagDebuggable = false))

        // Genuine debug build: allowed.
        assertFalse(RuntimeIntegrityPolicy.isRepackagedDebuggable(isDebugBuild = true, isFlagDebuggable = true))
        assertTrue(RuntimeIntegrityPolicy.isGenuineDebugBuild(isDebugBuild = true, isFlagDebuggable = true))

        // Repackaged release APK with android:debuggable="true" injected: detected!
        assertTrue(RuntimeIntegrityPolicy.isRepackagedDebuggable(isDebugBuild = false, isFlagDebuggable = true))
        assertFalse(RuntimeIntegrityPolicy.isGenuineDebugBuild(isDebugBuild = false, isFlagDebuggable = true))

        // Debug build without runtime flag: not repackaged release, not genuine debug.
        assertFalse(RuntimeIntegrityPolicy.isRepackagedDebuggable(isDebugBuild = true, isFlagDebuggable = false))
        assertFalse(RuntimeIntegrityPolicy.isGenuineDebugBuild(isDebugBuild = true, isFlagDebuggable = false))
    }

    // MARK: - SignedPlayEntitlementStorage (offline, tamper, migration, repackaging)

    @Test
    fun freshInstall_armsEnforcementAndKeystore_thenSignedRoundTripWorksOffline() = runBlocking {
        val store = FakeKeyValueStore()
        val key = FakeKeyProvider()
        val signed = storage(store, key)

        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.EMPTY, signed.lastLoadOutcome)
        assertTrue("fresh install provisions keystore alias", key.hasKey())
        assertEquals(true, store.booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED])

        signed.save(samplePaidRecord)
        assertEquals(samplePaidRecord, store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        assertNotNull(store.strings[SignedPlayEntitlementStorage.KEY_MAC])
        assertEquals(EntitlementCacheSigner.FORMAT_VERSION, store.ints[SignedPlayEntitlementStorage.KEY_MAC_VERSION])

        // Offline restart verifies locally with zero network.
        val reloaded = signed.load()
        assertEquals(samplePaidRecord, reloaded)
        assertEquals(EntitlementCacheLoadOutcome.VALID_SIGNED, signed.lastLoadOutcome)
    }

    @Test
    fun manualXmlEdit_onRootedDevice_isRejectedAndCleared() = runBlocking {
        val store = FakeKeyValueStore()
        val key = FakeKeyProvider()
        val signed = storage(store, key)
        signed.save(PlayEntitlementCodec.encode(PlayEntitlementState()))

        // Root attacker edits play_entitlement.xml to inject a fake paid purchase.
        store.strings[SignedPlayEntitlementStorage.KEY_RECORD] = samplePaidRecord

        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, signed.lastLoadOutcome)
        assertNull("tampered record must be cleared", store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        assertNull("tampered MAC must be cleared", store.strings[SignedPlayEntitlementStorage.KEY_MAC])
        assertEquals(true, store.booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED])
    }

    @Test
    fun copiedXml_fromAnotherDevice_orWrongPackage_isRejectedAndCleared() = runBlocking {
        val deviceAStore = FakeKeyValueStore()
        val deviceA = storage(deviceAStore, fixedKey(11), packageName = pkg)
        deviceA.save(samplePaidRecord)

        // Copied to device B (different non-exportable Keystore key).
        val deviceBStore = deviceAStore.cloneForAnotherDevice()
        val deviceB = storage(deviceBStore, fixedKey(22), packageName = pkg)
        assertNull(deviceB.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, deviceB.lastLoadOutcome)
        assertNull(deviceBStore.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        // Copied to a fresh device C with no Keystore key at all yet.
        val deviceCStore = deviceAStore.cloneForAnotherDevice()
        val deviceC = storage(deviceCStore, FakeKeyProvider(initialSecret = null), packageName = pkg)
        assertNull(deviceC.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, deviceC.lastLoadOutcome)
        assertNull(deviceCStore.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        // Re-signed APK under a different applicationId even with the same key.
        val clonedPkgStore = deviceAStore.cloneForAnotherDevice()
        val clonedPkg = storage(clonedPkgStore, fixedKey(11), packageName = "com.example.repackaged")
        assertNull(clonedPkg.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, clonedPkg.lastLoadOutcome)
        assertNull(clonedPkgStore.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        // Unknown / downgraded MAC version.
        val badVersionStore = deviceAStore.cloneForAnotherDevice().apply {
            ints[SignedPlayEntitlementStorage.KEY_MAC_VERSION] = 99
        }
        val badVersion = storage(badVersionStore, fixedKey(11), packageName = pkg)
        assertNull(badVersion.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, badVersion.lastLoadOutcome)
        assertNull(badVersionStore.strings[SignedPlayEntitlementStorage.KEY_RECORD])
    }

    @Test
    fun macStrippingDowngradeAttack_isBlockedEvenIfPrefsFlagsAreDeleted() = runBlocking {
        val store = FakeKeyValueStore()
        val key = FakeKeyProvider()
        val signed = storage(store, key)
        assertNull(signed.load()) // First launch creates Keystore key + signing_enforced=true.

        // Attack 1: attacker drops a forged unsigned record while signing_enforced is true.
        store.strings[SignedPlayEntitlementStorage.KEY_RECORD] = samplePaidRecord
        store.strings.remove(SignedPlayEntitlementStorage.KEY_MAC)
        store.ints.remove(SignedPlayEntitlementStorage.KEY_MAC_VERSION)
        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_MISSING_SIGNATURE, signed.lastLoadOutcome)
        assertNull(store.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        // Attack 2: attacker wipes ALL XML flags including signing_enforced to mimic a legacy upgrade,
        // but the out-of-band Android Keystore alias STILL exists on the device!
        store.strings.clear()
        store.ints.clear()
        store.booleans.clear()
        store.strings[SignedPlayEntitlementStorage.KEY_RECORD] = samplePaidRecord
        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_MISSING_SIGNATURE, signed.lastLoadOutcome)
        assertNull(store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        assertEquals(true, store.booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED])
    }

    @Test
    fun legacyUnsignedRecord_migratesOnceForOfflineUpgrader_thenEnforcesMac() {
        val store = FakeKeyValueStore().apply {
            strings[SignedPlayEntitlementStorage.KEY_RECORD] = samplePaidRecord
        }
        val key = FakeKeyProvider(initialSecret = null)
        val signed = storage(store, key)

        // First boot after upgrading: no prior Keystore key, no enforcement marker -> smooth one-time migration!
        assertEquals(samplePaidRecord, signed.load())
        assertEquals(EntitlementCacheLoadOutcome.MIGRATED_LEGACY_UNSIGNED, signed.lastLoadOutcome)
        assertTrue(key.hasKey())
        assertNotNull(store.strings[SignedPlayEntitlementStorage.KEY_MAC])
        assertEquals(EntitlementCacheSigner.FORMAT_VERSION, store.ints[SignedPlayEntitlementStorage.KEY_MAC_VERSION])
        assertEquals(true, store.booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED])

        // Second boot offline verifies via signed MAC.
        assertEquals(samplePaidRecord, signed.load())
        assertEquals(EntitlementCacheLoadOutcome.VALID_SIGNED, signed.lastLoadOutcome)

        // Stripping MAC afterwards is blocked permanently.
        store.strings.remove(SignedPlayEntitlementStorage.KEY_MAC)
        store.ints.remove(SignedPlayEntitlementStorage.KEY_MAC_VERSION)
        store.booleans.remove(SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED)
        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_MISSING_SIGNATURE, signed.lastLoadOutcome)
    }

    @Test
    fun corruptLegacyUnsignedRecord_isRejectedAndNeverSigned() {
        val store = FakeKeyValueStore().apply {
            strings[SignedPlayEntitlementStorage.KEY_RECORD] = "not-valid-json"
        }
        val key = FakeKeyProvider(initialSecret = null)
        val signed = storage(store, key)

        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_CORRUPT_LEGACY, signed.lastLoadOutcome)
        assertNull(store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        assertNull(store.strings[SignedPlayEntitlementStorage.KEY_MAC])
        assertEquals(true, store.booleans[SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED])
    }

    @Test
    fun repackagedDebuggableRelease_rejectsCacheAndRefusesToPersist() = runBlocking {
        // Pre-populate a genuinely signed cache.
        val store = FakeKeyValueStore()
        val key = fixedKey(33)
        val genuineRelease = storage(store, key, isDebugBuild = false, isFlagDebuggable = false)
        genuineRelease.save(samplePaidRecord)
        assertEquals(samplePaidRecord, genuineRelease.load())

        // Now run as a repackaged release binary with FLAG_DEBUGGABLE injected.
        val repackaged = storage(store, key, isDebugBuild = false, isFlagDebuggable = true)
        assertNull(repackaged.load())
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_REPACKAGED_DEBUGGABLE, repackaged.lastLoadOutcome)
        assertNull("cache cleared under repackaged debuggable release", store.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        val commitsBeforeSave = store.commitCount
        repackaged.save(samplePaidRecord)
        assertEquals("repackaged debuggable release must not write signed cache", commitsBeforeSave, store.commitCount)
        assertNull(store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
    }

    @Test
    fun transientKeystoreFailure_failsClosedWithoutDestroyingGenuineCache() = runBlocking {
        val store = FakeKeyValueStore()
        val key = fixedKey(44)
        val signed = storage(store, key)
        signed.save(samplePaidRecord)

        // Simulate transient Keystore daemon hiccup on one boot.
        key.failCompute = true
        key.failWithProviderException = true
        assertNull(signed.load())
        assertEquals(EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE, signed.lastLoadOutcome)
        assertEquals("genuine cache stays intact for next boot", samplePaidRecord, store.strings[SignedPlayEntitlementStorage.KEY_RECORD])

        // Saving during keystore failure does not crash and does not overwrite with unsigned record.
        val savedMacBefore = store.strings[SignedPlayEntitlementStorage.KEY_MAC]
        signed.save("""{"schema":1,"purchases":[]}""")
        assertEquals(samplePaidRecord, store.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        assertEquals(savedMacBefore, store.strings[SignedPlayEntitlementStorage.KEY_MAC])

        // Keystore recovers on next boot -> genuine buyer unlocks offline!
        key.failCompute = false
        assertEquals(samplePaidRecord, signed.load())
        assertEquals(EntitlementCacheLoadOutcome.VALID_SIGNED, signed.lastLoadOutcome)
    }

    // MARK: - End-to-end PlayBillingCoordinator integration

    @Test
    fun coordinator_keepsGenuineOfflineBuyerUnlocked_rejectsTamperedCache_andAutoRestoresOnNewPhone() {
        val config = PlayStoreConfiguration(
            allRegionsProductId = PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID,
            isPaywallEnabled = true,
            licensingPublicKey = TEST_LICENSING_KEY,
        )
        val paid = PlayPurchaseSummary(
            productIds = listOf(config.allRegionsProductId),
            purchaseToken = "real-play-token",
            purchaseTimeMillis = 1_000_000L,
            state = PlayPurchaseState.PURCHASED,
            isAcknowledged = true,
            isSignatureValid = true,
        )

        var onlinePurchases: List<PlayPurchaseSummary>? = listOf(paid)
        val gateway = object : PlayBillingGateway {
            override suspend fun queryProduct(productId: String) = PlayProductAnswer.Found("NT$150")
            override suspend fun queryPurchases(): PlayQueryAnswer =
                onlinePurchases?.let { PlayQueryAnswer.Listed(it) } ?: PlayQueryAnswer.Unreachable
            override suspend fun launchPurchase(activity: Activity?, productId: String, isStillWanted: () -> Boolean) = null
            override suspend fun acknowledge(purchaseToken: String) = true
            override fun close() = Unit
        }

        fun openCoordinator(signedStorage: SignedPlayEntitlementStorage): PlayBillingCoordinator =
            PlayBillingCoordinator(
                configuration = config,
                storage = signedStorage,
                gatewayFactory = { gateway },
                scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
                nowSec = { 2_000L },
                sleepSec = {},
            ).also { it.start() }

        // 1. Genuine buyer purchases online -> signed cache persisted.
        val phoneAStore = FakeKeyValueStore()
        val phoneAKey = fixedKey(55)
        val phoneAStorage = storage(phoneAStore, phoneAKey)
        val buyerOnline = openCoordinator(phoneAStorage)
        assertTrue(buyerOnline.snapshot.value.unlockedAll)

        // 2. Same phone goes offline (train / airplane mode) -> verified locally via Keystore HMAC!
        onlinePurchases = null
        val buyerOffline = openCoordinator(phoneAStorage)
        assertTrue("genuine buyer stays unlocked offline", buyerOffline.snapshot.value.unlockedAll)
        assertEquals(EntitlementCacheLoadOutcome.VALID_SIGNED, phoneAStorage.lastLoadOutcome)

        // 3. Attacker tampers with cached JSON offline (1-byte mutation) -> rejected and maps stay locked.
        val originalRecord = phoneAStore.strings.getValue(SignedPlayEntitlementStorage.KEY_RECORD)
        val tamperedStore = phoneAStore.cloneForAnotherDevice().apply {
            strings[SignedPlayEntitlementStorage.KEY_RECORD] = originalRecord.replace("\"purchasedAt\":1000", "\"purchasedAt\":1001")
        }
        assertNotEquals(originalRecord, tamperedStore.strings[SignedPlayEntitlementStorage.KEY_RECORD])
        val tamperedStorage = storage(tamperedStore, phoneAKey)
        val tamperedOffline = openCoordinator(tamperedStorage)
        assertFalse("tampered offline cache must not unlock paid regions", tamperedOffline.snapshot.value.unlockedAll)
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, tamperedStorage.lastLoadOutcome)

        // 4. Genuine buyer moves to phone B (copied XML via device transfer, different Keystore key) ->
        // copied cache rejected, Play Billing automatically restores and re-signs for phone B!
        onlinePurchases = listOf(paid)
        val phoneBStore = phoneAStore.cloneForAnotherDevice()
        val phoneBKey = fixedKey(66)
        val phoneBStorage = storage(phoneBStore, phoneBKey)
        val phoneBOnline = openCoordinator(phoneBStorage)
        assertEquals(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH, phoneBStorage.lastLoadOutcome)
        assertTrue("Play Billing auto-restores genuine purchase on new phone", phoneBOnline.snapshot.value.unlockedAll)

        // Phone B now works offline too with its own freshly signed cache!
        onlinePurchases = null
        val phoneBOffline = openCoordinator(phoneBStorage)
        assertEquals(EntitlementCacheLoadOutcome.VALID_SIGNED, phoneBStorage.lastLoadOutcome)
        assertTrue(phoneBOffline.snapshot.value.unlockedAll)

        // 5. Genuine pre-2605 legacy unsigned buyer upgrades offline -> one-time migration preserves access!
        val legacyStore = FakeKeyValueStore().apply {
            strings[SignedPlayEntitlementStorage.KEY_RECORD] = originalRecord
        }
        val legacyStorage = storage(legacyStore, FakeKeyProvider(initialSecret = null))
        val legacyOffline = openCoordinator(legacyStorage)
        assertEquals(EntitlementCacheLoadOutcome.MIGRATED_LEGACY_UNSIGNED, legacyStorage.lastLoadOutcome)
        assertTrue("upgrading legacy buyer stays unlocked offline", legacyOffline.snapshot.value.unlockedAll)
        assertNotNull(legacyStore.strings[SignedPlayEntitlementStorage.KEY_MAC])
    }

    @Test
    fun paywallOff_neverTouchesKeystoreOrSharedPreferences() {
        val store = FakeKeyValueStore()
        val key = FakeKeyProvider()
        val signed = storage(store, key)
        val coordinator = PlayBillingCoordinator(
            configuration = PlayStoreConfiguration.current,
            storage = signed,
            gatewayFactory = { error("gateway must not be created while paywall is off") },
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
        )
        coordinator.start()
        assertNull(signed.lastLoadOutcome)
        assertEquals(0, store.commitCount)
        assertEquals(0, key.ensureCalls)
        assertEquals(0, key.computeCalls)
    }

    // MARK: - Wiring, R8 obfuscation & bundletool smoke-test safety guards

    @Test
    fun wiring_usesSignedStorage_hardensDebugFlag_andNeverHardBlocksNonPlayInstaller() {
        val coordinatorSrc = StringsAndWiringTestSources.source("PlayBillingCoordinator.kt")
        assertTrue(coordinatorSrc.contains("SignedPlayEntitlementStorage.forContext(app)"))
        assertFalse("unsigned storage class must be removed", coordinatorSrc.contains("SharedPreferencesPlayEntitlementStorage"))

        val signerSrc = StringsAndWiringTestSources.source("EntitlementCacheSigner.kt")
        for (forbiddenInstallerCheck in listOf(
            "getInstallSourceInfo",
            "getInstallerPackageName",
            "com.android.vending",
            "initiatingPackageName",
        )) {
            assertFalse(
                "must never hard-block non-Play install sources ($forbiddenInstallerCheck breaks bundletool smoke tests)",
                signerSrc.contains(forbiddenInstallerCheck),
            )
        }

        val activitySrc = StringsAndWiringTestSources.source("MainActivity.kt")
        assertTrue(activitySrc.contains("RuntimeIntegrityPolicy.isGenuineDebugBuild"))
        assertTrue(activitySrc.contains("BuildConfig.DEBUG"))

        val trainMapSrc = StringsAndWiringTestSources.source("TrainMap.kt")
        assertTrue(trainMapSrc.contains("RuntimeIntegrityPolicy.isGenuineDebugBuild"))
        assertTrue(trainMapSrc.contains("BuildConfig.DEBUG"))

        // Security classes must NOT be kept un-obfuscated in proguard-rules.pro.
        val appDir = File(StringsAndWiringTestSources.mainDir().absoluteFile, "../..").canonicalFile
        val proguard = File(appDir, "proguard-rules.pro").readText()
        for (securityClass in listOf(
            "EntitlementCacheSigner",
            "SignedPlayEntitlementStorage",
            "RuntimeIntegrityPolicy",
            "AndroidKeystoreEntitlementKeyProvider",
        )) {
            assertFalse("proguard-rules.pro should let R8 obfuscate $securityClass", proguard.contains(securityClass))
        }
    }
}
