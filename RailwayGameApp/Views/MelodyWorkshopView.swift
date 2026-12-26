import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// Decision 883 + 1195 (`MELODY-WORKSHOP-SOUND-HUB`): the Melody Workshop and
/// Sound Hub:
/// - **Compose**: 4-bar departure melody or 1-bar cabin announcement chime on a
///   C5–C7 3/4 piano roll (`MelodyDraft` / `CabChimeDraft`) with 1-tap share code copy.
/// - **My Melodies**: offline `ATL1:…` share-code paste/import, melody library
///   management, station assignment, and line outbound/inbound melody assignment.
/// - **Cab Chime**: 1-bar official or custom/bar-1 cabin announcement chime
///   played lightly before TTS announcements (`CabAnnouncer`).
struct MelodyWorkshopView: View {
    let session: GameSession
    @State var draft: MelodyDraft
    let initialTab: MelodyWorkshopHubText.Tab
    let initialLineID: LineID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(GameAudio.self) private var audio: GameAudio?

    @State private var selectedTab: MelodyWorkshopHubText.Tab
    @State private var composeKind: ComposeKind = .departure
    @State private var chimeDraft: CabChimeDraft
    @State private var selectedLineID: LineID?
    @State private var confirmingDeletion = false
    @State private var melodyPendingDelete: PlayerMelody?
    @State private var importCode = ""
    @State private var feedbackMessage: (text: String, isError: Bool)?
    @State private var localCabChime: CabChimeSelection
    @State private var localTimbre: PlayerMelodySynth.Timbre

    /// One cell of the roll: a finger's width.
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 44

    enum ComposeKind: String, CaseIterable, Hashable {
        case departure
        case cabChime

        func title(in language: DisplayLanguage) -> String {
            switch self {
            case .departure: language.text("Departure (4 bars)", "發車旋律（4 小節）")
            case .cabChime: language.text("Cab chime (1 bar)", "廣播提示音（1 小節）")
            }
        }
    }

    init(
        session: GameSession,
        draft: MelodyDraft,
        initialTab: MelodyWorkshopHubText.Tab = .compose,
        lineID: LineID? = nil
    ) {
        self.session = session
        _draft = State(initialValue: draft)
        self.initialTab = initialTab
        self.initialLineID = lineID
        _selectedTab = State(initialValue: initialTab)
        _selectedLineID = State(initialValue: lineID)
        let storedChime = CabChime.load { UserDefaults.standard.object(forKey: $0) }
        _localCabChime = State(initialValue: storedChime)
        _chimeDraft = State(initialValue: CabChimeDraft(from: storedChime, in: session.language))
        _localTimbre = State(initialValue: PlayerMelodySynth.Timbre.load { UserDefaults.standard.object(forKey: $0) })
    }

    private var currentCabChime: CabChimeSelection {
        audio?.cabChimeMode ?? localCabChime
    }

    private var currentTimbre: PlayerMelodySynth.Timbre {
        audio?.melodyTimbre ?? localTimbre
    }

