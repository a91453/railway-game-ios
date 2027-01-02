import Foundation

// Decision 776: a city's map pack downloaded apart from the app (Apple-hosted
// Background Assets, decision 697's plan). The app hands each downloaded
// pack's folder to ``MapPackDownloads/use(_:root:)``; the game then reads the
// city from ``MapPack/current(_:)``, which is the downloaded pack when one is
// whole and fits, and the bundled one otherwise. A download is read only when
// its `pack.json` is the app's own copy of it, so an old download never
// stands in for the data the app was made for.
//
// Decision 858: the app people install carries each city's `pack.json` and
// none of its files, so a city is there only once downloaded. Until its
// download answers, the real-world data waits a little
// (``MapPackDownloads/waitForAnswers(_:timeout:)``); a pack that comes later
// is read in then (``GameLauncher/reloadRealWorldData(reading:)``). When the
// download on the device is not the one the app lists and the listed one
// does not come, the one on the device is read rather than none
// (``MapPackStatus/earlier``).
//
// Decision 1118: a large map (Japan's, ``OverseasMap/downloadsOnDemand``)
// does not come with the app's installation: it is downloaded when the
// player first asks for it (``MapPackDownloads/ask(_:)``: its flights open,
// its row in the map picker is tapped, a save on it is opened, or the
// settings' button). Until then its download stands as
// ``MapPackStatus/notAsked``, and the real-world data does not wait for it
// (``MapPackDownloads/noteAbsent(_:)``).

/// Decision 1229 (JAPAN-PACK-SPLIT Phase 2): an optional prefecture or region
/// part of a multi-part map pack (such as `fukuoka-saga` of Japan's map) that
/// downloads, updates, and can be removed independently of the base pack.
public struct MapPackPart: Hashable, Sendable {
    public let city: OverseasMap
    /// Its folder beside the city's (`fukuoka-saga`, matching ``OverseasMap/partFolders``).
    public let folder: String

    public init(city: OverseasMap, folder: String) {
        self.city = city
        self.folder = folder
    }

    /// Its asset pack ID on App Store Connect (`mappack-<folder>`).
    public var assetPackID: String {
        "mappack-\(folder)"
    }
}

/// The map packs downloaded apart from the app, shared by the task that
/// downloads them and the loaders that read them.
public enum MapPackDownloads {
    private final class Store: @unchecked Sendable {
        let lock = NSCondition()
        var packs: [OverseasMap: MapPack] = [:]
        var statuses: [OverseasMap: MapPackStatus] = [:]
        var clues: [OverseasMap: String] = [:]
        var ways: [OverseasMap: String] = [:]
        var absent: Set<OverseasMap> = []
        var percents: [OverseasMap: Int] = [:]
        var updateStillEarlier: Set<OverseasMap> = []
        // Decision 1288: those waiting for their turn to be asked of the system.
        var queued: Set<OverseasMap> = []
        var partQueued: Set<MapPackPart> = []
        var asker: (@Sendable (OverseasMap) -> Void)?
        // Decision 1229: per-part state for multi-part maps (Japan's prefectures).
        var partStatuses: [MapPackPart: MapPackStatus] = [:]
        var partClues: [MapPackPart: String] = [:]
        var partWays: [MapPackPart: String] = [:]
        var partPercents: [MapPackPart: Int] = [:]
        var partUpdateStillEarlier: Set<MapPackPart> = []
        var partFiles: [MapPackPart: [String: URL]] = [:]
        var partAsker: (@Sendable (MapPackPart) -> Void)?
        // Decision 1331: those the player removed and that did not all go.
        var removalFailed: Set<OverseasMap> = []
        var partRemovalFailed: Set<MapPackPart> = []
        // Decision 1413: the files found damaged, by pack folder
        // (`fukuoka`, `fukuoka-saga`), for a clean retry.
        var damaged: [String: [URL]] = [:]
        var changes = 0
        var changesRead = 0
        // Decision 1831: ``changes`` of each city's own pack (its parts'
        // with it), moved together with it by ``countChange(of:)``.
        var cityChanges: [OverseasMap: Int] = [:]
        // Decision 1451: the `pack.json` of each city's pack as taken, so a
        // pack taken again unchanged does not move ``changes``.
        var takenManifests: [OverseasMap: Data] = [:]
        // Decision 1812: structured refusal metadata (F1/F2), retry-fuse &
        // daily copy-budget banners (F1/F2/F4), and in-session update/redownload
        // refresh markers (H1-H5 gentle Settings hint).
        var refusalObservations: [OverseasMap: MapPackRefusalObservation] = [:]
        var partRefusalObservations: [MapPackPart: MapPackRefusalObservation] = [:]
        var refreshedCities: Set<OverseasMap> = []
        var refreshedParts: Set<MapPackPart> = []
        var fuseBlockedCities: Set<OverseasMap> = []
        var fuseBlockedParts: Set<MapPackPart> = []
        var copyBudgetExceededCities: Set<OverseasMap> = []
        var copyBudgetExceededParts: Set<MapPackPart> = []
        // Decision 2266: those the retry fuse has wait until tomorrow.
        var retryLimitReachedCities: Set<OverseasMap> = []
        var retryLimitReachedParts: Set<MapPackPart> = []

        /// Decision 1831: counts a change of `city`'s pack, in ``changes``
        /// and in the city's own count; called with `lock` held.
        func countChange(of city: OverseasMap) {
            changes += 1
            cityChanges[city, default: 0] += 1
        }
    }

    private static let store = Store()

    /// Why a downloaded folder was not taken.
    public enum Refusal: Error, Equatable, Sendable {
        /// Its `pack.json` is missing or out of shape.
        case noManifest
        /// Its `pack.json` is of another city.
        case otherCity(String)
        /// A file its `pack.json` lists is missing or not of the listed size.
        case incomplete(String)
        /// The download's `pack.json` is not the app's own copy of it.
        case differsFromBundled
        /// Decision 1413: a file its `pack.json` lists is there at the
        /// listed size but is not whole or not of its kind (cut short and
        /// padded, zeroed, overwritten): ``MapPackFileCheck``.
        case damaged(String)
    }

    /// Takes the pack downloaded to `root` for `city` when it is whole and
    /// fits (see ``check(_:root:bundled:)``), and says why not otherwise.
    /// A pack taken is read by ``MapPack/current(_:)`` from then on.
    @discardableResult
    public static func use(_ city: OverseasMap, root: URL) -> Refusal? {
        use(city, root: root, bundled: MapPack.bundled(city))
    }

    /// ``use(_:root:)`` against the bundled pack at `bundled` (`nil` for an
    /// app that carries none of the city).
    @discardableResult
    public static func use(_ city: OverseasMap, root: URL, bundled: MapPack?) -> Refusal? {
        use(city, locators: [{ MapPack.place(of: $0, root: root) }], bundled: bundled)
    }

    /// Decision 819: where a downloaded pack's file may lie, by its name in
    /// `pack.json` (`nil` when this way of looking finds no place for it).
    public typealias Locator = (String) -> URL?

    /// Takes the pack downloaded for `city` whose files lie where
    /// `locators` say: each file (`pack.json` first) is the first place
    /// they give, in order, that holds it at the listed size. Says why not
    /// otherwise, and keeps a ``clue(_:)`` of what was seen.
    @discardableResult
    public static func use(_ city: OverseasMap, locators: [Locator], bundled: MapPack?) -> Refusal? {
        use(city, locators: locators, expected: bundled.flatMap { try? $0.file("pack", "json") })
    }

    /// ``use(_:locators:bundled:)`` against `expected`, the app's own copy
    /// of the city's `pack.json` (decision 858: the app carries it without
    /// the pack's files), which the download's must be byte for byte;
    /// `nil` takes any whole pack of the city.
    ///
    /// Decision 1229: for multi-part maps, only base files (without `/`) are
    /// required for city readiness; non-removed part folders are verified
    /// independently and omitted cleanly when absent or incomplete.
    @discardableResult
    public static func use(_ city: OverseasMap, locators: [Locator], expected: Data?, removedParts: Set<String> = []) -> Refusal? {
        let found = inspect(city, locators: locators, expected: expected, removedParts: removedParts)
        // Decision 1413: the parts verified before, checked again outside
        // the lock (their contents are read) before they stay active.
        let earlierParts: [MapPackPart: [String: URL]] = {
            store.lock.lock()
            defer { store.lock.unlock() }
            return store.partFiles.filter { $0.key.city == city }
        }()
        var stillSound: Set<MapPackPart> = []
        if case let .success(inspected) = found, inspected.pack.activeParts != nil {
            for (part, storedURLs) in earlierParts where !removedParts.contains(part.folder) {
                let listed = inspected.manifest.files.filter { $0.key.hasPrefix("\(part.folder)/") }
                let sound = !listed.isEmpty && listed.allSatisfy { name, entry in
                    guard let url = storedURLs[name],
                          let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
                    else { return false }
                    return bytes == entry.bytes && MapPackFileCheck.problem(name: name, at: url) == nil
                }
                if sound { stillSound.insert(part) }
            }
        }
        // Decision 1451: the taken pack's `pack.json`, read outside the lock.
        let takenManifest: Data? = if case let .success(inspected) = found { try? inspected.pack.file("pack", "json") } else { nil }
        store.lock.lock()
        defer { store.lock.unlock() }
        switch found {
        case let .success(inspected):
            store.damaged[city.packFolder] = inspected.damaged[city.packFolder]
            for folder in city.partFolders where !removedParts.contains(folder) {
                store.damaged[folder] = inspected.damaged[folder]
            }
            var pack = inspected.pack
            if var active = pack.activeParts {
                var mergedFiles = pack.locatedFiles
                for (folder, partURLs) in inspected.verifiedParts {
                    store.partFiles[MapPackPart(city: city, folder: folder)] = partURLs
                }
                for folder in removedParts {
                    store.partFiles.removeValue(forKey: MapPackPart(city: city, folder: folder))
                }
                let manifestFiles = inspected.manifest.files
                for (part, storedURLs) in store.partFiles where part.city == city && !removedParts.contains(part.folder) && !active.contains(part.folder) {
                    let prefix = "\(part.folder)/"
                    let listed = manifestFiles.filter { $0.key.hasPrefix(prefix) }
                    guard !listed.isEmpty else { continue }
                    // Decision 1413: whole at its size and of its kind, as
                    // checked above (a file damaged since is not kept).
                    let stillValid = stillSound.contains(part) && earlierParts[part] == storedURLs
                    if stillValid {
                        active.insert(part.folder)
                        for (name, url) in storedURLs {
                            mergedFiles[name] = url
                        }
                    }
                }
                pack = MapPack(root: pack.root, files: mergedFiles, activeParts: active)
            }
            // Decision 1451: only a pack that reads differently moves
            // ``changes`` (and with it the 3D scene's key): 0.7.0 (172)
            // took the same pack again on every failed update and rebuilt
            // the whole 3D scene each time.
            let changed = !Self.readsTheSame(store.packs[city], takenManifest: store.takenManifests[city], as: pack, manifest: takenManifest)
            store.packs[city] = pack
            store.takenManifests[city] = takenManifest
            store.clues[city] = nil
            store.refusalObservations[city] = nil
            if changed { store.countChange(of: city) }
            return nil
        case let .failure(refused):
            store.clues[city] = refused.clue
            store.damaged[city.packFolder] = refused.damaged.isEmpty ? nil : refused.damaged
            store.refusalObservations[city] = refused.observation
            return refused.refusal
        }
    }

    /// Decision 1451: whether `new` (its `pack.json` `manifest`) reads the
    /// same as `old`, taken before with `takenManifest`: the same folder,
    /// the same files at the same places, the same parts, and the same
    /// `pack.json` (a file replaced where it lay lists another size). A
    /// manifest that could not be read is never the same.
    static func readsTheSame(_ old: MapPack?, takenManifest: Data?, as new: MapPack, manifest: Data?) -> Bool {
        guard let old, let takenManifest, let manifest else { return false }
        return old.root == new.root && old.locatedFiles == new.locatedFiles && old.activeParts == new.activeParts
            && takenManifest == manifest
    }

    /// Decision 1331: whether a part's file of `bytes`, listed at `listed`
    /// bytes, may be an earlier version's (decision 858 reads those rather
    /// than none) rather than a download cut short: at least half the
    /// listed size.
    public static func mayBeEarlierVersion(bytes: Int64, listed: Int64) -> Bool {
        bytes > 0 && bytes * 2 >= listed
    }

