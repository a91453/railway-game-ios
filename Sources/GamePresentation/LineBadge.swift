import Foundation
import GameCore

/// A line's badge (ARCHITECTURE decision 216): its code, such as the Taipei
/// Metro's BL or R, on a white tag beside a patch of the line's colour, so
/// that lines tell themselves apart by text and not by colour alone
/// (decision 205's rule for the marks near the lines, taken to the lines
/// themselves).
///
/// A line has the code the player gave it (``ServiceLine/code``), or else
/// the app's own: the letters of its colour's name (``automaticCode(rgb:)``,
/// as the Taipei Metro names its lines BL, R, G, O, BR and Y), with a number
/// after it for the second line of that colour and on (R, R2, R3), so that
/// no two lines share a code unless the player gives them one. Taiwan High
/// Speed Rail's is its own (``taiwanHighSpeedCode``).
public enum LineBadge {
    /// Decision 1903: the code of Taiwan High Speed Rail, told by its
    /// operator's colour on a high-speed line: "THSR" is longer than a badge
    /// holds (``LineCode/maximumLength``). A second such line, and one the
    /// player coloured otherwise, has its colour's letters as any line.
    static let taiwanHighSpeedCode = "HSR"
    static let taiwanHighSpeedColor = 0xDB5009

    /// The code of each line of `lines`: its own, or the app's from its
    /// colour (`automaticColors` for a line with none, keyed by line), each
    /// automatic code the first of `letters`, `letters2`, `letters3`… that
    /// no line before it in `lines`' order (the lines' IDs, as the world
    /// keeps them) has and no line's own code is.
    public static func codes(
        for lines: [ServiceLine], automaticColor: (LineID) -> Int = automaticColor(of:)
    ) -> [LineID: String] {
        var taken = Set(lines.compactMap { $0.code?.text })
        var codes: [LineID: String] = [:]
        for line in lines {
            if let code = line.code {
                codes[line.id] = code.text
                continue
            }
            if line.color?.rgb == taiwanHighSpeedColor, line.isHighSpeed, taken.insert(taiwanHighSpeedCode).inserted {
                codes[line.id] = taiwanHighSpeedCode
                continue
            }
            let letters = automaticCode(rgb: line.color?.rgb ?? automaticColor(line.id))
            var code = letters
            var number = 2
            while taken.contains(code) {
                code = "\(letters)\(number)"
                number += 1
            }
            taken.insert(code)
            codes[line.id] = code
        }
        return codes
    }

    /// The app's own colour of a line the player gave none, the lines
    /// panel's pick from its ID (the app's `Palette.lineColor`): blue,
    /// green, amber, purple, cyan and red, as it draws them on a light map.
    public static func automaticColor(of id: LineID) -> Int {
        automaticColors[abs(Int(id.rawValue)) % automaticColors.count]
    }

    /// `Palette`'s `metroBlue`, `metroGreen`, `metroAmber`, `metroPurple`,
    /// `metroCyan` and `metroRed` in their light form.
    public static let automaticColors = [0x1273E0, 0x219E5C, 0xE08514, 0x7A47D1, 0x0D99B8, 0xD93D3D]

    /// The letters of a colour's name: the Taipei Metro's for the colours
    /// it has (BL blue, R red, G green, O orange, BR brown, Y yellow), the
    /// English name's for the rest (PK pink, P purple, LB light blue, LG
    /// light green, T teal, IN indigo, GY grey, W white). Each of
    /// ``LineColor/presets`` and ``automaticColors`` has its own entry; any
    /// other colour is named by its hue (``hueCode(rgb:)``).
    public static func automaticCode(rgb: Int) -> String {
        namedCodes[rgb] ?? hueCode(rgb: rgb)
    }

