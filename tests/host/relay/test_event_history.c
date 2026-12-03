/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "event_history.h"

#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    char storage[12], out[12];
    event_history history = {.bytes = storage, .capacity = sizeof(storage)};
    uint64_t first = 0, second = 0;

    assert(event_history_read(&history, &first, out, sizeof(out)) == 0);
    assert(event_history_append(&history, "alpha\n", 6));
    assert(event_history_read(&history, &first, out, 2) == 2);
    assert(memcmp(out, "al", 2) == 0);
    assert(event_history_append(&history, "beta\n", 5));
    assert(event_history_read(&history, &second, out, sizeof(out)) == 11);
    assert(memcmp(out, "alpha\nbeta\n", 11) == 0);
    assert(event_history_read(&history, &first, out, 2) == 2);
    assert(memcmp(out, "ph", 2) == 0);

    assert(event_history_append(&history, "gamma\n", 6));
    errno = 0;
    assert(event_history_read(&history, &first, out, sizeof(out)) == -1);
    assert(errno == EOVERFLOW && first == 6);
    assert(event_history_read(&history, &first, out, sizeof(out)) == 11);
    assert(memcmp(out, "beta\ngamma\n", 11) == 0);
    assert(event_history_read(&history, &second, out, sizeof(out)) == 6);
    assert(memcmp(out, "gamma\n", 6) == 0);
    assert(event_history_read(&history, &second, out, sizeof(out)) == 0);
    assert(!event_history_append(&history, "unfinished", 10));
    assert(!event_history_append(&history, "over the limit\n", 15));
    assert(event_history_read(&history, &second, out, sizeof(out)) == 0);
    puts("PASS: event history wraps, preserves whole lines and tracks readers separately");
}
