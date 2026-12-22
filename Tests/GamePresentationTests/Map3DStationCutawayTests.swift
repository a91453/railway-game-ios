@testable import GamePresentation
import XCTest

// Decision 1825: the station cutaway's rules, on the demonstration station
// and on made-up ones with other storeys.

final class Map3DStationCutawayTests: XCTestCase {
    private typealias Cutaway = Map3DStationCutaway
    private typealias Plan = Map3DStationCutaway.Plan
    private typealias State = Map3DStationCutaway.State
    private typealias Piece = Map3DStationCutaway.Piece
    private typealias Bounds = Map3DStationCutaway.Bounds
    private typealias StoreyID = Map3DStationCutaway.StoreyID

    private let plan = Map3DStationCutaway.Plan.minquanWest
    private let above = Map3DPoint(-120, 180, 160)

    /// A slab, a wall, a ceiling and a lift's glass on every storey, and
    /// the hall's roof.
    private var pieces: [Piece] {
        plan.storeys.flatMap { storey -> [Piece] in
            let low = storey.bounds.minimum, high = storey.bounds.maximum, floor = storey.floor
            return [
                Piece(storey: storey.id, part: .slab, bounds: Bounds(low, Map3DPoint(high.x, floor, high.z))),
                Piece(storey: storey.id, part: .column, bounds: Bounds(Map3DPoint(-2, floor, 20), Map3DPoint(2, floor + 3, 24))),
                Piece(storey: storey.id, part: .wall, bounds: Bounds(Map3DPoint(low.x, floor, low.z), Map3DPoint(low.x + 1, floor + 4, high.z)), opacity: 0.18),
                Piece(storey: storey.id, part: .wall, bounds: Bounds(Map3DPoint(high.x - 1, floor, low.z), Map3DPoint(high.x, floor + 4, high.z)), opacity: 0.18),
                Piece(storey: storey.id, part: .vertical, bounds: Bounds(Map3DPoint(10, floor, 10), Map3DPoint(13, floor + 3, 13)), opacity: 0.4),
                Piece(storey: storey.id, part: storey.id == .hall ? .roof : .ceiling,
                      bounds: Bounds(Map3DPoint(low.x, floor + 4, low.z), Map3DPoint(high.x, floor + 4.3, high.z)), opacity: 0.12),
            ]
        }
    }

    private func drawn(_ state: State, eye: Map3DPoint? = nil) -> [Piece] {
        let pieces = pieces
        return plan.drawOrder(of: pieces, in: state, eye: eye ?? above).map { pieces[$0.piece] }
    }

    // MARK: Storeys

    func testTheStationHasItsFiveStoreysFromTheTop() {
        XCTAssertEqual(plan.storeys.map(\.id), [.ground, .hall, .b1, .b2, .b3])
        XCTAssertEqual(plan.storeys.map(\.id.rawValue), ["GL", "1F", "B1", "B2", "B3"])
        for (upper, lower) in zip(plan.storeys.dropFirst(), plan.storeys.dropFirst(2)) {
            XCTAssertGreaterThan(upper.floor, lower.floor)
        }
        XCTAssertNil(plan.storey(StoreyID(rawValue: "B9")))
    }

    func testAllStoreysShowUntilOneIsChosenAlone() {
        var state = State()
        XCTAssertEqual(Set(drawn(state).map(\.storey)), Set(plan.storeys.map(\.id)))
        XCTAssertEqual(drawn(state).count, pieces.count)

        for storey in plan.storeys.map(\.id) {
            state.toggleSolo(storey)
            XCTAssertEqual(state.solo, storey)
            let shown = drawn(state)
            XCTAssertEqual(Set(shown.map(\.storey)), [storey])
            XCTAssertFalse(shown.contains { $0.part.isCover }, "\(storey) alone is open from above")
            XCTAssertTrue(shown.contains { $0.part == .slab })
            state.toggleSolo(storey)
            XCTAssertNil(state.solo)
        }
        XCTAssertEqual(drawn(state).count, pieces.count)
    }

