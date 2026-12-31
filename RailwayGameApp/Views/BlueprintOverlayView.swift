import GameCore
import GamePresentation
import SwiftUI

// Blueprint mode on the 2D map (decision 1917): the way in under the network
// tool, the bar with its tools, budget and checks, and the plan drawn over
// the map in blue dashes. What it says and does is
// ``BlueprintEditorState``'s, tested on Linux; these views only show it.

private extension Color {
    static let blueprintInk = Palette.rgb(BlueprintInk.ink)
    static let blueprintLine = Palette.rgb(BlueprintInk.line)
    static let blueprintBlocked = Palette.rgb(BlueprintInk.blocked)
    static let blueprintPaper = Palette.rgb(BlueprintInk.paper)
}

// MARK: - The bar

/// Under the map's top controls: the button into blueprint mode while the
/// network tool is out, and in the mode its bar.
struct MapBlueprintBar: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen

    var body: some View {
        VStack(spacing: 0) {
            if screen.blueprint.isOn {
                BlueprintPanel(session: session)
            } else if session.tool == .network, session.networkMode == .build, session.tutorial == nil {
                enterButton
            }
        }
        // Any other tool, or the 3D map, closes it; the plan stays.
        .onChange(of: session.tool) { _, tool in
            if tool != .network { leave() }
        }
        .onChange(of: session.networkMode) { _, mode in
            if mode != .build { leave() }
        }
        .onChange(of: screen.showsMap3D) { _, shown in
            if shown { leave() }
        }
    }

    private func leave() {
        if screen.blueprint.isOn { screen.blueprint.leave() }
    }

    private var enterButton: some View {
        let language = session.language
        return Button {
            screen.blueprint.enter(in: session)
        } label: {
            Label {
                Text(verbatim: screen.blueprint.plan.isEmpty
                    ? language.text("Plan on a Blueprint", "用藍圖規劃")
                    : language.text("Back to the Blueprint", "回到藍圖"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } icon: {
                Image(systemName: "square.grid.3x3.square")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.blueprintPaper)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Color.blueprintInk, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityIdentifier("map.blueprint.enter")
    }
}

/// The mode's bar: a blue title with the total, the four tools, what to tap
/// next, and unfolded the budget, what to put right and Build All.
private struct BlueprintPanel: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen
    @Environment(\.alongTheme) private var theme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isUnfolded = true
    @State private var isConfirming = false
    @State private var isNaming = false
    @State private var isClearing = false
    @State private var showsKept = false
    @State private var name = ""
    @State private var detailsHeight: CGFloat = 0

    /// The tallest the budget and the checks stand before they scroll.
    private var detailsLimit: CGFloat { verticalSizeClass == .compact ? 96 : 220 }

    var body: some View {
        let blueprint = screen.blueprint, language = session.language
        let budget = blueprint.lastCheck.map { BlueprintBudget($0.estimate, economy: session.world.economy) }
        VStack(alignment: .leading, spacing: 0) {
            title(blueprint, budget: budget, language: language)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) { toolButtons(blueprint, language: language) }
                HStack(spacing: 0) {
                    hint(blueprint, language: language)
                    Spacer(minLength: 4)
                    editButtons(blueprint, language: language)
                }
                if blueprint.canFinishLine { finishButton(blueprint, language: language) }
                if isUnfolded, !blueprint.plan.isEmpty {
                    details(blueprint, budget: budget, language: language)
                    buildButton(blueprint, language: language)
                }
            }
            .padding(10)
        }
        .foregroundStyle(theme.colors.textPrimary)
        .frame(maxWidth: 400, alignment: .leading)
        .background(theme.colors.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.blueprintInk, lineWidth: 2) }
        .padding(.horizontal, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map.blueprint")
        .task(id: blueprint.moment(in: session)) { await check() }
        .alert(Text(verbatim: language.text("Build the Whole Blueprint?", "要興建整份藍圖嗎？")), isPresented: $isConfirming) {
            Button(role: .cancel) {} label: { Text(verbatim: language.text("Cancel", "取消")) }
            Button {
                screen.blueprint.build(in: session)
            } label: {
                Text(verbatim: language.text("Build All", "全部興建"))
            }
            .accessibilityIdentifier("map.blueprint.build.confirm")
        } message: {
            Text(verbatim: blueprint.confirmation(in: session) ?? "")
        }
        .alert(Text(verbatim: language.text("Save Blueprint", "儲存藍圖")), isPresented: $isNaming) {
            TextField(text: $name) { Text(verbatim: language.text("Name", "名稱")) }
                .accessibilityIdentifier("map.blueprint.name")
            Button(role: .cancel) {} label: { Text(verbatim: language.text("Cancel", "取消")) }
            Button {
                screen.blueprint.save(as: name, in: session)
            } label: {
                Text(verbatim: language.text("Save", "儲存"))
            }
            .accessibilityIdentifier("map.blueprint.save.confirm")
        }
        .alert(Text(verbatim: language.text("Clear the Blueprint?", "要清除這份藍圖嗎？")), isPresented: $isClearing) {
            Button(role: .cancel) {} label: { Text(verbatim: language.text("Cancel", "取消")) }
            Button(role: .destructive) {
                screen.blueprint.clear()
            } label: {
                Text(verbatim: language.text("Clear Blueprint", "清除藍圖"))
            }
            .accessibilityIdentifier("map.blueprint.clear.confirm")
        } message: {
            Text(verbatim: language.text("Undo brings it back.", "按復原可以找回來。"))
        }
        .sheet(isPresented: $showsKept) {
            BlueprintListSheet(session: session)
        }
    }

    /// The plan tried on a copy, a moment after the last edit.
    private func check() async {
        let blueprint = screen.blueprint
        guard !blueprint.plan.isEmpty else { return }
        let moment = blueprint.moment(in: session)
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let check = await session.blueprintCheck(blueprint.plan)
        guard !Task.isCancelled else { return }
        screen.blueprint.take(check, at: moment, in: session)
    }

    // MARK: Title and tools

    private func title(_ blueprint: BlueprintEditorState, budget: BlueprintBudget?, language: DisplayLanguage) -> some View {
        HStack(spacing: 4) {
            Button {
                isUnfolded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.3x3.square").accessibilityHidden(true)
                    Text(verbatim: blueprint.saved?.name ?? language.text("Blueprint Mode", "藍圖模式"))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if let budget {
                        Text(verbatim: budget.total.wholeText)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .accessibilityIdentifier("map.blueprint.total")
                    }
                    Image(systemName: isUnfolded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(verbatim: language.text("Shows or hides the budget.", "顯示或收起預算。")))
            .accessibilityIdentifier("map.blueprint.title")
            Button {
                screen.blueprint.leave()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Leave Blueprint Mode", "離開藍圖模式")))
            .accessibilityIdentifier("map.blueprint.leave")
        }
        .padding(.leading, 12)
        .foregroundStyle(Color.blueprintPaper)
        .background(Color.blueprintInk)
    }

    private func toolButtons(_ blueprint: BlueprintEditorState, language: DisplayLanguage) -> some View {
        ForEach(BlueprintTool.allCases, id: \.self) { tool in
            Button {
                screen.blueprint.choose(tool)
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: tool.systemImage).font(.body)
                    Text(verbatim: tool.title(in: language))
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(AlongSelectableButtonStyle(isActive: blueprint.tool == tool))
            .accessibilityLabel(Text(verbatim: tool.title(in: language)))
            .accessibilityAddTraits(blueprint.tool == tool ? .isSelected : [])
            .accessibilityIdentifier("map.blueprint.tool.\(tool.rawValue)")
        }
    }

    @ViewBuilder
    private func editButtons(_ blueprint: BlueprintEditorState, language: DisplayLanguage) -> some View {
        iconButton("arrow.uturn.backward", language.text("Undo", "復原"), identifier: "map.blueprint.undo", enabled: blueprint.canUndo) {
            screen.blueprint.undo()
        }
        iconButton("arrow.uturn.forward", language.text("Redo", "重做"), identifier: "map.blueprint.redo", enabled: blueprint.canRedo) {
            screen.blueprint.redo()
        }
        Menu {
            Button {
                name = blueprint.suggestedName(among: BlueprintStore.plans(for: session.world), in: language)
                isNaming = true
            } label: {
                Label { Text(verbatim: language.text("Save Blueprint", "儲存藍圖")) } icon: { Image(systemName: "square.and.arrow.down") }
            }
            .disabled(blueprint.plan.isEmpty)
            Button {
                showsKept = true
            } label: {
                Label { Text(verbatim: language.text("Saved Blueprints", "已存的藍圖")) } icon: { Image(systemName: "folder") }
            }
            Button(role: .destructive) {
                isClearing = true
            } label: {
                Label { Text(verbatim: language.text("Clear Blueprint", "清除藍圖")) } icon: { Image(systemName: "trash") }
            }
            .disabled(blueprint.plan.isEmpty)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: language.text("More for this blueprint", "更多藍圖操作")))
        .accessibilityIdentifier("map.blueprint.more")
    }

    private func iconButton(
        _ systemImage: String, _ label: String, identifier: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(enabled ? theme.colors.textPrimary : theme.colors.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier(identifier)
    }

    /// What to tap next.
    private func hint(_ blueprint: BlueprintEditorState, language: DisplayLanguage) -> some View {
        Text(verbatim: blueprint.tool.hint(isUnderWay: blueprint.isUnderWay, in: language))
            .font(.footnote)
            .foregroundStyle(theme.colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("map.blueprint.hint")
    }

    /// Puts the line picked so far on the plan.
    private func finishButton(_ blueprint: BlueprintEditorState, language: DisplayLanguage) -> some View {
        let count = blueprint.stops.count
        return Button {
            screen.blueprint.finishLine(in: session)
        } label: {
            Text(verbatim: language.text("Finish Line · \(count) stations", "完成路線 · \(count) 站"))
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
        }
        .buttonStyle(AlongSelectableButtonStyle(isActive: true))
        .accessibilityIdentifier("map.blueprint.finishLine")
    }

    // MARK: Budget and checks

    private func details(_ blueprint: BlueprintEditorState, budget: BlueprintBudget?, language: DisplayLanguage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let budget, let check = blueprint.lastCheck {
                    self.budget(budget, language: language)
                    Divider()
                    findings(check.findings, language: language)
                } else {
                    Text(verbatim: language.text("Working out the cost…", "正在計算造價…"))
                        .font(.footnote)
                        .foregroundStyle(theme.colors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(detailsHeight, 20), detailsLimit))
    }

    @ViewBuilder
    private func budget(_ budget: BlueprintBudget, language: DisplayLanguage) -> some View {
        ForEach(budget.rows) { row in
            figure(row.part.title(in: language), row.amount.wholeText)
        }
        figure(language.text("Total", "合計"), budget.total.wholeText, weight: .bold)
        figure(language.text("Cash", "現金"), budget.cash.wholeText)
        Label {
            Text(verbatim: budget.fundsText(in: language))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: budget.isAffordable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }
        .font(.footnote.weight(.bold))
        .foregroundStyle(budget.isAffordable ? theme.colors.statusGreen : theme.colors.statusRed)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map.blueprint.funds")
    }

    private func figure(_ label: String, _ amount: String, weight: Font.Weight = .regular) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(verbatim: amount).monospacedDigit()
        }
        .font(.footnote.weight(weight))
        .accessibilityElement(children: .combine)
    }

    /// Each a button that takes the map there.
    @ViewBuilder
    private func findings(_ findings: [BlueprintFinding], language: DisplayLanguage) -> some View {
        if findings.isEmpty {
            Label {
                Text(verbatim: language.text("Everything connects.", "檢查完成，都接得起來。"))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.colors.statusGreen)
            }
            .font(.footnote)
            .accessibilityIdentifier("map.blueprint.connected")
        }
        ForEach(findings) { finding in
            Button {
                if let place = finding.place { session.lookAt(place) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: finding.kind.systemImage)
                        .foregroundStyle(finding.blocks ? theme.colors.statusRed : theme.colors.statusOrange)
                        .accessibilityHidden(true)
                    Text(verbatim: finding.text(in: language))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if finding.place != nil {
                        Image(systemName: "scope")
                            .foregroundStyle(theme.colors.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                .font(.footnote)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(finding.place == nil)
            .accessibilityHint(Text(verbatim: language.text("Shows it on the map.", "在地圖上顯示位置。")))
            .accessibilityIdentifier("map.blueprint.finding")
        }
    }

    private func buildButton(_ blueprint: BlueprintEditorState, language: DisplayLanguage) -> some View {
        Button {
            isConfirming = true
        } label: {
            Label {
                Text(verbatim: language.text("Build All", "全部興建"))
            } icon: {
                Image(systemName: "hammer.fill")
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(AlongSelectableButtonStyle(isActive: blueprint.canBuild(in: session), tone: .gold))
        .disabled(!blueprint.canBuild(in: session))
        .accessibilityIdentifier("map.blueprint.build")
    }
}

// MARK: - Kept plans

/// The plans kept for this map: tap one to draw on, swipe to delete it.
private struct BlueprintListSheet: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen
    @Environment(\.dismiss) private var dismiss
    @State private var kept: [SavedBlueprint] = []
    /// The one tapped while the plan drawn is not kept.
    @State private var replacing: SavedBlueprint?

    var body: some View {
        let language = session.language
        NavigationStack {
            List {
                if kept.isEmpty {
                    Text(verbatim: language.text("Blueprints you save for this map show here.", "在這張地圖存下的藍圖會列在這裡。"))
                        .foregroundStyle(.secondary)
                }
                ForEach(kept) { saved in
                    Button {
                        if screen.blueprint.hasUnsavedChanges { replacing = saved } else { open(saved) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: saved.name).font(.body.weight(.semibold))
                            Text(verbatim: saved.summary(in: language)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            screen.blueprint.delete(saved, in: session)
                            kept = BlueprintStore.plans(for: session.world)
                        } label: {
                            Text(verbatim: language.text("Delete", "刪除"))
                        }
                    }
                    .accessibilityIdentifier("map.blueprint.saved")
                }
            }
            .navigationTitle(Text(verbatim: language.text("Saved Blueprints", "已存的藍圖")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: language.text("Done", "完成")) }
                }
            }
            .alert(
                Text(verbatim: language.text("Replace What You're Drawing?", "要換掉正在畫的藍圖嗎？")),
                isPresented: Binding { replacing != nil } set: { if !$0 { replacing = nil } }, presenting: replacing
            ) { saved in
                Button(role: .cancel) {} label: { Text(verbatim: language.text("Cancel", "取消")) }
                Button(role: .destructive) { open(saved) } label: {
                    Text(verbatim: language.text("Open “\(saved.name)”", "打開「\(saved.name)」"))
                }
            } message: { _ in
                Text(verbatim: language.text("Its unsaved changes will be lost.", "還沒儲存的變更會消失。"))
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { kept = BlueprintStore.plans(for: session.world) }
    }

    private func open(_ saved: SavedBlueprint) {
        screen.blueprint.open(saved)
        dismiss()
    }
}

// MARK: - The drawing

/// The plan over the map: blue dashes with a white edge, stations as white
/// rings, what cannot be built in red, under a light blue wash and frame
/// that say nothing here stands yet.
struct MapBlueprintDrawing: View {
    let session: GameSession
    let camera: PlanCamera
    let viewport: ScreenSize
    @Environment(GameScreenState.self) private var screen

    var body: some View {
        let blueprint = screen.blueprint
        if blueprint.isOn {
            let blocked = blueprint.blockedItems
            ZStack(alignment: .topLeading) {
                Color.blueprintLine.opacity(0.07)
                Rectangle().strokeBorder(Color.blueprintLine, lineWidth: 4)
                track(blueprint.strokes.filter { !blocked.contains($0.id) }, Color.blueprintLine)
                track(blueprint.strokes.filter { blocked.contains($0.id) }, Color.blueprintBlocked)
                ForEach(blueprint.plan.stations) { station in
                    self.station(station, isBlocked: blocked.contains(station.id))
                }
                ForEach(Array(blueprint.stopPlaces.enumerated()), id: \.offset) { index, place in
                    badge(index + 1, at: camera.screenPoint(of: place))
                }
                if let start = blueprint.start {
                    let at = camera.screenPoint(of: start.place)
                    Image(systemName: "flag.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.blueprintPaper)
                        .frame(width: 28, height: 28)
                        .background(Color.blueprintInk, in: Circle())
                        .offset(x: at.x - 14, y: at.y - 36)
                }
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func track(_ strokes: [BlueprintStroke], _ color: Color) -> some View {
        var path = Path()
        for stroke in strokes {
            path.addLines(stroke.points.map { point in
                let at = camera.screenPoint(of: point)
                return CGPoint(x: at.x, y: at.y)
            })
        }
        return ZStack(alignment: .topLeading) {
            path.stroke(Color.blueprintPaper, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            path.stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .butt, lineJoin: .round, dash: [9, 5]))
        }
    }

    private func station(_ station: BlueprintStation, isBlocked: Bool) -> some View {
        let at = camera.screenPoint(of: station.point), color = isBlocked ? Color.blueprintBlocked : Color.blueprintLine
        return HStack(spacing: 4) {
            Circle()
                .fill(Color.blueprintPaper)
                .overlay(Circle().strokeBorder(color, lineWidth: 3))
                .frame(width: 16, height: 16)
            Text(verbatim: station.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.blueprintPaper)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(isBlocked ? Color.blueprintBlocked : Color.blueprintInk, in: Capsule())
        }
        .fixedSize()
        .offset(x: at.x - 8, y: at.y - 10)
    }

    /// The order a station was tapped in, over it.
    private func badge(_ number: Int, at point: ScreenPoint) -> some View {
        Text(verbatim: String(number))
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Color.blueprintInk)
            .frame(width: 24, height: 24)
            .background(Color.blueprintPaper, in: Circle())
            .overlay(Circle().strokeBorder(Color.blueprintInk, lineWidth: 2))
            .offset(x: point.x - 12, y: point.y - 12)
    }
}