    /// Decision 1229: verifies and activates a single optional part folder
    /// (e.g. `fukuoka-saga`) from `locators` against `expected` (the city's
    /// `pack.json`, or `nil` to accept non-empty earlier-version files).
    /// Updates ``MapPack/activeParts`` and located URLs in place, increments
    /// ``changes``, and posts ``statusChanged`` when the active pack changed.
    @discardableResult
    public static func usePart(_ part: MapPackPart, locators: [Locator], expected: Data?) -> Refusal? {
        func size(_ url: URL) -> Int64? {
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        }
        let manifestData: Data?
        if let expected {
            manifestData = expected
        } else {
            let existingPack = pack(part.city)
            manifestData = (try? existingPack?.file("pack", "json"))
                ?? MapPack.carriedManifest(part.city)
                ?? locators.compactMap({ $0("pack.json") }).compactMap({ try? Data(contentsOf: $0) }).first
        }
        guard let manifestData,
              let manifest = try? JSONDecoder().decode(Manifest.self, from: manifestData)
        else {
            store.lock.lock()
            store.partClues[part] = "no pack.json available for part \(part.folder)"
            store.partRefusalObservations[part] = MapPackRefusalObservation(refusal: .noManifest, manifestMatchedBundled: false)
            store.lock.unlock()
            return .noManifest
        }
        guard manifest.id == part.city.packFolder else {
            store.lock.lock()
            store.partClues[part] = "pack.json is of \(manifest.id)"
            store.partRefusalObservations[part] = MapPackRefusalObservation(refusal: .otherCity(manifest.id), manifestMatchedBundled: false)
            store.lock.unlock()
            return .otherCity(manifest.id)
        }
        let prefix = "\(part.folder)/"
        let entries = manifest.files.filter { $0.key.hasPrefix(prefix) }.sorted { $0.key < $1.key }
        guard !entries.isEmpty else {
            store.lock.lock()
            store.partClues[part] = "pack.json lists no files for \(part.folder)"
            store.partRefusalObservations[part] = MapPackRefusalObservation(refusal: .noManifest, manifestMatchedBundled: false)
            store.lock.unlock()
            return .noManifest
        }
        var found: [String: URL] = [:]
        var missing: String?
        var missingActualBytes: Int64?
        var sizeMismatch = false
        var mismatchDetails: [String] = []
        // Decision 1413: files at a usable size whose contents are not
        // whole or not of their kind; the first one names the refusal.
        var damaged: [(name: String, url: URL, problem: String)] = []
        var damagedName: String?
        for (name, entry) in entries {
            var exactHit: URL?
            var nonEmptyHit: (url: URL, bytes: Int64)?
            var sawDamaged = false
            for locate in locators {
                guard let url = locate(name), let bytes = size(url), bytes > 0 else { continue }
                let usableSize = bytes == entry.bytes || (expected == nil && Self.mayBeEarlierVersion(bytes: bytes, listed: entry.bytes))
                if usableSize, let problem = MapPackFileCheck.problem(name: name, at: url) {
                    damaged.append((name, url, problem))
                    sawDamaged = true
                    continue
                }
                if bytes == entry.bytes {
                    exactHit = url
                    break
                }
                if nonEmptyHit == nil {
                    nonEmptyHit = (url, bytes)
                }
            }
            if exactHit == nil, nonEmptyHit == nil, sawDamaged {
                if damagedName == nil { damagedName = name }
                continue
            }
            if let exactHit {
                found[name] = exactHit
            } else if expected == nil, let nonEmptyHit {
                // Decision 1331: an earlier version's file may differ in
                // size, but one cut to less than half is not taken.
                if Self.mayBeEarlierVersion(bytes: nonEmptyHit.bytes, listed: entry.bytes) {
                    found[name] = nonEmptyHit.url
                } else if missing == nil {
                    missing = name
                    missingActualBytes = nonEmptyHit.bytes
                }
            } else if let nonEmptyHit {
                sizeMismatch = true
                mismatchDetails.append("\(name) listed \(entry.bytes) B, saw \(nonEmptyHit.bytes) B at \(shortened(nonEmptyHit.url))")
            } else {
                if missing == nil { missing = name }
            }
        }
        if let missing {
            let tried = locators.compactMap { $0(missing) }.map { url in
                "\(shortened(url)) \(size(url).map { "\($0) B" } ?? "absent")"
            }
            store.lock.lock()
            store.partClues[part] = "found \(found.count) of \(entries.count) files for \(part.folder); \(missing) listed \(manifest.files[missing]?.bytes ?? 0) B, at \(tried.isEmpty ? "nowhere" : tried.joined(separator: ", "))"
            store.damaged[part.folder] = damaged.isEmpty ? nil : damaged.map(\.url)
            store.partRefusalObservations[part] = MapPackRefusalObservation(
                refusal: .incomplete(missing),
                manifestMatchedBundled: false,
                fileName: missing,
                listedBytes: manifest.files[missing]?.bytes,
                actualBytes: missingActualBytes
            )
            store.lock.unlock()
            return .incomplete(missing)
        }
        if let damagedName {
            store.lock.lock()
            store.partClues[part] = Self.damageClue(damaged, of: entries.count, in: part.folder)
            store.damaged[part.folder] = damaged.map(\.url)
            store.partRefusalObservations[part] = MapPackRefusalObservation(
                refusal: .damaged(damagedName),
                manifestMatchedBundled: false,
                fileName: damagedName,
                listedBytes: manifest.files[damagedName]?.bytes,
                actualBytes: manifest.files[damagedName]?.bytes
            )
            store.lock.unlock()
            return .damaged(damagedName)
        }
        if sizeMismatch {
            store.lock.lock()
            store.partClues[part] = mismatchDetails.joined(separator: "; ")
            store.damaged[part.folder] = damaged.isEmpty ? nil : damaged.map(\.url)
            store.partRefusalObservations[part] = MapPackRefusalObservation(
                refusal: .differsFromBundled,
                manifestMatchedBundled: false
            )
            store.lock.unlock()
            return .differsFromBundled
        }
        store.lock.lock()
        store.partFiles[part] = found
        store.partClues[part] = nil
        store.partRefusalObservations[part] = nil
        // Decision 1413: a damaged copy passed over for a sound one is
        // still kept for a clean retry to remove.
        store.damaged[part.folder] = damaged.isEmpty ? nil : damaged.map(\.url)
        var updatedPack = false
        if let existing = store.packs[part.city] {
            var merged = existing.locatedFiles
            for (name, url) in found {
                merged[name] = url
            }
            let active = (existing.activeParts ?? Set()).union([part.folder])
            // Decision 1451: a part taken again where it already lay does
            // not move ``changes``.
            if merged != existing.locatedFiles || active != existing.activeParts {
                store.packs[part.city] = MapPack(root: existing.root, files: merged, activeParts: active)
                store.countChange(of: part.city)
            }
            updatedPack = true
        }
        store.lock.unlock()
        if updatedPack {
            NotificationCenter.default.post(name: statusChanged, object: nil)
        }
        return nil
    }

    /// Decision 1229: convenience overload of ``usePart(_:locators:expected:)``
    /// looking under `root` via ``MapPack/place(of:root:)``.
    @discardableResult
    public static func usePart(_ part: MapPackPart, root: URL, expected: Data?) -> Refusal? {
        usePart(part, locators: [{ MapPack.place(of: $0, root: root) }], expected: expected)
    }

    /// Forgets the download of `city` and all of its optional parts; the
    /// bundled pack is read again.
    public static func forget(_ city: OverseasMap) {
        store.lock.lock()
        defer { store.lock.unlock() }
        if store.packs.removeValue(forKey: city) != nil { store.countChange(of: city) }
        store.takenManifests[city] = nil
        store.statuses[city] = nil
        store.clues[city] = nil
        store.ways[city] = nil
        store.absent.remove(city)
        store.percents[city] = nil
        store.updateStillEarlier.remove(city)
        store.queued.remove(city)
        store.partQueued = store.partQueued.filter { $0.city != city }
        store.partStatuses = store.partStatuses.filter { $0.key.city != city }
        store.partClues = store.partClues.filter { $0.key.city != city }
        store.partWays = store.partWays.filter { $0.key.city != city }
        store.partPercents = store.partPercents.filter { $0.key.city != city }
        store.partUpdateStillEarlier = store.partUpdateStillEarlier.filter { $0.city != city }
        store.partFiles = store.partFiles.filter { $0.key.city != city }
        store.damaged[city.packFolder] = nil
        for folder in city.partFolders { store.damaged[folder] = nil }
        store.refusalObservations[city] = nil
        store.partRefusalObservations = store.partRefusalObservations.filter { $0.key.city != city }
        store.refreshedCities.remove(city)
        store.refreshedParts = store.refreshedParts.filter { $0.city != city }
        store.fuseBlockedCities.remove(city)
        store.fuseBlockedParts = store.fuseBlockedParts.filter { $0.city != city }
        store.copyBudgetExceededCities.remove(city)
        store.copyBudgetExceededParts = store.copyBudgetExceededParts.filter { $0.city != city }
        store.retryLimitReachedCities.remove(city)
        store.retryLimitReachedParts = store.retryLimitReachedParts.filter { $0.city != city }
    }

    /// Decision 1229: forgets only the base pack record of `city` during a
    /// base-pack clean retry/refetch without clearing optional part statuses
    /// or verified part file mappings.
    public static func forgetBase(_ city: OverseasMap) {
        store.lock.lock()
        defer { store.lock.unlock() }
        if store.packs.removeValue(forKey: city) != nil { store.countChange(of: city) }
        store.takenManifests[city] = nil
        store.damaged[city.packFolder] = nil
        store.refusalObservations[city] = nil
        store.refreshedCities.remove(city)
        store.clues[city] = nil
        store.ways[city] = nil
        store.percents[city] = nil
        store.updateStillEarlier.remove(city)
    }

    /// Decision 1229: forgets a single optional part `part`, removing it from
    /// ``pack(_:)``'s ``MapPack/activeParts`` and located URLs, incrementing
    /// ``changes``, and posting ``statusChanged``.
    public static func forget(_ part: MapPackPart) {
        store.lock.lock()
        var changed = false
        if store.partFiles.removeValue(forKey: part) != nil {
            changed = true
        }
        if let existing = store.packs[part.city] {
            var active = existing.activeParts ?? Set(part.city.partFolders)
            let removedPart = active.remove(part.folder) != nil
            let prefix = "\(part.folder)/"
            let located = existing.locatedFiles.filter { !$0.key.hasPrefix(prefix) }
            if removedPart || located.count != existing.locatedFiles.count || existing.activeParts == nil {
                store.packs[part.city] = MapPack(root: existing.root, files: located, activeParts: active)
                store.countChange(of: part.city)
                changed = true
            }
        }
        if store.partStatuses.removeValue(forKey: part) != nil { changed = true }
        store.partClues[part] = nil
        store.partWays[part] = nil
        store.partPercents[part] = nil
        store.partUpdateStillEarlier.remove(part)
        store.partQueued.remove(part)
        store.damaged[part.folder] = nil
        store.partRefusalObservations[part] = nil
        store.refreshedParts.remove(part)
        store.fuseBlockedParts.remove(part)
        store.copyBudgetExceededParts.remove(part)
        store.retryLimitReachedParts.remove(part)
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// MAP-PACK-COPY: how the download of `city` that was taken was read,
    /// when not the usual way (its files copied out of the system's,
    /// fetched again first), for a problem report; `nil` clears it.
    public static func noteWay(_ city: OverseasMap, _ text: String?) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.ways[city] = text
    }

