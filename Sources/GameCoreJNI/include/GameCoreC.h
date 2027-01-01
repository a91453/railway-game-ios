// GameCore's C interface (decision 1117, Android Spike 2). The functions
// are written in Swift (Sources/GameCoreC/GameCoreC.swift, each exported
// with `@c` under the name here); keep the two files' signatures the same.
//
// A world is a handle from rg_world_load, freed with rg_world_free. One
// thread at a time uses a handle. Places are degrees, longitude first.
#ifndef GAMECORE_C_H
#define GAMECORE_C_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// How many doubles rg_world_trains writes for a train: its number,
// longitude, latitude, bearing (degrees clockwise from north) and state
// (1 on its way to a stop, 0 waiting at one; plus 2 running empty).
#define RG_TRAIN_STRIDE 5

// Reads a save file (JSON); NULL with the reason in `error` when it cannot.
void *rg_world_load(const uint8_t *json, int64_t length, char *error, int64_t error_capacity);
void rg_world_free(void *world);

// How much game time a tick is, in tenths of a second: 0 (paused), 1, 10,
// 60, 600, 1200 or 6000. 1 when set, 0 for any other number.
int32_t rg_world_set_speed(void *world, int32_t tenths_per_tick);
// Lets `ticks` ticks run. 1 when it ran, 0 when it could not.
int32_t rg_world_advance(void *world, int32_t ticks);
// Game time in seconds since the game's first midnight.
int64_t rg_world_seconds(void *world);

// The middle of the map on the Earth. 0 for a blank map.
int32_t rg_world_anchor(void *world, double *longitude, double *latitude);
// Writes at most `capacity` trains (RG_TRAIN_STRIDE doubles each) and gives
// how many are on the track.
int32_t rg_world_trains(void *world, double *out, int32_t capacity);
// Every piece of track: its point count, then longitude and latitude of
// each point. Gives the doubles needed; writes only when `capacity` holds
// them all.
int64_t rg_world_tracks(void *world, double *out, int64_t capacity);
int32_t rg_world_station_count(void *world);
// 1 for a station, 2 for a depot, 0 for none. The name is UTF-8, closed
// with a zero, cut to `capacity`.
int32_t rg_world_station(void *world, int32_t index, double *longitude, double *latitude, char *name, int32_t capacity);

// Decision 1184 (Android Spike 3) + Decision 1185 (Material Detail & Day-Night):
// 3D scene bridge for Google Filament. Right-handed metres relative to the
// scene origin (x east, y up, z south).
#define RG_TRAIN_3D_STRIDE 8
#define RG_VERTEX_3D_BYTES 36
#define RG_LIGHTING_3D_FLOATS 32

// The 3D scene origin in world units (1/64 m). 1 on success, 0 on null handle.
int32_t rg_world_scene_origin(void *world, double *origin_x, double *origin_y);
// Simulation time of day in seconds since midnight [0, 86400), including sub-second tenths.
double rg_world_time_of_day(void *world);
// Writes RG_LIGHTING_3D_FLOATS floats of sun, hemisphere ambient, sky/fog,
// night factor, and colour grade for the world's clock. 1 on success, 0 on null handle.
int32_t rg_world_lighting_3d(void *world, float *out);
// Writes at most `capacity` trains (RG_TRAIN_3D_STRIDE floats each: id, x, y,
// z, yawRadians, state, cars, carPitchMetres) and returns total placed trains.
int32_t rg_world_trains_3d(void *world, float *out, int32_t capacity);
// Builds (or reuses cached) static 3D scene mesh around (center_x, center_z)
// with detail radius `radius_metres`. Writes vertex/index counts; copies into
// `out_vertices` (RG_VERTEX_3D_BYTES each) and `out_indices` when non-NULL and
// capacities suffice. Returns 1 on success, 0 on null handle.
int32_t rg_world_scene_mesh(
    void *world,
    float center_x,
    float center_z,
    float radius_metres,
    void *out_vertices,
    int32_t vertex_capacity,
    uint32_t *out_indices,
    int32_t index_capacity,
    int32_t *out_vertex_count,
    int32_t *out_index_count
);
// Decision 2403: the tunnels within `radius_metres` of (center_x, center_z), which the
// mesh leaves out: for each, its number of points, which ends open into the daylight
// (1 its first point, 2 its last, 3 both), then x, y, z of each point at the rails.
// Writes only when `capacity` (floats) suffices; returns how many floats there are.
int64_t rg_world_tunnels_3d(void *world, float center_x, float center_z, float radius_metres, float *out, int64_t capacity);
// Decision 2461: where every tunnel of the world opens into the daylight: x, y, z
// of the rails there, in the metres and from the origin of rg_world_scene_mesh.
// Writes only when `capacity` (floats) suffices; returns how many floats there are.
int64_t rg_world_tunnel_openings(void *world, float *out, int64_t capacity);

