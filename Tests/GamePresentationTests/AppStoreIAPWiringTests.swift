import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1791: cross-platform tests for `GameLauncher` paywall wiring,
/// `MapNewGameAccess`, `takeMap` starter claim / blocking, friend shared
/// network gating, `MapUnlockCopy` hygiene, and P-A4 Branch A refunded notice.
@MainActor
final class AppStoreIAPWiringTests: XCTestCase {
    // MARK: - Self-contained doubles

    @MainActor
    private final class StubStoreClient: IAPStoreClientProtocol {
        var entitlements: [IAPStoreTransactionEvent] = []
        var appTransaction: IAPStoreAppTransactionResult = .unavailable

        func fetchProduct(productID: String) async -> IAPStoreProductFetchResult {
            .found(IAPStoreProductInfo(productID: productID, displayName: "Unlock All Maps", displayPrice: "NT$150", isFamilyShareable: false))
        }

        func purchase(productID: String) async -> IAPStoreTransactionEvent {
            .verified(IAPVerifiedTransaction(productID: productID, transactionID: 9001, originalID: 9001, purchaseDate: 1_700_000_100))
        }

        func syncAndRestore() async -> IAPStoreSyncResult {
            .synced(entitlements)
        }

        func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult {
            .entitlements(entitlements)
        }

        func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult {
            appTransaction
        }

        nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> {
            AsyncStream { $0.finish() }
        }

        func finish(transactionID: UInt64) async {}
    }

    private final class StubKeychain: IAPKeychainStoreProtocol, @unchecked Sendable {
        struct ReadFailure: Error {}
        private let lock = NSLock()
        private var store: [String: Data] = [:]
        var failReads = false

        func readData(forKey key: String) throws -> Data? {
            lock.lock()
            defer { lock.unlock() }
            if failReads { throw ReadFailure() }
            return store[key]
        }

        func writeData(_ data: Data, forKey key: String) throws {
            lock.lock()
            defer { lock.unlock() }
            store[key] = data
        }
    }

    @MainActor
    private final class StubClock: IAPCoordinatorClockProtocol {
        var now: Int64 = 1_700_000_000
        func nowUnixSeconds() -> Int64 { now }
        func sleep(seconds: Int64) async throws {
            let bounded = UInt64(min(max(seconds, 1), 31_536_000))
            try await Task.sleep(nanoseconds: bounded * 1_000_000_000)
        }
    }

    private func tempFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AppStoreIAPWiringTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeCoordinator(
        paywallEnabled: Bool = true,
        firstLockedBuild: Int? = nil,
        client: StubStoreClient = StubStoreClient(),
        keychain: StubKeychain = StubKeychain()
    ) -> AppStoreIAPCoordinator {
        let config = IAPStoreConfiguration(
            allRegionsProductID: "unlock_all_maps",
            familySharingEnabled: false,
            firstLockedBuild: firstLockedBuild,
            isPaywallEnabled: paywallEnabled
        )
        return AppStoreIAPCoordinator(configuration: config, client: client, keychain: keychain, clock: StubClock())
    }

    private func makeLauncher(
        in directory: URL,
        overseas: Set<OverseasMap> = [.hongKong, .rovaniemi],
        language: DisplayLanguage = .traditionalChinese,
        coordinator: AppStoreIAPCoordinator? = nil
    ) async -> GameLauncher {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: language)
        await launcher.loadRealWorldData {
            RealWorldData.load(overseas: overseas, pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        }.value
        if let coordinator {
            launcher.mapUnlock = coordinator
            await coordinator.start(localEvidence: launcher.starterEvidence())
        }
        return launcher
    }

    // MARK: - U1 & U2: MapNewGameAccess

