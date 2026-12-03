CC = gcc
CFLAGS = -std=c99 -Wall -Wextra -Werror -pedantic
OUT ?= $(HOME)/build/libiec61850-qnx/12-g
QCC ?= qcc
QNX_ARCH ?= gcc_ntox86_64

.PHONY: host guest
host: $(OUT)/relay-page
guest: $(OUT)/relay-page-qnx

$(OUT)/relay-page: server.c
	@mkdir -p "$(OUT)"
	$(CC) $(CPPFLAGS) $(CFLAGS) server.c $(LDFLAGS) $(LDLIBS) -o "$@"

$(OUT)/relay-page-qnx: server.c
	@mkdir -p "$(OUT)"
	$(QCC) -V$(QNX_ARCH) $(CPPFLAGS) $(CFLAGS) server.c $(LDFLAGS) -lsocket $(LDLIBS) -o "$@"