    /// MAP-PACK-COPY: what ``noteWay(_:_:)`` last said of `city`.
    public static func way(_ city: OverseasMap) -> String? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.ways[city]
    }

    /// REVIEW-L27 P3-1 (MAP-PACK-ONCE): how many times a download was
    /// taken or forgotten. What is read from ``MapPack/current(_:)`` and
    /// kept (the open cities' airfields and no-build land) is read again
    /// when this moves, so a pack downloaded after the first read is used
    /// in the same launch.
    public static var changes: Int {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.changes
    }

    /// Decision 1831: ``changes`` of `city`'s pack alone (the parts of its
    /// map with it): what shows only that city's map, such as the 2D base
    /// map's style (``BaseMapStyle/generation(of:)``), is loaded again when
    /// this moves, and not when another map's download is taken.
    public static func changeCount(of city: OverseasMap) -> Int {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.cityChanges[city] ?? 0
    }

    /// Decision 858: says the packs are being read now (the real-world
    /// data): one taken or forgotten from here on is ``hasUnread``.
    public static func noteRead() {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.changesRead = store.changes
    }

    /// Decision 858: whether a download was taken or forgotten since
    /// ``noteRead()``, so what was read then is not what is here now.
    public static var hasUnread: Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.changes != store.changesRead
    }

    /// Decision 819: what was seen of the last download of `city` that was
    /// not taken (where its `pack.json` lay, how many of its files were
    /// found and by which locator), for a problem report; `nil` after one
    /// was taken.
    public static func clue(_ city: OverseasMap) -> String? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.clues[city]
    }

    /// DEBUG-150: adds `text` to the ``clue(_:)`` of `city` (what the
    /// system said when asked for its files, what lies in the shared
    /// folder), for a problem report.
    public static func addToClue(_ city: OverseasMap, _ text: String) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.clues[city] = [store.clues[city], text].compactMap { $0 }.joined(separator: "; ")
    }

    /// DEBUG-150: every file below `folder` whose path has a `MapPacks`
    /// folder in it, by its path from there (`MapPacks/hongkong/pack.json`),
    /// the newest where two copies have one path: where a downloaded pack's
    /// files lie when the system cannot say. At most `limit` items are
    /// looked at.
    public static func mapPackFiles(under folder: URL, limit: Int = 50_000) -> [String: URL] {
        guard let walker = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: []
        ) else { return [:] }
        var found: [String: (url: URL, date: Date)] = [:]
        var seen = 0
        for case let url as URL in walker {
            seen += 1
            if seen > limit { break }
            let parts = url.standardizedFileURL.pathComponents
            guard let at = parts.lastIndex(of: "MapPacks"), at < parts.count - 1 else { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }
            let key = parts[at...].joined(separator: "/")
            let date = values?.contentModificationDate ?? .distantPast
            if let held = found[key], held.date >= date { continue }
            found[key] = (url, date)
        }
        return found.mapValues(\.url)
    }

    /// DEBUG-150: ``mapPackFiles(under:limit:)`` in a few words for a
    /// problem report: how many, and of which folders.
    public static func describeMapPackFiles(_ files: [String: URL]) -> String {
        guard !files.isEmpty else { return "no MapPacks files in the shared folder" }
        let folders = Set(files.keys.compactMap { $0.split(separator: "/").dropFirst().first.map(String.init) }).sorted()
        return "\(files.count) MapPacks files in the shared folder (\(folders.joined(separator: ", ")))"
    }

    /// Posted (on the thread that changed it) when a city's ``status(_:)``
    /// changes, for a screen that shows it.
    public static let statusChanged = Notification.Name("MapPackDownloads.statusChanged")

    /// How the download of `city`'s pack stands in this run of the app;
    /// ``MapPackStatus/bundled`` until the app says otherwise.
    public static func status(_ city: OverseasMap) -> MapPackStatus {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.statuses[city] ?? .bundled
    }

    /// Keeps how the download of `city`'s pack stands, as the app that
    /// downloads it found it.
    public static func note(_ city: OverseasMap, _ status: MapPackStatus) {
        store.lock.lock()
        let changed = (store.statuses[city] ?? .bundled) != status
        store.statuses[city] = status
        if status != .downloading { store.percents[city] = nil }
        if status != .downloading { store.queued.remove(city) }
        if status != .downloading && status != .earlier { store.updateStillEarlier.remove(city) }
        if status != .downloaded { store.refreshedCities.remove(city) }
        if status == .downloaded || status == .removed {
            store.fuseBlockedCities.remove(city)
            store.refusalObservations[city] = nil
        }
        // Decision 2266: nor does a download that begins again stand beside
        // what stopped the last one.
        if status == .downloading || status == .downloaded || status == .removed {
            store.copyBudgetExceededCities.remove(city)
            store.retryLimitReachedCities.remove(city)
        }
        store.lock.broadcast()
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// MAP-PACK-UPDATE: whether a player-asked update of `city`'s pack
    /// still got an earlier version from the server (the new one still
    /// processing or in review), so the settings say so rather than bounce
    /// back to the first Update prompt.
    public static func updateStillEarlier(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.updateStillEarlier.contains(city)
    }

    /// MAP-PACK-UPDATE: keeps whether a player-asked update of `city`'s
    /// pack still got an earlier version from the server.
    public static func noteUpdateStillEarlier(_ city: OverseasMap, _ stillEarlier: Bool) {
        store.lock.lock()
        let changed = stillEarlier
            ? store.updateStillEarlier.insert(city).inserted
            : store.updateStillEarlier.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1118: says the pack of `city` is not on the device and
    /// comes only as a download the player asked for, which may take
    /// minutes: ``waitForAnswers(_:timeout:)`` does not wait for it.
    public static func noteAbsent(_ city: OverseasMap) {
        store.lock.lock()
        store.absent.insert(city)
        store.lock.broadcast()
        store.lock.unlock()
    }

    /// Posted when the ``percent(_:)`` of a city's download moves, for a
    /// screen that shows it.
    public static let progressChanged = Notification.Name("MapPackDownloads.progressChanged")

    /// Decision 1118: how much of `city`'s download has come, of 100;
    /// `nil` when it is not downloading, or nothing was heard of it yet.
    public static func percent(_ city: OverseasMap) -> Int? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.percents[city]
    }

    /// Decision 1118: keeps how much of `city`'s download has come
    /// (`fraction`, 0 to 1), while it is ``MapPackStatus/downloading``. It
    /// never goes back, and stays below 100 until the pack is taken.
    public static func noteProgress(_ city: OverseasMap, _ fraction: Double) {
        guard fraction.isFinite else { return }
        let percent = min(99, max(0, Int(fraction * 100)))
        store.lock.lock()
        let moved = store.statuses[city] == .downloading && percent > (store.percents[city] ?? -1)
        if moved { store.percents[city] = percent }
        store.lock.unlock()
        if moved { NotificationCenter.default.post(name: progressChanged, object: nil) }
    }

    /// MAP-PACK-99: says a new download of `city`'s pack begins in the same
    /// try (the new version of one that is on the device, or the pack
    /// fetched whole again): how much has come starts from nothing again.
    /// 0.6.0 (161): the packs an update of the app found on the device
    /// counted as all come, so the new version's download, some minutes,
    /// stood at 99% from its first moment to its last.
    public static func restartProgress(_ city: OverseasMap) {
        store.lock.lock()
        let moved = store.percents.removeValue(forKey: city) != nil
        store.lock.unlock()
        if moved { NotificationCenter.default.post(name: progressChanged, object: nil) }
    }

    /// Decision 1118: the app's way to fetch a city's pack at the player's
    /// word (``ask(_:)``); `nil` in an app that downloads none.
    public static func setAsker(_ asker: (@Sendable (OverseasMap) -> Void)?) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.asker = asker
    }

    /// Decision 1118: asks for the pack of `city` when the player wants its
    /// map and it is neither on the device nor on its way: its flights
    /// have opened, its row in the map picker was tapped, a save on it was
    /// opened. Nothing for a pack that is here, coming, or removed by the
    /// player (that one is fetched again only from the settings). Whether
    /// it was asked for.
    @discardableResult
    public static func ask(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        let asker = (store.statuses[city] ?? .bundled).canBeAsked ? store.asker : nil
        store.lock.unlock()
        guard let asker else { return false }
        asker(city)
        return true
    }

    // MARK: - Decision 1288: the waiting line and the system's broken cache

    /// Decision 1288: whether `city`'s download waits for another to be
    /// done before it is asked of the system.
    public static func isQueued(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.queued.contains(city)
    }

    /// Decision 1288: keeps whether `city`'s download waits for its turn
    /// (only while it is ``MapPackStatus/downloading``).
    public static func noteQueued(_ city: OverseasMap, _ queued: Bool) {
        store.lock.lock()
        let changed = queued
            ? (store.statuses[city] == .downloading && store.queued.insert(city).inserted)
            : store.queued.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1288: whether `part`'s download waits for its turn.
    public static func isQueued(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partQueued.contains(part)
    }

    /// Decision 1288: keeps whether `part`'s download waits for its turn.
    public static func noteQueued(_ part: MapPackPart, _ queued: Bool) {
        store.lock.lock()
        let changed = queued
            ? (store.partStatuses[part] == .downloading && store.partQueued.insert(part).inserted)
            : store.partQueued.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1331 & 1812 (H5): `city`'s pack on the device could not be read
    /// (the real-world data found it so): clears the remembered manifest and
    /// increments ``changes`` so re-downloading an identical manifest still
    /// triggers ``hasUnread`` reload, and sets status to `.refused(.noManifest)`
    /// so Settings offers Download Again.
    public static func noteUnreadable(_ city: OverseasMap) {
        store.lock.lock()
        let current = store.statuses[city] ?? .bundled
        switch current {
        case .downloaded, .earlier, .bundled:
            store.takenManifests[city] = nil
            store.countChange(of: city)
            store.lock.unlock()
            note(city, .refused(.noManifest))
        case .downloading, .refused, .copyPaused, .failed, .removed, .notAsked:
            store.lock.unlock()
        }
    }

    // MARK: - Decision 1812: hot-reload refresh hint, retry fuse & copy budget state

    /// Decision 1812 (F1/F2): structured details of the last refused `use` call
    /// for `city`, if any.
    public static func refusalObservation(_ city: OverseasMap) -> MapPackRefusalObservation? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.refusalObservations[city]
    }

    /// Decision 1812 (F1/F2): structured details of the last refused `usePart`
    /// call for `part`, if any.
    public static func refusalObservation(_ part: MapPackPart) -> MapPackRefusalObservation? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partRefusalObservations[part]
    }

    /// Decision 1812 (P1-D): whether `city`'s pack was updated or redownloaded
    /// during this launch (false on clean first-time downloads or already-present packs).
    public static func wasRefreshed(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.refreshedCities.contains(city)
    }

    /// Decision 1812 (P1-D): records whether `city`'s pack was updated or
    /// redownloaded in this launch so Settings can show a gentle reopen hint.
    public static func noteRefreshed(_ city: OverseasMap, _ refreshed: Bool) {
        store.lock.lock()
        let changed = refreshed
            ? store.refreshedCities.insert(city).inserted
            : store.refreshedCities.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1812 (P1-D): whether `part` was updated or redownloaded in this launch.
    public static func wasRefreshed(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.refreshedParts.contains(part)
    }

    /// Decision 1812 (P1-D): records whether `part` was updated or redownloaded
    /// in this launch.
    public static func noteRefreshed(_ part: MapPackPart, _ refreshed: Bool) {
        store.lock.lock()
        let changed = refreshed
            ? store.refreshedParts.insert(part).inserted
            : store.refreshedParts.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1812 (F1/F2): whether the retry fuse currently blocks further
    /// refetches of `city` (displaying ``MapPackRetryFuse/mismatchNote(in:)`` in Settings).
    public static func isFuseBlocked(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.fuseBlockedCities.contains(city)
    }

    /// Decision 1812 (F1/F2): records whether the retry fuse blocks `city`.
    public static func noteFuseBlocked(_ city: OverseasMap, _ blocked: Bool) {
        store.lock.lock()
        let changed = blocked
            ? store.fuseBlockedCities.insert(city).inserted
            : store.fuseBlockedCities.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1812 (F1/F2): whether the retry fuse currently blocks `part`.
    public static func isFuseBlocked(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.fuseBlockedParts.contains(part)
    }

    /// Decision 1812 (F1/F2): records whether the retry fuse blocks `part`.
    public static func noteFuseBlocked(_ part: MapPackPart, _ blocked: Bool) {
        store.lock.lock()
        let changed = blocked
            ? store.fuseBlockedParts.insert(part).inserted
            : store.fuseBlockedParts.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1812 (F4): whether the daily copy byte budget paused local copies
    /// for `city` today.
    public static func isCopyBudgetExceeded(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.copyBudgetExceededCities.contains(city)
    }

    /// Decision 1812 (F4): records whether the daily copy byte budget paused `city`.
    public static func noteCopyBudgetExceeded(_ city: OverseasMap, _ exceeded: Bool) {
        store.lock.lock()
        let changed = exceeded
            ? store.copyBudgetExceededCities.insert(city).inserted
            : store.copyBudgetExceededCities.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1812 (F4): whether the daily copy byte budget paused `part` today.
    public static func isCopyBudgetExceeded(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.copyBudgetExceededParts.contains(part)
    }

    /// Decision 1812 (F4): records whether the daily copy byte budget paused `part`.
    public static func noteCopyBudgetExceeded(_ part: MapPackPart, _ exceeded: Bool) {
        store.lock.lock()
        let changed = exceeded
            ? store.copyBudgetExceededParts.insert(part).inserted
            : store.copyBudgetExceededParts.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 2266: whether the retry fuse has `city` wait until tomorrow
    /// (``MapPackRetryFuse/Notice/tryTomorrow``): fetched whole as often as a
    /// day allows, which is not the copy budget being used up.
    public static func isRetryLimitReached(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.retryLimitReachedCities.contains(city)
    }

    /// Decision 2266: records whether the retry fuse has `city` wait until tomorrow.
    public static func noteRetryLimitReached(_ city: OverseasMap, _ reached: Bool) {
        store.lock.lock()
        let changed = reached
            ? store.retryLimitReachedCities.insert(city).inserted
            : store.retryLimitReachedCities.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 2266: whether the retry fuse has `part` wait until tomorrow
    /// (``MapPackRetryFuse/Notice/tryTomorrow``): fetched whole as often as a
    /// day allows, which is not the copy budget being used up.
    public static func isRetryLimitReached(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.retryLimitReachedParts.contains(part)
    }

    /// Decision 2266: records whether the retry fuse has `part` wait until tomorrow.
    public static func noteRetryLimitReached(_ part: MapPackPart, _ reached: Bool) {
        store.lock.lock()
        let changed = reached
            ? store.retryLimitReachedParts.insert(part).inserted
            : store.retryLimitReachedParts.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    // MARK: - Decision 1331: what removing a pack came to

    /// Decision 1331: keeps whether the player's removal of `city`'s pack
    /// (or of some of its prefectures with it) did not all go, so the
    /// settings say so rather than "Removed".
    public static func noteRemoval(_ city: OverseasMap, failed: Bool) {
        store.lock.lock()
        let changed = failed ? store.removalFailed.insert(city).inserted : store.removalFailed.remove(city) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1331: keeps whether the player's removal of `part` failed.
    public static func noteRemoval(_ part: MapPackPart, failed: Bool) {
        store.lock.lock()
        let changed = failed ? store.partRemovalFailed.insert(part).inserted : store.partRemovalFailed.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1331: whether removing `city`'s pack did not all go.
    public static func removalFailed(_ city: OverseasMap) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.removalFailed.contains(city)
    }

    /// Decision 1331: whether removing `part` failed.
    public static func removalFailed(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partRemovalFailed.contains(part)
    }

    // MARK: - Decision 1413: damaged files and their clean retry

    /// Decision 1413: the files of `city`'s base pack last found at their
    /// listed size but damaged (``MapPackFileCheck``), wherever they lie.
    public static func damagedFiles(_ city: OverseasMap) -> [URL] {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.damaged[city.packFolder] ?? []
    }

    /// Decision 1413: the files of `part` last found damaged.
    public static func damagedFiles(_ part: MapPackPart) -> [URL] {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.damaged[part.folder] ?? []
    }

    /// Decision 1413: removes the damaged files of `city`'s base pack that
    /// lie in one of `owned` (the app's own copies, never the system's
    /// download, which only fetching the pack whole replaces), so the next
    /// look copies them afresh. What did not go stays listed and is said in
    /// the problem report, so a retry tries it again rather than it being
    /// taken for done.
    @discardableResult
    public static func removeDamagedFiles(
        _ city: OverseasMap, within owned: [URL], remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) -> MapPackCleanup {
        let cleanup = removeDamaged(folder: city.packFolder, within: owned, remove: remove)
        if let note = cleanup.note { addToClue(city, note) }
        return cleanup
    }

    /// Decision 1413: ``removeDamagedFiles(_:within:remove:)-swift.type.method`` for `part`.
    @discardableResult
    public static func removeDamagedFiles(
        _ part: MapPackPart, within owned: [URL], remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) -> MapPackCleanup {
        let cleanup = removeDamaged(folder: part.folder, within: owned, remove: remove)
        if let note = cleanup.note { addToClue(part, note) }
        return cleanup
    }

    private static func removeDamaged(folder: String, within owned: [URL], remove: (URL) throws -> Void) -> MapPackCleanup {
        let listed: [URL] = {
            store.lock.lock()
            defer { store.lock.unlock() }
            return store.damaged[folder] ?? []
        }()
        func resolved(_ url: URL) -> String {
            url.resolvingSymlinksInPath().standardizedFileURL.path
        }
        let bases = owned.map { base -> String in
            let path = resolved(base)
            return path.hasSuffix("/") ? path : path + "/"
        }
        var cleanup = MapPackCleanup()
        var seen: Set<String> = []
        for url in listed where seen.insert(resolved(url)).inserted {
            let path = resolved(url)
            guard bases.contains(where: path.hasPrefix) else {
                cleanup.notOwned.append(url)
                continue
            }
            // Gone only when it is no longer there: a remover that said
            // nothing and left it is a failure too.
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    try remove(url)
                } catch {
                    cleanup.failed.append(url)
                    continue
                }
                if FileManager.default.fileExists(atPath: url.path) {
                    cleanup.failed.append(url)
                    continue
                }
            }
            cleanup.removed.append(url)
            MapPackFileCheck.forget(url)
        }
        store.lock.lock()
        let left = cleanup.failed + cleanup.notOwned
        store.damaged[folder] = left.isEmpty ? nil : left
        store.lock.unlock()
        return cleanup
    }

    /// Decision 1288: what went wrong with `city`'s download, as its
    /// failure, or how an earlier version came to be read, tells.
    public static func trouble(_ city: OverseasMap) -> MapPackTrouble? {
        failure(status(city), way: way(city), clue: clue(city)).flatMap(MapPackTrouble.init(failure:))
    }

    /// Decision 1288: what went wrong with `part`'s download.
    public static func trouble(_ part: MapPackPart) -> MapPackTrouble? {
        failure(status(part), way: way(part), clue: clue(part)).flatMap(MapPackTrouble.init(failure:))
    }

    /// Decision 1288: whether the downloads of `cities` (their parts too)
    /// tell of the system's broken cache, so the settings say to delete and
    /// reinstall the app (``MapPackTrouble/needsReinstall(_:)``).
    public static func needsReinstall(_ cities: Set<OverseasMap> = OverseasMaps.open) -> Bool {
        var failures: [String] = []
        for city in OverseasMap.allCases where cities.contains(city) {
            if let text = failure(status(city), way: way(city), clue: clue(city)) { failures.append(text) }
            for part in city.parts {
                if let text = failure(status(part), way: way(part), clue: clue(part)) { failures.append(text) }
            }
        }
        return MapPackTrouble.needsReinstall(failures)
    }

    /// The words of a download that went wrong: its error, or what was
    /// seen when an earlier version was read or the download not taken.
    private static func failure(_ status: MapPackStatus, way: String?, clue: String?) -> String? {
        switch status {
        case let .failed(error): error
        case .earlier: way
        case .refused: clue
        // Decision 2266: one waiting for tomorrow's copy budget is no trouble.
        case .bundled, .downloading, .downloaded, .removed, .notAsked, .copyPaused: nil
        }
    }

    // MARK: - Decision 1229: per-part download state

    /// How the download of `part` stands in this run of the app;
    /// ``MapPackStatus/bundled`` until the app says otherwise.
    public static func status(_ part: MapPackPart) -> MapPackStatus {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partStatuses[part] ?? .bundled
    }

    /// Keeps how the download of `part` stands and posts ``statusChanged``
    /// when it moves.
    public static func note(_ part: MapPackPart, _ status: MapPackStatus) {
        store.lock.lock()
        let changed = (store.partStatuses[part] ?? .bundled) != status
        store.partStatuses[part] = status
        if status != .downloading { store.partPercents[part] = nil }
        if status != .downloading { store.partQueued.remove(part) }
        if status != .downloading && status != .earlier { store.partUpdateStillEarlier.remove(part) }
        if status != .downloaded { store.refreshedParts.remove(part) }
        if status == .downloaded || status == .removed {
            store.fuseBlockedParts.remove(part)
            store.partRefusalObservations[part] = nil
        }
        // Decision 2266: as for a city.
        if status == .downloading || status == .downloaded || status == .removed {
            store.copyBudgetExceededParts.remove(part)
            store.retryLimitReachedParts.remove(part)
        }
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// How much of `part`'s download has come, of 100; `nil` when it is not
    /// downloading or nothing was heard of it yet.
    public static func percent(_ part: MapPackPart) -> Int? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partPercents[part]
    }

    /// Keeps how much of `part`'s download has come (`fraction`, 0 to 1)
    /// while it is ``MapPackStatus/downloading``.
    public static func noteProgress(_ part: MapPackPart, _ fraction: Double) {
        guard fraction.isFinite else { return }
        let percent = min(99, max(0, Int(fraction * 100)))
        store.lock.lock()
        let moved = store.partStatuses[part] == .downloading && percent > (store.partPercents[part] ?? -1)
        if moved { store.partPercents[part] = percent }
        store.lock.unlock()
        if moved { NotificationCenter.default.post(name: progressChanged, object: nil) }
    }

    /// Resets `part`'s download progress for a fresh download attempt.
    public static func restartProgress(_ part: MapPackPart) {
        store.lock.lock()
        let moved = store.partPercents.removeValue(forKey: part) != nil
        store.lock.unlock()
        if moved { NotificationCenter.default.post(name: progressChanged, object: nil) }
    }

    /// What was seen of the last refused download of `part`, for a problem
    /// report; `nil` once taken.
    public static func clue(_ part: MapPackPart) -> String? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partClues[part]
    }

    /// Adds `text` to the ``clue(_:)-swift.type.method`` of `part`.
    public static func addToClue(_ part: MapPackPart, _ text: String) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.partClues[part] = [store.partClues[part], text].compactMap { $0 }.joined(separator: "; ")
    }

    /// How `part`'s download was read when not the usual way, for a problem
    /// report; `nil` clears it.
    public static func noteWay(_ part: MapPackPart, _ text: String?) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.partWays[part] = text
    }

    /// What ``noteWay(_:_:)`` last said of `part`.
    public static func way(_ part: MapPackPart) -> String? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partWays[part]
    }

    /// Whether a player-asked update of `part` still received an earlier
    /// version from the server.
    public static func updateStillEarlier(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.partUpdateStillEarlier.contains(part)
    }

    /// Keeps whether a player-asked update of `part` still received an
    /// earlier version from the server.
    public static func noteUpdateStillEarlier(_ part: MapPackPart, _ stillEarlier: Bool) {
        store.lock.lock()
        let changed = stillEarlier
            ? store.partUpdateStillEarlier.insert(part).inserted
            : store.partUpdateStillEarlier.remove(part) != nil
        store.lock.unlock()
        if changed { NotificationCenter.default.post(name: statusChanged, object: nil) }
    }

    /// Decision 1229: the app's hook to fetch an optional prefecture part on
    /// demand (``ask(_:)-swift.type.method``); `nil` in an app that downloads none.
    public static func setPartAsker(_ asker: (@Sendable (MapPackPart) -> Void)?) {
        store.lock.lock()
        defer { store.lock.unlock() }
        store.partAsker = asker
    }

    /// Decision 1229: asks for `part` when the player starts, opens a save,
    /// buys land, or acquires a real line in that prefecture and it is
    /// neither downloaded, downloading, nor removed by the player.
    /// Decision 1413: nor when the player removed its city's map (its
    /// parts then stand as not asked for, and asking for one would fetch
    /// the removed map again); that comes back only from the settings.
    @discardableResult
    public static func ask(_ part: MapPackPart) -> Bool {
        store.lock.lock()
        let cityRemoved = store.statuses[part.city] == .removed
        let asker = !cityRemoved && (store.partStatuses[part] ?? .bundled).canBeAsked ? store.partAsker : nil
        store.lock.unlock()
        guard let asker else { return false }
        asker(part)
        return true
    }

    /// Decision 858: waits, at most `timeout` seconds, until the download
    /// of each of `cities` has answered (taken, refused or failed), for
    /// the real-world data to read a city whose pack only a download
    /// brings. Only for an app that downloads its packs: in one that does
    /// not, the status stays ``MapPackStatus/bundled`` and the whole
    /// `timeout` is spent. A city said to be absent
    /// (``noteAbsent(_:)``) is not waited for. Blocks the calling thread: call it off the main
    /// actor. Whether every one answered.
    @discardableResult
    public static func waitForAnswers(_ cities: Set<OverseasMap>, timeout: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        store.lock.lock()
        defer { store.lock.unlock() }
        // Decision 1118: nor for one that comes only at the player's word
        // and is not on the device.
        func waits(_ city: OverseasMap) -> Bool {
            (store.statuses[city] ?? .bundled).isWaiting && !store.absent.contains(city)
        }
        while cities.contains(where: waits) {
            guard store.lock.wait(until: deadline) else {
                return !cities.contains(where: waits)
            }
        }
        return true
    }

    /// The downloads of `cities` in one line for a problem report, reasons
    /// and all ("mappack-hongkong used"); `nil` when there are none.
    /// Decision 1229: appends compact non-`notAsked`/non-`bundled` part
    /// status summaries for multi-part cities while keeping the
    /// `mappack-<folder> <status>` prefix intact.
    public static func report(of cities: Set<OverseasMap> = OverseasMaps.open) -> String? {
        let parts = OverseasMap.allCases.filter(cities.contains).map { city -> String in
            let cityStatus = status(city)
            var line = "\(city.assetPackID) \(cityStatus.reportText)"
            if cityStatus == .downloading, isQueued(city) { line += " (queued)" }
            // Decision 1413: a removal that did not all go is not "removed".
            if removalFailed(city) { line += " (removal did not all go)" }
            switch cityStatus {
            case .refused, .copyPaused: if let clue = clue(city) { line = "\(line) (\(clue))" }
            case .downloaded: if let way = way(city) { line = "\(line) (\(way))" }
            case .earlier:
                if let way = way(city) {
                    line = "\(line) (\(way))"
                } else if updateStillEarlier(city) {
                    line = "\(line) (server still gave an earlier version after update)"
                }
            default: break
            }
            if city.supportsPartDownloads {
                let partNotes = city.parts.compactMap { part -> String? in
                    let partStatus = status(part)
                    guard partStatus != .bundled && partStatus != .notAsked else { return nil }
                    let short = part.folder.hasPrefix("\(city.packFolder)-")
                        ? String(part.folder.dropFirst(city.packFolder.count + 1))
                        : part.folder
                    var item = "\(short): \(partStatus.reportText)"
                    if partStatus == .downloading, isQueued(part) { item += " (queued)" }
                    if removalFailed(part) { item += " (removal failed)" }
                    switch partStatus {
                    case .refused, .copyPaused: if let clue = clue(part) { item += " (\(clue))" }
                    case .downloaded: if let way = way(part) { item += " (\(way))" }
                    case .earlier:
                        if let way = way(part) {
                            item += " (\(way))"
                        } else if updateStillEarlier(part) {
                            item += " (server still gave an earlier version after update)"
                        }
                    default: break
                    }
                    return item
                }
                if !partNotes.isEmpty {
                    line += " [\(partNotes.joined(separator: ", "))]"
                }
            }
            return line
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// The folder of the downloaded pack of `city` that was taken, if any.
    public static func root(_ city: OverseasMap) -> URL? {
        pack(city)?.root
    }

    /// The downloaded pack of `city` that was taken, if any.
    public static func pack(_ city: OverseasMap) -> MapPack? {
        store.lock.lock()
        defer { store.lock.unlock() }
        return store.packs[city]
    }

    /// Whether the pack downloaded to `root` can be read for `city`: its
    /// `pack.json` names the city, every file it lists is there at the
    /// listed size, and, when the app carries a pack of the city at
    /// `bundled`, its `pack.json` is byte for byte the bundled one's.
    /// `nil` when it can.
    public static func check(_ city: OverseasMap, root: URL, bundled: MapPack?) -> Refusal? {
        let expected = bundled.flatMap { try? $0.file("pack", "json") }
        if case let .failure(refused) = inspect(city, locators: [{ MapPack.place(of: $0, root: root) }], expected: expected) {
            return refused.refusal
        }
        return nil
    }

    private struct Refused: Error {
        let refusal: Refusal
        let clue: String
        /// Decision 1413: the base files found damaged.
        var damaged: [URL] = []
        /// Decision 1812 (F1/F2): structured observation for retry fuse evaluation.
        let observation: MapPackRefusalObservation
    }

    private struct Inspected {
        let pack: MapPack
        let manifest: Manifest
        let verifiedParts: [String: [String: URL]]
        /// Decision 1413: the files found damaged (and passed over), by
        /// pack folder: the city's and each part's.
        let damaged: [String: [URL]]
    }

    /// Decision 1413: what a problem report says of the damaged files
    /// `damaged` of a pack folder listing `count` files.
    private static func damageClue(_ damaged: [(name: String, url: URL, problem: String)], of count: Int, in folder: String) -> String {
        let named = damaged.prefix(3).map { "\($0.name) at \(shortened($0.url)): \($0.problem)" }
        let more = damaged.count > 3 ? " (and \(damaged.count - 3) more)" : ""
        return "damaged: \(named.joined(separator: "; "))\(more); \(count) files listed for \(folder)"
    }

    /// ``check(_:root:bundled:)`` with each file looked for by `locators`
    /// in turn: the pack it would read, or why not with what was seen.
    /// Decision 1229: requires only base files (names without `/`) for city
    /// readiness; verifies each non-removed part folder independently and
    /// includes verified parts in ``MapPack/activeParts``.
    private static func inspect(
        _ city: OverseasMap, locators: [Locator], expected: Data?, removedParts: Set<String> = []
    ) -> Result<Inspected, Refused> {
        func size(_ url: URL) -> Int64? {
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        }
        struct Candidate {
            let index: Int
            let url: URL
            let data: Data
            let manifest: Manifest
        }
        // `pack.json`: when `expected` is given, keep checking subsequent
        // locators if an earlier one holds a different version's `pack.json`,
        // so a stale cache (e.g. `url(for:)` or shared folder) cannot shadow
        // a later locator (e.g. `Copier` via `descriptor(for:)`) that holds
        // the new version.
        var matched: Candidate?
        var candidates: [Candidate] = []
        var staleLocators: Set<Int> = []
        var triedManifestURLs: [URL] = []
        for (index, locate) in locators.enumerated() {
            guard let url = locate("pack.json") else { continue }
            triedManifestURLs.append(url)
            guard let read = try? Data(contentsOf: url),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: read)
            else {
                if expected != nil { staleLocators.insert(index) }
                continue
            }
            let candidate = Candidate(index: index, url: url, data: read, manifest: manifest)
            if let expected {
                if read == expected, manifest.id == city.packFolder {
                    matched = candidate
                    break
                }
                staleLocators.insert(index)
                candidates.append(candidate)
            } else {
                matched = candidate
                break
            }
        }
        guard let chosen = matched ?? candidates.first(where: { $0.manifest.id == city.packFolder }) ?? candidates.first else {
            let tried = triedManifestURLs.map(shortened)
            return .failure(Refused(
                refusal: .noManifest,
                clue: "pack.json looked for at \(tried.isEmpty ? "nowhere" : tried.joined(separator: ", "))",
                observation: MapPackRefusalObservation(refusal: .noManifest, manifestMatchedBundled: false)
            ))
        }
        // The folder as a folder is named when handed over ("…/hongkong", no
        // closing slash), so a pack read from it is the one it was given.
        let root = URL(fileURLWithPath: chosen.url.deletingLastPathComponent().path, isDirectory: false)
        guard chosen.manifest.id == city.packFolder else {
            return .failure(Refused(
                refusal: .otherCity(chosen.manifest.id),
                clue: "pack.json in \(describe(root))",
                observation: MapPackRefusalObservation(refusal: .otherCity(chosen.manifest.id), manifestMatchedBundled: false)
            ))
        }
        let manifestMatchedBundled = matched != nil && expected != nil
        // Prefer the locator that supplied the chosen `pack.json` (and those
        // after it); when `expected` matched, exclude earlier locators known
        // to hold a mismatched `pack.json` so stale files cannot mix in.
        let rotated = Array(chosen.index ..< locators.count) + Array(0 ..< chosen.index)
        let searchOrder = manifestMatchedBundled ? rotated.filter { !staleLocators.contains($0) } : rotated
        // Decision 1229: split base files (required for city readiness) from
        // optional prefecture part files (`<partFolder>/*`, verified per part).
        let sortedEntries = chosen.manifest.files.sorted(by: { $0.key < $1.key })
        let baseEntries = sortedEntries.filter { !$0.key.contains("/") }
        var partGroups: [String: [(key: String, value: Manifest.Entry)]] = [:]
        for entry in sortedEntries where entry.key.contains("/") {
            let folder = String(entry.key.prefix(while: { $0 != "/" }))
            partGroups[folder, default: []].append(entry)
        }
        // Every base file it lists: the first place in `searchOrder` that
        // holds it at its size, whole and of its kind (decision 1413: a
        // damaged copy at one place does not shadow a sound one at the next).
        // CRASH-159: each locator is asked once per file, in a plain loop.
        var files: [String: URL] = [:]
        var byLocator = Array(repeating: 0, count: locators.count)
        var missing: String?
        var missingActualBytes: Int64?
        var damaged: [(name: String, url: URL, problem: String)] = []
        var damagedName: String?
        for (name, entry) in baseEntries {
            var hit: (index: Int, url: URL)?
            var sawDamaged = false
            var firstWrongSize: Int64?
            for index in searchOrder {
                guard let url = locators[index](name) else { continue }
                let fileSize = size(url)
                guard fileSize == entry.bytes else {
                    if let fileSize, fileSize > 0, firstWrongSize == nil {
                        firstWrongSize = fileSize
                    }
                    continue
                }
                if let problem = MapPackFileCheck.problem(name: name, at: url) {
                    damaged.append((name, url, problem))
                    sawDamaged = true
                    continue
                }
                hit = (index, url)
                break
            }
            guard let hit else {
                if sawDamaged {
                    if damagedName == nil { damagedName = name }
                } else if missing == nil {
                    missing = name
                    missingActualBytes = firstWrongSize
                }
                continue
            }
            byLocator[hit.index] += 1
            if hit.url != MapPack.place(of: name, root: root) { files[name] = hit.url }
        }
        if let missing {
            let found = byLocator.reduce(0, +)
            let split = locators.count > 1 ? " (\(byLocator.map(String.init).joined(separator: ", ")) by locator)" : ""
            let tried = searchOrder.compactMap { locators[$0](missing) }.map { url in "\(shortened(url)) \(size(url).map { "\($0) B" } ?? "absent")" }
            let listedBytes = chosen.manifest.files[missing]?.bytes
            return .failure(Refused(
                refusal: .incomplete(missing),
                clue: "found \(found) of \(baseEntries.count) files\(split); pack.json in \(describe(root)); \(missing) listed \(listedBytes ?? 0) B, at \(tried.isEmpty ? "nowhere" : tried.joined(separator: ", "))",
                damaged: damaged.map(\.url),
                observation: MapPackRefusalObservation(
                    refusal: .incomplete(missing),
                    manifestMatchedBundled: manifestMatchedBundled,
                    fileName: missing,
                    listedBytes: listedBytes,
                    actualBytes: missingActualBytes
                )
            ))
        }
        // Decision 1413: at its size everywhere it was found, and damaged
        // everywhere: not read (a ground cut short would be played on and
        // saved over), and fetched whole at the player's Download Again.
        if let damagedName {
            let listedBytes = chosen.manifest.files[damagedName]?.bytes
            return .failure(Refused(
                refusal: .damaged(damagedName),
                clue: "\(damageClue(damaged, of: baseEntries.count, in: city.packFolder)); pack.json in \(describe(root))",
                damaged: damaged.map(\.url),
                observation: MapPackRefusalObservation(
                    refusal: .damaged(damagedName),
                    manifestMatchedBundled: manifestMatchedBundled,
                    fileName: damagedName,
                    listedBytes: listedBytes,
                    actualBytes: listedBytes
                )
            ))
        }
        if let carried = expected, carried != chosen.data {
            let seen = candidates.map { "#\($0.index): \($0.data.count) B" }.joined(separator: ", ")
            let byLoc = locators.count > 1 ? "; by locator: \(seen)" : ""
            return .failure(Refused(
                refusal: .differsFromBundled,
                clue: "pack.json in \(describe(root)), \(chosen.data.count) B\(byLoc); the app's \(carried.count) B",
                observation: MapPackRefusalObservation(
                    refusal: .differsFromBundled,
                    manifestMatchedBundled: false
                )
            ))
        }
        let activeParts: Set<String>?
        var verifiedParts: [String: [String: URL]] = [:]
        var damagedByFolder: [String: [URL]] = damaged.isEmpty ? [:] : [city.packFolder: damaged.map(\.url)]
        if partGroups.isEmpty {
            activeParts = nil
        } else {
            var active: Set<String> = []
            for folder in partGroups.keys.sorted() where !removedParts.contains(folder) {
                let entries = partGroups[folder] ?? []
                var partLocated: [String: URL] = [:]
                var complete = !entries.isEmpty
                for (name, entry) in entries {
                    var hit: URL?
                    for index in searchOrder {
                        guard let url = locators[index](name), size(url) == entry.bytes else { continue }
                        // Decision 1413: a damaged part is left out, as one
                        // not whole is.
                        if MapPackFileCheck.problem(name: name, at: url) != nil {
                            damagedByFolder[folder, default: []].append(url)
                            continue
                        }
                        hit = url
                        break
                    }
                    guard let hit else {
                        complete = false
                        break
                    }
                    partLocated[name] = hit
                }
                if complete {
                    active.insert(folder)
                    verifiedParts[folder] = partLocated
                    for (name, url) in partLocated where url != MapPack.place(of: name, root: root) {
                        files[name] = url
                    }
                }
            }
            activeParts = active
        }
        return .success(Inspected(
            pack: MapPack(root: root, files: files, activeParts: activeParts),
            manifest: chosen.manifest,
            verifiedParts: verifiedParts,
            damaged: damagedByFolder
        ))
    }

    /// The last three parts of `url`'s path ("…/MapPacks/hongkong/pack.json"),
    /// enough to tell one place from another without the device's folders.
    private static func shortened(_ url: URL) -> String {
        let parts = url.standardizedFileURL.pathComponents.filter { $0 != "/" }
        return (parts.count > 3 ? "…/" : "/") + parts.suffix(3).joined(separator: "/")
    }

    /// `folder` shortened, with how many items it holds.
    private static func describe(_ folder: URL) -> String {
        let count = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count
        let items = count.map { $0 == 1 ? "1 item" : "\($0) items" } ?? "unreadable"
        return "\(shortened(folder)) (\(items))"
    }

    /// Decision 1118: how large the pack whose `pack.json` is `manifest`
    /// is, in megabytes (a million bytes), at least 1: what its files come
    /// to. `nil` for a `pack.json` out of shape.
    public static func megabytes(listedIn manifest: Data) -> Int? {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return nil }
        let bytes = manifest.files.values.reduce(Int64(0)) { $0 + $1.bytes }
        return max(1, Int((bytes + 500_000) / 1_000_000))
    }

    /// Decision 1229: how large the base pack (files without a part-folder
    /// prefix) listed in `manifest` is, in megabytes, at least 1; `nil` for
    /// a `pack.json` out of shape or with no base files.
    public static func baseMegabytes(listedIn manifest: Data) -> Int? {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return nil }
        let base = manifest.files.filter { !$0.key.contains("/") }
        guard !base.isEmpty else { return nil }
        let bytes = base.values.reduce(Int64(0)) { $0 + $1.bytes }
        return max(1, Int((bytes + 500_000) / 1_000_000))
    }

    /// Decision 1229: how large the optional part `folder` listed in
    /// `manifest` is, in megabytes, at least 1; `nil` for a `pack.json` out
    /// of shape or with no files in `folder`.
    public static func partMegabytes(_ folder: String, listedIn manifest: Data) -> Int? {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return nil }
        let prefix = "\(folder)/"
        let partFiles = manifest.files.filter { $0.key.hasPrefix(prefix) }
        guard !partFiles.isEmpty else { return nil }
        let bytes = partFiles.values.reduce(Int64(0)) { $0 + $1.bytes }
        return max(1, Int((bytes + 500_000) / 1_000_000))
    }

    /// Decision 1229: the expected byte sizes listed in `manifest`, by file
    /// name (`pack.json`'s `files` table); empty if `manifest` cannot be read.
    public static func listedFileSizes(in manifest: Data) -> [String: Int64] {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return [:] }
        return manifest.files.mapValues(\.bytes)
    }

    /// Decision 1812 (F4): total listed bytes of the base pack (files without a
    /// part-folder prefix) in `manifest`; `0` if unreadable.
    public static func baseBytes(listedIn manifest: Data) -> Int64 {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return 0 }
        return manifest.files.reduce(Int64(0)) { sum, entry in
            entry.key.contains("/") ? sum : sum + entry.value.bytes
        }
    }

    /// Decision 1812 (F4): total listed bytes of optional part `folder` in
    /// `manifest`; `0` if unreadable or absent.
    public static func partBytes(_ folder: String, listedIn manifest: Data) -> Int64 {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifest) else { return 0 }
        let prefix = "\(folder)/"
        return manifest.files.reduce(Int64(0)) { sum, entry in
            entry.key.hasPrefix(prefix) ? sum + entry.value.bytes : sum
        }
    }

    private struct Manifest: Decodable {
        struct Entry: Decodable {
            let bytes: Int64
        }

        let id: String
        let files: [String: Entry]
    }
}

