#!/usr/bin/env python3
"""Bring the owner's earlier version's general ground station (its three
station buildings, its 20 m platform canopies and its platform-end
railing) into the game (decision 1042).

    python3 -I tools/old-models/old_ground_station.py \
        ../railway-assets-private-2/game-art-previews/docs/art/old-port-station-ground-2026-11/revision-1 \
        Sources/Map3DMeshData/Map3DOldGroundStationMesh.swift

The studio turned the old models into the game's palette at half their
old size (`a91453/railway-assets-private-2`
`game-art-previews/docs/art/old-port-station-ground-2026-11/revision-1`,
#662), and then, the owner wanting the game's to look *like* the old
ones, not *be* them (2026-11-28: 「相似就好 不要一模一樣」「外型要不同」),
drew the buildings and the canopies again in a shape of their own, one
family with the station over the tracks (decision 1043): steel roofs
floating over pale walls with silver edges and timber soffits, a green
clerestory or crown, tall windows between white ribs (r3, #704). Their
outlines and connections stayed (the back line by the platforms, the
footbridge's door 7.35 m up, the canopies' 20 m unit, its post within
x 0.60). This tool reads those GLBs (each checked by its SHA-256), checks
that none keeps the old brown or red roofs, and gives each building a
station name board in the game's sign blue (decisions 899, 940) on its
street front, standing on its lowest front roof (the small one's), its
crown (the middle one's) or its podium (the big one's).

The canopies and the railing keep their shape and colours, the
railing's its platform-edge yellow through the Swift palette
(``Map3DOldGroundStation/meshPalette``).

It writes the models as `tools/train-models/glb_to_swift.py` does, each
triangle's colour the index of its material in ``MATERIALS``. Standard
library only.

`--pack` writes the meshes to `Packs/<enum>.m3mp` beside the Swift file
(decision 2374).
"""
import hashlib
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'train-models'))
from glb_to_swift import encode, triangles  # noqa: E402
import meshpack  # noqa: E402  (glb_to_swift puts its folder on the path)

# The studio's 13 material names (revision-1 README §4), then the game's
# two added here, then the studio's four of the new shapes (its slots 13,
# 14, 15 and 17; its stationGreen is the game's own).
MATERIALS = ['tileWhite', 'wallBeige', 'concrete', 'stone', 'canopyRoof', 'steel', 'roofSlate', 'roofBrown',
             'roofRed', 'glassDark', 'glassBlue', 'dark', 'yellowRail', 'signBlue', 'stationGreen',
             'wallPale', 'roofSilver', 'timber', 'arcade']

PREFIX = 'old-port-station-ground-'

# Each GLB this tool reads and its SHA-256 (revision-1's r3, #704).
SOURCES = {
    's': '7c0d5702e19679e05acd2b6c3d47f5e095c7aae877ea35147aa7d3bf6c6d4e57',
    's-far': 'f4503772439b70135e8f4156d560b13ae1f384185a3873a52b1e927152df3297',
    'm': '2c4e24655f4101e905487e14234c49c81c2bc9dc352ec2591d002c675a937100',
    'm-far': '09f517f90b3fc9b8afc0729e79635a64a2c9664d821905e22bde6e275bbc55c7',
    'l': '3fd04072a0354d1dc51987ef5c1eeb48155dc59b68177d715198b78de5a6ddf7',
    'l-far': 'd0d9325823f099f804446f3f9d882536a18a28f66d392de54dd49172df575593',
    'canopy-side': '8efb7676d65ac8589a9f5b57ad8057680b8b4086fd6adf334a4770cd3c6814c9',
    'canopy-island': '59406ec2b8f589c5eed1c9f0df27d7f9ab6721e4cd61458ca9e29a69908647c7',
    'end-side': '2258bf75285336d92ed8d35b4475883e83a06346ea14732fdbcef491097ffd91',
}


