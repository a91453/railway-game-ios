#!/usr/bin/env python3
"""Static architecture guard for GamePresentation modularisation (decision 2494).

Read-only scanner using only the Python 3 standard library (`python3 -I` safe).
Scans `Sources/GamePresentation/**/*.swift` (excluding `WhatsNewNext/`), strips
Swift `//` line comments, nested `/* ... */` block comments and string literals
(preserving identifiers inside `\\(...)` / `\\#(...)` interpolations), extracts
top-level `struct` / `class` / `enum` / `protocol` / `actor` / `typealias` /
`func` / `let` / `var` declarations, builds a file-to-file directed symbol
reference graph, computes Tarjan SCCs, functional-group metrics, leaf outgoing
transitive closures, what the Map3DKit module's files reach and depend on
(decisions 2501 and 2508), and literal path-coupling counts across `.github/`, `tools/`,
`Android/app/src/test/`, and `Tests/`.

Usage:
    python3 -I tools/architecture/gp_layers.py --check    # default guard mode
    python3 -I tools/architecture/gp_layers.py --summary  # human-readable table
    python3 -I tools/architecture/gp_layers.py --json     # deterministic JSON
"""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import json
import os
from pathlib import Path
import re
import sys
from typing import Any

DEFAULT_ROOT = Path(__file__).resolve().parents[2]
GP_REL_DIR = "Sources/GamePresentation"
EXCLUDED_GP_DIRS = frozenset({"WhatsNewNext"})

GROUP_ORDER: tuple[str, ...] = (
    "GameText",
    "Map3DKit",
    "GameWhatsNew",
    "CabAnnouncer",
    "AndroidScene3D",
    "Map3DLandmarks",
    "Map3DScene",
    "Map3DOther",
    "RealLine",
    "UI",
    "Other",
)

# `DisplayLanguage.swift` at the module's root, or beside the translation tables
# since decision 2483 (option A2): either one satisfies the GameText guard.
DISPLAY_LANGUAGE_FILES: tuple[str, ...] = (
    "DisplayLanguage.swift",
    "Translations/DisplayLanguage.swift",
)

# Decision 2508: the files every 3D model and landmark is built on are a module
# of their own, `Map3DKit` (cut free of the rest by decision 2501). A file in its
# folder reaches no GamePresentation file outside it, and imports only these.
MAP3D_KIT_DIR = "Map3DKit/"
MAP3D_KIT_FILES: tuple[str, ...] = (
    "Map3DKit/Map3DGeometry.swift",
    "Map3DKit/Map3DLandmarkParts.swift",
    "Map3DKit/Map3DLandmarkRegistry.swift",
    "Map3DKit/Map3DPalette.swift",
)
MAP3D_KIT_DEPENDENCIES = frozenset({"Map3DMeshData"})
MAP3D_KIT_IMPORTS = MAP3D_KIT_DEPENDENCIES | {"Foundation"}
IMPORT_RE = re.compile(
    r"^[ \t]*(?:@\w+(?:\([^)]*\))?[ \t]+)*(?:(?:public|package|internal|fileprivate|private)[ \t]+)?"
    r"import[ \t]+(?:(?:struct|class|enum|protocol|typealias|func|let|var)[ \t]+)?(\w+)",
    re.MULTILINE,
)

PATH_COUPLING_ROOTS: tuple[str, ...] = (
    ".github",
    "tools",
    "Android/app/src/test",
    "Tests",
)

PATH_COUPLING_PATTERNS: tuple[str, ...] = (
    "Sources/GamePresentation/Translations",
    "Sources/GamePresentation/Map3DKit",
    "DisplayLanguage.swift",
    "WhatsNew.swift",
    "AndroidScene3D",
)

EXCLUDED_COUPLING_PREFIXES: tuple[str, ...] = ("tools/architecture/",)

SKIP_SCAN_DIRS = frozenset({"__pycache__", ".git", ".build", "build", "node_modules"})
SKIP_SCAN_EXTS = frozenset({
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico", ".icns", ".svg",
    ".m4a", ".mp3", ".wav", ".ogg", ".flac", ".aac",
    ".glb", ".gltf", ".usdz", ".obj", ".fbx", ".m3mp", ".m3da",
    ".pdf", ".zip", ".gz", ".tar", ".xz", ".7z", ".jar", ".aar", ".apk", ".aab",
    ".so", ".dylib", ".a", ".o", ".pyc", ".pyo", ".class", ".dex",
    ".bin", ".pbf", ".twx", ".dat", ".db", ".sqlite", ".ttf", ".otf", ".woff", ".woff2",
    ".geojson", ".csv", ".tsv",
})

# Regexes tuned for C-level charset scanning in Python's re engine.
CODE_STOP_OUTER = re.compile(r'["/#]')
CODE_STOP_INTERP = re.compile(r'["/#()]')
COMMENT_STOP = re.compile(r"/\*|\*/|\n")
TOP_TOKEN_RE = re.compile(
    r"\n|[()\[\]:;=]|@[A-Za-z_][A-Za-z0-9_]*|`[A-Za-z_][A-Za-z0-9_]*`|[A-Za-z_][A-Za-z0-9_]*"
)
IDENT_FALLBACK_RE = re.compile(r"(?<![0-9A-Za-z_])[A-Za-z_][A-Za-z0-9_]*")
ASCII_NON_IDENT_TRANS = str.maketrans({
    chr(c): " "
    for c in range(128)
    if not (65 <= c <= 90 or 97 <= c <= 122 or 48 <= c <= 57 or c == 95)
})

