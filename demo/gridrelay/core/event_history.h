/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRIDRELAY_EVENT_HISTORY_H
#define GRIDRELAY_EVENT_HISTORY_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

typedef struct {
    char *bytes;
    size_t capacity;
    uint64_t first;
    uint64_t end;
} event_history;

bool event_history_append(event_history *history, const char *line, size_t length);
/* A reader that fell behind gets EOVERFLOW and resumes at the first whole line. */
ssize_t event_history_read(const event_history *history, uint64_t *cursor, char *out, size_t size);
#endif
