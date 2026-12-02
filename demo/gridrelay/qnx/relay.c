/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L
#include "../core/relay.h"
#include "../../breaker/breaker.h"
#include "goose_link.h"

#include <errno.h>
#include <inttypes.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { EVENT_CAPACITY = 256, ACK_LIMIT_MS = 2000 };
enum source_mode { MANUAL, FAULTS, QUIET };

typedef struct {
    relay_event events[EVENT_CAPACITY];
    atomic_uint written;
    atomic_uint read;
    atomic_bool done, failed, ready, stop, plant, settings_pending;
    relay_settings incoming;
    const char *settings_path;
    FILE *log;
    sigset_t signals;
} log_writer;

typedef struct {
    log_writer writer;
    grid_link link;
    relay_state state;
    relay_settings settings;
    uint32_t sequence;
    uint64_t start_ms;
    uint64_t trip_time;
    double current;
    bool waiting;
    bool acknowledged;
} relay_process;

static bool use_priority(const char *name, int priority)
{
    struct sched_param requested = {.sched_priority = priority};
    struct sched_param actual;
    int policy;
    int set_error = pthread_setschedparam(pthread_self(), SCHED_RR, &requested);
    int read_error = pthread_getschedparam(pthread_self(), &policy, &actual);
    if (read_error) {
        fprintf(stderr, "%s priority read failed: %s\n", name, strerror(read_error));
        return false;
    }
    if (policy == SCHED_RR)
        printf("%s priority: round robin %d\n", name, actual.sched_priority);
    else
        printf("%s priority: policy %d priority %d\n", name, policy, actual.sched_priority);
    if (set_error)
        fprintf(stderr, "%s priority request denied: %s\n", name, strerror(set_error));
    return !set_error && policy == SCHED_RR && actual.sched_priority == priority;
}

static bool read_settings(const char *path, relay_settings *settings)
{
    char text[RELAY_SETTINGS_MAX_BYTES + 1];
    FILE *file = fopen(path, "rb");
    if (!file) {
        perror(path);
        return false;
    }
    size_t length = fread(text, 1, sizeof(text), file);
    bool read_ok = !ferror(file);
    fclose(file);
    if (!read_ok) {
        fprintf(stderr, "Cannot read settings from %s\n", path);
        return false;
    }
    relay_settings_errors errors = relay_settings_parse(text, length, settings);
    if (errors || relay_settings_check(settings)) {
        fprintf(stderr, "Settings rejected from %s. Error flags: %#" PRIx32 "\n", path, errors);
        return false;
    }
    return true;
}

static bool flush_events(log_writer *writer)
{
    static const char *const kinds[] = {
        [RELAY_PICKUP] = "pickup",
        [RELAY_TRIP] = "trip",
        [RELAY_RESET] = "reset",
        [RELAY_BREAKER_OPEN] = "breaker_open",
    };
    unsigned read = atomic_load_explicit(&writer->read, memory_order_relaxed);
    unsigned written = atomic_load_explicit(&writer->written, memory_order_acquire);
    if (read == written)
        return true;
    while (read != written) {
        relay_event event = writer->events[read % EVENT_CAPACITY];
        if (fprintf(writer->log, "{\"sequence\":%" PRIu32 ",\"time_ms\":%" PRIu64
                    ",\"kind\":\"%s\",\"current_a\":%.17g}\n",
                    event.sequence, event.time_ms, kinds[event.kind], event.current_a) < 0)
            return false;
        ++read;
    }
    atomic_store_explicit(&writer->read, read, memory_order_release);
    return fflush(writer->log) == 0;
}