DECLARATION_MODIFIERS = frozenset({
    "public", "internal", "open", "final", "nonisolated", "private",
    "fileprivate", "package", "indirect", "lazy", "weak", "unowned",
    "mutating", "nonmutating", "override", "required", "convenience",
    "dynamic", "static", "async", "consuming", "borrowing", "distributed",
    "isolated",
})
DECLARATION_KEYWORDS = frozenset({
    "struct", "class", "enum", "protocol", "actor", "typealias", "func", "let", "var",
})

LANDMARK_REG_CALL_RE = re.compile(r"\bMap3DLandmarkRegistration\s*\(")
LANDMARK_INFRA_FILES = frozenset({
    "Map3DLandmarkRegistry.swift",
    "Map3DLandmarkRegistryList.swift",
    "Map3DLandmarkPlinth.swift",
    "Map3DLandmarkCover.swift",
    "Map3DLandmarkInstances.swift",
    "Map3DLandmarkBridgeDecks.swift",
    "Map3DLandmarkRailDecks.swift",
    "Map3DLandmarkTerraces.swift",
    "Map3DLandmarks.swift",
    "TaiwanOverlayPackLoader.swift",
})

UI_NAME_TOKEN_RE = re.compile(
    r"(?:UI|HUD|Panel|Panels|Menu|Toolbar|Card|Sheet|Dialog|Drawer|Layout|Chrome"
    r"|Screen|Screens|Picker|Text|Display|Feedback|Guide|Help|Tutorial|Onboarding"
    r"|Board|Chart|Presenter|A11y|DynamicType|Accessibility|Settings|Preference"
    r"|View|Page|Summary|Report|Notice|Credits|Labels|FollowBar"
    r"|Screenshot|Screenshots)(?=[A-Z0-9+._]|$)"
)
NON_UI_FILES = frozenset({"StationLayout.swift"})


def strip_swift_comments_and_strings(source: str) -> tuple[str, bool]:
    """Strip Swift comments and string literals while keeping code inside interpolations.

    Handles:
    - `//` single-line comments
    - nested `/* ... /* ... */ ... */` block comments
    - single-line `"..."`, multiline `\"\"\"...\"\"\"`, and extended raw `#"..."#` /
      `#\"\"\"...\"\"\"#` string literals
    - string interpolations `\\(...)` and raw interpolations `\\#(...)`, including
      nested parentheses, comments, and nested string literals inside interpolations

    Returns `(stripped_code, balanced)` where `balanced` is `True` iff every opened
    string literal and interpolation was properly closed.
    """
    out: list[str] = []
    append = out.append
    # Stack frames:
    #   ["code", paren_depth, is_interpolation]
    #   ["str", hash_count, is_multiline]
    stack: list[list[Any]] = [["code", 0, False]]
    n = len(source)
    i = 0
    chunk_start = 0
    search_outer = CODE_STOP_OUTER.search
    search_interp = CODE_STOP_INTERP.search
    search_comment = COMMENT_STOP.search
    find = source.find
    count = source.count
    startswith = source.startswith

    while i < n:
        frame = stack[-1]
        if frame[0] == "code":
            is_interp: bool = frame[2]
            match = (search_interp if is_interp else search_outer)(source, i)
            if match is None:
                if chunk_start < n:
                    append(source[chunk_start:])
                break
            pos = match.start()
            ch = source[pos]
            if ch == "/":
                nxt = source[pos + 1] if pos + 1 < n else ""
                if nxt == "/":
                    if pos > chunk_start:
                        append(source[chunk_start:pos])
                    nl = find("\n", pos + 2)
                    if nl < 0:
                        chunk_start = n
                        break
                    append("\n")
                    i = chunk_start = nl + 1
                elif nxt == "*":
                    if pos > chunk_start:
                        append(source[chunk_start:pos])
                    depth = 1
                    i = pos + 2
                    while i < n and depth > 0:
                        cm = search_comment(source, i)
                        if cm is None:
                            i = n
                            break
                        ct = cm.group(0)
                        if ct == "/*":
                            depth += 1
                        elif ct == "*/":
                            depth -= 1
                        else:
                            append("\n")
                        i = cm.end()
                    append(" ")
                    chunk_start = i
                else:
                    i = pos + 1
            elif ch == "#":
                j = pos
                while j < n and source[j] == "#":
                    j += 1
                if j < n and source[j] == '"':
                    if pos > chunk_start:
                        append(source[chunk_start:pos])
                    hashes = j - pos
                    if startswith('"""', j):
                        multiline = True
                        i = j + 3
                    else:
                        multiline = False
                        i = j + 1
                    append(" ")
                    stack.append(["str", hashes, multiline])
                    chunk_start = i
                else:
                    i = j
            elif ch == '"':
                if pos > chunk_start:
                    append(source[chunk_start:pos])
                if startswith('"""', pos):
                    multiline = True
                    i = pos + 3
                else:
                    multiline = False
                    i = pos + 1
                append(" ")
                stack.append(["str", 0, multiline])
                chunk_start = i
            elif ch == "(":
                frame[1] += 1
                i = pos + 1
            else:  # ")" inside an interpolation
                if frame[1] == 0:
                    if pos > chunk_start:
                        append(source[chunk_start:pos])
                    stack.pop()
                    append(" ")
                    i = chunk_start = pos + 1
                else:
                    frame[1] -= 1
                    i = pos + 1
        else:
            hashes = frame[1]
            multiline = frame[2]
            closer = ('"""' if multiline else '"') + ("#" * hashes)
            esc = "\\" + ("#" * hashes)
            len_esc = len(esc)
            len_closer = len(closer)
            while i < n:
                p_close = find(closer, i)
                p_esc = find(esc, i, p_close) if p_close != -1 else find(esc, i)
                if p_close == -1 and p_esc == -1:
                    nl_c = count("\n", i)
                    if nl_c:
                        append("\n" * nl_c)
                    i = chunk_start = n
                    break
                if p_esc != -1:
                    nl_c = count("\n", i, p_esc)
                    if nl_c:
                        append("\n" * nl_c)
                    after = p_esc + len_esc
                    if after < n and source[after] == "(":
                        append(" ")
                        stack.append(["code", 0, True])
                        i = chunk_start = after + 1
                        break
                    if after < n:
                        if source[after] == "\n":
                            append("\n")
                        i = after + 1
                    else:
                        i = after
                else:
                    nl_c = count("\n", i, p_close)
                    if nl_c:
                        append("\n" * nl_c)
                    stack.pop()
                    append(" ")
                    i = chunk_start = p_close + len_closer
                    break

    return "".join(out), (len(stack) == 1)


