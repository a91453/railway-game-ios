import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

// Decision 2516: the station cutaway's screen: which station has it, the
// model it uploads, its camera, its labels and its words.

final class Map3DStationCutawayViewerTests: XCTestCase {
    private typealias Cutaway = Map3DStationCutaway
    private typealias State = Map3DStationCutaway.State
    private typealias Exhibit = Map3DStationCutaway.Exhibit
    private typealias Viewpoint = Map3DStationCutaway.Viewpoint

    private let plan = Map3DStationCutaway.Plan.minquanWest
    private static let place = RealRailways.Coordinate(latitude: 25.06237, longitude: 121.519644)
    private static let model = Map3DStationCutaway.Model.minquanWest()

    private func model() throws -> Cutaway.Model { try XCTUnwrap(Self.model) }

    // MARK: Which station

    func testMinquanWestRoadHasOneInEveryLanguage() {
        for name in ["民權西路", "民權西路站", "民権西路", "民権西路駅", "Minquan W. Rd.", "minquan west road", "Minquan West Road Station"] {
            XCTAssertEqual(Exhibit.of(stationNamed: name, at: Self.place), .minquanWest, name)
        }
    }

    func testNoOtherStationHasOne() {
        for name in ["雙連", "圓山", "中山國小", "大橋頭", "台北車站", "民權西路口", "民權", "西路", "", "站", "Minquan"] {
            XCTAssertNil(Exhibit.of(stationNamed: name, at: Self.place), name)
        }
    }

    func testItsNameElsewhereIsAnotherStation() {
        // Taichung, Tokyo, Hong Kong, a kilometre away, and a blank map.
        for (latitude, longitude) in [(24.1369, 120.6849), (35.6812, 139.7671), (22.2819, 114.1582), (25.0714, 121.5196)] {
            XCTAssertNil(Exhibit.of(stationNamed: "民權西路", at: .init(latitude: latitude, longitude: longitude)), "\(latitude)")
        }
        XCTAssertNil(Exhibit.of(stationNamed: "民權西路", at: nil), "a map with no place on the Earth")
        XCTAssertNil(Exhibit.of(stationNamed: "民權西路", at: .init(latitude: .nan, longitude: .nan)))
        XCTAssertNotNil(Exhibit.of(stationNamed: "民權西路", at: .init(latitude: 25.0640, longitude: 121.5196)), "180 m off")
    }

