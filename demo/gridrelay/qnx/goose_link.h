/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef GRID_GOOSE_LINK_H
#define GRID_GOOSE_LINK_H

#include "goose_publisher.h"
#include "goose_receiver.h"
#include "../../common/dataset.h"

typedef struct {
    GooseReceiver receiver;
    EthernetSocket socket;
    GooseSubscriber subscriber;
    GoosePublisher publisher;
    LinkedList values;
    MmsValue *first;
    MmsValue *sequence;
    MmsValue *received;
    uint8_t peer_mac[6];
    bool filter_peer;
} grid_link;

bool grid_link_open(grid_link *link, const char *card, bool breaker,
                    GooseListener listen, void *context);
void grid_link_close(grid_link *link);
bool grid_link_receive(grid_link *link);
bool grid_link_publish(grid_link *link, bool new_state, uint32_t value, uint32_t sequence);
bool grid_link_read(GooseSubscriber subscriber, bool trip, uint32_t *value, uint32_t *sequence);
uint64_t grid_now_ms(void);
void grid_sleep_sample(void);

#endif