    /// Whether a white mark on `rgb` would be hard to see (under 3:1,
    /// WCAG's least for a graphic), so it is drawn in navy: yellow, white,
    /// light green, cyan, sky blue. The lines panel's trains on their line.
    public static func wantsDarkMark(on rgb: Int) -> Bool {
        func channel(_ shift: Int) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        return 1.05 / (luminance + 0.05) < 3
    }

    static let namedCodes: [Int: String] = [
        // LineColor.presets, in order.
        0xF5F5F5: "W", 0xEF5350: "R", 0xFF7043: "O", 0xFFD54F: "Y", 0xAED581: "LG",
        0x66BB6A: "G", 0x26A69A: "T", 0x4DD0E1: "LB", 0x42A5F5: "BL", 0x5C6BC0: "IN",
        0xAB47BC: "P", 0xEC407A: "PK", 0xFF80AB: "PK", 0xA1887F: "BR", 0x78909C: "GY",
        0xFFCC02: "Y", 0xFF6E40: "O", 0x00E5FF: "LB", 0x69F0AE: "LG", 0xEEFF41: "LG",
        // automaticColors.
        0x1273E0: "BL", 0x219E5C: "G", 0xE08514: "O", 0x7A47D1: "P", 0x0D99B8: "LB", 0xD93D3D: "R",
    ]

    /// A colour's letters from its hue, lightness and saturation (HSL):
    /// W, GY or K when it has little colour; else R, O (BR when dark), Y,
    /// G, T, LB, BL, P or PK by hue (the Taipei Metro's blue, hue 205, is BL).
    /// Decision 1903: dark is told by the brightest channel too, as a deep
    /// orange (Taiwan High Speed Rail's) is no brown.
    static func hueCode(rgb: Int) -> String {
        let r = Double((rgb >> 16) & 0xFF) / 255, g = Double((rgb >> 8) & 0xFF) / 255, b = Double(rgb & 0xFF) / 255
        let high = max(r, g, b), low = min(r, g, b)
        let lightness = (high + low) / 2
        let chroma = high - low
        guard chroma > 0.12 else { return lightness > 0.85 ? "W" : lightness < 0.2 ? "K" : "GY" }
        var hue: Double
        if high == r {
            hue = (g - b) / chroma
        } else if high == g {
            hue = (b - r) / chroma + 2
        } else {
            hue = (r - g) / chroma + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        switch hue {
        case ..<15: return "R"
        case ..<45: return lightness < 0.45 && high < 0.8 ? "BR" : "O"
        case ..<70: return "Y"
        case ..<160: return "G"
        case ..<185: return "T"
        case ..<200: return "LB"
        case ..<255: return "BL"
        case ..<300: return "P"
        case ..<345: return "PK"
        default: return "R"
        }
    }

    /// The code `text` is, read leniently as a player types it: spaces
    /// dropped, small letters as capitals, and full-width letters and
    /// digits (as a Chinese keyboard gives them) as the plain ones. `nil`
    /// when what is left is no ``LineCode``.
    public static func code(from text: String) -> LineCode? {
        var plain = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x20, 0x09, 0x3000: continue
            case 0x61...0x7A: plain.unicodeScalars.append(Unicode.Scalar(scalar.value - 0x20)!)
            case 0xFF21...0xFF3A, 0xFF10...0xFF19: plain.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0xFF41...0xFF5A: plain.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0 - 0x20)!)
            default: plain.unicodeScalars.append(scalar)
            }
        }
        return LineCode(plain)
    }

    /// Whether `text` is only spaces: the player asks for the app's own
    /// code again.
    public static func isBlank(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { [0x20, 0x09, 0x3000].contains($0.value) }
    }
}

/// The colours lines are drawn in (decision 216): the player's own, or, for
/// a player who tells some colours apart poorly, a palette whose colours
/// stay apart under each kind of colour blindness.
public enum LinePalette: String, CaseIterable, Sendable {
    /// Each line in the colour the player chose, or the app's pick.
    case standard
    /// Each line in the colour-blind-safe palette's colour nearest its own
    /// (``safeColor(for:)``). Only how the app draws it: the save keeps the
    /// player's colour, and turning this off brings it back.
    case colourBlindSafe

