import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2315: ``PhotoPostcardSightline``.
final class PhotoPostcardSightlineTests: XCTestCase {
    private typealias Sight = PhotoPostcardSightline

    /// A tower 100 m tall and 20 m wide at the scene's middle.
    private let tower = Sight.Landmark(id: "tower", foot: .zero, height: 100, width: 20)

    private func track(_ x: Float, _ z: Float, y: Float = 2) -> Sight.Viewpoint {
        Sight.Viewpoint(eye: Map3DPoint(x, y, z), place: .track)
    }

    private func box(_ id: String, x: ClosedRange<Float>, z: ClosedRange<Float>, tall: Float) -> Sight.Occluder {
        Sight.Occluder(id: id, Map3DPoint(x.lowerBound, 0, z.lowerBound), Map3DPoint(x.upperBound, tall, z.upperBound))
    }

    // MARK: - Where it stands

    func testDistanceIsOnTheGroundAndBearingIsACompass() {
        XCTAssertEqual(Sight.distance(from: Map3DPoint(300, 500, 400), to: tower), 500, accuracy: 0.001)
        // North is −z, east +x.
        let around: [(Float, Float, Float)] = [(0, 100, 0), (-100, 100, 45), (-100, 0, 90), (0, -100, 180), (100, 0, 270), (100, 100, 315)]
        for (x, z, bearing) in around {
            XCTAssertEqual(Sight.bearing(from: Map3DPoint(x, 0, z), to: tower), bearing, accuracy: 0.001)
            // The way the 3D camera faces with that heading.
            var camera = Map3DCamera(target: .zero, distance: 200, heading: bearing * .pi / 180)
            camera.pitch = 60 * .pi / 180
            XCTAssertEqual(Sight.bearing(from: camera.eye, to: tower), bearing, accuracy: 0.01)
        }
        XCTAssertEqual(Sight.bearing(from: Map3DPoint(0, 80, 0), to: tower), 0)
        for hair: Float in [1e-3, 1e-6, 1e-9] {
            XCTAssertTrue((0..<360).contains(Sight.bearing(from: Map3DPoint(hair, 0, 1_000), to: tower)))
        }
    }

    // MARK: - The lens

    func testTheIdealLensFillsThreeFifthsOfThePicture() {
        for distance: Float in [100, 236, 580, 900] {
            let plan = Sight.plan(of: tower, from: track(0, distance))
            // A picture 24 mm tall: 100 m at `distance` through the ideal lens.
            XCTAssertEqual(100 * plan.idealFocalLength / distance / 24, 0.6, accuracy: 0.0001)
            XCTAssertEqual(plan.idealFocalLength, 0.144 * distance, accuracy: 0.001)
            XCTAssertEqual(plan.share, 0.6 * Float(plan.lens.focalLength) / plan.idealFocalLength, accuracy: 0.0001)
        }
        XCTAssertEqual(Sight.plan(of: tower, from: track(0, 580)).lens, .telephoto)
    }

    func testAWideLandmarkIsFramedByItsWidthAndThePicturesShape() {
        let hall = Sight.Landmark(id: "hall", foot: .zero, height: 20, width: 200)
        let landscape = Sight.plan(of: hall, from: track(0, 500), aspect: 2)
        XCTAssertEqual(landscape.idealFocalLength, 0.6 * 24 * 500 / 100, accuracy: 0.01)
        let upright = Sight.plan(of: hall, from: track(0, 500), aspect: 0.5)
        XCTAssertEqual(upright.idealFocalLength, 0.6 * 24 * 500 / 400, accuracy: 0.01)
        XCTAssertEqual(upright.lens, .ultraWide, "18 mm is nearer 14 than 24, by ratio")
    }

    func testTheLensIsTheNearestByRatioAndHeldAtTheEnds() {
        for preset in PhotoLensPreset.allCases { XCTAssertEqual(Sight.nearestLens(to: Float(preset.focalLength)), preset) }
        let cases: [(Float, PhotoLensPreset)] = [
            (0, .ultraWide), (-5, .ultraWide), (18, .ultraWide), (19, .wide), (28, .wide), (30, .street), (41, .street), (42, .standard),
            (65, .standard), (66, .telephoto), (107, .telephoto), (108, .mediumTelephoto), (164, .mediumTelephoto), (165, .superTelephoto),
            (5_000, .superTelephoto),
        ]
        for (focal, preset) in cases { XCTAssertEqual(Sight.nearestLens(to: focal), preset, "\(focal) mm") }
    }

