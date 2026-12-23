# Reference sources 參考來源清單

What is in the owner's private reference repository (its name:
[`ASSET_REPOSITORIES.md`](ASSET_REPOSITORIES.md)) and where to start reading
each part. Moved out of `CLAUDE.md` by decision 1906. The rules for using it
(authorized, port faithfully, the mapping table in the PR, the order to
search in) stay in [`CLAUDE.md`](../CLAUDE.md) (Project); a new source is
added here.

做新 Stage 的參考檢查時讀這份；平常不用讀。

## Implementation sources

`Ci/`, `Railway/`, `Simulator/` and `MapBuilder/` are authorized
implementation sources, not reference-only material. Check all of them:

| Directory | Start with | What it is, and its limits |
| --- | --- | --- |
| `Ci/reference_snapshot/` | | |
| `Railway/rail-reference/` | `README.md`, `INVENTORY.json`, `rights/README.md` | Taiwan and world editions of the rail website: see below |
| `Railway/site_archive_clean/` | | An older snapshot of the same Taiwan rail website: prefer `rail-reference` for new work; a tool reading this one names which one it read |
| `Railway/railway_game_reference_clean/` | `00_READ_ME_FIRST.md` | |
| `Railway/city_world_reference/` | `00_READ_ME_FIRST.md`, `source/` | |
| `Simulator/` | `REFERENCE_REFRESH_2026-10-07.md`, `SANITIZATION_REPORT.md` | then `reference_snapshot/`: simulator runtime and UI, track geometry, templates and data, 3D assets |
| `MapBuilder/` | `REFERENCE_REFRESH_2026-10-08.md`, `SANITIZATION_REPORT.md` | then `reference_snapshot/`: route and station editor behavior, map geometry and interactions, state and UI logic, styling, related data assets |
| `OpenWorld/` | `REFERENCE_REFRESH_2026-10-10.md`, `SANITIZATION_REPORT.md` | |
| `Railway/train_loop_reference_clean/` | `00_READ_ME_FIRST.md` | |
| `Railway/island_city_reference_clean/` | `00_READ_ME_FIRST.md`, `MODULE_MAP.json` | A grid city simulation: residents, jobs, land value, procedural models. It uses `Math.random()` and grid state, so port its rules and values, not its state |
| `Railway/street_scene_reference_clean/` | `00_READ_ME_FIRST.md` | A Three.js street scene: LOD building models, pedestrians and vehicles, day and night. Its OSM data keeps its ODbL attribution |
| `Railway/commuter_journey_reference_clean/` | `00_READ_ME_FIRST.md`, `REFERENCE_COMPARISON.md` | A Hong Kong metro commuter game in Three.js: crowds, queues, train doors, interchange wayfinding, station shops. It uses `Math.random()` and live input, so port it into the presentation layer, not GameCore |
| `Railway/town-scene-reference-clean/` | `00_READ_ME_FIRST.md`, `ATTRIBUTION_AND_RIGHTS.md` | A small Three.js railway town: Kenney CC0 models, a station-front shop street, weather presets. Its music has no licence text and is not used; decision in `docs/HANDOFF.md` §2 |
| `Railway/procedural_assets_reference_clean/`, `Railway/location_modeler_reference_clean/`, `Railway/night_district_reference_clean/` | each: `00_READ_ME_FIRST.md` | |
| `Railway/geo-scene-reference-clean/` (added 2026-10-20) | `00_READ_ME_FIRST.md`, `THIRD_PARTY_NOTICES.md`, `DATA_USE_NOTICES.json` | A Taiwan geographic dashboard: MOI place names and township boundaries, temples, heritage, tourism, day/night population, hazards, bus routes, schedule-driven train and bus motion. Its Ookla files are CC BY-NC-SA and not used. Which of its data beat the game's own: `docs/research/GEO_SCENE_REFERENCE_2026-10-20.md` |
| `Railway/tw3d-reference-clean/` (added 2026-10-26) | `00_READ_ME_FIRST.md`, `source/MISSING_COMPONENTS.md`, `source/THIRD_PARTY_ATTRIBUTION.md` | The Taiwan 3D city pack of release `Tai`: slop-newyork (MIT) turned into a real-scale Taipei with Taiwan-style signals, road paint, scooters, landmarks and Taipei open data. A website snapshot, not a repo; its shaders are TSL. What to take from it: `docs/research/NEXT_PRIORITIES_2026-10-12.md` §22.12 |
| `Railway/slop-taipei-reference-clean/` (added 2026-10-28) | `00_READ_ME_FIRST.md` | The two slop-taipei clean packages, both slop-newyork (MIT) turned into Taipei: shwang1979's central Taipei with hand-built landmarks, and hebe13579's Taipei basin with a sourced streetscape spec and data tools. Compared in `docs/research/NEXT_PRIORITIES_2026-10-12.md` §22.19; its landmarks rebuilt in decision 457 |
| `Railway/tdx-snapshot-2026-10/` (added 2026-10-27) | `00_READ_ME_FIRST.md`, `DATA_USE_NOTICES.json` | TDX downloads: rail line shapes, station exits and facilities, 341 days of Taiwan Railway delay reports (2025-11-20 to 2026-10-26), two days of the Kaohsiung metro station board, and a probe of which historical bus and metro paths exist |
| `Railway/tdx-bus-history-2026-10/` (added 2026-10-27) | `00_READ_ME_FIRST.md` | Samples of Taipei and Kaohsiung city bus positions and stop events, a weekday and a rest day each, cut at `$top` because the historical API cannot filter by route |
| `city_map_reference_clean/`, `power_grid_reference_clean/` (at the repository root) | `REFERENCE_COMPARISON.md`, `SANITIZATION_REPORT.md` | |

