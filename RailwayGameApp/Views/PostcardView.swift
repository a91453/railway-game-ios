import GameCore
import GamePresentation
import SwiftUI

/// The postcard's map, worked out off the main actor (decision 215, v2):
/// the route map's strokes, dots and names, and on a real-world map the sea.
struct PostcardMap: Sendable {
    let network: PostcardNetwork
    let sea: PostcardSea?

    init(world: GameWorld, water: WaterGrid?) {
        let postcard = NetworkPostcard(world: world, companyName: "", in: .english)
        let frame = PostcardLayout.parts(of: postcard).map
        let size = ScreenSize(width: frame.width, height: frame.height)
        let projection = PostcardProjection(region: postcard.region, size: size)
        network = PostcardNetwork(world: world, lines: LineMap(world: world), projection: projection, size: size)
        if let water, let realWorld = RealWorldFrame(world: world) {
            sea = PostcardSea(water: water, frame: realWorld, projection: projection, size: size)
        } else {
            sea = nil
        }
    }
}

/// The network postcard (decision 215): the card itself, laid out by
/// ``PostcardLayout`` at its own size, so the picture shared is the same on
/// every device. v2 (the planning session's choice C, 2026-10-14): the
/// station master's head beside the title, inside the card; the map framed
/// to the network, drawn as a route map (``PostcardNetwork``: the lines
/// side by side, the stations as dots, the names on plates off the lines),
/// on the game's own ground (the town on its own map, the sea on a
/// real-world one); the legend and at most three figures beside a tall
/// network or under a wide one. It is never Apple's or OpenStreetMap's base
/// map, which cannot be drawn into a picture; ``NetworkPostcard/credit``
/// keeps the railways' credit on a real-world map.
///
/// Decision 2353: `style` says which map: the one above, or the network as
/// an official route map (``PostcardSchematicPoster``) on plain paper.
struct PostcardCard: View {
    let postcard: NetworkPostcard
    let world: GameWorld
    var style = PostcardMapStyle.geographic
    let map: PostcardMap?
    var schematic: PostcardSchematicPoster?
    let skyline: CitySkyline?
    /// What the card's few words of its own are written in.
    var language = DisplayLanguage.english
    @Environment(\.regionStyle) private var region
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let parts = PostcardLayout.parts(of: postcard, style: style, schematic: schematic?.shape)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: PostcardLayout.cornerRadius)
                .fill(Theme.panel)
            stationMaster
            // Decision 2173: the opening's rosette, for its driver's badge.
            if postcard.hasOpeningMark {
                Image(decorative: OpeningStationMaster.rosetteImageName)
                    .resizable()
                    .frame(width: PostcardLayout.openingMark.width, height: PostcardLayout.openingMark.height)
                    .offset(x: PostcardLayout.openingMark.x, y: PostcardLayout.openingMark.y)
            }
            text(postcard.title, in: PostcardLayout.title(hasOpeningMark: postcard.hasOpeningMark), size: PostcardLayout.titleSize, weight: .heavy, colour: Theme.textPrimary)
            text(postcard.subtitle, in: PostcardLayout.subtitle, size: PostcardLayout.subtitleSize, weight: .medium, colour: Theme.textSecondary)
            Group {
                switch style {
                case .geographic: mapView
                case .schematic: schematicView
                }
            }
            .frame(width: parts.map.width, height: parts.map.height)
            .clipShape(RoundedRectangle(cornerRadius: PostcardLayout.mapCornerRadius))
            .overlay(RoundedRectangle(cornerRadius: PostcardLayout.mapCornerRadius).strokeBorder(Palette.ink, lineWidth: 1.7))
            .offset(x: parts.map.x, y: parts.map.y)
            ForEach(Array(zip(parts.legend, postcard.legendEntries(slots: parts.legend.count)).enumerated()), id: \.offset) { _, entry in
                legend(entry.1, in: entry.0)
            }
            ForEach(Array(zip(parts.figures, postcard.figures).enumerated()), id: \.offset) { _, entry in
                figure(entry.1, in: entry.0)
            }
            if !postcard.credit.isEmpty {
                text(postcard.credit, in: PostcardLayout.credit, size: PostcardLayout.creditSize, weight: .regular, colour: Theme.textSecondary)
            }
            text(postcard.wordmark, in: PostcardLayout.wordmark, size: PostcardLayout.wordmarkSize, weight: .heavy, colour: Theme.primary, tracking: 1, alignment: .trailing)
        }
        .frame(width: PostcardLayout.size.width, height: PostcardLayout.size.height)
        .overlay(RoundedRectangle(cornerRadius: PostcardLayout.cornerRadius).strokeBorder(Palette.ink, lineWidth: PostcardLayout.border))
        .clipShape(RoundedRectangle(cornerRadius: PostcardLayout.cornerRadius))
    }

    private func text(
        _ words: String, in frame: PostcardLayout.Frame, size: Double, weight: Font.Weight, colour: Color, tracking: Double = 0,
        alignment: Alignment = .leading
    ) -> some View {
        Text(verbatim: words)
            .font(.system(size: size, weight: weight))
            .tracking(tracking)
            .foregroundStyle(colour)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(width: frame.width, height: frame.height, alignment: alignment)
            .offset(x: frame.x, y: frame.y)
    }

    private func figure(_ figure: NetworkPostcard.Figure, in frame: PostcardLayout.Frame) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: figure.value)
                .font(.system(size: PostcardLayout.figureValueSize, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: figure.label)
                .font(.system(size: PostcardLayout.figureLabelSize, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 10)
        .frame(width: frame.width, height: frame.height, alignment: .leading)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 8))
        .offset(x: frame.x, y: frame.y)
    }

    /// A line's badge (decision 216) and name, or how many more lines.
    private func legend(_ entry: NetworkPostcard.LegendEntry, in frame: PostcardLayout.Frame) -> some View {
        HStack(spacing: 5) {
            switch entry {
            case .line(let line):
                LineCodeBadge(code: line.code, color: Palette.lineColor(line.id, custom: line.color, among: world.lines), size: .small)
                Text(verbatim: line.name)
            case .more(let count):
                // Decision 2610: a chip, as the figures stand on.
                Text(verbatim: "+\(count)")
                    .font(.system(size: PostcardLayout.legendSize - 0.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .frame(height: 14)
                    .background(Theme.chip, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.textPrimary.opacity(0.25), lineWidth: 0.5))
            }
        }
        .font(.system(size: PostcardLayout.legendSize, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 4)
        .frame(width: frame.width, height: frame.height, alignment: .leading)
        .offset(x: frame.x, y: frame.y)
    }

    /// The ground (layers 10–15 of `docs/MAP_LAYERS.md`: the land and, on
    /// the game's own map, the town), the sea on a real-world map, then the
    /// route map: at noon, with no trains, waits, counts or rings.
    private var mapView: some View {
        Canvas { context, size in
            let projection = PostcardProjection(region: postcard.region, size: ScreenSize(width: size.width, height: size.height))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.land))
            MapArt.drawBase(
                bounds: world.bounds, drawsLand: true, skyline: skyline, growth: nil, growthOnly: false, layer: nil,
                projection: projection, in: context
            )
            guard let map else { return }
            if let sea = map.sea {
                var water = Path()
                for run in sea.runs {
                    // A hair over a cell, so the cells meet without seams.
                    water.addRect(CGRect(
                        x: Double(run.columns.lowerBound) * sea.cell, y: Double(run.row) * sea.cell,
                        width: Double(run.columns.count) * sea.cell + 0.05, height: sea.cell + 0.05
                    ))
                }
                context.fill(water, with: .color(Palette.water))
            }
            drawNetwork(map.network, in: context)
        }
    }

    private func drawNetwork(_ network: PostcardNetwork, in context: GraphicsContext) {
        func path(_ points: [ScreenPoint]) -> Path {
            var path = Path()
            path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
            return path
        }
        let round = { (width: Double) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        for edge in network.track {
            context.stroke(path(edge), with: .color(Palette.track), style: round(PostcardNetwork.trackWidth))
        }
        let density = network.density
        for stroke in network.strokes {
            context.stroke(path(stroke.points), with: .color(Palette.markerFill), style: round(network.lineWidth + density.casing))
        }
        for stroke in network.strokes {
            context.stroke(path(stroke.points), with: .color(Palette.lineColor(stroke.line, custom: stroke.color, among: world.lines)), style: round(network.lineWidth))
        }
        for label in network.labels {
            if let leader = label.leader {
                context.stroke(path(leader), with: .color(Palette.ink), lineWidth: 0.8)
            }
        }
        // Decision 2610: the ends and interchanges over all the others.
        for dot in network.dots.filter({ !$0.isHub }) + network.dots.filter(\.isHub) {
            let capsule = path([dot.from, dot.to])
            let radius = dot.isHub ? density.hubDotRadius : density.plainDotRadius
            let edge = dot.isHub ? density.hubDotEdge : density.plainDotEdge
            context.stroke(capsule, with: .color(Palette.ink.opacity(dot.isHub ? 1 : density.plainDotEdgeOpacity)), style: round(2 * (radius + edge)))
            context.stroke(capsule, with: .color(Palette.markerFill), style: round(2 * radius))
        }
        for label in network.labels {
            let rect = CGRect(x: label.frame.x, y: label.frame.y, width: label.frame.width, height: label.frame.height)
            // Decision 205's name plate: the land at 80 %, corners of 3.
            let plate = Path(roundedRect: rect, cornerRadius: label.isHub ? PostcardNetwork.hubPlateCorner : PostcardNetwork.plateCorner)
            context.fill(plate, with: .color(Palette.land.opacity(label.isHub ? PostcardNetwork.hubPlateOpacity : PostcardNetwork.plateOpacity)))
            if label.isHub {
                context.stroke(plate, with: .color(Palette.ink.opacity(PostcardNetwork.hubPlateEdgeOpacity)), lineWidth: PostcardNetwork.hubPlateEdge)
            }
            context.draw(
                Text(verbatim: label.name).font(.system(size: density.labelSize, weight: label.isHub ? .bold : .semibold)).foregroundStyle(Palette.ink),
                at: CGPoint(x: rect.midX, y: rect.midY)
            )
        }
    }

    /// The network as an official route map (decision 2353), on paper: no
    /// land, no sea.
    private var schematicView: some View {
        let isDark = colorScheme == .dark
        return Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.postcardPaper))
            if let schematic { Self.drawSchematic(schematic.drawing, lines: world.lines, isDark: isDark, in: context) }
        }
        .overlay {
            if schematic?.isEmpty == true {
                Text(verbatim: PostcardSchematicPoster.emptyNote(in: language))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .padding(20)
            }
        }
    }

    private static func drawSchematic(_ drawing: PostcardSchematic, lines: [ServiceLine], isDark: Bool, in context: GraphicsContext) {
        func point(_ point: ScreenPoint) -> CGPoint { CGPoint(x: point.x, y: point.y) }
        func path(_ stroke: PostcardSchematic.Stroke) -> Path {
            let outline = stroke.outline
            var path = Path()
            path.move(to: point(outline.start))
            for step in outline.steps {
                switch step {
                case .line(let end): path.addLine(to: point(end))
                case .curve(let first, let second, let end): path.addCurve(to: point(end), control1: point(first), control2: point(second))
                }
            }
            if stroke.isClosed { path.closeSubpath() }
            return path
        }
        let round = { (width: Double) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        // Decision 2452: each line in the colour the map draws it in.
        let palette = LinePalette.current
        func drawn(_ line: Int, _ rgb: Int) -> Int {
            palette.drawnColor(of: LineID(rawValue: line), custom: LineColor(rgb: rgb), among: lines)
        }
        // Every edge under every line, so no edge crosses a line beside it.
        let strokes = drawing.strokes.map { (path: path($0), width: $0.width, rgb: drawn($0.line, $0.rgb)) }
        for stroke in strokes where PostcardSchematicPoster.needsEdge(rgb: stroke.rgb, onDarkPaper: isDark) {
            context.stroke(stroke.path, with: .color(Palette.ink), style: round(stroke.width + 2 * PostcardSchematicPoster.faintEdge))
        }
        for stroke in strokes {
            context.stroke(stroke.path, with: .color(Palette.rgb(stroke.rgb)), style: round(stroke.width))
        }
        for label in drawing.labels {
            if let leader = label.leader {
                var line = Path()
                line.addLines(leader.map(point))
                context.stroke(line, with: .color(Palette.ink), lineWidth: 0.8)
            }
        }
        // Decision 2610: the interchanges and ends over all the others.
        let density = drawing.density
        for dot in drawing.dots.filter({ !$0.isHub }) + drawing.dots.filter(\.isHub) {
            var capsule = Path()
            capsule.addLines([point(dot.from), point(dot.to)])
            let radius = dot.isHub ? density.hubDotRadius : density.plainDotRadius
            let edge = dot.isHub ? density.hubDotEdge : density.plainDotEdge
            // The edge half inside and half outside the radius: the room the
            // names were kept out of.
            context.stroke(capsule, with: .color(Palette.ink), style: round(2 * radius + edge))
            context.stroke(capsule, with: .color(Palette.markerFill), style: round(2 * radius - edge))
        }
        for badge in drawing.badges {
            let rect = CGRect(x: badge.frame.x, y: badge.frame.y, width: badge.frame.width, height: badge.frame.height)
            let rgb = drawn(badge.line, badge.rgb), shape = Path(roundedRect: rect, cornerRadius: 2.5)
            context.fill(shape, with: .color(Palette.rgb(rgb)))
            if PostcardSchematicPoster.needsEdge(rgb: rgb, onDarkPaper: isDark) {
                context.stroke(shape, with: .color(Palette.ink), lineWidth: PostcardSchematicPoster.faintEdge * 2)
            }
            let ink = LineBadge.wantsDarkMark(on: rgb) ? Palette.rgb(0x262C57) : Color.white
            draw(
                Text(verbatim: badge.code).font(.system(size: density.badgeSize, weight: .heavy, design: .rounded)).foregroundStyle(ink),
                in: badge.frame, clockwise: 0, context
            )
        }
        for label in drawing.labels {
            draw(
                Text(verbatim: label.name).font(.system(size: density.labelSize, weight: label.isHub ? .bold : .semibold)).foregroundStyle(Palette.ink),
                in: label.frame, clockwise: label.clockwiseDegrees, on: Palette.postcardPaper.opacity(PostcardSchematicPoster.haloOpacity), context
            )
        }
    }

    /// `text` in the middle of `frame`, turned about it, and made smaller
    /// where its letters are wider than the frame was reckoned for; on a
    /// plate of `halo`, if any.
    private static func draw(_ text: Text, in frame: PostcardLayout.Frame, clockwise degrees: Double, on halo: Color? = nil, _ context: GraphicsContext) {
        var context = context
        let resolved = context.resolve(text)
        let width = resolved.measure(in: CGSize(width: 10_000, height: 10_000)).width
        context.translateBy(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2)
        context.rotate(by: .degrees(degrees))
        if let halo {
            let inset = PostcardSchematicPoster.haloInset
            let plate = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height).insetBy(dx: inset, dy: inset)
            context.fill(Path(roundedRect: plate, cornerRadius: 3), with: .color(halo))
        }
        if width > frame.width { context.scaleBy(x: frame.width / width, y: frame.width / width) }
        context.draw(resolved, at: .zero)
    }

    /// The station master's head (``StationMasterAvatar``'s zoom), happy,
    /// in a rounded square beside the title: inside the card, over nothing.
    private var stationMaster: some View {
        let frame = PostcardLayout.stationMaster
        let corner = RoundedRectangle(cornerRadius: PostcardLayout.stationMasterCornerRadius)
        // Decision 884: in its Christmas hat during the winter event.
        let decorations = UserDefaults.standard.object(forKey: WinterEvent.decorationsKey) as? Bool ?? true
        return Image(region.stationMasterArt + StationMasterMood.happy.rawValue + WinterStationMaster.outfit(at: Date(), switchedOn: decorations))
            .resizable()
            .scaledToFill()
            .frame(width: frame.width, height: frame.height)
            .scaleEffect(1.45, anchor: UnitPoint(x: 0.44, y: 0.3))
            .clipShape(corner)
            .overlay(corner.strokeBorder(Palette.ink, lineWidth: 1.5))
            .offset(x: frame.x, y: frame.y)
    }
}

