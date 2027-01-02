import Combine
import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// The app's settings: the game's language (decision 257; decision 381
/// moved it here from the start screen), the music and the sound effects
/// on or off, and their three volumes (``GameAudio``, decision 219), from
/// the start screen and the game menu. Kept on the
/// device, never in a save. Under them, from a game, that game's own
/// settings (decision 154); the 3D city preview (decision 152); the app's
/// version and a way to report a problem (decision 127), and the data
/// sources and licences (decision 381).
struct SettingsView: View {
    /// Decision 1946: the pages the settings open as sheets, shown by one
    /// `sheet(item:)`: with a modifier for each, two asked for at once could
    /// leave one that never opens.
    private enum SettingsSheet: Identifiable {
        /// The help guide (decision 177).
        case help
        /// The data sources and licences (decision 381).
        case dataSources
        /// Decision 2102: with its store, and the hub with its game, so
        /// neither can open as an empty sheet.
        case mapUnlock(IAPStoreModel)
        case linkedPage(LinkedPage)
        /// Decision 1195: the Melody Workshop's Sound Hub, in a game.
        case soundHub(GameSession)

        var id: String {
            switch self {
            case .help: "help"
            case .dataSources: "dataSources"
            case .mapUnlock: "mapUnlock"
            case .linkedPage(let page): "linkedPage.\(page.id)"
            case .soundHub: "soundHub"
            }
        }
    }

