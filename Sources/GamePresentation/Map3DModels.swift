import Foundation
import GameCore

/// The 3D map's train models (ARCHITECTURE decision 230), made in code.
///
/// The owner, 2026-10-15, after seeing the reference repository's white
/// models in the game: they looked the same as the originals, so they are
/// not used (art-style §7). What was learned from them is the method and the
/// proportions: a car is about 2.9–3.1 m wide and 3.6–3.7 m tall, its windows
/// between some 1.6 and 3.0 m above the rail, the Wenhu Line's cars smaller
/// (2.6 m by 3.3 m). The shape is swept the way this project's own city view
/// sweeps its trains (`Web/CityView/src/world/trains.js` `shellRing` and
/// `shellGeometry`, MIT): rings of a rounded section along the car, a cab
/// car's front rings narrowing and dropping into its nose. The livery is
/// painted by height, as there: the skirt, a band in the line's colour,
/// windows and doors standing a little proud of the body, the windscreen.
///
/// A model's space: +x the front, +y the left, +z up, the rail at z 0,
/// metres, the car's middle at x 0. A vertex whose alpha is below 1 takes
/// the line's colour in that share.
public struct Map3DModelPack: Sendable {
    public struct Model: Sendable {
        /// Per-model triangle budget ceiling used by tests (carried over from
        /// the retired `.m3dmodel` reader in decision 1086).
        public static let maximumTriangles = 15_000

        public let name: String
        /// Three to a triangle, each with the triangle's own normal (flat,
        /// the miniature look). Empty once let go of (``withoutVertices``,
        /// decision 608): the app keeps them only on the GPU.
        public let vertices: [Map3DVertex]
        /// Decision 608: how many vertices it has, kept when they are let go.
        public let vertexCount: Int
        public let minimum: Map3DPoint
        public let maximum: Map3DPoint

        public var length: Float { maximum.x - minimum.x }
        public var triangleCount: Int { vertexCount / 3 }

        init(name: String, vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint) {
            self.name = name
            self.vertices = vertices
            vertexCount = vertices.count
            self.minimum = minimum
            self.maximum = maximum
        }

        /// Decision 608: the model with its name, vertex count and bounds
        /// but no vertices, once they are on the GPU.
        public var withoutVertices: Model {
            Model(name: name, vertexCount: vertexCount, minimum: minimum, maximum: maximum)
        }

