import GameCore

// Decision 2375: the trains' lit destination signs (decision 2368's places,
// words, dots and rules) put together for the 3D map: which cars' signs may
// show and what they say (``Map3DTrainBoardKeeper``), and one frame's signs as
// the renderer takes them (``Map3DTrainBoardDrawing``): 64 bytes a sign, all
// of them one draw, and the few dots of the one picture that are new.

// MARK: - Which cars

/// A car near enough to the eye for its signs to show.
public struct Map3DTrainBoardCar: Equatable, Sendable {
    /// The train it is a car of.
    public enum Train: Equatable, Sendable {
        /// The player's.
        case player(TrainID)
        /// A real timetable's: the train at place `key` of the scene's real
        /// line `line` (``RealTrainTraffic/places(of:at:on:dayBefore:)``).
        case real(line: Int, key: String, km: Double, towardKm: Double)
    }

    public let train: Train
    /// Its place among the frame's instances.
    public let instance: Int

    /// How near a car's middle is for that, metres: as far as a sign shows,
    /// half a car, and as far again for a camera that moves on within the
    /// frame.
    public static let reach = Float(Map3DTrainBoardLOD.reach) + 30
}

/// One sign that may show this frame.
public struct Map3DTrainBoard: Sendable {
    /// On its car, whose place in the scene is `transform`.
    public let anchor: Map3DTrainBoardAnchor
    public let transform: [Float]
    public let destination: Map3DTrainDestination
    public let colour: Map3DTrainBoardRule.Colour
    /// The train it is on, as the follow camera names it.
    public let subject: Map3DFollow.Subject
    /// How deep in a tunnel its car is, 0 to 1 (``Map3DInstance/tunnelImmersion``).
    public let tunnel: Float

    public init(anchor: Map3DTrainBoardAnchor, transform: [Float], destination: Map3DTrainDestination, colour: Map3DTrainBoardRule.Colour = .amber,
                subject: Map3DFollow.Subject, tunnel: Float = 0) {
        self.anchor = anchor
        self.transform = transform
        self.destination = destination
        self.colour = colour
        self.subject = subject
        self.tunnel = tunnel
    }
}

/// What lasts from frame to frame of whose signs say what: each set's signs
/// once measured, and each train's words until its trip changes.
public struct Map3DTrainBoardKeeper: Sendable {
    /// The world the player's trains are of and the timetables' clock.
    public struct Sources {
        let world: GameWorld?
        let railways: RealRailways?
        let real: Map3DRealTrains?
        let day: RealServiceDay
        let dayBefore: RealServiceDay

        public init(world: GameWorld?, railways: RealRailways?, real: Map3DRealTrains? = nil, day: RealServiceDay = RealServiceDay(weekday: 1),
                    dayBefore: RealServiceDay = RealServiceDay(weekday: 0)) {
            self.world = world
            self.railways = railways
            self.real = real
            self.day = day
            self.dayBefore = dayBefore
        }
    }

    /// The signs of each model measured, by its name.
    private var anchors: [String: [Map3DTrainBoardAnchor]] = [:]
    /// The sets asked for and those still to measure, in the order asked.
    private var asked: Set<String> = []
    private var waiting: [String] = []

    /// What decides a player's train's words.
    private struct Trip: Hashable {
        let train: TrainID
        let type: TrainType?
        let terminus: StationID?
        let name: String?
        let line: LineID?
        let calls: [Int]?
        let isRing: Bool, isEmpty: Bool
    }
    private struct Run: Hashable {
        let train: RealTrainID
        let day: RealServiceDay, dayBefore: RealServiceDay
        /// The way it goes, for a line known by its headway alone.
        let goesUp: Bool
    }
    private var trips: [Trip: Map3DTrainDestination?] = [:]
    private var runs: [Run: Map3DTrainDestination?] = [:]
    /// The player's trains' words since the last tick.
    private var now: [TrainID: Map3DTrainDestination?] = [:]
    private var ends: [String: String]?
    private var place: (region: RailDiscoveryRegion?, hasRailways: Bool)?
    /// Whether the map may be another since ``place`` was read.
    private var mayHaveMoved = true
    /// The most words kept.
    static let most = 512

    public init() {}

