import Foundation
import GameCore

// The app's saves (Stage C4), after the `Ci/` reference's local saves
// (`buildLocalSavePayload`: `{app, version, exportedAt, data}`; the draft it
// keeps while the player builds; slots, export and import): JSON files in a
// folder, the world in GameCore's versioned `SavedGame`. Foundation is used
// here and nowhere else in GamePresentation, for JSON and files only; it is
// part of the Swift toolchain on Linux too, so all of this is tested there.

/// The saves in one folder: the autosaves, and the player's own saves, one
/// file each.
///
/// Decision 192: the autosaves are the latest, `autosave.json`, written
/// whenever the game is left (the app leaves the foreground, the player
/// goes back to the start screen), and up to ``autosaveSlots`` taken in
/// turn every 15 minutes of play, `autosave-<n>.json`, each with the next
/// number, so the player can go back to one of them. A build before 192
/// wrote `autosave.json` alone; it is read as before.
///
/// A file is `{"app": "RailwayGame", "savedAt": "…", "summary": {…},
/// "game": {"saveVersion": 2, "world": {…}}}`. The summary repeats a few
/// facts of the world so a list of saves reads without decoding every
/// world; `game` is GameCore's ``SavedGame`` and alone decides what loads.
public struct SaveLibrary: Sendable {
    /// What a save is: one the app writes by itself (the latest or one of
    /// the slots, decision 192), or one the player made.
    public enum Kind: Hashable, Sendable {
        case autosave
        case manual
    }

    /// A save in the folder, as listed. An unreadable file is listed too,
    /// with the reason, so the player can delete it.
    public struct Entry: Identifiable, Hashable, Sendable {
        /// The file's name.
        public let id: String
        public let kind: Kind
        public let savedAt: Date?
        public let summary: SaveSummary?
        /// Why the file cannot be loaded, or `nil` when it can be tried.
        public let problem: SaveError?
        /// The name the player gave it (decision 184), or `nil`: the list
        /// then names it by when it was saved. Kept beside the file, never
        /// in the game.
        public let name: String?

        /// The number of an autosave taken in turn (decision 192), or `nil`
        /// for the latest autosave and the player's own saves.
        public var slot: Int? { SaveLibrary.slotNumber(of: id) }

        /// Decision 502: the row of the player's saves the game is kept in.
        /// A save of the player's is its own row (an earlier version, its
        /// row's); an autosave names the row its game was last saved in or
        /// loaded from, or `nil` when it has none yet.
        public let row: String?

        /// How many earlier versions its row keeps (decision 502): at most
        /// ``SaveLibrary/versionsKept`` less one of the player's saves, and
        /// the game as last left without saving.
        public let earlierVersions: Int

        /// Decision 1636: metadata already read when listing the folder.
        /// Neither field is persisted or used to decide what loads.
        let listedVersion: Int?
        let listedBytes: Int?

        /// How long ago it was saved, by the clock on the wall (decision
        /// 192): "just now", "12 min ago", "3 h ago", "2 d ago"; "剛剛",
        /// "12 分鐘前"…; `nil` when that is not known.
        public func savedAgoText(at now: Date, in language: DisplayLanguage) -> String? {
            savedAt.map { SaveLibrary.agoText(from: $0, to: now, in: language) }
        }

        init(
            id: String, kind: Kind, savedAt: Date?, summary: SaveSummary?, problem: SaveError?, name: String? = nil,
            row: String? = nil, earlierVersions: Int = 0, listedVersion: Int? = nil, listedBytes: Int? = nil
        ) {
            self.id = id
            self.kind = kind
            self.savedAt = savedAt
            self.summary = summary
            self.problem = problem
            self.name = name
            self.row = kind == .manual ? SaveLibrary.row(of: id) : row
            self.earlierVersions = earlierVersions
            self.listedVersion = listedVersion
            self.listedBytes = listedBytes
        }
    }

    /// How a list of saves is ordered (decision 184).
    public enum Order: String, CaseIterable, Hashable, Sendable {
        /// The latest saved first: ``entries()``'s order.
        case newest
        case oldest
        /// By the player's name, then the date's, alphabetically.
        case name

        public func displayName(in language: DisplayLanguage) -> String {
            switch self {
            case .newest: language.text("Newest first", "最新的在前")
            case .oldest: language.text("Oldest first", "最舊的在前")
            case .name: language.text("By name", "依名稱")
            }
        }
    }

    /// How many autosaves taken every 15 minutes are kept (decision 192),
    /// beside the latest: a high-speed demo's save is some 7.2 MB, so at
    /// most six files, some 43 MB.
    public static let autosaveSlots = 5

    /// How many versions a row of the player's saves keeps (decision 502):
    /// the one listed and the two saved before it, so a save made by
    /// mistake can be undone.
    public static let versionsKept = 3

    /// The longest name a save keeps; a longer one is cut.
    public static let maximumNameLength = 60

    /// The `"app"` every save names. Keep this identifier for save compatibility.
    public static let appName = "RailwayGame"
    static let autosaveFile = "autosave.json"
    /// The autosaves taken in turn (decision 192) are `autosave-<n>.json`.
    static let slotPrefix = "autosave-"
    /// What a save's news log's file name ends with: `autosave.json`'s is
    /// `autosave.news.json`.
    static let newsSuffix = ".news.json"
    /// What the file holding a save's name ends with (decision 184):
    /// `save-….json`'s is `save-….name`, plain UTF-8 text. Not `.json`, so
    /// no build lists it as a save.
    static let nameSuffix = ".name"
    /// Decision 502: the earlier versions of row `<stem>.json` are
    /// `Versions/<stem>/1.json` (the latest of them), `2.json`…, each with
    /// its news log. A folder, so no build lists them as saves, and the
    /// iCloud round (decision 397) copies none of them.
    static let versionsFolder = "Versions"
    /// Where saves being deleted wait until all of them are moved
    /// (``delete(_:)``), so a delete is all or nothing.
    static let deletingFolder = "Deleting"
    static let donePrefix = "done-"

    public let directory: URL
    /// The headers already read (decision 497), shared by the library's
    /// copies.
    private let headers: HeaderCache

    /// The saves in `directory`; the headers read are kept for the next
    /// launch in `headers`, a folder of their own outside it, when given
    /// (decision 497).
    public init(directory: URL, headers: URL? = nil) {
        self.directory = directory
        self.headers = HeaderCache(directory: headers)
    }

    /// How many save files the library has read whole for their headers:
    /// a list reads only those that changed since (decision 497).
    var headersRead: Int { headers.reads }

    /// The saves in the app's Application Support folder, `Saves/`.
    public static func standard() throws -> SaveLibrary {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let caches = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return SaveLibrary(
            directory: support.appendingPathComponent("Saves", isDirectory: true),
            headers: caches?.appendingPathComponent("SaveHeaders", isDirectory: true)
        )
    }

    // MARK: - Listing

    /// Every save in the folder: the autosave first, then the player's own,
    /// the newest first; files that cannot be read last, by name. An empty
    /// list when the folder does not exist yet.
    public func entries() -> [Entry] {
        tidyUp()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        // A save's news log (decision 175) lies beside it and is no save.
        let saves = names.filter { $0.hasSuffix(".json") && !$0.hasSuffix(Self.newsSuffix) }
        headers.forget(allBut: Set(saves))
        return Self.listed(saves.map(entry(named:)))
    }

    /// The autosaves alone (decision 192), as ``entries()`` lists them: the
    /// newest first. Reads no save of the player's.
    public func autosaves() -> [Entry] {
        Self.listed(autosaveFiles().map(entry(named:)))
    }

    /// The newest autosave that can be loaded, or `nil` (decision 192).
    /// Reads two files at most: the latest, and the autosave taken in turn
    /// with the highest number, the newest of those (each is numbered
    /// after the last). A save of the high-speed demo takes some 70 ms to
    /// read, and this is read while the game waits.
    public func newestAutosave() -> Entry? {
        newestCandidates().first { $0.problem == nil }
    }

    /// The latest autosave and the highest-numbered one taken in turn, as
    /// ``entries()`` orders them.
    private func newestCandidates() -> [Entry] {
        let files = autosaveFiles()
        let highest = files.compactMap(Self.slotNumber).max().map(Self.slotFile)
        return Self.listed([Self.autosaveFile, highest].compactMap { $0 }.filter(files.contains).map(entry(named:)))
    }

    /// `entries` in ``entries()``'s order.
    private static func listed(_ entries: [Entry]) -> [Entry] {
        entries.sorted { lhs, rhs in
            if (lhs.kind == .autosave) != (rhs.kind == .autosave) { return lhs.kind == .autosave }
            switch (lhs.savedAt, rhs.savedAt) {
            case let (left?, right?) where left != right: return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            default:
                // Two autosaves of one moment (decision 192: going back
                // keeps the game left in turn, then writes the latest): the
                // latest, then the higher number, was written after.
                if lhs.kind == .autosave, rhs.kind == .autosave, lhs.slot != rhs.slot {
                    return (lhs.slot ?? .max) > (rhs.slot ?? .max)
                }
                return lhs.id < rhs.id
            }
        }
    }

