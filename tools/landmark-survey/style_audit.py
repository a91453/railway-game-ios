#!/usr/bin/env python3
"""Style & palette CIELAB audit for Sources/GamePresentation/Map3D*.swift.

Pure stdlib Python CLI (zero external dependencies) that:
1. Provides reusable CIELAB conversion (`srgb_to_lab`) and gamut-guard checks
   (`check_palette_gamut`) shared with `landmark_check.py`.
2. Scans `Sources/GamePresentation/Map3D*.swift` (including `Map3DPalette.swift`),
   computes CIELAB L*/C* outliers (`L* < 20` / `L* > 95`, `C* > 45` for buildings;
   `L* < 12` / `L* > 96`, `C* > 78` for trains), counts non-palette custom RGBs
   per file, and flags very low-poly near-LOD encoded meshes (< 120 triangles),
   those of `Sources/Map3DMeshData` and its packs too (decision 2374).
   A train's two standard lamp slots (`TRAIN_LAMPS`) are exempt from the train
   gamut and are not custom colours (decision 1164).

Usage:
    python3 -I tools/landmark-survey/style_audit.py
    python3 -I tools/landmark-survey/style_audit.py --json
"""

from __future__ import annotations

import argparse
import base64
import json
import math
import re
import struct
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
DEFAULT_ROOT = HERE.parent.parent

sys.path.insert(0, str(HERE.parent / "meshpack"))
import meshpack  # noqa: E402

GAMUT_LIMITS: dict[str, dict[str, float]] = {
    "building": {"l_min": 20.0, "l_max": 95.0, "c_max": 45.0, "accent_c_max": 60.0},
    "train": {"l_min": 12.0, "l_max": 96.0, "c_max": 78.0, "accent_c_max": 78.0},
}

# Decision 1164: the two lamp colours every studio train is told to use, the
# game's standard headlamp (`Map3DTrainStyle.headlamp`, L* 96.3) and tail
# lamp (`Map3DPalette.lantern`, C* 78.4). They glow at night and must be
# brighter and redder than a body colour may be, so the train gamut does
# not hold them, and neither counts as a custom colour (the headlamp is
# not in a `Map3DPalette` block).
TRAIN_LAMPS: dict[str, str] = {
    "FFF4D6": "Map3DTrainStyle.headlamp",
    "E0392C": "Map3DPalette.lantern",
}

_PALETTE_BLOCK_RE = re.compile(r"(?:public\s+)?(?:enum|extension)\s+Map3DPalette\s*\{")
_HEX_RE = re.compile(r"0x([0-9A-Fa-f]{6})\b")
_RGB_CALL_RE = re.compile(r"\brgb(?:Color)?\(0x([0-9A-Fa-f]{6})\)")
_ENCODED_MESH_START_RE = re.compile(r'"([^"]+)":\s*"""\n')
_TRIANGLES_COMMENT_RE = re.compile(r"\b(\d+)\s+triangles\.")

_TRAIN_FILE_RE = re.compile(
    r"(?:"
    r"Train|Locomotive|Coach|Wagon|Commuter(?!Figure)|Shinkansen|Tram|CableCar|SunMoonCabin|"
    r"EMU\d|TEMU\d|DR\d|CT\d|E200|R100|R200|N700|C381|G12|Sr2|DoubleDeck|"
    r"MTR.*Line|Fukuoka.*Line|Alishan|BreezyBlue|ChuKuang|Keikyu|MetroStudy|"
    r"Taipei610|Sanying|TaichungGreen|TaoyuanAirport|Kaohsiung|Wenhu(?:APM|VAL)|"
    r"Headlamp"
    r")"
)
_NON_TRAIN_FILE_RE = re.compile(
    r"(?:Palette|Look|Temple|Landmark|Station|Building|Prop|Street|Pedestrian|CommuterFigure|Showcase|Map3DSigns|SignPlacement|Airfield|Depot)"
)
_FAR_LOD_SUFFIXES = ("-far", "-lod1", "-lod2", "_far")


def linear_to_srgb_u8(channel: float) -> int:
    """Convert a linear RGB float in [0, 1] (e.g. glTF baseColorFactor) to sRGB 0..255."""
    c = max(0.0, min(1.0, float(channel)))
    s = 12.92 * c if c <= 0.0031308 else 1.055 * (c ** (1.0 / 2.4)) - 0.055
    return int(round(max(0.0, min(1.0, s)) * 255.0))


