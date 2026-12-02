/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "relay.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define COUNT(array) (sizeof(array) / sizeof((array)[0]))
#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "line %d: %s\n", __LINE__, #condition); \
        exit(EXIT_FAILURE); \
    } \
} while (0)

static const relay_settings defaults = {600, 100, RELAY_DEFINITE_TIME, 20};
static const relay_settings previous = {300, 50, RELAY_DEFINITE_TIME, 10};

static void check_settings(relay_settings actual, relay_settings expected)
{
    CHECK(actual.pickup_a == expected.pickup_a);
    CHECK(actual.delay_ms == expected.delay_ms);
    CHECK(actual.curve == expected.curve);
    CHECK(actual.hysteresis_a == expected.hysteresis_a);
}

static void reject(const char *text, size_t length, relay_settings_errors expected)
{
    relay_settings out = previous;
    relay_settings_errors actual = relay_settings_parse(text, length, &out);
    if (actual != expected) {
        fprintf(stderr, "expected errors 0x%x, got 0x%x for %.*s\n",
                (unsigned)expected, (unsigned)actual,
                text != NULL && length < 200 ? (int)length : 0, text != NULL ? text : "");
        exit(EXIT_FAILURE);
    }
    check_settings(out, previous);
}

#define PICKUP "pickup_a=600\n"
#define DELAY "delay_ms=100\n"
#define CURVE "curve=definite_time\n"
#define HYSTERESIS "hysteresis_a=20\n"

