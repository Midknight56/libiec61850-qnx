/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRIDRELAY_RELAY_H
#define GRIDRELAY_RELAY_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define RELAY_PICKUP_MIN_A 1.0
#define RELAY_PICKUP_MAX_A 10000.0
#define RELAY_DELAY_MIN_MS 0u
#define RELAY_DELAY_MAX_MS 60000u
#define RELAY_SETTINGS_MAX_BYTES 1024u

typedef enum { RELAY_DEFINITE_TIME = 0 } relay_curve;
typedef struct {
    double pickup_a;
    uint32_t delay_ms;
    relay_curve curve;
    double hysteresis_a;
} relay_settings;

typedef uint32_t relay_settings_errors;
enum {
    RELAY_OK = 0,
    RELAY_ERR_FORMAT = 1u << 0,
    RELAY_ERR_UNKNOWN_KEY = 1u << 1,
    RELAY_ERR_DUPLICATE = 1u << 2,
    RELAY_ERR_MISSING = 1u << 3,
    RELAY_ERR_PICKUP = 1u << 4,
    RELAY_ERR_DELAY = 1u << 5,
    RELAY_ERR_CURVE = 1u << 6,
    RELAY_ERR_HYSTERESIS = 1u << 7
};

relay_settings_errors relay_settings_check(const relay_settings *settings);
/* Parse exactly length bytes. Write out only when returning RELAY_OK. */
relay_settings_errors relay_settings_parse(const char *text, size_t length, relay_settings *out);

typedef struct {
    uint64_t time_ms;
    double current_a;
} relay_sample;
typedef enum { RELAY_IDLE = 0, RELAY_TIMING, RELAY_LATCHED } relay_phase;
typedef struct {
    relay_phase phase;
    uint64_t pickup_time_ms;
    uint64_t last_time_ms;
} relay_state;
typedef struct {
    relay_state state;
    bool trip;
} relay_step_result;

/* Start with a zeroed state. See SETTINGS.md for threshold and reset rules. */
relay_step_result relay_step(const relay_settings *settings, relay_state state, relay_sample sample);

typedef enum { RELAY_PICKUP = 1, RELAY_TRIP, RELAY_RESET, RELAY_BREAKER_OPEN } relay_event_kind;
typedef struct {
    uint32_t sequence;
    uint64_t time_ms;
    relay_event_kind kind;
    double current_a;
} relay_event;
#endif
