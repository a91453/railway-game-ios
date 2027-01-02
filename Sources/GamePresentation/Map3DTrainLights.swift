import Foundation

/// Decision 449: every train's lights at night, the same way on every set:
/// the headlamps lit at the train's front, the red tail lamps at its back,
/// the saloon's windows lit, as the city's lights come on
/// (``Map3DLighting/lights``).
///
/// The recipes drew their own lamps lit (``Map3DVertex/glowing``), each set
/// its own way: a cab car's model turned round at a train's back kept its
/// headlamps lit there, and a push-pull set's back power car too. So a
/// running car's model no longer lights its lamps (``unlit(_:)``, as the
/// pack is made, after the shade is baked: a lamp keeps its colour by
/// day); each frame lights the lamps of the train's first car at the end
/// it runs toward and the tail lamps of its last car at the other end
/// (``add(to:pack:lights:)``), wherever a set's cab is and whichever way
/// the train runs. An end with no tail lamps of its own shows its
/// headlamps' lenses red, and one with neither two small lamps.
///
/// The windows: a model of its own for each car's model
/// (``windowModel(of:)``, a lit pane over each window's glass, away from
/// a cab), drawn with the car's own place in the scene; its panes take the
/// colour the instance gives, ``saloon`` times how far the lights are on,
/// so they come up with the city's lights and none are drawn by day.
/// A cab's own windows stay dark, as a driver's are at night.
public enum Map3DTrainLights {
    /// A saloon's light, a little warm of white: the reference's lit
    /// window at its top (`train-lighting.js`, `interior` 1, .93, .76).
    public static let saloon = Map3DColor.rgb(0xFFEDC2)
    /// The window models' names: ``prefix`` and the car's model's.
    public static let prefix = "light-"
    /// How far a lamp's lit copy stands proud of the model's own lens, metres.
    static let proud: Float = 0.006
    /// How far from a lamp end a window is the cab's, metres.
    static let cabReach: Float = 2.8