def box(low, high, material):
    """A closed box's 12 triangles, each wound to face out."""
    (x0, y0, z0), (x1, y1, z1) = low, high
    c = [(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
    # Each face's four corners (indices into c: x*4 + y*2 + z), any order
    # round the face, and the way it faces.
    faces = [((0, 1, 3, 2), (-1, 0, 0)), ((4, 6, 7, 5), (1, 0, 0)), ((0, 4, 5, 1), (0, -1, 0)),
             ((2, 3, 7, 6), (0, 1, 0)), ((0, 2, 6, 4), (0, 0, -1)), ((1, 5, 7, 3), (0, 0, 1))]
    out = []
    for quad, facing in faces:
        a, b, d, e = (c[i] for i in quad)
        for tri in ((a, b, d), (a, d, e)):
            u = [tri[1][i] - tri[0][i] for i in range(3)]
            v = [tri[2][i] - tri[0][i] for i in range(3)]
            n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
            if sum(n[i] * facing[i] for i in range(3)) < 0:
                tri = (tri[0], tri[2], tri[1])
            out.append((list(tri), MATERIALS.index(material)))
    return out


def name_board(front, parapet, half):
    """A name board `half` x 2 m long standing on the front parapet (its
    face `front`, its top at `parapet`) on two short legs, set back a
    little from the face."""
    face, depth = front + 0.08, 0.26
    legs = []
    for x in (-half * 0.7, half * 0.7):
        legs += box((x - 0.06, face + 0.07, parapet - 0.02), (x + 0.06, face + 0.19, parapet + 0.30), 'steel')
    return legs + box((-half, face, parapet + 0.30), (half, face + depth, parapet + 1.50), 'signBlue')


def old_colours(tris):
    """`tris`, checked to keep none of the old brown or red roofs."""
    if any(MATERIALS[paint] in ('roofBrown', 'roofRed') for _, paint in tris):
        raise SystemExit('a model keeps the old brown or red')
    return tris


def boarded(front, roof, half):
    """A building's restyle: a name board `half` x 2 m long on its street
    front `front`, standing on the roof `roof` m up there."""
    return lambda tris: old_colours(tris) + name_board(front, roof, half)


# The small one's lower roof (4.54 m, its clerestory set back 2 m), the
# middle one's green crown over its hall (10.04 m), the big one's podium
# (11.40 m, its tower set back 7 m).
SMALL, MIDDLE, BIG = boarded(-4.10, 4.54, 2.5), boarded(-9.66, 10.04, 4.5), boarded(-11.36, 11.40, 5.5)
RESTYLE = {'s': SMALL, 's-far': SMALL, 'm': MIDDLE, 'm-far': MIDDLE, 'l': BIG, 'l-far': BIG}


def main():
    arguments, pack = meshpack.take_pack_flag(sys.argv[1:])
    if len(arguments) != 2:
        raise SystemExit(__doc__.split('\n\n')[1])
    source, target = arguments
    stem = os.path.splitext(os.path.basename(target))[0]
    lines = [
        '// Generated by tools/old-models/old_ground_station.py; do not edit by hand.',
        '// Palette order: ' + ', '.join(MATERIALS) + '.',
        '',
        f'public enum {stem} {{',
        '    /// Each model\'s encoded mesh, by its name.',
        '    public static let encoded: [String: String] = [',
    ]
    for name, digest in SOURCES.items():
        path = os.path.join(source, PREFIX + name + '.glb')
        with open(path, 'rb') as f:
            if hashlib.sha256(f.read()).hexdigest() != digest:
                raise SystemExit(f'{path}: not the studio\'s revision-1 file')
        tris = triangles(path, MATERIALS)
        tris = RESTYLE.get(name, old_colours)(tris)
        text, count = encode(tris)
        print(f'{name}: {count} triangles')
        lines.append(f'        // {count} triangles.')
        lines.append(f'        "{name}": """')
        for i in range(0, len(text), 120):
            lines.append('        ' + text[i:i + 120])
        lines.append('        """,')
    lines += ['    ]', '}', '']
    meshpack.write_mesh_source(target, '\n'.join(lines), pack)


if __name__ == '__main__':
    main()