// Decision 2289: the station landmarks standing on the drawn land (Hakata's,
// Kyoto's: the 3D packs' own buildings), whose stations rg_world_scene_mesh then
// draws without the generic canopy, and without the generic platforms they
// have of their own. `values` holds them one after another, each
// RG_SUPPRESSED_STATION_HEAD doubles (latitude, longitude, base height, sink,
// platforms RG_SUPPRESS_PLATFORMS_*, rail height or NaN, highest rail over the
// foot or NaN, platform reach, corner count) and then each corner of its convex
// outline, metres east and south of its place. In place of those told before;
// count 0 for none. 1 when they are others than before, 0 when the same, -1 for
// no world or numbers that are not that (nothing changes). Never saved.
#define RG_SUPPRESSED_STATION_HEAD 9
#define RG_SUPPRESS_PLATFORMS_NONE 0
#define RG_SUPPRESS_PLATFORMS_ELEVATED 1
#define RG_SUPPRESS_PLATFORMS_ALL 2
int32_t rg_world_set_suppressed_stations(void *world, const double *values, int32_t count);
// For each of them, in their order, the scene height of the drawn rails its own
// go on, NaN where it stands on the ground. Writes at most `capacity`; gives how
// many there are.
int32_t rg_world_suppressed_station_rails(void *world, float *out, int32_t capacity);

#define RG_ECONOMY_SUMMARY_STRIDE 16
#define RG_LINE_INFO_STRIDE 20
#define RG_LINE_STOP_STRIDE 6
#define RG_STATION_DETAIL_STRIDE 16
#define RG_STATION_ARRIVAL_STRIDE 8

int32_t rg_world_economy_summary(const void *world, int64_t *out, int32_t count);
int32_t rg_world_stations_scene_pos(const void *world, float *out, int32_t float_count);
int32_t rg_world_line_count(const void *world);
int32_t rg_world_line_info(
    const void *world,
    int32_t index,
    int64_t *out,
    int32_t out_count,
    char *name_out,
    int32_t name_cap,
    char *code_out,
    int32_t code_cap
);
int32_t rg_world_line_stops(
    const void *world,
    int32_t line_index,
    int64_t *out,
    int32_t out_count,
    int32_t max_stops
);
int32_t rg_world_station_detail(
    const void *world,
    int32_t station_index,
    int64_t *out,
    int32_t out_count,
    float *scene_xyz_out
);
int32_t rg_world_station_lines(
    const void *world,
    int32_t station_index,
    int32_t *out_line_indices,
    int32_t max_count
);
int32_t rg_world_station_arrivals(
    const void *world,
    int32_t station_index,
    int64_t *out,
    int32_t out_count,
    int32_t max_arrivals
);

// Decision 1253 (Android Phase 4B): interactive build catalog, line dispatch,
// fleet control, SavedGame export, and Taiwan new-game world creation.
#define RG_CATALOG_LINE_STRIDE 8
#define RG_LINE_DISPATCH_STRIDE 8

#define RG_STATUS_OK 0
#define RG_STATUS_ALREADY_OWNED 1
#define RG_STATUS_INSUFFICIENT_FUNDS 2
#define RG_STATUS_INVALID_TARGET 3
#define RG_STATUS_FAILED 4
#define RG_STATUS_LOCKED 5
// Decision 2441: only from the station commerce functions below.
#define RG_STATUS_COMMERCE_MAXED_OUT 6
#define RG_STATUS_NO_COMMERCE 7
// Decision 2475: only from the economy functions below.
#define RG_STATUS_STALE_QUOTE 8
#define RG_STATUS_INVALID_AMOUNT 9
#define RG_STATUS_NEEDS_MANAGEMENT 10
#define RG_STATUS_NEEDS_LIMITED_FUNDS 11
// Decision 2515: only from the station expansion functions below.
#define RG_STATUS_EXPANSION_MAXED_OUT 12
#define RG_STATUS_STATION_TOO_QUIET 13
#define RG_STATUS_STATION_NOT_FULL 14
// Decision 2520: only from the contract and freight functions below.
#define RG_STATUS_CONTRACTS_FULL 15
#define RG_STATUS_NOT_ENABLED 16
#define RG_STATUS_TRAIN_ON_LINE 17