    /// Cars whose front passenger door sits inside ``cabReach`` keep a
    /// tighter cutoff so their front door lights symmetrically with the
    /// rear door while their cab windshield stays dark. Decision 1305:
    /// and the EMU3000's cab cars a wider one, their driver's side windows
    /// and cab doors' glass reaching back past ``cabReach``
    /// (``Map3DEMU3000/cabReach``). Decision 1323: the 787 series' cab
    /// cars too, their cab glass 3.8 m deep (``Map3DKyushu787/cabReach``).
    /// Decision 1324: the 883 series' cab cars one wider still, their
    /// crew doors' windows reaching back past ``cabReach``
    /// (``Map3DKyushu883/cabReach``). Decision 1327: the 885 series' cab
    /// cars (``Map3DKyushu885/cabReach``) and the N700S Kamome's long-nosed
    /// ones (``Map3DN700SKamome/cabReach``), their cab glass its own
    /// material reaching back past ``cabReach``. Decision 1328: two tighter
    /// ones, the ASO BOY!'s, whose cab is upstairs and whose downstairs
    /// panorama's side windows are the passengers'
    /// (``Map3DKyushuAsoboy/cabReach``), and the 45DR1000's, whose first
    /// saloon windows begin 2.29 m from each end and whose cab glass ends
    /// 0.73 m from it (``Map3DTRADiesel/railcarCabReach``). Decision 1455:
    /// and the Kita-Osaka Kyuko 9000 series', whose first passenger door's
    /// glass begins 2.31 to 2.33 m from each coupler
    /// (``Map3DKitaOsaka9000/cabReach``). Decision 1457: and the Hanshin
    /// 5700's, whose crew door's window ends 1.50 m from each end and whose
    /// first saloon window begins 1.99 m from it
    /// (``Map3DHanshin5700/cabReach``). Decision 1461: and the Nankai
    /// 8300's, whose first passenger door's glass begins 2.66 m from each
    /// coupler (``Map3DNankai8300/cabReach``). Decision 1464: and the
    /// Osaka Metro 22 and 23 series', whose first passenger door's front
    /// pane begins 2.320 m from each coupler (``Map3DOsakaMetro22/cabReach``,
    /// ``Map3DOsakaMetro23/cabReach``). Decision 1465: and the Hankyu 8000
    /// series', whose first narrow saloon pane begins 2.131 m from each
    /// coupler while the crew door's rear edge ends at 1.656 m
    /// (``Map3DHankyu8000/cabReach``). Decision 1466: and the Hankyu 9000
    /// series', whose first narrow saloon pane begins 2.195 m from each
    /// coupler while the crew door's rear edge ends at 1.625 m
    /// (``Map3DHankyu9000/cabReach``). Decision 1467: and the Kita-Osaka
    /// Kyuko 8000 series', whose first passenger door's lit pane begins
    /// 2.355 m from each coupler while the crew door's rear edge ends
    /// at 1.590 m (``Map3DKitaOsaka8000/cabReach``). Decision 1468: and
    /// the Hankyu 1300 series', whose first narrow saloon pane begins
    /// 1.580 m from each coupler while the crew door's rear glass ends
    /// at 1.192 m (``Map3DHankyu1300/cabReach``). Decision 1469: and the
    /// Osaka Metro 25 series', whose first passenger door's front pane
    /// begins 2.320 m from each coupler while the crew door's rear glass
    /// ends at 1.390 m (``Map3DOsakaMetro25/cabReach``). Decision 1474: and
    /// the Osaka Metro 30000A series', whose first passenger door's lit
    /// pane begins 2.288 m from each coupler while the crew door sits
    /// further forward (``Map3DOsakaMetro30000A/cabReach``).
    /// Decision 1550: the 315 series keeps its first passenger door lit
    /// on both end cars (``Map3DJRCentral315/cabReach``).
    /// Decision 1567: the 313 series does the same on all four cab cars,
    /// including the two at the coupling (``Map3DJRCentral313/cabReach``).
    /// Decision 1602: the 2200 series' two cab cars each their own
    /// (``Map3DMeitetsu2200/cabSpecialReach``,
    /// ``Map3DMeitetsu2200/cabGeneralReach``).
    /// Decision 1691: the E235 series 0 keeps its first passenger door
    /// lit on both cab cars (``Map3DJREastE235/cabReach``).
    /// Decision 1695: the E233 series 1000 keeps its first passenger door
    /// lit on both cab cars (``Map3DJREastE2331000/cabReach``).
    /// Decision 1696: the E233-0's first passenger door lit on both end
    /// cars (``Map3DJREastE2330/cabReach``).
    /// Decision 1697: and the E233-3000 on all four of its cab cars,
    /// the two coupled nose to nose too (``Map3DJREastE2333000/cabReach``).
    /// Decision 1710: the Tokyo Metro 1000's first passenger window lit on
    /// both cab cars (``Map3DTokyoMetro1000/cabReach``).
    /// Decision 1718: and the Tokyo Metro 2000's, past the crew door on
    /// both cab cars (``Map3DTokyoMetro2000/cabReach``).
    /// Decision 1726: and the Keio 5000's, past the crew door on both
    /// 20.440 m cab cars (``Map3DKeio5000/cabReach``).
    /// Decision 1733: and the Keikyu 2100's, past the crew door's window
    /// on both 18.170 m cab cars (``Map3DKeikyu2100/cabReach``).
    /// Decision 1742: and the Odakyu 5000's, past the crew door's window
    /// on both 20.400 m cab cars (``Map3DOdakyu5000/cabReach``).
    /// Decision 1757: and the Tokyu 2020's, past the crew door's window
    /// on both 20.470 m cab cars (``Map3DTokyu2020/cabReach``).
    /// Decision 1810: and the Keihan 3000's, past the crew door's window
    /// on both 18.900 m cab cars (``Map3DKeihan3000/cabReach``).
    /// Decision 1813: and the Keihan 13000's, past the crew door's window
    /// on both 18.900 m cab cars (``Map3DKeihan13000/cabReach``).
    /// Decision 1817: and the Nankai 12000's, past the crew door's window
    /// on both 20.765 m cab cars (``Map3DNankai12000/cabReach``).
    /// Decision 1843: and the Kagoshima 9500, Kumamoto 1200/1350 and
    /// Nagasaki 200/211/300 streetcars' short cabs plus the JR Kyushu 305
    /// series' cab cars.
    /// Decision 2169: and the 500 series', past the crew doors behind its
    /// 10.5 m nose (``Map3DShinkansen500/cabReach``).
    /// Decision 2190: and the Nankai 50000's, past the crew doors behind
    /// its 4.9 m nose (``Map3DNankai50000/cabReach``).
    /// Decision 2228: and the Kintetsu 80000's, past the crew doors behind
    /// its long nose (``Map3DKintetsu80000/cabReach``).
    /// Decision 2239: and Hong Kong's urban line train's, past the crew
    /// windows on both cab cars (``Map3DMTRUrbanLine/cabReach``).
    /// Decision 2240: and the 281 series', past the whole of its crew
    /// doors' windows (``Map3DJRWest281/cabReach``).
    /// Decision 2245: and the Taipei Metro C381's, between its first door
    /// and its crew windows (``Map3DC381/cabReach``).
    /// Decision 2251: and Hong Kong's East Rail line train's, between its
    /// first door and its crew windows (``Map3DMTREastRailLine/cabReach``).
    /// Decision 2269: and the 800 series', past the crew doors behind its
    /// 7.9 m nose (``Map3DKyushu800/cabReach``).
    /// Decision 2276: and the Kyushu N700's, between its crew door and its
    /// front passenger door (``Map3DKyushuN700/cabReach``).
    /// Decision 2292: and Hong Kong's airport railway trains', between the first
    /// saloon window and the cab's side windows (``Map3DMTRAirportLine/cabReach``).
    private static let customCabReach: [(prefix: String, reach: Float)] = [
        ("set-" + Map3DKyushuKiha185.key, 1.5),
        ("set-emu3000", Map3DEMU3000.cabReach),
        // Decision 2337: past the EMU800's crew doors, near and far.
        ("set-emu800", Map3DEMU800.cabReach),
        // Decision 2319: past the EMU900's crew doors, near and far.
        ("set-emu900", Map3DEMU900.cabReach),
        // Decision 2301: past the Puyuma's crew doors, behind its long nose, near and far.
        ("set-" + Map3DTEMU2000.key, Map3DTEMU2000.cabReach),
        ("set-" + Map3DTHSR700T.key, Map3DTHSR700T.cabReach),
        ("set-" + Map3DKyushu787.key, Map3DKyushu787.cabReach),
        ("set-" + Map3DKyushu883.key, Map3DKyushu883.cabReach),
        ("set-" + Map3DKyushu885.key, Map3DKyushu885.cabReach),
        ("set-" + Map3DN700SKamome.key, Map3DN700SKamome.cabReach),
        ("set-" + Map3DKyushuAsoboy.key, Map3DKyushuAsoboy.cabReach),
        ("set-dieselRailcar", Map3DTRADiesel.railcarCabReach),
        // Decision 2306: past the Taroko's cab side windows, behind its nose, near and far.
        ("set-" + Map3DTEMU1000.key, Map3DTEMU1000.cabReach),
        ("set-" + Map3DKitaOsaka9000.key, Map3DKitaOsaka9000.cabReach),
        ("set-" + Map3DHanshin5700.key, Map3DHanshin5700.cabReach),
        ("set-" + Map3DNankai8300.key, Map3DNankai8300.cabReach),
        ("set-" + Map3DOsakaMetro22.key, Map3DOsakaMetro22.cabReach),
        ("set-" + Map3DOsakaMetro23.key, Map3DOsakaMetro23.cabReach),
        ("set-" + Map3DHankyu8000.key, Map3DHankyu8000.cabReach),
        ("set-" + Map3DHankyu9000.key, Map3DHankyu9000.cabReach),
        ("set-" + Map3DKitaOsaka8000.key, Map3DKitaOsaka8000.cabReach),
        ("set-" + Map3DHankyu1300.key, Map3DHankyu1300.cabReach),
        ("set-" + Map3DOsakaMetro25.key, Map3DOsakaMetro25.cabReach),
        ("set-" + Map3DKintetsu5200.key, Map3DKintetsu5200.cabReach),
        ("set-" + Map3DKintetsu9020.key, Map3DKintetsu9020.cabReach),
        ("set-" + Map3DHanshin8000.key, Map3DHanshin8000.cabReach),
        ("set-" + Map3DOsakaMetro20.key, Map3DOsakaMetro20.cabReach),
        ("set-" + Map3DOsakaMetro30000A.key, Map3DOsakaMetro30000A.cabReach),
        ("set-" + Map3DJRCentral313.key, Map3DJRCentral313.cabReach),
        ("set-" + Map3DMeitetsu2000.key, Map3DMeitetsu2000.cabReach),
        ("set-" + Map3DMeitetsu3500.key, Map3DMeitetsu3500.cabReach),
        ("set-" + Map3DAonami1000.key, Map3DAonami1000.cabReach),
        ("set-" + Map3DJRCentral315.key, Map3DJRCentral315.cabReach),
        ("set-" + Map3DNagoyaN1000.key, Map3DNagoyaN1000.cabReach),
        ("set-" + Map3DNagoya2000.key, Map3DNagoya2000.cabReach),
        ("set-" + Map3DNagoya5050.key, Map3DNagoya5050.cabReach),
        ("set-" + Map3DKintetsu2610.key, Map3DKintetsu2610.cabReach),
        // Decision 1602: the 2200 series' reserved-seat and commuter cabs.
        ("set-" + Map3DMeitetsu2200.key + "-head", Map3DMeitetsu2200.cabSpecialReach),
        ("set-" + Map3DMeitetsu2200.key + "Far-head", Map3DMeitetsu2200.cabSpecialReach),
        ("set-" + Map3DMeitetsu2200.key + "-tail", Map3DMeitetsu2200.cabGeneralReach),
        ("set-" + Map3DMeitetsu2200.key + "Far-tail", Map3DMeitetsu2200.cabGeneralReach),
        ("set-" + Map3DJREastE235.key, Map3DJREastE235.cabReach),
        ("set-" + Map3DJREastE2331000.key, Map3DJREastE2331000.cabReach),
        ("set-" + Map3DJREastE2330.key, Map3DJREastE2330.cabReach),
        ("set-" + Map3DJREastE2333000.key, Map3DJREastE2333000.cabReach),
        ("set-" + Map3DTokyoMetro1000.key, Map3DTokyoMetro1000.cabReach),
        ("set-" + Map3DTokyoMetro2000.key, Map3DTokyoMetro2000.cabReach),
        ("set-" + Map3DKeio5000.key, Map3DKeio5000.cabReach),
        ("set-" + Map3DKeikyu2100.key, Map3DKeikyu2100.cabReach),
        ("set-" + Map3DOdakyu5000.key, Map3DOdakyu5000.cabReach),
        ("set-" + Map3DTokyu2020.key, Map3DTokyu2020.cabReach),
        ("set-" + Map3DKeihan3000.key, Map3DKeihan3000.cabReach),
        ("set-" + Map3DKeihan13000.key, Map3DKeihan13000.cabReach),
        ("set-" + Map3DNankai12000.key, Map3DNankai12000.cabReach),
        ("set-" + Map3DKagoshimaTram9500.key + "-", Map3DKagoshimaTram9500.cabReach),
        ("set-" + Map3DKagoshimaTram9500.key + "Far-", Map3DKagoshimaTram9500.cabReach),
        ("set-" + Map3DKumamotoTram1200.key + "-", Map3DKumamotoTram1200.cabReach),
        ("set-" + Map3DKumamotoTram1200.key + "Far-", Map3DKumamotoTram1200.cabReach),
        ("set-" + Map3DNagasakiTram300.key + "-", Map3DNagasakiTram300.cabReach),
        ("set-" + Map3DNagasakiTram300.key + "Far-", Map3DNagasakiTram300.cabReach),
        ("set-" + Map3DKyushu305.key + "-", Map3DKyushu305.cabReach),
        ("set-" + Map3DKyushu305.key + "Far-", Map3DKyushu305.cabReach),
        ("set-" + Map3DShinkansen500.key, Map3DShinkansen500.cabReach),
        ("set-" + Map3DNankai50000.key, Map3DNankai50000.cabReach),
        ("set-" + Map3DKintetsu80000.key, Map3DKintetsu80000.cabReach),
        ("set-" + Map3DMTRUrbanLine.key, Map3DMTRUrbanLine.cabReach),
        ("set-" + Map3DJRWest281.key, Map3DJRWest281.cabReach),
        ("set-metroC381", Map3DC381.cabReach),
        ("set-" + Map3DMTREastRailLine.key, Map3DMTREastRailLine.cabReach),
        ("set-" + Map3DMTRAirportLine.expressKey, Map3DMTRAirportLine.cabReach),
        ("set-" + Map3DMTRAirportLine.tungChungKey, Map3DMTRAirportLine.cabReach),
        ("set-" + Map3DKyushu800.key, Map3DKyushu800.cabReach),
        ("set-" + Map3DKyushuN700.key, Map3DKyushuN700.cabReach),
    ]

