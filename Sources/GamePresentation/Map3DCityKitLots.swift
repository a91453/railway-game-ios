import Foundation

// Decision 1134 (PROC-WORKS, BUILDING-AUDIT §5): the game's own city
// lots of civic and industrial use (``Map3DScene/Builder/addCity``), up to
// now drawn only from decision 235's rules (a few boxes and roofs a lot),
// take the kits' models where the lot has room for them, as the player's
// own schools, hospitals and wharves do (decisions 361, 398, 963):
//
// - a school: the studio's classroom bar and gym (decision 963) with play
//   things on a lot of 36 m and more, the civic kit's primary school on
//   one of 24 m, its kindergarten on one of 16 m;
// - a clinic or public office of up to four storeys: the studio's
//   hospital (decision 963), or the civic kit's library beside its
//   clinic, its clinic beside a police post or a post office, its
//   community hall (decision 1173), or the clinic alone, as the lot has
//   room (a taller one stays decision 235's
//   block: no kit has a tower);
// - a fire station: the civic kit's, a police post beside it where there
//   is room;
// - a quarter of the factories (decision 235's arched warehouse with
//   containers) a works kit yard on a lot of 30 m and more: the repair
//   shed, the warehouse, the loading canopy, the gantry crane over a
//   container, a 40 ft box, the yard office and a forklift; the other
//   factories keep their halls, with a forklift and a pipe bundle before
//   a shed's doors close up.
//
// Close up the models; from farther (``Map3DScene/Builder/Target/standIn``
// and the far city) a box round each building, in its walls' and roof's
// colours, as the player's kit buildings are. Every colour is the kits'
// own, all of them ``Map3DPalette``'s.

extension Map3DScene.Builder {
    /// One kit layout for a city lot: its models together, built with +x
    /// its front, +y up and +z its right, its foot at 0; and the box round
    /// each building, with its roof's and walls' colours, drawn instead
    /// from farther.
    struct CityKitLayout {
        typealias Part = (model: Map3DModelPack.Model, x: Float, right: Float, angle: Float, colours: (top: UInt32, side: UInt32)?)

        var mesh: Map3DMesh
        var boxes: [(centre: Map3DPoint, length: Float, width: Float, height: Float, top: UInt32, side: UInt32)]
        /// The side of the smallest lot it stands on.
        var lot: Float
        /// The paving under the whole lot, if any (a civic lot's
        /// forecourt; a factory's yard is its own).
        var pad: UInt32?
        /// Decision 1437: its place in ``cityKitLayouts``, the prototype
        /// its models are drawn from close up (``Map3DCityKitPrototypes``);
        /// `nil` for a layout not among them, which is copied into the
        /// chunk's closest detail as before.
        var prototype: Int?

        /// `parts`' models, each at `x` ahead and `right` of the middle,
        /// turned `angle` (StationKitBuilder's), boxed from farther in
        /// `colours` if it has them (none for a crane, a canopy or a
        /// vehicle, which a solid box would misrepresent).
        init(lot: Float, pad: UInt32? = Map3DPalette.forecourt, _ parts: [Part]) {
            self.lot = lot
            self.pad = pad
            var builder = StationKitBuilder()
            boxes = []
            for part in parts {
                builder.add(part.model, at: Map3DPoint(part.x, 0, part.right), angle: part.angle)
                guard let colours = part.colours,
                      let box = PlacedKitLayout.box(round: part.model, x: part.x, right: part.right, lift: 0, angle: part.angle) else { continue }
                boxes.append((box.centre, box.length, box.width, box.height, colours.top, colours.side))
            }
            mesh = builder.mesh
        }
    }

    /// The corners of the paving under a lot `lot` metres across at `base`.
    static func cityKitFootprint(base: Map3DPoint, lot: Float) -> [Map3DPoint] {
        let half = lot / 2 + 1
        return [Map3DPoint(-half, 0, -half), Map3DPoint(-half, 0, half), Map3DPoint(half, 0, half), Map3DPoint(half, 0, -half)].map { base + $0 }
    }

    /// Decision 1173: whether a kit layout may stand on the lot `lot`
    /// metres across at `base`: the drawn ground under its paving falls no
    /// more than ``parkFall`` (decision 1171's, for a park's scene). On a
    /// steeper lot decision 235's building stands, as before decision 1134.
    mutating func cityKitLotHolds(base: Map3DPoint, lot: Float) -> Bool {
        let ground = parkGround(Self.cityKitFootprint(base: base, lot: lot))
        return ground.high - ground.low <= Self.parkFall
    }