int64_t rg_world_save(void *world, uint8_t *out, int64_t capacity);
void *rg_world_create_taiwan_new(int32_t management_mode);

int32_t rg_world_catalog_count(void *world);
int32_t rg_world_catalog_info(
    void *world,
    int32_t index,
    int64_t *out,
    int32_t out_count,
    char *key_out,
    int32_t key_cap,
    char *name_out,
    int32_t name_cap,
    char *code_out,
    int32_t code_cap
);
int32_t rg_world_buy_line(
    void *world,
    const char *key,
    int64_t *out_spent_cents,
    int32_t *out_line_index
);

int32_t rg_world_line_dispatch_info(
    void *world,
    int32_t line_index,
    int64_t *out,
    int32_t out_count
);
int32_t rg_world_line_set_operating(void *world, int32_t line_index, int32_t operating);
int32_t rg_world_line_add_train(void *world, int32_t line_index, int64_t *out_cost_cents);
int32_t rg_world_line_remove_train(void *world, int32_t line_index, int64_t *out_refund_cents);
int32_t rg_world_line_set_headway(void *world, int32_t line_index, int32_t headway_minutes);

// Decision 1283 (Android Phase 5A bridge): a paused line's earlier service
// saved beside the save, and read-only questions for a camera that follows
// a train and for the world's region.
#define RG_SUSPENDED_UNREADABLE (-1)
#define RG_SUSPENDED_OTHER_SAVE (-2)
#define RG_TRAIN_FOLLOW_STRIDE 16
// Decision 1980: with the turnouts the followed train has crossed.
#define RG_TRAIN_FOLLOW_COUNTED_STRIDE 17
#define RG_REGION_INFO_STRIDE 9
#define RG_REGION_PORTAL_STRIDE 8

// The paused lines' file (JSON) of the world as rg_world_save would save it
// now; call right after rg_world_save. Pass out == NULL first for its length.
int64_t rg_world_suspended_export(void *world, uint8_t *out, int64_t capacity);
// Reads a paused lines' file into a world from rg_world_load: how many lines
// it holds now, RG_SUSPENDED_UNREADABLE or RG_SUSPENDED_OTHER_SAVE (the
// world is left as it was).
int32_t rg_world_suspended_import(void *world, const uint8_t *json, int64_t length);
int32_t rg_world_suspended_count(void *world);
// 1 when the line keeps an earlier service it resumes to, else 0.
int32_t rg_world_line_suspended(void *world, int32_t line_index);

// Writes at most `count` of RG_TRAIN_FOLLOW_COUNTED_STRIDE doubles for train
// `train_id`: id, x, y, z (scene metres), yaw radians, bearing degrees,
// speed km/h, state, line index, current station index, next station index,
// next arrival (game seconds), lateness seconds, cars, car pitch metres,
// waiting, turnouts crossed while followed. Gives how many it wrote; 0 for no
// such placed train. Only a call with room for the last one follows the train
// and moves its count (from 0 for another train; train -1 ends it); a call for
// RG_TRAIN_FOLLOW_STRIDE of any train leaves the count alone.
int32_t rg_world_train_follow(void *world, int64_t train_id, double *out, int32_t count);

// The world's region: known, Japan, open, bounds width and height (world
// units), anchor latitude and longitude (1e-7 degrees), portal count,
// neighbour count; its id ("taiwan", "jp-kansai"; empty for none) into
// `id_out`. Gives how many numbers it wrote.
int32_t rg_world_region(void *world, int64_t *out, int32_t count, char *id_out, int32_t id_capacity);
// Border portal `index` of the world's region: latitude, longitude, scene x,
// scene z, heading leaving (degrees), handover km/h, in a tunnel, on the
// map; its id and the region it leads to. Gives how many doubles it wrote.
int32_t rg_world_region_portal(
    void *world,
    int32_t index,
    double *out,
    int32_t count,
    char *id_out,
    int32_t id_capacity,
    char *to_region_out,
    int32_t to_region_capacity
);