def extract_top_level_declarations(stripped_code: str) -> set[str]:
    """Extract non-private top-level Swift declarations from stripped code.

    Matches `struct`, `class`, `enum`, `protocol`, `actor`, `typealias`, `func`,
    `let`, and `var` at brace depth 0 (excluding `private`/`fileprivate` symbols
    which cannot be referenced from other files, while keeping `private(set)` and
    `fileprivate(set)` readable declarations).
    """
    top_segments: list[str] = []
    depth = 0
    seg_start = 0
    n_code = len(stripped_code)
    pos = 0
    find = stripped_code.find
    p_open = find("{", 0)
    p_close = find("}", 0)
    while p_open != -1 or p_close != -1:
        if p_open != -1 and (p_close == -1 or p_open < p_close):
            if depth == 0:
                top_segments.append(stripped_code[seg_start:p_open])
                top_segments.append(" ; ")
            depth += 1
            pos = p_open + 1
            p_open = find("{", pos)
        else:
            if depth > 0:
                depth -= 1
                if depth == 0:
                    seg_start = p_close + 1
            pos = p_close + 1
            p_close = find("}", pos)
    if depth == 0 and seg_start < n_code:
        top_segments.append(stripped_code[seg_start:])
    top_code = "".join(top_segments)

    exported: set[str] = set()
    tokens = TOP_TOKEN_RE.findall(top_code)
    n = len(tokens)
    i = 0
    paren = 0
    bracket = 0
    pending_mods: list[str] = []
    after_colon = False

    while i < n:
        tok = tokens[i]
        if tok == "(":
            paren += 1
        elif tok == ")":
            paren = max(0, paren - 1)
        elif tok == "[":
            bracket += 1
        elif tok == "]":
            bracket = max(0, bracket - 1)
        elif paren == 0 and bracket == 0:
            if tok == ":":
                after_colon = True
                pending_mods.clear()
            elif tok == "\n":
                after_colon = False
            elif tok == ";":
                after_colon = False
                pending_mods.clear()
            elif tok.startswith("@"):
                pass
            elif tok in DECLARATION_MODIFIERS:
                # `private(set)` / `fileprivate(set)` keeps read visibility visible.
                if (
                    tok in ("private", "fileprivate")
                    and i + 3 < n
                    and tokens[i + 1] == "("
                    and tokens[i + 2] == "set"
                    and tokens[i + 3] == ")"
                ):
                    i += 4
                    continue
                pending_mods.append(tok)
                after_colon = False
            elif tok in DECLARATION_KEYWORDS and not after_colon:
                if i + 1 < n:
                    nxt = tokens[i + 1]
                    if nxt.startswith("`") and nxt.endswith("`"):
                        nxt = nxt[1:-1]
                    if (
                        nxt
                        and (nxt[0].isalpha() or nxt[0] == "_")
                        and nxt not in DECLARATION_KEYWORDS
                        and "private" not in pending_mods
                        and "fileprivate" not in pending_mods
                    ):
                        exported.add(nxt)
                pending_mods.clear()
                after_colon = False
            else:
                if tok == "=":
                    after_colon = False
                pending_mods.clear()
        i += 1
    return exported


def extract_identifiers(stripped_code: str) -> set[str]:
    """Extract identifier tokens from stripped Swift source code."""
    if stripped_code.isascii():
        return set(stripped_code.translate(ASCII_NON_IDENT_TRANS).split())
    return set(IDENT_FALLBACK_RE.findall(stripped_code))


def classify_file(rel_path: str, stripped_code: str) -> str:
    """Assign a GamePresentation Swift file (POSIX path relative to GP root) to one group."""
    name = rel_path.rsplit("/", 1)[-1]
    if rel_path == "DisplayLanguage.swift" or rel_path.startswith("Translations/"):
        return "GameText"
    if rel_path.startswith(MAP3D_KIT_DIR):
        return "Map3DKit"
    if name.startswith("WhatsNew"):
        return "GameWhatsNew"
    if name.startswith(("CabAnnouncer", "CabChime", "CabStationAudio")):
        return "CabAnnouncer"
    if name.startswith("AndroidScene3D"):
        return "AndroidScene3D"
    if (
        name.startswith("Map3D")
        and name not in LANDMARK_INFRA_FILES
        and LANDMARK_REG_CALL_RE.search(stripped_code) is not None
    ):
        return "Map3DLandmarks"
    if name == "Map3DScene.swift" or (
        name.startswith("Map3DScene") and not name.startswith("Map3DScenery")
    ):
        return "Map3DScene"
    if name.startswith("Map3D"):
        return "Map3DOther"
    if name.startswith("RealLine") or name == "DemoRealLines.swift":
        return "RealLine"
    stem = name[:-6] if name.endswith(".swift") else name
    if name not in NON_UI_FILES and UI_NAME_TOKEN_RE.search(stem) is not None:
        return "UI"
    return "Other"


