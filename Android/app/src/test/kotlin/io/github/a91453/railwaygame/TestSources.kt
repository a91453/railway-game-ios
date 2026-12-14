package io.github.a91453.railwaygame

import java.io.File

/**
 * The app's own sources and the repository's files, read as text by the
 * tests that guard how the screens are wired (no device runs here).
 */
internal object StringsAndWiringTestSources {
    fun mainDir(): File {
        val candidates = listOf(File("src/main"), File("app/src/main"), File("Android/app/src/main"))
        return candidates.firstOrNull { File(it, "AndroidManifest.xml").isFile }
            ?: error("The app's sources were not found from ${File(".").absolutePath}")
    }

    fun source(path: String): String =
        File(mainDir(), "kotlin/io/github/a91453/railwaygame/$path").readText()

    /** A file of the repository, by its path from the repository's root. */
    fun repositoryFile(path: String): File {
        // main -> src -> app -> Android -> the repository.
        var root = mainDir().absoluteFile
        repeat(4) { root = root.parentFile ?: error("The repository was not found above ${root.path}") }
        return File(root, path)
    }
}
