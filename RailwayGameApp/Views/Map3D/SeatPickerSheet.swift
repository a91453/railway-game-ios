import GameCore
import GamePresentation
import SwiftUI

// Decision 2258: picking the window seat the 3D map's window view looks out
// from. Which seats a train has, who sits there and which side has the sea or
// the evening sun is ``Map3DWindowSeatPicker``'s, in GamePresentation.

/// The seat picked, and its sheet.
@MainActor
@Observable
final class Map3DWindowSeats {
    var choice: Map3DWindowSeatChoice?
    var isChoosing = false
    /// From the sheet's coming up until it has gone, so the game's own cards
    /// wait for it (decision 1833).
    fileprivate(set) var isPresented = false

    /// The seat picked in `train`, if it is that train's.
    func seat(in train: TrainID) -> Map3DPassengerWindowSeatSelection? {
        choice?.train == train ? choice?.seat : nil
    }
}

/// Decision 2258: the picker's sheet over the 3D map; gone with the train it
/// is for.
struct SeatPickerSheets: ViewModifier {
    let session: GameSession
    let seats: Map3DWindowSeats

    func body(content: Content) -> some View {
        @Bindable var seats = seats
        content
            .sheet(isPresented: $seats.isChoosing, onDismiss: {
                seats.isPresented = seats.isChoosing
            }) {
                SeatPickerSheet(session: session, seats: seats)
                    .onAppear { seats.isPresented = true }
            }
            .onChange(of: session.followedTrain?.id) { _, _ in seats.isChoosing = false }
            .onChange(of: session.manualDrivePhase == nil) { _, _ in seats.isChoosing = false }
    }
}

/// Decision 2258: the followed train's cars and one car's window seats, as
/// the train runs: its front at the top, its left on the left.
struct SeatPickerSheet: View {
    let session: GameSession
    let seats: Map3DWindowSeats
    /// The car shown; `nil` shows the player's own, or the middle one.
    @State private var car: Int?
    @State private var outlook = Map3DWindowSeatOutlook()
    /// Decision 2583: what a famous train is known for, worked out with it.
    @State private var scenery: Map3DScenicSeatHint?

    /// What ``outlook`` is worked out for: again at each stop, and as the
    /// sun moves on.
    private struct OutlookKey: Hashable {
        let train: TrainID
        let stop: Int
        let halfHour: Int64
    }

    var body: some View {
        let language = session.language, world = session.map3DWorld
        let train = session.followedTrain
        let picker = train.flatMap { Map3DWindowSeatPicker(train: $0, in: world, outlook: outlook) }
        let key = train.flatMap { train in
            picker.map { OutlookKey(train: train.id, stop: $0.consist.stopSequence, halfHour: world.clock.now.minute / 30) }
        }
        NavigationStack {
            ScrollView {
                if let train, let picker {
                    let own = seats.seat(in: train.id).map { picker.consist.fitted($0) }
                    let shown = picker.consist.fitted(.init(carIndex: car ?? picker.firstCar(for: own), bayIndex: 0, side: .left)).carIndex
                    VStack(alignment: .leading, spacing: 16) {
                        if let scenery {
                            SeatPickerScenery(text: scenery.text(in: language))
                        }
                        SeatPickerCars(cars: picker.cars, shown: shown, language: language) { car = $0 }
                        SeatPickerCar(picker: picker, car: shown, own: own, language: language) {
                            seats.choice = .init(train: train.id, seat: $0)
                        }
                        SeatPickerActions(canReset: own != nil, language: language) {
                            seats.choice = .init(train: train.id, seat: picker.recommended(inCar: shown))
                        } reset: {
                            seats.choice = nil
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(Text(verbatim: Map3DWindowSeatPicker.title(in: language)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        seats.isChoosing = false
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("map3D.seats.done")
                }
            }
        }
        .gameSheetDetents()
        // Half of the map shows the view from the seat just picked.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .task(id: key) {
            guard key != nil, let train else { return }
            let water = session.water
            // Looks up routes, so off the main thread; stopped with the sheet.
            let looking = Task.detached(priority: .userInitiated) { () -> (outlook: Map3DWindowSeatOutlook, scenery: Map3DScenicSeatHint?)? in
                guard !Task.isCancelled else { return nil }
                return (Map3DWindowSeatOutlook.ahead(of: train, in: world, water: water), Map3DScenicSeatHint(train: train, in: world))
            }
            let found = await withTaskCancellationHandler {
                await looking.value
            } onCancel: {
                looking.cancel()
            }
            guard !Task.isCancelled, let found else { return }
            outlook = found.outlook
            scenery = found.scenery
        }
    }
}

/// Decision 2583: a famous train's view, and its side.
private struct SeatPickerScenery: View {
    let text: String
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Label {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "binoculars.fill")
                .foregroundStyle(theme.colors.accentTeal)
        }
        .font(.footnote)
        .foregroundStyle(theme.colors.textPrimary)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map3D.seats.scenery")
    }
}

/// The train's cars in a row, the leading one first.
private struct SeatPickerCars: View {
    let cars: [Map3DWindowSeatPicker.Car]
    let shown: Int
    let language: DisplayLanguage
    let show: (Int) -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(cars) { car in
                        if car.isLocomotive {
                            Text(verbatim: Map3DWindowSeatPicker.locomotiveTitle(in: language))
                                .font(.subheadline)
                                .foregroundStyle(theme.colors.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                        } else {
                            button(car.id)
                        }
                    }
                }
            }
            .onAppear { reader.scrollTo(shown, anchor: .center) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.seats.cars")
    }

