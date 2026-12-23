import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class CameraSpotsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "CameraSpotsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testCodableRoundTripPreservesAllFields() throws {
        let spot = CameraSpot(
            id: UUID(),
            name: "台北車站高架視野",
            worldX: 128_400.5,
            worldY: 256_800.25,
            targetElevation: 18.5,
            distance: 320.0,
            referenceSize: 42.5,
            heading: 0.75,
            pitch: 0.9,
            lean: 0.2,
            savedIn3D: true
        )
        let data = try JSONEncoder().encode([spot])
        let decoded = try JSONDecoder().decode([CameraSpot].self, from: data)
        XCTAssertEqual(decoded.count, 1)
        let restored = decoded[0]
        XCTAssertEqual(restored.id, spot.id)
        XCTAssertEqual(restored.name, spot.name)
        XCTAssertEqual(restored.worldX, spot.worldX, accuracy: 1e-6)
        XCTAssertEqual(restored.worldY, spot.worldY, accuracy: 1e-6)
        XCTAssertEqual(restored.targetElevation, spot.targetElevation, accuracy: 1e-6)
        XCTAssertEqual(restored.distance, spot.distance, accuracy: 1e-6)
        XCTAssertEqual(restored.referenceSize ?? -1, spot.referenceSize ?? -2, accuracy: 1e-6)
        XCTAssertEqual(restored.heading, spot.heading, accuracy: 1e-6)
        XCTAssertEqual(restored.pitch ?? -1, spot.pitch ?? -2, accuracy: 1e-6)
        XCTAssertEqual(restored.lean, spot.lean, accuracy: 1e-6)
        XCTAssertEqual(restored.savedIn3D, true)
    }

    /// Decision 1913: a spot leaned to 80° comes back as it was left, up
    /// to where the lean fades out.
    func testALeanedSpotComesBackAsItWasLeft() throws {
        for distance in [60, 200, 800, 1_200, 1_800, 3_000] as [Float] {
            let camera = Map3DCamera(distance: distance, heading: 0.5).leaned(dy: -1_000)
            let spot = CameraSpot(name: "天際線", worldX: 0, worldY: 0, distance: Double(distance), heading: 0.5, lean: Double(camera.lean))
            let kept = try JSONDecoder().decode(CameraSpot.self, from: JSONEncoder().encode(spot))
            XCTAssertEqual(kept, spot)
            XCTAssertEqual(kept.camera3D(from: Map3DCamera(), target: .zero).tilt, camera.tilt, accuracy: 1e-5, "\(distance) m")
        }
        XCTAssertEqual(CameraSpot(name: "", worldX: 0, worldY: 0, lean: 9).lean, Double(Map3DCamera.mostLean))
        XCTAssertEqual(CameraSpot(name: "", worldX: 0, worldY: 0, lean: .nan).lean, 0)
    }

    /// Decision 1913: a spot saved before it (decision 555's lean, a share
    /// of the distance's own tilt, 60° at most) shows the view it was
    /// saved with, not the lean read by the new rule.
    func testASpotSavedBeforeTheWiderLeanKeepsItsView() throws {
        for distance in [60, 200, 400, 600, 780, 800, 1_200] as [Float] {
            for lean in [0, 0.2, 0.6, Double.pi / 3] {
                let json = """
                {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"舊鏡位","worldX":1,"worldY":2,"targetElevation":3,
                 "distance":\(distance),"heading":0.5,"lean":\(lean),"savedIn3D":true}
                """
                let spot = try JSONDecoder().decode(CameraSpot.self, from: Data(json.utf8))
                let own = Map3DCamera.tilt(atDistance: distance)
                let was = min(own + Float(lean) * own / Map3DCamera.mostTilt, max(own, .pi / 3))
                XCTAssertEqual(spot.camera3D(from: Map3DCamera(), target: .zero).tilt, was, accuracy: 1e-5, "\(distance) m, lean \(lean)")
                XCTAssertNil(spot.pitch)
                XCTAssertNil(spot.referenceSize)
                // Saved again, it is not taken for an old one twice.
                XCTAssertEqual(try JSONDecoder().decode(CameraSpot.self, from: JSONEncoder().encode(spot)), spot)
            }
        }
    }

    func testMaximumTenSpotsCapEnforced() {
        let mapKey = "geo:250478000,121517000"
        var list: [CameraSpot] = []
        for index in 1...CameraSpotStore.maximumSpots {
            let spot = CameraSpot(name: "景點 \(index)", worldX: Double(index * 1_000), worldY: 2_000)
            let updated = CameraSpotStore.addAndSave(spot, for: mapKey, in: defaults)
            XCTAssertNotNil(updated)
            list = updated ?? []
        }
        XCTAssertEqual(list.count, 10)
        XCTAssertEqual(CameraSpotStore.load(for: mapKey, in: defaults).count, 10)

        let overflow = CameraSpot(name: "景點 11", worldX: 11_000, worldY: 2_000)
        XCTAssertNil(CameraSpotStore.add(overflow, to: list))
        XCTAssertNil(CameraSpotStore.addAndSave(overflow, for: mapKey, in: defaults))
        XCTAssertEqual(CameraSpotStore.load(for: mapKey, in: defaults).count, 10)
    }

    func testAddRenameAndDeletePersistCorrectly() {
        let mapKey = "geo:226390000,120302000"
        let first = CameraSpot(name: "  高雄車站  ", worldX: 10_000, worldY: 20_000, distance: 250)
        let second = CameraSpot(name: "愛河口", worldX: 30_000, worldY: 40_000, distance: 500)

        let afterFirst = CameraSpotStore.addAndSave(first, for: mapKey, in: defaults)
        XCTAssertEqual(afterFirst?.map(\.name), ["高雄車站"])

        let afterSecond = CameraSpotStore.addAndSave(second, for: mapKey, in: defaults)
        XCTAssertEqual(afterSecond?.count, 2)

        // Blank rename is ignored.
        let afterBlankRename = CameraSpotStore.renameAndSave(id: first.id, to: "   \n ", for: mapKey, in: defaults)
        XCTAssertEqual(afterBlankRename.first?.name, "高雄車站")

        // Valid rename trims whitespace and persists.
        let afterRename = CameraSpotStore.renameAndSave(id: first.id, to: "  高雄新站天棚  ", for: mapKey, in: defaults)
        XCTAssertEqual(afterRename.first?.name, "高雄新站天棚")
        XCTAssertEqual(CameraSpotStore.load(for: mapKey, in: defaults).first?.name, "高雄新站天棚")

        // Delete removes only the matching spot.
        let afterDelete = CameraSpotStore.removeAndSave(id: first.id, for: mapKey, in: defaults)
        XCTAssertEqual(afterDelete.map(\.id), [second.id])
        XCTAssertEqual(CameraSpotStore.load(for: mapKey, in: defaults).map(\.name), ["愛河口"])

        // Deleting the last spot clears storage cleanly.
        let afterDeleteAll = CameraSpotStore.removeAndSave(id: second.id, for: mapKey, in: defaults)
        XCTAssertTrue(afterDeleteAll.isEmpty)
        XCTAssertTrue(CameraSpotStore.load(for: mapKey, in: defaults).isEmpty)
    }

    func testPerMapIsolationInUserDefaults() {
        let taipeiKey = "geo:250478000,121517000"
        let fukuokaKey = "geo:335897000,130420700"
        let blankKey = "blank:1024000x1024000"

        let taipeiSpot = CameraSpot(name: "台北101", worldX: 50_000, worldY: 60_000)
        let fukuokaSpot = CameraSpot(name: "博多駅", worldX: 70_000, worldY: 80_000)
        let blankSpot = CameraSpot(name: "中央總站", worldX: 10_000, worldY: 10_000)

        CameraSpotStore.addAndSave(taipeiSpot, for: taipeiKey, in: defaults)
        CameraSpotStore.addAndSave(fukuokaSpot, for: fukuokaKey, in: defaults)
        CameraSpotStore.addAndSave(blankSpot, for: blankKey, in: defaults)

        XCTAssertEqual(CameraSpotStore.load(for: taipeiKey, in: defaults).map(\.name), ["台北101"])
        XCTAssertEqual(CameraSpotStore.load(for: fukuokaKey, in: defaults).map(\.name), ["博多駅"])
        XCTAssertEqual(CameraSpotStore.load(for: blankKey, in: defaults).map(\.name), ["中央總站"])

        CameraSpotStore.removeAndSave(id: taipeiSpot.id, for: taipeiKey, in: defaults)
        XCTAssertTrue(CameraSpotStore.load(for: taipeiKey, in: defaults).isEmpty)
        XCTAssertEqual(CameraSpotStore.load(for: fukuokaKey, in: defaults).map(\.name), ["博多駅"])
        XCTAssertEqual(CameraSpotStore.load(for: blankKey, in: defaults).map(\.name), ["中央總站"])
    }

    func testMapKeyDistinguishesRealWorldAndBlankWorlds() throws {
        let bounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        let economy = GameEconomy(balance: 1_000_000_000_000)

        var taipei = GameWorld(bounds: bounds, economy: economy)
        taipei.setGeoAnchor(GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000))
        var hongKong = GameWorld(bounds: bounds, economy: economy)
        hongKong.setGeoAnchor(GeoAnchor(latitude: 223_193_000, longitude: 1_141_694_000))
        let blank = GameWorld(bounds: bounds, economy: economy)

        let taipeiKey = CameraSpotStore.mapKey(for: taipei)
        let hongKongKey = CameraSpotStore.mapKey(for: hongKong)
        let blankKey = CameraSpotStore.mapKey(for: blank)

        XCTAssertNotEqual(taipeiKey, hongKongKey)
        XCTAssertNotEqual(taipeiKey, blankKey)
        XCTAssertTrue(taipeiKey.hasPrefix("geo:"))
        XCTAssertTrue(blankKey.hasPrefix("blank:"))
    }

    func testDefaultNameUsesCurrentPlaceOrLocalizedFallback() {
        let place = CurrentPlaceName(primary: "淡水老街", secondary: "Tamsui Old Street", kind: .place)
        XCTAssertEqual(
            CameraSpotStore.defaultName(place: place, existingCount: 0, language: .traditionalChinese),
            "淡水老街"
        )
        XCTAssertEqual(
            CameraSpotStore.defaultName(place: nil, existingCount: 0, language: .traditionalChinese),
            "景點 1"
        )
        XCTAssertEqual(
            CameraSpotStore.defaultName(place: nil, existingCount: 2, language: .english),
            "Spot 3"
        )
        XCTAssertEqual(
            CameraSpotStore.defaultName(place: nil, existingCount: 9, language: .japanese),
            "視点 10"
        )
    }

    func testCamera3DAndCamera2DRestore() throws {
        let spot = CameraSpot(
            name: "山海線交會",
            worldX: 500_000,
            worldY: 400_000,
            targetElevation: 12,
            distance: 350,
            referenceSize: 48,
            heading: .pi / 2,
            pitch: 0.7,
            lean: 0.15,
            savedIn3D: true
        )

        let base3D = Map3DCamera(target: .zero, distance: 1_000, heading: 0, viewport: (430, 932))
        let target = Map3DPoint(100, 12, -50)
        let restored3D = spot.camera3D(from: base3D, target: target)
        XCTAssertEqual(restored3D.target, target)
        XCTAssertEqual(restored3D.distance, 350, accuracy: 0.01)
        XCTAssertEqual(restored3D.heading, Float.pi / 2, accuracy: 0.001)
        XCTAssertEqual(restored3D.pitch ?? -1, 0.7, accuracy: 0.001)
        XCTAssertEqual(restored3D.lean, 0.15, accuracy: 0.001)
        XCTAssertEqual(restored3D.viewport.width, 430)
        XCTAssertEqual(restored3D.viewport.height, 932)

        let bounds = try WorldBounds(width: 1_024_000, height: 1_024_000)
        let base2D = PlanCamera(bounds: bounds, viewport: ScreenSize(width: 430, height: 932))
        let captured2D = CameraSpot.capture(from: base2D.centered(atX: 300_000, y: 250_000), name: "2D 鳥瞰")
        XCTAssertFalse(captured2D.savedIn3D)
        let restored2D = captured2D.camera2D(from: base2D)
        XCTAssertEqual(restored2D.centerX, 300_000, accuracy: 1.0)
        XCTAssertEqual(restored2D.centerY, 250_000, accuracy: 1.0)
    }

    func testSummaryTextFormatting() {
        let spot3D = CameraSpot(name: "近景", worldX: 0, worldY: 0, distance: 240, heading: 0, savedIn3D: true)
        XCTAssertEqual(spot3D.summaryText(in: .traditionalChinese), "240 m · 北")
        XCTAssertEqual(spot3D.summaryText(in: .english), "240 m · N")

        let far3D = CameraSpot(name: "遠景", worldX: 0, worldY: 0, distance: 1_500, heading: .pi / 2, savedIn3D: true)
        XCTAssertEqual(far3D.summaryText(in: .english), "1.5 km · E")

        let spot2D = CameraSpot(name: "全圖", worldX: 0, worldY: 0, savedIn3D: false)
        XCTAssertEqual(spot2D.summaryText(in: .traditionalChinese), "平面地圖")
        XCTAssertEqual(spot2D.summaryText(in: .english), "2D Map")
    }
}
