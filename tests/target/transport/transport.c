#include "hal_socket.h"
#include "hal_thread.h"
#include "hal_time.h"
#include "iec61850_client.h"

#include <arpa/inet.h>
#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static const char reportRef[] = "simpleIOGenericIO/LLN0.RP.EventsRCB01";
static volatile sig_atomic_t signalSeen;
static unsigned int failures;

static void
require(bool condition, const char* message)
{
    if (!condition)
    {
        fprintf(stderr, "FAIL: %s\n", message);
        exit(EXIT_FAILURE);
    }
}

static void
expect(bool condition, const char* message)
{
    printf("%s: %s\n", condition ? "PASS" : "FAIL", message);
    if (!condition)
        failures++;
}

static void
onReport(void* parameter, ClientReport report)
{
    const char* reference = ClientReport_getRcbReference(report);
    MmsValue* values = ClientReport_getDataSetValues(report);

    if (reference && strcmp(reference, reportRef) == 0 && values &&
        MmsValue_getArraySize(values) > 0 &&
        ClientReport_getReasonForInclusion(report, 0) == IEC61850_REASON_GI)
    {
        atomic_store((atomic_bool*)parameter, true);
    }
}

static void
runSession(IedConnection connection, const char* measurement, int session)
{
    printf("Session %d\n", session);
    IedClientError error;
    IedConnection_connect(connection, &error, "127.0.0.1", 8080);
    require(error == IED_ERROR_OK && IedConnection_getState(connection) == IED_STATE_CONNECTED,
            "open client session");
    puts("PASS: connected");

    float value = IedConnection_readFloatValue(connection, &error, measurement, IEC61850_FC_MX);
    require(error == IED_ERROR_OK && isfinite(value) && fabsf(value) <= 1.f, "read example measurement");
    printf("PASS: read %s = %.6f\n", measurement, value);

    ClientReportControlBlock rcb = IedConnection_getRCBValues(connection, &error, reportRef, NULL);
    require(error == IED_ERROR_OK && rcb, "read report settings");
    require(!ClientReportControlBlock_getRptEna(rcb), "report is disabled at start of session");

    atomic_bool reportSeen = ATOMIC_VAR_INIT(false);
    IedConnection_installReportHandler(connection, reportRef, ClientReportControlBlock_getRptId(rcb),
                                       onReport, &reportSeen);
    ClientReportControlBlock_setTrgOps(rcb, TRG_OPT_GI);
    ClientReportControlBlock_setRptEna(rcb, true);
    IedConnection_setRCBValues(connection, &error, rcb, RCB_ELEMENT_RPT_ENA | RCB_ELEMENT_TRG_OPS, true);
    require(error == IED_ERROR_OK, "subscribe to reports");

    ClientReportControlBlock_setGI(rcb, true);
    IedConnection_setRCBValues(connection, &error, rcb, RCB_ELEMENT_GI, true);
    require(error == IED_ERROR_OK, "request a fresh report");

    for (int i = 0; i < 250 && !atomic_load(&reportSeen); i++)
        Thread_sleep(20);
    require(atomic_load(&reportSeen), "receive the requested report");
    printf("PASS: subscribed and received %s\n", reportRef);

    /* Closing the session must release the subscription on the server. */
    IedConnection_uninstallReportHandler(connection, reportRef);
    ClientReportControlBlock_destroy(rcb);
    IedConnection_close(connection);
    for (int i = 0; i < 250 && IedConnection_getState(connection) != IED_STATE_CLOSED; i++)
        Thread_sleep(20);
    require(IedConnection_getState(connection) == IED_STATE_CLOSED, "close client session");
    puts("PASS: disconnected");
}

static void
onSignal(int signalNumber)
{
    (void)signalNumber;
    signalSeen = 1;
}

static void
checkSockets(void)
{
    int listener = socket(AF_INET, SOCK_STREAM, 0);
    require(listener >= 0, "create local listener");
    struct sockaddr_in address = {0};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    require(bind(listener, (struct sockaddr*)&address, sizeof(address)) == 0, "bind local listener");
    require(listen(listener, 1) == 0, "listen on local socket");
    socklen_t addressSize = sizeof(address);
    require(getsockname(listener, (struct sockaddr*)&address, &addressSize) == 0, "get local port");

    Socket client = TcpSocket_create();
    require(client && Socket_connect(client, "127.0.0.1", ntohs(address.sin_port)), "connect local socket");
    int peer = accept(listener, NULL, NULL);
    require(peer >= 0, "accept local socket");
    close(listener);

    HandleSet sockets = Handleset_new();
    require(sockets != NULL, "create socket set");
    Handleset_addSocket(sockets, client);
    require(Handleset_waitReady(sockets, 30) == 0, "idle socket times out");
    puts("PASS: idle socket timeout");

    uint8_t byte = 42;
    require(write(peer, &byte, 1) == 1, "send local byte");
    require(Handleset_waitReady(sockets, 1000) == 1, "socket with pending data is ready");
    uint8_t received = 0;
    require(Socket_read(client, &received, 1) == 1 && received == byte, "read pending byte");
    puts("PASS: socket ready and byte read");

    signalSeen = 0;
    struct itimerval timer = {0};
    timer.it_value.tv_usec = 50000;
    uint64_t waitStarted = Hal_getMonotonicTimeInMs();
    require(setitimer(ITIMER_REAL, &timer, NULL) == 0, "arm signal for socket wait");
    int ready = Handleset_waitReady(sockets, 250);
    uint64_t waitEnded = Hal_getMonotonicTimeInMs();
    require(signalSeen, "signal reached socket wait");
    expect(ready == 0 && waitEnded - waitStarted >= 200, "signal preserves the socket timeout");

    Handleset_removeSocket(sockets, client);
    Handleset_destroy(sockets);
    Socket_destroy(client);
    close(peer);
}

