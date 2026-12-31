package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.SaveMigrationIntegrityEngine as Engine
import io.github.a91453.railwaygame.SaveMigrationIntegrityRegistry as Registry
import kotlin.math.truncate

/**
 * Decision 2097 (Android 1:1 port of iOS decision 1636,
 * `Sources/GamePresentation/SaveMigrationIntegrityAdvisor.swift`): a read-only
 * assessment of the save list already on screen. No file access, world
 * decoding, or assumptions about a stored checksum.
 *
 * Reuses [AdvisorLanguage] and [AdvisorText.grouped] from `AdvisorText.kt`.
 */

/** Whether a listed save is an autosave or a manual save (iOS `SaveLibrary.Kind`). */
enum class SaveEntryKind {
    AUTOSAVE,
    MANUAL,
}

/** Why a listed save cannot be loaded (iOS `SaveError`). */
sealed class SaveEntryProblem {
    data object NotASave : SaveEntryProblem()
    data class NewerVersion(val version: Long) : SaveEntryProblem()
    data object Damaged : SaveEntryProblem()
    data object FileSystem : SaveEntryProblem()
    data object TooLarge : SaveEntryProblem()
}

/**
 * Read-only metadata of one listed save (mirrors the fields of iOS
 * `SaveLibrary.Entry` inspected by `SaveMigrationIntegrityAdvisor`).
 */
data class SaveIntegrityEntry(
    val id: String,
    val kind: SaveEntryKind,
    val savedAtEpochSec: Double? = null,
    val savedAtLabel: String? = null,
    val summaryGameSeconds: Long? = null,
    val problem: SaveEntryProblem? = null,
    val name: String? = null,
    val listedVersion: Long? = null,
    val listedBytes: Long? = null,
)

