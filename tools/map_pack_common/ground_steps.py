"""The ground of a map of Japan cut along the prefectures, step by step
(moved out of `tools/kansai-map/build_kansai_ground.py`, decision 1839).
It makes nothing new: every step is a tool Japan's first map already uses,
pointed at the region (`retarget`), so the maps' ground is made the same
way and a fix to a tool mends them all.

A region's own tool (`build_kansai_ground.py`, `build_tokyo_ground.py`) is
a module of names, and `GroundBuilder` reads them when it runs, so a name
set after the import (`--osm-from`, a test's) counts:

| name | what |
|---|---|
| `NAME`, `SLUG` | the map's name (`Kansai`) and its files' (`kansai`) |
| `HERE`, `PACK`, `RECORD` | the tool's folder, the base pack's, the record of what was read |
| `TASK`, `DECISION` | the record's and the reports' heading |
| `EXTRACTS`, `EXTRACT_URL`, `OSM_FROM` | the OpenStreetMap extracts, where they are, and where they came from when not from there |
| `MARGIN` | how far past the map the extract is cut, in degrees |
| `CHECKS`, `AIRPORTS`, `DEM_WORKERS` | the summits the heights are checked at, the airports expected, tiles at once |
| `STEPS`, `REFRESH`, `MAKES` | the steps in order, a month's, and what each makes (`makes`) |
| `region()`, `packs()` | the region's two files |
| `write_manifest(pack)`, `problems_of(pack)` | `pack.json`, and what the region's checker finds |
| `step_<name>`, `retarget`, `record` | the methods here, or the region's own in their place |
"""
import datetime
import hashlib
import json
import os
import shutil
import subprocess
import sys
import urllib.request

import gsi_tiles
import pack_config
import prefecture_borders

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
REPO = os.path.dirname(TOOLS)
for _folder in ("fukuoka-map", "overseas-map", "basemap", "real-world-population", "hk-map", "census-grid", "airfields",
                "no-build-land"):
    sys.path.insert(0, os.path.join(TOOLS, _folder))

STEPS = ("extract", "people", "basemap", "buildings", "land", "dem", "grids", "split", "check")
# What a month's newer OpenStreetMap makes again (`refresh`).
REFRESH = ("extract", "basemap", "buildings", "land", "split", "check")
DRY_RUN = "--dry-run"


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def run(*command):
    print("$ " + " ".join(command), flush=True)
    subprocess.run(command, check=True)


def shown(path):
    return os.path.relpath(path, REPO) if path.startswith(REPO + os.sep) else path


