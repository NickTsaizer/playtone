#ifndef PLAYTONE_ERROR_LOG_H
#define PLAYTONE_ERROR_LOG_H
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum { PT_LOG_MAX = 1024 * 1024, PT_LOG_LINE = 8192, PT_LOG_FILE_MODE = S_IRUSR | S_IWUSR };

static int error_log_directory(void) {
  const char *root = getenv("XDG_STATE_HOME");
  const char *suffix = "/playtone";
  if (!root || root[0] != '/') {
    root = getenv("HOME");
    suffix = "/.local/state/playtone";
  }
  if (!root || root[0] != '/') return -1;
  for (const unsigned char *p = (const unsigned char *)root; *p; p++) {
    if (*p < 32 || *p == 127) return -1;
  }
  char dir[PATH_MAX];
  if (snprintf(dir, sizeof(dir), "%s%s", root, suffix) >= (int)sizeof(dir)) return -1;
  for (char *end = dir + 1; ; ++end) {
    if (*end && *end != '/') continue;
    char saved = *end;
    *end = '\0';
    if (mkdir(dir, S_IRWXU) && errno != EEXIST) return -1;
    *end = saved;
    if (!saved) break;
  }
  int fd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0) return -1;
  struct stat info;
  if (fstat(fd, &info) || info.st_uid != geteuid() || (info.st_mode & (S_IWGRP | S_IWOTH))) {
    close(fd);
    return -1;
  }
  return fd;
}

static int error_log_lock(int dir) {
  const struct timespec delay = {.tv_nsec = 2000000};
  for (int i = 0; i < 20; ++i) {
    if (!flock(dir, LOCK_EX | LOCK_NB)) return 1;
    if (errno != EWOULDBLOCK && errno != EINTR) break;
    nanosleep(&delay, NULL);
  }
  return 0;
}

static int error_log_open(int dir, struct stat *info) {
  int fd = openat(dir, "errors.log", O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, PT_LOG_FILE_MODE);
  if (fd < 0) return -1;
  if (fstat(fd, info) || !S_ISREG(info->st_mode) || info->st_uid != geteuid() || info->st_nlink != 1 ||
      ((info->st_mode & (S_IRWXU | S_IRWXG | S_IRWXO)) != PT_LOG_FILE_MODE && fchmod(fd, PT_LOG_FILE_MODE))) {
    close(fd);
    return -1;
  }
  return fd;
}

static int error_log_contains(const char *text, size_t size, const char *part) {
  size_t length = strlen(part);
  for (size_t i = 0; i + length <= size; ++i) {
    if (!strncasecmp(text + i, part, length)) return 1;
  }
  return 0;
}

static int error_log_secret(const char *line, size_t size) {
  const char *const secrets[] = {"authorization:", "proxy-authorization:", "set-cookie:", "cookie:", "bearer ",
    "\"authorization\"", "\"cookie\"", "\"set-cookie\"", "access-token:", "api-key:", "\"access_token\"", "\"refresh_token\""};
  for (size_t i = 0; i < sizeof(secrets) / sizeof(*secrets); ++i) {
    if (error_log_contains(line, size, secrets[i])) return 1;
  }
  return 0;
}

static int error_log_secret_parameter(const char *word, size_t size) {
  const char *const keys[] = {"password=", "passwd=", "access_token=", "refresh_token=", "api_key=", "token=", "signature=", "sig=", "pot="};
  for (size_t i = 0; i < sizeof(keys) / sizeof(*keys); ++i) {
    if (error_log_contains(word, size, keys[i])) return 1;
  }
  return 0;
}

static size_t error_log_text(char *out, size_t room, const char *text) {
  const size_t limit = room - 12;
  size_t used = 0;
  while (*text) {
    size_t line = strcspn(text, "\r\n");
    if (error_log_secret(text, line)) {
      if (used + 10 > limit) goto truncated;
      memcpy(out + used, "[redacted]", 10);
      used += 10;
    } else {
      for (size_t i = 0; i < line; ) {
        if (used == limit) goto truncated;
        unsigned char byte = text[i];
        if (byte <= 32 || byte == 127) {
          out[used++] = ' ';
          ++i;
          continue;
        }
        size_t word = i;
        while (i < line && (unsigned char)text[i] > 32 && (unsigned char)text[i] != 127) ++i;
        const char *token = text + word;
        size_t count = i - word;
        if (error_log_contains(token, count, "://") || error_log_contains(token, count, "%3a%2f%2f") ||
            error_log_secret_parameter(token, count)) {
          if (used + 10 > limit) goto truncated;
          memcpy(out + used, "[redacted]", 10);
          used += 10;
        } else {
          for (size_t j = 0; j < count; ) {
            if (used == limit) goto truncated;
            unsigned char a = token[j];
            unsigned char b = j + 1 < count ? token[j + 1] : 0;
            unsigned char c = j + 2 < count ? token[j + 2] : 0;
            if ((a == 0xc2 && b >= 0x80 && b <= 0x9f) || (a == 0xd8 && b == 0x9c)) {
              out[used++] = ' ';
              j += 2;
            } else if (a == 0xe2 && ((b == 0x80 && (c == 0x8e || c == 0x8f || (c >= 0xaa && c <= 0xae))) ||
                (b == 0x81 && c >= 0xa6 && c <= 0xa9))) {
              out[used++] = ' ';
              j += 3;
            } else {
              size_t width = a >= 0xf0 ? 4 : a >= 0xe0 ? 3 : a >= 0xc0 ? 2 : 1;
              if (width > count - j) width = 1;
              if (used + width > limit) goto truncated;
              memcpy(out + used, token + j, width);
              used += width;
              j += width;
            }
          }
        }
      }
    }
    text += line;
    while (*text == '\r' || *text == '\n') ++text;
    if (*text) {
      if (used + 3 > limit) goto truncated;
      memcpy(out + used, " | ", 3);
      used += 3;
    }
  }
  return used;

truncated:
  memcpy(out + used, " [truncated]", 12);
  return used + 12;
}

static void error_log_append(const char *area, const char *message) {
  char entry[PT_LOG_LINE], stamp[32] = "unknown-time";
  time_t now = time(NULL);
  struct tm utc;
  if (gmtime_r(&now, &utc)) strftime(stamp, sizeof(stamp), "%Y-%m-%dT%H:%M:%SZ", &utc);
  size_t length = (size_t)snprintf(entry, sizeof(entry), "%s ", stamp);
  length += error_log_text(entry + length, 128, area);
  memcpy(entry + length, ": ", 2);
  length += 2;
  length += error_log_text(entry + length, sizeof(entry) - length - 1, message);
  entry[length++] = '\n';

  int dir = error_log_directory();
  if (dir < 0) return;
  if (error_log_lock(dir)) {
    struct stat info;
    int fd = error_log_open(dir, &info);
    if (fd >= 0 && info.st_size > PT_LOG_MAX - (off_t)length) {
      close(fd);
      fd = renameat(dir, "errors.log", dir, "errors.log.1") ? -1 : error_log_open(dir, &info);
    }
    if (fd >= 0) {
      size_t written = 0;
      while (written < length) {
        ssize_t count = write(fd, entry + written, length - written);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) break;
        written += (size_t)count;
      }
      close(fd);
    }
  }
  close(dir);
}

#endif
