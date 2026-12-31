// Decision 2501: the strips laid along a line, moved here as they were from
// `Map3DGeometry.swift`: they take the trains' and the track's own types
// (``Map3DSpeedSense/TrackBeat``, ``Map3DRibbonLean``, ``Map3DTrains``), which
// the geometry every model is built on does not know.

extension Map3DMesh {
    /// A strip `width` wide following `line` at its heights plus `lift`,
    /// facing up: ballast, a rail, a deck. Its sides along the line hang
    /// `depth` down when `depth` is more than 0. Decision 231: the top
    /// painted with `topPaint` along the line, the middle of its width
    /// at the middle of the layer (so a 3.4 m bed shows the middle of the
    /// ballast's 5 m), and the sides with `sidePaint`.
    /// Decision 792's sequel: `widths` and `offsets`, one for each point
    /// of `line`, in place of `width` and `offset` where they are given (an
    /// island between two tracks that run apart on a curve).
    /// Height plan, phase 3: `drops`, how far each side hangs at each
    /// point of `line` in place of `depth` (a platform's walls, down to
    /// the ground under each edge); the side's paint stays where `depth`
    /// alone would put it and runs on below.
    /// Decision 1966: `beat`, what repeats along an unpainted top
    /// (``Map3DSpeedSense/TrackBeat/mark``), for the shader to draw.
    public mutating func addRibbon(
        along line: [Map3DPoint], width: Float, offset: Float = 0, lift: Float = 0, depth: Float = 0, top: UInt32, side: UInt32? = nil,
        topPaint: Map3DPaint? = nil, sidePaint: Map3DPaint? = nil, widths: [Float]? = nil, offsets: [Float]? = nil,
        drops: (left: [Float], right: [Float])? = nil, beat: Map3DSpeedSense.TrackBeat? = nil
    ) {
        addRibbon(along: line, width: width, offset: offset, lift: lift, depth: depth, top: top, side: side, topPaint: topPaint,
                  sidePaint: sidePaint, widths: widths, offsets: offsets, drops: drops, beat: beat, lean: nil)
    }

