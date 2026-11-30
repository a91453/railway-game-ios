import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// Decision 987 (PHOTO-MODE): the 3D map's photo mode while it is open:
/// view state only (``PhotoTour``, GamePresentation), never the world's.
@MainActor
@Observable
final class Map3DPhotoModeState {
    /// Whether the mode is open: the map's own controls are put away.
    private(set) var isOpen = false
    /// Whether the mode's own buttons show; a tap on the map puts them
    /// away, for a picture of the map alone, and brings them back.
    private(set) var showsControls = true
    /// Which train and station the spots go to next.
    var tour = PhotoTour()
    /// From where the train the mode itself follows is seen
    /// (``PhotoTour/trainViews``); `nil` while it follows none, so a train
    /// the player was already following keeps their own view.
    private(set) var followView: Map3DFollow.View?
    /// What the mode last said (a picture saved, nothing to go to), for a
    /// few seconds.
    private(set) var notice: Notice?
    /// Counts the pictures saved, for the touch that says so.
    private(set) var saved = 0

    /// A line the mode says, with the symbol before it.
    struct Notice: Equatable {
        let id: Int
        let symbol: String
        let text: String
    }

    private var notices = 0

    func open(language: DisplayLanguage) {
        isOpen = true
        showsControls = true
        tour = PhotoTour()
        followView = nil
        say(language.text("Tap the map to hide these buttons, and again to bring them back.", "點一下地圖可以收起這些按鈕，再點一下叫回來。"), symbol: "hand.tap.fill")
    }

    /// Whether the mode itself started the follow it ends as it closes.
    @discardableResult
    func close() -> Bool {
        defer {
            isOpen = false
            followView = nil
            notice = nil
        }
        return followView != nil
    }

    func toggleControls() {
        showsControls.toggle()
    }

    func showControls() {
        showsControls = true
    }

    /// The mode follows a train from `view`, or (`nil`) no longer does.
    func follows(from view: Map3DFollow.View?) {
        followView = view
    }

    func say(_ text: String, symbol: String) {
        notices += 1
        notice = Notice(id: notices, symbol: symbol, text: text)
    }

    func sayNothing(after id: Int) {
        if notice?.id == id { notice = nil }
    }

    func savedPicture(language: DisplayLanguage) {
        saved += 1
        say(language.text("Saved to Photos", "已存到照片"), symbol: "checkmark.circle.fill")
    }
}

/// Decision 987: saves a picture to the Photos app, which asks the player
/// the first time (adding only, never reading their pictures:
/// `NSPhotoLibraryAddUsageDescription`). The system's answer comes back on
/// a thread of its own choosing, so it is taken off the main actor and
/// handed over.
@MainActor
final class Map3DPhotoSaver: NSObject {
    static let shared = Map3DPhotoSaver()

    /// Those waiting for an answer, the oldest first: the system answers
    /// in the order asked.
    private var waiting: [@MainActor (Bool) -> Void] = []

    /// Saves `picture`; `done` hears whether it was saved (not when the
    /// player has not allowed it).
    func save(_ picture: UIImage, done: @escaping @MainActor (Bool) -> Void) {
        waiting.append(done)
        UIImageWriteToSavedPhotosAlbum(picture, self, #selector(Map3DPhotoSaver.image(_:didFinishSavingWithError:contextInfo:)), nil)
    }

    @objc nonisolated private func image(_ image: UIImage, didFinishSavingWithError error: (any Error)?, contextInfo: UnsafeRawPointer?) {
        let saved = error == nil
        Task { @MainActor in self.answer(saved) }
    }

    private func answer(_ saved: Bool) {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst()(saved)
    }
}

extension View {
    /// Decision 987: the view, or with `away` nothing at all: the map's
    /// own controls while the photo mode is open, which a finger, VoiceOver
    /// and a UI test then cannot find (hidden and see-through, as the idle
    /// mode leaves them, a UI test still found them).
    @ViewBuilder
    func putAway(_ away: Bool) -> some View {
        if !away { self }
    }
}

/// Decision 987: the button that opens the photo mode, among the 3D map's
/// own controls; round, as the compass under it.
struct Map3DPhotoModeButton: View {
    let language: DisplayLanguage
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "camera.viewfinder")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: language.text("Photo Mode", "拍照模式")))
        .accessibilityHint(Text(verbatim: language.text("Hides the controls, goes to places worth a picture and saves pictures to Photos.",
                                                        "收起控制項，一鍵到值得拍的地方，照片直接存到「照片」。")))
        .accessibilityIdentifier("map3D.photoMode.open")
    }
}

