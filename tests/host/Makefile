CC = gcc
CFLAGS = -std=c99 -Wall -Wextra -Werror -pedantic
ROOT := ../..
FOUNDATION_WORK ?= $(HOME)/build/libiec61850-qnx/foundation-12
OUT ?= $(FOUNDATION_WORK)/build-tests

.PHONY: test
test:
	@mkdir -p "$(OUT)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -I$(ROOT)/demo test_contracts.c -o "$(OUT)/test_contracts"
	"$(OUT)/test_contracts"
