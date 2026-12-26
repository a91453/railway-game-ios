package io.github.a91453.railwaygame

import java.io.File
import java.util.EnumMap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

// Decision 2232: Google Play Asset Delivery (PAD) regional pack abstraction.
// Pure Kotlin (no Android or Play Core imports) so locators, coordinators,
// MapPackDownloadHub, and JVM unit tests remain completely testable without
// Play Store or network access. The Play Core AssetPackManager adapter lives
// in AndroidPlayAssetPackDeliverySource.kt.

/**
 * Decision 2232: the four on-demand Google Play Asset Delivery regional packs
 * for Android 1.0 (using 4 of Play's 100-pack quota). Each regional pack carries
 * both the region's 3D scene assets (`scene3d/<regionKey>_pack.m3da` and
 * `scene3d/<regionKey>_anchors.json`) and its 2D base map tiles
 * (`mappacks/<folder>/basemap.pmtiles`, plus `terrain.pmtiles` for main folders).
 * Taiwan comes with the game: its map and Taipei's landmarks in the base APK, its
 * other landmarks in an install-time pack ([PlayInstallTimeAssetPack]).
 */
enum class PlayRegionalAssetPack(
    /** Gradle `com.android.asset-pack` module & Play Asset Delivery pack name. */
    val packName: String,
    val launchRegion: LaunchStorageRegion,
    /** GameCore / UI region ids mapped to this pack. */
    val regionIds: Set<String>,
    val m3daPack: RegionalM3daPack,
    val basemapMap: RegionalBasemapMap,
) {
    HONG_KONG(
        packName = "pack_hongkong",
        launchRegion = LaunchStorageRegion.HONG_KONG,
        regionIds = setOf("hongKong"),
        m3daPack = RegionalM3daPack.HONG_KONG,
        basemapMap = RegionalBasemapMap.HONG_KONG,
    ),
    KYUSHU(
        packName = "pack_kyushu",
        launchRegion = LaunchStorageRegion.FUKUOKA,
        regionIds = setOf("fukuoka", "kyushu"),
        m3daPack = RegionalM3daPack.KYUSHU,
        basemapMap = RegionalBasemapMap.KYUSHU,
    ),
    KANSAI(
        packName = "pack_kansai",
        launchRegion = LaunchStorageRegion.KANSAI,
        regionIds = setOf("jp-kansai", "kansai"),
        m3daPack = RegionalM3daPack.KANSAI,
        basemapMap = RegionalBasemapMap.KANSAI,
    ),
    ROVANIEMI(
        packName = "pack_rovaniemi",
        launchRegion = LaunchStorageRegion.ROVANIEMI,
        regionIds = setOf("rovaniemi"),
        m3daPack = RegionalM3daPack.ROVANIEMI,
        basemapMap = RegionalBasemapMap.ROVANIEMI,
    ),
    ;

    /** All 2D base map folders bundled inside this regional PAD pack (main first, then prefecture parts). */
    val basemapFolders: List<BasemapPackFolder>
        get() = listOfNotNull(basemapMap.main) + basemapMap.parts

    /** Gradle module path (e.g., `:pack_hongkong`). */
    val gradleModulePath: String get() = ":$packName"

    companion object {
        /** Google Play's hard limit on total asset packs per app. */
        const val PLAY_ASSET_PACK_QUOTA: Int = 100

        /** Gradle module paths of all registered regional PAD packs, in declaration order. */
        val GRADLE_MODULE_PATHS: List<String> = entries.map { it.gradleModulePath }

        fun ofRegionId(regionId: String?): PlayRegionalAssetPack? =
            regionId?.let { id -> entries.firstOrNull { id in it.regionIds } }

        fun ofLaunchRegion(region: LaunchStorageRegion): PlayRegionalAssetPack? =
            entries.firstOrNull { it.launchRegion == region }

        fun ofM3daPack(pack: RegionalM3daPack): PlayRegionalAssetPack? =
            entries.firstOrNull { it.m3daPack == pack }

        fun ofBasemapMap(map: RegionalBasemapMap): PlayRegionalAssetPack? =
            entries.firstOrNull { it.basemapMap == map }

        fun ofBasemapFolder(folder: BasemapPackFolder): PlayRegionalAssetPack? =
            entries.firstOrNull { folder == it.basemapMap.main || folder in it.basemapMap.parts }

        fun ofPackName(packName: String): PlayRegionalAssetPack? =
            entries.firstOrNull { it.packName == packName }

        /**
         * Decision 2250: the pack Play knows for [name], which may also be one of decision
         * 1745's names of a single folder or 3D pack: since decision 2232 a region's all
         * come in one pack, and Play has no other to remove.
         */
        fun ofStoredName(name: String): PlayRegionalAssetPack? = ofPackName(name)
            ?: entries.firstOrNull { pack -> name == pack.m3daPack.padPackName || pack.basemapFolders.any { it.padPackName == name } }
    }
}

