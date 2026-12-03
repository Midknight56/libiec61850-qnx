/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _POSIX_C_SOURCE 200809L
#define _QNX_SOURCE
#include "../core/relay.h"
#include "../../breaker/breaker.h"
#include "event_device.h"
#include "goose_link.h"

#include <errno.h>
#include <inttypes.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/neutrino.h>
#include <time.h>

enum { EVENT_CAPACITY = 256, ACK_LIMIT_MS = 2000 };

/* The relay's own priority settings. GRID_FLAT_PRIORITY=N puts all three
 * relay threads at N, for the control run in T7. */
static int relay_priority = 20, sender_priority = 21, writer_priority = 10;
enum source_mode { MANUAL, FAULTS, QUIET, BATCH };
enum pulse_code { SAMPLE = _PULSE_CODE_MINAVAIL, TRIP, REPEAT, FINAL_REPEAT, STOP };

typedef struct {
    int chid, coid;
} pulse_channel;

typedef struct {
    pulse_channel channel;
    grid_link *link;
    atomic_bool failed, ready;
    atomic_uint completed;
} trip_sender;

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
    trip_sender sender;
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

static bool open_channel(pulse_channel *channel)
{
    channel->chid = ChannelCreate(_NTO_CHF_PRIVATE | _NTO_CHF_FIXED_PRIORITY);
    if (channel->chid == -1)
        return false;
    channel->coid = ConnectAttach(0, 0, channel->chid, _NTO_SIDE_CHANNEL, 0);
    if (channel->coid != -1)
        return true;
    int error = errno;
    ChannelDestroy(channel->chid);
    errno = error;
    return false;
}

static void close_channel(pulse_channel channel)
{
    ConnectDetach(channel.coid);
    ChannelDestroy(channel.chid);
}

static bool receive_pulse(int chid, struct _pulse *pulse)
{
    int result;
    do {
        result = MsgReceivePulse(chid, pulse, sizeof(*pulse), NULL);
    } while (result == -1 && errno == EINTR);
    return result != -1;
}

static bool send_trip(trip_sender *sender, enum pulse_code code, uint32_t sequence)
{
    return MsgSendPulse(sender->channel.coid, sender_priority, code, (int32_t)sequence) == 0;
}

static void *publish_trips(void *context)
{
    trip_sender *sender = context;
    bool priority_ok = use_priority("Sender", sender_priority);
    atomic_store(&sender->failed, !priority_ok);
    atomic_store(&sender->ready, true);
    if (!priority_ok)
        return NULL;

    struct _pulse pulse;
    while (receive_pulse(sender->channel.chid, &pulse)) {
        if (pulse.code == STOP)
            return NULL;
        uint32_t sequence = (uint32_t)pulse.value.sival_int;
        if (!grid_link_publish(sender->link, pulse.code == TRIP, 1, sequence))
            break;
        if (pulse.code == FINAL_REPEAT)
            atomic_store(&sender->completed, sequence);
    }
    atomic_store(&sender->failed, true);
    return NULL;
}

static bool flush_events(log_writer *writer, event_device *device)
{
    unsigned read = atomic_load_explicit(&writer->read, memory_order_relaxed);
    unsigned written = atomic_load_explicit(&writer->written, memory_order_acquire);
    if (read == written)
        return true;
    while (read != written) {
        relay_event event = writer->events[read % EVENT_CAPACITY];
        if (!event_device_append(device, writer->log, event))
            return false;
        ++read;
    }
    atomic_store_explicit(&writer->read, read, memory_order_release);
    event_device_wake_readers(device);
    return !writer->log || fflush(writer->log) == 0;
}