    /// The setting's key on the device (`@AppStorage`).
    public static let key = "linePalette"

    /// Masataka Okabe and Kei Ito's seven colours (*Color Universal Design*,
    /// 2002: orange, sky blue, bluish green, yellow, blue, vermillion,
    /// reddish purple; their black is the map's ink, so left out) and Paul
    /// Tol's pale grey (`#BBBBBB`, his "bright" scheme). Every pair stays
    /// apart under protanopia, deuteranopia and tritanopia (Machado 2009
    /// at full severity): CIEDE2000 10.9 at the least
    /// (`docs/UI_THEME.md`).
    public static let safeColors = [0xE69F00, 0x56B4E9, 0x009E73, 0xF0E442, 0x0072B2, 0xD55E00, 0xCC79A7, 0xBBBBBB]

    /// The safe colour a line of colour `rgb` is drawn in: chosen for each
    /// of ``LineColor/presets`` and ``LineBadge/automaticColors`` by its
    /// family (reds to vermillion, oranges to orange, yellows to yellow,
    /// greens to bluish green, light blues to sky blue, deep blues to
    /// blue, purples and pinks to reddish purple, white, grey and brown to
    /// grey), so the app's six own colours stay six; any other colour by
    /// its letters (``LineBadge/automaticCode(rgb:)``).
    public static func safeColor(for rgb: Int) -> Int {
        switch LineBadge.automaticCode(rgb: rgb) {
        case "R": 0xD55E00
        case "O": 0xE69F00
        case "Y": 0xF0E442
        case "G", "LG", "T": 0x009E73
        case "LB": 0x56B4E9
        case "BL": rgb == 0x42A5F5 ? 0x56B4E9 : 0x0072B2
        case "IN": 0x0072B2
        case "P", "PK": 0xCC79A7
        default: 0xBBBBBB
        }
    }

    /// The colour a line of colour `rgb` is drawn in with this palette.
    public func color(for rgb: Int) -> Int {
        switch self {
        case .standard: rgb
        case .colourBlindSafe: Self.safeColor(for: rgb)
        }
    }
}

// MARK: - Decision 1706: no two lines of one map in one safe colour

extension LinePalette {
    /// The light map's track colour (the app's `Palette.track`), which a
    /// line drawn over it is told apart from (``needsTrackContrastOutline(rgb:against:)``).
    public static let lightTrackRGB = 0x10917F

    /// The palette the map draws in: the colour-blind-safe one when the
    /// system's Differentiate Without Colour is on, whatever the player
    /// chose in the app, else the player's.
    public func effective(differentiateWithoutColor: Bool) -> LinePalette {
        differentiateWithoutColor ? .colourBlindSafe : self
    }

    /// The colour each of `lines` (in this order) is drawn in on one map.
    /// ``standard``: each line's own. ``colourBlindSafe``: each line in turn
    /// its nearest safe colour (``safeColor(for:)``) when no line before it
    /// has it, else the one no line before it has that is nearest its own
    /// (CIEDE2000), so up to eight lines are eight colours (Kaohsiung's red
    /// line and the Western Line's south, both vermillion before); past
    /// eight, the safe colour fewest lines have, the nearest of those. The
    /// same lines in the same order always give the same colours, and a line
    /// more at the end changes none (decision 2452).
    public func distinctSafeColors(for lines: [(id: String, rgb: Int)]) -> [Int] {
        switch self {
        case .standard: lines.map(\.rgb)
        case .colourBlindSafe: Self.allocateSafeColors(lines.map(\.rgb))
        }
    }

    /// ``distinctSafeColors(for:)`` of plain colours, in order.
    public func distinctSafeColors(for rgbs: [Int]) -> [Int] {
        distinctSafeColors(for: rgbs.enumerated().map { (id: String($0.offset), rgb: $0.element) })
    }