`NEXT_PRIORITIES` and `docs/HANDOFF.md` sections mean the private copies
(`CLAUDE.md`, Project).

## `Railway/rail-reference/`

Since 2026-11-16 the one directory that replaced
`Railway/taiwan-rail-reference-clean/` and
`Railway/world-rail-reference-clean/`, both removed. An old
`taiwan-rail-reference-clean/source/X` is now
`rail-reference/regions/taiwan/source/X`; the world one is
`rail-reference/regions/world/source/X`.

- **Taiwan** (`regions/taiwan/`): a newer and larger snapshot of the same
  website as `site_archive_clean`: TRA timetable of 2026-10-16, THSR fares,
  official bridge and tunnel corrections, 62 train models with sourced
  formations, 12 station complexes, terrain, and since 2026-11-23 a procedural
  landscape engine, `regions/taiwan/source/landscape-engine/`, with its record
  in `regions/taiwan/rights/SOURCE_UPDATE_2026-11-23.json`
  (`docs/research/RAIL_REFERENCE_WEBSITE_TO_GAME_2026-11-23.md`). Start with
  `source/rail-3d/README.md`, `source/data/data_provenance.json` and
  `source/app/THIRD_PARTY_NOTICES.md`.
- **World** (`regions/world/`): networks and dense timetables of 12 cities
  outside Taiwan from official GTFS and OSM, 120 train models. Start with
  `source/docs/HANDOFF-2026-10-01.md`, `source/data/route_scope.json` and
  `rights/`; each `data/*.json` keeps its own `source_notes` and licence.

## Kept elsewhere

The Meshy text-to-3D street and railway props (`meshy-batch-2026-10/`, added
2026-10-27, not yet in the game; start with its `00_READ_ME_FIRST.md`) live in
the older private assets repository, not in the reference repository.

## OpenStreetMap data of Taiwan

Places, land use, anything tagged: read a whole extract, never ask Overpass.

- The extract: osmtoday.com's `asia/taiwan.pbf`, some 350 MB; the cloud
  environment can download it, Geofabrik's is blocked. It takes a minute.
- Read it with pyosmium (`pip install osmium`, BSD 2-Clause; the owner agreed
  to it for the data tools, ARCHITECTURE decision 93).
- Why not Overpass: the public servers are often too busy (hours of 504s), and
  asking by 0.25° tiles reaches across the border (Kinmen's tile counted
  Xiamen's places).
- The commands: `tools/real-world-population/README.md`. A new tool that needs
  OSM data reads the same extract.
