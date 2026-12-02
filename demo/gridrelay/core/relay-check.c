/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "relay.h"

#include <stdio.h>

int main(int argc, char **argv)
{
    static const struct {
        relay_settings_errors flag;
        const char *name;
    } names[] = {
        {RELAY_ERR_FORMAT, "RELAY_ERR_FORMAT"},
        {RELAY_ERR_UNKNOWN_KEY, "RELAY_ERR_UNKNOWN_KEY"},
        {RELAY_ERR_DUPLICATE, "RELAY_ERR_DUPLICATE"},
        {RELAY_ERR_MISSING, "RELAY_ERR_MISSING"},
        {RELAY_ERR_PICKUP, "RELAY_ERR_PICKUP"},
        {RELAY_ERR_DELAY, "RELAY_ERR_DELAY"},
        {RELAY_ERR_CURVE, "RELAY_ERR_CURVE"},
        {RELAY_ERR_HYSTERESIS, "RELAY_ERR_HYSTERESIS"}
    };

    if (argc != 2) {
        fputs("Usage: relay-check FILE\n", stderr);
        return 2;
    }
    FILE *input = fopen(argv[1], "rb");
    if (input == NULL) {
        perror(argv[1]);
        return 2;
    }
    char bytes[RELAY_SETTINGS_MAX_BYTES + 1];
    size_t length = fread(bytes, 1, sizeof(bytes), input);
    if (ferror(input)) {
        perror(argv[1]);
        fclose(input);
        return 2;
    }
    if (fclose(input) != 0) {
        perror(argv[1]);
        return 2;
    }

    relay_settings settings;
    relay_settings_errors errors = relay_settings_parse(bytes, length, &settings);
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
        if (errors & names[i].flag)
            fprintf(stderr, "%s\n", names[i].name);
    }
    return errors == RELAY_OK ? 0 : 1;
}
