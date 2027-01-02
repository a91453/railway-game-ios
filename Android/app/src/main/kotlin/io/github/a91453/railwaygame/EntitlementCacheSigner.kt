package io.github.a91453.railwaygame

import android.content.Context
import android.content.pm.ApplicationInfo
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.core.content.edit
import java.nio.ByteBuffer
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.security.MessageDigest
import java.security.ProviderException
import java.util.Base64
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// Decision 2605 (docs/decisions/2605.md): offline-safe integrity protection for
// the local Play entitlement cache (`play_entitlement`).
//
// - Every persisted entitlement JSON record is authenticated with an Android
//   Keystore hardware-backed HMAC-SHA256 tag bound to the app's package name
//   and format domain. Offline players (e.g. on a train or in airplane mode)
//   verify locally with zero network access.
// - Editing the XML on a rooted device, copying it from another device,
//   re-signing under another package name, or stripping the MAC tag invalidates
//   the cache; the untrusted record is cleared immediately so Google Play
//   Billing's RSA-signed purchase query becomes authoritative.
// - A pre-signing unsigned record on a device where no Keystore integrity key
//   or enforcement marker has ever existed is migrated and signed once in place
//   so upgrading paying players never lose offline access.
// - Release binaries repackaged with `android:debuggable="true"` are detected
//   via `!BuildConfig.DEBUG && FLAG_DEBUGGABLE`; local cache is rejected
//   without hard-blocking non-Play install sources (keeping local `bundletool`
//   arm64 pre-release smoke tests working).
// - Nothing in this file writes a log: purchase state must never reach logcat.

/**
 * Decision 2605: runtime debuggability integrity policy.
 *
 * Intentionally never blocks based on installer package name so offline players
 * and pre-release `bundletool` arm64 emulator smoke tests are never affected.
 */
object RuntimeIntegrityPolicy {
    /**
     * True only when a release binary (`!isDebugBuild`) is running with
     * `ApplicationInfo.FLAG_DEBUGGABLE` set — an impossible state in an
     * unmodified build that indicates manifest repackaging.
     */
    fun isRepackagedDebuggable(isDebugBuild: Boolean, isFlagDebuggable: Boolean): Boolean =
        !isDebugBuild && isFlagDebuggable

    /** True only when both compile-time build type and runtime flag agree on debug. */
    fun isGenuineDebugBuild(isDebugBuild: Boolean, isFlagDebuggable: Boolean): Boolean =
        isDebugBuild && isFlagDebuggable
}

/** Provides a device-bound HMAC-SHA256 key; [AndroidKeystoreEntitlementKeyProvider] is the real one. */
interface EntitlementHmacKeyProvider {
    /** Whether the integrity key already exists on this device. */
    fun hasKey(): Boolean

    /** Ensures the integrity key exists, creating it if absent. */
    fun ensureKey(): Boolean

    /** Computes the raw 32-byte HMAC-SHA256 digest of [data]. */
    fun computeMac(data: ByteArray): ByteArray
}

/**
 * Pure-Kotlin HMAC-SHA256 signing and constant-time verification for cached
 * entitlement records (decision 2605).
 */
object EntitlementCacheSigner {
    const val FORMAT_VERSION: Int = 1
    const val MAC_BYTE_LENGTH: Int = 32
    private const val DOMAIN_TAG: String = "play-entitlement-hmac-v1"

    /**
     * Canonical, unambiguous input to HMAC-SHA256:
     * `domain || u32be(packageName.utf8.size) || packageName.utf8 || u32be(payload.utf8.size) || payload.utf8`.
     */
    fun buildSignedMessage(packageName: String, payload: String): ByteArray {
        val domainBytes = DOMAIN_TAG.encodeToByteArray()
        val packageBytes = packageName.encodeToByteArray()
        val payloadBytes = payload.encodeToByteArray()
        return ByteBuffer.allocate(domainBytes.size + 4 + packageBytes.size + 4 + payloadBytes.size)
            .put(domainBytes)
            .putInt(packageBytes.size)
            .put(packageBytes)
            .putInt(payloadBytes.size)
            .put(payloadBytes)
            .array()
    }

