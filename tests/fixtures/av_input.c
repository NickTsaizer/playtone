#include <errno.h>
#include <libavformat/avformat.h>
#include <limits.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

extern _Thread_local bool playtone_cache_reader;

static int wait_for_second_open(AVFormatContext *input, const char *id) {
  const char *gate = getenv("PLAYTONE_TEST_SECOND_OPEN_GATE");
  if (!gate || !*gate || strcmp(id, "ABCDEFGHIJK")) return 0;

  static atomic_uint playback_opens;
  static atomic_uint fill_opens;
  bool fill_gate = strstr(gate, "fill-gate") != NULL;
  if (fill_gate) {
    if (!playtone_cache_reader) return 0;
    if (atomic_fetch_add(&fill_opens, 1) != 0) return 0;
  } else {
    if (playtone_cache_reader) return 0;
    if (atomic_fetch_add(&playback_opens, 1) != 1) return 0;
  }
  char waiting[PATH_MAX];
  if (snprintf(waiting, sizeof(waiting), "%s.waiting", gate) >= (int)sizeof(waiting)) return AVERROR(ENAMETOOLONG);
  FILE *marker = fopen(waiting, "w");
  if (!marker) return AVERROR(errno);
  int written = fputc('1', marker);
  int closed = fclose(marker);
  if (written == EOF || closed != 0) return AVERROR(EIO);

  const AVIOInterruptCB *interrupt = &input->interrupt_callback;
  while (access(gate, F_OK) < 0) {
    if (errno != ENOENT) return AVERROR(errno);
    if (interrupt->callback(interrupt->opaque)) return AVERROR_EXIT;
    nanosleep(&(struct timespec){.tv_nsec = 5000000}, NULL);
  }
  return 0;
}

// Linked only into test binaries. Production has no URL or TLS override.
int real_open(AVFormatContext **input, const char *url,
  const AVInputFormat *format, AVDictionary **options) __asm__("__real_avformat_open_input");
int fixture_open(AVFormatContext **input, const char *url,
  const AVInputFormat *format, AVDictionary **options) __asm__("__wrap_avformat_open_input");

int fixture_open(AVFormatContext **input, const char *url,
  const AVInputFormat *format, AVDictionary **options) {
  const char host[] = "https://fixture.googlevideo.com/";
  if (strncmp(url, host, sizeof(host) - 1) != 0) {
    return real_open(input, url, format, options);
  }

  const char *path = url + sizeof(host) - 1;
  const char prefix[] = "reconnect/";
  char network[64];
  int rc;
  if (strncmp(path, prefix, sizeof(prefix) - 1) == 0) {
    const char *port = path + sizeof(prefix) - 1;
    size_t digits = strspn(port, "0123456789");
    if (digits < 1 || digits > 5 || strcmp(port + digits, "?sig=playtone-test-secret") != 0) {
      return AVERROR(EINVAL);
    }
    snprintf(network, sizeof(network), "http://127.0.0.1:%.*s/signal.wav%s", (int)digits, port, port + digits);
    rc = av_dict_set(options, "protocol_whitelist", "http,tcp", 0);
    url = network;
  } else if (strcmp(path, "ABCDEFGHIJK") == 0 || strcmp(path, "LMNOPQRSTUV") == 0 ||
             strcmp(path, "PLTRACK1234") == 0 || strcmp(path, "PLMIDDLE123") == 0) {
    rc = wait_for_second_open(*input, path);
    if (rc < 0) return rc;
    url = getenv("PLAYTONE_TEST_WAV");
    if (!url || url[0] != '/') return AVERROR(EINVAL);
    rc = av_dict_set(options, "protocol_whitelist", "file", 0);
  } else {
    return AVERROR(EINVAL);
  }
  if (rc < 0) return rc;
  return real_open(input, url, format, options);
}