/**
 * Decision 2287: the asset packs Google Play installs with the game, before it is
 * first opened. Not a [PlayRegionalAssetPack] on purpose: such a pack is never
 * fetched, cancelled or removed, and Play gives it no folder
 * (`getPackLocation` answers `null`), so it is read as the APK's own assets are,
 * through [InstalledSceneAssets].
 */
enum class PlayInstallTimeAssetPack(
    /** Gradle `com.android.asset-pack` module & Play Asset Delivery pack name. */
    val packName: String,
    val m3daPacks: List<RegionalM3daPack>,
) {
    /** All of Taiwan's landmarks and trains but those of the bundled Taipei pack. */
    TAIWAN_3D("pack_taiwan_3d", listOf(RegionalM3daPack.TAIPEI_NORTH, RegionalM3daPack.TAIWAN_SOUTH)),
    ;

    val gradleModulePath: String get() = ":$packName"

    companion object {
        val GRADLE_MODULE_PATHS: List<String> = entries.map { it.gradleModulePath }

        fun ofM3daPack(pack: RegionalM3daPack): PlayInstallTimeAssetPack? = entries.firstOrNull { pack in it.m3daPacks }

        /** Whether [name] is one of these, or one of decision 1745's names of a 3D pack in one: never to be handed to `removePack`. */
        fun holds(name: String): Boolean =
            entries.any { pack -> name == pack.packName || pack.m3daPacks.any { it.padPackName == name } }
    }
}

/** Play Asset Delivery failure reasons, independent of Play Core exception classes. */
enum class PlayAssetPackError {
    NETWORK_UNAVAILABLE,
    INSUFFICIENT_STORAGE,
    PACK_UNAVAILABLE,
    PLAY_STORE_UNAVAILABLE,
    API_NOT_AVAILABLE,
    ACCESS_DENIED,
    APP_NOT_OWNED,
    INVALID_REQUEST,
    INTERNAL_ERROR,
}

/** Decision 2250: why Play holds a pack back until the player answers its own dialog. */
enum class PackConfirmationReason {
    /** Large, or Play is set to download over Wi-Fi only, and there is no Wi-Fi: it goes on by itself once there is. */
    WAITING_FOR_WIFI,
    /** Play did not install this copy of the game: it goes on only with the player's word, which may first update the game. */
    PLAY_PERMISSION,
}

/** Observable lifecycle of a single regional PAD pack. */
sealed interface PlayAssetPackStatus {
    data object NotInstalled : PlayAssetPackStatus

    data object Pending : PlayAssetPackStatus

    data class Downloading(val bytesDownloaded: Long, val totalBytes: Long) : PlayAssetPackStatus

    /** All bytes downloaded; Play is unpacking/verifying the pack into storage. */
    data object Transferring : PlayAssetPackStatus

    /** Pack is installed and unpacked at [assetsPath] (`AssetPackLocation.assetsPath()`). */
    data class Completed(val assetsPath: File) : PlayAssetPackStatus

    data object WaitingForWifi : PlayAssetPackStatus

    data object RequiresUserConfirmation : PlayAssetPackStatus

    data object Canceled : PlayAssetPackStatus

    data class Failed(
        val error: PlayAssetPackError,
        val errorCode: Int? = null,
        /** Optional pack size reported by Play before failing (for storage-shortage messaging). */
        val totalBytes: Long? = null,
    ) : PlayAssetPackStatus

    val isUnderWay: Boolean
        get() = this is Pending ||
            this is Downloading ||
            this is Transferring ||
            this is WaitingForWifi ||
            this is RequiresUserConfirmation

    val isTerminal: Boolean
        get() = this is Completed || this is Canceled || this is Failed
}

/**
 * Decision 2232: contract between the app's regional pack coordinators/locators
 * and Google Play Asset Delivery. Implementations must never throw out of any
 * method so offline, sideloaded, preview, or non-Play environments degrade
 * safely without crashing.
 */
interface PlayAssetPackDeliverySource {
    /** Whether Play Asset Delivery can serve on-demand downloads in this environment. */
    val isAvailable: Boolean get() = true