    private func button(_ car: Int) -> some View {
        Button {
            show(car)
        } label: {
            Text(verbatim: Map3DWindowSeatPicker.carTitle(car, in: language))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(car == shown ? theme.colors.accentTeal : theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(car == shown ? theme.colors.onAccentTeal : theme.colors.textPrimary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(car == shown ? .isSelected : [])
        .accessibilityIdentifier("map3D.seats.car.\(car + 1)")
    }
}

/// One car's window seats: a column at each wall, the aisle between.
private struct SeatPickerCar: View {
    let picker: Map3DWindowSeatPicker
    let car: Int
    let own: Map3DPassengerWindowSeatSelection?
    let language: DisplayLanguage
    let pick: (Map3DPassengerWindowSeatSelection) -> Void
    @Environment(\.alongTheme) private var theme

    /// The aisle, between the two columns.
    private static let aisle: CGFloat = 28

    var body: some View {
        VStack(spacing: 8) {
            Label {
                Text(verbatim: Map3DWindowSeatPicker.frontTitle(in: language))
            } icon: {
                Image(systemName: "arrow.up")
            }
            .font(.footnote)
            .foregroundStyle(theme.colors.textSecondary)
            HStack(alignment: .top, spacing: Self.aisle) {
                side(.left)
                side(.right)
            }
            ForEach(picker.rows(ofCar: car)) { row in
                HStack(spacing: Self.aisle) {
                    seat(row.left)
                    seat(row.right)
                }
            }
        }
        .padding(12)
        .background(theme.colors.surfaceInset, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// A wall's name, and the view from it when there is one.
    private func side(_ side: Map3DWindowSide) -> some View {
        let hint = picker.hint(side)
        return VStack(spacing: 4) {
            Text(verbatim: Map3DWindowSeatPicker.sideTitle(side, in: language))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.colors.textPrimary)
            if let title = Map3DWindowSeatPicker.hintTitle(hint, in: language) {
                HStack(spacing: 4) {
                    if hint != .sunset { Image(systemName: "water.waves") }
                    if hint != .ocean { Image(systemName: "sunset.fill") }
                    Text(verbatim: title)
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.colors.textPrimary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map3D.seats.side.\(side.rawValue)")
    }

    private func seat(_ seat: Map3DWindowSeatPicker.Seat) -> some View {
        let isOwn = seat.selection == own
        let state = isOwn ? Map3DWindowSeatPicker.yoursTitle(in: language)
            : seat.isTaken ? Map3DWindowSeatPicker.takenTitle(in: language) : Map3DWindowSeatPicker.freeTitle(in: language)
        return Button {
            pick(seat.selection)
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: isOwn ? "checkmark.circle.fill" : seat.isTaken ? "person.fill" : "chair.fill")
                    Text(verbatim: seat.code)
                        .fontWeight(.bold)
                        .monospacedDigit()
                }
                .font(.subheadline)
                Text(verbatim: state)
                    .font(.caption)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isOwn ? theme.colors.accentTeal : seat.isTaken ? .clear : theme.colors.surfaceChip,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(isOwn ? theme.colors.onAccentTeal : seat.isTaken ? theme.colors.textSecondary : theme.colors.textPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(SeatPickerSeatStyle())
        .disabled(seat.isTaken && !isOwn)
        .accessibilityLabel(Text(verbatim: seat.summary(in: language)))
        .accessibilityAddTraits(isOwn ? .isSelected : [])
        .accessibilityIdentifier("map3D.seats.seat.\(seat.code)")
    }
}

/// Not the plain style, which fades a taken seat until its words are hard to
/// read (decision 1903).
private struct SeatPickerSeatStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct SeatPickerActions: View {
    let canReset: Bool
    let language: DisplayLanguage
    let recommend: () -> Void
    let reset: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let row = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        row {
            Button(action: recommend) {
                label(Map3DWindowSeatPicker.recommendTitle(in: language))
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("map3D.seats.recommend")
            Button(action: reset) {
                label(Map3DWindowSeatPicker.resetTitle(in: language))
            }
            .buttonStyle(.bordered)
            .disabled(!canReset)
            .accessibilityIdentifier("map3D.seats.reset")
        }
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.subheadline.weight(.bold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 32)
    }
}