/// Decision 987: the photo mode's own controls, over the 3D map at its
/// lower edge: what it last said, the three spots, and under them the
/// close button, the shutter and the pause. A tap on the map puts all of
/// it away (``Map3DPhotoModeState/showsControls``).
struct Map3DPhotoBar: View {
    let state: Map3DPhotoModeState
    let session: GameSession
    /// Whether the scene is up, so there is somewhere to go.
    let isReady: Bool
    let savedSpotCount: Int
    let go: (PhotoSpot) -> Void
    let openSpots: () -> Void
    let shoot: () -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let language = session.language
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            if state.showsControls {
                if let notice = state.notice {
                    Map3DPhotoNotice(notice: notice)
                        .transition(.pop(reduceMotion: reduceMotion))
                        .task(id: notice.id) {
                            try? await Task.sleep(for: .seconds(4))
                            if !Task.isCancelled { state.sayNothing(after: notice.id) }
                        }
                }
                VStack(spacing: 10) {
                    ViewThatFits(in: .horizontal) {
                        spots(language: language, named: true)
                        spots(language: language, named: false)
                    }
                    HStack(spacing: 0) {
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .frame(width: 44, height: 44)
                                .glassBackground(in: Circle(), interactive: true)
                        }
                        .accessibilityLabel(Text(verbatim: language.text("Leave Photo Mode", "離開拍照模式")))
                        .accessibilityIdentifier("map3D.photoMode.close")
                        Spacer(minLength: 12)
                        Button(action: shoot) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                                .foregroundStyle(Theme.onPrimary)
                                .frame(width: 64, height: 64)
                                .background(Theme.primary, in: Circle())
                                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 2))
                        }
                        .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 64, height: 64)))
                        .disabled(!isReady)
                        .accessibilityLabel(Text(verbatim: language.text("Take Photo", "拍照")))
                        .accessibilityHint(Text(verbatim: language.text("Saves the 3D view, without the buttons, to Photos.", "把現在的 3D 畫面存到「照片」，不含按鈕。")))
                        .accessibilityIdentifier("map3D.photoMode.shutter")
                        Spacer(minLength: 12)
                        Map3DPhotoPauseButton(session: session)
                    }
                }
                .frame(maxWidth: 420)
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else {
                // Nothing drawn: the way back for VoiceOver, where a tap on
                // the map is not a gesture of its own.
                Button {
                    state.showControls()
                } label: {
                    Color.clear.frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text(verbatim: language.text("Show Photo Buttons", "顯示拍照按鈕")))
                .accessibilityIdentifier("map3D.photoMode.show")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(CGFloat(HUDMargins.edge))
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.showsControls)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.notice?.id)
        .sensoryFeedback(.success, trigger: state.saved)
    }

    /// The spots, each written out: a `ForEach`'s row closure in a
    /// `ViewThatFits` would be measured off the main thread (CRASH101).
    private func spots(language: DisplayLanguage, named: Bool) -> some View {
        HStack(spacing: 8) {
            spotButton(.train, language: language, named: named)
            spotButton(.station, language: language, named: named)
            spotButton(.skyline, language: language, named: named)
            bookmarksButton(language: language, named: named)
        }
    }

    /// Decision 1081 (FUSE-CAMERA-SPOTS): opens saved camera spots directly
    /// from Photo Mode.
    private func bookmarksButton(language: DisplayLanguage, named: Bool) -> some View {
        Button(action: openSpots) {
            Label {
                Text(verbatim: language.text("Spots", "鏡位"))
            } icon: {
                Image(systemName: savedSpotCount > 0 ? "bookmark.fill" : "bookmark")
            }
            .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, named ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .disabled(!isReady)
        .accessibilityLabel(Text(verbatim: language.text("Camera Spots", "景點鏡位")))
        .accessibilityHint(Text(verbatim: language.text("Save and jump back to your favorite viewpoints on this map.",
                                                        "儲存並一鍵跳回這張地圖上收藏的鏡頭視角。")))
        .accessibilityIdentifier("map3D.photoMode.spots")
    }

    private func spotButton(_ spot: PhotoSpot, language: DisplayLanguage, named: Bool) -> some View {
        Button {
            go(spot)
        } label: {
            Label {
                Text(verbatim: spot.text(in: language))
            } icon: {
                Image(systemName: Self.symbol(of: spot))
            }
            .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, named ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .disabled(!isReady)
        .accessibilityLabel(Text(verbatim: spot.text(in: language)))
        .accessibilityHint(Text(verbatim: spot.hint(in: language)))
        .accessibilityIdentifier("map3D.photoMode.spot.\(spot.rawValue)")
    }

    static func symbol(of spot: PhotoSpot) -> String {
        switch spot {
        case .train: "tram.fill"
        case .station: "building.columns.fill"
        case .skyline: "building.2.fill"
        }
    }
}

/// A spot's button with its name, or where the names do not fit (the
/// largest type sizes on a narrow phone) its symbol alone.
private struct Map3DPhotoSpotLabelStyle: LabelStyle {
    let named: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            if named { configuration.title }
        }
    }
}

