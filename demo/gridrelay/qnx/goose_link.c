/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L
#include "goose_link.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static bool set_peer(grid_link *link)
{
    const char *peer = getenv("GRID_PEER_MAC");
    if (!peer)
        return true;
    if (strlen(peer) != 17)
        return false;
    for (unsigned i = 0; i < sizeof(link->peer_mac); ++i) {
        const char *octet = peer + 3 * i;
        if (!isxdigit((unsigned char)octet[0]) || !isxdigit((unsigned char)octet[1]) ||
            (i < 5 && octet[2] != ':'))
            return false;
        char text[] = {octet[0], octet[1], '\0'};
        link->peer_mac[i] = (uint8_t)strtoul(text, NULL, 16);
    }
    link->filter_peer = true;
    return true;
}

bool grid_link_open(grid_link *link, const char *card, bool breaker,
                    GooseListener listen, void *context)
{
    if (!set_peer(link)) {
        fprintf(stderr, "Invalid GRID_PEER_MAC\n");
        return false;
    }
    uint8_t mac[] = GRID_GOOSE_MAC;
    CommParameters parameters = {
        .vlanPriority = GRID_VLAN_PRIORITY,
        .vlanId = GRID_VLAN_ID,
        .appId = breaker ? GRID_STATUS_APP_ID : GRID_TRIP_APP_ID,
        .dstAddress = GRID_GOOSE_MAC,
    };
    link->publisher = GoosePublisher_create(&parameters, card);
    link->receiver = GooseReceiver_create();
    link->values = LinkedList_create();
    if (!link->publisher || !link->receiver || !link->values)
        return false;

    link->first = breaker ? MmsValue_newUnsigned(32) : MmsValue_newBoolean(false);
    link->sequence = MmsValue_newUnsigned(32);
    if (!link->first || !link->sequence)
        return false;
    LinkedList_add(link->values, link->first);
    LinkedList_add(link->values, link->sequence);
    GoosePublisher_setGoCbRef(link->publisher, breaker ? GRID_STATUS_CONTROL_REF : GRID_TRIP_CONTROL_REF);
    GoosePublisher_setDataSetRef(link->publisher, breaker ? GRID_STATUS_DATASET_REF : GRID_DATASET_REF);
    GoosePublisher_setConfRev(link->publisher, GRID_CONF_REV);
    GoosePublisher_setTimeAllowedToLive(link->publisher, 1000);

    link->received = MmsValue_createEmptyArray(breaker ? GRID_DATASET_COUNT : GRID_STATUS_DATASET_COUNT);
    MmsValue *first = breaker ? MmsValue_newBoolean(false) : MmsValue_newUnsigned(32);
    MmsValue *sequence = MmsValue_newUnsigned(32);
    if (!link->received || !first || !sequence) {
        MmsValue_delete(first);
        MmsValue_delete(sequence);
        return false;
    }
    MmsValue_setElement(link->received, breaker ? GRID_TRIP_INDEX : GRID_STATE_INDEX, first);
    MmsValue_setElement(link->received, breaker ? GRID_SEQUENCE_INDEX : GRID_ACK_SEQUENCE_INDEX, sequence);
    link->subscriber = GooseSubscriber_create(breaker ? GRID_TRIP_CONTROL_REF : GRID_STATUS_CONTROL_REF,
                                             link->received);
    if (!link->subscriber)
        return false;

    GooseSubscriber_setDstMac(link->subscriber, mac);
    GooseSubscriber_setAppId(link->subscriber, breaker ? GRID_TRIP_APP_ID : GRID_STATUS_APP_ID);
    GooseSubscriber_setListener(link->subscriber, listen, context);
    GooseReceiver_setInterfaceId(link->receiver, card);
    GooseReceiver_addSubscriber(link->receiver, link->subscriber);
    link->socket = GooseReceiver_startThreadless(link->receiver);
    return link->socket != NULL;
}

void grid_link_close(grid_link *link)
{
    if (link->receiver) {
        if (GooseReceiver_isRunning(link->receiver))
            GooseReceiver_stopThreadless(link->receiver);
        GooseReceiver_destroy(link->receiver);
    }
    MmsValue_delete(link->received);
    if (link->publisher)
        GoosePublisher_destroy(link->publisher);
    if (link->values)
        LinkedList_destroyStatic(link->values);
    MmsValue_delete(link->first);
    MmsValue_delete(link->sequence);
}

bool grid_link_receive(grid_link *link)
{
    uint8_t frame[2048];
    int length = Ethernet_receivePacket(link->socket, frame, sizeof(frame));
    if (length <= 0)
        return false;
    /* Ignore other pairs on the shared virtual network before parsing their frames. */
    if (length < 14 || (link->filter_peer && memcmp(frame + 6, link->peer_mac, sizeof(link->peer_mac))))
        return true;
    /* The library keeps the last dataset name if a new frame omits it. */
    GooseSubscriber_getDataSet(link->subscriber)[0] = '\0';
    GooseReceiver_handleMessage(link->receiver, frame, length);
    return true;
}

bool grid_link_read(GooseSubscriber subscriber, bool trip, uint32_t *value, uint32_t *sequence)
{
    if (!GooseSubscriber_isValid(subscriber) || GooseSubscriber_isTest(subscriber) ||
        GooseSubscriber_needsCommission(subscriber) ||
        GooseSubscriber_getConfRev(subscriber) != GRID_CONF_REV ||
        strcmp(GooseSubscriber_getGoCbRef(subscriber),
               trip ? GRID_TRIP_CONTROL_REF : GRID_STATUS_CONTROL_REF) ||
        strcmp(GooseSubscriber_getDataSet(subscriber),
               trip ? GRID_DATASET_REF : GRID_STATUS_DATASET_REF))
        return false;

    MmsValue *fields = GooseSubscriber_getDataSetValues(subscriber);
    if (!fields || MmsValue_getArraySize(fields) != (trip ? GRID_DATASET_COUNT : GRID_STATUS_DATASET_COUNT))
        return false;
    MmsValue *first = MmsValue_getElement(fields, trip ? GRID_TRIP_INDEX : GRID_STATE_INDEX);
    MmsValue *serial = MmsValue_getElement(fields, trip ? GRID_SEQUENCE_INDEX : GRID_ACK_SEQUENCE_INDEX);
    if (!first || !serial ||
        MmsValue_getType(first) != (trip ? GRID_TRIP_TYPE : GRID_STATE_TYPE) ||
        MmsValue_getType(serial) != GRID_SEQUENCE_TYPE)
        return false;

    *value = trip ? MmsValue_getBoolean(first) : MmsValue_toUint32(first);
    *sequence = MmsValue_toUint32(serial);
    return true;
}

bool grid_link_publish(grid_link *link, bool new_state, uint32_t value, uint32_t sequence)
{
    if (new_state) {
        if (MmsValue_getType(link->first) == MMS_BOOLEAN)
            MmsValue_setBoolean(link->first, value != 0);
        else
            MmsValue_setUint32(link->first, value);
        MmsValue_setUint32(link->sequence, sequence);
        GoosePublisher_increaseStNum(link->publisher);
    }
    return GoosePublisher_publish(link->publisher, link->values) == 0;
}

uint64_t grid_now_ms(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
}

void grid_sleep_sample(void)
{
    const struct timespec period = {0, 2000000};
    nanosleep(&period, NULL);
}
