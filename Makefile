BEND ?= bend
CC := clang
PKG_CONFIG ?= pkg-config
BUILD ?= build
CFLAGS ?= -O2

packages := 'libavformat >= 61.7.100' libavcodec libavutil libswresample libswscale alsa libcurl libsixel zlib
media_flags := -Isrc $(shell $(PKG_CONFIG) --cflags --libs $(packages))
lyrics_package := yaml-0.1
lyrics_flags := $(shell $(PKG_CONFIG) --cflags --libs $(lyrics_package))
sources := $(shell find src -type f \( -name '*.bend' -o -name '*.c' -o -name '*.h' \) -print)
fixture := tests/fixtures/av_input.c

.PHONY: all audio-engine-tests audio-port-tests catalog-port-tests
all: $(BUILD)/playtone

audio-engine-tests: tests/audio_engine.bend $(sources) | $(BUILD)
	$(BEND) tests/audio_engine.bend -o "$(BUILD)/audio-engine-tests.c"
	$(PKG_CONFIG) --print-errors --exists $(packages)
	$(CC) $(CPPFLAGS) $(CFLAGS) "$(BUILD)/audio-engine-tests.c" -o "$(BUILD)/audio-engine-tests" $(LDFLAGS) -pthread -lm $(media_flags)
	"$(BUILD)/audio-engine-tests"

audio-port-tests: tests/audio_ports.bend $(sources) | $(BUILD)
	$(BEND) tests/audio_ports.bend -o "$(BUILD)/audio-port-tests.c"
	$(CC) $(CPPFLAGS) $(CFLAGS) "$(BUILD)/audio-port-tests.c" -o "$(BUILD)/audio-port-tests" $(LDFLAGS) -Isrc -pthread -lm
	XDG_STATE_HOME="$(abspath $(BUILD))/test-state" "$(BUILD)/audio-port-tests"

catalog-port-tests: tests/catalog_service.bend $(sources) | $(BUILD)
	$(BEND) tests/catalog_service.bend -o "$(BUILD)/catalog-service-tests"
	"$(BUILD)/catalog-service-tests"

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

$(BUILD)/catalog-provider-tests.c: tests/catalog_provider.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/catalog-provider-tests $(BUILD)/error-log-tests $(BUILD)/tui-lease: %: %.c
	$(CC) $(CPPFLAGS) $(CFLAGS) "$<" -o "$@" $(LDFLAGS) -Isrc -pthread -lm

$(BUILD)/playtone: %: %.c
	$(PKG_CONFIG) --print-errors --exists $(packages) $(lyrics_package)
	$(CC) $(CPPFLAGS) $(CFLAGS) "$<" -o "$@" $(LDFLAGS) -pthread -lm $(media_flags) $(lyrics_flags)

$(BUILD)/playtone-fixture: $(BUILD)/playtone.c $(fixture) tests/fixtures/cover_input.c
	$(PKG_CONFIG) --print-errors --exists $(packages) $(lyrics_package)
	$(CC) $(CPPFLAGS) $(CFLAGS) $^ -o "$@" $(LDFLAGS) -pthread -lm -Wl,--wrap=avformat_open_input,--wrap=curl_easy_perform,--wrap=curl_easy_getinfo $(media_flags) $(lyrics_flags)

$(BUILD)/lyrics-provider-tests.c: tests/lyrics_provider.bend $(sources) | $(BUILD)
	$(BEND) "$<" -o "$@"

$(BUILD)/lyrics-provider-tests: %: %.c
	$(PKG_CONFIG) --print-errors --exists $(lyrics_package)
	$(CC) $(CPPFLAGS) $(CFLAGS) "$<" -o "$@" $(LDFLAGS) -Isrc -pthread -lm $(lyrics_flags)

$(BUILD)/decoder-tests $(BUILD)/cache-tests: %: %.c $(fixture)
	$(PKG_CONFIG) --print-errors --exists $(packages)
	$(CC) $(CPPFLAGS) $(CFLAGS) $^ -o "$@" $(LDFLAGS) -pthread -lm -Wl,--wrap=avformat_open_input $(media_flags)