static void *write_log(void *context)
{
    log_writer *writer = context;
    bool priority_ok = use_priority("Writer", 10);
    atomic_store(&writer->failed, !priority_ok);
    atomic_store(&writer->ready, true);
    if (!priority_ok)
        return NULL;

    bool reload = false;
    const struct timespec period = {0, 10000000};
    while (!atomic_load(&writer->done)) {
        if (!flush_events(writer))
            break;
        if (reload && !atomic_load(&writer->settings_pending)) {
            if (read_settings(writer->settings_path, &writer->incoming))
                atomic_store(&writer->settings_pending, true);
            reload = false;
        }
        int received = sigtimedwait(&writer->signals, NULL, &period);
        if (received == SIGTERM || received == SIGINT)
            atomic_store(&writer->stop, true);
        else if (received == SIGHUP)
            reload = true;
        else if (received == SIGUSR1)
            atomic_store(&writer->plant, true);
    }
    if (!atomic_load(&writer->done) || !flush_events(writer)) {
        fprintf(stderr, "Could not write the relay event log\n");
        atomic_store(&writer->failed, true);
    }
    return NULL;
}

static void record(relay_process *relay, relay_event_kind kind, uint64_t at)
{
    log_writer *writer = &relay->writer;
    unsigned written = atomic_load_explicit(&writer->written, memory_order_relaxed);
    unsigned read = atomic_load_explicit(&writer->read, memory_order_acquire);
    if (written - read == EVENT_CAPACITY) {
        atomic_store(&writer->failed, true);
        return;
    }
    writer->events[written % EVENT_CAPACITY] = (relay_event){relay->sequence, at, kind, relay->current};
    atomic_store_explicit(&writer->written, written + 1, memory_order_release);
}

static void receive_open(GooseSubscriber subscriber, void *context)
{
    relay_process *relay = context;
    uint32_t state, sequence;
    if (!relay->waiting || !grid_link_read(subscriber, false, &state, &sequence) ||
        state != BREAKER_OPEN || sequence != relay->sequence)
        return;

    relay->waiting = false;
    relay->acknowledged = true;
    record(relay, RELAY_BREAKER_OPEN, grid_now_ms() - relay->start_ms);
}

static const char *sample_loop(relay_process *relay, enum source_mode mode, uint32_t limit,
                               uint32_t *planted)
{
    static const unsigned retry_after_ms[] = {4, 12};
    const unsigned retry_count = sizeof(retry_after_ms) / sizeof(retry_after_ms[0]);
    unsigned repeat = retry_count;
    bool fault = false;
    relay->start_ms = grid_now_ms();
    log_writer *writer = &relay->writer;

    while (!atomic_load(&writer->stop) && !atomic_load(&writer->failed)) {
        uint64_t now = grid_now_ms() - relay->start_ms;
        if (mode == QUIET && now >= (uint64_t)limit * 1000)
            return NULL;
        if (relay->state.phase == RELAY_IDLE) {
            if (atomic_load(&writer->settings_pending)) {
                relay->settings = writer->incoming;
                relay->state = (relay_state){0};
                atomic_store(&writer->settings_pending, false);
            }
            fault = (mode == FAULTS && *planted < limit) ||
                    (mode == MANUAL && atomic_exchange(&writer->plant, false));
            if (fault)
                ++*planted;
        } else if (relay->acknowledged && repeat == retry_count) {
            fault = false;
        }
        relay->current = fault ? 625 : 0;
        if (fault && relay->current < relay->settings.pickup_a)
            relay->current = relay->settings.pickup_a;

        relay_phase previous = relay->state.phase;
        relay_step_result next = relay_step(&relay->settings, relay->state, (relay_sample){now, relay->current});
        relay->state = next.state;
        if (previous == RELAY_IDLE && next.state.phase != RELAY_IDLE) {
            if (++relay->sequence == 0)
                ++relay->sequence;
            record(relay, RELAY_PICKUP, now);
        }
        if (next.trip) {
            relay->trip_time = now;
            relay->waiting = true;
            relay->acknowledged = false;
            record(relay, RELAY_TRIP, now);
            if (!grid_link_publish(&relay->link, true, 1, relay->sequence))
                return "Could not publish the trip";
            repeat = 0;
        } else if (repeat < retry_count && now - relay->trip_time >= retry_after_ms[repeat]) {
            if (!grid_link_publish(&relay->link, false, 1, relay->sequence))
                return "Could not repeat the trip";
            ++repeat;
        }
        for (unsigned i = 0; i < 16 && grid_link_receive(&relay->link); ++i) {}
        if (relay->waiting && now - relay->trip_time >= ACK_LIMIT_MS)
            return "No matching open acknowledgement for the active trip";
        if (previous != RELAY_IDLE && next.state.phase == RELAY_IDLE) {
            record(relay, RELAY_RESET, now);
            relay->acknowledged = false;
            if (mode == FAULTS && *planted == limit)
                return NULL;
        }
        grid_sleep_sample();
    }
    if (atomic_load(&writer->failed))
        return "Relay event writer stopped";
    return mode == MANUAL ? NULL : "Test source stopped early";
}