    func testNewGameAccessWhenPaywallOffOrAlwaysFreeMaps() async {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let disabledCoordinator = makeCoordinator(paywallEnabled: false)
        let launcherOff = await makeLauncher(in: directory, coordinator: disabledCoordinator)
        XCTAssertFalse(launcherOff.isPaywallActive)
        for id in ["taiwan", "hongKong", "fukuoka", "kyushuYamaguchi", "kansai", "rovaniemi", "unknown-map"] {
            XCTAssertEqual(launcherOff.newGameAccess(forMapID: id), .open, id)
        }

        let enabledCoordinator = makeCoordinator(paywallEnabled: true)
        let launcherOn = await makeLauncher(in: directory, coordinator: enabledCoordinator)
        XCTAssertTrue(launcherOn.isPaywallActive)
        XCTAssertEqual(launcherOn.newGameAccess(forMapID: "rovaniemi"), .open)
        XCTAssertEqual(launcherOn.newGameAccess(forMapID: "unknown-map"), .open)
        XCTAssertEqual(launcherOn.newGameAccess(forMapID: "fukuoka"), .needsFreePick(.kyushuYamaguchi))
        XCTAssertEqual(launcherOn.newGameAccess(forMapID: "kyushuYamaguchi"), .needsFreePick(.kyushuYamaguchi))
    }