// Decision 1378 + Decision 1670: versioned per-car 3D pose stream for four-track
// trains (Sources/GameCoreC/QuadCarPoses.swift). Fixed-layout, zero-padding
// binary records: 48-byte snapshot header + 36-byte per-car pose.
#define RG_CAR_POSE_3D_V1_VERSION 1
#define RG_CAR_POSE_HEADER_V1_BYTES 48
#define RG_CAR_POSE_3D_V1_BYTES 36
#define RG_CAR_POSES_META_STRIDE 2

#define RG_CAR_POSES_STATUS_INVALID 0
#define RG_CAR_POSES_STATUS_OK 1
#define RG_CAR_POSES_STATUS_INSUFFICIENT_CAPACITY 2
#define RG_CAR_POSES_STATUS_STALE 3

#define RG_SCENE3D_REGION_TAIPEI_DEMO 0
#define RG_SCENE3D_REGION_KANSAI_QUAD 1

#define RG_CAR_POSE_HEADER_FLAG_QUAD_ACTIVE (1u << 0)
#define RG_CAR_POSE_HEADER_FLAG_CONTAINS_PROXY_MODELS (1u << 1)
#define RG_CAR_POSE_HEADER_REGION_SHIFT 8u

#define RG_CAR_ROLE_MIDDLE 0
#define RG_CAR_ROLE_CAB_FRONT 1
#define RG_CAR_ROLE_CAB_REAR 2
#define RG_CAR_ROLE_SINGLE 3

#define RG_TUNNEL_VISIBILITY_HIDDEN 0
#define RG_TUNNEL_VISIBILITY_PARTIAL 1
#define RG_TUNNEL_VISIBILITY_VISIBLE 2

#define RG_CAR_POSE_FLAG_MODEL_FLIPPED (1u << 0)
#define RG_CAR_POSE_FLAG_REVERSED_TRAVEL (1u << 1)
#define RG_CAR_POSE_FLAG_PROXY_MODEL (1u << 2)
// Decision 2349: how the track under the car leans. Bits 3-4 are what the cant is
// measured over (0 level, 1 1120 mm, 2 1500 mm, 3 1600 mm); bits 5-15, signed, the
// cant in quarters of a millimetre, positive leaning left from the car's back to front.
#define RG_CAR_POSE_CANT_SPAN_SHIFT 3u
#define RG_CAR_POSE_CANT_SHIFT 5u

// Fixed 48-byte snapshot header (matches Swift RGCarPoseHeaderV1).
typedef struct rg_car_pose_header_v1 {
    uint32_t version;
    uint32_t car_count;
    uint64_t snapshot_seq;
    double origin_x;
    double origin_y;
    int64_t world_seconds;
    uint32_t flags;
    uint32_t reserved;
} rg_car_pose_header_v1_t;

// Fixed 36-byte per-car pose record (matches Swift RGCarPose3DV1).
typedef struct rg_car_pose_3d_v1 {
    int32_t train_id;
    uint16_t car_index;
    uint8_t car_role;
    uint8_t tunnel_visibility;
    uint16_t model_class;
    uint16_t flags;
    float front_x;
    float front_y;
    float front_z;
    float back_x;
    float back_y;
    float back_z;
} rg_car_pose_3d_v1_t;

// Two-phase count + copy per-car 3D poses for four-track trains `quad_train_ids`
// (`quad_train_count` of them) in `region` (RG_SCENE3D_REGION_*).
// With `out_poses == NULL` (count phase): writes the 48-byte header to `out_header`,
// the car count to `out_required`, and the snapshot fingerprint to `out_snapshot_seq`.
// With `out_poses != NULL` (copy phase): copies up to `pose_capacity` 36-byte records
// only when `expected_snapshot_seq` (non-zero) matches the current snapshot and
// `pose_capacity` holds all cars. Returns RG_CAR_POSES_STATUS_*.
int32_t rg_world_car_poses_3d_v1(
    void *world,
    const int32_t *quad_train_ids,
    int32_t quad_train_count,
    int32_t region,
    uint64_t expected_snapshot_seq,
    void *out_header,
    void *out_poses,
    int32_t pose_capacity,
    int32_t *out_required,
    uint64_t *out_snapshot_seq
);

