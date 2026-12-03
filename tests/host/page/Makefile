CC = gcc
CFLAGS = -std=c99 -Wall -Wextra -Werror -pedantic
ROOT := ../../..
OUT ?= $(HOME)/build/libiec61850-qnx/12-g
export FOUNDATION_WORK := $(OUT)
CHROME ?= $(HOME)/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell

.PHONY: test test-settings test-page checker
test: test-settings test-page

checker:
	$(MAKE) -C ../relay relay-check OUT="$(OUT)"

test-settings: checker
	python3 test_page.py "$(ROOT)" "$(OUT)" --settings

test-page: checker
	$(MAKE) -C "$(ROOT)/demo/page" host OUT="$(OUT)" CC="$(CC)" CFLAGS="$(CFLAGS)"
	python3 test_page.py "$(ROOT)" "$(OUT)" --chrome "$(CHROME)"
