/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "relay.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

relay_settings_errors relay_settings_check(const relay_settings *settings)
{
    if (settings == NULL)
        return RELAY_ERR_FORMAT;

    relay_settings_errors errors = RELAY_OK;
    if (!isfinite(settings->pickup_a) || settings->pickup_a < RELAY_PICKUP_MIN_A ||
        settings->pickup_a > RELAY_PICKUP_MAX_A)
        errors |= RELAY_ERR_PICKUP;
    if (settings->delay_ms > RELAY_DELAY_MAX_MS)
        errors |= RELAY_ERR_DELAY;
    if (settings->curve != RELAY_DEFINITE_TIME)
        errors |= RELAY_ERR_CURVE;
    if (!isfinite(settings->hysteresis_a) || settings->hysteresis_a < 0 ||
        settings->hysteresis_a >= settings->pickup_a)
        errors |= RELAY_ERR_HYSTERESIS;
    return errors;
}

static bool blank(char byte)
{
    return byte == ' ' || byte == '\t';
}

static char *trim(char *text)
{
    while (blank(*text))
        ++text;
    char *end = text + strlen(text);
    while (end > text && blank(end[-1]))
        --end;
    *end = '\0';
    return text;
}

static bool digit(char byte)
{
    return byte >= '0' && byte <= '9';
}

static bool word(const char *text)
{
    if (*text == '\0')
        return false;
    for (; *text != '\0'; ++text) {
        if (!digit(*text) && *text != '_' &&
            !(*text >= 'a' && *text <= 'z') &&
            !(*text >= 'A' && *text <= 'Z'))
            return false;
    }
    return true;
}

static relay_settings_errors parse_value(const char *value, relay_settings_errors field,
                                         relay_settings *settings)
{
    if (field == RELAY_ERR_CURVE) {
        if (!word(value))
            return RELAY_ERR_FORMAT;
        return strcmp(value, "definite_time") == 0 ? RELAY_OK : RELAY_ERR_CURVE;
    }

    const char *whole_end = value;
    while (digit(*whole_end))
        ++whole_end;
    if (whole_end == value)
        return RELAY_ERR_FORMAT;

    const char *fraction = whole_end;
    size_t fraction_length = 0;
    bool nonzero_fraction = false;
    if (*fraction != '\0') {
        if (*fraction != '.' || field == RELAY_ERR_DELAY || !digit(fraction[1]))
            return RELAY_ERR_FORMAT;
        ++fraction;
        const char *end = fraction;
        while (digit(*end)) {
            nonzero_fraction |= *end != '0';
            ++end;
        }
        if (*end != '\0')
            return RELAY_ERR_FORMAT;
        fraction_length = (size_t)(end - fraction);
    }

    const uint32_t limit = field == RELAY_ERR_DELAY ? RELAY_DELAY_MAX_MS :
        (uint32_t)RELAY_PICKUP_MAX_A;
    uint32_t whole = 0;
    for (const char *next = value; next != whole_end; ++next) {
        whole = whole * 10u + (uint32_t)(*next - '0');
        if (whole > limit)
            return field;
    }

    if (field == RELAY_ERR_DELAY) {
        settings->delay_ms = whole;
        return RELAY_OK;
    }
    if (field == RELAY_ERR_PICKUP &&
        (whole < RELAY_PICKUP_MIN_A || (whole == limit && nonzero_fraction)))
        return RELAY_ERR_PICKUP;
    if (field == RELAY_ERR_HYSTERESIS && whole == limit)
        return RELAY_ERR_HYSTERESIS;

    double amperes = whole;
    if (fraction_length != 0) {
        /* Supply an exponent instead of a locale dependent decimal point. */
        char scaled[RELAY_SETTINGS_MAX_BYTES + sizeof("e-1024")];
        size_t whole_length = (size_t)(whole_end - value);
        size_t digits = whole_length + fraction_length;
        memcpy(scaled, value, whole_length);
        memcpy(scaled + whole_length, fraction, fraction_length);
        snprintf(scaled + digits, sizeof(scaled) - digits, "e-%zu", fraction_length);
        amperes = strtod(scaled, NULL);
    }
    if (field == RELAY_ERR_PICKUP)
        settings->pickup_a = amperes;
    else
        settings->hysteresis_a = amperes;
    return RELAY_OK;
}

