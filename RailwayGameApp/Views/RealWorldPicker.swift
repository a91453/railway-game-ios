import Combine
import GameCore
import GamePresentation
import MapKit
import SwiftUI

/// Chooses where a real-world game's map lies (Stage E2, ARCHITECTURE
/// decision 50), after the `Ci/` reference's city choice (`CITIES`, and
/// its "any city" from a point on the map): a place from the references'
/// list or from a search moves the map there, the player moves it to taste,
/// and the game's 16 km map starts with its middle at the middle of the
/// view. Or the player starts on the whole of Taiwan (decision 88), or on a
/// map outside it. Decision 2594: each region is a tab over the list, whose
/// starts that count come first and whose whole map comes last
/// (``RealWorldPickerSections``); choosing a tab flies the map there. A place
/// of Taiwan starts with that square only, and buys the land round it as
/// the railway grows (decision 167). A tap on the map moves the square
/// there, and the list says how large it is and the places a game was
/// started at before (decision 312).
///
/// Only that middle is kept, as the world's anchor and in the list of recent
/// places (decision 312). A search's results are
/// Apple's map data, shown with the map and dropped (Attachment 6 §2.4 and
/// §2.5 of the Apple Developer Program License Agreement).
///
/// Taiwan's real railways (the `Railway/` site's) are drawn on the map, and
/// every one of their stations is a place to start at: by railway, and as
/// the player types a name, matched as the site matches names.
///
/// "Use my location" moves the square to where the device is, from one fix
/// asked for while the app is in use (decision 335): the fix only moves the
/// map, and is neither kept nor sent anywhere.
/// Decision 712: a whole map in the map picker, Taiwan's or a city's
/// outside it. Open, it starts a game on the map; closed, it says what
/// opens it and starts nothing.
private struct WholeMapRow: View {
    let id: String
    let name: String
    let symbol: String
    let summary: String
    /// What opens it, or `nil` when it is open.
    let howToOpen: String?
    /// The symbol while it is closed: a lock, or (decision 858) the
    /// download's for a map whose map pack is not on the device yet.
    var closedSymbol = "lock.fill"
    /// Decision 1118: what a tap does while it is closed (asks for its
    /// map pack), or `nil` when a tap does nothing.
    var whenClosed: (() -> Void)?
    let start: () -> Void