        private init(name: String, vertexCount: Int, minimum: Map3DPoint, maximum: Map3DPoint) {
            self.name = name
            vertices = []
            self.vertexCount = vertexCount
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    public internal(set) var models: [Model] {
        // FOLLOW-FPS-154: a changed list is looked up anew.
        didSet { names = Names() }
    }
    /// FOLLOW-FPS-154: each name's first index, worked out the first time
    /// a name is asked for (``index(of:)``). Shared by the copies of a
    /// pack until one of them changes its models.
    private var names = Names()
    /// Decision 338: the sets drawn as they were before them (``TrainPack``).
    public var locked: Set<String> = []
    /// Decision 436: the destination signs of the cab cars that carry one,
    /// by model index (``Map3DHeadSign/add(to:signs:eye:)``).
    public private(set) var headSigns: [Int: Map3DHeadSign] = [:]
    /// Decision 449: each running car's lamps and windows' model, by model
    /// index (``Map3DTrainLights/add(to:pack:lights:)``).
    public private(set) var lights: [Int: Map3DTrainLights.Car] = [:]
    public private(set) var doorRigs: [Int: Map3DTrainDoors.Rig] = [:]
    /// Decision 806: what each running car wears in the Christmas livery,
    /// by model index (``Map3DChristmasLivery``); kept when the vertices
    /// are let go of, for the app to dress them from.
    public private(set) var christmas: [Int: Map3DChristmasLivery.Wear] = [:]
    /// Decision 983: the paints each car with paints to choose can wear,
    /// by model index: its family's place in ``TrainPaintFamily/all``.
    public private(set) var paintFamilies: [Int: Int] = [:]
    /// Decision 1214 (PR 2A): pedestrian model indices that receive GPU garment
    /// swaps while protecting skin, hair, silver hair and shoes.
    public private(set) var pedestrianModels: Set<Int> = []

    /// Every style's cab car and middle car, made once (on first use).
    /// Decision 608: the app lets go of their vertices once they are on
    /// the GPU (``letGoOfStandardVertices()``); after that this is the
    /// same pack, its names, vertex counts, bounds, lamps and signs intact,
    /// with no vertices. Tests and tools never let go.
    public static var standard: Map3DModelPack { StandardPack.shared.pack }

    /// Decision 820: ``standard`` if it is made and not being made now,
    /// without waiting for it; `nil` otherwise.
    static var standardIfMade: Map3DModelPack? { StandardPack.shared.ifMade }

    /// Decision 608: from now on ``standard`` keeps no vertices (made
    /// first if it is not yet). Only the app calls it, once the models it
    /// draws are on the GPU; a copy taken before keeps its own.
    public static func letGoOfStandardVertices() {
        StandardPack.shared.letGoOfVertices()
    }

    /// Decision 1678: ``standard`` is `slim` from now on, without being
    /// made: the pack an earlier launch of the same build made and kept
    /// without its vertices (``Map3DModelManifest``), which is what
    /// ``letGoOfStandardVertices()`` leaves. Only the app calls it, when
    /// it draws its models from the file that launch wrote.
    public static func adoptStandard(_ slim: Map3DModelPack) {
        StandardPack.shared.adopt(slim)
    }

    /// Decision 608: the pack with every model's name, vertex count and
    /// bounds, its locked sets, lamps and destination signs, but no
    /// vertices.
    public func withoutVertices() -> Map3DModelPack {
        var pack = self
        pack.models = models.map(\.withoutVertices)
        pack.doorRigs = doorRigs.mapValues(\.withoutVertices)
        return pack
    }

    /// MEM3D (2026-11-14): lets go of the vertices of the model at `index`
    /// alone (``Model/withoutVertices``), as soon as they are on the GPU,
    /// so the pack's some 290 MB are not held on the CPU and the GPU at
    /// once while the 3D map opens.
    public mutating func letGoOfVertices(at index: Int) {
        models[index] = models[index].withoutVertices
        if let rig = doorRigs[index] { doorRigs[index] = rig.withoutVertices }
    }

    public struct DoorFile: Sendable {
        public let file: Map3DModelVertexFile
        public let slots: [Int: Int]
    }

    /// Decision 1325: give the secondary meshes their own mapped cache
    /// so only cars seen opening doors ever need a Metal buffer.
    public mutating func mapDoorVertices(in caches: URL) -> DoorFile? {
        let keys = doorRigs.keys.sorted()
        guard !keys.isEmpty else { return nil }
        let meshes = Map3DModelPack(models: keys.map { doorRigs[$0]!.mesh })
        let directory = caches.appendingPathComponent(Map3DModelManifest.doorsDirectory, isDirectory: true)
        guard let file = Map3DModelVertexFile.kept(meshes, in: directory) else {
            doorRigs = [:]
            return nil
        }
        doorRigs = doorRigs.mapValues(\.withoutVertices)
        return DoorFile(file: file, slots: Dictionary(uniqueKeysWithValues: zip(keys, keys.indices)))
    }

    /// ``standard``, made once the first time it is asked for (as the
    /// `static let` it was), which the app can let go of the vertices of.
    private final class StandardPack: @unchecked Sendable {
        static let shared = StandardPack()
        private let lock = NSLock()
        private var made: Map3DModelPack?

        var pack: Map3DModelPack {
            lock.lock()
            defer { lock.unlock() }
            if let made { return made }
            let pack = Map3DModelPack(styles: Map3DTrainStyle.all)
            made = pack
            return pack
        }

        var ifMade: Map3DModelPack? {
            guard lock.try() else { return nil }
            defer { lock.unlock() }
            return made
        }

        func letGoOfVertices() {
            let slim = pack.withoutVertices()
            lock.lock()
            made = slim
            lock.unlock()
        }

        /// Decision 1678: `slim` (the pack an earlier launch made, without
        /// its vertices) is the pack from now on, unless this launch made
        /// its own, which then lets go of its vertices as above.
        func adopt(_ slim: Map3DModelPack) {
            lock.lock()
            defer { lock.unlock() }
            made = made?.withoutVertices() ?? slim
        }
    }
    /// The same pack before the shade is baked (decision 439): the recipes as
    /// they are made, for the tests that check which recipe goes where.
    static let unbaked = Map3DModelPack(styles: Map3DTrainStyle.all, baked: false)
    /// The static train studies the game never draws (K1-1): TEMU2000,
    /// PP, E1000, EMU500, EMU800, EMU900, C341 and Taipei 610 models apart
    /// from their sets. Kept out of ``standard`` so the app neither builds
    /// nor uploads them; the export tools and `hashes.lock.json` read them.
    public static let studies = Map3DModelPack(studiesBaked: true)
    /// ``studies`` before the shade is baked.
    static let unbakedStudies = Map3DModelPack(studiesBaked: false)

    public init(styles: [Map3DTrainStyle]) {
        self.init(styles: styles, baked: true)
    }

    init(styles: [Map3DTrainStyle], baked: Bool) {
        self.init(recipes: Self.recipes(styles: styles), baked: baked)
    }

    /// Decision 820: the models of ``init(styles:)`` as their recipes make
    /// them, in its order, then the running cars' windows' models it puts
    /// after them (``Map3DTrainLights/split(_:recipes:)``), with the same
    /// names and bounds, no shade baked and no vertices
    /// (``Map3DModelCatalog``): each group's let go of as soon as it is
    /// made, so they are never all held at once.
    static func recipesWithWindows(styles: [Map3DTrainStyle]) -> [Model] {
        let groups = recipeGroups(styles: styles)
        let made = Map3DParallel.map(groups.count) { at -> (models: [Model], panes: [Model]) in
            let models = groups[at]()
            let panes = models.filter { Map3DTrainLights.isRunning($0.name) }.compactMap { Map3DTrainLights.windowModel(of: $0) }
            return (models.map(\.withoutVertices), panes.map(\.withoutVertices))
        }
        return made.flatMap(\.models) + made.flatMap(\.panes)
    }

    private static func recipes(styles: [Map3DTrainStyle]) -> [Model] {
        let made = recipeGroups(styles: styles)
        return Map3DParallel.map(made.count) { made[$0]() }.flatMap { $0 }
    }

    static func recipeGroups(styles: [Map3DTrainStyle]) -> [@Sendable () -> [Model]] {
        // Decision 546: each group of recipes below made on whichever core
        // is free, put together in this order (the same models, to the
        // bit, as made one after another).
        var groups: [@Sendable () -> [Model]] = []
        for style in styles {
            // Decision 410: as the 700T and the N700S-G are built.
            groups.append {
                var models = [Map3DTrainShell(style: style, cab: true).model(named: style.name + "-cab"),
                              Map3DTrainShell(style: style, cab: false).model(named: style.name + "-car")]
                if !style.pantographCars.isEmpty {
                    models.append(Map3DTrainShell(style: style, cab: false, pantograph: true).model(named: style.name + "-panto"))
                }
                return models
            }
        }
        // Decision 244: and the street furniture.
        // Decision 370: in the model look, as the city round them; the
        // signals keeping their colours (decision 451).
        groups.append { Map3DProp.allCases.map { Map3DLook.restyle($0.model()) } }
        // Decision 458: and the conifers, bushes and tanks' stand-ins.
        groups.append { Map3DSceneryProp.allCases.map { Map3DLook.restyle($0.model()) } }
        // Decision 445: and the pedestrian signals' faces and countdowns.
        groups.append { Map3DPedestrianSignal.models() }
        // Decision 259: and the people, scooters and cars.
        // Decision 743: Hong Kong's vehicles not among them (after Hong
        // Kong's signals, below).
        // Decision 787: the close-up commuter not among them either (after
        // Hong Kong's vehicles, below); decision 838: nor Taiwan's SUV and
        // taxi (after Santa's sleigh).
        groups.append {
            Map3DStreetModel.allCases.filter {
                $0 != .bus && !Map3DHongKongVehicles.models.contains($0) && !Map3DCommuterFigure.models.contains($0)
                    && !Map3DTaiwanCars.added.contains($0) && !Map3DJapanCars.models.contains($0)
            }.map { $0.model() }
        }
        // Decision 318: and the sets that had none.
        groups += Map3DTrainSet.all.map { set in { set.models() } }
        // Independent second steam asset (decision 399: the steam train's
        // set is built from it).
        groups.append { Map3DDuplexSteam.Unit.allCases.map { Map3DDuplexSteam.model($0) } + [Map3DDuplexSteam.formation()] }
        // Static low-floor tram parts and a full formation for scene authors.
        groups.append { Map3DGreenTram.Section.allCases.map { Map3DGreenTram.model($0) } + [Map3DGreenTram.formation()] }
        // Separate high-floor two-car commuter set from the low-floor tram.
        groups.append { Map3DGreenCommuter.Unit.allCases.map { Map3DGreenCommuter.model($0) } + [Map3DGreenCommuter.formation()] }
        groups.append { Map3DTEMU1000.Unit.allCases.map { Map3DTEMU1000.model($0) } + [Map3DTEMU1000.formation()] }
        groups.append { Map3DThreeCarUrban.Unit.allCases.map { Map3DThreeCarUrban.model($0) } + [Map3DThreeCarUrban.formation()] }
        // Independent static five-section articulated LRT; no operating type binding.
        groups.append { Map3DFiveSectionLRT.Unit.allCases.map { Map3DFiveSectionLRT.model($0) } + [Map3DFiveSectionLRT.formation()] }
        groups.append { Map3DSevenSectionLRT.Unit.allCases.map { Map3DSevenSectionLRT.model($0) } + [Map3DSevenSectionLRT.formation()] }
        groups.append { Map3DFourCarMetro.Unit.allCases.map { Map3DFourCarMetro.model($0) } + [Map3DFourCarMetro.formation()] }
        groups.append { Map3DSevenCarBlue.Unit.allCases.map { Map3DSevenCarBlue.model($0) } + [Map3DSevenCarBlue.formation()] }
        groups += Map3DTrainShapeRefresh.ids.map { id in { [Map3DTrainShapeRefresh.model(id)] } }
        // Decision 575 續 (CABLEMAP): the cable car's cabins, tower, halls
        // and rope, just before the route bus, which stays last.
        groups.append { Map3DCableCar.drawn }
        // Decision 585 PR-3 (FERRY3): the two ferries and the pier, near
        // and far, after the cable car and before the route bus.
        groups.append { Map3DFerry.drawn }
        // Decision 699: the four aircraft, near and far, after the ferries
        // and before the route bus.
        groups.append { Map3DAircraft.drawn }
        // Decision 708: the coaches' liveries, near and far, and the coach
        // stop, after the aircraft and before the route bus.
        groups.append { Map3DCoaches.drawn }
        // Decision 732: Hong Kong's traffic signals, after the coaches
        // and before the route bus.
        groups.append { Map3DHongKongSignal.drawn }
        // Decision 743: Hong Kong's double-decker, minibus and taxi, after
        // its signals and before the route bus.
        groups.append { Map3DHongKongVehicles.drawn }
        // Decision 787: the close-up commuter, standing and mid-stride,
        // after them and before the route bus.
        groups.append { Map3DCommuterFigure.drawn }
        // Decision 794: the winter event's trees, near and far, and the
        // lights, after the commuter and before the route bus.
        groups.append { Map3DWinterLights.drawn }
        // Decision 831: Santa's sleigh (a stand-in until the studio's
        // REINDEER), after the winter decorations and before the route bus.
        groups.append { [SantaFlight.Model.model] }
        // Decision 838: Taiwan's SUV and yellow taxi (the saloon and the
        // van keep decision 259's places), after the sleigh and before
        // the route bus.
        groups.append { Map3DTaiwanCars.drawn }
        // Decision 840: the Santa Claus village's reindeer, standing,
        // grazing and pulling a sled, near and far, after Taiwan's cars and
        // before the route bus.
        groups.append { Map3DReindeerHerd.drawn }
        // Decision 846: the pedestrian signals with no countdown's box
        // (Hong Kong's and Finland's), after the reindeer and before the
        // route bus.
        groups.append { Map3DPedestrianSignal.plainDrawn }
        // Decision 846's later note: Finland's signals, pedestrian
        // signals, street light, bus stop and crossing sign, after them
        // and before the route bus.
        groups.append { Map3DFinlandStreet.drawn }
        // Decision 889: the yellow tit's four poses, after them and
        // before the route bus.
        groups.append { Map3DYellowTit.drawn }
        // Decision 921: Japan's traffic signals, the owner's old model,
        // after them and before the route bus.
        groups.append { Map3DJapanSignal.drawn }
        // Decision 923: Japan's utility poles (the owner's old models) and
        // pedestrian signals, after them and before the route bus.
        groups.append { Map3DJapanStreet.drawn }
        // Decision 918: the parked bicycles (the studio's, after the
        // owner's Meshy shapes), after them and before the route bus.
        groups.append { Map3DBicycle.drawn }
        // Decision 918: five more people seen close up, standing and
        // mid-stride, after them and before the route bus.
        groups.append { Map3DPedestrian.drawn }
        // Decision 941: the level crossings' boom, drawn where the trains
        // put it, after them and before the route bus.
        groups.append { Map3DCrossingGate.drawn }
        // Decision 949: the bicycle rack and shed, after the boom and
        // before the route bus.
        groups.append { Map3DBikeParking.drawn }
        // Decision 1037: the second batch of people seen close up, after
        // the bicycle parking and before the route bus.
        groups.append { Map3DPedestrian.secondDrawn }
        // Decision 1110: the registered landmarks' parts that turn, near
        // and far, after the people and before the route bus.
        groups.append { Map3DTurningRides.drawn }
        // Decision 1109: Ocean Park's cable car's cabins and towers, after
        // them and before the route bus.
        groups.append { Map3DOceanParkCableway.drawn }
        // Phase 4b: trackside rigid-body micro-animation parts (freight gantry
        // crane trolley near/far), before the route bus.
        groups.append { Map3DTracksideMicroAnim.drawn }
        // Decision 1202 (NATURE-WATERFOWL-GLB): calm-water mallard duck, mute
        // swan and juvenile swanling, before the route buses.
        groups.append { Map3DWaterfowl.drawn }
        // Decision 1203 (JP-KEI-CARS-1203): Japan's tall-box kei wagon and
        // cab-over kei truck, before the route buses.
        groups.append { Map3DJapanCars.drawn }
        // Decision 1204 (NATURE-TREES-SHRUBS-GLB): studio closed low-poly
        // species trees (6 species near/far) and shrubs (3 types near/far),
        // before the route buses.
        groups.append { Map3DNatureTrees.drawn }
        // Registered bus models (Map3DBusRegistry), placed immediately before
        // the standard route bus so it remains last.
        groups.append { Map3DBusRegistry.drawn }
        // Decision 400, 10i-6: the player's route buses, last, so no model
        // before them moves.
        groups.append { [Map3DLowFloorBus.routeModel()] }
        return groups
    }

    /// K1-1, K2-8: the static studies of trains the game draws from their
    /// sets (`set-…`) or not at all, each finished as the standard pack's
    /// models are. Only the tools and the model hashes read them.
    init(studiesBaked baked: Bool) {
        var models: [Model] = []
        // Decision 1124: the studio's five Airport MRT models, near and far.
        for unit in Map3DTaoyuanAirport.Unit.allCases {
            for far in [false, true] { if let car = Map3DTaoyuanAirport.model(unit, far: far) { models.append(car) } }
        }
        // Independent R100 liveries and the Breezy Blue coaches; decision 541
        // runs the blue ones as the BLUE set (`set-BLUE…`).
        for livery in Map3DR100.Livery.allCases {
            for far in [false, true] { models.append(Map3DR100.model(livery: livery, far: far)) }
        }
        for role in Map3DBreezyBlueCoaches.Role.allCases {
            for far in [false, true] { models.append(Map3DBreezyBlueCoaches.model(role, far: far)) }
        }
        models += [Map3DR200.model(), Map3DR200.model(far: true)]
        // Static TEMU2000 units and formation; the operating Puyuma
        // (`set-puyuma…`, decision 484) is made of the same units.
        models += Map3DTEMU2000.Unit.allCases.map { Map3DTEMU2000.model($0) }
        models += Map3DTEMU2000.Unit.allCases.map { Map3DTEMU2000.model($0, far: true) }
        models.append(Map3DTEMU2000.formation())
        // Independent PP roles, near and far. The E500-hauled display
        // assembly is exported separately; it exceeds the per-file limit.
        for far in [false, true] {
            models += Map3DPPPassenger.roles.map { Map3DPPPassenger.model($0, far: far) }
        }
        models += [Map3DE1000.model(), Map3DE1000.model(far: true)]
        // Static EMU800 roles; shared commuter operating mapping is intentionally unchanged.
        for far in [false, true] {
            for role in Map3DEMU800.Role.allCases {
                for reversed in [false, true] { models.append(Map3DEMU800.model(role, reversed: reversed, far: far)) }
            }
        }
        for fleet in Map3DTourismEMU500.Fleet.allCases {
            for far in [false,true] {
                models += Map3DTourismEMU500.order.map { Map3DTourismEMU500.model(fleet,$0,far:far) }
            }
        }
        models += Map3DEMU500.Unit.allCases.map { Map3DEMU500.model($0) }
        models.append(Map3DEMU500.formation())
        models += Map3DC341.Unit.allCases.map { Map3DC341.model($0) }
        // Independent EMU900 static roles; operating commuter contracts stay unchanged.
        for far in [false, true] {
            for role in Map3DEMU900.Role.allCases {
                for reversed in [false, true] { models.append(Map3DEMU900.model(role, reversed: reversed, far: far)) }
                if !far { for reversed in [false, true] { models.append(Map3DEMU900.model(role, reversed: reversed, light: true)) } }
            }
        }
        models += Map3DC371.Unit.allCases.map { Map3DC371.model($0) }
        models += Map3DC381.Unit.allCases.map { Map3DC381.model($0) }
        // Static 610 study; decision 461's `circular610` set draws its cars.
        for role in Map3DTaipei610.Role.allCases {
            models.append(Map3DTaipei610.model(role))
            models.append(Map3DTaipei610.model(role, far: true))
            models.append(Map3DTaipei610.model(role, light: true))
        }
        // Static Sanying study (`tools/sanying/verify.mjs` reads it);
        // decision 466's `sanying` set draws its cars.
        for unit in Map3DSanying.Unit.allCases {
            models.append(Map3DSanying.model(unit))
            models.append(Map3DSanying.model(unit, far: true))
        }
        for far in [false, true] {
            models += Map3DTaichungGreen.Role.allCases.map { Map3DTaichungGreen.model($0, far: far) }

        }
        for far in [false, true] { models += Map3DKaohsiung.Unit.allCases.map { Map3DKaohsiung.model($0, far: far) } }
        // R21 (first-batch EMD G12) is a static study, not an operating set.
        models += [Map3DG12.model(), Map3DG12.model(far: true)]
        for far in [false, true] { models += Map3DTRADiesel.Unit.allCases.compactMap { Map3DTRADiesel.model($0, far: far) } }
        for far in [false, true] {
            // Decision 1132: the studio's whole Kaohsiung light rail trains.
            models += [Map3DKaohsiungCAF.model(far: far), Map3DKaohsiungCitadis.model(far: far)].compactMap { $0 }
        }
        for far in [false, true] {
            // Decision 1122: the studio's whole New Taipei light rail trains.
            models += [Map3DAnkengLRT.model(far: far), Map3DDanhaiLRT.model(far: far)].compactMap { $0 }
        }
        for role in Map3DEMU700.Role.allCases {
            for far in [false, true] { models.append(Map3DEMU700.model(role, far: far)) }
        }
        for far in [false, true] {
            models += Map3DWenhuVAL256.Role.allCases.compactMap { Map3DWenhuVAL256.model($0, far: far) }
            models += Map3DWenhuAPM256.Role.allCases.compactMap { Map3DWenhuAPM256.model($0, far: far) }
        }
        // Decision 575: the Maokong Gondola's cabins, tower, rope and halls.
        models += Map3DCableCar.studyModels
        self.init(recipes: models, baked: baked)
    }

    init(recipes models: [Model], baked: Bool) {
        // Decision 450: their glass and stainless marked, then decision
        // 439's soft shade baked into their colour.
        if baked {
            // Decision 449: the running cars' lamps lit each frame at the
            // train's ends, and their windows' models, last.
            let lit = Map3DTrainLights.split(Map3DTrainOcclusion.baked(Map3DTrainMaterial.marked(models)), recipes: models)
            self.models = lit.models
            lights = lit.cars
            doorRigs = lit.rigs
            // Decision 806: what each running car wears in the Christmas
            // livery, from its name and its side walls.
            let finished = self.models
            let running = models.indices.filter { Map3DTrainLights.isRunning(models[$0].name) }
            let wears = Map3DParallel.map(running.count) { at in Map3DChristmasLivery.wear(of: finished[running[at]]) }
            for (at, index) in running.enumerated() { christmas[index] = wears[at] }
        } else {
            self.models = models
        }
        headSigns = Map3DHeadSign.anchors(in: models)
        paintFamilies = TrainPaintFamily.families(of: self.models)
        pedestrianModels = Set(self.models.indices.filter { Map3DPaintLUT.pedestrianModelNames.contains(self.models[$0].name) })
    }

    init(models: [Model], lights: [Int: Map3DTrainLights.Car] = [:]) {
        self.models = models
        self.lights = lights
        headSigns = Map3DHeadSign.anchors(in: models)
        paintFamilies = TrainPaintFamily.families(of: self.models)
        pedestrianModels = Set(self.models.indices.filter { Map3DPaintLUT.pedestrianModelNames.contains(self.models[$0].name) })
    }

    /// Decision 983: the paint family of the car at model `index`, `nil`
    /// for a model with only its own paint.
    public func paintFamily(of index: Int) -> TrainPaintFamily? {
        paintFamilies[index].map { TrainPaintFamily.all[$0] }
    }

    /// Whether `index` is a pedestrian model receiving garment swaps with
    /// skin/hair/shoe protection.
    public func isPedestrianModel(_ index: Int) -> Bool {
        pedestrianModels.contains(index)
    }

    /// The model called `name`'s index: the first of that name.
    /// FOLLOW-FPS-154: from a table of the names, not a search through the
    /// models: the 3D map asks it several times for every car of every
    /// train in every frame, and the search through some 1,400 names was a
    /// quarter of the main thread following a Kumamoto tram at 10× on an
    /// iPhone 17 Pro (0.6.0 (154), Time Profiler).
    public func index(of name: String) -> Int? {
        names.index(of: name, in: models)
    }

    /// ``index(of:)``'s table, made once for a list of models.
    private final class Names: @unchecked Sendable {
        private let lock = NSLock()
        private var first: [String: Int]?
        private var count = 0

        func index(of name: String, in models: [Model]) -> Int? {
            lock.lock()
            defer { lock.unlock() }
            // Made again if the list it was made from is not this one's
            // length (a pack's own initialiser may still be adding to it).
            if first == nil || count != models.count {
                var table: [String: Int] = [:]
                table.reserveCapacity(models.count)
                for (index, model) in models.enumerated() where table[model.name] == nil { table[model.name] = index }
                first = table
                count = models.count
            }
            guard let index = first?[name] else { return nil }
            // A model put in place of another under a new name in an
            // initialiser: searched as before.
            if models[index].name == name { return index }
            return models.firstIndex { $0.name == name }
        }
    }

    /// The style of each train type, by its code (`""` for a train with no
    /// type: a commuter EMU). Types with neither a style nor a set
    /// (``Map3DTrainSet``) are drawn as boxes; decision 930: the maglev,
    /// the light monorail and the monorail have sets.
    public static let styleByType: [String: String] = [
        "": "commuter", "EMU3000": "express", "HSR": "highSpeed",
        // Decision 252: the flat-fronted EMUs as commuters (decision 286:
        // and the Shan-Lan); the Chu-Kuang sets have no locomotive model
        // yet, so are boxes.
        // Decision 930: the EMU100 has its own set (``Map3DEMU100``).
        "HAIFENG": "commuter", "SHANLAN": "commuter",
        "A": "metro", "B": "metro", "C": "metro", "L": "metro", "D": "metro", "APM": "peopleMover",
    ]

    /// The cab and middle car models' indices for a train of type `code`
    /// (or a set's key, ``Map3DTrainSet/key(type:performance:)``), or `nil`
    /// when it has none.
    public func models(forType code: String) -> (head: Int, middle: Int)? {
        if let set = Map3DTrainSet.named(code).map(drawn) {
            // Decision 466: a set only ever two cars long has no middle car.
            guard let head = index(of: set.headName) else { return nil }
            return (head, index(of: set.middleName) ?? head)
        }
        guard let style = Self.styleByType[code], let head = index(of: style + "-cab"), let middle = index(of: style + "-car") else { return nil }
        return (head, middle)
    }

    /// Decision 558: `set`, or the set in its place (``Map3DTrainSet/fallback``)
    /// while the pack has no model of it.
    func drawn(_ set: Map3DTrainSet) -> Map3DTrainSet {
        guard index(of: set.headName) == nil, let fallback = set.fallback.flatMap({ Map3DTrainSet.byKey[$0] }) else { return set }
        return fallback
    }

    /// ``Map3DTrainSet/set(forKey:count:locked:)`` for this pack's
    /// ``locked``, as ``drawn(_:)``.
    func drawnSet(forKey code: String, count: Int) -> Map3DTrainSet? {
        Map3DTrainSet.set(forKey: code, count: count, locked: locked).map(drawn)
    }

    /// The model index for car `carIndex` (0-indexed) in a `count`-car train
    /// of type `code`, using the pantograph car model on cars listed in the
    /// style's `pantographCars`.
    public func modelIndex(forType code: String, carIndex: Int, count: Int) -> Int? {
        if let set = drawnSet(forKey: code, count: count) {
            return modelIndex(of: set, carIndex: carIndex, count: count)
        }
        guard let styleName = Self.styleByType[code] else { return nil }
        if carIndex == 0 || carIndex == count - 1 {
            return index(of: styleName + "-cab")
        }
        if let style = Map3DTrainStyle.all.first(where: { $0.name == styleName }),
           style.pantographCars.contains(carIndex),
           let panto = index(of: styleName + "-panto") {
            return panto
        }
        return index(of: styleName + "-car")
    }

    /// Car `carIndex` of a `count`-car train of `set`: its head, tail,
    /// pantograph or middle car, turned round in the back half when the set
    /// has such cars (``Map3DTrainSet/Cars/middleBack``).
    func modelIndex(of set: Map3DTrainSet, carIndex: Int, count: Int) -> Int? {
        if set.key == "emu3000" || set.key == "emu3000Far" {
            return index(of:Map3DEMU3000.gameName(Map3DEMU3000.unit(at:carIndex,count:count),far:set.key == "emu3000Far"))
        }
        if count == 1, let single = index(of: set.singleName) { return single }
        if carIndex == 0 { return index(of: set.headName) }
        if carIndex == count - 1 { return index(of: set.tailName) ?? index(of: set.headName) }
        let back = carIndex * 2 >= count
        if set.cycleFromFront, !set.cycle.isEmpty {
            // Decision 541: the coach roles in order from the front.
            switch set.cycle[(carIndex - 1) % set.cycle.count] {
            case .middle: return index(of: set.middleName)
            case .pantograph: return index(of: set.pantographName)
            case .centre: return index(of: set.centreName)
            case .fourth: return index(of: set.fourthName)
            case .fifth: return index(of: set.fifthName)
            case .sixth: return index(of: set.sixthName)
            }
        }
        if !set.cycle.isEmpty {
            // Decision 432: the cars between the cabs cycle, the back half
            // the front half's mirror image.
            func pick(_ name: String, _ backName: String) -> Int? { back ? index(of: backName) ?? index(of: name) : index(of: name) }
            let nearer = min(carIndex, count - 1 - carIndex) - 1
            switch set.cycle[nearer % set.cycle.count] {
            case .middle: return pick(set.middleName, set.middleBackName)
            case .pantograph: return pick(set.pantographName, set.pantographBackName)
            case .centre: return pick(set.centreName, set.centreBackName)
            case .fourth: return pick(set.fourthName, set.fourthBackName)
            // Decision 1697: no back versions; a mirrored set draws them as they are.
            case .fifth: return index(of: set.fifthName)
            case .sixth: return index(of: set.sixthName)
            }
        }
        if set.centreCars.contains(carIndex), let centre = index(of: set.centreName) { return centre }
        if set.pantographCars.contains(carIndex), let panto = index(of: set.pantographName) {
            return back ? index(of: set.pantographBackName) ?? panto : panto
        }
        return back ? index(of: set.middleBackName) ?? index(of: set.middleName) : index(of: set.middleName)
    }

    /// Decision 408: the model drawn for `model` (a car of a `count`-car
    /// train of type `code`) farther than ``Map3DTrainSet/reach(of:)``, the
    /// same car of its set's ``Map3DTrainSet/far`` set; `nil` when there
    /// is none (a box is drawn).
    public func farModel(of model: Int, forType code: String, count: Int) -> Int? {
        guard models.indices.contains(model), let set = drawnSet(forKey: code, count: count),
              let far = set.far.flatMap({ Map3DTrainSet.byKey[$0] }) else { return nil }
        // Decision 539: or the head it borrows (``Map3DTrainSet/headOf``).
        guard let unit = set.unit(of: models[model].name) else { return nil }
        return index(of: far.unitName(unit))
    }

    /// Decision 408: the model a car of `code` is drawn with `distance`
    /// metres from the eye, its own model `near`: that within its set's
    /// ``Map3DTrainSet/reach(of:)``, its far set's car beyond it, and none
    /// (a box) past ``Map3DTrains/modelReach``. Decision 417: those
    /// distances times `reach` (``Map3DLoadStep/reach(on:)``: farther on
    /// a stronger device, nearer under load); a car with no far set keeps
    /// its own model as far as before, never farther.
    public func model(_ near: Int, forType code: String, count: Int, at distance: Float, reach scale: Map3DModelReach = .standard) -> Int? {
        // Decision 461: the unlocked L uses the four-car metro's reach.
        // Decision 1335: an untyped commuter's set depends on car count.
        let selected = code.isEmpty ? drawnSet(forKey: code, count: count)?.key : Map3DTrainSet.packByType[code]
        let reach = Map3DTrainSet.reach(of: selected.flatMap { locked.contains($0) ? nil : $0 } ?? code)
        let far = farModel(of: near, forType: code, count: count)
        guard distance < Map3DTrains.modelReach * (far == nil ? min(scale.box, 1) : scale.box) else { return nil }
        if distance < reach * (far == nil ? min(scale.farModel, 1) : scale.farModel) { return near }
        if let far { return far }
        return distance < reach ? near : nil
    }

    /// Decision 399: a car drawn at its own length, metres, and how far
    /// behind it the next car is.
    public struct LaidCar: Equatable, Sendable {
        public let model: Int
        public let length: Float
        public let gap: Float
    }

    /// Decision 399: the cars of a `count`-car train of type `code` whose
    /// set is drawn at its models' own lengths
    /// (``Map3DTrainSet/ownLengths``), front to back: a steam locomotive,
    /// its tender and its coaches, or the set's cab units with their
    /// middle units between (as many as its fixed formation has); `nil`
    /// for a train drawn 20 m a car.
    public func layout(forType code: String, count: Int) -> [LaidCar]? {
        guard let set = drawnSet(forKey: code, count: count), set.ownLengths,
              let head = index(of: set.headName) else { return nil }
        // Decision 466: a set only ever two cars long has no middle car.
        let middle = index(of: set.middleName) ?? head
        let tail = index(of: set.tailName) ?? middle
        var cars: [(model: Int, gap: Float)]
        if let tender = index(of: set.tenderName) {
            // The locomotive is the train's first car; its coaches the rest.
            cars = [(head, 0), (tender, Map3DTrains.carGap)]
                + (1..<max(count, 1)).map { ($0 == count - 1 ? tail : middle, Map3DTrains.carGap) }
        } else {
            // Decision 408: and its pantograph cars.
            let units = max(set.fixedCars ?? count, 1)
            cars = (0..<units).map { (modelIndex(of: set, carIndex: $0, count: units) ?? middle, 0) }
        }
        return cars.enumerated().map { index, car in
            LaidCar(model: car.model, length: models[car.model].length, gap: index < cars.count - 1 ? car.gap : 0)
        }
    }

    /// CAR-GAP (decision 399, later): whether the cars of a `count`-car
    /// train of type `code` drawn with this pack's models are laid end to
    /// end (``Map3DTrainSet/touching``), not ``Map3DTrains/carGap`` apart.
    public func touches(forType code: String, count: Int) -> Bool {
        drawnSet(forKey: code, count: count)?.touching ?? false
    }

    /// Whether car `carIndex` of a `count`-car train of type `code` is the
    /// head car's model turned round: the last car, unless the set has a
    /// tail of its own or the train is one car.
    public func isTurned(forType code: String, carIndex: Int, count: Int) -> Bool {
        guard count > 1, carIndex == count - 1 else { return false }
        if let set = drawnSet(forKey: code, count: count) { return index(of: set.tailName) == nil }
        return true
    }
}

/// How one kind of train looks (decision 230): its section, its nose and
/// its livery. Heights are shares of the section (0 the skirt's hem, 1 the
/// roof), as `trains.js`'s liveries are.
public struct Map3DTrainStyle: Sendable {
    public enum DoorLayout: Sendable {
        case even
        case carEnds
    }

