/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRIDRELAY_EVENT_DEVICE_H
#define GRIDRELAY_EVENT_DEVICE_H

#include "../core/relay.h"

#include <stdio.h>

typedef struct event_device event_device;

event_device *event_device_open(void);
bool event_device_append(event_device *device, FILE *mirror, relay_event event);
void event_device_wake_readers(event_device *device);
bool event_device_dispatch(event_device *device);
void event_device_close(event_device *device);
#endif