    /// Lays `layout` on the lot `lot` metres across at `base`, its front
    /// along `forward`: its paving at every distance, its models close up,
    /// its boxes from farther, a shadow under each box.
    /// Decision 1173: on the highest drawn ground under its paving (read
    /// every 2 m), not at `base`'s own height, the ground at the lot's
    /// middle, which the ground rose over on the lot's higher side: a
    /// door's step and the paving went under it. Where the ground falls
    /// under the lot, a wall round the paving down to under the lowest
    /// (decision 1162's standing, as decision 1171's parks). A layout with
    /// no paving of its own (the factory's yard, laid by the factory at
    /// `base`) stands at `base` as before.
    mutating func addCityKitLayout(_ layout: CityKitLayout, base middle: Map3DPoint, lot: Float, forward: Map3DPoint) {
        let right = forward.cross(.up)
        let footprint = Self.cityKitFootprint(base: middle, lot: lot)
        var base = middle
        if let pad = layout.pad {
            let ground = parkGround(footprint)
            base.y = ground.high
            let corners = footprint.map { Map3DPoint($0.x, base.y + 0.03, $0.z) }
            mesh(at: base) { mesh in
                mesh.addQuad(corners[0], corners[1], corners[2], corners[3], color: pad, paint: Self.paving)
                if ground.high - ground.low > Self.parkWallLeast {
                    Self.addParkWall(to: &mesh, round: footprint, top: base.y + 0.03, bottom: ground.low - LandmarkMesh.plinthTuck)
                }
            }
        }
        let saved = target
        if saved != .far {
            target = .close
            // Decision 1437: an instance of the layout's prototype, not a
            // copy of its models, where it can be drawn so.
            if !addCityKitInstance(layout, base: base, forward: forward) {
                mesh(at: base) { $0.append(layout.mesh, at: base, forward: forward) }
            }
            target = .standIn
        }
        mesh(at: base) { mesh in
            for box in layout.boxes {
                mesh.addBox(base: base + forward * box.centre.x + right * box.centre.z, forward: forward, length: box.length,
                            width: box.width, height: box.height, top: box.top, side: box.side)
            }
        }
        target = saved
        for box in layout.boxes {
            addShadow(centre: base + forward * box.centre.x + right * box.centre.z, forward: forward, length: box.length, width: box.width,
                      spread: 3, darkness: 0.3)
        }
    }

    // MARK: Civic lots

    /// The layout a civic lot `lot` metres across draws for `pick` (0 up
    /// to 0.45 a school, to 0.85 a clinic or office of `floors` storeys,
    /// above a fire station) and `look` (0 up to 1, which of the ones
    /// that fit); `nil` where none fits and decision 235's building
    /// stands.
    static func civicKitLayout(lot: Float, pick: Float, floors: Int, look: Float) -> CityKitLayout? {
        let fits: [CityKitLayout]
        if pick < 0.45 {
            fits = [cityKitSchools.first { $0.lot <= lot }].compactMap { $0 }
        } else if pick < 0.85 {
            guard floors <= 4 else { return nil }
            // The largest layouts that fit, of the same size.
            let largest = cityKitOffices.first { $0.lot <= lot }?.lot
            fits = cityKitOffices.filter { $0.lot == largest || ($0.lot <= lot && $0.lot >= (largest ?? 0) - 3) }
        } else {
            fits = [cityKitFireStations.first { $0.lot <= lot }].compactMap { $0 }
        }
        guard !fits.isEmpty else { return nil }
        return fits[min(Int(look * Float(fits.count)), fits.count - 1)]
    }

    /// The studio's models (decision 963), each turned as the player's.
    private static func studio(_ name: String, _ x: Float, _ right: Float, angle: Float = Map3DPlayerShopOffice.frontTurn,
                               _ colours: (top: UInt32, side: UInt32)) -> [CityKitLayout.Part] {
        guard let model = Map3DPlayerSchoolHospital.model(name) else { return [] }
        return [(model, x, right, angle, colours)]
    }

    private static func civic(_ part: Map3DCivicKit.Part, _ x: Float, _ right: Float,
                              _ colours: (top: UInt32, side: UInt32)) -> CityKitLayout.Part {
        (Map3DCivicKit.model(for: part), x, right, 0, colours)
    }

    private static func play(_ part: Map3DParkKit.Part, _ x: Float, _ right: Float, _ angle: Float = 0) -> CityKitLayout.Part {
        (Map3DParkKit.model(for: part), x, right, angle, nil)
    }

    /// Each civic kit building's roof and walls, for its box.
    private static let clinicColours = (top: Map3DPalette.concrete, side: Map3DPalette.schoolWalls)
    private static let hallColours = (top: Map3DPalette.terracottaTile, side: Map3DPalette.schoolWalls)
    private static let municipalHallColours = (top: Map3DPalette.patinaGreen, side: Map3DPalette.limestoneWarm)
    private static let policeColours = (top: Map3DPalette.canopy, side: Map3DPalette.tileWhite)
    private static let postColours = (top: Map3DPalette.patinaGreen, side: Map3DPalette.tileWhite)
    private static let libraryColours = (top: Map3DPalette.concrete, side: Map3DPalette.schoolWalls)
    private static let fireColours = (top: StationKitBuilder.civicRed, side: StationKitBuilder.white)
    private static let classroomColours = (top: Map3DPalette.canopy, side: Map3DPalette.playerRoof)