    /** Signs [payload] bound to [packageName], returning standard Base64 of the 32-byte MAC. */
    fun sign(keyProvider: EntitlementHmacKeyProvider, packageName: String, payload: String): String {
        val digest = keyProvider.computeMac(buildSignedMessage(packageName, payload))
        if (digest.size != MAC_BYTE_LENGTH) {
            throw GeneralSecurityException("Unexpected HMAC-SHA256 length: ${digest.size}")
        }
        return Base64.getEncoder().encodeToString(digest)
    }

    /**
     * Verifies [macBase64] against [payload] and [packageName] in constant time.
     * Throws [GeneralSecurityException] or [ProviderException] only if the underlying
     * keystore fails unexpectedly, so callers can distinguish transient keystore errors
     * from actual tampering.
     */
    fun verifyOrThrow(
        keyProvider: EntitlementHmacKeyProvider,
        packageName: String,
        payload: String,
        macBase64: String,
    ): Boolean {
        if (macBase64.isBlank()) return false
        val provided = try {
            Base64.getDecoder().decode(macBase64.trim())
        } catch (_: IllegalArgumentException) {
            return false
        }
        if (provided.size != MAC_BYTE_LENGTH) return false
        if (!keyProvider.hasKey()) return false
        val expected = keyProvider.computeMac(buildSignedMessage(packageName, payload))
        if (expected.size != MAC_BYTE_LENGTH) return false
        return MessageDigest.isEqual(expected, provided)
    }

    /** Convenience wrapper that treats unexpected keystore errors as verification failure. */
    fun verify(
        keyProvider: EntitlementHmacKeyProvider,
        packageName: String,
        payload: String,
        macBase64: String,
    ): Boolean = try {
        verifyOrThrow(keyProvider, packageName, payload, macBase64)
    } catch (_: GeneralSecurityException) {
        false
    } catch (_: ProviderException) {
        false
    }
}

/** Classification of the last [SignedPlayEntitlementStorage.load] attempt. */
enum class EntitlementCacheLoadOutcome {
    /** No cached record on disk. */
    EMPTY,

    /** Cached record passed HMAC-SHA256 + package binding verification offline. */
    VALID_SIGNED,

    /** One-time upgrade of a pre-signing unsigned record on a device with no prior integrity key. */
    MIGRATED_LEGACY_UNSIGNED,

    /** Release binary running with FLAG_DEBUGGABLE; local cache refused. */
    REJECTED_REPACKAGED_DEBUGGABLE,

    /** Stored MAC invalid, wrong version, copied from another device, or package mismatch; cleared. */
    REJECTED_SIGNATURE_MISMATCH,

    /** Record present without MAC after signing was already active (downgrade/stripping); cleared. */
    REJECTED_MISSING_SIGNATURE,

    /** Unsigned pre-signing record was not valid JSON; cleared. */
    REJECTED_CORRUPT_LEGACY,

    /** Keystore temporarily unavailable; cache not trusted and not destroyed. */
    KEYSTORE_UNAVAILABLE,
}

/** Minimal key-value persistence seam for [SignedPlayEntitlementStorage], testable on the JVM. */
interface EntitlementKeyValueStore {
    fun getString(key: String): String?
    fun getInt(key: String, defaultValue: Int): Int
    fun getBoolean(key: String, defaultValue: Boolean): Boolean

    /** Atomically updates or removes the record, MAC, version, and enforcement flag. */
    fun commit(record: String?, mac: String?, macVersion: Int?, signingEnforced: Boolean)
}

/**
 * Decision 2605: HMAC-authenticated [PlayEntitlementStorage].
 *
 * Keeps genuine offline buyers playable while rejecting manual edits, cross-device
 * file copies, MAC stripping, and debuggable release repackaging.
 */