    /// To be called when the world has moved on: the trains' trips are
    /// looked at again.
    public mutating func worldChanged() {
        now.removeAll(keepingCapacity: true)
        mayHaveMoved = true
    }

    /// The set whose cars are to be measured next
    /// (``Map3DTrainBoardAnchors/anchors(ofSet:)``, off the main thread),
    /// handed out once.
    public mutating func nextToMeasure() -> String? { waiting.isEmpty ? nil : waiting.removeFirst() }

    /// Takes what was measured.
    public mutating func take(_ measured: [String: [Map3DTrainBoardAnchor]]) { anchors.merge(measured) { $1 } }

    /// The set the model `name` of the pack is one of (`set-emu900-head`).
    static func set(ofModel name: String) -> String? {
        guard name.hasPrefix("set-"), let end = name.lastIndex(of: "-"), end > name.index(name.startIndex, offsetBy: 4) else { return nil }
        let key = String(name[name.index(name.startIndex, offsetBy: 4)..<end])
        return Map3DTrainSet.byKey[key] == nil ? nil : key
    }

    /// The signs of `frame`'s cars that are near, those of a set not measured
    /// yet left out until it is.
    public mutating func boards(of frame: Map3DTrains.Frame, pack: Map3DModelPack, sources: Sources) -> [Map3DTrainBoard] {
        guard !frame.boardCars.isEmpty else { return [] }
        let region = mayHaveMoved ? sources.world.flatMap { RailDiscoveryRegion.detect(for: $0) } : place?.region
        mayHaveMoved = false
        if place == nil || place?.region != region || place?.hasRailways != (sources.railways != nil) {
            // Another map, or its stations' names are in.
            trips.removeAll()
            runs.removeAll()
            now.removeAll()
            ends = nil
            place = (region, sources.railways != nil)
        }
        var boards: [Map3DTrainBoard] = []
        for car in frame.boardCars where frame.instances.indices.contains(car.instance) {
            let instance = frame.instances[car.instance]
            guard pack.models.indices.contains(instance.model), let key = Self.set(ofModel: pack.models[instance.model].name) else { continue }
            guard let signs = anchors[pack.models[instance.model].name] else {
                if asked.insert(key).inserted { waiting.append(key) }
                continue
            }
            guard !signs.isEmpty, let (subject, destination) = says(car.train, sources, region) else { continue }
            let colour = Map3DTrainBoardAnchors.rule(ofSet: key).colour
            for sign in signs {
                boards.append(Map3DTrainBoard(anchor: sign, transform: instance.transform, destination: destination, colour: colour, subject: subject,
                                              tunnel: instance.tunnelImmersion))
            }
        }
        return boards
    }

    private mutating func says(_ train: Map3DTrainBoardCar.Train, _ sources: Sources,
                               _ region: RailDiscoveryRegion?) -> (Map3DFollow.Subject, Map3DTrainDestination)? {
        switch train {
        case .player(let id):
            let known: Map3DTrainDestination?
            if let told = now[id] {
                known = told
            } else {
                known = sources.world.flatMap { tripWords(of: id, in: $0, sources.railways, region) }
                now[id] = .some(known)
            }
            return known.map { (.train(id), $0) }
        case .real(let index, let key, let km, let towardKm):
            guard let lines = sources.real?.traffic.lines, lines.indices.contains(index) else { return nil }
            let line = lines[index], id = RealTrainID(system: line.system, line: line.line.id, place: key)
            let run = Run(train: id, day: sources.day, dayBefore: sources.dayBefore, goesUp: towardKm > km)
            if let told = runs[run] { return told.map { (.realTrain(id), $0) } }
            // Held at the end of its line, it heads nowhere: asked again.
            let isStill = towardKm == km
            if line.system == "tra", ends == nil {
                ends = sources.railways?.operations?.weekSchedule(forSystem: "tra").map(Map3DTrainDestination.ends(of:)) ?? [:]
            }
            let made = Map3DTrainDestination(line: line, place: (key, km, towardKm), on: sources.day, dayBefore: sources.dayBefore, ends: ends ?? [:],
                                             region: region, railways: sources.railways)
            if made != nil || !isStill {
                if runs.count >= Self.most { runs.removeAll(keepingCapacity: true) }
                runs[run] = .some(made)
            }
            return made.map { (.realTrain(id), $0) }
        }
    }