    public enum RoofKind: Sendable {
        case airConditioners
        case cableShrouds
    }

    public let name: String
    /// The car's length as drawn, metres (``TrainCars/drawnCarLength`` less
    /// the gap between cars).
    public var length: Float = 19.4
    public var halfWidth: Float
    /// The section's bottom and top above the rail.
    public var floor: Float
    public var roof: Float
    /// The cab car's nose: its length, how far its top drops and its bottom
    /// lifts, how much it narrows, how much its tip rounds over.
    public var nose: Float
    public var drop: Float
    public var lift: Float = 0.05
    public var tuck: Float
    public var cap: Float
    /// The nose's shoulder wing bulge and cockpit canopy ridge (the N700ST
    /// "Dual Supreme Wing" and raised canopy fairing), and how far the side
    /// stripes dive toward the nose tip.
    public var wing: Float = 0
    public var shoulder: Float = 0.66
    public var canopy: Float = 0
    public var dive: Float = 0
    /// The body's colour, the skirt's and how high the skirt reaches.
    public var body: UInt32 = Map3DColor.rgb(0xF2F3F1)
    public var skirt: UInt32 = Map3DColor.rgb(0x9AA0A4)
    public var skirtTop: Float = 0.14
    /// The band in the line's colour, and a thin dark line, if any.
    public var band: ClosedRange<Float>
    public var line: ClosedRange<Float>?
    public var lineColour: UInt32 = Map3DTrainStyle.darkLine
    /// The windows: their heights, the distance between their middles and
    /// their width, in metres.
    public var windows: ClosedRange<Float>
    public var windowPitch: Float
    public var windowWidth: Float
    /// Doors on each side, how they are arranged along the car, whether each
    /// door carries a window pane, and their width.
    public var doors: Int
    public var doorWidth: Float = 1.3
    public var doorLayout: DoorLayout = .even
    public var doorWindows: Bool = false
    /// Roof equipment layout and which 0-indexed cars in a formation carry a
    /// pantograph fairing (Car 4 and Car 9 -> `[3, 8]` on a 12-car high-speed set).
    public var roofKind: RoofKind = .airConditioners
    public var pantographCars: Set<Int> = []
    /// The windscreen: where it starts and stops along the nose (0 at the
    /// body, 1 at the tip), how high it reaches down, and what share of the
    /// width it spans.
    public var screenFrom: Float
    public var screenTo: Float = 0.92
    public var screenDown: Float
    public var screenAcross: Float = 1.0
    /// Decision 408: the doors' middles along the car, metres from its
    /// middle, when they stand where its own drawings put them rather than
    /// as ``doors`` and ``doorLayout`` space them.
    public var doorsAt: [Float]? = nil
    /// Decision 408: where along the nose (0 at the body, 1 at the tip)
    /// the shoulder headlamps stand, and at what share of the height.
    public var lampSpan: ClosedRange<Float> = 0.50...0.64
    public var lampShare: Float = 0.50
    /// Decision 410: the section's superellipse, how square its sides and
    /// its top are (1 an ellipse, smaller squarer; ``Map3DTrainShell``).
    public var sideRound: Float = 0.25
    public var topRound: Float = 0.42
    /// Decision 410: the gauge its bogies' wheels stand on, metres, and
    /// whether a side skirt hangs over its underframe.
    public var gauge: Float = 1.067
    public var skirtCover = false
    /// Decision 410: its nose's measured shape, if not the one its length
    /// gives (``NoseShape``).
    var noseShapeOverride: NoseShape? = nil

