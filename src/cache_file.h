#ifndef PLAYTONE_CACHE_FILE_H
#define PLAYTONE_CACHE_FILE_H

#include "cover_input.h"
#include <dirent.h>
#include <endian.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

// RIFF/WAVE, fmt, pton, data, optional pcov. A zero-length data chunk stores history only.
enum {
  PT_META = 2048, PT_STAMP = 44, PT_META_LENGTH = 52, PT_TEXT = 56,
  PT_DATA = PT_TEXT + PT_META + 4, PT_HEADER = PT_DATA + 4, PT_RECENT = 512
};

static uint32_t pt_le32(const uint8_t *bytes) {
  return (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8 |
    (uint32_t)bytes[2] << 16 | (uint32_t)bytes[3] << 24;
}

static void pt_put32(uint8_t *bytes, uint32_t value) {
  for (int i = 0; i < 4; ++i) bytes[i] = (uint8_t)(value >> (8 * i));
}

static uint64_t pt_stamp(const uint8_t *head) {
  return pt_le32(head + PT_STAMP) | (uint64_t)pt_le32(head + PT_STAMP + 4) << 32;
}

static void pt_set_stamp(uint8_t *head, uint64_t at) {
  pt_put32(head + PT_STAMP, (uint32_t)at);
  pt_put32(head + PT_STAMP + 4, (uint32_t)(at >> 32));
}

static uint64_t pt_clock(void) {
  time_t now = time(NULL);
  return now > 0 ? (uint64_t)now : 0;
}

static bool pt_id(const char *text) {
  for (int i = 0; i < 11; ++i) {
    const char c = text[i];
    if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
          (c >= '0' && c <= '9') || c == '-' || c == '_')) return false;
  }
  return true;
}

static void pt_name(char name[17], const char *id, const char *suffix) {
  snprintf(name, 17, "%.11s%s", id, suffix);
}

// Song artwork keeps its historical filename. Entity artwork uses a bounded,
// deterministic key so full artist/channel and playlist IDs remain distinct.
static bool pt_art_id(const char *text) {
  size_t length = strlen(text);
  if (!length || length > 128) return false;
  for (size_t i = 0; i < length; ++i) {
    const char c = text[i];
    if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
          (c >= '0' && c <= '9') || c == '-' || c == '_')) return false;
  }
  return true;
}

static void pt_art_name(char name[32], const char *id, const char *suffix) {
  if (strlen(id) == 11 && pt_id(id)) {
    snprintf(name, 32, "%.11s%s", id, suffix);
    return;
  }
  uint64_t hash = UINT64_C(14695981039346656037);
  for (const unsigned char *p = (const unsigned char *)id; *p; ++p) {
    hash = (hash ^ *p) * UINT64_C(1099511628211);
  }
  snprintf(name, 32, "a%016llx%s", (unsigned long long)hash, suffix);
}

static void pt_header(uint8_t head[PT_HEADER], uint32_t rate) {
  memset(head, 0, PT_HEADER);
  memcpy(head, "RIFF", 4);
  memcpy(head + 8, "WAVEfmt ", 8);
  pt_put32(head + 16, 16);
  pt_put32(head + 20, 1 | 2 << 16);
  pt_put32(head + 24, rate);
  pt_put32(head + 28, rate * 4);
  pt_put32(head + 32, 4 | 16 << 16);
  memcpy(head + 36, "pton", 4);
  pt_put32(head + 40, PT_META + 12);
  memcpy(head + PT_DATA - 4, "data", 4);
}

static int pt_read(int fd, void *data, size_t size, off_t at) {
  uint8_t *p = (uint8_t *)data;
  while (size) {
    ssize_t n = pread(fd, p, size, at);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return n < 0 ? errno : EINVAL;
    p += n;
    at += n;
    size -= (size_t)n;
  }
  return 0;
}

