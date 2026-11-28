#include <curl/curl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

CURLcode fixture_real_perform(CURL *curl) __asm__("__real_curl_easy_perform");
CURLcode fixture_real_getinfo(CURL *curl, CURLINFO info, ...) __asm__("__real_curl_easy_getinfo");
CURLcode fixture_perform(CURL *curl) __asm__("__wrap_curl_easy_perform");
CURLcode fixture_getinfo(CURL *curl, CURLINFO info, long *status) __asm__("__wrap_curl_easy_getinfo");

static int mark(const char *base, const char *suffix, char path[4096]) {
  int n = snprintf(path, 4096, "%s%s", base, suffix);
  if (n < 0 || n >= 4096) return 0;
  FILE *file = fopen(path, "a");
  if (!file) return 0;
  int written = fputc('\n', file);
  return fclose(file) == 0 && written != EOF;
}

CURLcode fixture_perform(CURL *curl) {
  const char *base = getenv("PLAYTONE_TEST_COVER");
  char *url = NULL;
  if (!base || fixture_real_getinfo(curl, CURLINFO_EFFECTIVE_URL, &url) || !url) return CURLE_URL_MALFORMAT;
  int first = !strcmp(url, "https://yt3.googleusercontent.com/playtone-test-first=w1024-h1024-l90-rj");
  int second = !strcmp(url, "https://i.ytimg.com/playtone-test/second.png");
  char local[4096];
  if (!first && !second) {
    if (!mark(base, ".unexpected-cover", local)) return CURLE_WRITE_ERROR;
    return CURLE_URL_MALFORMAT;
  }
  if (!mark(base, first ? ".cover-start" : ".cover-second", local)) return CURLE_WRITE_ERROR;
  struct stat attempts;
  const char *retry = getenv("PLAYTONE_TEST_RESOLVE");
  if (first && retry && !strcmp(retry, "recover") && stat(local, &attempts) == 0 && attempts.st_size <= 5) return CURLE_RECV_ERROR;
  int n = snprintf(local, sizeof(local), "%s%s", base, first ? ".cover-go" : ".cover-second-go");
  if (n < 0 || n >= (int)sizeof(local)) return CURLE_URL_MALFORMAT;
  for (int i = 0; i < 400 && access(local, F_OK); ++i) nanosleep(&(struct timespec){.tv_nsec = 10000000}, NULL);
  if (access(local, F_OK)) return CURLE_OPERATION_TIMEDOUT;

  n = snprintf(local, sizeof(local), "file://%s%s", base, first ? ".cover.png" : ".cover-bad");
  if (n < 0 || n >= (int)sizeof(local)) return CURLE_URL_MALFORMAT;
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  CURLcode allowed = curl_easy_setopt(curl, CURLOPT_PROTOCOLS, (long)CURLPROTO_FILE);
#pragma GCC diagnostic pop
  if (allowed || curl_easy_setopt(curl, CURLOPT_URL, local)) return CURLE_URL_MALFORMAT;
  return fixture_real_perform(curl);
}

CURLcode fixture_getinfo(CURL *curl, CURLINFO info, long *status) {
  CURLcode result = fixture_real_getinfo(curl, info, status);
  if (!result && info == CURLINFO_RESPONSE_CODE && *status == 0) *status = 200;
  return result;
}