    /// Decision 410: its nose's shape: flat under 1.5 m, rounded under
    /// 2.5 m, sloping under 6 m, longer a high-speed nose.
    var noseShape: NoseShape {
        noseShapeOverride ?? (nose < 1.5 ? .flat : nose < 2.5 ? .rounded : nose < 6 ? .sloped : .long)
    }

    static let glass = Map3DColor.rgb(0x26313D)
    static let doorColour = Map3DColor.rgb(0x5D6670)
    static let darkLine = Map3DColor.rgb(0x2A3340)
    static let navyLine = Map3DColor.rgb(0x2B3356)
    static let roofColour = Map3DColor.rgb(0xC5C9CD)
    static let under = Map3DColor.rgb(0x474B51)
    static let lampHousing = Map3DColor.rgb(0x49505A)
    static let headlamp = Map3DColor.rgb(0xFFF4D6)

    /// The styles, from what the reference's trains measure and this
    /// project's own city view (`trains.js` `EMU3000_STOCK`, `HSR_STOCK`).
    public static let all: [Map3DTrainStyle] = [
        // A TRA commuter EMU: a short, upright cab; three doors a side.
        Map3DTrainStyle(name: "commuter", halfWidth: 1.45, floor: 0.6, roof: 3.7, nose: 1.4, drop: 0.35, tuck: 0.06, cap: 0.22,
                        band: 0.33...0.40, line: nil, windows: 0.46...0.80, windowPitch: 1.9, windowWidth: 1.4, doors: 3,
                        screenFrom: 0.0, screenDown: 0.47),
        // The EMU3000 (trains.js EMU3000_STOCK): a long sloping nose, white,
        // a thin dark line under the windows; one door a side at the end.
        Map3DTrainStyle(name: "express", halfWidth: 1.455, floor: 0.53, roof: 3.49, nose: 5.4, drop: 1.15, lift: 0.18, tuck: 0.3, cap: 0.46,
                        band: 0.40...0.44, line: 0.70...0.726, windows: 0.47...0.70, windowPitch: 1.35, windowWidth: 0.7, doors: 1,
                        doorWidth: 1.0, screenFrom: 0.15, screenDown: 0.62, sideRound: 0.34, topRound: 0.5),
        // High speed (trains.js HSR_STOCK, THSR N700ST / 700T): a 9 m
        // Dual Supreme Wing duck-bill nose, raised cockpit canopy, tall
        // warm-grey skirt, orange and navy bands sweeping down the nose,
        // shoulder headlamps, plug doors at the car ends, and pantograph
        // fairings on Car 4 and Car 9 (0-indexed 3 and 8).
        Map3DTrainStyle(name: "highSpeed", halfWidth: 1.45, floor: 0.62, roof: 3.75, nose: 9, drop: 1.78, lift: 0.1, tuck: 0.34, cap: 0.56,
                        wing: 0.06, shoulder: 0.64, canopy: 0.24, dive: 0.24,
                        body: Map3DColor.rgb(0xF6F6F4), skirt: Map3DColor.rgb(0x8F959B), skirtTop: 0.28,
                        band: 0.38...0.50, line: 0.50...0.566, lineColour: navyLine,
                        windows: 0.58...0.76, windowPitch: 1.0, windowWidth: 0.5, doors: 2,
                        doorWidth: 0.85, doorLayout: .carEnds, doorWindows: true,
                        roofKind: .cableShrouds, pantographCars: [3, 8],
                        screenFrom: 0.12, screenTo: 0.42, screenDown: 0.68, screenAcross: 0.64,
                        sideRound: 0.58, topRound: 0.65, gauge: 1.435, skirtCover: true),
        // A metro car: wider, a flat front, four doors a side.
        Map3DTrainStyle(name: "metro", halfWidth: 1.55, floor: 0.55, roof: 3.6, nose: 1.0, drop: 0.22, tuck: 0.04, cap: 0.2,
                        band: 0.34...0.41, line: nil, windows: 0.45...0.82, windowPitch: 1.9, windowWidth: 1.3, doors: 4,
                        screenFrom: 0.0, screenDown: 0.45, gauge: 1.435),
        // A people mover (the Wenhu Line's size): small and rounded.
        Map3DTrainStyle(name: "peopleMover", length: 13, halfWidth: 1.3, floor: 0.7, roof: 3.3, nose: 1.8, drop: 0.55, tuck: 0.1, cap: 0.35,
                        band: 0.28...0.35, line: nil, windows: 0.40...0.80, windowPitch: 2.0, windowWidth: 1.6, doors: 2,
                        screenFrom: 0.0, screenDown: 0.40, sideRound: 0.42, topRound: 0.55),
    ]
}

/// Builds one car of a style (decision 230). Works in a frame with y up
/// (x the front, z the right), so ``Map3DMesh``'s boxes stand the right way,
/// and turns the result into the model's frame (z up, y the left) at the end.
struct Map3DTrainBuilder {
    let style: Map3DTrainStyle
    let cab: Bool
    let pantograph: Bool
    static let ringPoints = 20