    /// Through the session, as the station panel asks: only on the map of
    /// Taiwan, only by that name, and never for a station that is gone.
    @MainActor
    func testTheStationPanelOffersItOnlyThere() throws {
        func offered(named name: String, latitude: Double, longitude: Double, real: Bool = true) throws -> Bool {
            let anchor = real ? try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)) : nil
            var world = GameWorld.newGame(anchor: anchor)
            let west = try world.buildTrackNode(at: WorldCoordinate(x: 520_192, y: 524_288))
            let east = try world.buildTrackNode(at: WorldCoordinate(x: 528_384, y: 524_288))
            try world.buildTrackEdge(from: west, to: east)
            let session = GameSession(world: world, language: .traditionalChinese)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            session.tapNetwork(at: PlanPoint(x: 524_288, y: 524_288), reach: 512)
            session.addNetworkPlatform()
            session.selectedStationID = try XCTUnwrap(session.world.stations.first?.id)
            session.renameSelectedStation(to: name)
            let station = try XCTUnwrap(session.world.stations.first)
            XCTAssertEqual(station.name, name)
            return session.stationCutaway(of: station.id) != nil
        }
        XCTAssertTrue(try offered(named: "民權西路", latitude: 25.06237, longitude: 121.519644))
        XCTAssertFalse(try offered(named: "雙連", latitude: 25.06237, longitude: 121.519644))
        XCTAssertFalse(try offered(named: "民權西路", latitude: 35.6812, longitude: 139.7671), "Tokyo")
        XCTAssertFalse(try offered(named: "民權西路", latitude: 0, longitude: 0, real: false), "a blank map")
        XCTAssertNil(GameSession(world: .newGame(anchor: nil)).stationCutaway(of: StationID(rawValue: 999)))
    }

    // MARK: The model

    func testEveryPieceHasWholeTriangles() throws {
        let model = try model()
        XCTAssertEqual(model.meshes.count, model.pieces.count)
        for mesh in model.meshes {
            let name = "\(mesh.piece.storey.rawValue) \(mesh.piece.part)"
            XCTAssertFalse(mesh.vertices.isEmpty, name)
            XCTAssertFalse(mesh.indices.isEmpty, name)
            XCTAssertEqual(mesh.indices.count % 3, 0, name)
            XCTAssertLessThan(Int(mesh.indices.max() ?? 0), mesh.vertices.count, name)
            XCTAssertTrue(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, name)
            // None black: every face has a shade of its own colour.
            XCTAssertTrue(mesh.vertices.allSatisfy { $0.color & 0x00FF_FFFF != 0 }, name)
            let alpha = Float(mesh.vertices[0].color >> 24) / 255
            XCTAssertEqual(alpha, mesh.piece.opacity, accuracy: 0.5 / 255, name)
            XCTAssertTrue(mesh.vertices.allSatisfy { $0.color >> 24 == mesh.vertices[0].color >> 24 }, name)
            for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])], mesh.vertices[Int(mesh.indices[at + 1])], mesh.vertices[Int(mesh.indices[at + 2])])
                XCTAssertNotNil((b.position - a.position).cross(c.position - a.position).normalized, "\(name): a face with no area")
                XCTAssertTrue(a.color == b.color && b.color == c.color, "\(name): one shade a face")
            }
        }
    }

    /// The model's groups, the plan's storeys and the pieces say the same:
    /// nothing drawn is left out, and no storey's box is too small for what
    /// stands in it (a cut and the sorting go by the boxes).
    func testTheModelAndThePlanAgree() throws {
        let model = try model()
        XCTAssertEqual(Map3DMinquanWestMesh.groups.map(\.name), Map3DMinquanWestMesh.order.map(\.name), "every group listed is in the pack, in order")
        XCTAssertEqual(Map3DMinquanWestStation.groups.count, Map3DMinquanWestMesh.order.count, "every group decodes")
        XCTAssertEqual(Set(Map3DMinquanWestStation.groups.map(\.storey.rawValue)), Set(plan.storeys.map(\.id.rawValue)))
        XCTAssertEqual(plan.storeys.map(\.id.rawValue), ["GL", "1F", "B1", "B2", "B3"])
        for (group, listed) in zip(Map3DMinquanWestStation.groups, Map3DMinquanWestMesh.order) {
            XCTAssertEqual(group.points.count, listed.vertices, listed.name)
            XCTAssertEqual(group.triangles.count, listed.triangles, listed.name)
            let drawn = Cutaway.Part(modelName: group.part.rawValue) != nil
            XCTAssertEqual(drawn, group.part != .track && group.part != .tunnel, listed.name)
        }
        for mesh in model.meshes {
            let box = try XCTUnwrap(plan.storey(mesh.piece.storey)).bounds, own = mesh.piece.bounds
            let name = "\(mesh.piece.storey.rawValue) \(mesh.piece.part) \(own)"
            let slack: Float = 0.02
            XCTAssertTrue(own.minimum.x >= box.minimum.x - slack && own.minimum.y >= box.minimum.y - slack && own.minimum.z >= box.minimum.z - slack, name)
            XCTAssertTrue(own.maximum.x <= box.maximum.x + slack && own.maximum.y <= box.maximum.y + slack && own.maximum.z <= box.maximum.z + slack, name)
        }
        XCTAssertEqual(model.toggles, [.covers, .walls, .columns, .vertical], "it has no shops, so no switch for them")
    }

    /// What people walk on faces up: were the model wound the other way, or
    /// its height not y, the floors would be the dark undersides.
    func testTheFloorsFaceUp() throws {
        for storey in plan.storeys where storey.id != .ground {
            var up: Float = 0, down: Float = 0
            for group in Map3DMinquanWestStation.groups where group.storey.rawValue == storey.id.rawValue && [.slab, .platform].contains(group.part) {
                // The line along a platform's edge is a thin plate lying on
                // the floor: its underside is at the floor's height too.
                if group.material.hasPrefix("line") { continue }
                for face in group.triangles {
                    let (a, b, c) = (group.points[face[0]], group.points[face[1]], group.points[face[2]])
                    guard max(abs(a.y - storey.floor), abs(b.y - storey.floor), abs(c.y - storey.floor)) < 0.05 else { continue }
                    let area = (b - a).cross(c - a).y / 2
                    if area > 0 { up += area } else { down -= area }
                }
            }
            XCTAssertGreaterThan(up, 500, "\(storey.id.rawValue): a floor at its height")
            XCTAssertLessThan(down, up * 0.01, storey.id.rawValue)
        }
    }

    func testEachStoreyAloneDrawsItAndOnlyIt() throws {
        let model = try model(), eye = Viewpoint.whole.camera(viewport: (390, 480)).eye
        XCTAssertEqual(plan.drawOrder(of: model.pieces, in: State(), eye: eye).count, model.pieces.count)
        for storey in plan.storeys {
            var state = State()
            state.toggleSolo(storey.id)
            let alone = plan.drawOrder(of: model.pieces, in: state, eye: eye)
            XCTAssertFalse(alone.isEmpty, storey.id.rawValue)
            XCTAssertTrue(alone.allSatisfy { model.pieces[$0.piece].storey == storey.id && !model.pieces[$0.piece].part.isCover }, storey.id.rawValue)
            state = State()
            state.toggle(storey.id)
            let others = plan.drawOrder(of: model.pieces, in: state, eye: eye)
            XCTAssertEqual(others.count, model.pieces.filter { $0.storey != storey.id }.count, storey.id.rawValue)
        }
        for toggle in model.toggles {
            var state = State()
            state.toggle(toggle)
            XCTAssertLessThan(plan.drawOrder(of: model.pieces, in: state, eye: eye).count, model.pieces.count, "\(toggle) puts something away")
        }
    }

    func testAModelThatCannotBeReadIsNone() {
        let storeys = plan.storeys + [Cutaway.Storey(id: .init(rawValue: "B9"), level: -9, floor: -50, bounds: plan.storeys[0].bounds)]
        XCTAssertNil(Cutaway.Model.minquanWest(plan: Cutaway.Plan(storeys: storeys)), "a storey with nothing to draw")
        let points = [Map3DPoint(0, 0, 0), Map3DPoint(1, 0, 0), Map3DPoint(0, 0, 1)]
        func built(_ triangles: [[Int]], part: String = "slab") -> Int {
            Cutaway.Model.build(storey: .b1, part: part, material: "white", color: 0xFFFF_FFFF, points: points, triangles: triangles, plan: plan).count
        }
        XCTAssertEqual(built([[0, 1, 2]]), 1)
        XCTAssertEqual(built([[0, 1, 9]]), 0, "a corner that is not there")
        XCTAssertEqual(built([[0, 0, 1]]), 0, "a face with no area")
        XCTAssertEqual(built([[0, 1, 2]], part: "tunnel"), 0)
    }

    /// What is laid out as the shader reads it.
    func testTheVertexIsSixteenBytes() {
        XCTAssertEqual(MemoryLayout<Cutaway.Vertex>.stride, 16)
        XCTAssertEqual(MemoryLayout<Cutaway.Vertex>.offset(of: \.color), 12)
    }

    func testTheWalkIsARodAlongEachLeg() throws {
        for index in plan.routes.indices {
            var state = State()
            state.toggleRoute(index)
            let line = try XCTUnwrap(plan.routeLine(in: state)), legs = line.points.count - 1
            let vertices = Cutaway.walkVertices(line, color: 0xFFFF_FFFF), indices = Cutaway.walkIndices(legs: legs)
            XCTAssertEqual(vertices.count, legs * Cutaway.legVertices)
            XCTAssertEqual(indices.count, legs * 36)
            XCTAssertLessThan(Int(indices.max() ?? 0), vertices.count)
            XCTAssertTrue(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
            // Small enough to go with the draw itself, with no buffer to keep.
            XCTAssertLessThanOrEqual(vertices.count * MemoryLayout<Cutaway.Vertex>.stride, 4_096)
        }
        XCTAssertTrue(Cutaway.walkVertices(Cutaway.Polyline(points: [.zero]), color: 0).isEmpty)
        let light = Cutaway.walkLight(color: 0xFFFF_FFFF)
        XCTAssertEqual(light.indices.count, 8 * 12 * 6)
        XCTAssertLessThan(Int(light.indices.max() ?? 0), light.vertices.count)
        XCTAssertTrue(light.vertices.allSatisfy { abs($0.position.length - 2.4) < 0.001 })
    }

    // MARK: Moving

    func testTheStoreysSettleWhereTheyAreSent() {
        func at(_ seconds: Double, reduceMotion: Bool = false) -> Float { Cutaway.explode(after: seconds, from: 0.2, to: 1, reduceMotion: reduceMotion) }
        XCTAssertEqual(at(0), 0.2)
        XCTAssertEqual(at(-1), 0.2)
        XCTAssertEqual(at(Cutaway.explodeSeconds), 1)
        XCTAssertEqual(at(0, reduceMotion: true), 1)
        XCTAssertEqual(at(.nan), 1)
        let steps = stride(from: 0.0, through: Cutaway.explodeSeconds, by: 0.02).map { at($0) }
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 && $1 <= 1 })
    }

    func testTheWholeStationIsInTheViewOnEveryScreen() {
        // A phone upright and on its side, with the controls; an iPad each way.
        for viewport: (width: Float, height: Float) in [(390, 380), (320, 260), (540, 300), (720, 960), (1_020, 740)] {
            let matrix = Viewpoint.whole.camera(viewport: viewport).viewProjection
            for explode: Float in [0, 1] {
                for (label, point) in plan.labels(in: State(explode: explode)) {
                    let at = matrix.project(point)
                    XCTAssertNotNil(at)
                    XCTAssertTrue(at.map { abs($0.x) < 1 && abs($0.y) < 1 && (0...1).contains($0.z) } ?? false, "\(viewport) \(explode) \(label.text) \(String(describing: at))")
                }
            }
        }
    }

    func testTheCameraTurnsZoomsAndMovesWithinBounds() throws {
        var view = Viewpoint.whole
        view.turn(by: 30, height: 200)
        XCTAssertEqual(view.turn, 60)
        XCTAssertEqual(view.height, Viewpoint.heights.upperBound)
        view.turn(by: 0, height: -500)
        XCTAssertEqual(view.height, Viewpoint.heights.lowerBound)
        XCTAssertLessThan(view.camera(viewport: (390, 480)).eye.y, view.target.y, "seen from below")
        view.zoom(by: 1_000)
        XCTAssertEqual(view.distance, Viewpoint.distances.lowerBound)
        view.zoom(by: 0.0001)
        XCTAssertEqual(view.distance, Viewpoint.distances.upperBound)
        let before = view
        view.zoom(by: 0)
        view.zoom(by: .nan)
        view.turn(by: .infinity)
        view.pan(x: .nan, y: 0, viewport: (390, 480))
        view.pan(x: 1, y: 1, viewport: (0, 0))
        XCTAssertEqual(view, before, "what is no number moves nothing")

        // The eye is as far away as asked, and what is looked at in the middle.
        for height in [-30.0, 0, 36, 88] {
            var view = Viewpoint.whole
            view.turn(by: 77, height: height - view.height)
            let camera = view.camera(viewport: (600, 400))
            XCTAssertEqual((camera.eye - view.target).length, Float(view.distance), accuracy: 0.01)
            let middle = try XCTUnwrap(camera.viewProjection.project(view.target))
            XCTAssertEqual(middle.x, 0, accuracy: 0.001)
            XCTAssertEqual(middle.y, 0, accuracy: 0.001)
            let above = try XCTUnwrap(camera.viewProjection.project(view.target + Map3DPoint(0, 5, 0)))
            XCTAssertGreaterThan(above.y, 0, "up is up")
        }
    }

    /// Two fingers take the place under them along.
    func testTheStationGoesWithTheFingers() throws {
        let viewport: (width: Float, height: Float) = (390, 480)
        for turn in [0.0, 90, 200] {
            var view = Viewpoint.whole
            view.turn(by: turn, height: 88 - view.height)
            let held = view.target
            view.pan(x: 40, y: 25, viewport: viewport)
            let at = try XCTUnwrap(view.camera(viewport: viewport).viewProjection.project(held))
            XCTAssertEqual(at.x * viewport.width / 2, 40, accuracy: 1.5)
            XCTAssertEqual(-at.y * viewport.height / 2, 25, accuracy: 1.5)
        }
    }

    func testTheLabelsDoNotTouchAndTheStoreysComeFirst() {
        let camera = Viewpoint.whole.camera(viewport: (390, 480))
        let placed = Cutaway.place(plan.labels(in: State(explode: 1)), camera: camera, width: 32, height: 22)
        XCTAssertEqual(placed.filter { $0.label.kind == .storey }.count, 5)
        XCTAssertGreaterThan(placed.count, 9)
        XCTAssertEqual(Set(placed.map(\.id)).count, placed.count)
        for (index, one) in placed.enumerated() {
            XCTAssertTrue((16...374).contains(one.x) && (11...469).contains(one.y), one.id)
            for other in placed[(index + 1)...] { XCTAssertTrue(abs(one.x - other.x) >= 32 || abs(one.y - other.y) >= 22, "\(one.id) \(other.id)") }
        }
    }

    // MARK: Words

    func testEveryWordIsInThreeLanguages() {
        let exhibit = Exhibit.minquanWest
        func words(_ language: DisplayLanguage) -> [String] {
            typealias Text = Map3DStationCutawayText
            return [Text.title(in: language), Text.openHint(in: language), Text.close(in: language), Text.unavailable(in: language), Text.loading(in: language),
                    Text.view(in: language), Text.turnLeft(in: language), Text.turnRight(in: language), Text.zoomIn(in: language), Text.zoomOut(in: language),
                    Text.reset(in: language), Text.solo(in: language), Text.allStoreys(in: language), Text.storeys(in: language), Text.explode(in: language),
                    Text.apart(in: language), Text.together(in: language), Text.parts(in: language), Text.cut(in: language), Text.cutUpright(in: language),
                    Text.cutLevel(in: language), Text.walks(in: language)]
                + Cutaway.PartToggle.allCases.map { $0.name(in: language) }
                + plan.storeys.map { exhibit.storeyName($0.id, in: language) }
                + plan.sections.indices.map { exhibit.sectionName($0, in: language) }
                + plan.routes.indices.flatMap { [exhibit.walkName($0, in: language), plan.routes[$0].summary(in: language)] }
        }
        let english = words(.english), chinese = words(.traditionalChinese), japanese = words(.japanese)
        for index in english.indices {
            XCTAssertNotEqual(english[index], chinese[index])
            XCTAssertNotEqual(english[index], japanese[index], "no Japanese for \(english[index])")
        }
        XCTAssertEqual(Map3DStationCutawayText.title(in: .english), "Station Cutaway")
        XCTAssertEqual(Map3DStationCutawayText.title(in: .traditionalChinese), "車站立體剖視圖")
        XCTAssertEqual(Map3DStationCutawayText.title(in: .japanese), "駅立体断面図")
        XCTAssertEqual(plan.routes.map { $0.summary(in: .traditionalChinese) }, [
            "平面走 111 公尺，上下 12 公尺", "平面走 202 公尺，上下 20 公尺", "平面走 145 公尺，搭電梯上下 18 公尺，不用走樓梯",
        ])
    }
}
