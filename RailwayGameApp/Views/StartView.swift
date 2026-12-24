import GameCore
import GamePresentation
import SwiftUI
import UniformTypeIdentifiers

/// The start screen (Stage C4), after the `Ci/` reference's home screen and
/// its saved-game card (`screen-save-load-ui`: go on with the saved game,
/// or start fresh): continue the autosave, start a new game on a blank or a
/// real-world map or a challenge (Stage E2; decision 316: all behind New
/// Game), open one of the demos (decision 135: the
/// real-world demo of Taiwan's real lines, or the simple demo), load one of
/// the saves or import a save file (decision 381: both behind Saves).
///
/// Every action calls a ``GameLauncher`` method; the screen keeps nothing
/// of the games but what it shows.
struct StartView: View {
    let launcher: GameLauncher
    /// Decision 1946: the page open over the start screen, one at a time.
    @State private var activeSheet: StartSheet?
    /// How wide the start menu can be (decision 643).
    @State private var menuWidth: CGFloat = 0
    /// How tall the start screen and its menu are (IPAD-HOME-HALF).
    @State private var screenHeight: CGFloat = 0
    @State private var menuHeight: CGFloat = 0
    @Environment(IAPStoreModel.self) private var store: IAPStoreModel?
    /// Compact: a phone on its side.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.windowLayout) private var windowLayout

    var body: some View {
        Group {
            if verticalSizeClass == .compact {
                // A phone on its side (decision 106): the title beside the
                // buttons, so the first ones show without scrolling.
                HStack(spacing: 0) {
                    ScrollView {
                        header
                            .padding(.vertical, 24)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity)
                    ScrollView {
                        VStack(spacing: 20) {
                            buttons
                            footer
                        }
                        .frame(maxWidth: 420)
                        .padding(.horizontal)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                    }
                    // A card cut by the screen's bottom edge reads as more
                    // to scroll to, not as cut off (AI testers, round 1,
                    // 2026-11-23: New Game's card at a large text size).
                    .scrollIndicatorsFlash(onAppear: true)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 28) {
                        header
                            .frame(maxWidth: Self.columnWidth)
                        // Decision 643 (the iPad playtest's A6): two
                        // columns where they fit, an iPad's width. Not a
                        // ViewThatFits: it measures its layouts off the
                        // main thread, and these rows' closures are
                        // main-actor code (CRASH101).
                        if menuWidth >= 2 * Self.columnWidth + Self.columnSpacing {
                            let columns = StartMenuEntry.columns(hasAutosave: launcher.autosave != nil)
                            HStack(alignment: .top, spacing: Self.columnSpacing) {
                                buttons(columns[0], top: true, foot: false)
                                    .frame(width: Self.columnWidth)
                                buttons(columns[1], top: false, foot: true)
                                    .frame(width: Self.columnWidth)
                            }
                        } else {
                            buttons
                                .frame(maxWidth: Self.columnWidth)
                        }
                        footer
                            .frame(maxWidth: Self.columnWidth)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { menuHeight = $0 }
                    .padding(.horizontal)
                    // IPAD-HOME-HALF / Decision 1194: on wide windows (iPad,
                    // Mac, and unfolded iPhone Duo), a little above the middle
                    // of the screen rather than at its top (StartMenuPlacement).
                    .padding(.top, StartMenuPlacement.roomAbove(
                        screenHeight: screenHeight, menuHeight: menuHeight, in: windowLayout
                    ))
                    .padding(.bottom, StartMenuPlacement.margin)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicatorsFlash(onAppear: true)
                // The room for the buttons: the width less the padding.
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    menuWidth = size.width - 32
                    screenHeight = size.height
                }
            }
        }
        .background(Theme.background)
        .startSheets($activeSheet, launcher: launcher)
        .alert(
            Text(verbatim: MapUnlockCopy.legacyWelcomeTitle(in: launcher.language)),
            isPresented: Binding(
                get: { store?.showsLegacyWelcome == true },
                set: { if !$0 { store?.dismissLegacyWelcome() } }
            )
        ) {
            Button {
                store?.dismissLegacyWelcome()
            } label: {
                Text(verbatim: MapUnlockCopy.noticeOK(in: launcher.language))
            }
        } message: {
            Text(verbatim: MapUnlockCopy.legacyWelcomeBody(in: launcher.language))
        }
        .onAppear {
            // Decision 497: read off the main thread; the list as it was meanwhile.
            launcher.refreshInBackground()
            // Not in place of a page already open: the news then waits for
            // the next time.
            if launcher.showsWhatsNew, activeSheet == nil { activeSheet = .whatsNew }
        }
    }

    /// One column's width, and the room between two (decision 643).
    private static let columnWidth: CGFloat = 420
    private static let columnSpacing: CGFloat = 24

    /// Under `-ui-testing` in a Debug build, keep the Demo Map sheet and all
    /// four demos so existing UI tests (`openDemo(_:)`) still reach
    /// `demo.realWorld`, `demo.simple`, `demo.tra` and `demo.highSpeed`.
    fileprivate static var showsAllDemosForUITesting: Bool {
        #if DEBUG
        UITestTrace.isOn
        #else
        false
        #endif
    }

    /// The ways into a game (decision 381: ``StartMenuEntry``).
    private var buttons: some View {
        buttons(StartMenuEntry.entries(hasAutosave: launcher.autosave != nil), top: true, foot: true)
    }