    func testTheDistanceForALensComesBackToThatLens() {
        for preset in PhotoLensPreset.allCases {
            let distance = Sight.distance(for: preset, framing: tower)
            XCTAssertEqual(distance, Float(preset.focalLength) * 100 / 14.4, accuracy: 0.01)
            let plan = Sight.plan(of: tower, from: track(0, distance))
            XCTAssertEqual(plan.lens, preset)
            XCTAssertEqual(plan.share, Sight.comfortableShare, accuracy: 0.0001)
        }
        // Never inside a wide landmark.
        let hall = Sight.Landmark(id: "hall", foot: .zero, height: 5, width: 200)
        XCTAssertEqual(Sight.distance(for: .ultraWide, framing: hall, aspect: 2.16), 105)
    }

    func testSizesAndPlacesThatAreNoneStillGiveAPlan() {
        let none = Sight.Landmark(id: "none", foot: .zero, height: .nan, width: -3)
        XCTAssertEqual(none.height, 1)
        XCTAssertEqual(none.width, 1)
        let over = Sight.plan(of: tower, from: track(0, 0, y: 300), aspect: 0, occluders: [box("a", x: 5...6, z: 5...6, tall: 9)])
        XCTAssertEqual(over.distance, 0)
        XCTAssertEqual(over.lens, .ultraWide)
        XCTAssertTrue(over.idealFocalLength.isFinite && over.share.isFinite)
        XCTAssertNil(over.obstruction)
    }

    // MARK: - The window or the free camera

    func testATrainsWindowSeesAKilometreInTheOpen() {
        XCTAssertEqual(Sight.mode(at: 1_000, place: .track), .trainWindow)
        XCTAssertEqual(Sight.mode(at: 1_000.5, place: .track), .freeCamera)
        XCTAssertEqual(Sight.mode(at: 50, place: .undergroundTrack), .freeCamera)
        XCTAssertEqual(Sight.mode(at: 50, place: .free), .freeCamera)
        XCTAssertEqual(Sight.plan(of: tower, from: track(0, 400)).mode, .trainWindow)
        XCTAssertEqual(Sight.plan(of: tower, from: track(0, 1_400)).mode, .freeCamera)
        XCTAssertEqual(Sight.plan(of: tower, from: .init(eye: Map3DPoint(0, -15, 100), place: .undergroundTrack)).mode, .freeCamera)
    }

    // MARK: - What stands in the way

    func testOnlyWhatIsNearerAndTallEnoughHidesTheLandmark() throws {
        // The line climbs from 2 m at the eye (z 400) to 50 m: 26 m halfway.
        let eye = Map3DPoint(0, 2, 400)
        func hidden(by box: Sight.Occluder) -> String? { Sight.obstruction(of: tower, from: eye, occluders: [box])?.occluder }
        XCTAssertEqual(hidden(by: box("slab", x: -20...20, z: 190...210, tall: 60)), "slab")
        XCTAssertNil(hidden(by: box("low", x: -20...20, z: 190...210, tall: 20)))
        XCTAssertNil(hidden(by: box("behind", x: -20...20, z: -80 ... -40, tall: 300)))
        XCTAssertNil(hidden(by: box("back", x: -20...20, z: 420...460, tall: 300)), "behind the camera")
        XCTAssertNil(hidden(by: box("beside", x: 5...40, z: 190...210, tall: 300)))
        XCTAssertNil(hidden(by: box("touching", x: 0...40, z: 190...210, tall: 300)), "a face along the line hides nothing")
        XCTAssertNil(hidden(by: box("tower", x: -10...10, z: 190...210, tall: 300)), "its own box")
        XCTAssertNil(hidden(by: box("foot", x: -10...10, z: -10...9, tall: 300)), "a part of the landmark's own block")
    }

    func testTheNearestOfTwoIsNamedWhateverTheOrder() {
        let eye = Map3DPoint(0, 2, 400)
        let near = box("near", x: -20...20, z: 290...310, tall: 60), far = box("far", x: -20...20, z: 90...110, tall: 90)
        for boxes in [[near, far], [far, near]] {
            XCTAssertEqual(Sight.obstruction(of: tower, from: eye, occluders: boxes)?.occluder, "near")
        }
        let twin = box("another", x: -20...20, z: 290...310, tall: 60)
        for boxes in [[near, twin], [twin, near]] {
            XCTAssertEqual(Sight.obstruction(of: tower, from: eye, occluders: boxes)?.occluder, "another")
        }
    }