// Decision 1736: read-only advisor snapshots as UTF-8 JSON (schema 1)
// (Sources/GameCoreC/AdvisorTelemetryBridge.swift). Each gives the
// snapshot's length in bytes without the closing zero, or -1 for no world,
// an index out of range or a snapshot too long. With `out == NULL` or
// `capacity <= 0` nothing is written; with `capacity > length` the whole
// snapshot and a closing zero are; otherwise only a closing zero at
// `out[0]`. A snapshot is complete exactly when `0 <= result < capacity`.
int32_t rg_world_line_capacity_json(void *world, int32_t line_index, char *out, int32_t capacity);
int32_t rg_world_station_dwell_json(void *world, int32_t station_index, char *out, int32_t capacity);
int32_t rg_world_bus_routes_json(void *world, char *out, int32_t capacity);
int32_t rg_world_air_freight_json(void *world, char *out, int32_t capacity);

// Decision 1738: a new game on one of the five maps the game sells
// (Sources/GameCoreC/MultiRegionNewWorld.swift). `region_code` is a region
// id or one of its short names ("taiwan", "hongKong", "fukuoka",
// "jp-kansai", "rovaniemi", ...); NULL for an unknown code or a world
// GameCore refused. Free it with rg_world_free.
void *rg_world_create_region_new(const char *region_code, int32_t management_mode);
// The five maps as UTF-8 JSON (schema 1), under the buffer convention above;
// never -1.
int32_t rg_world_supported_regions_json(char *out, int32_t capacity);

// Decision 1870: one line's timetable by time of day, and its headway in each
// period (Sources/GameCoreC/TimetableBridge.swift). The snapshot is UTF-8 JSON
// (schema 1) under decision 1736's buffer convention above.
#define RG_HEADWAY_KEEP (-1)
#define RG_HEADWAY_AUTOMATIC 0
int32_t rg_world_line_timetable_json(void *world, int32_t line_index, char *out, int32_t capacity);
// Each headway is 2 to 60 minutes, RG_HEADWAY_AUTOMATIC or RG_HEADWAY_KEEP.
// RG_STATUS_LOCKED for a line with a real timetable or a paused one. The world
// changes only on RG_STATUS_OK.
int32_t rg_world_line_set_period_headways(void *world, int32_t line_index, int32_t peak, int32_t off_peak, int32_t low);

// Decision 2441: a station's shops (Sources/GameCoreC/StationCommerceBridge.swift).
// `station_id` is the station's own number (rg_world_station_detail's first
// metric), not its index.
#define RG_STATION_COMMERCE_OFFER_STRIDE 4
// Writes at most `count` of: level (0 none, 1 to 3), next level (0 at the
// top), its price in cents under this world's rules, whether the company can
// pay it. Gives how many; 0 for an unknown station, a depot or a signal.
int32_t rg_world_station_commerce_offer(void *world, int64_t station_id, int64_t *out, int32_t count);
// Each gives RG_STATUS_OK, RG_STATUS_INSUFFICIENT_FUNDS, RG_STATUS_INVALID_TARGET
// (no such station, a depot or a signal), RG_STATUS_COMMERCE_MAXED_OUT (also for
// building where there are shops) or RG_STATUS_NO_COMMERCE. The world changes, and
// the price paid is written, only on RG_STATUS_OK. Demolishing gives nothing back.
int32_t rg_world_build_station_commerce(void *world, int64_t station_id, int64_t *out_price_cents);
int32_t rg_world_upgrade_station_commerce(void *world, int64_t station_id, int64_t *out_price_cents);
int32_t rg_world_demolish_station_commerce(void *world, int64_t station_id);

