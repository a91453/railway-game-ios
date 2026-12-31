package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/**
 * Decision 1717: the 3D packs of the regions open to play, as decision
 * 1716's encoder names them (`<regionKey>_pack.m3da`). Only Taipei's is in the
 * APK; Taiwan's other two are installed with it ([installTimeAssetPath], decision
 * 2287), and the rest come as downloads.
 * [mapRegionId] is the map the pack belongs to (all three Taiwan packs are the
 * Taiwan map: decision 1983's [TAIPEI_NORTH] adds northern Taiwan's other
 * landmarks to the bundled [TAIPEI]).
 */
enum class RegionalM3daPack(
    val regionKey: String,
    val mapRegionId: String,
    val isBundledInApk: Boolean,
) {
    TAIPEI("taipei", "taiwan", isBundledInApk = true),
    TAIPEI_NORTH("taipeiNorth", "taiwan", isBundledInApk = false),
    TAIWAN_SOUTH("taiwanSouth", "taiwan", isBundledInApk = false),
    KANSAI("kansai", "kansai", isBundledInApk = false),
    KYUSHU("kyushu", "kyushu", isBundledInApk = false),
    HONG_KONG("hongKong", "hongKong", isBundledInApk = false),
    ROVANIEMI("rovaniemi", "rovaniemi", isBundledInApk = false),
    ;

    val fileName: String get() = "${regionKey}_pack.m3da"

    /** A download still under way, or one cut short. */
    val partFileName: String get() = "$fileName${RegionalM3daPackLocator.PART_SUFFIX}"

    /** Its path among the APK's assets, `null` for a pack the APK does not carry. */
    val bundledAssetPath: String? get() = if (isBundledInApk) "scene3d/$fileName" else null

    /** Decision 2287: its path among the assets of the install-time pack it comes in ([PlayInstallTimeAssetPack]), `null` for one in none. */
    val installTimeAssetPath: String? get() = if (PlayInstallTimeAssetPack.ofM3daPack(this) != null) "scene3d/$fileName" else null
}

/** What a pack on the disk is. */
enum class RegionalPackStatus { BUNDLED, INSTALLED, DAMAGED, PARTIAL, NOT_INSTALLED }

/** Why a file is not a whole `M3DA` v2 pack. */
enum class M3daHeaderProblem { MISSING, UNREADABLE, TOO_SHORT, BAD_MAGIC, BAD_VERSION, NO_MESHES, TRUNCATED, TRAILING_BYTES }

/** [RegionalM3daPackLocator.validateM3daHeader]'s answer: [problem] is `null` for a whole pack. */
data class M3daHeaderCheck(
    val problem: M3daHeaderProblem?,
    val version: Int = 0,
    val meshCount: Int = 0,
    val byteCount: Long = 0L,
) {
    val isValid: Boolean get() = problem == null
}

/** One pack as [RegionalM3daPackLocator.inspect] found it. */
data class RegionalPackInspection(
    val pack: RegionalM3daPack,
    val status: RegionalPackStatus,
    /** The pack's bytes when it is bundled or installed, 0 otherwise. */
    val bytes: Long,
    /** A damaged pack file and a `.part` file of this pack: what a cleanup may remove. */
    val remnantBytes: Long,
)

/**
 * Decision 1717: finds each region's 3D pack, in the APK or in
 * `filesDir/assetpacks/scene3d/`, and tells a whole one from a damaged or
 * unfinished one by walking its records' headers, never reading the meshes
 * themselves into memory. Nothing here writes or removes a file. Decision
 * 1737: a pack may also be read in place from an external, read-only root
 * per pack (where Play Asset Delivery unpacks it), which is tried first.
 */
object RegionalM3daPackLocator {
    const val PACK_DIRECTORY = "assetpacks/scene3d"
    const val PART_SUFFIX = ".part"
    const val PACK_EXTENSION = ".m3da"
    private const val SCENE3D_DIRECTORY = "scene3d"
    private const val ASSETS_DIRECTORY = "assets"

    /** Taipei's bundled pack as decision 2033 measured it, for an APK whose asset size cannot be read. */
    const val TAIPEI_BUNDLED_ESTIMATE_BYTES = 6_454_452L

    /** More than any pack holds: a count past it is a damaged header, not a pack to walk. */
    private const val MAX_MESHES = 1_000_000
    private const val MAX_NAME_BYTES = 4_096
    /** Six bounds floats, then the vertex and index counts. */
    private const val RECORD_FIXED_BYTES = 6 * 4 + 2 * 4