    /// The colour each of `lines` is drawn in on one map, keyed by line:
    /// its own colour, or the app's pick from its ID (``LineBadge/automaticColor(of:)``),
    /// through ``distinctSafeColors(for:)`` in the lines' order.
    ///
    /// Decision 1751: the lines are taken by ID, whatever order they come
    /// in, so a list in another order gives each line the same colour.
    public func distinctSafeColors(
        for lines: [ServiceLine], automaticColor: (LineID) -> Int = LineBadge.automaticColor(of:)
    ) -> [LineID: Int] {
        var own: [LineID: Int] = [:]
        for line in lines where own[line.id] == nil { own[line.id] = line.color?.rgb ?? automaticColor(line.id) }
        return distinctSafeColors(byLine: own)
    }

    /// Decision 1751: ``distinctSafeColors(for:)`` of each line's own
    /// colour, keyed by line, taken in the order of the lines' IDs.
    public func distinctSafeColors(byLine own: [LineID: Int]) -> [LineID: Int] {
        let ordered = own.sorted { $0.key < $1.key }
        let colours = distinctSafeColors(for: ordered.map(\.value))
        return Dictionary(uniqueKeysWithValues: zip(ordered.map(\.key), colours))
    }

    /// Decision 2452: `keeping` has the safe colour a line already has, by
    /// place, which stays its own; the others are given theirs one after
    /// another, so a line added after them changes none before it.
    static func allocateSafeColors(_ rgbs: [Int], keeping: [Int?] = []) -> [Int] {
        var assigned = keeping.isEmpty ? [Int?](repeating: nil, count: rgbs.count) : keeping
        var uses = [Int: Int]()
        for case let colour? in assigned { uses[colour, default: 0] += 1 }
        for (index, rgb) in rgbs.enumerated() where assigned[index] == nil {
            var best = safeColor(for: rgb)
            if uses[best, default: 0] > 0 {
                // The nearest of the colours fewest lines have.
                let fewest = safeColors.map { uses[$0, default: 0] }.min() ?? 0
                var bestDistance = Double.infinity
                for candidate in safeColors where uses[candidate, default: 0] == fewest {
                    let distance = ciede2000(rgbA: rgb, rgbB: candidate)
                    if distance < bestDistance {
                        best = candidate
                        bestDistance = distance
                    }
                }
            }
            assigned[index] = best
            uses[best, default: 0] += 1
        }
        return assigned.map { $0 ?? safeColors[0] }
    }

    /// Whether a line of colour `rgb` is hard to tell from the track under
    /// it, `trackRGB`: CIEDE2000 under 10 (the Southlink Line's teal and
    /// the Keihan Main Line's green on the light map's teal track), so the
    /// map draws a dark edge round it.
    public static func needsTrackContrastOutline(rgb: Int, against trackRGB: Int = lightTrackRGB) -> Bool {
        ciede2000(rgbA: rgb, rgbB: trackRGB) < 10
    }