    func testStoreysAndPartsAreSwitchedOffOneByOne() {
        var state = State()
        state.toggle(StoreyID.ground)
        state.toggle(StoreyID.b2)
        XCTAssertEqual(Set(drawn(state).map(\.storey)), [.hall, .b1, .b3])
        state.toggle(StoreyID.b2)
        XCTAssertEqual(Set(drawn(state).map(\.storey)), [.hall, .b1, .b2, .b3])

        // One alone goes before the switches, and leaves them as they were.
        state.toggleSolo(.ground)
        XCTAssertEqual(Set(drawn(state).map(\.storey)), [.ground])
        state.toggleSolo(.ground)
        XCTAssertFalse(state.shows(.ground))
        state.showAllStoreys()
        XCTAssertEqual(state, State())

        for toggle in Cutaway.PartToggle.allCases {
            state.toggle(toggle)
            XCTAssertFalse(drawn(state).contains { $0.part.toggle == toggle })
            XCTAssertEqual(drawn(state).count, pieces.filter { $0.part.toggle != toggle }.count)
            state.toggle(toggle)
        }
        XCTAssertEqual(state, State())
    }

    func testTheModelsNamesGoToTheirParts() {
        XCTAssertEqual(Cutaway.Part(modelName: "slab"), .slab)
        XCTAssertEqual(Cutaway.Part(modelName: "dwall")?.toggle, .walls)
        XCTAssertEqual(Cutaway.Part(modelName: "ceil")?.isCover, true)
        XCTAssertEqual(Cutaway.Part(modelName: "roof")?.isCover, true)
        XCTAssertEqual(Cutaway.Part(modelName: "vert")?.toggle, .vertical)
        for left in ["people", "train", "tree", "ground", "track", "tunnel", ""] {
            XCTAssertNil(Cutaway.Part(modelName: left), left)
        }
        XCTAssertEqual(Set(Cutaway.Part.allCases.compactMap(\.toggle)), Set(Cutaway.PartToggle.allCases))
        XCTAssertNil(Cutaway.Part.slab.toggle, "a floor cannot be switched off")
    }

    // MARK: Drawn apart

    /// Every two levels' boxes, stairs and all, clear of each other.
    private func assertApart(_ plan: Cutaway.Plan, by gap: Float, file: StaticString = #filePath, line: UInt = #line) {
        let state = State(explode: 1)
        for (upper, lower) in plan.storeys.flatMap({ a in plan.storeys.map { (a, $0) } }) where upper.level > lower.level {
            guard let over = plan.bounds(of: upper.id, in: state), let under = plan.bounds(of: lower.id, in: state) else {
                return XCTFail("a storey has no place", file: file, line: line)
            }
            XCTAssertGreaterThanOrEqual(over.minimum.y - under.maximum.y, gap - 0.001,
                                        "\(upper.id.rawValue) over \(lower.id.rawValue)", file: file, line: line)
        }
    }

    func testTheStoreysDoNotMeetWhenDrawnApart() {
        assertApart(plan, by: 10)
        // The two storeys on the street move together.
        XCTAssertEqual(plan.storey(.ground)?.lift, plan.storey(.hall)?.lift)
    }

    func testTheFurtherApartTheFurtherBetweenTheFloors() {
        let floors = { (explode: Float) -> [Float] in
            self.plan.storeys.map { $0.floor + self.plan.lift(of: $0.id, in: State(explode: explode)) }
        }
        XCTAssertEqual(floors(0), plan.storeys.map(\.floor))
        var last = floors(0)
        for step in 1...20 {
            let now = floors(Float(step) / 20)
            for index in 2..<now.count {
                XCTAssertGreaterThan(now[index - 1] - now[index], last[index - 1] - last[index])
            }
            last = now
        }
        XCTAssertEqual(State(explode: 7).explode, 1)
        XCTAssertEqual(State(explode: -1).explode, 0)
        XCTAssertEqual(State(explode: .nan).explode, 0)
        var state = State()
        state.explode = .infinity
        XCTAssertEqual(state.explode, 1)
    }