    /// `entries`' buttons in a column, with the first game's card at its
    /// `top` and the iCloud line at its `foot` (under Saves, in the
    /// column that has it).
    private func buttons(_ entries: [StartMenuEntry], top: Bool, foot: Bool) -> some View {
        VStack(spacing: 12) {
            if top, launcher.showsFirstGameCard {
                firstGameCard
            }
            ForEach(entries, id: \.self) { entry in
                button(entry)
                    // Stable across localizations for the UI tests.
                    .accessibilityIdentifier(entry.identifier)
            }
            // Decision 397, later: whether the saves are in iCloud.
            if foot {
                CloudSaveStatusLine(launcher: launcher, identifier: "start.syncNow")
                if !launcher.entries.isEmpty {
                    SaveIntegrityCard(entries: launcher.entries, language: launcher.language, identifier: "start.saveHealth")
                        .padding(14)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.panelBorder))
                }
            }
        }
    }

    /// One of the start screen's buttons.
    @ViewBuilder private func button(_ entry: StartMenuEntry) -> some View {
        let language = launcher.language
        switch entry {
        case .continueGame:
            if let autosave = launcher.autosave {
                StartButton(
                    title: String(localized: "Continue"),
                    detail: detail(of: autosave),
                    systemImage: "play.fill",
                    isPrimary: true,
                    tone: .primary
                ) {
                    UITestTrace.action("start.continue")
                    launcher.continueGame()
                }
            }
        case .newGame:
            // Decision 316: one way into a new game, on a blank or a
            // real-world map, with the options both start with; since
            // decision 381 the challenges too.
            StartButton(
                title: String(localized: "New Game"),
                detail: NewGameChoice.entryDetail(in: language),
                systemImage: "plus",
                isPrimary: launcher.autosave == nil,
                tone: .primary
            ) {
                activeSheet = .newGame
            }
        case .lessons:
            // Decision 266: the lessons, where the tutorial was: its steps
            // are the first lessons' guide.
            StartButton(
                title: language.text(
                    "Lessons · ★ \(launcher.lessonStarTotal)/\(3 * Lesson.all.count)",
                    "入門 · ★ \(launcher.lessonStarTotal)/\(3 * Lesson.all.count)"
                ),
                detail: language.text(
                    "Short games that teach one thing each: build, run, and earn up to 3 stars",
                    "一關教一件事的短遊戲：蓋、開、賺，最多拿 3 顆星"
                ),
                systemImage: "hand.point.up.left",
                tone: .accent
            ) {
                activeSheet = .lessons
            }
        case .demoMap:
            if Self.showsAllDemosForUITesting {
                // Decision 135: all demos behind one button for UI tests
                // (`openDemo(_:)` taps `start.demoMap` and then `demo.*`).
                StartButton(
                    title: String(localized: "Demo Map"),
                    detail: String(localized: "Railways already built and running: Taiwan’s real lines, or a simple one to try things on"),
                    systemImage: "tram.fill",
                    tone: .accent
                ) {
                    activeSheet = .demos
                }
            } else {
                // Older demo maps are retired from the player-facing menu;
                // launch the Taiwan High Speed Rail experience directly
                // without a single-item picker sheet.
                StartButton(
                    title: String(localized: "Taiwan High Speed Rail"),
                    detail: launcher.isOpeningHighSpeedDemo
                        ? String(localized: "Building the High Speed Rail…")
                        : launcher.isLoadingRealWorldData
                        ? Self.loadingDetail(of: launcher)
                        : String(localized: "The Taiwan High Speed Rail from Nangang to Zuoying, built on its real alignment with its three stopping patterns running"),
                    systemImage: "bolt.fill",
                    tone: .accent
                ) {
                    if let railways = launcher.railways {
                        launcher.openHighSpeedDemo(railways: railways)
                    }
                }
                .disabled(launcher.railways == nil || launcher.isOpeningADemo)
            }
        case .saves:
            // Decision 381: the saves and importing one, in one list;
            // decision 192: the older autosaves are listed there too.
            StartButton(
                title: StartMenuEntry.savesTitle(in: language),
                detail: StartMenuEntry.savesDetail(
                    count: launcher.otherSaves.count + launcher.olderAutosaves.count, in: language
                ),
                systemImage: "tray.full",
                tone: .plain
            ) {
                activeSheet = .saves
            }
        case .achievements:
            // Decision 181: what the player has done across games.
            StartButton(
                title: language.text(
                    "Achievements \(launcher.achievements.count)/\(Achievement.all.count)",
                    "成就 \(launcher.achievements.count)/\(Achievement.all.count)"
                ),
                detail: language.text(
                    "Milestones of your own games, kept on this device",
                    "你自己的遊戲裡達成的里程碑，記錄在這台裝置上"
                ),
                systemImage: "rosette",
                tone: .plain
            ) {
                activeSheet = .achievements
            }
        }
    }

    /// Decision 177: to a player who has not finished the tutorial or closed
    /// this card, the first line with the station master, at the top of the
    /// start screen.
    private var firstGameCard: some View {
        let language = launcher.language
        return HStack(alignment: .top, spacing: 12) {
            StationMasterAvatar(size: 56, mood: .happy)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: language.text("First time? Build your first line with the station master (about 5 minutes)", "第一次玩？跟站長蓋第一條線（約 5 分鐘）"))
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    launcher.startTutorial()
                } label: {
                    Text(verbatim: language.text("Start Lesson 1", "開始第 1 關"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.onPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Theme.primary, in: Capsule())
                }
                .accessibilityIdentifier("start.firstGame.start")
            }
            Spacer(minLength: 0)
            Button {
                launcher.dismissFirstGameCard()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 32, height: 32)
            }
            // 6 points round it, within the card's 14.
            .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 32, height: 32)))
            .accessibilityLabel(Text(verbatim: language.text("Close", "關閉")))
            .accessibilityIdentifier("start.firstGame.dismiss")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2))
        .accessibilityIdentifier("start.firstGame")
    }

    /// The last message, and Help and Settings.
    @ViewBuilder private var footer: some View {
        if let message = launcher.message {
            HStack(spacing: 8) {
                Image(systemName: message.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.bold))
                Text(message.text)
                    .font(.footnote.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(message.kind == .success ? Theme.success : Theme.warning)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.panel, in: Capsule())
            .overlay(Capsule().strokeBorder((message.kind == .success ? Theme.success : Theme.warning).opacity(0.5), lineWidth: 1))
        }
        // One row while it fits; with large text on a phone, a
        // column, rather than squeezing the labels.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { chips }
            VStack(spacing: 10) { chips }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            // The app icon, light or dark with the appearance.
            Image("BrandMark")
                .resizable()
                .interpolation(.high)
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text(verbatim: GameBrand.current.name(in: .app))
                .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("start.brand")
            Text(verbatim: DisplayLanguage.app.text(
                "\(GameBrand.current.english) is a railway and city-building simulation where the railway shapes the growth of the city.",
                "《\(GameBrand.current.chinese)》是一款鐵路與城市發展模擬遊戲。玩家規劃鐵路、車站與運輸網路，而城市會沿著交通建設逐步成長。"
            ))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    /// What a real-world button says while the real-world data is read.
    fileprivate static func loadingDetail(of launcher: GameLauncher) -> String {
        launcher.language.text("Reading the real-world data…", "正在讀取實景資料…")
    }

    /// Help and Settings, under the start screen's buttons (decision 381:
    /// the language is in Settings, the data sources in Help).
    @ViewBuilder private var chips: some View {
        // Decision 177: the help guide, searchable.
        Button {
            activeSheet = .help
        } label: {
            chip(Label {
                Text(verbatim: launcher.language.text("Help", "說明"))
            } icon: {
                Image(systemName: "questionmark.circle")
            })
        }
        .accessibilityIdentifier(StartMenuChip.help.identifier)
        // The language, the music and sound effects; the game menu opens
        // the same settings.
        Button {
            activeSheet = .settings
        } label: {
            chip(Label("Settings", systemImage: "gearshape"))
        }
        .accessibilityIdentifier(StartMenuChip.settings.identifier)
    }

    /// A small capsule under the start buttons.
    private func chip(_ label: some View) -> some View {
        label
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.panelBorder, lineWidth: 1))
    }

    /// The save's game time, cash and size, and when it was saved, and
    /// how long ago (decision 192).
    private func detail(of entry: SaveLibrary.Entry) -> String {
        let summary = entry.summary?.text(in: launcher.language) ?? ""
        guard let savedAt = entry.savedAt else { return summary }
        let ago = SaveLibrary.agoText(from: savedAt, to: Date(), in: launcher.language)
        return "\(summary)\n\(String(localized: "Saved \(savedAt.formatted(date: .abbreviated, time: .shortened))")) · \(ago)"
    }
}

