FOUNDATION_WORK ?= $(HOME)/build/libiec61850-qnx/12-f
UPSTREAM := $(FOUNDATION_WORK)/_upstream/libiec61850
BUILD := $(FOUNDATION_WORK)/build-x86_64
QCC ?= qcc
QNX_ARCH ?= gcc_ntox86_64
INCLUDES := $(addprefix -I$(UPSTREAM)/,hal/inc src/goose src/common/inc \
    src/iec61850/inc src/mms/inc src/logging src/r_session)
CFLAGS := -std=c11 -Wall -Wextra -Werror -O2
LIBS := $(BUILD)/src/libiec61850.a $(BUILD)/hal/libhal.a
COMMON := goose_link.c goose_link.h ../../common/dataset.h
EVENTS := event_device.c event_device.h ../core/event_history.c ../core/event_history.h

.PHONY: guest
guest: $(FOUNDATION_WORK)/grid-relay $(FOUNDATION_WORK)/sim-breaker

$(FOUNDATION_WORK)/relay-core.o: ../core/relay.c ../core/relay.h
	$(QCC) -V$(QNX_ARCH) $(CPPFLAGS) $(CFLAGS) -c ../core/relay.c -o "$@"

$(FOUNDATION_WORK)/grid-relay: relay.c ../core/relay.h ../../breaker/breaker.h $(COMMON) $(EVENTS) $(LIBS) $(FOUNDATION_WORK)/relay-core.o
	$(QCC) -V$(QNX_ARCH) $(CPPFLAGS) $(CFLAGS) $(INCLUDES) \
	    relay.c goose_link.c event_device.c ../core/event_history.c \
	    $(FOUNDATION_WORK)/relay-core.o $(LIBS) -lsocket -lm -o "$@"

$(FOUNDATION_WORK)/sim-breaker: ../../breaker/breaker.c ../../breaker/breaker.h $(COMMON) $(LIBS)
	$(QCC) -V$(QNX_ARCH) $(CPPFLAGS) $(CFLAGS) $(INCLUDES) \
	    ../../breaker/breaker.c goose_link.c $(LIBS) -lsocket -o "$@"