    private var mesh = Map3DMesh()

    init(style: Map3DTrainStyle, cab: Bool, pantograph: Bool = false) {
        self.style = style
        self.cab = cab
        self.pantograph = pantograph
    }

    // MARK: The shell

    static func ease(_ x: Float) -> Float {
        let v = min(1, max(0, x))
        return v * v * (3 - 2 * v)
    }

    /// `trains.js` `shellRing`: the section at `along` metres, `t` along the
    /// nose (0 at the body, 1 at the tip). Each point with its height's
    /// share of the section, for the livery. On a high-speed cab nose, the
    /// centre crown rises into the cockpit canopy dome before dropping across
    /// the windscreen, while the outer shoulders carry the N700 Dual Supreme
    /// Wing ridges.
    func ring(at along: Float, t: Float) -> [(point: Map3DPoint, share: Float)] {
        let halfWidth = style.halfWidth * (1 - style.tuck * Self.ease((t - 0.45) / 0.55))
        let top = style.roof - style.drop * Self.ease(t), bottom = style.floor + style.lift * Self.ease((t - 0.6) / 0.4)
        let cap = 1 - style.cap * Self.ease((t - 0.88) / 0.12)
        let middle = (top + bottom) / 2, half = (top - bottom) / 2 * cap
        let low = 2 / (8.5 - 5.6 * Self.ease(t)), up = 2 / (4.6 - 2.3 * Self.ease(t))
        return (0..<Self.ringPoints).map { k in
            let a = -Float.pi / 2 + 2 * Float.pi * Float(k) / Float(Self.ringPoints)
            let c = cosf(a), s = sinf(a)
            var y = middle + (s < 0 ? -1 : 1) * powf(abs(s), s < 0 ? low : up) * half
            let sectionShare = (y - bottom) / max(0.01, top - bottom)
            if t > 0, s > 0, style.canopy > 0 || style.wing > 0 {
                let dome = style.canopy * sinf(Float.pi * min(1, t / 0.50)) * expf(-powf(c / 0.48, 2)) * s
                let cheek = style.wing * 1.4 * 4 * t * (1 - t) * expf(-powf((abs(c) - 0.76) / 0.20, 2)) * s
                y = min(style.roof, y + (dome + cheek) * cap)
            }
            let d = (sectionShare - style.shoulder) / 0.14
            let wingBulge = t > 0 && style.wing > 0 ? style.wing * 4 * t * (1 - t) * expf(-d * d) : 0
            let across = (c < 0 ? -1 : 1) * min(style.halfWidth, (powf(abs(c), low) * halfWidth + wingBulge) * cap)
            let share = min(1, max(0, (y - style.floor) / (style.roof - style.floor)))
            return (Map3DPoint(along, y, across), share)
        }
    }

    /// The paint of the shell at `share` of the height, `t` along the nose,
    /// and `across` metres from the centre line.
    func paint(share: Float, t: Float, across: Float = 0, front: Bool) -> UInt32 {
        if share < style.skirtTop { return style.skirt }
        // The windscreen: the cockpit canopy's upper-central window between
        // screenFrom and screenTo, or on a flat front, its face above screenDown.
        let inScreenSpan = t > style.screenFrom && t < style.screenTo && share > style.screenDown
            && abs(across) <= style.halfWidth * style.screenAcross
        let inFlatFront = front && style.nose < 2 && share > style.screenDown && share < 0.92
        if cab, inScreenSpan || inFlatFront {
            return Map3DTrainStyle.glass
        }
        // The roof's colour over the top: on a diving high-speed nose only
        // back of the nose (t == 0), so its body colour sweeps to the tip;
        // on every other cab along the nose too, as before #752.
        if share > 0.9, t == 0 || style.dive == 0 { return Map3DTrainStyle.roofColour }
        return style.body
    }