    private func entry(named name: String) -> Entry {
        let kind: Kind = Self.isAutosave(name) ? .autosave : .manual
        let stamp = HeaderCache.Stamp(of: url(of: name))
        guard let header = cachedHeader(ofFile: name, stamp: stamp) else {
            return Entry(id: name, kind: kind, savedAt: nil, summary: nil, problem: .fileSystem, listedBytes: stamp?.size)
        }
        let given = playerName(of: name)
        let versions = kind == .manual ? versionFiles(of: name).count : 0
        switch header {
        case .success(let header):
            return Entry(
                id: name, kind: kind, savedAt: header.savedAt, summary: header.summary, problem: nil, name: given,
                row: header.row.flatMap(Self.validRow), earlierVersions: versions,
                listedVersion: header.game.saveVersion, listedBytes: stamp?.size
            )
        case .failure(let problem):
            return Entry(
                id: name, kind: kind, savedAt: nil, summary: nil, problem: problem, name: given,
                earlierVersions: versions, listedBytes: stamp?.size
            )
        }
    }

    /// `entries` in `order`: the autosave always first, unreadable files
    /// last, as ``entries()`` puts them.
    public static func sorted(_ entries: [Entry], by order: Order) -> [Entry] {
        func group(_ entry: Entry) -> Int {
            entry.kind == .autosave ? 0 : (entry.savedAt == nil ? 2 : 1)
        }
        return entries.enumerated().sorted { lhs, rhs in
            let (left, right) = (lhs.element, rhs.element)
            if group(left) != group(right) { return group(left) < group(right) }
            switch order {
            case .newest:
                break
            case .oldest:
                if let a = left.savedAt, let b = right.savedAt, a != b { return a < b }
            case .name:
                let a = left.name ?? "", b = right.name ?? ""
                // Named saves first, by name; then the rest, newest first.
                if a.isEmpty != b.isEmpty { return !a.isEmpty }
                let order = a.localizedStandardCompare(b)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The header of save file `name` (a path in the folder), read via a
    /// streaming header scan only when the file is not the one last read
    /// (decision 497, 1456); `nil` when it cannot be read.
    private func cachedHeader(ofFile name: String, stamp: HeaderCache.Stamp?) -> Result<Header, SaveError>? {
        let file = url(of: name)
        if let stamp, let known = headers.header(of: name, stamped: stamp) {
            return known
        }
        guard let header = Self.header(ofFile: file) else { return nil }
        headers.keep(header, of: name, stamped: stamp, read: true)
        return header
    }

    // MARK: - Names

    /// The name kept beside save file `file`, or `nil`.
    private func playerName(of file: String) -> String? {
        guard let data = try? Data(contentsOf: url(of: Self.nameFile(of: file))),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return Self.cleanName(text)
    }

    /// `text` as a save's name: on one line, trimmed, at most
    /// ``maximumNameLength`` characters; `nil` when nothing is left.
    public static func cleanName(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        return String(line.prefix(maximumNameLength))
    }

    /// Names `entry` `name` (decision 184), or takes its name away when
    /// `name` is empty, so the list names it by its date again. Only the
    /// player's own saves: the autosave is written over. The save itself
    /// is not touched.
    @discardableResult
    public func rename(_ entry: Entry, to name: String) throws(SaveError) -> Entry {
        guard entry.kind == .manual else { throw .fileSystem }
        let file = url(of: Self.nameFile(of: entry.id))
        let cleaned = Self.cleanName(name)
        do {
            if let cleaned {
                try Data(cleaned.utf8).write(to: file, options: .atomic)
            } else if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        } catch {
            throw .fileSystem
        }
        return Entry(
            id: entry.id, kind: entry.kind, savedAt: entry.savedAt, summary: entry.summary, problem: entry.problem,
            name: cleaned, row: entry.row, earlierVersions: entry.earlierVersions,
            listedVersion: entry.listedVersion, listedBytes: entry.listedBytes
        )
    }

    /// The file name of the name of save file `name`.
    static func nameFile(of name: String) -> String {
        (name.hasSuffix(".json") ? String(name.dropLast(".json".count)) : name) + nameSuffix
    }

    // MARK: - Loading and saving

    /// The world in `entry`, as GameCore reads it.
    public func load(_ entry: Entry) throws(SaveError) -> GameWorld {
        let data: Data
        do {
            data = try Data(contentsOf: url(of: entry.id))
        } catch {
            throw .fileSystem
        }
        return try Self.decode(data)
    }

    /// Writes `world` as the autosave, over the last one, or as a save of
    /// the player's own, saved at `date`. The file is replaced whole or
    /// not at all.
    ///
    /// Decision 502: `row` is the row of the player's saves the game is
    /// kept in. A save of the player's is written as that row's newest
    /// version, the one before kept as an earlier version
    /// (``versionsKept``); without a row, or when `row` is not a name of
    /// one, it is a new row. An autosave keeps `row` in its file, so the
    /// game finds its row again when another game starts
    /// (``archiveAutosave()``) or on another device.
    @discardableResult
    public func save(
        _ world: GameWorld, news: NewsLog? = nil, as kind: Kind, at date: Date, named playerName: String? = nil, row: String? = nil
    ) throws(SaveError) -> Entry {
        let row = row.flatMap(Self.validRow)
        let name = kind == .autosave ? Self.autosaveFile : (row ?? freeName(for: date))
        let writtenBytes: Int
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let staged = kind == .manual ? try stageVersion(of: name) : false
            do {
                let data = try Self.encode(world, row: kind == .autosave ? row : nil, at: date)
                try data.write(to: url(of: name), options: .atomic)
                writtenBytes = data.count
            } catch {
                if staged { unstageVersion(of: name) }
                throw error
            }
            // Written: what was there becomes the newest earlier version.
            // Failing only leaves it waiting, for the next save to finish.
            if staged { try? commitVersion(of: name) }
        } catch let error as SaveError {
            throw error
        } catch {
            throw .fileSystem
        }
        // The news log is a convenience: failing to keep it never fails the
        // save.
        if let news, let log = try? JSONEncoder().encode(news) {
            try? log.write(to: url(of: Self.newsFile(of: name)), options: .atomic)
        }
        let summary = SaveSummary(world: world)
        // The list need not read the file it was just given (decision 497).
        if let header = Header(
            app: Self.appName, savedAt: date, summary: summary, saveVersion: SavedGame.currentVersion,
            row: kind == .autosave ? row : nil
        ).asRead {
            headers.keep(.success(header), of: name, stamped: HeaderCache.Stamp(of: url(of: name)), read: false)
        }
        let entry = Entry(
            id: name, kind: kind, savedAt: date, summary: summary, problem: nil, name: self.playerName(of: name),
            row: row, earlierVersions: kind == .manual ? versionFiles(of: name).count : 0,
            listedVersion: SavedGame.currentVersion, listedBytes: writtenBytes
        )
        // So is its name (decision 184); the autosave has none.
        guard kind == .manual, let playerName else { return entry }
        return (try? rename(entry, to: playerName)) ?? entry
    }

    /// What writing an autosave in turn did (decision 192): the autosave
    /// written, and the files of the oldest that it took the place of.
    public struct SlotWrite: Hashable, Sendable {
        public let entry: Entry
        public let removed: [String]
    }

    /// Writes `world` as the next autosave taken in turn (decision 192),
    /// `autosave-<n>.json` with the next number, then deletes the oldest
    /// beyond ``autosaveSlots``. The new one is written whole before any
    /// is deleted, so a failure never leaves fewer than there were.
    ///
    /// Decision 1343: the slot named `sparing` (the one being gone back
    /// to) is not deleted to make room, as ``keepLatestAutosaveInSlot(sparing:)``
    /// spares it: until the game gone back to is autosaved as the latest,
    /// it is the only copy of that game on the device.
    @discardableResult
    public func saveAutosaveSlot(
        _ world: GameWorld, news: NewsLog? = nil, at date: Date, row: String? = nil, sparing: String? = nil
    ) throws(SaveError) -> SlotWrite {
        guard world.invariantViolation() == nil else { throw .damaged }
        let row = row.flatMap(Self.validRow)
        let data = try Self.encode(world, row: row, at: date)
        let name = Self.slotFile(nextSlot())
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url(of: name), options: .atomic)
        } catch {
            throw .fileSystem
        }
        if let news, let log = try? JSONEncoder().encode(news) {
            try? log.write(to: url(of: Self.newsFile(of: name)), options: .atomic)
        }
        let removed = pruneSlots(sparing: sparing.flatMap(Self.slotNumber))
        return SlotWrite(
            entry: Entry(
                id: name, kind: .autosave, savedAt: date, summary: SaveSummary(world: world), problem: nil, row: row,
                listedVersion: SavedGame.currentVersion, listedBytes: data.count
            ),
            removed: removed
        )
    }