/// The light and dark postcards (decision 215).
/// A postcard scaled down to the width its reader gives, from the top
/// (the postcard sheet and a shared network's).
struct PostcardCardFit: View {
    let postcard: NetworkPostcard
    let world: GameWorld
    var style = PostcardMapStyle.geographic
    let map: PostcardMap?
    var schematic: PostcardSchematicPoster?
    let skyline: CitySkyline?
    var language = DisplayLanguage.english
    let size: CGSize

    var body: some View {
        let scale = min(1, size.width / PostcardLayout.size.width)
        PostcardCard(postcard: postcard, world: world, style: style, map: map, schematic: schematic, skyline: skyline, language: language)
            .scaleEffect(scale, anchor: .top)
            .frame(width: size.width, height: size.height, alignment: .top)
    }
}

enum PostcardAppearance: String, CaseIterable, Identifiable {
    case light, dark

    var id: Self { self }

    var colorScheme: ColorScheme { self == .light ? .light : .dark }

    func title(in language: DisplayLanguage) -> String {
        switch self {
        case .light: language.text("Light", "淺色")
        case .dark: language.text("Dark", "深色")
        }
    }
}

/// What the picture to share was drawn with (``PostcardSheet``): the
/// company's name, light or dark and which map, once that map was worked out.
private struct PostcardPictureKey: Equatable {
    let companyName: String
    let appearance: PostcardAppearance
    let mapStyle: PostcardMapStyle
    let mapReady: Bool
    /// Decision 2452: the lines' palette, the system's setting with it.
    var palette = LinePalette.current
}