/// Decision 1413: what removing a pack's damaged files came to
/// (``MapPackDownloads/removeDamagedFiles(_:within:remove:)-swift.type.method``).
public struct MapPackCleanup: Equatable, Sendable {
    /// Removed (or already gone): the next look copies them afresh.
    public var removed: [URL] = []
    /// In the app's own folder and still there: try again.
    public var failed: [URL] = []
    /// In the system's download, not the app's to remove: only fetching
    /// the pack whole replaces them.
    public var notOwned: [URL] = []

    public init() {}

    /// Whether every damaged file the app may remove went.
    public var isComplete: Bool {
        failed.isEmpty
    }

    /// What a problem report adds, `nil` when nothing is left to say.
    var note: String? {
        var parts: [String] = []
        if !failed.isEmpty { parts.append("could not remove \(failed.count) damaged file(s), retry") }
        if !notOwned.isEmpty { parts.append("\(notOwned.count) damaged file(s) in the system's download, fetch whole") }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
}

/// Decision 1413 (App Store 1.0 B06/P03): whether a map pack's file is
/// whole and of its kind, beyond being there at the size `pack.json`
/// lists. A download cut short and padded to its size, zeroed by the
/// system, or overwritten is the same size as a good one; read, it gives a
/// ground with holes that a game is then played on and saved over. Each
/// kind of file the packs hold is checked by what its reader needs:
///
/// - `.json`, `.geojson`: parses, and its top level is an object or a list.
/// - `.pmtiles`: a PMTiles v3 header whose root directory, metadata, leaf
///   directories and tile data all lie inside the file, a root directory
///   that starts as its compression says, and a last tile that is not
///   zeros (``PMTilesArchive`` reads the same header).
/// - `.dat`: a grid in the heights file's form (``HeightGrid``: `TWHG`,
///   `TWLC`, `TWCV`, `TWLP`, `HKRL`, `STRL`): its row offsets in order and
///   filling the file, and its first, middle and last rows decoding to a
///   whole row each.
/// - `.bin` holding station names' audio (`ftyp` at its start): ISO media
///   boxes one after another to its very end.
/// - Anything else: not zeros at its start and end.
///
/// A file's answer is kept by its path, size and change date, so a pack
/// looked at again (each launch, each part) is read once.
public enum MapPackFileCheck {
    private final class Memory: @unchecked Sendable {
        let lock = NSLock()
        var answers: [String: (size: Int64, changed: Date?, problem: String?)] = [:]
    }