    /// The line's colour stands in for this: alpha 0 (``Map3DModelPack``).
    static let lineColour: UInt32 = Map3DColor.rgb(0x2F6DB5) & 0x00FF_FFFF

    mutating func addShell() {
        let half = style.length / 2
        let nose = cab ? style.nose : 0
        var rings: [(along: Float, t: Float)] = [(-half, 0)]
        if nose > 0 {
            let steps = max(3, Int((nose / 0.6).rounded()))
            rings.append((half - nose, 0))
            for i in 1...steps { rings.append((half - nose + nose * Float(i) / Float(steps), Float(i) / Float(steps))) }
        } else {
            rings.append((half, 0))
        }
        let sections = rings.map { ring(at: $0.along, t: $0.t) }
        let topIndex = Self.ringPoints / 2
        for i in 0..<(sections.count - 1) {
            let midY = (sections[i][0].point.y + sections[i][topIndex].point.y
                + sections[i + 1][0].point.y + sections[i + 1][topIndex].point.y) / 4
            let centre = Map3DPoint((rings[i].along + rings[i + 1].along) / 2, midY, 0)
            for k in 0..<Self.ringPoints {
                let j = (k + 1) % Self.ringPoints
                let a = sections[i][k], b = sections[i][j], c = sections[i + 1][j], d = sections[i + 1][k]
                let t0 = rings[i].t, t1 = rings[i + 1].t
                let corners = [(a, t0), (b, t0), (c, t1), (d, t1)].map {
                    ($0.0.point, paint(share: $0.0.share, t: $0.1, across: $0.0.point.z, front: false))
                }
                addTriangle(corners[0], corners[1], corners[2], outFrom: centre)
                addTriangle(corners[0], corners[2], corners[3], outFrom: centre)
            }
        }
        // The two ends: the back flat, the front its nose's tip or flat face.
        for (index, front) in [(0, false), (sections.count - 1, true)] {
            let section = sections[index]
            let middle = section.reduce(Map3DPoint.zero) { $0 + $1.point * (1 / Float(Self.ringPoints)) }
            let share: Float = front && cab && style.nose > 2 ? 0.5 : section.reduce(Float(0)) { $0 + $1.share } / Float(Self.ringPoints)
            let t = rings[index].t
            let centreColour = paint(share: share, t: t, across: 0, front: front && cab)
            let outside = middle + Map3DPoint(front ? -1 : 1, 0, 0)
            for k in 0..<Self.ringPoints {
                let j = (k + 1) % Self.ringPoints
                addTriangle((middle, centreColour),
                            (section[k].point, paint(share: section[k].share, t: t, across: section[k].point.z, front: front && cab)),
                            (section[j].point, paint(share: section[j].share, t: t, across: section[j].point.z, front: front && cab)),
                            outFrom: outside)
            }
        }
    }

    /// A triangle facing away from `inside`.
    mutating func addTriangle(_ a: (Map3DPoint, UInt32), _ b: (Map3DPoint, UInt32), _ c: (Map3DPoint, UInt32), outFrom inside: Map3DPoint) {
        guard let normal = (b.0 - a.0).cross(c.0 - a.0).normalized else { return }
        let middle = (a.0 + b.0 + c.0) * (1 / 3)
        let corners = normal.dot(middle - inside) >= 0 ? [a, b, c] : [a, c, b]
        let facing = normal.dot(middle - inside) >= 0 ? normal : -normal
        mesh.appendTriangle(corners.map { Map3DVertex($0.0, normal: facing, color: $0.1) })
    }

    // MARK: Windows, doors, bands

    /// Interpolates both vertical height `y` and lateral flank position `z` on
    /// the ring polygon at `share` (`0...1`), so panels and nose stripes follow
    /// the exact cross-section facet without cutting through it.
    func flank(at share: Float, along: Float = 0, t: Float = 0) -> (y: Float, z: Float) {
        let section = ring(at: along, t: t).filter { $0.point.z > 0 }.sorted { $0.share < $1.share }
        guard let above = section.firstIndex(where: { $0.share >= share }), above > 0 else {
            if let first = section.first, share <= first.share { return (first.point.y, first.point.z) }
            if let last = section.last { return (last.point.y, last.point.z) }
            return (height(at: share), style.halfWidth)
        }
        let a = section[above - 1], b = section[above]
        let s = b.share > a.share ? (share - a.share) / (b.share - a.share) : 0
        return (a.point.y + (b.point.y - a.point.y) * s, a.point.z + (b.point.z - a.point.z) * s)
    }

    func side(at share: Float, along: Float = 0, t: Float = 0) -> Float {
        flank(at: share, along: along, t: t).z
    }

    func height(at share: Float) -> Float { style.floor + share * (style.roof - style.floor) }

    /// A panel on both sides from `along0` to `along1`, between two
    /// heights' shares, standing `proud` metres off the body; in three
    /// pieces up the side, so it follows where the side curves in.
    mutating func addPanels(along along0: Float, to along1: Float, shares: ClosedRange<Float>, proud: Float, colour: UInt32) {
        guard along1 > along0 else { return }
        let steps = 3
        let cuts = (0...steps).map { shares.lowerBound + (shares.upperBound - shares.lowerBound) * Float($0) / Float(steps) }
        for sign: Float in [-1, 1] {
            for piece in 0..<steps {
                let low = height(at: cuts[piece]), high = height(at: cuts[piece + 1])
                let outLow = side(at: cuts[piece]) + proud, outHigh = side(at: cuts[piece + 1]) + proud
                let a = Map3DPoint(along0, low, sign * outLow), b = Map3DPoint(along1, low, sign * outLow)
                let c = Map3DPoint(along1, high, sign * outHigh), d = Map3DPoint(along0, high, sign * outHigh)
                let inside = Map3DPoint((along0 + along1) / 2, (low + high) / 2, 0)
                addTriangle((a, colour), (b, colour), (c, colour), outFrom: inside)
                addTriangle((a, colour), (c, colour), (d, colour), outFrom: inside)
            }
        }
    }

    /// Sweeps a side stripe forward from `along0` onto the cab nose up to
    /// `along1`, following the nose rings and dropping by `dive * ease(t)`.
    mutating func addNoseStripe(from along0: Float, to along1: Float, shares: ClosedRange<Float>, dive: Float, proud: Float, colour: UInt32) {
        guard along1 > along0, style.nose > 0 else { return }
        let noseStart = style.length / 2 - style.nose
        let steps = 8
        for step in 0..<steps {
            let u0 = Float(step) / Float(steps), u1 = Float(step + 1) / Float(steps)
            let x0 = along0 + (along1 - along0) * u0, x1 = along0 + (along1 - along0) * u1
            let t0 = min(1, max(0, (x0 - noseStart) / style.nose)), t1 = min(1, max(0, (x1 - noseStart) / style.nose))
            let drop0 = dive * Self.ease(t0), drop1 = dive * Self.ease(t1)
            let low0 = shares.lowerBound - drop0, high0 = shares.upperBound - drop0
            let low1 = shares.lowerBound - drop1, high1 = shares.upperBound - drop1
            let pLow0 = flank(at: low0, along: x0, t: t0), pHigh0 = flank(at: high0, along: x0, t: t0)
            let pLow1 = flank(at: low1, along: x1, t: t1), pHigh1 = flank(at: high1, along: x1, t: t1)
            for sign: Float in [-1, 1] {
                let a = Map3DPoint(x0, pLow0.y + proud * 0.25, sign * (pLow0.z + proud))
                let b = Map3DPoint(x1, pLow1.y + proud * 0.25, sign * (pLow1.z + proud))
                let c = Map3DPoint(x1, pHigh1.y + proud * 0.25, sign * (pHigh1.z + proud))
                let d = Map3DPoint(x0, pHigh0.y + proud * 0.25, sign * (pHigh0.z + proud))
                let inside = Map3DPoint((x0 + x1) / 2, (pLow0.y + pHigh1.y) / 2, 0)
                addTriangle((a, colour), (b, colour), (c, colour), outFrom: inside)
                addTriangle((a, colour), (c, colour), (d, colour), outFrom: inside)
            }
        }
    }

    /// Adds the N700ST shoulder headlamp housings and glowing LED lenses along
    /// the lower outer Dual Supreme Wing ridges, just above the diving navy band.
    mutating func addNoseHeadlamps() {
        guard cab, style.dive > 0 else { return }
        let noseStart = style.length / 2 - style.nose
        let x0 = noseStart + style.nose * style.lampSpan.lowerBound, x1 = noseStart + style.nose * style.lampSpan.upperBound
        let share = style.lampShare
        addNoseStripe(from: x0, to: x1, shares: share - 0.04...share + 0.04, dive: 0.08, proud: 0.022, colour: Map3DTrainStyle.lampHousing)
        let glowStart = mesh.vertices.count
        addNoseStripe(from: x0 + 0.14, to: x1 - 0.10, shares: share - 0.025...share + 0.025, dive: 0.08, proud: 0.028,
                      colour: Map3DTrainStyle.headlamp)
        mesh.makeGlowing(from: glowStart)
    }