/// The picture to share, its title, and what it was drawn with.
private struct PostcardPicture {
    let key: PostcardPictureKey
    let title: String
    let image: Image
}

/// "Make a Postcard" (decision 215), from the game menu: the card as
/// it will be shared, the company's name to write on it, light or dark, the
/// route map or the real one (decision 2353), and the share button, which hands the picture (1200 by 1500 pixels) to the
/// system's share sheet. The card shows the network as it was when the
/// sheet opened, and the picture shared is drawn from that same moment:
/// the game running underneath changes neither.
struct PostcardSheet: View {
    let session: GameSession
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var screenScheme
    @Environment(\.regionStyle) private var region
    /// Where the name the player last wrote is kept on the device.
    nonisolated static let companyNameKey = "postcard.companyName"
    /// The name the player last wrote, kept on the device.
    @AppStorage(PostcardSheet.companyNameKey) private var companyName = ""
    @State private var appearance: PostcardAppearance?
    /// Decision 2011: the network's records, over the sheet.
    @State private var showsRecords = false
    /// The world when the sheet opened: the card and the picture are both
    /// drawn from it, not redrawn on every tick of the game.
    @State private var world: GameWorld
    @State private var skyline: CitySkyline?
    /// Each map is worked out the first time it is shown, then kept.
    @State private var map: PostcardMap?
    @State private var schematic: PostcardSchematicPoster?
    @AppStorage(PostcardMapStyle.key) private var mapStyle = PostcardMapStyle.standard
    @State private var picture: PostcardPicture?
    /// Decision 1916: the network's growth played back, over the sheet.
    @State private var showsTimelapse = false