internal class SignedPlayEntitlementStorage(
    private val store: EntitlementKeyValueStore,
    private val keyProvider: EntitlementHmacKeyProvider,
    private val packageName: String,
    private val isDebugBuild: Boolean,
    private val isFlagDebuggable: Boolean,
    private val writeDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : PlayEntitlementStorage {
    @Volatile
    var lastLoadOutcome: EntitlementCacheLoadOutcome? = null
        private set

    private val isRepackagedDebuggable: Boolean
        get() = RuntimeIntegrityPolicy.isRepackagedDebuggable(isDebugBuild, isFlagDebuggable)

    override fun load(): String? {
        if (isRepackagedDebuggable) {
            store.commit(record = null, mac = null, macVersion = null, signingEnforced = true)
            lastLoadOutcome = EntitlementCacheLoadOutcome.REJECTED_REPACKAGED_DEBUGGABLE
            return null
        }

        val record = store.getString(KEY_RECORD)
        val mac = store.getString(KEY_MAC)
        val macVersion = store.getInt(KEY_MAC_VERSION, 0)
        val signingEnforced = store.getBoolean(KEY_SIGNING_ENFORCED, false)

        if (record == null) {
            try {
                keyProvider.ensureKey()
            } catch (_: GeneralSecurityException) {
                // Enforcement flag below still blocks MAC stripping even if keystore is unavailable now.
            } catch (_: ProviderException) {
                // Same as above.
            }
            if (!signingEnforced || mac != null || macVersion != 0) {
                store.commit(record = null, mac = null, macVersion = null, signingEnforced = true)
            }
            lastLoadOutcome = EntitlementCacheLoadOutcome.EMPTY
            return null
        }

        if (mac != null) {
            if (macVersion != EntitlementCacheSigner.FORMAT_VERSION) {
                clearUntrusted(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH)
                return null
            }
            val valid = try {
                EntitlementCacheSigner.verifyOrThrow(keyProvider, packageName, record, mac)
            } catch (_: GeneralSecurityException) {
                lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
                return null
            } catch (_: ProviderException) {
                lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
                return null
            }
            if (!valid) {
                clearUntrusted(EntitlementCacheLoadOutcome.REJECTED_SIGNATURE_MISMATCH)
                return null
            }
            if (!signingEnforced) {
                store.commit(record = record, mac = mac, macVersion = macVersion, signingEnforced = true)
            }
            lastLoadOutcome = EntitlementCacheLoadOutcome.VALID_SIGNED
            return record
        }

        // Record exists with no MAC. Reject as downgrade/stripping if signing was ever active
        // on this device (either in prefs OR by the out-of-band Keystore alias already existing).
        val keyAlreadyExisted = try {
            keyProvider.hasKey()
        } catch (_: GeneralSecurityException) {
            lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
            return null
        } catch (_: ProviderException) {
            lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
            return null
        }

        if (signingEnforced || macVersion != 0 || keyAlreadyExisted) {
            clearUntrusted(EntitlementCacheLoadOutcome.REJECTED_MISSING_SIGNATURE)
            return null
        }

        // One-time upgrade for a pre-2605 unsigned record on a device with no prior integrity key.
        if (MiniJson.parseObject(record) == null) {
            try {
                keyProvider.ensureKey()
            } catch (_: GeneralSecurityException) {
                // Ignore; still mark signing enforced and drop corrupt legacy payload.
            } catch (_: ProviderException) {
                // Ignore; still mark signing enforced and drop corrupt legacy payload.
            }
            clearUntrusted(EntitlementCacheLoadOutcome.REJECTED_CORRUPT_LEGACY)
            return null
        }

        val migratedMac = try {
            EntitlementCacheSigner.sign(keyProvider, packageName, record)
        } catch (_: GeneralSecurityException) {
            lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
            return null
        } catch (_: ProviderException) {
            lastLoadOutcome = EntitlementCacheLoadOutcome.KEYSTORE_UNAVAILABLE
            return null
        }
        store.commit(
            record = record,
            mac = migratedMac,
            macVersion = EntitlementCacheSigner.FORMAT_VERSION,
            signingEnforced = true,
        )
        lastLoadOutcome = EntitlementCacheLoadOutcome.MIGRATED_LEGACY_UNSIGNED
        return record
    }

    override suspend fun save(record: String) {
        if (isRepackagedDebuggable) return
        withContext(writeDispatcher) {
            val mac = try {
                EntitlementCacheSigner.sign(keyProvider, packageName, record)
            } catch (_: GeneralSecurityException) {
                return@withContext
            } catch (_: ProviderException) {
                return@withContext
            }
            store.commit(
                record = record,
                mac = mac,
                macVersion = EntitlementCacheSigner.FORMAT_VERSION,
                signingEnforced = true,
            )
        }
    }

    private fun clearUntrusted(outcome: EntitlementCacheLoadOutcome) {
        store.commit(record = null, mac = null, macVersion = null, signingEnforced = true)
        lastLoadOutcome = outcome
    }

    companion object {
        const val KEY_RECORD = "record"
        const val KEY_MAC = "record_mac"
        const val KEY_MAC_VERSION = "record_mac_version"
        const val KEY_SIGNING_ENFORCED = "signing_enforced"

        /** Device-backed storage bound to Android Keystore and the running application's package name. */
        fun forContext(context: Context): SignedPlayEntitlementStorage {
            val app = context.applicationContext
            return SignedPlayEntitlementStorage(
                store = SharedPreferencesEntitlementKeyValueStore(app),
                keyProvider = AndroidKeystoreEntitlementKeyProvider(),
                packageName = app.packageName,
                isDebugBuild = BuildConfig.DEBUG,
                isFlagDebuggable = (app.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
            )
        }
    }
}

/**
 * Hardware-backed Android Keystore HMAC-SHA256 key provider (API 33+ guaranteed TEE).
 * Non-exportable key; works offline with no user authentication prompt.
 */
internal class AndroidKeystoreEntitlementKeyProvider(
    private val alias: String = DEFAULT_KEY_ALIAS,
) : EntitlementHmacKeyProvider {
    private val lock = Any()

    override fun hasKey(): Boolean = synchronized(lock) {
        loadKeyStore().containsAlias(alias)
    }

    override fun ensureKey(): Boolean = synchronized(lock) {
        getOrCreateKey()
        true
    }

    override fun computeMac(data: ByteArray): ByteArray = synchronized(lock) {
        val key = getOrCreateKey()
        val mac = Mac.getInstance(HMAC_ALGORITHM)
        mac.init(key)
        mac.doFinal(data)
    }

    private fun loadKeyStore(): KeyStore =
        KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = loadKeyStore()
        val existing = keyStore.getKey(alias, null) as? SecretKey
        if (existing != null) return existing
        if (keyStore.containsAlias(alias)) {
            keyStore.deleteEntry(alias)
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN).build()
        generator.init(spec)
        return generator.generateKey()
    }

    companion object {
        const val ANDROID_KEYSTORE = "AndroidKeyStore"
        const val HMAC_ALGORITHM = "HmacSHA256"
        const val DEFAULT_KEY_ALIAS = "play_entitlement_integrity_v1"
    }
}

/**
 * Backing SharedPreferences store for [SignedPlayEntitlementStorage].
 * Opened lazily on first paywall use, never while the paywall is disabled.
 */
internal class SharedPreferencesEntitlementKeyValueStore(
    private val context: Context,
    private val fileName: String = FILE_NAME,
) : EntitlementKeyValueStore {
    private val prefs by lazy { context.getSharedPreferences(fileName, Context.MODE_PRIVATE) }

    override fun getString(key: String): String? = prefs.getString(key, null)

    override fun getInt(key: String, defaultValue: Int): Int = prefs.getInt(key, defaultValue)

    override fun getBoolean(key: String, defaultValue: Boolean): Boolean = prefs.getBoolean(key, defaultValue)

    override fun commit(record: String?, mac: String?, macVersion: Int?, signingEnforced: Boolean) {
        // commit, not apply: the purchase is acknowledged right after, and
        // tamper rejection must persist synchronously before continuing.
        prefs.edit(commit = true) {
            if (record == null) {
                remove(SignedPlayEntitlementStorage.KEY_RECORD)
            } else {
                putString(SignedPlayEntitlementStorage.KEY_RECORD, record)
            }
            if (mac == null) {
                remove(SignedPlayEntitlementStorage.KEY_MAC)
            } else {
                putString(SignedPlayEntitlementStorage.KEY_MAC, mac)
            }
            if (macVersion == null) {
                remove(SignedPlayEntitlementStorage.KEY_MAC_VERSION)
            } else {
                putInt(SignedPlayEntitlementStorage.KEY_MAC_VERSION, macVersion)
            }
            putBoolean(SignedPlayEntitlementStorage.KEY_SIGNING_ENFORCED, signingEnforced)
        }
    }

    companion object {
        const val FILE_NAME = "play_entitlement"
    }
}