// Decision 2515: a station's room to wait (Sources/GameCoreC/StationExpansionBridge.swift),
// by the station's own number too.
#define RG_STATION_EXPANSION_OFFER_STRIDE 12
// Writes at most `count` of: level (0 none, 1, 2), capacity, next level (0 at
// the top), its capacity, its price in cents under this world's rules, whether
// the company can pay it, the status rg_world_expand_station would give now,
// yesterday's people, the people it needs, the full days of late, the full days
// it needs, of how many last days. Gives how many; 0 for an unknown station, a
// depot or a signal.
int32_t rg_world_station_expansion_offer(void *world, int64_t station_id, int64_t *out, int32_t count);
// Gives RG_STATUS_OK, RG_STATUS_INVALID_TARGET (no such station, a depot or a
// signal), RG_STATUS_EXPANSION_MAXED_OUT, RG_STATUS_STATION_TOO_QUIET,
// RG_STATUS_STATION_NOT_FULL or RG_STATUS_INSUFFICIENT_FUNDS. The world changes,
// and the new level and the price paid are written, only on RG_STATUS_OK.
int32_t rg_world_expand_station(void *world, int64_t station_id, int64_t *out_level, int64_t *out_price_cents);

// Decision 2451: driving a train by hand (Sources/GameCoreC/ManualDriveBridge.swift).
// `train_id` is the train's own number. The JSON is of whole numbers (schema 1):
// lengths in micrometres, speeds in micrometres a second.
// 1 when the train is on the track and runs to a timetable, 0 otherwise.
int32_t rg_can_manual_drive(void *world, int64_t train_id);
// The run to the train's next stop, taken over now, under decision 1736's buffer
// convention above; -1 while it stands at a stop, is under 300 m from its next
// one, or is no train of this world.
int32_t rg_manual_drive_take_over(void *world, int64_t train_id, int32_t assists, int32_t protects, char *out, int32_t capacity);
// Metres from the take-over to where the track kept clear for the run last taken
// over ends; NaN when it is clear to the stop, or that run was not this train's to
// stop `stop` of trip `cycle`.
double rg_manual_drive_clear_end(void *world, int64_t train_id, int32_t stop, int64_t cycle);
// Settles a run driven by hand, `run_json` as a save writes one, and writes what
// came of it. It may change the world, so it is called once, never first for the
// length: `capacity` is at least RG_DRIVEN_RUN_SETTLEMENT_CAPACITY, or it gives -1
// and does nothing. Gives the answer's length.
#define RG_DRIVEN_RUN_SETTLEMENT_CAPACITY 1024
int32_t rg_settle_driven_run(void *world, const uint8_t *run_json, int64_t length, char *out, int32_t capacity);
// The driving display's figures, under decision 1736's buffer convention; -1 for
// no such train. `language` is told back.
int32_t rg_driver_hud(void *world, int64_t train_id, const char *language, char *out, int32_t capacity);

// Decision 2475: the economy panel (Sources/GameCoreC/EconomyWriteBridge.swift).
// Every amount is whole cents, as a save has it. The two snapshots are UTF-8 JSON
// (schema 1) under decision 1736's buffer convention above.
// The books: cash, loans, fares, day pass, reports and ledger. -1 for no world.
int32_t rg_world_economy_detail_json(void *world, char *out, int32_t capacity);
// What a term loan of `principal` would be if signed now, for each term of 1 to
// 10 years the bank offers it for; no quote for an amount it does not lend.
int32_t rg_world_term_loan_quotes_json(void *world, int64_t principal, char *out, int32_t capacity);
// Each command below gives RG_STATUS_OK, or why the world is as it was:
// RG_STATUS_INVALID_TARGET (no world), RG_STATUS_INVALID_AMOUNT (GameCore does not
// take it, or the bank does not lend it), RG_STATUS_INSUFFICIENT_FUNDS,
// RG_STATUS_NEEDS_MANAGEMENT, RG_STATUS_NEEDS_LIMITED_FUNDS, or
// RG_STATUS_STALE_QUOTE when only the `shown_` terms are no longer so.
int32_t rg_world_set_flat_fare(void *world, int64_t fare);
// `count` steps of [from metres, to metres, fare], the last to RG_FARE_BAND_OPEN_END.
#define RG_FARE_BAND_STRIDE 3
#define RG_FARE_BAND_OPEN_END (-1)
int32_t rg_world_set_distance_fares(void *world, const int64_t *bands, int32_t count);
// None is sold with `on_sale` 0, whatever the price.
int32_t rg_world_set_day_pass(void *world, int32_t on_sale, int64_t price);
// The loan: what was owed when the player was asked, and the interest a day it was to add.
int32_t rg_world_borrow(void *world, int64_t amount, int64_t shown_owed, int64_t shown_interest);
int32_t rg_world_repay_loan(void *world, int64_t amount, int64_t shown_owed);
// Term loans: the contract's number is the books' next, so a second tap signs no second one.
int32_t rg_world_take_term_loan(void *world, int64_t principal, int64_t years, int64_t shown_id, int64_t shown_rate, int64_t shown_interest, int64_t shown_due_day);
// RG_STATUS_INVALID_TARGET also when term loan `id` is no longer owed.
int32_t rg_world_repay_term_loan(void *world, int64_t id, int64_t shown_elapsed_days, int64_t shown_interest);

