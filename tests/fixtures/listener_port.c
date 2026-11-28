#ifdef CID(fixture_port)
static Term fixture_port_run(Env e, Term *f, IoWork *w) {
  struct sockaddr_in bound;
  socklen_t size = sizeof(bound);
  int rc = getsockname((int)io_hand_v(f[0]), (struct sockaddr *)&bound, &size);
  Term result = rc < 0 ? io_fail(e, errno, NULL) : io_done(e, ntohs(bound.sin_port));
  return io_tup(e, f[0], result);
}

static void __attribute__((constructor)) fixture_port_use(void) {
  io_eff(CID(fixture_port), fixture_port_run);
}
#endif
