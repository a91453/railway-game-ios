import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2322: ``RailPassportPhotoEvaluator``.
final class RailPassportPhotoEvaluatorTests: XCTestCase {
    private typealias Evaluator = RailPassportPhotoEvaluator
    private typealias Sight = PhotoPostcardSightline

    /// A camera at `eye` that looks at `target`.
    private func camera(at eye: Map3DPoint, facing target: Map3DPoint, lens: PhotoLensPreset = .standard,
                        viewport: (width: Float, height: Float) = (1_200, 800)) -> Map3DCamera {
        let line = target - eye
        var camera = Map3DCamera(target: target, distance: line.length, heading: atan2f(line.x, -line.z), viewport: viewport)
        camera.pitch = acosf(-line.y / line.length)
        camera.lens = Map3DCamera.fieldOfView(for: lens.lens)
        return camera
    }

    /// The Fukuoka tower's postcard, at the scene's middle.
    private let tower = PhotoPostcardSightline.Landmark(id: "fukuoka-tower", foot: .zero, height: 234, width: 44)
    private let south = Map3DPoint(0, 20, 810)

    private func surroundings(_ landmarks: [Sight.Landmark]? = nil, _ boxes: [Sight.Occluder] = []) -> Evaluator.Surroundings {
        .init(landmarks: landmarks ?? [tower]) { _, _ in boxes }
    }

    private func step(_ camera: Map3DCamera, place: Sight.Viewpoint.Place = .free, _ boxes: [Sight.Occluder] = []) -> Evaluator.Step? {
        Evaluator.nearestGuidance(camera: camera, place: place, in: surroundings(nil, boxes), progress: .init())?.step
    }

    private func isTaken(_ camera: Map3DCamera, place: Sight.Viewpoint.Place = .free, _ boxes: [Sight.Occluder] = []) -> Bool {
        !Evaluator.evaluateCapture(camera: camera, place: place, in: surroundings(nil, boxes), progress: .init()).events.isEmpty
    }

    // MARK: - Where they stand

