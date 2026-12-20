import Foundation
import GameCore

/// Decision 1636. A read-only assessment of the list already on screen.
/// No file access, world decoding, or assumptions about a stored checksum.
public struct SaveMigrationIntegrityAdvisor: Sendable {
    private typealias Registry = SaveMigrationIntegrityRegistry
    private typealias Engine = SaveMigrationIntegrityEngine

    public struct Row: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let compatibility: String
        public let capacity: String
        public let fingerprint: String?
        public let needsReview: Bool
    }

    public let title: String
    public let summary: String
    public let protection: String
    public let backupAdvice: String
    public let atomicWrite: String
    public let rows: [Row]
    public let needsReview: Bool

    /// Entries are in the launcher's order. The first usable autosave is
    /// Continue, even when it happens to be a numbered slot.
    @concurrent public static func report(entries: [SaveLibrary.Entry], in language: DisplayLanguage) async -> Self? {
        guard !entries.isEmpty, !Task.isCancelled else { return nil }
        var rows: [Row] = []
        var reviews = 0
        var foundContinue = false
        var earlier = 0
        for entry in entries {
            guard !Task.isCancelled else { return nil }
            let autosave = entry.kind == .autosave && entry.problem == nil
            let isContinue = autosave && !foundContinue
            let row = assess(entry, isContinue: isContinue, in: language)
            rows.append(row)
            if row.needsReview { reviews += 1 }
            if autosave {
                if foundContinue && !row.needsReview { earlier += 1 }
                foundContinue = true
            }
        }
        let rotating = Registry.backupRules.filter(\.rotatesOnEveryCommit).count
        let generations = Registry.backupRules.filter { $0.slot != .primary }.count
        let protection: String
        if earlier == 0 {
            protection = language.text("No earlier autosaves passed both checks.", "沒有通過版本與大小檢查的較早自動存檔。")
        } else if earlier < rotating {
            protection = language.text("Basic protection · Earlier autosaves passing both checks · \(earlier)", "基本保護 · 通過檢查的較早自動存檔 \(earlier) 份")
        } else {
            protection = language.text("Rotation covered · Earlier autosaves passing both checks · \(earlier)", "輪替備份充足 · 通過檢查的較早自動存檔 \(earlier) 份")
        }
        guard !Task.isCancelled else { return nil }
        return Self(
            title: language.text("Save health · Current format v\(SavedGame.currentVersion)", "存檔健康度 · 目前格式 v\(SavedGame.currentVersion)"),
            summary: reviews == 0
                ? language.text("All save versions and sizes are within limits.", "所有存檔的版本與大小都符合限制。")
                : language.text("Saves to review · \(reviews) of \(rows.count)", "需留意 \(reviews) 份，共 \(rows.count) 份存檔"),
            protection: protection,
            backupAdvice: language.text(
                "For \(generations) backups, keep \(rotating) rotating autosaves and a separate copy before migration.",
                "建議保留 \(generations) 代備份，包含 \(rotating) 份輪替自動存檔和 1 份遷移前另存的副本。"
            ),
            atomicWrite: language.text(
                "A new save replaces the old file only after writing finishes.",
                "新存檔寫入完成後，才會整份取代原檔。"
            ),
            rows: rows, needsReview: reviews > 0
        )
    }

    private static func assess(_ entry: SaveLibrary.Entry, isContinue: Bool, in language: DisplayLanguage) -> Row {
        let version: Int?
        switch entry.problem {
        case .newerVersion(let newer): version = newer
        case nil: version = entry.listedVersion
        default: version = nil
        }

        // A rotating autosave (or another manual version) cannot prove a
        // matching pre-migration copy. Only preview the route after backup.
        let plan = version.map {
            Engine.planMigration(sourceVersion: $0, targetVersion: SavedGame.currentVersion, hasPreMigrationBackup: false)
        }
        let compatibility: String
        if let version, let plan {
            switch plan.outcome {
            case .upToDate:
                compatibility = language.text("Save v\(version) · No migration needed", "存檔 v\(version) · 無須遷移")
            case .blockedMissingBackup, .migrate:
                let preview = Engine.planMigration(
                    sourceVersion: version, targetVersion: SavedGame.currentVersion, hasPreMigrationBackup: true
                )
                let path = ([version] + preview.steps.map(\.toVersion)).map { "v\($0)" }.joined(separator: " → ")
                compatibility = language.text("Back up first, then migrate in stages · \(path)", "請先備份，再逐步遷移 · \(path)")
            case .rejectedNewerVersionRequiresAppUpdate:
                compatibility = language.text("Save v\(version) · Update the app to open it.", "存檔 v\(version) · 版本較新，請先更新 App 才能讀取。")
            case .rejectedUnsupportedLegacy, .rejectedInvalidTarget:
                compatibility = language.text("Save v\(version) · Unsupported version", "存檔 v\(version) · 不支援此版本")
            }
        } else {
            compatibility = language.text("Save version unavailable", "無法確認存檔版本")
        }

        let limit = Registry.maxSavePayloadBytes
        let limitMiB = limit / (1_024 * 1_024)
        let capacity: String
        var fingerprint: String?
        if let bytes = entry.listedBytes, bytes >= 0 {
            if bytes > limit {
                let over = (bytes - limit).groupedText
                capacity = language.text("Over the \(limitMiB) MiB limit by \(over) B", "超出 \(limitMiB) MiB 上限 \(over) B")
            } else {
                let left = (limit - bytes).groupedText
                capacity = language.text("Remaining until \(limitMiB) MiB · \(left) B", "距 \(limitMiB) MiB 上限還有 \(left) B")
            }
            // The list has game time, not wall-clock play duration. This
            // identifies the metadata only and never certifies the world.
            // Decision 1655: truncate fractional seconds toward zero to match
            // ISO-8601 serialization while rejecting non-finite or out-of-range
            // dates safely.
            if let version, let summary = entry.summary, let date = entry.savedAt,
               let savedAt = Int(exactly: date.timeIntervalSince1970.rounded(.towardZero)) {
                let metadata = SaveMetadataSummary(
                    schemaVersion: version, slot: entry.id, playedMinutes: Int(summary.seconds / GameTime.secondsPerMinute),
                    savedAtUnixSec: savedAt, payloadBytes: bytes
                )
                let digest = Engine.checksumHex(metadata.canonicalString)
                fingerprint = language.text("Metadata fingerprint · \(digest)", "存檔摘要指紋 · \(digest)")
            }
        } else {
            capacity = language.text("File size unavailable", "無法確認檔案大小")
        }

        let label = entry.name ?? entry.savedAt?.formatted(date: .abbreviated, time: .shortened) ?? entry.id
        let name: String
        if isContinue {
            name = language.text("Continue · \(label)", "繼續遊戲 · \(label)")
        } else if entry.kind == .autosave {
            name = language.text("Autosave · \(label)", "自動存檔 · \(label)")
        } else {
            name = label
        }
        return Row(
            id: entry.id, name: name, compatibility: compatibility, capacity: capacity, fingerprint: fingerprint,
            needsReview: plan?.outcome != .upToDate || !(0...limit).contains(entry.listedBytes ?? -1)
        )
    }
}
