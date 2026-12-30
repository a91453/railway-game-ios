import Foundation
import GameCore

// Decision 2013: fireworks over the 3D map's night at the places that hold
// the real New Year's shows (Taipei 101, Victoria Harbour, Kobe's port, ...).
// By the device's own clock (``WinterEvent/calendar(in:)``): the show from
// 18:00 on 31 December to the end of 1 January, a salvo every 8 to 12
// seconds; from 26 December and until 6 January, one now and then near the
// camera. While the winter event is on, the game's own New Year's night
// (20:00 on 31 December to 02:00 on 1 January by the game's calendar) is a
// show too.
//
// Decision 2419: at the real midnight the shows hold their breath, the last
// ten seconds of the year, and then send up their finale for the new year's
// first minute (``sinceNewYear(_:calendar:)``). By the device's clock alone:
// a night of the game's goes by in moments, so its New Year has no count.
//
// A picture only, as Santa's flight (``SantaFlight``): nothing of the game's
// rules reads it, nothing is saved, and no random number decides it. When a
// salvo goes up, what flowers it has, their colours and each star's way are
// hashes of the place and the salvo's number, so the same moment always
// looks the same. None with the settings' "Festive decorations" off, with
// Reduce Motion on, or before the sky is dark (the light the map is drawn
// in, so the photo mode's night shows them at once).
//
// Drawn as one instanced draw of small spindles (``Star``), laid over the
// picture in the palette's own colours: tested against the depth so buildings and trains hide them,
// writing none, casting no shadow.

public enum Map3DNewYearFireworks {
    // MARK: - When

    public enum Mode: Hashable, Sendable {
        /// New Year's Eve and New Year's Day: every place in reach, 2 to 4
        /// flowers a salvo.
        case show
        /// The days before and after: only near the camera, 1 or 2.
        case nowAndThen

        /// The seconds between two salvos at one place on average, and how
        /// far each may come before or after its turn: 8 to 12 seconds
        /// apart, or 45 to 60.
        var turn: (every: Double, sway: Double) { self == .show ? (10, 1) : (52.5, 3.75) }
        /// How far from the eye a place still sends them up, metres
        /// (decision 2419: 12 km, across a whole city; 6 km before).
        public var reach: Float { self == .show ? 12_000 : 4_500 }
        var flowers: ClosedRange<Int> { self == .show ? 2...4 : 1...2 }
    }

    /// The hour the show begins on 31 December, by the device's clock; and
    /// by the game's calendar the hours of its New Year's night.
    static let firstHour = 18
    static let gameNight = (from: 20, to: 2)

    /// What goes up at `date`; `nil` on any other day, and with
    /// `switchedOn` false. `gameSecond` is the game's own time
    /// (``GameTime/seconds``).
    public static func mode(at date: Date, gameSecond: Int64? = nil, switchedOn: Bool = true, calendar: Calendar = WinterEvent.calendar()) -> Mode? {
        guard WinterEvent.showsDecorations(at: date, switchedOn: switchedOn, calendar: calendar) else { return nil }
        if let gameSecond, isGameNewYear(second: gameSecond) { return .show }
        let parts = calendar.dateComponents([.month, .day, .hour], from: date)
        guard let month = parts.month, let day = parts.day, let hour = parts.hour else { return nil }
        if month == 12 { return day == 31 && hour >= firstHour ? .show : day >= 26 ? .nowAndThen : nil }
        return day == 1 ? .show : .nowAndThen
    }

    /// Decision 2419: how long before midnight the sky is left empty, and
    /// how long after it the finale lasts, seconds.
    static let quiet = 10.0
    static let finale = 60.0