    static func cabReach(for modelName: String) -> Float {
        customCabReach.first { modelName.hasPrefix($0.prefix) }?.reach ?? cabReach
    }

    /// One car's lights: its lamps at each end, and its windows' model.
    public struct Car: Sendable, Codable {
        /// The lamps at its front (+x) and back, model space: the
        /// headlamps lit and the tail lamps lit, three vertices a
        /// triangle, each already glowing.
        public let front: Lamps
        public let back: Lamps
        /// The windows' model in the pack, if it has windows.
        public var windows: Int?

        public func lamps(atFront: Bool) -> Lamps { atFront ? front : back }
    }

    public struct Lamps: Sendable, Codable {
        public let head: [Map3DVertex]
        public let tail: [Map3DVertex]
        /// Decision 617: the glows round them, in model space
        /// (``Map3DGlow/spots(in:strength:where:)``).
        public let headGlows: [Map3DGlow.Spot]
        public let tailGlows: [Map3DGlow.Spot]

        public init(head: [Map3DVertex], tail: [Map3DVertex]) {
            self.head = head
            self.tail = tail
            headGlows = Map3DGlow.spots(in: head) { _ in true }
            tailGlows = Map3DGlow.spots(in: tail, strength: Map3DGlow.tailStrength) { _ in true }
        }
    }