    private static let memory = Memory()

    /// Why the file at `url`, listed in `pack.json` as `name`, is not
    /// whole or not of its kind; `nil` when it is sound.
    public static func problem(name: String, at url: URL) -> String? {
        let path = url.standardizedFileURL.path
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        guard let size = (attributes?[.size] as? NSNumber)?.int64Value else { return "unreadable" }
        let changed = attributes?[.modificationDate] as? Date
        memory.lock.lock()
        let known = memory.answers[path]
        memory.lock.unlock()
        if let known, known.size == size, known.changed == changed { return known.problem }
        let found: String?
        if let data = try? Data(contentsOf: url, options: .alwaysMapped) {
            found = data.count == size ? problem(name: name, data: data) : "changed while read"
        } else {
            found = "unreadable"
        }
        memory.lock.lock()
        memory.answers[path] = (size, changed, found)
        memory.lock.unlock()
        return found
    }

    /// Forgets what was found of the file at `url` (removed, or to be
    /// looked at again).
    public static func forget(_ url: URL) {
        memory.lock.lock()
        memory.answers[url.standardizedFileURL.path] = nil
        memory.lock.unlock()
    }

    /// ``problem(name:at:)`` of a file's bytes `data`.
    public static func problem(name: String, data: Data) -> String? {
        guard !data.isEmpty else { return "empty" }
        let kind = (name as NSString).pathExtension.lowercased()
        let bytes = [UInt8](data.prefix(min(data.count, 64)))
        switch kind {
        case "json", "geojson":
            return jsonProblem(data)
        case "pmtiles":
            return pmtilesProblem(data)
        case "dat":
            return gridProblem(data)
        case "twx":
            return twxProblem(data)
        case "bin" where bytes.count >= 8 && bytes[4 ..< 8].elementsEqual("ftyp".utf8):
            return boxesProblem(data)
        default:
            return zerosProblem(data)
        }
    }

    /// Decision 1785: a Taiwan overlay container (decision 1573's `TWX1`):
    /// its header, the room its index takes, and its trailing SHA-256 of
    /// every byte before it. Its records are its reader's to check.
    private static func twxProblem(_ data: Data) -> String? {
        let count = data.count
        guard count >= TaiwanOverlaySpec.headerBytes + TaiwanOverlaySpec.checksumBytes else { return "bad twx header (cut short)" }
        guard count <= TaiwanOverlaySpec.maximumBytes else { return "bad twx size (over its limit)" }
        guard data.prefix(4).elementsEqual(TaiwanOverlaySpec.magic) else { return "bad twx header (no magic)" }
        guard little(data, 4, 2) == UInt64(TaiwanOverlaySpec.version) else { return "bad twx header (another version)" }
        guard TaiwanOverlayLayer(rawValue: data[data.startIndex + 6]) != nil else { return "bad twx header (unknown layer)" }
        guard data[data.startIndex + 7] == 0 else { return "bad twx header (flags)" }
        let chunks = little(data, 8, 4)
        let room = UInt64(count - TaiwanOverlaySpec.headerBytes - TaiwanOverlaySpec.checksumBytes)
        guard chunks <= room / UInt64(TaiwanOverlaySpec.indexEntryBytes) else { return "bad twx header (index runs past its end)" }
        let body = count - TaiwanOverlaySpec.checksumBytes
        guard TaiwanOverlayCrypto.sha256([UInt8](data.prefix(body))).elementsEqual(data.suffix(TaiwanOverlaySpec.checksumBytes)) else {
            return "bad twx checksum"
        }
        return nil
    }

    private static func jsonProblem(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return "not JSON (cut short or overwritten)" }
        guard object is [String: Any] || object is [Any] else { return "JSON whose top level is not an object or a list" }
        return nil
    }

    /// Whether the last up to 64 bytes of `data` (and its first, when
    /// `start`) are all zeros.
    private static func zeroed(_ data: Data, start: Bool) -> Bool {
        let tail = data.suffix(64)
        let head = start ? data.prefix(64) : Data()
        return tail.allSatisfy { $0 == 0 } && head.allSatisfy { $0 == 0 }
    }