    /// Keeps the latest autosave as the next one taken in turn (decision
    /// 192), before the player goes back to an earlier one and the latest
    /// is written over: going back can be undone. The file is moved, not
    /// written again. Does nothing when there is no latest autosave.
    ///
    /// The slot named `sparing` (the one being gone back to) is not
    /// deleted to make room: until the game gone back to is autosaved as
    /// the latest, it may be the only one of that game that can be read
    /// (Continue falling back past damaged ones, decision 192, later).
    public func keepLatestAutosaveInSlot(sparing: String? = nil) throws(SaveError) {
        let latest = url(of: Self.autosaveFile)
        guard FileManager.default.fileExists(atPath: latest.path) else { return }
        let name = Self.slotFile(nextSlot())
        do {
            try FileManager.default.moveItem(at: latest, to: url(of: name))
        } catch {
            throw .fileSystem
        }
        try? FileManager.default.moveItem(at: url(of: Self.newsFile(of: Self.autosaveFile)), to: url(of: Self.newsFile(of: name)))
        pruneSlots(sparing: sparing.flatMap(Self.slotNumber))
    }

    /// Decision 1343: keeps the latest autosave apart from the autosaves
    /// taken in turn, before the player goes back to one of those while
    /// the game being played is on a map that cannot be played now
    /// (decision 1331): the latest may be that game, and it is not taken
    /// in turn, so none of the five is pushed out to make room for it.
    /// It is kept as ``archiveAutosave()`` keeps it, in the row its game
    /// is kept in when that row is still there, else as a save of the
    /// player's own, so it opens again once its map is here. The file is
    /// moved, not written again; nothing else is deleted. Does nothing
    /// when there is no latest autosave.
    ///
    /// Likewise going back from the start screen when the latest autosave
    /// is not known to be playable now (``latestAutosave()``): its map is
    /// missing, damaged or too old, its contents cannot be read, a later
    /// build wrote it, or it was written again since it was read.
    public func keepLatestAutosaveApart() throws(SaveError) {
        let fileManager = FileManager.default
        let latest = url(of: Self.autosaveFile)
        guard fileManager.fileExists(atPath: latest.path) else { return }
        let held = entry(named: Self.autosaveFile)
        if held.problem == nil, let row = held.row, fileManager.fileExists(atPath: url(of: row).path) {
            do throws(SaveError) {
                try keepInRow(held, row: row)
                // Kept in its row: what is left is written over by the next
                // autosave if it cannot be removed now.
                try? fileManager.removeItem(at: latest)
                try? fileManager.removeItem(at: url(of: Self.newsFile(of: Self.autosaveFile)))
                return
            } catch .damaged {
                // The list header can still name a row when the world is
                // unreadable. Preserve its bytes separately below.
            }
        }
        let name = freeName(for: held.savedAt ?? Date())
        do {
            try fileManager.moveItem(at: latest, to: url(of: name))
        } catch {
            throw .fileSystem
        }
        try? fileManager.moveItem(at: url(of: Self.newsFile(of: Self.autosaveFile)), to: url(of: Self.newsFile(of: name)))
    }

    /// Decision 1343: which file the latest autosave (`autosave.json`) is
    /// now: the same file found again has the same stamp; one written
    /// over, moved or synced in since has another.
    public struct AutosaveStamp: Hashable, Sendable {
        let fileNumber: Int?
        let size: Int?
        let modified: Date?
    }

    /// Decisions 1343, 1397: only the map needed to decide whether the
    /// latest can be kept in turn. Opening it still validates the full game.
    public struct LatestAutosave: Sendable {
        public let stamp: AutosaveStamp
        public let map: Result<SavedMap, SaveError>
    }

