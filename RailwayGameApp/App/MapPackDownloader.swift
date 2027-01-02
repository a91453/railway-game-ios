import BackgroundAssets
import Darwin
import Foundation
import GamePresentation
import Network
import os
import System

/// Decision 776: fetches the cities' map packs that App Store Connect hosts
/// apart from the app (Background Assets) and hands each whole one to
/// ``MapPackDownloads``, which the game reads from (``MapPack/current(_:)``);
/// decision 819: each of a pack's files by the URL `AssetPackManager` gives
/// for it. Decision 1118: a large map's packs (Japan's) only once the
/// player asks for its map; the others at launch. Decision 1229
/// (JAPAN-PACK-SPLIT Phase 2): each optional prefecture part of Japan's map
/// (`mappack-fukuoka-*`) is fetched, updated, and removed independently of the
/// base pack (`mappack-fukuoka`).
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

    /// Decision 1229: one downloadable unit — either a city's base pack or an
    /// optional prefecture/region part pack. Decision 2074: or an extra pack
    /// of layers, which no city has and nothing in the settings lists: it
    /// takes its turn and is watched as the others are, and is read by
    /// ``refreshTaiwanPlus(isEnabled:)``, never by ``fetch(_:refetch:manualUpdate:isRefresh:)``.
    private enum Target: Hashable, Sendable {
        case city(OverseasMap)
        case part(MapPackPart)
        case extra(ExtraMapPack)

        /// The city it is of; `nil` for an extra pack.
        var city: OverseasMap? {
            switch self {
            case let .city(city): city
            case let .part(part): part.city
            case .extra: nil
            }
        }

        var assetPackID: String {
            switch self {
            case let .city(city): city.assetPackID
            case let .part(part): part.assetPackID
            case let .extra(pack): pack.assetPackID
            }
        }

        /// The single asset pack ID fetched for this target. For Japan,
        /// `.city(.fukuoka)` fetches only the base pack `mappack-fukuoka`;
        /// each prefecture downloads independently as `.part(...)`.
        var fetchPackIDs: [String] {
            [assetPackID]
        }

        /// The single folder name under `MapPacks/` owned by this target.
        var folderName: String {
            switch self {
            case let .city(city): city.packFolder
            case let .part(part): part.folder
            case let .extra(pack): pack.folder
            }
        }

        var buildRefetchKey: String {
            switch self {
            case let .city(city): city.rawValue
            case let .part(part): part.folder
            case let .extra(pack): pack.folder
            }
        }

        var isCarried: Bool { city?.isCarried ?? false }
    }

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
    /// Decision 2074: then the extra packs; `isTaiwanPlusEnabled` is the
    /// player's switch for Taiwan's, asked once its pack is read.
    static func start(isTaiwanPlusEnabled: @escaping @MainActor @Sendable () -> Bool) {
        guard isAvailable else { return }
        NetworkReachability.shared.start()
        // Decision 789: only the open cities have asset packs. Decision
        // 858: those the app does not carry first: the real-world data
        // waits for them.
        // MAP-PACK-MANAGE: a pack the player removed is not fetched again
        // (nor read, if the system fetched it back on an update: it is
        // removed once more) until they ask for it in the settings.
        let removed = MapPackChoices.removed()
        let removedParts = MapPackChoices.removedParts()
        let cities = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) && !removed.contains($0) }
            .sorted { !$0.isCarried && $1.isCarried }
        // Decision 776, later: the settings show how each stands.
        // Decision 1118: a pack that comes only at the player's word
        // (Japan's) is said to be downloading only once it is known to be.
        for city in cities where !city.downloadsOnDemand { MapPackDownloads.note(city, .downloading) }
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && removed.contains(city) {
            MapPackDownloads.note(city, .removed)
            for part in city.parts { MapPackDownloads.note(part, .notAsked) }
        }
        for city in cities where city.supportsPartDownloads {
            for part in city.parts where removedParts.contains(part.folder) {
                MapPackDownloads.note(part, .removed)
            }
        }
        // Decision 1118 & 1229: the player's word for a city pack or an
        // optional prefecture part pack.
        MapPackDownloads.setAsker { download($0) }
        MapPackDownloads.setPartAsker { download($0) }
        Task.detached(priority: .userInitiated) {
            // Decision 1828 (L3-06): copies cut short when the app was stopped.
            removeLeftoverStagings()
            // Decision 1343: the snapshot above is the player's word at
            // launch; one asked for again since (Download in the
            // settings) is no longer removed: each removal asks again
            // just before it goes to the system.
            for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && removed.contains(city) {
                // Decision 991: every asset pack of its map.
                for id in city.assetPackIDs {
                    guard isRemoved(.city(city)) else {
                        log.notice("map pack \(id, privacy: .public) asked for again before its removal at launch; kept")
                        break
                    }
                    try? await removePack(id, from: AssetPackManager.shared)
                }
                // Decision 2613: nor the copies an earlier removal left.
                await removeLeftCopies(.city(city))
            }
            for city in cities where city.supportsPartDownloads {
                for part in city.parts where removedParts.contains(part.folder) {
                    guard isRemoved(.part(part)) else {
                        log.notice("map pack \(part.assetPackID, privacy: .public) asked for again before its removal at launch; kept")
                        continue
                    }
                    try? await removePack(part.assetPackID, from: AssetPackManager.shared)
                    await removeLeftCopies(.part(part))
                }
            }
            // Decision 858: what is on the device already is taken before
            // anything is asked of the network, so a city downloaded
            // before is there at once, offline too.
            var waiting: [Target] = []
            for city in cities {
                let target = Target.city(city)
                let taken = look(target, from: AssetPackManager.shared)
                let refusal = taken.refusal
                if refusal == nil {
                    resetRetryFuse(for: target)
                    noteFuseBlocked(target, false)
                    noteCopyBudgetExceeded(target, false)
                    MapPackDownloads.note(city, .downloaded)
                    log.notice("map pack \(city.assetPackID, privacy: .public) used (on the device)")
                } else if let refusal, !taken.outOfCopyBudget, shouldSkipAutoFetchAtLaunch(target, refusal: refusal) {
                    // Decision 1812 (F1/F2): skip auto-fetching a pack version
                    // that already tripped the retry fuse or hit a manifest
                    // mismatch within the last 24 hours. Decision 1828
                    // (L3-01): a file not copied for want of today's copy
                    // budget says nothing of the pack.
                    MapPackDownloads.note(city, .refused(refusal))
                    log.notice("map pack \(city.assetPackID, privacy: .public) auto-fetch skipped at launch by retry fuse")
                } else if !city.downloadsOnDemand {
                    waiting.append(target)
                } else {
                    // Decision 1118: a pack that comes only at the player's
                    // word. One on the device is the player's (they had it
                    // before, or asked for it): it is kept up as before. One
                    // that is not waits for their word, and the real-world
                    // data does not wait for it.
                    switch MapPackChoices.launchStep(
                        refusal: refusal, wanted: MapPackChoices.wanted().contains(city), onDevice: isOnDevice(target)
                    ) {
                    case .read:
                        MapPackChoices.set(city, wanted: true)
                    case .fetch:
                        MapPackChoices.set(city, wanted: true)
                        if refusal == .noManifest { MapPackDownloads.noteAbsent(city) }
                        MapPackDownloads.note(city, .downloading)
                        waiting.append(target)
                    case .wait:
                        MapPackDownloads.noteAbsent(city)
                        MapPackDownloads.note(city, .notAsked)
                        log.notice("map pack \(city.assetPackID, privacy: .public) waits for the player to ask for it")
                    }
                }
                // Decision 1229: seamless migration for Build <= 164 users —
                // inspect each non-removed optional prefecture part locally;
                // parts already on the device auto-mark `.downloaded` and
                // `wanted: true` without re-downloading.
                guard city.supportsPartDownloads else { continue }
                let wantedParts = MapPackChoices.wantedParts()
                for part in city.parts where !removedParts.contains(part.folder) {
                    let partTarget = Target.part(part)
                    let partTaken = look(partTarget, from: AssetPackManager.shared)
                    let partRefusal = partTaken.refusal
                    if partRefusal == nil {
                        resetRetryFuse(for: partTarget)
                        noteFuseBlocked(partTarget, false)
                        noteCopyBudgetExceeded(partTarget, false)
                        MapPackDownloads.note(part, .downloaded)
                        MapPackChoices.set(part, wanted: true)
                        log.notice("map pack \(part.assetPackID, privacy: .public) used (on the device)")
                        continue
                    }
                    if let partRefusal, !partTaken.outOfCopyBudget, shouldSkipAutoFetchAtLaunch(partTarget, refusal: partRefusal) {
                        MapPackDownloads.note(part, .refused(partRefusal))
                        log.notice("map pack \(part.assetPackID, privacy: .public) auto-fetch skipped at launch by retry fuse")
                        continue
                    }
                    // Map missing-file `.incomplete` to `.noManifest` for
                    // launchStep so an un-downloaded part stays `.notAsked`
                    // unless it is wanted or locally present on the device.
                    let launchRefusal: MapPackDownloads.Refusal = partRefusal == .differsFromBundled ? .differsFromBundled : .noManifest
                    switch MapPackChoices.launchStep(
                        refusal: launchRefusal, wanted: wantedParts.contains(part.folder), onDevice: isOnDevice(partTarget)
                    ) {
                    case .read:
                        MapPackChoices.set(part, wanted: true)
                    case .fetch:
                        MapPackChoices.set(part, wanted: true)
                        MapPackDownloads.note(part, .downloading)
                        waiting.append(partTarget)
                    case .wait:
                        MapPackDownloads.note(part, .notAsked)
                    }
                }
            }
            // The rest are fetched, and fetched again while they fail.
            for target in waiting { keepFetching(target) }
            startExtraPacks(isTaiwanPlusEnabled: isTaiwanPlusEnabled)
        }
    }

    // MARK: - Decision 2074: extra packs

    /// How long after launch an extra pack that is not on the device is
    /// asked of the system: the cities' packs are in the line by then.
    private static let extraPackDelay: Duration = .seconds(30)

    /// Decision 2074: reads the extra packs in the background. Without a
    /// key to check them with none could be taken, so nothing is looked for
    /// nor asked of the system.
    private static func startExtraPacks(isTaiwanPlusEnabled: @escaping @MainActor @Sendable () -> Bool) {
        guard !TaiwanOverlayReader.trustedKeys.isEmpty else {
            log.notice("map pack \(ExtraMapPack.taiwanPlus.assetPackID, privacy: .public) not used: no trusted key")
            return
        }
        Task(priority: .utility) { await refreshTaiwanPlus(isEnabled: isTaiwanPlusEnabled) }
    }

    /// Decision 2074: reads Taiwan's extra pack from the device, downloaded
    /// first (one try a launch) when it is not there or not whole, and hands
    /// it to ``TaiwanOverlayPackStore`` with the player's switch. One that
    /// did not come, is not signed or is not whole is only logged, in one
    /// line; the store stays empty.
    private static func refreshTaiwanPlus(isEnabled: @MainActor @Sendable () -> Bool) async {
        let target = Target.extra(.taiwanPlus)
        let id = target.assetPackID
        var loaded = readExtraPack(.taiwanPlus)
        if loaded == nil || loaded?.clue != nil {
            try? await Task.sleep(for: extraPackDelay)
            guard await NetworkReachability.shared.currentKind() != .offline else {
                log.notice("map pack \(id, privacy: .public) not fetched: offline")
                return
            }
            guard await waitForTurn(target) else { return }
            // Decision 2613: nor into the system's reserve of free space.
            guard MapPackAtomicInstaller.admitsExtraPack(freeBytes: availableDiskBytes()) else {
                endTurn(target)
                log.notice("map pack \(id, privacy: .public) not fetched: too little free space")
                return
            }
            do {
                // One on the device that was refused may have a mended version.
                try await ensure(target.fetchPackIDs, for: target, latest: isOnDevice(target))
                endTurn(target)
            } catch {
                endTurn(target)
                log.notice("map pack \(id, privacy: .public) not used: \(loaded?.clue ?? "not on the device", privacy: .public); not fetched: \(describeError(error), privacy: .public)")
                return
            }
            loaded = readExtraPack(.taiwanPlus)
        }
        guard let loaded, loaded.clue == nil, !loaded.overlay.isEmpty else {
            log.notice("map pack \(id, privacy: .public) not used: \(loaded.map { $0.clue ?? "no layers" } ?? "not on the device", privacy: .public)")
            return
        }
        // The settings show the switch only from here on, so it cannot turn
        // between these two.
        let enabled = await isEnabled()
        TaiwanOverlayPackStore.configure(enabled: enabled, pack: loaded.overlay)
        log.notice("map pack \(id, privacy: .public) used (\(enabled ? "on" : "off", privacy: .public))")
    }

    /// Decision 2074: `pack` as it lies on the device, its signature and
    /// every file checked: in the folder the system gives, or else where
    /// its files are found in the shared folder (DEBUG-150). `nil` when it
    /// is in neither.
    private static func readExtraPack(_ pack: ExtraMapPack) -> PrivateMapPack? {
        let given = (try? AssetPackManager.shared.url(for: FilePath(pack.assetPackFolderPath))).map { PrivateMapPack.load(from: $0) }
        if let given, given.clue == nil { return given }
        let found = sharedFolder.flatMap { MapPackDownloads.mapPackFiles(under: $0)["\(pack.assetPackFolderPath)/\(PrivateMapPack.manifestFile)"] }
        return found.map { PrivateMapPack.load(from: $0.deletingLastPathComponent()) } ?? given
    }

    /// Decision 1118 & 1229: whether the system says `target`'s asset pack is
    /// on the device (it can say so from iOS 26.4).
    private static func isOnDevice(_ target: Target) -> Bool {
        if #available(iOS 26.4, *) {
            return AssetPackManager.shared.assetPackIsAvailableLocally(withID: target.assetPackID)
        }
        return false
    }

    // MARK: - Target state bridges

    private static func status(of target: Target) -> MapPackStatus {
        switch target {
        case let .city(city): MapPackDownloads.status(city)
        case let .part(part): MapPackDownloads.status(part)
        case .extra: .notAsked
        }
    }

    private static func note(_ target: Target, _ status: MapPackStatus) {
        switch target {
        case let .city(city): MapPackDownloads.note(city, status)
        case let .part(part): MapPackDownloads.note(part, status)
        case .extra: break
        }
    }

    private static func noteProgress(_ target: Target, _ fraction: Double) {
        switch target {
        case let .city(city): MapPackDownloads.noteProgress(city, fraction)
        case let .part(part): MapPackDownloads.noteProgress(part, fraction)
        case .extra: break
        }
    }

    private static func restartProgress(_ target: Target) {
        switch target {
        case let .city(city): MapPackDownloads.restartProgress(city)
        case let .part(part): MapPackDownloads.restartProgress(part)
        case .extra: break
        }
    }

    private static func noteQueued(_ target: Target, _ queued: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteQueued(city, queued)
        case let .part(part): MapPackDownloads.noteQueued(part, queued)
        case .extra: break
        }
    }

    private static func clue(of target: Target) -> String? {
        switch target {
        case let .city(city): MapPackDownloads.clue(city)
        case let .part(part): MapPackDownloads.clue(part)
        case .extra: nil
        }
    }

    private static func addToClue(_ target: Target, _ text: String) {
        switch target {
        case let .city(city): MapPackDownloads.addToClue(city, text)
        case let .part(part): MapPackDownloads.addToClue(part, text)
        case .extra: break
        }
    }

    private static func way(of target: Target) -> String? {
        switch target {
        case let .city(city): MapPackDownloads.way(city)
        case let .part(part): MapPackDownloads.way(part)
        case .extra: nil
        }
    }

    private static func noteWay(_ target: Target, _ text: String?) {
        switch target {
        case let .city(city): MapPackDownloads.noteWay(city, text)
        case let .part(part): MapPackDownloads.noteWay(part, text)
        case .extra: break
        }
    }

    private static func updateStillEarlier(of target: Target) -> Bool {
        switch target {
        case let .city(city): MapPackDownloads.updateStillEarlier(city)
        case let .part(part): MapPackDownloads.updateStillEarlier(part)
        case .extra: false
        }
    }

    private static func noteUpdateStillEarlier(_ target: Target, _ stillEarlier: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteUpdateStillEarlier(city, stillEarlier)
        case let .part(part): MapPackDownloads.noteUpdateStillEarlier(part, stillEarlier)
        case .extra: break
        }
    }

    private static func forgetForCleanRetry(_ target: Target) {
        switch target {
        case let .city(city): MapPackDownloads.forgetBase(city)
        case let .part(part): MapPackDownloads.forget(part)
        case .extra: break
        }
    }

    /// Decision 1413 / 1792: removes damaged app-owned copies of `target`
    /// under `owned` so `Copier` can refresh them from the system download.
    private static func removeDamagedFiles(_ target: Target, within owned: [URL]) -> MapPackCleanup {
        switch target {
        case let .city(city): MapPackDownloads.removeDamagedFiles(city, within: owned)
        case let .part(part): MapPackDownloads.removeDamagedFiles(part, within: owned)
        case .extra: MapPackCleanup()
        }
    }

    private static func isRemoved(_ target: Target) -> Bool {
        switch target {
        case let .city(city):
            return MapPackChoices.removed().contains(city)
        case let .part(part):
            return MapPackChoices.removed().contains(part.city) || MapPackChoices.removedParts().contains(part.folder)
        case .extra:
            return false
        }
    }

    private static func hasUsablePack(_ target: Target) -> Bool {
        switch target {
        case let .city(city):
            return MapPackDownloads.pack(city) != nil
        case let .part(part):
            return MapPackDownloads.pack(part.city)?.activeParts?.contains(part.folder) == true
        case .extra:
            return false
        }
    }

    // MARK: - Decision 1812: retry fuse, copy budget & refresh hint bridges

    private static let resolvedVersions = OSAllocatedUnfairLock(initialState: [String: Int]())
    private static let retryFuseLock = OSAllocatedUnfairLock(initialState: ())
    private static let copyBudgetLock = OSAllocatedUnfairLock(initialState: ())

    private static func refusalObservation(of target: Target) -> MapPackRefusalObservation? {
        switch target {
        case let .city(city): MapPackDownloads.refusalObservation(city)
        case let .part(part): MapPackDownloads.refusalObservation(part)
        case .extra: nil
        }
    }

    private static func noteRefreshed(_ target: Target, _ refreshed: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteRefreshed(city, refreshed)
        case let .part(part): MapPackDownloads.noteRefreshed(part, refreshed)
        case .extra: break
        }
    }

    private static func noteFuseBlocked(_ target: Target, _ blocked: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteFuseBlocked(city, blocked)
        case let .part(part): MapPackDownloads.noteFuseBlocked(part, blocked)
        case .extra: break
        }
    }

    private static func noteCopyBudgetExceeded(_ target: Target, _ exceeded: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteCopyBudgetExceeded(city, exceeded)
        case let .part(part): MapPackDownloads.noteCopyBudgetExceeded(part, exceeded)
        case .extra: break
        }
    }

    private static func noteRetryLimitReached(_ target: Target, _ reached: Bool) {
        switch target {
        case let .city(city): MapPackDownloads.noteRetryLimitReached(city, reached)
        case let .part(part): MapPackDownloads.noteRetryLimitReached(part, reached)
        case .extra: break
        }
    }

    private static func manifestBytes(for target: Target) -> Int64 {
        guard let city = target.city, let manifest = MapPack.carriedManifest(city) else { return 0 }
        switch target {
        case .city:
            // Decision 1828 (L3-01): `pack.json` is copied too; without it
            // the second whole copy of a day stopped at its last file.
            return MapPackDownloads.baseBytes(listedIn: manifest) + Int64(manifest.count)
        case let .part(part):
            return MapPackDownloads.partBytes(part.folder, listedIn: manifest)
        case .extra:
            return 0
        }
    }

    private static func localVersionIfKnown(of target: Target) -> Int? {
        if #available(iOS 27.2, *) {
            return try? AssetPackManager.shared.localVersion(ofAssetPackWithID: target.assetPackID)
        }
        return nil
    }

    private static func knownVersion(of target: Target) -> Int {
        if let local = localVersionIfKnown(of: target) { return local }
        return resolvedVersions.withLock { $0[target.assetPackID] ?? 0 }
    }

    private static func retryFuseKey(
        for target: Target,
        refusal: MapPackDownloads.Refusal,
        observation: MapPackRefusalObservation?
    ) -> MapPackRetryFuse.Key {
        MapPackRetryFuse.Key(
            target: target.folderName,
            version: knownVersion(of: target),
            refusal: refusal,
            listedBytes: observation?.listedBytes,
            actualBytes: observation?.actualBytes
        )
    }

    private static func evaluateRetryFuse(
        for target: Target,
        refusal: MapPackDownloads.Refusal,
        observation: MapPackRefusalObservation?,
        kind: MapPackRetryFuse.Kind,
        now: Date = Date()
    ) -> (key: MapPackRetryFuse.Key, decision: MapPackRetryFuse.Decision) {
        let key = retryFuseKey(for: target, refusal: refusal, observation: observation)
        let decision = retryFuseLock.withLock { _ -> MapPackRetryFuse.Decision in
            let fuse = MapPackRetryFuse.load()
            return fuse.evaluate(key: key, observation: observation, kind: kind, now: now)
        }
        return (key, decision)
    }

    private static func recordRetryFuse(key: MapPackRetryFuse.Key, kind: MapPackRetryFuse.Kind, now: Date = Date()) {
        retryFuseLock.withLock { _ in
            var fuse = MapPackRetryFuse.load()
            fuse.recordRefetch(key: key, kind: kind, now: now)
            fuse.save()
        }
    }

    /// Decision 2613: takes the one clean retry a day `target` has by itself
    /// (two at the player's word) after its fetch failed outright, as with
    /// Commerce -88404. Whether it may be removed and fetched whole.
    private static func claimFailedFetchRetry(_ target: Target, kind: MapPackRetryFuse.Kind, now: Date = Date()) -> Bool {
        let decision = retryFuseLock.withLock { _ -> MapPackRetryFuse.Decision in
            var fuse = MapPackRetryFuse.load()
            let decision = fuse.claimRefetch(key: .failedFetch(of: target.folderName), kind: kind, now: now)
            fuse.save()
            return decision
        }
        if !decision.allowsRefetch {
            showFuseNotice(for: target, now: now)
            log.notice("map pack \(target.assetPackID, privacy: .public) clean retry blocked by retry fuse: \(decision.logTag, privacy: .public)")
        }
        return decision.allowsRefetch
    }

    /// Keeps that `target`, removed and fetched whole, was still refused, and
    /// has the settings say what the fuse makes of it. Decision 1828 (L3-01):
    /// one only short of today's copy budget is not counted against the pack.
    private static func recordRefusedRefetch(_ target: Target, key: MapPackRetryFuse.Key, kind: MapPackRetryFuse.Kind, taken: Taken) {
        guard let refusal = taken.refusal, !taken.outOfCopyBudget else { return }
        recordRetryFuse(key: key, kind: kind)
        let observation = refusalObservation(of: target)
        if observation?.isManifestServerMismatch == true {
            recordManifestMismatch(key: retryFuseKey(for: target, refusal: refusal, observation: observation))
        }
        showFuseNotice(for: target)
    }

    private static func recordManifestMismatch(key: MapPackRetryFuse.Key, now: Date = Date()) {
        retryFuseLock.withLock { _ in
            var fuse = MapPackRetryFuse.load()
            fuse.recordManifestMismatch(key: key, appVersion: appVersion, now: now)
            fuse.save()
        }
    }

    /// Decision 1828 (L3-02): this version of the app, for the fuse.
    private static let appVersion: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }()

    /// Decision 1828 (L3-02): takes the one check of the server a day (or an
    /// app version) allows a pack whose manifest does not match its files.
    private static func claimMismatchRecheck(_ target: Target, now: Date = Date()) -> Bool {
        retryFuseLock.withLock { _ -> Bool in
            var fuse = MapPackRetryFuse.load()
            let due = fuse.claimMismatchRecheck(target: target.folderName, appVersion: appVersion, now: now)
            fuse.save()
            return due
        }
    }

    private static func resetRetryFuse(for target: Target) {
        retryFuseLock.withLock { _ in
            var fuse = MapPackRetryFuse.load()
            fuse.reset(target: target.folderName)
            fuse.save()
        }
    }

    /// Decision 1828 (L3-08): has the settings say what the retry fuse now
    /// makes of `target`: that it does not match this version of the game,
    /// to try again tomorrow, or nothing.
    private static func showFuseNotice(for target: Target, now: Date = Date()) {
        let notice = retryFuseLock.withLock { _ in
            MapPackRetryFuse.load().notice(target: target.folderName, now: now)
        }
        noteFuseBlocked(target, notice == .versionMismatch)
        noteRetryLimitReached(target, notice == .tryTomorrow)
    }

    private static func shouldSkipAutoFetchAtLaunch(_ target: Target, refusal: MapPackDownloads.Refusal, now: Date = Date()) -> Bool {
        let observation = refusalObservation(of: target)
        if let observation, observation.isManifestServerMismatch {
            // Decision 1828 (L3-02): once a day, or once in a new version of
            // the app, `fetch` asks the server for a mended version.
            let recheckDue = retryFuseLock.withLock { _ in
                MapPackRetryFuse.load().isMismatchRecheckDue(target: target.folderName, appVersion: appVersion, now: now)
            }
            if recheckDue { return false }
            let key = retryFuseKey(for: target, refusal: refusal, observation: observation)
            recordManifestMismatch(key: key, now: now)
            showFuseNotice(for: target, now: now)
            return true
        }
        let skip = retryFuseLock.withLock { _ -> Bool in
            MapPackRetryFuse.load().shouldSkipAutoFetchAtLaunch(
                target: target.folderName,
                version: localVersionIfKnown(of: target),
                refusal: refusal,
                listedBytes: observation?.listedBytes,
                actualBytes: observation?.actualBytes,
                now: now
            )
        }
        showFuseNotice(for: target, now: now)
        return skip
    }

    private static func canCopyBytes(_ bytes: Int64, pack: String, manifestBytes: Int64, now: Date = Date()) -> Bool {
        copyBudgetLock.withLock { _ in
            var budget = MapPackCopyBudget.load()
            let allowed = budget.canWrite(bytes: bytes, pack: pack, manifestBytes: manifestBytes, now: now)
            budget.save()
            return allowed
        }
    }

    private static func recordCopiedBytes(_ bytes: Int64, pack: String, now: Date = Date()) {
        copyBudgetLock.withLock { _ in
            var budget = MapPackCopyBudget.load()
            budget.recordWrite(bytes: bytes, pack: pack, now: now)
            budget.save()
        }
    }

    /// Decision 1828 (L3-01): whether `target` may be removed and fetched
    /// whole. Not while the app keeps copies of it that today's copy budget
    /// could not make again: the map would stay unreadable until tomorrow.
    /// Decision 2557 (P1-5): nor while offline. Decision 2580: nor where the
    /// room its removal gives back is not enough for it; that is thrown, for
    /// the player to be told of the room and not of the copy budget.
    private static func mayRemoveForRefetch(_ target: Target) throws -> Bool {
        if NetworkReachability.shared.isOfflineNow {
            log.notice("map pack \(target.assetPackID, privacy: .public) not removed: device is offline")
            return false
        }
        if let city = target.city {
            let admission = downloadAdmission(
                for: target, of: city, network: NetworkReachability.shared.latestKind ?? .wifi, willDeleteBeforeDownload: true
            )
            if case let .blockedInsufficientSpace(shortfallBytes) = admission {
                log.notice("map pack \(target.assetPackID, privacy: .public) not removed: \(shortfallBytes) B short of room to fetch it again")
                throw FetchError.insufficientStorage(shortfallBytes: shortfallBytes)
            }
            if admission != .allowed {
                log.notice("map pack \(target.assetPackID, privacy: .public) not removed: storage/network admission blocked")
                return false
            }
        }
        guard let folder = copiesFolder?.appendingPathComponent(target.folderName, isDirectory: true),
              FileManager.default.fileExists(atPath: folder.path)
        else { return true }
        let bytes = manifestBytes(for: target)
        if canCopyBytes(bytes, pack: target.folderName, manifestBytes: bytes) { return true }
        noteCopyBudgetExceeded(target, true)
        addToClue(target, "daily copy budget too low to copy it again; kept")
        log.notice("map pack \(target.assetPackID, privacy: .public) not removed: today's copy budget could not copy it again")
        return false
    }

    /// Decision 1828 (L3-01): reads `target` from the copies the app kept,
    /// whatever version they are of; why not otherwise.
    private static func takeKeptCopies(_ target: Target) -> MapPackDownloads.Refusal? {
        guard let copies = copiesFolder, let city = target.city else { return .noManifest }
        let own = copies.appendingPathComponent(city.packFolder, isDirectory: true)
        let locators: [MapPackDownloads.Locator] = [{ MapPack.place(of: $0, root: own) }]
        return switch target {
        case let .city(city):
            MapPackDownloads.use(city, locators: locators, expected: nil, removedParts: MapPackChoices.removedParts())
        case let .part(part):
            MapPackDownloads.usePart(part, locators: locators, expected: nil)
        case .extra:
            .noManifest
        }
    }

    /// Decision 1828 (L3-06): this launch's name in the files it copies to.
    private static let stagingRun = UUID().uuidString

    /// Decision 1828 (L3-06) & 2557 (P1-5): removes the half copies and
    /// sibling staging directories an earlier launch left behind.
    private static func removeLeftoverStagings() {
        guard let copies = copiesFolder else { return }
        let roots = [copies.deletingLastPathComponent(), copies]
        for folder in roots {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { continue }
            for name in MapPackCopyBudget.leftoverStagings(among: names, run: stagingRun) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    // MARK: - Decision 2557 (P1-5): lightweight NWPathMonitor & preflight admission

    /// Lightweight `NWPathMonitor` state tracker so offline / airplane-mode
    /// downloads fail immediately without waiting for the 60-second deadline.
    private final class NetworkReachability: @unchecked Sendable {
        static let shared = NetworkReachability()

        private struct State {
            var started = false
            var current: NetworkKind?
            var waiters: [CheckedContinuation<NetworkKind, Never>] = []
        }

        private let lock = OSAllocatedUnfairLock(initialState: State())
        private let monitor = NWPathMonitor()
        private let queue = DispatchQueue(label: "map-packs.network-path", qos: .utility)

        var latestKind: NetworkKind? {
            lock.withLock { $0.current }
        }

        var isOfflineNow: Bool {
            latestKind == .offline
        }

        func start() {
            let shouldStart = lock.withLock { state -> Bool in
                guard !state.started else { return false }
                state.started = true
                return true
            }
            guard shouldStart else { return }
            monitor.pathUpdateHandler = { [weak self] path in
                self?.update(path)
            }
            monitor.start(queue: queue)
        }

        private func update(_ path: NWPath) {
            let kind: NetworkKind
            if path.status != .satisfied {
                kind = .offline
            } else if path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi) && !path.usesInterfaceType(.wiredEthernet) {
                kind = .cellular
            } else {
                kind = .wifi
            }
            let waiters = lock.withLock { state -> [CheckedContinuation<NetworkKind, Never>] in
                state.current = kind
                let pending = state.waiters
                state.waiters.removeAll()
                return pending
            }
            for waiter in waiters { waiter.resume(returning: kind) }
        }

        func currentKind() async -> NetworkKind {
            start()
            if let known = lock.withLock({ $0.current }) {
                return known
            }
            return await withCheckedContinuation { continuation in
                let immediate = lock.withLock { state -> NetworkKind? in
                    if let known = state.current { return known }
                    state.waiters.append(continuation)
                    return nil
                }
                if let immediate {
                    continuation.resume(returning: immediate)
                    return
                }
                queue.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                    guard let self else { return }
                    let fallback = self.lock.withLock { state -> [CheckedContinuation<NetworkKind, Never>] in
                        guard state.current == nil else { return [] }
                        let pending = state.waiters
                        state.waiters.removeAll()
                        return pending
                    }
                    for waiter in fallback { waiter.resume(returning: .wifi) }
                }
            }
        }
    }

    /// How much is free where the app keeps its copies.
    private static func availableDiskBytes() -> Int64? {
        let storageURL = copiesFolder?.deletingLastPathComponent() ?? URL(fileURLWithPath: NSHomeDirectory())
        return MapPackAtomicInstaller.availableDiskBytes(at: storageURL)
    }

    /// Decision 2580: whether there is room for `target`'s pack by its real
    /// size, and a network. Decision 2613: what is on the device of it counts
    /// as room only where it goes first (`willDeleteBeforeDownload`): an
    /// update lies beside it until it is whole. It is measured only where the
    /// pack does not fit without.
    private static func downloadAdmission(
        for target: Target, of city: OverseasMap, network: NetworkKind, willDeleteBeforeDownload: Bool
    ) -> MapPackAtomicInstaller.AdmissionVerdict {
        let freeBytes = availableDiskBytes()
        let requiredBytes = manifestBytes(for: target)
        func verdict(replacedBytes: Int64) -> MapPackAtomicInstaller.AdmissionVerdict {
            MapPackAtomicInstaller.evaluateDownloadAdmission(
                city: city,
                freeBytes: freeBytes,
                network: network,
                requiredBytesOverride: requiredBytes > 0 ? requiredBytes : nil,
                replacedBytes: replacedBytes,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }
        let beside = verdict(replacedBytes: 0)
        guard willDeleteBeforeDownload, case .blockedInsufficientSpace = beside else { return beside }
        return verdict(replacedBytes: replacedBytes(of: target))
    }

    /// Decision 2580: the bytes of `target`'s pack on the device now, the
    /// system's and the app's own copies, which removing it gives back.
    private static func replacedBytes(of target: Target) -> Int64 {
        let copies = copiesFolder.map {
            MapPackAtomicInstaller.fileBytes(under: $0.appendingPathComponent(target.folderName, isDirectory: true))
        } ?? 0
        let files = sharedFolder.map { MapPackDownloads.mapPackFiles(under: $0) } ?? [:]
        let system = files.filter { $0.key.hasPrefix("MapPacks/\(target.folderName)/") }.values.reduce(Int64(0)) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return MapPackAtomicInstaller.replacedBytes(
            copyBytes: copies, systemBytes: system, listedBytes: manifestBytes(for: target), isOnDevice: isOnDevice(target)
        )
    }

    /// Decision 2557 (P1-5): verifies network reachability (`NWPathMonitor`)
    /// and real available disk capacity
    /// (`volumeAvailableCapacityForImportantUsageKey`) through
    /// `OfflineMapCacheBudgetEngine.evaluateDownloadAdmission` BEFORE fetching
    /// or deleting any existing pack.
    private static func preflightDownloadAdmission(for target: Target) async throws {
        guard let city = target.city else { return }
        let network = await NetworkReachability.shared.currentKind()
        switch downloadAdmission(for: target, of: city, network: network, willDeleteBeforeDownload: false) {
        case .allowed:
            return
        case .blockedOffline:
            throw FetchError(text: "offline: network unavailable", stalled: false)
        case let .blockedInsufficientSpace(shortfallBytes):
            throw FetchError.insufficientStorage(shortfallBytes: shortfallBytes)
        case .rejectedManifest:
            throw FetchError(text: "invalid pack manifest budget", stalled: true)
        }
    }

    /// The targets being fetched, each by one task, and the pause each
    /// task is in between two tries; MAP-PACK-UPDATE: those asked for
    /// again while their task was busy, and those whose pack is to be
    /// removed and fetched whole if its new version does not come.
    private struct Fetching: Sendable {
        var targets: Set<Target> = []
        var pauses: [Target: Task<Void, Never>] = [:]
        var askedAgain: Set<Target> = []
        var refetch: Set<Target> = []
        var manualUpdate: Set<Target> = []
        /// Decision 1812 (P1-D): targets being updated or redownloaded (not
        /// clean first-time downloads) so Settings shows the gentle reopen hint.
        var refreshed: Set<Target> = []
        var lastLooks: [Target: Date] = [:]
        /// Decision 1331: those the player cancelled while they were
        /// fetched: the fetch stops at its next look.
        var cancelled: Set<Target> = []
    }

    private static let fetching = OSAllocatedUnfairLock(initialState: Fetching())

    /// What one try to fetch a target's pack came to.
    private enum Outcome: Equatable {
        /// Taken, or refused for good: nothing more to ask.
        case done
        /// MAP-PACK-UPDATE: an earlier version is read; the one the app
        /// lists did not come yet.
        case earlier
        /// Nothing came (no network): asked again while the app is open.
        case failed
        /// Decision 1288: the download stood still at its start
        /// (``MapPackStallWatch``): not asked again until the player says
        /// so (Try Again), nor does it hold up the packs waiting behind it.
        /// Decision 2613: nor one the app cannot mend by asking again: a full
        /// disk, or the system's broken cache (``MapPackRecovery``).
        case stalled
        /// Decision 2613: the download stood still past its start: asked
        /// again by itself a few times, deleting nothing.
        case stoodStill(MapPackStall)
    }

    /// Decision 2613: a fetch of a pack and its removal, one after the other.
    private static let exclusion = MapPackExclusion<Target>()

    // MARK: - Decision 1288: one pack asked of the system at a time

    /// The waiting line, and how each one waiting is woken: `true` when
    /// its turn comes, `false` when it was taken out of the line.
    private struct Turns: Sendable {
        var queue = MapPackDownloadQueue<Target>()
        var wakers: [Target: CheckedContinuation<Bool, Never>] = [:]
    }

    private static let turns = OSAllocatedUnfairLock(initialState: Turns())

    /// Waits for `target`'s turn to ask the system for its pack: at once
    /// when no other is asked, otherwise once those before it are done
    /// (0.6.0 (167): six Kansai packs asked at once opened six extraction
    /// pipelines in the system's daemon). `false` when it was taken out of
    /// the line meanwhile (``cancel(_:)-swift.type.method``, or removed).
    private static func waitForTurn(_ target: Target) async -> Bool {
        await withCheckedContinuation { (waker: CheckedContinuation<Bool, Never>) in
            let now = turns.withLock { state -> Bool in
                if state.queue.ask(target) { return true }
                state.wakers[target] = waker
                return false
            }
            if now {
                waker.resume(returning: true)
            } else {
                noteQueued(target, true)
                log.notice("map pack \(target.assetPackID, privacy: .public) waits for its turn")
            }
        }
    }

    /// `target`'s turn is over; the next one waiting is woken.
    private static func endTurn(_ target: Target) {
        let next = turns.withLock { state -> (Target, CheckedContinuation<Bool, Never>)? in
            guard let next = state.queue.finish(target) else { return nil }
            guard let waker = state.wakers.removeValue(forKey: next) else { return nil }
            return (next, waker)
        }
        guard let next else { return }
        noteQueued(next.0, false)
        next.1.resume(returning: true)
    }

    /// Takes `target` out of the waiting line. Whether it was waiting.
    @discardableResult
    private static func leaveQueue(_ target: Target) -> Bool {
        let waker = turns.withLock { state -> CheckedContinuation<Bool, Never>? in
            guard state.queue.cancel(target) else { return nil }
            return state.wakers.removeValue(forKey: target)
        }
        guard let waker else { return false }
        noteQueued(target, false)
        waker.resume(returning: false)
        return true
    }

    /// Decision 1288: the player cancels `city`'s download while it waits
    /// for its turn: it is not fetched, nor at the next launch. Decision
    /// 1331: or while it downloads: it stops within seconds, and its turn
    /// goes to the next one waiting.
    static func cancel(_ city: OverseasMap) {
        if leaveQueue(.city(city)) {
            settleCancelled(.city(city))
        } else {
            cancelRunning(.city(city))
        }
        // Its prefectures waiting behind it do not come without it.
        for part in city.parts where leaveQueue(.part(part)) { settleCancelled(.part(part)) }
    }

    /// Decision 1288: the player cancels `part`'s download while it waits.
    /// Decision 1331: or while it downloads.
    static func cancel(_ part: MapPackPart) {
        if leaveQueue(.part(part)) {
            settleCancelled(.part(part))
        } else {
            cancelRunning(.part(part))
        }
    }

    /// Decision 1331: stops `target`'s fetch, which is not waiting in the
    /// line: one being fetched stops at its next look (within five
    /// seconds while it downloads), one pausing between two tries stops
    /// at once; one with no fetch at all is settled now.
    private static func cancelRunning(_ target: Target) {
        let running = fetching.withLock { state -> Bool in
            guard state.targets.contains(target) else { return false }
            state.cancelled.insert(target)
            state.askedAgain.remove(target)
            state.refetch.remove(target)
            state.manualUpdate.remove(target)
            state.refreshed.remove(target)
            state.pauses[target]?.cancel()
            return true
        }
        if !running, status(of: target) == .downloading { settleCancelled(target) }
        log.notice("map pack \(target.assetPackID, privacy: .public) cancelled by the player while it was fetched")
    }

    /// Decision 1331: whether the player cancelled `target`'s fetch.
    private static func isCancelled(_ target: Target) -> Bool {
        fetching.withLock { $0.cancelled.contains(target) }
    }

    /// Decision 1343: whether `target` was asked for again since the
    /// player's last cancel of it (a cancel clears the ask).
    private static func isAskedAgain(_ target: Target) -> Bool {
        fetching.withLock { $0.askedAgain.contains(target) }
    }

    /// Decision 1331: throws ``MapPackCancelled`` when the player
    /// cancelled `target`'s fetch.
    private static func checkCancelled(_ target: Target) throws {
        if isCancelled(target) { throw MapPackCancelled() }
    }

    /// Decision 1331: `error`, thrown on when it is the player's cancel, so
    /// no step of a fetch takes it for a failure to mend.
    private static func rethrowIfCancelled(_ error: Error) throws {
        if error is MapPackCancelled { throw error }
    }

    /// How a target taken out of the line stands: the version on the device
    /// when there is one, otherwise not asked for (and not wanted).
    private static func settleCancelled(_ target: Target) {
        if hasUsablePack(target) {
            note(target, .earlier)
        } else {
            switch target {
            case let .city(city):
                MapPackChoices.set(city, wanted: false)
            case let .part(part):
                MapPackChoices.set(part, wanted: false)
            case .extra:
                break
            }
            note(target, .notAsked)
        }
        log.notice("map pack \(target.assetPackID, privacy: .public) taken out of the line by the player")
    }

    /// Fetches `target`'s pack, and again while it fails (no network): after
    /// 15 seconds, then twice as long each time, up to five minutes; until
    /// it is taken, or the player removes it. MAP-PACK-UPDATE: while an
    /// earlier version is read, ``MapPackChoices/triesWhileEarlier`` times
    /// (then again when the app comes back, ``lookForNewVersions()``).
    /// One task a target: asked again while it pauses between two tries, it
    /// tries at once; asked again while it tries, it tries once more
    /// rather than stop. `refetch`: at the player's word (the settings'
    /// Update), a pack whose new version does not come is removed and
    /// fetched whole, as removing and downloading it again does.
    private static func keepFetching(_ target: Target, refetch: Bool = false, manualUpdate: Bool = false, isRefresh: Bool = false) {
        let isNew = fetching.withLock { state -> Bool in
            if refetch { state.refetch.insert(target) }
            if manualUpdate { state.manualUpdate.insert(target) }
            if isRefresh { state.refreshed.insert(target) }
            if state.targets.insert(target).inserted { return true }
            state.askedAgain.insert(target)
            state.pauses[target]?.cancel()
            return false
        }
        guard isNew else { return }
        Task.detached(priority: .userInitiated) {
            var seconds: UInt64 = 15
            var earlierTries = 0
            var stallRetries = 0
            while true {
                // Decision 1288: one pack asked of the system at a time; one
                // taken out of the line (or removed) meanwhile stops here.
                let turn = await waitForTurn(target)
                if !turn || isRemoved(target) {
                    if turn { endTurn(target) }
                    fetching.withLock { state in
                        state.targets.remove(target)
                        state.askedAgain.remove(target)
                        state.refetch.remove(target)
                        state.manualUpdate.remove(target)
                        state.refreshed.remove(target)
                        // Decision 2613: a cancel is not kept for the next ask.
                        state.cancelled.remove(target)
                    }
                    return
                }
                let (refetching, updatingByPlayer, refreshing) = fetching.withLock { state -> (Bool, Bool, Bool) in
                    state.askedAgain.remove(target)
                    return (
                        state.refetch.remove(target) != nil,
                        state.manualUpdate.remove(target) != nil,
                        state.refreshed.remove(target) != nil
                    )
                }
                // Decision 2613: one the player is removing waits for that.
                let outcome = await exclusion.run(target) { () async -> Outcome in
                    guard !isRemoved(target) else { return .done }
                    return await fetch(target, refetch: refetching, manualUpdate: updatingByPlayer, isRefresh: refreshing)
                }
                // Decision 1331: the turn is given back however the fetch ended.
                // Decision 1341: a cancel is kept to the end of this try, so
                // it is not tried again (0.6.0 (169) review).
                let cancelled = fetching.withLock { $0.cancelled.remove(target) != nil }
                endTurn(target)
                let removed = isRemoved(target)
                if outcome == .earlier { earlierTries += 1 }
                // Decision 2613: one that stood still past its start goes to
                // the end of the line, a few times.
                var asksAgain = false
                if case let .stoodStill(stall) = outcome {
                    asksAgain = MapPackRecovery.asksAgain(after: stall, retries: stallRetries)
                    stallRetries += 1
                }
                let gaveUp = if case .stoodStill = outcome { !asksAgain } else { outcome == .stalled }
                let finished = outcome == .done || gaveUp || earlierTries >= MapPackChoices.triesWhileEarlier
                if removed || finished || cancelled {
                    // Asked again while it tried: once more, at once.
                    let stops = fetching.withLock { state -> Bool in
                        guard MapPackRetry.stops(
                            finished: finished, removed: removed, cancelled: cancelled, askedAgain: state.askedAgain.contains(target)
                        ) else { return false }
                        state.targets.remove(target)
                        state.askedAgain.remove(target)
                        state.refetch.remove(target)
                        state.manualUpdate.remove(target)
                        state.refreshed.remove(target)
                        return true
                    }
                    if stops {
                        // Decision 1341: one cancelled whose try ended on
                        // its own stands as one taken out of the line.
                        if cancelled, !removed, outcome != .done { settleCancelled(target) }
                        return
                    }
                    seconds = 15
                    earlierTries = 0
                    stallRetries = 0
                    continue
                }
                if refreshing {
                    fetching.withLock { _ = $0.refreshed.insert(target) }
                }
                let pause = Task<Void, Never> { [seconds] in
                    try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                }
                fetching.withLock { state in
                    state.pauses[target] = pause
                    if state.askedAgain.contains(target) { pause.cancel() }
                }
                await pause.value
                fetching.withLock { $0.pauses[target] = nil }
                // Decision 1341: cancelled while it paused between two
                // tries: it stops here, unless it was asked for again since.
                let cancelledInPause = fetching.withLock { state -> Bool in
                    guard state.cancelled.remove(target) != nil else { return false }
                    guard !state.askedAgain.contains(target) else { return false }
                    state.targets.remove(target)
                    state.refetch.remove(target)
                    state.manualUpdate.remove(target)
                    state.refreshed.remove(target)
                    return true
                }
                if cancelledInPause {
                    if !isRemoved(target) { settleCancelled(target) }
                    return
                }
                // Asked again meanwhile: the pauses start short again.
                if pause.isCancelled {
                    seconds = 15
                    earlierTries = 0
                    stallRetries = 0
                } else {
                    seconds = min(seconds * 2, 300)
                    // Decision 2613: the settings show it going on.
                    if asksAgain, case .failed = status(of: target) { note(target, .downloading) }
                }
            }
        }
    }

    /// MAP-PACK-UPDATE: asks again for the new version of each pack (city or
    /// optional prefecture part) read from an earlier one, when the app comes
    /// back to the foreground (at most every ``MapPackChoices/lookAgainSeconds``).
    static func lookForNewVersions(now: Date = Date()) {
        guard isAvailable else { return }
        let removed = MapPackChoices.removed()
        let removedParts = MapPackChoices.removedParts()
        var targets: [Target] = []
        for city in OverseasMap.allCases where OverseasMaps.open.contains(city) && !removed.contains(city) {
            targets.append(.city(city))
            if city.supportsPartDownloads {
                for part in city.parts where !removedParts.contains(part.folder) {
                    targets.append(.part(part))
                }
            }
        }
        for target in targets {
            let current = status(of: target)
            let due = fetching.withLock { state -> Bool in
                // Decision 2613: one being fetched now, or in the line, is
                // not asked for twice over; one between two tries is.
                guard !state.targets.contains(target) || state.pauses[target] != nil else { return false }
                guard MapPackChoices.looksAgain(current, lastLook: state.lastLooks[target], now: now) else { return false }
                state.lastLooks[target] = now
                return true
            }
            if due {
                // Decision 2266: or was not copied whole for want of budget.
                log.notice("map pack \(target.assetPackID, privacy: .public) \(current.reportText, privacy: .public); asking for it again")
                keepFetching(target, isRefresh: current == .earlier)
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
        keepFetching(.city(city), refetch: refetch, manualUpdate: true, isRefresh: true)
    }

    /// Decision 1229: fetches the new version of an optional prefecture part
    /// at the player's word.
    static func update(_ part: MapPackPart, refetch: Bool) {
        guard isAvailable else { return }
        MapPackDownloads.note(part, .downloading)
        keepFetching(.part(part), refetch: refetch, manualUpdate: true, isRefresh: true)
    }

    /// MAP-PACK-MANAGE: removes `city`'s pack (and all of its optional parts)
    /// from the device at the player's word; the game stops reading it at once.
    /// Whether it went.
    static func remove(_ city: OverseasMap) async -> Bool {
        guard isAvailable, !city.isCarried else { return false }
        let target = Target.city(city)
        // Decision 2613: the player's word first, so that nothing fetches or
        // takes it from here on (nor at the next launch, if the app stops
        // meanwhile: it is removed then).
        let wasWanted = MapPackChoices.wanted().contains(city)
        MapPackChoices.set(city, removed: true)
        // Decision 1118: nor is it fetched at the next launch.
        MapPackChoices.set(city, wanted: false)
        // Decision 1288: not fetched once its turn comes. Decision 1331:
        // nor goes on being fetched, holding the turn of those behind it.
        if !leaveQueue(target) { cancelRunning(target) }
        for part in city.parts where !leaveQueue(.part(part)) { cancelRunning(.part(part)) }
        // Decision 2613: then once the fetch under way has ended.
        let outcome = await exclusion.run(target) { () async -> MapPackRemoval? in
            guard isRemoved(target) else { return nil }
            do {
                try await removePack(city.assetPackID, from: AssetPackManager.shared)
            } catch {
                log.notice("map pack \(city.assetPackID, privacy: .public) not removed: \(String(describing: error), privacy: .public)")
                return .kept
            }
            let errors = removeCopies(target)
            resetRetryFuse(for: target)
            // No longer read, before a fetch asked for since may take it.
            MapPackDownloads.forgetBase(city)
            return MapPackRemoval(systemRemoved: true, copyErrors: errors)
        }
        guard let outcome else {
            log.notice("map pack \(city.assetPackID, privacy: .public) asked for again before its removal; kept")
            return false
        }
        guard outcome != .kept else {
            if isRemoved(target) {
                MapPackChoices.set(city, removed: false)
                MapPackChoices.set(city, wanted: wasWanted)
                settleKept(target)
                for part in city.parts { settleKept(.part(part)) }
            }
            // Decision 1331: the settings say so.
            MapPackDownloads.noteRemoval(city, failed: true)
            return false
        }
        // Decision 991 & 1229: remove every optional prefecture part too,
        // without failing if an un-downloaded optional part is absent.
        // Decision 1331: one on the device that did not go is said so.
        var partsLeft: [(MapPackPart, String)] = []
        for part in city.parts {
            let problem = await exclusion.run(Target.part(part)) { () async -> String? in
                guard isRemoved(.part(part)) else { return nil }
                do {
                    try await removePack(part.assetPackID, from: AssetPackManager.shared)
                } catch {
                    let st = MapPackDownloads.status(part)
                    if st == .downloaded || st == .earlier || isOnDevice(.part(part)) {
                        log.notice("map pack \(part.assetPackID, privacy: .public) not removed with city: \(String(describing: error), privacy: .public)")
                        _ = removeCopies(.part(part))
                        return describeError(error)
                    }
                }
                resetRetryFuse(for: .part(part))
                let errors = removeCopies(.part(part))
                return errors.isEmpty ? nil : "copies: \(errors.joined(separator: "; "))"
            }
            if let problem { partsLeft.append((part, problem)) }
        }
        // Decision 2613: asked for again while it went: it is being fetched.
        guard isRemoved(target) else { return false }
        for part in city.parts {
            MapPackChoices.set(part, wanted: false)
            MapPackChoices.set(part, removed: false)
        }
        MapPackDownloads.forget(city)
        MapPackDownloads.note(city, .removed)
        for part in city.parts {
            MapPackDownloads.note(part, .notAsked)
        }
        for (part, error) in partsLeft {
            MapPackDownloads.note(part, .failed("remove: \(error)"))
            MapPackDownloads.noteRemoval(part, failed: true)
        }
        let allGone = partsLeft.isEmpty && !outcome.failed
        MapPackDownloads.noteRemoval(city, failed: !allGone)
        log.notice("map pack \(city.assetPackID, privacy: .public) removed by the player\(allGone ? "" : ", not all of it", privacy: .public)")
        return allGone
    }

    /// Decision 1229: removes a single optional prefecture part from the
    /// device without disturbing the base pack or sibling prefectures.
    static func remove(_ part: MapPackPart) async -> Bool {
        guard isAvailable, !part.city.isCarried else { return false }
        let target = Target.part(part)
        // Decision 2613: as for a city: the player's word, then the cancel,
        // then the end of the fetch under way, then the removal.
        let wasWanted = MapPackChoices.wantedParts().contains(part.folder)
        MapPackChoices.set(part, removed: true)
        MapPackChoices.set(part, wanted: false)
        if !leaveQueue(target) { cancelRunning(target) }
        let outcome = await exclusion.run(target) { () async -> MapPackRemoval? in
            guard isRemoved(target) else { return nil }
            do {
                try await removePack(part.assetPackID, from: AssetPackManager.shared)
            } catch {
                log.notice("map pack \(part.assetPackID, privacy: .public) not removed: \(String(describing: error), privacy: .public)")
                return .kept
            }
            let errors = removeCopies(target)
            resetRetryFuse(for: target)
            // No longer read, before a fetch asked for since may take it.
            MapPackDownloads.forget(part)
            if !isRemoved(target) { MapPackDownloads.note(part, .downloading) }
            return MapPackRemoval(systemRemoved: true, copyErrors: errors)
        }
        guard let outcome else {
            log.notice("map pack \(part.assetPackID, privacy: .public) asked for again before its removal; kept")
            return false
        }
        guard outcome != .kept else {
            if isRemoved(target) {
                MapPackChoices.set(part, removed: false)
                MapPackChoices.set(part, wanted: wasWanted)
                settleKept(target)
            }
            // Decision 1331: the settings say so.
            MapPackDownloads.noteRemoval(part, failed: true)
            return false
        }
        // Decision 2613: asked for again while it went: it is being fetched.
        guard isRemoved(target) else { return false }
        MapPackDownloads.note(part, .removed)
        MapPackDownloads.noteRemoval(part, failed: outcome.failed)
        log.notice("map pack \(part.assetPackID, privacy: .public) removed by the player\(outcome.failed ? ", not its copies" : "", privacy: .public)")
        return !outcome.failed
    }

    /// Decision 2613: deletes the app's own copies of `target` and logs what
    /// could not be.
    private static func removeCopies(_ target: Target) -> [String] {
        guard let city = target.city else { return [] }
        let errors = Copier(city: city, manager: AssetPackManager.shared, onlyFolder: target.folderName).removeCopies()
        if !errors.isEmpty {
            log.error("map pack \(target.assetPackID, privacy: .public) copies not removed: \(errors.joined(separator: "; "), privacy: .public)")
        }
        return errors
    }

    /// Decision 2613: at launch, the copies of a removed `target` (a city's
    /// parts with it) that could not be deleted when it was removed.
    private static func removeLeftCopies(_ target: Target) async {
        var targets = [target]
        if case let .city(city) = target { targets += city.parts.map { .part($0) } }
        for target in targets {
            await exclusion.run(target) {
                if isRemoved(target) { _ = removeCopies(target) }
            }
        }
    }

    /// Decision 2613: how a target the system did not remove stands again: as
    /// before, or, when its download was stopped for the removal, as one the
    /// player cancelled.
    private static func settleKept(_ target: Target) {
        if status(of: target) == .downloading, !isAskedAgain(target) { settleCancelled(target) }
    }

    /// MAP-PACK-MANAGE: fetches `city`'s base pack at the player's word (one
    /// they removed, or one that did not come), as at launch. Decision
    /// 1118: or one that comes only at their word, for the first time; it
    /// is fetched at every launch from then on, until they remove it.
    static func download(_ city: OverseasMap) {
        guard isAvailable else { return }
        // MAP-PACK-UPDATE: one on the device that was not taken (not
        // whole, or of another version) or failed to fetch is fetched whole
        // if asking does not mend it; nothing is read from it meanwhile.
        var refetch = false
        let previousStatus = MapPackDownloads.status(city)
        let isRefresh: Bool = switch previousStatus {
        case .refused, .removed, .earlier, .downloaded: true
        case .failed, .copyPaused: hasUsablePack(.city(city))
        case .notAsked, .bundled, .downloading: false
        }
        switch previousStatus {
        case .refused, .failed:
            refetch = !city.isCarried
        default:
            break
        }
        MapPackChoices.set(city, removed: false)
        if city.downloadsOnDemand { MapPackChoices.set(city, wanted: true) }
        MapPackDownloads.noteRemoval(city, failed: false)
        MapPackDownloads.note(city, .downloading)
        keepFetching(.city(city), refetch: refetch, isRefresh: isRefresh)
    }

    /// Decision 1229: fetches a single optional prefecture part at the player's
    /// word (or automatic on-demand trigger). If the city's base pack is not
    /// yet downloaded or downloading, starts fetching the base pack as well.
    static func download(_ part: MapPackPart) {
        guard isAvailable else { return }
        switch MapPackDownloads.status(part.city) {
        case .notAsked, .removed, .failed, .refused, .copyPaused:
            download(part.city)
        default:
            break
        }
        var refetch = false
        let previousStatus = MapPackDownloads.status(part)
        let isRefresh: Bool = switch previousStatus {
        case .refused, .removed, .earlier, .downloaded: true
        case .failed, .copyPaused: hasUsablePack(.part(part))
        case .notAsked, .bundled, .downloading: false
        }
        switch previousStatus {
        case .refused, .failed:
            refetch = !part.city.isCarried
        default:
            break
        }
        MapPackChoices.set(part, removed: false)
        MapPackChoices.set(part, wanted: true)
        MapPackDownloads.noteRemoval(part, failed: false)
        MapPackDownloads.note(part, .downloading)
        keepFetching(.part(part), refetch: refetch, isRefresh: isRefresh)
    }

    /// Decision 1229: downloads the base pack (if needed) and every optional
    /// prefecture part of `city` that is not already downloaded or downloading.
    static func downloadAllParts(of city: OverseasMap) {
        guard isAvailable, city.supportsPartDownloads else { return }
        switch MapPackDownloads.status(city) {
        case .notAsked, .removed, .failed, .refused, .copyPaused:
            download(city)
        default:
            break
        }
        for part in city.parts {
            switch MapPackDownloads.status(part) {
            case .notAsked, .removed, .failed, .refused, .copyPaused:
                download(part)
            default:
                break
            }
        }
    }

    /// Decision 1229: removes all downloaded optional prefecture parts of
    /// `city` while keeping the base pack intact.
    @discardableResult
    static func removeAllParts(of city: OverseasMap) async -> Bool {
        guard isAvailable, !city.isCarried, city.supportsPartDownloads else { return false }
        var allRemoved = true
        for part in city.parts {
            let st = MapPackDownloads.status(part)
            if st == .downloaded || st == .earlier || isOnDevice(.part(part)) {
                if !(await remove(part)) {
                    allRemoved = false
                }
            }
        }
        return allRemoved
    }

    /// Compact, human-readable description of an `AssetPackManager` / XPC /
    /// Commerce error so problem reports identify the exact code, underlying
    /// cause, and failing pack without being truncated by verbose `URLSession`
    /// task dumps.
    private static func describeError(_ error: Error) -> String {
        if let fetchError = error as? FetchError { return fetchError.text }
        if let stall = error as? MapPackStall { return stall.description }
        // Decision 1331: a call given up on, or the player's cancel.
        if let timeout = error as? MapPackPhaseTimeout { return timeout.description }
        if error is MapPackCancelled { return "cancelled by the player" }
        let ns = error as NSError
        // Decision 1288: `domain (code)` first.
        var parts = ["\(MapPackErrorText.code(domain: ns.domain, code: ns.code)) \(ns.localizedDescription)"]
        if let packID = ns.userInfo["BAAssetPackIdentifierErrorKey"] as? String {
            parts.append("pack=\(packID)")
        }
        if let url = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString
            ?? ns.userInfo["NSErrorFailingURLStringKey"] as? String
        {
            parts.append("url=\(url)")
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("underlying=\(MapPackErrorText.code(domain: underlying.domain, code: underlying.code)) \(underlying.localizedDescription)")
        }
        return parts.joined(separator: "; ")
    }

    /// Resolves every asset pack in `ids` using the iOS 27 `manifest` API when
    /// available (falling back to iOS 26 `assetPack(withID:)`), returning both
    /// the resolved packs and a compact `id:vN` manifest summary for reports.
    private static func resolvePacks(_ ids: [String], from manager: AssetPackManager) async throws -> (packs: [AssetPack], summary: String) {
        var packs: [AssetPack] = []
        if #available(iOS 27, *) {
            // Decision 1331: the manifest is given up on after a while; the
            // packs are looked up in it there, so only they and its summary
            // cross back.
            let resolved: ResolvedPacks
            do {
                resolved = try await MapPackPhaseDeadline.run(.manifest) { () async throws -> ResolvedPacks in
                    let manifest = try await manager.manifest
                    let summary = manifest.assetPacks
                        .sorted { $0.id < $1.id }
                        .map { "\($0.id.replacingOccurrences(of: "mappack-", with: "")):v\($0.version)" }
                        .joined(separator: ",")
                    var found: [AssetPack] = []
                    for id in ids {
                        guard let pack = manifest.assetPack(withID: id) else {
                            return ResolvedPacks(packs: found, summary: summary, missing: id)
                        }
                        found.append(pack)
                    }
                    return ResolvedPacks(packs: found, summary: summary, missing: nil)
                }
            } catch {
                throw FetchError(text: "manifest: \(describeError(error))", stalled: error is MapPackPhaseTimeout)
            }
            if let missing = resolved.missing {
                throw FetchError(text: "manifest-missing(\(missing), seen=[\(resolved.summary)])")
            }
            resolvedVersions.withLock { map in
                for pack in resolved.packs { map[pack.id] = pack.version }
            }
            return (resolved.packs, resolved.summary)
        } else {
            for id in ids {
                do {
                    packs.append(try await MapPackPhaseDeadline.run(.manifest) { () async throws -> AssetPack in try await manager.assetPack(withID: id) })
                } catch {
                    throw FetchError(text: "assetPack(\(id)): \(describeError(error))", stalled: error is MapPackPhaseTimeout)
                }
            }
            let resolvedList = packs.map { ($0.id, $0.version) }
            resolvedVersions.withLock { map in
                for (id, version) in resolvedList { map[id] = version }
            }
            let summary = packs
                .map { "\($0.id.replacingOccurrences(of: "mappack-", with: "")):v\($0.version)" }
                .joined(separator: ",")
            return (packs, summary)
        }
    }

    /// Decision 1118 & 1229: ensures `ids` for `target` are locally available
    /// (`latest`: at their newest version), reporting progress to
    /// ``MapPackDownloads/noteProgress``.
    private static func ensure(_ ids: [String], for target: Target, latest: Bool = false) async throws {
        let manager = AssetPackManager.shared
        // Decision 1331: one the player cancelled goes no further.
        try checkCancelled(target)
        // Decision 1341: nor one a removal of which, given up on, may still
        // go through: it would remove what is downloaded now. It reads as
        // a stalled download, so Try Again is offered.
        if let removing = MapPackPendingRemovals.shared.pending(among: ids) {
            throw FetchError(text: "remove(\(removing.replacingOccurrences(of: "mappack-", with: ""))) still under way", stalled: true)
        }
        let resolved: (packs: [AssetPack], summary: String)
        do {
            resolved = try await resolvePacks(ids, from: manager)
        } catch {
            // Decision 1341: a cancel while the manifest was read is the
            // player's, not a failure to mend.
            try checkCancelled(target)
            throw error
        }
        try checkCancelled(target)
        // Decision 1343: a removal begun while the manifest was read is
        // waited for as one begun before it.
        if let removing = MapPackPendingRemovals.shared.pending(among: ids) {
            throw FetchError(text: "remove(\(removing.replacingOccurrences(of: "mappack-", with: ""))) still under way", stalled: true)
        }
        let (packs, manifestSummary) = resolved
        let total = Double(max(packs.reduce(0) { $0 + $1.downloadSize }, 1))
        var done = 0.0
        for pack in packs {
            let size = Double(pack.downloadSize)
            // Decision 1288: how the system's download of this pack moves.
            let stallWatch = OSAllocatedUnfairLock(initialState: MapPackStallWatch(startedAt: Date().timeIntervalSinceReferenceDate))
            let watch = Task.detached { [done] in
                for await update in manager.statusUpdates(forAssetPackWithID: pack.id) {
                    let now = Date().timeIntervalSinceReferenceDate
                    if case let .downloading(_, progress) = update {
                        let fraction = progress.fractionCompleted
                        let units = progress.completedUnitCount
                        stallWatch.withLock { $0.noteProgress(fraction, completedUnitCount: units, at: now) }
                        MapPackDownloader.noteProgress(target, (done + fraction * size) / total)
                    } else {
                        // Decision 2613: a pause is no move.
                        let event: MapPackStallWatch.Event = switch update {
                        case .began: .began
                        case .finished, .failed: .ended
                        default: .paused
                        }
                        stallWatch.withLock { $0.note(event, at: now) }
                    }
                }
            }
            // Decision 1331: coming back to the foreground reaches its wait.
            let watchID = UUID()
            stallWatches.withLock { $0[watchID] = stallWatch }
            defer {
                watch.cancel()
                stallWatches.withLock { _ = $0.removeValue(forKey: watchID) }
            }
            do {
                try await ensureWatched(pack, for: target, latest: latest, manager: manager, stallWatch: stallWatch)
            } catch {
                try rethrowIfCancelled(error)
                let shortID = pack.id.replacingOccurrences(of: "mappack-", with: "")
                // Decision 1288: the error before the 16 packs' versions,
                // so a line cut short still says it.
                throw FetchError(
                    text: "ensure(\(shortID) v\(pack.version), latest=\(latest)): \(describeError(error)); manifest=[\(manifestSummary)]",
                    stalled: error is MapPackStall || (error as? FetchError)?.stalled == true,
                    stall: error as? MapPackStall
                )
            }
            done += size
            noteProgress(target, done / total)
        }
        // Decision 1343: cancelled while the last pack came.
        try checkCancelled(target)
    }

    /// Decision 1288: `ensureLocalAvailability`, given up on (throwing a
    /// ``MapPackStall``) when `stallWatch` finds the download standing
    /// still at its start: on 0.6.0 (167) it never returned. The system's
    /// call is cancelled then, and left to end on its own if it does not
    /// heed that.
    private static func ensureWatched(
        _ pack: AssetPack, for target: Target, latest: Bool, manager: AssetPackManager,
        stallWatch: OSAllocatedUnfairLock<MapPackStallWatch>
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let ended = OSAllocatedUnfairLock(initialState: false)
            @Sendable func end(_ result: Result<Void, Error>) {
                let first = ended.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(with: result) }
            }
            let work = Task.detached(priority: .userInitiated) {
                // Decision 2613: one call to the system for a pack at a time:
                // one given up on is left a moment to end, or the cancel of it
                // would meet this one's download.
                await waitForEarlierCall(pack.id)
                let call = UUID()
                calls.withLock { _ = $0[pack.id, default: []].insert(call) }
                defer { calls.withLock { _ = $0[pack.id]?.remove(call) } }
                do {
                    try Task.checkCancellation()
                    if #available(iOS 26.4, *) {
                        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: latest)
                    } else {
                        try await manager.ensureLocalAvailability(of: pack)
                    }
                    // Decision 1343: the system's answer may come between
                    // the player's cancel and the next look below.
                    if isCancelled(target) {
                        end(.failure(MapPackCancelled()))
                    } else {
                        end(.success(()))
                    }
                } catch {
                    // Decision 1451: the system already has this pack's
                    // download scheduled (`BAErrorDomain (100)`, 0.7.0
                    // (172) on every try at a new version): not a failure.
                    // Its download is waited for (the stall and cancel
                    // watch below still give up on it), then the pack on
                    // the device is taken as it is.
                    guard MapPackErrorClassifier.isAlreadyScheduled(error) else {
                        end(.failure(error))
                        return
                    }
                    log.notice("map pack \(pack.id, privacy: .public) download already scheduled by the system; waiting for it")
                    do {
                        try await waitForScheduledDownload(pack, for: target, latest: latest, manager: manager)
                        if #available(iOS 26.4, *) {
                            do {
                                try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: false)
                            } catch where MapPackErrorClassifier.isAlreadyScheduled(error) {
                                // Decision 2613: the system's downloader
                                // scheduled it once more meanwhile.
                                try await waitForScheduledDownload(pack, for: target, latest: latest, manager: manager)
                                try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: false)
                            }
                            // Decision 1597 (REVIEW-L55 P2-3): an earlier
                            // version left on the device is not taken as
                            // the newest asked for.
                            let behind = await versionBehind(pack, manager: manager)
                            if MapPackScheduledWait.isStillEarlier(latest: latest, behind: behind) {
                                end(.failure(MapPackStillEarlier(wanted: pack.version, local: localVersion(of: pack, manager: manager))))
                                return
                            }
                        } else {
                            try await manager.ensureLocalAvailability(of: pack)
                        }
                        end(isCancelled(target) ? .failure(MapPackCancelled()) : .success(()))
                    } catch {
                        end(.failure(error))
                    }
                }
            }
            Task.detached {
                while !ended.withLock({ $0 }) {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    // Decision 1331: the player cancelled it.
                    if isCancelled(target) {
                        log.notice("map pack \(pack.id, privacy: .public) cancelled by the player; giving up on it")
                        end(.failure(MapPackCancelled()))
                        work.cancel()
                        return
                    }
                    if let stall = stallWatch.withLock({ $0.stall(now: Date().timeIntervalSinceReferenceDate) }) {
                        log.notice("map pack \(pack.id, privacy: .public) \(stall.description, privacy: .public); giving up on it")
                        end(.failure(stall))
                        work.cancel()
                        return
                    }
                }
            }
        }
    }

    /// Decision 2613: the calls to the system for a pack's download that have
    /// not ended, by the pack's ID.
    private static let calls = OSAllocatedUnfairLock(initialState: [String: Set<UUID>]())

    /// Decision 2613: waits for the earlier calls for the pack `id`, given up
    /// on, to end: at most ten seconds, as one may never end.
    private static func waitForEarlierCall(_ id: String) async {
        for _ in 0 ..< 20 {
            guard calls.withLock({ $0[id]?.isEmpty == false }), !Task.isCancelled else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        log.notice("map pack \(id, privacy: .public) an earlier call to the system has not ended; asking again")
    }

    /// Decision 1451: waits while the system's own scheduled download of
    /// `pack` goes on: until the pack is no longer downloading (iOS 26.4
    /// on), or its download finished or failed (before). Cancelled with
    /// the task, or by the player; the caller's stall watch gives up on a
    /// download that stands still.
    /// Decision 1597 (REVIEW-L55 P2-3): from iOS 26.4 also while the
    /// download is scheduled and not yet begun: the pack not on the device,
    /// or (`latest`) older than `pack` (``MapPackScheduledWait``).
    private static func waitForScheduledDownload(_ pack: AssetPack, for target: Target, latest: Bool, manager: AssetPackManager) async throws {
        if #available(iOS 26.4, *) {
            var wait = MapPackScheduledWait(startedAt: Date().timeIntervalSinceReferenceDate)
            while true {
                try Task.checkCancellation()
                try checkCancelled(target)
                let status = await manager.localStatus(ofAssetPackWithID: pack.id)
                let behind: Bool? = if latest { await versionBehind(pack, manager: manager) } else { nil }
                let reading = MapPackScheduledWait.Reading.of(
                    downloading: status.contains(.downloading),
                    onDevice: manager.assetPackIsAvailableLocally(withID: pack.id),
                    latest: latest,
                    versionBehind: behind,
                    updatePending: !status.isDisjoint(with: [.outOfDate, .updateAvailable])
                )
                guard wait.step(reading, now: Date().timeIntervalSinceReferenceDate) == .wait else { break }
                try await Task.sleep(nanoseconds: UInt64(MapPackScheduledWait.pollSeconds * 1_000_000_000))
            }
            try checkCancelled(target)
            return
        }
        for await update in manager.statusUpdates(forAssetPackWithID: pack.id) {
            try Task.checkCancellation()
            try checkCancelled(target)
            switch update {
            case .finished: return
            case let .failed(_, error): throw error
            case .began, .paused, .downloading: continue
            @unknown default: continue
            }
        }
        try Task.checkCancellation()
    }

    /// Decision 1597 (REVIEW-L55 P2-3): whether the pack on the device is
    /// older than `pack`: by its version from iOS 27.2, before that by its
    /// status relative to `pack`; `nil` when the system does not say (or
    /// the pack is not on the device).
    @available(iOS 26.4, *)
    private static func versionBehind(_ pack: AssetPack, manager: AssetPackManager) async -> Bool? {
        if #available(iOS 27.2, *) {
            guard let local = try? manager.localVersion(ofAssetPackWithID: pack.id) else { return nil }
            return local < pack.version
        }
        guard let status = try? await manager.status(relativeTo: pack) else { return nil }
        if status.contains(.upToDate) { return false }
        if !status.isDisjoint(with: [.outOfDate, .updateAvailable, .obsolete]) { return true }
        return nil
    }

    /// Decision 1597: the version of `pack` on the device, for the
    /// problem report, where the system says (iOS 27.2 on).
    private static func localVersion(of pack: AssetPack, manager: AssetPackManager) -> Int? {
        if #available(iOS 27.2, *) {
            return try? manager.localVersion(ofAssetPackWithID: pack.id)
        }
        return nil
    }

    /// Decision 1288: asks the system for its packs' newest versions, and
    /// says what went wrong rather than drop it (on 0.6.0 (167) this is
    /// where the system could not write the app's `Manifest.json`).
    /// Decision 1792: from iOS 26.4, `ensure(..., latest: true)` passes
    /// `requireLatestVersion: true` for `target` alone, so calling
    /// `manager.checkForUpdates()` before it schedules system-wide updates
    /// and causes the next `ensure` call to hit `BAErrorDomain (100)`
    /// (`DownloadAlreadyScheduled`, decision 1451). Skip it on iOS 26.4+
    /// unless `forceRefresh` is requested by the last-resort clean-retry path
    /// after both `ensure(..., latest: false)` and `ensure(..., latest: true)`
    /// have already failed (e.g. stale cached manifest / `-88404`).
    private static func checkForUpdates(
        _ manager: AssetPackManager, for target: Target, forceRefresh: Bool = false
    ) async -> String? {
        if #available(iOS 26.4, *), !forceRefresh {
            return nil
        }
        do {
            // Decision 1331: given up on after a while.
            try await MapPackPhaseDeadline.run(.checkForUpdates) { _ = try await manager.checkForUpdates() }
            return nil
        } catch {
            let text = "checkForUpdates: \(MapPackErrorText.codesFirst(describeError(error)))"
            log.notice("map pack \(target.assetPackID, privacy: .public) \(text, privacy: .public)")
            return text
        }
    }

    /// Fetches `target`'s pack and takes it, or says why it is worth asking
    /// for again. Preserves PR #3244 iOS 27 manifest + iOS 26.4 latest +
    /// 3-step stale-cache `-88404` recovery per single `Target`, plus
    /// REVIEW-L47 single-refetch guards.
    private static func fetch(_ target: Target, refetch: Bool = false, manualUpdate: Bool = false, isRefresh: Bool = false) async -> Outcome {
        // Decision 2074: an extra pack is read another way.
        guard let city = target.city else { return .done }
        var refetched = false
        var fuseBlocked = false
        // Decision 1828 (L3-01): today's copy budget stops this fetch:
        // nothing is removed, and it is not asked again until tomorrow.
        var keptForBudget = false
        var updateError: String?
        var refetchError: String?
        // Decision 1288: what asking the system for new versions said.
        var updateProblems: [String] = []
        let ids = target.fetchPackIDs
        // Decision 1828 (L3-08): what the fuse says now, not on an earlier day.
        // Decision 2266: nor that the copy budget was used up before this try.
        noteCopyBudgetExceeded(target, false)
        showFuseNotice(for: target)
        do {
            // Decision 2557 (P1-5): check offline state and disk capacity via
            // OfflineMapCacheBudgetEngine.evaluateDownloadAdmission before
            // starting any download or touching an existing pack.
            try await preflightDownloadAdmission(for: target)
            let manager = AssetPackManager.shared
            // 0.6.0 (164) on iOS 27.3: on-demand packs returned Commerce -88404
            // when `ensure(..., latest: false)` hit a stale/superseded cached
            // manifest, jumping straight to `catch` without refreshing via
            // `checkForUpdates()`, asking for `requireLatestVersion: true`, or
            // clearing stale local pack metadata. Recover in place before failing.
            do {
                try await ensure(ids, for: target, latest: false)
            } catch let initialError {
                try rethrowIfCancelled(initialError)
                let initialText = describeError(initialError)
                log.notice("map pack \(target.assetPackID, privacy: .public) initial ensure failed: \(initialText, privacy: .public); checking updates and retrying latest")
                if let problem = await checkForUpdates(manager, for: target) { updateProblems.append(problem) }
                // Decision 1341: a cancel while it waited goes no further.
                try checkCancelled(target)
                // Decision 1288: one that stood still is not asked twice more
                // (each another minute holding up those behind it). At the
                // player's word (Try Again, Update), it is removed and
                // fetched whole once, at once.
                if (initialError as? FetchError)?.stalled == true {
                    // Decision 2613: nor is anything removed for a full disk
                    // or a cache the system may not write.
                    guard refetch, !target.isCarried, MapPackRecovery.mayRemovePack(after: [initialText] + updateProblems),
                          try mayRemoveForRefetch(target)
                    else {
                        throw FetchError(
                            text: ([initialText] + updateProblems).joined(separator: "; "), stalled: true,
                            stall: (initialError as? FetchError)?.stall
                        )
                    }
                    log.notice("map pack \(target.assetPackID, privacy: .public) stood still; removing it and fetching it whole at the player's word")
                    refetched = true
                    try checkCancelled(target)
                    forgetForCleanRetry(target)
                    _ = removeCopies(target)
                    note(target, .downloading)
                    restartProgress(target)
                    for id in ids {
                        try? await removePack(id, from: manager)
                    }
                    if let problem = await checkForUpdates(manager, for: target) { updateProblems.append(problem) }
                    // Decision 1341: a cancel while it waited goes no further.
                    try checkCancelled(target)
                    do {
                        try await ensure(ids, for: target, latest: true)
                    } catch let cleanError {
                        try rethrowIfCancelled(cleanError)
                        let parts = ["initial: \(initialText)", "retry-clean: \(describeError(cleanError))"] + updateProblems
                        throw FetchError(
                            text: parts.joined(separator: "; "), stalled: (cleanError as? FetchError)?.stalled == true,
                            stall: (cleanError as? FetchError)?.stall
                        )
                    }
                } else {
                    restartProgress(target)
                    do {
                        try await ensure(ids, for: target, latest: true)
                    } catch let latestError {
                        try rethrowIfCancelled(latestError)
                        // Decision 1343: the check below may take the pack.
                        try checkCancelled(target)
                        let latestText = describeError(latestError)
                        // REVIEW-L47: short-circuit `refetch` before side-effectful `take(..., expected: nil)`.
                        // Decision 2613: never after a failure it cannot mend,
                        // and otherwise once a day by itself (twice at the
                        // player's word): the retry fuse says.
                        let shouldCleanRetry = !target.isCarried
                            && MapPackRecovery.mayRemovePack(after: [initialText, latestText] + updateProblems)
                            && (refetch || !(hasUsablePack(target) || take(target, from: manager, expected: nil) == nil))
                        guard shouldCleanRetry, try mayRemoveForRefetch(target),
                              claimFailedFetchRetry(target, kind: refetch ? .manual : .automatic)
                        else {
                            throw FetchError(
                                text: (["initial: \(initialText) | retry-latest: \(latestText)"] + updateProblems).joined(separator: "; "),
                                stalled: (latestError as? FetchError)?.stalled == true,
                                stall: (latestError as? FetchError)?.stall
                            )
                        }
                        log.notice("map pack \(target.assetPackID, privacy: .public) retry-latest failed: \(latestText, privacy: .public); clearing local records and retrying")
                        refetched = true
                        try checkCancelled(target)
                        forgetForCleanRetry(target)
                        _ = removeCopies(target)
                        note(target, .downloading)
                        restartProgress(target)
                        for id in ids {
                            try? await removePack(id, from: manager)
                        }
                        if let problem = await checkForUpdates(manager, for: target, forceRefresh: true) { updateProblems.append(problem) }
                        // Decision 1341: a cancel while it waited goes no further.
                        try checkCancelled(target)
                        do {
                            try await ensure(ids, for: target, latest: true)
                        } catch let cleanError {
                            try rethrowIfCancelled(cleanError)
                            let cleanText = describeError(cleanError)
                            throw FetchError(
                                text: (["initial: \(initialText) | retry-latest: \(latestText) | retry-clean: \(cleanText)"] + updateProblems)
                                    .joined(separator: "; "),
                                stalled: (cleanError as? FetchError)?.stalled == true,
                                stall: (cleanError as? FetchError)?.stall
                            )
                        }
                    }
                }
            }
            // Decision 1343: nothing is taken once the player cancelled.
            try checkCancelled(target)
            var taken = look(target, from: manager)
            // Decision 1828 (L3-02): a pack whose manifest does not match its
            // files is not removed and fetched again, but the server is asked
            // once a day (or once in a new version of the app) for a mended
            // version of it; nothing is removed for that.
            if !refetched, taken.refusal != nil, !taken.outOfCopyBudget,
               refusalObservation(of: target)?.isManifestServerMismatch == true, claimMismatchRecheck(target)
            {
                log.notice("map pack \(target.assetPackID, privacy: .public) manifest does not match its files; asking the server for a mended version")
                note(target, .downloading)
                restartProgress(target)
                if let problem = await checkForUpdates(manager, for: target) { updateProblems.append(problem) }
                try checkCancelled(target)
                do {
                    try await ensure(ids, for: target, latest: true)
                } catch {
                    try rethrowIfCancelled(error)
                    updateError = "recheck latest: \(MapPackErrorText.codesFirst(describeError(error)).prefix(200))"
                    log.notice("map pack \(target.assetPackID, privacy: .public) recheck failed: \(describeError(error), privacy: .public)")
                }
                try checkCancelled(target)
                taken = look(target, from: manager)
            }
            // DEBUG-138: a pack whose `pack.json` (or part file sizes) differ
            // from the app's own is the version an earlier build was given.
            // REVIEW-L47: skip redundant latest retry if clean retry already ran.
            if !refetched, taken.refusal == .differsFromBundled {
                restartProgress(target)
                var named: [String] = []
                let updateIDs: [String]
                if #available(iOS 26.4, *) {
                    // Decision 1451: asking for the newest version is
                    // enough from iOS 26.4; checking for updates first
                    // scheduled the same download with the system, and the
                    // ask then failed with `BAErrorDomain (100)`.
                    updateIDs = ids
                } else {
                    do {
                        // Decision 1331: given up on after a while.
                        named = try await MapPackPhaseDeadline.run(.checkForUpdates) { () async throws -> [String] in
                            let updating = try await manager.checkForUpdates().0
                            return ids.filter(updating.contains)
                        }
                    } catch {
                        updateProblems.append("checkForUpdates: \(MapPackErrorText.codesFirst(describeError(error)))")
                    }
                    updateIDs = named
                }
                try checkCancelled(target)
                log.notice("map pack \(target.assetPackID, privacy: .public) differs from the app's; updating: \(named.joined(separator: ", "), privacy: .public); asking for the newest of \(updateIDs.count)")
                if !updateIDs.isEmpty {
                    note(target, .downloading)
                    do {
                        try await ensure(updateIDs, for: target, latest: true)
                    } catch {
                        try rethrowIfCancelled(error)
                        updateError = "latest: \(MapPackErrorText.codesFirst(describeError(error)).prefix(200))"
                        log.notice("map pack \(target.assetPackID, privacy: .public) latest update failed: \(describeError(error), privacy: .public)")
                    }
                    try checkCancelled(target)
                    taken = look(target, from: manager)
                }
            }
            // Decision 1413 / 1792: when an automatic fetch (`!refetch`) finds
            // `.damaged`, first remove only damaged app-owned copies under
            // `copiesFolder` and retry `take()` once so `Copier` refreshes them
            // from the system download. Only escalate to a whole-pack refetch
            // below when cleanup is incomplete, any damaged file lies in the
            // system's download (`notOwned`), or the retry still fails.
            if case .damaged = taken.refusal, !refetch, !refetched {
                let ownedCopies = copiesFolder.map { [$0.appendingPathComponent(target.folderName, isDirectory: true)] } ?? []
                let cleanup = removeDamagedFiles(target, within: ownedCopies)
                if cleanup.isComplete, cleanup.notOwned.isEmpty, !cleanup.removed.isEmpty {
                    try checkCancelled(target)
                    taken = look(target, from: manager)
                    if taken.refusal == nil {
                        noteWay(target, ["re-copied damaged file(s)", way(of: target)].compactMap { $0 }.joined(separator: "; "))
                    }
                } else if !cleanup.isComplete {
                    log.notice("map pack \(target.assetPackID, privacy: .public) could not remove \(cleanup.failed.count) damaged copy file(s); escalating to whole refetch")
                }
            }
            // Decision 1828 (L3-01): files not copied for want of today's
            // copy budget are not missing from the pack: removing it and
            // fetching it again would only lose the copies there are.
            if taken.refusal != nil, taken.outOfCopyBudget {
                keptForBudget = true
                log.notice("map pack \(target.assetPackID, privacy: .public) not copied: today's copy budget is used up; stopping until tomorrow")
            }
            // Decision 2580: nor are those not copied for want of room:
            // fetched again, they would find no more of it.
            // A damaged one is mended by fetching it again, so that goes on.
            switch (taken.refusal, taken.storageShortfallBytes) {
            case (nil, _), (.some(.damaged), _), (_, nil): break
            case let (_, .some(shortfallBytes)): throw FetchError.insufficientStorage(shortfallBytes: shortfallBytes)
            }
            // Decision 2613: asking for the newest version found the disk full
            // or the system's cache not to be written: a pack removed now
            // could not be fetched back.
            if taken.refusal != nil, !MapPackRecovery.mayRemovePack(after: [updateError].compactMap { $0 } + updateProblems) {
                fuseBlocked = true
                log.notice("map pack \(target.assetPackID, privacy: .public) not removed: it could not be fetched back")
            }
            // MAP-PACK-UPDATE & Decision 1812 (F1/F2): at the player's word, a
            // pack the newest version of which did not come by asking, or that
            // was not taken, is removed and fetched whole — unless the retry
            // fuse blocks further refetches (F2 manifest mismatch or 2 manual
            // refetches already spent for this exact version/refusal in 24 h).
            if refetch, !refetched, !keptForBudget, !fuseBlocked, let currentRefusal = taken.refusal, !target.isCarried {
                let observation = refusalObservation(of: target)
                let (fuseKey, fuseDecision) = evaluateRetryFuse(for: target, refusal: currentRefusal, observation: observation, kind: .manual)
                if !fuseDecision.allowsRefetch {
                    fuseBlocked = true
                    if fuseDecision == .blockManifestMismatch {
                        recordManifestMismatch(key: fuseKey)
                    }
                    showFuseNotice(for: target)
                    addToClue(target, "retry fuse blocked manual refetch (\(fuseDecision.logTag))")
                    log.notice("map pack \(target.assetPackID, privacy: .public) manual refetch blocked by retry fuse: \(fuseDecision.logTag, privacy: .public)")
                } else if try !mayRemoveForRefetch(target) {
                    keptForBudget = true
                } else {
                    log.notice("map pack \(target.assetPackID, privacy: .public) not the app's after updating (\(String(describing: currentRefusal), privacy: .public)); removing it and fetching it whole")
                    refetched = true
                    try checkCancelled(target)
                    forgetForCleanRetry(target)
                    let copyRemovalErrors = Copier(city: city, manager: manager, onlyFolder: target.folderName).removeCopies()
                    if !copyRemovalErrors.isEmpty {
                        log.notice("map pack \(target.assetPackID, privacy: .public) could not remove copies before refetch: \(copyRemovalErrors.joined(separator: "; "), privacy: .public)")
                    }
                    note(target, .downloading)
                    restartProgress(target)
                    for id in ids {
                        try? await removePack(id, from: manager)
                    }
                    if let problem = await checkForUpdates(manager, for: target) { updateProblems.append(problem) }
                    // Decision 1341: a cancel while it waited goes no further.
                    try checkCancelled(target)
                    do {
                        try await ensure(ids, for: target, latest: true)
                    } catch {
                        try rethrowIfCancelled(error)
                        refetchError = "refetch latest: \(MapPackErrorText.codesFirst(describeError(error)).prefix(200))"
                        log.notice("map pack \(target.assetPackID, privacy: .public) refetch latest failed, trying default: \(describeError(error), privacy: .public)")
                        try await ensure(ids, for: target, latest: false)
                    }
                    try checkCancelled(target)
                    taken = look(target, from: manager)
                    if taken.refusal == nil {
                        resetRetryFuse(for: target)
                        noteFuseBlocked(target, false)
                        let parts = [
                            "fetched whole at the player's word",
                            updateError,
                            refetchError,
                            way(of: target),
                        ].compactMap { $0 }
                        noteWay(target, parts.joined(separator: "; "))
                    } else {
                        keptForBudget = taken.outOfCopyBudget
                        recordRefusedRefetch(target, key: fuseKey, kind: .manual, taken: taken)
                        if !copyRemovalErrors.isEmpty {
                            addToClue(target, "remove copies: \(copyRemovalErrors.joined(separator: "; "))")
                        }
                    }
                }
            }
            // DEBUG-150 / Decision 1792 / Decision 1812 (F1/F2): a pack said to
            // be on the device whose files are missing, wrong-sized, or damaged
            // is cleared and fetched again once — subject to the 24-hour retry
            // fuse (at most 1 automatic clean-retry per key; 0 on F2 mismatch).
            let missingAfterEnsure: Bool = switch (target, taken.refusal) {
            case (.city, .some(.noManifest)), (.city, .some(.incomplete)): true
            case (.part, .some(.noManifest)), (.part, .some(.incomplete)): true
            case (_, .some(.damaged)): true
            default: false
            }
            if missingAfterEnsure, !refetched, !fuseBlocked, !keptForBudget, let currentRefusal = taken.refusal,
               !target.isCarried || refetchOnceThisBuild(target)
            {
                let observation = refusalObservation(of: target)
                let (fuseKey, fuseDecision) = evaluateRetryFuse(for: target, refusal: currentRefusal, observation: observation, kind: .automatic)
                if !fuseDecision.allowsRefetch {
                    fuseBlocked = true
                    if fuseDecision == .blockManifestMismatch {
                        recordManifestMismatch(key: fuseKey)
                    }
                    showFuseNotice(for: target)
                    addToClue(target, "retry fuse blocked automatic clean-retry (\(fuseDecision.logTag))")
                    log.notice("map pack \(target.assetPackID, privacy: .public) automatic clean-retry blocked by retry fuse: \(fuseDecision.logTag, privacy: .public)")
                } else if try !mayRemoveForRefetch(target) {
                    keptForBudget = true
                } else {
                    try checkCancelled(target)
                    log.notice("map pack \(target.assetPackID, privacy: .public) not usable after ensure (\(String(describing: currentRefusal), privacy: .public)); clearing copies and fetching it again")
                    forgetForCleanRetry(target)
                    let copyRemovalErrors = Copier(city: city, manager: manager, onlyFolder: target.folderName).removeCopies()
                    if !copyRemovalErrors.isEmpty {
                        log.notice("map pack \(target.assetPackID, privacy: .public) could not remove copies before clean retry: \(copyRemovalErrors.joined(separator: "; "), privacy: .public)")
                    }
                    note(target, .downloading)
                    restartProgress(target)
                    for id in ids {
                        try? await removePack(id, from: manager)
                    }
                    if let problem = await checkForUpdates(manager, for: target) { updateProblems.append(problem) }
                    // Decision 1341: a cancel while it waited goes no further.
                    try checkCancelled(target)
                    try await ensure(ids, for: target, latest: true)
                    try checkCancelled(target)
                    taken = look(target, from: manager)
                    if taken.refusal != nil {
                        keptForBudget = taken.outOfCopyBudget
                        recordRefusedRefetch(target, key: fuseKey, kind: .automatic, taken: taken)
                        if !copyRemovalErrors.isEmpty {
                            addToClue(target, "remove copies: \(copyRemovalErrors.joined(separator: "; "))")
                        }
                        addToClue(target, "fetched again")
                    } else {
                        resetRetryFuse(for: target)
                        noteFuseBlocked(target, false)
                        noteWay(target, ["fetched again", way(of: target)].compactMap { $0 }.joined(separator: ", "))
                    }
                }
            }
            // Decision 858: the app carries no pack of the city, and the
            // one it lists has not come (a new version of the pack still
            // waits for its review, say): the one on the device is read
            // rather than none. Decision 1828 (L3-01): so is one whose new
            // version today's copy budget does not hold, from the copies kept.
            if let currentRefusal = taken.refusal, currentRefusal == .differsFromBundled || keptForBudget, !target.isCarried {
                let refusalClue = clue(of: target)
                let previousWay = way(of: target)
                try checkCancelled(target)
                let earlier = look(target, from: manager, expected: nil)
                if earlier.refusal == nil || (keptForBudget && takeKeptCopies(target) == nil) {
                    // One read without the copies it had no budget for goes
                    // on being asked for, as any earlier version is.
                    let stopped = keptForBudget && (earlier.refusal != nil || earlier.outOfCopyBudget || !taken.outOfCopyBudget)
                    let stillEarlier = !stopped && (refetched || manualUpdate || updateStillEarlier(of: target))
                    var parts: [String] = []
                    if stopped {
                        parts.append("daily copy budget reached; earlier copies kept")
                    } else if refetched {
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
                    parts += updateProblems
                    if let refusalClue { parts.append(refusalClue) }
                    if let currentWay = way(of: target) { parts.append(currentWay) }
                    if !parts.isEmpty {
                        noteWay(target, MapPackErrorText.codesFirst(parts.joined(separator: "; ")))
                    }
                    if stillEarlier {
                        noteUpdateStillEarlier(target, true)
                    } else if stopped {
                        // It is today's budget, not the server.
                        noteUpdateStillEarlier(target, false)
                    }
                    if keptForBudget { noteCopyBudgetExceeded(target, stopped) }
                    // Decision 1343: a cancel that came while it was taken.
                    try checkCancelled(target)
                    note(target, .earlier)
                    log.notice("map pack \(target.assetPackID, privacy: .public) used: not the version the app lists\(stillEarlier ? " (server still gave an earlier version after update)" : "", privacy: .public)")
                    if stopped { return .done }
                    // MAP-PACK-UPDATE: and the listed one asked for again.
                    return .earlier
                }
            }
            if let refusal = taken.refusal {
                if refetched { addToClue(target, "fetched whole at the player's word") }
                if let updateError { addToClue(target, updateError) }
                if let refetchError { addToClue(target, refetchError) }
                for problem in updateProblems { addToClue(target, problem) }
                // Decision 2266: one short only of today's copy budget is not
                // a download that cannot be used.
                if taken.outOfCopyBudget { noteCopyBudgetExceeded(target, true) }
                note(target, .notTaken(refusal, outOfCopyBudget: taken.outOfCopyBudget))
                let clueText = clue(of: target) ?? ""
                log.notice("map pack \(target.assetPackID, privacy: .public) not used: \(String(describing: refusal), privacy: .public) (\(clueText, privacy: .public))")
            } else {
                // Decision 1343: a cancel that came while it was taken is
                // the player's: it stands as one taken out of the line.
                try checkCancelled(target)
                resetRetryFuse(for: target)
                noteFuseBlocked(target, false)
                noteCopyBudgetExceeded(target, false)
                // Decision 1812 (P1-D): mark refreshed only when this pack was
                // updated or redownloaded (never on clean first-time downloads).
                noteRefreshed(target, isRefresh || manualUpdate)
                note(target, .downloaded)
                log.notice("map pack \(target.assetPackID, privacy: .public) used")
            }
            return .done
        } catch {
            // Decision 1331: the player cancelled it: it stands as one taken
            // out of the line, and its turn goes to the next.
            // Decision 1341: or cancelled it while a step it ended with
            // failed on its own.
            if error is MapPackCancelled || isCancelled(target) {
                // Decision 1343: unless the player asked for it again since
                // the cancel: it is wanted, and the next try comes at once.
                if !isRemoved(target), !isAskedAgain(target) { settleCancelled(target) }
                return .done
            }
            log.notice("map pack \(target.assetPackID, privacy: .public) not fetched: \(String(describing: error), privacy: .public)")
            let stall = (error as? FetchError)?.stall
            // Decision 1288: what asking for new versions said goes with it
            // (unless the error already carries it), codes first.
            let errorText = describeError(error)
            let problems = [errorText] + updateProblems.filter { !errorText.contains($0) }
            let failure = MapPackErrorText.codesFirst(problems.joined(separator: "; "))
            // Decision 2613: a full disk and the system's broken cache end it
            // too, rather than being asked again every five minutes.
            let stalled = (error as? FetchError)?.stalled == true || MapPackRecovery.stopsAsking(after: failure)
            let ending: Outcome = if let stall, !MapPackRecovery.stopsAsking(after: failure) {
                .stoodStill(stall)
            } else {
                stalled ? .stalled : .failed
            }
            // Decision 858: offline with another version of the pack on the
            // device, and no pack in the app: that one is read meanwhile
            // (taken once; asking again goes on).
            let existingPack = hasUsablePack(target)
            // Decision 2580: or, where room was wanting, the copies kept.
            let forStorage = MapPackTrouble(failure: errorText)?.isInsufficientStorage == true
            if !target.isCarried, existingPack || take(target, from: AssetPackManager.shared, expected: nil) == nil
                || (forStorage && takeKeptCopies(target) == nil)
            {
                let errorText = "fetch error: \(failure.prefix(240))"
                let copied = way(of: target).flatMap { $0.hasPrefix("copied out:") ? $0 : nil }
                let parts = [
                    refetched ? "fetched whole at the player's word" : (manualUpdate ? "update asked at the player's word" : nil),
                    updateError,
                    refetchError,
                    errorText,
                    copied,
                ].compactMap { $0 }
                noteWay(target, MapPackErrorText.codesFirst(parts.joined(separator: "; ")))
                note(target, .earlier)
                // Decision 2613: nor is one short of room asked for again.
                return forStorage ? .stalled : ending
            }
            note(target, .failed(failure))
            return ending
        }
    }

    /// MAP-PACK-COPY: whether `target`'s pack is to be fetched again now in
    /// an app that carries it: the first time in this build of the app.
    private static func refetchOnceThisBuild(_ target: Target) -> Bool {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let key = "mapPacks.refetchedInBuild.\(target.buildRefetchKey)"
        guard UserDefaults.standard.string(forKey: key) != build else { return false }
        UserDefaults.standard.set(build, forKey: key)
        return true
    }

    /// Takes `target`'s pack as it lies on the device now (``MapPackDownloads``),
    /// or says why not.
    private static func look(_ target: Target, from manager: AssetPackManager) -> Taken {
        look(target, from: manager, expected: target.city.flatMap { MapPack.carriedManifest($0) })
    }

    /// Decision 1828 (L3-01): what looking for a target's pack came to.
    private struct Taken {
        /// Why it was not taken; `nil` when it was.
        let refusal: MapPackDownloads.Refusal?
        /// Whether a file was not copied because today's copy budget
        /// (``MapPackCopyBudget``) did not hold it: a file missing then is
        /// not missing from the pack.
        let outOfCopyBudget: Bool
        /// Decision 2580: how much room a file wanted that was not copied
        /// for want of it; `nil` when none was.
        var storageShortfallBytes: Int64?
    }

    /// ``look(_:from:expected:)``, for a caller that asks only why not.
    private static func take(_ target: Target, from manager: AssetPackManager, expected: Data?) -> MapPackDownloads.Refusal? {
        look(target, from: manager, expected: expected).refusal
    }

    /// ``look(_:from:)`` against `expected`, the `pack.json` the download's
    /// must be (decision 858: the app's own copy of it); `nil` takes any
    /// whole pack of `target`.
    private static func look(_ target: Target, from manager: AssetPackManager, expected: Data?) -> Taken {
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
        guard let city = target.city else { return Taken(refusal: .noManifest, outOfCopyBudget: false) }
        var folderURLs: [String: URL?] = [:]
        var refusals: [String] = []
        var shared: [String: URL]?
        func ask(_ path: String) -> URL? {
            do {
                return try manager.url(for: FilePath(path))
            } catch {
                if refusals.count < 2 { refusals.append("\(path): \(MapPackErrorText.codesFirst(String(describing: error)).prefix(160))") }
                return nil
            }
        }
        func sharedFiles() -> [String: URL] {
            if let shared { return shared }
            let found = sharedFolder.map { MapPackDownloads.mapPackFiles(under: $0) } ?? [:]
            shared = found
            return found
        }
        // MAP-PACK-COPY & Decision 1229: fourth, each file copied out of the
        // system's into the app's own folder through a file descriptor, scoped
        // to `target.folderName` so one prefecture never wipes another.
        let expectedSizes = (expected ?? MapPack.carriedManifest(city)).map(MapPackDownloads.listedFileSizes(in:)) ?? [:]
        let copier = Copier(
            city: city,
            manager: manager,
            onlyFolder: target.folderName,
            expectedSizes: expectedSizes,
            manifestBytes: manifestBytes(for: target),
            packVersion: localVersionIfKnown(of: target)
        )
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
        let refusal: MapPackDownloads.Refusal? = switch target {
        case let .city(city):
            MapPackDownloads.use(city, locators: locators, expected: expected, removedParts: MapPackChoices.removedParts())
        case let .part(part):
            MapPackDownloads.usePart(part, locators: locators, expected: expected)
        case .extra:
            .noManifest
        }
        if copier.budgetExceeded {
            noteCopyBudgetExceeded(target, true)
            addToClue(target, "daily copy budget reached")
        }
        if refusal == nil {
            if copier.used > 0 {
                noteWay(target, "copied out: \(copier.used) files, \(copier.copied) new")
            } else {
                // Decision 1812 (F5): read the usual way; keep recent copies
                // for 24 hours so transient `url(for:)` failures do not force
                // an immediate full re-copy, pruning only older unused folders.
                noteWay(target, nil)
                copier.removeCopiesIfOlderThan()
            }
        }
        let needsDiagnostics: Bool = switch (target, refusal) {
        case (.city, .some(.noManifest)), (.city, .some(.incomplete)): true
        case (.part, .some(.noManifest)), (.part, .some(.incomplete)): true
        default: false
        }
        if needsDiagnostics {
            let said = refusals.isEmpty ? "url(for:) gave no error" : "url(for:) said \(refusals.joined(separator: " | "))"
            let copied = copier.errors.isEmpty ? "copy gave no error" : "copy said \(copier.errors.joined(separator: " | "))"
            addToClue(target, MapPackErrorText.codesFirst("\(said); \(copied); \(MapPackDownloads.describeMapPackFiles(sharedFiles()))"))
        }
        return Taken(refusal: refusal, outOfCopyBudget: copier.budgetExceeded, storageShortfallBytes: copier.storageShortfallBytes)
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
    /// from there. A copy is kept while its `pack.json` (or listed file size)
    /// matches what the system holds, and removed once the pack is read the
    /// usual way again.
    private final class Copier {
        let city: OverseasMap
        let manager: AssetPackManager
        /// Decision 1229: when non-nil, scopes `removeCopies()` and new copies
        /// to this single folder under `MapPacks/` so removing or refetching
        /// one prefecture never wipes the base pack or sibling prefectures.
        let onlyFolder: String?
        let expectedSizes: [String: Int64]
        /// Decision 1812 (F4): total listed bytes of the target pack for the
        /// `2 × manifestBytes` daily copy ceiling.
        let manifestBytes: Int64
        /// Decision 1828 (L3-06): the version of the pack on the device,
        /// where the system says (iOS 27.2 on).
        let packVersion: Int?
        private var found: [String: URL?] = [:]
        /// Files handed over, and of them copied in this pass.
        private(set) var used = 0
        private(set) var copied = 0
        /// Decision 2557: files already staged and verified during atomic
        /// base-pack replacement so subsequent `locate` calls return them
        /// without reopening the source descriptor.
        private var atomicallyStaged: Set<String> = []
        /// Decision 1812 (F4): whether any copy was skipped due to daily budget.
        private(set) var budgetExceeded = false
        /// Decision 2580: how much room the first file not copied for want
        /// of it was short of.
        private(set) var storageShortfallBytes: Int64?
        /// Decision 2613: the pack folders whose files still to copy were
        /// found to fit together.
        private var admittedFolders: Set<String> = []
        /// Decision 1828 (L3-01): today's budget does not hold the new version
        /// whole: the copies there are stay, and are handed over as they are.
        private var keepsHeld = false
        /// What the system said when a file could not be copied (two at most).
        private(set) var errors: [String] = []

        private enum OpenedSource {
            case descriptor(FileDescriptor, size: Int64?)
            case data(Data)
        }

        init(
            city: OverseasMap,
            manager: AssetPackManager,
            onlyFolder: String? = nil,
            expectedSizes: [String: Int64] = [:],
            manifestBytes: Int64 = 0,
            packVersion: Int? = nil
        ) {
            self.city = city
            self.manager = manager
            self.onlyFolder = onlyFolder
            self.expectedSizes = expectedSizes
            self.manifestBytes = manifestBytes
            self.packVersion = packVersion
        }

        func locate(_ name: String) -> URL? {
            if let known = found[name] { return known }
            let url = copy(name)
            found[name] = .some(url)
            if url != nil { used += 1 }
            return url
        }

        /// The folder(s) owned by this copier.
        private var folders: [URL] {
            guard let root = MapPackDownloader.copiesFolder else { return [] }
            if let onlyFolder {
                return [root.appendingPathComponent(onlyFolder, isDirectory: true)]
            }
            return ([city.packFolder] + city.partFolders).map { root.appendingPathComponent($0, isDirectory: true) }
        }

        @discardableResult
        func removeCopies() -> [String] {
            var failures: [String] = []
            for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
                do {
                    try FileManager.default.removeItem(at: folder)
                } catch {
                    failures.append("\(folder.lastPathComponent): \(MapPackErrorText.codesFirst(String(describing: error)).prefix(120))")
                }
            }
            return failures
        }

        /// Decision 1812 (F5): prunes unused copy folders only once they are
        /// at least `MapPackCopyBudget.unusedCopyRetentionSeconds` (24 h) old.
        func removeCopiesIfOlderThan(now: Date = Date()) {
            let fileManager = FileManager.default
            for folder in folders where fileManager.fileExists(atPath: folder.path) {
                let modified = (try? fileManager.attributesOfItem(atPath: folder.path)[.modificationDate]) as? Date
                if MapPackCopyBudget.shouldPruneUnusedCopy(modifiedAt: modified, now: now) {
                    try? fileManager.removeItem(at: folder)
                }
            }
        }

        private func prepareCopiesRoot(_ root: URL, fileManager: FileManager) throws {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var top = root.deletingLastPathComponent()
            try fileManager.createDirectory(at: top, withIntermediateDirectories: true)
            try? top.setResourceValues(values)
        }

        private func openSource(_ path: String, of pack: String) throws -> OpenedSource {
            do {
                let descriptor = try manager.descriptor(for: FilePath(path), searchingInAssetPackWithID: pack)
                var st = Darwin.stat()
                let size: Int64? = Darwin.fstat(descriptor.rawValue, &st) == 0 ? Int64(st.st_size) : nil
                return .descriptor(descriptor, size: size)
            } catch let opening {
                do {
                    let data = try manager.contents(at: FilePath(path), searchingInAssetPackWithID: pack, options: .mappedIfSafe)
                    return .data(data)
                } catch {
                    throw CopyFailure(text: MapPackErrorText.codesFirst("descriptor: \(opening); contents: \(error)"))
                }
            }
        }

        private func readAll(_ source: OpenedSource) throws -> Data {
            switch source {
            case let .data(data):
                return data
            case let .descriptor(descriptor, _):
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 65_536)
                while true {
                    let count = try buffer.withUnsafeMutableBytes { try descriptor.read(into: $0) }
                    if count == 0 { break }
                    data.append(contentsOf: buffer[0 ..< count])
                }
                return data
            }
        }

        private func copy(_ name: String) -> URL? {
            guard let root = MapPackDownloader.copiesFolder else { return nil }
            let own = root.appendingPathComponent(city.packFolder, isDirectory: true)
            let fileManager = FileManager.default
            let destination = MapPack.place(of: name, root: own)
            let fileFolder = name.contains("/") ? String(name.prefix(while: { $0 != "/" })) : city.packFolder
            // Decision 2557: return files already verified and atomically
            // committed during this pass's `pack.json` replacement.
            if atomicallyStaged.contains(name), fileManager.fileExists(atPath: destination.path) {
                return destination
            }
            // Decision 1229: do not copy files outside `onlyFolder`, but return
            // an existing copy if it is already present on disk.
            if let onlyFolder, fileFolder != onlyFolder {
                return fileManager.fileExists(atPath: destination.path) ? destination : nil
            }
            let path = city.assetPackPath(of: name)
            let pack = name.contains("/") ? "mappack-\(name.split(separator: "/")[0])" : city.assetPackID
            let existingSize = size(of: destination)
            if keepsHeld { return existingSize == nil ? nil : destination }
            let folder = root.appendingPathComponent(fileFolder, isDirectory: true)
            let staging = root.deletingLastPathComponent()
                .appendingPathComponent(MapPackCopyBudget.stagingName(run: MapPackDownloader.stagingRun))
            var counted = false
            // Decision 2613: what a full disk was short of, if it comes to that.
            var wantedBytes = expectedSizes[name] ?? 0
            defer {
                if fileManager.fileExists(atPath: staging.path) {
                    try? fileManager.removeItem(at: staging)
                }
            }
            do {
                // Decision 1812 (F3): open source descriptor and inspect its
                // actual size via `fstat` BEFORE writing. Reuse any existing
                // copy whose byte size matches the source, preventing `.earlier`
                // packs from rewriting tens of megabytes on every retry.
                let opened = try openSource(path, of: pack)
                defer {
                    if case let .descriptor(descriptor, _) = opened { try? descriptor.close() }
                }
                let sourceSize: Int64? = switch opened {
                case let .descriptor(_, size): size
                case let .data(data): Int64(data.count)
                }
                if name == "pack.json" {
                    let incoming = try readAll(opened)
                    guard MapPackCopyBudget.isWholeCopy(writtenBytes: Int64(incoming.count), sourceBytes: sourceSize) else {
                        throw CopyFailure(text: "read \(incoming.count) of \(sourceSize ?? 0) B")
                    }
                    if let held = try? Data(contentsOf: destination), held == incoming {
                        return destination
                    }
                    // Decision 1828 (L3-01): a new version replaces every copy,
                    // so the budget must hold all of it before any goes.
                    let wholeBytes = Int64(incoming.count) + MapPackDownloads.baseBytes(listedIn: incoming)
                    wantedBytes = wholeBytes
                    // Decision 2557 (P1-5): pre-check real disk capacity via
                    // OfflineMapCacheBudgetEngine.evaluateDownloadAdmission
                    // BEFORE staging or replacing anything; never delete an
                    // existing pack when free space is insufficient.
                    let freeBytes = MapPackAtomicInstaller.availableDiskBytes(at: root.deletingLastPathComponent())
                    let admission = MapPackAtomicInstaller.evaluateCopyAdmission(
                        city: city,
                        requiredBytes: wholeBytes,
                        freeBytes: freeBytes,
                        isFullPack: true
                    )
                    if case let .blockedInsufficientSpace(shortfall) = admission {
                        return insufficientDiskSpace(path, shortfall: shortfall, held: existingSize == nil ? nil : destination)
                    }
                    guard MapPackDownloader.canCopyBytes(wholeBytes, pack: fileFolder, manifestBytes: manifestBytes) else {
                        return outOfBudget(path, held: existingSize == nil ? nil : destination)
                    }
                    try prepareCopiesRoot(root, fileManager: fileManager)
                    // Decision 2557 (P1-5): stage pack.json and every base
                    // file into a sibling staging directory, verify every
                    // file's size and integrity, and atomically swap `own`
                    // via FileManager.default.replaceItemAt. Any error cleans
                    // up the staging dir in `defer` and leaves any existing
                    // pack at `own` 100% intact.
                    let listedBase = MapPackDownloads.listedFileSizes(in: incoming)
                        .filter { !$0.key.contains("/") }
                        .sorted { $0.key < $1.key }
                    var expectations = [
                        MapPackAtomicInstaller.StagedFileExpectation(
                            relativePath: "pack.json",
                            expectedBytes: Int64(incoming.count)
                        ),
                    ]
                    expectations.append(contentsOf: listedBase.map {
                        MapPackAtomicInstaller.StagedFileExpectation(relativePath: $0.key, expectedBytes: $0.value)
                    })
                    var stagedCount = 0
                    try MapPackAtomicInstaller.installDirectoryAtomically(
                        destination: own,
                        stagingRun: MapPackDownloader.stagingRun,
                        expectedFiles: expectations,
                        fileManager: fileManager,
                        stageInto: { stagingDir in
                            let stagedManifest = stagingDir.appendingPathComponent("pack.json")
                            try incoming.write(to: stagedManifest)
                            MapPackDownloader.recordCopiedBytes(Int64(incoming.count), pack: fileFolder)
                            stagedCount += 1
                            var versions: [String: Int] = [:]
                            for (fileName, _) in listedBase {
                                let filePath = city.assetPackPath(of: fileName)
                                let fileOpened = try openSource(filePath, of: city.assetPackID)
                                defer {
                                    if case let .descriptor(descriptor, _) = fileOpened { try? descriptor.close() }
                                }
                                let fileSourceSize: Int64? = switch fileOpened {
                                case let .descriptor(_, size): size
                                case let .data(data): Int64(data.count)
                                }
                                let stagedFile = stagingDir.appendingPathComponent(fileName)
                                try fileManager.createDirectory(at: stagedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                                let written = try write(fileOpened, to: stagedFile)
                                MapPackDownloader.recordCopiedBytes(written, pack: fileFolder)
                                guard MapPackCopyBudget.isWholeCopy(writtenBytes: written, sourceBytes: fileSourceSize) else {
                                    throw CopyFailure(text: "copied \(written) of \(fileSourceSize ?? 0) B for \(fileName)")
                                }
                                if let packVersion { versions[fileName] = packVersion }
                                stagedCount += 1
                            }
                            if !versions.isEmpty, let encoded = try? JSONEncoder().encode(versions) {
                                try? encoded.write(to: stagingDir.appendingPathComponent(Self.versionsFile), options: .atomic)
                            }
                        },
                        verifyFile: { relativePath, stagedURL in
                            guard relativePath != "pack.json" else { return }
                            if let problem = MapPackFileCheck.problem(name: relativePath, at: stagedURL) {
                                throw MapPackAtomicInstaller.InstallError.validationFailed("\(relativePath): \(problem)")
                            }
                        }
                    )
                    for (fileName, _) in listedBase {
                        atomicallyStaged.insert(fileName)
                    }
                    copied += stagedCount
                    return destination
                }
                // Decision 1828 (L3-06): one of the same size copied from
                // another version of the pack is compared before it is read.
                switch MapPackCopyBudget.heldCopy(
                    heldBytes: existingSize, sourceBytes: sourceSize,
                    heldVersion: copiedVersions(in: folder)[name], currentVersion: packVersion
                ) {
                case .reuse:
                    return destination
                case .compareContents:
                    if try holdsSameBytes(opened, as: destination) {
                        noteCopiedVersion(of: name, in: folder)
                        return destination
                    }
                case .replace:
                    break
                }
                // Decision 1812 (F4): enforce daily per-pack (2× manifest) and
                // app-wide (800 MB) copy byte budgets before writing to disk.
                // Decision 1828 (L3-01): replacing a copy begins an update of
                // its folder, which the budget must hold whole.
                let fileBytes = sourceSize ?? expectedSizes[name] ?? 0
                let remainingBytes = MapPackCopyBudget.bytesToUpdate(
                    name, bytes: fileBytes, listed: expectedSizes, heldBytes: { size(of: MapPack.place(of: $0, root: own)) }
                )
                let plannedBytes = existingSize == nil ? fileBytes : remainingBytes
                // Decision 2557 (P1-5): pre-check disk capacity before copying.
                // Decision 2613: the first file of a folder for all of those
                // still to copy, so a pack that does not fit is not begun.
                wantedBytes = admittedFolders.contains(fileFolder) ? plannedBytes : remainingBytes
                let freeBytes = MapPackAtomicInstaller.availableDiskBytes(at: root.deletingLastPathComponent())
                let admission = MapPackAtomicInstaller.evaluateCopyAdmission(
                    city: city,
                    requiredBytes: wantedBytes,
                    freeBytes: freeBytes,
                    isFullPack: false
                )
                if case let .blockedInsufficientSpace(shortfall) = admission {
                    return insufficientDiskSpace(path, shortfall: shortfall, held: existingSize == nil ? nil : destination)
                }
                admittedFolders.insert(fileFolder)
                guard MapPackDownloader.canCopyBytes(plannedBytes, pack: fileFolder, manifestBytes: manifestBytes) else {
                    return outOfBudget(path, held: existingSize == nil ? nil : destination)
                }
                try prepareCopiesRoot(root, fileManager: fileManager)
                let writtenBytes = try write(opened, to: staging)
                MapPackDownloader.recordCopiedBytes(writtenBytes, pack: fileFolder)
                counted = true
                // Decision 1828 (L3-06): one cut short is not put in place.
                guard MapPackCopyBudget.isWholeCopy(writtenBytes: writtenBytes, sourceBytes: sourceSize) else {
                    throw CopyFailure(text: "copied \(writtenBytes) of \(sourceSize ?? 0) B")
                }
                try putInPlace(staging, at: destination, fileManager: fileManager)
                noteCopiedVersion(of: name, in: folder)
                copied += 1
                return destination
            } catch {
                // What was written before it failed was written all the same.
                if !counted, let written = size(of: staging) {
                    MapPackDownloader.recordCopiedBytes(written, pack: fileFolder)
                }
                try? fileManager.removeItem(at: staging)
                // Decision 2613: the disk filled up all the same: the copy
                // there is stays, and the pack is not taken for a broken one.
                if MapPackErrorClassifier.isDiskFull(error) {
                    let shortfall = MapPackAtomicInstaller.diskFullShortfall(
                        city: city, requiredBytes: wantedBytes,
                        freeBytes: MapPackAtomicInstaller.availableDiskBytes(at: root.deletingLastPathComponent())
                    )
                    return insufficientDiskSpace(path, shortfall: shortfall, held: existingSize == nil ? nil : destination)
                }
                if errors.count < 2 { errors.append("\(path): \(MapPackErrorText.codesFirst(String(describing: error)).prefix(160))") }
                return nil
            }
        }

        private func size(of url: URL) -> Int64? {
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        }

        private func putInPlace(_ staging: URL, at destination: URL, fileManager: FileManager) throws {
            try MapPackAtomicInstaller.replaceFileAtomically(stagedFile: staging, at: destination, fileManager: fileManager)
        }

        /// Decision 2557 (P1-5): free disk space does not meet the storage
        /// budget reserve; preserve any existing held copy untouched.
        private func insufficientDiskSpace(_ path: String, shortfall: Int64, held: URL?) -> URL? {
            if held != nil { keepsHeld = true }
            if storageShortfallBytes == nil { storageShortfallBytes = shortfall }
            if errors.count < 2 { errors.append("\(path): \(MapPackTrouble.insufficientStorageText(shortfallBytes: shortfall))") }
            return held
        }

        /// Decision 1828 (L3-01): today's budget does not hold the file at
        /// `path`: the copy `held` before, if any, is read on, and so are the
        /// others of its version.
        private func outOfBudget(_ path: String, held: URL?) -> URL? {
            budgetExceeded = true
            if held != nil { keepsHeld = true }
            if errors.count < 2 { errors.append("\(path): daily copy budget reached") }
            return held
        }

        /// Decision 1828 (L3-06): the version of the pack each file of a copy
        /// folder was copied from, kept in that folder and removed with it.
        private func copiedVersions(in folder: URL) -> [String: Int] {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.versionsFile)) else { return [:] }
            return (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
        }

        private static let versionsFile = ".copied-versions.json"

        private func noteCopiedVersion(of name: String, in folder: URL) {
            guard let packVersion else { return }
            var versions = copiedVersions(in: folder)
            versions[name] = packVersion
            try? JSONEncoder().encode(versions).write(to: folder.appendingPathComponent(Self.versionsFile), options: .atomic)
        }

        /// Whether the copy at `held` holds byte for byte what `source` does;
        /// `source` is still read from its start afterwards.
        private func holdsSameBytes(_ source: OpenedSource, as held: URL) throws -> Bool {
            let copy = try Data(contentsOf: held, options: .alwaysMapped)
            switch source {
            case let .data(data):
                return data == copy
            case let .descriptor(descriptor, _):
                var buffer = [UInt8](repeating: 0, count: 1 << 20)
                var offset = 0
                while true {
                    let count = try buffer.withUnsafeMutableBytes { try descriptor.read(fromAbsoluteOffset: Int64(offset), into: $0) }
                    if count == 0 { return offset == copy.count }
                    guard offset + count <= copy.count else { return false }
                    let same = copy.withUnsafeBytes { heldBytes in
                        buffer.withUnsafeBytes { memcmp($0.baseAddress!, heldBytes.baseAddress! + offset, count) == 0 }
                    }
                    guard same else { return false }
                    offset += count
                }
            }
        }

        /// Writes `source` to `url` through a 1 MiB streaming buffer (or
        /// directly from mapped data) and returns the number of bytes written.
        private func write(_ source: OpenedSource, to url: URL) throws -> Int64 {
            switch source {
            case let .data(data):
                try data.write(to: url)
                return Int64(data.count)
            case let .descriptor(descriptor, _):
                guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                    throw CopyFailure(text: "cannot create the copy")
                }
                let out = try FileHandle(forWritingTo: url)
                defer { try? out.close() }
                var buffer = [UInt8](repeating: 0, count: 1 << 20)
                var totalWritten: Int64 = 0
                while true {
                    let count = try buffer.withUnsafeMutableBytes { try descriptor.read(into: $0) }
                    if count == 0 { break }
                    try out.write(contentsOf: buffer[0 ..< count])
                    totalWritten += Int64(count)
                }
                return totalWritten
            }
        }
    }

    private struct CopyFailure: Error, CustomStringConvertible {
        let text: String
        var description: String { text }
    }

    private struct FetchError: Error, CustomStringConvertible {
        let text: String
        /// Decision 1288: it ends a download that stood still at its start.
        /// Decision 1331: or a call to the system given up on. Decision
        /// 2613: or it is of a full disk or a cache the system may not write,
        /// which no other way of asking mends.
        let stalled: Bool
        /// Decision 2613: the download that stood still, where one did.
        let stall: MapPackStall?
        var description: String { text }

        init(text: String, stalled: Bool = false, stall: MapPackStall? = nil) {
            self.text = text
            self.stalled = stalled || MapPackRecovery.isTerminal(text)
            self.stall = stall
        }

        /// Decision 2580: it is not tried again by itself: the player frees
        /// some room first.
        static func insufficientStorage(shortfallBytes: Int64) -> FetchError {
            FetchError(text: MapPackTrouble.insufficientStorageText(shortfallBytes: shortfallBytes), stalled: true)
        }
    }

    /// Decision 1331: the player cancelled a fetch while it ran.
    private struct MapPackCancelled: Error {}

    /// Decision 1331: the packs found in the system's manifest, its
    /// versions' summary, and the first ID it does not list.
    private struct ResolvedPacks: Sendable {
        let packs: [AssetPack]
        let summary: String
        let missing: String?
    }

    /// Decision 1331: removes the asset pack `id` from the device, given up
    /// on (``MapPackPhaseTimeout``) when the system does not answer.
    /// Decision 1341: and kept as under way until the system's call ends
    /// (``MapPackPendingRemovals``): no download of it starts meanwhile.
    private static func removePack(_ id: String, from manager: AssetPackManager) async throws {
        try await MapPackPhaseDeadline.remove(id) { try await manager.remove(assetPackWithID: id) }
    }

    /// Decision 1331: the stall watches of the downloads under way, so the
    /// app's return to the foreground reaches them.
    private static let stallWatches = OSAllocatedUnfairLock(initialState: [UUID: OSAllocatedUnfairLock<MapPackStallWatch>]())

    /// Decision 1331: the app came back to the foreground. In the
    /// background the system may go on downloading without the app
    /// hearing of it, so a healthy one is not given up on in the first
    /// seconds back. Decision 2613: its wait is not started over
    /// (``MapPackStallWatch/noteResumed(at:)``).
    static func appBecameActive() {
        let now = Date().timeIntervalSinceReferenceDate
        let watches = stallWatches.withLock { Array($0.values) }
        for watch in watches { watch.withLock { $0.noteResumed(at: now) } }
    }
}