    private mutating func tripWords(of id: TrainID, in world: GameWorld, _ railways: RealRailways?, _ region: RailDiscoveryRegion?) -> Map3DTrainDestination? {
        guard let train = world.train(id: id) else { return nil }
        let line = world.assignedLine(of: id).flatMap { world.line(id: $0) }
        guard line?.isFreight != true else { return nil }
        let terminus = Map3DTrainDestination.terminus(of: train)
        var calls: [Int]?
        if let line, let pattern = world.assignedPattern(of: id), line.patterns.indices.contains(pattern) { calls = line.patterns[pattern].calls }
        let trip = Trip(train: id, type: train.type, terminus: terminus, name: terminus.flatMap { world.station(id: $0)?.name }, line: line?.id, calls: calls,
                        isRing: line?.isRing == true, isEmpty: train.isDeadheading)
        if let told = trips[trip] { return told }
        let made = Map3DTrainDestination(train: train, in: world, region: region, railways: railways)
        if trips.count >= Self.most { trips.removeAll(keepingCapacity: true) }
        trips[trip] = .some(made)
        return made
    }
}

// MARK: - Their colours

extension Map3DPalette {
    /// Decision 2375: a destination sign's amber lamps, and a full-colour
    /// sign's white ones.
    static let boardAmber = Map3DColor.rgb(0xFFA000)
    static let boardWhite = Map3DColor.rgb(0xFFF6E8)
    /// Decision 2375: the colours behind a sign's kind of service, dark
    /// enough for white letters and lit, so stronger than anything painted.
    /// The game's own: not taken from the real trains' signs.
    static let boardLocal = Map3DColor.rgb(0x1668C9)
    static let boardRapid = Map3DColor.rgb(0x0B8F86)
    static let boardExpress = Map3DColor.rgb(0xCC2A1E)
    static let boardTaroko = Map3DColor.rgb(0xD4551A)
    static let boardPuyuma = Map3DColor.rgb(0xB3203F)
    static let boardChuKuang = Map3DColor.rgb(0xC76A00)
    static let boardHighSpeed = Map3DColor.rgb(0xD9480F)
    static let boardShinkansen = Map3DColor.rgb(0x2A48B8)
    static let boardDirect = Map3DColor.rgb(0x6B3FD0)
    static let boardInterCity = Map3DColor.rgb(0x12813F)
    static let boardPendolino = Map3DColor.rgb(0x0E7C6B)
    static let boardNight = Map3DColor.rgb(0x3D3A9E)
    static let boardLoop = Map3DColor.rgb(0x2E8B2E)
    static let boardEmpty = Map3DColor.rgb(0x59616B)
}

// MARK: - One frame's signs

/// One sign as the shader reads it (`Map3DTrainBoardIn` in
/// `Map3DShaders.metal`), 64 bytes.
public struct Map3DTrainBoardInstance: Equatable, Sendable {
    /// Its middle in the scene, metres.
    public var x: Float, y: Float, z: Float
    /// The picture's places its dots are read from, a byte each: the first
    /// 256 columns of the text in the lowest.
    public var slots: UInt32
    /// Half its width along the reader's right, and half its height up it.
    public var rightX: Float, rightY: Float, rightZ: Float
    /// The letters' colour (``Map3DColor/rgb(_:)-(UInt32)``).
    public var letters: UInt32
    public var upX: Float, upY: Float, upZ: Float
    /// The colour behind the kind of service.
    public var service: UInt32
    /// The first column shown and how many
    /// (``Map3DTrainBoardText/shown(textWidth:width:height:)``).
    public var first: UInt16, count: UInt16
    /// How many columns a text that runs along has run, and how many it is
    /// round; 0 round for one that stands still.
    public var scroll: UInt16, round: UInt16
    /// The columns the service's colour is behind, from and up to.
    public var wordFrom: UInt16, wordTo: UInt16
    /// Out of 255: how strongly its letters and its plain face show, how
    /// many of its dots are lit, and how bright it is.
    public var dots: UInt8, face: UInt8, lit: UInt8, light: UInt8
}

