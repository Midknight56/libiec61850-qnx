/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRIDRELAY_DATASET_H
#define GRIDRELAY_DATASET_H

/* Guest to guest test network. Dataset entries are in wire order. */
#define GRID_GOOSE_MAC {0x01, 0x0c, 0xcd, 0x01, 0x00, 0x61}
#define GRID_VLAN_ID 0u
#define GRID_VLAN_PRIORITY 4u
#define GRID_CONF_REV 1u
#define GRID_TRIP_APP_ID 0x1061u
#define GRID_TRIP_CONTROL_REF "gridrelayLD0/LLN0$GO$Trip"
#define GRID_DATASET_REF "gridrelayLD0/LLN0$Trip"
#define GRID_TRIP_NAME "trip"             /* MMS_BOOLEAN */
#define GRID_SEQUENCE_NAME "sequence"    /* MMS_UNSIGNED, 32 bits */
enum { GRID_TRIP_INDEX, GRID_SEQUENCE_INDEX, GRID_DATASET_COUNT };

#define GRID_STATUS_APP_ID 0x1062u
#define GRID_STATUS_CONTROL_REF "breakerLD0/LLN0$GO$Status"
#define GRID_STATUS_DATASET_REF "breakerLD0/LLN0$Status"
#define GRID_STATE_NAME "state"           /* MMS_UNSIGNED, 32 bits: breaker_state */
/* The second field echoes the trip sequence using GRID_SEQUENCE_NAME. */
enum { GRID_STATE_INDEX, GRID_ACK_SEQUENCE_INDEX, GRID_STATUS_DATASET_COUNT };
#endif