    /// Schools, the largest first: the studio's school along the front
    /// (32.4 m) with its gym side on at the back left, its door to the
    /// play things at the back right; the civic kit's primary school; its
    /// kindergarten.
    private static func schoolLayouts() -> [CityKitLayout] {
        var layouts: [CityKitLayout] = []
        let school = studio(Map3DPlayerSchoolHospital.schoolName, 10, 0, (top: Map3DPalette.terracottaTile, side: Map3DPalette.schoolWalls))
        let gym = studio(Map3DPlayerSchoolHospital.gymName, -9.2, -5.4, angle: 0, (top: Map3DPalette.gymGreen, side: Map3DPalette.schoolWalls))
        if !school.isEmpty, !gym.isEmpty {
            layouts.append(CityKitLayout(lot: 36, school + gym + [play(.slide, -2.5, 12.5), play(.swingSet, -7.5, 12.5),
                                                                   play(.climbingFrame, -11.5, 12.5), play(.sandpit, -15.4, 12.5)]))
        }
        layouts.append(CityKitLayout(lot: 24, [civic(.primarySchool, 0, 0, classroomColours)]))
        layouts.append(CityKitLayout(lot: 16, [civic(.kindergarten, 0, 0, classroomColours)]))
        return layouts
    }

    /// Clinics and public offices, the largest first: the studio's
    /// hospital with tables either side of its drive (as the player's);
    /// the library beside the clinic; the clinic beside a police post or
    /// a post office; the community hall; the clinic alone.
    private static func officeLayouts() -> [CityKitLayout] {
        var layouts: [CityKitLayout] = []
        let hospital = studio(Map3DPlayerSchoolHospital.hospitalName, -1, 0, (top: Map3DPalette.cityRoofs[5].color, side: Map3DPalette.tileWhite))
        if !hospital.isEmpty {
            layouts.append(CityKitLayout(lot: 30, hospital + [(Map3DCivicKit.model(for: .umbrellaTable), 12, -10, 0, nil),
                                                              (Map3DCivicKit.model(for: .umbrellaTable), 12, 10, 0, nil)]))
        }
        layouts.append(CityKitLayout(lot: 33, [civic(.library, 0, -7.5, libraryColours), civic(.clinic, 0, 8.5, clinicColours)]))
        layouts.append(CityKitLayout(lot: 26, [civic(.clinic, 0, -6.5, clinicColours), civic(.policePost, 0, 6, policeColours)]))
        layouts.append(CityKitLayout(lot: 26, [civic(.clinic, 0, -6.5, clinicColours), civic(.postOffice, 0, 6.5, postColours)]))
        // Decision 1669: Wave B3-B colonnaded municipal hall (18 × 15 m) on
        // medium civic office lots (22–25 m), preserving the 16 m community
        // hall and 13 m clinic tiers below it.
        if let municipalHall = Map3DCivicWave2.municipalHall {
            layouts.append(CityKitLayout(lot: 22, [(municipalHall, 0, 0, 0, municipalHallColours)]))
        }
        // Decision 1173: the community hall, on a lot the paired offices do
        // not fit; the clinic alone is the other such a lot may draw.
        layouts.append(CityKitLayout(lot: 16, [civic(.communityHall, 0, 0, hallColours)]))
        layouts.append(CityKitLayout(lot: 13, [civic(.clinic, 0, 0, clinicColours)]))
        return layouts.sorted { $0.lot > $1.lot }
    }

    /// Fire stations, the largest first: with a police post beside it,
    /// and alone.
    private static func fireStationLayouts() -> [CityKitLayout] {
        [
            CityKitLayout(lot: 28, [civic(.fireStation, 0, -6.5, fireColours), civic(.policePost, 0, 7.5, policeColours)]),
            CityKitLayout(lot: 15, [civic(.fireStation, 0, 0, fireColours)]),
        ]
    }

    // MARK: Factory lots

    private static func works(_ part: Map3DWorksKit.Part, _ x: Float, _ right: Float, _ angle: Float = 0,
                              _ colours: (top: UInt32, side: UInt32)? = nil) -> CityKitLayout.Part {
        (Map3DWorksKit.model(for: part), x, right, angle, colours)
    }

