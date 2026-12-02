/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRIDRELAY_BREAKER_H
#define GRIDRELAY_BREAKER_H

#include "../common/dataset.h"

typedef enum {
    BREAKER_OPEN = 0,
    BREAKER_CLOSED = 1,
    BREAKER_TRIPPING = 2
} breaker_state;

/* Start closed. A new true trip moves closed to tripping, then to open.
 * Echo its sequence in status. Repeated frames do not open the breaker again.
 * Only the demo harness may close it between independent fault cases. */
#endif