    /// Decision 1343: the stamp of the latest autosave, or `nil` when
    /// there is none.
    public func latestAutosaveStamp() -> AutosaveStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url(of: Self.autosaveFile).path) else { return nil }
        return AutosaveStamp(
            fileNumber: (attributes[.systemFileNumber] as? NSNumber)?.intValue,
            size: (attributes[.size] as? NSNumber)?.intValue,
            modified: attributes[.modificationDate] as? Date
        )
    }

    /// The latest autosave's map, or `nil` for no file. Reuse the game
    /// being opened when it is the latest. Otherwise read the stamped file
    /// once, independently of the list cache (which needs no world keys).
    public func latestAutosave(known: GameWorld? = nil) -> LatestAutosave? {
        guard let stamp = latestAutosaveStamp() else { return nil }
        if let known { return LatestAutosave(stamp: stamp, map: .success(SavedMap(known))) }
        return LatestAutosave(stamp: stamp, map: Self.autosaveMap(ofFile: url(of: Self.autosaveFile)))
    }

    /// Keeps the newest autosave as a save of the player's own before
    /// another game starts and writes over it, as the reference archives the
    /// current draft before a fresh start
    /// (`archiveMetroAppCurrentDraftBeforeFreshStart`). Does nothing when
    /// there is no autosave.
    ///
    /// Decision 192: the older autosaves of that game are deleted, so the
    /// autosaves are always of the game being played and never more than
    /// ``autosaveSlots`` and the latest. Only the two that may be the
    /// newest are read (``newestAutosave()``); of those, one that cannot be
    /// read is kept as a save of the player's too, listed with why, as
    /// before 192: it may be a later build's.
    ///
    /// Decision 502: the newest goes into the row its game is kept in,
    /// when that row is still there, as the row's newest version (nothing,
    /// when the row already holds that very game); only a game with no
    /// row is a new one.
    ///
    /// Decision 1890: returns the newest as it is kept, for
    /// ``load(_:)`` to read back just as it was left: a save of its own, or
    /// the row's version that holds it (the row itself, when that does);
    /// `nil` when there was none to keep.
    @discardableResult
    public func archiveAutosave() throws(SaveError) -> Entry? {
        let candidates = newestCandidates()
        let newest = candidates.first { $0.problem == nil }
        let kept = Set(candidates.filter { $0 == newest || $0.problem != nil }.map(\.id))
        let files = autosaveFiles()
        var keptIn: String?
        // Kept first: one that fails to move stops here, with none deleted.
        for entry in candidates where kept.contains(entry.id) {
            if entry == newest, let row = entry.row, FileManager.default.fileExists(atPath: url(of: row).path) {
                keptIn = try keepInRow(entry, row: row)
                continue
            }
            let name = freeName(for: entry.savedAt ?? Date())
            do {
                try FileManager.default.moveItem(at: url(of: entry.id), to: url(of: name))
            } catch {
                throw .fileSystem
            }
            if entry == newest { keptIn = name }
            // Its news log goes with it.
            try? FileManager.default.moveItem(at: url(of: Self.newsFile(of: entry.id)), to: url(of: Self.newsFile(of: name)))
        }
        // Deleting is tidying up: failing to never stops the new game.
        // An autosave kept in its row is gone already, or is the game the
        // row holds.
        for name in files where !kept.contains(name) || newest?.id == name && newest?.row != nil {
            try? FileManager.default.removeItem(at: url(of: name))
            try? FileManager.default.removeItem(at: url(of: Self.newsFile(of: name)))
        }
        guard let newest, let keptIn else { return nil }
        return Entry(id: keptIn, kind: .manual, savedAt: newest.savedAt, summary: newest.summary, problem: nil)
    }

    /// The news log kept beside `entry` (decision 175), or an empty one
    /// when there is none or it cannot be read. One damaged in part is read
    /// as far as it can be, its `highestCompanyTitle` first, so company
    /// titles never demote (decisions 1818 and 1856).
    public func news(for entry: Entry) -> NewsLog {
        guard let data = try? Data(contentsOf: url(of: Self.newsFile(of: entry.id))) else {
            return NewsLog()
        }
        return NewsLog.recovering(from: data)
    }

    /// The file name of the news log of save file `name`.
    static func newsFile(of name: String) -> String {
        (name.hasSuffix(".json") ? String(name.dropLast(".json".count)) : name) + newsSuffix
    }

    /// Deletes `entry` with its news log, its name and, a row of the
    /// player's saves, its earlier versions (decision 502).
    public func delete(_ entry: Entry) throws(SaveError) {
        try delete([entry])
    }

    /// Deletes `entries`, each as ``delete(_:)`` does, all or none
    /// (decision 502): every one's files are first moved aside, and one
    /// that cannot be (or a save no longer there) moves the others back
    /// and deletes nothing.
    public func delete(_ entries: [Entry]) throws(SaveError) {
        let fileManager = FileManager.default
        let aside = url(of: Self.deletingFolder).appendingPathComponent(UUID().uuidString, isDirectory: true)
        var moved: [(from: URL, to: URL, member: String)] = []
        do {
            try fileManager.createDirectory(at: aside, withIntermediateDirectories: true)
            for (index, entry) in entries.enumerated() {
                let folder = aside.appendingPathComponent("\(index)", isDirectory: true)
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                var members = [entry.id, Self.newsFile(of: entry.id), Self.nameFile(of: entry.id)]
                if entry.kind == .manual, let row = entry.row, row == entry.id { members.append(Self.versionsPath(of: row)) }
                for (number, member) in members.enumerated() {
                    let from = url(of: member)
                    // The save itself must be there; what lies beside it may not.
                    guard number == 0 || fileManager.fileExists(atPath: from.path) else { continue }
                    let to = folder.appendingPathComponent(member)
                    try fileManager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if failingMoves.contains(member) { throw SaveError.fileSystem }
                    try fileManager.moveItem(at: from, to: to)
                    moved.append((from, to, member))
                }
            }
        } catch {
            var allBack = true
            for (from, to, member) in moved.reversed() {
                do {
                    if failingReturns.contains(member) { throw SaveError.fileSystem }
                    try fileManager.moveItem(at: to, to: from)
                } catch {
                    allBack = false
                }
            }
            // One that could not go back stays set aside, rather than
            // lost, and goes back the next time the saves are listed.
            if allBack { removeSetAside(aside) }
            throw .fileSystem
        }
        // Gone from the list already: failing to free the space only
        // leaves it. Only this delete's own: what a failed one could not
        // put back is kept.
        removeSetAside(aside)
    }

    /// Removes `aside`, then the folder of what deletes set aside when
    /// nothing else is left in it. Named done first, so what is left of
    /// one that cannot be removed whole is not put back.
    private func removeSetAside(_ aside: URL) {
        let fileManager = FileManager.default
        let done = aside.deletingLastPathComponent().appendingPathComponent(Self.donePrefix + aside.lastPathComponent)
        if (try? fileManager.moveItem(at: aside, to: done)) != nil {
            try? fileManager.removeItem(at: done)
        } else {
            try? fileManager.removeItem(at: aside)
        }
        removeIfEmpty(url(of: Self.deletingFolder))
    }

    private func removeIfEmpty(_ folder: URL) {
        let fileManager = FileManager.default
        if (try? fileManager.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
            try? fileManager.removeItem(at: folder)
        }
    }

    /// Before the saves are listed (decision 502): what a failed delete
    /// could not put back goes back where it was (unless something has
    /// taken its place), what a finished one left is removed, and the
    /// earlier versions of a row that is gone (deleted on another device)
    /// are deleted, so a row of the same name never takes them up.
    private func tidyUp() {
        let fileManager = FileManager.default
        let deleting = url(of: Self.deletingFolder)
        for aside in (try? fileManager.contentsOfDirectory(atPath: deleting.path)) ?? [] {
            let folder = deleting.appendingPathComponent(aside, isDirectory: true)
            if aside.hasPrefix(Self.donePrefix) {
                try? fileManager.removeItem(at: folder)
                continue
            }
            for index in (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let entry = folder.appendingPathComponent(index, isDirectory: true)
                var members = ((try? fileManager.contentsOfDirectory(atPath: entry.path)) ?? []).filter { $0 != Self.versionsFolder }
                let versions = entry.appendingPathComponent(Self.versionsFolder, isDirectory: true)
                members += ((try? fileManager.contentsOfDirectory(atPath: versions.path)) ?? []).map { Self.versionsFolder + "/" + $0 }
                for member in members where !fileManager.fileExists(atPath: url(of: member).path) {
                    try? fileManager.createDirectory(at: url(of: member).deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? fileManager.moveItem(at: entry.appendingPathComponent(member), to: url(of: member))
                }
                removeIfEmpty(versions)
                removeIfEmpty(entry)
            }
            removeIfEmpty(folder)
        }
        removeIfEmpty(deleting)
        let versions = url(of: Self.versionsFolder)
        for stem in (try? fileManager.contentsOfDirectory(atPath: versions.path)) ?? []
        where !fileManager.fileExists(atPath: url(of: stem + ".json").path) {
            try? fileManager.removeItem(at: versions.appendingPathComponent(stem, isDirectory: true))
        }
    }

    /// Test only: save files whose move ``delete(_:)`` fails, to show
    /// it deletes all or none.
    var failingMoves: Set<String> = []
    /// Test only: save files whose move back after a failed delete fails.
    var failingReturns: Set<String> = []

    // MARK: - Rows and their versions (decision 502)

    /// The row `name` belongs to: itself, or the row of an earlier version
    /// `Versions/<stem>/<n>.json`; `nil` for an autosave.
    static func row(of name: String) -> String? {
        if isAutosave(name) { return nil }
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 3, parts[0] == versionsFolder, versionNumber(of: String(parts[2])) != nil || parts[2] == autosaveVersionName {
            return validRow(String(parts[1]) + ".json")
        }
        return validRow(name)
    }

    /// `name` when it can name a row of the player's saves: a save in the
    /// folder itself that is no autosave; otherwise `nil`.
    static func validRow(_ name: String) -> String? {
        guard name.hasSuffix(".json"), !name.hasSuffix(newsSuffix), !name.contains("/"), !name.hasPrefix("."),
              name != ".json", !isAutosave(name) else { return nil }
        return name
    }

    /// `Versions/<stem>`, the folder of row `row`'s earlier versions.
    static func versionsPath(of row: String) -> String {
        "\(versionsFolder)/\(row.dropLast(".json".count))"
    }

    static func versionFile(_ number: Int, of row: String) -> String {
        "\(versionsPath(of: row))/\(number).json"
    }

    /// The file of a row's earlier version that is the game as last left
    /// without saving (decision 502, after the second review): one, the
    /// latest such, beside the player's own earlier saves, so going back
    /// again and again never pushes those out.
    static let autosaveVersionName = "autosave.json"

    static func autosaveVersionFile(of row: String) -> String {
        "\(versionsPath(of: row))/\(autosaveVersionName)"
    }

    private static func versionNumber(of file: String) -> Int? {
        guard file.hasSuffix(".json"), !file.hasSuffix(newsSuffix) else { return nil }
        let digits = file.dropLast(".json".count)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(digits), number > 0 else { return nil }
        return number
    }

    /// The numbers of row `row`'s earlier versions, the latest (1) first.
    private func versionNumbers(of row: String) -> [Int] {
        guard Self.validRow(row) != nil else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: url(of: Self.versionsPath(of: row)).path)) ?? []
        return files.compactMap(Self.versionNumber).sorted()
    }

    /// The files of row `row`'s earlier versions: the player's own, the
    /// latest (1) first, then the game as last left, when kept.
    private func versionFiles(of row: String) -> [String] {
        guard Self.validRow(row) != nil else { return [] }
        let numbered = versionNumbers(of: row).map { Self.versionFile($0, of: row) }
        let left = Self.autosaveVersionFile(of: row)
        return FileManager.default.fileExists(atPath: url(of: left).path) ? numbered + [left] : numbered
    }

    /// The earlier versions of `entry`'s row, the latest first (decision
    /// 502): loading one goes back to the game as it was saved then. The
    /// row itself, its newest version, is not among them.
    public func earlierVersions(of entry: Entry) -> [Entry] {
        guard entry.kind == .manual, let row = entry.row else { return [] }
        let versions = versionFiles(of: row).map { entryOfVersion($0, of: row) }
        // The game as last left goes where its time puts it.
        return versions.enumerated().sorted { a, b in
            switch (a.element.savedAt, b.element.savedAt) {
            case let (x?, y?) where x != y: x > y
            case (_?, nil): true
            case (nil, _?): false
            default: a.offset < b.offset
            }
        }.map(\.element)
    }

    private func entryOfVersion(_ name: String, of row: String) -> Entry {
        let stamp = HeaderCache.Stamp(of: url(of: name))
        guard let scannedHeader = Self.header(ofFile: url(of: name)) else {
            return Entry(id: name, kind: .manual, savedAt: nil, summary: nil, problem: .fileSystem, listedBytes: stamp?.size)
        }
        switch scannedHeader {
        case .success(let header):
            return Entry(
                id: name, kind: .manual, savedAt: header.savedAt, summary: header.summary, problem: nil,
                name: playerName(of: row), listedVersion: header.game.saveVersion, listedBytes: stamp?.size
            )
        case .failure(let problem):
            return Entry(
                id: name, kind: .manual, savedAt: nil, summary: nil, problem: problem,
                name: playerName(of: row), listedBytes: stamp?.size
            )
        }
    }

    /// Where a row's next earlier version waits (decision 502) before it
    /// takes number 1: copied there first, and moved in only once room is
    /// made, so an app stopped midway loses none. The next version kept
    /// finishes what it finds there.
    private func incoming(of row: String) -> (save: URL, news: URL) {
        let folder = url(of: Self.versionsPath(of: row))
        return (folder.appendingPathComponent("incoming.json"), folder.appendingPathComponent("incoming" + Self.newsSuffix))
    }

    /// Copies row `row`'s file, and its news log, to wait as its next
    /// earlier version; returns whether it did. Not when the newest earlier
    /// version is the same game already (a save tried again after its write
    /// failed: keeping it twice would push out a real one).
    private func stageVersion(of row: String) throws -> Bool {
        let fileManager = FileManager.default
        // One left waiting that cannot be moved in is given up rather than
        // let it stop every save of the row (the second review's 7).
        do {
            try commitVersion(of: row)
        } catch {
            unstageVersion(of: row)
        }
        let current = url(of: row)
        guard fileManager.fileExists(atPath: current.path) else {
            // A new row of a name gone before takes no versions of it.
            try? fileManager.removeItem(at: url(of: Self.versionsPath(of: row)))
            return false
        }
        let keptFile = url(of: Self.versionFile(1, of: row))
        if fileManager.fileExists(atPath: keptFile.path),
           SaveHeaderScanner.equalStreams(keptFile, current) || Self.holdSameGame(keptFile, current) { return false }
        let incoming = incoming(of: row)
        try fileManager.createDirectory(at: incoming.save.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: incoming.news)
        try? fileManager.copyItem(at: url(of: Self.newsFile(of: row)), to: incoming.news)
        let staged = incoming.save.deletingLastPathComponent().appendingPathComponent("staging.json")
        try? fileManager.removeItem(at: staged)
        try fileManager.copyItem(at: current, to: staged)
        try? fileManager.removeItem(at: incoming.save)
        try fileManager.moveItem(at: staged, to: incoming.save)
        return true
    }

    /// Throws away what waits to be row `row`'s next version: the write it
    /// was kept for failed, so the row still holds it.
    private func unstageVersion(of row: String) {
        let incoming = incoming(of: row)
        try? FileManager.default.removeItem(at: incoming.save)
        try? FileManager.default.removeItem(at: incoming.news)
    }

    /// Makes what waits row `row`'s earlier version 1: the oldest kept
    /// pushed out, then each moved one along, unless number 1 is free
    /// already (the app was stopped after making room). Nothing when
    /// nothing waits.
    private func commitVersion(of row: String) throws {
        let fileManager = FileManager.default
        let incoming = incoming(of: row)
        guard fileManager.fileExists(atPath: incoming.save.path) else { return }
        let older = Self.versionsKept - 1
        guard older > 0 else { return unstageVersion(of: row) }
        func file(_ number: Int) -> URL { url(of: Self.versionFile(number, of: row)) }
        func news(_ number: Int) -> URL { url(of: Self.newsFile(of: Self.versionFile(number, of: row))) }
        if fileManager.fileExists(atPath: file(1).path) {
            for number in versionNumbers(of: row).reversed() where number >= older {
                try fileManager.removeItem(at: file(number))
                try? fileManager.removeItem(at: news(number))
            }
            for number in versionNumbers(of: row).reversed() {
                try fileManager.moveItem(at: file(number), to: file(number + 1))
                try? fileManager.removeItem(at: news(number + 1))
                try? fileManager.moveItem(at: news(number), to: news(number + 1))
            }
        }
        try? fileManager.removeItem(at: news(1))
        if fileManager.fileExists(atPath: incoming.news.path) { try? fileManager.moveItem(at: incoming.news, to: news(1)) }
        try fileManager.moveItem(at: incoming.save, to: file(1))
    }

    /// Before another device's copy of the player's save `name` is written
    /// over this device's (decision 397), keeps this device's as the row's
    /// newest earlier version, so neither device's game is lost (decision
    /// 502). Nothing for a name that is no row.
    func keepBeforeReplacing(_ name: String) throws {
        guard let row = Self.validRow(name) else { return }
        if try stageVersion(of: row) { try commitVersion(of: row) }
    }

    /// After a conflict this device's game in row `from` was copied to row
    /// `to` (decision 502, after the second review): its earlier versions
    /// go with it, and the autosaves that named `from` name `to`, so the
    /// game is saved into its own row from now on and the other device's
    /// game, which takes `from`, is never saved over it.
    func moveRow(from: String, to: String) throws {
        guard let from = Self.validRow(from), let to = Self.validRow(to), from != to else { return }
        let fileManager = FileManager.default
        let versions = url(of: Self.versionsPath(of: from))
        if fileManager.fileExists(atPath: versions.path) {
            let moved = url(of: Self.versionsPath(of: to))
            try? fileManager.removeItem(at: moved)
            try fileManager.moveItem(at: versions, to: moved)
        }
        for name in autosaveFiles() {
            guard let data = try? Data(contentsOf: url(of: name)), let file = try? Self.decodeFile(data), file.row == from else { continue }
            let renamed = try Self.encode(file: SaveFile(
                app: file.app, savedAt: file.savedAt, summary: file.summary, game: file.game, news: file.news, company: file.company, row: to
            ))
            try renamed.write(to: url(of: name), options: .atomic)
        }
    }

    /// Keeps autosave `entry`, of the game kept in row `row`, as that
    /// row's game as last left, its news log with it (decision 502, after
    /// the independent reviews): the row's own file stays the one the
    /// player saved, so loading the row always gives what they saved, and
    /// the game as left before is written over, so the player's own
    /// earlier saves are never pushed out. Nothing when the row, or one of
    /// its versions, is that game already.
    @discardableResult
    private func keepInRow(_ entry: Entry, row: String) throws(SaveError) -> String {
        let source = url(of: entry.id)
        guard let probe = try? FileHandle(forReadingFrom: source) else {
            throw .fileSystem
        }
        try? probe.close()
        // Decision 1596 (REVIEW-L55 P3-3): the autosave's header is read
        // once, and its world decoded at most once, for the row and all
        // its versions.
        var held = HeldSave(source)
        for name in [row] + versionFiles(of: row) {
            let heldFile = url(of: name)
            guard FileManager.default.fileExists(atPath: heldFile.path) else { continue }
            var kept = HeldSave(heldFile)
            if Self.holdSameGame(&held, &kept) { return name }
        }
        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            throw .fileSystem
        }
        let name = Self.autosaveVersionFile(of: row)
        do {
            // A version names no row of its own.
            let file = try Self.decodeFile(data)
            let versionData = try Self.encode(file: SaveFile(app: file.app, savedAt: file.savedAt, summary: file.summary, game: file.game, news: nil))
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: url(of: Self.versionsPath(of: row)), withIntermediateDirectories: true)
            try versionData.write(to: url(of: name), options: .atomic)
            try? fileManager.removeItem(at: url(of: Self.newsFile(of: name)))
            try? fileManager.copyItem(at: url(of: Self.newsFile(of: entry.id)), to: url(of: Self.newsFile(of: name)))
        } catch let error as SaveError {
            throw error
        } catch {
            throw .fileSystem
        }
        return name
    }

    /// Whether save files `urlA` and `urlB` hold the same world
    /// (``holdSameGame(_:_:)``).
    private static func holdSameGame(_ urlA: URL, _ urlB: URL) -> Bool {
        var first = HeldSave(urlA), second = HeldSave(urlB)
        return holdSameGame(&first, &second)
    }

    /// Whether saves `first` and `second` hold the same world.
    ///
    /// Decision 1456: compares streaming headers and (when summaries match)
    /// raw `"world"` byte ranges in O(1) memory before ever loading or
    /// decoding either full world. Decision 1596 (REVIEW-L55 P2-5): equal
    /// world bytes under headers that read are the same game, with no
    /// decoding at all; otherwise each world is decoded in turn into a
    /// digest of its canonical encoding (``WorldDigest``) and let go
    /// before the other is read, so two whole worlds are never held at
    /// once.
    static func holdSameGame(_ first: inout HeldSave, _ second: inout HeldSave) -> Bool {
        guard let scanA = first.scan, let scanB = second.scan,
              let headerA = first.header, let headerB = second.header,
              headerA.summary == headerB.summary else { return false }
        if headerA.game.saveVersion == headerB.game.saveVersion,
           headerA.game.saveVersion >= 1,
           let rangeA = scanA.worldByteRange,
           let rangeB = scanB.worldByteRange,
           SaveHeaderScanner.equalStreams(first.url, range: rangeA, second.url, range: rangeB) {
            return true
        }
        guard let one = first.worldDigest() else { return false }
        guard let other = second.worldDigest() else { return false }
        return one == other
    }

    /// Decision 1596 (REVIEW-L55 P2-5, P3-3): a save file compared with
    /// others by ``holdSameGame(_:_:)``: its header scanned once, when it
    /// is made, and its world, when a comparison needs it, decoded once
    /// into a ``WorldDigest`` and let go.
    struct HeldSave {
        let url: URL
        fileprivate let scan: SaveHeaderScanner.ScanResult?
        fileprivate let header: Header?
        private var digest: WorldDigest?
        private var digestRead = false
        /// How many times its world was decoded: at most once.
        private(set) var decodes = 0

        init(_ url: URL) {
            self.url = url
            let scan = try? SaveHeaderScanner.scan(url: url, includeAutosaveMap: false)
            self.scan = scan
            if let scan, case .success(let header) = SaveLibrary.header(ofScan: scan) {
                self.header = header
            } else {
                self.header = nil
            }
        }

        /// Its world's digest, `nil` when the world does not decode.
        mutating func worldDigest() -> WorldDigest? {
            if !digestRead {
                digestRead = true
                decodes += 1
                digest = SaveLibrary.worldDigest(ofFile: url)
            }
            return digest
        }
    }

    /// Decision 1596: a world as compared without keeping it: the length
    /// and hash of its save (``SavedGame``) encoded with sorted keys, which
    /// two equal worlds encode alike whatever version or key order their
    /// files were written in. Only compared within one run of the app.
    struct WorldDigest: Equatable {
        let length: Int
        let hash: Int
    }

    private static func worldDigest(ofFile url: URL) -> WorldDigest? {
        #if canImport(ObjectiveC)
        return autoreleasepool { decodeWorldFromFile(url).flatMap(digest(of:)) }
        #else
        return decodeWorldFromFile(url).flatMap(digest(of:))
        #endif
    }

    static func digest(of world: GameWorld) -> WorldDigest? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(SavedGame(world: world)) else { return nil }
        var hasher = Hasher()
        data.withUnsafeBytes { hasher.combine(bytes: $0) }
        return WorldDigest(length: data.count, hash: hasher.finalize())
    }

    private static func decodeWorldFromFile(_ url: URL) -> GameWorld? {
        #if canImport(ObjectiveC)
        return autoreleasepool {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decode(data)
        }
        #else
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(data)
        #endif
    }

    /// `world` saved at `date` as a file to share, named after the app and
    /// the date, in the temporary folder (the reference's "导出本地存档").
    /// Decision 175, later: the file carries the game's news log `news`,
    /// which an import reads back and a build before it skips.
    ///
    /// Decision 409: the file is the game's own type,
    /// ``SharedNetwork/fileExtension``, so a friend who gets it taps it
    /// open in the game; it is JSON as before. It carries `company`, the
    /// postcard's company name, when given.
    public static func exportFile(for world: GameWorld, news: NewsLog? = nil, company: String? = nil, at date: Date) throws(SaveError) -> URL {
        let data = try encode(world, news: news, company: company, at: date)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        let url = folder.appendingPathComponent("\(GameBrand.current.english) \(stamp(date)).\(SharedNetwork.fileExtension)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            throw .fileSystem
        }
        return url
    }

    /// `entry` as a file to share (decision 381: the saves list's row
    /// menu), the same as the game menu's Export Save writes: its world
    /// and its news log, named by when it was saved.
    public func exportFile(of entry: Entry) throws(SaveError) -> URL {
        try Self.exportFile(for: load(entry), news: news(for: entry), at: entry.savedAt ?? Date())
    }

    // MARK: - The file

    /// The file for `world` saved at `date`, with the news log `news` when
    /// given (an exported file; a save in the folder keeps its news log
    /// beside it).
    public static func encode(_ world: GameWorld, news: NewsLog? = nil, company: String? = nil, at date: Date) throws(SaveError) -> Data {
        try encode(world, news: news, company: company, row: nil, at: date)
    }

    /// The file, with an autosave's `row` (decision 502) when given.
    static func encode(_ world: GameWorld, news: NewsLog? = nil, company: String? = nil, row: String?, at date: Date) throws(SaveError) -> Data {
        try encode(file: SaveFile(
            app: appName, savedAt: date, summary: SaveSummary(world: world), game: SavedGame(world: world), news: news, company: company, row: row
        ))
    }

    private static func encode(file: SaveFile) throws(SaveError) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            return try encoder.encode(file)
        } catch {
            throw .damaged
        }
    }

    /// The world in a save file: one this app wrote, of a version this
    /// build reads, that GameCore accepts.
    public static func decode(_ data: Data) throws(SaveError) -> GameWorld {
        try decodeWithNews(data).world
    }

    /// The world in a save file, as ``decode(_:)`` reads it, and the news
    /// log an exported file carries (decision 175, later), or `nil`: none,
    /// or one that cannot be read, which never stops the game loading.
    public static func decodeWithNews(_ data: Data) throws(SaveError) -> (world: GameWorld, news: NewsLog?) {
        let file = try decodeFile(data)
        return (file.game.world, file.news)
    }

    /// The whole file `data`, as ``decodeWithNews(_:)`` reads it.
    static func decodeFile(_ data: Data) throws(SaveError) -> SaveFile {
        _ = try header(of: data).get()
        do {
            return try decoder.decode(SaveFile.self, from: data)
        } catch {
            throw .damaged
        }
    }

    /// When a save was written, by the device's clock: "14:20" (decision
    /// 192, later: the autosave Continue fell back to).
    public static func clockText(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// The file's header, after checking it is this app's and of a version
    /// this build reads.
    ///
    /// Decision 1456: uses ``SaveHeaderScanner`` so reading a header never
    /// builds a full-file `JSONDecoder` parse tree.
    private static func header(of data: Data) -> Result<Header, SaveError> {
        guard let scan = SaveHeaderScanner.scan(data: data, includeAutosaveMap: false) else { return .failure(.notASave) }
        return header(ofScan: scan)
    }

    private static func header(ofFile url: URL) -> Result<Header, SaveError>? {
        do {
            let scan = try SaveHeaderScanner.scan(url: url, includeAutosaveMap: false)
            return header(ofScan: scan)
        } catch SaveHeaderScanner.ScanError.ioError {
            return nil
        } catch {
            return .failure(.notASave)
        }
    }

    private static func header(ofScan scan: SaveHeaderScanner.ScanResult) -> Result<Header, SaveError> {
        guard let header = try? decoder.decode(Header.self, from: scan.headerJSON) else { return .failure(.notASave) }
        if let problem = header.problem { return .failure(problem) }
        return .success(header)
    }

    private static func autosaveMap(ofFile url: URL) -> Result<SavedMap, SaveError> {
        let scan: SaveHeaderScanner.ScanResult
        do {
            scan = try SaveHeaderScanner.scan(url: url, includeAutosaveMap: true)
        } catch SaveHeaderScanner.ScanError.ioError {
            return .failure(.fileSystem)
        } catch {
            return .failure(.notASave)
        }
        guard let header = try? decoder.decode(Header.self, from: scan.headerJSON) else {
            return .failure(.notASave)
        }
        if let problem = header.problem { return .failure(problem) }
        guard header.game.saveVersion >= 1,
              !scan.duplicateBoundsAndMap,
              !scan.legacyMapFailure,
              let mapJSON = scan.autosaveMapJSON,
              let world = try? decoder.decode(SavedMap.self, from: mapJSON),
              header.summary.realWorld != true || world.geoAnchor != nil else {
            return .failure(.damaged)
        }
        return .success(world)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func url(of name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    // MARK: - Autosaves in turn (decision 192)

    /// Whether save file `name` is an autosave: the latest, or one taken in
    /// turn.
    static func isAutosave(_ name: String) -> Bool {
        name == autosaveFile || slotNumber(of: name) != nil
    }

    /// `n` of `autosave-<n>.json`, or `nil` for any other name.
    static func slotNumber(of name: String) -> Int? {
        guard name.hasPrefix(slotPrefix), name.hasSuffix(".json") else { return nil }
        let digits = name.dropFirst(slotPrefix.count).dropLast(".json".count)
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber), let number = Int(digits) else { return nil }
        return number
    }

    static func slotFile(_ number: Int) -> String {
        "\(slotPrefix)\(number).json"
    }

    /// The autosaves' file names.
    private func autosaveFiles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter(Self.isAutosave)
    }

    /// The numbers of the autosaves taken in turn, the lowest first.
    private func slotNumbers() -> [Int] {
        autosaveFiles().compactMap(Self.slotNumber).sorted()
    }

    /// The number after the highest taken.
    private func nextSlot() -> Int {
        (slotNumbers().last ?? 0) + 1
    }

    /// Deletes the autosaves taken in turn beyond ``autosaveSlots``, the
    /// lowest numbers (the oldest taken) first, with their news logs, but
    /// for slot `spared`. Returns their file names.
    @discardableResult
    private func pruneSlots(sparing spared: Int? = nil) -> [String] {
        let numbers = slotNumbers()
        var kept = Array(numbers.suffix(Self.autosaveSlots))
        if let spared, numbers.contains(spared), !kept.contains(spared), !kept.isEmpty {
            kept.removeFirst()
            kept.append(spared)
        }
        let removed = numbers.filter { !kept.contains($0) }.map(Self.slotFile)
        for name in removed {
            try? FileManager.default.removeItem(at: url(of: name))
            try? FileManager.default.removeItem(at: url(of: Self.newsFile(of: name)))
            try? FileManager.default.removeItem(at: url(of: Self.nameFile(of: name)))
        }
        return removed
    }

    /// How long ago `date` was at `now` (decision 192), after the
    /// reference's relative time (`Railway/city_world_reference`'s
    /// `dom-*.js`, `p(e, t)`): under 45 seconds "just now", then minutes
    /// under an hour, hours under a day, then days, each rounded to the
    /// nearest. A date after `now` is "just now".
    public static func agoText(from date: Date, to now: Date, in language: DisplayLanguage) -> String {
        let elapsed = max(0, now.timeIntervalSince(date))
        let seconds = Int((elapsed).rounded(.toNearestOrAwayFromZero))
        if seconds < 45 { return language.text("just now", "剛剛") }
        let minutes = (seconds + 30) / 60
        if minutes < 60 { return language.text("\(minutes) min ago", "\(minutes) 分鐘前") }
        let hours = (minutes + 30) / 60
        if hours < 24 { return language.text("\(hours) h ago", "\(hours) 小時前") }
        let days = (hours + 12) / 24
        return language.text("\(days) d ago", "\(days) 天前")
    }

    /// The name of a new row of the player's saves saved at `date`
    /// (decision 502), none of `taken` nor of a save there now: a game
    /// takes it when first saved, before the save is written.
    public func newRow(at date: Date, besides taken: [String] = []) -> String {
        freeName(for: date, besides: taken)
    }

    /// `save-<stamp>.json`, or with `-2`, `-3`… when that is taken.
    private func freeName(for date: Date, besides taken: [String] = []) -> String {
        let stem = "save-\(Self.stamp(date))"
        var name = "\(stem).json"
        var number = 2
        while FileManager.default.fileExists(atPath: url(of: name).path) || taken.contains(name) {
            name = "\(stem)-\(number).json"
            number += 1
        }
        return name
    }

    /// The date as `yyyy-MM-dd HHmmss` in UTC, so names sort by date and
    /// never depend on the device's settings.
    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        return formatter.string(from: date)
    }
}

