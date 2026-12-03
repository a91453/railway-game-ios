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

#ifdef __cplusplus
}
#endif

#endif