    func testAnyListOfStoreysIsSpacedApart() {
        func storey(_ code: String, _ level: Int, _ low: Float, _ high: Float) -> Cutaway.Storey {
            Cutaway.Storey(id: StoreyID(rawValue: code), level: level, floor: low + 0.5,
                           bounds: Bounds(Map3DPoint(-50, low, -10), Map3DPoint(50, high, 10)))
        }
        // Six levels, two storeys side by side on one, stairs that reach
        // into the storey over them, given in no order.
        let storeys = [storey("B4", -4, -30, -20), storey("2F", 1, 6, 12), storey("B1", -1, -7, 2), storey("1F", 0, 0, 8),
                       storey("B2", -2, -13, -4), storey("B2M", -2, -14, -9), storey("B3", -3, -20, -10)]
        for anchor in storeys.map(\.id) + [StoreyID(rawValue: "none")] {
            let spaced = Plan.spaced(storeys, around: anchor, gap: 9)
            let plan = Plan(storeys: spaced)
            XCTAssertEqual(plan.storeys.map(\.id.rawValue), ["2F", "1F", "B1", "B2", "B2M", "B3", "B4"])
            assertApart(plan, by: 9)
            XCTAssertEqual(plan.storey(StoreyID(rawValue: "B2"))?.lift, plan.storey(StoreyID(rawValue: "B2M"))?.lift)
            XCTAssertEqual(spaced.first { $0.id == anchor }?.lift ?? 0, 0)
        }
        assertApart(Plan(storeys: Plan.spaced(plan.storeys, around: .b2)), by: 12)
        XCTAssertEqual(Plan.spaced([]), [])
        // A code given twice counts once.
        XCTAssertEqual(Plan(storeys: [storey("1F", 0, 0, 8), storey("1F", 1, 9, 10)]).storeys.count, 1)
    }

    // MARK: The cut

    func testTheCutTakesAwayWhatIsBeforeItAndMarksWhatItCrosses() throws {
        let pieces = pieces
        for axis in [Cutaway.ClipAxis.section(0), .section(1), .height] {
            var shownBefore = pieces.count
            for step in 0...20 {
                let state = State(explode: 1, clip: Cutaway.Clip(axis: axis, position: Float(step) / 10 - 1))
                let plane = try XCTUnwrap(plan.clipPlane(in: state))
                XCTAssertEqual(plane.normal.length, 1, accuracy: 1e-5)
                let items = plan.drawOrder(of: pieces, in: state, eye: above)
                XCTAssertLessThanOrEqual(items.count, shownBefore, "the further the cut, the less is left")
                shownBefore = items.count
                let shown = Set(items.map(\.piece))
                for (index, piece) in pieces.enumerated() {
                    let bounds = piece.bounds.raised(by: plan.lift(of: piece.storey, in: state))
                    let corners = [bounds.minimum.x, bounds.maximum.x].flatMap { x in
                        [bounds.minimum.y, bounds.maximum.y].flatMap { y in [bounds.minimum.z, bounds.maximum.z].map { Map3DPoint(x, y, $0) } }
                    }
                    let most = corners.map(plane.distance).max() ?? 0, least = corners.map(plane.distance).min() ?? 0
                    if most > 0.01 { XCTAssertTrue(shown.contains(index)) }
                    if most < -0.01 { XCTAssertFalse(shown.contains(index)) }
                    if let item = items.first(where: { $0.piece == index }) {
                        if least < -0.01 { XCTAssertTrue(item.isCut) }
                        if least > 0.01 { XCTAssertFalse(item.isCut) }
                    }
                }
            }
            XCTAssertEqual(plan.drawOrder(of: pieces, in: State(clip: Cutaway.Clip(axis: axis, position: -1)), eye: above).count, pieces.count)
            XCTAssertEqual(plan.drawOrder(of: pieces, in: State(clip: Cutaway.Clip(axis: axis, position: 1)), eye: above).count, 0)
        }
    }

    func testAnUprightCutStandsStillAsTheStoreysMoveApart() throws {
        for section in plan.sections.indices {
            let clip = Cutaway.Clip(axis: .section(section), position: 0.2)
            let together = try XCTUnwrap(plan.clipPlane(in: State(clip: clip)))
            let apart = try XCTUnwrap(plan.clipPlane(in: State(explode: 1, clip: clip)))
            XCTAssertEqual(together, apart)
            XCTAssertEqual(together.normal.y, 0)
            let place = Map3DPoint(3, -5, 8), vector = together.vector
            XCTAssertEqual(vector.x * place.x + vector.y * place.y + vector.z * place.z + vector.w, together.distance(to: place), accuracy: 1e-4)
        }
        // The two cuts run along the two lines, 69 degrees apart.
        XCTAssertEqual(abs(plan.sections[0].dot(plan.sections[1])), 0.358, accuracy: 0.001)
        XCTAssertNil(plan.clipPlane(in: State()))
        XCTAssertNil(plan.clipPlane(in: State(clip: Cutaway.Clip(axis: .section(9)))))
        XCTAssertEqual(Cutaway.Clip(axis: .height, position: .nan).position, -1)
        XCTAssertEqual(Cutaway.Clip(axis: .height, position: 4).position, 1)
    }