    func testTheSidestepTakesTheShorterWayAndClearsTheView() throws {
        // Facing north, the right is east: this box reaches farther east.
        let east = box("east", x: -10...60, z: 190...210, tall: 60), west = box("west", x: -60...10, z: 190...210, tall: 60)
        let eye = Map3DPoint(0, 2, 400)
        let left = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [east])?.sidestep)
        XCTAssertEqual(left.side, .left)
        XCTAssertLessThan(left.eye.x, 0, "left of someone facing north is west")
        XCTAssertEqual(left.degrees, atan2f(10, 190) * 180 / .pi + 2, accuracy: 0.001)
        let right = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [west])?.sidestep)
        XCTAssertEqual(right.side, .right)
        XCTAssertGreaterThan(right.eye.x, 0)
        XCTAssertEqual(right.degrees, left.degrees, accuracy: 0.001)
        for (step, box) in [(left, east), (right, west)] {
            XCTAssertEqual(Sight.distance(from: step.eye, to: tower), 400, accuracy: 0.01, "as far as before")
            XCTAssertEqual(step.eye.y, eye.y)
            XCTAssertNil(Sight.obstruction(of: tower, from: step.eye, occluders: [box]))
        }
    }

    func testTheSidestepGoesRoundASecondBuildingToo() throws {
        let eye = Map3DPoint(0, 2, 400)
        let first = box("first", x: -10...60, z: 190...210, tall: 60)
        // Where the way left would come out, so the view is not clear there.
        let second = box("second", x: -40 ... -12, z: 190...210, tall: 60)
        let step = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [first, second])?.sidestep)
        XCTAssertNil(Sight.obstruction(of: tower, from: step.eye, occluders: [first, second]))
        XCTAssertGreaterThan(step.degrees, atan2f(40, 210) * 180 / .pi)
    }

    /// The answer is the same turned any way round the compass.
    func testEveryDirectionIsTreatedAlike() throws {
        for heading in stride(from: Float(0), to: 360, by: 15) {
            let turn = heading * .pi / 180
            let eye = Map3DPoint(-sinf(turn) * 400, 2, cosf(turn) * 400)
            let middle = eye * 0.5
            let block = Sight.Occluder(id: "block", Map3DPoint(middle.x - 15, 0, middle.z - 15), Map3DPoint(middle.x + 15, 60, middle.z + 15))
            XCTAssertEqual(Sight.bearing(from: eye, to: tower), heading, accuracy: 0.01)
            let found = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [block]), "\(heading)°")
            let step = try XCTUnwrap(found.sidestep, "\(heading)°")
            XCTAssertTrue((5...9.5).contains(step.degrees), "\(heading)°: \(step.degrees)")
            XCTAssertNil(Sight.obstruction(of: tower, from: step.eye, occluders: [block]), "\(heading)°")
            let after = Sight.bearing(from: step.eye, to: tower)
            let turned = Map3DCamera.turnFromNorth((after - heading) * .pi / 180)
            XCTAssertEqual(turned > 0, step.side == .left, "standing further left, the landmark is further right")
        }
    }

    func testNoWayRoundIsSaidSo() throws {
        let eye = Map3DPoint(0, 2, 400)
        let wall = box("wall", x: -400...400, z: 190...210, tall: 90)
        let found = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [wall]))
        XCTAssertEqual(found.occluder, "wall")
        XCTAssertNil(found.sidestep)
        let round = box("dome", x: -60...60, z: -60...60, tall: 90)
        XCTAssertNil(try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [round])).sidestep)
        // From inside a building the way is out of it.
        let inside = box("station", x: -20...20, z: 380...420, tall: 30)
        let out = try XCTUnwrap(Sight.obstruction(of: tower, from: eye, occluders: [inside]))
        XCTAssertEqual(out.occluder, "station")
        XCTAssertNil(Sight.obstruction(of: tower, from: try XCTUnwrap(out.sidestep).eye, occluders: [inside]))
    }

    func testAPlanCarriesItAll() throws {
        let plan = Sight.plan(of: tower, from: track(0, 400), occluders: [box("slab", x: -10...60, z: 190...210, tall: 60)])
        XCTAssertEqual(plan.distance, 400)
        XCTAssertEqual(plan.bearing, 0)
        XCTAssertEqual(plan.lens, .standard)
        XCTAssertEqual(plan.mode, .trainWindow)
        XCTAssertEqual(plan.obstruction?.occluder, "slab")
        XCTAssertEqual(plan.obstruction?.sidestep?.side, .left)
        func sendable<T: Sendable & Hashable>(_ value: T) -> T { value }
        XCTAssertEqual(sendable(plan), plan)
    }
}