    mutating func addLivery() {
        let half = style.length / 2
        let back = -half + 0.5, front = half - (cab ? style.nose : 0) - 0.3
        guard front > back else { return }
        // The band in the line's colour, and the dark line, the whole body
        // long; on a high-speed cab nose they sweep and dive along the nose too.
        addPanels(along: back, to: front, shares: style.band, proud: 0.01, colour: Self.lineColour)
        if let line = style.line { addPanels(along: back, to: front, shares: line, proud: 0.012, colour: style.lineColour) }
        if cab, style.dive > 0 {
            let noseEnd = half - style.nose * 0.14
            addNoseStripe(from: front, to: noseEnd, shares: style.band, dive: style.dive, proud: 0.011, colour: Self.lineColour)
            if let line = style.line {
                addNoseStripe(from: front, to: noseEnd, shares: line, dive: style.dive, proud: 0.013, colour: style.lineColour)
            }
            addNoseHeadlamps()
        }
        // Doors: on a long-nosed cab car, one less door stands behind the nose;
        // on a car-end plug-door layout, the two doors sit near the ends.
        let count = cab && style.nose > 4 ? max(1, style.doors - 1) : max(1, style.doors)
        let span = front - back
        let doorCentres: [Float]
        if let at = style.doorsAt {
            doorCentres = at
        } else if count == 1 {
            doorCentres = [cab ? back + style.doorWidth : front - style.doorWidth]
        } else if style.doorLayout == .carEnds && count == 2 {
            doorCentres = [back + style.doorWidth * 1.1, front - style.doorWidth * 1.1]
        } else {
            doorCentres = (0..<count).map { back + span * (Float($0) + 0.5) / Float(count) }
        }
        for centre in doorCentres {
            addPanels(along: centre - style.doorWidth / 2, to: centre + style.doorWidth / 2,
                      shares: style.skirtTop...style.windows.upperBound, proud: 0.025, colour: Map3DTrainStyle.doorColour)
            if style.doorWindows {
                addPanels(along: centre - style.doorWidth * 0.24, to: centre + style.doorWidth * 0.24,
                          shares: style.windows, proud: 0.028, colour: Map3DTrainStyle.glass)
            }
        }
        // Windows at their pitch, clear of the doors.
        var at = back + style.windowPitch / 2
        while at + style.windowWidth / 2 < front {
            let from = at - style.windowWidth / 2, to = at + style.windowWidth / 2
            if !doorCentres.contains(where: { abs($0 - at) < (style.doorWidth + style.windowWidth) / 2 + 0.15 }) {
                addPanels(along: from, to: to, shares: style.windows, proud: 0.02, colour: Map3DTrainStyle.glass)
            }
            at += style.windowPitch
        }
    }

    // MARK: Under and on top

    mutating func addKit() {
        let half = style.length / 2
        let back = -half + 1.2, front = half - (cab ? style.nose : 0) + (cab && style.nose > 2 ? 1.4 : -1.2)
        let length = front - back, middle = (back + front) / 2
        let forward = Map3DPoint(1, 0, 0)
        // The underframe and two bogies.
        mesh.addBox(base: Map3DPoint(middle, 0.2, 0), forward: forward, length: length, width: style.halfWidth * 1.5, height: max(0.2, style.floor - 0.2),
                    top: Map3DTrainStyle.under, side: Map3DTrainStyle.under)
        for z in [back + 2.4, front - 2.4] where length > 6 {
            mesh.addBox(base: Map3DPoint(z, 0, 0), forward: forward, length: 2.8, width: style.halfWidth * 1.45, height: 0.75,
                        top: Map3DTrainStyle.under, side: Map3DTrainStyle.under)
        }
        if style.roofKind == .cableShrouds {
            // Shinkansen roof: smooth continuous cable shrouds along the crown
            // stopping clear of the cab nose, and a low-profile aerodynamic
            // pantograph fairing only on the cars that carry one.
            let runTo = cab ? half - style.nose - 0.6 : front - 0.6
            let runFrom = back + 0.6
            let runLength = max(2.4, runTo - runFrom), runMid = (runFrom + runTo) / 2
            let shroudSide = Map3DColor.shaded(style.body, 0.94)
            for lateral: Float in [-0.72, 0.72] {
                mesh.addBox(base: Map3DPoint(runMid, style.roof - 0.02, lateral), forward: forward,
                            length: runLength, width: 0.26, height: 0.26, top: style.body, side: shroudSide)
            }
            if pantograph {
                mesh.addBox(base: Map3DPoint(runMid, style.roof - 0.02, 0), forward: forward,
                            length: min(2.8, runLength * 0.6), width: style.halfWidth * 1.12, height: 0.3,
                            top: Map3DTrainStyle.roofColour, side: Map3DColor.shaded(Map3DTrainStyle.roofColour, 0.92))
            }
            return
        }
        // The air-conditioning boxes along the roof.
        let units = max(1, Int((length - 1.2) / 4.5))
        for i in 0..<units {
            let z = back + 0.6 + (length - 1.2) * (Float(i) + 0.5) / Float(units)
            mesh.addBox(base: Map3DPoint(z, style.roof - 0.02, 0), forward: forward, length: 2.2, width: style.halfWidth * 1.25, height: 0.3,
                        top: Map3DTrainStyle.roofColour, side: Map3DColor.shaded(Map3DTrainStyle.roofColour, 0.92))
        }
    }

    // MARK: The model

    func model(named name: String) -> Map3DModelPack.Model {
        var builder = self
        builder.addShell()
        builder.addLivery()
        builder.addKit()
        // Into the model's frame: x stays the front, the left is −z, up is y;
        // three vertices to a triangle, each with the triangle's normal.
        return Map3DModelPack.Model.flat(named: name, from: builder.mesh)
    }
}

/// One car drawn with a model (decision 230): which model, where it stands
/// and the line's colour for its stripes. Laid out as Metal reads it: a
/// 4 × 4 matrix (model space to the scene), then the stripe colour as four
/// floats: 80 bytes.
public struct Map3DInstance: Sendable {
    public let model: Int
    /// Column by column.
    public private(set) var transform: [Float]
    public let stripe: (Float, Float, Float)
    /// Decision 429: a signal's junction's offset (``Map3DSignalTiming``),
    /// for the renderer to draw its light; 0 for any other. Not read by
    /// the shader.
    public var group = 0
    /// Decision 721: 1 for a train's car, which the night does not dim
    /// (``Map3DNight``); 0 for anything else.
    public var lit: Float = 0
    /// Decision 2173: the event livery it wears, drawn with its model's
    /// dressed vertices (``Map3DModelPack/christmas``). Not read by the
    /// shader.
    public var livery = Map3DCarLivery.own
    /// Decision 795: whether that is the Christmas livery.
    public var christmas: Bool {
        get { livery == .christmas }
        set { livery = newValue ? .christmas : .own }
    }
    /// Decision 983: the paint the player chose for its line
    /// (``TrainPaintFamily/paint(slot:)`` of ``Map3DModelPack/paintFamily(of:)``),
    /// or a pedestrian's garment variation slot (``Map3DPedestrian/outfitSlot(pick:)``);
    /// `0` for the model's own.
    public var paint: UInt8 = 0
    /// Decision 1214 (PR 2A): per-instance GPU material flags packed into
    /// ``Map3DPackedInstance/flags`` bits `16...19` (e.g. pedestrian skin/hair protection).
    public var materialFlags: Map3DPackedInstance.MaterialFlags = []
    /// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): per-car tunnel immersion
    /// factor (0 in open air, 1 deep in a tunnel, smoothly ramped across
    /// portal boundaries) consumed by ``Map3DTrainLights`` to illuminate cars
    /// sequentially even in daytime. Not read by the shader.
    public var tunnelImmersion: Float = 0
    /// Decision 1325: CPU draw selection only. No new shader fields.
    public var doorOpening: Float = 0
    public var doorSides: Map3DTrainDoors.Sides = []
    var doorLight: UInt32 = 0

    /// Decision 2061: moves it down by `depth` metres.
    mutating func lower(by depth: Float) { transform[13] -= depth }

    /// The 20 floats the shader reads: the last 1, plus ``lit``.
    public var floats: [Float] {
        transform + [stripe.0, stripe.1, stripe.2, 1 + lit]
    }

    /// Track 4a packed GPU instance (56 bytes, down from 80 bytes, -30%).
    public var packed: Map3DPackedInstance {
        Map3DPackedInstance(self)
    }

    /// The box in scene space round its model of `pack` as placed, or
    /// `nil` for a model `pack` does not have.
    func bounds(in pack: Map3DModelPack) -> (min: Map3DPoint, max: Map3DPoint)? {
        guard pack.models.indices.contains(model) else { return nil }
        return bounds(minimum: pack.models[model].minimum, maximum: pack.models[model].maximum)
    }

    /// Decision 820: the same box, from ``Map3DModelCatalog``.
    func bounds(from catalog: Map3DModelCatalog) -> (min: Map3DPoint, max: Map3DPoint)? {
        guard catalog.names.indices.contains(model) else { return nil }
        return bounds(minimum: catalog.minimum[model], maximum: catalog.maximum[model])
    }

    private func bounds(minimum: Map3DPoint, maximum: Map3DPoint) -> (min: Map3DPoint, max: Map3DPoint)? {
        guard transform.count == 16 else { return nil }
        let shape = (minimum: minimum, maximum: maximum), t = transform
        var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
        for x in [shape.minimum.x, shape.maximum.x] {
            for y in [shape.minimum.y, shape.maximum.y] {
                for z in [shape.minimum.z, shape.maximum.z] {
                    let p = Map3DPoint(t[0] * x + t[4] * y + t[8] * z + t[12], t[1] * x + t[5] * y + t[9] * z + t[13], t[2] * x + t[6] * y + t[10] * z + t[14])
                    low = Map3DPoint(min(low.x, p.x), min(low.y, p.y), min(low.z, p.z))
                    high = Map3DPoint(max(high.x, p.x), max(high.y, p.y), max(high.z, p.z))
                }
            }
        }
        return (low, high)
    }
}

/// Decision 2173: the livery an event puts over a car's own paint.
public enum Map3DCarLivery: UInt8, Hashable, Sendable {
    case own
    /// ``Map3DChristmasLivery``.
    case christmas
    /// ``Map3DOpeningLivery``.
    case opening
}

/// Draw-call batch for instanced cars/models grouped by `(model, livery)`
/// so custom `TrainPaint` variations merge into 1 Draw Call per model.
public struct Map3DInstanceBatch: Equatable, Sendable {
    public let model: Int
    public let livery: Map3DCarLivery
    public let first: Int
    public let count: Int
}

extension Map3DInstance {
    /// Sorts instanced models by `(model, livery)` without splitting on
    /// `paint`, because `TrainPaint` swaps run per instance on the GPU.
    public static func sortedByModelAndLivery(_ instances: [Map3DInstance]) -> [Map3DInstance] {
        instances.sorted {
            $0.model != $1.model ? $0.model < $1.model : $0.livery.rawValue < $1.livery.rawValue
        }
    }