    init(session: GameSession, launcher: GameLauncher) {
        self.session = session
        self.launcher = launcher
        _world = State(initialValue: session.world)
    }

    private var language: DisplayLanguage { session.language }
    private var chosen: PostcardAppearance { appearance ?? (screenScheme == .dark ? .dark : .light) }

    var body: some View {
        NavigationStack {
            let postcard = NetworkPostcard(world: world, companyName: companyName, in: language, highestTitle: session.news.highestCompanyTitle,
                                           hasOpeningMark: session.hasOpeningPostcardMark)
            let key = PostcardPictureKey(companyName: companyName, appearance: chosen, mapStyle: mapStyle, mapReady: isReady(mapStyle))
            // Copies for the reader's sendable closure.
            let cardWorld = world
            let cardMap = map
            let cardSkyline = skyline
            let cardStyle = mapStyle
            let cardSchematic = schematic
            let cardLanguage = language
            ScrollView {
                VStack(spacing: 16) {
                    // A sendable closure, not main-actor code (CRASHSWEEP-3):
                    // SwiftUI calls a GeometryReader's closure again
                    // whenever its size changes, which its asynchronous
                    // renderer may do off the main thread (CRASH101).
                    GeometryReader { @Sendable proxy in
                        PostcardCardFit(
                            postcard: postcard, world: cardWorld, style: cardStyle, map: cardMap, schematic: cardSchematic,
                            skyline: cardSkyline, language: cardLanguage, size: proxy.size
                        )
                    }
                    .environment(\.colorScheme, chosen.colorScheme)
                    .environment(\.regionStyle, region)
                    .aspectRatio(PostcardLayout.size.width / PostcardLayout.size.height, contentMode: .fit)
                    .frame(maxWidth: PostcardLayout.size.width)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: ([postcard.title, postcard.subtitle, mapStyle.title(in: language)] + postcard.figures.map { "\($0.value) \($0.label)" }).joined(separator: ", ")))
                    .accessibilityIdentifier("postcard.card")

                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: language.text("Company name", "公司名稱"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        TextField(NetworkPostcard.defaultCompanyName(in: language), text: $companyName)
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.done)
                            .accessibilityIdentifier("postcard.name")
                    }
                    // Outside the card, so neither is in the picture shared.
                    HStack(spacing: 12) {
                        Picker(selection: $mapStyle) {
                            ForEach(PostcardMapStyle.allCases, id: \.self) { option in
                                Text(verbatim: option.title(in: language)).tag(option)
                            }
                        } label: {
                            Text(verbatim: PostcardMapStyle.choiceTitle(in: language))
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel(Text(verbatim: PostcardMapStyle.choiceTitle(in: language)))
                        .accessibilityValue(Text(verbatim: mapStyle.title(in: language)))
                        .accessibilityIdentifier("postcard.mapStyle")
                        Picker(selection: Binding(get: { chosen }, set: { appearance = $0 })) {
                            ForEach(PostcardAppearance.allCases) { option in
                                Text(verbatim: option.title(in: language)).tag(option)
                            }
                        } label: {
                            Text(verbatim: language.text("Appearance", "外觀"))
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("postcard.appearance")
                    }

                    if let picture {
                        ShareLink(item: picture.image, preview: SharePreview(Text(verbatim: picture.title), image: picture.image)) {
                            Label {
                                Text(verbatim: language.text("Share Postcard", "分享明信片"))
                            } icon: {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ThemeProminentButtonStyle())
                        // Until the picture is drawn again with the name
                        // and look shown, so what is shared is the card above.
                        .disabled(picture.key != key)
                        .accessibilityIdentifier("postcard.share")
                        // Decision 409: the network itself, with this card
                        // as its preview, for a friend to open in the game.
                        ShareLink(
                            item: ExportedSave(session: session, launcher: launcher),
                            preview: SharePreview(Text(verbatim: picture.title), image: picture.image)
                        ) {
                            Label {
                                Text(verbatim: language.text("Share Network", "分享路網"))
                            } icon: {
                                Image(systemName: "point.3.connected.trianglepath.dotted")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.primary)
                        .controlSize(.large)
                        .disabled(picture.key != key)
                        .accessibilityIdentifier("postcard.shareNetwork")
                        Text(verbatim: language.text(
                            "A friend who opens it can start a game from your network or just look round it.",
                            "朋友打開後，可以用你的路網開新的一局，或只是看看。"
                        ))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ProgressView()
                    }
                    // Decision 1916: how it came to look like this.
                    Button {
                        showsTimelapse = true
                    } label: {
                        Label {
                            Text(verbatim: language.text("Watch It Grow", "看路網長大"))
                        } icon: {
                            Image(systemName: "play.rectangle")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.primary)
                    .controlSize(.large)
                    .accessibilityIdentifier("postcard.timelapse")
                }
                .padding()
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .fullScreenCover(isPresented: $showsTimelapse) {
                TimelapsePlayerView(world: world, water: session.water, language: language)
            }
            .navigationTitle(language.text("Network Postcard", "路網明信片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Decision 2011: in the bar, so the card, the name and the
                // share button stay where they were.
                ToolbarItem(placement: .topBarLeading) {
                    Button(NetworkExtremes.title(in: language)) { showsRecords = true }
                        .accessibilityIdentifier("postcard.records")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                        .accessibilityIdentifier("postcard.done")
                }
            }
            .sheet(isPresented: $showsRecords) {
                NetworkExtremesView(world: world, language: language)
            }
            .task(id: mapStyle) { await workOut(mapStyle) }
            // The picture to share: once the map is worked out, at once for
            // a new look, and a moment after the name stops changing, not
            // on every keystroke.
            .task(id: key) {
                guard key.mapReady else { return }
                if let picture, picture.key.companyName != key.companyName {
                    do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                }
                render(key)
            }
        }
    }

    private func isReady(_ style: PostcardMapStyle) -> Bool {
        switch style {
        case .schematic: schematic != nil
        case .geographic: map != nil
        }
    }

    /// Works out `style`'s map, unless it was already, off the main actor:
    /// either takes a moment on a large network.
    private func workOut(_ style: PostcardMapStyle) async {
        guard !isReady(style) else { return }
        let world = world
        switch style {
        case .schematic:
            let work = Task.detached(priority: .userInitiated) { Task.isCancelled ? nil : PostcardSchematicPoster(world: world) }
            let drawn = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if let drawn { schematic = drawn }
        case .geographic:
            // The town under the network, as the map draws it; not on a
            // real-world map, whose houses are the base map's.
            if world.geoAnchor == nil, !world.land.isEmpty {
                skyline = await Task.detached(priority: .userInitiated) { CitySkyline(world: world) }.value
            }
            // The route map and the sea (decision 215, v2).
            let water = session.water
            map = await Task.detached(priority: .userInitiated) { PostcardMap(world: world, water: water) }.value
        }
    }

    private func card(_ postcard: NetworkPostcard, key: PostcardPictureKey) -> some View {
        PostcardCard(postcard: postcard, world: world, style: key.mapStyle, map: map, schematic: schematic, skyline: skyline, language: language)
            .environment(\.colorScheme, key.appearance.colorScheme)
            .environment(\.regionStyle, region)
    }

    /// The picture to share, at ``PostcardLayout/scale``, as the card
    /// shows with `key`'s name, look and map.
    private func render(_ key: PostcardPictureKey) {
        let postcard = NetworkPostcard(world: world, companyName: key.companyName, in: language, highestTitle: session.news.highestCompanyTitle,
                                           hasOpeningMark: session.hasOpeningPostcardMark)
        let renderer = ImageRenderer(content: card(postcard, key: key))
        renderer.scale = PostcardLayout.scale
        picture = renderer.uiImage.map { PostcardPicture(key: key, title: postcard.title, image: Image(uiImage: $0)) }
    }
}