struct Worker
{
    pthread_t receiver;
    Semaphore gate;
    atomic_bool posted;
    int signalError;
};

static void*
signalWorker(void* parameter)
{
    struct Worker* worker = parameter;
    Thread_sleep(100);
    worker->signalError = pthread_kill(worker->receiver, SIGUSR1);
    Thread_sleep(100);
    atomic_store(&worker->posted, true);
    Semaphore_post(worker->gate);
    return NULL;
}

static void
checkThread(void)
{
    struct Worker worker = {
        .receiver = pthread_self(),
        .gate = Semaphore_create(0),
        .posted = ATOMIC_VAR_INIT(false),
    };
    Thread thread = Thread_create(signalWorker, &worker, false);
    require(thread && worker.gate, "create worker and its semaphore");
    signalSeen = 0;
    Thread_start(thread);
    Semaphore_wait(worker.gate);
    bool posted = atomic_load(&worker.posted);
    Thread_destroy(thread);
    Semaphore_destroy(worker.gate);
    require(worker.signalError == 0 && signalSeen, "worker delivered its signal");
    expect(posted, "semaphore waits for the worker post after a signal");
    puts("PASS: worker created, signalled and joined");
}

static uint64_t
readClock(clockid_t clock, uint64_t unitsPerSecond)
{
    struct timespec time;
    require(clock_gettime(clock, &time) == 0, "read Unix clock");
    return (uint64_t)time.tv_sec * unitsPerSecond +
        (uint64_t)time.tv_nsec / (1000000000 / unitsPerSecond);
}

static void
checkTime(void)
{
    uint64_t before = readClock(CLOCK_REALTIME, 1000);
    uint64_t value = Hal_getTimeInMs();
    uint64_t after = readClock(CLOCK_REALTIME, 1000);
    expect(before <= value && value <= after, "wall clock milliseconds match the Unix clock");

    before = readClock(CLOCK_REALTIME, 1000000000);
    value = Hal_getTimeInNs();
    after = readClock(CLOCK_REALTIME, 1000000000);
    expect(before <= value && value <= after, "wall clock nanoseconds match the Unix clock");
    require(geteuid() != 0, "run the clock setter check as the guest user");
    errno = 0;
    expect(!Hal_setTimeInNs(after) && errno == EPERM, "wall clock setter reports denied permission");

    before = readClock(CLOCK_MONOTONIC, 1000);
    value = Hal_getMonotonicTimeInMs();
    after = readClock(CLOCK_MONOTONIC, 1000);
    expect(before <= value && value <= after, "monotonic milliseconds use the monotonic clock");

    before = readClock(CLOCK_MONOTONIC, 1000000000);
    value = Hal_getMonotonicTimeInNs();
    after = readClock(CLOCK_MONOTONIC, 1000000000);
    expect(before <= value && value <= after, "monotonic nanoseconds use the monotonic clock");
}

int
main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    IedConnection connection = IedConnection_create();
    require(connection != NULL, "create client");
    IedConnection_setConnectTimeout(connection, 5000);
    IedConnection_setRequestTimeout(connection, 5000);
    runSession(connection, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", 1);
    runSession(connection, "simpleIOGenericIO/GGIO1.AnIn2.mag.f", 2);
    IedConnection_destroy(connection);

    struct sigaction action = {0};
    sigemptyset(&action.sa_mask);
    action.sa_handler = onSignal;
    require(sigaction(SIGALRM, &action, NULL) == 0, "register socket signal handler");
    require(sigaction(SIGUSR1, &action, NULL) == 0, "register worker signal handler");
    checkSockets();
    checkThread();
    checkTime();

    if (failures > 0)
        return EXIT_FAILURE;

    puts("PASS: two client sessions, sockets, worker and clocks");
    return EXIT_SUCCESS;
}