static int pt_read_header(int fd, uint8_t head[PT_HEADER], uint32_t rate, uint32_t *cover_size) {
  struct stat info;
  if (fstat(fd, &info) != 0) return errno;
  if (!S_ISREG(info.st_mode) || info.st_nlink != 1) return EINVAL;
  int error = pt_read(fd, head, PT_HEADER, 0);
  if (error) return error;

  uint8_t expected[PT_HEADER];
  pt_header(expected, rate);
  uint32_t audio = pt_le32(head + PT_DATA);
  uint32_t meta = pt_le32(head + PT_META_LENGTH);
  off_t end = (off_t)PT_HEADER + audio;
  if (memcmp(head, expected, 4) || memcmp(head + 8, expected + 8, 36) ||
      memcmp(head + PT_DATA - 4, "data", 4) || (!audio && !pt_stamp(head)) ||
      !meta || meta > PT_META || memchr(head + PT_TEXT, '\0', meta) ||
      audio % 4 || info.st_size < end || (uint64_t)info.st_size - 8 != pt_le32(head + 4)) return EINVAL;

  uint32_t cover = 0;
  if (info.st_size != end) {
    if (!audio || info.st_size - end < 8) return EINVAL;
    uint8_t chunk[8];
    error = pt_read(fd, chunk, sizeof(chunk), end);
    if (error) return error;
    cover = pt_le32(chunk + 4);
    if (memcmp(chunk, "pcov", 4) || !cover ||
        (uint64_t)(info.st_size - end) != 8ull + cover + (cover & 1)) return EINVAL;
  }
  if (cover_size) *cover_size = cover;
  return 0;
}

static int pt_write(int fd, const void *data, size_t size, off_t at) {
  const uint8_t *p = (const uint8_t *)data;
  while (size) {
    ssize_t n = pwrite(fd, p, size, at);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return n < 0 ? errno : EIO;
    p += n;
    at += n;
    size -= (size_t)n;
  }
  return 0;
}

static int pt_save_header(int fd, uint8_t head[PT_HEADER], uint32_t audio, uint32_t cover) {
  uint64_t length = (uint64_t)PT_HEADER + audio - 8;
  if (cover) length += 8 + cover + (cover & 1);
  if (length > UINT32_MAX) return EFBIG;
  pt_put32(head + 4, (uint32_t)length);
  pt_put32(head + PT_DATA, audio);
  return pt_write(fd, head, PT_HEADER, 0);
}

static int pt_write_cover(int fd, uint32_t audio, const CoverBuffer *cover) {
  if (!cover->size) return 0;
  off_t at = (off_t)PT_HEADER + audio;
  uint8_t chunk[8] = {'p', 'c', 'o', 'v'};
  pt_put32(chunk + 4, (uint32_t)cover->size);
  int error = pt_write(fd, chunk, sizeof(chunk), at);
  if (!error) error = pt_write(fd, cover->bytes, cover->size, at + 8);
  if (!error && (cover->size & 1)) error = pt_write(fd, "\0", 1, at + 8 + (off_t)cover->size);
  return error;
}

static int pt_open(int dir, const char *name, int flags) {
  return openat(dir, name, flags | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, S_IRUSR | S_IWUSR);
}

static AVFrame *pt_read_cover(int fd, off_t at, off_t size, CoverBuffer *output) {
  if (size <= 0 || size > COVER_DOWNLOAD_MAX) return NULL;
  char *bytes = (char *)calloc(1, (size_t)size + AV_INPUT_BUFFER_PADDING_SIZE);
  if (!bytes) return NULL;
  CoverBuffer input = {.bytes = bytes, .size = (size_t)size};
  AVFrame *frame = pt_read(fd, bytes, input.size, at) == 0 ? cover_decode(&input) : NULL;
  if (frame) *output = input;
  else free(bytes);
  return frame;
}

// An open descriptor keeps reading the same published file even after replacement.
static AVFrame *pt_embedded_cover(int dir, const char *id, uint32_t rate) {
  char name[17];
  pt_name(name, id, ".wav");
  int fd = pt_open(dir, name, O_RDONLY);
  if (fd < 0) return NULL;

  uint8_t head[PT_HEADER];
  uint32_t size;
  CoverBuffer input = {0};
  AVFrame *frame = pt_read_header(fd, head, rate, &size) == 0 ?
    pt_read_cover(fd, (off_t)PT_HEADER + pt_le32(head + PT_DATA) + 8, size, &input) : NULL;
  close(fd);
  free(input.bytes);
  return frame;
}

