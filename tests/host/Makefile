CC = gcc
CFLAGS = -std=c99 -Wall -Wextra -Werror -pedantic
ROOT := ../..
OUT ?= $(ROOT)/build/tests-host

.PHONY: test
test:
	@mkdir -p "$(OUT)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -I$(ROOT)/demo test_contracts.c -o "$(OUT)/test_contracts"
	"$(OUT)/test_contracts"