/// Decision 1946: the pages the start screen opens as sheets, and the New
/// Game page over itself. Each of the two holds one of these and shows it
/// with one `sheet(item:)` (``StartSheets``): with a modifier for each page,
/// two asked for at once could leave one that never opens.
private enum StartSheet: Identifiable {
    // Over the start screen.
    case settings
    case help
    /// Decision 316: the new game's page, blank or real-world.
    case newGame
    case achievements
    case saves
    /// Decision 266: the lessons, in place of the tutorial.
    case lessons
    case demos
    /// Decision 415: the news of an update, once.
    case whatsNew
    // Over the New Game page, which stays under them: Cancel goes back to it.
    case newGameOptions
    /// Decision 312: the place picker.
    case realWorld
    case challenge

    var id: Self { self }
}

/// The one sheet of the start screen, or of the New Game page.
private struct StartSheets: ViewModifier {
    @Binding var active: StartSheet?
    let launcher: GameLauncher
    @Environment(GameAudio.self) private var audio

    func body(content: Content) -> some View {
        content
            .sheet(item: $active) { page($0) }
            // However it is closed, the news has been read.
            .onChange(of: active) { old, _ in
                if old == .whatsNew { launcher.dismissWhatsNew() }
            }
    }

    @ViewBuilder
    private func page(_ sheet: StartSheet) -> some View {
        switch sheet {
        case .settings:
            SettingsView(audio: audio, launcher: launcher, lessons: launcher.lessonReport(in: .app))
        case .help:
            HelpView(language: launcher.language, launcher: launcher)
        case .newGame:
            NewGamePicker(launcher: launcher)
        case .achievements:
            NavigationStack {
                AchievementsView(
                    language: launcher.language, records: launcher.achievements,
                    stamps: launcher.stationStamps, railways: launcher.railways, placeNames: launcher.placeNames
                )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                active = nil
                            } label: {
                                Text(verbatim: launcher.language.text("Done", "完成"))
                            }
                        }
                    }
            }
        case .saves:
            SaveListView(launcher: launcher)
        case .lessons:
            LessonPicker(launcher: launcher)
        case .demos:
            DemoPicker(launcher: launcher, loadingDetail: StartView.loadingDetail(of: launcher))
        case .whatsNew:
            WhatsNewView(language: launcher.language)
        case .newGameOptions:
            NewGameOptionsView(launcher: launcher)
        case .realWorld:
            RealWorldPicker(launcher: launcher)
        case .challenge:
            ChallengePicker(launcher: launcher)
        }
    }
}