/// What a list of saves shows of one without loading it: game time, cash
/// and how much has been built.
public struct SaveSummary: Codable, Hashable, Sendable {
    /// Game time, in seconds since the start.
    public let seconds: Int64
    /// The balance, in cents.
    public let balance: Int64
    public let stations: Int
    public let lines: Int
    public let trains: Int
    /// `true` for a real-world map (Stage E2); absent for a blank one, and
    /// in every summary written before E2.
    public let realWorld: Bool?
    /// `true` for a game with unlimited funds (decision 200), whose funds
    /// read "∞"; absent otherwise, and in every summary written before it.
    public let unlimitedFunds: Bool?

    public init(world: GameWorld) {
        seconds = world.clock.now.seconds
        balance = world.economy.balance.amount
        stations = world.stations.count
        lines = world.lines.count
        trains = world.trains.count
        realWorld = world.geoAnchor == nil ? nil : true
        unlimitedFunds = world.economy.unlimitedFunds ? true : nil
    }

    private enum CodingKeys: String, CodingKey {
        case seconds, balance, stations, lines, trains, realWorld, unlimitedFunds, newTaiwanDollars
    }

    /// A summary without `"newTaiwanDollars"` was written before decision
    /// 499 and counts dollars: its balance reads times 3, as its game's does.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seconds = try container.decode(Int64.self, forKey: .seconds)
        let balance = try container.decode(Int64.self, forKey: .balance)
        if try container.decodeIfPresent(Bool.self, forKey: .newTaiwanDollars) == true {
            self.balance = balance
        } else {
            let (scaled, overflow) = balance.multipliedReportingOverflow(by: 3)
            guard !overflow else {
                throw DecodingError.dataCorruptedError(forKey: .balance, in: container, debugDescription: "The balance is too large to convert.")
            }
            self.balance = scaled
        }
        stations = try container.decode(Int.self, forKey: .stations)
        lines = try container.decode(Int.self, forKey: .lines)
        trains = try container.decode(Int.self, forKey: .trains)
        realWorld = try container.decodeIfPresent(Bool.self, forKey: .realWorld)
        unlimitedFunds = try container.decodeIfPresent(Bool.self, forKey: .unlimitedFunds)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(seconds, forKey: .seconds)
        try container.encode(balance, forKey: .balance)
        try container.encode(stations, forKey: .stations)
        try container.encode(lines, forKey: .lines)
        try container.encode(trains, forKey: .trains)
        try container.encodeIfPresent(realWorld, forKey: .realWorld)
        try container.encodeIfPresent(unlimitedFunds, forKey: .unlimitedFunds)
        try container.encode(true, forKey: .newTaiwanDollars)
    }

    /// The funds: the balance, or "∞" with unlimited funds.
    private var fundsText: String {
        unlimitedFunds == true ? "∞" : Money(balance).moneyText
    }

    /// The game date and the funds, as a save's list shows them first
    /// (decision 184): "Year 1 · Jan 3 (Wed) 14:20 · Funds $ 12,345",
    /// "第 1 年 1 月 3 日（三）14:20 · 資金 $ 12,345".
    public func dateAndFundsText(in language: DisplayLanguage) -> String {
        let date = GameTime(seconds: seconds).calendarText(in: language)
        let money = fundsText
        return language.text("\(date) · Funds \(money)", "\(date) · 資金 \(money)")
    }

    /// What has been built: "Real-world map · 5 stations · 2 lines · 2
    /// trains", or "實景地圖 · 5 座車站 · 2 條路線 · 2 列列車".
    public func networkText(in language: DisplayLanguage) -> String {
        let map = realWorld == true ? [language.text("Real-world map", "實景地圖")] : []
        switch language {
        case .english, .japanese:
            func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }
            return (map + [count(stations, "station", "stations"), count(lines, "line", "lines"), count(trains, "train", "trains")])
                .joined(separator: " · ")
        case .traditionalChinese:
            return (map + ["\(stations) 座車站", "\(lines) 條路線", "\(trains) 列列車"]).joined(separator: " · ")
        }
    }

    /// "Day 3 · 14:20 · $ 12,345 · 5 stations · 2 lines · 2 trains", after
    /// "Real-world map · " on one.
    public func text(in language: DisplayLanguage) -> String {
        let time = GameTime(seconds: seconds).displayText(in: language)
        let money = fundsText
        let map = realWorld == true ? [language.text("Real-world map", "實景地圖")] : []
        switch language {
        case .english, .japanese:
            func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(many)" }
            return (map + [time, money, count(stations, "station", "stations"), count(lines, "line", "lines"), count(trains, "train", "trains")])
                .joined(separator: " · ")
        case .traditionalChinese:
            return (map + [time, money, "\(stations) 座車站", "\(lines) 條路線", "\(trains) 列列車"]).joined(separator: " · ")
        }
    }
}