    var body: some View {
        let language = session.language
        NavigationStack {
            VStack(spacing: 0) {
                hubTabPicker(in: language)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                if let feedbackMessage {
                    feedbackBanner(feedbackMessage)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }

                switch selectedTab {
                case .compose:
                    ComposeContent(host: self, language: language)
                case .library:
                    LibraryContent(host: self, language: language)
                case .cabChime:
                    CabChimeContent(host: self, language: language)
                }
            }
            .background(Theme.background)
            .navigationTitle(Text(verbatim: MelodyDraft.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let liveChime = audio?.cabChimeMode {
                    localCabChime = liveChime
                    chimeDraft = CabChimeDraft(from: liveChime, in: language)
                }
                if let liveTimbre = audio?.melodyTimbre {
                    localTimbre = liveTimbre
                }
                if selectedLineID == nil {
                    selectedLineID = initialLineID
                        ?? session.selectedLineID
                        ?? session.world.lines.first(where: { !$0.isFreight })?.id
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        selectedTab == .compose
                            ? language.text("Cancel", "取消")
                            : language.text("Done", "完成")
                    ) { dismiss() }
                }
                if selectedTab == .compose {
                    ToolbarItem(placement: .confirmationAction) {
                        composeSaveButton(in: language)
                    }
                    if composeKind == .departure, let id = draft.melody {
                        ToolbarItem(placement: .destructiveAction) {
                            Button(language.text("Delete", "刪除"), systemImage: "trash", role: .destructive) {
                                confirmingDeletion = true
                            }
                            .confirmationDialog(
                                Text(verbatim: language.text("Delete \(draft.name)?", "刪除「\(draft.name)」？")),
                                isPresented: $confirmingDeletion, titleVisibility: .visible
                            ) {
                                Button(language.text("Delete", "刪除"), role: .destructive) {
                                    session.deleteMelody(id)
                                    dismiss()
                                }
                            } message: {
                                Text(verbatim: language.text("Stations playing it go back to each line's own.", "用這首的車站會改回依路線。"))
                            }
                        }
                    }
                }
            }
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct ComposeContent: View {
        let host: MelodyWorkshopView
        let language: DisplayLanguage
        var body: some View { host.composeContent(in: language) }
    }

    private struct LibraryContent: View {
        let host: MelodyWorkshopView
        let language: DisplayLanguage
        var body: some View { host.libraryContent(in: language) }
    }

    private struct CabChimeContent: View {
        let host: MelodyWorkshopView
        let language: DisplayLanguage
        var body: some View { host.cabChimeContent(in: language) }
    }

    // MARK: - Top Tab Bar & Feedback

    private func hubTabPicker(in language: DisplayLanguage) -> some View {
        Picker(selection: $selectedTab) {
            ForEach(MelodyWorkshopHubText.Tab.allCases, id: \.self) { tab in
                Text(verbatim: tab.title(in: language)).tag(tab)
            }
        } label: {
            Text(verbatim: language.text("Sound Hub", "聲音中樞"))
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("melody.hub.tabs")
    }

    private func feedbackBanner(_ banner: (text: String, isError: Bool)) -> some View {
        HStack(spacing: 8) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(banner.isError ? Theme.error : Theme.success)
            Text(verbatim: banner.text)
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func composeSaveButton(in language: DisplayLanguage) -> some View {
        switch composeKind {
        case .departure:
            Button(language.text("Save", "儲存")) {
                if session.saveMelody(draft) != nil { dismiss() }
            }
            .disabled(!draft.canSave)
            .accessibilityIdentifier("melody.save")
        case .cabChime:
            Button(language.text("Save", "儲存")) {
                saveChimeDraft(in: language)
            }
            .disabled(!chimeDraft.canSave)
            .accessibilityIdentifier("melody.save")
        }
    }

    // MARK: - Compose Tab (4-bar Departure or 1-bar Cab Chime)

    private func composeContent(in language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(selection: $composeKind) {
                ForEach(ComposeKind.allCases, id: \.self) { kind in
                    Text(verbatim: kind.title(in: language)).tag(kind)
                }
            } label: {
                Text(verbatim: language.text("Compose length", "編曲小節數"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("melody.compose.kind")

            HStack(spacing: 8) {
                Text(verbatim: PlayerMelodySynth.Timbre.settingTitle(in: language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 8)
                Picker(selection: Binding(
                    get: { currentTimbre },
                    set: { applyTimbre($0, previewCompose: true, in: language) }
                )) {
                    ForEach(PlayerMelodySynth.Timbre.allCases, id: \.self) { timbre in
                        Text(verbatim: timbre.title(in: language)).tag(timbre)
                    }
                } label: {
                    Text(verbatim: PlayerMelodySynth.Timbre.settingTitle(in: language))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("melody.timbre")
            }

            switch composeKind {
            case .departure:
                departureComposeBody(in: language)
            case .cabChime:
                cabChimeComposeBody(in: language)
            }
        }
        .padding()
    }

    @ViewBuilder
    private func departureComposeBody(in language: DisplayLanguage) -> some View {
        // A phone on its side has room for two or three rows of
        // the roll under the controls: they go beside it instead.
        if verticalSizeClass == .compact {
            HStack(alignment: .top, spacing: 16) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        departureNameField
                        lengthPicker(selection: $draft.length, segmented: false)
                        departureActions(stacked: true)
                        departureHint
                    }
                }
                .frame(width: 240)
                roll(
                    columns: MelodyDraft.columns,
                    sounds: { draft.sounds(row: $0, column: $1) },
                    starts: { draft.starts(row: $0, column: $1) },
                    tap: { draft.tap(row: $0, column: $1) }
                )
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                departureNameField
                ScrollView(.horizontal) { lengthPicker(selection: $draft.length, segmented: true) }
                departureActions(stacked: false)
                roll(
                    columns: MelodyDraft.columns,
                    sounds: { draft.sounds(row: $0, column: $1) },
                    starts: { draft.starts(row: $0, column: $1) },
                    tap: { draft.tap(row: $0, column: $1) }
                )
                departureHint
            }
        }
    }

    @ViewBuilder
    private func cabChimeComposeBody(in language: DisplayLanguage) -> some View {
        if verticalSizeClass == .compact {
            HStack(alignment: .top, spacing: 16) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 12) {
                        chimeNameField
                        lengthPicker(selection: $chimeDraft.length, segmented: false)
                        chimeActions(stacked: true, in: language)
                        chimeHint
                    }
                }
                .frame(width: 240)
                roll(
                    columns: CabChimeDraft.columns,
                    sounds: { chimeDraft.sounds(row: $0, column: $1) },
                    starts: { chimeDraft.starts(row: $0, column: $1) },
                    tap: { chimeDraft.tap(row: $0, column: $1) }
                )
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                chimeNameField
                ScrollView(.horizontal) { lengthPicker(selection: $chimeDraft.length, segmented: true) }
                chimeActions(stacked: false, in: language)
                roll(
                    columns: CabChimeDraft.columns,
                    sounds: { chimeDraft.sounds(row: $0, column: $1) },
                    starts: { chimeDraft.starts(row: $0, column: $1) },
                    tap: { chimeDraft.tap(row: $0, column: $1) }
                )
                chimeHint
            }
        }
    }

    private var departureNameField: some View {
        TextField(text: $draft.name) {
            Text(verbatim: session.language.text("Name", "名稱"))
        }
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("melody.name")
    }

    private var chimeNameField: some View {
        TextField(text: $chimeDraft.name) {
            Text(verbatim: session.language.text("Chime name", "提示音名稱"))
        }
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("melody.chime.name")
    }

    private var departureHint: some View {
        Text(verbatim: MelodyDraft.note(in: session.language))
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
    }

    private var chimeHint: some View {
        Text(verbatim: CabChime.note(in: session.language))
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
    }

    /// The length of the next note: segments where there is room, else a menu.
    @ViewBuilder
    private func lengthPicker(selection: Binding<MelodyDraft.NoteLength>, segmented: Bool) -> some View {
        let picker = Picker(selection: selection) {
            ForEach(MelodyDraft.NoteLength.allCases, id: \.self) { length in
                Text(verbatim: length.title(in: session.language)).tag(length)
            }
        } label: {
            Text(verbatim: session.language.text("Note length", "音符長度"))
        }
        .accessibilityIdentifier("melody.length")
        if segmented {
            picker.pickerStyle(.segmented).fixedSize()
        } else {
            LabeledContent {
                picker.pickerStyle(.menu)
            } label: {
                Text(verbatim: session.language.text("Note length", "音符長度"))
            }
        }
    }

    /// The play button, tunes to start from, share-code copy, and clearing.
    private func departureActions(stacked: Bool) -> some View {
        let language = session.language
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button(language.text("Play", "試聽"), systemImage: "play.fill") {
                session.playMelodyPreview(draft.notes)
            }
            .buttonStyle(.borderedProminent)
            .disabled(draft.notes.isEmpty)
            .accessibilityIdentifier("melody.play")

            Menu {
                Section(MelodyWorkshopHubText.originalPresetsSectionTitle(in: language)) {
                    ForEach(MelodyWorkshopPreset.allCases, id: \.self) { preset in
                        Button(preset.title(in: language)) {
                            draft.start(from: preset, in: language)
                            session.playMelodyPreview(draft.notes)
                        }
                    }
                }
                Section(MelodyWorkshopHubText.officialMelodiesSectionTitle(in: language)) {
                    ForEach(DepartureMelody.allCases, id: \.self) { melody in
                        Button(melody.title(in: language)) {
                            draft.start(from: melody)
                            session.playMelodyPreview(draft.notes)
                        }
                    }
                }
            } label: {
                Label(language.text("Start from", "從現有旋律開始"), systemImage: "music.note.list")
            }
            .accessibilityIdentifier("melody.startFrom")

            Button(MelodyWorkshopHubText.copyShareCodeTitle(in: language), systemImage: "doc.on.doc") {
                if let code = session.shareCode(for: draft) {
                    copyShareCode(code, in: language)
                }
            }
            .disabled(session.shareCode(for: draft) == nil)
            .accessibilityIdentifier("melody.copyCode")

            Button(language.text("Clear", "清除"), systemImage: "eraser") {
                draft.clear()
            }
            .disabled(draft.notes.isEmpty)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
    }

    private func chimeActions(stacked: Bool, in language: DisplayLanguage) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button(language.text("Play", "試聽"), systemImage: "play.fill") {
                session.previewCabChime(chimeDraft.notes)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!chimeDraft.canSave)
            .accessibilityIdentifier("melody.play")

            Menu {
                ForEach(CabChimePreset.allCases, id: \.self) { preset in
                    Button(preset.title(in: language)) { chimeDraft.start(from: preset) }
                }
                if !session.world.playerMelodies.isEmpty {
                    Divider()
                    ForEach(session.world.playerMelodies) { melody in
                        if CabChime.firstBar(of: melody.notes) != nil {
                            Button(language.text("Bar 1: \(melody.name)", "第 1 小節：\(melody.name)")) {
                                _ = chimeDraft.start(fromFirstBarOf: melody)
                            }
                        }
                    }
                }
            } label: {
                Label(language.text("Start from", "從現有旋律開始"), systemImage: "music.note.list")
            }
            .accessibilityIdentifier("melody.startFrom")

            Button(language.text("Clear", "清除"), systemImage: "eraser") {
                chimeDraft.clear()
            }
            .disabled(chimeDraft.notes.isEmpty)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
    }

    /// The roll: note names stay at the left while bars scroll horizontally.
    private func roll(
        columns: Int,
        sounds: @escaping (Int, Int) -> Bool,
        starts: @escaping (Int, Int) -> Bool,
        tap: @escaping (Int, Int) -> Void
    ) -> some View {
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 2) {
                    ForEach(MelodyDraft.rows.indices, id: \.self) { row in
                        Text(verbatim: MelodyDraft.rowTitle(row))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(MelodyDraft.rows[row] % 12 == 0 ? Theme.textPrimary : Theme.textSecondary)
                            .frame(minWidth: 28, minHeight: cell, alignment: .trailing)
                    }
                }
                .accessibilityHidden(true)
                ScrollView(.horizontal) {
                    Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                        ForEach(MelodyDraft.rows.indices, id: \.self) { row in
                            GridRow {
                                ForEach(0..<columns, id: \.self) { column in
                                    cellButton(
                                        row: row,
                                        column: column,
                                        isSounding: sounds(row, column),
                                        isStart: starts(row, column),
                                        tap: { tap(row, column) }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("melody.roll")
    }

    private func cellButton(
        row: Int,
        column: Int,
        isSounding: Bool,
        isStart: Bool,
        tap: @escaping () -> Void
    ) -> some View {
        let language = session.language
        let bar = column / MelodyDraft.columnsPerBar + 1
        let beat = column % MelodyDraft.columnsPerBar / 2 + 1
        let half = column % 2 == 0 ? "" : language.text(" and", "後半")
        return Button(action: tap) {
            RoundedRectangle(cornerRadius: isStart ? 6 : 2)
                .fill(isSounding ? Theme.primary : column / MelodyDraft.columnsPerBar % 2 == 0 ? Theme.chip : Theme.panel)
                .overlay(alignment: .leading) {
                    if isStart {
                        Rectangle().fill(Theme.onPrimary.opacity(0.6)).frame(width: 3)
                    }
                }
                .frame(width: cell, height: cell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(MelodyDraft.rowTitle(row)), "
            + language.text("bar \(bar) beat \(beat)\(half)", "第 \(bar) 小節第 \(beat) 拍\(half)")))
        .accessibilityValue(Text(verbatim: isSounding ? language.text("Note", "有音") : language.text("Empty", "空")))
        .accessibilityAddTraits(isSounding ? .isSelected : [])
    }

    // MARK: - Library & Share Codes Tab

    private func libraryContent(in language: DisplayLanguage) -> some View {
        let melodies = session.world.playerMelodies
        let atLimit = melodies.count >= PlayerMelody.maximumMelodies
        let passengerLines = session.world.lines.filter { !$0.isFreight }

        return Form {
            Section {
                TextField(
                    text: $importCode,
                    prompt: Text(verbatim: "ATL1:…")
                ) {
                    Text(verbatim: MelodyWorkshopHubText.importShareCodeTitle(in: language))
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.caption.monospaced())
                .accessibilityIdentifier("melody.import.field")

                HStack(spacing: 12) {
                    Button {
                        if let pasted = UIPasteboard.general.string, !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            importCode = pasted
                            importFromField(pasted, in: language)
                        } else {
                            feedbackMessage = (
                                language.text("Clipboard is empty.", "剪貼簿裡沒有文字。"),
                                true
                            )
                        }
                    } label: {
                        Label(language.text("Paste & Import", "貼上並匯入"), systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(atLimit)
                    .accessibilityIdentifier("melody.import.paste")

                    Button {
                        importFromField(importCode, in: language)
                    } label: {
                        Label(language.text("Import", "匯入"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .disabled(atLimit || importCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("melody.import.button")
                }
            } header: {
                Text(verbatim: MelodyWorkshopHubText.importShareCodeTitle(in: language))
            } footer: {
                Text(verbatim: atLimit
                    ? language.text("All \(PlayerMelody.maximumMelodies) melody slots are full. Delete one before importing.", "已存滿 \(PlayerMelody.maximumMelodies) 首自創旋律，刪除一首後才能再匯入。")
                    : language.text("Offline plain-text ATL1: codes share any custom melody without an internet connection.", "純文字 ATL1: 分享碼不需網路即可與朋友交換旋律。"))
            }

            Section {
                if melodies.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: language.text("No saved melodies yet.", "還沒有自己寫的旋律。"))
                            .foregroundStyle(Theme.textSecondary)
                        Button {
                            composeKind = .departure
                            selectedTab = .compose
                        } label: {
                            Label(language.text("Write one in Compose", "到編曲分頁寫一首"), systemImage: "pianokeys")
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(melodies) { melody in
                        libraryMelodyRow(melody, in: language)
                    }
                }
            } header: {
                Text(verbatim: language.text(
                    "My Melodies (\(melodies.count)/\(PlayerMelody.maximumMelodies))",
                    "我的旋律（\(melodies.count)／\(PlayerMelody.maximumMelodies)）"
                ))
            }

            Section {
                ForEach(MelodyWorkshopPreset.allCases, id: \.self) { preset in
                    originalPresetRow(preset, in: language)
                }
            } header: {
                Text(verbatim: MelodyWorkshopHubText.originalPresetsSectionTitle(in: language))
            } footer: {
                Text(verbatim: MelodyWorkshopHubText.originalPresetsFooter(in: language))
            }

            if !passengerLines.isEmpty {
                lineMelodiesSection(passengerLines: passengerLines, in: language)
            }
        }
        .confirmationDialog(
            Text(verbatim: language.text(
                "Delete \(melodyPendingDelete?.name ?? "")?",
                "刪除「\(melodyPendingDelete?.name ?? "")」？"
            )),
            isPresented: Binding(
                get: { melodyPendingDelete != nil },
                set: { if !$0 { melodyPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let victim = melodyPendingDelete {
                Button(language.text("Delete", "刪除"), role: .destructive) {
                    session.deleteMelody(victim.id)
                    melodyPendingDelete = nil
                }
            }
        } message: {
            Text(verbatim: language.text(
                "Stations and line directions playing it fall back to automatic.",
                "使用這首旋律的車站與路線方向會改回預設旋律。"
            ))
        }
    }

    private func libraryMelodyRow(_ melody: PlayerMelody, in language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: melody.name)
                        .font(.headline)
                    Text(verbatim: language.text("\(melody.notes.count) notes · 4 bars", "\(melody.notes.count) 個音 · 4 小節"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        session.playMelodyPreview(melody.notes)
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: language.text("Play \(melody.name)", "試聽 \(melody.name)")))

                    Button {
                        if let code = session.shareCode(for: melody) {
                            copyShareCode(code, in: language)
                        }
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: MelodyWorkshopHubText.copyShareCodeTitle(in: language)))

                    Button {
                        draft = MelodyDraft(editing: melody)
                        composeKind = .departure
                        selectedTab = .compose
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: language.text("Edit \(melody.name)", "編輯 \(melody.name)")))

                    Button(role: .destructive) {
                        melodyPendingDelete = melody
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: language.text("Delete \(melody.name)", "刪除 \(melody.name)")))
                }
            }

            HStack(spacing: 10) {
                if let station = session.selectedStation, !station.isDepot {
                    Button {
                        session.setSelectedStationPlayerMelody(melody.id)
                        feedbackMessage = (
                            language.text("\(station.name): \(melody.name)", "\(station.name) 已設為「\(melody.name)」"),
                            false
                        )
                    } label: {
                        Label(
                            language.text("Set for \(station.name)", "設為 \(station.name) 車站鈴聲"),
                            systemImage: "building.2"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
                if let bar1 = CabChime.firstBar(of: melody.notes) {
                    Button {
                        applyCabChime(.custom(bar1, name: melody.name), previewNotes: bar1, in: language)
                    } label: {
                        Label(
                            language.text("Bar 1 → Cab chime", "第 1 小節設為廣播音"),
                            systemImage: "bell"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func originalPresetRow(_ preset: MelodyWorkshopPreset, in language: DisplayLanguage) -> some View {
        let title = preset.title(in: language)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.headline)
                Text(verbatim: preset.subtitle(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button {
                    session.playMelodyPreview(preset)
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: language.text("Play \(title)", "試聽 \(title)")))

                Button {
                    if let code = preset.shareCode(in: language) {
                        copyShareCode(code, in: language)
                    }
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: MelodyWorkshopHubText.copyShareCodeTitle(in: language)))

                Button {
                    draft = MelodyDraft(preset: preset, in: language)
                    composeKind = .departure
                    selectedTab = .compose
                    session.playMelodyPreview(preset)
                } label: {
                    Image(systemName: "pianokeys")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: MelodyWorkshopHubText.usePresetInComposeTitle(in: language)))
            }
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("melody.preset.\(preset.rawValue)")
    }

    @ViewBuilder
    private func lineMelodiesSection(passengerLines: [ServiceLine], in language: DisplayLanguage) -> some View {
        let activeID = selectedLineID.flatMap { id in passengerLines.contains { $0.id == id } ? id : nil } ?? passengerLines.first?.id
        Section {
            if passengerLines.count > 1, let activeID {
                Picker(selection: Binding(
                    get: { activeID },
                    set: { selectedLineID = $0 }
                )) {
                    ForEach(passengerLines) { line in
                        Text(verbatim: line.name).tag(line.id)
                    }
                } label: {
                    Text(verbatim: language.text("Line", "路線"))
                }
                .accessibilityIdentifier("melody.hub.linePicker")
            }
            if let activeID, let choice = session.lineSoundsChoice(for: activeID) {
                lineDirectionRow(choice: choice, direction: .outbound, in: language)
                lineDirectionRow(choice: choice, direction: .inbound, in: language)
            }
        } header: {
            Text(verbatim: LineSoundsChoice.sectionTitle(in: language))
        } footer: {
            Text(verbatim: LineSoundsChoice.note(in: language))
        }
    }

    private func lineDirectionRow(
        choice: LineSoundsChoice,
        direction: LineDirection,
        in language: DisplayLanguage
    ) -> some View {
        HStack {
            Picker(selection: Binding(
                get: { choice.pick(for: direction) },
                set: { session.setLineDepartureMelody(choice.lineID, direction: direction, to: $0) }
            )) {
                ForEach(choice.picks, id: \.self) { pick in
                    Text(verbatim: choice.title(for: pick, in: language)).tag(pick)
                }
            } label: {
                Text(verbatim: choice.directionTitle(direction, in: language))
            }
            .accessibilityIdentifier(direction == .outbound ? "melody.hub.line.outbound" : "melody.hub.line.inbound")

            Button {
                session.previewLineMelody(choice.lineID, direction: direction)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: language.text(
                "Preview \(choice.directionTitle(direction, in: language))",
                "試聽\(choice.directionTitle(direction, in: language))"
            )))
        }
    }

    // MARK: - Cab Chime Tab

    private func cabChimeContent(in language: DisplayLanguage) -> some View {
        let active = currentCabChime
        return Form {
            Section {
                cabChimeOptionRow(
                    title: CabChimeSelection.automatic.title(in: language),
                    subtitle: language.text("Departure: warm rising · Arrival/Terminus: gentle falling", "發車用明亮上行、進站與終點站改為柔和下行"),
                    isSelected: active == .automatic,
                    select: {
                        applyCabChime(.automatic, previewNotes: CabChimePreset.departure.notes, in: language)
                    },
                    preview: {
                        session.previewCabChime(.departure)
                    }
                )

                ForEach(CabChimePreset.allCases, id: \.self) { preset in
                    cabChimeOptionRow(
                        title: preset.title(in: language),
                        subtitle: preset.subtitle(in: language),
                        isSelected: active == .official(preset),
                        select: {
                            applyCabChime(.official(preset), previewNotes: preset.notes, in: language)
                        },
                        preview: {
                            session.previewCabChime(preset)
                        }
                    )
                }

                if case .custom(let customNotes, _) = active {
                    cabChimeOptionRow(
                        title: active.title(in: language),
                        subtitle: language.text("\(customNotes.count) notes · 1 bar", "\(customNotes.count) 個音 · 1 小節"),
                        isSelected: true,
                        select: {
                            session.previewCabChime(customNotes)
                        },
                        preview: {
                            session.previewCabChime(customNotes)
                        }
                    )
                }

                Button {
                    composeKind = .cabChime
                    selectedTab = .compose
                } label: {
                    Label(language.text("Edit 1-bar cab chime…", "在鋼琴捲簾自訂 1 小節廣播提示音…"), systemImage: "pianokeys")
                }
                .accessibilityIdentifier("melody.cabChime.edit")

                cabChimeOptionRow(
                    title: CabChimeSelection.off.title(in: language),
                    subtitle: language.text("Speaks cabin announcements without a chime", "直接播報車內廣播語音，不播放提示音"),
                    isSelected: active == .off,
                    select: {
                        applyCabChime(.off, previewNotes: nil, in: language)
                    },
                    preview: nil
                )
            } header: {
                Text(verbatim: CabChime.title(in: language))
            } footer: {
                Text(verbatim: CabChime.note(in: language))
            }

            Section {
                ForEach(PlayerMelodySynth.Timbre.allCases, id: \.self) { timbre in
                    cabChimeOptionRow(
                        title: timbre.title(in: language),
                        subtitle: timbre.subtitle(in: language),
                        isSelected: currentTimbre == timbre,
                        select: {
                            applyTimbre(timbre, previewCompose: false, in: language)
                        },
                        preview: {
                            applyTimbre(timbre, previewCompose: false, in: language)
                        }
                    )
                }
            } header: {
                Text(verbatim: PlayerMelodySynth.Timbre.settingTitle(in: language))
            } footer: {
                Text(verbatim: PlayerMelodySynth.Timbre.footerNote(in: language))
            }

            let adoptable = session.world.playerMelodies.compactMap { melody -> (PlayerMelody, [MelodyNote])? in
                guard let bar = CabChime.firstBar(of: melody.notes) else { return nil }
                return (melody, bar)
            }
            if !adoptable.isEmpty {
                Section {
                    ForEach(adoptable, id: \.0.id) { melody, bar in
                        HStack {
                            Button {
                                applyCabChime(.custom(bar, name: melody.name), previewNotes: bar, in: language)
                            } label: {
                                Label(
                                    language.text("Use Bar 1 of \(melody.name)", "沿用「\(melody.name)」第 1 小節"),
                                    systemImage: "music.note"
                                )
                            }
                            Spacer()
                            Button {
                                session.previewCabChime(bar)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.title3)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(verbatim: language.text("Preview bar 1 of \(melody.name)", "試聽 \(melody.name) 第 1 小節")))
                        }
                    }
                } header: {
                    Text(verbatim: language.text("Adopt Bar 1 from My Melodies", "沿用我的旋律第 1 小節"))
                }
            }
        }
    }

    private func cabChimeOptionRow(
        title: String,
        subtitle: String,
        isSelected: Bool,
        select: @escaping () -> Void,
        preview: (() -> Void)?
    ) -> some View {
        HStack {
            Button(action: select) {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Theme.primary : Theme.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                            .foregroundStyle(Theme.textPrimary)
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)

            if let preview {
                Button(action: preview) {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: title))
            }
        }
    }

    // MARK: - Helpers

    private func copyShareCode(_ code: String, in language: DisplayLanguage) {
        UIPasteboard.general.string = code
        feedbackMessage = (MelodyWorkshopHubText.shareCodeCopiedBanner(in: language), false)
    }

    private func importFromField(_ raw: String, in language: DisplayLanguage) {
        if let added = session.importPlayerMelody(fromShareCode: raw) {
            importCode = ""
            feedbackMessage = (
                language.text("Imported \"\(added.name)\".", "已匯入「\(added.name)」。"),
                false
            )
        } else if case .failure(let error) = MelodyShareCode.decode(raw) {
            feedbackMessage = (GameSession.shareCodeErrorText(error, in: language), true)
        } else if let status = session.message {
            feedbackMessage = (status.text, status.kind == .failure)
        }
    }

    private func saveChimeDraft(in language: DisplayLanguage) {
        guard chimeDraft.canSave else { return }
        let trimmed = chimeDraft.name.trimmingCharacters(in: .whitespaces)
        let selection = CabChimeSelection.custom(chimeDraft.notes, name: trimmed.isEmpty ? nil : trimmed)
        applyCabChime(selection, previewNotes: chimeDraft.notes, in: language)
        selectedTab = .cabChime
    }

    private func applyCabChime(_ selection: CabChimeSelection, previewNotes: [MelodyNote]?, in language: DisplayLanguage) {
        localCabChime = selection
        if let audio {
            audio.setCabChimeMode(selection)
        } else {
            CabChime.save(selection)
        }
        if let previewNotes {
            session.previewCabChime(previewNotes)
        }
        feedbackMessage = (
            language.text("Cab chime: \(selection.title(in: language))", "廣播提示音：\(selection.title(in: language))"),
            false
        )
    }

    private func applyTimbre(_ timbre: PlayerMelodySynth.Timbre, previewCompose: Bool, in language: DisplayLanguage) {
        localTimbre = timbre
        if let audio {
            audio.setMelodyTimbre(timbre)
        } else {
            PlayerMelodySynth.Timbre.save(timbre)
        }
        if previewCompose {
            switch composeKind {
            case .departure where !draft.notes.isEmpty:
                session.playMelodyPreview(draft.notes)
            case .cabChime where !chimeDraft.notes.isEmpty:
                session.previewCabChime(chimeDraft.notes)
            default:
                break
            }
        } else {
            let previewNotes = currentCabChime.notes(for: .departure, isTerminus: false)
                ?? CabChimePreset.departure.notes
            session.previewCabChime(previewNotes)
        }
        feedbackMessage = (
            language.text("Melody timbre: \(timbre.title(in: language))", "旋律音色：\(timbre.title(in: language))"),
            false
        )
    }
}

/// Decision 883 + 1195: workshop/sound-hub sheet payload (`sheet(item:)`).
struct MelodyWorkshopSheet: Identifiable {
    let id: Int
    let draft: MelodyDraft
    let initialTab: MelodyWorkshopHubText.Tab
    let lineID: LineID?

    init(
        id: Int,
        draft: MelodyDraft,
        initialTab: MelodyWorkshopHubText.Tab = .compose,
        lineID: LineID? = nil
    ) {
        self.id = id
        self.draft = draft
        self.initialTab = initialTab
        self.lineID = lineID
    }
}