static void *write_log(void *context)
{
    log_writer *writer = context;
    event_device *device = use_priority("Writer", writer_priority) ? event_device_open() : NULL;
    atomic_store(&writer->failed, !device);
    atomic_store(&writer->ready, true);
    if (!device) {
        perror("Open relay event device");
        return NULL;
    }

    bool reload = false;
    const struct timespec immediate = {0};
    while (!atomic_load(&writer->done)) {
        if (!flush_events(writer, device))
            break;
        if (reload && !atomic_load(&writer->settings_pending)) {
            if (read_settings(writer->settings_path, &writer->incoming))
                atomic_store(&writer->settings_pending, true);
            reload = false;
        }
        int received = sigtimedwait(&writer->signals, NULL, &immediate);
        if (received == SIGTERM || received == SIGINT)
            atomic_store(&writer->stop, true);
        else if (received == SIGHUP)
            reload = true;
        else if (received == SIGUSR1)
            atomic_store(&writer->plant, true);
        if (!event_device_dispatch(device))
            break;
    }
    if (!atomic_load(&writer->done) || !flush_events(writer, device)) {
        fprintf(stderr, "Could not serve the relay event log\n");
        atomic_store(&writer->failed, true);
    }
    event_device_close(device);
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

static const char *sample_loop(relay_process *relay, int chid, enum source_mode mode,
                               uint32_t limit, uint32_t *planted)
{
    static const unsigned retry_after_ms[] = {4, 12};
    const unsigned retry_count = sizeof(retry_after_ms) / sizeof(retry_after_ms[0]);
    unsigned repeat = retry_count;
    bool fault = false;
    bool batch_started = false;
    relay->start_ms = grid_now_ms();
    log_writer *writer = &relay->writer;
    trip_sender *sender = &relay->sender;

    struct _pulse pulse;
    while (receive_pulse(chid, &pulse)) {
        if (atomic_load(&writer->failed))
            return "Relay event writer stopped";
        if (atomic_load(&sender->failed))
            return "Trip sender stopped";
        if (atomic_load(&writer->stop))
            return mode == MANUAL || (mode == BATCH && *planted == limit &&
                                      relay->state.phase == RELAY_IDLE)
                ? NULL : "Test source stopped early";
        if (pulse.code != SAMPLE)
            continue;
        uint64_t now = grid_now_ms() - relay->start_ms;
        if (mode == QUIET && now >= (uint64_t)limit * 1000)
            return NULL;
        if (relay->state.phase == RELAY_IDLE) {
            if (atomic_load(&writer->settings_pending)) {
                relay->settings = writer->incoming;
                relay->state = (relay_state){0};
                atomic_store(&writer->settings_pending, false);
            }
            if (mode == BATCH && atomic_exchange(&writer->plant, false))
                batch_started = true;
            fault = ((mode == FAULTS || batch_started) && *planted < limit) ||
                    (mode == MANUAL && atomic_exchange(&writer->plant, false));
            if (fault)
                ++*planted;
        } else if (relay->acknowledged && repeat == retry_count &&
                   atomic_load(&sender->completed) == relay->sequence) {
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
            if (!send_trip(sender, TRIP, relay->sequence))
                return "Could not queue the trip";
            record(relay, RELAY_TRIP, now);
            repeat = 0;
        } else if (repeat < retry_count && now - relay->trip_time >= retry_after_ms[repeat]) {
            ++repeat;
            if (!send_trip(sender, repeat == retry_count ? FINAL_REPEAT : REPEAT, relay->sequence))
                return "Could not queue the repeat";
        }
        for (unsigned i = 0; i < 16 && grid_link_receive(&relay->link); ++i) {}
        if (relay->state.phase == RELAY_LATCHED && now - relay->trip_time >= ACK_LIMIT_MS) {
            if (relay->waiting)
                return "No matching open acknowledgement for the active trip";
            if (atomic_load(&sender->completed) != relay->sequence)
                return "Trip repeats did not complete";
        }
        if (previous != RELAY_IDLE && next.state.phase == RELAY_IDLE) {
            record(relay, RELAY_RESET, now);
            relay->acknowledged = false;
            if (mode == FAULTS && *planted == limit)
                return NULL;
            if (mode == BATCH && *planted == limit)
                printf("Planted faults: %" PRIu32 "\n", *planted);
        }
    }
    return "Could not receive the sample pulse";
}

static const char *run_samples(relay_process *relay, enum source_mode mode, uint32_t limit,
                                uint32_t *planted)
{
    pulse_channel channel;
    if (!open_channel(&channel))
        return "Could not open the sample channel";
    struct sigevent event;
    SIGEV_PULSE_INIT(&event, channel.coid, 20, SAMPLE, 0);
    timer_t timer;
    const char *failure = "Could not create the sample timer";
    if (timer_create(CLOCK_MONOTONIC, &event, &timer) == 0) {
        const struct itimerspec period = {.it_interval.tv_nsec = 2000000, .it_value.tv_nsec = 2000000};
        failure = "Could not start the sample timer";
        if (timer_settime(timer, 0, &period, NULL) == 0) {
            puts("Relay ready: simulated current");
            failure = sample_loop(relay, channel.chid, mode, limit, planted);
        }
        timer_delete(timer);
    }
    close_channel(channel);
    return failure;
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
    else if ((argc == 6 || argc == 7) && !strcmp(argv[4], "batch"))
        mode = BATCH;
    else if (argc == 6 && !strcmp(argv[4], "quiet"))
        mode = QUIET;

    if ((mode == MANUAL && argc != 4 && (argc != 5 || !positive_u32(argv[4], &first))) ||
        (mode != MANUAL && !positive_u32(argv[5], &limit)) ||
        (argc == 7 && !positive_u32(argv[6], &first))) {
        fprintf(stderr, "Usage: %s CARD SETTINGS MIRROR [FIRST | faults COUNT [FIRST] | batch COUNT [FIRST] | quiet SECONDS]\n", argv[0]);
        return 2;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    const char *flat = getenv("GRID_FLAT_PRIORITY");
    if (flat) {
        uint32_t level = 0;
        if (!positive_u32(flat, &level) || level > 63) {
            fprintf(stderr, "GRID_FLAT_PRIORITY must be a priority from 1 to 63\n");
            return 2;
        }
        relay_priority = sender_priority = writer_priority = (int)level;
        printf("Priority setting: all relay threads at %d\n", (int)level);
    }
    relay_process relay = {.writer.settings_path = argv[2], .sequence = first - 1};
    log_writer *writer = &relay.writer;
    if (!read_settings(argv[2], &relay.settings))
        return 1;
    if (!grid_link_open(&relay.link, argv[1], false, receive_open, &relay)) {
        fprintf(stderr, "Could not open the relay card %s\n", argv[1]);
        grid_link_close(&relay.link);
        return 1;
    }
    if (strcmp(argv[3], "-") && !(writer->log = fopen(argv[3], "a"))) {
        perror(argv[3]);
        grid_link_close(&relay.link);
        return 1;
    }
    sigemptyset(&writer->signals);
    sigaddset(&writer->signals, SIGINT);
    sigaddset(&writer->signals, SIGTERM);
    sigaddset(&writer->signals, SIGHUP);
    sigaddset(&writer->signals, SIGUSR1);
    pthread_t worker, sender_thread;
    trip_sender *sender = &relay.sender;
    sender->link = &relay.link;
    int error = pthread_sigmask(SIG_BLOCK, &writer->signals, NULL);
    if (!error && !open_channel(&sender->channel))
        error = errno;
    bool channel_open = !error;
    if (!error)
        error = pthread_create(&sender_thread, NULL, publish_trips, sender);
    bool sender_started = !error;
    if (sender_started)
        error = pthread_create(&worker, NULL, write_log, writer);
    bool writer_started = !error;
    uint32_t planted = 0;
    const char *failure = "Could not set the relay thread priorities or open the event device";
    if (error) {
        fprintf(stderr, "Could not start the relay threads: %s\n", strerror(error));
        failure = "Relay startup stopped";
    } else {
        while (!atomic_load(&writer->ready) || !atomic_load(&sender->ready))
            grid_sleep_sample();
        if (!atomic_load(&writer->failed) && !atomic_load(&sender->failed) && use_priority("Relay", relay_priority))
            failure = run_samples(&relay, mode, limit, &planted);
    }
    if (sender_started) {
        if (!send_trip(sender, STOP, 0)) {
            close_channel(sender->channel);
            channel_open = false;
        }
        pthread_join(sender_thread, NULL);
    }
    if (channel_open)
        close_channel(sender->channel);
    if (writer_started) {
        atomic_store(&writer->done, true);
        pthread_join(worker, NULL);
    }
    bool closed = !writer->log || fclose(writer->log) == 0;
    grid_link_close(&relay.link);

    if (mode == FAULTS)
        printf("Planted faults: %" PRIu32 "\n", planted);
    if (failure)
        fprintf(stderr, "%s. Sequence: %" PRIu32 "\n", failure, relay.sequence);
    if (failure || !closed || atomic_load(&writer->failed) || atomic_load(&sender->failed))
        return 1;
    if (mode == QUIET)
        printf("Quiet completed: %" PRIu32 " seconds, 0 planted faults\n", limit);
    return 0;
}