class GroundBuilder:
    """The ground of the region whose module of names is `m`."""

    def __init__(self, m):
        self.m = m

    # MARK: The region

    def extent(self):
        return self.m.region()["extent"]

    def box(self):
        """The extract's box (west, south, east, north): the map and
        `MARGIN` round it."""
        return pack_config.margin_box(self.extent(), self.m.MARGIN)

    def grid_corner(self):
        """The heights' grid's corner and the cell it is cut from: the map's
        north-west corner on the 30 arc-second lattice."""
        e = self.extent()
        return {"north": e["north"], "west": e["west"], "cellDegrees": 1 / 120}

    def parts(self):
        """`split_prefectures.PARTS` for the region: the base's folder and
        prefectures first, then each part's."""
        packs = self.m.packs()
        return tuple((pack["folder"], pack_config.label_of(pack)) for pack in [packs["base"]] + packs["parts"])

    def extract_path(self, work):
        return os.path.join(work, f"{self.m.SLUG}-map.pbf")

    def makes(self):
        """What each step makes, by its name: (work, pack) to paths."""
        in_pack = {"people": ("population.json",), "basemap": ("basemap.pmtiles",), "buildings": ("buildings.pmtiles",),
                   "land": ("airfields.json", "no_build.json"), "grids": ("heights.dat", "water.json", "terrain.pmtiles")}
        found = {step: (lambda names: lambda work, pack: [os.path.join(pack, name) for name in names])(names)
                 for step, names in in_pack.items()}
        found.update({
            "extract": lambda work, pack: [self.extract_path(work), os.path.join(work, "admin4.pbf")],
            "dem": lambda work, pack: [os.path.join(work, "gsi", ".done")],
            "split": lambda work, pack: [os.path.join(os.path.dirname(os.path.abspath(pack)), folder, "basemap.pmtiles")
                                         for folder, _ in self.parts()[1:]],
            "check": lambda work, pack: [],
        })
        return found

    def record(self, name, entry):
        """What a step read, in the region's `RECORD`."""
        sources = {"task": self.m.TASK, "decision": self.m.DECISION, "inputs": {}}
        if os.path.exists(self.m.RECORD):
            with open(self.m.RECORD, encoding="utf-8") as f:
                sources = json.load(f)
        sources["inputs"][name] = entry
        with open(self.m.RECORD, "w", encoding="utf-8") as f:
            json.dump(sources, f, ensure_ascii=False, separators=(",", ":"))
            f.write("\n")

    def retarget(self):
        """Japan's first map's ground tools pointed at the region: they read
        the map's box, places to begin, parts and manifest from their own
        modules when they run, so those are set here. Returns the modules."""
        import build_fukuoka_ground
        import build_fukuoka_rail
        import split_prefectures
        build_fukuoka_rail.EXTENT = dict(self.extent())
        build_fukuoka_rail.STARTS = [dict(start) for start in self.m.region()["starts"]]
        build_fukuoka_rail.OLDER = []
        build_fukuoka_rail.EARLIER = []
        build_fukuoka_rail.write_manifest = self.m.write_manifest
        build_fukuoka_ground.GRID_CORNER = self.m.grid_corner()
        build_fukuoka_ground.BOX = self.m.box()
        build_fukuoka_ground.TITLE = self.m.NAME
        build_fukuoka_ground.CHECKS = self.m.CHECKS
        build_fukuoka_ground.DOWNLOADED = datetime.date.today().isoformat()
        build_fukuoka_ground.RECORD = self.m.RECORD
        build_fukuoka_ground.record = self.m.record
        split_prefectures.PARTS = self.m.parts()
        if not hasattr(split_prefectures, "one_prefecture_borders"):
            split_prefectures.one_prefecture_borders = split_prefectures.borders
        packs = self.m.packs()
        if any(len(pack_config.prefectures_of(pack)) > 1 for pack in [packs["base"]] + packs["parts"]):
            split_prefectures.borders = lambda extract: prefecture_borders.pack_shapes(
                extract, packs, self.extent(), split_prefectures.SIMPLIFY)
        else:
            split_prefectures.borders = split_prefectures.one_prefecture_borders
        return build_fukuoka_ground, build_fukuoka_rail, split_prefectures

    def cut_from(self):
        names = " and ".join(self.m.EXTRACTS)
        return ((self.m.OSM_FROM or self.m.EXTRACT_URL.format(name=names)) + " (osmium merge), cut with osmium extract -b "
                + ",".join(f"{v:g}" for v in self.m.box()) + " -s smart")

    # MARK: The steps

    def commands(self, work):
        """The `osmium` commands of `extract`. The prefectures' borders are
        taken whole from the merged extract: `osmium extract` cuts a box's
        relations."""
        merged = os.path.join(work, "merged.pbf")
        return (
            ("osmium", "merge", *[os.path.join(work, name) for name in self.m.EXTRACTS], "-o", merged, "--overwrite"),
            ("osmium", "extract", "-b", ",".join(f"{v:g}" for v in self.m.box()), "-s", "smart", "-o", self.extract_path(work),
             merged, "--overwrite"),
            ("osmium", "tags-filter", "-o", os.path.join(work, "admin4.pbf"), merged, "r/admin_level=4", "--overwrite"),
        )

    def step_extract(self, work, pack):
        for name in self.m.EXTRACTS:
            path = os.path.join(work, name)
            if not os.path.exists(path):
                print(f"fetching {self.m.EXTRACT_URL.format(name=name)}", flush=True)
                urllib.request.urlretrieve(self.m.EXTRACT_URL.format(name=name), path)
        for command in self.commands(work):
            run(*command)
        for name in self.m.EXTRACTS:
            self.m.record(name + " (the ground)", {
                "sha256": sha256(os.path.join(work, name)), "from": self.m.OSM_FROM or self.m.EXTRACT_URL.format(name=name),
                "licence": "ODbL 1.0, © OpenStreetMap contributors"})

    def step_people(self, work, pack):
        import japan_census_grid
        zips = os.path.join(work, "estat")
        os.makedirs(zips, exist_ok=True)
        census_record = os.path.join(zips, "japan_sources.json")
        previous = japan_census_grid.RECORD
        japan_census_grid.RECORD = census_record
        try:
            japan_census_grid.main(["fetch", pack, zips])
            japan_census_grid.main(["build", zips, pack])
        finally:
            japan_census_grid.RECORD = previous
        if os.path.exists(census_record):
            with open(census_record, encoding="utf-8") as f:
                self.m.record("e-Stat census", json.load(f))

    def step_basemap(self, work, pack):
        import build_basemap
        import overseas_ground
        self.m.retarget()
        e = self.extent()
        build_basemap.SEA_MARGIN = 0.05
        build_basemap.main(self.extract_path(work), os.path.join(pack, "basemap.pmtiles"), name=f"{self.m.NAME} base map",
                           center=(round((e["west"] + e["east"]) / 2, 2), round((e["south"] + e["north"]) / 2, 2), 10),
                           coastline=overseas_ground.coast_in_box(self.m.box()))

    def step_buildings(self, work, pack):
        import build_hk_buildings as hk
        import overseas_buildings
        use_of = dict(hk.USE_OF, agricultural="agricultural", roof="transportation")
        overseas_buildings.make(
            self.extract_path(work), pack, dict(self.extent()), title=f"{self.m.NAME} building footprints", use_of=use_of,
            report_path=os.path.join(self.m.HERE, f"{self.m.SLUG}_buildings.json"), extract_from=self.m.cut_from(),
            decision=self.m.DECISION, write_manifest=self.m.write_manifest)

    def step_land(self, work, pack):
        import build_airfields
        import build_no_build
        source = self.extract_path(work)
        build_airfields.main(source, os.path.join(pack, "airfields.json"))
        build_no_build.main(source, os.path.join(pack, "no_build.json"))
        with open(os.path.join(pack, "airfields.json"), encoding="utf-8") as f:
            text = f.read()
        missing = [f"{code} ({name})" for code, name in self.m.AIRPORTS.items() if code not in text]
        if missing:
            print("airfields.json does not name " + ", ".join(missing) + ": look at what OpenStreetMap tags them", flush=True)

    def step_dem(self, work, pack):
        import fetch_gsi_dem
        self.m.retarget()
        fetch_gsi_dem.WORKERS = self.m.DEM_WORKERS
        fetch_gsi_dem.main(os.path.join(work, "gsi"))

    def step_grids(self, work, pack):
        ground, _, _ = self.m.retarget()
        ground.grids(os.path.join(work, "gsi"), self.extract_path(work), pack)

    def step_split(self, work, pack):
        _, _, split = self.m.retarget()
        with open(os.path.join(pack, "pack.json"), encoding="utf-8") as f:
            cut = any("/" in name for name in json.load(f)["files"])
        report = {}
        # The first cut takes both files at once; parts cut already
        # (`refresh`) are cut again a file at a time, `split.main` stopping
        # otherwise.
        for name in split.FILES if cut else (None,):
            report.update(split.main(os.path.join(work, "admin4.pbf"), os.path.dirname(os.path.abspath(pack)), name))
        self.m.record("the parts", report)

    def step_check(self, work, pack):
        manifest = self.m.write_manifest(pack)
        print(f"pack.json: {len(manifest['files'])} files, {manifest['bytes'] / 1e6:.1f} MB", flush=True)
        problems = self.m.problems_of(pack)
        for problem in problems:
            print(problem)
        if problems:
            sys.exit(f"{len(problems)} problems")
        print(f"The {self.m.NAME} map's files agree.")

    # MARK: The command

    def dem_tiles(self):
        """How many tiles `dem` asks GSI for at most: (10 m, 5 m), the ones
        `fetch_gsi_dem.tiles` lists."""
        edges = pack_config.edges(self.extent())
        return len(gsi_tiles.tiles_in(edges, gsi_tiles.TEN_ZOOM)), len(gsi_tiles.tiles_in(edges, gsi_tiles.FIVE_ZOOM))

    def plan(self, work, pack):
        e, b = self.extent(), self.m.box()
        print(f"The map: N{e['north']} S{e['south']} W{e['west']} E{e['east']}; the extract's box {','.join(f'{v:g}' for v in b)}")
        corner = self.m.grid_corner()
        print(f"The heights' grid from {corner['north']}°N {corner['west']}°E; checked at " + ", ".join(
            f"{name} ({height} m)" for name, (_, _, height) in self.m.CHECKS))
        print("The parts: " + ", ".join(f"{folder} ({prefecture})" for folder, prefecture in self.m.parts()))
        ten, five = self.dem_tiles()
        print(f"GSI's elevation tiles: at most {ten} of 10 m and {five} of 5 m (the sea's are not asked for)")
        needs = {"osmium (the command)": shutil.which("osmium") is not None}
        for module in ("osmium", "numpy", "PIL", "imagecodecs", "shapely"):
            try:
                __import__(module)
                needs[module] = True
            except ImportError:
                needs[module] = False
        print("This machine has: " + ", ".join(f"{name} {'yes' if there else 'NO'}" for name, there in needs.items()))
        for step in self.m.STEPS:
            made = self.m.MAKES[step](work, pack)
            state = "always" if not made else "made" if all(os.path.exists(path) for path in made) else "to make"
            print(f"  {step}: {state}" + (": " + ", ".join(shown(path) for path in made) if made else ""))
        return needs

    def dry_run(self, names, work, pack):
        """What `names`' steps would run and write; touches nothing."""
        self.plan(work, pack)
        for name in names:
            print(f"== {name}: would run")
            if name == "extract":
                for extract in self.m.EXTRACTS:
                    if not os.path.exists(os.path.join(work, extract)):
                        print(f"   fetch {self.m.EXTRACT_URL.format(name=extract)}")
                for command in self.commands(work):
                    print("   $ " + " ".join(command))
            for path in self.m.MAKES[name](work, pack):
                print(f"   write {shown(path)}")
        print("Dry run: nothing fetched, nothing written.")

    def main(self, argv):
        argv = list(argv)
        dry = DRY_RUN in argv
        if dry:
            argv.remove(DRY_RUN)
        if "--osm-from" in argv:
            at = argv.index("--osm-from")
            if not argv[at + 1:at + 2]:
                sys.exit(self.m.__doc__)
            self.m.OSM_FROM = argv[at + 1]
            del argv[at:at + 2]
        if not argv or argv[0] not in tuple(self.m.STEPS) + ("all", "refresh", "plan") or len(argv) > 3 or argv == ["refresh"]:
            sys.exit(self.m.__doc__)
        work = os.path.abspath(argv[1]) if len(argv) > 1 else os.path.join(REPO, f".{self.m.SLUG}-work")
        pack = os.path.abspath(argv[2]) if len(argv) > 2 else self.m.PACK

        def is_made(name):
            made = self.m.MAKES[name](work, pack)
            return bool(made) and all(os.path.exists(path) for path in made)

        if argv[0] == "plan":
            self.plan(work, pack)
            return
        if dry:
            self.dry_run([name for name in self.m.STEPS if not is_made(name)] if argv[0] == "all"
                         else self.m.REFRESH if argv[0] == "refresh" else [argv[0]], work, pack)
            return
        os.makedirs(work, exist_ok=True)
        steps = {name: getattr(self.m, "step_" + name) for name in self.m.STEPS}
        if argv[0] == "refresh":
            for name in self.m.REFRESH:
                print(f"== {name}", flush=True)
                steps[name](work, pack)
            return
        if argv[0] != "all":
            steps[argv[0]](work, pack)
            return
        for name in self.m.STEPS:
            if is_made(name):
                print(f"== {name}: made already", flush=True)
                continue
            print(f"== {name}", flush=True)
            steps[name](work, pack)
            if name == "dem":
                open(os.path.join(work, "gsi", ".done"), "w").close()
