/* SPDX-License-Identifier: GPL-3.0-or-later */
#define _QNX_SOURCE
#include "event_device.h"
#include "../core/event_history.h"

#include <errno.h>
#include <inttypes.h>
#include <stdlib.h>
#include <sys/iofunc.h>
#include <sys/dispatch.h>
#include <sys/neutrino.h>
#include <time.h>

enum { HISTORY_BYTES = 512 * 1024, MAX_WAITERS = 32, MAX_REPLY = 8192 };
static const char event_path[] = "/dev/relay/events";

typedef struct {
    iofunc_ocb_t *ocb;
    rcvid_t rcvid;
    int scoid, coid;
    size_t size;
} pending_read;

struct event_device {
    iofunc_attr_t attr;
    resmgr_connect_funcs_t connect;
    resmgr_io_funcs_t io;
    dispatch_t *dispatch;
    dispatch_context_t *context;
    int attachment;
    pending_read waiting[MAX_WAITERS];
    event_history history;
    char bytes[HISTORY_BYTES];
};

/* This thread alone owns the history and the pending reads. */
static int reply_read(event_device *device, iofunc_ocb_t *ocb, rcvid_t rcvid, size_t size)
{
    if (!size) {
        MsgReply(rcvid, 0, NULL, 0);
        return _RESMGR_NOREPLY;
    }
    char bytes[MAX_REPLY];
    /* Store the byte position plus one so zero marks a new reader. */
    uint64_t cursor = ocb->offset ? (uint64_t)ocb->offset - 1 : device->history.first;
    if (size > sizeof(bytes))
        size = sizeof(bytes);
    ssize_t count = event_history_read(&device->history, &cursor, bytes, size);
    if (count < 0) {
        ocb->offset = (off_t)(cursor + 1);
        return errno;
    }
    if (count == 0) {
        ocb->offset = (off_t)(cursor + 1);
        return EAGAIN;
    }
    if (MsgReply(rcvid, (int)count, bytes, (size_t)count) == 0)
        ocb->offset = (off_t)(cursor + 1);
    return _RESMGR_NOREPLY;
}

static int read_events(resmgr_context_t *ctp, io_read_t *msg, iofunc_ocb_t *ocb)
{
    int nonblock;
    int status = iofunc_read_verify(ctp, msg, ocb, &nonblock);
    if (status != EOK)
        return status;
    if ((msg->i.xtype & _IO_XTYPE_MASK) != _IO_XTYPE_NONE || (msg->i.combine_len & _IO_COMBINE_FLAG))
        return ENOSYS;

    event_device *device = (event_device *)ocb->attr;
    size_t size = msg->i.nbytes;
    if (msg->i.type == _IO_READ64 && msg->i64.nbytes_hi != 0)
        size = MAX_REPLY;
    status = reply_read(device, ocb, ctp->rcvid, size);
    if (status != EAGAIN || nonblock)
        return status;

    for (size_t i = 0; i < MAX_WAITERS; ++i) {
        if (!device->waiting[i].rcvid) {
            device->waiting[i] = (pending_read){ocb, ctp->rcvid, ctp->info.scoid, ctp->info.coid, size};
            return _RESMGR_NOREPLY;
        }
    }
    return EBUSY;
}

static int unblock_read(resmgr_context_t *ctp, io_pulse_t *msg, iofunc_ocb_t *ocb)
{
    int status = iofunc_unblock_default(ctp, msg, ocb);
    if (status != _RESMGR_DEFAULT)
        return status;
    struct _msg_info info;
    if (MsgInfo(ctp->rcvid, &info) == -1 || !(info.flags & _NTO_MI_UNBLOCK_REQ))
        return _RESMGR_NOREPLY;

    event_device *device = (event_device *)ocb->attr;
    for (size_t i = 0; i < MAX_WAITERS; ++i) {
        pending_read *read = &device->waiting[i];
        if (read->rcvid == ctp->rcvid) {
            MsgError(read->rcvid, -1);
            read->rcvid = 0;
            break;
        }
    }
    return _RESMGR_NOREPLY;
}

static int close_reader(resmgr_context_t *ctp, io_close_t *msg, iofunc_ocb_t *ocb)
{
    event_device *device = (event_device *)ocb->attr;
    for (size_t i = 0; i < MAX_WAITERS; ++i) {
        pending_read *read = &device->waiting[i];
        if (read->rcvid && read->scoid == ctp->info.scoid && read->coid == ctp->info.coid) {
            MsgError(read->rcvid, EBADF);
            read->rcvid = 0;
        }
    }
    return iofunc_close_dup_default(ctp, msg, ocb);
}