    fun packRoot(filesDir: File): File = File(filesDir, PACK_DIRECTORY)

    /**
     * Whether [file] is a whole `M3DA` v2 pack: the magic `M3DA`, version 2,
     * at least one mesh, and every mesh record inside the file, the last one
     * ending where the file ends. Reads only the 16-byte header and each
     * record's own header, seeking past the vertices and indices.
     */
    fun validateM3daHeader(file: File): M3daHeaderCheck {
        if (!file.isFile) return M3daHeaderCheck(M3daHeaderProblem.MISSING)
        return try {
            RandomAccessFile(file, "r").use { walk(it) }
        } catch (_: IOException) {
            M3daHeaderCheck(M3daHeaderProblem.UNREADABLE, byteCount = file.length())
        } catch (_: SecurityException) {
            M3daHeaderCheck(M3daHeaderProblem.UNREADABLE, byteCount = file.length())
        }
    }

    private fun walk(input: RandomAccessFile): M3daHeaderCheck {
        val length = input.length()
        if (length < Scene3DAsset.M3DA_HEADER_BYTES) {
            return M3daHeaderCheck(M3daHeaderProblem.TOO_SHORT, byteCount = length)
        }
        val magic = readIntLe(input)
        if (magic != Scene3DAsset.M3DA_MAGIC) return M3daHeaderCheck(M3daHeaderProblem.BAD_MAGIC, byteCount = length)
        val version = readIntLe(input)
        if (version != Scene3DAsset.M3DA_VERSION) {
            return M3daHeaderCheck(M3daHeaderProblem.BAD_VERSION, version = version, byteCount = length)
        }
        val meshCount = readIntLe(input)
        readIntLe(input) // flags
        if (meshCount <= 0 || meshCount > MAX_MESHES) {
            return M3daHeaderCheck(M3daHeaderProblem.NO_MESHES, version, meshCount, length)
        }
        var position = Scene3DAsset.M3DA_HEADER_BYTES.toLong()
        repeat(meshCount) {
            if (position + 4 > length) return M3daHeaderCheck(M3daHeaderProblem.TRUNCATED, version, meshCount, length)
            input.seek(position)
            val nameLen = readIntLe(input)
            if (nameLen < 0 || nameLen > MAX_NAME_BYTES) {
                return M3daHeaderCheck(M3daHeaderProblem.TRUNCATED, version, meshCount, length)
            }
            val pad = (4 - (nameLen % 4)) % 4
            val countsAt = position + 4 + nameLen + pad + 6 * 4
            if (countsAt + 8 > length) return M3daHeaderCheck(M3daHeaderProblem.TRUNCATED, version, meshCount, length)
            input.seek(countsAt)
            val vertexCount = readIntLe(input)
            val indexCount = readIntLe(input)
            if (vertexCount < 0 || indexCount < 0) {
                return M3daHeaderCheck(M3daHeaderProblem.TRUNCATED, version, meshCount, length)
            }
            position = position + 4 + nameLen + pad + RECORD_FIXED_BYTES +
                vertexCount.toLong() * Scene3DAsset.VERTEX_STRIDE_BYTES + indexCount.toLong() * Int.SIZE_BYTES
            if (position > length) return M3daHeaderCheck(M3daHeaderProblem.TRUNCATED, version, meshCount, length)
        }
        if (position != length) return M3daHeaderCheck(M3daHeaderProblem.TRAILING_BYTES, version, meshCount, length)
        return M3daHeaderCheck(null, version, meshCount, length)
    }