    /**
     * Unpacked `assets/` root of [pack] (`AssetPackLocation.assetsPath()`), or
     * `null` when not installed, unreadable, or unavailable. Never throws.
     */
    fun packAssetsPath(pack: PlayRegionalAssetPack): File?

    /** Reactive status stream for [pack]. */
    fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus>

    /**
     * Requests an on-demand download of [pack] (`AssetPackManager.fetch(...)`).
     * Returns `true` when accepted (or already in progress / completed), `false`
     * when unavailable or synchronously rejected. Never throws.
     */
    fun fetch(pack: PlayRegionalAssetPack): Boolean

    /**
     * Cancels an active on-demand download of [pack] (`AssetPackManager.cancel(...)`).
     * Returns `true` when cancellation was requested. Never throws.
     */
    fun cancel(pack: PlayRegionalAssetPack): Boolean

    /**
     * Decision 2250: opens Play's own dialog (`AssetPackManager.showConfirmationDialog(...)`),
     * which asks about every pack that is [PlayAssetPackStatus.WaitingForWifi] or
     * [PlayAssetPackStatus.RequiresUserConfirmation] at once. `false` when it could not be
     * opened. Call on the main thread. Never throws.
     */
    fun showConfirmation(): Boolean = false

    /**
     * Removes an installed PAD pack via Play (`AssetPackManager.removePack(...)`), and
     * answers once Play is done: `true` when its files are gone. Never deletes files
     * directly, never cancels a download, never throws but for its own cancellation.
     */
    suspend fun remove(pack: PlayRegionalAssetPack): Boolean = false

    /** Refreshes pack locations and remote states from Play. Safe no-op offline. Never throws. */
    fun refresh() {}

    /** Releases listener registrations when the screen or app closes. Never throws. */
    fun close() {}
}

/**
 * Safe fallback used in Compose previews, non-Play installs, or whenever Play Core
 * cannot be initialized: offers no downloads, resolves no external roots, never throws.
 */
object UnavailablePlayAssetPackDeliverySource : PlayAssetPackDeliverySource {
    override val isAvailable: Boolean = false

    private val idleStates: Map<PlayRegionalAssetPack, StateFlow<PlayAssetPackStatus>> =
        EnumMap<PlayRegionalAssetPack, StateFlow<PlayAssetPackStatus>>(PlayRegionalAssetPack::class.java).apply {
            for (pack in PlayRegionalAssetPack.entries) {
                put(pack, MutableStateFlow<PlayAssetPackStatus>(PlayAssetPackStatus.NotInstalled).asStateFlow())
            }
        }

    override fun packAssetsPath(pack: PlayRegionalAssetPack): File? = null

    override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> = idleStates.getValue(pack)

    override fun fetch(pack: PlayRegionalAssetPack): Boolean = false

    override fun cancel(pack: PlayRegionalAssetPack): Boolean = false
}

/** External 3D pack roots for [RegionalM3daPackLocator], [RegionalM3daRuntimeResolver], [MapPackStorageAdvisor], and [LaunchRegions]. */
fun PlayAssetPackDeliverySource.externalM3daRoots(): Map<RegionalM3daPack, File> = buildMap {
    for (pack in PlayRegionalAssetPack.entries) {
        val path = runCatching { packAssetsPath(pack) }.getOrNull()
        if (path != null && path.isDirectory) {
            put(pack.m3daPack, path)
        }
    }
}

/**
 * External 2D basemap roots for [RegionalBasemapPackLocator], [RegionalBasemapStorage],
 * [MapPackStorageAdvisor], and [LaunchRegions]. Registers both the unified regional
 * pack name (`pack_<region>`) and each folder's legacy key (`mappack_<folder>`) so
 * every locator and storage inspection finds files in place without copying.
 */
fun PlayAssetPackDeliverySource.externalBasemapRoots(): Map<String, File> = buildMap {
    for (pack in PlayRegionalAssetPack.entries) {
        val path = runCatching { packAssetsPath(pack) }.getOrNull()
        if (path != null && path.isDirectory) {
            put(pack.packName, path)
            for (folder in pack.basemapFolders) {
                put(folder.padPackName, path)
            }
        }
    }
}

/** Single-pack external root lookup for [RegionalM3daRuntimeResolver.sourceFor] and [loadRegionalLandmarks]. */
fun PlayAssetPackDeliverySource.externalRootFor(pack: RegionalM3daPack): File? =
    PlayRegionalAssetPack.ofM3daPack(pack)?.let { regional ->
        runCatching { packAssetsPath(regional) }.getOrNull()?.takeIf { it.isDirectory }
    }