/// Why a save cannot be loaded or written.
public enum SaveError: Error, Hashable, Sendable {
    /// The file is not a save of this app (not JSON, or another app's).
    case notASave
    /// A later build wrote it, in a version this one does not read.
    case newerVersion(Int)
    /// It is this app's, but its game cannot be read: damaged, or broken
    /// in a way GameCore refuses.
    case damaged
    /// The file could not be read, written, moved or deleted.
    case fileSystem
    /// Decision 409: a file someone sent is larger than any save
    /// (``SharedNetwork/maximumBytes``), so it is not read.
    case tooLarge

    public func playerMessage(in language: DisplayLanguage) -> String {
        switch self {
        case .notASave:
            language.text("That file is not a save of \(GameBrand.current.english).", "這個檔案不是《\(GameBrand.current.chinese)》的存檔。")
        case .newerVersion:
            language.text(
                "That save comes from a newer version of the game. Update the app to load it.",
                "這個存檔來自較新版本的遊戲，請更新 App 後再讀取。"
            )
        case .damaged:
            language.text("That save is damaged and cannot be loaded.", "這個存檔已損壞，無法讀取。")
        case .fileSystem:
            language.text("The save could not be read or written. Try again.", "無法讀寫存檔，請再試一次。")
        case .tooLarge:
            language.text("That file is too large to be a save of \(GameBrand.current.english).", "這個檔案太大，不是《\(GameBrand.current.chinese)》的存檔。")
        }
    }
}