static void test_parse(void)
{
    static const char valid[] =
        " \t# comment\r\n\t\r\n hysteresis_a \t=\t20.25 \r\n"
        "curve=definite_time\n delay_ms = 00100\r\n pickup_a=600.5";
    static const char embedded_nul[] = PICKUP DELAY CURVE HYSTERESIS "# hidden\0bytes";
    static const struct {
        const char *text;
        relay_settings_errors errors;
    } rejected[] = {
        {"", RELAY_ERR_MISSING},
        {PICKUP DELAY CURVE, RELAY_ERR_MISSING},
        {PICKUP DELAY CURVE HYSTERESIS PICKUP, RELAY_ERR_DUPLICATE},
        {PICKUP DELAY CURVE HYSTERESIS "extra=1\n", RELAY_ERR_UNKNOWN_KEY},
        {PICKUP DELAY "unknown=1\n" "pickup_a=0\n",
         RELAY_ERR_UNKNOWN_KEY | RELAY_ERR_DUPLICATE | RELAY_ERR_MISSING | RELAY_ERR_PICKUP},
        {"pickup_a=600 A\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {PICKUP "delay_ms=100ms\n" CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {"pickup_a=nan\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE "hysteresis_a=inf\n", RELAY_ERR_FORMAT},
        {PICKUP "delay_ms=4294967296\n" CURVE HYSTERESIS, RELAY_ERR_DELAY},
        {PICKUP "delay_ms=184467440737095516160\n" CURVE HYSTERESIS, RELAY_ERR_DELAY},
        {PICKUP "delay_ms=60001\n" CURVE HYSTERESIS, RELAY_ERR_DELAY},
        {"pickup_a=99999999999999999999999999\n" DELAY CURVE HYSTERESIS, RELAY_ERR_PICKUP},
        {"pickup_a=10000.00000000000000001\n" DELAY CURVE HYSTERESIS, RELAY_ERR_PICKUP},
        {"pickup_a=0.99999999999999999999\n" DELAY CURVE "hysteresis_a=0\n", RELAY_ERR_PICKUP},
        {PICKUP DELAY "curve=inverse_time\n" HYSTERESIS, RELAY_ERR_CURVE},
        {PICKUP DELAY "curve=definite_time # note\n" HYSTERESIS, RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE "hysteresis_a=600\n", RELAY_ERR_HYSTERESIS},
        {PICKUP DELAY CURVE "hysteresis_a=601\n", RELAY_ERR_HYSTERESIS},
        {"pickup_a=+600\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {"pickup_a=6e2\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {"pickup_a=600.\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {"pickup_a=.6\n" DELAY CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {PICKUP "delay_ms=1.0\n" CURVE HYSTERESIS, RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE "hysteresis_a=20=1\n", RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE "hysteresis_a=\n", RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE "hysteresis_a=20\r", RELAY_ERR_FORMAT},
        {PICKUP DELAY CURVE HYSTERESIS "no equals\n", RELAY_ERR_FORMAT}
    };
    relay_settings out = previous;
    CHECK(relay_settings_parse(valid, sizeof(valid) - 1, &out) == RELAY_OK);
    check_settings(out, (relay_settings){600.5, 100, RELAY_DEFINITE_TIME, 20.25});

    const char min[] = "pickup_a=1.000\ndelay_ms=0\n" CURVE "hysteresis_a=0\n";
    CHECK(relay_settings_parse(min, sizeof(min) - 1, &out) == RELAY_OK);
    check_settings(out, (relay_settings){1, 0, RELAY_DEFINITE_TIME, 0});

    const char max[] = "pickup_a=10000.0\ndelay_ms=60000\n" CURVE "hysteresis_a=9999.5\n";
    CHECK(relay_settings_parse(max, sizeof(max) - 1, &out) == RELAY_OK);
    check_settings(out, (relay_settings){10000, 60000, RELAY_DEFINITE_TIME, 9999.5});

    char limit[RELAY_SETTINGS_MAX_BYTES + 1];
    const char prefix[] = PICKUP DELAY CURVE HYSTERESIS "#";
    memset(limit, 'x', sizeof(limit));
    memcpy(limit, prefix, sizeof(prefix) - 1);
    CHECK(relay_settings_parse(limit, RELAY_SETTINGS_MAX_BYTES, &out) == RELAY_OK);
    check_settings(out, defaults);
    reject(limit, sizeof(limit), RELAY_ERR_FORMAT);
    reject(embedded_nul, sizeof(embedded_nul) - 1, RELAY_ERR_FORMAT);
    reject(NULL, 0, RELAY_ERR_FORMAT);
    CHECK(relay_settings_parse(valid, sizeof(valid) - 1, NULL) == RELAY_ERR_FORMAT);

    for (size_t i = 0; i < COUNT(rejected); ++i)
        reject(rejected[i].text, strlen(rejected[i].text), rejected[i].errors);

    printf("PASS settings parser (%zu rejection cases)\n", COUNT(rejected) + 4);
}

static void test_check(void)
{
    CHECK(relay_settings_check(NULL) == RELAY_ERR_FORMAT);
    CHECK(relay_settings_check(&defaults) == RELAY_OK);
    relay_settings bad = {NAN, UINT32_MAX, (relay_curve)1, INFINITY};
    CHECK(relay_settings_check(&bad) ==
          (RELAY_ERR_PICKUP | RELAY_ERR_DELAY | RELAY_ERR_CURVE | RELAY_ERR_HYSTERESIS));
    bad = defaults;
    bad.pickup_a = INFINITY;
    CHECK(relay_settings_check(&bad) == RELAY_ERR_PICKUP);
    bad = defaults;
    bad.hysteresis_a = NAN;
    CHECK(relay_settings_check(&bad) == RELAY_ERR_HYSTERESIS);
    bad.hysteresis_a = -1;
    CHECK(relay_settings_check(&bad) == RELAY_ERR_HYSTERESIS);
    bad.hysteresis_a = bad.pickup_a;
    CHECK(relay_settings_check(&bad) == RELAY_ERR_HYSTERESIS);
    puts("PASS typed settings");
}

struct trace_row {
    relay_sample sample;
    relay_state state;
    bool trip;
};

static void trace(const relay_settings *settings, const struct trace_row *rows, size_t count)
{
    relay_state state = {0};
    for (size_t i = 0; i < count; ++i) {
        relay_step_result result = relay_step(settings, state, rows[i].sample);
        if (result.state.phase != rows[i].state.phase ||
            result.state.pickup_time_ms != rows[i].state.pickup_time_ms ||
            result.state.last_time_ms != rows[i].state.last_time_ms ||
            result.trip != rows[i].trip) {
            fprintf(stderr, "current trace row %zu differs\n", i + 1);
            exit(EXIT_FAILURE);
        }
        state = result.state;
    }
}

static void test_step(void)
{
    static const struct trace_row fault[] = {
        {{1, 599}, {RELAY_IDLE, 0, 1}, false},
        {{10, 600}, {RELAY_TIMING, 10, 10}, false},
        {{10, 600}, {RELAY_TIMING, 10, 10}, false},
        {{109, 590}, {RELAY_TIMING, 10, 109}, false},
        {{108, 0}, {RELAY_TIMING, 10, 109}, false},
        {{110, 580}, {RELAY_LATCHED, 10, 110}, true},
        {{110, 580}, {RELAY_LATCHED, 10, 110}, false},
        {{120, 590}, {RELAY_LATCHED, 10, 120}, false},
        {{800, NAN}, {RELAY_LATCHED, 10, 120}, false},
        {{801, INFINITY}, {RELAY_LATCHED, 10, 120}, false},
        {{802, -1}, {RELAY_LATCHED, 10, 120}, false},
        {{121, 579}, {RELAY_IDLE, 0, 121}, false},
        {{122, 599}, {RELAY_IDLE, 0, 122}, false},
        {{130, 601}, {RELAY_TIMING, 130, 130}, false},
        {{230, 579}, {RELAY_IDLE, 0, 230}, false},
        {{231, 602}, {RELAY_TIMING, 231, 231}, false},
        {{331, 602}, {RELAY_LATCHED, 231, 331}, true},
        {{332, 0}, {RELAY_IDLE, 0, 332}, false}
    };
    static const struct trace_row immediate[] = {
        {{0, 600}, {RELAY_LATCHED, 0, 0}, true},
        {{0, 600}, {RELAY_LATCHED, 0, 0}, false},
        {{0, 599}, {RELAY_IDLE, 0, 0}, false},
        {{0, 600}, {RELAY_LATCHED, 0, 0}, true}
    };
    static const struct trace_row last_time[] = {
        {{UINT64_MAX - 50, 600}, {RELAY_TIMING, UINT64_MAX - 50, UINT64_MAX - 50}, false},
        {{UINT64_MAX, 600}, {RELAY_TIMING, UINT64_MAX - 50, UINT64_MAX}, false}
    };
    const relay_settings zero_delay = {600, 0, RELAY_DEFINITE_TIME, 0};
    trace(&defaults, fault, COUNT(fault));
    trace(&zero_delay, immediate, COUNT(immediate));
    trace(&defaults, last_time, COUNT(last_time));
    printf("PASS current traces (%zu samples)\n", COUNT(fault) + COUNT(immediate) + COUNT(last_time));
}

int main(void)
{
    test_step();
    test_parse();
    test_check();
    return EXIT_SUCCESS;
}