// Decision 2484: real-time signal waits, deadlocks and held departures
// (Sources/GameCoreC/DeadlockBridge.swift). Read-only UTF-8 JSON (schema 1)
// under decision 1736's buffer convention above; -1 for no world.
int32_t rg_world_signal_alerts_json(void *world, char *out, int32_t capacity);

// Decision 2520: the world's rules, the government's contracts and freight
// (Sources/GameCoreC/ContractsFreightBridge.swift). Read-only UTF-8 JSON
// (schema 1, whole cents) under decision 1736's buffer convention above; -1 for
// no world.
int32_t rg_world_contracts_freight_json(void *world, char *out, int32_t capacity);
// Each command below gives RG_STATUS_OK, or why the world is as it was;
// RG_STATUS_INVALID_TARGET for no world, contract, line or freight yard of that ID.
// Every value is brought into its range. RG_STATUS_LOCKED in a scenario.
int32_t rg_world_set_rule_modifiers(
    void *world, int32_t no_costs, int32_t no_vehicle_retirement,
    int64_t revenue_permille, int64_t construction_permille, int64_t maintenance_permille,
    int64_t refund_window_seconds, int64_t refund_permille);
// Of a contract on offer. RG_STATUS_CONTRACTS_FULL with two in hand;
// RG_STATUS_NOT_ENABLED without the deeper economy.
int32_t rg_world_accept_government_contract(void *world, int64_t contract_id);
// Turns down a contract on offer, or gives up one in hand.
int32_t rg_world_decline_government_contract(void *world, int64_t contract_id);
// RG_STATUS_NOT_ENABLED without freight or the deeper economy, and to turn it on
// at a yard that sends building materials.
int32_t rg_world_set_station_freight_express(void *world, int64_t station_id, int32_t enabled);
// RG_STATUS_NOT_ENABLED without freight; RG_STATUS_TRAIN_ON_LINE while a train is assigned to it.
int32_t rg_world_set_line_freight(void *world, int64_t line_id, int32_t is_freight);
// Decision 2527. The deeper economy, which the contracts and express cargo need.
// RG_STATUS_LOCKED in a scenario; RG_STATUS_NEEDS_MANAGEMENT to turn it on outside
// management mode. Turned off, the contracts and what they are owed are gone.
int32_t rg_world_set_economy_depth(void *world, int32_t enabled);
// A station's freight yard, at the snapshot's `yardPrice`. RG_STATUS_NOT_ENABLED
// without freight; RG_STATUS_ALREADY_OWNED where there is one;
// RG_STATUS_INSUFFICIENT_FUNDS.
int32_t rg_world_build_freight_facility(void *world, int64_t station_id);
// What waits in the yard is lost, and nothing is paid back.
int32_t rg_world_remove_freight_facility(void *world, int64_t station_id);
// Decision 2534. What a station's yard sends, RG_FREIGHT_GOODS or
// RG_FREIGHT_MATERIALS; what waits there is sent as that from then on, and no
// longer as express. RG_STATUS_INVALID_TARGET for any other number;
// RG_STATUS_NOT_ENABLED without freight, or for building materials in a game
// that has none.
#define RG_FREIGHT_GOODS 0
#define RG_FREIGHT_MATERIALS 1
int32_t rg_world_set_station_freight_product(void *world, int64_t station_id, int32_t product);

#ifdef __cplusplus
}
#endif

#endif