static int reject_seek(resmgr_context_t *ctp, io_lseek_t *msg, iofunc_ocb_t *ocb)
{
    (void)ctp;
    (void)msg;
    (void)ocb;
    return ESPIPE;
}

static int on_timeout(message_context_t *ctp, int code, unsigned flags, void *handle)
{
    (void)ctp;
    (void)code;
    (void)flags;
    (void)handle;
    return 0;
}

event_device *event_device_open(void)
{
    event_device *device = calloc(1, sizeof(*device));
    if (!device)
        return NULL;
    device->history = (event_history){.bytes = device->bytes, .capacity = sizeof(device->bytes)};
    device->attachment = -1;
    int chid = ChannelCreate(_NTO_CHF_UNBLOCK | _NTO_CHF_DISCONNECT | _NTO_CHF_FIXED_PRIORITY);
    if (chid == -1)
        goto failed;
    device->dispatch = dispatch_create_channel(chid, 0);
    if (!device->dispatch) {
        int error = errno;
        ChannelDestroy(chid);
        errno = error;
        goto failed;
    }
    iofunc_attr_init(&device->attr, S_IFCHR | 0444, NULL, NULL);
    iofunc_func_init(_RESMGR_CONNECT_NFUNCS, &device->connect, _RESMGR_IO_NFUNCS, &device->io);
    device->io.read = read_events;
    device->io.read64 = read_events;
    device->io.unblock = unblock_read;
    device->io.close_dup = close_reader;
    device->io.lseek = reject_seek;
    device->attachment = resmgr_attach(device->dispatch, NULL, event_path, _FTYPE_ANY, 0,
                                       &device->connect, &device->io, &device->attr);
    message_attr_t messages = {.flags = MSG_FLAG_TIMEOUT_FUNC};
    struct timespec timeout = {.tv_nsec = 10000000};
    if (device->attachment == -1 ||
        message_attach(device->dispatch, &messages, 0, 0, on_timeout, NULL) == -1 ||
        dispatch_timeout(device->dispatch, &timeout) == -1)
        goto failed;
    device->context = dispatch_context_alloc(device->dispatch);
    if (device->context)
        return device;

failed:
    {
        int error = errno;
        event_device_close(device);
        errno = error;
        return NULL;
    }
}

bool event_device_append(event_device *device, FILE *mirror, relay_event event)
{
    static const char *const kinds[] = {
        [RELAY_PICKUP] = "pickup",
        [RELAY_TRIP] = "trip",
        [RELAY_RESET] = "reset",
        [RELAY_BREAKER_OPEN] = "breaker_open",
    };
    char line[128];
    int length = snprintf(line, sizeof(line), "{\"sequence\":%" PRIu32 ",\"time_ms\":%" PRIu64
                          ",\"kind\":\"%s\",\"current_a\":%.17g}\n",
                          event.sequence, event.time_ms, kinds[event.kind], event.current_a);
    if (length <= 0 || (size_t)length >= sizeof(line))
        return false;
    return event_history_append(&device->history, line, (size_t)length) &&
           (!mirror || fwrite(line, 1, (size_t)length, mirror) == (size_t)length);
}

void event_device_wake_readers(event_device *device)
{
    for (size_t i = 0; i < MAX_WAITERS; ++i) {
        pending_read *read = &device->waiting[i];
        if (!read->rcvid)
            continue;
        int status = reply_read(device, read->ocb, read->rcvid, read->size);
        if (status == EAGAIN)
            continue;
        if (status != _RESMGR_NOREPLY)
            MsgError(read->rcvid, status);
        read->rcvid = 0;
    }
}

bool event_device_dispatch(event_device *device)
{
    if (dispatch_block(device->context) == NULL)
        return errno == EINTR || errno == ETIMEDOUT;
    dispatch_handler(device->context);
    return true;
}

void event_device_close(event_device *device)
{
    for (size_t i = 0; i < MAX_WAITERS; ++i) {
        if (device->waiting[i].rcvid)
            MsgError(device->waiting[i].rcvid, ENODEV);
    }
    if (device->attachment != -1)
        resmgr_detach(device->dispatch, device->attachment, _RESMGR_DETACH_ALL);
    if (device->context)
        dispatch_context_free(device->context);
    if (device->dispatch)
        dispatch_destroy(device->dispatch);
    free(device);
}