/// Decision 987: the photo mode's pause, so a train can be held where it
/// looks best; the map's own speeds are put away with the other controls.
private struct Map3DPhotoPauseButton: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        let paused = session.map3DWorld.clock.isPaused
        Button {
            session.togglePause()
        } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: paused ? language.text("Resume", "繼續") : language.text("Pause", "暫停")))
        .accessibilityHint(Text(verbatim: paused ? language.text("Lets the game run again.", "讓遊戲繼續跑。")
                                    : language.text("Holds the trains where they are for the picture.", "讓列車停在原地，方便拍照。")))
        .accessibilityIdentifier("map3D.photoMode.pause")
    }
}

/// Decision 987: what the photo mode last said, in a capsule over its
/// buttons.
private struct Map3DPhotoNotice: View {
    let notice: Map3DPhotoModeState.Notice

    var body: some View {
        Label {
            Text(verbatim: notice.text)
        } icon: {
            Image(systemName: notice.symbol)
        }
        .font(.subheadline.bold())
        .foregroundStyle(Theme.textPrimary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassBackground(in: Capsule())
        .accessibilityIdentifier("map3D.photoMode.notice")
    }
}

// MARK: - Camera Spots (Decision 1081, FUSE-CAMERA-SPOTS)

/// Circular glass button opening the saved camera spots sheet on the 3D or 2D
/// map (decision 1081).
struct CameraSpotsButton: View {
    let count: Int
    let language: DisplayLanguage
    let accessibilityID: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: count > 0 ? "bookmark.fill" : "bookmark")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: language.text("Camera Spots", "景點鏡位")))
        .accessibilityHint(Text(verbatim: language.text("Save and jump back to your favorite viewpoints on this map.",
                                                        "儲存並一鍵跳回這張地圖上收藏的鏡頭視角。")))
        .accessibilityIdentifier(accessibilityID)
    }
}

/// Sheet listing up to 10 saved camera spots for the current map, allowing the
/// player to save the current viewpoint, jump back in one tap, rename or delete
/// bookmarks (decision 1081).
struct CameraSpotsSheet: View {
    let spots: [CameraSpot]
    let suggestedName: String
    let canSaveCurrent: Bool
    let language: DisplayLanguage
    let onSaveCurrent: () -> Void
    let onJump: (CameraSpot) -> Void
    let onRename: (CameraSpot, String) -> Void
    let onDelete: (CameraSpot) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var renamingSpot: CameraSpot?
    @State private var renameDraft = ""