def tarjan_scc(adjacency: dict[str, set[str]]) -> list[list[str]]:
    """Compute strongly connected components iteratively (deterministic order)."""
    index_counter = 0
    indices: dict[str, int] = {}
    lowlink: dict[str, int] = {}
    on_stack: set[str] = set()
    stack: list[str] = []
    sccs: list[list[str]] = []

    for start in sorted(adjacency):
        if start in indices:
            continue
        call_stack: list[tuple[str, Any]] = [(start, iter(sorted(adjacency[start])))]
        indices[start] = lowlink[start] = index_counter
        index_counter += 1
        stack.append(start)
        on_stack.add(start)

        while call_stack:
            v, it = call_stack[-1]
            try:
                w = next(it)
            except StopIteration:
                call_stack.pop()
                if call_stack:
                    parent = call_stack[-1][0]
                    if lowlink[v] < lowlink[parent]:
                        lowlink[parent] = lowlink[v]
                if lowlink[v] == indices[v]:
                    comp: list[str] = []
                    while True:
                        node = stack.pop()
                        on_stack.remove(node)
                        comp.append(node)
                        if node == v:
                            break
                    sccs.append(sorted(comp))
                continue

            if w not in indices:
                indices[w] = lowlink[w] = index_counter
                index_counter += 1
                stack.append(w)
                on_stack.add(w)
                call_stack.append((w, iter(sorted(adjacency.get(w, ())))))
            elif w in on_stack and indices[w] < lowlink[v]:
                lowlink[v] = indices[w]

    return sorted(sccs, key=lambda c: (-len(c), c[0]))


def outgoing_transitive_closure(
    adjacency: dict[str, set[str]], seeds: set[str]
) -> list[str]:
    """Return sorted nodes reachable from `seeds` via >= 1 directed edge, excluding `seeds`."""
    visited: set[str] = set(seeds)
    queue: list[str] = sorted(seeds)
    while queue:
        node = queue.pop()
        for nxt in adjacency.get(node, ()):
            if nxt not in visited:
                visited.add(nxt)
                queue.append(nxt)
    return sorted(visited - seeds)


def map3d_kit_manifest_violations(repo_root: Path) -> list[str]:
    """What `Package.swift` says of the Map3DKit target that it must not."""
    manifest = repo_root / "Package.swift"
    if not manifest.is_file():
        return []
    text = re.sub(r"//[^\n]*", "", manifest.read_text(encoding="utf-8"))
    target = re.search(r'\.target\(\s*name:\s*"Map3DKit"(.*?)(?=\.\w*[tT]arget\(\s*name:|\Z)', text, re.DOTALL)
    if target is None:
        return ["[Map3DKit] Package.swift has no Map3DKit target"]
    violations: list[str] = []
    if f'path: "{GP_REL_DIR}/{MAP3D_KIT_DIR.rstrip("/")}"' not in target.group(1):
        violations.append(f"[Map3DKit] the target's path is not {GP_REL_DIR}/{MAP3D_KIT_DIR.rstrip('/')}")
    listed = re.search(r"dependencies:\s*\[(.*?)\]", target.group(1), re.DOTALL)
    dependencies = set(re.findall(r'"(\w+)"', listed.group(1))) if listed else set()
    for name in sorted(dependencies - MAP3D_KIT_DEPENDENCIES):
        violations.append(f"[Map3DKit] forbidden target dependency in Package.swift: {name}")
    return violations


def analyze_map3d_kit(
    repo_root: Path,
    stripped_by_file: dict[str, str],
    adjacency: dict[str, set[str]],
    edge_symbols: dict[tuple[str, str], list[str]],
    sccs: list[list[str]],
) -> tuple[dict[str, Any], list[str]]:
    """Report what the Map3DKit module's files reach (decision 2508).

    Returns `(report, violations)`. Edges are top-level symbol names, so a
    member declared in another file's `extension` is not seen here; since the
    files are a module of their own, the compiler refuses that one.
    """
    kit = sorted(f for f in adjacency if f.startswith(MAP3D_KIT_DIR))
    kit_set = set(kit)
    missing = [f for f in MAP3D_KIT_FILES if f not in kit_set]
    violations: list[str] = []
    # A repository with no 3D map at all has nothing to guard.
    if kit or any(f.rsplit("/", 1)[-1].startswith("Map3D") for f in adjacency):
        if missing:
            violations.append(f"[Map3DKit] files missing: {missing}")
        violations.extend(map3d_kit_manifest_violations(repo_root))

    files: dict[str, dict[str, Any]] = {}
    for src in kit:
        for dst in sorted(adjacency[src] - kit_set):
            syms = ", ".join(edge_symbols.get((src, dst), ()))
            violations.append(f"[Map3DKit] forbidden outgoing dependency: {src} -> {dst} ({syms})")
        imports = sorted(set(IMPORT_RE.findall(stripped_by_file[src])))
        for name in imports:
            if name not in MAP3D_KIT_IMPORTS:
                violations.append(f"[Map3DKit] forbidden import: {src} imports {name}")
        files[src] = {
            "direct_outgoing_files": sorted(adjacency[src]),
            "imports": imports,
            "in_degree": sum(1 for targets in adjacency.values() if src in targets),
            "scc_size": next(len(comp) for comp in sccs if src in comp),
        }

    report = {
        "files": files,
        "missing_files": missing,
        "outside_transitive_outgoing_files": outgoing_transitive_closure(adjacency, kit_set),
    }
    return report, violations