    private static func zerosProblem(_ data: Data) -> String? {
        zeroed(data, start: true) ? "zeros where data should be" : nil
    }

    /// Little-endian unsigned number of `size` bytes at `offset` of `data`.
    private static func little(_ data: Data, _ offset: Int, _ size: Int) -> UInt64 {
        (0 ..< size).reduce(UInt64(0)) { $0 | UInt64(data[data.startIndex + offset + $1]) << (8 * UInt64($1)) }
    }

    private static func big(_ data: Data, _ offset: Int, _ size: Int) -> UInt64 {
        (0 ..< size).reduce(UInt64(0)) { $0 << 8 | UInt64(data[data.startIndex + offset + $1]) }
    }

    private static func pmtilesProblem(_ data: Data) -> String? {
        let count = UInt64(data.count)
        guard data.count >= 127, data.prefix(7).elementsEqual("PMTiles".utf8), data[data.startIndex + 7] == 3 else {
            return "no PMTiles v3 header"
        }
        let sections = [("root directory", 8), ("metadata", 24), ("leaf directories", 40), ("tile data", 56)]
        for (section, at) in sections {
            let offset = little(data, at, 8), length = little(data, at + 8, 8)
            guard offset <= count, length <= count - offset else { return "its \(section) runs past its end (cut short)" }
        }
        let rootOffset = little(data, 8, 8), rootLength = little(data, 16, 8)
        guard rootOffset >= 127, rootLength > 0, little(data, 64, 8) > 0 else { return "no root directory or no tiles" }
        let directoryCompression = data[data.startIndex + 97], tileCompression = data[data.startIndex + 98]
        guard directoryCompression <= 4, tileCompression <= 4 else { return "a compression PMTiles does not have" }
        if directoryCompression == 2 {
            // Decision 1428: gzip's two first bytes are read only when the
            // root directory has both, and both within the file (a root
            // directory of one byte, the file's last, was read one byte
            // past the end).
            guard rootLength >= 2, rootOffset <= count - 2 else {
                return "its root directory is shorter than a gzip header (cut short)"
            }
            let root = Int(rootOffset)
            guard data[data.startIndex + root] == 0x1F, data[data.startIndex + root + 1] == 0x8B else {
                return "its root directory is not gzip (overwritten)"
            }
        }
        return zeroed(data, start: false) ? "zeros where its last tile should be" : nil
    }

    /// The grids' kinds, as their readers take them (``HeightGrid``).
    private static let grids: [String: Int] = ["TWHG": 1, "TWLC": 1, "TWCV": 1, "TWLP": 1, "HKRL": 1, "STRL": 2]
    /// Decision 1463: the files of records, not grids, with their versions
    /// (``HKFootbridges``, ``HKSlopes``): their readers check the rest.
    private static let records: [String: Int] = ["HKFB": HKFootbridges.version, "HKSL": HKSlopes.version]

    private static func gridProblem(_ data: Data) -> String? {
        let magic = String(decoding: data.prefix(4), as: UTF8.self)
        if let version = records[magic] {
            guard data.count >= HKFootbridges.headerSize else { return "shorter than its header" }
            guard Int(little(data, 4, 2)) == version else { return "a \(magic) file of another version" }
            return zeroed(data, start: false) ? "zeros where its last records should be" : nil
        }
        let header = 4 + 2 + 2 + 8 * 3 + 4 * 2
        guard data.count >= header else { return "shorter than a grid's header" }
        guard let version = grids[magic] else {
            return magic.utf8.allSatisfy({ (0x30 ... 0x39).contains($0) || (0x41 ... 0x5A).contains($0) })
                ? zerosProblem(data) : "no grid header"
        }
        guard Int(little(data, 4, 2)) == version else { return "a \(magic) grid of another version" }
        let north = Double(bitPattern: little(data, 8, 8)), west = Double(bitPattern: little(data, 16, 8))
        let cell = Double(bitPattern: little(data, 24, 8))
        let rows = Int(little(data, 32, 4)), columns = Int(little(data, 36, 4))
        guard north.isFinite, west.isFinite, cell.isFinite, cell > 0, (1 ... 1 << 20).contains(rows), (1 ... 1 << 20).contains(columns) else {
            return "a grid header out of shape"
        }
        let start = header + 4 * (rows + 1)
        guard data.count >= start else { return "its row offsets run past its end (cut short)" }
        var offsets: [Int] = []
        offsets.reserveCapacity(rows + 1)
        for row in 0 ... rows {
            offsets.append(Int(little(data, header + 4 * row, 4)))
        }
        guard offsets.first == 0, zip(offsets, offsets.dropFirst()).allSatisfy({ $0 <= $1 }), offsets.last == data.count - start else {
            return "its rows are not in order or do not fill it"
        }
        for row in Set([0, rows / 2, rows - 1]).sorted() {
            guard decodesRow(data, from: start + offsets[row], to: start + offsets[row + 1], columns: columns) else {
                return "row \(row) does not decode (zeroed or overwritten)"
            }
        }
        return nil
    }

