#ifdef CID(Unit)
#ifndef PLAYTONE_SESSION_BLOB_C
#define PLAYTONE_SESSION_BLOB_C
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// Session files have no directory entries. Closing the last descriptor also
// frees the file after a crash, without a sweep that might touch other sessions.
typedef struct {
  char *bytes;
  uint64_t length;
  int fd;
  uint32_t row;
  int error;
} SessionBlobWork;

static int session_write(int fd, const void *data, size_t length) {
  const char *at = data;
  while (length) {
    ssize_t n = write(fd, at, length);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return n < 0 ? errno : EIO;
    length -= n;
    at += n;
  }
  return 0;
}

static int session_read(int fd, void *data, size_t length, off_t offset) {
  char *at = data;
  while (length) {
    ssize_t n = pread(fd, at, length, offset);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return n < 0 ? errno : EIO;
    length -= n;
    offset += n;
    at += n;
  }
  return 0;
}

static Term session_blob_error(Env e, int error) {
  const char *message = strerror(error);
  return io_box(e, CID(Fail), io_str(e, message, strlen(message)));
}

#ifdef CID(write_blob)
// Indexed files hold a row count, count + 1 offsets, and newline-delimited
// JSON rows. JSON escapes embedded newlines, so the index needs no parser.
static int session_index_rows(SessionBlobWork *request) {
  uint32_t count = 0;
  for (uint64_t i = 0; i < request->length; ++i)
    count += request->bytes[i] == '\n';
  if (!count || request->bytes[request->length - 1] != '\n') return EINVAL;
  uint32_t *offsets = io_mem(malloc(((size_t)count + 2) * sizeof(*offsets)));
  offsets[0] = count;
  offsets[1] = 0;
  size_t row = 2;
  for (uint64_t i = 0; i < request->length; ++i)
    if (request->bytes[i] == '\n') offsets[row++] = i + 1;
  int error = session_write(request->fd, offsets, row * sizeof(*offsets));
  free(offsets);
  return error;
}

static void session_store_call(IoWork *work) {
  SessionBlobWork *request = (void *)work->data;
  if (request->length >= UINT32_MAX) {
    request->error = EFBIG;
    return;
  }
  request->fd = open("/var/tmp", O_TMPFILE | O_EXCL | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR);
  if (request->fd < 0) {
    request->error = errno;
    return;
  }
  if (request->row) request->error = session_index_rows(request);
  if (!request->error) request->error = session_write(request->fd, request->bytes, request->length);
  if (request->error) close(request->fd);
}

static Term session_store_pack(Env e, IoWork *work) {
  SessionBlobWork *request = (void *)work->data;
  Term result = request->error ? session_blob_error(e, request->error) : io_done(e, request->fd);
  free(request->bytes);
  free(request);
  return result;
}

static Term session_store_run(Env e, Term *fields, IoWork *work) {
  SessionBlobWork *request = io_mem(calloc(1, sizeof(*request)));
  request->row = fields[0];
  request->bytes = io_cstr(e, fields[1], &request->length);
  work->data = (void *)request;
  return io_work(work, session_store_call, session_store_pack);
}
#endif

#ifdef CID(read_blob)
static int session_find_row(int fd, uint32_t row, off_t size, off_t *offset, uint64_t *length) {
  uint32_t count, span[2];
  int error = session_read(fd, &count, sizeof(count), 0);
  if (error) return error;
  if (row >= count) return EINVAL;
  error = session_read(fd, span, sizeof(span), ((off_t)row + 1) * sizeof(count));
  if (error) return error;
  off_t data = ((off_t)count + 2) * sizeof(count);
  if (span[1] <= span[0] || data + span[1] > size) return EIO;
  *offset = data + span[0];
  *length = span[1] - span[0] - 1;
  return 0;
}

static void session_load_call(IoWork *work) {
  SessionBlobWork *request = (void *)work->data;
  struct stat info;
  if (fstat(request->fd, &info) != 0) {
    request->error = errno;
    return;
  }
  off_t offset = 0;
  request->length = info.st_size;
  if (request->row != UINT32_MAX) {
    request->error = session_find_row(request->fd, request->row, info.st_size, &offset, &request->length);
    if (request->error) return;
  }
  request->bytes = io_mem(malloc(request->length ? request->length : 1));
  request->error = session_read(request->fd, request->bytes, request->length, offset);
}

static Term session_load_pack(Env e, IoWork *work) {
  SessionBlobWork *request = (void *)work->data;
  Term result = request->error ? session_blob_error(e, request->error) :
    io_done(e, io_str(e, request->bytes, request->length));
  free(request->bytes);
  free(request);
  return result;
}

static Term session_load_run(Env e, Term *fields, IoWork *work) {
  (void)e;
  SessionBlobWork *request = io_mem(calloc(1, sizeof(*request)));
  request->fd = fields[0];
  request->row = fields[1];
  work->data = (void *)request;
  return io_work(work, session_load_call, session_load_pack);
}
#endif

#ifdef CID(discard_blob)
static Term session_discard_run(Env e, Term *fields, IoWork *work) {
  (void)e;
  (void)work;
  close(fields[0]);
  return term_pak(CID(Unit), 0);
}
#endif

static void __attribute__((constructor)) session_blob_register(void) {
#ifdef CID(write_blob)
  io_eff(CID(write_blob), session_store_run);
#endif
#ifdef CID(read_blob)
  io_eff(CID(read_blob), session_load_run);
#endif
#ifdef CID(discard_blob)
  io_eff(CID(discard_blob), session_discard_run);
#endif
}
#endif
#endif