    private var isFull: Bool {
        spots.count >= CameraSpotStore.maximumSpots
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onSaveCurrent()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bookmark.badge.plus")
                                .font(.title3)
                                .foregroundStyle(isFull || !canSaveCurrent ? Theme.textSecondary : Theme.primary)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: language.text("Save Current View", "儲存目前鏡位"))
                                    .font(.headline)
                                    .foregroundStyle(isFull || !canSaveCurrent ? Theme.textSecondary : Theme.textPrimary)
                                Text(verbatim: suggestedName)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text(verbatim: "\(spots.count)/\(CameraSpotStore.maximumSpots)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(isFull || !canSaveCurrent)
                    .accessibilityIdentifier("cameraSpots.saveCurrent")
                } footer: {
                    if isFull {
                        Text(verbatim: language.text(
                            "Up to 10 spots per map. Delete one to save a new view.",
                            "每張地圖最多儲存 10 個鏡位，刪除舊書籤後可再新增。"
                        ))
                    }
                }

                Section {
                    if spots.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bookmark")
                                .font(.title2)
                                .foregroundStyle(Theme.textSecondary)
                            Text(verbatim: language.text("No Saved Spots Yet", "尚未儲存景點鏡位"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(verbatim: language.text(
                                "Move the camera to a view you like and tap Save Current View.",
                                "將鏡頭移到喜歡的構圖，點「儲存目前鏡位」即可一鍵跳回。"
                            ))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    } else {
                        ForEach(spots) { spot in
                            HStack(spacing: 10) {
                                Button {
                                    onJump(spot)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: spot.savedIn3D ? "camera.viewfinder" : "map")
                                            .font(.body)
                                            .foregroundStyle(Theme.primary)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: spot.name)
                                                .font(.body.weight(.medium))
                                                .foregroundStyle(Theme.textPrimary)
                                                .lineLimit(1)
                                            Text(verbatim: spot.summaryText(in: language))
                                                .font(.caption)
                                                .foregroundStyle(Theme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(Text(verbatim: language.text("Jumps the camera to this viewpoint.", "將鏡頭跳轉到這個視角。")))
                                .accessibilityIdentifier("cameraSpots.jump.\(spot.id.uuidString)")

                                Button {
                                    renameDraft = spot.name
                                    renamingSpot = spot
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.subheadline)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text(verbatim: language.text("Rename", "重新命名")))

                                Button(role: .destructive) {
                                    onDelete(spot)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text(verbatim: language.text("Delete", "刪除")))
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    onDelete(spot)
                                } label: {
                                    Label {
                                        Text(verbatim: language.text("Delete", "刪除"))
                                    } icon: {
                                        Image(systemName: "trash")
                                    }
                                }
                                Button {
                                    renameDraft = spot.name
                                    renamingSpot = spot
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
                    }
                } header: {
                    Text(verbatim: language.text("Saved Spots", "已儲存的鏡位"))
                }
            }
            .navigationTitle(Text(verbatim: language.text("Camera Spots", "景點鏡位")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("cameraSpots.done")
                }
            }
            .alert(
                Text(verbatim: language.text("Rename Spot", "重新命名鏡位")),
                isPresented: Binding(
                    get: { renamingSpot != nil },
                    set: { if !$0 { renamingSpot = nil } }
                ),
                presenting: renamingSpot
            ) { spot in
                TextField(
                    language.text("Spot name", "鏡位名稱"),
                    text: $renameDraft
                )
                Button(role: .cancel) {
                    renamingSpot = nil
                } label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
                Button {
                    onRename(spot, renameDraft)
                    renamingSpot = nil
                } label: {
                    Text(verbatim: language.text("Save", "儲存"))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