/// The signs drawn, from the ones that might be: what lasts of them from
/// frame to frame is which text is where on the picture.
public struct Map3DTrainBoardDrawing: Sendable {
    /// Dots new to the picture: ``Map3DTrainBoardText/columns`` ×
    /// ``Map3DTrainBoardText/rows`` bytes at `x`, `y`.
    public struct Upload: Equatable, Sendable {
        public let x: Int, y: Int
        public let bytes: [UInt8]
    }

    public struct Frame: Equatable, Sendable {
        /// The farthest first, each laid over what is behind it.
        public var signs: [Map3DTrainBoardInstance] = []
        public var uploads: [Upload] = []

        public init() {}
    }

    /// An amber lamp's colour, and a full-colour sign's letters.
    static let amber = Map3DPalette.boardAmber
    static let white = Map3DPalette.boardWhite
    /// How bright a sign is by day, of its light after dark.
    static let byDay: Float = 0.6
    /// How far the signs' depth is brought toward the eye (the depth runs
    /// from 1 near to 0 far): `constant` steps of a 32-bit float, some 0.03 %
    /// of the way to the eye; `slope` times what the sign's own lean changes
    /// it from a pixel to the next, for a raked windscreen; never over
    /// `clamp`.
    public static let depthBias: (constant: Float, slope: Float, clamp: Float) = (4096, 1.5, 0.001)
    /// A text's dots take at most this many places, side by side; the maps'
    /// longest name takes two.
    static let mostPlaces = 4

    /// What a text's dots come to.
    private struct Facts {
        let width: Int
        /// How many columns it is round; 0 for one that stands still.
        let round: Int
        let lit: Int
    }

    private var slots = Map3DTrainBoardSlots()
    private var facts: [String: Facts] = [:]
    /// How many times dots were handed out to be written.
    public private(set) var uploadCount = 0

    public init() {}

    /// The colour behind the word for `service`: one for each kind a
    /// glance is to tell apart (``Map3DPalette``).
    static func colour(of service: Map3DTrainDestination.Service) -> UInt32 {
        switch service {
        case .local, .ordinary: Map3DPalette.boardLocal
        case .fastLocal, .rapid: Map3DPalette.boardRapid
        case .limitedExpress, .tzeChiang: Map3DPalette.boardExpress
        case .taroko: Map3DPalette.boardTaroko
        case .puyuma: Map3DPalette.boardPuyuma
        case .chuKuang: Map3DPalette.boardChuKuang
        case .highSpeed: Map3DPalette.boardHighSpeed
        case .shinkansen: Map3DPalette.boardShinkansen
        case .direct: Map3DPalette.boardDirect
        case .interCity: Map3DPalette.boardInterCity
        case .pendolino: Map3DPalette.boardPendolino
        case .night: Map3DPalette.boardNight
        case .loop: Map3DPalette.boardLoop
        case .empty: Map3DPalette.boardEmpty
        }
    }

    /// How bright a sign is with the city's `lights` that far on, its car
    /// `tunnel` deep in one: ``byDay``, up to 1 as the night falls
    /// (`map3dNightFall`).
    static func light(lights: Float, tunnel: Float = 0) -> Float {
        let share = min(1, max(0, (lights - Map3DNight.fall.from) / (Map3DNight.fall.to - Map3DNight.fall.from)))
        return byDay + (1 - byDay) * max(share * share * (3 - 2 * share), min(1, max(0, tunnel)))
    }