/** Maps Google Play `AssetPackErrorCode` integer constants into [PlayAssetPackError]. */
internal fun mapPlayAssetPackErrorCode(errorCode: Int): PlayAssetPackError = when (errorCode) {
    -6 -> PlayAssetPackError.NETWORK_UNAVAILABLE // AssetPackErrorCode.NETWORK_ERROR
    -10 -> PlayAssetPackError.INSUFFICIENT_STORAGE // AssetPackErrorCode.INSUFFICIENT_STORAGE
    -2, -4 -> PlayAssetPackError.PACK_UNAVAILABLE // PACK_UNAVAILABLE, DOWNLOAD_NOT_FOUND
    -1, -15 -> PlayAssetPackError.PLAY_STORE_UNAVAILABLE // APP_UNAVAILABLE, UNRECOGNIZED_INSTALLATION
    -5 -> PlayAssetPackError.API_NOT_AVAILABLE // API_NOT_AVAILABLE
    -7 -> PlayAssetPackError.ACCESS_DENIED // ACCESS_DENIED
    -13 -> PlayAssetPackError.APP_NOT_OWNED // APP_NOT_OWNED
    -3 -> PlayAssetPackError.INVALID_REQUEST // INVALID_REQUEST
    else -> PlayAssetPackError.INTERNAL_ERROR // INTERNAL_ERROR (-100) or unknown; -14 is no error (failedPlayStatus)
}

/** `AssetPackErrorCode.CONFIRMATION_NOT_REQUIRED`: Play was asked for its dialog, and no pack waits for the player. */
internal const val PLAY_CONFIRMATION_NOT_REQUIRED: Int = -14

/**
 * How a download that Play gave up with [errorCode] ended. Decision 2278:
 * [PLAY_CONFIRMATION_NOT_REQUIRED] says that nothing had to be asked, not that anything
 * went wrong, so no error is shown; but no more comes of that download either, so it is
 * over as [PlayAssetPackStatus.Canceled] and may be tried again, and never waits for good.
 */
internal fun failedPlayStatus(error: PlayAssetPackError, errorCode: Int?, totalBytes: Long? = null): PlayAssetPackStatus =
    if (errorCode == PLAY_CONFIRMATION_NOT_REQUIRED) {
        PlayAssetPackStatus.Canceled
    } else {
        PlayAssetPackStatus.Failed(error = error, errorCode = errorCode, totalBytes = totalBytes)
    }

internal fun PlayAssetPackError.toM3daProblem(): RegionalPackInstallProblem = when (this) {
    PlayAssetPackError.NETWORK_UNAVAILABLE -> RegionalPackInstallProblem.NETWORK
    PlayAssetPackError.INSUFFICIENT_STORAGE -> RegionalPackInstallProblem.STORAGE
    PlayAssetPackError.PACK_UNAVAILABLE,
    PlayAssetPackError.PLAY_STORE_UNAVAILABLE,
    PlayAssetPackError.API_NOT_AVAILABLE,
    PlayAssetPackError.APP_NOT_OWNED,
    -> RegionalPackInstallProblem.NOT_IN_MANIFEST
    PlayAssetPackError.ACCESS_DENIED,
    PlayAssetPackError.INVALID_REQUEST,
    PlayAssetPackError.INTERNAL_ERROR,
    -> RegionalPackInstallProblem.HTTP_STATUS
}

internal fun PlayAssetPackError.toBasemapProblem(): RegionalBasemapInstallProblem = when (this) {
    PlayAssetPackError.NETWORK_UNAVAILABLE -> RegionalBasemapInstallProblem.NETWORK
    PlayAssetPackError.INSUFFICIENT_STORAGE -> RegionalBasemapInstallProblem.STORAGE
    PlayAssetPackError.PACK_UNAVAILABLE,
    PlayAssetPackError.PLAY_STORE_UNAVAILABLE,
    PlayAssetPackError.API_NOT_AVAILABLE,
    PlayAssetPackError.APP_NOT_OWNED,
    -> RegionalBasemapInstallProblem.NOT_IN_MANIFEST
    PlayAssetPackError.ACCESS_DENIED,
    PlayAssetPackError.INVALID_REQUEST,
    PlayAssetPackError.INTERNAL_ERROR,
    -> RegionalBasemapInstallProblem.HTTP_STATUS
}