    func testNewGameAccessTransitionsAcrossStarterBundleAndLegacy() async {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Unselected starter -> all four regions are `.needsFreePick`.
        let client = StubStoreClient()
        let coordinator = makeCoordinator(paywallEnabled: true, client: client)
        let launcher = await makeLauncher(in: directory, coordinator: coordinator)
        XCTAssertEqual(launcher.newGameAccess(forMapID: "taiwan"), .needsFreePick(.taiwan))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "hongKong"), .needsFreePick(.hongKong))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "fukuoka"), .needsFreePick(.kyushuYamaguchi))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "kansai"), .needsFreePick(.kansai))

        // Claim Taiwan -> Taiwan `.open`, other three `.locked`.
        XCTAssertEqual(coordinator.claimStarterRegion(.taiwan), .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan"))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "taiwan"), .open)
        XCTAssertEqual(launcher.newGameAccess(forMapID: "hongKong"), .locked(.hongKong))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "fukuoka"), .locked(.kyushuYamaguchi))
        XCTAssertEqual(launcher.newGameAccess(forMapID: "kansai"), .locked(.kansai))

        // Demo mode does NOT bypass the paywall.
        launcher.isDemoMode = true
        XCTAssertEqual(launcher.newGameAccess(forMapID: "hongKong"), .locked(.hongKong))
        launcher.isDemoMode = false

        // Purchase bundle -> all four `.open`.
        let result = await coordinator.purchaseAllRegions()
        XCTAssertEqual(result, .purchased)
        for id in ["taiwan", "hongKong", "fukuoka", "kansai"] {
            XCTAssertEqual(launcher.newGameAccess(forMapID: id), .open, id)
        }

        // Legacy production player (< firstLockedBuild) -> all four `.open`.
        let legacyClient = StubStoreClient()
        legacyClient.appTransaction = .verified(originalAppVersion: "177", environment: .production)
        let legacyCoordinator = makeCoordinator(paywallEnabled: true, firstLockedBuild: 178, client: legacyClient)
        let legacyLauncher = await makeLauncher(in: directory, coordinator: legacyCoordinator)
        for id in ["taiwan", "hongKong", "fukuoka", "kansai"] {
            XCTAssertEqual(legacyLauncher.newGameAccess(forMapID: id), .open, id)
        }
    }

    // MARK: - U3, U4, U5, U6: takeMap, entry gates & friend shared networks

    func testTakeMapClaimsFreeStarterWritesPreferencesAndRespectsStorageUnavailable() async {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let failingKeychain = StubKeychain()
        failingKeychain.failReads = true
        let failingCoordinator = makeCoordinator(paywallEnabled: true, keychain: failingKeychain)
        let failingLauncher = await makeLauncher(in: directory, coordinator: failingCoordinator)

        XCTAssertFalse(failingLauncher.takeMap("taiwan"))
        XCTAssertNil(failingLauncher.preferences.freeMap)
        XCTAssertEqual(failingLauncher.message?.kind, .failure)
        XCTAssertEqual(failingLauncher.message?.text, MapUnlockCopy.resultStorage(in: .traditionalChinese))

        let okCoordinator = makeCoordinator(paywallEnabled: true)
        let okLauncher = await makeLauncher(in: directory, coordinator: okCoordinator)
        XCTAssertTrue(okLauncher.takeMap("hongKong"))
        XCTAssertEqual(okLauncher.preferences.freeMap, "hongKong")
        XCTAssertEqual(okLauncher.preferences.airRoutesOpened, [], "paywall must not mutate layer 3 airRoutesOpened")
        XCTAssertEqual(okCoordinator.snapshot().starterRegion, .hongKong)
    }

    func testCheckAirRoutesDoesNotUnlockOrEmitNewsWhenPaywallActive() async throws {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let coordinator = makeCoordinator(paywallEnabled: true)
        let launcher = await makeLauncher(in: directory, overseas: [.hongKong], coordinator: coordinator)
        XCTAssertTrue(launcher.takeMap("taiwan"))

        var world = GameWorld.newWholeTaiwanGame()
        let index = try XCTUnwrap(world.airports.firstIndex { $0.englishName == "Kaohsiung International Airport" })
        world.airports[index].yesterdayRiders = 900
        let session = GameSession(world: world, language: .traditionalChinese)
        launcher.checkAirRoutes(of: session)

        XCTAssertEqual(launcher.preferences.airRoutesOpened, [])
        XCTAssertNil(session.message)
        XCTAssertTrue(session.airRoutes.isPaywallActive)
        XCTAssertTrue(session.airRoutes.isLockedByPurchase("hongKong"))
    }

    func testAllNewGameEntriesBlockLockedRegionsWhileOutsideTaiwanFreePlacementStaysOpen() async throws {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let coordinator = makeCoordinator(paywallEnabled: true)
        let launcher = await makeLauncher(in: directory, overseas: [.hongKong, .rovaniemi], coordinator: coordinator)
        // Lock Hong Kong as starter -> Taiwan is locked.
        XCTAssertEqual(coordinator.claimStarterRegion(.hongKong), .claimed(region: .hongKong, mapIDForLocalPreferences: "hongKong"))

        // 1. startWholeTaiwan blocked
        launcher.pendingUnlock = nil
        launcher.startWholeTaiwan()
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.pendingUnlock, .taiwan)

        // 2. startNewGame(at:) inside Taiwan blocked
        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        launcher.pendingUnlock = nil
        launcher.startNewGame(at: taipei)
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.pendingUnlock, .taiwan)

        // 3. openRealWorldGame(at:) inside Taiwan blocked
        launcher.pendingUnlock = nil
        XCTAssertNil(launcher.openRealWorldGame(at: taipei))
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.pendingUnlock, .taiwan)

        // 4. startOverseasMap blocked for locked Kansai even without pack downloaded
        launcher.pendingUnlock = nil
        XCTAssertFalse(launcher.startOverseasMap(.kansai))
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.pendingUnlock, .kansai)

        // 5. Free placement outside Taiwan stays open!
        let london = try XCTUnwrap(GeoAnchor(latitudeDegrees: 51.5074, longitudeDegrees: -0.1278))
        launcher.pendingUnlock = nil
        launcher.startNewGame(at: london)
        XCTAssertNotNil(launcher.session)
        XCTAssertNil(launcher.pendingUnlock)
    }

    func testSharedNetworkNewGameIsGatedWhileLookRemainsOpen() async throws {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let coordinator = makeCoordinator(paywallEnabled: true)
        let launcher = await makeLauncher(in: directory, overseas: [.hongKong], coordinator: coordinator)
        XCTAssertEqual(coordinator.claimStarterRegion(.hongKong), .claimed(region: .hongKong, mapIDForLocalPreferences: "hongKong"))

        let taiwanWorld = GameWorld.newWholeTaiwanGame()
        let data = try SaveLibrary.encode(taiwanWorld, at: Date())
        let network = try SharedNetwork(data: data)

        // `.newGame` in locked Taiwan is blocked and sets `pendingUnlock`.
        launcher.pendingUnlock = nil
        await launcher.play(network, as: .newGame).value
        XCTAssertNil(launcher.session)
        XCTAssertEqual(launcher.pendingUnlock, .taiwan)

        // `.look` in locked Taiwan is never blocked.
        launcher.pendingUnlock = nil
        await launcher.play(network, as: .look).value
        XCTAssertNotNil(launcher.session)
        XCTAssertTrue(launcher.isLookingAtSharedNetwork)
        XCTAssertNil(launcher.pendingUnlock)

        // Blank shared network `.newGame` is never blocked.
        let blankData = try SaveLibrary.encode(GameWorld.newGame(), at: Date())
        let blankNetwork = try SharedNetwork(data: blankData)
        await launcher.play(blankNetwork, as: .newGame).value
        XCTAssertNotNil(launcher.session)
        XCTAssertFalse(launcher.isLookingAtSharedNetwork)
        XCTAssertNil(launcher.pendingUnlock)
    }

    // MARK: - U13 & U14: Copy hygiene & P-A4 Branch A

    func testMapUnlockCopyHygieneInAllThreeLanguages() {
        let prohibitedMarketing = [
            "訂閱", "サブスク", "subscription", "試用", "トライアル", "trial",
            "NT$", "$", "¥", "HK$", "€", "4.99", "6.99",
        ]
        // Collect operator names from TrilingualRailGlossarySpec plus explicit rail/airline marks.
        let operatorMarks = [
            "台鐵", "臺鐵", "台鉄", "台灣高鐵", "台湾新幹線", "台北捷運", "台北MRT",
            "港鐵", "香港MTR", "JR九州", "JR西日本", "阪急", "阪神電車", "阪神電鉄", "阪神本線", "近鐵", "近鉄", "西鐵", "西鉄", "大阪メトロ",
        ]

        for language in DisplayLanguage.allCases {
            let samples: [String] = [
                MapUnlockCopy.productName(in: language),
                MapUnlockCopy.paywallLead(in: language),
                MapUnlockCopy.paywallList(in: language),
                MapUnlockCopy.paywallOneTime(in: language),
                MapUnlockCopy.paywallSaves(in: language),
                MapUnlockCopy.paywallDownload(in: language),
                MapUnlockCopy.paywallBuy(price: "PRICE_TOKEN", in: language),
                MapUnlockCopy.paywallBuyLoading(in: language),
                MapUnlockCopy.paywallRetry(in: language),
                MapUnlockCopy.paywallRestore(in: language),
                MapUnlockCopy.paywallClose(in: language),
                MapUnlockCopy.paywallPlay(in: language),
                MapUnlockCopy.seeDetails(in: language),
                MapUnlockCopy.lockedRow(in: language),
                MapUnlockCopy.airLocked(region: .hongKong, in: language),
                MapUnlockCopy.freeHintPicker(in: language),
                MapUnlockCopy.freeRow(region: .taiwan, in: language),
                MapUnlockCopy.freeConfirmTitle(region: .kansai, in: language),
                MapUnlockCopy.freeConfirmBody(in: language),
                MapUnlockCopy.freeConfirmOK(region: .kyushuYamaguchi, in: language),
                MapUnlockCopy.freeConfirmCancel(in: language),
                MapUnlockCopy.freeNoneRefunded(in: language),
                MapUnlockCopy.resultStorage(in: language),
                MapUnlockCopy.resultBought(in: language),
                MapUnlockCopy.resultAskToBuy(in: language),
                MapUnlockCopy.resultTimeout(in: language),
                MapUnlockCopy.resultOffline(in: language),
                MapUnlockCopy.resultFailed(in: language),
                MapUnlockCopy.resultUnverified(in: language),
                MapUnlockCopy.resultRestricted(in: language),
                MapUnlockCopy.resultUnavailable(in: language),
                MapUnlockCopy.resultRestored(in: language),
                MapUnlockCopy.resultNone(in: language),
                MapUnlockCopy.resultOfflineRestore(in: language),
                MapUnlockCopy.noticeRevokedRefund(in: language),
                MapUnlockCopy.noticeRevokedFamily(in: language),
                MapUnlockCopy.noticeRevokedNotOwned(in: language),
                MapUnlockCopy.noticeOK(in: language),
                MapUnlockCopy.settingsSection(in: language),
                MapUnlockCopy.settingsStatusLocked(starterRegion: .taiwan, in: language),
                MapUnlockCopy.settingsStatusLockedUnselected(in: language),
                MapUnlockCopy.settingsStatusOwn(in: language),
                MapUnlockCopy.settingsStatusFamily(in: language),
                MapUnlockCopy.settingsStatusLegacy(in: language),
                MapUnlockCopy.legacyWelcomeTitle(in: language),
                MapUnlockCopy.legacyWelcomeBody(in: language),
                MapUnlockCopy.aboutDisclaimer(in: language),
            ]
            for text in samples {
                XCTAssertFalse(text.isEmpty, "Empty copy in \(language)")
                let lower = text.lowercased()
                for forbidden in prohibitedMarketing {
                    XCTAssertFalse(lower.contains(forbidden.lowercased()), "Forbidden '\(forbidden)' in \(language): \(text)")
                }
                for op in operatorMarks {
                    XCTAssertFalse(text.contains(op), "Operator '\(op)' in \(language): \(text)")
                }
            }

            // Product name appears consistently from the single constant.
            let product = MapUnlockCopy.productName(in: language)
            XCTAssertTrue(MapUnlockCopy.lockedRow(in: language).contains(product))
            XCTAssertTrue(MapUnlockCopy.airLocked(region: .hongKong, in: language).contains(product))
            XCTAssertTrue(MapUnlockCopy.freeConfirmBody(in: language).contains(product))
            XCTAssertTrue(MapUnlockCopy.noticeRevokedRefund(in: language).contains(product))

            // Region list dynamically includes every `IAPRegion.allCases` region.
            let regionList = MapUnlockCopy.regionList(in: language)
            for region in IAPRegion.allCases {
                XCTAssertTrue(regionList.contains(MapUnlockCopy.regionName(region, in: language)), "\(region) missing in \(language)")
            }
        }

        // Japanese product name uses the unified constant, and Buy button uses 購入 (not 買収).
        XCTAssertEqual(MapUnlockCopy.productName(in: .japanese), "全地図解放")
        XCTAssertEqual(MapUnlockCopy.productName(in: .english), "Unlock All Maps")
        XCTAssertEqual(MapUnlockCopy.productName(in: .traditionalChinese), "全地圖解鎖")
        XCTAssertEqual(MapUnlockCopy.paywallBuy(price: "¥800", in: .japanese), "¥800で購入")
        XCTAssertFalse(MapUnlockCopy.paywallBuy(price: "¥800", in: .japanese).contains("買収"))
    }

    func testRefundedWithoutStarterShowsBranchARefundedNotice() async {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let client = StubStoreClient()
        let coordinator = makeCoordinator(paywallEnabled: true, client: client)
        let launcher = await makeLauncher(in: directory, overseas: [.hongKong], coordinator: coordinator)

        // Purchase without picking a free starter, then refund.
        let bought = await coordinator.purchaseAllRegions()
        XCTAssertEqual(bought, .purchased)
        await coordinator.handleTransactionUpdate(
            .verified(IAPVerifiedTransaction(
                productID: "unlock_all_maps",
                transactionID: 9002,
                originalID: 9001,
                purchaseDate: 1_700_000_100,
                revocationDate: 1_700_000_200
            ))
        )

        let snap = coordinator.snapshot()
        XCTAssertNil(snap.starterRegion)
        XCTAssertFalse(snap.needsStarterSelection)
        XCTAssertEqual(snap.unlockOrigin, .locked)
        XCTAssertEqual(snap.entitlementLossNotice, .refunded)

        for language in DisplayLanguage.allCases {
            XCTAssertEqual(
                MapUnlockCopy.pickerHint(for: snap, in: language),
                MapUnlockCopy.freeNoneRefunded(in: language)
            )
            XCTAssertEqual(
                launcher.airRoutes.firstMapHint(in: language),
                MapUnlockCopy.freeNoneRefunded(in: language)
            )
        }
        // All four regions are locked (`canStart == false`) under P-A4 Branch A.
        XCTAssertFalse(launcher.airRoutes.canStart("taiwan"))
        XCTAssertFalse(launcher.airRoutes.canStart("hongKong"))
    }

    // MARK: - U16: Decision file header

    func testDecision1791HasNumberAndTitle() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let decision = try String(contentsOf: root.appendingPathComponent("docs/decisions/1791.md"), encoding: .utf8)
        XCTAssertNotNil(decision.range(of: #"^### 1791\. [^\s]"#, options: .regularExpression))
    }
}
