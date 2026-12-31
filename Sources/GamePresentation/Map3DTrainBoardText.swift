import Foundation

// Decision 2368: what a train's lit destination sign shows, dot by dot.
//
// The letters are the platform name boards' (``Map3DBoardGlyphs``, decision
// 882), already on 16 cells a side: one cell is one lamp of the sign. This
// file is the numbers alone, and Android's `Map3DTrainBoardEngine.kt` is the
// same line by line; change both together (`train_board_ios.txt` compares
// them). ``Map3DTrainBoardDrawing`` puts the signs together for the map.

/// One sign's text as dots, 255 lit and 0 not.
public enum Map3DTrainBoardText {
    /// The dots a sign's picture holds, across and down.
    public static let columns = 256
    public static let rows = Map3DBoardGlyphs.grid
    /// Between the end of a text that runs along the sign and its start
    /// coming round again, in dots.
    public static let gap = 48
    /// A text that runs along stands still this long first, in seconds,
    /// then goes this many dots a second.
    public static let hold = 1.0
    public static let dotsPerSecond = 40.0

    /// `text`'s width in dots; a character with no glyph takes none.
    public static func width(of text: String) -> Int { Map3DBoardGlyphs.layout(text).width }

    /// Whether a text `width` dots wide runs along the sign, being wider
    /// than its picture.
    public static func runs(width: Int) -> Bool { width > columns }

    /// How far a text `width` dots wide has run along `seconds` after it
    /// came up, in whole dots; 0 for one that fits, and with Reduce Motion.
    public static func offset(width: Int, seconds: Double, reduceMotion: Bool = false) -> Int {
        guard runs(width: width), !reduceMotion, seconds.isFinite, seconds > hold else { return 0 }
        let round = Double(width + gap)
        // Once round, then still again for the hold.
        let since = seconds.truncatingRemainder(dividingBy: hold + round / dotsPerSecond)
        return since <= hold ? 0 : min(Int(((since - hold) * dotsPerSecond).rounded(.down)), width + gap - 1)
    }

    /// How long a text `width` dots wide takes to be read once: `least`,
    /// or once round for one that runs along.
    public static func showing(width: Int, least: Double, reduceMotion: Bool = false) -> Double {
        guard runs(width: width), !reduceMotion else { return least }
        return max(least, hold + Double(width + gap) / dotsPerSecond)
    }

    /// `text` as ``columns`` × ``rows`` bytes, row by row from the top left:
    /// in the middle when it fits, or `offset` dots along its run.
    public static func bitmap(_ text: String, offset: Int = 0) -> [UInt8] {
        var dots = [UInt8](repeating: 0, count: columns * rows)
        let line = Map3DBoardGlyphs.layout(text)
        func draw(from left: Int) {
            for r in line.rectangles {
                let first = max(0, left + r.x), end = min(columns, left + r.x + r.width)
                guard first < end else { continue }
                for y in max(0, r.y)..<max(0, min(rows, r.y + r.height)) {
                    for x in first..<end { dots[y * columns + x] = 255 }
                }
            }
        }
        if runs(width: line.width) {
            let round = line.width + gap, along = ((offset % round) + round) % round
            draw(from: -along)
            draw(from: round - along)
        } else {
            draw(from: (columns - line.width) / 2)
        }
        return dots
    }

    /// The dots of the picture a sign `width` by `height` metres shows, from
    /// `first`, `count` across: as many as keep a dot square, or all of the
    /// text's (set narrower) when it is longer; always round the middle, where
    /// ``bitmap(_:offset:)`` puts it.
    public static func shown(textWidth: Int, width: Float, height: Float) -> (first: Int, count: Int) {
        guard width > 0, height > 0, width.isFinite, height.isFinite else { return (0, columns) }
        let square = Int((min(width / height, Float(columns)) * Float(rows)).rounded(.down))
        var count = min(columns, max(square, textWidth, 1))
        // An even share each side of the middle, not cutting a dot.
        if (columns - count) % 2 != 0 { count = min(columns, count + 1) }
        return ((columns - count) / 2, count)
    }

    /// The share of `count` columns' dots that are lit, 0 to 1: how bright
    /// the sign is as one plain face from farther off.
    public static func litShare(_ bitmap: [UInt8], count: Int = columns) -> Double {
        guard count > 0 else { return 0 }
        return min(1, Double(bitmap.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }) / Double(count * rows))
    }
}

/// Which text is where on the one picture (``width`` × ``height``, a byte a
/// dot) that all the signs' dots are read from: 128 places, the text unseen
/// longest giving up its place to a new one.
public struct Map3DTrainBoardSlots: Sendable {
    /// The picture's size, in dots.
    public static let width = 1024
    public static let height = 512
    static let across = width / Map3DTrainBoardText.columns
    public static let count = across * (height / Map3DTrainBoardText.rows)

    /// Where a text was put.
    public struct Place: Equatable, Sendable {
        public let slot: Int
        /// Whether its dots have to be written: the text is new here, or has
        /// run along since.
        public let isStale: Bool
        /// The text that gave up its place.
        public let evicted: String?
        /// The top left of its dots on the picture.
        public var x: Int { slot % Map3DTrainBoardSlots.across * Map3DTrainBoardText.columns }
        public var y: Int { slot / Map3DTrainBoardSlots.across * Map3DTrainBoardText.rows }
    }

    private struct Entry {
        var text: String
        var offset: Int
        var used: Int
    }

    private var entries: [Entry] = []
    private var slots: [String: Int] = [:]
    private var clock = 0

    public init() {}

    /// The texts held, by place.
    public var texts: [String] { entries.map(\.text) }

    /// `text`'s place, `offset` dots along, now the one seen last.
    public mutating func place(_ text: String, offset: Int = 0) -> Place {
        clock += 1
        if let slot = slots[text] {
            let isStale = entries[slot].offset != offset
            entries[slot].offset = offset
            entries[slot].used = clock
            return Place(slot: slot, isStale: isStale, evicted: nil)
        }
        let entry = Entry(text: text, offset: offset, used: clock)
        guard entries.count >= Self.count, let oldest = entries.indices.min(by: { entries[$0].used < entries[$1].used }) else {
            entries.append(entry)
            slots[text] = entries.count - 1
            return Place(slot: entries.count - 1, isStale: true, evicted: nil)
        }
        let evicted = entries[oldest].text
        slots[evicted] = nil
        slots[text] = oldest
        entries[oldest] = entry
        return Place(slot: oldest, isStale: true, evicted: evicted)
    }
}