static relay_settings_errors parse_line(char *line, relay_settings_errors *seen,
                                        relay_settings *settings)
{
    line = trim(line);
    if (*line == '\0' || *line == '#')
        return strchr(line, '\r') == NULL ? RELAY_OK : RELAY_ERR_FORMAT;

    char *equals = strchr(line, '=');
    if (equals == NULL)
        return RELAY_ERR_FORMAT;
    *equals = '\0';
    const char *key = trim(line);
    if (*key == '\0' || strpbrk(key, " \t\r\v\f#") != NULL)
        return RELAY_ERR_FORMAT;

    relay_settings_errors field;
    if (strcmp(key, "pickup_a") == 0)
        field = RELAY_ERR_PICKUP;
    else if (strcmp(key, "delay_ms") == 0)
        field = RELAY_ERR_DELAY;
    else if (strcmp(key, "curve") == 0)
        field = RELAY_ERR_CURVE;
    else if (strcmp(key, "hysteresis_a") == 0)
        field = RELAY_ERR_HYSTERESIS;
    else
        field = RELAY_ERR_UNKNOWN_KEY;

    const char *value = trim(equals + 1);
    relay_settings_errors errors = RELAY_OK;
    if (field == RELAY_ERR_UNKNOWN_KEY)
        errors |= field;
    else {
        if (*seen & field)
            errors |= RELAY_ERR_DUPLICATE;
        *seen |= field;
    }
    if (*value == '\0' || strpbrk(value, "=# \t\r\v\f") != NULL)
        return errors | RELAY_ERR_FORMAT;
    if (field == RELAY_ERR_UNKNOWN_KEY)
        return errors;

    relay_settings parsed = *settings;
    errors |= parse_value(value, field, &parsed);
    if (errors == RELAY_OK)
        *settings = parsed;
    return errors;
}

relay_settings_errors relay_settings_parse(const char *text, size_t length, relay_settings *out)
{
    if (text == NULL || out == NULL || length > RELAY_SETTINGS_MAX_BYTES ||
        memchr(text, '\0', length) != NULL)
        return RELAY_ERR_FORMAT;

    char buffer[RELAY_SETTINGS_MAX_BYTES + 1];
    memcpy(buffer, text, length);
    buffer[length] = '\0';

    const relay_settings_errors required =
        RELAY_ERR_PICKUP | RELAY_ERR_DELAY | RELAY_ERR_CURVE | RELAY_ERR_HYSTERESIS;
    relay_settings_errors errors = RELAY_OK;
    relay_settings_errors seen = RELAY_OK;
    /* Use valid defaults until the file supplies each field. */
    relay_settings parsed = {RELAY_PICKUP_MAX_A, 0, RELAY_DEFINITE_TIME, 0};
    for (char *line = buffer; line != NULL;) {
        char *next = strchr(line, '\n');
        if (next != NULL) {
            if (next > line && next[-1] == '\r')
                next[-1] = '\0';
            *next++ = '\0';
        }
        errors |= parse_line(line, &seen, &parsed);
        line = next;
    }
    if (seen != required)
        errors |= RELAY_ERR_MISSING;
    errors |= relay_settings_check(&parsed);
    if (errors == RELAY_OK)
        *out = parsed;
    return errors;
}

relay_step_result relay_step(const relay_settings *settings, relay_state state, relay_sample sample)
{
    relay_step_result result = {state, false};
    if (!isfinite(sample.current_a) || sample.current_a < 0 || sample.time_ms < state.last_time_ms)
        return result;

    result.state.last_time_ms = sample.time_ms;
    if (state.phase == RELAY_IDLE) {
        if (sample.current_a < settings->pickup_a)
            return result;
        result.state.phase = RELAY_TIMING;
        result.state.pickup_time_ms = sample.time_ms;
    } else if (sample.current_a < settings->pickup_a - settings->hysteresis_a) {
        result.state.phase = RELAY_IDLE;
        result.state.pickup_time_ms = 0;
        return result;
    }

    if (result.state.phase == RELAY_TIMING &&
        sample.time_ms - result.state.pickup_time_ms >= settings->delay_ms) {
        result.state.phase = RELAY_LATCHED;
        result.trip = true;
    }
    return result;
}