class SaveMigrationIntegrityAdvisor(
    val title: String,
    val summary: String,
    val protection: String,
    val backupAdvice: String,
    val atomicWrite: String,
    val rows: List<Row>,
    val needsReview: Boolean,
) {
    data class Row(
        val id: String,
        val name: String,
        val compatibility: String,
        val capacity: String,
        val fingerprint: String?,
        val needsReview: Boolean,
    )

    companion object {
        /** Current save schema version (iOS `SavedGame.currentVersion`). */
        const val CURRENT_VERSION: Long = Registry.CURRENT_SCHEMA_VERSION

        /** Seconds per game minute (GameCore `GameTime.secondsPerMinute`). */
        const val SECONDS_PER_MINUTE: Long = 60L

        /**
         * Entries are in the launcher's order. The first usable autosave is
         * Continue, even when it happens to be a numbered slot.
         */
        fun report(
            entries: List<SaveIntegrityEntry>,
            language: AdvisorLanguage,
            currentVersion: Long = CURRENT_VERSION,
            isCancelled: () -> Boolean = { false },
        ): SaveMigrationIntegrityAdvisor? {
            if (entries.isEmpty() || isCancelled()) return null
            val rows = mutableListOf<Row>()
            var reviews = 0
            var foundContinue = false
            var earlier = 0
            for (entry in entries) {
                if (isCancelled()) return null
                val autosave = entry.kind == SaveEntryKind.AUTOSAVE && entry.problem == null
                val isContinue = autosave && !foundContinue
                val row = assess(entry, isContinue = isContinue, language = language, currentVersion = currentVersion)
                rows.add(row)
                if (row.needsReview) reviews += 1
                if (autosave) {
                    if (foundContinue && !row.needsReview) earlier += 1
                    foundContinue = true
                }
            }
            val rotating = Registry.backupRules.count { it.rotatesOnEveryCommit }
            val generations = Registry.backupRules.count { it.slot != SaveSlotKind.PRIMARY }
            val protection = when {
                earlier == 0 -> language.pick(
                    "No earlier autosaves passed both checks.",
                    "沒有通過版本與大小檢查的較早自動存檔。",
                    "バージョンとサイズの条件を満たす以前の自動保存はありません。",
                )
                earlier < rotating -> language.pick(
                    "Basic protection · Earlier autosaves passing both checks · $earlier",
                    "基本保護 · 通過檢查的較早自動存檔 $earlier 份",
                    "基本保護 · 条件を満たす以前の自動保存 $earlier 件",
                )
                else -> language.pick(
                    "Rotation covered · Earlier autosaves passing both checks · $earlier",
                    "輪替備份充足 · 通過檢查的較早自動存檔 $earlier 份",
                    "ローテーションに必要な数を確保 · 条件を満たす以前の自動保存 $earlier 件",
                )
            }
            if (isCancelled()) return null
            return SaveMigrationIntegrityAdvisor(
                title = language.pick(
                    "Save health · Current format v$currentVersion",
                    "存檔健康度 · 目前格式 v$currentVersion",
                    "セーブデータの状態 · 現在の形式 v$currentVersion",
                ),
                summary = if (reviews == 0) {
                    language.pick(
                        "All save versions and sizes are within limits.",
                        "所有存檔的版本與大小都符合限制。",
                        "すべてのセーブデータがバージョンとサイズの条件を満たしています。",
                    )
                } else {
                    language.pick(
                        "Saves to review · $reviews of ${rows.size}",
                        "需留意 $reviews 份，共 ${rows.size} 份存檔",
                        "要確認 $reviews 件（全 ${rows.size} 件）",
                    )
                },
                protection = protection,
                backupAdvice = language.pick(
                    "For $generations backups, keep $rotating rotating autosaves and a separate copy before migration.",
                    "建議保留 $generations 代備份，包含 $rotating 份輪替自動存檔和 1 份遷移前另存的副本。",
                    "バックアップは、自動保存を順に入れ替える $rotating 世代と移行前に別途保存する 1 世代の計 $generations 世代を推奨します。",
                ),
                atomicWrite = language.pick(
                    "A new save replaces the old file only after writing finishes.",
                    "新存檔寫入完成後，才會整份取代原檔。",
                    "新しいデータの書き込みが完了してから、元のファイルを置き換えます。",
                ),
                rows = rows,
                needsReview = reviews > 0,
            )
        }

        private fun assess(
            entry: SaveIntegrityEntry,
            isContinue: Boolean,
            language: AdvisorLanguage,
            currentVersion: Long,
        ): Row {
            val version: Long? = when (val problem = entry.problem) {
                is SaveEntryProblem.NewerVersion -> problem.version
                null -> entry.listedVersion
                else -> null
            }

            // A rotating autosave (or another manual version) cannot prove a
            // matching pre-migration copy. Only preview the route after backup.
            val plan = version?.let {
                Engine.planMigration(
                    sourceVersion = it,
                    targetVersion = currentVersion,
                    hasPreMigrationBackup = false,
                )
            }
            val compatibility = if (version != null && plan != null) {
                when (plan.outcome) {
                    SaveMigrationPlanOutcome.UP_TO_DATE -> language.pick(
                        "Save v$version · No migration needed",
                        "存檔 v$version · 無須遷移",
                        "セーブデータ v$version · 移行不要",
                    )
                    SaveMigrationPlanOutcome.BLOCKED_MISSING_BACKUP,
                    SaveMigrationPlanOutcome.MIGRATE,
                    -> {
                        val preview = Engine.planMigration(
                            sourceVersion = version,
                            targetVersion = currentVersion,
                            hasPreMigrationBackup = true,
                        )
                        val path = (listOf(version) + preview.steps.map { it.toVersion })
                            .joinToString(" → ") { "v$it" }
                        language.pick(
                            "Back up first, then migrate in stages · $path",
                            "請先備份，再逐步遷移 · $path",
                            "先にバックアップを取り、段階的に移行してください · $path",
                        )
                    }
                    SaveMigrationPlanOutcome.REJECTED_NEWER_VERSION_REQUIRES_APP_UPDATE -> language.pick(
                        "Save v$version · Update the app to open it.",
                        "存檔 v$version · 版本較新，請先更新 App 才能讀取。",
                        "セーブデータ v$version · 読み込むにはアプリを更新してください。",
                    )
                    SaveMigrationPlanOutcome.REJECTED_UNSUPPORTED_LEGACY,
                    SaveMigrationPlanOutcome.REJECTED_INVALID_TARGET,
                    -> language.pick(
                        "Save v$version · Unsupported version",
                        "存檔 v$version · 不支援此版本",
                        "セーブデータ v$version · 非対応のバージョン",
                    )
                }
            } else {
                language.pick(
                    "Save version unavailable",
                    "無法確認存檔版本",
                    "セーブデータのバージョンを確認できません",
                )
            }

            val limit = Registry.MAX_SAVE_PAYLOAD_BYTES
            val limitMiB = limit / (1_024L * 1_024L)
            val bytes = entry.listedBytes
            var fingerprint: String? = null
            val capacity = if (bytes != null && bytes >= 0L) {
                val capText = if (bytes > limit) {
                    val over = AdvisorText.grouped(bytes - limit)
                    language.pick(
                        "Over the $limitMiB MiB limit by $over B",
                        "超出 $limitMiB MiB 上限 $over B",
                        "上限 $limitMiB MiB を $over B 超過",
                    )
                } else {
                    val left = AdvisorText.grouped(limit - bytes)
                    language.pick(
                        "Remaining until $limitMiB MiB · $left B",
                        "距 $limitMiB MiB 上限還有 $left B",
                        "上限 $limitMiB MiB まで残り $left B",
                    )
                }
                // Decision 1655: truncate fractional seconds toward zero to match
                // ISO-8601 serialization while rejecting non-finite or out-of-range
                // dates safely.
                val summarySeconds = entry.summaryGameSeconds
                val epochSec = entry.savedAtEpochSec
                if (version != null && summarySeconds != null && epochSec != null) {
                    val savedAt = exactTruncatedEpochSeconds(epochSec)
                    if (savedAt != null) {
                        val metadata = SaveMetadataSummary(
                            schemaVersion = version,
                            slot = entry.id,
                            playedMinutes = summarySeconds / SECONDS_PER_MINUTE,
                            savedAtUnixSec = savedAt,
                            payloadBytes = bytes,
                        )
                        val digest = Engine.checksumHex(metadata.canonicalString)
                        fingerprint = language.pick(
                            "Metadata fingerprint · $digest",
                            "存檔摘要指紋 · $digest",
                            "メタデータのフィンガープリント · $digest",
                        )
                    }
                }
                capText
            } else {
                language.pick(
                    "File size unavailable",
                    "無法確認檔案大小",
                    "ファイルサイズを確認できません",
                )
            }

            val label = entry.name ?: entry.savedAtLabel ?: entry.id
            val name = when {
                isContinue -> language.pick(
                    "Continue · $label",
                    "繼續遊戲 · $label",
                    "続きから · $label",
                )
                entry.kind == SaveEntryKind.AUTOSAVE -> language.pick(
                    "Autosave · $label",
                    "自動存檔 · $label",
                    "自動保存 · $label",
                )
                else -> label
            }
            val listedBytes = entry.listedBytes ?: -1L
            return Row(
                id = entry.id,
                name = name,
                compatibility = compatibility,
                capacity = capacity,
                fingerprint = fingerprint,
                needsReview = plan?.outcome != SaveMigrationPlanOutcome.UP_TO_DATE || listedBytes !in 0L..limit,
            )
        }

        /** Matches Swift `Int(exactly: value.rounded(.towardZero))` for 64-bit signed `Long`. */
        private fun exactTruncatedEpochSeconds(epochSec: Double): Long? {
            if (!epochSec.isFinite()) return null
            val truncated = truncate(epochSec)
            if (truncated < -9_223_372_036_854_775_808.0 || truncated >= 9_223_372_036_854_775_808.0) {
                return null
            }
            return truncated.toLong()
        }
    }
}