    /// A container in the freight trains' far recipe (as decision 837's
    /// yard stacks them), `length` along its own +x.
    private static func container(length: Float, colour: UInt32) -> Map3DModelPack.Model {
        var kit = StationKitBuilder()
        kit.container(x: 0, length: length, colour: colour, far: true, deck: 0)
        return .flat(named: "city-container", from: kit.mesh)
    }

    /// The works kit's yard on a lot of 30 m: at the back the repair shed
    /// and the warehouse, their doors to the front; before them the
    /// loading canopy, the gantry crane over a 20 ft box, a 40 ft box
    /// along the right, the yard office at the front and a forklift.
    private static func worksYardLayout() -> CityKitLayout {
        let wall = Map3DPalette.concreteWalls[0]
        let ochre = Map3DContainerWagon.ochre, rust = Map3DContainerWagon.rust
        var parts: [CityKitLayout.Part] = [
            works(.maintenanceShed, -7.5, -9, 0, (top: Map3DPalette.canopy, side: wall)),
            works(.warehouse, -8, 5, 0, (top: Map3DPalette.roof, side: wall)),
            works(.loadingCanopy, 6, -9),
            works(.gantryCrane, 7, 7),
            (container(length: 6.058, colour: ochre), 7, 7, 0, (top: ochre, side: ochre)),
            (container(length: 12.192, colour: rust), 6, 13, 0, (top: rust, side: rust)),
            works(.containerOffice, 12.5, 0, 0, (top: Map3DPalette.roof, side: StationKitBuilder.white)),
            works(.forklift, 2.5, 1, .pi / 2),
            // Decision 1664: Wave A2 cargo crates and Wave A1 gate barrier on the apron.
            works(.ibcTank, 13.0, -7.0, .pi / 2),
        ]
        if let barrier = Map3DStreetFurnitureWaveA1.parkingBarrier {
            parts.append((barrier, 13.8, 6.0, .pi / 2, nil))
        }
        return CityKitLayout(lot: 30, pad: nil, parts)
    }

    // MARK: Prototypes

    /// Decision 1437: every kit layout a city lot draws, each numbered by
    /// its place here (``CityKitLayout/prototype``): the schools, the
    /// clinics and offices, the fire stations (each the largest first, as
    /// ``civicKitLayout(lot:pick:floors:look:)`` reads them) and the works
    /// yard.
    static let cityKitLayouts: [CityKitLayout] = numberedCityKits.all

    /// Each layout made once, numbered, and where each kind's run of them
    /// lies in ``cityKitLayouts``.
    private static let numberedCityKits: (all: [CityKitLayout], schools: Range<Int>, offices: Range<Int>, fireStations: Range<Int>) = {
        let schools = schoolLayouts(), offices = officeLayouts(), fireStations = fireStationLayouts()
        var all = schools + offices + fireStations + [worksYardLayout()]
        for index in all.indices { all[index].prototype = index }
        let officesFrom = schools.count, fireStationsFrom = officesFrom + offices.count
        return (all, 0..<officesFrom, officesFrom..<fireStationsFrom, fireStationsFrom..<(fireStationsFrom + fireStations.count))
    }()

    static let cityKitSchools: [CityKitLayout] = Array(cityKitLayouts[numberedCityKits.schools])
    static let cityKitOffices: [CityKitLayout] = Array(cityKitLayouts[numberedCityKits.offices])
    static let cityKitFireStations: [CityKitLayout] = Array(cityKitLayouts[numberedCityKits.fireStations])
    static let cityKitWorksYard: CityKitLayout = cityKitLayouts[cityKitLayouts.count - 1]

    /// Close up, before a factory shed's doors: a forklift facing them,
    /// its middle 2.6 m out, and a pipe bundle along the doors 1.5 m out
    /// by the shed's corner (``cityKitPipesOffset(hallWidth:)``), each
    /// built with +x away from the doors.
    static let cityKitForklift: Map3DMesh = {
        var builder = StationKitBuilder()
        // The forklift's forks (its +x) to the doors behind it.
        builder.add(Map3DWorksKit.model(for: .forklift), at: Map3DPoint(2.6, 0, 0), angle: .pi)
        return builder.mesh
    }()

    static let cityKitPipes: Map3DMesh = {
        var builder = StationKitBuilder()
        builder.add(Map3DWorksKit.model(for: .pipeBundle), at: Map3DPoint(1.5, 0, 0), angle: .pi / 2)
        return builder.mesh
    }()

    /// How far right of the shed's middle the pipe bundle lies: by its
    /// corner, clear of the forklift.
    static func cityKitPipesOffset(hallWidth: Float) -> Float { hallWidth / 2 - 2.5 }

    /// The deepest apron before a shed's doors the forklift and the pipes
    /// need, and the narrowest shed.
    static let cityKitApronDepth: Float = 4.5
    static let cityKitApronWidth: Float = 9
}
