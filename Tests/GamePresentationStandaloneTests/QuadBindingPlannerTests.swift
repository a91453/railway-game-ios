import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1390: the Kyoto–Kobe four-track core's binding plan
/// (``QuadBindingPlan``) read from decision 1358's station table, its
/// validator (``QuadBindingPlanValidator``) and its digest.
final class QuadBindingPlannerTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let tablePath = "tools/kansai-map/quad_jrwest_a.json"

    private typealias Plan = QuadBindingPlan
    private typealias Issue = QuadBindingPlanValidator.Issue

    private func tableData() throws -> Data {
        try Data(contentsOf: Self.root.appendingPathComponent(Self.tablePath))
    }

    private func source() throws -> QuadCorridorSource {
        try QuadCorridorSource.decode(tableData())
    }

    private func corridor() throws -> Plan {
        try QuadBindingPlanner.plan(source())
    }

    /// The table read on its own, with no planner type, to compare with.
    private func table() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: tableData()) as? [String: Any])
    }

    private func objects(_ value: Any?) throws -> [[String: Any]] {
        try XCTUnwrap(value as? [[String: Any]])
    }

    /// A JSON number as `JSONSerialization` gives it on either platform.
    private func number(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let integer = value as? Int { return Double(integer) }
        return (value as? NSNumber)?.doubleValue
    }

    private func station(_ plan: Plan, _ code: String) throws -> Plan.StationPlan {
        try XCTUnwrap(plan.stations.first { $0.code == code }, code)
    }

    private func roles(_ station: Plan.StationPlan) -> [Plan.SlotRole] {
        station.slots.sorted { $0.slotIndex < $1.slotIndex }.map(\.role)
    }

    private func face(_ plan: Plan, _ id: String) throws -> Plan.FacePlan {
        try XCTUnwrap(plan.faces.first { $0.faceID == id }, id)
    }

    private func issues(_ plan: Plan) -> [Issue] {
        QuadBindingPlanValidator.issues(in: plan)
    }

    // MARK: - The corridor

    /// The whole core, Kyoto to Kobe: 33 stations, 32 stretches of four
    /// slots in the directional order with the fast pair outside, 123
    /// faces, 75,800.5 m, and nothing for the validator to refuse.
    func testPlansTheKyotoKobeCorridor() throws {
        let plan = try corridor()
        XCTAssertEqual(issues(plan), [])
        XCTAssertNoThrow(try QuadBindingPlanValidator.validate(plan))
        XCTAssertEqual(plan.realLineID, "jrwest:A")
        XCTAssertEqual(plan.layoutVersion, "quad-core-33-v1")
        XCTAssertEqual(plan.arrangement, .directional)
        XCTAssertEqual(plan.expressSide, .outer)
        XCTAssertEqual(plan.lineOrder, [.ed, .ld, .lu, .eu])
        XCTAssertEqual(plan.stations.count, 33)
        XCTAssertEqual(plan.segments.count, 32)
        XCTAssertEqual(plan.faces.count, 123)
        XCTAssertEqual(plan.stations.first?.code, "JR-A31")
        XCTAssertEqual(plan.stations.last?.code, "JR-A63")
        XCTAssertEqual(plan.segments.first?.corridorRange.startMillimetres, 0)
        XCTAssertEqual(plan.segments.last?.corridorRange.endMillimetres, 75_800_500)
        XCTAssertEqual(plan.segments.map(\.corridorRange.endMillimetres).last, plan.stations.last?.positionMillimetres)
        for segment in plan.segments {
            XCTAssertEqual(segment.slotCount, 4, segment.segmentID)
            XCTAssertEqual(segment.slots.map(\.role), [.ed, .ld, .lu, .eu], segment.segmentID)
            XCTAssertEqual(segment.slots.map(\.slotIndex), [0, 1, 2, 3], segment.segmentID)
            XCTAssertEqual(segment.slots.map(\.reversed), [false, false, true, true], segment.segmentID)
            XCTAssertEqual(segment.slots.map(\.supportGroup), ["D", "D", "U", "U"], segment.segmentID)
            XCTAssertTrue(segment.slots.allSatisfy { $0.corridorRange == segment.corridorRange }, segment.segmentID)
        }
        // Six-track stations twice, five-track twice, the rest four.
        XCTAssertEqual(plan.stations.filter { $0.slotCount == 6 }.map(\.code), ["JR-A38", "JR-A54"])
        XCTAssertEqual(plan.stations.filter { $0.slotCount == 5 }.map(\.code), ["JR-A51", "JR-A63"])
        XCTAssertEqual(plan.stations.filter { $0.slotCount == 4 }.count, 29)
    }

    /// Every station, stretch and face says what the table says, read
    /// with `JSONSerialization` rather than the planner's own types: no
    /// drift in a code, a name, a place, a track's order or a face.
    func testThePlanAgreesWithTheStationTable() throws {
        let plan = try corridor()
        let table = try table()
        let stations = try objects(table["stations"])
        let sections = try objects(table["sections"])
        XCTAssertEqual(stations.count, plan.stations.count)
        XCTAssertEqual(sections.count, plan.segments.count)
        XCTAssertEqual(table["orderedStopCodes"] as? [String], plan.stations.map(\.code))
        XCTAssertEqual(table["defaultSlotOrder"] as? [String], plan.lineOrder.map(\.rawValue))

        var faceCount = 0
        for (entry, planned) in zip(stations, plan.stations) {
            let code = try XCTUnwrap(entry["code"] as? String)
            XCTAssertEqual(planned.code, code)
            XCTAssertEqual(planned.stationName, entry["zh"] as? String, code)
            XCTAssertEqual(planned.sectionCode, entry["sectionCode"] as? String, code)
            let kilometres = try XCTUnwrap(number(entry["dKm"]), code)
            XCTAssertEqual(planned.positionMillimetres, Int64((kilometres * 1_000_000).rounded()), code)
            let keys = try XCTUnwrap(entry["trackKeys"] as? [String], code)
            XCTAssertEqual(roles(planned).map(\.rawValue), keys, code)
            XCTAssertEqual(planned.slotCount, keys.count, code)
            for face in try objects(entry["faces"]) {
                faceCount += 1
                let id = try XCTUnwrap(face["faceID"] as? String)
                let plannedFace = try self.face(plan, id)
                XCTAssertEqual(plannedFace.stationName, planned.stationName, id)
                let key = try XCTUnwrap(face["trackKey"] as? String, id)
                XCTAssertEqual(keys.firstIndex(of: key), plannedFace.slotIndex, id)
                XCTAssertEqual(plannedFace.islandID, face["islandID"] as? String, id)
                XCTAssertEqual(plannedFace.maxCars, face["maxCars"] as? Int, id)
                XCTAssertEqual(plannedFace.daytimeBoarding, face["daytimeEnabled"] as? Bool, id)
                let rule = try XCTUnwrap(face["boardRule"] as? String, id)
                let expected: Plan.BoardRule = switch rule {
                case "open": .open
                case "peak_only": .peakOnly
                default: .closed
                }
                XCTAssertEqual(plannedFace.boardRule, expected, id)
            }
        }
        XCTAssertEqual(faceCount, plan.faces.count)
        XCTAssertEqual(Set(plan.faces.map(\.faceID)).count, plan.faces.count)

        for (entry, segment) in zip(sections, plan.segments) {
            let from = try XCTUnwrap(entry["fromCode"] as? String), to = try XCTUnwrap(entry["toCode"] as? String)
            XCTAssertEqual(segment.segmentID, "\(from)/\(to)")
            XCTAssertEqual(segment.fromCode, from)
            XCTAssertEqual(segment.toCode, to)
            XCTAssertEqual(segment.corridorGroup, entry["corridorGroup"] as? String, segment.segmentID)
            XCTAssertEqual(segment.slots.map(\.role.rawValue), entry["slotOrder"] as? [String], segment.segmentID)
            let kilometres = try XCTUnwrap(number(entry["lengthKm"]), segment.segmentID)
            let range = segment.corridorRange
            XCTAssertEqual(range.endMillimetres - range.startMillimetres, Int64((kilometres * 1_000_000).rounded()), segment.segmentID)
        }
    }

    /// The table's track roles say the same lane, way and kind as the
    /// planner's, and every role the table names is one the plan knows.
    func testTheRolesAgreeWithTheTable() throws {
        let roles = try XCTUnwrap(table()["trackRoles"] as? [String: [String: Any]])
        XCTAssertEqual(Set(roles.keys), Set(Plan.SlotRole.allCases.map(\.rawValue)))
        for (key, entry) in roles {
            let role = try XCTUnwrap(Plan.SlotRole(rawValue: key))
            XCTAssertEqual(entry["lane"] as? String, role.lane.rawValue, key)
            XCTAssertEqual(entry["up"] as? Bool, role.up, key)
            XCTAssertEqual(entry["direction"] as? String, role.up ? "D" : "U", key)
            let kind = try XCTUnwrap(entry["kind"] as? String, key)
            XCTAssertEqual(QuadBindingPlanner.parseKind(kind), role.kind, key)
        }
        // The lanes' names are GameCore's.
        XCTAssertEqual(RunLane(rawValue: Plan.Lane.local.rawValue), .local)
        XCTAssertEqual(RunLane(rawValue: Plan.Lane.express.rawValue), .express)
    }

    /// The orders the plan allows are ``QuadTrackOrder``'s (decision 1334),
    /// slot by slot.
    func testTheLineOrdersAreQuadTrackOrders() {
        func tracks(_ roles: [Plan.SlotRole]) -> [QuadTrackLaying.Track] {
            roles.map { QuadTrackLaying.Track(lane: $0.lane == .express ? .express : .local, up: $0.up) }
        }
        XCTAssertEqual(Plan.SlotRole.lineOrders(.directional, .outer).map(tracks), [QuadTrackOrder.directional(.outer).slots])
        XCTAssertEqual(Plan.SlotRole.lineOrders(.directional, .inner).map(tracks), [QuadTrackOrder.directional(.inner).slots])
        XCTAssertEqual(
            Plan.SlotRole.lineOrders(.byLine, .outer).map(tracks),
            [QuadTrackOrder.byLine(left: .express).slots, QuadTrackOrder.byLine(left: .local).slots]
        )
    }

    /// The stations the table singles out keep their own tracks and faces.
    func testTheSpecialStations() throws {
        let plan = try corridor()
        // Takatsuki: four platforms, six tracks, a loop inside each way.
        let takatsuki = try station(plan, "JR-A38")
        XCTAssertEqual(takatsuki.stationName, "高槻")
        XCTAssertEqual(roles(takatsuki), [.ed, .ldLoop, .ld, .lu, .luLoop, .eu])
        XCTAssertEqual(takatsuki.slots.map(\.lineSlot), [0, 1, 1, 2, 2, 3])
        XCTAssertEqual(takatsuki.slots.map(\.supportGroup), ["D", "D", "D", "U", "U", "U"])
        XCTAssertFalse(takatsuki.slots.contains { $0.throughOnly })
        XCTAssertEqual(plan.faces.filter { $0.stationName == "高槻" }.map(\.slotIndex), [0, 1, 2, 3, 4, 5])
        // Ashiya: the fast trains that stop leave the outer main tracks
        // for branches of their own; the outer main tracks have no face.
        let ashiya = try station(plan, "JR-A54")
        XCTAssertEqual(roles(ashiya), [.ed, .edStop, .ld, .lu, .euStop, .eu])
        XCTAssertEqual(ashiya.slots.filter(\.throughOnly).map(\.role), [.ed, .eu])
        XCTAssertEqual(ashiya.slots.map(\.lineSlot), [0, 0, 1, 2, 3, 3])
        let ashiyaFaces = plan.faces.filter { $0.stationName == "蘆屋" }
        XCTAssertEqual(ashiyaFaces.map(\.slotIndex), [1, 2, 3, 4])
        XCTAssertTrue(ashiyaFaces.allSatisfy { $0.boardRule == .open && $0.maxCars == 12 })
        // Koshien-guchi: the turnback to Osaka between the stopping
        // tracks, the up outer face partly closed.
        let koshien = try station(plan, "JR-A51")
        XCTAssertEqual(roles(koshien), [.ed, .ld, .turnbackU, .lu, .eu])
        XCTAssertEqual(koshien.slots[2].lineSlot, 2)
        XCTAssertEqual(try face(plan, "A51-EU").boardRule, .closed)
        XCTAssertNil(plan.faces.first { $0.faceID == "A51-ED" })
        // Kobe: five tracks, the up loop's face takes 8 cars.
        let kobe = try station(plan, "JR-A63")
        XCTAssertEqual(roles(kobe), [.ed, .ld, .lu, .eu, .euLoop])
        XCTAssertEqual(try face(plan, "A63-EU_LOOP").maxCars, 8)
        XCTAssertEqual(try face(plan, "A63-EU_LOOP").islandID, "S1")
        // The outer faces: peak-only three, unverified Sumiyoshi and
        // closed Motomachi board no one, Sannomiya's take 15 cars.
        for code in ["A41", "A52", "A58"] {
            for side in ["ED", "EU"] {
                let outer = try face(plan, "\(code)-\(side)")
                XCTAssertEqual(outer.boardRule, .peakOnly, outer.faceID)
                XCTAssertFalse(outer.daytimeBoarding, outer.faceID)
            }
        }
        for id in ["A57-ED", "A57-EU", "A62-ED", "A62-EU", "A48-ED", "A48-EU"] {
            let closed = try face(plan, id)
            XCTAssertEqual(closed.boardRule, .closed, id)
            XCTAssertEqual(closed.maxCars, 0, id)
        }
        XCTAssertEqual(try face(plan, "A61-ED").maxCars, 15)
        XCTAssertEqual(try face(plan, "A61-EU").maxCars, 15)
        // A single-island station: the outer tracks pass with no face.
        XCTAssertEqual(plan.faces.filter { $0.stationName == "桂川" }.map(\.slotIndex), [1, 2])
    }

    // MARK: - Round trip and digest

    /// The plan comes back from JSON the same, with the same digest,
    /// whatever order its keys were written in.
    func testTheRoundTripKeepsThePlanAndItsDigest() throws {
        let plan = try corridor()
        let sorted = JSONEncoder()
        sorted.outputFormatting = [.sortedKeys]
        let plain = JSONEncoder()
        plain.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let fromSorted = try QuadBindingPlan.decodedValidated(from: sorted.encode(plan))
        let fromPlain = try QuadBindingPlan.decodedValidated(from: plain.encode(plan))
        XCTAssertEqual(fromSorted, plan)
        XCTAssertEqual(fromPlain, plan)
        XCTAssertEqual(fromSorted.planDigest, plan.planDigest)
        XCTAssertEqual(fromPlain.planDigest, plan.planDigest)
        XCTAssertEqual(plan.planDigestHex.count, 16)
    }

    /// The same table gives the same plan and digest each time; any
    /// change to a field changes the digest.
    func testTheDigestIsDeterministic() throws {
        let one = try corridor(), two = try corridor()
        XCTAssertEqual(one, two)
        XCTAssertEqual(one.planDigest, two.planDigest)
        var moved = one
        moved.faces[0].maxCars -= 1
        XCTAssertNotEqual(moved.planDigest, one.planDigest)
        var renamed = one
        renamed.segments[5].slots[2].supportGroup = "X"
        XCTAssertNotEqual(renamed.planDigest, one.planDigest)
        var shifted = one
        shifted.stations[3].positionMillimetres += 1
        XCTAssertNotEqual(shifted.planDigest, one.planDigest)
    }

    /// FNV-1a 64's published vectors, and a two-station plan's digest
    /// pinned (worked out apart from Swift, byte by byte): the same on
    /// every platform.
    func testTheDigestIsPinned() throws {
        var hasher = QuadPlanHasher()
        XCTAssertEqual(hasher.value, 0xcbf2_9ce4_8422_2325)
        hasher.byte(0x61)
        XCTAssertEqual(hasher.value, 0xaf63_dc4c_8601_ec8c)
        var foobar = QuadPlanHasher()
        for byte in Array("foobar".utf8) { foobar.byte(byte) }
        XCTAssertEqual(foobar.value, 0x8594_4171_f739_67e8)

        let plan = try QuadBindingPlanner.plan(QuadCorridorSource.decode(Data(Self.twoStations.utf8)))
        XCTAssertEqual(issues(plan), [])
        XCTAssertEqual(plan.planDigestHex, "c4825663a65318f1")
        XCTAssertEqual(plan.planDigest, 0xc482_5663_a653_18f1)
    }

    private static let twoStations = """
    {"realLineID":"test:Q","layoutVersion":"synthetic-1","arrangement":"directional","expressSide":"outer",
     "defaultSlotOrder":["ED","LD","LU","EU"],
     "trackRoles":{"ED":{"lane":"express","direction":"D","up":true,"kind":"main"},
                   "LD":{"lane":"local","direction":"D","up":true,"kind":"main"},
                   "LU":{"lane":"local","direction":"U","up":false,"kind":"main"},
                   "EU":{"lane":"express","direction":"U","up":false,"kind":"main"}},
     "orderedStopCodes":["Q-1","Q-2"],
     "stations":[
      {"code":"Q-1","zh":"甲","dKm":0.0,"sectionCode":"Q-II","trackKeys":["ED","LD","LU","EU"],
       "faces":[{"faceID":"Q1-LD","trackKey":"LD","islandID":"I1","boardRule":"open","daytimeEnabled":true,"maxCars":8},
                {"faceID":"Q1-ED","trackKey":"ED","islandID":"I1","boardRule":"closed","daytimeEnabled":false,"maxCars":0}]},
      {"code":"Q-2","zh":"乙","dKm":1.2345,"sectionCode":"Q-I","trackKeys":["ED","LD","LU","EU"],
       "faces":[{"faceID":"Q2-LD","trackKey":"LD","islandID":"I1","boardRule":"open","daytimeEnabled":true,"maxCars":12},
                {"faceID":"Q2-LU","trackKey":"LU","islandID":"I1","boardRule":"peak_only","daytimeEnabled":false,"maxCars":12}]}],
     "sections":[{"fromCode":"Q-1","toCode":"Q-2","lengthKm":1.2345,"arrangement":"directional","expressSide":"outer",
                  "slotOrder":["ED","LD","LU","EU"],"corridorGroup":"test"}]}
    """

    /// World units are GameCore's, and a place converts rounding down.
    func testWorldUnits() throws {
        XCTAssertEqual(Plan.unitsPerMetre, WorldCoordinate.unitsPerMetre)
        XCTAssertEqual(Plan.CorridorRange.worldUnits(millimetres: 1_000), 64)
        XCTAssertEqual(Plan.CorridorRange.worldUnits(millimetres: 75_800_500), 4_851_232)
        XCTAssertEqual(Plan.CorridorRange.worldUnits(millimetres: 594_800), 38_067)
        XCTAssertEqual(Plan.CorridorRange.worldUnits(millimetres: -1), -1)
        XCTAssertNil(Plan.CorridorRange.worldUnits(millimetres: .max))
        let plan = try corridor()
        XCTAssertEqual(plan.segments.last?.corridorRange.endWorldUnits, 4_851_232)
    }

    // MARK: - What the validator refuses

    func testRefusesASlotOutsideItsStretch() throws {
        var plan = try corridor()
        plan.segments[0].slots[3].slotIndex = 4
        XCTAssertTrue(issues(plan).contains(.slotOutOfRange(owner: "JR-A31/JR-A32", slot: 4)))
        var negative = try corridor()
        negative.segments[1].slots[0].slotIndex = -1
        XCTAssertTrue(issues(negative).contains(.slotOutOfRange(owner: "JR-A32/JR-A33", slot: -1)))
        var station = try corridor()
        station.stations[7].slots[5].slotIndex = 6
        XCTAssertTrue(issues(station).contains(.slotOutOfRange(owner: "JR-A38", slot: 6)))
        var declared = try corridor()
        declared.segments[2].slotCount = 3
        XCTAssertTrue(issues(declared).contains(.slotCountMismatch(owner: "JR-A33/JR-A34", declared: 3, actual: 4)))
    }

    func testRefusesADuplicateSlot() throws {
        var plan = try corridor()
        plan.segments[4].slots[3].slotIndex = 2
        let found = issues(plan)
        XCTAssertTrue(found.contains(.duplicateSlot(owner: "JR-A35/JR-A36", slot: 2)))
        var segment = try corridor()
        segment.segments[6] = segment.segments[5]
        XCTAssertTrue(issues(segment).contains(.duplicateSegment("JR-A36/JR-A37")))
        var role = try corridor()
        role.segments[8].slots[3].role = .ed
        XCTAssertTrue(issues(role).contains(.duplicateRole(owner: "JR-A39/JR-A40", role: .ed)))
    }

    func testRefusesAnInvertedOrEmptyRange() throws {
        var plan = try corridor()
        let range = plan.segments[10].corridorRange
        plan.segments[10].corridorRange = Plan.CorridorRange(startMillimetres: range.endMillimetres, endMillimetres: range.startMillimetres)
        XCTAssertTrue(issues(plan).contains(.invertedRange(owner: "JR-A41/JR-A42", slot: nil)))
        var slot = try corridor()
        let own = slot.segments[11].slots[1].corridorRange
        slot.segments[11].slots[1].corridorRange = Plan.CorridorRange(startMillimetres: own.endMillimetres, endMillimetres: own.startMillimetres)
        XCTAssertTrue(issues(slot).contains(.invertedRange(owner: "JR-A42/JR-A43", slot: 1)))
        var empty = try corridor()
        let point = empty.segments[12].slots[2].corridorRange.startMillimetres
        empty.segments[12].slots[2].corridorRange = Plan.CorridorRange(startMillimetres: point, endMillimetres: point)
        XCTAssertTrue(issues(empty).contains(.emptyRange(owner: "JR-A43/JR-A44", slot: 2)))
        var beyond = try corridor()
        beyond.segments[13].slots[0].corridorRange.endMillimetres += 1
        XCTAssertTrue(issues(beyond).contains(.rangeOutsideSegment(owner: "JR-A44/JR-A45", slot: 0)))
        var gap = try corridor()
        gap.segments[14].corridorRange.startMillimetres += 1
        let found = issues(gap)
        XCTAssertTrue(found.contains(.segmentOffStation("JR-A45/JR-A46")))
        XCTAssertTrue(found.contains(.segmentsNotContiguous("JR-A45/JR-A46")))
    }

    func testRefusesAFaceOfNoStationOrTrack() throws {
        var plan = try corridor()
        let index = try XCTUnwrap(plan.faces.firstIndex { $0.faceID == "A47-ED" })
        plan.faces[index].stationName = "梅田"
        XCTAssertTrue(issues(plan).contains(.unknownStation(face: "A47-ED", station: "梅田")))
        var slot = try corridor()
        let kyoto = try XCTUnwrap(slot.faces.firstIndex { $0.faceID == "A31-EU" })
        slot.faces[kyoto].slotIndex = 4
        XCTAssertTrue(issues(slot).contains(.faceSlotOutOfRange(face: "A31-EU", slot: 4)))
        var twice = try corridor()
        twice.faces.append(twice.faces[0])
        let found = issues(twice)
        XCTAssertTrue(found.contains(.duplicateFace("A31-ED")))
        XCTAssertTrue(found.contains(.slotHasTwoFaces(station: "京都", slot: 0)))
        // Ashiya's outer main tracks pass with no face.
        var through = try corridor()
        let ashiya = try XCTUnwrap(through.faces.firstIndex { $0.faceID == "A54-ED_STOP" })
        through.faces[ashiya].slotIndex = 0
        XCTAssertTrue(issues(through).contains(.faceOnThroughOnlySlot("A54-ED_STOP")))
        // An island stands between two neighbouring tracks.
        var island = try corridor()
        let lu = try XCTUnwrap(island.faces.firstIndex { $0.faceID == "A50-LU" })
        island.faces[lu].islandID = "I1"
        XCTAssertTrue(issues(island).contains(.islandOverfull(station: "立花", island: "I1")))
        var apart = try corridor()
        let eu = try XCTUnwrap(apart.faces.firstIndex { $0.faceID == "A50-EU" })
        apart.faces[eu].islandID = "I1"
        let ed = try XCTUnwrap(apart.faces.firstIndex { $0.faceID == "A50-ED" })
        apart.faces[ed].islandID = "I9"
        XCTAssertTrue(issues(apart).contains(.islandNotBetweenNeighbours(station: "立花", island: "I1")))
    }

    func testRefusesAClosedFaceThatBoards() throws {
        var plan = try corridor()
        let motomachi = try XCTUnwrap(plan.faces.firstIndex { $0.faceID == "A62-ED" })
        plan.faces[motomachi].daytimeBoarding = true
        XCTAssertTrue(issues(plan).contains(.closedFaceBoards("A62-ED")))
        var cars = try corridor()
        let sumiyoshi = try XCTUnwrap(cars.faces.firstIndex { $0.faceID == "A57-EU" })
        cars.faces[sumiyoshi].maxCars = 12
        XCTAssertTrue(issues(cars).contains(.closedFaceBoards("A57-EU")))
        var peak = try corridor()
        let ibaraki = try XCTUnwrap(peak.faces.firstIndex { $0.faceID == "A41-ED" })
        peak.faces[ibaraki].daytimeBoarding = true
        XCTAssertTrue(issues(peak).contains(.peakOnlyFaceBoardsAllDay("A41-ED")))
        var open = try corridor()
        let osaka = try XCTUnwrap(open.faces.firstIndex { $0.faceID == "A47-LD" })
        open.faces[osaka].daytimeBoarding = false
        XCTAssertTrue(issues(open).contains(.openFaceNotBoarding("A47-LD")))
        var long = try corridor()
        let sannomiya = try XCTUnwrap(long.faces.firstIndex { $0.faceID == "A61-ED" })
        long.faces[sannomiya].maxCars = 17
        XCTAssertTrue(issues(long).contains(.carsOutOfRange(face: "A61-ED", cars: 17)))
    }

    /// Groups keep to their own side: a by-line plan on the directional
    /// order puts the fast group on both sides of the stopping one.
    func testRefusesGroupsSharingASide() throws {
        var byLine = try source()
        byLine.arrangement = "byLine"
        byLine.sections = byLine.sections.map { section in
            var section = section
            section.arrangement = "byLine"
            return section
        }
        let crossed = try QuadBindingPlanner.plan(byLine)
        let found = issues(crossed)
        XCTAssertTrue(found.contains(.lineOrder))
        XCTAssertTrue(found.contains(.slotOrder("JR-A31/JR-A32")))
        XCTAssertTrue(found.contains(.crossGroupSameSide(owner: "JR-A31/JR-A32", first: "E", second: "L")))
        XCTAssertTrue(found.contains(.crossGroupSameSide(owner: "JR-A38", first: "E", second: "L")))

        // By line with the lines side by side, it is sound.
        var sideBySide = byLine
        sideBySide.defaultSlotOrder = ["ED", "EU", "LD", "LU"]
        sideBySide.sections = sideBySide.sections.map { section in
            var section = section
            section.slotOrder = ["ED", "EU", "LD", "LU"]
            return section
        }
        let segments = try QuadBindingPlanner.plan(sideBySide).segments
        XCTAssertTrue(segments.allSatisfy { $0.slots.map(\.supportGroup) == ["E", "E", "L", "L"] })
        for segment in segments {
            // Alone, with no stations to stand on: nothing else is wrong.
            let alone = QuadBindingPlan(
                realLineID: "test", layoutVersion: "test", arrangement: .byLine, expressSide: .outer, lineOrder: [.ed, .eu, .ld, .lu],
                segments: [segment], stations: [], faces: []
            )
            XCTAssertEqual(issues(alone), [.segmentOffStation(segment.segmentID)], segment.segmentID)
        }

        // A slot labelled into the other group.
        var label = try corridor()
        label.segments[20].slots[0].supportGroup = "U"
        let labelled = issues(label)
        XCTAssertTrue(labelled.contains(.supportGroupMismatch(owner: "JR-A51/JR-A52", slot: 0)))
        XCTAssertTrue(labelled.contains(.crossGroupSameSide(owner: "JR-A51/JR-A52", first: "D", second: "U")))
        var way = try corridor()
        way.segments[21].slots[0].reversed = true
        XCTAssertTrue(issues(way).contains(.reversedMismatch(owner: "JR-A52/JR-A53", slot: 0)))
    }

    func testRefusesAStationThatContradictsTheLine() throws {
        var plan = try corridor()
        plan.stations[23].slots[0].throughOnly = false
        XCTAssertTrue(issues(plan).contains(.throughOnlyMismatch(owner: "JR-A54", slot: 0)))
        var line = try corridor()
        line.stations[32].slots[4].lineSlot = 2
        XCTAssertTrue(issues(line).contains(.lineSlotMismatch(owner: "JR-A63", slot: 4)))
        var order = try corridor()
        order.stations[1].positionMillimetres = 0
        XCTAssertTrue(issues(order).contains(.stationsOutOfOrder("西大路")))
    }

    /// A plan read back from a save that does not hold is refused.
    func testDecodingRefusesAnUnsoundPlan() throws {
        var plan = try corridor()
        plan.segments[0].slots[0].slotIndex = 9
        let data = try JSONEncoder().encode(plan)
        XCTAssertThrowsError(try QuadBindingPlan.decodedValidated(from: data)) { error in
            let failure = error as? QuadBindingPlanValidator.Failure
            XCTAssertEqual(failure?.issues.contains(.slotOutOfRange(owner: "JR-A31/JR-A32", slot: 9)), true)
        }
    }

    // MARK: - What the planner refuses

    func testThePlannerRefusesAnUnsoundTable() throws {
        var key = try source()
        key.stations[2].trackKeys[0] = "XX"
        XCTAssertThrowsError(try QuadBindingPlanner.plan(key)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .unknownTrackKey(owner: "JR-A33", key: "XX"))
        }
        var chain = try source()
        chain.sections[5].toCode = "JR-A40"
        XCTAssertThrowsError(try QuadBindingPlanner.plan(chain)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .sectionChain(5))
        }
        var length = try source()
        length.sections[6].lengthKm += 0.0001
        XCTAssertThrowsError(try QuadBindingPlanner.plan(length)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .sectionLength(6))
        }
        var rule = try source()
        rule.stations[0].faces[0].boardRule = "sometimes"
        XCTAssertThrowsError(try QuadBindingPlanner.plan(rule)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .unknownBoardRule(face: "A31-ED", rule: "sometimes"))
        }
        var face = try source()
        face.stations[2].faces[0].trackKey = "ED_STOP"
        XCTAssertThrowsError(try QuadBindingPlanner.plan(face)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .faceTrackMissing("A33-LD"))
        }
        var role = try source()
        role.trackRoles["ED"]?.up = false
        XCTAssertThrowsError(try QuadBindingPlanner.plan(role)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .roleDisagrees("ED"))
        }
        var distance = try source()
        distance.stations[4].dKm = -1
        XCTAssertThrowsError(try QuadBindingPlanner.plan(distance)) {
            XCTAssertEqual($0 as? QuadBindingPlanner.Failure, .invalidDistance("JR-A35"))
        }
    }
}