    /// Where a train's first car's headlamps or its last car's tail lamps
    /// are lit: the frame's instance, which end of its model (+x or not),
    /// and which lamps.
    public struct End: Equatable, Sendable {
        public let instance: Int
        public let atFront: Bool
        public let isTail: Bool

        public init(instance: Int, atFront: Bool, isTail: Bool) {
            self.instance = instance
            self.atFront = atFront
            self.isTail = isTail
        }
    }

    // MARK: - Making the pack

    /// Whether model `name` is a running car: a set's (``Map3DTrainSet``)
    /// or a style's cab, middle or pantograph car. The static studies and
    /// formations the game does not run keep their lamps as drawn.
    public static func isRunning(_ name: String) -> Bool {
        if name.hasPrefix("set-") { return true }
        let parts = name.split(separator: "-")
        guard parts.count == 2, ["cab", "car", "panto"].contains(String(parts[1])) else { return false }
        return Map3DTrainStyle.all.contains { $0.name == parts[0] }
    }

    /// `shaded` (the pack's models, decision 439's shade baked into
    /// `recipes`) with each running car's lamps no longer lit of
    /// themselves (their colour as it is), and their lights (``car(_:)``,
    /// from the recipe's colours) by index; each car's windows' model
    /// added at the end, in the cars' order.
    static func split(_ shaded: [Map3DModelPack.Model], recipes: [Map3DModelPack.Model])
        -> (models: [Map3DModelPack.Model], cars: [Int: Car], rigs: [Int: Map3DTrainDoors.Rig]) {
        precondition(shaded.count == recipes.count)
        var out = shaded
        var cars: [Int: Car] = [:]
        var rigs: [Int: Map3DTrainDoors.Rig] = [:]
        var windows: [Map3DModelPack.Model] = []
        // Decision 546: each running car's lamps, windows and unlit model
        // made on whichever core is free; the windows' models numbered in
        // the cars' order, as before.
        let running = recipes.indices.filter { isRunning(recipes[$0].name) }
        let made = Map3DParallel.map(running.count) { at -> (car: Car, pane: Map3DModelPack.Model?, unlit: Map3DModelPack.Model, rig: Map3DTrainDoors.Rig?) in
            let index = running[at]
            let recipe = recipes[index], body = unlit(shaded[index])
            guard let doors = Map3DTrainDoors.definitions[recipe.name] else {
                return (car(recipe), windowModel(of: recipe), body, nil)
            }
            var sources: [Int] = []
            let pane = windowModel(of: recipe) { sources.append($0) }
            let rig = Map3DTrainDoors.rig(body, doors: doors, panes: pane?.vertices ?? [], paneSources: pane == nil ? [] : sources)
            return (car(recipe), pane, body, rig)
        }
        for (at, index) in running.enumerated() {
            var car = made[at].car
            if let pane = made[at].pane {
                car.windows = recipes.count + windows.count
                windows.append(pane)
            }
            cars[index] = car
            if let rig = made[at].rig { rigs[index] = rig }
            out[index] = made[at].unlit
        }
        return (out + windows, cars, rigs)
    }

