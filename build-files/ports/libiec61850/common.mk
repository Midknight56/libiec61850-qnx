PORT_DIR := $(abspath ..)
FOUNDATION_WORK ?= $(HOME)/build/libiec61850-qnx/12-h
BUILD_JOBS ?= 2
RECIPE_WORK := $(abspath $(FOUNDATION_WORK))/recipe
SOURCE := $(RECIPE_WORK)/upstream
BUILD := $(RECIPE_WORK)/$(RECIPE_CPU)
STAGE ?= $(BUILD)/stage

.PHONY: all install
all:
	@mkdir -p "$(RECIPE_WORK)"
	flock "$(RECIPE_WORK)/source.lock" bash "$(PORT_DIR)/fetch-upstream.sh" "$(SOURCE)"
	flock -s "$(RECIPE_WORK)/source.lock" cmake -S "$(SOURCE)" -B "$(BUILD)" -G Ninja \
		-DCMAKE_TOOLCHAIN_FILE="$(PORT_DIR)/cmake/qnx.toolchain.cmake" \
		-DQNX_ARCH="$(RECIPE_CPU)" -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local
	flock -s "$(RECIPE_WORK)/source.lock" cmake --build "$(BUILD)" --parallel "$(BUILD_JOBS)"

install: all
	DESTDIR="$(abspath $(STAGE))" cmake --install "$(BUILD)"