/// The whole file.
///
/// Decision 175, later: `news`, the news log, only in an exported file, an
/// optional key a build before it skips (`JSONDecoder` ignores keys a type
/// does not name), so the save version stays.
///
/// Decision 409: `company`, the company name on the postcard of a network
/// shared with a friend, the same way: optional, only in an exported file.
///
/// Decision 502: `row`, in an autosave only, the row of the player's saves
/// its game is kept in, the same way: optional, so the save version stays,
/// and in the file, so it goes where the autosave goes (iCloud, decision
/// 397).
struct SaveFile: Codable {
    let app: String
    let savedAt: Date
    let summary: SaveSummary
    let game: SavedGame
    let news: NewsLog?
    let company: String?
    let row: String?

    init(app: String, savedAt: Date, summary: SaveSummary, game: SavedGame, news: NewsLog?, company: String? = nil, row: String? = nil) {
        self.app = app
        self.savedAt = savedAt
        self.summary = summary
        self.game = game
        self.news = news
        self.company = company
        self.row = row
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        app = try container.decode(String.self, forKey: .app)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        summary = try container.decode(SaveSummary.self, forKey: .summary)
        game = try container.decode(SavedGame.self, forKey: .game)
        // The news log is a convenience: one that cannot be read is left out,
        // one damaged in part is read as far as it can be (decision 1856).
        news = (try? container.decodeIfPresent(NewsLog.Recovered.self, forKey: .news))?.log
        // So is the company name; ``SharedNetwork`` cleans and cuts it.
        company = try? container.decodeIfPresent(String.self, forKey: .company)
        // So is the row (decision 502): without it the game gets a new one.
        row = try? container.decodeIfPresent(String.self, forKey: .row)
    }
}