    /// `model` with no triangle lit of itself (decision 450's lit glass
    /// glass still, ``Map3DVertex/trainGlass``).
    public static func unlit(_ model: Map3DModelPack.Model) -> Map3DModelPack.Model {
        guard model.vertices.contains(where: \.glows) else { return model }
        let vertices = model.vertices.map { vertex -> Map3DVertex in
            var vertex = vertex
            // Decision 450's lit glass stays glass, its reflection kept.
            if vertex.glows { vertex.layer = vertex.layer == Map3DVertex.trainGlassLit ? Map3DVertex.trainGlass : Map3DVertex.plain }
            return vertex
        }
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }

    /// The lamp lenses' colours a recipe draws unlit (``Map3DTrainShell``'s
    /// dimmed lenses, decision 408's N700S-G lenses).
    static let lensColours: Set<UInt32> = [
        Map3DTrainStyle.headlamp, Map3DColor.shaded(Map3DTrainStyle.headlamp, 0.72),
        Map3DPalette.lantern, Map3DColor.shaded(Map3DPalette.lantern, 0.6), Map3DPalette.tunnelLamp,
    ]

    /// Decision 893: the sets whose recipes light their lamps face by face
    /// (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:lamps:)``)
    /// and paint something else in a lens's colour: the Kaizuka line's red
    /// band is the tail lamps' red. Their lamps are their lit faces alone.
    /// Decision 1291: and the Hanshin 1000 series' vermilion doors and cab
    /// frame (``Map3DHanshin1000``). Decision 1302: and the Blue Train's
    /// coaches, whose end markers' red rings are reflectors, not lamps
    /// (``Map3DTrainSet/breezyBlueTail(far:)``).
    static let ownLampSets: Set<String> = [Map3DFukuokaKaizukaLine.key, Map3DFukuokaKaizukaLine.key + "Far",
                                           Map3DHanshin1000.key, Map3DHanshin1000.key + "Far", "BLUE", "BLUEFar"]

    /// Whether model `name` (a set's car, `set-<key>-…`) is one of
    /// ``ownLampSets``: its lamps its lit faces, not its lens colours.
    static func marksOwnLamps(_ name: String) -> Bool {
        ownLampSets.contains { name.hasPrefix("set-\($0)-") }
    }

    /// Whether `vertex` of a model is a lamp's: lit, or (unless the model
    /// marks its own lamps, ``marksOwnLamps(_:)``) a lens's colour.
    static func isLamp(_ vertex: Map3DVertex, ownLamps: Bool) -> Bool {
        vertex.glows || (!ownLamps && lensColours.contains(vertex.color))
    }

    /// Whether `colour` is a tail lamp's red rather than a headlamp's white.
    static func isRed(_ colour: UInt32) -> Bool {
        let r = Float(colour & 0xFF), g = Float((colour >> 8) & 0xFF), b = Float((colour >> 16) & 0xFF)
        return r > 90 && r > 1.6 * g && r > 1.6 * b
    }