static AVFrame *pt_open_cover(int dir, const char *name, CoverBuffer *output) {
  int fd = pt_open(dir, name, O_RDONLY);
  if (fd < 0) return NULL;
  struct stat info;
  AVFrame *frame = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && info.st_nlink == 1 ?
    pt_read_cover(fd, 0, info.st_size, output) : NULL;
  close(fd);
  return frame;
}

// The directory lock protects temporary files and publishes, not downloads.
static int pt_publish_cover(int dir, const char *id, const char *name, const CoverBuffer *input) {
  char temp[32];
  pt_art_name(temp, id, ".tmp");
  if (unlinkat(dir, temp, 0) < 0 && errno != ENOENT) return errno;
  int fd = pt_open(dir, temp, O_WRONLY | O_CREAT | O_EXCL);
  if (fd < 0) return errno;

  int error = pt_write(fd, input->bytes, input->size, 0);
  if (close(fd) < 0 && !error) error = errno;
  if (!error && renameat(dir, temp, dir, name) < 0) error = errno;
  if (error) unlinkat(dir, temp, 0);
  return error;
}

// Both the renderer and WAV writer use the same original bytes. A concurrent
// publisher may win, in which case both callers use the published image.
static AVFrame *pt_catalog_cover(int dir, const char *id, const char *url, CoverBuffer *output, int *error, const atomic_bool *cancel) {
  if (cover_cancelled(cancel)) return NULL;
  char name[32];
  pt_art_name(name, id, ".art");
  AVFrame *frame = pt_open_cover(dir, name, output);
  if (frame || !*url) return frame;

  CoverBuffer fresh = {.limit = COVER_DOWNLOAD_MAX};
  if (cover_fetch(url, &fresh, id, cancel)) {
    frame = cover_decode(&fresh);
    if (!frame) cover_problem(id, "Downloaded image is invalid or unsupported.");
  }
  if (frame) {
    if (flock(dir, LOCK_EX) < 0) {
      *error = errno;
    } else {
      AVFrame *published = pt_open_cover(dir, name, output);
      if (published) {
        av_frame_free(&frame);
        frame = published;
      } else {
        *error = pt_publish_cover(dir, id, name, &fresh);
        if (!*error) {
          *output = fresh;
          fresh.bytes = NULL;
        }
      }
      if (flock(dir, LOCK_UN) < 0 && !*error) *error = errno;
    }
    if (*error) av_frame_free(&frame);
  }
  free(fresh.bytes);
  return frame;
}

static int pt_store_history(int dir, const char *id, const char *text, uint32_t rate, uint64_t at) {
  char name[17], temporary[17];
  pt_name(name, id, ".wav");
  pt_name(temporary, id, ".hist");
  size_t length = strlen(text);
  if (!length || length > PT_META) return EINVAL;

  int fd = pt_open(dir, name, O_RDWR);
  if (fd >= 0) {
    uint8_t head[PT_HEADER];
    int error = pt_read_header(fd, head, rate, NULL);
    if (!error) {
      pt_set_stamp(head, at);
      error = pt_write(fd, head + PT_STAMP, 8, PT_STAMP);
    }
    close(fd);
    return error;
  }
  if (errno != ENOENT) return errno;

  fd = pt_open(dir, temporary, O_CREAT | O_EXCL | O_WRONLY);
  if (fd < 0 && errno == EEXIST && unlinkat(dir, temporary, 0) == 0) {
    fd = pt_open(dir, temporary, O_CREAT | O_EXCL | O_WRONLY);
  }
  if (fd < 0) return errno;
  uint8_t head[PT_HEADER];
  pt_header(head, rate);
  pt_set_stamp(head, at);
  pt_put32(head + PT_META_LENGTH, (uint32_t)length);
  memcpy(head + PT_TEXT, text, length);

  int error = pt_save_header(fd, head, 0, 0);
  if (close(fd) < 0 && !error) error = errno;
  if (!error && renameat(dir, temporary, dir, name) < 0) error = errno;
  if (error) unlinkat(dir, temporary, 0);
  return error;
}

typedef struct {
  uint64_t time;
  uint32_t size;
  char text[PT_META];
} PlaytoneRecent;

