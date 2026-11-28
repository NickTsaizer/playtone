BEND ?= bend
CC := clang
PKG_CONFIG ?= pkg-config
BUILD ?= build
CFLAGS ?= -O2

packages := 'libavformat >= 61.7.100' libavcodec libavutil libswresample libswscale alsa libcurl libsixel zlib
media_flags := -Isrc $(shell $(PKG_CONFIG) --cflags --libs $(packages))
sources := $(wildcard src/*.bend src/*.c src/*.h)
fixture := tests/fixtures/av_input.c

.PHONY: all
all: $(BUILD)/playtone

$(BUILD):
	mkdir -p "$@"

$(BUILD)/playtone.c: src/main.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/decoder-tests.c: tests/decoder_reconnect.bend tests/fixtures/listener_port.c tests/audio_stream.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/cache-tests.c: tests/played_cache.bend tests/decoder_reconnect.bend tests/audio_stream.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/error-log-tests.c: tests/error_log.bend src/errors.bend src/playback.bend src/error_log.c src/error_log.h | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/tui-lease.c: tests/fixtures/tui_lease.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/error-log-tests $(BUILD)/tui-lease: %: %.c
	$(CC) $(CPPFLAGS) $(CFLAGS) "$<" -o "$@" $(LDFLAGS) -Isrc -pthread -lm

$(BUILD)/playtone $(BUILD)/cache-tests: %: %.c
	$(PKG_CONFIG) --print-errors --exists $(packages)
	$(CC) $(CPPFLAGS) $(CFLAGS) "$<" -o "$@" $(LDFLAGS) -pthread -lm $(media_flags)

$(BUILD)/playtone-fixture: $(BUILD)/playtone.c $(fixture) tests/fixtures/cover_input.c
	$(PKG_CONFIG) --print-errors --exists $(packages)
	$(CC) $(CPPFLAGS) $(CFLAGS) $^ -o "$@" $(LDFLAGS) -pthread -lm -Wl,--wrap=avformat_open_input,--wrap=curl_easy_perform,--wrap=curl_easy_getinfo $(media_flags)

$(BUILD)/decoder-tests: $(BUILD)/decoder-tests.c $(fixture)
	$(PKG_CONFIG) --print-errors --exists $(packages)
	$(CC) $(CPPFLAGS) $(CFLAGS) $^ -o "$@" $(LDFLAGS) -pthread -lm -Wl,--wrap=avformat_open_input $(media_flags)
