import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1791 (U7 & U8): `AirRoutes` paywall branch (`opensByBuying == nil`,
/// `airRouteText` returning `air.locked`, `overseasMapRows` suppressing downloads
/// on locked regions) and 0.7.x confirmation regression when paywall is off.
@MainActor
final class AirRoutesPaywallTests: XCTestCase {
    @MainActor
    private final class StubStoreClient: IAPStoreClientProtocol {
        func fetchProduct(productID: String) async -> IAPStoreProductFetchResult { .notFound }
        func purchase(productID: String) async -> IAPStoreTransactionEvent { .userCancelled }
        func syncAndRestore() async -> IAPStoreSyncResult { .synced([]) }
        func currentVerifiedEntitlements() async -> IAPStoreEntitlementsResult { .entitlements([]) }
        func fetchOriginalAppTransaction() async -> IAPStoreAppTransactionResult { .unavailable }
        nonisolated func transactionUpdatesStream() -> AsyncStream<IAPStoreTransactionEvent> { AsyncStream { $0.finish() } }
        func finish(transactionID: UInt64) async {}
    }

    private final class StubKeychain: IAPKeychainStoreProtocol, @unchecked Sendable {
        private var data: [String: Data] = [:]
        func readData(forKey key: String) throws -> Data? { data[key] }
        func writeData(_ data: Data, forKey key: String) throws { self.data[key] = data }
    }

    @MainActor
    private final class StubClock: IAPCoordinatorClockProtocol {
        func nowUnixSeconds() -> Int64 { 1_700_000_000 }
        func sleep(seconds: Int64) async throws {}
    }

    private func tempFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AirRoutesPaywallTests-\(UUID().uuidString)", isDirectory: true)
    }

    func testOpensByBuyingIsNilAndAirRouteTextShowsPaywallMessageWhenLocked() throws {
        let routes = AirRoutes(
            cities: [.hongKong],
            opened: [AirMap.taiwan.id],
            here: AirMap.taiwan.id,
            isPaywallActive: true,
            paywallLockedMapIDs: [OverseasMap.hongKong.rawValue],
            paywallHint: .starter(.taiwan)
        )
        XCTAssertNil(routes.opensByBuying("香港", in: .traditionalChinese))
        XCTAssertNil(routes.opensByBuying("香港", in: .english))
        XCTAssertNil(routes.opensByBuying("香港", in: .japanese))

        let world = GameWorld.newWholeTaiwanGame()
        let kaohsiung = try XCTUnwrap(world.airportDays().first { $0.airport.englishName == "Kaohsiung International Airport" })
        for language in DisplayLanguage.allCases {
            XCTAssertEqual(
                kaohsiung.airRouteText(in: language, routes: routes),
                MapUnlockCopy.airLocked(region: .hongKong, in: language)
            )
            XCTAssertEqual(
                kaohsiung.airRouteText(in: language, routes: routes, lockedByPurchase: { $0 == "hongKong" }),
                MapUnlockCopy.airLocked(region: .hongKong, in: language)
            )
            // When unlocked, returns the standard open-flights message (no paywall text).
            let unlocked = kaohsiung.airRouteText(in: language, routes: routes, lockedByPurchase: { _ in false })
            XCTAssertNotNil(unlocked)
            XCTAssertNotEqual(unlocked, MapUnlockCopy.airLocked(region: .hongKong, in: language))
        }
    }

    func testOverseasMapRowsSuppressDownloadPromptWhenLockedByPaywall() async throws {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        let config = IAPStoreConfiguration(
            allRegionsProductID: "unlock_all_maps",
            familySharingEnabled: false,
            firstLockedBuild: nil,
            isPaywallEnabled: true
        )
        let coordinator = AppStoreIAPCoordinator(
            configuration: config,
            client: StubStoreClient(),
            keychain: StubKeychain(),
            clock: StubClock()
        )
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.hongKong))
        let hkPlace = try XCTUnwrap(OverseasPlace(city: .hongKong, manifest: try pack.file("pack", "json")))
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        launcher.overseasAwaited = [hkPlace]
        launcher.mapUnlock = coordinator
        await coordinator.start(localEvidence: launcher.starterEvidence())

        // Claim Taiwan so Hong Kong is locked behind the paywall.
        XCTAssertEqual(coordinator.claimStarterRegion(.taiwan), .claimed(region: .taiwan, mapIDForLocalPreferences: "taiwan"))

        let rows = launcher.overseasMapRows(in: .traditionalChinese, status: { _ in .notAsked }, percent: { _ in nil })
        let hkRow = rows.first { $0.city == .hongKong }
        XCTAssertNotNil(hkRow)
        XCTAssertEqual(hkRow?.closed, MapUnlockCopy.lockedRow(in: .traditionalChinese))
        XCTAssertEqual(hkRow?.asksForDownload, false)
        XCTAssertEqual(hkRow?.waitsForDownload, false)
        XCTAssertFalse(launcher.askForMapPack(of: .hongKong))
    }

    func testFirstMapConfirmationSwitchesCleanlyBetweenPaywallOffAndPaywallOn() async {
        let directory = tempFolder()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Paywall OFF: preserves exact 1426 / 0.7.x confirmation strings.
        let launcherOff = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcherOff.loadRealWorldData {
            RealWorldData.load(overseas: [.hongKong, .rovaniemi], pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        }.value
        XCTAssertEqual(launcherOff.firstMapConfirmation(for: AirMap.taiwan.id), "要選台灣作為第一張實景地圖嗎？")
        XCTAssertEqual(
            launcherOff.firstMapConfirmationMessage(for: AirMap.taiwan.id),
            "其他地區要等航線開航後才能玩。羅瓦涅米隨時可玩。"
        )
        XCTAssertEqual(launcherOff.firstMapConfirmationConfirmLabel(for: AirMap.taiwan.id), "開始")
        XCTAssertEqual(launcherOff.firstMapConfirmationCancelLabel(), "取消")

        // Paywall ON: uses 0.8.0 `free.confirm.*` copy.
        let config = IAPStoreConfiguration(
            allRegionsProductID: "unlock_all_maps",
            familySharingEnabled: false,
            firstLockedBuild: nil,
            isPaywallEnabled: true
        )
        let coordinator = AppStoreIAPCoordinator(
            configuration: config,
            client: StubStoreClient(),
            keychain: StubKeychain(),
            clock: StubClock()
        )
        launcherOff.mapUnlock = coordinator
        await coordinator.start(localEvidence: launcherOff.starterEvidence())

        XCTAssertEqual(
            launcherOff.firstMapConfirmation(for: AirMap.taiwan.id),
            MapUnlockCopy.freeConfirmTitle(region: .taiwan, in: .traditionalChinese)
        )
        XCTAssertEqual(
            launcherOff.firstMapConfirmationMessage(for: AirMap.taiwan.id),
            MapUnlockCopy.freeConfirmBody(in: .traditionalChinese)
        )
        XCTAssertEqual(
            launcherOff.firstMapConfirmationConfirmLabel(for: AirMap.taiwan.id),
            MapUnlockCopy.freeConfirmOK(region: .taiwan, in: .traditionalChinese)
        )
        XCTAssertEqual(
            launcherOff.firstMapConfirmationCancelLabel(),
            MapUnlockCopy.freeConfirmCancel(in: .traditionalChinese)
        )
        XCTAssertNil(launcherOff.firstMapConfirmation(for: OverseasMap.rovaniemi.rawValue))
    }
}