    /// Groups pre-sorted instances into Draw Call batches by `(model, livery)`.
    public static func carDrawBatches(inSorted sorted: [Map3DInstance]) -> [Map3DInstanceBatch] {
        var batches: [Map3DInstanceBatch] = []
        var first = 0
        while first < sorted.count {
            let model = sorted[first].model
            let livery = sorted[first].livery
            var last = first
            while last + 1 < sorted.count, sorted[last + 1].model == model, sorted[last + 1].livery == livery {
                last += 1
            }
            batches.append(Map3DInstanceBatch(model: model, livery: livery, first: first, count: last - first + 1))
            first = last + 1
        }
        return batches
    }
}

/// Track 4a GPU instance packing: 56 bytes per model instance (down from
/// 80 bytes, -30%). Drops the constant `(0, 0, 0, 1)` bottom row of the 4×4
/// affine transform and packs `stripe` RGB + `lit` into RGBA8.
/// - offset  0..47 (48 B): 4 columns × 3 floats (`3×4` affine transform)
/// - offset 48..51 ( 4 B): `stripeRGBA` (`r8 | g8 << 8 | b8 << 16 | lit8 << 24`)
/// - offset 52..55 ( 4 B): `flags` (`UInt32`:
///   - `bits  0..11` (12-bit): `paintTableOffset` (`0...4095`)
///   - `bits 12..15` ( 4-bit): `paintSwapCount` (`0...15`, `0` = no LUT swap)
///   - `bits 16..19` ( 4-bit): `materialFlags` (bit 0 / total bit 16 = `protectSkinHair`, bit 1 / total bit 17 = `forcePlainSteel`)
///   - `bits 20..31` (12-bit): reserved `0` for Phase 3 expansion)
public struct Map3DPackedInstance: Hashable, Sendable {
    public struct MaterialFlags: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue & 0x0F }

        /// Overall bit 16: protects pedestrian skin, hair, silver hair and shoes from LUT swaps.
        public static let protectSkinHair = MaterialFlags(rawValue: 1 << 0)
        /// Overall bit 17: forces stainless steel (`trainSteel`) vertices to matte `plain` (`u = 0`).
        public static let forcePlainSteel = MaterialFlags(rawValue: 1 << 1)
    }

    public static let paintTableOffsetMask: UInt32 = 0x0000_0FFF
    public static let paintSwapCountShift: UInt32 = 12
    public static let paintSwapCountMask: UInt32 = 0x0000_F000
    public static let materialFlagsShift: UInt32 = 16
    public static let materialFlagsMask: UInt32 = 0x000F_0000
    public static let maxPaintTableOffset = 4095
    public static let maxPaintSwapCount = 15

    public var c0x: Float
    public var c0y: Float
    public var c0z: Float
    public var c1x: Float
    public var c1y: Float
    public var c1z: Float
    public var c2x: Float
    public var c2y: Float
    public var c2z: Float
    public var c3x: Float
    public var c3y: Float
    public var c3z: Float
    public var stripeRGBA: UInt32
    public var flags: UInt32

    public static func encodeFlags(
        paintTableOffset: Int = 0,
        paintSwapCount: Int = 0,
        materialFlags: MaterialFlags = []
    ) -> UInt32 {
        let offset = UInt32(max(0, min(maxPaintTableOffset, paintTableOffset))) & paintTableOffsetMask
        let count = (UInt32(max(0, min(maxPaintSwapCount, paintSwapCount))) << paintSwapCountShift) & paintSwapCountMask
        let material = (UInt32(materialFlags.rawValue & 0x0F) << materialFlagsShift) & materialFlagsMask
        return offset | count | material
    }

    public static func paintTableOffset(from flags: UInt32) -> Int {
        Int(flags & paintTableOffsetMask)
    }

    public static func paintSwapCount(from flags: UInt32) -> Int {
        Int((flags & paintSwapCountMask) >> paintSwapCountShift)
    }

    public static func materialFlags(from flags: UInt32) -> MaterialFlags {
        MaterialFlags(rawValue: UInt8((flags & materialFlagsMask) >> materialFlagsShift))
    }

    public var paintTableOffset: Int { Self.paintTableOffset(from: flags) }
    public var paintSwapCount: Int { Self.paintSwapCount(from: flags) }
    public var materialFlags: MaterialFlags { Self.materialFlags(from: flags) }

    public init(_ instance: Map3DInstance) {
        self.init(instance, paintTableOffset: 0, paintSwapCount: 0, materialFlags: instance.materialFlags)
    }

    public init(
        _ instance: Map3DInstance,
        paintTableOffset: Int,
        paintSwapCount: Int,
        materialFlags: MaterialFlags? = nil
    ) {
        let t = instance.transform
        if t.count >= 15 {
            c0x = t[0]; c0y = t[1]; c0z = t[2]
            c1x = t[4]; c1y = t[5]; c1z = t[6]
            c2x = t[8]; c2y = t[9]; c2z = t[10]
            c3x = t[12]; c3y = t[13]; c3z = t[14]
        } else {
            c0x = 1; c0y = 0; c0z = 0
            c1x = 0; c1y = 1; c1z = 0
            c2x = 0; c2y = 0; c2z = 1
            c3x = 0; c3y = 0; c3z = 0
        }
        let r = UInt32(max(0, min(255, (instance.stripe.0 * 255).rounded())))
        let g = UInt32(max(0, min(255, (instance.stripe.1 * 255).rounded())))
        let b = UInt32(max(0, min(255, (instance.stripe.2 * 255).rounded())))
        let a = UInt32(max(0, min(255, (instance.lit * 255).rounded())))
        stripeRGBA = r | (g << 8) | (b << 16) | (a << 24)
        flags = Self.encodeFlags(
            paintTableOffset: paintTableOffset,
            paintSwapCount: paintSwapCount,
            materialFlags: materialFlags ?? instance.materialFlags
        )
    }

    public static func pack(_ instances: [Map3DInstance]) -> [Map3DPackedInstance] {
        var out: [Map3DPackedInstance] = []
        out.reserveCapacity(instances.count)
        for instance in instances {
            out.append(Map3DPackedInstance(instance))
        }
        return out
    }

    /// Packs `instances` into 56-byte GPU records, resolving per-instance
    /// `TrainPaint` / pedestrian garment LUT entries and material flags.
    public static func pack(
        _ instances: [Map3DInstance],
        paintLUT: Map3DPaintLUT,
        in pack: Map3DModelPack? = nil
    ) -> [Map3DPackedInstance] {
        var out: [Map3DPackedInstance] = []
        out.reserveCapacity(instances.count)
        for instance in instances {
            let resolved = paintLUT.resolve(for: instance, in: pack)
            out.append(Map3DPackedInstance(
                instance,
                paintTableOffset: resolved.entry.offset,
                paintSwapCount: resolved.entry.count,
                materialFlags: resolved.materialFlags
            ))
        }
        return out
    }
}

// MARK: - Decision 1678: the pack without its vertices, as it is kept

extension Map3DModelPack.Model: Codable {
    private enum CodingKeys: String, CodingKey {
        case name, vertexCount, minimum, maximum
    }

    /// Decision 1678: a model as ``withoutVertices`` leaves it: its name,
    /// how many vertices it has and its bounds. The vertices are never
    /// written here; they are in the mapped file (``Map3DModelVertexFile``).
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let name = try values.decode(String.self, forKey: .name)
        let vertexCount = try values.decode(Int.self, forKey: .vertexCount)
        let minimum = try values.decode(Map3DPoint.self, forKey: .minimum)
        let maximum = try values.decode(Map3DPoint.self, forKey: .maximum)
        self.init(name: name, vertexCount: vertexCount, minimum: minimum, maximum: maximum)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(name, forKey: .name)
        try values.encode(vertexCount, forKey: .vertexCount)
        try values.encode(minimum, forKey: .minimum)
        try values.encode(maximum, forKey: .maximum)
    }
}

extension Map3DModelPack {
    /// Decision 1678: everything the app keeps of a pack once its vertices
    /// are in the mapped file (what ``withoutVertices()`` leaves): each
    /// model's name, vertex count and bounds, the locked sets, the cab
    /// cars' signs, the lamps, the doors' rigs, the Christmas wear, the
    /// paint families and the pedestrians. Kept in the manifest beside
    /// the file (``Map3DModelManifest``), so a later launch has the pack
    /// without making its vertices again.
    public struct Slim: Codable, Sendable {
        var models: [Model]
        var locked: [String]
        var headSigns: [Int: Map3DHeadSign]
        var lights: [Int: Map3DTrainLights.Car]
        var doorRigs: [Int: Map3DTrainDoors.Rig]
        var christmas: [Int: Map3DChristmasLivery.Wear]
        var paintFamilies: [Int: Int]
        var pedestrianModels: [Int]
    }

    /// This pack without its vertices, as it is kept.
    public var slim: Slim {
        let bare = withoutVertices()
        return Slim(models: bare.models, locked: bare.locked.sorted(), headSigns: bare.headSigns, lights: bare.lights,
                    doorRigs: bare.doorRigs, christmas: bare.christmas, paintFamilies: bare.paintFamilies,
                    pedestrianModels: bare.pedestrianModels.sorted())
    }

    /// The pack `slim` was taken from, without its vertices.
    public init(slim: Slim) {
        self.init(models: slim.models)
        locked = Set(slim.locked)
        headSigns = slim.headSigns
        lights = slim.lights
        doorRigs = slim.doorRigs
        christmas = slim.christmas
        paintFamilies = slim.paintFamilies
        pedestrianModels = Set(slim.pedestrianModels)
    }
}