private extension View {
    func startSheets(_ active: Binding<StartSheet?>, launcher: GameLauncher) -> some View {
        modifier(StartSheets(active: active, launcher: launcher))
    }
}

/// The start screen's demos (decision 135), the real-world one first: the
/// game as it looks on Taiwan's real lines, then the High Speed Rail
/// (decision 170), then the simple demo, a small network to try things on.
private struct DemoPicker: View {
    let launcher: GameLauncher
    /// What the real-world demo says while the real-world data is read.
    let loadingDetail: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if StartView.showsAllDemosForUITesting {
                        StartButton(
                            title: String(localized: "Real-World Demo"),
                            detail: launcher.isLoadingRealWorldData ? loadingDetail : String(localized: "Taiwan’s Yilan, Western Trunk, Pingxi and Shenao Lines, built on their real track over the real ground and running"),
                            systemImage: "map.fill",
                            tone: .accent
                        ) {
                            if let railways = launcher.railways {
                                dismiss()
                                launcher.openRealWorldDemo(railways: railways)
                            }
                        }
                        // Without the railways' files (listed on the data
                        // sources screen) there is no demo to open.
                        .disabled(launcher.railways == nil)
                        .accessibilityIdentifier("demo.realWorld")
                    }
                    // Decision 170: the Taiwan High Speed Rail, built on its
                    // real alignment. It takes seconds to build; since
                    // decision 473 the sheet closes at once, so the loading
                    // screen, with its steps and its way back, is not
                    // drawn under it.
                    StartButton(
                        title: String(localized: "Taiwan High Speed Rail"),
                        detail: launcher.isOpeningHighSpeedDemo
                            ? String(localized: "Building the High Speed Rail…")
                            : launcher.isLoadingRealWorldData
                            ? loadingDetail
                            : String(localized: "The Taiwan High Speed Rail from Nangang to Zuoying, built on its real alignment with its three stopping patterns running"),
                        systemImage: "bolt.fill",
                        tone: .accent
                    ) {
                        if let railways = launcher.railways {
                            dismiss()
                            launcher.openHighSpeedDemo(railways: railways)
                        }
                    }
                    .disabled(launcher.railways == nil || launcher.isOpeningADemo)
                    .accessibilityIdentifier("demo.highSpeed")
                    if StartView.showsAllDemosForUITesting {
                        StartButton(
                            title: String(localized: "Simple Demo"),
                            detail: String(localized: "Three lines already running, in a city that grows"),
                            systemImage: "tram.fill",
                            tone: .accent
                        ) {
                            dismiss()
                            launcher.openDemo()
                        }
                        .accessibilityIdentifier("demo.simple")
                        // Decision 240: the Yilan Line running a weekday's real
                        // trains, built as the high-speed demo is.
                        StartButton(
                            title: String(localized: "TRA Demo"),
                            detail: launcher.isOpeningTRADemo
                                ? String(localized: "Building the Yilan Line…")
                                : launcher.isLoadingRealWorldData
                                ? loadingDetail
                                : String(localized: "The Taiwan Railway’s Yilan Line from Toucheng to Su’aoxin, built on its real alignment with a weekday’s real trains running"),
                            systemImage: "tram.circle.fill",
                            tone: .accent
                        ) {
                            if let railways = launcher.railways {
                                dismiss()
                                launcher.openTRADemo(railways: railways)
                            }
                        }
                        .disabled(launcher.railways == nil || launcher.isOpeningADemo)
                        .accessibilityIdentifier("demo.tra")
                    }
                }
                .frame(maxWidth: 420)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Demo Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .gameSheetDetents()
    }
}

/// Decision 316: the new game's page, the maps a new game can start on
/// (``NewGameChoice``): a blank map, which starts at once, and a real-world
/// map, which opens the place picker (decision 312). Under them, the
/// new game's options (decision 177), which both start with. Last, the
/// challenges (decision 381; decision 86: a new game with goals), which
/// were a start screen button of their own.
private struct NewGamePicker: View {
    let launcher: GameLauncher
    /// Decision 1946: the page open over this one, one at a time.
    @State private var activeSheet: StartSheet?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let language = launcher.language
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(NewGameChoice.allCases, id: \.self) { choice in
                        // The real-world maps wait for the real-world data,
                        // read in the background at launch: a game started
                        // before it is would have no people on its map.
                        let waits = choice == .realWorld && launcher.isLoadingRealWorldData
                        StartButton(
                            title: choice.title(in: language),
                            detail: waits ? launcher.realWorldLoadingHint : choice.detail(in: language, options: launcher.newGameOptions),
                            systemImage: choice.systemImage,
                            isPrimary: choice == .realWorld,
                            tone: .primary
                        ) {
                            switch choice {
                            case .blank:
                                dismiss()
                                launcher.startNewGame()
                            case .realWorld:
                                activeSheet = .realWorld
                            }
                        }
                        .disabled(waits)
                        .accessibilityIdentifier(choice.identifier)
                    }
                    VStack(spacing: 2) {
                        Button {
                            activeSheet = .newGameOptions
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                Text(verbatim: NewGameChoice.optionsSummary(launcher.newGameOptions, in: language))
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .accessibilityIdentifier("start.newGameOptions")
                        Text(verbatim: NewGameChoice.optionsNote(in: language))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 4)
                    // After the options, which challenges set themselves.
                    StartButton(
                        title: NewGameChoice.challengesTitle(in: language),
                        detail: NewGameChoice.challengesDetail(in: language),
                        systemImage: "flag.checkered",
                        tone: .accent
                    ) {
                        activeSheet = .challenge
                    }
                    .padding(.top, 8)
                    .accessibilityIdentifier(NewGameChoice.challengesIdentifier)
                }
                .frame(maxWidth: 420)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("New Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .startSheets($activeSheet, launcher: launcher)
        // A challenge started from the picker above leaves the start
        // screen: this page closes with it.
        .onChange(of: launcher.session != nil) { _, isPlaying in
            if isPlaying { dismiss() }
        }
        // A7 of the #873–#910 review: once a real-world map is being built,
        // this page closes with the place picker on it, so the loading
        // screen (decision 307) is not drawn under it and a blank map
        // cannot be started meanwhile.
        .onChange(of: launcher.realWorldLoading != nil) { _, isBuilding in
            if isBuilding { dismiss() }
        }
    }
}

