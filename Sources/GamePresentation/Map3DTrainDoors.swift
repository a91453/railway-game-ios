import GameCore

/// Decision 1325. All dimensions below are in car space (x along,
/// y left, z up), except the platform test, in scene metres (y up).
public enum Map3DTrainDoors {
    public struct Sides: OptionSet, Hashable, Sendable, Codable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let left = Self(rawValue: 1)
        public static let right = Self(rawValue: 2)
    }

    public struct Stop: Equatable, Sendable {
        let station: StationID
        let arrival: GameTime
        let exchangeEnd: GameTime?
        let closing: GameTime?
        let now: GameTime
        let speed: GameSpeed
        let paused: Bool

        init?(train: Train, clock: GameClock) {
            guard case .waitingAtStop(let index, _) = train.execution,
                  train.timetable.indices.contains(index), let times = train.times else { return nil }
            self.init(station: train.timetable[index].station, times: times, clock: clock)
        }

        init(station: StationID, times: ServiceTimes, clock: GameClock) {
            self.station = station
            arrival = times.arrival
            exchangeEnd = times.exchangeEnd
            closing = times.closing
            now = clock.now
            speed = clock.runningSpeed
            paused = clock.isPaused
        }

        /// Smooth between world samples, never extrapolating past the next
        /// tick (at 1× TrainMotion reuses a sample for a whole second).
        func openAmount(elapsed: Double, moving: Bool, distance: Float, budget: Map3DMicroAnim.Budget) -> Float {
            guard !moving, speed.tenthsPerTick < GameSpeed.normal.tenthsPerTick,
                  budget.mode != .off, distance <= 220 * min(1, budget.reachScale) else { return 0 }
            let rate = Double(speed.tenthsPerTick)
            let extra = paused ? 0 : min(max(0, elapsed) * rate, max(1, rate * TrainMotion.tickSeconds))
            let seconds = Double(now.seconds - (closing ?? arrival).seconds) + extra
            let duration = closing == nil ? ServiceDwell.doorOpening : ServiceDwell.doorClosing
            let smooth = Map3DTrainTunnelLighting.smoothstep(0, Float(duration), Float(seconds))
            return closing == nil ? smooth : 1 - smooth
        }
    }

    /// The platform guides of the chunks streamed in beyond the scene's
    /// own region (``Map3DScene/Chunk/platformGuides``), by chunk, so a
    /// train followed out of the first scene still opens its doors at the
    /// stations it reaches. Kept by the view on the main thread beside the
    /// chunks it draws: a chunk placed again replaces its guides, one let
    /// go takes them with it. A batch is made where its chunks are built
    /// (``init(_:)``) and handed over as a value.
    public struct StreamedPlatforms: Sendable {
        private var byKey: [Map3DStreaming.Key: [Map3DScene.PlatformGuide]] = [:]
        private(set) var byStation: [StationID: [Map3DScene.PlatformGuide]] = [:]

        public init() {}

        /// The guides `chunks` carry, each under its own chunk.
        public init(_ chunks: [Map3DScene.Chunk]) {
            for chunk in chunks where !chunk.platformGuides.isEmpty {
                byKey[Map3DStreaming.Key(column: chunk.column, row: chunk.row), default: []] += chunk.platformGuides
            }
            reindex()
        }

        public var isEmpty: Bool { byKey.isEmpty }

        /// `batch`'s guides at `keys`, in place of what was there: a key
        /// with no guides in `batch` has none from now on.
        public mutating func place(_ batch: Self, at keys: some Sequence<Map3DStreaming.Key>) {
            var changed = false
            for key in keys {
                let new = batch.byKey[key]
                if byKey[key] != new {
                    byKey[key] = new
                    changed = true
                }
            }
            if changed { reindex() }
        }

        /// The guides at `keys` let go.
        public mutating func remove(_ keys: some Sequence<Map3DStreaming.Key>) {
            var changed = false
            for key in keys where byKey.removeValue(forKey: key) != nil { changed = true }
            if changed { reindex() }
        }

        /// Only the guides at `keys` kept (the chunks a scene shown anew
        /// keeps from before).
        public mutating func keep(only keys: Set<Map3DStreaming.Key>) {
            let before = byKey.count
            byKey = byKey.filter { keys.contains($0.key) }
            if byKey.count != before { reindex() }
        }

        /// The guides at `keys` alone.
        public func restricted(to keys: Set<Map3DStreaming.Key>) -> Self {
            var copy = self
            copy.keep(only: keys)
            return copy
        }

        /// `own` (the scene's guides of `station`) with the streamed ones
        /// it does not already hold: a chunk inside the scene built again
        /// in full carries the same guides the scene does.
        func guides(of station: StationID, besides own: [Map3DScene.PlatformGuide]?) -> [Map3DScene.PlatformGuide]? {
            guard let streamed = byStation[station] else { return own }
            guard var all = own else { return streamed }
            for guide in streamed where !all.contains(guide) { all.append(guide) }
            return all
        }

        private mutating func reindex() {
            var stations: [StationID: [Map3DScene.PlatformGuide]] = [:]
            for key in byKey.keys.sorted() {
                for guide in byKey[key]! where !(stations[guide.station]?.contains(guide) ?? false) {
                    stations[guide.station, default: []].append(guide)
                }
            }
            byStation = stations
        }
    }

    static func sides(at base: Map3DPoint, transform t: [Float], guides: [Map3DScene.PlatformGuide]) -> Sides {
        let left = Map3DPoint(t[4], t[5], t[6])
        var sides: Sides = []
        for guide in guides {
            // Project onto the closest stretch of this platform's track.
            // A platform across a parallel track or on another storey
            // must not open the doors on the far side.
            var best: Float = 2.5 * 2.5
            var lateral: Float = 0
            for (a, b) in zip(guide.line, guide.line.dropFirst()) {
                let span = b - a
                let level = Map3DPoint(span.x, 0, span.z)
                let squared = level.dot(level)
                guard squared > 0 else { continue }
                let fraction = min(1, max(0, (base - a).dot(level) / squared))
                let delta = a + span * fraction - base
                let distance = delta.x * delta.x + delta.z * delta.z
                guard distance < best, abs(delta.y) < 1.5 else { continue }
                let across = Map3DPoint(-span.z, 0, span.x) * (1 / squared.squareRoot())
                guard abs(across.dot(left)) > 0.8 else { continue }
                best = distance
                lateral = (delta + across * guide.offset).dot(left)
            }
            if abs(lateral) > 0.3, abs(lateral) < 8 { sides.insert(lateral > 0 ? .left : .right) }
        }
        return sides
    }

    /// TrainSet bakes a half turn into tails and the rear half of
    /// asymmetric formations. This is independent of the instance pose.
    ///
    /// Decision 1342: keyed by any of a set's roles (``Map3DTrainSet``'s
    /// `set-<key>-<role>`, the EMU3000's `et`, `em6`, `ep7`, `ep10` too),
    /// not only head, tail, car, pantograph and centre.
    static let definitions: [String: [Map3DCarDoor]] = {
        typealias Door = Map3DCarDoor
        var table: [String: [Door]] = [:]
        func turned(_ doors: [Door]) -> [Door] {
            doors.map { door in
                Door(x: -door.x.upperBound ... -door.x.lowerBound, z: door.z, crew: door.crew, side: -door.side,
                     top: door.top.reversed().map { SIMD2(-$0.x, $0.y) }, wall: door.wall, left: door.right, right: door.left)
            }
        }
        /// Each of `roles`' cars' doors as its mesh has them, those of the
        /// cars in `turning` turned round with their car.
        func add(_ key: String, roles: [String: [Door]], turning: Set<String>) {
            for (role, doors) in roles {
                table["set-\(key)-\(role)"] = turning.contains(role) ? turned(doors) : doors
            }
        }
        /// Each role's car by the name of its mesh in ``Map3DTrainDoorTable``,
        /// its mesh raised `lift` metres (the guided trains' running surface).
        func add(_ key: String, meshes: [String: String], turning: Set<String>, lift: Float = 0) {
            let roles = meshes.compactMapValues { mesh in
                Map3DTrainDoorTable.doors[mesh]?.map { door in
                    Door(x: door.x, z: door.z.lowerBound + lift ... door.z.upperBound + lift, crew: door.crew, side: door.side,
                         top: door.top.map { SIMD2($0.x, $0.y + lift) }, wall: door.wall, left: door.left, right: door.right)
                }
            }
            add(key, roles: roles, turning: turning)
        }
        func add(_ key: String, _ head: [Door], tail: [Door]? = nil, car: [Door]? = nil,
                 panto: [Door]? = nil, centre: [Door]? = nil, reverseCars: Bool = false, reversePanto: Bool = false) {
            var roles = ["head": head, "tail": tail ?? head]
            roles["car"] = car
            roles["panto"] = panto
            roles["centre"] = centre
            if reverseCars { roles["carBack"] = car }
            if reversePanto { roles["pantoBack"] = panto }
            add(key, roles: roles, turning: ["tail", "carBack", "pantoBack"])
        }
        add(Map3DN700S.key, Map3DN700S.doors(.cab), car: Map3DN700S.doors(.middle),
            panto: Map3DN700S.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DN700ST.key, Map3DN700ST.doors(.cab), car: Map3DN700ST.doors(.middle),
            panto: Map3DN700ST.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushuN700.key, Map3DKyushuN700.doors(.cab), car: Map3DKyushuN700.doors(.middle),
            panto: Map3DKyushuN700.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DSeries700.key, Map3DSeries700.doors(.cab), tail: Map3DSeries700.doors(.tail),
            car: Map3DSeries700.doors(.middle), panto: Map3DSeries700.doors(.pantograph),
            centre: Map3DSeries700.doors(.green), reverseCars: true, reversePanto: true)
        add(Map3DTHSR700T.key, Map3DTHSR700T.doors(.cab), car: Map3DTHSR700T.doors(.middle),
            panto: Map3DTHSR700T.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushu800.key, Map3DKyushu800.doors(.cab), car: Map3DKyushu800.doors(.middle),
            panto: Map3DKyushu800.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushu787.key, Map3DKyushu787.doors(.cab), tail: Map3DKyushu787.doors(.cabPantograph),
            car: Map3DKyushu787.doors(.middle), panto: Map3DKyushu787.doors(.middlePantograph), reverseCars: true)
        add(Map3DKyushu815.key, Map3DKyushu815.doors(.motor), tail: Map3DKyushu815.doors(.trailer))
        add(Map3DKyushu883.key, Map3DKyushu883.doors(.cab), car: Map3DKyushu883.doors(.middle),
            panto: Map3DKyushu883.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushu885.key, Map3DKyushu885.doors(.cab), car: Map3DKyushu885.doors(.middle),
            panto: Map3DKyushu885.doors(.pantograph), reverseCars: true, reversePanto: true)
        add(Map3DKyushuKiha185.key, Map3DKyushuKiha185.doors())
        add(Map3DKyushuKiha200.key, Map3DKyushuKiha200.doors(.kiha200))
        for role in ["head", "single"] {
            table["set-\(Map3DKyushuKiha200.key220)-\(role)"] = Map3DKyushuKiha200.doors(.kiha220)
        }
        add(Map3DKeikyuNew1000.key, Map3DKeikyuNew1000.doors(cab: true), car: Map3DKeikyuNew1000.doors(cab: false))
        // Decision 1342: the N700S Kamome, whose doors its own file
        // already gave.
        add(Map3DN700SKamome.key, Map3DN700SKamome.doors(.cab), car: Map3DN700SKamome.doors(.middle),
            panto: Map3DN700SKamome.doors(.pantograph), reverseCars: true, reversePanto: true)
        // Decision 1342: the studio's cars by their meshes' door nodes, each
        // role the mesh the set draws it with, as the sets build them
        // (``Map3DTrainSet/models()``).
        let back: Set = ["tail", "carBack", "pantoBack", "centreBack", "fourthBack"]
        add("emu800", meshes: ["head": "tra-emu800-ed", "car": "tra-emu800-em", "panto": "tra-emu800-ep",
                               "centre": "tra-emu800-em", "tail": "tra-emu800-ed", "carBack": "tra-emu800-em",
                               "pantoBack": "tra-emu800-ep", "centreBack": "tra-emu800-em"], turning: back)
        add("emu900", meshes: ["head": "emu900-ed", "car": "emu900-em", "panto": "emu900-ep", "centre": "emu900-em",
                               "fourth": "emu900-em", "tail": "emu900-ed", "carBack": "emu900-em",
                               "pantoBack": "emu900-ep", "centreBack": "emu900-em", "fourthBack": "emu900-ep"], turning: back)
        add("emu700", meshes: ["head": "tra-emu700-emc", "car": "tra-emu700-em", "panto": "tra-emu700-ep",
                               "centre": "tra-emu700-em", "tail": "tra-emu700-emc", "carBack": "tra-emu700-em",
                               "pantoBack": "tra-emu700-ep", "centreBack": "tra-emu700-em"], turning: back)
        // Decision 2306: the TEMU1000's two plug doors a side on every car, which
        // come out and slide along the wall; the tail turned round.
        add(Map3DTEMU1000.key, meshes: ["head": "temu1000-leading", "car": "temu1000-middle", "panto": "temu1000-pantograph",
                                        "tail": "temu1000-leading"], turning: back)
        // The EMU3000's own roles (``Map3DEMU3000/gameName(_:far:)``): its
        // tenth car and the tail turned round.
        add("emu3000", meshes: ["head": "tra-emu3000-ed", "car": "tra-emu3000-em", "panto": "tra-emu3000-ep",
                                "et": "tra-emu3000-em", "em6": "tra-emu3000-em", "ep7": "tra-emu3000-ep",
                                "ep10": "tra-emu3000-ep", "tail": "tra-emu3000-ed"], turning: ["ep10", "tail"])
        // Decision 2301: the TEMU2000's two single-leaf doors a side on every
        // car; the tail and the second pantograph car turned round.
        add(Map3DTEMU2000.key, meshes: ["head": "temu2000-leading", "car": "temu2000-tem", "panto": "temu2000-tep",
                                        "centre": "temu2000-tem", "pantoBack": "temu2000-tep",
                                        "tail": "temu2000-leading"], turning: back)
        // The express's baggage car, its tail, keeps its doors shut.
        add(Map3DTrainSet.taoyuanAirport1000Key, meshes: ["head": "tymetro-1000-cab", "car": "tymetro-1000-mid",
                                                          "centre": "tymetro-1000-mid", "tail": "tymetro-1000-cab"],
            turning: back)
        add(Map3DTrainSet.taoyuanAirport2000Key, meshes: ["head": "tymetro-2000-cab", "car": "tymetro-2000-mid",
                                                          "centre": "tymetro-2000-mid", "fourth": "tymetro-2000-mid"],
            turning: back)
        add(Map3DMTRSouthIslandLine.key, meshes: ["head": "mtr-south-island-line-cab", "car": "mtr-south-island-line-pantograph",
                                                  "panto": "mtr-south-island-line-pantograph",
                                                  "tail": "mtr-south-island-line-cab"], turning: back)
        // Decision 2292: Hong Kong's airport railway. The Airport Express's
        // tail is its baggage car, whose doors stay shut.
        add(Map3DMTRAirportLine.expressKey, meshes: ["head": "mtr-airport-express-cab", "car": "mtr-airport-express-car",
                                                     "panto": "mtr-airport-express-pantograph"], turning: back)
        add(Map3DMTRAirportLine.tungChungKey, meshes: ["head": "mtr-tung-chung-cab", "car": "mtr-tung-chung-car",
                                                       "panto": "mtr-tung-chung-pantograph", "tail": "mtr-tung-chung-cab"],
            turning: back)
        // Decision 2239: Hong Kong's urban line train.
        add(Map3DMTRUrbanLine.key, meshes: ["head": "mtr-urban-line-cab", "car": "mtr-urban-line-car",
                                            "panto": "mtr-urban-line-pantograph", "tail": "mtr-urban-line-cab"], turning: back)
        // Decision 2245: the Taipei Metro's C381.
        add("metroC381", meshes: ["head": "c381-cab", "tail": "c381-cab", "car": "c381-car", "centre": "c381-centre"],
            turning: ["tail"])
        // Decision 2251: Hong Kong's East Rail line train, its last
        // pantograph car turned round too.
        add(Map3DMTREastRailLine.key, meshes: ["head": "mtr-east-rail-line-cab", "car": "mtr-east-rail-line-car",
                                               "panto": "mtr-east-rail-line-pantograph", "centre": "mtr-east-rail-line-first",
                                               "fourth": "mtr-east-rail-line-pantograph", "tail": "mtr-east-rail-line-cab"],
            turning: ["fourth", "tail"])
        add(Map3DGuidedMonorail.key, meshes: ["head": Map3DGuidedMonorail.cab, "car": Map3DGuidedMonorail.middle,
                                              "tail": Map3DGuidedMonorail.cab], turning: back, lift: Map3DGuidedMonorail.lift)
        add(Map3DJRWest223.key, meshes: ["head": "jr-west-223-2000-cab", "car": "jr-west-223-2000-mid",
                                         "panto": "jr-west-223-2000-mid-panto", "tail": "jr-west-223-2000-cab-panto"],
            turning: back)
        add(Map3DJRWest225.key, meshes: ["head": "jr-west-225-100-cab", "car": "jr-west-225-100-mid",
                                         "panto": "jr-west-225-100-mid-panto2", "centre": "jr-west-225-100-mid-panto",
                                         "tail": "jr-west-225-100-cab-panto"], turning: back)
        add(Map3DJRWest323.key, meshes: ["head": "jr-west-323-cab", "car": "jr-west-323-mid",
                                         "panto": "jr-west-323-mid-2panto", "centre": "jr-west-323-mid-women",
                                         "fourth": "jr-west-323-mid-panto", "tail": "jr-west-323-cab-panto"],
            turning: back)
        add(Map3DJRWest281.key, meshes: ["head": "jr-west-281-cab-green", "car": "jr-west-281-mid",
                                         "panto": "jr-west-281-mid-panto", "tail": "jr-west-281-cab"], turning: back)
        // The 271's middle car runs turned round.
        add(Map3DJRWest271.key, meshes: ["head": "jr-west-271-cab", "car": "jr-west-271-mid", "tail": "jr-west-271-cab-wc"],
            turning: ["car", "tail"])
        add(Map3DOsakaMetro30000.key, meshes: ["head": "osaka-metro-30000-cab", "car": "osaka-metro-30000-mid",
                                               "tail": "osaka-metro-30000-cab"], turning: back)
        add(Map3DHankyu2300.key, meshes: ["head": "hankyu-2300-cab", "car": "hankyu-2300-mid", "panto": "hankyu-2300-mid-panto",
                                          "centre": "hankyu-2300-privace", "tail": "hankyu-2300-cab"], turning: back)
        // The Hanshin 1000's 6 + 2: the two cab cars where the sets
        // couple, the six-car set's back one turned round (``Cars/centre``).
        add(Map3DHanshin1000.key, meshes: ["head": "hanshin-1000-cab", "car": "hanshin-1000-mid",
                                           "panto": "hanshin-1000-mid-panto", "centre": "hanshin-1000-cab-panto",
                                           "fourth": "hanshin-1000-cab", "tail": "hanshin-1000-cab"],
            turning: back.union(["centre"]))
        // Decision 1347: the green tram's cars, two sections each, none
        // turned round (the tail section has its own cab at its back).
        for car in Map3DGreenTram.cars {
            table["set-greenTram-\(car.role)"] = Map3DGreenTram.doors(front: car.front, back: car.back)
        }
        // Decision 1353 (2B): the rest of the studio's cars whose meshes
        // keep their doors as nodes, each role the mesh its set draws it
        // with, as above.
        add(Map3DKeihan8000.key, meshes: ["head": "keihan-8000-cab-panto", "car": "keihan-8000-mid",
                                          "panto": "keihan-8000-mid-panto", "centre": "keihan-8000-dd",
                                          "fourth": "keihan-8000-prem", "tail": "keihan-8000-cab"], turning: back)
        add(Map3DKintetsu80000.key, meshes: ["head": "kintetsu-80000-cab", "car": "kintetsu-80000-mid",
                                             "panto": "kintetsu-80000-mid-panto", "centre": "kintetsu-80000-mid-panto-front",
                                             "tail": "kintetsu-80000-cab"], turning: back)
        // The Rapi:t's cars 4 and 5 run turned round.
        add(Map3DNankai50000.key, meshes: ["head": "nankai-50000-cab", "car": "nankai-50000-mid",
                                           "panto": "nankai-50000-mid-panto", "centre": "nankai-50000-mid",
                                           "fourth": "nankai-50000-mid-panto", "tail": "nankai-50000-cab-super"],
            turning: back.union(["centre", "fourth"]))
        // The 500's car 7 runs turned round.
        add(Map3DShinkansen500.key, meshes: ["head": "shinkansen-500-cab", "car": "shinkansen-500-mid",
                                             "panto": "shinkansen-500-mid-panto", "centre": "shinkansen-500-mid-car6",
                                             "fourth": "shinkansen-500-mid-panto-car7", "tail": "shinkansen-500-cab"],
            turning: back.union(["fourth"]))
        add(Map3DKyushuTamatebako.key, meshes: ["head": "kyushu-tamatebako-kiha47-1", "tail": "kyushu-tamatebako-kiha47-2"],
            turning: back)
        // The Yufuin no Mori's cab cars' crew doors stay shut.
        add(Map3DKyushuYufuinNoMori.key, meshes: ["head": "kyushu-yufuin-kiha72-cab", "car": "kyushu-yufuin-kiha72-mid",
                                                  "centre": "kyushu-yufuin-kiha72-buffet", "tail": "kyushu-yufuin-kiha72-cab"],
            turning: back)
        add(Map3DKyushuAsoboy.key, meshes: ["head": "kyushu-asoboy-kiha183-cab", "car": "kyushu-asoboy-kiha182-mid",
                                            "centre": "kyushu-asoboy-kiha182-kuro", "tail": "kyushu-asoboy-kiha183-cab"],
            turning: back)
        // The DR3100 and the 45DR1000 (``Map3DTrainSet/traDiesel(express:far:)``).
        add("dieselExpress", meshes: ["head": "tra-dr3100-cab", "car": "tra-dr3150-mid", "tail": "tra-dr3100-cab"],
            turning: back)
        add("dieselRailcar", meshes: ["head": "tra-45dr1000", "car": "tra-45dr1000", "single": "tra-45dr1000",
                                      "tail": "tra-45dr1000"], turning: back)
        // The hauled sets' coaches, none turned round (the last one's
        // lamps are its own); their locomotives, and the CT273's tender,
        // have no passenger door.
        for key in ["E200CK", "E500CK", "R100CK", "R200CK", "STAR", "MINGRI", "SUMMER"] {
            add(key, meshes: ["car": "tra-chukuang-coach", "tail": "tra-chukuang-coach"], turning: [])
        }
        for power in [Map3DTrainSet.PushPullPower.e500, .e1000] {
            add(power.key, meshes: ["car": "tra-pp-coach"], turning: [])
        }
        // The Blue Train's coaches (``Map3DTrainSet/breezyBlue(far:)``),
        // each door a single leaf (``singleLeaf(_:)``).
        add("BLUE", meshes: ["car": "tra-breezy-blue-tpk32200", "panto": "tra-breezy-blue-tp32850",
                             "fourth": "tra-breezy-blue-spk32700", "tail": "tra-breezy-blue-tpk32200"], turning: [])
        // A light rail train's two halves (``Map3DTrainDoorTable``).
        for (key, mesh) in [(Map3DDanhaiLRT.key, "ntpc-lrt-danhai"), (Map3DAnkengLRT.key, "ntpc-lrt-ankeng"),
                            (Map3DKaohsiungCAF.key, "klrt-caf-urbos3"), (Map3DKaohsiungCitadis.key, "klrt-alstom-citadis305")] {
            add(key, meshes: ["head": mesh + "/front", "tail": mesh + "/back"], turning: [])
        }
        // A tram is one car, drawn as its head or alone.
        for unit in Map3DNagasakiTram.Unit.allCases {
            add(unit.key, meshes: ["head": unit.rawValue, "single": unit.rawValue], turning: [])
        }
        for unit in Map3DKagoshimaTram.Unit.allCases {
            add(unit.key, meshes: ["head": unit.rawValue, "single": unit.rawValue], turning: [])
        }
        // The Wenhu line's A and B cars, none turned round
        // (``Map3DTrainSet/wenhu(_:far:a:b:)``).
        add(Map3DTrainSet.wenhuVAL256Key, meshes: ["head": "trtc-wenhu-val256-a", "car": "trtc-wenhu-val256-b",
                                                   "centre": "trtc-wenhu-val256-a", "tail": "trtc-wenhu-val256-b"],
            turning: [])
        add(Map3DTrainSet.wenhu370Key, meshes: ["head": "trtc-wenhu-370-a", "car": "trtc-wenhu-370-b",
                                                "centre": "trtc-wenhu-370-a", "tail": "trtc-wenhu-370-b"], turning: [])
        // Decision 1458: the eight Kansai cars of wave 3, each role the
        // mesh its set draws it with, the tails turned round.
        add(Map3DOsakaMetro400.key, meshes: ["head": "osaka-metro-400-cab", "car": "osaka-metro-400-mid",
                                             "tail": "osaka-metro-400-cab"], turning: back)
        add(Map3DOsakaMetro66.key, meshes: ["head": "osaka-metro-66-cab", "car": "osaka-metro-66-mid",
                                            "panto": "osaka-metro-66-mid-panto", "tail": "osaka-metro-66-cab"],
            turning: back)
        add(Map3DJRWest321.key, meshes: ["head": "jr-west-321-cab", "car": "jr-west-321-mid",
                                         "panto": "jr-west-321-mid-panto", "tail": "jr-west-321-cab-panto"],
            turning: back)
        // The 207's 4 + 3: car 4, the four-car set's pantograph cab car,
        // turned round nose to nose with car 5, the three-car set's cab
        // car as it is (``Map3DTrainSet/jrWest207(far:)``).
        add(Map3DJRWest207.key, meshes: ["head": "jr-west-207-cab", "car": "jr-west-207-mid",
                                         "panto": "jr-west-207-mid-panto", "centre": "jr-west-207-cab-panto",
                                         "fourth": "jr-west-207-cab", "tail": "jr-west-207-cab-panto"],
            turning: back.union(["centre"]))
        add(Map3DKintetsu5820.key, meshes: ["head": "kintetsu-5820-cab", "car": "kintetsu-5820-mid",
                                            "panto": "kintetsu-5820-mid-panto", "tail": "kintetsu-5820-cab"],
            turning: back)
        add(Map3DKintetsu8A.key, meshes: ["head": "kintetsu-8a-cab", "car": "kintetsu-8a-mid",
                                          "panto": "kintetsu-8a-mid-panto", "tail": "kintetsu-8a-cab-panto"],
            turning: back)
        add(Map3DHankyu1000.key, meshes: ["head": "hankyu-1000-cab", "car": "hankyu-1000-mid",
                                          "panto": "hankyu-1000-mid-panto", "tail": "hankyu-1000-cab"], turning: back)
        add(Map3DKyotoSubway20.key, meshes: ["head": "kyoto-subway-20-cab", "car": "kyoto-subway-20-mid",
                                             "panto": "kyoto-subway-20-mid-panto", "tail": "kyoto-subway-20-cab"],
            turning: back)
        // Decision 1461: the Nankai 8300's four cars, the cab car at the
        // back turned round (``Map3DTrainSet/nankai8300(far:)``).
        add(Map3DNankai8300.key, meshes: ["head": "nankai-8300-cab", "car": "nankai-8300-mid", "tail": "nankai-8300-cab"],
            turning: back)
        // Decision 1462: the Kita-Osaka 9000 (no pantograph car) and the
        // Hanshin 5700 (its two-pantograph M1 the panto, the M2 the car),
        // the tails turned round.
        add(Map3DKitaOsaka9000.key, meshes: ["head": "kita-osaka-9000-cab", "car": "kita-osaka-9000-mid",
                                             "tail": "kita-osaka-9000-cab"], turning: back)
        add(Map3DHanshin5700.key, meshes: ["head": "hanshin-5700-cab", "car": "hanshin-5700-mid-1panto",
                                           "panto": "hanshin-5700-mid-2panto", "tail": "hanshin-5700-cab"],
            turning: back)
        // Decision 1464: the Osaka Metro 22 and 23 series (no pantograph
        // car), the tails turned round (``Map3DTrainSet/osakaMetro22(far:)``,
        // ``Map3DTrainSet/osakaMetro23(far:)``).
        add(Map3DOsakaMetro22.key, meshes: ["head": "osaka-metro-22-cab", "car": "osaka-metro-22-mid",
                                            "tail": "osaka-metro-22-cab"], turning: back)
        add(Map3DOsakaMetro23.key, meshes: ["head": "osaka-metro-23-cab", "car": "osaka-metro-23-mid",
                                            "tail": "osaka-metro-23-cab"], turning: back)
        // Decision 1465: the Hankyu 8000 series' four units, its
        // pantograph-less cab car turned round at the tail.
        add(Map3DHankyu8000.key, meshes: ["head": "hankyu-8000-cab", "car": "hankyu-8000-mid",
                                          "panto": "hankyu-8000-mid-panto", "tail": "hankyu-8000-cab-nopanto"],
            turning: back)
        // Decision 1466: the Hankyu 9000 series' four units, its
        // pantograph-less cab car turned round at the tail.
        add(Map3DHankyu9000.key, meshes: ["head": "hankyu-9000-cab", "car": "hankyu-9000-mid",
                                          "panto": "hankyu-9000-mid-panto", "tail": "hankyu-9000-cab-nopanto"],
            turning: back)
        // Decision 1467: the Kita-Osaka 8000 series POLESTAR (no
        // pantograph car), the tail turned round.
        add(Map3DKitaOsaka8000.key, meshes: ["head": "kita-osaka-8000-cab", "car": "kita-osaka-8000-mid",
                                             "tail": "kita-osaka-8000-cab"], turning: back)
        // Decision 1468: the Hankyu 1300 series' three units (same cab
        // mesh at front and tail turned round).
        add(Map3DHankyu1300.key, meshes: ["head": "hankyu-1300-cab", "car": "hankyu-1300-mid",
                                          "panto": "hankyu-1300-mid-panto", "tail": "hankyu-1300-cab"],
            turning: back)
        // Decision 1469: the Osaka Metro 25 series (no pantograph car),
        // the tail cab car turned round.
        add(Map3DOsakaMetro25.key, meshes: ["head": "osaka-metro-25-cab", "car": "osaka-metro-25-mid",
                                            "tail": "osaka-metro-25-cab"], turning: back)
        // Decision 1554. Both middle cars carry a PT48. Only the tail turns.
        add(Map3DKintetsu5200.key, meshes: ["head": "kintetsu-5200-cab", "car": "kintetsu-5200-mid-panto",
                                            "panto": "kintetsu-5200-mid-panto", "tail": "kintetsu-5200-cab"],
            turning: back)
        // Decision 1470: the Kintetsu 9020 series' two-car unit, its tail cab
        // car turned round.
        add(Map3DKintetsu9020.key, meshes: ["head": "kintetsu-9020-cab-panto", "tail": "kintetsu-9020-cab"],
            turning: back)
        // Decision 1473: the Hanshin 8000 series' four roles, its back half's
        // pantograph cars (`pantoBack`) and tail cab car turned round.
        add(Map3DHanshin8000.key, meshes: ["head": "hanshin-8000-cab", "panto": "hanshin-8000-mid-panto",
                                           "pantoBack": "hanshin-8000-mid-panto", "tail": "hanshin-8000-cab"],
            turning: back)
        // Decision 2310: the Finnish intercity behind the Sr2 or the Sr3,
        // the control car turned round at the tail; a locomotive has no
        // passenger door (``Map3DTrainSet/finlandIntercity(sr3:far:)``).
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key] {
            add(key, meshes: ["car": Map3DFinlandDoubleDeck.name, "tail": Map3DFinlandControlCar.name], turning: back)
        }
        // Decision 2347: the night train's sleeping cars, one door a
        // side, behind the Sr2 or the Sr3; its other cars' doors stay shut.
        for key in [Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key] {
            add(key, meshes: ["car": Map3DFinlandSleeper.name], turning: back)
        }
        // Decision 1475: the Osaka Metro 20 series (no pantograph car),
        // the tail turned round (``Map3DTrainSet/osakaMetro20(far:)``).
        add(Map3DOsakaMetro20.key, meshes: ["head": "osaka-metro-20-cab", "car": "osaka-metro-20-mid",
                                            "tail": "osaka-metro-20-cab"], turning: back)
        // Decision 1552: three double doors a side on each Meijo Line car.
        add(Map3DNagoya2000.key, meshes: ["head": "nagoya-2000-cab",
                                         "car": "nagoya-2000-mid",
                                         "tail": "nagoya-2000-cab"], turning: back)
        // Decision 1474: the Osaka Metro 30000A series Chuo Line
        // 6-car set (no pantograph car), the tail turned round.
        add(Map3DOsakaMetro30000A.key, meshes: ["head": "osaka-metro-30000a-cab",
                                                "car": "osaka-metro-30000a-mid",
                                                "tail": "osaka-metro-30000a-cab"], turning: back)
        // Decision 1567: the last cab of each part of the 6 + 2 faces back.
        add(Map3DJRCentral313.key, meshes: ["head": "jr-central-313-cab-panto", "car": "jr-central-313-mid",
                                            "panto": "jr-central-313-mid-panto", "centre": "jr-central-313-cab",
                                            "fourth": "jr-central-313-cab-panto", "tail": "jr-central-313-cab"],
            turning: back.union(["centre"]))
        // Decision 1600: cars 3 and 4 are turned round, the centre car with the tail.
        add(Map3DMeitetsu3500.key, meshes: ["head": "meitetsu-3500-cab", "car": "meitetsu-3500-mid-panto",
                                            "panto": "meitetsu-3500-mid-panto", "centre": "meitetsu-3500-mid-panto",
                                            "tail": "meitetsu-3500-cab"], turning: back.union(["centre"]))
        add(Map3DMeitetsu2000.key, meshes: ["head": "meitetsu-2000-cab", "car": "meitetsu-2000-mid",
                                            "panto": "meitetsu-2000-mid-panto", "tail": "meitetsu-2000-cab-panto"], turning: back)
        // Decision 1553. Both middle cars face forward, including the fallback car role.
        add(Map3DAonami1000.key, meshes: ["head": "aonami-1000-cab", "car": "aonami-1000-mid-panto",
                                         "panto": "aonami-1000-mid-panto", "tail": "aonami-1000-cab"],
            turning: back)
        // Decision 1550: the 315 series uses the same cab mesh at both ends.
        add(Map3DJRCentral315.key, meshes: ["head": "jrcentral-315-cab", "car": "jrcentral-315-mid",
                                            "panto": "jrcentral-315-mid-panto", "tail": "jrcentral-315-cab"],
            turning: back)
        // Decision 1551: the sixth car faces the other way.
        add(Map3DNagoyaN1000.key, meshes: ["head": "nagoya-n1000-cab", "car": "nagoya-n1000-mid",
                                          "tail": "nagoya-n1000-cab"], turning: back)
        // Decision 1587: the 5050's sixth car faces the other way too.
        add(Map3DNagoya5050.key, meshes: ["head": "nagoya-5050-cab", "car": "nagoya-5050-mid",
                                          "tail": "nagoya-5050-cab"], turning: back)
        // Decision 1588: the 2610's car 4 (Mc) is its own mesh, turned round.
        add(Map3DKintetsu2610.key, meshes: ["head": "kintetsu-2610-tc", "panto": "kintetsu-2610-m",
                                            "car": "kintetsu-2610-t", "tail": "kintetsu-2610-mc"], turning: back)
        // Decision 1602: one-leaf doors on the two reserved-seat cars,
        // double doors on the four commuter cars; only car 6 turns.
        add(Map3DMeitetsu2200.key, meshes: ["head": "meitetsu-2200-cab-special", "fourth": "meitetsu-2200-mid-special",
                                            "car": "meitetsu-2200-mid-general", "panto": "meitetsu-2200-mid-general-panto",
                                            "tail": "meitetsu-2200-cab-general"], turning: back)
        // Decision 1691: four double doors a side on all eleven E235 cars;
        // car 11 uses the cab mesh turned round.
        add(Map3DJREastE235.key, meshes: ["head": "jreast-e235-0-cab", "car": "jreast-e235-0-mid",
                                          "panto": "jreast-e235-0-mid-panto", "tail": "jreast-e235-0-cab"],
            turning: back)
        // Decision 1695: four double doors a side on all ten E233-1000
        // cars; car 10 uses the cab mesh turned round.
        add(Map3DJREastE2331000.key, meshes: ["head": "jreast-e233-1000-cab", "car": "jreast-e233-1000-mid",
                                              "panto": "jreast-e233-1000-mid-panto", "tail": "jreast-e233-1000-cab"],
            turning: back)
        // Decision 1696: the E233-0's Green cars 4 and 5 are one mesh, car 5
        // (fourth) turned round to couple back to back; the tail turns too.
        add(Map3DJREastE2330.key, meshes: ["head": "jreast-e233-0-cab", "car": "jreast-e233-0-mid",
                                           "panto": "jreast-e233-0-mid-panto", "centre": "jreast-e233-0-green",
                                           "fourth": "jreast-e233-0-green", "tail": "jreast-e233-0-cab"],
            turning: back.union(["fourth"]))
        // Decision 1697: the E233-3000's 10 + 5, four double doors a side
        // on every commuter car and two one-leaf doors a side on the Green
        // Cars; car 5 (Green), car 10 (the basic set's inner cab) and car 15
        // are turned round, car 11 (the add-on set's inner cab) is not.
        add(Map3DJREastE2333000.key, meshes: ["head": "jreast-e233-3000-cab", "car": "jreast-e233-3000-mid",
                                              "panto": "jreast-e233-3000-mid-panto",
                                              "centre": "jreast-e233-3000-green", "fourth": "jreast-e233-3000-green",
                                              "fifth": "jreast-e233-3000-cab", "sixth": "jreast-e233-3000-cab",
                                              "tail": "jreast-e233-3000-cab"],
            turning: back.union(["fourth", "fifth"]))
        // Decision 1710: the Tokyo Metro 1000's six cars (no pantograph
        // car), three double doors a side, the tail turned round.
        add(Map3DTokyoMetro1000.key, meshes: ["head": "tokyometro-1000-cab", "car": "tokyometro-1000-mid",
                                              "tail": "tokyometro-1000-cab"], turning: back)
        // Decision 1718: the Tokyo Metro 2000's six cars (no pantograph
        // car), three double doors a side, the tail turned round.
        add(Map3DTokyoMetro2000.key, meshes: ["head": "tokyometro-2000-cab", "car": "tokyometro-2000-mid",
                                              "tail": "tokyometro-2000-cab"], turning: back)
        // Decision 1726: four double doors a side on all ten Keio 5000
        // cars; car 10 uses the cab mesh turned round.
        add(Map3DKeio5000.key, meshes: ["head": "keio-5000-cab", "car": "keio-5000-mid",
                                        "panto": "keio-5000-mid-panto", "tail": "keio-5000-cab"], turning: back)
        // Decision 1733: two double doors a side on all eight Keikyu 2100
        // cars; car 8 uses the cab mesh turned round.
        add(Map3DKeikyu2100.key, meshes: ["head": "keikyu-2100-cab", "car": "keikyu-2100-mid",
                                          "panto": "keikyu-2100-mid-panto", "tail": "keikyu-2100-cab"], turning: back)
        // Decision 1742: four double doors a side on all ten Odakyu 5000
        // cars; car 1 uses the cab mesh turned round.
        add(Map3DOdakyu5000.key, meshes: ["head": "odakyu-5000-cab", "car": "odakyu-5000-mid",
                                          "panto": "odakyu-5000-mid-panto", "tail": "odakyu-5000-cab"], turning: back)
        // Decision 1757: four double doors a side on all ten Tokyu 2020
        // cars; car 1 uses the cab mesh turned round.
        add(Map3DTokyu2020.key, meshes: ["head": "tokyu-2020-cab", "car": "tokyu-2020-mid",
                                         "panto": "tokyu-2020-mid-panto2", "centre": "tokyu-2020-mid-panto",
                                         "tail": "tokyu-2020-cab"], turning: back)
        // Decision 1773: one passenger door a side on each Kawasemi Yamasemi
        // KiHa 47 car; car 2 turns round at the tail.
        add(Map3DKyushuKawasemiYamasemi.key,
            meshes: ["head": "kyushu-kawasemi-kiha47-1", "tail": "kyushu-yamasemi-kiha47-2"],
            turning: back)
        // Decision 1793: one 0.94 m centre single passenger door a side on
        // each JR Kyushu 783 series car; car 4 (cab-b) turns round at the tail.
        add(Map3DKyushu783.key,
            meshes: ["head": "jrkyushu-783-cab-a", "panto": "jrkyushu-783-mid-panto",
                     "car": "jrkyushu-783-mid", "tail": "jrkyushu-783-cab-b"],
            turning: back)
        // Decision 1810: three 1.30 m double doors a side on ordinary Keihan
        // 3000 series cars and one 1.24 m gold-framed double door a side on
        // each Premium Car; car 6 (fourth) and car 8 (tail) turn round 180 degrees.
        add(Map3DKeihan3000.key,
            meshes: ["head": "keihan-3000-cab", "car": "keihan-3000-mid",
                     "panto": "keihan-3000-mid-panto", "centre": "keihan-3000-prem",
                     "fourth": "keihan-3000-prem", "tail": "keihan-3000-cab"],
            turning: back.union(["fourth"]))
        // Decision 1813: three 1.30 m double doors a side on every Keihan
        // 13000 series car; car 7 (tail) turns round 180 degrees.
        add(Map3DKeihan13000.key,
            meshes: ["head": "keihan-13000-cab", "car": "keihan-13000-mid",
                     "panto": "keihan-13000-mid-panto", "tail": "keihan-13000-cab"],
            turning: back)
        // Decision 1817: one 0.95 m single-leaf passenger door a side on every
        // Nankai 12000 series car; car 3 (carBack) and car 4 (tail, cab4) turn
        // round 180 degrees.
        add(Map3DNankai12000.key,
            meshes: ["head": "nankai-12000-cab", "car": "nankai-12000-mid",
                     "carBack": "nankai-12000-mid", "tail": "nankai-12000-cab4"],
            turning: back)
        // Decision 1843: Shinkansen N700A (16 cars), pocket doors on every
        // car, cars 9–16 (carBack, pantoBack, tail) turned round 180 degrees.
        add(Map3DN700A.key,
            meshes: ["head": "n700a-cab", "car": "n700a-mid", "panto": "n700a-mid-panto",
                     "carBack": "n700a-mid", "pantoBack": "n700a-mid-panto", "tail": "n700a-cab"],
            turning: back)
        // Decision 1843: Kyushu classic single-car double-ended trams
        // (Kagoshima 9500, Kumamoto 1200/1350, Nagasaki 200/211/300).
        add(Map3DKagoshimaTram9500.key,
            meshes: ["head": Map3DKagoshimaTram9500.name, "single": Map3DKagoshimaTram9500.name],
            turning: [])
        add(Map3DKumamotoTram1200.key,
            meshes: ["head": Map3DKumamotoTram1200.name, "single": Map3DKumamotoTram1200.name],
            turning: [])
        add(Map3DNagasakiTram300.key,
            meshes: ["head": Map3DNagasakiTram300.name, "single": Map3DNagasakiTram300.name],
            turning: [])
        // Decision 1843: four 1.30 m double doors a side on every JR Kyushu
        // 305 series car; car 6 (tail) turns round 180 degrees.
        add(Map3DKyushu305.key,
            meshes: ["head": "jrkyushu-305-cab", "car": "jrkyushu-305-mid",
                     "panto": "jrkyushu-305-panto", "tail": "jrkyushu-305-cab"],
            turning: back)
        // Decision 2450: Evi's coaches and its driving trailer, whose cab is
        // its own back end: no car turned round, none for the locomotive.
        add(Map3DAlishanEvi.key, meshes: ["car": "evi-middle", "tail": "evi-tail"], turning: [])
        return table
    }()

    /// Cars whose every door is one leaf, however wide: the 800's
    /// middle car has a 1.162 m rear opening, but the single window and
    /// its panel slide together just like the front. Decision 1353: and
    /// the Blue Train's coaches, whose 1.28 m doors are one leaf, as an
    /// old coach's door is.
    static func singleLeaf(_ name: String) -> Bool {
        [Map3DKyushu800.key, "BLUE"].contains { name.hasPrefix("set-\($0)-") }
    }

    /// A single extra buffer per near model. Body, leaves and night
    /// panes are disjoint ranges; a closed side uses its original pose.
    ///
    /// The buffer is laid so whatever stands still is one range whichever
    /// side opens: the left leaves, the right backing, the body, the left
    /// backing, the right leaves; then the left leaves' panes, the body's
    /// panes, the right leaves' panes. A side that stays shut draws with
    /// the body in that one call, and only the opening side's leaves draw
    /// on their own, a run of leaves sliding the same way at a time
    /// (``groups``), not two calls a leaf on both sides.
    public struct Rig: Sendable, Codable {
        public private(set) var mesh: Map3DModelPack.Model
        let body: Range<Int>
        let windows: Range<Int>
        /// Every leaf, in the doors' order.
        let leaves: [Leaf]
        let backings: [Sides: Range<Int>]
        let slidesInside: Bool
        /// Each side's leaves, and their panes, as one range.
        let sideLeaves: [Sides: Range<Int>]
        let sideWindows: [Sides: Range<Int>]
        /// The runs of one side's leaves that slide the same way, each
        /// moved by one pose.
        let groups: [Leaf]

        var withoutVertices: Self {
            var copy = self
            copy.mesh = mesh.withoutVertices
            return copy
        }

        /// Translate in the scaled car axes. Pocket doors first clear
        /// the skin, then slide behind it. Closing retraces the same path.
        public func draw(_ car: Map3DInstance, emit: (Range<Int>, Map3DPackedInstance) -> Void) {
            let base = car.packed
            let open = car.doorSides
            // What stands still, a shut side's leaves with it: one range.
            var still = [body]
            var stillPanes = [windows]
            for side in [Sides.left, .right] {
                if open.contains(side) {
                    if let backing = backings[side] { still.append(backing) }
                } else {
                    if let range = sideLeaves[side] { still.append(range) }
                    if let range = sideWindows[side] { stillPanes.append(range) }
                }
            }
            for range in Self.joined(still) { emit(range, base) }
            var pane = base
            pane.stripeRGBA = car.doorLight
            if car.doorLight != 0 {
                for range in Self.joined(stillPanes) { emit(range, pane) }
            }
            let amount = car.doorOpening
            // Leave 2 cm between the recessed panel and the 6 cm backing.
            let lateral: Float = slidesInside
                ? -0.04 * Map3DTrainTunnelLighting.smoothstep(0, 0.025, amount)
                : 0.018
            let slide = slidesInside ? amount * Map3DTrainTunnelLighting.smoothstep(0.025, 0.1, amount) : amount
            for group in groups where open.contains(group.side) {
                var pose = base
                let dx = group.travel * slide
                let dy = group.side == .left ? lateral : -lateral
                pose.c3x += pose.c0x * dx + pose.c1x * dy
                pose.c3y += pose.c0y * dx + pose.c1y * dy
                pose.c3z += pose.c0z * dx + pose.c1z * dy
                emit(group.vertices, pose)
                if car.doorLight != 0 && !group.windows.isEmpty {
                    pose.stripeRGBA = car.doorLight
                    emit(group.windows, pose)
                }
            }
        }

        /// `ranges` without the empty ones, those that meet joined.
        static func joined(_ ranges: [Range<Int>]) -> [Range<Int>] {
            var out: [Range<Int>] = []
            for range in ranges.filter({ !$0.isEmpty }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = out.last, last.upperBound == range.lowerBound {
                    out[out.count - 1] = last.lowerBound..<range.upperBound
                } else {
                    out.append(range)
                }
            }
            return out
        }
    }

    struct Leaf: Sendable, Codable {
        let side: Sides
        let travel: Float
        let vertices: Range<Int>
        let windows: Range<Int>
    }

    static func rig(_ model: Map3DModelPack.Model, doors: [Map3DCarDoor],
                    panes: [Map3DVertex], paneSources: [Int]) -> Rig? {
        let vertices = model.vertices
        var removed = Set<Int>()
        let paneIndex = Dictionary(uniqueKeysWithValues: zip(paneSources, stride(from: 0, to: panes.count, by: 3)))
        var panels: [(side: Sides, travel: Float, vertices: [Map3DVertex], windows: [Map3DVertex])] = []
        var backs: [Sides: [Map3DVertex]] = [:]
        let oneLeaf = singleLeaf(model.name)
        // Decision 1555: Mu-Sky's 1 m passenger doors split at the centre.
        let muSky = model.name.hasPrefix("set-\(Map3DMeitetsu2000.key)-")
        for door in doors where !door.crew {
            let width = door.x.upperBound - door.x.lowerBound
            let mid = (door.x.upperBound + door.x.lowerBound) / 2
            let double = muSky || (!oneLeaf && width >= 1.15)
            for sign: Float in [1, -1] where door.side == 0 || door.side == sign {
                let side: Sides = sign > 0 ? .left : .right
                let first = panels.count
                let travel = double ? width * 0.42 : (mid >= 0 ? -1 : 1) * min(width * 0.85, 0.72)
                panels.append((side, travel, [], []))
                if double { panels.append((side, -travel, [], [])) }
                let range = door.triangles(side: sign)
                guard range.upperBound <= model.triangleCount else { return nil }
                for triangle in range.isEmpty ? 0..<model.triangleCount : range {
                    let i = 3 * triangle
                    let corners = vertices[i..<i + 3]
                    if range.isEmpty && !(vertices[i].y * sign > 0 && corners.allSatisfy({ door.contains($0.position) })) { continue }
                    guard removed.insert(triangle).inserted else { return nil }
                    let pane = paneIndex[triangle].map { panes[$0..<$0 + 3] }
                    let centre = double ? mid : nil
                    partition(corners, at: centre) { leaf, part in
                        panels[first + leaf].vertices += part
                    }
                    if let pane {
                        partition(pane, at: centre) { leaf, part in
                            panels[first + leaf].windows += part
                        }
                    }
                }
                guard panels[first...].allSatisfy({ !$0.vertices.isEmpty }) else { return nil }
                let cut = panels[first...].flatMap(\.vertices)
                backs[side, default: []] += backing(cut, sign: sign)
            }
        }
        guard !panels.isEmpty else { return nil }
        var mesh: [Map3DVertex] = []
        mesh.reserveCapacity(vertices.count + panes.count)
        func append(_ part: [Map3DVertex]) -> Range<Int> {
            let start = mesh.count
            mesh += part
            return start..<mesh.count
        }
        // Each side's leaves in runs that slide the same way (by travel),
        // the doors' order within a run.
        var runs: [Sides: [[Int]]] = [:]
        for side in [Sides.left, .right] {
            let mine = panels.indices.filter { panels[$0].side == side }
            runs[side] = Set(mine.map { panels[$0].travel }).sorted().map { travel in mine.filter { panels[$0].travel == travel } }
        }
        var leafVertices = Array(repeating: 0..<0, count: panels.count)
        var leafWindows = leafVertices
        func lay(_ side: Sides, windows: Bool) -> Range<Int> {
            let start = mesh.count
            for index in (runs[side] ?? []).joined() {
                if windows {
                    leafWindows[index] = append(panels[index].windows)
                } else {
                    leafVertices[index] = append(panels[index].vertices)
                }
            }
            return start..<mesh.count
        }
        // What stands still is one range whichever side opens (``Rig``):
        // left leaves, right backing, body, left backing, right leaves.
        var sideLeaves: [Sides: Range<Int>] = [:], sideWindows: [Sides: Range<Int>] = [:]
        var backings: [Sides: Range<Int>] = [:]
        sideLeaves[.left] = lay(.left, windows: false)
        if let back = backs[.right] { backings[.right] = append(back) }
        let bodyStart = mesh.count
        for i in 0..<model.triangleCount where !removed.contains(i) { mesh += vertices[3 * i..<3 * i + 3] }
        let body = bodyStart..<mesh.count
        if let back = backs[.left] { backings[.left] = append(back) }
        sideLeaves[.right] = lay(.right, windows: false)
        // The panes the same way: left leaves', body's, right leaves'.
        sideWindows[.left] = lay(.left, windows: true)
        let glassStart = mesh.count
        for (i, source) in paneSources.enumerated() where !removed.contains(source) {
            mesh += panes[3 * i..<3 * i + 3]
        }
        let windows = glassStart..<mesh.count
        sideWindows[.right] = lay(.right, windows: true)
        let leaves = panels.indices.map { index in
            Leaf(side: panels[index].side, travel: panels[index].travel, vertices: leafVertices[index], windows: leafWindows[index])
        }
        let groups = [Sides.left, .right].flatMap { side in
            (runs[side] ?? []).map { run in
                Leaf(side: side, travel: panels[run[0]].travel,
                     vertices: leafVertices[run.first!].lowerBound..<leafVertices[run.last!].upperBound,
                     windows: leafWindows[run.first!].lowerBound..<leafWindows[run.last!].upperBound)
            }
        }
        let buffer = Map3DModelPack.Model(name: model.name, vertices: mesh, minimum: model.minimum, maximum: model.maximum)
        // All supported high-speed families use the pocket-door animation.
        // Decision 1342: and the N700S Kamome; decision 1353: and the 500;
        // decision 2301: and the TEMU2000, whose leaves sit 76 mm inside the wall.
        let highSpeed = [Map3DN700S.key, Map3DN700A.key, Map3DN700ST.key, Map3DKyushuN700.key, Map3DSeries700.key,
                         Map3DTHSR700T.key, Map3DKyushu800.key, Map3DN700SKamome.key, Map3DShinkansen500.key,
                         Map3DTEMU2000.key]
        let slidesInside = highSpeed.contains {
            model.name.hasPrefix("set-\($0)-")
        }
        return Rig(mesh: buffer, body: body, windows: windows, leaves: leaves, backings: backings, slidesInside: slidesInside,
                   sideLeaves: sideLeaves, sideWindows: sideWindows, groups: groups)
    }

    /// Some wide doors can have triangles spanning
    /// the centre seam. Split only those in the derived mesh, otherwise
    /// the two leaves would have jagged edges through the window.
    private static func partition(_ triangle: ArraySlice<Map3DVertex>, at mid: Float?,
                                  emit: (Int, ArraySlice<Map3DVertex>) -> Void) {
        guard let mid else { return emit(0, triangle) }
        let i = triangle.startIndex
        let a = triangle[i], b = triangle[i + 1], c = triangle[i + 2]
        guard min(a.x, b.x, c.x) < mid, max(a.x, b.x, c.x) > mid else {
            return emit(a.x + b.x + c.x < 3 * mid ? 1 : 0, triangle)
        }
        var front: [Map3DVertex] = [], rear: [Map3DVertex] = []
        for (start, end) in [(a, b), (b, c), (c, a)] {
            if start.x >= mid { front.append(start) }
            if start.x <= mid { rear.append(start) }
            guard min(start.x, end.x) < mid, max(start.x, end.x) > mid else { continue }
            // Always interpolate from low to high so shared edges meet
            // exactly. Each triangle has one material.
            let lo = start.x < end.x ? start : end, hi = start.x < end.x ? end : start
            let t = (mid - lo.x) / (hi.x - lo.x)
            var cut = lo
            cut.x = mid
            cut.y += (hi.y - lo.y) * t
            cut.z += (hi.z - lo.z) * t
            cut.u += (hi.u - lo.u) * t
            cut.v += (hi.v - lo.v) * t
            let normal = Map3DTrainNormals.between(lo, hi, at: t)
            (cut.nx, cut.ny, cut.nz) = (normal.x, normal.y, normal.z)
            front.append(cut)
            rear.append(cut)
        }
        for (index, polygon) in [front, rear].enumerated() {
            emit(index, polygon[0..<3])
            if polygon.count == 4 { emit(index, [polygon[0], polygon[2], polygon[3]]) }
        }
    }

    /// Recess the plate behind the innermost vertex. Close the jambs
    /// along the actual cut, including curved walls and sloping tops.
    private static func backing(_ cut: [Map3DVertex], sign: Float) -> [Map3DVertex] {
        let y = (cut.map { $0.y * sign }.min()! - 0.06) * sign
        let x0 = cut.map(\.x).min()!, x1 = cut.map(\.x).max()!
        let z0 = cut.map(\.z).min()!, z1 = cut.map(\.z).max()!
        var result: [Map3DVertex] = []
        func quad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint) {
            guard let normal = (b - a).cross(c - a).normalized else { return }
            for p in [a, b, c, a, c, d] { result.append(Map3DVertex(p, normal: normal, color: Map3DPalette.dark)) }
        }
        let start = sign > 0 ? x0 : x1, end = sign > 0 ? x1 : x0
        quad(.init(start, y, z0), .init(start, y, z1), .init(end, y, z1), .init(end, y, z0))
        struct Edge: Hashable { let a, b: Map3DPoint }
        var rim: Set<Edge> = []
        var ordered: [Edge] = []
        func add(_ a: Map3DPoint, _ b: Map3DPoint) {
            guard a != b, rim.remove(Edge(a: b, b: a)) == nil else { return }
            let edge = Edge(a: a, b: b)
            if rim.insert(edge).inserted { ordered.append(edge) }
        }
        for i in stride(from: 0, to: cut.count, by: 3) {
            for j in 0..<3 { add(cut[i + j].position, cut[i + (j + 1) % 3].position) }
        }

        // At a T-junction the 700T window has several short edges facing
        // one long edge of the panel. Match them in the side projection
        // before extruding, or fixed dark walls cut through the moving door.
        let unmatched = ordered.filter { rim.remove($0) != nil }
        ordered.removeAll(keepingCapacity: true)
        for edge in unmatched {
            let a = edge.a, b = edge.b
            let dx = b.x - a.x, dz = b.z - a.z
            let length2 = dx * dx + dz * dz
            guard length2 > 0 else { continue }
            var splits: [(Float, Map3DPoint)] = []
            for other in unmatched {
                let p = other.a
                let x = p.x - a.x, z = p.z - a.z
                let along = dx * x + dz * z
                guard along > 0, along < length2 else { continue }
                let cross = dx * z - dz * x
                if cross * cross <= 1e-12 * length2 { splits.append((along, p)) }
            }
            var start = a
            for (_, p) in splits.sorted(by: { $0.0 < $1.0 }) {
                add(start, p)
                start = p
            }
            add(start, b)
        }
        for edge in ordered where rim.remove(edge) != nil {
            let a = edge.a, b = edge.b
            quad(a, b, .init(b.x, y, b.z), .init(a.x, y, a.z))
        }
        return result
    }
}