    /// `boards` as seen from `eye` in the view `view` of `following`,
    /// `seconds` on any clock that runs on: the nearest
    /// ``Map3DTrainBoardLOD/most``, and the dots to write first.
    public mutating func frame(_ boards: [Map3DTrainBoard], eye: Map3DPoint, view: Map3DFollow.View? = nil, following: Map3DFollow.Subject? = nil,
                               seconds: Double, lights: Float, reduceMotion: Bool) -> Frame {
        var frame = Frame()
        guard !boards.isEmpty, eye.x.isFinite, eye.y.isFinite, eye.z.isFinite else { return frame }
        let placed = boards.compactMap { board in board.anchor.placed(by: board.transform).map { (board: board, sign: $0) } }
        let candidates = placed.map { board, sign in
            Map3DTrainBoardLOD.Candidate(centre: sign.centre, normal: sign.normal,
                                         isOwnEnd: board.subject == following && (sign.place == .front || sign.place == .back))
        }
        for pick in Map3DTrainBoardLOD.picks(candidates, eye: eye, hidesOwnEnds: Map3DTrainBoardLOD.hidesOwnEnds(in: view)) {
            let (board, sign) = placed[pick.index], says = board.destination
            guard let (index, since) = says.shown(at: seconds, reduceMotion: reduceMotion) else { continue }
            let text = says.texts[index], facts = facts(of: text)
            let shown = Map3DTrainBoardText.shown(textWidth: facts.width, width: sign.width, height: sign.height)
            // Read from the picture only where its letters show.
            let places = pick.blend.letters > 0 ? place(text, facts, into: &frame) : 0
            let scroll = facts.round == 0 ? 0 : Map3DTrainBoardText.offset(width: facts.width, seconds: since, reduceMotion: reduceMotion) % facts.round
            let start = facts.round == 0 ? (Map3DTrainBoardText.columns - facts.width) / 2 : 0
            let word = says.service == nil ? 0 : min(says.wordWidths[index], facts.width)
            let across = sign.right * (sign.width / 2), rise = sign.up * (sign.height / 2)
            func byte(_ share: Double) -> UInt8 { UInt8((min(1, max(0, share)) * 255).rounded()) }
            frame.signs.append(Map3DTrainBoardInstance(
                x: sign.centre.x, y: sign.centre.y, z: sign.centre.z, slots: places,
                rightX: across.x, rightY: across.y, rightZ: across.z, letters: board.colour == .amber ? Self.amber : Self.white,
                upX: rise.x, upY: rise.y, upZ: rise.z, service: says.service.map(Self.colour(of:)) ?? 0,
                first: UInt16(shown.first), count: UInt16(shown.count), scroll: UInt16(scroll), round: UInt16(facts.round),
                wordFrom: UInt16(word == 0 ? 0 : max(0, start - 1)), wordTo: UInt16(word == 0 ? 0 : start + word + 1),
                dots: byte(pick.blend.letters), face: byte(pick.blend.face),
                lit: byte(Double(facts.lit) / Double((facts.round == 0 ? shown.count : facts.round) * Map3DTrainBoardText.rows)),
                light: byte(Double(Self.light(lights: lights, tunnel: board.tunnel)))
            ))
        }
        frame.signs.reverse()
        uploadCount += frame.uploads.count
        return frame
    }

    /// `text`'s first dots of its `part`th place.
    private static func dots(_ text: String, part: Int) -> [UInt8] {
        Map3DTrainBoardText.bitmap(text, offset: part * Map3DTrainBoardText.columns)
    }

    private static func parts(_ round: Int) -> Int { max(1, (round + Map3DTrainBoardText.columns - 1) / Map3DTrainBoardText.columns) }

    private mutating func facts(of text: String) -> Facts {
        if let known = facts[text] { return known }
        let width = Map3DTrainBoardText.width(of: text), columns = Map3DTrainBoardText.columns
        // One too long for all its places runs with its end cut off.
        let round = Map3DTrainBoardText.runs(width: width) ? min(width + Map3DTrainBoardText.gap, Self.mostPlaces * columns) : 0
        var lit = 0
        for part in 0..<Self.parts(round) {
            let dots = Self.dots(text, part: part), end = round == 0 ? columns : min(columns, round - part * columns)
            for row in 0..<Map3DTrainBoardText.rows { for column in 0..<end where dots[row * columns + column] > 0 { lit += 1 } }
        }
        let made = Facts(width: width, round: round, lit: lit)
        if facts.count >= Map3DTrainBoardKeeper.most { facts.removeAll(keepingCapacity: true) }
        facts[text] = made
        return made
    }

    /// Where `text` is on the picture, a byte a place; what is new there
    /// goes to `frame`'s uploads. A text that runs along has all of its dots
    /// there, so running writes nothing.
    private mutating func place(_ text: String, _ facts: Facts, into frame: inout Frame) -> UInt32 {
        var places: UInt32 = 0
        for part in 0..<Self.parts(facts.round) {
            // No text the game shows has the separator in it.
            let place = slots.place(part == 0 ? text : "\(text)\u{1F}\(part)")
            if place.isStale { frame.uploads.append(Upload(x: place.x, y: place.y, bytes: Self.dots(text, part: part))) }
            places |= UInt32(place.slot) << UInt32(8 * part)
        }
        return places
    }
}
