#ifdef CID(write_error_log)
#include "error_log.h"

typedef struct {
  char *area;
  char *message;
} ErrorLogWork;

static void error_log_call(IoWork *work) {
  ErrorLogWork *request = (void *)work->data;
  error_log_append(request->area, request->message);
}

static Term error_log_pack(Env e, IoWork *work) {
  (void)e;
  ErrorLogWork *request = (void *)work->data;
  free(request->area);
  free(request->message);
  free(request);
  return term_pak(CID(Unit), 0);
}

static Term error_log_run(Env e, Term *fields, IoWork *work) {
  ErrorLogWork *request = io_mem(malloc(sizeof(*request)));
  uint64_t length;
  request->area = io_cstr(e, fields[0], &length);
  request->message = io_cstr(e, fields[1], &length);
  work->data = (void *)request;
  return io_work(work, error_log_call, error_log_pack);
}

static void __attribute__((constructor)) error_log_register(void) {
  io_eff(CID(write_error_log), error_log_run);
}
#endif
