# SPDX-License-Identifier: MIT
# Build yupei-thp-finger: finger-only Novatek NT36532E THP daemon for Xiaomi Pad 8 (yupei).
#
# Requires PIANO_THP_SRC pointing to the upstream xiaomipad-8pro-mainline
# `device/piano-thp/src` directory (contains the open-source C++20 THP pipeline)
# and nlohmann/json.hpp (e.g. apt install nlohmann-json3-dev, or JSON_INCLUDE=...).

CROSS_COMPILE ?= aarch64-linux-gnu-
ifeq ($(origin CXX),default)
CXX := $(CROSS_COMPILE)g++
endif
PIANO_THP_SRC ?= ../../work/xiaomipad-8pro-mainline/device/piano-thp/src
JSON_INCLUDE ?=
OUT ?= build
TARGET ?= $(OUT)/yupei-thp-finger

override CPPFLAGS += -I$(PIANO_THP_SRC) $(if $(JSON_INCLUDE),-I$(JSON_INCLUDE))
CXXFLAGS ?= -O2
override CXXFLAGS += -std=c++20 -Wall -Wextra -MMD -MP
override CXXFLAGS += $(if $(JSON_INCLUDE),-ffile-prefix-map=$(JSON_INCLUDE)=/usr/include)
LDFLAGS ?= -static

PIANO_MODULES := \
	nvt_touch_core \
	nvt_finger_filter \
	frame \
	processor \
	nvt_stylus \
	nvt_stylus_frame \
	nvt_stylus_core \
	pen \
	calibration \
	panel \
	stream \
	live_pipeline \
	input

PIANO_OBJS := $(addprefix $(OUT)/,$(addsuffix .o,$(PIANO_MODULES)))
LOCAL_OBJS := $(OUT)/yupei_thp_finger.o

.PHONY: all clean check-src

all: check-src $(TARGET)

check-src:
	@if [ ! -f "$(PIANO_THP_SRC)/live_pipeline.hpp" ]; then \
		echo "ERROR: PIANO_THP_SRC=$(PIANO_THP_SRC) missing live_pipeline.hpp" >&2; \
		echo "Clone https://github.com/yzddmr6/xiaomipad-8pro-mainline and pass PIANO_THP_SRC=<repo>/device/piano-thp/src" >&2; \
		exit 1; \
	fi

$(OUT):
	mkdir -p "$@"

$(OUT)/yupei_thp_finger.o: yupei_thp_finger.cpp | $(OUT)
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -c $< -o $@

$(OUT)/%.o: $(PIANO_THP_SRC)/%.cpp | $(OUT)
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -c $< -o $@

$(TARGET): $(LOCAL_OBJS) $(PIANO_OBJS)
	$(CXX) $(LDFLAGS) $^ $(LDLIBS) -o $@

clean:
	rm -rf $(OUT)

-include $(LOCAL_OBJS:.o=.d) $(PIANO_OBJS:.o=.d)