    /// Decision 2349: the same along track that leans (`lean`, one pose for
    /// each point of `line`; it takes no `drops`); level without.
    mutating func addRibbon(
        along line: [Map3DPoint], width: Float, offset: Float = 0, lift: Float = 0, depth: Float = 0, top: UInt32, side: UInt32? = nil,
        topPaint: Map3DPaint? = nil, sidePaint: Map3DPaint? = nil, widths: [Float]? = nil, offsets: [Float]? = nil,
        drops: (left: [Float], right: [Float])? = nil, beat: Map3DSpeedSense.TrackBeat? = nil, lean: Map3DRibbonLean?
    ) {
        guard line.count > 1 else { return }
        let across = Self.acrossDirections(line)
        let halves = widths.map { $0.map { $0 / 2 } } ?? Array(repeating: width / 2, count: line.count)
        let shifts = offsets ?? Array(repeating: offset, count: line.count)
        precondition(halves.count == line.count && shifts.count == line.count)
        precondition(drops.map { $0.left.count == line.count && $0.right.count == line.count } ?? true)
        var left = line.indices.map { line[$0] + across[$0] * (shifts[$0] - halves[$0]) + Map3DPoint(0, lift, 0) }
        var right = line.indices.map { line[$0] + across[$0] * (shifts[$0] + halves[$0]) + Map3DPoint(0, lift, 0) }
        // Decision 2349: the foot of each side, where the track leans.
        var feet: (left: [Map3DPoint], right: [Map3DPoint])?
        if let lean {
            precondition(lean.poses.count == line.count && drops == nil)
            var leftFeet = left.map { $0 + Map3DPoint(0, -depth, 0) }, rightFeet = right.map { $0 + Map3DPoint(0, -depth, 0) }
            for index in line.indices where lean.poses[index].rollRadians != 0 {
                let corners = lean.corners(at: index, from: shifts[index] - halves[index], to: shifts[index] + halves[index], lift: lift, depth: depth)
                    .map { line[index] + across[index] * Float($0.lateral) + Map3DPoint(0, Float($0.height), 0) }
                (left[index], right[index], leftFeet[index], rightFeet[index]) = (corners[0], corners[1], corners[2], corners[3])
            }
            feet = (leftFeet, rightFeet)
        }
        // How far along the line each point is, in metres.
        var travelled: [Float] = [0]
        for index in 1..<line.count {
            let step = line[index] - line[index - 1]
            travelled.append(travelled[index - 1] + Map3DPoint(step.x, 0, step.z).length)
        }
        if let lean { travelled = lean.metres }
        func repeats(_ paint: Map3DPaint) -> (across: Float, along: Float) {
            switch paint.fit {
            case let .tile(width, height): (width, height)
            case let .bays(bay, _): (bay, bay)
            }
        }
        let topLayer = topPaint.map { $0.layer }, sideLayer = sidePaint.map { $0.layer }
        for index in 0..<(line.count - 1) {
            let half = halves[index]
            let corners = [left[index], right[index], right[index + 1], left[index + 1]]
            if let normal = Self.normal(of: corners) {
                var texture: [(u: Float, v: Float)]?
                if let topPaint {
                    let size = repeats(topPaint)
                    let low = 0.5 - half / size.across, high = 0.5 + half / size.across
                    let start = travelled[index] / size.along, end = travelled[index + 1] / size.along
                    texture = [(low, start), (high, start), (high, end), (low, end)]
                } else if let beat {
                    let start = travelled[index], end = travelled[index + 1]
                    texture = [(beat.mark, start), (beat.mark, start), (beat.mark, end), (beat.mark, end)]
                }
                addQuad(corners, normal: normal, color: top, layer: topLayer, texture: texture)
            }
            if depth > 0, let side {
                // How far each side hangs at this segment's start and end.
                let leftDrop = drops.map { ($0.left[index], $0.left[index + 1]) } ?? (depth, depth)
                let rightDrop = drops.map { ($0.right[index], $0.right[index + 1]) } ?? (depth, depth)
                var rightTexture: [(u: Float, v: Float)]?, leftTexture: [(u: Float, v: Float)]?
                if let sidePaint {
                    let size = repeats(sidePaint)
                    let start = travelled[index] / size.across, end = travelled[index + 1] / size.across, up = depth / size.along
                    func foot(_ drop: Float) -> Float { (depth - drop) / size.along }
                    rightTexture = [(end, up), (start, up), (start, foot(rightDrop.0)), (end, foot(rightDrop.1))]
                    leftTexture = [(start, up), (end, up), (end, foot(leftDrop.1)), (start, foot(leftDrop.0))]
                }
                var rightSide = [corners[2], corners[1], corners[1] + Map3DPoint(0, -rightDrop.0, 0), corners[2] + Map3DPoint(0, -rightDrop.1, 0)]
                var leftSide = [corners[0], corners[3], corners[3] + Map3DPoint(0, -leftDrop.1, 0), corners[0] + Map3DPoint(0, -leftDrop.0, 0)]
                if let feet {
                    (rightSide[2], rightSide[3]) = (feet.right[index], feet.right[index + 1])
                    (leftSide[2], leftSide[3]) = (feet.left[index + 1], feet.left[index])
                }
                if let normal = Self.normal(of: rightSide) {
                    addQuad(rightSide, normal: normal, color: Map3DColor.shaded(side, 0.82), layer: sideLayer, texture: rightTexture)
                }
                if let normal = Self.normal(of: leftSide) {
                    addQuad(leftSide, normal: normal, color: Map3DColor.shaded(side, 0.72), layer: sideLayer, texture: leftTexture)
                }
            }
        }
    }

    /// Decision 334: a flat band round a train standing along `line` (its
    /// rails, front to back): beside it on both sides and across both
    /// ends, ``Map3DTrains/ringGap`` clear of its cars, lit from within at
    /// night.
    public mutating func addRing(round line: [Map3DPoint]) {
        guard line.count > 1, let front = (line[0] - line[1]).normalized,
              let back = (line[line.count - 1] - line[line.count - 2]).normalized else { return }
        let start = vertices.count
        let width = Map3DTrains.ringWidth
        let out = Map3DTrains.carWidth / 2 + Map3DTrains.ringGap + width / 2
        let colour = Map3DColor.rgb(Map3DTrains.ringColour)
        let lift = Map3DTrains.ringLift
        // The sides run on past the ends to meet the end bands.
        let reach = Map3DTrains.ringGap + width
        let stretched = [line[0] + front * reach] + line + [line[line.count - 1] + back * reach]
        addRibbon(along: stretched, width: width, offset: out, lift: lift, top: colour)
        addRibbon(along: stretched, width: width, offset: -out, lift: lift, top: colour)
        for (end, away) in [(line[0], front), (line[line.count - 1], back)] {
            let across = Map3DPoint(-away.z, 0, away.x)
            let middle = end + away * (Map3DTrains.ringGap + width / 2)
            addRibbon(along: [middle - across * out, middle + across * out], width: width, lift: lift, top: colour)
        }
        makeGlowing(from: start)
    }
}