    /// Whether `data[from ..< to]` decodes to `columns` heights as
    /// ``HeightGrid`` reads a row: zigzag varint steps, `0, n` a run of `n`.
    private static func decodesRow(_ data: Data, from: Int, to end: Int, columns: Int) -> Bool {
        var index = from
        var decoded = 0
        var height = 0
        func varint() -> Int? {
            var value = 0, shift = 0
            while index < end, shift < 35 {
                let byte = data[data.startIndex + index]
                index += 1
                value |= Int(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        while index < end {
            guard let value = varint() else { return false }
            if value == 0 {
                guard let run = varint(), run > 0, decoded + run <= columns else { return false }
                decoded += run
            } else {
                height += (value >> 1) ^ -(value & 1)
                guard decoded < columns, Int(Int16.min) ... Int(Int16.max) ~= height else { return false }
                decoded += 1
            }
        }
        return decoded == columns
    }

    /// ISO base media boxes (`size`, `type`; size 1: a 64-bit size after)
    /// one after another to the file's very end, as concatenated audio
    /// clips are.
    private static func boxesProblem(_ data: Data) -> String? {
        var at = 0
        var boxes = 0
        while at < data.count {
            guard data.count - at >= 8 else { return "a box cut short at \(at)" }
            var size = big(data, at, 4)
            var head: UInt64 = 8
            let type = data[(data.startIndex + at + 4) ..< (data.startIndex + at + 8)]
            guard type.allSatisfy({ (0x20 ... 0x7E).contains($0) }) else { return "no box at \(at) (zeroed or overwritten)" }
            if size == 1 {
                guard data.count - at >= 16 else { return "a box cut short at \(at)" }
                size = big(data, at + 8, 8)
                head = 16
            }
            guard size >= head else { return "a box of no size at \(at) (zeroed or overwritten)" }
            guard size <= UInt64(data.count - at) else { return "a box at \(at) runs past its end (cut short)" }
            at += Int(size)
            boxes += 1
        }
        return boxes > 0 ? nil : "no boxes"
    }
}

/// Decision 776, later: how the download of a city's map pack stands, for
/// the settings' row and a problem report. The player is told only what
/// the game reads; why a download was not taken goes in the report.
public enum MapPackStatus: Equatable, Sendable {
    /// The app reads the pack it carries: it is not set up to download, or
    /// has not begun.
    case bundled
    /// The download was asked for and has not answered yet.
    case downloading
    /// The download was taken; the game reads it.
    case downloaded
    /// The download arrived and was not taken; the bundled pack is read.
    case refused(MapPackDownloads.Refusal)
    /// The download did not arrive (the error, described); the bundled
    /// pack is read.
    case failed(String)
    /// Decision 858: the app carries no pack of the city, the download on
    /// the device is not the one the app's `pack.json` lists, and the
    /// listed one did not come: the one on the device is read, and
    /// replaced when the listed one comes. MAP-PACK-UPDATE: the settings
    /// say a new version is out and offer to update it.
    case earlier
    /// MAP-PACK-MANAGE: the player removed the pack in the settings; it
    /// is not fetched again until they ask for it.
    case removed
    /// Decision 1118: the pack is not on the device and does not come by
    /// itself (``OverseasMap/downloadsOnDemand``); it is fetched once the
    /// player asks for its map (``MapPackDownloads/ask(_:)``).
    case notAsked
    /// Decision 2266: the pack is on the device, but today's copy budget
    /// (``MapPackCopyBudget``) did not hold all of it and there is no
    /// earlier copy to read: nothing is wrong with it, and it is copied
    /// once the budget starts over.
    case copyPaused

    /// Decision 2266: how a pack not taken because of `refusal` stands:
    /// refused, unless files were missing or old only for want of today's
    /// copy budget (`outOfCopyBudget`), which says nothing of the download.
    public static func notTaken(_ refusal: MapPackDownloads.Refusal, outOfCopyBudget: Bool) -> MapPackStatus {
        outOfCopyBudget ? .copyPaused : .refused(refusal)
    }

    /// Whether the download has not answered yet: not begun, or asked for.
    var isWaiting: Bool {
        self == .bundled || self == .downloading
    }

    /// Decision 1118: whether asking for the map fetches the pack
    /// (``MapPackDownloads/ask(_:)``): not asked for yet, or it did not
    /// come or was not taken (asked again at once rather than after the
    /// pause between tries; decision 2266: or waits for the copy budget).
    var canBeAsked: Bool {
        switch self {
        case .notAsked, .failed, .refused, .copyPaused: true
        case .bundled, .downloading, .downloaded, .earlier, .removed: false
        }
    }

    /// What the settings say of it, after the city's name; `carried` is
    /// whether the app carries the city's pack (decision 858: the app
    /// people install does not, so the map is there only once downloaded).
    /// Decision 1118: `percent` is how much of a download has come
    /// (``MapPackDownloads/percent(_:)``), said while it is downloading.
    /// Decision 1288: `queued`, whether it waits for another download to
    /// be done (``MapPackDownloads/isQueued(_:)-swift.type.method``).
    public func text(in language: DisplayLanguage, carried: Bool = true, percent: Int? = nil, queued: Bool = false) -> String {
        switch self {
        case .downloading:
            if queued { return language.text("Waiting to download", "排隊等待下載") }
            if let percent { return language.text("Downloading \(percent)%", "下載中 \(percent)%") }
            return language.text("Downloading", "下載中")
        case .downloaded: return language.text("Downloaded", "已下載")
        // MAP-PACK-UPDATE (the owner, 2026-12-03: a new version sometimes
        // came only after removing the map and downloading it again).
        case .earlier: return language.text("Update available", "有新版")
        case .removed: return language.text("Removed", "已刪除")
        case .notAsked: return language.text("Not downloaded", "尚未下載")
        case .copyPaused where !carried: return language.text("Paused until tomorrow", "暫停，明天繼續")
        // Decision 2580: there is no room for it.
        case let .failed(error) where !carried && MapPackTrouble(failure: error)?.isInsufficientStorage == true:
            return language.text("Not enough storage", "儲存空間不足")
        // Decision 1288: a download that stopped, said so rather than
        // "Not downloaded", beside its Try Again.
        case let .failed(error) where !carried && MapPackTrouble(failure: error) != nil:
            return language.text("Download stopped", "下載停住了")
        // Decision 1331: it came and cannot be used; not "Not downloaded",
        // beside its Download Again.
        case .refused where !carried:
            return language.text("Couldn't use the download", "下載的資料無法使用")
        case .bundled, .refused, .failed, .copyPaused:
            return carried ? language.text("Built-in data", "使用內建資料") : language.text("Not downloaded", "尚未下載")
        }
    }

    /// What a problem report says of it, in the words of the app's log.
    public var reportText: String {
        switch self {
        case .bundled: "bundled"
        case .downloading: "downloading"
        case .downloaded: "used"
        case .earlier: "used: not the version the app lists"
        case let .refused(refusal): "not used: \(refusal)"
        case let .failed(error): "not fetched: \(error.prefix(600))"
        case .removed: "removed by the player"
        case .notAsked: "not asked for yet"
        case .copyPaused: "not copied yet: today's copy budget is used up"
        }
    }
}

extension OverseasMap {
    /// Decision 858: whether the app carries the city's map pack whole
    /// (``MapPack/bundled(_:)``): the Debug app does, the app people
    /// install does not.
    public var isCarried: Bool {
        MapPack.bundled(self) != nil
    }

    /// Decision 858: what the map picker says under a city's row, and what
    /// a save on its map says when opened, while its map pack is not on
    /// the device: still downloading, or not reached.
    ///
    /// Decision 1118: `percent` is how much of the download has come
    /// (``MapPackDownloads/percent(_:)``), `megabytes` how large the pack
    /// is (``downloadMegabytes``), said of one that waits for the player
    /// to ask for it. Decision 1331: `queued`, whether its download waits
    /// for another map's to be done. Decision 1426: only the picker has a
    /// tappable retry. A save's status message has no action.
    public func notDownloadedText(
        _ status: MapPackStatus, in language: DisplayLanguage, percent: Int? = nil, megabytes: Int? = nil,
        queued: Bool = false, canTap: Bool = false
    ) -> String {
        // JAPAN-MAP-NAME: the map's name as the map picker says it (Japan's).
        let name = pickerName(in: language)
        switch status {
        case .downloading where queued:
            return language.text(
                "The map of \(name) is waiting for another map to finish downloading. You can play here once it has downloaded.",
                "\(name)的地圖排在其他地圖後面下載，下載完就可以玩。"
            )
        case .downloading, .downloaded, .earlier:
            if status == .downloading, let percent {
                return language.text(
                    "The map of \(name) is downloading (\(percent)%). You can play here once it has.",
                    "\(name)的地圖下載中（\(percent)%），下載完就可以玩。"
                )
            }
            return language.text(
                "The map of \(name) is downloading. You can play here once it has.",
                "\(name)的地圖下載中，下載完就可以玩。"
            )
        case .notAsked:
            if let megabytes {
                return language.text(
                    "The map of \(name) is not on this device yet (about \(megabytes) MB). Tap here to download it.",
                    "\(name)的地圖還沒下載（約 \(megabytes) MB）。點這裡開始下載。"
                )
            }
            return language.text(
                "The map of \(name) is not on this device yet. Tap here to download it.",
                "\(name)的地圖還沒下載。點這裡開始下載。"
            )
        // Decision 2580: connecting does not help where there is no room.
        case let .failed(error) where MapPackTrouble(failure: error)?.isInsufficientStorage == true:
            if let megabytes = MapPackTrouble(failure: error)?.megabytesToFree {
                return language.text(
                    "There is not enough storage on this device for the map of \(name). Free up about \(megabytes) MB, then try again.",
                    "這台裝置的儲存空間不足，放不下\(name)的地圖。請先清出約 \(megabytes) MB，再試一次。"
                )
            }
            return language.text(
                "There is not enough storage on this device for the map of \(name). Free up some space, then try again.",
                "這台裝置的儲存空間不足，放不下\(name)的地圖。請先清出一些空間，再試一次。"
            )
        case .failed where canTap: return language.text(
            "The map of \(name) failed to download. Tap here to try again.",
            "\(name)的地圖下載失敗。點這裡再試一次。"
        )
        case .refused where canTap: return language.text(
            "The downloaded map of \(name) could not be used. Tap here to try again. Your saves are safe.",
            "\(name)的地圖下載後無法使用。點這裡再試一次。存檔都會留著。"
        )
        // Decision 1288: one that stopped is tried again in the settings.
        case let .failed(error) where MapPackTrouble(failure: error) != nil: return language.text(
            "The map of \(name) stopped downloading. Tap Try Again for it in Settings.",
            "\(name)的地圖下載停住了，請到設定按「再試一次」。"
        )
        // Decision 1331: it came and could not be used; it is not fetched
        // again by itself (it was said to be).
        case .refused: return language.text(
            "The downloaded map of \(name) could not be used. Tap Download Again for it in Settings. Your saves on it are kept.",
            "\(name)的地圖下載後無法使用，請到設定按「重新下載」。這張地圖上的存檔都會留著。"
        )
        // Decision 2266: it came, and waits for tomorrow's copy budget.
        case .copyPaused: return language.text(
            "Today's map copy limit is reached, so the map of \(name) can't be used yet. Try again tomorrow. Your saves on it are kept.",
            "今日地圖複製額度已達上限，\(name)的地圖還不能用，請明天再試。這張地圖上的存檔都會留著。"
        )
        case .bundled, .failed: return language.text(
            "The map of \(name) has not downloaded yet. It downloads by itself once this device is online.",
            "\(name)的地圖還沒下載。連上網路後會自動下載。"
        )
        case .removed: return language.text(
            "You removed the map of \(name). Download it again in Settings to play here.",
            "你刪除了\(name)的地圖。到設定重新下載就可以玩。"
        )
        }
    }

    /// Decision 1331: what opening a save on the city's map, or starting a
    /// game on it, says while its map pack on the device cannot be read.
    public func unreadableText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "The map of \(name) on this device is damaged. Tap Download Again for it in Settings. Your saves on it are kept and open once it is downloaded.",
            "這台裝置上的\(name)地圖資料損壞了，請到設定按「重新下載」。這張地圖上的存檔都會留著，下載完就能再開。"
        )
    }

    /// Decision 1341: what the start screen says of a save on the city's
    /// map when the map pack on the device is an earlier version, whose
    /// map does not reach as far as the save's.
    public func outdatedText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "This game needs a newer map of \(name) than the one on this device. Tap Update for it in Settings. Your saves on it are kept and open once it is updated.",
            "這局需要比這台裝置上更新的\(name)地圖，請到設定按「更新」。這張地圖上的存檔都會留著，更新完就能再開。"
        )
    }

    /// Decision 1331: what a game on the city's map says while some of the
    /// prefectures it reaches are still downloading.
    public func partsStillComingText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "Some prefectures of \(name) are still downloading. Their land fills in once they arrive.",
            "\(name)還有幾個縣在下載中，下載完那裡的地面就會出現。"
        )
    }

    /// Decision 1331: what Save Game says in a game found unplayable once
    /// the map data was read (``GameLauncher/unplayableGame``).
    public func notSavedText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "The map of \(name) is not ready, so this game is not saved. Your saves stay as they were.",
            "\(name)的地圖還沒準備好，這局不會存檔，原本的存檔都會留著。"
        )
    }

    /// Decision 1331: what a game held for want of its map says once the
    /// map has downloaded: it opens again from the start screen.
    public func downloadedReopenText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "The map of \(name) has downloaded. Go back to the start screen and tap Continue to play.",
            "\(name)的地圖下載好了，請回到開始畫面按「繼續」開始玩。"
        )
    }

    /// MAP-PACK-99: what the start screen says once the map pack it said
    /// was downloading has been read.
    public func downloadedText(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text(
            "The map of \(name) has downloaded. You can play here now.",
            "\(name)的地圖下載好了，現在可以玩。"
        )
    }

    /// Decision 1118: ``notDownloadedText(_:in:percent:megabytes:)`` of
    /// the city's download as it stands now.
    public func notDownloadedText(in language: DisplayLanguage) -> String {
        notDownloadedText(
            MapPackDownloads.status(self), in: language, percent: MapPackDownloads.percent(self), megabytes: downloadMegabytes,
            queued: MapPackDownloads.isQueued(self)
        )
    }

    /// Decision 1118: whether the city's map pack is downloaded only once
    /// the player asks for its map, rather than with the app's
    /// installation (`RailwayGameApp/AssetPacks/<folder>.json`'s
    /// `downloadPolicy`, `onDemand` or `prefetch`): Japan's, some 210 MB
    /// that a player who never flies there need not carry. Hong Kong's and
    /// Rovaniemi's, 14 MB each, come with the app as before: Rovaniemi is
    /// open from the start and Hong Kong is the first flight.
    public var downloadsOnDemand: Bool {
        switch self {
        case .hongKong, .rovaniemi: false
        // Decision 1262: Kansai's too, once it is open.
        case .fukuoka, .kansai, .tokyo: true
        }
    }

    /// Decision 1118: how large the city's initial map pack download is, in
    /// megabytes (a million bytes, as the system's settings count), by the
    /// app's own copy of its `pack.json`; `nil` in an app without it.
    /// Decision 1229: for a multi-part map (``supportsPartDownloads``), this
    /// is the base pack's size (``baseDownloadMegabytes``), since optional
    /// prefecture parts download separately on demand.
    public var downloadMegabytes: Int? {
        supportsPartDownloads ? baseDownloadMegabytes : MapPack.carriedManifest(self).flatMap(MapPackDownloads.megabytes(listedIn:))
    }

    /// Decision 1229: whether this city's map has optional prefecture/region
    /// part packs that download and can be removed independently of its base.
    public var supportsPartDownloads: Bool {
        !partFolders.isEmpty
    }

    /// Decision 1229: the optional prefecture/region parts of this city's map,
    /// in ``partFolders`` order.
    public var parts: [MapPackPart] {
        partFolders.map { MapPackPart(city: self, folder: $0) }
    }

    /// Decision 1229: how large the base pack (without optional part folders)
    /// is in megabytes by the app's own `pack.json`; `nil` in an app without it.
    public var baseDownloadMegabytes: Int? {
        MapPack.carriedManifest(self).flatMap(MapPackDownloads.baseMegabytes(listedIn:))
    }

    /// Decision 1229: how large the optional part `folder` is in megabytes by
    /// the app's own `pack.json`; `nil` if unavailable or unknown.
    public func partDownloadMegabytes(_ folder: String) -> Int? {
        MapPack.carriedManifest(self).flatMap { MapPackDownloads.partMegabytes(folder, listedIn: $0) }
    }

    /// Decision 776, later: the name of the settings' row of the city's
    /// map pack ("Hong Kong Map"); JAPAN-MAP-NAME: the map's name as the
    /// map picker says it ("Japan Map", not Fukuoka's: its pack holds
    /// every prefecture of the map, ``mapPackPlaces(in:)``).
    public func mapPackTitle(in language: DisplayLanguage) -> String {
        let name = pickerName(in: language)
        return language.text("\(name) Map", "\(name)地圖")
    }

    /// Decision 776: the ID of the city's asset pack on App Store Connect
    /// (`RailwayGameApp/AssetPacks/<folder>.json`'s `assetPackID`).
    public var assetPackID: String {
        "mappack-\(packFolder)"
    }

    /// Decision 991: the folders beside the city's own (`MapPacks/<folder>`)
    /// that hold the parts of its map downloaded apart, each its own asset
    /// pack (`mappack-<folder>`): Japan's map is cut along the prefectures'
    /// borders, Fukuoka's own folder holding Fukuoka Prefecture's tiles
    /// and everything the map shares (its railways, heights, water and
    /// people), Saga's, Kumamoto's, (decision 997) Nagasaki's,
    /// (decision 1070) Kagoshima's, (decision 1115) Yamaguchi's and
    /// (decision 1128) Oita's and Miyazaki's theirs. A part's files are listed
    /// in the city's `pack.json` by their folder and name
    /// (`fukuoka-kumamoto/basemap.pmtiles`).
    public var partFolders: [String] {
        switch self {
        case .hongKong, .rovaniemi: []
        // Decision 997: Nagasaki's, the fourth prefecture; decision 1070:
        // Kagoshima's, the fifth; decision 1115: Yamaguchi's, the sixth;
        // decision 1128: Oita's and Miyazaki's, the seventh and eighth.
        case .fukuoka: ["fukuoka-saga", "fukuoka-kumamoto", "fukuoka-nagasaki", "fukuoka-kagoshima", "fukuoka-yamaguchi", "fukuoka-oita", "fukuoka-miyazaki"]
        // Decision 1262: Kansai's map, cut the same way: Osaka
        // Prefecture's tiles and everything the map shares in its own
        // folder, the other five prefectures' in theirs
        // (`tools/kansai-map/kansai_packs.json`).
        case .kansai: ["kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"]
        // Decision 1855: Tokyo's, in the order of
        // `tools/tokyo-map/tokyo_packs.json`: Tokyo Prefecture's tiles and
        // everything the map shares in its own folder.
        case .tokyo: ["tokyo-kanagawa", "tokyo-saitama", "tokyo-chiba"]
        }
    }

    /// Decision 991: the IDs of every asset pack the city's map is in, its
    /// own first; the map is read once all of them are on the device.
    public var assetPackIDs: [String] {
        [assetPackID] + partFolders.map { "mappack-\($0)" }
    }

    /// Decision 991: where the file `name` of the city's pack (its name in
    /// `pack.json`) lies in the downloaded assets: in the city's folder, or
    /// in a part's (``partFolders``) for a name with a folder in it.
    public func assetPackPath(of name: String) -> String {
        name.contains("/") ? "MapPacks/\(name)" : "\(assetPackFolderPath)/\(name)"
    }

    /// Decision 776: where the city's `pack.json` lies in the downloaded
    /// assets (the asset pack holds `MapPacks/<folder>`, as the bundle does).
    public var assetPackManifestPath: String {
        "\(assetPackFolderPath)/pack.json"
    }

    /// Decision 819: the city's folder in the downloaded assets; each file
    /// of its pack is asked for as `<this>/<its name in pack.json>`.
    public var assetPackFolderPath: String {
        "MapPacks/\(packFolder)"
    }
}

extension MapPack {
    /// Decision 776: the pack the game reads for `city`: the downloaded one
    /// when ``MapPackDownloads`` took one, the bundled one otherwise.
    public static func current(_ city: OverseasMap) -> MapPack? {
        MapPackDownloads.pack(city) ?? bundled(city)
    }

    /// REVIEW-L27 P3-1 (MAP-PACK-ONCE): the open cities' packs as they are
    /// now (each ``current(_:)``), asked again at every read rather than
    /// kept from the first one.
    public static func currentOpen() -> [MapPack] {
        OverseasMap.allCases.compactMap { OverseasMaps.open.contains($0) ? current($0) : nil }
    }
}

// MAP-PACK-MANAGE: the player keeps the map packs on the device or removes
// them, in the settings (the coordinator's plan for opening Fukuoka: a pack
// is some 4–14 MB, and a player who never flies to a city need not keep
// it). Only what the player chose is kept here, in the app's preferences;
// the saves on a removed map stay as they are and open again once it is
// downloaded (decision 858 already stops a save whose map is not there).

/// MAP-PACK-MANAGE: which map packs the player removed, and what the
/// settings offer for each.
public enum MapPackChoices {
    /// The preferences key the removed cities are kept under.
    public static let key = "mapPacks.removed"

