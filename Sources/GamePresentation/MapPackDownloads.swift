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
        var asker: (@Sendable (OverseasMap) -> Void)?
        var changes = 0
        var changesRead = 0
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
    @discardableResult
    public static func use(_ city: OverseasMap, locators: [Locator], expected: Data?) -> Refusal? {
        let found = inspect(city, locators: locators, expected: expected)
        store.lock.lock()
        defer { store.lock.unlock() }
        switch found {
        case let .success(pack):
            store.packs[city] = pack
            store.clues[city] = nil
            store.changes += 1
            return nil
        case let .failure(refused):
            store.clues[city] = refused.clue
            return refused.refusal
        }
    }

    /// Forgets the download of `city`; the bundled pack is read again.
    public static func forget(_ city: OverseasMap) {
        store.lock.lock()
        defer { store.lock.unlock() }
        if store.packs.removeValue(forKey: city) != nil { store.changes += 1 }
        store.statuses[city] = nil
        store.clues[city] = nil
        store.ways[city] = nil
        store.absent.remove(city)
        store.percents[city] = nil
        store.updateStillEarlier.remove(city)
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
        if status != .downloading && status != .earlier { store.updateStillEarlier.remove(city) }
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
    public static func report(of cities: Set<OverseasMap> = OverseasMaps.open) -> String? {
        let parts = OverseasMap.allCases.filter(cities.contains).map { city -> String in
            let line = "\(city.assetPackID) \(status(city).reportText)"
            switch status(city) {
            case .refused: if let clue = clue(city) { return "\(line) (\(clue))" }
            case .downloaded: if let way = way(city) { return "\(line) (\(way))" }
            case .earlier:
                if let way = way(city) { return "\(line) (\(way))" }
                if updateStillEarlier(city) { return "\(line) (server still gave an earlier version after update)" }
            default: break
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
    }

    /// ``check(_:root:bundled:)`` with each file looked for by `locators`
    /// in turn: the pack it would read, or why not with what was seen.
    private static func inspect(_ city: OverseasMap, locators: [Locator], expected: Data?) -> Result<MapPack, Refused> {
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
            return .failure(Refused(refusal: .noManifest, clue: "pack.json looked for at \(tried.isEmpty ? "nowhere" : tried.joined(separator: ", "))"))
        }
        // The folder as a folder is named when handed over ("…/hongkong", no
        // closing slash), so a pack read from it is the one it was given.
        let root = URL(fileURLWithPath: chosen.url.deletingLastPathComponent().path, isDirectory: false)
        guard chosen.manifest.id == city.packFolder else {
            return .failure(Refused(refusal: .otherCity(chosen.manifest.id), clue: "pack.json in \(describe(root))"))
        }
        // Prefer the locator that supplied the chosen `pack.json` (and those
        // after it); when `expected` matched, exclude earlier locators known
        // to hold a mismatched `pack.json` so stale files cannot mix in.
        let rotated = Array(chosen.index ..< locators.count) + Array(0 ..< chosen.index)
        let searchOrder = (matched != nil && expected != nil) ? rotated.filter { !staleLocators.contains($0) } : rotated
        // Every file it lists: the first place in `searchOrder` that holds it
        // at its size.
        // CRASH-159: each locator is asked once per file, in a plain loop.
        // `lazy.compactMap { … }.first` asked the one that answered twice
        // (once to find it, once to read it) and unwrapped the second
        // answer by force: a locator that answered differently the second
        // time (the system's `url(for:)` failing then, a file's size
        // changing while it is written) stopped the app, 0.6.0 (159).
        var files: [String: URL] = [:]
        var byLocator = Array(repeating: 0, count: locators.count)
        var missing: String?
        for (name, entry) in chosen.manifest.files.sorted(by: { $0.key < $1.key }) {
            var hit: (index: Int, url: URL)?
            for index in searchOrder {
                if let url = locators[index](name), size(url) == entry.bytes {
                    hit = (index, url)
                    break
                }
            }
            guard let hit else {
                if missing == nil { missing = name }
                continue
            }
            byLocator[hit.index] += 1
            if hit.url != MapPack.place(of: name, root: root) { files[name] = hit.url }
        }
        if let missing {
            let found = byLocator.reduce(0, +)
            let split = locators.count > 1 ? " (\(byLocator.map(String.init).joined(separator: ", ")) by locator)" : ""
            let tried = searchOrder.compactMap { locators[$0](missing) }.map { url in "\(shortened(url)) \(size(url).map { "\($0) B" } ?? "absent")" }
            return .failure(Refused(
                refusal: .incomplete(missing),
                clue: "found \(found) of \(chosen.manifest.files.count) files\(split); pack.json in \(describe(root)); \(missing) listed \(chosen.manifest.files[missing]?.bytes ?? 0) B, at \(tried.isEmpty ? "nowhere" : tried.joined(separator: ", "))"
            ))
        }
        if let carried = expected, carried != chosen.data {
            let seen = candidates.map { "#\($0.index): \($0.data.count) B" }.joined(separator: ", ")
            let byLoc = locators.count > 1 ? "; by locator: \(seen)" : ""
            return .failure(Refused(
                refusal: .differsFromBundled,
                clue: "pack.json in \(describe(root)), \(chosen.data.count) B\(byLoc); the app's \(carried.count) B"
            ))
        }
        return .success(MapPack(root: root, files: files))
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

    private struct Manifest: Decodable {
        struct Entry: Decodable {
            let bytes: Int64
        }

        let id: String
        let files: [String: Entry]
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

    /// Whether the download has not answered yet: not begun, or asked for.
    var isWaiting: Bool {
        self == .bundled || self == .downloading
    }

    /// Decision 1118: whether asking for the map fetches the pack
    /// (``MapPackDownloads/ask(_:)``): not asked for yet, or it did not
    /// come or was not taken (asked again at once rather than after the
    /// pause between tries).
    var canBeAsked: Bool {
        switch self {
        case .notAsked, .failed, .refused: true
        case .bundled, .downloading, .downloaded, .earlier, .removed: false
        }
    }

    /// What the settings say of it, after the city's name; `carried` is
    /// whether the app carries the city's pack (decision 858: the app
    /// people install does not, so the map is there only once downloaded).
    /// Decision 1118: `percent` is how much of a download has come
    /// (``MapPackDownloads/percent(_:)``), said while it is downloading.
    public func text(in language: DisplayLanguage, carried: Bool = true, percent: Int? = nil) -> String {
        switch self {
        case .downloading:
            if let percent { return language.text("Downloading \(percent)%", "下載中 \(percent)%") }
            return language.text("Downloading", "下載中")
        case .downloaded: return language.text("Downloaded", "已下載")
        // MAP-PACK-UPDATE (the owner, 2026-12-03: a new version sometimes
        // came only after removing the map and downloading it again).
        case .earlier: return language.text("Update available", "有新版")
        case .removed: return language.text("Removed", "已刪除")
        case .notAsked: return language.text("Not downloaded", "尚未下載")
        case .bundled, .refused, .failed:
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
        case let .failed(error): "not fetched: \(error.prefix(200))"
        case .removed: "removed by the player"
        case .notAsked: "not asked for yet"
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
    /// to ask for it.
    public func notDownloadedText(
        _ status: MapPackStatus, in language: DisplayLanguage, percent: Int? = nil, megabytes: Int? = nil
    ) -> String {
        // JAPAN-MAP-NAME: the map's name as the map picker says it (Japan's).
        let name = pickerName(in: language)
        switch status {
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
        case .bundled, .refused, .failed: return language.text(
            "The map of \(name) has not downloaded yet. It downloads by itself once this device is online.",
            "\(name)的地圖還沒下載。連上網路後會自動下載。"
        )
        case .removed: return language.text(
            "You removed the map of \(name). Download it again in Settings to play here.",
            "你刪除了\(name)的地圖。到設定重新下載就可以玩。"
        )
        }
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
            MapPackDownloads.status(self), in: language, percent: MapPackDownloads.percent(self), megabytes: downloadMegabytes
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
        case .fukuoka: true
        }
    }

    /// Decision 1118: how large the city's map pack is, in megabytes (a
    /// million bytes, as the system's settings count), by the app's own
    /// copy of its `pack.json`; `nil` in an app without it.
    public var downloadMegabytes: Int? {
        MapPack.carriedManifest(self).flatMap(MapPackDownloads.megabytes(listedIn:))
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
    }

    /// What the row of `city` offers, its pack standing as `status`;
    /// `carried` whether the app carries it, `playing` whether the open
    /// game is on its map.
    public static func offer(_ city: OverseasMap, status: MapPackStatus, carried: Bool, playing: Bool) -> Offer {
        if carried { return .none }
        switch status {
        case .downloaded: return playing ? .inUse : .remove
        case .earlier: return .update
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
        }
    }

    /// What the row says under the city's name for `offer`, if anything.
    ///
    /// Decision 1118: of a pack that waits for the player's word, how
    /// large it is (`megabytes`) and that asking for its map fetches it
    /// too. MAP-PACK-UPDATE: `updateStillEarlier` is whether the player
    /// already tapped Update and the server still offered an earlier
    /// version (e.g. still processing or in review).
    public static func note(
        _ offer: Offer, _ city: OverseasMap, in language: DisplayLanguage,
        megabytes: Int? = nil, updateStillEarlier: Bool = false
    ) -> String? {
        switch offer {
        case .inUse: return language.text("Close the game on this map to remove it.", "要先離開這張地圖上的遊戲才能刪除。")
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
        case .none, .remove, .download: return nil
        }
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
    /// of one read from an earlier version, and not more often than
    /// ``lookAgainSeconds``.
    public static func looksAgain(_ status: MapPackStatus, lastLook: Date?, now: Date) -> Bool {
        guard status == .earlier else { return false }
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
}