    /// `model`'s lamps at each end: its lit triangles and its lenses (in
    /// the outer 30 % of its length at either end), white the
    /// headlamps', red the tail lamps'. An end with only one kind shows
    /// those lenses in the other's colour too; one with none, two small
    /// lamps on its face (``madeLamps(of:atFront:)``).
    public static func car(_ model: Map3DModelPack.Model) -> Car {
        var head: [Bool: [Map3DVertex]] = [:], tail: [Bool: [Map3DVertex]] = [:]
        let reach = model.length * 0.3
        let ownLamps = marksOwnLamps(model.name)
        for start in stride(from: 0, to: model.vertices.count - 2, by: 3) {
            let corners = Array(model.vertices[start ..< start + 3])
            guard isLamp(corners[0], ownLamps: ownLamps) else { continue }
            let x = (corners[0].x + corners[1].x + corners[2].x) / 3
            let front = x > 0
            guard front ? x > model.maximum.x - reach : x < model.minimum.x + reach else { continue }
            let red = isRed(corners[0].color)
            let lit = corners.map { vertex -> Map3DVertex in
                var lit = vertex
                lit.x += vertex.nx * proud
                lit.y += vertex.ny * proud
                lit.z += vertex.nz * proud
                // A dimmed lens lit as the lamp is.
                if !vertex.glows { lit.color = red ? Map3DPalette.lantern : Map3DTrainStyle.headlamp }
                lit.layer = Map3DVertex.glowing
                return lit
            }
            if red { tail[front, default: []] += lit } else { head[front, default: []] += lit }
        }
        func lamps(_ front: Bool) -> Lamps {
            var heads = head[front] ?? [], tails = tail[front] ?? []
            if heads.isEmpty && tails.isEmpty { heads = madeLamps(of: model, atFront: front) }
            if tails.isEmpty { tails = heads.map { recoloured($0, Map3DPalette.lantern) } }
            if heads.isEmpty { heads = tails.map { recoloured($0, Map3DTrainStyle.headlamp) } }
            return Lamps(head: heads, tail: tails)
        }
        return Car(front: lamps(true), back: lamps(false), windows: nil)
    }

    static func recoloured(_ vertex: Map3DVertex, _ colour: UInt32) -> Map3DVertex {
        var vertex = vertex
        vertex.color = colour
        return vertex
    }

    /// Two small square lamps, ``madeLampSize`` across, ``madeLampProud``
    /// in front of the face of `model`'s end (+x when `atFront`) at
    /// ``madeLampHeight``, ``madeLampAcross`` either side of the middle
    /// (the reference's lamps, `train-lighting.js` `createTrainLamps`), where nothing of a lamp is drawn: a
    /// coach's end or a car with no lamps of its own. None when nothing
    /// of the model is there.
    static func madeLamps(of model: Map3DModelPack.Model, atFront: Bool) -> [Map3DVertex] {
        let way: Float = atFront ? 1 : -1
        let height = max(madeLampHeight, model.maximum.z * 0.3)
        var face: Float?
        for vertex in model.vertices where abs(abs(vertex.y) - madeLampAcross) <= 0.3 && abs(vertex.z - height) <= 0.2 {
            face = max(face ?? vertex.x * way, vertex.x * way)
        }
        guard let face else { return [] }
        var vertices: [Map3DVertex] = []
        let x = (face + madeLampProud) * way, half = madeLampSize / 2, normal = Map3DPoint(way, 0, 0)
        for across in [-madeLampAcross, madeLampAcross] {
            // Counter-clockwise seen from in front of the end.
            let corners = [Map3DPoint(x, (across - half) * way, height - half), Map3DPoint(x, (across + half) * way, height - half),
                           Map3DPoint(x, (across + half) * way, height + half), Map3DPoint(x, (across - half) * way, height + half)]
            for index in [0, 1, 2, 0, 2, 3] {
                vertices.append(Map3DVertex(corners[index], normal: normal, color: Map3DTrainStyle.headlamp, layer: Map3DVertex.glowing))
            }
        }
        return vertices
    }

    static let madeLampHeight: Float = 1.25
    static let madeLampAcross: Float = 0.82
    static let madeLampProud: Float = 0.04
    static let madeLampSize: Float = 0.2

    /// `model`'s windows lit: a copy of each triangle of its sides' glass
    /// (``isGlass(_:)``, or the faces it marks as glass itself,
    /// ``Map3DTrainMaterial/marksOwnGlass(_:)``; facing sideways as the reference's side glass does,
    /// `train-lighting.js` `prepareWindowLighting`; its middle between 30 % and 92 %
    /// of the car's height, wholly beyond ``cabReach`` of an end with
    /// lamps, a cab's), ``paneProud`` outside it, its colour the
    /// instance's (alpha 0) and lit from within: the windows' own shapes,
    /// the pillars and frames between them as they are. `nil` for a car
    /// with no windows, and for a locomotive: a car with no glass in the
    /// middle 40 % of its length, whose windows are its cabs' (the E500's
    /// back cab has no lamps drawn).
    public static func windowModel(of model: Map3DModelPack.Model) -> Map3DModelPack.Model? {
        windowModel(of: model, onPane: nil)
    }

