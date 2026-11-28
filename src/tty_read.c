#ifdef CID(read_terminal)
#include <errno.h>
#include <stdlib.h>
#include <unistd.h>

enum { TTY_READ_MAX = 1024 };

// Read once so a burst is batched without waiting for the buffer to fill.
static void tty_read_call(IoWork *work) {
  ssize_t count;
  do {
    count = read((int)work->hand, work->data, TTY_READ_MAX);
  } while (count < 0 && errno == EINTR);

  work->size = io_sys_end(work, count);
}

static Term tty_read_pack(Env env, IoWork *work) {
  Term bytes = io_res(env, work, io_list(env, work->data, work->size));
  free(work->data);
  return io_tup(env, io_hand(work->hand), bytes);
}

static Term tty_read_run(Env env, Term *fields, IoWork *work) {
  work->hand = (intptr_t)io_hand_v(fields[0]);
  work->data = io_mem(malloc(TTY_READ_MAX));
  return io_work(work, tty_read_call, tty_read_pack);
}

static void __attribute__((constructor)) tty_read_register(void) {
  io_eff(CID(read_terminal), tty_read_run);
}
#endif