    private fun readIntLe(input: RandomAccessFile): Int {
        val b0 = input.read()
        val b1 = input.read()
        val b2 = input.read()
        val b3 = input.read()
        if ((b0 or b1 or b2 or b3) < 0) throw IOException("Unexpected end of the pack")
        return b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24)
    }

    /**
     * Each live region's pack: [RegionalPackStatus.BUNDLED] when the APK or an
     * install-time pack beside it (decision 2287) carries it ([bundledAssetSize] answers its size; `null` for an asset that is not
     * there), otherwise what lies in [packRoot]: a whole pack, a damaged one, a
     * `.part` of one, or nothing.
     */
    fun inspect(
        packRoot: File,
        externalRoots: Map<RegionalM3daPack, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { null },
    ): List<RegionalPackInspection> =
        RegionalM3daPack.entries.map { pack -> inspect(pack, packRoot, externalRoots, bundledAssetSize) }

    /**
     * Decision 1737: a whole pack under [externalRoots]' folder for [pack]
     * counts as installed; [RegionalPackInspection.remnantBytes] is only ever
     * what lies in [packRoot], never anything in an external folder.
     */
    fun inspect(
        pack: RegionalM3daPack,
        packRoot: File,
        externalRoots: Map<RegionalM3daPack, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { null },
    ): RegionalPackInspection {
        val file = File(packRoot, pack.fileName)
        val part = File(packRoot, pack.partFileName)
        val partBytes = if (part.isFile) part.length() else 0L
        val check = if (file.isFile) validateM3daHeader(file) else null
        val damagedBytes = if (check != null && !check.isValid) file.length() else 0L
        val remnantBytes = partBytes + damagedBytes
        val external = externalRoots[pack]?.let { resolveExternalPackFile(pack, it) }

        val bundledBytes = (pack.bundledAssetPath ?: pack.installTimeAssetPath)?.let { path -> runCatching { bundledAssetSize(path) }.getOrNull() }
        val (status, bytes) = when {
            bundledBytes != null -> RegionalPackStatus.BUNDLED to bundledBytes.coerceAtLeast(0L)
            external != null -> RegionalPackStatus.INSTALLED to external.length()
            check?.isValid == true -> RegionalPackStatus.INSTALLED to check.byteCount
            check != null -> RegionalPackStatus.DAMAGED to 0L
            part.isFile -> RegionalPackStatus.PARTIAL to 0L
            else -> RegionalPackStatus.NOT_INSTALLED to 0L
        }
        return RegionalPackInspection(pack, status, bytes, remnantBytes)
    }

    /**
     * [pack]'s whole file, to hand to [Scene3DAsset.loadPack]: first the one
     * under [externalRoots]' folder for [pack] (decision 1737, a Play Asset
     * Delivery pack's `assetsPath()`, read where it lies, never copied), else
     * the one in [packRoot]; `null` for a missing, damaged or unfinished one.
     * Never throws.
     */
    fun resolveReadablePackFile(
        pack: RegionalM3daPack,
        packRoot: File,
        externalRoots: Map<RegionalM3daPack, File> = emptyMap(),
    ): File? {
        externalRoots[pack]?.let { root -> resolveExternalPackFile(pack, root)?.let { return it } }
        val file = File(packRoot, pack.fileName)
        return runCatching { file.takeIf { validateM3daHeader(it).isValid } }.getOrNull()
    }

    /**
     * Decision 1737: where [pack] may lie under an external, read-only root
     * (a Play Asset Delivery pack's folder), in the order they are tried:
     * `<root>/<file>`, `<root>/scene3d/<file>`, `<root>/assets/scene3d/<file>`.
     */
    fun externalCandidates(pack: RegionalM3daPack, externalRoot: File): List<File> = listOf(
        File(externalRoot, pack.fileName),
        File(File(externalRoot, SCENE3D_DIRECTORY), pack.fileName),
        File(File(File(externalRoot, ASSETS_DIRECTORY), SCENE3D_DIRECTORY), pack.fileName),
    )

    /** The first of [externalCandidates] that is a whole pack, `null` for none. Never throws, never writes. */
    fun resolveExternalPackFile(pack: RegionalM3daPack, externalRoot: File): File? =
        runCatching {
            externalCandidates(pack, externalRoot).firstOrNull { validateM3daHeader(it).isValid }
        }.getOrNull()

    /**
     * Decision 2232: the `<regionKey>_anchors.json` beside [pack]'s whole `.m3da`
     * under [externalRoot] (Play Asset Delivery `assetsPath()`), or `null` when
     * missing, empty, or over [MAX_ANCHORS_FILE_BYTES]. Never throws, never writes.
     */
    fun resolveExternalAnchorsFile(pack: RegionalM3daPack, externalRoot: File): File? =
        runCatching {
            val packFile = resolveExternalPackFile(pack, externalRoot) ?: return@runCatching null
            val anchors = File(packFile.parentFile, anchorsFileName(pack.regionKey))
            anchors.takeIf { it.isFile && it.length() in 1L..MAX_ANCHORS_FILE_BYTES }
        }.getOrNull()
}