    /// ``windowModel(of:)``, telling `onPane` the index of each model
    /// triangle a pane is copied from, so a door's panes move with its leaf
    /// (decision 1325, ``Map3DTrainDoors``). Decision 1335's switch runs
    /// first. None of the 13 door families' cars
    /// (``Map3DTrainDoors/definitions``) is among its cases, so for them
    /// `source` is `model.vertices` untrimmed and `start / 3` below is the
    /// model's own triangle index. (The far Peak Tram's trim only moves
    /// vertices along the car, never removes a triangle, so its indices
    /// would match too.)
    private static func windowModel(of model: Map3DModelPack.Model, onPane: ((Int) -> Void)?) -> Map3DModelPack.Model? {
        // Decision 1335: handle the recipes and their running names
        // before inferring cab and saloon positions from the lamps.
        var source = model.vertices
        var tailMarkersOnly = false
        switch model.name {
        case "set-STEAM-head", "set-STEAMFar-head", "duplex-locomotive", "duplex-locomotive-far", "duplex-formation":
            // The duplex cab falls in the middle 40% of the locomotive.
            return nil
        case "set-STEAM-tail", "set-STEAMFar-tail", "steam-coach-tail", "steam-coach-tail-far":
            // The red lamps sit on the rear platform of a passenger coach.
            tailMarkersOnly = true
        case "set-hkPeakTramFar-head", "set-hkPeakTramFar-single", "hk-peak-tram-car-far":
            Map3DHKPeakTram.trimFarWindowBands(&source)
        default: break
        }

        // An end with lamps, lit or not, is a cab's.
        let ownLamps = marksOwnLamps(model.name)
        let gangway = redLampsOnly(model.name)
        let lamps = model.vertices.filter { isLamp($0, ownLamps: ownLamps) }
        let frontCab = !gangway.front && lamps.contains { $0.x > model.maximum.x - model.length * 0.3 }
        let backCab = !tailMarkersOnly && !gangway.back && lamps.contains { $0.x < model.minimum.x + model.length * 0.3 }
        let middle = (model.minimum.x + model.maximum.x) / 2
        let reach = cabReach(for: model.name)
        var saloon = false
        let bottom = model.maximum.z * windowFloor(model.name), top = model.maximum.z * 0.92
        // A model that marks its glass face by face: those faces only.
        let ownGlass = Map3DTrainMaterial.marksOwnGlass(model)
        var vertices: [Map3DVertex] = []
        for start in stride(from: 0, to: source.count - 2, by: 3) {
            let first = source[start]
            let glass = ownGlass ? first.layer == Map3DVertex.trainGlass : isGlass(first.color)
            guard !first.glows, abs(first.ny) >= 0.75, glass else { continue }
            let corners = source[start ..< start + 3]
            // By the triangle's extremes, which both halves of a pane share.
            let xs = corners.map(\.x), zs = corners.map(\.z)
            let z = (zs.min()! + zs.max()!) / 2
            guard z >= bottom, z <= top else { continue }
            if frontCab, xs.max()! > model.maximum.x - reach { continue }
            if backCab, xs.min()! < model.minimum.x + reach { continue }
            if abs((xs.min()! + xs.max()!) / 2 - middle) < model.length * 0.2 { saloon = true }
            onPane?(start / 3)
            for vertex in corners {
                var pane = vertex
                pane.x += vertex.nx * paneProud
                pane.y += vertex.ny * paneProud
                pane.z += vertex.nz * paneProud
                pane.color = 0
                pane.layer = Map3DVertex.glowing
                vertices.append(pane)
            }
        }
        guard saloon else { return nil }
        return Map3DModelPack.Model(name: prefix + model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }

    /// The least height of a lit window's middle, as a share of the car's.
    /// Decision 2310: lower for the Finnish intercity's double-deck cars,
    /// whose lower deck's windows begin 1.15 m up a 5.2 m car: the corners
    /// of their panes stayed dark under 30 %. The night train's sleeping
    /// car has the same two decks.
    static func windowFloor(_ name: String) -> Float {
        name.hasPrefix("set-" + Map3DFinlandSr2.key) || isFinnishSleeper(name) ? 0.2 : 0.3
    }

    /// Decision 2347: whether `name` is the night train's sleeping
    /// car, near or far, behind either locomotive; none of the restaurant
    /// car, the luggage car, the car carriers or the locomotive.
    static func isFinnishSleeper(_ name: String) -> Bool {
        name.hasPrefix("set-" + Map3DFinlandSleeper.key) && name.hasSuffix("-car")
    }

    /// Decision 2310: the ends of the Finnish intercity's double-deck cars
    /// whose only lamps are the red ones beside a gangway: both of a coach's
    /// and the front of the control car, turned round at the tail. No cab is
    /// there, so the saloon's end windows, 2 m from it, light as the others.
    /// The night train's sleeping car has them at both ends too.
    static func redLampsOnly(_ name: String) -> (front: Bool, back: Bool) {
        if isFinnishSleeper(name) { return (true, true) }
        guard name.hasPrefix("set-" + Map3DFinlandSr2.key) else { return (false, false) }
        return (name.hasSuffix("-car") || name.hasSuffix("-tail"), name.hasSuffix("-car"))
    }

    /// How far a lit window stands outside its glass, metres: under the
    /// 2 cm a window's frame stands proud (rolling-stock §4).
    static let paneProud: Float = 0.005

    /// Whether `colour` is a window's glass: a shade (as a recipe shades a
    /// face by the way it turns) of the trains' glass
    /// (``Map3DTrainStyle/glass``), the TEMU1000's and TEMU2000's
    /// passenger glass, or the city's glazing (``Map3DPalette/glazing``,
    /// darkened as each recipe darkens it); not a navy body, nor the
    /// EMU800's and EMU900's black rubber round the windows.
    static func isGlass(_ colour: UInt32) -> Bool {
        guard colour >> 24 == 0xFF else { return false }
        func channel(_ c: UInt32, _ shift: UInt32) -> Float { Float((c >> shift) & 0xFF) }
        return glassShades.contains { shade in
            let share = channel(colour, 16) / channel(shade.base, 16)
            return shade.shares.contains(share) && [0, 8].allSatisfy { (shift: UInt32) in
                abs(channel(colour, shift) - share * channel(shade.base, shift)) <= 6
            }
        }
    }

    /// The glass colours and how far each is shaded.
    static let glassShades: [(base: UInt32, shares: ClosedRange<Float>)] = [
        (Map3DPalette.glazing, 0.3...0.75),
        (Map3DTrainStyle.glass, 0.6...1.1),
        (Map3DColor.rgb(0x405560), 0.6...1.1),
    ]

    // MARK: - Each frame

    /// The lights of `frame`'s trains, `lights` the share the city's are on
    /// (``Map3DLighting/lights``), blended per car with each car's tunnel
    /// immersion (``Map3DTrainTunnelLighting``, decision 1096): each car's
    /// windows' model as an instance of its own, its colour ``saloon`` times
    /// its effective light; each train's first car's headlamps and last car's
    /// tail lamps (``Map3DTrains/Frame/ends``) added to its boxes, lit when
    /// night or tunnel immersion activates that end car. Decision 2581: the
    /// Blue Train's coaches by day in a tunnel their own, dim and amber
    /// (``Map3DBlueTrainTunnel``); every other car as before.
    public static func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, lights: Float) {
        guard !pack.lights.isEmpty else { return }
        let ambient = min(max(lights.isFinite ? lights : 0, 0), 1)
        let hasTunnelCar = frame.instances.contains { $0.tunnelImmersion > 0 }
        guard ambient > 0 || hasTunnelCar else { return }
        let r = Float(saloon & 0xFF) / 255, g = Float((saloon >> 8) & 0xFF) / 255, b = Float((saloon >> 16) & 0xFF) / 255
        let originalCount = frame.instances.count
        for index in 0..<originalCount {
            let instance = frame.instances[index]
            guard let windows = pack.lights[instance.model]?.windows else { continue }
            var share = Map3DTrainTunnelLighting.effectiveLight(ambientLights: ambient, tunnelImmersion: instance.tunnelImmersion)
            var tone = (r: r, g: g, b: b)
            if ambient < 1, instance.tunnelImmersion > 0, Map3DBlueTrainTunnel.isCoach(pack.models[instance.model].name) {
                let light = Map3DBlueTrainTunnel.light(ambientLights: ambient, tunnelImmersion: instance.tunnelImmersion)
                share = light.share
                tone = Map3DBlueTrainTunnel.tone(amber: light.amber)
            }
            guard ambient > 0 ? share > 0 : share >= Map3DTrainTunnelLighting.minimumVisibleLight else { continue }
            let panes = Map3DInstance(model: windows, transform: instance.transform, stripe: (tone.r * share, tone.g * share, tone.b * share))
            if instance.doorOpening > 0.001, pack.doorRigs[instance.model] != nil {
                frame.instances[index].doorLight = panes.packed.stripeRGBA
            } else {
                frame.instances.append(panes)
            }
        }
        for end in frame.ends where end.instance < originalCount {
            let instance = frame.instances[end.instance]
            guard Map3DTrainTunnelLighting.lampActive(ambientLights: ambient, tunnelImmersion: instance.tunnelImmersion) else { continue }
            guard let car = pack.lights[instance.model], instance.transform.count == 16 else { continue }
            let lamps = car.lamps(atFront: end.atFront)
            let t = instance.transform
            let x = Map3DPoint(t[0], t[1], t[2]), y = Map3DPoint(t[4], t[5], t[6]), z = Map3DPoint(t[8], t[9], t[10])
            let origin = Map3DPoint(t[12], t[13], t[14])
            let along = x.normalized ?? x
            let triangles = end.isTail ? lamps.tail : lamps.head
            for start in stride(from: 0, to: triangles.count - 2, by: 3) {
                frame.boxes.appendTriangle(triangles[start ..< start + 3].map { vertex in
                    let normal = along * vertex.nx + y * vertex.ny + z * vertex.nz
                    return Map3DVertex(origin + x * vertex.x + y * vertex.y + z * vertex.z, normal: normal.normalized ?? normal,
                                       color: vertex.color, layer: Map3DVertex.glowing)
                })
            }
        }
        // Decision 1083: warm amber ground pool ahead of each running train's nose.
        Map3DNightGlow.addTrainHeadlightPools(to: &frame, lights: lights)
    }
}