    var body: some View {
        let isOpen = howToOpen == nil
        let acts = isOpen || whenClosed != nil
        Button(action: isOpen ? start : (whenClosed ?? {})) {
            HStack(spacing: 10) {
                Image(systemName: isOpen ? symbol : closedSymbol)
                    .font(.subheadline)
                    .foregroundStyle(isOpen ? Theme.primary : Theme.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: howToOpen ?? summary)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        // Closed, the row is read and looks as it does open, but for the
        // lock: dimming it would dim the one sentence the player needs.
        .allowsHitTesting(acts)
        .accessibilityAddTraits(acts ? [] : .isStaticText)
        .accessibilityRemoveTraits(acts ? [] : .isButton)
        .accessibilityIdentifier(id)
    }
}

struct RealWorldPicker: View {
    private struct PendingStartChoice {
        let title: String
        let message: String
        let confirmLabel: String
        let cancelLabel: String
        let action: () -> Void
    }

    let launcher: GameLauncher
    @Environment(IAPStoreModel.self) private var store: IAPStoreModel?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.calendar) private var calendar
    @State private var position: MapCameraPosition
    /// The middle of the map in view: where the game's map would start.
    @State private var middle: CLLocationCoordinate2D
    @State private var query = ""
    @State private var pendingStart: PendingStartChoice?
    @State private var unlockPresentation: MapUnlockPresentation?
    @State private var search = PlaceSearch()
    /// Counts the list's taps that moved the map, each of which leaves the
    /// search (``SearchLeaver``) so Build Here is there at once
    /// (2026-11-27: a station found by name still needed the search's
    /// close button before Build Here could be tapped).
    @State private var mapMoves = 0
    /// Decision 2594: the region whose starts the list shows.
    @State private var tab = RealWorldPickerTab.standard
    /// Where the map is on its way to, when the square is to stand there at
    /// once and not under the flying camera; `nil` once it has come.
    @State private var heading: CLLocationCoordinate2D?
    /// Where the square was, and how far the camera, as the player left
    /// Taiwan's tab; the map comes back to it.
    @State private var left: (middle: CLLocationCoordinate2D, distance: Double?)?
    /// The groups of the list that are open (decision 262).
    @State private var expandedGroups: Set<String> = ["country-TW"]
    /// Taiwan's real railways as the map draws them, made when the picker
    /// appears (it opens once the launcher has read them).
    @State private var railwayLines: [RailwayLineDrawing] = []
    /// Decision 858: counts the map pack downloads' answers, so the
    /// overseas rows are read again when one comes.
    @State private var mapPackAnswers = 0
    /// How far the camera is from the map, kept so a tap moves the square
    /// without zooming.
    @State private var cameraDistance: Double?
    /// The places a game was started at on this device (decision 312,
    /// ``RecentStartPlaces``): only their middles.
    @AppStorage("realWorld.recentStarts") private var recentStarts = ""
    /// Decision 335: asks for the device's location once per tap; made at
    /// the first tap.
    @State private var locator: OneShotLocation?
    @State private var isLocating = false
    /// What the last "Use my location" says (``MyLocationStart``), shown
    /// over the map until the player moves on.
    @State private var locationMessage: String?
    /// What the last "Use my location" came to, so a fix's line goes once
    /// the map is moved elsewhere (``MyLocationStart/messageGoes(mapMiddleLatitude:longitude:)``).
    @State private var locationResult: MyLocationStart?
    /// A test build's line under the button: when it was last pressed and
    /// what that came to (``MyLocationTrace``); kept until the next press.
    @State private var locationTrace: MyLocationTrace?
    /// How wide the map is, so a tap on the location button's corner is
    /// not also taken as a tap on the map.
    @State private var mapWidth: CGFloat = 0
    /// The sheet's size, measured rather than read in a GeometryReader
    /// (CRASHSWEEP-3).
    @State private var size: CGSize = .zero
    /// Decision 1942: whether the map and the list stand side by side, read
    /// off the sheet without the keyboard; `nil` until measured.
    @State private var isSideBySide: Bool?
    /// Whether the search field is in use (``SearchLeaver`` tells).
    @State private var isSearchOpen = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(launcher: GameLauncher) {
        self.launcher = launcher
        let start = Self.coordinate(of: RealWorldPlace.standard.anchor)
        _position = State(initialValue: Self.camera(on: start))
        _middle = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            // CRASHSWEEP-3: the size from `onGeometryChange`, whose
            // measuring closure is sendable, not a GeometryReader's
            // closure, which SwiftUI calls again as the sheet turns and its
            // asynchronous renderer may call off the main thread
            // (CRASH101). The halves wait for the first size.
            ZStack(alignment: .topLeading) {
                if size != .zero, let isSideBySide {
                    if isSideBySide {
                        HStack(spacing: 0) {
                            Preview(host: self)
                            Divider()
                            // At accessibility sizes the map summaries wrap
                            // over many screens in a 360 pt column. Give the
                            // list more width while keeping the map usable.
                            Places(host: self)
                                .frame(width: dynamicTypeSize.isAccessibilitySize ? size.width * 0.6 : min(360, size.width / 2))
                        }
                    } else {
                        VStack(spacing: 0) {
                            Preview(host: self)
                                .frame(height: CGFloat(RealWorldPickerLayout.portraitPreviewHeight(
                                    containerHeight: Double(size.height), isSearching: isSearchOpen
                                )))
                                .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: isSearchOpen)
                            Divider()
                            Places(host: self)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .background {
                Color.clear
                    .onGeometryChange(for: Bool.self) {
                        RealWorldPickerLayout.isSideBySide(width: Double($0.size.width), height: Double($0.size.height))
                    } action: { isSideBySide = $0 }
                    .ignoresSafeArea(.keyboard)
            }
            .navigationTitle("Real-World Map")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search for a place")
            .onSubmit(of: .search) {
                search.find(query, near: middle)
            }
            .onChange(of: query) { _, text in
                if text.isEmpty {
                    search.clear()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Build Here") {
                        start()
                    }
                    .disabled(anchor == nil || !tab.placesSquare)
                    .accessibilityHint(Text(verbatim: tab.placesSquare ? placementHint : previewHint))
                    .accessibilityIdentifier("realWorld.start")
                }
            }
        }
        .alert(
            Text(verbatim: pendingStart?.title ?? ""),
            isPresented: Binding(get: { pendingStart != nil }, set: { if !$0 { pendingStart = nil } }),
            presenting: pendingStart
        ) { choice in
            Button(role: .cancel) {} label: {
                Text(verbatim: choice.cancelLabel)
            }
            Button(action: choice.action) {
                Text(verbatim: choice.confirmLabel)
            }
            .accessibilityIdentifier("realWorld.confirmFirstMap")
        } message: { choice in
            Text(verbatim: choice.message)
        }
        .sheet(item: $unlockPresentation) { _ in
            if let store {
                MapUnlockSheet(store: store, language: launcher.language)
            }
        }
        .onChange(of: launcher.pendingUnlock) { _, region in
            guard let region else { return }
            launcher.pendingUnlock = nil
            unlockPresentation = MapUnlockPresentation(region: region)
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct Preview: View {
        let host: RealWorldPicker
        var body: some View { host.preview }
    }

    private struct Places: View {
        let host: RealWorldPicker
        var body: some View { host.places }
    }

    private struct Tabs: View {
        let host: RealWorldPicker
        var body: some View { host.tabs }
    }

    private struct Guidance: View {
        let host: RealWorldPicker
        var body: some View { host.guidance }
    }

    private struct ItemRow: View {
        let host: RealWorldPicker
        let item: RealWorldPickerItem
        var body: some View { host.row(item) }
    }

    private struct StationRows: View {
        let host: RealWorldPicker
        var body: some View { host.stationRows }
    }

    private struct FoundRows: View {
        let host: RealWorldPicker
        var body: some View { host.foundRows }
    }

    /// Apple's map with the game's map drawn as a square round its middle.
    /// Moved and zoomed only, flat and north up, as the game's map is
    /// (decision 50): tilted, the "+" in the middle of the view was not
    /// over the middle of the region MapKit reported, so a game could
    /// start somewhere else than under it.
    private var preview: some View {
        MapReader { reader in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                ForEach(railwayLines) { line in
                    MapPolyline(coordinates: line.coordinates)
                        .stroke(Color(line.color(colorScheme == .dark ? .dark : .light)), lineWidth: 2)
                }
                .mapOverlayLevel(level: .aboveRoads)
                // Decision 312: the land the game starts with, drawn as the
                // land chosen to buy is (decision 160): green, dashed.
                if tab.placesSquare {
                    MapPolygon(coordinates: square)
                        .foregroundStyle(Palette.metroGreen.opacity(0.18))
                        .stroke(Palette.metroGreen, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            // Decision 312: a tap moves the square there, kept on the map.
            .onTapGesture { location in
                // TestFlight 86.1 (an iPad): the tap on the location button
                // reached the map behind it too and moved the square to
                // the top right.
                guard tab.placesSquare, !isLocating,
                      !MyLocationStart.isOnButton(x: location.x, y: location.y, mapWidth: mapWidth),
                      let tapped = reader.convert(location, from: .local),
                      let area = RealWorldStartArea(latitude: tapped.latitude, longitude: tapped.longitude)
                else { return }
                locationMessage = nil
                heading = nil
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    position = Self.camera(on: Self.coordinate(of: area.middle), distance: cameraDistance)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { mapWidth = $0 }
            .onAppear {
                if railwayLines.isEmpty {
                    railwayLines = (launcher.railways?.lines ?? []).map(RailwayLineDrawing.init)
                }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                // Where the camera looks: under the "+".
                middle = context.camera.centerCoordinate
                cameraDistance = context.camera.distance
                arrive()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                arrive()
                // Decision 335: a fix's line is about where the location put
                // the square; once the map is elsewhere it goes. Why there
                // is none stays until closed (TestFlight 86.1).
                guard locationMessage != nil, !isLocating, let locationResult else { return }
                let centre = context.camera.centerCoordinate
                if locationResult.messageGoes(mapMiddleLatitude: centre.latitude, longitude: centre.longitude) {
                    locationMessage = nil
                }
            }
            .overlay {
                if tab.placesSquare {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityIdentifier("realWorld.map")
            .overlay(alignment: .topLeading) { middleMark }
            // Decision 335: under the search field, at the map's corner as
            // the system's maps put it.
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 6) {
                    myLocationButton
                    if TestBuild.isTest, let locationTrace {
                        Text(verbatim: locationTrace.text(in: launcher.language))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .glassBackground(in: Capsule())
                            .allowsHitTesting(false)
                            .accessibilityIdentifier("realWorld.locationTrace")
                    }
                }
                .padding(10)
            }
            .overlay(alignment: .bottom) {
                if let locationMessage {
                    locationNote(locationMessage)
                        .padding(10)
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                } else if !tab.placesSquare {
                    previewNote
                }
            }
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: locationMessage)
        }
    }

    /// Under `-ui-testing`, in a Debug build, where the map's middle is,
    /// to a hundredth of a degree, for the UI test that the location
    /// button does not move it. Nothing otherwise.
    @ViewBuilder
    private var middleMark: some View {
        #if DEBUG
        if UITestTrace.isOn {
            Text(verbatim: String(format: "%.2f,%.2f", middle.latitude, middle.longitude))
                .font(.system(size: 1))
                .foregroundStyle(.clear)
                .allowsHitTesting(false)
                .accessibilityIdentifier("realWorld.middle")
        }
        #endif
    }

    /// Decision 335: moves the square to where the device is.
    private var myLocationButton: some View {
        Button {
            useMyLocation()
        } label: {
            Group {
                if isLocating {
                    ProgressView()
                } else {
                    Image(systemName: "location")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .frame(width: 44, height: 44)
            .glassBackground(in: Circle(), interactive: true)
            // The whole circle, not only its glyph, is the button's.
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isLocating)
        .accessibilityLabel(Text(verbatim: launcher.language.text("Use My Location", "用我的位置")))
        .accessibilityIdentifier("realWorld.myLocation")
    }

    /// The line "Use my location" says, with a button to close it.
    private func locationNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("realWorld.locationMessage")
            Button {
                locationMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
            }
            // Touched over 44 by 44: the 8 points more on each side are the
            // note's own margins and the space before its text.
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 28, height: 28), reach: 8))
            .accessibilityLabel(Text(verbatim: launcher.language.text("Close", "關閉")))
            .accessibilityIdentifier("realWorld.locationMessage.close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassBackground(cornerRadius: 14)
    }

    /// Decision 2594: on a tab outside Taiwan, that the map only shows the
    /// region and its games start from the list.
    private var previewNote: some View {
        Text(verbatim: previewHint)
            .font(.footnote)
            .foregroundStyle(Theme.textPrimary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassBackground(cornerRadius: 14)
            .padding(10)
            .allowsHitTesting(false)
            .accessibilityIdentifier("realWorld.previewHint")
    }

    /// Asks for one fix and moves the square there, kept on the map, or
    /// says why it could not (``MyLocationStart``). The fix is dropped.
    private func useMyLocation() {
        // A second tap can come before the button is drawn disabled.
        guard !isLocating else { return }
        isLocating = true
        locationMessage = nil
        locationResult = nil
        if TestBuild.isTest {
            let now = calendar.dateComponents([.hour, .minute, .second], from: Date())
            locationTrace = MyLocationTrace(hour: now.hour ?? 0, minute: now.minute ?? 0, second: now.second ?? 0)
        }
        let locator = locator ?? OneShotLocation()
        self.locator = locator
        Task {
            let result: MyLocationStart
            if let answer = Self.uiTestLocation {
                result = answer
            } else {
                result = await locator.locate()
            }
            isLocating = false
            locationMessage = result.message(in: launcher.language)
            locationResult = result
            if TestBuild.isTest {
                locationTrace?.outcome = Self.uiTestLocation == nil ? locator.lastOutcome ?? .locating
                    : result == .denied ? .denied : .failed(code: 0, description: "UI test")
            }
            if let area = result.area {
                // The square stands on Taiwan's tab.
                tab = .taiwan
                heading = nil
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    position = Self.camera(on: Self.coordinate(of: area.middle))
                }
            }
        }
    }

    /// Under `-ui-testing`, in a Debug build, `-ui-test-location denied` or
    /// `failed` answers "Use my location" without asking the Simulator.
    private static var uiTestLocation: MyLocationStart? {
        #if DEBUG
        guard UITestTrace.isOn else { return nil }
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ui-test-location"), arguments.indices.contains(index + 1) else { return nil }
        return switch arguments[index + 1] {
        case "denied": .denied
        case "failed": .failed
        default: nil
        }
        #else
        return nil
        #endif
    }

    private var placementHint: String {
        launcher.language.text(
            "Tap the map or move it to place the square, then tap Build Here.",
            "點地圖或移動地圖來放方框，再按「在這裡建造」。"
        )
    }

    /// On a tab outside Taiwan: what the map is for there.
    private var previewHint: String {
        launcher.language.text("Choose a starting place in the list to begin.", "這裡是地圖預覽，從清單選起點就能開始。")
    }

    private var isSearching: Bool { RealWorldPickerSections.isSearching(query) }

    /// The maps outside Taiwan as they stand. Decision 858: a city whose map
    /// pack is still to come says so, read afresh when its download answers.
    private var regions: [RealWorldPickerRegion] {
        let _ = mapPackAnswers
        return launcher.realWorldPickerRegions(in: launcher.language)
    }

    /// Decision 2594: the chosen tab's starts, its whole map last; while the
    /// player types, what matches in every region instead.
    private var places: some View {
        VStack(spacing: 0) {
            if !isSearching {
                Tabs(host: self)
            }
            List {
                unlockRows
                if isSearching {
                    sections(RealWorldPickerSections.searching(query, regions: regions))
                } else {
                    if tab.placesSquare {
                        Guidance(host: self)
                    }
                    sections(RealWorldPickerSections.browsing(
                        tab, regions: regions, recent: RecentStartPlaces(stored: recentStarts).places
                    ))
                }
            }
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("realWorld.places")
            // Each tab's list opens at its top.
            .id(tab)
        }
        .background(SearchLeaver(moves: mapMoves, isOpen: $isSearchOpen))
        .onReceive(NotificationCenter.default.publisher(for: MapPackDownloads.statusChanged).receive(on: DispatchQueue.main)) { _ in
            mapPackAnswers += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: MapPackDownloads.progressChanged).receive(on: DispatchQueue.main)) { _ in
            mapPackAnswers += 1
        }
    }

    /// Decision 2594: the regions, in one row that scrolls sideways however
    /// many there are.
    private var tabs: some View {
        let regions = regions
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RealWorldPickerTab.all(offering: regions.map(\.row.city))) { item in
                        RegionTab(tab: item, isSelected: item == tab, badge: badge(of: item, in: regions), language: launcher.language) {
                            choose(item)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .onChange(of: tab) { _, chosen in
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    reader.scrollTo(chosen.id, anchor: .center)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("realWorld.tabs")
    }

    private func badge(of item: RealWorldPickerTab, in regions: [RealWorldPickerRegion]) -> RealWorldPickerBadge? {
        guard item != .taiwan else { return launcher.airRoutes.canStart(AirMap.taiwan.id) ? nil : .locked }
        return regions.first { $0.tab == item }.flatMap { RealWorldPickerBadge($0.row) }
    }

    /// Shows a region's starts and flies the map there: to Taiwan where the
    /// player left the square, with the square there at once.
    private func choose(_ chosen: RealWorldPickerTab) {
        guard chosen != tab else { return }
        if tab.placesSquare {
            left = (heading ?? middle, cameraDistance)
        }
        tab = chosen
        locationMessage = nil
        let target: MapCameraPosition
        if chosen.placesSquare {
            let back = left?.middle ?? Self.coordinate(of: RealWorldPlace.standard.anchor)
            heading = back
            target = Self.camera(on: back, distance: left?.distance)
        } else {
            heading = nil
            target = Self.camera(on: chosen.focus)
        }
        withAnimation(MotionRule.cameraFlight.layout(reduceMotion: reduceMotion)) {
            position = target
        }
    }

    /// The square goes with the view again once the map has come where it
    /// was heading, or the player has taken hold of it on the way.
    private func arrive() {
        guard let heading else { return }
        if position.positionedByUser || Self.isSamePlace(heading, middle) { self.heading = nil }
    }

    /// Decision 1791: when the paywall is active, keep the unlock row
    /// visible at the top before and after choosing a free region
    /// (App Review Guideline 2.1(b)).
    @ViewBuilder
    private var unlockRows: some View {
        // Re-evaluate rows whenever StoreKit entitlements change.
        if let store, store.snapshot.isPaywallActive {
            if let loss = store.snapshot.entitlementLossNotice {
                Section {
                    MapUnlockRevocationBanner(cause: loss, language: launcher.language) {
                        store.acknowledgeRevocationNotice()
                    }
                }
            }
            Section {
                MapUnlockRow(snapshot: store.snapshot, language: launcher.language, style: .picker) {
                    unlockPresentation = MapUnlockPresentation(region: nil)
                }
            }
        }
    }

    /// How a game starts on Taiwan's tab: the first map's hint, what to do
    /// with the square, and the land under it.
    private var guidance: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                if let hint = launcher.airRoutes.firstMapHint(in: launcher.language) {
                    Text(verbatim: hint)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("realWorld.firstMapHint")
                }
                Text(verbatim: placementHint)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("realWorld.placementHint")
                // Decision 312: how large the start is, and whether it
                // grows (decision 167: a place of Taiwan buys tile by tile).
                if let startArea {
                    Text(verbatim: startArea.summary(in: launcher.language))
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("realWorld.area")
                }
                // Decision 198: the ground chosen in the new game's options.
                if launcher.newGameOptions.ground == .flat {
                    Text(verbatim: launcher.language.text(
                        "Flat ground: track on this map is always level. Change it in New Game Options.",
                        "地形平坦：這張地圖的軌道一律水平。可在「新遊戲選項」更改。"
                    ))
                    .foregroundStyle(Theme.textSecondary)
                }
            }
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
        }
    }

    private func sections(_ sections: [RealWorldPickerSection]) -> some View {
        ForEach(sections) { section in
            switch section.kind {
            case .railwayStations:
                StationRows(host: self)
            case .mapResults:
                FoundRows(host: self)
            case .elsewhere:
                elsewhere(section)
            case .recent, .standardStarts, .cities, .unrankedWholeMap:
                Section {
                    ForEach(section.items) { ItemRow(host: self, item: $0) }
                } header: {
                    if let title = title(of: section) {
                        Text(verbatim: title)
                            .accessibilityIdentifier(section.titleIdentifier)
                    }
                }
            }
        }
    }

    private func title(of section: RealWorldPickerSection) -> String? {
        section.title(countsFeats: launcher.newGameOptions.countsFeats, in: launcher.language)
    }

    /// The other countries' places (decision 262), all under one fold, by
    /// country where a country has many and by region for the rest.
    private func elsewhere(_ section: RealWorldPickerSection) -> some View {
        Section {
            DisclosureGroup(isExpanded: expansionBinding("elsewhere")) {
                ForEach(section.items) { ItemRow(host: self, item: $0) }
            } label: {
                Text(verbatim: title(of: section) ?? "")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("placeGroup.elsewhere")
            }
        }
    }

    @ViewBuilder
    private func row(_ item: RealWorldPickerItem) -> some View {
        switch item {
        case .recent(_, let place): recentButton(place, id: item.id)
        case .placeGroup(let group): placeGroup(group, id: item.id)
        case .match(let place): placeButton(place, id: item.id)
        case .start(let start, let map): startRow(start, on: map)
        case .wholeTaiwan: wholeTaiwanRow(id: item.id)
        case .wholeOverseas(let map): wholeOverseasRow(map, id: item.id)
        }
    }

    /// Decision 312: where a game was started before.
    private func recentButton(_ place: GeoAnchor, id: String) -> some View {
        Button {
            show(Self.coordinate(of: place))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
                Text(verbatim: RecentStartPlaces.name(of: place, names: launcher.placeNames, language: launcher.language))
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .accessibilityIdentifier(id)
    }

    private func placeGroup(_ group: RealWorldPlaceGroup, id: String) -> some View {
        DisclosureGroup(isExpanded: expansionBinding(group.id)) {
            ForEach(group.places) { place in
                placeButton(place, id: "place.\(place.id)")
            }
        } label: {
            // On the label, not the group: a list's disclosure
            // group passes its identifier to every row in it,
            // which hid the places' own ("place.tra-taipei").
            Text(verbatim: launcher.language.text(
                "\(group.name(in: launcher.language)) (\(group.places.count))",
                "\(group.name(in: launcher.language))（\(group.places.count)）"
            ))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
        }
    }

    /// Decision 88: one map of the whole of Taiwan, for lines from one end
    /// of it to the other.
    private func wholeTaiwanRow(id: String) -> some View {
        let language = launcher.language
        let routes = launcher.airRoutes
        return WholeMapRow(
            id: id, name: language.text("The whole of Taiwan", "全台灣"), symbol: "map.fill",
            summary: language.text(
                "The main island and Penghu, about 286 by 390 km, all open from the start with no land to buy. Achievements and rankings do not count it. With a large network, older devices may slow down.",
                "本島加澎湖，約 286 × 390 公里，一開始全部開放、不用買地。不計成就與排名。路網蓋得大時，較舊的裝置可能變慢。"
            ),
            howToOpen: routes.canStart(AirMap.taiwan.id) ? nil : routes.howToOpen(AirMap.taiwan.id, in: language),
            whenClosed: unlocking(AirMap.taiwan.id)
        ) {
            confirmStart(on: AirMap.taiwan.id) {
                dismiss()
                launcher.startWholeTaiwan()
            }
        }
        .disabled(launcher.population == nil)
    }

    /// Decisions 712 and 999: a place a game on a map outside Taiwan begins
    /// round. Closed, it says what opens it.
    private func startRow(_ start: OverseasStartRow, on map: OverseasMapRow) -> some View {
        WholeMapRow(
            id: start.id, name: start.name,
            symbol: map.city.opensByFlights ? "airplane" : "snowflake",
            summary: start.summary, howToOpen: map.closed,
            closedSymbol: closedSymbol(of: map), whenClosed: whenClosed(map)
        ) {
            confirmStart(on: map.city.rawValue) {
                if launcher.startOverseasMap(map.city, start: start.start) { dismiss() }
            }
        }
    }

    /// Decision 992: a map that starts with four tiles can also be opened
    /// whole, counting no achievements.
    private func wholeOverseasRow(_ map: OverseasMapRow, id: String) -> some View {
        WholeMapRow(
            id: id, name: map.city.wholeMapName(in: launcher.language), symbol: "map.fill",
            summary: map.city.wholeMapSummary(in: launcher.language) ?? "", howToOpen: map.closed,
            closedSymbol: closedSymbol(of: map), whenClosed: whenClosed(map)
        ) {
            confirmStart(on: map.city.rawValue) {
                if launcher.startOverseasMap(map.city, wholeMap: true) { dismiss() }
            }
        }
    }

    private func closedSymbol(of map: OverseasMapRow) -> String {
        (RealWorldPickerBadge(map) ?? .locked).symbol
    }

    /// What a tap on a closed map's row does: shows its purchase, or
    /// (decision 1118) asks for its map pack.
    private func whenClosed(_ map: OverseasMapRow) -> (() -> Void)? {
        unlocking(map.city.rawValue) ?? (map.asksForDownload ? { _ = launcher.askForMapPack(of: map.city) } : nil)
    }

    private func unlocking(_ id: String) -> (() -> Void)? {
        guard case .locked(let region) = launcher.newGameAccess(forMapID: id) else { return nil }
        return { unlockPresentation = MapUnlockPresentation(region: region) }
    }

    /// Taiwan's real railways' stations: by railway, or those that match
    /// what the player types.
    @ViewBuilder
    private var stationRows: some View {
        if let railways = launcher.railways {
            if isSearching {
                let stations = railways.stations(matching: query)
                if !stations.isEmpty {
                    Section("Railway Stations") {
                        ForEach(stations.prefix(RealWorldPickerSections.matchLimit)) { station in
                            stationButton(station, showsSystem: true)
                        }
                    }
                }
            } else {
                Section {
                    ForEach(RealRailways.System.all) { system in
                        let stations = railways.stations.filter { $0.system == system }
                        DisclosureGroup {
                            ForEach(stations) { station in
                                stationButton(station, showsSystem: false)
                            }
                        } label: {
                            // On the label, as the places' groups above:
                            // on the group it hid the stations' own.
                            Text(verbatim: "\(system.name(in: launcher.language)) · \(stations.count)")
                                .accessibilityIdentifier("railway.\(system.id)")
                        }
                    }
                } header: {
                    Text("Railway Stations")
                } footer: {
                    Text(verbatim: DataSourceCredits.railwaysOnMap(in: launcher.language))
                }
            }
        }
    }

    /// 2026-11-27: what Apple's map found, under the list's own matches and
    /// above the whole maps; before it has looked, how to ask it.
    @ViewBuilder
    private var foundRows: some View {
        if search.isSearching || search.results != nil {
            Section("Search Results") {
                if search.isSearching {
                    ProgressView()
                } else if let results = search.results, results.isEmpty {
                    Text("No places found.")
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(search.results ?? []) { result in
                    Button {
                        show(result.coordinate)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: result.name)
                            if !result.detail.isEmpty {
                                Text(verbatim: result.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
        } else {
            Text(verbatim: launcher.language.text(
                "For more places, tap Search on the keyboard.", "要找更多地點，按鍵盤上的「搜尋」。"
            ))
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("realWorld.searchHint")
        }
    }

    /// Moves the map to `point` from the list, and leaves the search.
    /// The square goes there, so Taiwan's tab, the one that builds on a
    /// square, shows.
    private func show(_ point: CLLocationCoordinate2D) {
        tab = .taiwan
        heading = point
        position = Self.camera(on: point)
        mapMoves += 1
    }

    /// Moves the map to one of the list's places.
    private func placeButton(_ place: RealWorldPlace, id: String) -> some View {
        Button {
            show(Self.coordinate(of: place.anchor))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
                Text(verbatim: place.name(in: launcher.language))
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(id)
    }

    /// Whether the group `id` of the list is open: only this view's, not
    /// the game's (Taiwan's open at first).
    private func expansionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { expandedGroups.contains(id) },
            set: { open in
                if open { expandedGroups.insert(id) } else { expandedGroups.remove(id) }
            }
        )
    }

    /// Moves the map to a station of Taiwan's real railways.
    private func stationButton(_ station: RealRailways.Station, showsSystem: Bool) -> some View {
        Button {
            show(CLLocationCoordinate2D(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "tram.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color(station.palette.color(.auto, on: colorScheme == .dark ? .dark : .light)))
                Text(verbatim: station.name(in: launcher.language))
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                if showsSystem {
                    Spacer()
                    Text(verbatim: station.system.name(in: launcher.language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .accessibilityIdentifier("station.\(station.id)")
    }

    /// The anchor at the middle of the view, or where the view is flying to.
    private var anchor: GeoAnchor? {
        let middle = heading ?? middle
        return GeoAnchor(latitudeDegrees: middle.latitude, longitudeDegrees: middle.longitude)
    }

    /// The land a game here starts with (decision 312): the tile round the
    /// middle of the view where Taiwan's map is bought tile by tile
    /// (decision 167), the 16 km square otherwise.
    private var startArea: RealWorldStartArea? {
        anchor.map(RealWorldStartArea.init(middle:))
    }

    /// The corners of ``startArea``.
    private var square: [CLLocationCoordinate2D] {
        (startArea?.corners ?? []).map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// Keep the exact place or overseas start the player tapped. Nothing
    /// is recorded or dismissed until the first choice is confirmed.
    private func confirmStart(on id: String?, action: @escaping () -> Void) {
        if let id, case .locked(let region) = launcher.newGameAccess(forMapID: id) {
            unlockPresentation = MapUnlockPresentation(region: region)
            return
        }
        if let id, let title = launcher.firstMapConfirmation(for: id) {
            pendingStart = PendingStartChoice(
                title: title,
                message: launcher.firstMapConfirmationMessage(for: id),
                confirmLabel: launcher.firstMapConfirmationConfirmLabel(for: id),
                cancelLabel: launcher.firstMapConfirmationCancelLabel(),
                action: action
            )
        } else {
            action()
        }
    }

    private func start() {
        guard let anchor, tab.placesSquare else { return }
        let inTaiwan = RealWorldExpansion(around: anchor) != nil
        confirmStart(on: inTaiwan ? AirMap.taiwan.id : nil) {
            // A closed map only shows the launcher's directions.
            if !inTaiwan || launcher.airRoutes.canStart(AirMap.taiwan.id) {
                recentStarts = RecentStartPlaces(stored: recentStarts).adding(anchor).stored
            }
            dismiss()
            launcher.openRealWorldGame(at: anchor)
        }
    }

    // MARK: - The map

    private static func coordinate(of anchor: GeoAnchor) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees)
    }

    /// The camera on `point` with the whole game map in view, or, given
    /// the camera's `distance`, as far away as it is (a tap moves the map
    /// without zooming it).
    private static func camera(on point: CLLocationCoordinate2D, distance: Double? = nil) -> MapCameraPosition {
        if let distance {
            return .camera(MapCamera(centerCoordinate: point, distance: distance, heading: 0, pitch: 0))
        }
        let side = 2 * newMapHalfExtent.east * 1.4
        return .region(MKCoordinateRegion(center: point, latitudinalMeters: side, longitudinalMeters: side))
    }

    /// The camera on a tab's region.
    private static func camera(on focus: RealWorldPickerFocus) -> MapCameraPosition {
        .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: focus.latitude, longitude: focus.longitude),
            latitudinalMeters: focus.spanMetres, longitudinalMeters: focus.spanMetres
        ))
    }

    /// Whether two points are within some ten metres.
    private static func isSamePlace(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) < 0.0001 && abs(a.longitude - b.longitude) < 0.0001
    }

    /// How far a new game's map reaches from its middle, in metres.
    private static let newMapHalfExtent = RealWorldFrame.halfExtent(of: GameWorld.newGameBounds)
}

/// Decision 2594: one region's tab over the picker's list, a capsule at
/// least 44 points tall: filled and bold while chosen, glass otherwise,
/// with a lock or a download's sign while its map cannot be started.
private struct RegionTab: View {
    let tab: RealWorldPickerTab
    let isSelected: Bool
    let badge: RealWorldPickerBadge?
    let language: DisplayLanguage
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            if isSelected {
                label
                    .foregroundStyle(Theme.onPrimary)
                    .background(Theme.primary, in: Capsule())
            } else {
                label
                    .foregroundStyle(Theme.textPrimary)
                    .glassBackground(in: Capsule(), interactive: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: tab.title(in: language)))
        .accessibilityValue(Text(verbatim: badge?.text(in: language) ?? ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(tab.accessibilityIdentifier)
    }

    private var label: some View {
        HStack(spacing: 5) {
            if let badge {
                Image(systemName: badge.symbol)
                    .font(.caption.weight(.semibold))
            }
            Text(verbatim: tab.title(in: language))
                .font(.subheadline.weight(isSelected ? .bold : .medium))
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 14)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Capsule())
    }
}

/// A line of Taiwan's real railways on the picker's map: the line's own
/// colours (the site's auto track display).
struct RailwayLineDrawing: Identifiable {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
    let palette: RealRailways.Palette

    init(_ line: RealRailways.Line) {
        id = line.id
        coordinates = line.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        palette = line.palette
    }

    func color(_ theme: RealRailways.MapTheme) -> RealRailways.RGB {
        palette.color(.auto, on: theme)
    }
}

extension Color {
    /// The `Railway/` site's colour `#RRGGBB`.
    init(_ rgb: RealRailways.RGB) {
        self.init(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }
}

/// Leaves the picker's search each time the list moves the map, as its
/// close button does: the field empties and the bar's Build Here comes
/// back. Read inside the search's view, where the environment has its
/// dismiss action and (decision 1942) whether it is open.
private struct SearchLeaver: View {
    let moves: Int
    @Binding var isOpen: Bool
    @Environment(\.dismissSearch) private var dismissSearch
    @Environment(\.isSearching) private var isSearching

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: moves) {
                dismissSearch()
            }
            .onChange(of: isSearching, initial: true) {
                isOpen = isSearching
            }
    }
}

/// A place found by a search: shown, then dropped.
struct PlaceSearchResult: Identifiable, Sendable {
    let id: Int
    let name: String
    let detail: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Searches Apple's map for places by name, near where the map is.
@MainActor
@Observable
final class PlaceSearch {
    /// The places found by the last search; `nil` before one.
    private(set) var results: [PlaceSearchResult]?
    private(set) var isSearching = false
    @ObservationIgnored private var search: MKLocalSearch?
    /// Counts the searches, so only the last one's results are shown.
    @ObservationIgnored private var searches = 0

    func find(_ text: String, near point: CLLocationCoordinate2D) {
        clear()
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = MKCoordinateRegion(center: point, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        let search = MKLocalSearch(request: request)
        self.search = search
        let number = searches
        isSearching = true
        // The search ends once, so holding `self` until then leaks nothing.
        search.start { response, _ in
            // 2026-11-27: the place named as typed first, as the list's
            // own matches are (``PlaceSearchOrder``).
            let items = PlaceSearchOrder.ordered(response?.mapItems ?? [], query: query) { $0.name ?? "" }
            let found = items.prefix(20).enumerated().map { index, item in
                PlaceSearchResult(
                    id: index,
                    name: item.name ?? "",
                    detail: item.address?.fullAddress ?? "",
                    latitude: item.location.coordinate.latitude,
                    longitude: item.location.coordinate.longitude
                )
            }
            Task { @MainActor in
                guard self.searches == number else { return }
                self.results = found
                self.isSearching = false
            }
        }
    }

    func clear() {
        search?.cancel()
        search = nil
        searches += 1
        results = nil
        isSearching = false
    }
}