/// Only what a list needs and what decides whether the game loads.
private struct Header: Codable {
    struct Game: Codable {
        let saveVersion: Int
    }

    let app: String
    let savedAt: Date
    let summary: SaveSummary
    let game: Game
    let row: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        app = try container.decode(String.self, forKey: .app)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        summary = try container.decode(SaveSummary.self, forKey: .summary)
        game = try container.decode(Game.self, forKey: .game)
        row = try? container.decodeIfPresent(String.self, forKey: .row)
    }

    init(app: String, savedAt: Date, summary: SaveSummary, game: Game, row: String?) {
        self.app = app
        self.savedAt = savedAt
        self.summary = summary
        self.game = game
        self.row = row
    }

    private enum CodingKeys: String, CodingKey {
        case app, savedAt, summary, game, row
    }
}

extension Header {
    var problem: SaveError? {
        guard app == SaveLibrary.appName else { return .notASave }
        guard game.saveVersion <= SavedGame.currentVersion else { return .newerVersion(game.saveVersion) }
        return nil
    }

    init(app: String, savedAt: Date, summary: SaveSummary, saveVersion: Int, row: String? = nil) {
        self.init(app: app, savedAt: savedAt, summary: summary, game: Game(saveVersion: saveVersion), row: row)
    }

    /// This header as reading it from a file gives it (the time to the
    /// second, as the file keeps it), or `nil`.
    var asRead: Header? {
        try? HeaderCache.decoder.decode(Header.self, from: HeaderCache.encoder.encode(self))
    }
}

/// The fields that identify a map, including a map that has grown.
public struct SavedMap: Decodable, Equatable, Sendable {
    public let bounds: WorldBounds
    public let geoAnchor: GeoAnchor?
    public let geoAnchorBounds: WorldBounds?

    init(_ world: GameWorld) {
        bounds = world.bounds
        geoAnchor = world.geoAnchor
        geoAnchorBounds = world.geoAnchorBounds
    }

    private enum Keys: String, CodingKey {
        case bounds, map, geoAnchor, geoAnchorBounds, stations, trains, clock, economy, nextStationID, nextTrainID
    }

    public init(from decoder: any Decoder) throws {
        let world = try decoder.container(keyedBy: Keys.self)
        // GameWorld requires these even on a blank map. Check the arrays'
        // shape without constructing stations, trains or the rail network.
        _ = try world.nestedUnkeyedContainer(forKey: .stations)
        _ = try world.nestedUnkeyedContainer(forKey: .trains)
        _ = try world.decode(GameClock.self, forKey: .clock)
        _ = try world.decode(GameEconomy.self, forKey: .economy)
        guard try world.decode(Int.self, forKey: .nextStationID) > 0,
              try world.decode(Int.self, forKey: .nextTrainID) > 0,
              world.contains(.bounds) != world.contains(.map) else { throw SaveError.damaged }
        if world.contains(.bounds) {
            bounds = try world.decode(WorldBounds.self, forKey: .bounds)
        } else {
            // Before version 6 the dimensions were in tiles (LegacyGrid).
            enum Grid: String, CodingKey { case width, height, tiles, occupied }
            let grid = try world.nestedContainer(keyedBy: Grid.self, forKey: .map)
            let width = try grid.decode(Int.self, forKey: .width)
            let height = try grid.decode(Int.self, forKey: .height)
            guard (1...1024).contains(width), (1...1024).contains(height),
                  grid.contains(.tiles) != grid.contains(.occupied) else { throw SaveError.damaged }
            let full = grid.contains(.tiles)
            let entries = try grid.nestedUnkeyedContainer(forKey: full ? .tiles : .occupied)
            guard entries.count == (full ? width * height : 0) else { throw SaveError.damaged }
            bounds = try WorldBounds(width: Int64(width) * 1024, height: Int64(height) * 1024)
        }
        geoAnchor = world.contains(.geoAnchor) ? try world.decode(GeoAnchor.self, forKey: .geoAnchor) : nil
        geoAnchorBounds = try world.decodeIfPresent(WorldBounds.self, forKey: .geoAnchorBounds)
        if let part = geoAnchorBounds {
            guard geoAnchor != nil, part != bounds, part.width <= bounds.width, part.height <= bounds.height else { throw SaveError.damaged }
        }
    }
}

/// The headers of the saves already read (decision 497, P2-2, the owner's
/// 97.1 report: the start screen came later the more saves there were, as
/// listing them read every file whole). A save is read again only when it
/// is not the file last read: its size, modification time or file number
/// changed. Kept in memory for the library and its copies, and, for the
/// next launch, in a small file a save in the app's caches (rebuilt when
/// the system clears them, or when one is out of date or of another
/// format), outside the saves' folder, so nothing that reads or syncs the
/// saves sees it. The save itself and its format are not touched. A file
/// that cannot be read is not kept, so it is tried again.
private final class HeaderCache: @unchecked Sendable {
    /// Raised when ``Header`` gains a field, so the files kept before are
    /// read again (2: the row, decision 502).
    static let format = 2

    /// What tells one file from another under the same name.
    struct Stamp: Codable, Equatable {
        let size: Int
        let modified: Double
        let file: Int

        init?(of url: URL) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attributes[.size] as? NSNumber)?.intValue,
                  let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate,
                  let file = (attributes[.systemFileNumber] as? NSNumber)?.intValue else { return nil }
            self.size = size
            self.modified = modified
            self.file = file
        }
    }

    private struct Kept: Codable {
        let format: Int
        let stamp: Stamp
        let header: Header
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private let directory: URL?
    private let lock = NSLock()
    private var known: [String: (stamp: Stamp, header: Result<Header, SaveError>)] = [:]
    private var read = 0

    init(directory: URL?) {
        self.directory = directory
    }

    var reads: Int { lock.withLock { read } }

    /// The header of save file `name` when it is still the file `stamp`
    /// tells, or `nil`.
    func header(of name: String, stamped stamp: Stamp) -> Result<Header, SaveError>? {
        if let header = lock.withLock({ known[name].flatMap { $0.stamp == stamp ? $0.header : nil } }) {
            return header
        }
        guard let directory, let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
              let kept = try? Self.decoder.decode(Kept.self, from: data),
              kept.format == Self.format, kept.stamp == stamp,
              // L2-4: a header a newer build kept is read from the file
              // again, which marks it newer than this build reads.
              kept.header.game.saveVersion <= SavedGame.currentVersion else { return nil }
        lock.withLock { known[name] = (stamp, .success(kept.header)) }
        return .success(kept.header)
    }

    /// Keeps `header` for save file `name`, the file `stamp` tells
    /// (nothing when there is none); `read` when the file was read whole.
    func keep(_ header: Result<Header, SaveError>, of name: String, stamped stamp: Stamp?, read: Bool) {
        lock.withLock {
            if read { self.read += 1 }
            if let stamp { known[name] = (stamp, header) } else { known[name] = nil }
        }
        guard let directory else { return }
        let file = directory.appendingPathComponent(name)
        guard let stamp, case .success(let header) = header,
              let data = try? Self.encoder.encode(Kept(format: Self.format, stamp: stamp, header: header)) else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Forgets the saves in the folder that are not `names`.
    func forget(allBut names: Set<String>) {
        lock.withLock { known = known.filter { $0.key.contains("/") || names.contains($0.key) } }
        guard let directory else { return }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasSuffix(".json") && !names.contains(file) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }
}
