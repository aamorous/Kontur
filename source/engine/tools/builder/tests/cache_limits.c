#include "cache_limits.h"
#ifdef _WIN32
int kt_cache_fault_start(int64_t bytes) {
  (void)bytes;
  return -1;
}
void kt_cache_fault_restore(void) {}
#else
#include <signal.h>
#include <sys/resource.h>
static struct rlimit saved;
static void (*previous)(int);
static int active;
int kt_cache_fault_start(int64_t bytes) {
  if (active || getrlimit(RLIMIT_FSIZE, &saved))
    return -1;
  previous = signal(SIGXFSZ, SIG_IGN);
  if (previous == SIG_ERR)
    return -1;
  struct rlimit limit = saved;
  if (limit.rlim_cur > (rlim_t)bytes)
    limit.rlim_cur = (rlim_t)bytes;
  if (setrlimit(RLIMIT_FSIZE, &limit)) {
    signal(SIGXFSZ, previous);
    return -1;
  }
  active = 1;
  return 0;
}
void kt_cache_fault_restore(void) {
  if (active) {
    setrlimit(RLIMIT_FSIZE, &saved);
    signal(SIGXFSZ, previous);
    active = 0;
  }
}
#endif