/// One choice on the start screen: a title over what it does, beside an
/// icon on a flat tile in the app icon's colours.
private struct StartButton: View {
    /// The icon's tile: teal for starting a game, the icon's warm yellow for
    /// the guided and ready-made games, a light teal for the rest.
    enum Tone {
        case primary, accent, plain
    }

    let title: String
    let detail: String
    let systemImage: String
    var isPrimary = false
    var tone = Tone.plain
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tileColor)
                        .frame(width: 44, height: 44)
                    Image(systemName: systemImage)
                        .font(.body.weight(.bold))
                        .foregroundStyle(iconColor)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isPrimary ? Theme.primary : Theme.panelBorder,
                        lineWidth: isPrimary ? 2 : 1
                    )
            }
        }
        .buttonStyle(CardTapButtonStyle())
        .accessibilityElement(children: .combine)
    }

    private var tileColor: Color {
        switch tone {
        case .primary: Theme.primary
        case .accent: Theme.accent
        case .plain: Theme.primary.opacity(0.14)
        }
    }

    private var iconColor: Color {
        switch tone {
        case .primary: Theme.onPrimary
        case .accent: Theme.onAccent
        case .plain: Theme.primary
        }
    }
}

private struct CardTapButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // Decision 253: with Reduce Motion it only dims.
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.5)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
    }
}

/// The player's saves, and autosaves that cannot be loaded: tap one to
/// load it. A save that cannot be loaded says why. Since decision 184 each
/// row shows the game's date and funds, the list can be ordered by date or
/// name, a save can be named (swipe, or hold it), and deleting one asks
/// first. Since decision 192 the older autosaves come first, the newest
/// first, each saying how long ago it was saved: loading one goes back to
/// the game as it was then. Since decision 381 it is the start screen's
/// Saves, and imports a save file too (the start screen's Import a Save
/// was): a row at its top, or the empty list's button.
struct SaveListView: View {
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss
    /// Whether Files is open to choose a save file.
    @State private var importsSave = false
    /// How the saves are ordered; kept for the next time.
    @AppStorage("saveListOrder") private var order: SaveLibrary.Order = .newest
    /// The save being named, and the name being typed.
    @State private var renaming: SaveLibrary.Entry?
    @State private var newName = ""
    /// The save the player asked to delete, while the question is up.
    @State private var deleting: SaveLibrary.Entry?
    /// Decision 502: whether saves are being chosen to delete, the ones
    /// chosen, and whether the warning before deleting them is up.
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var deletingSelection = false
    /// Decision 502: the save whose earlier versions are offered, and
    /// them, once read.
    @State private var versionsOf: SaveLibrary.Entry?
    @State private var versions: [SaveLibrary.Entry] = []

