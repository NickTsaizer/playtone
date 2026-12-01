#ifndef PLAYTONE_COVER_INPUT_H
#define PLAYTONE_COVER_INPUT_H

#include <curl/curl.h>
#include <libavcodec/avcodec.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "error_log.h"

#define COVER_DOWNLOAD_MAX (2u * 1024 * 1024)

typedef struct {
  char *bytes;
  size_t size, capacity, limit;
  bool failed;
} CoverBuffer;

static bool cover_append(CoverBuffer *buf, const void *data, size_t length) {
  if (!length) return !buf->failed;
  if (buf->failed || length > buf->limit - buf->size) {
    buf->failed = true;
    return false;
  }
  size_t end = buf->size + length;
  if (end > buf->capacity) {
    size_t capacity = buf->capacity ? buf->capacity * 2 : 4096;
    if (capacity < end) capacity = end;
    if (capacity > buf->limit) capacity = buf->limit;
    char *next = (char *)realloc(buf->bytes, capacity + AV_INPUT_BUFFER_PADDING_SIZE);
    if (!next) {
      buf->failed = true;
      return false;
    }
    buf->bytes = next;
    buf->capacity = capacity;
  }
  memcpy(buf->bytes + buf->size, data, length);
  buf->size = end;
  return true;
}

static size_t cover_receive(char *data, size_t size, size_t count, void *opaque) {
  if (size != 1) return 0; // libcurl passes bytes with size set to one.
  return cover_append((CoverBuffer *)opaque, data, count) ? count : 0;
}

static pthread_once_t cover_curl_once = PTHREAD_ONCE_INIT;
static CURLcode cover_curl_status;

static void cover_init_curl(void) {
  cover_curl_status = curl_global_init(CURL_GLOBAL_DEFAULT);
}

static bool cover_retry(CURLcode code, long status) {
  switch (code) {
    case CURLE_OK:
      return status == 408 || status == 429 || status == 500 || status == 502 || status == 503 || status == 504;
    case CURLE_COULDNT_RESOLVE_PROXY:
    case CURLE_COULDNT_RESOLVE_HOST:
    case CURLE_COULDNT_CONNECT:
    case CURLE_PARTIAL_FILE:
    case CURLE_OPERATION_TIMEDOUT:
    case CURLE_GOT_NOTHING:
    case CURLE_SEND_ERROR:
    case CURLE_RECV_ERROR:
    case CURLE_HTTP2_STREAM:
      return true;
    default:
      return false;
  }
}

static bool cover_cancelled(const atomic_bool *cancel) {
  return cancel && atomic_load(cancel);
}

static int cover_progress(void *opaque, curl_off_t download_total, curl_off_t downloaded,
    curl_off_t upload_total, curl_off_t uploaded) {
  return cover_cancelled((const atomic_bool *)opaque) ? 1 : 0;
}

static bool cover_problem(const char *track, const char *cause) {
  char detail[256];
  snprintf(detail, sizeof(detail), "Track %s: %s", track, cause);
  error_log_append("artwork", detail);
  return false;
}

static bool cover_transfer(CURL *curl, CoverBuffer *input, const char *track, const atomic_bool *cancel) {
  for (unsigned attempt = 0; ; ++attempt) {
    if (cover_cancelled(cancel)) return false;
    input->size = 0;
    CURLcode result = curl_easy_perform(curl);
    if (cover_cancelled(cancel)) return false;
    long status = 0;
    if (result == CURLE_OK) result = curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    if (cover_cancelled(cancel)) return false;
    if (result == CURLE_OK && status == 200) {
      return input->size != 0 || cover_problem(track, "Empty HTTP response.");
    }
    if (attempt == 5 || input->failed || !cover_retry(result, status)) {
      char cause[160];
      if (result == CURLE_OK) snprintf(cause, sizeof(cause), "Download failed (HTTP %ld).", status);
      else snprintf(cause, sizeof(cause), "Download failed (curl %d): %s", result, curl_easy_strerror(result));
      return cover_problem(track, cause);
    }
    const struct timespec delay = {0, (long)(attempt + 1) * 80000000L};
    nanosleep(&delay, NULL);
  }
}

static bool cover_fetch(const char *url, CoverBuffer *input, const char *track, const atomic_bool *cancel) {
  if (cover_cancelled(cancel)) return false;
  if (!*url || strlen(url) > 2048) return cover_problem(track, "Invalid artwork URL.");
  if (pthread_once(&cover_curl_once, cover_init_curl) || cover_curl_status != CURLE_OK) {
    return cover_problem(track, "Could not initialize libcurl.");
  }
  CURL *curl = curl_easy_init();
  if (!curl) return cover_problem(track, "Could not allocate a libcurl handle.");

  // The protocol bitmask also works with older libcurl headers.
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  bool https_only = curl_easy_setopt(curl, CURLOPT_PROTOCOLS, (long)CURLPROTO_HTTPS) == CURLE_OK;
#pragma GCC diagnostic pop
  bool ok = https_only && curl_easy_setopt(curl, CURLOPT_URL, url) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, 1800L) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_TIMEOUT_MS, 4000L) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_MAXFILESIZE_LARGE, (curl_off_t)COVER_DOWNLOAD_MAX) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, cover_receive) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, input) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_NOPROGRESS, cancel ? 0L : 1L) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, cover_progress) == CURLE_OK &&
    curl_easy_setopt(curl, CURLOPT_XFERINFODATA, (void *)cancel) == CURLE_OK;
  ok = ok ? cover_transfer(curl, input, track, cancel) : cover_problem(track, "Could not configure artwork download.");
  curl_easy_cleanup(curl);
  if (cover_cancelled(cancel) || !ok || !input->size) return false;
  memset(input->bytes + input->size, 0, AV_INPUT_BUFFER_PADDING_SIZE);
  return true;
}

static enum AVCodecID cover_format(const CoverBuffer *input) {
  const char *data = input->bytes;
  if (input->size >= 3 && !memcmp(data, "\xff\xd8\xff", 3)) return AV_CODEC_ID_MJPEG;
  if (input->size >= 8 && !memcmp(data, "\x89PNG\r\n\x1a\n", 8)) return AV_CODEC_ID_PNG;
  if (input->size >= 12 && !memcmp(data, "RIFF", 4) && !memcmp(data + 8, "WEBP", 4)) return AV_CODEC_ID_WEBP;
  return AV_CODEC_ID_NONE;
}

static AVFrame *cover_decode(const CoverBuffer *input) {
  const AVCodec *codec = avcodec_find_decoder(cover_format(input));
  AVCodecContext *decoder = codec ? avcodec_alloc_context3(codec) : NULL;
  if (!decoder) return NULL;

  decoder->max_pixels = 4096u * 4096;
  decoder->thread_count = 1;
  decoder->err_recognition = AV_EF_EXPLODE;
  AVPacket packet = {.data = (uint8_t *)input->bytes, .size = (int)input->size};
  AVFrame *frame = av_frame_alloc();
  if (!frame || avcodec_open2(decoder, codec, NULL) < 0 ||
      avcodec_send_packet(decoder, &packet) < 0 || avcodec_receive_frame(decoder, frame) < 0) {
    av_frame_free(&frame);
  }
  avcodec_free_context(&decoder);
  return frame;
}

#endif
