CC = gcc
CFLAGS = -std=c99 -Wall -Wextra -Werror -pedantic
CORE := ../../../demo/gridrelay/core
OUT ?= $(HOME)/build/libiec61850-qnx/12-e

.PHONY: test relay-check
test: $(OUT)/test-relay $(OUT)/relay-check
	"$(OUT)/test-relay"
	sh test_checker.sh "$(OUT)/relay-check" "$(OUT)"

relay-check: $(OUT)/relay-check

$(OUT)/test-relay: test_relay.c $(CORE)/relay.c $(CORE)/relay.h
	@mkdir -p "$(OUT)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -I$(CORE) test_relay.c $(CORE)/relay.c $(LDFLAGS) $(LDLIBS) -o "$@"

$(OUT)/relay-check: $(CORE)/relay-check.c $(CORE)/relay.c $(CORE)/relay.h
	@mkdir -p "$(OUT)"
	$(CC) $(CPPFLAGS) $(CFLAGS) $(CORE)/relay-check.c $(CORE)/relay.c $(LDFLAGS) $(LDLIBS) -o "$@"
