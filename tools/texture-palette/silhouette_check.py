#!/usr/bin/env python3
"""減面或重做之後，輪廓有沒有變：同一個模型的前後兩版，從側面、正面、上方三個方向
投影成剪影，比哪裡掉了一塊、哪裡多了一塊。2026-12-03 雲端工作串「兼顧減面效能與
模型品質」加的（Chien 問減面會不會傷品質；model-look 檢查表第 15 條「整理後辨識特徵
不見了」以前只靠審查的人看圖）。

    uv run --with numpy --with pillow python -I tools/texture-palette/silhouette_check.py \
        BEFORE AFTER [--tolerance 0.05] [--blob 0.02] [--min-iou 0.95] \
        [--align none|ground|centre] [--png OUT_DIR] [--md OUT.md]

`BEFORE`、`AFTER` 各是一個模型：GLB（工作室交件、作者舊版；軸照 `glb_to_swift.py` 讀的：
+y 上、沿 +x 往前、-z 是左）或 `.m3dmodel`（`tools/train-models/run.sh` 匯出的遊戲現在的
模型；+x 前、+y 左、+z 上）。兩個都換成遊戲的軸（+x 前、+y 左、+z 上，公尺）再比。
只讀不寫（`--png`、`--md` 才寫）；作者的原檔不進這個公開 repo。

三個方向（`side` 從左邊看 x–z、`front` 從前面看 y–z、`top` 從上面看 x–y）各畫一張
剪影（格子 `--pixel`，預設 1 cm），然後：

1. **掉的**：前一版有、後一版在 `--tolerance`（預設 5 cm）內都沒有的格子。輪廓整圈
   內縮或外擴幾公分（減面把圓角削平）不算；整塊零件不見（集電弓、冷氣、車鼻的燈座、
   塔頂、伸出去的橋）才算。
2. **多的**：反過來，後一版有、前一版在容差內都沒有的（減面拉出尖刺、補了不該有的
   零件）。
3. 掉的、多的格子連成一塊一塊，**任何一塊面積 ≥ `--blob`（預設 0.02 m²，約 14 cm 見方）
   就不過**。表上列每個方向最大的三塊：在哪（x、y／z 的範圍）、多大。
4. 兩張剪影的 IoU（交集 ÷ 聯集）`< --min-iou`（預設 0.95）也不過：整體比例變了。

`--align`：`none`（預設）照檔案裡的座標比，兩版同一套座標時用這個；`ground` 把兩版的
最低點都放到 0；`centre` 再把外框的 x、y 中心對齊（舊版的原點在別處時）。尺寸本來就是
故意改的（例：EMU800 頭車照實車從 21.6 m 改成 21.25 m），會照實報出來：不過的項目在
送審的 REQUEST.md 逐條寫為什麼是故意的，審查的人看 `--png` 的圖判。

`--png OUT_DIR` 每個方向寫一張圖：灰是兩版都有、紅是掉的、藍是多的，框出不過的那幾塊。

全過結束碼 0，有一項不過就是 1。`--selftest` 用造出來的方塊驗這支工具自己。
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
from collections import deque
from pathlib import Path

import numpy as np

VIEWS = {
    # name: (horizontal axis, vertical axis, horizontal sign) in native x, y, z
    "side": (0, 2, 1.0),    # from the left (+y): x to the right
    "front": (1, 2, 1.0),   # from the front (+x): the car's left (+y) on the viewer's right
    "top": (0, 1, 1.0),     # from above: x to the right, y up the picture
}


# ---------------------------------------------------------------- reading

def _accessor(gltf: dict, binary: bytes, index: int) -> np.ndarray:
    acc = gltf["accessors"][index]
    view = gltf["bufferViews"][acc["bufferView"]]
    comps = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[acc["type"]]
    dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[acc["componentType"]]
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    itemsize = np.dtype(dtype).itemsize * comps
    stride = view.get("byteStride", itemsize)
    count = acc["count"]
    if stride == itemsize:
        return np.frombuffer(binary, dtype=dtype, count=count * comps, offset=start).reshape(count, comps)
    rows = [np.frombuffer(binary, dtype=dtype, count=comps, offset=start + i * stride) for i in range(count)]
    return np.stack(rows)


def _node_matrix(node: dict) -> np.ndarray:
    if "matrix" in node:
        return np.array(node["matrix"], dtype=np.float64).reshape(4, 4).T
    t = np.array(node.get("translation", [0, 0, 0]), dtype=np.float64)
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    s = np.array(node.get("scale", [1, 1, 1]), dtype=np.float64)
    r = np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])
    m = np.eye(4)
    m[:3, :3] = r * s
    m[:3, 3] = t
    return m


def read_glb(path: Path) -> np.ndarray:
    data = path.read_bytes()
    if data[:4] != b"glTF":
        raise SystemExit(f"{path}: not a GLB")
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    binary = b""
    at = 20 + length
    if at + 8 <= len(data):
        blen = struct.unpack_from("<I", data, at)[0]
        binary = data[at + 8:at + 8 + blen]
    tris: list[np.ndarray] = []

    def visit(index: int, parent: np.ndarray) -> None:
        node = gltf["nodes"][index]
        m = parent @ _node_matrix(node)
        if "mesh" in node:
            for prim in gltf["meshes"][node["mesh"]]["primitives"]:
                if prim.get("mode", 4) != 4:
                    continue
                pos = _accessor(gltf, binary, prim["attributes"]["POSITION"]).astype(np.float64)
                pos = pos @ m[:3, :3].T + m[:3, 3]
                if "indices" in prim:
                    idx = _accessor(gltf, binary, prim["indices"]).reshape(-1).astype(np.int64)
                else:
                    idx = np.arange(len(pos))
                tris.append(pos[idx].reshape(-1, 3, 3))
        for child in node.get("children", []):
            visit(child, m)

    scene = gltf.get("scenes", [{}])[gltf.get("scene", 0)] if gltf.get("scenes") else {"nodes": range(len(gltf["nodes"]))}
    for root in scene.get("nodes", []):
        visit(root, np.eye(4))
    if not tris:
        raise SystemExit(f"{path}: no triangles")
    t = np.concatenate(tris)
    # glTF (+x front, +y up, -z left) to the game's (+x front, +y left, +z up).
    return np.stack([t[..., 0], -t[..., 2], t[..., 1]], axis=-1)


def read_m3dmodel(path: Path) -> np.ndarray:
    data = path.read_bytes()
    if data[:4] != b"M3DM":
        raise SystemExit(f"{path}: not an .m3dmodel")
    count, meta = struct.unpack_from("<II", data, 8)
    at = 16 + meta + (4 - meta % 4) % 4
    record = np.dtype([("flags", "<u4"), ("v", [("p", "<f4", 3), ("c", "<u4")], 3)])
    rows = np.frombuffer(data, dtype=record, count=count, offset=at)
    return rows["v"]["p"].astype(np.float64)


def read_model(path: Path) -> np.ndarray:
    return read_m3dmodel(path) if path.suffix == ".m3dmodel" else read_glb(path)


def aligned(tris: np.ndarray, how: str) -> np.ndarray:
    t = tris.copy()
    if how in ("ground", "centre"):
        t[..., 2] -= t[..., 2].min()
    if how == "centre":
        lo, hi = t.reshape(-1, 3).min(0), t.reshape(-1, 3).max(0)
        t[..., 0] -= (lo[0] + hi[0]) / 2
        t[..., 1] -= (lo[1] + hi[1]) / 2
    return t


# ---------------------------------------------------------------- drawing

def silhouette(tris: np.ndarray, view: str, origin: tuple[float, float], shape: tuple[int, int], pixel: float) -> np.ndarray:
    from PIL import Image, ImageDraw
    h_axis, v_axis, sign = VIEWS[view]
    img = Image.new("L", (shape[1], shape[0]), 0)
    draw = ImageDraw.Draw(img)
    u = (sign * tris[..., h_axis] - origin[0]) / pixel
    v = shape[0] - (tris[..., v_axis] - origin[1]) / pixel
    for a, b in zip(u, v):
        draw.polygon([(float(a[0]), float(b[0])), (float(a[1]), float(b[1])), (float(a[2]), float(b[2]))], fill=255, outline=255)
    return np.asarray(img) > 0


def dilate(mask: np.ndarray, radius: int) -> np.ndarray:
    """A disc of `radius` pixels round every set pixel."""
    out = mask.copy()
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            if dx * dx + dy * dy > radius * radius or (dx == 0 and dy == 0):
                continue
            shifted = np.zeros_like(mask)
            ys = slice(max(dy, 0), mask.shape[0] + min(dy, 0))
            yd = slice(max(-dy, 0), mask.shape[0] + min(-dy, 0))
            xs = slice(max(dx, 0), mask.shape[1] + min(dx, 0))
            xd = slice(max(-dx, 0), mask.shape[1] + min(-dx, 0))
            shifted[ys, xs] = mask[yd, xd]
            out |= shifted
    return out


def blobs(mask: np.ndarray) -> list[tuple[int, int, int, int, int]]:
    """Connected pieces (8-neighbours): (pixels, row0, row1, col0, col1), biggest first."""
    seen = np.zeros_like(mask)
    found = []
    for r0, c0 in zip(*np.nonzero(mask)):
        if seen[r0, c0]:
            continue
        seen[r0, c0] = True
        queue = deque([(r0, c0)])
        n, rmin, rmax, cmin, cmax = 0, r0, r0, c0, c0
        while queue:
            r, c = queue.popleft()
            n += 1
            rmin, rmax, cmin, cmax = min(rmin, r), max(rmax, r), min(cmin, c), max(cmax, c)
            for dr in (-1, 0, 1):
                for dc in (-1, 0, 1):
                    rr, cc = r + dr, c + dc
                    if 0 <= rr < mask.shape[0] and 0 <= cc < mask.shape[1] and mask[rr, cc] and not seen[rr, cc]:
                        seen[rr, cc] = True
                        queue.append((rr, cc))
        found.append((n, int(rmin), int(rmax), int(cmin), int(cmax)))
    found.sort(reverse=True)
    return found


# ---------------------------------------------------------------- comparing

def compare(before: np.ndarray, after: np.ndarray, *, pixel: float, tolerance: float, blob: float, min_iou: float,
            thin: float = 0.08, skip_below: float | None = None, png: Path | None = None, label: str = "") -> tuple[bool, list[str], list[dict]]:
    lines, results, ok = [], [], True
    radius = max(1, round(tolerance / pixel))
    for view, (h_axis, v_axis, sign) in VIEWS.items():
        both = np.concatenate([before.reshape(-1, 3), after.reshape(-1, 3)])
        hs, vs = sign * both[:, h_axis], both[:, v_axis]
        margin = tolerance + 2 * pixel
        origin = (hs.min() - margin, vs.min() - margin)
        shape = (int(np.ceil((vs.max() + margin - origin[1]) / pixel)) + 1, int(np.ceil((hs.max() + margin - origin[0]) / pixel)) + 1)
        a = silhouette(before, view, origin, shape, pixel)
        b = silhouette(after, view, origin, shape, pixel)
        if skip_below is not None and v_axis == 2:
            # Below the floor (bogies, underfloor boxes) is not compared from the side or the front.
            low = origin[1] + (shape[0] - np.arange(shape[0]) - 0.5) * pixel < skip_below
            a[low] = False
            b[low] = False
        iou = float((a & b).sum() / max((a | b).sum(), 1))
        lost = a & ~dilate(b, radius)
        added = b & ~dilate(a, radius)
        cell = pixel * pixel
        worst = []
        for kind, mask in (("掉的", lost), ("多的", added)):
            for n, r0, r1, c0, c1 in blobs(mask)[:3]:
                area = n * cell
                h0, h1 = origin[0] + c0 * pixel, origin[0] + (c1 + 1) * pixel
                v1, v0 = origin[1] + (shape[0] - r0) * pixel, origin[1] + (shape[0] - r1 - 1) * pixel
                if sign < 0:
                    h0, h1 = -h1, -h0
                narrow = min(h1 - h0, v1 - v0) < thin
                worst.append({"kind": kind, "area": area, "h": (h0, h1), "v": (v0, v1), "box": (r0, r1, c0, c1),
                              "bad": area >= blob and not narrow, "narrow": narrow})
        bad_blobs = [w for w in worst if w["bad"]]
        bad = bool(bad_blobs) or iou < min_iou
        ok &= not bad
        results.append({"view": view, "iou": iou, "lost_m2": float(lost.sum() * cell), "added_m2": float(added.sum() * cell), "blobs": worst, "pass": not bad})
        axes = {"side": ("x", "z"), "front": ("y", "z"), "top": ("x", "y")}[view]
        lines.append(f"| {view} | {iou:.3f} | {lost.sum() * cell:.3f} | {added.sum() * cell:.3f} | "
                     + ("; ".join(f"{w['kind']}{'（細條，不算）' if w['narrow'] else ''} {w['area']:.3f} m² @ {axes[0]} {w['h'][0]:.2f}…{w['h'][1]:.2f}, {axes[1]} {w['v'][0]:.2f}…{w['v'][1]:.2f}"
                                  for w in worst if w["area"] >= blob / 4) or "—")
                     + f" | {'過' if not bad else '不過'} |")
        if png is not None:
            from PIL import Image, ImageDraw
            rgb = np.full(shape + (3,), 255, np.uint8)
            rgb[a | b] = (200, 200, 205)
            rgb[a & b] = (150, 152, 160)
            rgb[lost] = (220, 40, 40)
            rgb[added] = (40, 90, 220)
            im = Image.fromarray(rgb)
            d = ImageDraw.Draw(im)
            for w in bad_blobs:
                r0, r1, c0, c1 = w["box"]
                d.rectangle((c0 - 6, r0 - 6, c1 + 6, r1 + 6), outline=(0, 0, 0), width=3)
            png.mkdir(parents=True, exist_ok=True)
            im.save(png / f"{label}silhouette-{view}.png")
    head = ["| 方向 | IoU | 掉的（m²） | 多的（m²） | 最大的幾塊 | 結果 |", "| --- | --: | --: | --: | --- | --- |"]
    return ok, head + lines, results


# ---------------------------------------------------------------- self-test

def _box(x0, x1, y0, y1, z0, z1) -> np.ndarray:
    p = np.array([[x, y, z] for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)], dtype=np.float64)
    faces = [(0, 1, 3), (0, 3, 2), (4, 6, 7), (4, 7, 5), (0, 4, 5), (0, 5, 1), (2, 3, 7), (2, 7, 6), (0, 2, 6), (0, 6, 4), (1, 5, 7), (1, 7, 3)]
    return p[np.array(faces)]


def selftest() -> int:
    body = _box(-10, 10, -1.4, 1.4, 0.5, 3.6)
    panto = _box(-7, -5, -0.8, 0.8, 3.6, 5.1)
    car = np.concatenate([body, panto])
    kw = dict(pixel=0.02, tolerance=0.05, blob=0.02, min_iou=0.95)
    checks = [
        ("同一個模型", car, car, True),
        ("車身內縮 3 cm（容差內）", car, np.concatenate([_box(-9.97, 9.97, -1.37, 1.37, 0.5, 3.57), panto]), True),
        ("集電弓不見了", car, body, False),
        ("多了一根 30 cm 見方的尖刺", car, np.concatenate([car, _box(2, 2.3, -0.15, 0.15, 3.6, 4.4)]), False),
        ("車變短 1 m", car, np.concatenate([_box(-9.5, 9.5, -1.4, 1.4, 0.5, 3.6), panto]), False),
    ]
    failures = 0
    for name, a, b, expect in checks:
        ok, _, _ = compare(a, b, **kw)
        mark = "ok" if ok == expect else "WRONG"
        failures += ok != expect
        print(f"{mark}: {name}: {'過' if ok else '不過'}（應該{'過' if expect else '不過'}）")
    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("before", nargs="?")
    ap.add_argument("after", nargs="?")
    ap.add_argument("--pixel", type=float, default=0.01, help="格子（m），預設 1 cm")
    ap.add_argument("--tolerance", type=float, default=0.05, help="輪廓內縮外擴不算的距離（m）")
    ap.add_argument("--blob", type=float, default=0.02, help="掉的或多的一塊到這個面積（m²）就不過")
    ap.add_argument("--min-iou", type=float, default=0.95)
    ap.add_argument("--thin", type=float, default=0.08, help="外框有一邊比這個窄（m）的細條不算（車頂的管線、窗框）")
    ap.add_argument("--skip-below", type=float, help="側面、正面不比這個高度（m）以下：列車用 1.0（轉向架、車底機箱）")
    ap.add_argument("--align", choices=["none", "ground", "centre"], default="none")
    ap.add_argument("--png", type=Path)
    ap.add_argument("--md", type=Path)
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    if not args.before or not args.after:
        ap.error("BEFORE and AFTER are needed")
    before = aligned(read_model(Path(args.before)), args.align)
    after = aligned(read_model(Path(args.after)), args.align)
    label = Path(args.after).stem + "-"
    ok, table, _ = compare(before, after, pixel=args.pixel, tolerance=args.tolerance, blob=args.blob,
                           min_iou=args.min_iou, thin=args.thin, skip_below=args.skip_below, png=args.png, label=label)
    text = "\n".join([
        f"輪廓比對：`{Path(args.before).name}`（{len(before):,} 個三角形）→ `{Path(args.after).name}`（{len(after):,} 個三角形）",
        f"容差 {args.tolerance * 100:.0f} cm、一塊 ≥ {args.blob} m² 不過（外框窄於 {args.thin * 100:.0f} cm 的細條不算）、IoU ≥ {args.min_iou}、對齊 `{args.align}`"
        + (f"、側面與正面不比 {args.skip_below} m 以下" if args.skip_below is not None else ""),
        "",
        *table,
        "",
        "全過" if ok else "有不過的方向：逐條在 REQUEST.md 寫是故意的（附理由）還是要修",
    ])
    print(text)
    if args.md:
        args.md.write_text(text + "\n", encoding="utf-8")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
