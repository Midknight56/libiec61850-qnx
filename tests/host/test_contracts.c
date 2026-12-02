#include "gridrelay/core/relay.h"
#include "breaker/breaker.h"
#include "common/dataset.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Check that a caller can use every contract without a platform library. */
int main(void)
{
    relay_settings settings = {600.0, 100, RELAY_DEFINITE_TIME, 20.0};
    relay_sample sample = {1000, 625.0};
    relay_state state = {0};
    relay_step_result decision = {state, false};
    relay_event event = {1, sample.time_ms, RELAY_TRIP, sample.current_a};
    breaker_state breaker = BREAKER_CLOSED;
    grid_trip_dataset message = {true, event.sequence};
    grid_status_dataset reply = {BREAKER_OPEN, message.sequence};
    relay_settings_errors (*check)(const relay_settings *) = NULL;
    relay_step_result (*step)(const relay_settings *, relay_state, relay_sample) = NULL;
    relay_settings_errors (*parse)(const char *, size_t, relay_settings *) = NULL;
    (void)sizeof(check = relay_settings_check);
    (void)sizeof(step = relay_step);
    (void)sizeof(parse = relay_settings_parse);
    assert(settings.delay_ms == 100 && !decision.trip && event.sequence == 1);
    assert(breaker != BREAKER_OPEN && breaker != BREAKER_TRIPPING);
    assert(message.trip && reply.sequence == event.sequence && reply.state == BREAKER_OPEN);
    assert(GRID_DATASET_COUNT == 2 && GRID_TRIP_INDEX == 0 && GRID_SEQUENCE_INDEX == 1);
    assert(strcmp(GRID_DATASET_REF, "gridrelayLD0/LLN0$Trip") == 0);
    puts("PASS: C99 relay, breaker and dataset contracts");
    return 0;
}