    /// The CIEDE2000 colour difference (Sharma, Wu and Dalal 2005) of two
    /// sRGB colours, through CIELAB with the D65 white.
    public static func ciede2000(rgbA: Int, rgbB: Int) -> Double {
        let (l1, a1, b1) = lab(rgbA), (l2, a2, b2) = lab(rgbB)
        let c1 = (a1 * a1 + b1 * b1).squareRoot(), c2 = (a2 * a2 + b2 * b2).squareRoot()
        let meanC = (c1 + c2) / 2
        let meanC7 = pow(meanC, 7)
        let g = 0.5 * (1 - (meanC7 / (meanC7 + pow(25, 7))).squareRoot())
        let a1p = (1 + g) * a1, a2p = (1 + g) * a2
        let c1p = (a1p * a1p + b1 * b1).squareRoot(), c2p = (a2p * a2p + b2 * b2).squareRoot()
        func hue(_ b: Double, _ a: Double) -> Double {
            guard a != 0 || b != 0 else { return 0 }
            let h = atan2(b, a) * 180 / .pi
            return h < 0 ? h + 360 : h
        }
        let h1 = hue(b1, a1p), h2 = hue(b2, a2p)
        let deltaL = l2 - l1, deltaC = c2p - c1p
        var deltaH = 0.0
        if c1p * c2p != 0 {
            deltaH = h2 - h1
            if deltaH > 180 { deltaH -= 360 } else if deltaH < -180 { deltaH += 360 }
        }
        let deltaBigH = 2 * (c1p * c2p).squareRoot() * sin(deltaH * .pi / 360)
        let meanL = (l1 + l2) / 2, meanCp = (c1p + c2p) / 2
        let meanH: Double
        if c1p * c2p == 0 {
            meanH = h1 + h2
        } else if abs(h1 - h2) <= 180 {
            meanH = (h1 + h2) / 2
        } else {
            meanH = h1 + h2 < 360 ? (h1 + h2 + 360) / 2 : (h1 + h2 - 360) / 2
        }
        func cosDegrees(_ x: Double) -> Double { cos(x * .pi / 180) }
        let t = 1 - 0.17 * cosDegrees(meanH - 30) + 0.24 * cosDegrees(2 * meanH)
            + 0.32 * cosDegrees(3 * meanH + 6) - 0.20 * cosDegrees(4 * meanH - 63)
        let deltaTheta = 30 * exp(-pow((meanH - 275) / 25, 2))
        let meanCp7 = pow(meanCp, 7)
        let rc = 2 * (meanCp7 / (meanCp7 + pow(25, 7))).squareRoot()
        let lightness = pow(meanL - 50, 2)
        let sl = 1 + 0.015 * lightness / (20 + lightness).squareRoot()
        let sc = 1 + 0.045 * meanCp
        let sh = 1 + 0.015 * meanCp * t
        let rt = -sin(2 * deltaTheta * .pi / 180) * rc
        let l = deltaL / sl, c = deltaC / sc, h = deltaBigH / sh
        return (l * l + c * c + h * h + rt * c * h).squareRoot()
    }

    /// CIELAB (D65) of an sRGB colour 0xRRGGBB.
    static func lab(_ rgb: Int) -> (Double, Double, Double) {
        func linear(_ shift: Int) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(16), g = linear(8), b = linear(0)
        let x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
        let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
        let z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b
        func f(_ t: Double) -> Double {
            t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116
        }
        let fx = f(x / 0.95047), fy = f(y), fz = f(z / 1.08883)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }
}

// MARK: - Decision 1751: a dark edge for lines faint on the light map

extension LineBadge {
    /// The light map's ground (the app's `Palette.land` in light mode).
    public static let lightLandRGB = 0xECEEF6

    /// WCAG 2's relative luminance of an sRGB colour 0xRRGGBB, 0 (black)
    /// to 1 (white).
    public static func relativeLuminance(rgb: Int) -> Double {
        func linear(_ shift: Int) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }

    /// WCAG 2's contrast ratio of two sRGB colours, 1 to 21, the same
    /// either way round.
    public static func contrastRatio(_ a: Int, _ b: Int) -> Double {
        let la = relativeLuminance(rgb: a), lb = relativeLuminance(rgb: b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Whether a line of colour `rgb` needs a dark edge on the light map:
    /// under 3 : 1 against its ground (WCAG 1.4.11's least for a shape
    /// that carries meaning: yellows, oranges, light greens), or hard to
    /// tell from its teal track (``LinePalette/needsTrackContrastOutline(rgb:against:)``).
    /// Deep reds, blues and purples stand out alone and get none.
    public static func needsLightMapContrastCasing(rgb: Int) -> Bool {
        contrastRatio(rgb, lightLandRGB) < 3 || LinePalette.needsTrackContrastOutline(rgb: rgb)
    }
}