    func testALevelCutTakesTheStationFromTheTop() {
        var left: [Set<StoreyID>] = []
        for step in 0...40 {
            let state = State(explode: 1, clip: Cutaway.Clip(axis: .height, position: Float(step) / 20 - 1))
            left.append(Set(drawn(state).map(\.storey)))
        }
        XCTAssertTrue(left.contains([.b1, .b2, .b3]))
        XCTAssertTrue(left.contains([.b2, .b3]))
        XCTAssertTrue(left.contains([.b3]))
    }

    // MARK: The order

    func testOpaqueComesFirstThenTheFurthestGlass() {
        let pieces = pieces
        for explode: Float in [0, 0.4, 1] {
            let items = plan.drawOrder(of: pieces, in: State(explode: explode), eye: above)
            XCTAssertEqual(items.count, pieces.count)
            let firstGlass = items.firstIndex(where: \.isTranslucent) ?? items.count
            XCTAssertTrue(items[..<firstGlass].allSatisfy { !$0.isTranslucent && pieces[$0.piece].opacity == 1 })
            XCTAssertTrue(items[firstGlass...].allSatisfy { $0.isTranslucent && pieces[$0.piece].opacity < 1 })

            // From above: the deepest storey first, and on each level the
            // furthest first.
            let glass = items[firstGlass...].map { (item: $0, piece: pieces[$0.piece]) }
            for (one, next) in zip(glass, glass.dropFirst()) {
                let levels = (plan.storey(one.piece.storey)?.level ?? 0, plan.storey(next.piece.storey)?.level ?? 0)
                XCTAssertLessThanOrEqual(levels.0, levels.1)
                if levels.0 == levels.1 {
                    XCTAssertGreaterThanOrEqual((one.piece.bounds.raised(by: one.item.lift).centre - above).length,
                                                (next.piece.bounds.raised(by: next.item.lift).centre - above).length)
                }
            }
        }
    }

    /// Two panes on different storeys that meet on the screen: the one the
    /// line of sight reaches last is drawn first, even where its middle is
    /// the nearer of the two.
    func testGlassMeetingOnTheScreenIsNeverDrawnFrontFirst() {
        let eye = Map3DPoint(0, 60, 200)
        let upper = Piece(storey: .b1, part: .wall, bounds: Bounds(Map3DPoint(-20, -6, -45), Map3DPoint(20, -1, -44)), opacity: 0.2)
        let lower = Piece(storey: .b2, part: .wall, bounds: Bounds(Map3DPoint(-20, -12, 80), Map3DPoint(20, -8, 81)), opacity: 0.2)
        XCTAssertLessThan((lower.bounds.centre - eye).length, (upper.bounds.centre - eye).length)
        XCTAssertEqual(plan.drawOrder(of: [upper, lower], in: State(), eye: eye).map(\.piece), [1, 0])
        // From under the station the storeys come the other way round.
        let under = Map3DPoint(0, -120, 200)
        XCTAssertEqual(plan.drawOrder(of: [upper, lower], in: State(), eye: under).map(\.piece), [0, 1])
        // Between them, drawn apart, the nearest storey still comes last.
        let between = Map3DPoint(0, 10, 200)
        XCTAssertEqual(plan.drawOrder(of: [lower, upper], in: State(explode: 1), eye: between).map(\.piece), [0, 1])
    }

