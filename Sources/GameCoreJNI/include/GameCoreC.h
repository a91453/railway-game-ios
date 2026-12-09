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

#ifdef __cplusplus
}
#endif

#endif
