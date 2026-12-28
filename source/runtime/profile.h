/* Loaded only for the instrumented host executable. Do not maintain a TLS
 * parent pointer. A suspended task may resume on another worker. Each scope
 * lives on its own stack. The timestamps include waits and child calls. */
#ifdef _WIN32
#include <psapi.h>
#else
#include <sys/resource.h>
#endif

typedef struct k_measure_node {
    const char *name, *location;
    struct k_measure_node *next;
    uint64_t nanoseconds, calls;
    unsigned registered;
} k_measure_node;

typedef struct { k_measure_node *node; i64 start; } k_measure_scope;
static k_measure_node *k_measure_head;
static uint64_t k_measure_allocs, k_measure_resizes, k_measure_bytes;
static i64 k_measure_begin, k_measure_cpu_begin;
static const char *k_measure_path;

static void k_measure_heap(size_t bytes, bool resize) {
    __atomic_fetch_add(resize ? &k_measure_resizes : &k_measure_allocs, 1, __ATOMIC_RELAXED);
    __atomic_fetch_add(&k_measure_bytes, (uint64_t)bytes, __ATOMIC_RELAXED);
}

static K_UNUSED k_measure_scope k_measure_enter(k_measure_node *node) {
    if (!__atomic_load_n(&node->registered, __ATOMIC_RELAXED) &&
        !__atomic_exchange_n(&node->registered, 1, __ATOMIC_RELAXED)) {
        k_measure_node *old = __atomic_load_n(&k_measure_head, __ATOMIC_ACQUIRE);
        do { node->next = old; }
        while (!__atomic_compare_exchange_n(&k_measure_head, &old, node, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE));
    }
    return (k_measure_scope){node, k_time_ns()};
}

static K_UNUSED void k_measure_leave(k_measure_scope *scope) {
    i64 elapsed = k_time_ns() - scope->start;
    __atomic_fetch_add(&scope->node->nanoseconds, (uint64_t)(elapsed > 0 ? elapsed : 0), __ATOMIC_RELAXED);
    __atomic_fetch_add(&scope->node->calls, 1, __ATOMIC_RELAXED);
}

#define K_MEASURE_FUNCTION(label, file) \
    static k_measure_node _k_site = {label, file, NULL, 0, 0, 0}; \
    k_measure_scope _k_scope __attribute__((cleanup(k_measure_leave))) = k_measure_enter(&_k_site)

static i64 k_measure_process(i64 *rss) {
    *rss = -1;
#ifdef _WIN32
    FILETIME start, exit_time, kernel, user;
    PROCESS_MEMORY_COUNTERS counters;
    if (K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof counters))
        *rss = (i64)counters.PeakWorkingSetSize;
    if (!GetProcessTimes(GetCurrentProcess(), &start, &exit_time, &kernel, &user)) return -1;
    uint64_t u = ((uint64_t)user.dwHighDateTime << 32) | user.dwLowDateTime;
    uint64_t k = ((uint64_t)kernel.dwHighDateTime << 32) | kernel.dwLowDateTime;
    return (i64)((u + k) * 100);
#else
    struct rusage info;
    if (getrusage(RUSAGE_SELF, &info)) return -1;
#ifdef __APPLE__
    *rss = (i64)info.ru_maxrss;
#else
    *rss = (i64)info.ru_maxrss * 1024;
#endif
    return ((i64)info.ru_utime.tv_sec + info.ru_stime.tv_sec) * 1000000000 +
           ((i64)info.ru_utime.tv_usec + info.ru_stime.tv_usec) * 1000;
#endif
}

static void k_measure_end(void) {
    i64 elapsed = k_time_ns() - k_measure_begin, rss;
    i64 cpu = k_measure_process(&rss);
    cpu = cpu < 0 || k_measure_cpu_begin < 0 ? -1 : cpu - k_measure_cpu_begin;
#if defined(__linux__)
    /* ru_maxrss may include the launcher before exec. VmHWM belongs to
     * this process image, including jobs already joined at exit. */
    FILE *status = fopen("/proc/self/status", "r");
    if (status) {
        char line[256];
        while (fgets(line, sizeof line, status)) {
            long long kib;
            if (sscanf(line, "VmHWM: %lld", &kib) == 1) {
                rss = (i64)kib * 1024;
                break;
            }
        }
        fclose(status);
    }
#endif
    FILE *out = fopen(k_measure_path, "wb");
    if (!out) return;
#define K_SNAPSHOT(field) ((unsigned long long)__atomic_load_n(&(field), __ATOMIC_RELAXED))
    fprintf(out, "%lld %lld %lld %llu %llu %llu\n", (long long)elapsed, (long long)cpu, (long long)rss,
            K_SNAPSHOT(k_measure_allocs), K_SNAPSHOT(k_measure_resizes), K_SNAPSHOT(k_measure_bytes));
    for (k_measure_node *p = __atomic_load_n(&k_measure_head, __ATOMIC_ACQUIRE); p; p = p->next)
        fprintf(out, "%llu %llu %s  %s\n", K_SNAPSHOT(p->nanoseconds), K_SNAPSHOT(p->calls), p->name, p->location);
#undef K_SNAPSHOT
    fclose(out);
}

static K_UNUSED void k_measure_start(const char *path) {
    i64 rss;
    k_measure_path = path;
    k_measure_cpu_begin = k_measure_process(&rss);
    k_measure_begin = k_time_ns();
    atexit(k_measure_end);
}