def scan_path_coupling(repo_root: Path) -> dict[str, Any]:
    """Count files reading literal GamePresentation paths across configured roots."""
    needle_bytes = tuple((p, p.encode("utf-8")) for p in PATH_COUPLING_PATTERNS)
    roots_data: dict[str, dict[str, dict[str, Any]]] = {}
    totals: dict[str, int] = {p: 0 for p in PATH_COUPLING_PATTERNS}

    root_prefix = str(repo_root)
    if not root_prefix.endswith(os.sep):
        root_prefix += os.sep
    prefix_len = len(root_prefix)
    sep = os.sep

    for rel_root in PATH_COUPLING_ROOTS:
        root_dir = os.path.join(root_prefix, rel_root)
        per_pattern: dict[str, list[str]] = {p: [] for p in PATH_COUPLING_PATTERNS}
        if os.path.isdir(root_dir):
            for dirpath, dirnames, filenames in os.walk(root_dir):
                rel_dir = dirpath[prefix_len:]
                if sep != "/":
                    rel_dir = rel_dir.replace(sep, "/")
                rel_dir_slash = (rel_dir + "/") if rel_dir else ""
                if any(rel_dir_slash.startswith(pref) for pref in EXCLUDED_COUPLING_PREFIXES):
                    dirnames.clear()
                    continue
                dirnames[:] = [d for d in dirnames if d not in SKIP_SCAN_DIRS]
                for fn in filenames:
                    dot = fn.rfind(".")
                    if dot != -1 and fn[dot:].lower() in SKIP_SCAN_EXTS:
                        continue
                    abs_path = os.path.join(dirpath, fn)
                    rel_file = f"{rel_dir}/{fn}" if rel_dir else fn
                    if any(rel_file.startswith(pref) for pref in EXCLUDED_COUPLING_PREFIXES):
                        continue
                    try:
                        with open(abs_path, "rb") as handle:
                            data = handle.read()
                    except OSError:
                        continue
                    if b"\x00" in data[:1024]:
                        continue
                    for pat, raw_pat in needle_bytes:
                        if raw_pat in data:
                            per_pattern[pat].append(rel_file)
        roots_data[rel_root] = {}
        for pat in PATH_COUPLING_PATTERNS:
            matched = sorted(per_pattern[pat])
            roots_data[rel_root][pat] = {"count": len(matched), "files": matched}
            totals[pat] += len(matched)

    return {
        "excluded_paths": list(EXCLUDED_COUPLING_PREFIXES),
        "patterns": list(PATH_COUPLING_PATTERNS),
        "roots": roots_data,
        "totals": totals,
    }


def collect_gp_swift_files(repo_root: Path) -> list[tuple[str, Path]]:
    """Return sorted `(rel_posix_path, abs_path)` under Sources/GamePresentation excluding WhatsNewNext."""
    gp_dir = repo_root / GP_REL_DIR
    if not gp_dir.is_dir():
        return []
    found: list[tuple[str, Path]] = []
    for dirpath, dirnames, filenames in os.walk(gp_dir):
        dirnames[:] = sorted(
            d for d in dirnames if d not in EXCLUDED_GP_DIRS and d not in SKIP_SCAN_DIRS
        )
        for fn in sorted(filenames):
            if not fn.endswith(".swift"):
                continue
            abs_path = Path(dirpath) / fn
            rel_path = abs_path.relative_to(gp_dir).as_posix()
            found.append((rel_path, abs_path))
    found.sort(key=lambda item: item[0])
    return found


def build_symbol_graph(
    stripped_by_file: dict[str, str],
) -> tuple[dict[str, set[str]], dict[str, set[str]], dict[str, set[str]], dict[tuple[str, str], list[str]]]:
    """Build directed file->file symbol reference graph.

    Returns `(adjacency, file_decls, sym_owners, edge_symbols)`.
    """
    file_decls: dict[str, set[str]] = {}
    sym_owners: dict[str, set[str]] = defaultdict(set)
    for rel_path, stripped_code in stripped_by_file.items():
        decls = extract_top_level_declarations(stripped_code)
        file_decls[rel_path] = decls
        for sym in decls:
            sym_owners[sym].add(rel_path)

    all_symbols = set(sym_owners.keys())
    adjacency: dict[str, set[str]] = {rel_path: set() for rel_path in stripped_by_file}
    edge_symbols: dict[tuple[str, str], list[str]] = {}

    for rel_path, stripped_code in stripped_by_file.items():
        referenced = extract_identifiers(stripped_code) & all_symbols
        per_target: dict[str, list[str]] = defaultdict(list)
        for sym in referenced:
            for owner in sym_owners[sym]:
                if owner != rel_path:
                    adjacency[rel_path].add(owner)
                    per_target[owner].append(sym)
        for target, syms in per_target.items():
            edge_symbols[(rel_path, target)] = sorted(syms)

    return adjacency, file_decls, dict(sym_owners), edge_symbols


