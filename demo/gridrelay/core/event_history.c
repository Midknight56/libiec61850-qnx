/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "event_history.h"

#include <errno.h>
#include <string.h>

bool event_history_append(event_history *history, const char *line, size_t length)
{
    if (!length || length > history->capacity || line[length - 1] != '\n')
        return false;
    while (history->end - history->first > history->capacity - length) {
        while (history->bytes[history->first++ % history->capacity] != '\n') {}
    }
    size_t index = history->end % history->capacity;
    size_t left = history->capacity - index;
    if (left > length)
        left = length;
    memcpy(history->bytes + index, line, left);
    memcpy(history->bytes, line + left, length - left);
    history->end += length;
    return true;
}

ssize_t event_history_read(const event_history *history, uint64_t *cursor, char *out, size_t size)
{
    if (*cursor < history->first) {
        *cursor = history->first;
        errno = EOVERFLOW;
        return -1;
    }
    if (!size || *cursor >= history->end)
        return 0;
    uint64_t available = history->end - *cursor;
    size_t count = available < size ? (size_t)available : size;
    size_t index = *cursor % history->capacity;
    size_t left = history->capacity - index;
    if (left > count)
        left = count;
    memcpy(out, history->bytes + index, left);
    memcpy(out + left, history->bytes, count - left);
    *cursor += count;
    return (ssize_t)count;
}
