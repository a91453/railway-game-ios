import BackgroundAssets
import Foundation
import GamePresentation
import os
import System

/// Decision 776: fetches the cities' map packs that App Store Connect hosts
/// apart from the app (Background Assets) and hands each whole one to
/// ``MapPackDownloads``, which the game reads from (``MapPack/current(_:)``);
/// decision 819: each of a pack's files by the URL `AssetPackManager` gives
/// for it. Decision 1118: a large map's packs (Japan's) only once the
/// player asks for its map; the others at launch.
///
/// It runs only in an app set up for Apple-hosted asset packs: one whose
/// Info.plist names the App Group the downloader extension shares
/// (`BAAppGroupID`) and that can open that group's folder. Without them
/// `AssetPackManager` stops the app on first use, so nothing here touches
/// it. Decision 858: the app people install carries no pack, only each
/// city's `pack.json`, so there a city is read only once this has taken its
/// download; the Debug app carries the packs whole and reads its own.
enum MapPackDownloader {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "RailwayGame", category: "map-packs")

    /// Whether this build is set up for Apple-hosted asset packs.
    static var isAvailable: Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "BAUsesAppleHosting") as? Bool == true else { return false }
        return sharedFolder != nil
    }

    /// The App Group's folder the downloader extension shares, if any.
    private static var sharedFolder: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "BAAppGroupID") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    /// Starts fetching the cities' packs in the background; returns at once.
    static func start() {
        guard isAvailable else { return }
        // Decision 789: only the open cities have asset packs. Decision
        // 858: those the app does not carry first: the real-world data
        // waits for them.
        // MAP-PACK-MANAGE: a pack the player removed is not fetched again
        // (nor read, if the system fetched it back on an update: it is
        // removed once more) until they ask for it in the settings.
        let removed = MapPackChoices.removed()
        let cities = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) && !removed.contains($0) }
            .sorted { !$0.isCarried && $1.isCarried }
        // Decision 776, later: the settings show how each stands.
        // Decision 1118: a pack that comes only at the player's word
        // (Japan's) is said to be downloading only once it is known to be.
        for city in cities where !city.downloadsOnDemand { MapPackDownloads.note(city, .downloading) }
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && removed.contains(city) {
            MapPackDownloads.note(city, .removed)
        }
        // Decision 1118: the player's word for a pack: its flights opened,
        // its row in the map picker, a save on its map.
        MapPackDownloads.setAsker { download($0) }
        Task.detached(priority: .userInitiated) {
            for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && removed.contains(city) {
                // Decision 991: every asset pack of its map.
                for id in city.assetPackIDs {
                    try? await AssetPackManager.shared.remove(assetPackWithID: id)
                }
            }
            // Decision 858: what is on the device already is taken before
            // anything is asked of the network, so a city downloaded
            // before is there at once, offline too.
            var waiting: [OverseasMap] = []
            for city in cities {
                let refusal = take(city, from: AssetPackManager.shared)
                if refusal == nil {
                    MapPackDownloads.note(city, .downloaded)
                    log.notice("map pack \(city.assetPackID, privacy: .public) used (on the device)")
                }
                guard city.downloadsOnDemand else {
                    if refusal != nil { waiting.append(city) }
                    continue
                }
                // Decision 1118: a pack that comes only at the player's
                // word. One on the device is the player's (they had it
                // before, or asked for it): it is kept up as before. One
                // that is not waits for their word, and the real-world
                // data does not wait for it.
                switch MapPackChoices.launchStep(
                    refusal: refusal, wanted: MapPackChoices.wanted().contains(city), onDevice: isOnDevice(city)
                ) {
                case .read:
                    MapPackChoices.set(city, wanted: true)
                case .fetch:
                    MapPackChoices.set(city, wanted: true)
                    if refusal == .noManifest { MapPackDownloads.noteAbsent(city) }
                    MapPackDownloads.note(city, .downloading)
                    waiting.append(city)
                case .wait:
                    MapPackDownloads.noteAbsent(city)
                    MapPackDownloads.note(city, .notAsked)
                    log.notice("map pack \(city.assetPackID, privacy: .public) waits for the player to ask for it")
                }
            }
            // The rest are fetched, and fetched again while they fail.
            for city in waiting { keepFetching(city) }
        }
    }

    /// Decision 1118: whether the system says any asset pack of `city`'s
    /// map is on the device (it can say so from iOS 26.4).
    private static func isOnDevice(_ city: OverseasMap) -> Bool {
        if #available(iOS 26.4, *) {
            return city.assetPackIDs.contains { AssetPackManager.shared.assetPackIsAvailableLocally(withID: $0) }
        }
        return false
    }

    /// The cities being fetched, each by one task, and the pause each
    /// task is in between two tries; MAP-PACK-UPDATE: those asked for
    /// again while their task was busy, and those whose pack is to be
    /// removed and fetched whole if its new version does not come.
    private struct Fetching: Sendable {
        var cities: Set<OverseasMap> = []
        var pauses: [OverseasMap: Task<Void, Never>] = [:]
        var askedAgain: Set<OverseasMap> = []
        var refetch: Set<OverseasMap> = []
        var manualUpdate: Set<OverseasMap> = []
        var lastLooks: [OverseasMap: Date] = [:]
    }

    private static let fetching = OSAllocatedUnfairLock(initialState: Fetching())

    /// What one try to fetch a city's pack came to.
    private enum Outcome {
        /// Taken, or refused for good: nothing more to ask.
        case done
        /// MAP-PACK-UPDATE: an earlier version is read; the one the app
        /// lists did not come yet.
        case earlier
        /// Nothing came (no network): asked again while the app is open.
        case failed
    }

    /// Fetches `city`'s pack, and again while it fails (no network): after
    /// 15 seconds, then twice as long each time, up to five minutes; until
    /// it is taken, or the player removes it. MAP-PACK-UPDATE: while an
    /// earlier version is read, ``MapPackChoices/triesWhileEarlier`` times
    /// (then again when the app comes back, ``lookForNewVersions()``).
    /// One task a city: asked again while it pauses between two tries, it
    /// tries at once; asked again while it tries, it tries once more
    /// rather than stop. `refetch`: at the player's word (the settings'
    /// Update), a pack whose new version does not come is removed and
    /// fetched whole, as removing and downloading it again does.
    private static func keepFetching(_ city: OverseasMap, refetch: Bool = false, manualUpdate: Bool = false) {
        let isNew = fetching.withLock { state -> Bool in
            if refetch { state.refetch.insert(city) }
            if manualUpdate { state.manualUpdate.insert(city) }
            if state.cities.insert(city).inserted { return true }
            state.askedAgain.insert(city)
            state.pauses[city]?.cancel()
            return false
        }
        guard isNew else { return }
        Task.detached(priority: .userInitiated) {
            var seconds: UInt64 = 15
            var earlierTries = 0
            while true {
                let (refetching, updatingByPlayer) = fetching.withLock { state -> (Bool, Bool) in
                    state.askedAgain.remove(city)
                    return (state.refetch.remove(city) != nil, state.manualUpdate.remove(city) != nil)
                }
                let outcome = await fetch(city, refetch: refetching, manualUpdate: updatingByPlayer)
                let removed = MapPackChoices.removed().contains(city)
                if outcome == .earlier { earlierTries += 1 }
                if removed || outcome == .done || earlierTries >= MapPackChoices.triesWhileEarlier {
                    // Asked again while it tried: once more, at once.
                    let stops = fetching.withLock { state -> Bool in
                        guard removed || !state.askedAgain.contains(city) else { return false }
                        state.cities.remove(city)
                        state.askedAgain.remove(city)
                        state.refetch.remove(city)
                        state.manualUpdate.remove(city)
                        return true
                    }
                    if stops { return }
                    seconds = 15
                    earlierTries = 0
                    continue
                }
                let pause = Task<Void, Never> { [seconds] in
                    try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                }
                fetching.withLock { state in
                    state.pauses[city] = pause
                    if state.askedAgain.contains(city) { pause.cancel() }
                }
                await pause.value
                fetching.withLock { $0.pauses[city] = nil }
                // Asked again meanwhile: the pauses start short again.
                if pause.isCancelled {
                    seconds = 15
                    earlierTries = 0
                } else {
                    seconds = min(seconds * 2, 300)
                }
            }
        }
    }

    /// MAP-PACK-UPDATE: asks again for the new version of each pack read
    /// from an earlier one, when the app comes back to the foreground (at
    /// most every ``MapPackChoices/lookAgainSeconds``).
    static func lookForNewVersions(now: Date = Date()) {
        guard isAvailable else { return }
        let removed = MapPackChoices.removed()
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && !removed.contains(city) {
            let status = MapPackDownloads.status(city)
            let due = fetching.withLock { state -> Bool in
                guard MapPackChoices.looksAgain(status, lastLook: state.lastLooks[city], now: now) else { return false }
                state.lastLooks[city] = now
                return true
            }
            if due {
                log.notice("map pack \(city.assetPackID, privacy: .public) is an earlier version; asking for the new one again")
                keepFetching(city)
            }
        }
    }

    /// MAP-PACK-UPDATE: fetches the new version of `city`'s pack at the
    /// player's word (the settings' Update, shown while an earlier version
    /// is read). `refetch` (no game on its map is open): when the new
    /// version does not come by asking for it, the pack is removed and
    /// fetched whole, what removing it and downloading it again did.
    static func update(_ city: OverseasMap, refetch: Bool) {
        guard isAvailable else { return }
        MapPackDownloads.note(city, .downloading)
        keepFetching(city, refetch: refetch, manualUpdate: true)
    }

    /// MAP-PACK-MANAGE: removes `city`'s pack from the device at the
    /// player's word; the game stops reading it at once. Whether it went.
    static func remove(_ city: OverseasMap) async -> Bool {
        guard isAvailable, !city.isCarried else { return false }
        do {
            // Decision 991: every asset pack of its map.
            for id in city.assetPackIDs {
                try await AssetPackManager.shared.remove(assetPackWithID: id)
            }
        } catch {
            log.notice("map pack \(city.assetPackID, privacy: .public) not removed: \(String(describing: error), privacy: .public)")
            return false
        }
        MapPackChoices.set(city, removed: true)
        // Decision 1118: nor is it fetched at the next launch.
        MapPackChoices.set(city, wanted: false)
        Copier(city: city, manager: AssetPackManager.shared).removeCopies()
        MapPackDownloads.forget(city)
        MapPackDownloads.note(city, .removed)
        log.notice("map pack \(city.assetPackID, privacy: .public) removed by the player")
        return true
    }

    /// MAP-PACK-MANAGE: fetches `city`'s pack at the player's word (one
    /// they removed, or one that did not come), as at launch. Decision
    /// 1118: or one that comes only at their word, for the first time; it
    /// is fetched at every launch from then on, until they remove it.
    static func download(_ city: OverseasMap) {
        guard isAvailable else { return }
        // MAP-PACK-UPDATE: one on the device that was not taken (not
        // whole, or of another version) or failed to fetch is fetched whole
        // if asking does not mend it; nothing is read from it meanwhile.
        var refetch = false
        switch MapPackDownloads.status(city) {
        case .refused, .failed:
            refetch = !city.isCarried
        default:
            break
        }
        MapPackChoices.set(city, removed: false)
        if city.downloadsOnDemand { MapPackChoices.set(city, wanted: true) }
        MapPackDownloads.note(city, .downloading)
        keepFetching(city, refetch: refetch)
    }

    /// Compact, human-readable description of an `AssetPackManager` / XPC /
    /// Commerce error so problem reports identify the exact code, underlying
    /// cause, and failing pack without being truncated by verbose `URLSession`
    /// task dumps.
    private static func describeError(_ error: Error) -> String {
        if let fetchError = error as? FetchError { return fetchError.text }
        let ns = error as NSError
        var parts = ["\(ns.domain)(\(ns.code)) \(ns.localizedDescription)"]
        if let packID = ns.userInfo["BAAssetPackIdentifierErrorKey"] as? String {
            parts.append("pack=\(packID)")
        }
        if let url = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString
            ?? ns.userInfo["NSErrorFailingURLStringKey"] as? String
        {
            parts.append("url=\(url)")
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying=\(underlying.domain)(\(underlying.code)) \(underlying.localizedDescription)")
        }
        return parts.joined(separator: "; ")
    }

    /// Resolves every asset pack in `ids` using the iOS 27 `manifest` API when
    /// available (falling back to iOS 26 `assetPack(withID:)`), returning both
    /// the resolved packs and a compact `id:vN` manifest summary for reports.
    private static func resolvePacks(_ ids: [String], from manager: AssetPackManager) async throws -> (packs: [AssetPack], summary: String) {
        var packs: [AssetPack] = []
        if #available(iOS 27, *) {
            let manifest: AssetPackManifest
            do {
                manifest = try await manager.manifest
            } catch {
                throw FetchError(text: "manifest: \(describeError(error))")
            }
            let manifestSummary = manifest.assetPacks
                .sorted { $0.id < $1.id }
                .map { "\($0.id.replacingOccurrences(of: "mappack-", with: "")):v\($0.version)" }
                .joined(separator: ",")
            for id in ids {
                guard let pack = manifest.assetPack(withID: id) else {
                    throw FetchError(text: "manifest-missing(\(id), seen=[\(manifestSummary)])")
                }
                packs.append(pack)
            }
            return (packs, manifestSummary)
        } else {
            for id in ids {
                do {
                    packs.append(try await manager.assetPack(withID: id))
                } catch {
                    throw FetchError(text: "assetPack(\(id)): \(describeError(error))")
                }
            }
            let summary = packs
                .map { "\($0.id.replacingOccurrences(of: "mappack-", with: "")):v\($0.version)" }
                .joined(separator: ",")
            return (packs, summary)
        }
    }

    /// Decision 1118: has every asset pack of `city`'s map on the device
    /// (`latest`: at its newest version), telling how much of the download
    /// has come as it comes (``MapPackDownloads/noteProgress(_:_:)``): the
    /// packs' sizes together, those done counted whole.
    private static func ensure(_ ids: [String], of city: OverseasMap, latest: Bool = false) async throws {
        let manager = AssetPackManager.shared
        let (packs, manifestSummary) = try await resolvePacks(ids, from: manager)
        let total = Double(max(packs.reduce(0) { $0 + $1.downloadSize }, 1))
        var done = 0.0
        for pack in packs {
            let size = Double(pack.downloadSize)
            let watch = Task.detached { [done] in
                for await update in manager.statusUpdates(forAssetPackWithID: pack.id) {
                    if case let .downloading(_, progress) = update {
                        MapPackDownloads.noteProgress(city, (done + progress.fractionCompleted * size) / total)
                    }
                }
            }
            defer { watch.cancel() }
            do {
                if #available(iOS 26.4, *) {
                    try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: latest)
                } else {
                    try await manager.ensureLocalAvailability(of: pack)
                }
            } catch {
                let shortID = pack.id.replacingOccurrences(of: "mappack-", with: "")
                throw FetchError(text: "ensure(\(shortID) v\(pack.version), latest=\(latest), manifest=[\(manifestSummary)]): \(describeError(error))")
            }
            done += size
            MapPackDownloads.noteProgress(city, done / total)
        }
    }

    /// Fetches `city`'s pack and takes it, or says why it is worth asking
    /// for again. Decision 991: every asset pack its map is in
    /// (``OverseasMap/assetPackIDs``), the city's own first; it is taken
    /// once all of them are on the device. `refetch`: see
    /// ``keepFetching(_:refetch:)``.
    private static func fetch(_ city: OverseasMap, refetch: Bool = false, manualUpdate: Bool = false) async -> Outcome {
        var refetched = false
        var updateError: String?
        var refetchError: String?
        do {
            let manager = AssetPackManager.shared
            // 0.6.0 (164) on iOS 27.3: on-demand packs returned Commerce -88404
            // when `ensure(..., latest: false)` hit a stale/superseded cached
            // manifest, jumping straight to `catch` without refreshing via
            // `checkForUpdates()`, asking for `requireLatestVersion: true`, or
            // clearing stale local pack metadata. Recover in place before failing.
            do {
                try await ensure(city.assetPackIDs, of: city, latest: false)
            } catch let initialError {
                let initialText = describeError(initialError)
                log.notice("map pack \(city.assetPackID, privacy: .public) initial ensure failed: \(initialText, privacy: .public); checking updates and retrying latest")
                _ = try? await manager.checkForUpdates()
                MapPackDownloads.restartProgress(city)
                do {
                    try await ensure(city.assetPackIDs, of: city, latest: true)
                } catch let latestError {
                    let latestText = describeError(latestError)
                    let hasUsableCopy = MapPackDownloads.pack(city) != nil
                        || take(city, from: manager, expected: nil) == nil
                    guard !city.isCarried, refetch || !hasUsableCopy else {
                        throw FetchError(text: "initial: \(initialText) | retry-latest: \(latestText)")
                    }
                    log.notice("map pack \(city.assetPackID, privacy: .public) retry-latest failed: \(latestText, privacy: .public); clearing local records and retrying")
                    refetched = true
                    MapPackDownloads.forget(city)
                    Copier(city: city, manager: manager).removeCopies()
                    MapPackDownloads.note(city, .downloading)
                    MapPackDownloads.restartProgress(city)
                    for id in city.assetPackIDs {
                        try? await manager.remove(assetPackWithID: id)
                    }
                    _ = try? await manager.checkForUpdates()
                    do {
                        try await ensure(city.assetPackIDs, of: city, latest: true)
                    } catch let cleanError {
                        let cleanText = describeError(cleanError)
                        throw FetchError(text: "initial: \(initialText) | retry-latest: \(latestText) | retry-clean: \(cleanText)")
                    }
                }
            }
            var refusal = take(city, from: manager)
            // DEBUG-138: a pack whose `pack.json` is not the app's own is the
            // version an earlier build was given (0.6.0 (138) on the owner's
            // iPhone kept 137's Hong Kong pack, uploaded again eight minutes
            // before the build came out). The system looks for a new version
            // only now and then, so ask it now, while the app is open, and
            // take the new version once it is down.
            // Decision 991: or a part of it is (a file it lists not at the
            // listed size).
            func isOld(_ refusal: MapPackDownloads.Refusal?) -> Bool {
                if case .incomplete? = refusal, city.assetPackIDs.count > 1 { return true }
                return refusal == .differsFromBundled
            }
            if isOld(refusal) {
                // MAP-PACK-UPDATE (the owner, 2026-12-03: the new version
                // sometimes came only after removing the map and
                // downloading it again): only the packs the system named
                // as updating were asked for at their newest version, so
                // when it named none (the new version still processing,
                // or its update already under way in the background) the
                // earlier one was read and nothing was asked again in that
                // launch. Every pack of the map is asked for at its newest
                // version now, named or not (iOS 26.4 on; before it only
                // the named ones can be), and an earlier one read is asked
                // for again (``keepFetching(_:refetch:)``).
                // MAP-PACK-99: what is on the device counted as all
                // come; the new version's download starts from nothing.
                MapPackDownloads.restartProgress(city)
                let updating = (try? await manager.checkForUpdates()).map { $0.0 } ?? []
                let named = city.assetPackIDs.filter(updating.contains)
                var ids = named
                if #available(iOS 26.4, *) { ids = city.assetPackIDs }
                log.notice("map pack \(city.assetPackID, privacy: .public) differs from the app's; updating: \(named.joined(separator: ", "), privacy: .public); asking for the newest of \(ids.count)")
                if !ids.isEmpty {
                    MapPackDownloads.note(city, .downloading)
                    // MAP-PACK-UPDATE (0.6.0 (163)): catch errors from
                    // `ensure(..., latest: true)` rather than jumping
                    // straight out of `fetch` and skipping the `refetch`
                    // remove-and-redownload path below.
                    do {
                        try await ensure(ids, of: city, latest: true)
                    } catch {
                        updateError = "latest: \(describeError(error).prefix(200))"
                        log.notice("map pack \(city.assetPackID, privacy: .public) latest update failed: \(describeError(error), privacy: .public)")
                    }
                    refusal = take(city, from: manager)
                }
            }
            // MAP-PACK-UPDATE: at the player's word, a pack the newest
            // version of which did not come by asking, or that was not
            // taken, is removed and fetched whole: what removing it and
            // downloading it again in the settings did.
            if refetch, refusal != nil, !city.isCarried {
                log.notice("map pack \(city.assetPackID, privacy: .public) not the app's after updating (\(String(describing: refusal), privacy: .public)); removing it and fetching it whole")
                refetched = true
                MapPackDownloads.forget(city)
                Copier(city: city, manager: manager).removeCopies()
                MapPackDownloads.note(city, .downloading)
                MapPackDownloads.restartProgress(city)
                for id in city.assetPackIDs {
                    try? await manager.remove(assetPackWithID: id)
                }
                do {
                    try await ensure(city.assetPackIDs, of: city, latest: true)
                } catch {
                    refetchError = "refetch latest: \(describeError(error).prefix(200))"
                    log.notice("map pack \(city.assetPackID, privacy: .public) refetch latest failed, trying default: \(describeError(error), privacy: .public)")
                    try await ensure(city.assetPackIDs, of: city, latest: false)
                }
                refusal = take(city, from: manager)
                if refusal == nil {
                    let parts = [
                        "fetched whole at the player's word",
                        updateError,
                        refetchError,
                        MapPackDownloads.way(city),
                    ].compactMap { $0 }
                    MapPackDownloads.noteWay(city, parts.joined(separator: "; "))
                }
            }
            // DEBUG-150: 0.6.0 (150) on the owner's iPhone: every pack was
            // said to be on the device, yet not one of its files could be
            // found (the day before, 147 read them). The system's copy is
            // thrown away and fetched again, once each time this is asked.
            // MAP-PACK-COPY: in an app that carries the city too, once a
            // build (the player reads the carried one meanwhile), so a
            // problem report tells whether fetching again mends it.
            if refusal == .noManifest, !refetched, !city.isCarried || refetchOnceThisBuild(city) {
                log.notice("map pack \(city.assetPackID, privacy: .public) said to be on the device but not found; fetching it again")
                MapPackDownloads.note(city, .downloading)
                MapPackDownloads.restartProgress(city)
                for id in city.assetPackIDs {
                    try? await manager.remove(assetPackWithID: id)
                }
                _ = try? await manager.checkForUpdates()
                try await ensure(city.assetPackIDs, of: city, latest: true)
                refusal = take(city, from: manager)
                if refusal != nil {
                    MapPackDownloads.addToClue(city, "fetched again")
                } else {
                    MapPackDownloads.noteWay(city, ["fetched again", MapPackDownloads.way(city)].compactMap { $0 }.joined(separator: ", "))
                }
            }
            // Decision 858: the app carries no pack of the city, and the
            // one it lists has not come (a new version of the pack still
            // waits for its review, say): the one on the device is read
            // rather than none.
            if refusal == .differsFromBundled, !city.isCarried {
                let refusalClue = MapPackDownloads.clue(city)
                let previousWay = MapPackDownloads.way(city)
                let stillEarlier = refetched || manualUpdate || MapPackDownloads.updateStillEarlier(city)
                if take(city, from: manager, expected: nil) == nil {
                    var parts: [String] = []
                    if refetched {
                        parts.append("fetched whole at the player's word; server still gave an earlier version")
                    } else if manualUpdate {
                        parts.append("update asked at the player's word; server still gave an earlier version")
                    } else if stillEarlier, let previousWay {
                        if previousWay.contains("fetched whole at the player's word") {
                            parts.append("fetched whole at the player's word; server still gave an earlier version")
                        } else if previousWay.contains("update asked at the player's word") {
                            parts.append("update asked at the player's word; server still gave an earlier version")
                        }
                    }
                    if let updateError { parts.append(updateError) }
                    if let refetchError { parts.append(refetchError) }
                    if let refusalClue { parts.append(refusalClue) }
                    if let currentWay = MapPackDownloads.way(city) { parts.append(currentWay) }
                    if !parts.isEmpty {
                        MapPackDownloads.noteWay(city, parts.joined(separator: "; "))
                    }
                    if stillEarlier {
                        MapPackDownloads.noteUpdateStillEarlier(city, true)
                    }
                    MapPackDownloads.note(city, .earlier)
                    log.notice("map pack \(city.assetPackID, privacy: .public) used: not the version the app lists\(stillEarlier ? " (server still gave an earlier version after update)" : "", privacy: .public)")
                    // MAP-PACK-UPDATE: and the listed one asked for again.
                    return .earlier
                }
            }
            if let refusal {
                if refetched { MapPackDownloads.addToClue(city, "fetched whole at the player's word") }
                if let updateError { MapPackDownloads.addToClue(city, updateError) }
                if let refetchError { MapPackDownloads.addToClue(city, refetchError) }
                MapPackDownloads.note(city, .refused(refusal))
                let clue = MapPackDownloads.clue(city) ?? ""
                log.notice("map pack \(city.assetPackID, privacy: .public) not used: \(String(describing: refusal), privacy: .public) (\(clue, privacy: .public))")
            } else {
                MapPackDownloads.note(city, .downloaded)
                log.notice("map pack \(city.assetPackID, privacy: .public) used")
            }
            return .done
        } catch {
            log.notice("map pack \(city.assetPackID, privacy: .public) not fetched: \(String(describing: error), privacy: .public)")
            // Decision 858: offline with another version of the pack on the
            // device, and no pack in the app: that one is read meanwhile
            // (taken once; asking again goes on).
            let existingPack = MapPackDownloads.pack(city) != nil
            if !city.isCarried, existingPack || take(city, from: AssetPackManager.shared, expected: nil) == nil {
                let errorText = "fetch error: \(describeError(error).prefix(240))"
                let copied = MapPackDownloads.way(city).flatMap { $0.hasPrefix("copied out:") ? $0 : nil }
                let parts = [
                    refetched ? "fetched whole at the player's word" : (manualUpdate ? "update asked at the player's word" : nil),
                    updateError,
                    refetchError,
                    errorText,
                    copied,
                ].compactMap { $0 }
                MapPackDownloads.noteWay(city, parts.joined(separator: "; "))
                MapPackDownloads.note(city, .earlier)
                return .failed
            }
            MapPackDownloads.note(city, .failed(describeError(error)))
            return .failed
        }
    }

    /// MAP-PACK-COPY: whether `city`'s pack is to be fetched again now in
    /// an app that carries it: the first time in this build of the app.
    private static func refetchOnceThisBuild(_ city: OverseasMap) -> Bool {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let key = "mapPacks.refetchedInBuild.\(city.rawValue)"
        guard UserDefaults.standard.string(forKey: key) != build else { return false }
        UserDefaults.standard.set(build, forKey: key)
        return true
    }

    /// Takes `city`'s pack as it lies on the device now (``MapPackDownloads``),
    /// or says why not.
    private static func take(_ city: OverseasMap, from manager: AssetPackManager) -> MapPackDownloads.Refusal? {
        take(city, from: manager, expected: MapPack.carriedManifest(city))
    }

    /// ``take(_:from:)`` against `expected`, the `pack.json` the download's
    /// must be (decision 858: the app's own copy of it); `nil` takes any
    /// whole pack of the city.
    private static func take(_ city: OverseasMap, from manager: AssetPackManager, expected: Data?) -> MapPackDownloads.Refusal? {
        // Decision 819: each file is asked for by its own path. The URL
        // `url(for:)` gives for one file is of that file only: on the
        // owner's iPhone (0.6.0 (136)) the folder of `pack.json`'s held
        // nothing else. The city's folder, asked for whole, is the second
        // place to look (Apple's answer to a bug in asking for a file,
        // FB19512759); asked for at most once, and only when needed.
        // Decision 991: a file of a part of the map (a name with a folder
        // in it) lies in that part's folder, beside the city's.
        // DEBUG-150: what the system said when it could not give a file,
        // and, third, the shared folder searched for the file by its path
        // (looked through at most once, and only when needed).
        var folderURLs: [String: URL?] = [:]
        var refusals: [String] = []
        var shared: [String: URL]?
        func ask(_ path: String) -> URL? {
            do {
                return try manager.url(for: FilePath(path))
            } catch {
                if refusals.count < 2 { refusals.append("\(path): \(String(describing: error).prefix(160))") }
                return nil
            }
        }
        func sharedFiles() -> [String: URL] {
            if let shared { return shared }
            let found = sharedFolder.map { MapPackDownloads.mapPackFiles(under: $0) } ?? [:]
            shared = found
            return found
        }
        // MAP-PACK-COPY: fourth, each file copied out of the system's into
        // the app's own folder through a file descriptor, which asks the
        // system to stage nothing (``Copier``).
        let copier = Copier(city: city, manager: manager)
        let locators: [MapPackDownloads.Locator] = [
            { ask(city.assetPackPath(of: $0)) },
            { name in
                let path = city.assetPackPath(of: name)
                let folder = (path as NSString).deletingLastPathComponent
                if folderURLs[folder] == nil {
                    folderURLs[folder] = .some(ask(folder))
                }
                return folderURLs[folder]??.appendingPathComponent((path as NSString).lastPathComponent)
            },
            { sharedFiles()[city.assetPackPath(of: $0)] },
            { copier.locate($0) },
        ]
        let refusal = MapPackDownloads.use(city, locators: locators, expected: expected)
        if refusal == nil {
            if copier.used > 0 {
                MapPackDownloads.noteWay(city, "copied out: \(copier.used) files, \(copier.copied) new")
            } else {
                // Read the usual way: a copy left from before is not needed.
                MapPackDownloads.noteWay(city, nil)
                copier.removeCopies()
            }
        }
        if refusal == .noManifest {
            let said = refusals.isEmpty ? "url(for:) gave no error" : "url(for:) said \(refusals.joined(separator: " | "))"
            let copied = copier.errors.isEmpty ? "copy gave no error" : "copy said \(copier.errors.joined(separator: " | "))"
            MapPackDownloads.addToClue(city, "\(said); \(copied); \(MapPackDownloads.describeMapPackFiles(sharedFiles()))")
        }
        return refusal
    }

    /// MAP-PACK-COPY: where the files copied out of the system's lie, a
    /// folder of each city's (`MapPacks/<folder>`, and each part's beside
    /// it), as in the bundle.
    fileprivate static var copiesFolder: URL? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return support.appendingPathComponent("MapPackCopies/MapPacks", isDirectory: true)
    }

    /// MAP-PACK-COPY (after DEBUG-150): 0.6.0 (150) and (151) on the
    /// owner's iPhone could not read one file of the packs: `url(for:)`
    /// answered for every file and folder that it had no permission to
    /// save "Staged Subpaths.plist" in the pack's folder (NSCocoaErrorDomain
    /// 513), on the first build whose packs were new versions of ones
    /// already on the device. Apple's forums tell of the same after an
    /// update (threads 859906 and 845723: reinstalling the app mends it).
    /// `url(for:)` stages the file it gives; `descriptor(for:)` opens the
    /// file and stages nothing, so each file is copied from it, once, into
    /// the app's own folder (`contents(at:)` when that fails), and read
    /// from there. A copy is kept while its `pack.json` is the one the
    /// system holds, and removed once the pack is read the usual way again.
    private final class Copier {
        let city: OverseasMap
        let manager: AssetPackManager
        private var found: [String: URL?] = [:]
        /// Files handed over, and of them copied in this pass.
        private(set) var used = 0
        private(set) var copied = 0
        /// What the system said when a file could not be copied (two at most).
        private(set) var errors: [String] = []

        init(city: OverseasMap, manager: AssetPackManager) {
            self.city = city
            self.manager = manager
        }

        func locate(_ name: String) -> URL? {
            if let known = found[name] { return known }
            let url = copy(name)
            found[name] = .some(url)
            if url != nil { used += 1 }
            return url
        }

        /// The city's folder of copies and each of its parts'.
        private var folders: [URL] {
            guard let root = MapPackDownloader.copiesFolder else { return [] }
            return ([city.packFolder] + city.partFolders).map { root.appendingPathComponent($0, isDirectory: true) }
        }

        func removeCopies() {
            for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
                try? FileManager.default.removeItem(at: folder)
            }
        }

        private func copy(_ name: String) -> URL? {
            guard let root = MapPackDownloader.copiesFolder, let own = folders.first else { return nil }
            let fileManager = FileManager.default
            let destination = MapPack.place(of: name, root: own)
            // `pack.json` is copied each time: when it is not the one copied
            // before, nor is anything else, and the copies start again.
            if name != "pack.json", fileManager.fileExists(atPath: destination.path) { return destination }
            let path = city.assetPackPath(of: name)
            let pack = name.contains("/") ? "mappack-\(name.split(separator: "/")[0])" : city.assetPackID
            let staging = root.deletingLastPathComponent().appendingPathComponent("staging-\(UUID().uuidString)")
            do {
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var top = root.deletingLastPathComponent()
                try fileManager.createDirectory(at: top, withIntermediateDirectories: true)
                try? top.setResourceValues(values)
                try write(path, of: pack, to: staging)
                if name == "pack.json" {
                    if let held = try? Data(contentsOf: destination), let new = try? Data(contentsOf: staging), held == new {
                        try? fileManager.removeItem(at: staging)
                        return destination
                    }
                    removeCopies()
                }
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fileManager.fileExists(atPath: destination.path) { try fileManager.removeItem(at: destination) }
                try fileManager.moveItem(at: staging, to: destination)
                copied += 1
                return destination
            } catch {
                try? fileManager.removeItem(at: staging)
                if errors.count < 2 { errors.append("\(path): \(String(describing: error).prefix(160))") }
                return nil
            }
        }

        /// Writes the file at `path` of the asset pack `pack` to `url`: read
        /// through a file descriptor, or whole when that cannot be opened.
        private func write(_ path: String, of pack: String, to url: URL) throws {
            let descriptor: FileDescriptor
            do {
                descriptor = try manager.descriptor(for: FilePath(path), searchingInAssetPackWithID: pack)
            } catch let opening {
                do {
                    let data = try manager.contents(at: FilePath(path), searchingInAssetPackWithID: pack, options: .mappedIfSafe)
                    try data.write(to: url)
                    return
                } catch {
                    throw CopyFailure(text: "descriptor: \(opening); contents: \(error)")
                }
            }
            defer { try? descriptor.close() }
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                throw CopyFailure(text: "cannot create the copy")
            }
            let out = try FileHandle(forWritingTo: url)
            defer { try? out.close() }
            var buffer = [UInt8](repeating: 0, count: 1 << 20)
            while true {
                let count = try buffer.withUnsafeMutableBytes { try descriptor.read(into: $0) }
                if count == 0 { break }
                try out.write(contentsOf: buffer[0 ..< count])
            }
        }
    }

    private struct CopyFailure: Error, CustomStringConvertible {
        let text: String
        var description: String { text }
    }

    private struct FetchError: Error, CustomStringConvertible {
        let text: String
        var description: String { text }
    }
}