    func testTheOrderDoesNotHangOnTheOrderGiven() {
        let pieces = pieces
        for eye in [above, Map3DPoint(80, 30, -90), Map3DPoint(0, -100, 0), Map3DPoint(.nan, 0, 0)] {
            let state = State(explode: 0.5, clip: Cutaway.Clip(axis: .section(1), position: -0.2))
            let expected = plan.drawOrder(of: pieces, in: state, eye: eye).map { pieces[$0.piece] }
            XCTAssertFalse(expected.isEmpty)
            for shift in 1..<pieces.count {
                var other = Array(pieces[shift...] + pieces[..<shift])
                if shift % 2 == 1 { other.reverse() }
                XCTAssertEqual(plan.drawOrder(of: other, in: state, eye: eye).map { other[$0.piece] }, expected)
            }
        }
        // An eye that is nowhere counts as far above.
        XCTAssertEqual(drawn(State(), eye: Map3DPoint(.nan, 0, 0)).filter(\.isTranslucent).map(\.storey).first, .b3)
    }

    func testWhatCannotBeSeenIsNotDrawn() {
        let bounds = Bounds(.zero, Map3DPoint(1, 1, 1))
        let odd = [Piece(storey: .b1, part: .wall, bounds: bounds, opacity: 0), Piece(storey: .b1, part: .wall, bounds: bounds, opacity: -2),
                   Piece(storey: StoreyID(rawValue: "B9"), part: .slab, bounds: bounds), Piece(storey: .b1, part: .slab, bounds: bounds, opacity: .nan)]
        let items = plan.drawOrder(of: odd, in: State(), eye: above)
        XCTAssertEqual(items.map(\.piece), [3])
        XCTAssertEqual(items.map(\.isTranslucent), [false])
    }

    // MARK: Walks

    func testTheWalksAreUnbrokenFromStoreyToStorey() {
        XCTAssertEqual(plan.routes.count, 3)
        for (index, route) in plan.routes.enumerated() {
            XCTAssertEqual(route.waypoints.last?.kind, .platform)
            for (from, to) in zip(route.waypoints, route.waypoints.dropFirst()) {
                let step = to.point - from.point
                XCTAssertGreaterThan(step.length, 0.1, "walk \(index)")
                if from.storey == to.storey {
                    XCTAssertLessThanOrEqual(abs(step.y), 1, "walk \(index) stays on its floor")
                } else {
                    // Another storey is only reached by stairs or a lift, one way.
                    XCTAssertEqual(from.kind, to.kind, "walk \(index)")
                    XCTAssertTrue(from.kind == .stairs || from.kind == .lift, "walk \(index)")
                    if from.kind == .lift { XCTAssertEqual(Map3DPoint(step.x, 0, step.z).length, 0, accuracy: 0.01) }
                }
            }
            for waypoint in route.waypoints where waypoint.kind != .exit {
                guard let storey = plan.storey(waypoint.storey) else { return XCTFail("walk \(index) leaves the station") }
                XCTAssertEqual(waypoint.point.y, storey.floor, accuracy: 0.01, "walk \(index)")
                XCTAssertTrue((storey.bounds.minimum.x...storey.bounds.maximum.x).contains(waypoint.point.x), "walk \(index)")
            }
        }
    }

    func testAWalkGoesFromTheGatesByTheStairsAndTheHallToThePlatforms() {
        let fromTheStreet = plan.routes[1]
        var kinds: [Cutaway.Waypoint.Kind] = []
        for waypoint in fromTheStreet.waypoints where kinds.last != waypoint.kind { kinds.append(waypoint.kind) }
        XCTAssertEqual(kinds, [.exit, .concourse, .gate, .concourse, .stairs, .concourse, .stairs, .platform])
        XCTAssertEqual(fromTheStreet.exit, 1)
        // Between them the walks reach both lines' platforms, and the step
        // free one takes lifts alone.
        XCTAssertEqual(Set(plan.routes.compactMap { $0.waypoints.last?.storey }), [.b1, .b3])
        XCTAssertEqual(plan.routes[0].waypoints.first?.storey, .b1)
        XCTAssertEqual(plan.routes.map(\.isStepFree), [false, false, true])
        XCTAssertEqual(plan.routes[2].exit, 10)
    }

    func testTheWalksAreAsLongAsInTheModel() {
        let modelled: [(level: Float, climb: Float)] = [(111, 12.3), (202, 20.1), (145, 18)]
        for (route, metres) in zip(plan.routes, modelled) {
            XCTAssertEqual(route.levelMetres, metres.level, accuracy: 1)
            XCTAssertEqual(route.climbMetres, metres.climb, accuracy: 0.1)
        }
        XCTAssertEqual(plan.routes[0].levelWalkSeconds, 80, accuracy: 1)
    }