    var body: some View {
        let language = launcher.language
        let saves = SaveLibrary.sorted(launcher.otherSaves, by: order)
        // Even a lone Continue save has a health report.
        let isEmpty = launcher.entries.isEmpty
        NavigationStack {
            Group {
                if selecting {
                    selectionList(saves)
                } else {
                    savesList(saves, isEmpty: isEmpty)
                }
            }
            .fileImporter(isPresented: $importsSave, allowedContentTypes: [.gameSave, .json]) { result in
                launcher.importSave {
                    let url = try result.get()
                    // A file from Files is outside the app's container.
                    let isScoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if isScoped { url.stopAccessingSecurityScopedResource() }
                    }
                    return try Data(contentsOf: url)
                }
            }
            // Decision 419: a save is read off the main thread. One that
            // was read opens and closes this list; one that was not says
            // why at the top of it. One slow to read closes it as the
            // loading screen comes up, so the screen is not drawn under it.
            .onChange(of: launcher.session != nil || launcher.realWorldLoading != nil) { _, isOpening in
                if isOpening { dismiss() }
            }
            .allowsHitTesting(!launcher.isLoadingSave)
            .navigationTitle(SaveListText.title(in: language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selecting {
                        let selectable = SaveListText.selectable(saves).map(\.id)
                        let allSelected = !selectable.isEmpty && Set(selectable).isSubset(of: selection)
                        Button {
                            selection = allSelected ? [] : Set(selectable)
                        } label: {
                            Text(verbatim: SaveListText.selectAllTitle(allSelected: allSelected, in: language))
                        }
                        .accessibilityIdentifier(SaveListText.selectAllIdentifier)
                    } else {
                        Menu {
                            Picker(selection: $order) {
                                ForEach(SaveLibrary.Order.allCases, id: \.self) { order in
                                    Text(verbatim: order.displayName(in: language)).tag(order)
                                }
                            } label: {
                                Text(verbatim: language.text("Sort by", "排序"))
                            }
                        } label: {
                            Label {
                                Text(verbatim: language.text("Sort", "排序"))
                            } icon: {
                                Image(systemName: "arrow.up.arrow.down")
                            }
                        }
                        .accessibilityIdentifier("saves.sort")
                    }
                }
                // Decision 502: choose several of the player's saves, or all
                // of them, to delete at once.
                if !SaveListText.selectable(saves).isEmpty || selecting {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            selecting.toggle()
                            selection = []
                        } label: {
                            Text(verbatim: SaveListText.selectTitle(selecting: selecting, in: language))
                        }
                        .accessibilityIdentifier(SaveListText.selectIdentifier)
                    }
                }
                if !selecting {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
                if selecting {
                    ToolbarItem(placement: .bottomBar) {
                        Button(role: .destructive) {
                            deletingSelection = true
                        } label: {
                            Text(verbatim: SaveListText.deleteSelectedTitle(selection.count, in: language))
                        }
                        .disabled(selection.isEmpty)
                        .accessibilityIdentifier(SaveListText.deleteSelectedIdentifier)
                    }
                }
            }
            // The warning before the saves chosen go: Cancel is the
            // default (decision 502).
            .alert(
                Text(verbatim: SaveListText.deleteSelectedQuestion(selection.count, in: language)),
                isPresented: $deletingSelection
            ) {
                Button(role: .cancel) {} label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
                Button(role: .destructive) {
                    launcher.delete(saves.filter { selection.contains($0.id) })
                    selection = []
                    selecting = false
                } label: {
                    Text(verbatim: language.text("Delete", "刪除"))
                }
                .accessibilityIdentifier(SaveListText.deleteSelectedConfirmIdentifier)
            } message: {
                Text(verbatim: SaveListText.deleteSelectedDetail(in: language))
            }
            .confirmationDialog(
                Text(verbatim: SaveListText.earlierVersionsQuestion(in: language)),
                isPresented: Binding(get: { versionsOf != nil && !versions.isEmpty }, set: { if !$0 { versionsOf = nil; versions = [] } }),
                titleVisibility: .visible
            ) {
                let now = Date()
                ForEach(versions) { version in
                    Button {
                        launcher.load(version)
                    } label: {
                        Text(verbatim: SaveListText.versionLabel(of: version, at: now, in: language))
                    }
                    .disabled(version.problem != nil)
                    .accessibilityIdentifier(SaveListText.versionIdentifier(of: version))
                }
                Button(role: .cancel) {} label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
            } message: {
                Text(verbatim: SaveListText.earlierVersionsDetail(in: language))
            }
            .alert(
                Text(verbatim: language.text("Name This Save", "為存檔命名")),
                isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
            ) {
                TextField(text: $newName) {
                    Text(verbatim: language.text("Name", "名稱"))
                }
                .accessibilityIdentifier("saves.rename.field")
                Button(role: .cancel) {
                    renaming = nil
                } label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
                Button {
                    if let entry = renaming {
                        launcher.rename(entry, to: newName)
                    }
                    renaming = nil
                } label: {
                    Text(verbatim: language.text("Save", "儲存"))
                }
                .accessibilityIdentifier("saves.rename.confirm")
            } message: {
                Text(verbatim: language.text(
                    "Leave it empty to name the save by when it was saved.",
                    "留白則以儲存時間當作名稱。"
                ))
            }
            .confirmationDialog(
                Text(verbatim: language.text("Delete this save?", "要刪除這個存檔嗎？")),
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible,
                presenting: deleting
            ) { entry in
                Button(role: .destructive) {
                    launcher.delete(entry)
                    deleting = nil
                } label: {
                    Text(verbatim: language.text("Delete \"\(title(of: entry))\"", "刪除「\(title(of: entry))」"))
                }
                .accessibilityIdentifier("saves.delete.confirm")
                Button(role: .cancel) {
                    deleting = nil
                } label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
            } message: { entry in
                Text(verbatim: entry.earlierVersions > 0
                    ? language.text("It goes with its earlier versions. A deleted save cannot be brought back.", "連同之前的版本一起刪除，刪除後無法復原。")
                    : language.text("A deleted save cannot be brought back.", "刪除後無法復原。"))
            }
        }
    }

    /// Decision 502: the player's saves alone, to choose which to delete.
    private func selectionList(_ saves: [SaveLibrary.Entry]) -> some View {
        List(selection: $selection) {
            Section {
                ForEach(SaveListText.selectable(saves)) { entry in
                    row(entry)
                        .tag(entry.id)
                        .accessibilityIdentifier("saves.row.\(entry.id)")
                }
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    /// The list as it opens: import, iCloud, the earlier autosaves and the
    /// player's saves.
    private func savesList(_ saves: [SaveLibrary.Entry], isEmpty: Bool) -> some View {
        let language = launcher.language
        return List {
            if let message = launcher.message {
                Section {
                    Label(message.text, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                }
            }
            // With no save, the empty list's own button imports one.
            if !isEmpty {
                Section {
                    importButton
                }
            }
            // Decision 397, later: whether the saves are in iCloud, and
            // Sync Now.
            if !isEmpty, launcher.cloudSaves.systemImage != nil {
                Section {
                    CloudSaveStatusLine(launcher: launcher, identifier: "saves.syncNow")
                }
            }
            if !isEmpty {
                Section {
                    SaveIntegrityCard(entries: launcher.entries, language: language, identifier: "saves.saveHealth")
                }
                .listRowBackground(Theme.panel)
            }
            if !launcher.olderAutosaves.isEmpty {
                Section {
                    ForEach(launcher.olderAutosaves) { entry in
                        rowWithMenu(entry)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    deleting = entry
                                } label: {
                                    Label {
                                        Text(verbatim: language.text("Delete", "刪除"))
                                    } icon: {
                                        Image(systemName: "trash")
                                    }
                                }
                            }
                    }
                } header: {
                    Text(verbatim: language.text("Earlier Autosaves", "之前的自動存檔"))
                } footer: {
                    Text(verbatim: language.text(
                        "One every 15 minutes of play, the last \(SaveLibrary.autosaveSlots) kept. Going back keeps the game you leave as an autosave too.",
                        "遊戲中每 15 分鐘存一份，保留最近 \(SaveLibrary.autosaveSlots) 份。回到之前時，離開的進度也會存成一份自動存檔。"
                    ))
                }
            }
            Section {
                ForEach(saves) { entry in
                    rowWithMenu(entry)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleting = entry
                            } label: {
                                Label {
                                    Text(verbatim: language.text("Delete", "刪除"))
                                } icon: {
                                    Image(systemName: "trash")
                                }
                            }
                            if entry.kind == .manual {
                                Button {
                                    startRenaming(entry)
                                } label: {
                                    Label {
                                        Text(verbatim: language.text("Rename", "重新命名"))
                                    } icon: {
                                        Image(systemName: "pencil")
                                    }
                                }
                                .tint(Theme.primary)
                            }
                        }
                        .contextMenu {
                            if entry.kind == .manual {
                                Button {
                                    startRenaming(entry)
                                } label: {
                                    Label {
                                        Text(verbatim: language.text("Rename", "重新命名"))
                                    } icon: {
                                        Image(systemName: "pencil")
                                    }
                                }
                            }
                            Button(role: .destructive) {
                                deleting = entry
                            } label: {
                                Label {
                                    Text(verbatim: language.text("Delete", "刪除"))
                                } icon: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                }
            }
        }
        .overlay {
            if isEmpty {
                // Decision 122, later: the game's own picture, not the system's tray.
                ContentUnavailableView {
                    Label {
                        Text(verbatim: language.text("No Saves Yet", "還沒有存檔"))
                    } icon: {
                        Image("EmptySaves")
                            .resizable()
                            .frame(width: 96, height: 96)
                            .accessibilityHidden(true)
                    }
                } description: {
                    Text(verbatim: SaveListText.importDetail(in: language))
                } actions: {
                    Button {
                        importsSave = true
                    } label: {
                        Label {
                            Text(verbatim: SaveListText.importTitle(in: language))
                        } icon: {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.primary)
                    .accessibilityIdentifier(SaveListText.importIdentifier)
                }
            }
        }
    }

    /// A save's row: tap it to load it; its "⋯" button (decision 381)
    /// holds what its swipe and long press do, so they can be seen.
    private func rowWithMenu(_ entry: SaveLibrary.Entry) -> some View {
        HStack(spacing: 8) {
            Button {
                launcher.load(entry)
            } label: {
                row(entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(entry.problem != nil)
            .accessibilityIdentifier("saves.row.\(entry.id)")
            rowMenu(entry)
        }
    }

    /// The row's "⋯" menu: rename (the player's own saves), export, and
    /// delete, which asks first (``SaveListText/RowAction``).
    private func rowMenu(_ entry: SaveLibrary.Entry) -> some View {
        let language = launcher.language
        return Menu {
            ForEach(SaveListText.RowAction.available(for: entry), id: \.self) { action in
                switch action {
                case .rename:
                    Button {
                        startRenaming(entry)
                    } label: {
                        Label(action.title(in: language), systemImage: action.systemImage)
                    }
                case .export:
                    ShareLink(
                        item: ExportedListSave(library: launcher.saveLibrary, entry: entry),
                        preview: SharePreview(Text(verbatim: title(of: entry)))
                    ) {
                        Label(action.title(in: language), systemImage: action.systemImage)
                    }
                case .delete:
                    // Decision 502: back to one of the times it was saved
                    // before, above Delete, which stays last.
                    if entry.earlierVersions > 0 {
                        Button {
                            showEarlierVersions(of: entry)
                        } label: {
                            Label(SaveListText.earlierVersionsTitle(in: language), systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityIdentifier("saves.versions.\(entry.id)")
                    }
                    Button(role: .destructive) {
                        deleting = entry
                    } label: {
                        Label(action.title(in: language), systemImage: action.systemImage)
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Theme.primary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: SaveListText.rowMenuLabel(in: language)))
        .accessibilityIdentifier(SaveListText.rowMenuIdentifier(of: entry))
    }

    /// The row that imports a save file, at the top of a list with saves.
    private var importButton: some View {
        let language = launcher.language
        return Button {
            importsSave = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.primary.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Image(systemName: "square.and.arrow.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.primary)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: SaveListText.importTitle(in: language))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: SaveListText.importDetail(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(SaveListText.importIdentifier)
    }

    /// Reads `entry`'s earlier versions off the main thread, then offers
    /// them (decision 502).
    private func showEarlierVersions(of entry: SaveLibrary.Entry) {
        versionsOf = entry
        Task {
            let read = await launcher.earlierVersions(of: entry)
            if versionsOf == entry { versions = read }
        }
    }

    private func startRenaming(_ entry: SaveLibrary.Entry) {
        newName = entry.name ?? ""
        renaming = entry
    }

    private func row(_ entry: SaveLibrary.Entry) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(entry.problem != nil ? Theme.warning.opacity(0.14) : (entry.kind == .autosave ? Theme.accent : Theme.primary))
                    .frame(width: 36, height: 36)
                Image(systemName: entry.problem != nil ? "exclamationmark.triangle.fill" : (entry.kind == .autosave ? "clock.arrow.circlepath" : "tram.fill"))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(entry.problem != nil ? Theme.warning : (entry.kind == .autosave ? Theme.onAccent : Theme.onPrimary))
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title(of: entry))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(entry.problem == nil ? Theme.textPrimary : Theme.textSecondary)
                // Decision 192: an autosave says how long ago it was saved,
                // by the clock on the wall, kept current while it shows.
                if entry.kind == .autosave, let savedAt = entry.savedAt {
                    TimelineView(.everyMinute) { context in
                        Text(verbatim: "\(SaveLibrary.agoText(from: savedAt, to: context.date, in: launcher.language)) · \(savedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                // A named save says when it was saved too.
                if entry.name != nil, let savedAt = entry.savedAt {
                    Text(verbatim: savedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let problem = entry.problem {
                    Text(problem.playerMessage(in: launcher.language))
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                } else if let summary = entry.summary {
                    Text(verbatim: summary.dateAndFundsText(in: launcher.language))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                    Text(verbatim: summary.networkText(in: launcher.language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                }
                // Decision 397, later: whether another device gets it.
                if let mark = launcher.cloudMark(of: entry) {
                    Label {
                        Text(verbatim: mark.text(in: launcher.language))
                    } icon: {
                        Image(systemName: mark.systemImage)
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func title(of entry: SaveLibrary.Entry) -> String {
        if entry.kind == .autosave {
            return String(localized: "Autosave")
        }
        if let name = entry.name {
            return name
        }
        return entry.savedAt?.formatted(date: .abbreviated, time: .shortened) ?? entry.id
    }
}

/// Decision 1636: the same read-only disclosure on Start and in Saves.
private struct SaveIntegrityCard: View {
    let entries: [SaveLibrary.Entry]
    let language: DisplayLanguage
    let identifier: String
    @State private var report: SaveMigrationIntegrityAdvisor?

    private struct Snapshot: Equatable {
        let entries: [SaveLibrary.Entry]
        let language: DisplayLanguage
    }

    var body: some View {
        let snapshot = Snapshot(entries: entries, language: language)
        VStack(alignment: .leading) {
            if let report {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: report.backupAdvice)
                        Text(verbatim: report.atomicWrite)
                        ForEach(report.rows) { row in
                            Divider()
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: row.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(verbatim: row.compatibility)
                                Text(verbatim: row.capacity)
                                if let fingerprint = row.fingerprint {
                                    Text(verbatim: fingerprint)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .foregroundStyle(row.needsReview ? Theme.warning : Theme.textSecondary)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("\(identifier).\(row.id)")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: report.title)
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        Text(verbatim: report.summary)
                            .foregroundStyle(report.needsReview ? Theme.warning : Theme.success)
                        Text(verbatim: report.protection)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .tint(Theme.primary)
                .accessibilityIdentifier(identifier)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(Theme.textSecondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: snapshot) {
            let updated = await SaveMigrationIntegrityAdvisor.report(entries: snapshot.entries, in: snapshot.language)
            guard !Task.isCancelled else { return }
            report = updated
        }
    }
}

/// A save in the list as a file to share (decision 381), written when the
/// player shares it, as the game menu's Export Save writes the game being
/// played.
private struct ExportedListSave: Transferable {
    let library: SaveLibrary
    let entry: SaveLibrary.Entry

    static var transferRepresentation: some TransferRepresentation {
        // Review I: the game's own type, as the game menu's export
        // (decision 409).
        FileRepresentation(exportedContentType: .gameSave) { save in
            SentTransferredFile(try save.library.exportFile(of: save.entry))
        }
    }
}

/// Decision 397, later: whether the saves are in the player's iCloud
/// (``CloudSaves``), with a button that syncs at once. Nothing in a build
/// without iCloud.
private struct CloudSaveStatusLine: View {
    let launcher: GameLauncher
    /// The Sync Now button's, stable across localizations.
    let identifier: String

    var body: some View {
        let language = launcher.language
        let status = launcher.cloudSaves
        if let image = status.systemImage {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: image)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(status == .incomplete || status == .iCloudOff ? Theme.warning : Theme.primary)
                    .accessibilityHidden(true)
                // A time said as "5 min ago", kept current while it shows.
                TimelineView(.everyMinute) { context in
                    Text(verbatim: status.footnote(in: language, now: context.date) ?? "")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    launcher.syncNow()
                } label: {
                    Text(verbatim: language.text("Sync Now", "立即同步"))
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 32)
                }
                .buttonStyle(.bordered)
                .tint(Theme.primary)
                .disabled(!status.canSyncNow)
                .accessibilityIdentifier(identifier)
            }
        }
    }
}