    func testAllFortyNineLandmarksHaveAPlaceAndASize() throws {
        XCTAssertEqual(Evaluator.places.map(\.id), PostcardCatalogue.spots.map(\.id))
        XCTAssertEqual(Evaluator.places.count, 49)
        for place in Evaluator.places {
            let spot = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: place.id))
            XCTAssertGreaterThan(place.height, 3, place.id)
            XCTAssertGreaterThan(place.width, 3, place.id)
            XCTAssertLessThan(place.height, 700, place.id)
            XCTAssertEqual(RailPassportStationMapper.stampID(at: .init(latitude: place.latitude, longitude: place.longitude), in: spot.region),
                           spot.stampID, "\(place.id) stands in its stamp's city")
        }
        let towers = Evaluator.places.filter { Map3DLandmarkRegistry.registration($0.id) == nil }
        XCTAssertEqual(towers.map(\.id), ["taipei-101", "kaohsiung-85-sky-tower"])
        XCTAssertEqual(towers[0].height, 508, accuracy: 15)
        XCTAssertEqual(towers[1].height, 378, accuracy: 30)
        XCTAssertNil(Evaluator.place(landmarkID: "nowhere"))
    }

    func testAMapHasTheLandmarksThatStandOnIt() throws {
        let at = try XCTUnwrap(Evaluator.place(landmarkID: "taipei-101"))
        let anchor = try XCTUnwrap(GeoAnchor(latitude: Int64(at.latitude * 1e7), longitude: Int64(at.longitude * 1e7)))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let origin = frame.worldPosition(latitude: at.latitude, longitude: at.longitude)
        let found = Evaluator.landmarks(in: world, origin: (origin.x, origin.y)) { _, _ in 7 }
        let tower = try XCTUnwrap(found.first { $0.id == "taipei-101" })
        XCTAssertEqual(tower.foot.x, 0, accuracy: 0.1)
        XCTAssertEqual(tower.foot.y, 7)
        XCTAssertEqual(tower.foot.z, 0, accuracy: 0.1)
        XCTAssertFalse(found.contains { $0.id == "fukuoka-tower" })
        XCTAssertEqual(Evaluator.landmarks(in: try makeWorld(), origin: (0, 0)) { _, _ in 0 }, [])
    }

    // MARK: - The picture

    /// Each of them can be taken: with the lens it recommends, from where
    /// that lens frames it, in a picture held either way.
    func testEveryPostcardCanBeTaken() throws {
        for place in Evaluator.places {
            let spot = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: place.id))
            let landmark = Sight.Landmark(id: place.id, foot: .zero, height: place.height, width: place.width)
            for (viewport, aspect): ((width: Float, height: Float), Float) in [((1_200, 800), 1.5), ((390, 844), 390 / 844)] {
                let away = min(Sight.distance(for: spot.recommendedLens, framing: landmark, aspect: aspect), 3_900)
                for turn: Float in [0, 1.1, 2.9, 4.4] {
                    let eye = Map3DPoint(away * sinf(turn), 30, away * cosf(turn))
                    let view = camera(at: eye, facing: landmark.middle, lens: spot.recommendedLens, viewport: viewport)
                    let capture = Evaluator.evaluateCapture(camera: view, place: .free, in: surroundings([landmark]), progress: .init())
                    XCTAssertEqual(capture.postcards, [spot], "\(place.id) from \(away) m")
                    XCTAssertEqual(capture.events, [.postcardTaken(landmarkID: place.id)])
                }
            }
        }
    }

    /// The pictures the tips describe (decision 2318), through a camera.
    func testThePicturesTheTipsDescribeCount() throws {
        var tried = 0
        for spot in PostcardCatalogue.spots where spot.vantage == .freeCamera {
            guard let advice = spot.tip.english.range(of: "ree camera").map({ spot.tip.english[$0.upperBound...] }),
                  let match = advice.firstMatch(of: #/([0-9.]+) (km|m)\b/#), let figure = Float(match.1) else { continue }
            let place = try XCTUnwrap(Evaluator.place(landmarkID: spot.id))
            let landmark = Sight.Landmark(id: spot.id, foot: .zero, height: place.height, width: place.width)
            let eye = Map3DPoint(0, 20, match.2 == "km" ? figure * 1_000 : figure)
            let shot = Evaluator.shot(of: landmark, by: camera(at: eye, facing: landmark.middle, lens: spot.recommendedLens), place: .free)
            XCTAssertEqual(shot.lens, spot.recommendedLens)
            XCTAssertEqual(RailPassportEngine.verdict(on: shot), .accepted, spot.id)
            tried += 1
        }
        XCTAssertGreaterThanOrEqual(tried, 25)
    }

    func testTheSkyTheGroundAndTheOtherWayAreNoPostcards() {
        XCTAssertTrue(isTaken(camera(at: south, facing: tower.middle)))
        // Facing it, but up at the sky and down at the street.
        for (y, wanted): (Float, Evaluator.Step) in [(700, .tiltDown), (3_000, .tiltDown), (-400, .tiltUp), (-3_000, .tiltUp)] {
            let view = camera(at: south, facing: Map3DPoint(0, y, 0))
            XCTAssertFalse(isTaken(view), "\(y)")
            XCTAssertEqual(step(view), wanted, "\(y)")
        }
        for (x, wanted): (Float, Evaluator.Step) in [(810, .turn(.left, degrees: 45)), (-810, .turn(.right, degrees: 45))] {
            let view = camera(at: south, facing: Map3DPoint(x, 117, 0))
            XCTAssertFalse(isTaken(view))
            XCTAssertEqual(step(view), wanted)
        }
        let back = camera(at: south, facing: Map3DPoint(1, 20, 2_000))
        XCTAssertFalse(isTaken(back))
        guard case .turn(_, let degrees) = step(back) else { return XCTFail("no way to turn") }
        XCTAssertEqual(degrees, 180)
        // Straight down on its roof.
        let over = camera(at: Map3DPoint(0, 1_500, 40), facing: tower.middle)
        XCTAssertFalse(isTaken(over))
        XCTAssertEqual(step(over), .lookFromLower)
    }

    func testFromRightBesideItTheCameraNeedOnlyFaceIt() {
        // Abeno Harukas from Tennoji's platforms: its middle is over the picture.
        let harukas = Sight.Landmark(id: "kansai-abeno-harukas", foot: .zero, height: 300, width: 80)
        func verdict(_ target: Map3DPoint) -> PostcardVerdict {
            Evaluator.verdict(on: harukas, by: camera(at: Map3DPoint(0, 12, 100), facing: target, lens: .ultraWide), place: .track, in: surroundings([harukas]))
        }
        XCTAssertEqual(verdict(Map3DPoint(0, 14, 0)), .accepted)
        XCTAssertEqual(verdict(Map3DPoint(0, -90, 60)), .notInPicture, "the platform's edge")
        XCTAssertEqual(verdict(Map3DPoint(100, 14, 200)), .notInPicture)
    }

    func testTheShareIsThePicturesOwn() {
        let view = camera(at: Map3DPoint(0, 117, 810), facing: tower.middle)
        // 50 mm sees 24 / 50 of the distance.
        XCTAssertEqual(Evaluator.framing(of: tower, by: view).share, 234 / (810 * 0.48), accuracy: 0.01)
        XCTAssertEqual(step(camera(at: Map3DPoint(0, 117, 3_000), facing: tower.middle)), .tooSmall)
        XCTAssertEqual(step(camera(at: Map3DPoint(0, 117, 400), facing: tower.middle)), .cutOff)
        XCTAssertEqual(step(camera(at: Map3DPoint(0, 117, 4_260), facing: tower.middle)), .tooFar(300))
        XCTAssertEqual(step(camera(at: south, facing: tower.middle), place: .undergroundTrack), .underground)
        XCTAssertNil(step(camera(at: Map3DPoint(0, 117, 6_100), facing: tower.middle)), "too far to speak of")
    }

    // MARK: - What stands in the way

    private let slab = PhotoPostcardSightline.Occluder(id: "slab", Map3DPoint(-20, 0, 390), Map3DPoint(30, 200, 410))

    func testABuildingInTheWayAndTheWayRound() {
        let view = camera(at: south, facing: tower.middle)
        XCTAssertFalse(isTaken(view, [slab]))
        XCTAssertEqual(step(view, [slab]), .blocked(.left, degrees: 5))
        XCTAssertEqual(step(view, place: .track, [slab]), .blocked(nil, degrees: 0), "a train cannot go round")
    }

    /// The boxes are those of one line of sight: a second building, found
    /// only from beside the first, sends the way round the other side.
    func testTheWayRoundIsLookedAlongToo() {
        let second = Sight.Occluder(id: "second", Map3DPoint(-300, 0, 380), Map3DPoint(-21, 200, 410))
        let around = Evaluator.Surroundings(landmarks: [tower]) { [slab] eye, _ in eye.x < -5 ? [slab, second] : [slab] }
        let view = camera(at: south, facing: tower.middle)
        guard case .hidden(let obstruction) = Evaluator.verdict(on: tower, by: view, place: .free, in: around) else { return XCTFail("not hidden") }
        XCTAssertEqual(obstruction.sidestep?.side, .right)
        // Walls all round: no way.
        let walls = Evaluator.Surroundings(landmarks: [tower]) { eye, _ in
            [.init(id: "\(eye.x)", Map3DPoint(eye.x * 0.8 - 40, 0, eye.z * 0.8 - 40), Map3DPoint(eye.x * 0.8 + 40, 300, eye.z * 0.8 + 40))]
        }
        guard case .hidden(let shut) = Evaluator.verdict(on: tower, by: view, place: .free, in: walls) else { return XCTFail("not hidden") }
        XCTAssertNil(shut.sidestep)
    }

    func testABuildingTurnedAcrossTheMapLeavesItsCornersOpen() {
        // A square of 60 m standing on its corner.
        let boxes = Evaluator.boxes(of: [(0, -30), (30, 0), (0, 30), (-30, 0)], top: 25, id: "turned")
        XCTAssertGreaterThan(boxes.count, 5)
        XCTAssertTrue(boxes.contains { $0.minimum.x <= -25 && $0.maximum.x >= 25 })
        XCTAssertFalse(boxes.contains { $0.minimum.x <= 22 && $0.maximum.x >= 22 && $0.minimum.z <= 22 && $0.maximum.z >= 22 }, "a corner of the square round it")
        XCTAssertTrue(boxes.allSatisfy { $0.maximum.y == 25 })
        XCTAssertEqual(Evaluator.boxes(of: [(0, 0), (60, 0), (60, 40), (0, 40)], top: 25, id: "straight").count, 1)
        XCTAssertEqual(Evaluator.boxes(of: [(0, 0), (60, 0)], top: 25, id: "no building").count, 0)
    }

    func testAHillInTheWay() throws {
        XCTAssertNil(Evaluator.hill(between: south, and: tower) { _, _ in 0 })
        let hill = try XCTUnwrap(Evaluator.hill(between: south, and: tower) { _, z in abs(z - 400) < 80 ? 150 : 0 })
        XCTAssertFalse(isTaken(camera(at: south, facing: tower.middle), [hill]))
        XCTAssertNil(Evaluator.hill(between: south, and: tower) { _, z in z < 21 ? 150 : 0 }, "the landmark's own hill")
        // What is at the camera and what the landmark stands on hide nothing.
        XCTAssertTrue(Evaluator.isPassedOver(.init(id: "a", Map3DPoint(5, 0, 800), Map3DPoint(30, 90, 830)), from: south, to: tower))
        XCTAssertTrue(Evaluator.isPassedOver(.init(id: "b", Map3DPoint(-5, 0, -5), Map3DPoint(30, 90, 30)), from: south, to: tower))
        XCTAssertFalse(Evaluator.isPassedOver(slab, from: south, to: tower))
    }

    /// A drawn scene's own buildings and ground.
    func testADrawnSceneAnswers() throws {
        let world = try makeWorld()
        let scene = Map3DScene(world: world)
        XCTAssertTrue(Evaluator.Surroundings(world: world, scene: scene).landmarks.isEmpty, "a map of nowhere has no postcard")
        let boxes = Evaluator.occluders(between: Map3DPoint(0, 60, 0), and: .init(id: "fukuoka-tower", foot: Map3DPoint(40, 0, 300), height: 60, width: 20),
                                        in: world, scene: scene, ground: Map3DPick.ground(of: scene, world: world))
        XCTAssertTrue(boxes.allSatisfy { $0.minimum.x <= $0.maximum.x })
        XCTAssertEqual(Evaluator.place(following: nil, in: world, scene: scene), .free)
        XCTAssertEqual(Evaluator.place(following: TrainID(rawValue: 77), in: world, scene: scene), .free)
    }

    /// Taipei with its real buildings: from the air the tower shows from all
    /// round; from the street the houses across it hide the low dome.
    func testRealBuildingsStandInTheWay() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let footprints = try FootprintTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_buildings.pmtiles"),
                                                       options: .alwaysMapped))
        let at = try XCTUnwrap(Evaluator.place(landmarkID: "taipei-101"))
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitude: Int64(at.latitude * 1e7), longitude: Int64(at.longitude * 1e7))))
        let middle = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: at.latitude, longitude: at.longitude)
        let scene = Map3DScene(world: world, focus: (middle.x, middle.y), footprints: footprints)
        let around = Evaluator.Surroundings(world: world, scene: scene)
        /// Of eight pictures round `id`, how many count, and the sidesteps offered.
        func round(_ id: String, away: Float, height: Float) throws -> (taken: Int, steps: [Evaluator.Step]) {
            let landmark = try XCTUnwrap(around.landmarks.first { $0.id == id })
            let spot = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: id))
            let steps = (0..<8).compactMap { i -> Evaluator.Step? in
                let turn = Float(i) * .pi / 4, eye = landmark.foot + Map3DPoint(away * sinf(turn), height, away * cosf(turn))
                return Evaluator.nearestGuidance(camera: camera(at: eye, facing: landmark.middle, lens: spot.recommendedLens), place: .free,
                                                 in: .init(landmarks: [landmark], occluders: around.occluders), progress: .init())?.step
            }
            return (steps.count { $0 == .ready }, steps)
        }
        let tower = try round("taipei-101", away: 1_800, height: 400)
        let dome = try round("tw-landmark-taipei-dome", away: 250, height: 2)
        let above = try round("tw-landmark-taipei-dome", away: 250, height: 150)
        XCTAssertEqual(tower.taken, 8, "its own outline is not in the way: \(tower.steps)")
        XCTAssertLessThan(dome.taken, 8, "\(dome.steps)")
        XCTAssertGreaterThan(above.taken, dome.taken, "\(above.steps)")
    }

    // MARK: - Which one

    func testWhichPostcardIsSpokenOf() throws {
        func landmark(_ id: String, _ x: Float, _ z: Float) -> Sight.Landmark { .init(id: id, foot: Map3DPoint(x, 0, z), height: 234, width: 44) }
        let near = landmark("fukuoka-tower", 900, 810), ahead = landmark("taipei-101", 0, -400), far = landmark("jp-station-kyoto", 0, 5_500)
        let around = surroundings([near, ahead, far]), view = camera(at: south, facing: Map3DPoint(0, 117, -400))
        func spoken(_ progress: RailPassportProgress = .init(), _ view: Map3DCamera? = nil) -> Evaluator.Guidance? {
            Evaluator.nearestGuidance(camera: view ?? camera(at: south, facing: Map3DPoint(0, 117, -400)), place: .free, in: around, progress: progress)
        }
        XCTAssertEqual(spoken()?.spot.id, "taipei-101", "the one in the picture")
        XCTAssertEqual(spoken()?.step, .ready)
        XCTAssertEqual(spoken()?.isCollected, false)
        XCTAssertEqual(spoken(.init(postcards: ["taipei-101"]))?.isCollected, true, "still the one in the picture")
        let away = camera(at: south, facing: Map3DPoint(-900, 117, 810))
        XCTAssertEqual(spoken(.init(), away)?.spot.id, "fukuoka-tower", "none in it: the nearest")
        XCTAssertEqual(spoken(.init(postcards: ["fukuoka-tower"]), away)?.spot.id, "taipei-101", "the nearest not collected")
        XCTAssertNil(Evaluator.nearestGuidance(camera: view, place: .free, in: surroundings([]), progress: .init()))
    }

    // MARK: - The shutter

    func testAPictureOfTwoIsTwoPostcardsOnce() throws {
        let left = Sight.Landmark(id: "fukuoka-tower", foot: Map3DPoint(-90, 0, 0), height: 234, width: 44)
        let right = Sight.Landmark(id: "jp-castles-kokura", foot: Map3DPoint(90, 0, 0), height: 200, width: 44)
        let around = surroundings([right, left]), view = camera(at: south, facing: Map3DPoint(0, 117, 0))
        let stops = RailPassportProgress(stations: ["jp-kyushu:city:fukuoka": ["博多", "天神", "小倉"]])
        let first = Evaluator.evaluateCapture(camera: view, place: .free, in: around, progress: stops)
        XCTAssertEqual(first.postcards.count, 2)
        XCTAssertEqual(first.events.count, 3, "two postcards and the city's stamp")
        XCTAssertEqual(first.events.last, .stampUnlocked(stampID: "jp-kyushu:city:fukuoka"))
        XCTAssertEqual(first.progress.stations, stops.stations)
        let again = Evaluator.evaluateCapture(camera: view, place: .free, in: around, progress: first.progress)
        XCTAssertEqual(again.postcards, first.postcards)
        XCTAssertEqual(again.events, [], "celebrated once")
        XCTAssertEqual(again.progress, first.progress)
    }

    func testRecordingAPostcard() {
        var progress = RailPassportProgress()
        XCTAssertTrue(progress.record(postcard: "taipei-101"))
        XCTAssertFalse(progress.record(postcard: "taipei-101"))
        XCTAssertFalse(progress.record(postcard: "nowhere"))
        XCTAssertEqual(progress.postcards, ["taipei-101"])
    }
}