static bool positive_u32(const char *text, uint32_t *out)
{
    if (!*text || text[strspn(text, "0123456789")])
        return false;
    errno = 0;
    unsigned long value = strtoul(text, NULL, 10);
    if (errno || !value || value > UINT32_MAX)
        return false;
    *out = (uint32_t)value;
    return true;
}

int main(int argc, char **argv)
{
    enum source_mode mode = MANUAL;
    uint32_t limit = 0, first = 1;
    if ((argc == 6 || argc == 7) && !strcmp(argv[4], "faults"))
        mode = FAULTS;
    else if (argc == 6 && !strcmp(argv[4], "quiet"))
        mode = QUIET;

    if ((mode == MANUAL && argc != 4 && (argc != 5 || !positive_u32(argv[4], &first))) ||
        (mode != MANUAL && !positive_u32(argv[5], &limit)) ||
        (argc == 7 && !positive_u32(argv[6], &first))) {
        fprintf(stderr, "Usage: %s CARD SETTINGS EVENTS [FIRST | faults COUNT [FIRST] | quiet SECONDS]\n", argv[0]);
        return 2;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    relay_process relay = {.writer.settings_path = argv[2], .sequence = first - 1};
    log_writer *writer = &relay.writer;
    if (!read_settings(argv[2], &relay.settings))
        return 1;
    if (!grid_link_open(&relay.link, argv[1], false, receive_open, &relay)) {
        fprintf(stderr, "Could not open the relay card %s\n", argv[1]);
        grid_link_close(&relay.link);
        return 1;
    }
    writer->log = fopen(argv[3], "a");
    if (!writer->log) {
        perror(argv[3]);
        grid_link_close(&relay.link);
        return 1;
    }
    sigemptyset(&writer->signals);
    sigaddset(&writer->signals, SIGINT);
    sigaddset(&writer->signals, SIGTERM);
    sigaddset(&writer->signals, SIGHUP);
    sigaddset(&writer->signals, SIGUSR1);
    pthread_t worker;
    int error = pthread_sigmask(SIG_BLOCK, &writer->signals, NULL);
    if (!error)
        error = pthread_create(&worker, NULL, write_log, writer);
    if (error) {
        fprintf(stderr, "Could not start the relay event writer: %s\n", strerror(error));
        fclose(writer->log);
        grid_link_close(&relay.link);
        return 1;
    }
    while (!atomic_load(&writer->ready))
        grid_sleep_sample();

    uint32_t planted = 0;
    const char *failure = "Could not set the relay and writer priorities";
    if (!atomic_load(&writer->failed) && use_priority("Relay", 20)) {
        puts("Relay ready: simulated current");
        failure = sample_loop(&relay, mode, limit, &planted);
    }
    atomic_store(&writer->done, true);
    pthread_join(worker, NULL);
    bool closed = fclose(writer->log) == 0;
    grid_link_close(&relay.link);

    if (mode == FAULTS)
        printf("Planted faults: %" PRIu32 "\n", planted);
    if (failure)
        fprintf(stderr, "%s. Sequence: %" PRIu32 "\n", failure, relay.sequence);
    if (failure || !closed || atomic_load(&writer->failed))
        return 1;
    if (mode == QUIET)
        printf("Quiet completed: %" PRIu32 " seconds, 0 planted faults\n", limit);
    return 0;
}