    func testAWalkMovesWithItsStoreysAndItsLightRunsAlongIt() throws {
        for index in plan.routes.indices {
            var state = State(solo: .b2, hiddenStoreys: [.b1])
            state.toggleRoute(index)
            XCTAssertNil(state.solo, "a walk goes through several storeys")
            XCTAssertEqual(state.hiddenStoreys, [])
            XCTAssertEqual(state.explode, State.explodeForRoute)
            let line = try XCTUnwrap(plan.routeLine(in: state))
            XCTAssertEqual(line.points.count, plan.routes[index].waypoints.count)
            for (point, waypoint) in zip(line.points, plan.routes[index].waypoints) {
                XCTAssertEqual(point.y, waypoint.point.y + 1 + plan.lift(of: waypoint.storey, in: state), accuracy: 1e-4)
                XCTAssertEqual(point.x, waypoint.point.x)
            }
            // The light never jumps.
            let steps = 400
            var last = try XCTUnwrap(line.point(at: 0))
            XCTAssertEqual(last, line.points[0])
            for step in 1...steps {
                let now = try XCTUnwrap(line.point(at: Float(step) / Float(steps)))
                XCTAssertLessThanOrEqual((now - last).length, line.length / Float(steps) + 0.01)
                last = now
            }
            XCTAssertEqual((last - line.points[line.points.count - 1]).length, 0, accuracy: 0.01)
            state.toggleRoute(index)
            XCTAssertNil(state.route)
            XCTAssertNil(plan.routeLine(in: state))
        }
        // One already apart stays as the player has it.
        var apart = State(explode: 0.3)
        apart.toggleRoute(0)
        XCTAssertEqual(apart.explode, 0.3)
        XCTAssertNil(plan.routeLine(in: State(route: 9)))
        XCTAssertNil(Cutaway.Polyline(points: []).point(at: 0.5))
    }

    func testTheLightRunsNineSecondsAndRests() {
        XCTAssertEqual(Cutaway.routeShare(after: 0), 0)
        XCTAssertEqual(Cutaway.routeShare(after: 4.5), 0.5, accuracy: 1e-5)
        XCTAssertEqual(Cutaway.routeShare(after: 9.5), 1)
        XCTAssertEqual(Cutaway.routeShare(after: 10.2 + 4.5), 0.5, accuracy: 1e-5)
        XCTAssertEqual(Cutaway.routeShare(after: -3), 0)
        XCTAssertEqual(Cutaway.routeShare(after: .nan), 0)
    }

    // MARK: Labels

    func testTheLabelsAreTheStoreysCodesAndTheTenExits() {
        let texts = plan.labels(in: State()).map(\.label.text)
        XCTAssertEqual(texts, ["GL", "1F", "B1", "B2", "B3", "1", "10", "2", "3", "4", "5", "6", "7", "8", "9"])
        for text in texts {
            XCTAssertEqual(TrainAppearanceOverrideEngine.trademarkViolations(in: text), [], text)
        }
        // The exit a walk begins at keeps its place before all others.
        XCTAssertEqual(plan.labels(in: State(route: 2)).first?.label.text, "10")
        XCTAssertEqual(plan.labels(in: State(route: 0)).first?.label.text, "GL")
    }

    func testTheLabelsGoWithTheirStoreysAndTheCut() {
        XCTAssertEqual(plan.labels(in: State(solo: .hall)).map(\.label.text), ["1F", "1", "2", "3", "4"])
        XCTAssertEqual(plan.labels(in: State(solo: .b3)).map(\.label.text), ["B3"])
        for placed in plan.labels(in: State(explode: 1)) {
            XCTAssertEqual(placed.point.y, placed.label.point.y + (plan.storey(placed.label.storey)?.lift ?? 0), accuracy: 1e-4)
        }
        let state = State(clip: Cutaway.Clip(axis: .section(1), position: 0.3))
        let left = plan.labels(in: state)
        XCTAssertFalse(left.isEmpty)
        XCTAssertLessThan(left.count, plan.labels.count)
        XCTAssertTrue(left.allSatisfy { plan.clipPlane(in: state)?.keeps($0.point) ?? false })
    }
}