    let audio: GameAudio
    /// For the data sources (``DataSourcesView``) and Help's row to them.
    let launcher: GameLauncher
    /// What is in the game the settings were opened from
    /// (``GameSession/problemReportGame``), for a problem report; `nil`
    /// from the start screen.
    var game: String? = nil
    /// Decision 266, later: the lessons played on this device, for a
    /// problem report (``GameLauncher/lessonReport(in:)``).
    var lessons: String? = nil
    /// The game the settings were opened from, for its own settings
    /// (decision 154: holidays and other events); `nil` from the start
    /// screen.
    var session: GameSession? = nil
    @Environment(\.onMap3D) private var onMap3D
    @Environment(IAPStoreModel.self) private var store: IAPStoreModel?
    @Environment(\.dismiss) private var dismiss
    /// Decision 1946: the page open over the settings, one at a time.
    @State private var activeSheet: SettingsSheet?
    @State private var cityViewArea: CityViewArea?
    /// Decision 229: whether the game's own 3D map is open.
    @State private var showsMap3D = false
    /// Decision 313: whether a pinch past the 2D map's closest zoom opens
    /// the 3D map (on unless turned off; the 3D button always does).
    @AppStorage(Map3DHandoff.pinchOpensKey) private var pinchOpens3D = true
    /// Decision 1866: every game but the tutorial and the lessons starts in
    /// 3D, unless turned off.
    @AppStorage(Map3DPlayableSettings.startIn3DKey) private var startIn3D = Map3DPlayableSettings.defaultStartIn3D
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice
    /// Decision 2330: how much traffic the 3D map's streets have.
    @AppStorage(Map3DTrafficDensity.key) private var trafficDensity: Map3DTrafficDensity = .normal
    /// Decision 175: the secretary room's settings, on the device.
    @AppStorage(SecretarySettings.pauseKey) private var pausesForImportantEvents = true
    @AppStorage(SecretarySettings.nightSkipKey) private var skipsQuietNights = false
    /// Decision 1206: automatic high-speed (60×+) slowdown guardrail on device.
    @AppStorage(SecretarySettings.highSpeedGuardrailKey) private var highSpeedGuardrailEnabled = true
    @AppStorage(SecretarySettings.highSpeedGuardrailTrainStuckKey) private var highSpeedGuardrailTrainStuck = true
    @AppStorage(SecretarySettings.highSpeedGuardrailStationFullKey) private var highSpeedGuardrailStationFull = true
    @AppStorage(SecretarySettings.highSpeedGuardrailCashCrisisKey) private var highSpeedGuardrailCashCrisis = true
    @AppStorage(SecretarySettings.monthlyKey) private var monthlyReportMode = MonthlyReportMode.openAndPause.rawValue
    /// The language menu's choice, read from the app's settings
    /// (decision 257).
    @State private var languageChoice = LanguageChoice.saved
    /// What the player is told after choosing a language: it takes effect
    /// the next time the game opens.
    @State private var languageNote: String?
    /// Decision 182: the map's time of day and weather, on the device.
    @AppStorage(MapAmbienceSettings.dayNightKey) private var showsDayNight = true
    @AppStorage(MapAmbienceSettings.weatherKey) private var showsWeather = true
    @AppStorage(MapAmbienceSettings.realTrainsKey) private var showsRealTrains = true
    @AppStorage(MapAmbienceSettings.frameRateKey) private var showsFrameRate = false
    /// Decision 788: the winter event's decorations on the map.
    @AppStorage(WinterEvent.decorationsKey) private var showsFestiveDecorations = true
    /// Decision 672: the tunnels seen through the ground in the 3D map.
    @AppStorage(MapAmbienceSettings.undergroundKey) private var showsUnderground = false
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): show 3D cab interior in `.cab` view.
    @AppStorage(MapAmbienceSettings.cabInteriorKey) private var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): native system TTS cabin announcements while following a train.
    @AppStorage(MapAmbienceSettings.cabAnnouncerKey) private var cabAnnouncerEnabled = CabAnnouncerMode.defaultEnabled
    /// Decision 2583: landmarks told of before they come by the window.
    @AppStorage(Map3DWindowSights.storageKey) private var showsWindowSights = Map3DWindowSights.defaultEnabled
    /// Decision 1964: which way the driving lever goes for power, on the device.
    @AppStorage(ManualDrive.LeverDirectionMode.key) private var leverDirectionMode: ManualDrive.LeverDirectionMode = .regional
    /// Decision 216: the lines' colours, on the device.
    @AppStorage(LinePalette.key) private var linePalette: LinePalette = .standard
    /// Decision 1079 (LOCAL-CURRENCY): show local map currency automatically
    /// or always New Taiwan dollars, on the device.
    @AppStorage(CurrencyDisplayMode.key) private var currencyDisplayMode: CurrencyDisplayMode = .automatic
    /// Decision 1261: the game's colours, read and applied at the window's
    /// root (``View/alongAppearanceFromSettings()``).
    @AppStorage(AppearancePreference.key) private var appearance: AppearancePreference = .standard
    /// Decision 427: the pack's E1000 look for the push-pull Tze-Chiang.
    @AppStorage(TrainPack.pushPullE1000Key) private var trainPackPushPullE1000 = false
    /// Decision 351: the demo mode's hidden switch, in a test build, and
    /// the taps on the version row that show it.
    @AppStorage(DemoMode.switchKey) private var demoModeOn = false
    @State private var demoModeReveal = DemoMode.Reveal()
    /// AIRPORT-TV-SPOTTER: spotted aircraft liveries (4 types × 7 original colours).
    @State private var spottedLiveries = AirSpotterStore.load()
    /// Decision 434: whether the train showcase (decision 492: the
    /// garage, for every player) is open.
    @State private var showsTrainShowcase = false
    /// Decision 585: the collection's page shown (the garage became its
    /// trains page).
    @State private var collectionPage = FerryCollection.Page.trains
    /// Decision 632: the ferries' or cable cars' stage, when open.
    /// Decision 701: with the aircraft the aircraft stage opens on.
    @State private var shownExhibit: Map3DCollectionShowcase.Exhibit.Shown?
    /// Decision 701: the day of this game's airports (empty without a
    /// game or airports).
    @State private var airportDays: [AirportDay] = []
    /// Decision 776, later: the map packs' downloads as last heard
    /// (``MapPackDownloads/statusChanged``); read afresh until then.
    @State private var mapPackStatuses: [OverseasMap: MapPackStatus] = [:]
    /// MAP-PACK-UPDATE: whether a player-asked update of each city's pack
    /// still got an earlier version from the server, as last heard.
    @State private var mapPackUpdateStillEarlier: [OverseasMap: Bool] = [:]
    /// Decision 1118: counts the news of a download's progress
    /// (``MapPackDownloads/progressChanged``), so its row is read afresh.
    @State private var mapPackProgress = 0
    /// Decision 1288: bumped when a download joins or leaves the waiting
    /// line (its status stays downloading), so its row is read afresh.
    @State private var mapPackQueueChanges = 0
    /// Decision 2074: counts the news of Taiwan's extra layers
    /// (``TaiwanOverlayPackStore/changed``), so their row is read afresh.
    @State private var taiwanOverlayNews = 0
    /// MAP-PACK-MANAGE: the city whose map pack the player asked to remove,
    /// while the question is shown.
    @State private var removingMapPack: OverseasMap?
    /// Decision 1229: per-part download statuses & confirmation dialogs for
    /// multi-part maps (Japan's optional prefecture packs).
    @State private var mapPackPartStatuses: [MapPackPart: MapPackStatus] = [:]
    @State private var mapPackPartUpdateStillEarlier: [MapPackPart: Bool] = [:]
    @State private var removingMapPackPart: MapPackPart?
    @State private var removingAllPartsCity: OverseasMap?

    @ViewBuilder
    private func sheetContent(_ sheet: SettingsSheet) -> some View {
        switch sheet {
        case .help:
            HelpView(language: .app, launcher: launcher)
        case .dataSources:
            DataSourcesView(launcher: launcher)
        case .mapUnlock(let store):
            MapUnlockSheet(store: store, language: DisplayLanguage.app)
        case .linkedPage(let page):
            SafariView(url: page.url)
                .ignoresSafeArea()
        case .soundHub(let session):
            MelodyWorkshopView(
                session: session,
                draft: MelodyDraft(newIn: session.world, language: DisplayLanguage.app),
                initialTab: .cabChime
            )
            .coversTheMap(session)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                LanguagePart(host: self)
                AppearancePart(host: self)
                CurrencyPart(host: self)
                SoundPart(host: self)
                MapPart(host: self)
                DrivingPart(host: self)
                LineColoursPart(host: self)
                if let session {
                    EventsPart(host: self, session: session)
                    // Decision 2257: this game's money rules.
                    WorldRulesSection(session: session)
                    SecretaryPart(host: self, language: session.language)
                }
                if let session {
                    Map3DPart(host: self, session: session)
                }
                GaragePart(host: self)
                if GameWebsite.home != nil {
                    PreviewPart(host: self)
                }
                if TestBuild.isTest {
                    TestPart(host: self)
                }
                if let store, store.snapshot.isPaywallActive {
                    PurchasesPart(host: self, store: store)
                }
                AboutPart(host: self)
            }
            .listStyle(.insetGrouped)
            .modifier(Covers(host: self))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("settings.done")
                }
            }
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct Covers: ViewModifier {
        let host: SettingsView
        func body(content: Content) -> some View { host.covers(content) }
    }

    private struct LanguagePart: View {
        let host: SettingsView
        var body: some View { host.languageSection }
    }

    private struct AppearancePart: View {
        let host: SettingsView
        var body: some View { host.appearanceSection }
    }

    private struct CurrencyPart: View {
        let host: SettingsView
        var body: some View { host.currencySection }
    }

    private struct SoundPart: View {
        let host: SettingsView
        var body: some View { host.soundSection }
    }

    private struct MapPart: View {
        let host: SettingsView
        var body: some View { host.mapSection }
    }

    private struct DrivingPart: View {
        let host: SettingsView
        var body: some View { host.drivingSection }
    }

    private struct LineColoursPart: View {
        let host: SettingsView
        var body: some View { host.lineColoursSection }
    }

    private struct EventsPart: View {
        let host: SettingsView
        let session: GameSession
        var body: some View { host.eventsSection(session) }
    }

    private struct SecretaryPart: View {
        let host: SettingsView
        let language: DisplayLanguage
        var body: some View { host.secretarySection(language) }
    }

    private struct Map3DPart: View {
        let host: SettingsView
        let session: GameSession
        var body: some View { host.map3DSection(session) }
    }

    private struct GaragePart: View {
        let host: SettingsView
        var body: some View { host.garageSection }
    }

    private struct PreviewPart: View {
        let host: SettingsView
        var body: some View { host.previewSection }
    }

    private struct TestPart: View {
        let host: SettingsView
        var body: some View { host.testSection }
    }

    private struct PurchasesPart: View {
        let host: SettingsView
        let store: IAPStoreModel
        var body: some View { host.purchasesSection(store) }
    }

    private struct AboutPart: View {
        let host: SettingsView
        var body: some View { host.aboutSection }
    }

    private func covers(_ content: some View) -> some View {
        content
            .fullScreenCover(item: $cityViewArea) { area in
                CityView3D(area: area, close: { cityViewArea = nil })
            }
            .fullScreenCover(isPresented: $showsMap3D) {
                if let session {
                    Map3DPreviewScreen(session: session, close: { showsMap3D = false })
                }
            }
            .fullScreenCover(isPresented: $showsTrainShowcase) {
                TrainShowcaseScreen(close: { showsTrainShowcase = false })
            }
            .fullScreenCover(item: $shownExhibit) { shown in
                TrainShowcaseScreen(exhibit: shown.exhibit, focus: shown.focus, close: { shownExhibit = nil })
            }
            .sheet(item: $activeSheet) { sheetContent($0) }
            .alert(
                Text(verbatim: DisplayLanguage.app.text("Language", "語言")),
                isPresented: Binding(get: { languageNote != nil }, set: { if !$0 { languageNote = nil } })
            ) {
                Button {
                    languageNote = nil
                } label: {
                    Text(verbatim: DisplayLanguage.app.text("OK", "好"))
                }
            } message: {
                Text(verbatim: languageNote ?? "")
            }
    }

    /// Decision 257: the game's own language menu, as on the reference's
    /// home screen (iOS shows an app's language in Settings only on a
    /// device with two or more languages). At the top since decision 381,
    /// where a player who cannot read the current language finds it: each
    /// choice is named in itself.
    private var languageSection: some View {
        let language = DisplayLanguage.app
        return Section {
            Picker(selection: languageChoiceBinding) {
                ForEach(LanguageChoice.allCases, id: \.self) { choice in
                    Text(verbatim: choice.title(in: language, on: .current)).tag(choice)
                }
            } label: {
                Label("Language", systemImage: "globe")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settings.language")
        } footer: {
            Text(verbatim: language.text(
                "A new language shows the next time the game opens.",
                "換了語言，下次開啟遊戲時生效。"
            ))
        }
    }

    /// The language menu's selection: saves the choice, and tells the
    /// player to reopen the game when the language may change.
    private var languageChoiceBinding: Binding<LanguageChoice> {
        Binding {
            languageChoice
        } set: { choice in
            if choice.needsRestart(from: languageChoice, showing: .app) {
                languageNote = choice.restartNote(in: .app, on: .current)
            }
            languageChoice = choice
            choice.save()
        }
    }

    /// Decision 1261: three cards, Daylight Route Map, Night Control Room
    /// and Match Device, as the Android version's appearance setting.
    private var appearanceSection: some View {
        let language = session?.language ?? DisplayLanguage.app
        return Section {
            AppearanceChoiceCards(selection: $appearance, language: language, screen: "settings")
        } header: {
            Text(verbatim: AppearancePreference.settingTitle(in: language))
        } footer: {
            Text(verbatim: AppearancePreference.footer(in: language))
        }
    }

    /// Decision 1079 (LOCAL-CURRENCY): display local currency per map
    /// (automatic) or always New Taiwan dollars, taking effect immediately.
    private var currencySection: some View {
        let language = session?.language ?? DisplayLanguage.app
        return Section {
            Picker(selection: $currencyDisplayMode) {
                ForEach(CurrencyDisplayMode.allCases, id: \.self) { mode in
                    Text(verbatim: mode.title(in: language)).tag(mode)
                }
            } label: {
                Label {
                    Text(verbatim: CurrencyDisplayMode.settingTitle(in: language))
                } icon: {
                    Image(systemName: "banknote")
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settings.currencyDisplayMode")
            .onChange(of: currencyDisplayMode) { _, newValue in
                if let session {
                    session.applyCurrencyDisplayMode(newValue)
                } else {
                    DisplayCurrency.setMode(newValue)
                }
            }
        } footer: {
            Text(verbatim: CurrencyDisplayMode.footerNote(in: language))
        }
    }

    /// The music and the sounds on or off, and under each its volumes
    /// (decision 219, stage 2): the music, the station chimes and the
    /// other effects. Kept on the device, for every game.
    private var soundSection: some View {
        let language = DisplayLanguage.app
        return Section {
            Toggle(isOn: Binding(get: { audio.musicOn }, set: { audio.setMusicOn($0) })) {
                Label("Music", systemImage: "music.note")
            }
            .accessibilityIdentifier("settings.music")
            volumeSlider(.music, title: language.text("Music Volume", "音樂音量"), systemImage: "music.note.list")
                .disabled(!audio.musicOn)
            // Decision 1088 (REF-MUSIC-MOOD-POOLS): adaptive or locked music mood pool.
            Picker(selection: Binding(get: { audio.moodMode }, set: { audio.setMoodMode($0) })) {
                ForEach(MusicMoodMode.allChoices, id: \.self) { choice in
                    Text(verbatim: choice.title(in: language)).tag(choice)
                }
            } label: {
                Label {
                    Text(verbatim: MusicMoodMode.settingTitle(in: language))
                } icon: {
                    Image(systemName: "waveform.path.ecg")
                }
            }
            .pickerStyle(.menu)
            .disabled(!audio.musicOn)
            .accessibilityIdentifier("settings.musicMoodMode")
            LabeledContent {
                Label {
                    Text(verbatim: audio.activeMoodPool.label(in: language))
                } icon: {
                    Image(systemName: audio.activeMoodPool.zone.symbolName)
                }
                .foregroundStyle(Theme.textSecondary)
            } label: {
                Text(verbatim: MusicMoodMode.currentMoodTitle(in: language))
            }
            .disabled(!audio.musicOn)
            .accessibilityIdentifier("settings.musicMoodCurrent")
            Toggle(isOn: Binding(get: { audio.soundsOn }, set: { audio.setSoundsOn($0) })) {
                Label("Sound Effects", systemImage: "speaker.wave.2")
            }
            .accessibilityIdentifier("settings.sounds")
            volumeSlider(.chimes, title: language.text("Station Chimes", "車站鈴聲"), systemImage: "bell")
                .disabled(!audio.soundsOn)
            volumeSlider(.effects, title: language.text("Other Effects", "其他音效"), systemImage: "hammer")
                .disabled(!audio.soundsOn)
            // Decision 1195 (`MELODY-WORKSHOP-SOUND-HUB`): 1-bar cab announcement chime.
            let cabChoices: [CabChimeSelection] = {
                var list: [CabChimeSelection] = [.automatic]
                    + CabChimePreset.allCases.map(CabChimeSelection.official)
                if case .custom = audio.cabChimeMode {
                    list.append(audio.cabChimeMode)
                }
                list.append(.off)
                return list
            }()
            Picker(selection: Binding(get: { audio.cabChimeMode }, set: { audio.setCabChimeMode($0) })) {
                ForEach(cabChoices, id: \.self) { choice in
                    Text(verbatim: choice.title(in: language)).tag(choice)
                }
            } label: {
                Label {
                    Text(verbatim: CabChime.title(in: language))
                } icon: {
                    Image(systemName: "bell.and.waves.left.and.right")
                }
            }
            .pickerStyle(.menu)
            .disabled(!audio.soundsOn)
            .accessibilityIdentifier("settings.cabChime")
            // Decision 1243 (PR-A3): device-side shared timbre for player departure melodies and 1-bar cab chimes.
            Picker(selection: Binding(get: { audio.melodyTimbre }, set: { audio.setMelodyTimbre($0) })) {
                ForEach(PlayerMelodySynth.Timbre.allCases, id: \.self) { choice in
                    Text(verbatim: choice.title(in: language)).tag(choice)
                }
            } label: {
                Label {
                    Text(verbatim: PlayerMelodySynth.Timbre.settingTitle(in: language))
                } icon: {
                    Image(systemName: "pianokeys")
                }
            }
            .pickerStyle(.menu)
            .disabled(!audio.soundsOn)
            .accessibilityIdentifier("settings.melodyTimbre")
            if let session {
                Button {
                    activeSheet = .soundHub(session)
                } label: {
                    Label {
                        Text(verbatim: MelodyWorkshopHubText.openHubButtonTitle(in: language))
                    } icon: {
                        Image(systemName: "music.note.house")
                    }
                }
                .accessibilityIdentifier("settings.soundHub")
            }
        } header: {
            Text("Sound")
        } footer: {
            Text(verbatim: DeviceFamily.current.soundNote(in: language) + " " + MusicMoodMode.footerNote(in: language))
        }
    }

    /// One of the three volumes, from silent to as loud as the game makes it.
    private func volumeSlider(_ category: SoundCategory, title: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
            Slider(
                value: Binding(get: { audio.volumes.level(of: category) }, set: { audio.setVolume($0, of: category) }),
                in: 0...1
            ) {
                Text(verbatim: title)
            } minimumValueLabel: {
                Image(systemName: "speaker.fill")
                    .foregroundStyle(Theme.textSecondary)
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill")
                    .foregroundStyle(Theme.textSecondary)
            }
            .accessibilityIdentifier("settings.volume.\(category.rawValue)")
        }
    }

    /// Use the same protection for the storage advice and both kinds of removal.
    private var playingMapPack: OverseasMap? {
        guard let session else { return nil }
        return session.overseasCity ?? launcher.overseasGrounds.first { $0.holds(session.world) }?.city
    }

    /// Decision 182: whether the map shows the time of day and the weather;
    /// decision 304: and the real lines' trains; decision 328: and its
    /// frame readout.
    private var mapSection: some View {
        Section {
            Toggle(isOn: $showsDayNight) {
                Label("Day and Night", systemImage: "moon.stars")
            }
            .accessibilityIdentifier("settings.dayNight")
            Toggle(isOn: $showsWeather) {
                Label("Weather Effects", systemImage: "cloud.rain")
            }
            .accessibilityIdentifier("settings.weather")
            Toggle(isOn: $showsRealTrains) {
                Label("Real Trains", systemImage: "tram")
            }
            .accessibilityIdentifier("settings.realTrains")
            Toggle(isOn: $showsCabInterior) {
                Label {
                    Text(verbatim: Map3DCabViewMode.toggleTitle(in: DisplayLanguage.app))
                } icon: {
                    Image(systemName: "tram.fill")
                }
            }
            .accessibilityIdentifier("settings.cabInterior")
            Toggle(isOn: $cabAnnouncerEnabled) {
                Label {
                    Text(verbatim: CabAnnouncerMode.toggleTitle(in: DisplayLanguage.app))
                } icon: {
                    Image(systemName: cabAnnouncerEnabled ? "megaphone.fill" : "speaker.slash.fill")
                }
            }
            .accessibilityIdentifier("settings.cabAnnouncer")
            .onChange(of: cabAnnouncerEnabled) { _, enabled in
                session?.cabAnnouncerEnabled = enabled
                if !enabled {
                    audio.handleCabAnnouncement(nil)
                }
            }
            Toggle(isOn: $showsWindowSights) {
                Label {
                    Text(verbatim: Map3DWindowSights.settingTitle(in: DisplayLanguage.app))
                } icon: {
                    Image(systemName: "binoculars.fill")
                }
            }
            .accessibilityIdentifier("settings.windowSights")
            Toggle(isOn: $showsFrameRate) {
                Label("Frame Rate", systemImage: "speedometer")
            }
            .accessibilityIdentifier("settings.frameRate")
            // Decision 788: only while the winter event is on; decision
            // 2173: or the opening festival.
            if WinterEvent.isOn(at: Date()) || OpeningEvent.isOn(at: EventClock.now) {
                Toggle(isOn: $showsFestiveDecorations) {
                    Label("Festive Decorations", systemImage: "sparkles")
                }
                .accessibilityIdentifier("settings.festiveDecorations")
            }
            taiwanOverlayRow
            // Decision 1288: the system's cache of the map packs broke when
            // the app was updated; only reinstalling the app mends it.
            let _ = mapPackQueueChanges
            if MapPackDownloads.needsReinstall() {
                Label {
                    Text(verbatim: MapPackTrouble.reinstallNote(in: DisplayLanguage.app))
                        .font(.footnote)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .accessibilityIdentifier("settings.mapPack.reinstall")
            }
            let storageLanguage = languageChoice.appleLanguages?.first.map { DisplayLanguage(localization: $0) } ?? .app
            MapPackStorageSummary(playing: playingMapPack, revision: mapPackQueueChanges, language: storageLanguage)
                .id(playingMapPack)
            // Decision 776, later: how each open city's map pack stands.
            ForEach(OverseasMap.allCases.filter(OverseasMaps.open.contains), id: \.self) { city in
                let status = mapPackStatuses[city] ?? MapPackDownloads.status(city)
                LabeledContent {
                    // Decision 1118: with how much of a download has come.
                    let _ = mapPackProgress
                    let _ = mapPackQueueChanges
                    Text(verbatim: status.text(
                        in: DisplayLanguage.app, carried: city.isCarried, percent: MapPackDownloads.percent(city),
                        queued: MapPackDownloads.isQueued(city)
                    ))
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: city.mapPackTitle(in: DisplayLanguage.app))
                            // JAPAN-MAP-NAME: which prefectures the one pack holds.
                            if let places = city.mapPackPlaces(in: DisplayLanguage.app) {
                                Text(verbatim: places)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "map")
                    }
                }
                .accessibilityIdentifier("settings.mapPack.\(city.rawValue)")
                // MAP-PACK-MANAGE: remove the pack, or download it again.
                mapPackAction(city, status: status)
                // Decision 1229: per-prefecture independent download & removal.
                if city.supportsPartDownloads {
                    mapPackPartsGroup(city)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: MapPackDownloads.statusChanged).receive(on: DispatchQueue.main)) { _ in
                for city in OverseasMaps.open {
                    mapPackStatuses[city] = MapPackDownloads.status(city)
                    mapPackUpdateStillEarlier[city] = MapPackDownloads.updateStillEarlier(city)
                    for part in city.parts {
                        mapPackPartStatuses[part] = MapPackDownloads.status(part)
                        mapPackPartUpdateStillEarlier[part] = MapPackDownloads.updateStillEarlier(part)
                    }
                }
                mapPackQueueChanges += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: MapPackDownloads.progressChanged).receive(on: DispatchQueue.main)) { _ in
                mapPackProgress += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: TaiwanOverlayPackStore.changed).receive(on: DispatchQueue.main)) { _ in
                taiwanOverlayNews += 1
            }
        } header: {
            Text("Map")
        } footer: {
            Text("Day and night: the map gets dark at night, and stations, trains and windows light up. Weather effects: rain and lightning on rainy and stormy days, and a typhoon sign at the stations a typhoon hits. Real trains: on a real-world map, the real lines' trains run faintly by their timetables; they carry none of your passengers and never get in your trains' way. Frame rate: the flat map shows how smoothly it draws; tap the number to see what takes the time.")
        }
    }

    /// Decision 2074: Taiwan's extra layers on or off, only while a signed
    /// pack of them is loaded; nothing at all otherwise.
    @ViewBuilder
    private var taiwanOverlayRow: some View {
        let _ = taiwanOverlayNews
        if TaiwanOverlayPackStore.loadedPack != nil {
            Toggle(isOn: Binding(
                get: { launcher.preferences.isTaiwanPlusEnabled },
                set: { launcher.setTaiwanPlusEnabled($0) }
            )) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: TaiwanOverlayPackStore.settingTitle(in: DisplayLanguage.app))
                        Text(verbatim: TaiwanOverlayPackStore.settingNote(in: DisplayLanguage.app))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "building.2")
                }
            }
            .accessibilityIdentifier("settings.taiwanPlus")
        }
    }

    /// Decision 1964: which way the lever goes for power when the player
    /// drives a train by hand: the map's own region's, or always one.
    private var drivingSection: some View {
        let language = session?.language ?? DisplayLanguage.app
        return Section {
            Picker(selection: $leverDirectionMode) {
                ForEach(ManualDrive.LeverDirectionMode.allCases, id: \.self) { mode in
                    Text(verbatim: mode.title(in: language)).tag(mode)
                }
            } label: {
                Label {
                    Text(verbatim: ManualDrive.LeverDirectionMode.settingTitle(in: language))
                } icon: {
                    Image(systemName: "arrow.up.and.down")
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settings.leverDirection")
        } footer: {
            Text(verbatim: ManualDrive.LeverDirectionMode.settingFooter(in: language))
        }
    }

    /// Decision 216: the colour-blind-safe palette for the lines.
    private var lineColoursSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { linePalette == .colourBlindSafe },
                set: { linePalette = $0 ? .colourBlindSafe : .standard }
            )) {
                Label("High-Contrast Line Colours", systemImage: "eye")
            }
            .accessibilityIdentifier("settings.colourBlindLines")
        } header: {
            Text("Line Colours")
        } footer: {
            Text("Lines use colours that are easier to tell apart, and every line badge shows its code.")
        }
    }

    /// MAP-PACK-MANAGE: the button under a city's map pack row: remove it
    /// (asked first; not while a game on its map is open) or download it
    /// again; nothing for a pack the app carries or one still coming.
    /// MAP-PACK-UPDATE: and update one read from an earlier version.
    @ViewBuilder
    private func mapPackAction(_ city: OverseasMap, status: MapPackStatus) -> some View {
        let language = DisplayLanguage.app
        let playing = playingMapPack == city
        let _ = mapPackQueueChanges
        let offer = MapPackChoices.offer(
            city, status: status, carried: city.isCarried, playing: playing, queued: MapPackDownloads.isQueued(city)
        )
        if offer == .update, let title = MapPackChoices.buttonTitle(.update, in: language) {
            Button {
                // With no game on its map open, a new version that does not
                // come is fetched whole, as removing it and downloading it
                // again does.
                MapPackDownloader.update(city, refetch: !playing)
            } label: {
                Text(verbatim: title)
            }
            .accessibilityIdentifier("settings.mapPack.\(city.rawValue).update")
        }
        // Beside Update, removing it, when no game on its map is open.
        let removal = offer == .update ? (playing ? MapPackChoices.Offer.none : .remove) : offer
        if let title = MapPackChoices.buttonTitle(removal, in: language) {
            // Decision 1118: or download it for the first time. Decision
            // 1288: or try again after it stopped, or leave the waiting line.
            let downloads = removal == .download || removal == .get || removal == .retry
            Button(role: downloads || removal == .cancel ? nil : .destructive) {
                if downloads {
                    MapPackDownloader.download(city)
                } else if removal == .cancel {
                    MapPackDownloader.cancel(city)
                } else {
                    removingMapPack = city
                }
            } label: {
                Text(verbatim: title)
            }
            .disabled(removal == .inUse)
            .accessibilityIdentifier("settings.mapPack.\(city.rawValue).action")
            .confirmationDialog(Text(verbatim: MapPackChoices.confirmation(city, in: language)),
                                isPresented: Binding(get: { removingMapPack == city }, set: { if !$0 { removingMapPack = nil } }),
                                titleVisibility: .visible) {
                Button(role: .destructive) {
                    Task { _ = await MapPackDownloader.remove(city) }
                } label: {
                    Text(verbatim: title)
                }
            }
        }
        let stillEarlier = mapPackUpdateStillEarlier[city] ?? MapPackDownloads.updateStillEarlier(city)
        let refreshed = MapPackDownloads.wasRefreshed(city)
        if let note = MapPackChoices.note(
            offer, city, in: language, megabytes: city.downloadMegabytes, updateStillEarlier: stillEarlier,
            queued: MapPackDownloads.isQueued(city), refreshed: refreshed
        ) {
            Text(verbatim: note)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (P1-D): subtle reopen hint when updated/redownloaded while in use.
        if offer == .inUse, refreshed {
            Text(verbatim: MapPackChoices.updatedReopenNote(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (F1/F2): retry fuse tripped on a version/manifest mismatch.
        if MapPackDownloads.isFuseBlocked(city) {
            Text(verbatim: MapPackRetryFuse.mismatchNote(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (F4) & 2266: why the rest waits until tomorrow.
        if let paused = MapPackChoices.pauseNote(city, status: status, in: language) {
            Text(verbatim: paused)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1288: why it stopped.
        if let trouble = MapPackDownloads.trouble(city), trouble.isShown(beside: offer) {
            Text(verbatim: trouble.note(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1331: removing it did not all go.
        if MapPackDownloads.removalFailed(city) {
            Text(verbatim: MapPackChoices.removalFailedNote(city, in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Decision 1229: collapsible prefecture pack list and bulk controls for
    /// multi-part maps (Japan's 7 optional prefecture packs).
    @ViewBuilder
    private func mapPackPartsGroup(_ city: OverseasMap) -> some View {
        let language = DisplayLanguage.app
        let playing = playingMapPack == city
        let parts = city.parts
        let downloadedCount = parts.count { part in
            if city.isCarried { return true }
            let st = mapPackPartStatuses[part] ?? MapPackDownloads.status(part)
            return st == .downloaded || st == .earlier
        }
        DisclosureGroup {
            ForEach(parts, id: \.self) { part in
                let partStatus = mapPackPartStatuses[part] ?? MapPackDownloads.status(part)
                LabeledContent {
                    let _ = mapPackProgress
                    let _ = mapPackQueueChanges
                    Text(verbatim: partStatus.text(
                        in: language, carried: city.isCarried, percent: MapPackDownloads.percent(part),
                        queued: MapPackDownloads.isQueued(part)
                    ))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: city.partTitle(part.folder, in: language))
                        if let mb = city.partDownloadMegabytes(part.folder) {
                            Text(verbatim: language.text("About \(mb) MB", "約 \(mb) MB"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("settings.mapPackPart.\(part.folder)")
                mapPackPartAction(part, status: partStatus, playing: playing)
            }
            if !city.isCarried {
                let hasDownloadable = parts.contains { part in
                    let st = mapPackPartStatuses[part] ?? MapPackDownloads.status(part)
                    let offer = MapPackChoices.offer(part, status: st, carried: false, playing: playing)
                    return offer == .get || offer == .download || offer == .retry
                }
                if hasDownloadable {
                    Button {
                        MapPackDownloader.downloadAllParts(of: city)
                    } label: {
                        Label {
                            Text(verbatim: MapPackChoices.downloadAllPartsTitle(in: language))
                        } icon: {
                            Image(systemName: "arrow.down.circle")
                        }
                    }
                    .accessibilityIdentifier("settings.mapPack.\(city.rawValue).downloadAllParts")
                }
                if downloadedCount > 0 {
                    Button(role: .destructive) {
                        removingAllPartsCity = city
                    } label: {
                        Label {
                            Text(verbatim: MapPackChoices.removeAllPartsTitle(in: language))
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                    .disabled(playing)
                    .accessibilityIdentifier("settings.mapPack.\(city.rawValue).removeAllParts")
                    .confirmationDialog(
                        Text(verbatim: MapPackChoices.removeAllPartsConfirmation(city, in: language)),
                        isPresented: Binding(get: { removingAllPartsCity == city }, set: { if !$0 { removingAllPartsCity = nil } }),
                        titleVisibility: .visible
                    ) {
                        Button(role: .destructive) {
                            Task { _ = await MapPackDownloader.removeAllParts(of: city) }
                        } label: {
                            Text(verbatim: MapPackChoices.removeAllPartsTitle(in: language))
                        }
                    }
                }
            }
        } label: {
            Label {
                Text(verbatim: MapPackChoices.prefecturePacksTitle(downloaded: downloadedCount, total: parts.count, in: language))
            } icon: {
                Image(systemName: "square.grid.2x2")
            }
            .accessibilityIdentifier("settings.mapPack.\(city.rawValue).parts")
        }
    }

    /// Decision 1229: action buttons and notes for a single optional
    /// prefecture pack row in Settings.
    @ViewBuilder
    private func mapPackPartAction(_ part: MapPackPart, status: MapPackStatus, playing: Bool) -> some View {
        let language = DisplayLanguage.app
        let _ = mapPackQueueChanges
        let offer = MapPackChoices.offer(
            part, status: status, carried: part.city.isCarried, playing: playing, queued: MapPackDownloads.isQueued(part)
        )
        if offer == .update, let title = MapPackChoices.buttonTitle(.update, in: language) {
            Button {
                MapPackDownloader.update(part, refetch: !playing)
            } label: {
                Text(verbatim: title)
            }
            .accessibilityIdentifier("settings.mapPackPart.\(part.folder).update")
        }
        let removal = offer == .update ? (playing ? MapPackChoices.Offer.none : .remove) : offer
        if let title = MapPackChoices.buttonTitle(removal, in: language) {
            let downloads = removal == .download || removal == .get || removal == .retry
            Button(role: downloads || removal == .cancel ? nil : .destructive) {
                if downloads {
                    MapPackDownloader.download(part)
                } else if removal == .cancel {
                    MapPackDownloader.cancel(part)
                } else {
                    removingMapPackPart = part
                }
            } label: {
                Text(verbatim: title)
            }
            .disabled(removal == .inUse)
            .accessibilityIdentifier("settings.mapPackPart.\(part.folder).action")
            .confirmationDialog(
                Text(verbatim: MapPackChoices.confirmation(part, in: language)),
                isPresented: Binding(get: { removingMapPackPart == part }, set: { if !$0 { removingMapPackPart = nil } }),
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    Task { _ = await MapPackDownloader.remove(part) }
                } label: {
                    Text(verbatim: title)
                }
            }
        }
        let stillEarlier = mapPackPartUpdateStillEarlier[part] ?? MapPackDownloads.updateStillEarlier(part)
        let refreshed = MapPackDownloads.wasRefreshed(part)
        if let note = MapPackChoices.note(
            offer, part, in: language, megabytes: nil, updateStillEarlier: stillEarlier,
            queued: MapPackDownloads.isQueued(part), refreshed: refreshed
        ) {
            Text(verbatim: note)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (P1-D): subtle reopen hint when updated/redownloaded while in use.
        if offer == .inUse, refreshed {
            Text(verbatim: MapPackChoices.updatedReopenNote(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (F1/F2): retry fuse tripped on a version/manifest mismatch.
        if MapPackDownloads.isFuseBlocked(part) {
            Text(verbatim: MapPackRetryFuse.mismatchNote(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1812 (F4) & 2266: why the rest waits until tomorrow.
        if let paused = MapPackChoices.pauseNote(part, status: status, in: language) {
            Text(verbatim: paused)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1288: why it stopped.
        if let trouble = MapPackDownloads.trouble(part), trouble.isShown(beside: offer) {
            Text(verbatim: trouble.note(in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        // Decision 1331: removing it failed.
        if MapPackDownloads.removalFailed(part) {
            Text(verbatim: MapPackChoices.removalFailedNote(part, in: language))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Decision 154: how strongly the game's holidays (and later its other
    /// events) bite, kept in the game's save, and whose holidays they are.
    private func eventsSection(_ session: GameSession) -> some View {
        let language = session.language
        let current = session.world.disruptions?.level
        // Decision 154, later: a challenge's rules are fixed, so there the
        // menu shows what the game has and cannot be changed (an older save
        // with them on keeps them, and its result is not kept).
        let fixed = session.eventsAreFixed
        let levels: [DisruptionLevel?] = fixed ? [current] : [nil, .light, .standard]
        // Decision 258: the rules the game began with, which stay.
        let rules = NewGameRules(of: session.world)
        return Section {
            LabeledContent {
                Text(verbatim: language.text("\(rules.title(in: language)) rules", "\(rules.title(in: language))規則"))
            } label: {
                Label {
                    // Decision 498 (UI_GAPS B-1): it only shows, so say
                    // where the rules are chosen; a row that did nothing
                    // when tapped looked broken.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: language.text("Rules", "規則"))
                        Text(verbatim: language.text("Chosen when you start a new game.", "開新遊戲時選擇。"))
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } icon: {
                    Image(systemName: "list.bullet.rectangle")
                }
            }
            .accessibilityIdentifier("settings.rules")
            // Decision 184, later: a menu the ticks leave alone.
            TickStable(StableKey(current, levels, language)) {
                Picker(selection: Binding(get: { current }, set: { session.setDisruptionLevel($0) })) {
                    ForEach(levels, id: \.self) { level in
                        Text(verbatim: level?.title(in: language) ?? language.text("Off", "關")).tag(level)
                    }
                } label: {
                    Label {
                        Text(verbatim: language.text("Holidays and events", "連假與事件"))
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
                .accessibilityIdentifier("settings.disruptions")
            }
            .disabled(fixed)
            if let country = session.world.disruptions?.country {
                LabeledContent {
                    Text(verbatim: holidayCountryName(country, in: language))
                } label: {
                    Text(verbatim: language.text("Public holidays of", "國定假日"))
                }
            }
        } header: {
            Text(verbatim: language.text("This game", "這一局"))
        } footer: {
            if fixed, current != nil {
                Text(verbatim: GameSession.challengeSavedWithEventsText(in: language))
            } else if fixed {
                Text(verbatim: language.text(
                    "A challenge's rules are fixed and the same for every player: no holidays, weather, typhoons or fuel spells.",
                    "挑戰的規則固定，每位玩家都一樣：沒有連假、天氣、颱風與油電漲跌。"
                ))
            } else {
                Text(verbatim: language.text(
                    "Public holidays raise demand on every line, announced a week ahead. Rain lowers it, a typhoon (announced days ahead) cuts it at the stations in its path, and fuel spells change the day's energy cost. Light is half as strong as Standard. Applies to this game only.",
                    "國定假日時各線需求增加，一週前公布。下雨時需求減少，颱風（幾天前預警）讓路徑上的車站需求大減，油電價格偶爾漲跌、影響能源費。「輕」的影響是「標準」的一半。只套用在這一局。"
                ))
            }
        }
    }

    /// Decision 175: when the game stops by itself, and what happens when a
    /// month closes. Kept on the device, for every game.
    private func secretarySection(_ language: DisplayLanguage) -> some View {
        Section {
            Toggle(isOn: $pausesForImportantEvents) {
                Label {
                    Text(verbatim: language.text("Pause for important events", "重要事件自動暫停"))
                } icon: {
                    Image(systemName: "pause.circle")
                }
            }
            .accessibilityIdentifier("settings.autoPause")
            // Decision 305: the night's shortcut, pressed by itself.
            Toggle(isOn: $skipsQuietNights) {
                Label {
                    Text(verbatim: NightSkip.settingTitle(in: language))
                } icon: {
                    Image(systemName: "moon.zzz")
                }
            }
            .accessibilityIdentifier("settings.nightSkip")
            // Decision 1206: high-speed (60×+) operational UX guardrail.
            Toggle(isOn: $highSpeedGuardrailEnabled) {
                Label {
                    Text(verbatim: HighSpeedGuardrail.settingTitle(in: language))
                } icon: {
                    Image(systemName: "gauge.with.dots.needle.33percent")
                }
            }
            .accessibilityIdentifier("settings.highSpeedGuardrail")
            if highSpeedGuardrailEnabled {
                Toggle(isOn: $highSpeedGuardrailTrainStuck) {
                    Label {
                        Text(verbatim: HighSpeedGuardrail.Category.trainStuck.title(in: language))
                    } icon: {
                        Image(systemName: HighSpeedGuardrail.Category.trainStuck.symbolName)
                    }
                }
                .accessibilityIdentifier("settings.highSpeedGuardrail.trainStuck")
                Toggle(isOn: $highSpeedGuardrailStationFull) {
                    Label {
                        Text(verbatim: HighSpeedGuardrail.Category.stationFull.title(in: language))
                    } icon: {
                        Image(systemName: HighSpeedGuardrail.Category.stationFull.symbolName)
                    }
                }
                .accessibilityIdentifier("settings.highSpeedGuardrail.stationFull")
                Toggle(isOn: $highSpeedGuardrailCashCrisis) {
                    Label {
                        Text(verbatim: HighSpeedGuardrail.Category.cashCrisis.title(in: language))
                    } icon: {
                        Image(systemName: HighSpeedGuardrail.Category.cashCrisis.symbolName)
                    }
                }
                .accessibilityIdentifier("settings.highSpeedGuardrail.cashCrisis")
            }
            // Decision 184, later: a menu the ticks leave alone.
            TickStable(StableKey(monthlyReportMode, language)) {
                Picker(selection: $monthlyReportMode) {
                    ForEach(MonthlyReportMode.allCases, id: \.rawValue) { mode in
                        Text(verbatim: mode.title(in: language)).tag(mode.rawValue)
                    }
                } label: {
                    Label {
                        Text(verbatim: language.text("Monthly report", "每月報告"))
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
                .accessibilityIdentifier("settings.monthlyReport")
            }
        } header: {
            Text(verbatim: language.text("Secretary", "秘書室"))
        } footer: {
            Text(verbatim: language.text(
                "The game pauses when a typhoon is announced, a goal is met, the cash goes below zero or a challenge has a week left. As each month begins, a monthly report compares the month with the one before; it is always kept in the news log.",
                "颱風預警、目標達成、現金轉為負債、挑戰剩不到 7 天時，遊戲會自動暫停。每個月初有一張月報，和上個月比較；月報一定會記在新聞紀錄裡。"
            ) + language.text(" ", "") + NightSkip.settingFooter(in: language) + language.text(" ", "") + HighSpeedGuardrail.settingFooter(in: language) + language.text(
                " Applies to every game on this device.", "套用到這台裝置上的每一局。"
            ))
        }
    }

    /// Decision 229, step 1: this game's railway and town in native 3D.
    private func map3DSection(_ session: GameSession) -> some View {
        let language = DisplayLanguage.app
        return Section {
            // Decision 1840: not from the 3D map, which is this one: a
            // second one over it would end the first one's upkeep as it
            // closes (``GameSession/setMap3DOpen(_:)``).
            if !onMap3D {
                Button {
                    showsMap3D = true
                } label: {
                    Label {
                        Text(verbatim: language.text("3D Map of This Game", "這一局的 3D 地圖"))
                    } icon: {
                        Image(systemName: "view.3d")
                    }
                }
                .accessibilityIdentifier("settings.map3D")
            }
            Toggle(isOn: $pinchOpens3D) {
                Label {
                    Text(verbatim: language.text("Pinch Closer for 3D", "拉近自動變 3D"))
                } icon: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
            }
            .accessibilityIdentifier("settings.pinchOpens3D")
            .disabled(!map3DQuality.shows3D)
            Toggle(isOn: $startIn3D) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: language.text("Start Games in 3D", "預設 3D 開局"))
                        Text(verbatim: language.text(
                            "Off, you play on the 2D map. The tutorial and lessons always use it.",
                            "關掉就在 2D 地圖上玩；教學和課程一律用 2D 地圖。"
                        ))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    }
                } icon: {
                    Image(systemName: "cube.transparent")
                }
            }
            .accessibilityIdentifier("settings.startIn3D")
            .disabled(!map3DQuality.shows3D)
            // Decision 672: the tunnels seen through the ground, off by
            // default.
            Toggle(isOn: $showsUnderground) {
                Label {
                    Text(verbatim: language.text("Show Underground", "顯示地下"))
                } icon: {
                    Image(systemName: "square.3.layers.3d.down.right")
                }
            }
            .accessibilityIdentifier("settings.map3DUnderground")
            .disabled(!map3DQuality.shows3D)
            // Decision 238's later note: three looks, no sliders; decision
            // 365: and Off, the flat map only; decision 417: a short line
            // on what each gives, under the section.
            Picker(selection: $map3DQuality) {
                ForEach([Map3DQuality.automatic, .saving, .high, .off], id: \.self) { choice in
                    Text(verbatim: choice.name(in: language)).tag(choice)
                }
            } label: {
                Label {
                    Text(verbatim: language.text("3D Quality", "3D 畫質"))
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
            .accessibilityIdentifier("settings.map3DQuality")
            // Decision 2330: read every frame, so a change shows at once.
            Picker(selection: $trafficDensity) {
                ForEach(Map3DTrafficDensity.allCases, id: \.self) { choice in
                    Text(verbatim: choice.name(in: language)).tag(choice)
                }
            } label: {
                Label {
                    Text(verbatim: Map3DTrafficDensity.settingTitle(in: language))
                } icon: {
                    Image(systemName: "car.2")
                }
            }
            .accessibilityIdentifier("settings.map3DTrafficDensity")
            .disabled(!map3DQuality.shows3D)
        } footer: {
            Text(verbatim: ([language.text(
                "See your own railway, trains and town in 3D. Pinch closer and the map tilts. The number in the corner shows how smoothly it runs on this device. Pinch closer for 3D: pinching on past the flat map's closest view and letting go opens the 3D map; off, only the 3D button does. Start games in 3D: your games open on the 3D map; off, they open on the 2D map. Show underground: looking over the map, your tunnels, the trains in them and the underground platforms show through the ground. The flat map is not affected.",
                "用 3D 看你自己的鐵路、列車與城鎮。兩指拉近，地圖就會傾斜。角落的數字是這台裝置跑起來的流暢度。拉近自動變 3D：平面地圖拉到最近還繼續拉、放手就打開 3D 地圖；關掉時只有 3D 鈕會打開。預設 3D 開局：進入遊戲就是 3D 地圖；關掉則從 2D 地圖開始。顯示地下：俯瞰地圖時，隔著地面看得到你的隧道、隧道裡的列車和地下月台。2D 地圖不受影響。"
            ), Map3DTrafficDensity.settingFooter(in: language)] + [Map3DQuality.automatic, .saving, .high, .off].map {
                language.text("\($0.name(in: language)): ", "\($0.name(in: language))：") + $0.explanation(in: language)
            }).joined(separator: "\n"))
        }
    }

    /// Decision 492: the garage, decision 434's train showcase open to
    /// every player, from the start screen and from a game alike; decision
    /// 585 makes it the collection, with a page for the ferries.
    @ViewBuilder
    private var garageSection: some View {
        let language = DisplayLanguage.app
        Section {
            FittingSegments(
                label: FerryCollection.name(in: language),
                choices: FerryCollection.Page.allCases.map { page in (page, page.title(in: language)) },
                selection: $collectionPage,
                identifier: "settings.collectionPage"
            )
            switch collectionPage {
            case .trains:
                Button {
                    showsTrainShowcase = true
                } label: {
                    Label {
                        Text(verbatim: language.text("Trains up close", "近看列車"))
                    } icon: {
                        Image(systemName: "tram.fill")
                    }
                }
                .accessibilityIdentifier("settings.trainGarage")
            case .ferries:
                exhibitButton(.ferries, language)
                ForEach(FerryCollection.boats(in: language) + FerryCollection.routes(in: language)) { entry in
                    collectionEntry(entry, identifier: "settings.ferry.\(entry.id)")
                }
            case .cableways:
                exhibitButton(.cableways, language)
                ForEach(FerryCollection.cableways(in: language)) { entry in
                    collectionEntry(entry, identifier: "settings.cableway.\(entry.id)")
                }
            case .aircraft:
                exhibitButton(.aircraft, language)
                // Each aircraft's card opens the stage on that aircraft.
                ForEach(Array(AirCollection.aircraft(in: language).enumerated()), id: \.element.id) { index, entry in
                    Button {
                        shownExhibit = .init(.aircraft, focus: index)
                    } label: {
                        HStack(spacing: 12) {
                            collectionEntry(entry, identifier: "settings.aircraft.\(entry.id)")
                            Spacer(minLength: 0)
                            Image(systemName: "rotate.3d")
                                .foregroundStyle(Theme.accent)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text(verbatim: language.text("Opens it in 3D.", "打開 3D 近看。")))
                }
            }
        } header: {
            Text(verbatim: FerryCollection.name(in: language))
        } footer: {
            switch collectionPage {
            case .trains:
                Text(verbatim: language.text(
                    "See the game's trains up close: turn them round, change the time of day and take photos.",
                    "近看遊戲裡的列車：轉著看、換時段、拍照。"
                ))
            case .ferries:
                Text(verbatim: FerryCollection.note(in: language))
            case .cableways:
                Text(verbatim: FerryCollection.cablewayNote(in: language))
            case .aircraft:
                Text(verbatim: language.text(
                    "Tap an aircraft to see it up close: turn it round, change the time of day and take photos.",
                    "點一架飛機就能近看：轉著看、換時段、拍照。"
                ))
            }
        }
        if collectionPage == .aircraft {
            spottedLiveriesSection(language)
            airportsSection(language)
        }
    }

    /// AIRPORT-TV-SPOTTER: spotted original liveries matrix (4 types × 7 colours).
    private func spottedLiveriesSection(_ language: DisplayLanguage) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: spottedLiveries.progressText(in: language))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    if spottedLiveries.isComplete {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Theme.success)
                            .accessibilityHidden(true)
                    }
                }
                ProgressView(value: spottedLiveries.progressFraction)
                    .tint(Theme.primary)
            }
            .padding(.vertical, 2)
            .accessibilityIdentifier("settings.airSpotter.progress")

            ForEach(AirCollection.kinds, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: AirCollection.name(kind, in: language))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 8)
                        Text(verbatim: spottedLiveries.kindProgressText(for: kind, in: language))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 8) {
                        ForEach(AirLivery.all) { livery in
                            let seen = spottedLiveries.isSpotted(kind: kind, livery: livery.index)
                            Circle()
                                .fill(seen ? livery.swiftUIColor : Theme.chip)
                                .frame(width: 22, height: 22)
                                .overlay {
                                    if seen {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(ContrastingMark.isDark(on: Int(livery.hexRGB)) ? Color.black : Color.white)
                                    } else {
                                        Circle()
                                            .strokeBorder(livery.swiftUIColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.25, dash: [3, 2]))
                                    }
                                }
                                .accessibilityLabel(Text(verbatim: "\(livery.name(in: language)): \(seen ? language.text("Spotted", "已目擊") : language.text("Not yet spotted", "尚未目擊"))"))
                        }
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings.airSpotter.\(kind.rawValue)")
            }
        } header: {
            Text(verbatim: AirCollection.spottedLiveriesTitle(in: language))
                .onAppear { spottedLiveries = AirSpotterStore.load() }
        } footer: {
            Text(verbatim: AirCollection.spottedLiveriesNote(in: language))
        }
    }

    /// Decision 701: under the aircraft page, the two airports the stage
    /// shows and, in a game whose map has airports, each with its day.
    private func airportsSection(_ language: DisplayLanguage) -> some View {
        Section {
            ForEach(AirCollection.scenes(in: language), id: \.entry.id) { scene in
                exhibitButton(scene.exhibit, language)
                collectionEntry(scene.entry, identifier: "settings.airport.\(scene.entry.id)")
            }
            let listed = AirCollection.mapAirports(airportDays, in: language)
            if !listed.isEmpty {
                Text(verbatim: AirCollection.mapAirportsTitle(in: language))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("settings.mapAirports")
                ForEach(listed) { entry in
                    collectionEntry(entry, identifier: "settings.\(entry.id)")
                }
            }
        } header: {
            Text(verbatim: language.text("Airports", "機場"))
                .task {
                    // Review L19, P3-13: not on the main actor.
                    if let session { airportDays = await AirCollection.airportDays(of: session.world) }
                }
        } footer: {
            Text(verbatim: AirCollection.note(in: language))
        }
    }

    /// Decision 632: the button that opens a page's 3D stage.
    private func exhibitButton(_ exhibit: Map3DCollectionShowcase.Exhibit, _ language: DisplayLanguage) -> some View {
        Button {
            shownExhibit = .init(exhibit)
        } label: {
            Label {
                Text(verbatim: exhibit.openTitle(in: language))
            } icon: {
                Image(systemName: exhibit.symbol)
            }
        }
        .accessibilityIdentifier("settings.collection.\(exhibit.rawValue)")
    }

    /// Decision 585: one entry of the collection, its name over its lines.
    private func collectionEntry(_ entry: FerryCollection.Entry, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.title)
                .font(.subheadline.weight(.semibold))
            ForEach(entry.lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    /// Decision 152: the 3D city view (``CityView3D``); decision 161 adds
    /// Taichung Station, where the trains run on a viaduct. Decision 1423:
    /// the section is the 3D City Showcase, a finished part of the game,
    /// and its words no longer call it a preview or a sample.
    private var previewSection: some View {
        let language = DisplayLanguage.app
        return Section {
            Button {
                cityViewArea = .kaohsiung
            } label: {
                Label {
                    Text(verbatim: language.text("3D City: Kaohsiung Station", "3D 城市：高雄車站"))
                } icon: {
                    Image(systemName: "building.2")
                }
            }
            .accessibilityIdentifier("settings.cityView")
            Button {
                cityViewArea = .taichung
            } label: {
                Label {
                    Text(verbatim: language.text("3D City: Taichung Station", "3D 城市：台中車站"))
                } icon: {
                    Image(systemName: "tram")
                }
            }
            .accessibilityIdentifier("settings.cityView.taichung")
        } header: {
            Text(verbatim: language.text("3D City Showcase", "3D 城市展示"))
        } footer: {
            Text(verbatim: language.text(
                "A 3D city to look round: the real buildings, roads and parks around Kaohsiung and Taichung Stations, with TRA trains on the viaduct at Taichung. It is a scene of its own, apart from your game, and needs the internet. Drag to move, pinch to zoom, two fingers to turn.",
                "3D 城市展示：高雄車站與台中車站周圍真實的建物、道路與公園，台中的高架上有台鐵列車在跑。這是獨立的場景，和你的這一局分開，需要網路連線。拖曳移動、兩指縮放、兩指旋轉。"
            ))
        }
    }

    /// Decision 427's E1000 look, only in a test build (``TestBuild``).
    /// Decision 338's later note (2026-11-26): the train pack itself is
    /// unlocked for every player, so its own switch is gone.
    private var testSection: some View {
        let language = DisplayLanguage.app
        return Section {
            Toggle(isOn: $trainPackPushPullE1000) {
                Text(verbatim: language.text("E1000 look for push-pull Tze-Chiang", "推拉式自強號用 E1000 外觀"))
            }
            .accessibilityIdentifier("settings.trainPack.pushPullE1000")
        } header: {
            Text(verbatim: language.text("Testing", "測試"))
        } footer: {
            Text(verbatim: language.text(
                "Draws the push-pull Tze-Chiang as the E1000 on the 3D map. Only in test builds.",
                "在 3D 地圖上把推拉式自強號畫成 E1000。只在測試版出現。"
            ))
        }
        .onAppear {
            #if TEST_SWITCHES
            // Decision 1799: long searchable compile-time marker verified absent
            // from Release archives and IPAs before TestFlight / App Store upload.
            print("RailwayGame TEST_SWITCHES build enabled")
            #endif
        }
    }

    /// Decision 1791: "Unlock All Maps" status and Restore Purchases entry
    /// (shown only when the 0.8.0 paywall is active).
    private func purchasesSection(_ store: IAPStoreModel) -> some View {
        let language = DisplayLanguage.app
        return Section {
            if let loss = store.snapshot.entitlementLossNotice {
                MapUnlockRevocationBanner(cause: loss, language: language) {
                    store.acknowledgeRevocationNotice()
                }
            }
            MapUnlockRow(snapshot: store.snapshot, language: language, style: .settings) {
                activeSheet = .mapUnlock(store)
            }
            Button {
                Task { await store.restore() }
            } label: {
                HStack {
                    Label {
                        Text(verbatim: MapUnlockCopy.paywallRestore(in: language))
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    if store.snapshot.isBusy {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(!store.snapshot.canRestore)
            .accessibilityIdentifier("settings.purchases.restore")
            if let notice = store.notice {
                Text(verbatim: notice.text(in: language))
                    .font(.footnote)
                    .foregroundStyle(notice.isError ? Theme.error : notice.isPositive ? Theme.success : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.purchases.notice")
            }
        } header: {
            Text(verbatim: MapUnlockCopy.settingsSection(in: language))
        }
    }

    /// Decision 127: the version testers quote, and a note to send about a
    /// problem, through the share sheet to wherever the player chooses.
    private var aboutSection: some View {
        let language = DisplayLanguage.app
        let report = ProblemReport.current(game: game, lessons: lessons)
        return Section {
            Button {
                activeSheet = .help
            } label: {
                Label {
                    Text(verbatim: language.text("Help", "說明"))
                } icon: {
                    Image(systemName: "questionmark.circle")
                }
            }
            .accessibilityIdentifier("settings.help")
            // Decision 381: the data sources and licences, also in Help.
            Button {
                activeSheet = .dataSources
            } label: {
                Label {
                    Text(verbatim: DataSourcesEntry.title(in: language))
                } icon: {
                    Image(systemName: "doc.text.magnifyingglass")
                }
            }
            .accessibilityIdentifier(DataSourcesEntry.settingsIdentifier)
            LabeledContent {
                Text(verbatim: report.versionText)
                    .textSelection(.enabled)
            } label: {
                Label {
                    Text(verbatim: language.text("Version", "版本"))
                } icon: {
                    Image(systemName: "info.circle")
                }
            }
            .accessibilityIdentifier("settings.version")
            .contentShape(Rectangle())
            .onTapGesture {
                guard TestBuild.isTest else { return }
                // A UI test's taps take over a second each on a busy
                // Simulator, longer than the gap the player's hand keeps.
                #if DEBUG
                let uiTesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
                #else
                let uiTesting = false
                #endif
                demoModeReveal.tap(gap: uiTesting ? 10 : DemoMode.tapGap)
            }
            if TestBuild.isTest, demoModeReveal.isRevealed || demoModeOn {
                Toggle(isOn: $demoModeOn) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: language.text("Demo Mode", "演示模式"))
                            Text(verbatim: language.text(
                                "Every lesson is open, and new games have unlimited funds and the whole map. Games played with it on earn no achievements or stamps.",
                                "所有課程都打開，新遊戲資金無限、整張地圖都能蓋。打開時玩的遊戲不算成就與紀念章。"
                            ))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "sparkles.tv")
                    }
                }
                .accessibilityIdentifier("settings.demoMode")
            }
            if TestBuild.isTest, demoModeReveal.isRevealed || demoModeOn {
                // Decision 421 (V2): the fixed test of the screen's pace.
                NavigationLink {
                    FrameTimeBenchList(launcher: launcher, closeSettings: { dismiss() })
                } label: {
                    Label {
                        Text(verbatim: language.text("Screen Pace Test", "畫面節奏測試"))
                    } icon: {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                    }
                }
                .accessibilityIdentifier("settings.frameTimeBench")
            }
            ProblemReportRows(game: game, session: session, lessons: lessons)
            websiteButton(GameWebsite.home, language.text("Website", "官網"), icon: "globe")
                .accessibilityIdentifier("settings.website")
            websiteButton(GameWebsite.privacyPolicy, language.text("Privacy Policy", "隱私權政策"), icon: "hand.raised")
                .accessibilityIdentifier("settings.privacy")
            websiteButton(GameWebsite.support, language.text("Support", "支援與聯絡"), icon: "questionmark.circle")
                .accessibilityIdentifier("settings.support")
        } header: {
            Text(verbatim: language.text("About", "關於"))
        } footer: {
            Text(verbatim: ProblemReportRows.footer(in: language) + (GameBrand.current.websiteName.map { site in
                language.text(
                    " Website, Privacy Policy and Support open \(site) in the game.",
                    "「官網」、「隱私權政策」和「支援與聯絡」都會在遊戲裡開啟 \(site)。"
                )
            } ?? "") + "\n\n" + MapUnlockCopy.aboutDisclaimer(in: language))
        }
    }

    @ViewBuilder
    private func websiteButton(_ address: String?, _ title: String, icon: String) -> some View {
        if let address, let url = URL(string: address) {
            Button {
                activeSheet = .linkedPage(LinkedPage(url: url))
            } label: {
                Label(title, systemImage: icon)
            }
        }
    }
}

/// Refresh on status or language changes, never on progress ticks.
private struct MapPackStorageSummary: View {
    private struct RefreshKey: Equatable {
        let revision: Int
        let language: DisplayLanguage
    }

    let playing: OverseasMap?
    let revision: Int
    let language: DisplayLanguage
    @State private var summary: MapPackStorageAdvisor.ViewData?
    @State private var unavailable = false

    var body: some View {
        let title = MapPackStorageAdvisor.title(in: language)
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
                .font(.headline)
            if let summary {
                Text(verbatim: summary.usage)
                    .font(.body.monospacedDigit())
                ProgressView(value: summary.fraction)
                    .tint(Theme.primary)
                    .accessibilityLabel(Text(verbatim: title))
                Text(verbatim: summary.tier)
                    .foregroundStyle(Theme.textSecondary)
                Label {
                    Text(verbatim: summary.hintText)
                } icon: {
                    Image(systemName: summary.hint == .healthy ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                }
                .foregroundStyle(hintColor(summary.hint))
                if let cleanup = summary.cleanupHint {
                    Text(verbatim: cleanup)
                        .monospacedDigit()
                        .accessibilityIdentifier("settings.mapPack.storageCleanupHint")
                }
            } else if unavailable {
                Text(verbatim: MapPackStorageAdvisor.unavailable(in: language))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ProgressView()
                    .accessibilityLabel(Text(verbatim: title))
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.mapPack.storageSummary")
        .task(id: RefreshKey(revision: revision, language: language)) {
            let result = await MapPackStorageAdvisor.load(playing: playing, language: language)
            guard !Task.isCancelled else { return }
            summary = result
            unavailable = result == nil
        }
    }

    private func hintColor(_ hint: StorageHint) -> Color {
        switch hint {
        case .healthy: Theme.success
        case .lowDeviceSpace: Theme.error
        case .brokenPacksFound, .cleanupSuggested, .runtimeCacheOverBudget: Theme.warning
        }
    }
}

/// Decision 127: a note about a problem, with the version, the device and,
/// from a game, what is in it, through the share sheet to wherever the
/// player chooses; decision 193: from a game, with its save and commands if
/// the player turns them on. The settings' About section and, from a game,
/// the game menu's own sheet (``ProblemReportSheet``) show the same rows.
struct ProblemReportRows: View {
    /// What is in the game (``GameSession/problemReportGame``); `nil` from
    /// the start screen.
    let game: String?
    let session: GameSession?
    /// Decision 266, later: the lessons' timings (``GameLauncher/lessonReport(in:)``).
    var lessons: String? = nil
    /// Decision 193: whether the game's save and commands go with a
    /// problem report: the player's choice, off until they turn it on.
    @State private var attachesCommandLog = false
    /// The file written for it, and what the player is told it holds;
    /// `nil` while it is being written.
    @State private var commandLog: (file: URL?, text: String)?
    /// Decision 418: the freezes and exits the device recorded, as the
    /// note's last part; `nil` when there are none, or until read.
    @State private var diagnostics: String?
    /// Decision 421: the screen's pace lately, after them; `nil` when none
    /// was kept, or until read.
    @State private var frameTimes: String?

    /// What the rows do, under them.
    static func footer(in language: DisplayLanguage) -> String {
        let whereToSend = ProblemReport.whereToSend(in: language, testing: TestBuild.isTest)
        return language.text(
            "Report a Problem writes a note with the version, your device, how long each lesson took and, from a game, what is in it, for Mail, Messages or any app you choose. If the game lately froze or closed unexpectedly, the note also says when and where, and how smoothly the map moved lately; that is kept only on this device. From a game you may also attach its save and what you did since, so the problem can be played again; you see what it holds before you send it. Nothing is sent until you send it. \(whereToSend)",
            "「回報問題」會寫好一則附上版本、裝置、每一關花了多久（在遊戲中開啟時還有遊戲的狀態）的訊息，由你選擇用郵件、訊息或其他 App 傳送。最近遊戲卡住或意外關閉過的話，訊息也會寫上時間與卡在哪裡，並附上最近地圖畫面是否順暢；這些只記在這台裝置上。在遊戲中也可以選擇附上這局的存檔和之後做過的事，讓問題可以重現；傳送前會列出裡面有什麼。你按下傳送前不會送出任何東西。\(whereToSend)"
        )
    }

    var body: some View {
        let language = DisplayLanguage.app
        let report = ProblemReport.current(game: game, lessons: lessons)
        let rawNote = [report.text(in: language), diagnostics, frameTimes].compactMap { $0 }.joined(separator: "\n\n")
        let note = AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload(rawNote)
        if let session {
            Toggle(isOn: $attachesCommandLog) {
                Label {
                    Text(verbatim: language.text("Attach the Save and Commands", "附上存檔與指令紀錄"))
                } icon: {
                    Image(systemName: "paperclip")
                }
            }
            .accessibilityIdentifier("settings.report.attach")
            .onChange(of: attachesCommandLog) { _, attaches in
                commandLog = nil
                if attaches { prepareCommandLog(of: session, version: report.version, build: report.build) }
            }
            if attachesCommandLog {
                if let commandLog {
                    Text(verbatim: commandLog.text)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("settings.report.attached")
                } else {
                    ProgressView()
                }
            }
        }
        Group {
            if attachesCommandLog, let file = commandLog?.file {
                ShareLink(item: file, subject: Text(verbatim: report.subject(in: language)), message: Text(verbatim: note)) {
                    reportLabel(language)
                }
            } else {
                ShareLink(item: note, subject: Text(verbatim: report.subject(in: language))) {
                    reportLabel(language)
                }
                .disabled(attachesCommandLog)
            }
        }
        .accessibilityIdentifier("settings.report")
        .task {
            diagnostics = await Task.detached(priority: .utility) {
                DeviceDiagnosticsRecorder.shared.current().reportText(in: language)
                    .map(AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload)
            }.value
            frameTimes = await FrameTimeRecorder.shared.reportText(in: language)
        }
    }

    private func reportLabel(_ language: DisplayLanguage) -> some View {
        Label {
            Text(verbatim: language.text("Report a Problem", "回報問題"))
        } icon: {
            Image(systemName: "exclamationmark.bubble")
        }
    }

    /// Writes the game's command log (decision 193) to a file for the share
    /// sheet, off the main actor: the save it starts from may be megabytes,
    /// and the digests read the bundled data files.
    private func prepareCommandLog(of session: GameSession, version: String, build: String) {
        let log = session.commandLog
        let world = session.world
        let language = DisplayLanguage.app
        Task {
            let prepared = await Task.detached(priority: .userInitiated) { () -> (file: URL?, text: String) in
                let data = CommandLogReport.digests { name in
                    let url = Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: (name as NSString).pathExtension)
                    guard let url else { throw CocoaError(.fileNoSuchFile) }
                    return try Data(contentsOf: url)
                }
                let report = CommandLogReport(log: log, world: world, version: version, build: build, data: data)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(CommandLogReport.fileName)
                do {
                    try report.encoded().write(to: file, options: .atomic)
                    return (file, report.attachmentText(in: language))
                } catch {
                    return (nil, language.text("The file could not be written: \(error.localizedDescription)", "無法寫出檔案：\(error.localizedDescription)"))
                }
            }.value
            if attachesCommandLog { commandLog = prepared }
        }
    }
}

extension ProblemReport {
    /// The note for this app, system and device, and the game it is
    /// written from.
    @MainActor static func current(game: String?, lessons: String? = nil) -> ProblemReport {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let device = UIDevice.current
        return ProblemReport(
            version: version, build: build, system: "\(device.systemName) \(device.systemVersion)", device: modelIdentifier, game: game,
            lessons: lessons, map3D: Map3DLoadGovernor.report(UserDefaults.standard.string(forKey: Map3DMetalView.rungKey)),
            mapPacks: MapPackDownloads.report()
        )
    }

    /// The device's model identifier ("iPhone17,1"; "arm64" on the
    /// Simulator): which model, without anything about its owner.
    private static var modelIdentifier: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// The problem report from the game menu (TestFlight 54.1: a player found
/// it only in the settings, and asked where to send a note): the same rows
/// as the settings' About section, on their own.
struct ProblemReportSheet: View {
    let game: String?
    let session: GameSession
    /// Decision 266, later: the lessons' timings.
    var lessons: String? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let language = DisplayLanguage.app
        NavigationStack {
            List {
                // Decision 573: where the note goes, before the rows.
                Section {
                    Label {
                        Text(verbatim: ProblemReport.whereToSend(in: language, testing: TestBuild.isTest))
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "paperplane")
                    }
                    .accessibilityIdentifier("report.whereToSend")
                }
                Section {
                    LabeledContent {
                        Text(verbatim: ProblemReport.current(game: game, lessons: lessons).versionText)
                            .textSelection(.enabled)
                    } label: {
                        Label {
                            Text(verbatim: language.text("Version", "版本"))
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                    }
                    ProblemReportRows(game: game, session: session, lessons: lessons)
                } footer: {
                    Text(verbatim: ProblemReportRows.footer(in: language))
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text(verbatim: language.text("Report a Problem", "回報問題")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("report.done")
                }
            }
        }
    }
}

/// The keys of the map's time of day and weather (decision 182), shared by
/// the map and the settings: kept on the device with `@AppStorage`.
enum MapAmbienceSettings {
    static let dayNightKey = "map.showsDayNight"
    static let weatherKey = "map.showsWeather"
    /// Decision 304: the real lines' trains on a real-world map.
    static let realTrainsKey = "map.showsRealTrains"
    /// Decision 328: the flat map's frame readout.
    static let frameRateKey = "map.showsFrameRate"
    /// Decision 672: the 3D map's tunnels seen through the ground.
    static let undergroundKey = "map.showsUnderground"
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether `.cab` follow mode shows the 3D cab interior.
    static let cabInteriorKey = Map3DCabViewMode.storageKey
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): whether native TTS cabin announcements speak while following a train.
    static let cabAnnouncerKey = CabAnnouncerMode.storageKey
}

/// Decision 338: whether this is a test build, where the testing switches
/// show. Decision 1423: decided when the app is compiled, by `DEBUG`
/// (Xcode's own builds) or `TEST_SWITCHES` (a build made for testers on
/// purpose), never by what the device says while the app runs: the build
/// sent for review and sold in the App Store defines neither, so it holds
/// `false` however it was installed.
enum TestBuild {
    static let isTest: Bool = {
        #if DEBUG || TEST_SWITCHES
        return true
        #else
        return false
        #endif
    }()
}

/// Decision 1261: the appearance's three cards, in the settings and the new
/// game's options: a small picture of the look's colours, its name and a
/// line on it; the chosen one in ``AlongColors/accentTeal`` with a tick.
/// Side by side, or one under another at the accessibility text sizes.
/// Written out one by one, not in a `ForEach` (CRASH101's row closures).
struct AppearanceChoiceCards: View {
    @Binding var selection: AppearancePreference
    let language: DisplayLanguage
    /// The screen's identifier prefix: `<screen>.appearance.<look>`.
    let screen: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let order = AppearancePreference.shownOrder
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout {
            AppearanceChoiceCard(look: order[0], selection: $selection, language: language, screen: screen)
            AppearanceChoiceCard(look: order[1], selection: $selection, language: language, screen: screen)
            AppearanceChoiceCard(look: order[2], selection: $selection, language: language, screen: screen)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(screen).appearance")
    }
}

private struct AppearanceChoiceCard: View {
    let look: AppearancePreference
    @Binding var selection: AppearancePreference
    let language: DisplayLanguage
    let screen: String
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let chosen = selection == look
        let colors = theme.colors
        let shape = RoundedRectangle(cornerRadius: theme.dimens.cornerControl, style: .continuous)
        Button {
            selection = look
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                AppearanceSwatch(look: look)
                    .frame(height: 40)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: look.systemImage)
                        .font(theme.typography.microLabel.weight(.bold))
                        .foregroundStyle(colors.accentTeal)
                    Text(verbatim: look.title(in: language))
                        .font(theme.typography.cardTitle)
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if chosen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(theme.typography.cardTitle)
                            .foregroundStyle(colors.accentTeal)
                    }
                }
                Text(verbatim: look.detail(in: language))
                    .font(theme.typography.microLabel)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: theme.dimens.touchTargetMin, alignment: .topLeading)
            .background(colors.surfaceInset, in: shape)
            .overlay {
                shape.strokeBorder(
                    chosen ? colors.accentTeal : colors.borderSubtle,
                    lineWidth: chosen ? 2 : theme.dimens.hairlineWidth
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.title(in: language)))
        .accessibilityValue(Text(verbatim: look.detail(in: language)))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(look.identifier(on: screen))
    }
}

/// The look's colours in small: its ground, a teal line with a gold
/// station and a card; "Match Device" half light and half dark. Fills
/// only, no text.
private struct AppearanceSwatch: View {
    let look: AppearancePreference

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Group {
            switch look {
            case .daylightTransit:
                AppearanceSwatchPicture(colors: AlongTheme.lightColors)
            case .slateCockpit:
                AppearanceSwatchPicture(colors: AlongTheme.darkColors)
            case .system:
                HStack(spacing: 0) {
                    AppearanceSwatchPicture(colors: AlongTheme.lightColors)
                    AppearanceSwatchPicture(colors: AlongTheme.darkColors)
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(AlongTheme.colors.borderStrong, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

private struct AppearanceSwatchPicture: View {
    let colors: AlongColors

    var body: some View {
        ZStack {
            colors.canvasBackdrop
            VStack(spacing: 4) {
                Capsule()
                    .fill(colors.accentTeal)
                    .frame(height: 4)
                    .overlay {
                        Circle()
                            .fill(colors.badgeStationGold)
                            .overlay { Circle().strokeBorder(colors.badgeStationInk, lineWidth: 1) }
                            .frame(width: 9, height: 9)
                    }
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(colors.surfaceCard)
                    .frame(height: 9)
                    .overlay {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(colors.borderSubtle, lineWidth: 1)
                    }
            }
            .padding(.horizontal, 6)
        }
    }
}