def analyze_repository(repo_root: Path, *, include_path_coupling: bool = True) -> dict[str, Any]:
    """Run the full GamePresentation layer analysis and architecture guards."""
    swift_files = collect_gp_swift_files(repo_root)
    all_files = [rel for rel, _ in swift_files]
    all_file_set = set(all_files)

    stripped_by_file: dict[str, str] = {}
    line_counts: dict[str, int] = {}
    file_groups: dict[str, str] = {}
    unterminated_string_files: list[str] = []

    for rel_path, abs_path in swift_files:
        raw = abs_path.read_text(encoding="utf-8")
        line_counts[rel_path] = raw.count("\n") + (1 if raw and not raw.endswith("\n") else 0)
        stripped_code, balanced = strip_swift_comments_and_strings(raw)
        if not balanced:
            unterminated_string_files.append(rel_path)
        stripped_by_file[rel_path] = stripped_code
        file_groups[rel_path] = classify_file(rel_path, stripped_code)

    adjacency, file_decls, sym_owners, edge_symbols = build_symbol_graph(stripped_by_file)
    sccs = tarjan_scc(adjacency)

    group_files: dict[str, list[str]] = {g: [] for g in GROUP_ORDER}
    unknown_group_files: list[str] = []
    for rel_path in all_files:
        grp = file_groups[rel_path]
        if grp in group_files:
            group_files[grp].append(rel_path)
        else:
            unknown_group_files.append(rel_path)

    # Inter-group directed edge counts (including intra-group diagonal).
    matrix: dict[str, dict[str, int]] = {
        src_g: {dst_g: 0 for dst_g in GROUP_ORDER} for src_g in GROUP_ORDER
    }
    for src, targets in adjacency.items():
        src_g = file_groups[src]
        for dst in targets:
            dst_g = file_groups[dst]
            matrix[src_g][dst_g] += 1

    group_stats: dict[str, dict[str, int]] = {}
    for grp in GROUP_ORDER:
        members = group_files[grp]
        member_set = set(members)
        out_edges = sum(1 for u in members for v in adjacency[u] if v not in member_set)
        internal_edges = sum(1 for u in members for v in adjacency[u] if v in member_set)
        in_edges = sum(
            1 for u, targets in adjacency.items() if u not in member_set for v in targets if v in member_set
        )
        out_target_files = len({v for u in members for v in adjacency[u] if v not in member_set})
        group_stats[grp] = {
            "files": len(members),
            "in_edges": in_edges,
            "internal_edges": internal_edges,
            "lines": sum(line_counts[f] for f in members),
            "out_edges": out_edges,
            "out_target_files": out_target_files,
        }

    # Leaf candidates: GameText and GameWhatsNew.
    game_text_set = set(group_files["GameText"])
    whats_new_set = set(group_files["GameWhatsNew"])
    game_text_direct_out = sorted(
        {v for u in game_text_set for v in adjacency.get(u, ()) if v not in game_text_set}
    )
    game_text_trans_out = outgoing_transitive_closure(adjacency, game_text_set)

    whats_new_direct_out = sorted(
        {v for u in whats_new_set for v in adjacency.get(u, ()) if v not in whats_new_set}
    )
    whats_new_trans_out = outgoing_transitive_closure(adjacency, whats_new_set)
    whats_new_non_gt_direct = sorted(set(whats_new_direct_out) - game_text_set)
    whats_new_non_gt_trans = sorted(set(whats_new_trans_out) - game_text_set)

    # Specifically inspect WhatsNew.swift as named in guard requirements.
    whats_new_file_set = {"WhatsNew.swift"} if "WhatsNew.swift" in all_file_set else set()
    whats_new_file_direct = sorted(
        {v for u in whats_new_file_set for v in adjacency.get(u, ()) if v not in whats_new_file_set}
    )
    whats_new_file_trans = outgoing_transitive_closure(adjacency, whats_new_file_set)
    whats_new_file_non_gt_direct = sorted(set(whats_new_file_direct) - game_text_set)
    whats_new_file_non_gt_trans = sorted(set(whats_new_file_trans) - game_text_set)

    # SCC summary.
    non_trivial_sccs = [comp for comp in sccs if len(comp) > 1]
    largest_scc = sccs[0] if sccs else []
    largest_scc_by_group = dict(sorted(Counter(file_groups[f] for f in largest_scc).items()))
    top_non_trivial = [
        {
            "by_group": dict(sorted(Counter(file_groups[f] for f in comp).items())),
            "sample": comp[:8],
            "size": len(comp),
        }
        for comp in non_trivial_sccs[:10]
    ]

    # Guard checks.
    violations: list[str] = []

    # 1. 100% file scan & group coverage check.
    scc_node_count = sum(len(comp) for comp in sccs)
    scc_node_union = {node for comp in sccs for node in comp}
    grouped_total = sum(group_stats[g]["files"] for g in GROUP_ORDER)
    coverage_complete = (
        len(all_files) > 0
        and set(adjacency.keys()) == all_file_set
        and set(file_groups.keys()) == all_file_set
        and set(file_decls.keys()) == all_file_set
        and grouped_total == len(all_files)
        and not unknown_group_files
        and scc_node_count == len(all_files)
        and scc_node_union == all_file_set
        and not unterminated_string_files
    )
    if not all_files:
        violations.append(f"[coverage] no Swift files found under {GP_REL_DIR}")
    if unknown_group_files:
        violations.append(f"[coverage] unknown group files: {sorted(unknown_group_files)}")
    if grouped_total != len(all_files) or scc_node_count != len(all_files) or scc_node_union != all_file_set:
        violations.append(
            f"[coverage] partition mismatch: files={len(all_files)} grouped={grouped_total} scc_nodes={scc_node_count}"
        )
    if unterminated_string_files:
        violations.append(f"[coverage] unterminated string literals in: {sorted(unterminated_string_files)}")

    # 2. GameText leaf non-regression guard.
    has_display_language = any(f in game_text_set for f in DISPLAY_LANGUAGE_FILES)
    game_text_outgoing_zero = (
        has_display_language
        and len(game_text_direct_out) == 0
        and len(game_text_trans_out) == 0
    )
    if not has_display_language:
        violations.append("[GameText] DisplayLanguage.swift missing from GameText group")
    for u in sorted(game_text_set):
        for v in sorted(adjacency.get(u, ())):
            if v not in game_text_set:
                syms = ", ".join(edge_symbols.get((u, v), ()))
                violations.append(f"[GameText] forbidden outgoing dependency: {u} -> {v} ({syms})")
    if game_text_trans_out and not game_text_direct_out:
        violations.append(f"[GameText] forbidden transitive outgoing dependencies: {game_text_trans_out}")

    # 3. WhatsNew.swift / GameWhatsNew P2 boundary guard.
    whats_new_non_gt_zero = (
        "WhatsNew.swift" in whats_new_set
        and len(whats_new_non_gt_direct) == 0
        and len(whats_new_non_gt_trans) == 0
        and len(whats_new_file_non_gt_direct) == 0
        and len(whats_new_file_non_gt_trans) == 0
    )
    if "WhatsNew.swift" not in whats_new_set:
        violations.append("[GameWhatsNew] WhatsNew.swift missing from GameWhatsNew group")
    for u in sorted(whats_new_set):
        for v in sorted(adjacency.get(u, ())):
            if v not in whats_new_set and v not in game_text_set:
                syms = ", ".join(edge_symbols.get((u, v), ()))
                violations.append(
                    f"[GameWhatsNew] forbidden non-GameText dependency: {u} -> {v} ({syms})"
                )
    if whats_new_non_gt_trans and not whats_new_non_gt_direct:
        violations.append(
            f"[GameWhatsNew] forbidden non-GameText transitive dependencies: {whats_new_non_gt_trans}"
        )

    # 4. The Map3DKit module (decision 2508).
    map3d_kit, map3d_kit_violations = analyze_map3d_kit(
        repo_root, stripped_by_file, adjacency, edge_symbols, sccs
    )
    violations.extend(map3d_kit_violations)

    path_coupling = scan_path_coupling(repo_root) if include_path_coupling else None

    return {
        "checks": {
            "coverage_complete": coverage_complete,
            "game_text_outgoing_zero": game_text_outgoing_zero,
            "map3d_kit_closed": not map3d_kit_violations,
            "passed": len(violations) == 0,
            "violations": sorted(violations),
            "whats_new_non_game_text_outgoing_zero": whats_new_non_gt_zero,
        },
        "groups": group_stats,
        "inter_group_matrix": matrix,
        "leaf_candidates": {
            "GameText": {
                "direct_outgoing_files": game_text_direct_out,
                "file_count": len(game_text_set),
                "files": sorted(game_text_set),
                "transitive_outgoing_files": game_text_trans_out,
            },
            "GameWhatsNew": {
                "direct_outgoing_files": whats_new_direct_out,
                "file_count": len(whats_new_set),
                "files": sorted(whats_new_set),
                "non_game_text_direct_outgoing_files": whats_new_non_gt_direct,
                "non_game_text_transitive_outgoing_files": whats_new_non_gt_trans,
                "transitive_outgoing_files": whats_new_trans_out,
            },
        },
        "map3d_kit": map3d_kit,
        "path_coupling": path_coupling,
        "scc": {
            "largest_scc_by_group": largest_scc_by_group,
            "largest_scc_size": len(largest_scc),
            "non_trivial_count": len(non_trivial_sccs),
            "non_trivial_sizes": [len(comp) for comp in non_trivial_sccs],
            "top_non_trivial": top_non_trivial,
            "total_sccs": len(sccs),
        },
        "summary": {
            "declared_symbols": len(sym_owners),
            "excluded_dirs": sorted(EXCLUDED_GP_DIRS),
            "group_order": list(GROUP_ORDER),
            "total_edges": sum(len(targets) for targets in adjacency.values()),
            "total_files": len(all_files),
            "total_lines": sum(line_counts.values()),
            "unterminated_string_files": sorted(unterminated_string_files),
        },
    }