def hex_to_rgb(value: str | int) -> tuple[int, int, int]:
    """Parse '#RRGGBB', 'RRGGBB', '0xRRGGBB', or an integer into (r, g, b) 0..255."""
    if isinstance(value, int):
        v = value & 0xFFFFFF
    else:
        s = value.strip()
        if s.startswith("#"):
            s = s[1:]
        elif s.lower().startswith("0x"):
            s = s[2:]
        if len(s) != 6:
            raise ValueError(f"Expected 6-digit hex colour, got {value!r}")
        v = int(s, 16)
    return ((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)


def rgb_to_hex(rgb: tuple[int, int, int]) -> str:
    """Format (r, g, b) 0..255 as uppercase 6-digit hex string without '#'."""
    r, g, b = (max(0, min(255, int(round(c)))) for c in rgb)
    return f"{r:02X}{g:02X}{b:02X}"


def srgb_to_lab(r: float, g: float, b: float) -> tuple[float, float, float]:
    """Convert sRGB (0..255 per channel) to CIE L*a*b* (D65, 2° observer)."""
    def lin(v: float) -> float:
        c = max(0.0, min(1.0, float(v) / 255.0))
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    rl, gl, bl = lin(r), lin(g), lin(b)
    x = (0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl) / 0.95047
    y = (0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl) / 1.00000
    z = (0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl) / 1.08883

    eps = 216.0 / 24389.0
    kappa = 24389.0 / 27.0

    def f(t: float) -> float:
        return t ** (1.0 / 3.0) if t > eps else (kappa * t + 16.0) / 116.0

    fx, fy, fz = f(x), f(y), f(z)
    l_star = 116.0 * fy - 16.0
    a_star = 500.0 * (fx - fy)
    b_star = 200.0 * (fy - fz)
    return (l_star, a_star, b_star)


def lab_chroma(a: float, b: float) -> float:
    """CIE L*C*h chroma C* = sqrt(a*^2 + b*^2)."""
    return math.hypot(a, b)


def _matches_palette(rgb: tuple[int, int, int], palette_rgbs: list[tuple[int, int, int]], tolerance: int) -> bool:
    r, g, b = rgb
    for pr, pg, pb in palette_rgbs:
        if abs(r - pr) <= tolerance and abs(g - pg) <= tolerance and abs(b - pb) <= tolerance:
            return True
    return False


def check_palette_gamut(
    colors: list[Any],
    kind: str = "building",
    max_custom: int | None = 2,
    accent_share: float = 0.05,
    palette_hexes: set[str] | None = None,
    palette_tolerance: int = 2,
) -> dict[str, Any]:
    """Validate sRGB colours against the stylized miniature CIELAB gamut.

    Args:
        colors: Sequence of `(r, g, b)` 0..255 tuples, hex strings (`'#RRGGBB'`),
            or dicts `{'name': str, 'rgb': (r, g, b)|hex, 'share': float|None,
            'in_palette': bool|None}`.
        kind: `'building'` (`L* ∈ [20, 95]`, `C* ≤ 45`) or
            `'train'` (`L* ∈ [12, 96]`, `C* ≤ 78`).
        max_custom: Maximum distinct non-palette colours allowed when palette
            membership is evaluated (`None` or `< 0` disables the cap).
        accent_share: Surface-area share at or below which a colour is treated as
            a small accent (warnings up to `accent_c_max`, fail above). Set `0`
            to enforce `c_max` strictly on all colours regardless of share.
        palette_hexes: Optional set of uppercase 6-digit `Map3DPalette` hexes
            used to detect custom non-palette colours.
        palette_tolerance: Max per-channel sRGB difference when matching a colour
            against `palette_hexes` (absorbs glTF linear->sRGB rounding).

    Returns:
        Dict with keys `ok`, `kind`, `limits`, `checked`, `violations`,
        `warnings`, `custom_colors`, `max_custom`.
    """
    if kind not in GAMUT_LIMITS:
        raise ValueError(f"Unknown gamut kind {kind!r}; expected one of {sorted(GAMUT_LIMITS)}")
    limits = dict(GAMUT_LIMITS[kind])
    palette_rgbs = [hex_to_rgb(h) for h in sorted(palette_hexes)] if palette_hexes is not None else None

    checked: list[dict[str, Any]] = []
    violations: list[str] = []
    warnings: list[str] = []
    custom_seen: list[str] = []

    for idx, entry in enumerate(colors):
        if isinstance(entry, dict):
            raw_rgb = entry["rgb"]
            rgb = hex_to_rgb(raw_rgb) if isinstance(raw_rgb, (str, int)) else tuple(int(round(c)) for c in raw_rgb[:3])
            name = str(entry.get("name") or f"#{rgb_to_hex(rgb)}")
            share = entry.get("share")
            in_palette = entry.get("in_palette")
        elif isinstance(entry, (str, int)):
            rgb = hex_to_rgb(entry)
            name = f"#{rgb_to_hex(rgb)}"
            share = None
            in_palette = None
        else:
            rgb = (int(round(entry[0])), int(round(entry[1])), int(round(entry[2])))
            name = f"#{rgb_to_hex(rgb)}"
            share = None
            in_palette = None

        hx = rgb_to_hex(rgb)
        lamp = kind == "train" and hx in TRAIN_LAMPS
        if lamp:
            in_palette = True
        if in_palette is None and palette_rgbs is not None:
            in_palette = _matches_palette(rgb, palette_rgbs, palette_tolerance)

        l_star, a_star, b_star = srgb_to_lab(*rgb)
        c_star = lab_chroma(a_star, b_star)
        is_accent = share is not None and accent_share > 0.0 and float(share) <= accent_share

        reasons: list[str] = []
        color_warnings: list[str] = []
        if lamp:
            pass
        elif l_star < limits["l_min"]:
            reasons.append(f"L*={l_star:.1f} < {limits['l_min']:.0f}")
        elif l_star > limits["l_max"]:
            reasons.append(f"L*={l_star:.1f} > {limits['l_max']:.0f}")

        if c_star > limits["c_max"] and not lamp:
            if is_accent and c_star <= limits["accent_c_max"]:
                color_warnings.append(
                    f"small accent ({float(share) * 100:.1f}%) C*={c_star:.1f} > {limits['c_max']:.0f}"
                )
            else:
                cap = limits["accent_c_max"] if is_accent else limits["c_max"]
                reasons.append(f"C*={c_star:.1f} > {cap:.0f}")

        if in_palette is False and hx not in custom_seen:
            custom_seen.append(hx)

        label = f"{name} (#{hx})" if hx not in name.upper() else name
        for r in reasons:
            violations.append(f"{label}: {r}")
        for w in color_warnings:
            warnings.append(f"{label}: {w}")

        status = "fail" if reasons else ("warn" if color_warnings else "ok")
        checked.append({
            "index": idx,
            "name": name,
            "hex": hx,
            "rgb": list(rgb),
            "L": round(l_star, 2),
            "a": round(a_star, 2),
            "b": round(b_star, 2),
            "C": round(c_star, 2),
            "share": round(float(share), 4) if share is not None else None,
            "in_palette": in_palette,
            "is_accent": is_accent,
            "lamp": TRAIN_LAMPS.get(hx) if lamp else None,
            "status": status,
            "reasons": reasons,
        })

    if max_custom is not None and max_custom >= 0 and len(custom_seen) > max_custom:
        violations.append(
            f"custom non-palette colours {len(custom_seen)} > limit {max_custom}: "
            + ", ".join(f"#{h}" for h in custom_seen)
        )

    return {
        "ok": len(violations) == 0,
        "kind": kind,
        "limits": limits,
        "checked": checked,
        "violations": violations,
        "warnings": warnings,
        "custom_colors": custom_seen,
        "max_custom": max_custom,
    }


def extract_palette_blocks(text: str) -> list[tuple[int, int]]:
    """Return `(start, end)` spans for `enum/extension Map3DPalette { ... }` blocks."""
    blocks: list[tuple[int, int]] = []
    for match in _PALETTE_BLOCK_RE.finditer(text):
        depth = 1
        idx = match.end()
        n = len(text)
        while depth > 0 and idx < n:
            ch = text[idx]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            idx += 1
        blocks.append((match.start(), idx))
    return blocks


def presentation_swift_files(sources_dir: Path) -> list[Path]:
    """GamePresentation's own Swift files and Map3DKit's (the palette's
    module since decision 2508), by name."""
    return sorted([*sources_dir.glob("*.swift"), *(sources_dir / "Map3DKit").glob("*.swift")], key=lambda path: path.name)


def load_palette_hexes(sources_dir: Path) -> set[str]:
    """Collect every `0xRRGGBB` hex written inside `Map3DPalette` blocks."""
    palette: set[str] = set()
    if not sources_dir.is_dir():
        return palette
    for path in presentation_swift_files(sources_dir):
        text = path.read_text(encoding="utf-8")
        for start, end in extract_palette_blocks(text):
            for hx in _HEX_RE.findall(text[start:end]):
                palette.add(hx.upper())
    return palette


def classify_swift_file(filename: str, text: str) -> str:
    """Classify a `Map3D*.swift` file as `'train'` or `'building'` for gamut limits."""
    stem = Path(filename).stem
    if _NON_TRAIN_FILE_RE.search(stem):
        return "building"
    if _TRAIN_FILE_RE.search(stem):
        return "train"
    head = text[:2000]
    if re.search(r"\b(?:Map3DTrainRegistration|Map3DTrainStyle|TrainPaint|livery)\b", head, re.I):
        return "train"
    return "building"


def _strip_blocks(text: str, blocks: list[tuple[int, int]]) -> str:
    if not blocks:
        return text
    parts: list[str] = []
    cursor = 0
    for start, end in blocks:
        parts.append(text[cursor:start])
        cursor = end
    parts.append(text[cursor:])
    return "".join(parts)


def _decode_triangle_count(b64_text: str) -> int | None:
    try:
        return _triangle_count(base64.b64decode("".join(b64_text.split())))
    except Exception:
        return None


def _triangle_count(raw: bytes) -> int | None:
    """The triangles of an encoded mesh, or `None` when it is cut short."""
    if len(raw) < 4:
        return None
    at = 2 + struct.unpack_from("<H", raw, 0)[0] * 6
    if at + 2 > len(raw):
        return None
    return int(struct.unpack_from("<H", raw, at)[0])


def _is_far_lod(mesh_name: str) -> bool:
    low = mesh_name.lower()
    return low.endswith(_FAR_LOD_SUFFIXES) or "-far-" in low


def scan_encoded_meshes(filename: str, text: str) -> list[dict[str, Any]]:
    """Extract encoded mesh entries and triangle counts from a Swift source file."""
    if '"""' not in text:
        return []
    meshes: list[dict[str, Any]] = []
    for match in _ENCODED_MESH_START_RE.finditer(text):
        mesh_name = match.group(1)
        line_start = text.rfind("\n", 0, match.start())
        prev_start = text.rfind("\n", 0, max(0, line_start))
        prev_line = text[prev_start:line_start]
        cm = _TRIANGLES_COMMENT_RE.search(prev_line)
        if cm:
            tris: int | None = int(cm.group(1))
        else:
            end = text.find('"""', match.end())
            tris = _decode_triangle_count(text[match.end():end]) if end != -1 else None
        if tris is None:
            continue
        meshes.append({
            "file": filename,
            "mesh": mesh_name,
            "triangles": tris,
            "far": _is_far_lod(mesh_name),
        })
    return meshes


def mesh_data_meshes(folder: Path) -> list[dict[str, Any]]:
    """What `scan_encoded_meshes` gives, for the mesh enums decision 1220 moved
    to `Sources/Map3DMeshData`: from a Swift file or its pack."""
    meshes: list[dict[str, Any]] = []
    for path in sorted(folder.glob("Map3D*.swift")):
        if path.name == "Map3DMeshPack.swift":  # the reader
            continue
        for name, raw in sorted(meshpack.load_mesh_file(path).items()):
            tris = _triangle_count(raw)
            if tris is not None:
                meshes.append({"file": path.name, "mesh": name, "triangles": tris, "far": _is_far_lod(name)})
    return meshes


def audit_repo(root: Path, low_poly_threshold: int = 120) -> dict[str, Any]:
    """Run the full palette, CIELAB gamut, custom-RGB, and near-LOD poly audit."""
    sources_dir = root / "Sources" / "GamePresentation"
    if not sources_dir.is_dir():
        raise FileNotFoundError(f"Sources directory not found: {sources_dir}")

    # Single-pass file read: gather Map3DPalette hexes from all Swift files
    # while caching Map3D*.swift texts for audit checks.
    palette_hexes: set[str] = set()
    map3d_texts: list[tuple[str, str]] = []
    for path in presentation_swift_files(sources_dir):
        text = path.read_text(encoding="utf-8")
        if "Map3DPalette" in text:
            for start, end in extract_palette_blocks(text):
                for hx in _HEX_RE.findall(text[start:end]):
                    palette_hexes.add(hx.upper())
        if path.name.startswith("Map3D"):
            map3d_texts.append((path.name, text))

    palette_swift_outliers: list[dict[str, Any]] = []
    cielab_outliers: list[dict[str, Any]] = []
    custom_rgb_files: list[dict[str, Any]] = []
    low_poly_near_meshes: list[dict[str, Any]] = []
    encoded_meshes: list[dict[str, Any]] = []
    total_near_meshes = 0

    for name, text in map3d_texts:
        kind = classify_swift_file(name, text)
        limits = GAMUT_LIMITS[kind]

        # 1. CIELAB check on RGB literals in this file
        if "0x" in text:
            blocks = extract_palette_blocks(text) if "Map3DPalette" in text else []
            rest = _strip_blocks(text, blocks)

            if name == "Map3DPalette.swift":
                seen_pal: set[str] = set()
                for hx in _HEX_RE.findall(text):
                    hx_u = hx.upper()
                    if hx_u in seen_pal:
                        continue
                    seen_pal.add(hx_u)
                    l_star, a_star, b_star = srgb_to_lab(*hex_to_rgb(hx_u))
                    c_star = lab_chroma(a_star, b_star)
                    l_r, c_r = round(l_star, 1), round(c_star, 1)
                    reasons: list[str] = []
                    if l_star < GAMUT_LIMITS["building"]["l_min"]:
                        reasons.append(f"L*={l_r:.1f} < 20")
                    elif l_star > GAMUT_LIMITS["building"]["l_max"]:
                        reasons.append(f"L*={l_r:.1f} > 95")
                    if c_star > GAMUT_LIMITS["building"]["c_max"]:
                        reasons.append(f"C*={c_r:.1f} > 45")
                    if reasons:
                        palette_swift_outliers.append({
                            "file": name,
                            "kind": "building",
                            "hex": hx_u,
                            "L": round(l_star, 2),
                            "C": round(c_star, 2),
                            "reasons": reasons,
                        })

            # 2. Non-palette custom RGBs outside Map3DPalette blocks
            custom_hexes: list[str] = []
            seen_rgb_calls: set[str] = set()
            for hx in _RGB_CALL_RE.findall(rest):
                hx_u = hx.upper()
                lamp = kind == "train" and hx_u in TRAIN_LAMPS
                if hx_u not in palette_hexes and hx_u not in custom_hexes and not lamp:
                    custom_hexes.append(hx_u)
                if hx_u not in seen_rgb_calls:
                    seen_rgb_calls.add(hx_u)
                    if kind == "train" and hx_u in TRAIN_LAMPS:
                        continue
                    l_star, a_star, b_star = srgb_to_lab(*hex_to_rgb(hx_u))
                    c_star = lab_chroma(a_star, b_star)
                    l_r, c_r = round(l_star, 1), round(c_star, 1)
                    reasons = []
                    if l_star < limits["l_min"]:
                        reasons.append(f"L*={l_r:.1f} < {limits['l_min']:.0f}")
                    elif l_star > limits["l_max"]:
                        reasons.append(f"L*={l_r:.1f} > {limits['l_max']:.0f}")
                    if c_star > limits["c_max"]:
                        reasons.append(f"C*={c_r:.1f} > {limits['c_max']:.0f}")
                    if reasons:
                        cielab_outliers.append({
                            "file": name,
                            "kind": kind,
                            "hex": hx_u,
                            "in_palette": hx_u in palette_hexes,
                            "L": round(l_star, 2),
                            "C": round(c_star, 2),
                            "reasons": reasons,
                        })

            if custom_hexes:
                custom_rgb_files.append({
                    "file": name,
                    "kind": kind,
                    "count": len(custom_hexes),
                    "hexes": sorted(custom_hexes),
                })

        encoded_meshes += scan_encoded_meshes(name, text)

    # 3. Encoded near-LOD meshes
    for mesh in encoded_meshes + mesh_data_meshes(root / "Sources" / "Map3DMeshData"):
        if not mesh["far"]:
            total_near_meshes += 1
            if mesh["triangles"] < low_poly_threshold:
                low_poly_near_meshes.append({
                    "file": mesh["file"],
                    "mesh": mesh["mesh"],
                    "triangles": mesh["triangles"],
                })

    custom_rgb_files.sort(key=lambda item: (-item["count"], item["file"]))
    cielab_outliers.sort(key=lambda item: (-item["C"], item["file"], item["hex"]))
    low_poly_near_meshes.sort(key=lambda item: (item["triangles"], item["file"], item["mesh"]))

    return {
        "root": str(root),
        "files_scanned": len(map3d_texts),
        "palette": {
            "total_hexes": len(palette_hexes),
            "palette_swift_outliers": palette_swift_outliers,
        },
        "custom_rgb_files": custom_rgb_files,
        "custom_rgb_total": sum(item["count"] for item in custom_rgb_files),
        "cielab_outliers": cielab_outliers,
        "near_meshes_scanned": total_near_meshes,
        "low_poly_threshold": low_poly_threshold,
        "low_poly_near_meshes": low_poly_near_meshes,
    }


def format_markdown(report: dict[str, Any]) -> str:
    """Format an `audit_repo` result as a concise Markdown summary."""
    lines = [
        "# Map3D Style & Palette Audit",
        "",
        "| Metric | Value |",
        "| --- | ---: |",
        f"| `Map3D*.swift` files scanned | {report['files_scanned']} |",
        f"| `Map3DPalette` unique hexes | {report['palette']['total_hexes']} |",
        f"| `Map3DPalette.swift` building-gamut outliers | {len(report['palette']['palette_swift_outliers'])} |",
        f"| Files with non-palette custom RGBs | {len(report['custom_rgb_files'])} ({report['custom_rgb_total']} hexes) |",
        f"| File-level CIELAB outliers | {len(report['cielab_outliers'])} |",
        f"| Near-LOD meshes scanned | {report['near_meshes_scanned']} |",
        f"| Low-poly near-LOD meshes (< {report['low_poly_threshold']} tris) | {len(report['low_poly_near_meshes'])} |",
        "",
    ]

    if report["custom_rgb_files"]:
        lines += [
            "## Top Non-Palette Custom RGB Files",
            "",
            "| File | Kind | Custom RGBs | Sample Hexes |",
            "| --- | --- | ---: | --- |",
        ]
        for item in report["custom_rgb_files"][:15]:
            sample = ", ".join(f"`#{h}`" for h in item["hexes"][:6])
            if len(item["hexes"]) > 6:
                sample += f" (+{len(item['hexes']) - 6})"
            lines.append(f"| `{item['file']}` | {item['kind']} | {item['count']} | {sample} |")
        lines.append("")

    if report["cielab_outliers"]:
        lines += [
            "## CIELAB Gamut Outliers (Top 20 by C*)",
            "",
            "| File | Kind | Hex | L* | C* | Reason |",
            "| --- | --- | --- | ---: | ---: | --- |",
        ]
        for item in report["cielab_outliers"][:20]:
            lines.append(
                f"| `{item['file']}` | {item['kind']} | `#{item['hex']}` | {item['L']:.1f} | {item['C']:.1f} | {'; '.join(item['reasons'])} |"
            )
        lines.append("")

    if report["low_poly_near_meshes"]:
        lines += [
            f"## Low-Poly Near-LOD Meshes (< {report['low_poly_threshold']} triangles)",
            "",
            "| File | Mesh | Triangles |",
            "| --- | --- | ---: |",
        ]
        for item in report["low_poly_near_meshes"]:
            lines.append(f"| `{item['file']}` | `{item['mesh']}` | {item['triangles']} |")
        lines.append("")

    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", type=Path, default=DEFAULT_ROOT, help="Repository root (default: auto-detected)")
    ap.add_argument("--json", action="store_true", dest="as_json", help="Emit structured JSON report")
    ap.add_argument("--low-poly-threshold", type=int, default=120, help="Near-LOD triangle warning threshold (default: 120)")
    ap.add_argument("--fail-on-outliers", action="store_true", help="Exit 1 if CIELAB outliers or low-poly near meshes are found")
    args = ap.parse_args(argv)

    report = audit_repo(args.root, low_poly_threshold=args.low_poly_threshold)
    if args.as_json:
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        print(format_markdown(report))

    if args.fail_on_outliers and (report["cielab_outliers"] or report["low_poly_near_meshes"]):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