    /// Decision 2419: how many seconds `date` is after the new year began
    /// by `calendar`'s clock, less than 0 before; `nil` but on 31 December
    /// and 1 January.
    static func sinceNewYear(_ date: Date, calendar: Calendar) -> Double? {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute, .second], from: date)
        guard let hour = parts.hour, let minute = parts.minute, let second = parts.second else { return nil }
        let whole = date.timeIntervalSinceReferenceDate
        let ofDay = Double(hour * 3_600 + minute * 60 + second) + (whole - whole.rounded(.down))
        if parts.month == 1, parts.day == 1 { return ofDay }
        return parts.month == 12 && parts.day == 31 ? ofDay - 86_400 : nil
    }

    /// Whether the game's own time is in its New Year's night.
    static func isGameNewYear(second: Int64) -> Bool {
        let day = GameTime.secondsPerDay
        let ofDay = ((second % day) + day) % day
        let hour = Int(ofDay / 3_600), date = GameCalendar.date(ofDay: (second - ofDay) / day)
        return date.month == 12 && date.day == 31 && hour >= gameNight.from || date.month == 1 && date.day == 1 && hour < gameNight.to
    }

    /// How bright they are in a light whose ``Map3DLighting/night`` is
    /// `night`: none by day, nor in the pale noon of the polar night (0.3).
    static func darkness(_ night: Float) -> Float { Map3DSeeThrough.smoothstep(0.35, 0.6, night) }

    // MARK: - Where

    /// The map a place is on.
    public enum Area: CaseIterable, Sendable {
        case taiwan, hongKong, kansai, kyushu, rovaniemi
    }

    public struct Site: Hashable, Sendable {
        public let name: String
        public let area: Area
        public let latitude: Double
        public let longitude: Double
        /// The places of one name here send theirs up together.
        let salvo: String
        /// Taipei 101: from the tower's own sides and top.
        let isTower: Bool

        init(_ name: String, _ area: Area, _ latitude: Double, _ longitude: Double, salvo: String? = nil, isTower: Bool = false) {
            self.name = name
            self.area = area
            self.latitude = latitude
            self.longitude = longitude
            self.salvo = salvo ?? name
            self.isTower = isTower
        }
    }

    public static let sites: [Site] = [
        // The spire (decision 1899: 25.7 m east and 30.8 m south of the
        // model's origin), not the middle of the block with its mall.
        Site("taipei-101", .taiwan, 25.03367, 121.56481, isTower: true),
        Site("dadaocheng", .taiwan, 25.0568, 121.5078),
        Site("tamsui-river-mouth", .taiwan, 25.1825, 121.4105),
        Site("kaohsiung-harbour", .taiwan, 22.6175, 120.2815),
        Site("kaohsiung-dream-mall", .taiwan, 22.5951, 120.3069),
        Site("kaohsiung-eda", .taiwan, 22.7301, 120.4063),
        Site("taichung-opera", .taiwan, 24.1631, 120.6403),
        Site("taichung-central-park", .taiwan, 24.1866, 120.6540),
        Site("tainan-yonghua", .taiwan, 22.9917, 120.1849),
        // Two piers on Sun Moon Lake, together.
        Site("sun-moon-lake-shuishe", .taiwan, 23.8647, 120.9136, salvo: "sun-moon-lake"),
        Site("sun-moon-lake-ita-thao", .taiwan, 23.8482, 120.9317, salvo: "sun-moon-lake"),
        Site("hualien-shore", .taiwan, 23.9739, 121.6175),
        // Two barges on the harbour, together.
        Site("victoria-harbour-west", .hongKong, 22.2895, 114.1685, salvo: "victoria-harbour"),
        Site("victoria-harbour-east", .hongKong, 22.2885, 114.1810, salvo: "victoria-harbour"),
        Site("lantau-pennys-bay", .hongKong, 22.3130, 114.0413),
        Site("kobe-port", .kansai, 34.6795, 135.1885),
        Site("osaka-tempozan", .kansai, 34.6545, 135.4280),
        Site("osaka-sakurajima", .kansai, 34.6654, 135.4323),
        Site("kyoto-tower", .kansai, 34.9858, 135.7590),
        Site("fukuoka-momochi", .kyushu, 33.5960, 130.3515),
        Site("kanmon-strait", .kyushu, 33.9540, 130.9610),
        Site("nagasaki-harbour", .kyushu, 32.7425, 129.8685),
        Site("huis-ten-bosch", .kyushu, 33.0863, 129.7875),
        Site("rovaniemi-candle-bridge", .rovaniemi, 66.5018, 25.7365),
        Site("rovaniemi-arctic-circle", .rovaniemi, 66.5436, 25.8472),
    ]

    /// A site in a scene, metres.
    public struct Place: Hashable, Sendable {
        public let site: Site
        public let x: Float
        public let z: Float

        public init(site: Site, x: Float, z: Float) {
            self.site = site
            self.x = x
            self.z = z
        }
    }

    /// The sites on `world`'s map, in the scene whose origin is `origin`
    /// (``Map3DScene/originX``, in world units); none on a blank map.
    public static func places(in world: GameWorld, origin: (x: Double, y: Double)) -> [Place] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let region = WorldRegion(bounds: world.bounds), metre = Double(WorldCoordinate.unitsPerMetre)
        return sites.compactMap { site in
            let at = frame.worldPosition(latitude: site.latitude, longitude: site.longitude)
            guard (region.minX...region.maxX).contains(at.x), (region.minY...region.maxY).contains(at.y) else { return nil }
            return Place(site: site, x: Float((at.x - origin.x) / metre), z: Float((at.y - origin.y) / metre))
        }
    }

    // MARK: - What goes up

    public enum Flower: CaseIterable, Sendable {
        /// A ball, a second colour within it.
        case peony
        /// Gold, falling slowly in long branches.
        case willow
        /// Two rings, tilted.
        case ring
        /// Taipei 101's: outwards from the tower at eight heights, the
        /// highest first, falling as a curtain.
        case towerCascade
        /// Decision 2419: the finale's great one, high over the others:
        /// gold and silver, falling in long branches over the whole sky.
        case crown

        /// Its stars at the full look.
        var stars: Int {
            switch self {
            case .peony: 88
            case .willow: 72
            case .ring: 64
            case .towerCascade: Map3DNewYearFireworks.towerHeights.count * 18
            case .crown: 168
            }
        }

        /// How long its stars burn, seconds.
        var burns: Double {
            switch self {
            case .peony: 2.3
            case .willow: 4
            case .ring: 2
            case .towerCascade: 3 + Map3DNewYearFireworks.towerStep * Double(Map3DNewYearFireworks.towerHeights.count - 1)
            case .crown: 4.6
            }
        }

        /// The air's drag on a star (1/s), and the pull down on it, m/s²:
        /// a light star's, so it hangs rather than drops.
        var drag: Float {
            switch self {
            case .peony: 2
            case .willow: 1.6
            case .ring: 2.2
            case .towerCascade: 1.3
            case .crown: 1.5
            }
        }

        var pull: Float {
            switch self {
            case .peony: 9
            case .willow: 22
            case .ring: 7
            case .towerCascade: 24
            case .crown: 20
            }
        }

        /// Whether its stars draw long branches, glittering.
        var hangs: Bool { self == .willow || self == .crown }
    }

    /// The heights over the ground Taipei 101's fireworks come out of the
    /// tower at, metres, and how long after the one above each starts.
    static let towerHeights: [Float] = [460, 420, 380, 340, 300, 260, 220, 180]
    static let towerStep = 0.08
    /// How far from the tower's middle they start; its roof's height.
    static let towerSide: Float = 34
    static let towerTop: Float = 510

    /// When each flower of a salvo goes up, seconds from its beginning: one
    /// alone, one across from it, then the last two together.
    static let turns: [Double] = [0, 1, 2.1, 2.1]

    /// The heights over the ground or the sea the others burst at, metres.
    static let heights: ClosedRange<Float> = 120...260

    /// One flower of a salvo.
    struct Shell: Hashable {
        let flower: Flower
        let seed: UInt64
        /// From where it bursts to the site's middle, metres; how high over
        /// the ground; how far its stars reach.
        let east: Float
        let south: Float
        let height: Float
        let radius: Float
        /// Seconds from the salvo's beginning to its going up, and how long
        /// it climbs.
        let waits: Double
        let climbs: Double
        /// Where it goes up from, over the ground, metres.
        let from: Float
        let colours: (outer: UInt32, inner: UInt32)

        /// Seconds from the salvo's beginning until its last star is out.
        var ends: Double { waits + climbs + flower.burns }

        static func == (a: Shell, b: Shell) -> Bool { a.seed == b.seed && a.flower == b.flower }
        func hash(into hasher: inout Hasher) { hasher.combine(seed) }
    }

    /// When salvo `number` of the places named `salvo` begins, in seconds
    /// since the reference date.
    static func begins(_ number: Int, of salvo: String, _ mode: Mode) -> Double {
        let seed = Self.seed(salvo), turn = mode.turn
        let sway = Double(share(seed, UInt64(bitPattern: Int64(number)), mode == .show ? 1 : 2)) * 2 - 1
        return (Double(number) + Double(share(seed, 3, 0))) * turn.every + sway * turn.sway
    }

    /// The salvo in the air at `time` over the places named `salvo`, the
    /// last begun; every one is over before the next begins.
    static func salvo(of salvo: String, _ mode: Mode, at time: Double) -> (number: Int, seconds: Double) {
        var number = Int((time / mode.turn.every).rounded(.down)) + 1
        while begins(number, of: salvo, mode) > time { number -= 1 }
        return (number, time - begins(number, of: salvo, mode))
    }

    /// The flowers of salvo `number` at `site`.
    static func shells(at site: Site, _ mode: Mode, number: Int) -> [Shell] {
        let seed = mix(Self.seed(site.name) ^ mix(UInt64(bitPattern: Int64(number)) &+ (mode == .show ? 0 : 0x5EED)))
        let most = mode.flowers.upperBound - mode.flowers.lowerBound + 1
        let count = mode.flowers.lowerBound + min(Int(share(seed, 0, 0) * Float(most)), most - 1)
        let turned = share(seed, 0, 1) * 2 * .pi
        return (0..<count).map { place in
            let own = mix(seed &+ UInt64(place + 1))
            func at(_ low: Float, _ high: Float, _ use: UInt64) -> Float { low + (high - low) * share(own, use, 7) }
            if site.isTower, place == 0 {
                return Shell(flower: .towerCascade, seed: own, east: 0, south: 0, height: towerHeights[0], radius: 85, waits: 0, climbs: 0,
                             from: towerHeights[0], colours: Self.pairs[Int(at(0, Float(pairs.count) - 0.01, 6))])
            }
            let pick = at(0, 1, 1)
            let flower: Flower = pick < 0.45 ? .peony : pick < 0.72 ? .willow : .ring
            let height = site.isTower ? at(towerTop - 50, towerTop, 2) : at(flower == .willow ? 160 : heights.lowerBound, heights.upperBound, 2)
            let away = site.isTower ? at(0, 30, 3) : at(30, 90, 3), way = turned + [0, 0.5, 0.25, 0.75][place] * 2 * .pi
            return Shell(
                flower: flower, seed: own, east: cosf(way) * away, south: sinf(way) * away, height: height,
                // The higher, the wider, as the real shells.
                radius: min(height * 0.55, 135) * (flower == .willow ? 0.85 : 1),
                waits: turns[place] + Double(at(0, 0.3, 4)), climbs: Double(at(0.9, 1.2, 5)),
                from: site.isTower ? towerTop - 110 : 4,
                colours: flower == .willow ? (Map3DPalette.fireworkGold, Map3DPalette.fireworkGold) : pairs[Int(at(0, Float(pairs.count) - 0.01, 6))]
            )
        }
    }

    /// Decision 2419: the finale's rounds, one every 1.25 seconds from
    /// midnight on, the last so that all is dark again as it ends: two
    /// flowers each, every fourteenth round's first a ``Flower/crown``
    /// (the first round's with two more), and every fourth at Taipei 101
    /// the tower's own.
    static let finaleEvery = 1.25
    static let finaleRounds = 44
    static let crownEvery = 14
    static let cascadeEvery = 4

    /// Decision 2419: the finale's flowers at `site` that may be in the air
    /// `seconds` after midnight, their ``Shell/waits`` from midnight. The
    /// places of one salvo (`partners`, their number, and `place`, this
    /// one's among them) send each round's up between them. `isFull` false
    /// for the places behind the nearest: one flower a round.
    static func finaleShells(at site: Site, place: Int, of partners: Int, isFull: Bool = true, around seconds: Double) -> [Shell] {
        let last = Int((seconds / finaleEvery).rounded(.down))
        let first = Int(((seconds - 7) / finaleEvery).rounded(.down))
        guard last >= 0, first < finaleRounds else { return [] }
        return (max(first, 0)...min(max(last, 0), finaleRounds - 1)).flatMap { round -> [Shell] in
            let seed = mix(Self.seed(site.salvo) ^ mix(UInt64(round) &+ 0x2419))
            let turned = share(seed, 0, 1) * 2 * .pi, hasCrown = round % crownEvery == 0
            return (0..<(!isFull ? 1 : round == 0 ? 3 : 2)).compactMap { index -> Shell? in
                guard (round + index) % partners == place else { return nil }
                let own = mix(seed &+ UInt64(index + 1))
                func at(_ low: Float, _ high: Float, _ use: UInt64) -> Float { low + (high - low) * share(own, use, 7) }
                let waits = Double(round) * finaleEvery + (round == 0 ? 0 : Double(at(0, 0.3, 4)))
                let colours = pairs[Int(at(0, Float(pairs.count) - 0.01, 6))]
                if hasCrown, index == 0 {
                    return Shell(flower: .crown, seed: own, east: at(-20, 20, 3), south: at(-20, 20, 5), height: site.isTower ? at(600, 640, 2) : at(320, 380, 2),
                                 radius: 210, waits: waits, climbs: 1.6, from: site.isTower ? towerTop : 4,
                                 colours: (Map3DPalette.fireworkGold, Map3DPalette.fireworkIce))
                }
                if site.isTower, round % cascadeEvery == 0, index == (hasCrown ? 1 : 0) {
                    return Shell(flower: .towerCascade, seed: own, east: 0, south: 0, height: towerHeights[0], radius: 95, waits: waits, climbs: 0,
                                 from: towerHeights[0], colours: colours)
                }
                let height = site.isTower ? at(towerTop - 50, towerTop + 60, 2) : at(140, 280, 2)
                let away = site.isTower ? at(0, 60, 3) : at(30, 130, 3), way = turned + (index % 2 == 0 ? 0 : .pi)
                return Shell(flower: at(0, 1, 1) < 0.65 ? .peony : .ring, seed: own, east: cosf(way) * away, south: sinf(way) * away, height: height,
                             radius: min(height * 0.6, 150), waits: waits, climbs: Double(at(0.9, 1.2, 8)),
                             from: site.isTower ? towerTop - 110 : 4, colours: colours)
            }
        }
    }

    /// The colours of a flower and of its middle.
    static let pairs: [(outer: UInt32, inner: UInt32)] = [
        (Map3DPalette.fireworkRed, Map3DPalette.fireworkGold), (Map3DPalette.fireworkBlue, Map3DPalette.fireworkCream),
        (Map3DPalette.fireworkGold, Map3DPalette.fireworkRed), (Map3DPalette.fireworkIce, Map3DPalette.fireworkOrange),
        (Map3DPalette.fireworkGreen, Map3DPalette.fireworkYellow), (Map3DPalette.fireworkOrange, Map3DPalette.fireworkIce),
    ]

    // MARK: - The stars

    /// One spindle of light, as the shader reads it (``floats``).
    public struct Star: Hashable, Sendable {
        /// Its middle, in the scene.
        public var position: Map3DPoint
        /// Half its width, metres.
        public var width: Float
        /// From its middle to its bright tip, the way it flies.
        public var along: Map3DPoint
        /// How bright, 0 to 1.
        public var light: Float
        public var colour: UInt32
        /// How far it is still white-hot, 0 to 1.
        public var heat: Float

        /// Twelve floats: position and width, along and light, the colour
        /// it shows and one unused.
        public var floats: [Float] {
            func channel(_ shift: UInt32) -> Float {
                let own = Float((colour >> shift) & 0xFF) / 255, hot = Float((Map3DPalette.fireworkCream >> shift) & 0xFF) / 255
                return own + (hot - own) * heat
            }
            return [position.x, position.y, position.z, width, along.x, along.y, along.z, light, channel(0), channel(8), channel(16), 0]
        }
    }

    public static let floatsAStar = 12
    /// A spindle: eight triangles, six corners.
    public static let verticesAStar = 24
    /// The most stars in a frame, and on a light look.
    public static func mostStars(light: Bool) -> Int { light ? 384 : 768 }
    /// Whether the map draws half the stars: while a ride's look is the
    /// lightest (``Map3DRideTier/light``), on the lowest GPUs and Battery
    /// Saver (``Map3DQuality/tier(device:)``), and while it draws fewer
    /// pixels (Low Power Mode, a hot phone, frames over budget).
    public static func isLight(ride: Map3DRideTier?, tier: Map3DDeviceTier?, fewerPixels: Bool) -> Bool {
        fewerPixels || ride == .light || (tier ?? .lower) == .lower
    }

    /// The spindle no narrower than this for each metre from the eye, so it
    /// is never less than a pixel or two across.
    static let narrowest: Float = 0.001_5
    static let halfWidth: Float = 1.6
    /// The stars behind a climbing shell.
    static let tail = 4
    /// Over how many metres they fade in at the edge of the reach.
    static let fade: Float = 300
    /// Decision 2419: a place farther off than this has half its stars, as
    /// has every one behind the nearest and those of its salvo; so the whole
    /// 12 km holds no more than one place close by did.
    static let near: Float = 6_000

    /// The stars at `date` seen from `eye` in a light whose
    /// ``Map3DLighting/night`` is `night`, at most ``mostStars(light:)``,
    /// the nearest place's first. `light` halves each flower's stars;
    /// `still` is Reduce Motion. `ground` is the height under a point of the
    /// scene.
    public static func stars(
        at date: Date, gameSecond: Int64? = nil, switchedOn: Bool = true, still: Bool, night: Float, light: Bool = false, eye: Map3DPoint,
        places: () -> [Place], calendar: Calendar = WinterEvent.calendar(), ground: (_ x: Float, _ z: Float) -> Float
    ) -> [Star] {
        let dark = darkness(night)
        guard !still, dark > 0, let mode = mode(at: date, gameSecond: gameSecond, switchedOn: switchedOn, calendar: calendar) else { return [] }
        let near = places().map { place in
            (place: place, distance: (Map3DPoint(place.x, eye.y, place.z) - eye).length)
        }.filter { $0.distance < mode.reach }.sorted { $0.distance < $1.distance }
        guard !near.isEmpty else { return [] }
        let time = date.timeIntervalSinceReferenceDate, most = mostStars(light: light)
        let newYear = mode == .show ? sinceNewYear(date, calendar: calendar) : nil
        var stars: [Star] = []
        for (place, distance) in near {
            let isFirst = place.site.salvo == near[0].place.site.salvo, thin = isFirst && distance < Self.near ? 1 : 2
            let base = Map3DPoint(place.x, ground(place.x, place.z), place.z)
            // From the eye to its middle height: from straight above too, none too far.
            let away = (base + Map3DPoint(0, place.site.isTower ? towerTop : heights.upperBound, 0) - eye).length
            let shown = dark * min(max((mode.reach - away) / fade, 0), 1)
            guard shown > 0 else { continue }
            let up: [(shell: Shell, seconds: Double)]
            if let newYear, newYear >= 0, newYear < finale {
                let partners = near.map(\.place.site).filter { $0.salvo == place.site.salvo }.map(\.name).sorted()
                up = finaleShells(at: place.site, place: partners.firstIndex(of: place.site.name) ?? 0, of: partners.count, isFull: isFirst, around: newYear)
                    .map { ($0, newYear) }
            } else {
                let salvo = salvo(of: place.site.salvo, mode, at: time)
                up = shells(at: place.site, mode, number: salvo.number).filter { shell in
                    // None still up in the year's last seconds, nor from
                    // before the finale's end after it.
                    guard let newYear else { return true }
                    let began = newYear - salvo.seconds
                    return began + shell.ends <= -quiet || began + shell.waits >= finale
                }.map { ($0, salvo.seconds) }
            }
            for (shell, seconds) in up where seconds >= shell.waits && seconds < shell.ends {
                add(shell, at: seconds - shell.waits, over: base, shown: shown, light: light, thin: thin, eye: eye, to: &stars)
                if stars.count >= most { return Array(stars.prefix(most)) }
            }
        }
        return stars
    }

    /// `shell`'s stars `seconds` after it went up. Decision 2173: `scale`
    /// times as large, its distances, its stars and its fall alike.
    /// Decision 2419: one star of each `thin` (and half of those on a
    /// `light` look).
    static func add(
        _ shell: Shell, at seconds: Double, over base: Map3DPoint, shown: Float, light: Bool, thin: Int = 1, eye: Map3DPoint, scale: Float = 1, to stars: inout [Star]
    ) {
        let middle = base + Map3DPoint(shell.east, shell.height, shell.south) * scale
        let width = max(halfWidth * scale, (middle - eye).length * narrowest)
        guard seconds >= shell.climbs else {
            // Climbing, slower and slower, a fine tail behind it.
            for spark in 0..<tail {
                let u = Float((seconds - Double(spark) * 0.05) / shell.climbs)
                guard u > 0 else { break }
                let high = shell.from + (shell.height - shell.from) * (1 - (1 - u) * (1 - u))
                let speed = (shell.height - shell.from) * scale * 2 * (1 - u) / Float(shell.climbs), size = 1 - Float(spark) / Float(tail)
                stars.append(Star(position: base + Map3DPoint(shell.east, high, shell.south) * scale, width: width * 0.7 * size,
                                  along: Map3DPoint(0, max(min(speed * 0.04, 9 * scale), width) * size, 0),
                                  light: shown * 0.8 * size, colour: Map3DPalette.fireworkGold, heat: 0.4))
            }
            return
        }
        let count = shell.flower.stars, drag = shell.flower.drag, pull = shell.flower.pull * scale
        // A far place's on a light look: every fifth, not every fourth,
        // which would leave one of a ring's two out.
        for number in stride(from: 0, to: count, by: thin == 1 ? (light ? 2 : 1) : light ? 5 : 2) {
            let way = way(of: number, in: shell)
            let life = Float(shell.flower.burns - towerDelay(shell.flower, of: count - 1))
            let age = Float(seconds - shell.climbs - way.waits)
            guard age >= 0, age < life else { continue }
            // Thrown out against the air's drag, and falling.
            let slowed = expf(-drag * age), out = (1 - slowed) / drag
            let throwing = way.out * (shell.radius * scale * way.reach * drag)
            var velocity = throwing * slowed
            velocity.y -= pull / drag * (1 - slowed)
            var at = way.from * scale + throwing * out
            at.y -= pull / drag * (age - out)
            // Opens in a blink, and shrinks to nothing at the end.
            let size = min(age / 0.08 + 0.2, 1) * (1 - Map3DSeeThrough.smoothstep(0.55, 1, age / life))
            guard size > 0.01 else { continue }
            let speed = velocity.length, half = max(min(speed * (shell.flower.hangs ? 0.45 : 0.2), 30 * scale), width * 1.4) * size
            let ahead = speed > 1e-3 ? velocity * (half / speed) : Map3DPoint(0, half, 0)
            let twinkle = shell.flower.hangs || shell.flower == .towerCascade ? 0.78 + 0.22 * sinf(age * 17 + Float(number) * 2.4) : 1
            stars.append(Star(position: middle + at - ahead, width: width * size, along: ahead, light: shown * twinkle * (0.55 + 0.45 * size),
                              colour: way.isInner ? shell.colours.inner : shell.colours.outer, heat: max(0, 1 - age / 0.4) * 0.8))
        }
    }

    /// Where star `number` of `shell` starts from the shell's middle, the
    /// way it is thrown, how far of the shell's radius it reaches, and how
    /// long after the burst it starts.
    static func way(of number: Int, in shell: Shell) -> (from: Map3DPoint, out: Map3DPoint, reach: Float, waits: Double, isInner: Bool) {
        let own = UInt64(number), sway = share(shell.seed, own, 11)
        let turned = share(shell.seed, 0, 12) * 2 * .pi, golden = Float.pi * (3 - sqrtf(5))
        switch shell.flower {
        case .peony, .willow, .crown:
            // Even over a ball (a golden spiral), each a little off. The
            // light look takes every other one, still even.
            let up = 1 - 2 * (Float(number) + 0.5) / Float(shell.flower.stars), level = sqrtf(max(0, 1 - up * up))
            let angle = Float(number) * golden + turned
            var out = Map3DPoint(cosf(angle) * level, up, sinf(angle) * level)
            if shell.flower.hangs { out.y = out.y * 0.7 + 0.3 }
            let inner = shell.flower != .willow && (number / 2) % 3 == 0
            return (.zero, out, (inner ? 0.5 : 1) * (0.94 + 0.12 * sway), 0, inner)
        case .ring:
            // Two rings, each tilted its own way; pairs of stars in turn.
            let inner = (number / 2) % 2 == 1, half = Float(shell.flower.stars) / 2
            let place = Float(number / 4 * 2 + number % 2), angle = place / half * 2 * .pi + turned
            let tilt = (inner ? 1.15 : 0.4) + 0.35 * share(shell.seed, 1, 13), facing = turned + (inner ? 2 : 0)
            let flat = Map3DPoint(cosf(angle), sinf(angle) * sinf(tilt), sinf(angle) * cosf(tilt))
            let out = Map3DPoint(flat.x * cosf(facing) - flat.z * sinf(facing), flat.y, flat.x * sinf(facing) + flat.z * cosf(facing))
            return (.zero, out, inner ? 0.62 : 1, 0, inner)
        case .towerCascade:
            let each = shell.flower.stars / towerHeights.count, level = number / each
            let angle = (Float(number % each) + (level % 2 == 0 ? 0 : 0.5)) / Float(each) * 2 * .pi
            let level2D = Map3DPoint(cosf(angle), 0, sinf(angle))
            return (level2D * towerSide + Map3DPoint(0, towerHeights[level] - shell.height, 0),
                    level2D + Map3DPoint(0, 0.18, 0), 0.9 + 0.2 * sway, towerDelay(.towerCascade, of: number), level % 2 == 1)
        }
    }

    /// How long after the first star `number` of a cascade starts.
    private static func towerDelay(_ flower: Flower, of number: Int) -> Double {
        flower == .towerCascade ? Double(number / (flower.stars / towerHeights.count)) * towerStep : 0
    }

    // MARK: - Hashes

    static func seed(_ name: String) -> UInt64 {
        name.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// SplitMix64's finalizer.
    static func mix(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 up to 1, the same for the same three numbers.
    static func share(_ seed: UInt64, _ a: UInt64, _ b: UInt64) -> Float {
        Float(mix(mix(seed &+ a) &+ b) >> 40) / Float(1 << 24)
    }
}

/// Decision 2013: the fireworks' colours, all of them colours the palette
/// already had, named for what they are here.
extension Map3DPalette {
    static let fireworkGold = player
    static let fireworkCream = playerRoof
    static let fireworkRed = oceanParkCrownPink
    static let fireworkOrange = pushPullOrange
    static let fireworkYellow = emu800Yellow
    static let fireworkGreen = lime
    static let fireworkBlue = danhaiWave
    static let fireworkIce = water
}