def format_summary(report: dict[str, Any]) -> str:
    """Format a concise human-readable summary table."""
    s = report["summary"]
    scc = report["scc"]
    leaves = report["leaf_candidates"]
    checks = report["checks"]
    coupling = report["path_coupling"]

    lines: list[str] = [
        "=== GamePresentation Architecture Guard Summary (Decision 2494) ===",
        (
            f"Files: {s['total_files']:,}  Lines: {s['total_lines']:,}  "
            f"Top-level symbols: {s['declared_symbols']:,}  Directed edges: {s['total_edges']:,}"
        ),
        (
            f"SCCs: {scc['total_sccs']:,} total, {scc['non_trivial_count']} non-trivial (>1), "
            f"largest SCC: {scc['largest_scc_size']} files"
        ),
        "",
        "Functional Groups:",
        f"{'Group':<16} {'Files':>6} {'Lines':>8} {'OutEdge':>8} {'OutTgt':>7} {'InEdge':>7} {'IntEdge':>8}",
        "-" * 66,
    ]
    for grp in GROUP_ORDER:
        g = report["groups"][grp]
        lines.append(
            f"{grp:<16} {g['files']:>6} {g['lines']:>8,} {g['out_edges']:>8} "
            f"{g['out_target_files']:>7} {g['in_edges']:>7} {g['internal_edges']:>8}"
        )

    gt = leaves["GameText"]
    wn = leaves["GameWhatsNew"]
    lines.extend([
        "",
        "Leaf Candidate Outgoing Dependencies (within GamePresentation):",
        (
            f"  GameText ({gt['file_count']} files): "
            f"direct={len(gt['direct_outgoing_files'])}, "
            f"transitive={len(gt['transitive_outgoing_files'])}"
        ),
        (
            f"  GameWhatsNew ({wn['file_count']} files): "
            f"direct={len(wn['direct_outgoing_files'])}, "
            f"transitive={len(wn['transitive_outgoing_files'])}, "
            f"non-GameText direct={len(wn['non_game_text_direct_outgoing_files'])}, "
            f"non-GameText transitive={len(wn['non_game_text_transitive_outgoing_files'])}"
        ),
    ])

    kit = report["map3d_kit"]
    lines.extend([
        "",
        "Map3DKit Module (decision 2508; reaches no GamePresentation file outside it):",
        f"  {'File':<38} {'InDeg':>6} {'OutDeg':>7} {'SCC':>5}  Imports",
    ])
    for name, k in kit["files"].items():
        lines.append(
            f"  {name:<38} {k['in_degree']:>6} {len(k['direct_outgoing_files']):>7} "
            f"{k['scc_size']:>5}  {', '.join(k['imports']) or 'none'}"
        )
    for name in kit["missing_files"]:
        lines.append(f"  {name:<38} (missing)")
    lines.append(f"  Outside the module: transitive={len(kit['outside_transitive_outgoing_files'])}")
    lines.extend([
        "",
        "Inter-Group Reference Matrix (rows = src, cols = dst):",
    ])

    short = {g: g[:7] for g in GROUP_ORDER}
    lines.append(f"{'src \\ dst':<15} " + " ".join(f"{short[g]:>7}" for g in GROUP_ORDER))
    for src_g in GROUP_ORDER:
        row = report["inter_group_matrix"][src_g]
        lines.append(f"{src_g:<15} " + " ".join(f"{row[dst_g]:>7}" for dst_g in GROUP_ORDER))

    lines.extend([
        "",
        "Source Path Coupling (file counts reading literal paths; excludes tools/architecture/):",
        f"{'Pattern':<40} " + " ".join(f"{r:>12}" for r in PATH_COUPLING_ROOTS) + f" {'Total':>7}",
        "-" * (41 + 13 * len(PATH_COUPLING_ROOTS) + 8),
    ])
    for pat in PATH_COUPLING_PATTERNS:
        counts = [coupling["roots"][r][pat]["count"] for r in PATH_COUPLING_ROOTS]
        total = coupling["totals"][pat]
        lines.append(
            f"{pat:<40} " + " ".join(f"{c:>12}" for c in counts) + f" {total:>7}"
        )

    status = "PASS" if checks["passed"] else f"FAIL ({len(checks['violations'])} violation(s))"
    lines.extend(["", f"Guard status: {status}"])
    for violation in checks["violations"]:
        lines.append(f"  - {violation}")
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Static layering, SCC, leaf-boundary and path-coupling guard for GamePresentation."
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--check",
        action="store_true",
        help="Run architecture boundary guards and exit non-zero on violation (default).",
    )
    mode.add_argument(
        "--summary",
        action="store_true",
        help="Print concise human-readable architecture summary table.",
    )
    mode.add_argument(
        "--json",
        action="store_true",
        help="Print deterministically sorted JSON report.",
    )
    parser.add_argument(
        "--root",
        default=str(DEFAULT_ROOT),
        help="Repository root directory (defaults to this script's checkout).",
    )
    args = parser.parse_args(argv)
    need_coupling = bool(args.json or args.summary)
    report = analyze_repository(Path(args.root).resolve(), include_path_coupling=need_coupling)

    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True, ensure_ascii=False))
        return 0

    if args.summary:
        print(format_summary(report))
        return 0

    # Default mode: --check
    checks = report["checks"]
    s = report["summary"]
    scc = report["scc"]
    gt = report["leaf_candidates"]["GameText"]
    wn = report["leaf_candidates"]["GameWhatsNew"]
    if checks["passed"]:
        print(
            "OK: GamePresentation architecture guard passed "
            f"(files={s['total_files']}, lines={s['total_lines']}, "
            f"largest_scc={scc['largest_scc_size']}, "
            f"GameText_out={len(gt['transitive_outgoing_files'])}, "
            f"WhatsNew_non_GameText_out={len(wn['non_game_text_transitive_outgoing_files'])}, "
            f"Map3DKit_out={len(report['map3d_kit']['outside_transitive_outgoing_files'])}, "
            "coverage=100%)."
        )
        return 0

    print("FAIL: GamePresentation architecture guard violations detected:", file=sys.stderr)
    for violation in checks["violations"]:
        print(f"  - {violation}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