static int pt_recent_order(const void *left, const void *right) {
  const PlaytoneRecent *a = (const PlaytoneRecent *)left;
  const PlaytoneRecent *b = (const PlaytoneRecent *)right;
  if (a->time != b->time) return a->time > b->time ? -1 : 1;
  return strncmp(a->text, b->text, a->size < b->size ? a->size : b->size);
}

static int pt_prune_art(int dir, const char *name, uint32_t rate, uint64_t cutoff) {
  struct stat info;
  if (fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) < 0) return errno;
  if (!S_ISREG(info.st_mode) || (info.st_mtime >= 0 && (uint64_t)info.st_mtime >= cutoff)) return 0;

  char wav[17];
  pt_name(wav, name, ".wav");
  int fd = pt_open(dir, wav, O_RDONLY);
  bool recent = false;
  if (fd >= 0) {
    uint8_t head[PT_HEADER];
    recent = pt_read_header(fd, head, rate, NULL) == 0 && pt_stamp(head) >= cutoff;
    close(fd);
  }
  return !recent && unlinkat(dir, name, 0) < 0 ? errno : 0;
}

// Unplayed audio expires from its file's modification time. Only a qualifying
// play sets the history stamp and makes the entry visible in Recently Played.
static int pt_retention_time(int fd, uint64_t *at) {
  if (*at) return 0;
  struct stat info;
  if (fstat(fd, &info) < 0) return errno;
  if (info.st_mtime > 0) *at = (uint64_t)info.st_mtime;
  return 0;
}

// The directory lock serializes publishes, history writes, and expiration.
// A fill keeps only its temporary file locked while network I/O runs.
static int pt_scan(int dir, uint32_t rate, uint64_t cutoff, PlaytoneRecent *rows, size_t *count) {
  const int copy = dup(dir);
  if (copy < 0) {
    return errno;
  }
  DIR *list = fdopendir(copy);
  if (!list) {
    int open_error;
    open_error = errno;
    close(copy);
    return open_error;
  }

  int error = 0;
  size_t min = 0;
  for (;;) {
    errno = 0;
    struct dirent *entry = readdir(list);
    if (!entry) { if (!error) error = errno; break; }
    const char *name = entry->d_name;
    if (!pt_id(name)) continue;

    if (cutoff && (strcmp(name + 11, ".part") == 0 || strcmp(name + 11, ".hist") == 0)) {
      int tmp = pt_open(dir, name, O_RDONLY);
      struct stat info;
      if (tmp >= 0) {
        if (fstat(tmp, &info) == 0 && S_ISREG(info.st_mode) && flock(tmp, LOCK_EX | LOCK_NB) == 0 &&
            unlinkat(dir, name, 0) < 0 && !error) error = errno;
        close(tmp);
      }
      continue;
    }
    if (cutoff && strcmp(name + 11, ".art~") == 0) {
      if (unlinkat(dir, name, 0) < 0 && !error) error = errno;
      continue;
    }
    if (cutoff && strcmp(name + 11, ".art") == 0) {
      int rc = pt_prune_art(dir, name, rate, cutoff);
      if (rc && !error) error = rc;
      continue;
    }
    if (strcmp(name + 11, ".wav")) continue;

    uint8_t head[PT_HEADER];
    int fd = pt_open(dir, name, O_RDONLY);
    if (fd < 0) { if (!error) error = errno; continue; }
    int rc = pt_read_header(fd, head, rate, NULL);
    uint64_t at = rc ? 0 : pt_stamp(head);
    if (!rc && cutoff) rc = pt_retention_time(fd, &at);
    close(fd);
    if (rc) { if (!error) error = rc; continue; }

    if (cutoff) {
      if (at < cutoff && unlinkat(dir, name, 0) < 0 && !error) error = errno;
    } else if (at && (*count < PT_RECENT || at > rows[min].time)) {
      size_t i = *count < PT_RECENT ? (*count)++ : min;
      rows[i].time = at;
      rows[i].size = pt_le32(head + PT_META_LENGTH);
      memcpy(rows[i].text, head + PT_TEXT, rows[i].size);
      if (*count == PT_RECENT) {
        min = 0;
        for (size_t j = 1; j < *count; ++j) if (rows[j].time < rows[min].time) min = j;
      }
    }
  }
  closedir(list);
  if (!cutoff) qsort(rows, *count, sizeof(*rows), pt_recent_order);
  return error;
}

#endif