    /// The cities whose packs the player removed, as kept in `defaults`.
    public static func removed(in defaults: UserDefaults = .standard) -> Set<OverseasMap> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(OverseasMap.init(rawValue:)))
    }

    /// Keeps that the player removed `city`'s pack, or (`removed` false)
    /// wants it again.
    public static func set(_ city: OverseasMap, removed: Bool, in defaults: UserDefaults = .standard) {
        var cities = Self.removed(in: defaults)
        if removed { cities.insert(city) } else { cities.remove(city) }
        defaults.set(cities.map(\.rawValue).sorted(), forKey: key)
    }

    /// Decision 1118: the preferences key of the cities whose packs the
    /// player asked for (``OverseasMap/downloadsOnDemand``).
    public static let wantedKey = "mapPacks.wanted"

    /// Decision 1118: the cities whose packs, downloaded only at the
    /// player's word, the player asked for (or had on the device already):
    /// each is fetched at launch as a pack that comes with the app is, so
    /// a download cut short goes on and a new version of it is fetched.
    public static func wanted(in defaults: UserDefaults = .standard) -> Set<OverseasMap> {
        Set((defaults.stringArray(forKey: wantedKey) ?? []).compactMap(OverseasMap.init(rawValue:)))
    }

    /// Keeps that the player asked for `city`'s pack, or (`wanted` false,
    /// when they remove it) no longer does.
    public static func set(_ city: OverseasMap, wanted: Bool, in defaults: UserDefaults = .standard) {
        var cities = Self.wanted(in: defaults)
        if wanted { cities.insert(city) } else { cities.remove(city) }
        defaults.set(cities.map(\.rawValue).sorted(), forKey: wantedKey)
    }

    /// Decision 1229: the preferences key of optional part folders the player
    /// explicitly removed in Settings.
    public static let removedPartsKey = "mapPacks.removedParts"

    /// Decision 1229: the optional part folders (`fukuoka-saga`, etc.) the
    /// player explicitly removed, kept in `defaults`.
    public static func removedParts(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: removedPartsKey) ?? [])
    }

    /// Decision 1229: marks optional part `folder` as removed (or not) in
    /// `defaults`.
    public static func setPart(_ folder: String, removed: Bool, in defaults: UserDefaults = .standard) {
        var folders = Self.removedParts(in: defaults)
        if removed { folders.insert(folder) } else { folders.remove(folder) }
        defaults.set(folders.sorted(), forKey: removedPartsKey)
    }

    /// Decision 1229: marks `part` as removed (or not) in `defaults`.
    public static func set(_ part: MapPackPart, removed: Bool, in defaults: UserDefaults = .standard) {
        setPart(part.folder, removed: removed, in: defaults)
    }

    /// Decision 1229: the preferences key of optional part folders the player
    /// asked for or already had on the device.
    public static let wantedPartsKey = "mapPacks.wantedParts"

    /// Decision 1229: the optional part folders (`fukuoka-saga`, etc.) the
    /// player asked for (or already had locally before Phase 2), kept in
    /// `defaults`.
    public static func wantedParts(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: wantedPartsKey) ?? [])
    }

    /// Decision 1229: marks optional part `folder` as wanted (or not) in
    /// `defaults`.
    public static func setPart(_ folder: String, wanted: Bool, in defaults: UserDefaults = .standard) {
        var folders = Self.wantedParts(in: defaults)
        if wanted { folders.insert(folder) } else { folders.remove(folder) }
        defaults.set(folders.sorted(), forKey: wantedPartsKey)
    }

    /// Decision 1229: marks `part` as wanted (or not) in `defaults`.
    public static func set(_ part: MapPackPart, wanted: Bool, in defaults: UserDefaults = .standard) {
        setPart(part.folder, wanted: wanted, in: defaults)
    }

    /// Decision 1118: what the app does at launch with the pack of a city
    /// downloaded only at the player's word.
    public enum LaunchStep: Equatable, Sendable {
        /// It is on the device, whole and the one the app lists: read it.
        case read
        /// Fetch it: the player asked for it before, or a version of it is
        /// on the device (a player who had it before it was on demand).
        case fetch
        /// Leave it until the player asks.
        case wait
    }

    /// Decision 1118: the launch step for a pack downloaded only at the
    /// player's word: `refusal` is why what is on the device was not taken
    /// (`nil` when it was), `wanted` whether the player asked for it
    /// before, `onDevice` whether the system says some of it is there.
    public static func launchStep(refusal: MapPackDownloads.Refusal?, wanted: Bool, onDevice: Bool) -> LaunchStep {
        guard let refusal else { return .read }
        if wanted || onDevice { return .fetch }
        // Something of it was found, of another version or not whole.
        return refusal == .noManifest ? .wait : .fetch
    }

    /// What the settings' row of a city's pack offers.
    public enum Offer: Equatable, Sendable {
        /// Nothing: the app carries the pack (the Debug app), or its
        /// download has not answered.
        case none
        /// Remove it from the device.
        case remove
        /// Remove it, but not now: a game on its map is open.
        case inUse
        /// Download it again: the player removed it, or it did not come.
        case download
        /// Decision 1118: download it for the first time: it comes only at
        /// the player's word.
        case get
        /// MAP-PACK-UPDATE: fetch the new version of the one read (the
        /// download on the device is not the one the app lists); removing
        /// it is offered beside, when no game on its map is open.
        case update
        /// Decision 1288: stop waiting for its turn (one the player asked for).
        case cancel
        /// Decision 1288: ask for it again: its download stopped
        /// (``MapPackTrouble``), or (decision 2266) waits for the copy budget.
        case retry
    }

    /// What the row of `city` offers, its pack standing as `status`;
    /// `carried` whether the app carries it, `playing` whether the open
    /// game is on its map.
    /// Decision 1288: `queued`, whether its download waits for its turn
    /// (only one the player asked for can be taken out of the line).
    /// Decision 1331: one the player asked for can be cancelled while it
    /// downloads too, so a download that hangs no longer has the player
    /// close the app (`queued` then only changes the row's note).
    public static func offer(_ city: OverseasMap, status: MapPackStatus, carried: Bool, playing: Bool, queued: Bool = false) -> Offer {
        if carried { return .none }
        switch status {
        case .downloaded: return playing ? .inUse : .remove
        case .earlier: return .update
        case .downloading where city.downloadsOnDemand: return .cancel
        case let .failed(error) where MapPackTrouble(failure: error) != nil: return .retry
        case .copyPaused: return .retry
        case .removed, .failed, .refused: return .download
        case .notAsked: return .get
        case .bundled, .downloading: return .none
        }
    }

    /// The button's name for `offer`.
    public static func buttonTitle(_ offer: Offer, in language: DisplayLanguage) -> String? {
        switch offer {
        case .none: nil
        case .remove, .inUse: language.text("Remove Map Data", "刪除地圖資料")
        case .download: language.text("Download Again", "重新下載")
        case .get: language.text("Download", "下載")
        case .update: language.text("Update", "更新")
        case .cancel: language.text("Cancel Download", "取消下載")
        case .retry: language.text("Try Again", "再試一次")
        }
    }

    /// Decision 1812 (P1-D): subtle, non-blocking Settings hint shown only
    /// after a pack was updated or redownloaded in this launch (never on clean
    /// first-time downloads).
    public static func updatedReopenNote(in language: DisplayLanguage) -> String {
        language.text(
            "Updated. Reopen the game if the map does not refresh.",
            "已更新；若未立即生效，重新開啟遊戲即可完整套用。"
        )
    }

    /// What the row says under the city's name for `offer`, if anything.
    ///
    /// Decision 1118: of a pack that waits for the player's word, how
    /// large it is (`megabytes`) and that asking for its map fetches it
    /// too. MAP-PACK-UPDATE: `updateStillEarlier` is whether the player
    /// already tapped Update and the server still offered an earlier
    /// version (e.g. still processing or in review).
    /// Decision 1331: `queued`, whether a download the player can cancel
    /// waits for its turn (one downloading now has no note).
    /// Decision 1812: `refreshed`, whether this pack was updated or
    /// redownloaded in this launch.
    public static func note(
        _ offer: Offer, _ city: OverseasMap, in language: DisplayLanguage,
        megabytes: Int? = nil, updateStillEarlier: Bool = false, queued: Bool = true,
        refreshed: Bool = false
    ) -> String? {
        switch offer {
        case .inUse: return language.text("Close the game on this map to remove it.", "要先離開這張地圖上的遊戲才能刪除。")
        case .remove: return refreshed ? updatedReopenNote(in: language) : nil
        case .get:
            guard let megabytes else {
                return language.text(
                    "It also downloads when its flights open or you pick this map for a new game.",
                    "開航或在新遊戲選這張地圖時也會自動下載。"
                )
            }
            return language.text(
                "About \(megabytes) MB. It also downloads when its flights open or you pick this map for a new game.",
                "約 \(megabytes) MB。開航或在新遊戲選這張地圖時也會自動下載。"
            )
        case .update:
            if updateStillEarlier {
                return language.text(
                    "The server is still offering the previous version. The new one may still be processing or in review; please try again later.",
                    "伺服器目前仍提供舊版，新版可能仍在處理或審核中，請稍後再試。"
                )
            }
            return language.text(
                "A newer version of this map is out. Tap Update to download it.",
                "這張地圖有新版，按「更新」下載。"
            )
        case .cancel: return queued ? queuedNote(in: language) : nil
        case .none, .download, .retry: return nil
        }
    }

    /// Decision 1331: what the row says when removing the map did not
    /// all go (``MapPackDownloads/removalFailed(_:)-swift.type.method``).
    public static func removalFailedNote(_ city: OverseasMap, in language: DisplayLanguage) -> String {
        removalFailedNote(named: city.pickerName(in: language), in: language)
    }

    /// Decision 1331: what a prefecture's row says when removing it failed.
    public static func removalFailedNote(_ part: MapPackPart, in language: DisplayLanguage) -> String {
        removalFailedNote(named: part.city.partTitle(part.folder, in: language), in: language)
    }

    private static func removalFailedNote(named name: String, in language: DisplayLanguage) -> String {
        language.text(
            "Some of the map of \(name) could not be removed. Try again later.",
            "\(name)的地圖有一部分沒刪掉，請稍後再試。"
        )
    }

    /// Decision 1288: what the row of a download waiting for its turn says.
    public static func queuedNote(in language: DisplayLanguage) -> String {
        language.text(
            "Starts once the map downloading now has finished.",
            "等目前這張地圖下載完就會開始。"
        )
    }

    /// Decision 2266: why `city`'s row says the rest waits until tomorrow, if
    /// it does: today's copy budget is used up, or its download was fetched
    /// whole as often as a day allows.
    public static func pauseNote(_ city: OverseasMap, status: MapPackStatus, in language: DisplayLanguage) -> String? {
        pauseNote(
            status: status, copyBudgetExceeded: MapPackDownloads.isCopyBudgetExceeded(city),
            retryLimitReached: MapPackDownloads.isRetryLimitReached(city), in: language
        )
    }

    /// Decision 2266: ``pauseNote(_:status:in:)-swift.type.method`` of a prefecture's row.
    public static func pauseNote(_ part: MapPackPart, status: MapPackStatus, in language: DisplayLanguage) -> String? {
        pauseNote(
            status: status, copyBudgetExceeded: MapPackDownloads.isCopyBudgetExceeded(part),
            retryLimitReached: MapPackDownloads.isRetryLimitReached(part), in: language
        )
    }

    /// Never beside a download under way: "Downloading" and "try again
    /// tomorrow" stood on one row (0.8.0 (182)).
    static func pauseNote(
        status: MapPackStatus, copyBudgetExceeded: Bool, retryLimitReached: Bool, in language: DisplayLanguage
    ) -> String? {
        if status == .downloading { return nil }
        if status == .copyPaused || copyBudgetExceeded { return MapPackCopyBudget.dailyCopyLimitNote(in: language) }
        return retryLimitReached ? MapPackCopyBudget.exhaustedNote(in: language) : nil
    }

    /// MAP-PACK-UPDATE: how many times in a row the app asks for the new
    /// version of a pack while it reads an earlier one (some 10 minutes,
    /// the pauses between tries growing from 15 seconds), before it waits
    /// for the app to come back to the foreground: a new version uploaded
    /// with the build may still be processing when the build is installed
    /// (DEBUG-138).
    public static let triesWhileEarlier = 6

    /// MAP-PACK-UPDATE: the least time between two looks for a new version
    /// when the app comes back to the foreground.
    public static let lookAgainSeconds: TimeInterval = 600

    /// MAP-PACK-UPDATE: whether the app, back in the foreground at `now`,
    /// asks again for the new version of a pack standing as `status`, it
    /// having last asked at `lastLook` (`nil`: not since the launch): only
    /// of one read from an earlier version (decision 2266: or one that waits
    /// for the copy budget, which may have started over), and not more often
    /// than ``lookAgainSeconds``.
    public static func looksAgain(_ status: MapPackStatus, lastLook: Date?, now: Date) -> Bool {
        guard status == .earlier || status == .copyPaused else { return false }
        guard let lastLook else { return true }
        return now.timeIntervalSince(lastLook) >= lookAgainSeconds
    }

    /// The question before `city`'s pack is removed.
    public static func confirmation(_ city: OverseasMap, in language: DisplayLanguage) -> String {
        let name = city.pickerName(in: language)
        return language.text(
            "Remove the map of \(name) from this device? Your saves on it are kept and open again once you download it.",
            "要從這台裝置刪除\(name)的地圖嗎？這張地圖上的存檔會留著，重新下載後就能再開。"
        )
    }

    // MARK: - Decision 1229: per-part Settings offers & prompts

    /// Decision 1229: what the settings row of `part` offers.
    /// Decision 1288: a prefecture waiting for its turn can always be taken
    /// out of the line (each comes only at the player's word). Decision
    /// 1331: and one downloading now can be cancelled.
    public static func offer(_ part: MapPackPart, status: MapPackStatus, carried: Bool, playing: Bool, queued: Bool = false) -> Offer {
        if !carried, status == .downloading { return .cancel }
        return offer(part.city, status: status, carried: carried, playing: playing)
    }

    /// Decision 1229 & 1812: what the row of `part` says under its name for
    /// `offer`, if anything.
    public static func note(
        _ offer: Offer, _ part: MapPackPart, in language: DisplayLanguage,
        megabytes: Int? = nil, updateStillEarlier: Bool = false, queued: Bool = true,
        refreshed: Bool = false
    ) -> String? {
        switch offer {
        case .inUse:
            return language.text("Close the game on this map to remove it.", "要先離開這張地圖上的遊戲才能刪除。")
        case .remove:
            return refreshed ? updatedReopenNote(in: language) : nil
        case .get:
            guard let megabytes else {
                return language.text(
                    "Downloads automatically when you start or expand into this prefecture.",
                    "在這個縣開局或擴建進入時會自動下載。"
                )
            }
            return language.text(
                "About \(megabytes) MB. Downloads automatically when you start or expand into this prefecture.",
                "約 \(megabytes) MB。在這個縣開局或擴建進入時會自動下載。"
            )
        case .update:
            if updateStillEarlier {
                return language.text(
                    "The server is still offering the previous version. The new one may still be processing or in review; please try again later.",
                    "伺服器目前仍提供舊版，新版可能仍在處理或審核中，請稍後再試。"
                )
            }
            return language.text(
                "A newer version of this prefecture pack is out. Tap Update to download it.",
                "這個縣的地圖包有新版，按「更新」下載。"
            )
        case .cancel:
            return queued ? queuedNote(in: language) : nil
        case .none, .download, .retry:
            return nil
        }
    }

    /// Decision 1229: confirmation prompt before removing a single optional
    /// prefecture pack `part`.
    public static func confirmation(_ part: MapPackPart, in language: DisplayLanguage) -> String {
        let name = part.city.partTitle(part.folder, in: language)
        return language.text(
            "Remove the map data for \(name) from this device? Un-downloaded prefectures still play on bare terrain and can be downloaded again anytime.",
            "要從這台裝置刪除「\(name)」的地圖資料嗎？未下載的縣仍會顯示基本地形，隨時都能重新下載。"
        )
    }

    /// Decision 1229: bulk action title to download every optional prefecture
    /// pack of a multi-part map.
    public static func downloadAllPartsTitle(in language: DisplayLanguage) -> String {
        language.text("Download All Prefectures", "下載全部縣市")
    }

    /// Decision 1229: bulk action title to remove all downloaded optional
    /// prefecture packs while keeping the base map.
    public static func removeAllPartsTitle(in language: DisplayLanguage) -> String {
        language.text("Remove Optional Prefectures", "刪除選用縣市")
    }

    /// Decision 1229: confirmation prompt before removing all optional
    /// prefecture packs of `city`.
    public static func removeAllPartsConfirmation(_ city: OverseasMap, in language: DisplayLanguage) -> String {
        let name = city.pickerName(in: language)
        return language.text(
            "Remove all optional prefecture packs of \(name)? The base map stays on this device, and any prefecture can be downloaded again anytime.",
            "要刪除\(name)所有選用縣市的地圖包嗎？基礎地圖會留著，各縣隨時都能重新下載。"
        )
    }

    /// Decision 1229: collapsible section row title for optional prefecture
    /// packs in Settings.
    public static func prefecturePacksTitle(downloaded: Int, total: Int, in language: DisplayLanguage) -> String {
        language.text(
            "Prefecture Packs (\(downloaded)/\(total))",
            "各縣地圖包（\(downloaded)/\(total)）"
        )
    }
}
