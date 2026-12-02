/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L
#include "breaker.h"
#include "../gridrelay/qnx/goose_link.h"

#include <inttypes.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    grid_link link;
    breaker_state state;
    uint32_t last_sequence;
    unsigned opened;
    unsigned duplicates;
    bool reclose;
    bool publish_failed;
} simulator;

static volatile sig_atomic_t stop;
static volatile sig_atomic_t close_requested;

static void handle_signal(int signal_number)
{
    if (signal_number == SIGUSR1)
        close_requested = 1;
    else
        stop = 1;
}

static void receive_trip(GooseSubscriber subscriber, void *context)
{
    simulator *breaker = context;
    uint32_t trip, sequence;
    if (!grid_link_read(subscriber, true, &trip, &sequence) || !trip || sequence == 0)
        return;

    uint32_t distance = sequence - breaker->last_sequence;
    if (distance == 0) {
        ++breaker->duplicates;
        return;
    }
    /* Allow forward gaps for pickups that reset before sending a trip. */
    if (breaker->state != BREAKER_CLOSED ||
        (breaker->last_sequence && distance > UINT32_MAX / 2))
        return;

    breaker->last_sequence = sequence;
    breaker->state = BREAKER_TRIPPING;
    breaker->state = BREAKER_OPEN;
    if (!grid_link_publish(&breaker->link, true, BREAKER_OPEN, sequence)) {
        breaker->publish_failed = true;
        return;
    }
    ++breaker->opened;
    printf("Breaker opened: %" PRIu32 "\n", sequence);
    if (breaker->reclose)
        breaker->state = BREAKER_CLOSED;
}

int main(int argc, char **argv)
{
    if (argc < 2 || argc > 3 || (argc == 3 && strcmp(argv[2], "--test-reclose"))) {
        fprintf(stderr, "Usage: %s CARD [--test-reclose]\n", argv[0]);
        return 2;
    }
    struct sigaction action = {.sa_handler = handle_signal};
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) || sigaction(SIGTERM, &action, NULL) ||
        sigaction(SIGUSR1, &action, NULL)) {
        perror("Install breaker signals");
        return 1;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    simulator breaker = {.state = BREAKER_CLOSED, .reclose = argc == 3};
    if (!grid_link_open(&breaker.link, argv[1], true, receive_trip, &breaker)) {
        fprintf(stderr, "Could not open the breaker card %s\n", argv[1]);
        grid_link_close(&breaker.link);
        return 1;
    }

    puts("Breaker ready: closed");
    while (!stop && !breaker.publish_failed) {
        if (close_requested) {
            close_requested = 0;
            breaker.state = BREAKER_CLOSED;
        }
        for (unsigned i = 0; i < 16 && grid_link_receive(&breaker.link); ++i) {}
        grid_sleep_sample();
    }
    printf("Breaker stopped: %u open, %u duplicate trip frames\n", breaker.opened, breaker.duplicates);
    if (breaker.publish_failed)
        fprintf(stderr, "Could not publish breaker open\n");
    grid_link_close(&breaker.link);
    return breaker.publish_failed ? 1 : 0;
}
