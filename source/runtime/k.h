// k.h — what every program the compiler makes includes: the basic types,
// the strings (string: a view, String: owned), the frame's temp memory, the
// printing, panic, and the growth every List shares. The compiler writes
// the rest (each List[T], each struct's drop and clone) into the program.
#ifndef K_H
#define K_H
#define K_RUNTIME_EXPORT static K_UNUSED

// (C99, and what POSIX adds: threads, signals)
#if !defined(_WIN32) && !defined(_XOPEN_SOURCE)
#define _XOPEN_SOURCE 700
#endif
#if !defined(_WIN32) && !defined(_DEFAULT_SOURCE)
#define _DEFAULT_SOURCE 1
#endif
#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1 // (with _XOPEN_SOURCE Apple's headers hide what BSD adds — MAP_ANON and the like)
#endif
#if defined(_WIN32)
// (windows.h first, before anything brings it: its min and max not macros, and its near and far —
// words from 16-bit days, empty macros — taken away: a program's names may be these)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#undef near
#undef far
#endif
#ifdef K_THREADS
#include <pthread.h>
#include <unistd.h>
#endif
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(__XCC) && defined(__wasm)
// (xcc's wcc — Kontur Web: Kontur's C made wasm in the browser. Its libc has no abort
// and no _Exit: leaving with the code is enough there)
#define abort() exit(134)
#define _Exit(c) exit(c)
#define _exit(c) exit(c)
#define trunc(x) ((x) < 0 ? ceil(x) : floor(x))
#define hypot(x, y) sqrt((x) * (x) + (y) * (y))
#define cbrt(x) copysign(pow(fabs(x), 1.0 / 3.0), (x))
#define exp2(x) pow(2.0, (x))
#define sqrtf(x) ((float)sqrt(x))
#define sinf(x) ((float)sin(x))
#define cosf(x) ((float)cos(x))
#define tanf(x) ((float)tan(x))
#define atan2f(y, x) ((float)atan2((y), (x)))
#define floorf(x) ((float)floor(x))
#define ceilf(x) ((float)ceil(x))
#define roundf(x) ((float)round(x))
#define powf(x, y) ((float)pow((x), (y)))
#define fmodf(x, y) ((float)fmod((x), (y)))
#define expf(x) ((float)exp(x))
#define logf(x) ((float)log(x))
#define log2f(x) ((float)log2(x))
#define log10f(x) ((float)log10(x))
#define asinf(x) ((float)asin(x))
#define acosf(x) ((float)acos(x))
#define atanf(x) ((float)atan(x))
#define sinhf(x) ((float)sinh(x))
#define coshf(x) ((float)cosh(x))
#define tanhf(x) ((float)tanh(x))
#define truncf(x) ((float)trunc(x))
#define cbrtf(x) ((float)cbrt(x))
#define exp2f(x) ((float)exp2(x))
#define hypotf(x, y) ((float)hypot((x), (y)))
#define ferror(f) 0
#define clock() 0
#undef INT64_MIN
#undef INT64_MAX
#define INT64_MAX ((int64_t)0x7fffffffffffffffLL) // (its own: -9223372036854775808 unbracketed, unsigned)
#define INT64_MIN (-INT64_MAX - 1)
#endif

typedef int64_t k_int;
typedef int32_t k_rune;
typedef int8_t i8;
typedef int16_t i16;
typedef int32_t i32;
typedef int64_t i64;
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
typedef float f32;
typedef double f64;

// --- panic ------------------------------------------------------------------

#if defined(__GNUC__) || defined(__clang__)
#define K_NORETURN __attribute__((noreturn))
#define K_UNUSED __attribute__((unused))
#define K_NOINLINE __attribute__((noinline))
#elif defined(_MSC_VER)
#define K_NORETURN
#define K_UNUSED
#define K_NOINLINE __declspec(noinline)
#else
#define K_NORETURN
#define K_UNUSED
#define K_NOINLINE
#endif
// @align(16): where a struct may lie (on its first field: what each compiler takes there)
#if defined(_MSC_VER)
#define K_ALIGN(n) __declspec(align(n))
#elif defined(__TINYC__)
#define K_ALIGN(n) _Alignas(n)
#else
#define K_ALIGN(n) __attribute__((aligned(n)))
#endif

// The compiler and project builder use plain extern declarations. Clang rejects a later dllexport.
#if defined(_WIN32) && !defined(KONTUR_SELF_HOSTED)
#define K_EXPORT __declspec(dllexport)
#elif !defined(_WIN32) && (defined(__GNUC__) || defined(__clang__))
#define K_EXPORT __attribute__((visibility("default")))
#else
#define K_EXPORT
#endif

// --- the stack, when it ended badly (debug builds: K_TRACE) -------------------
// Who called whom, as places in the .k: the return addresses (unwinding), each to its file and
// line by addr2line (the C has #line: those are the .k's), the C names back to Kontur's
// (geom__area — geom.area). Linux uses addr2line; Android records module offsets for
// offline NDK symbolization without spawning a desktop tool or requiring API 28.
#if defined(K_TRACE) && defined(__linux__) && !defined(__ANDROID__) && !defined(__EMSCRIPTEN__) && \
    (((defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__)) || (defined(__TINYC__) && defined(__x86_64__)))
#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
extern char **environ;

typedef struct {
    uintptr_t pc[48];
    int n;
} k_Frames;
#if defined(__TINYC__)
// (TinyCC: each frame keeps the caller's frame pointer and the return address above it)
static void k_frames(k_Frames *f) {
    uintptr_t *fp = (uintptr_t *)__builtin_frame_address(0);
    for (int i = 0; fp && i < 64 && f->n < 48; i++) {
        uintptr_t ret = fp[1], *up = (uintptr_t *)fp[0];
        if (!ret)
            break;
        f->pc[f->n++] = ret - 1;
        if (up <= fp)
            break; // (the stack grows down: a caller's frame is above)
        fp = up;
    }
}
#else
#include <unwind.h>

static _Unwind_Reason_Code k_frame(struct _Unwind_Context *c, void *arg) {
    k_Frames *f = (k_Frames *)arg;
    uintptr_t pc = (uintptr_t)_Unwind_GetIP(c);
    if (pc && f->n < 48)
        f->pc[f->n++] = pc - 1; // (the call, not the instruction after it)
    return f->n < 48 ? _URC_NO_REASON : _URC_END_OF_STACK;
}

static void k_frames(k_Frames *f) {
    _Unwind_Backtrace(k_frame, f);
}
#endif
// Where the program itself is loaded (/proc/self/maps: its first mapping), and whether its
// addresses move with it (a PIE: ET_DYN) — addr2line wants them as in the file.
static int k_exe_range(const char *exe, uintptr_t *base, uintptr_t *end, int *pie) {
    static char maps[65536];
    int fd = open("/proc/self/maps", O_RDONLY);
    if (fd < 0)
        return 0;
    size_t got = 0;
    ssize_t r;
    while (got + 1 < sizeof maps && (r = read(fd, maps + got, sizeof maps - 1 - got)) > 0)
        got += (size_t)r;
    close(fd);
    maps[got] = 0;
    *base = 0;
    *end = 0;
    for (char *line = maps; *line;) {
        char *nl = strchr(line, '\n');
        if (nl)
            *nl = 0;
        unsigned long lo, hi;
        char *path = strchr(line, '/');
        if (path && !strcmp(path, exe) && sscanf(line, "%lx-%lx", &lo, &hi) == 2) {
            if (!*base || lo < *base)
                *base = lo;
            if (hi > *end)
                *end = hi;
        }
        if (!nl)
            break;
        line = nl + 1;
    }
    unsigned char h[18] = {0};
    fd = open(exe, O_RDONLY);
    if (fd >= 0) {
        if (read(fd, h, sizeof h) < (ssize_t)sizeof h)
            h[16] = 0;
        close(fd);
    }
    *pie = h[16] == 3; // (e_type: 3 — ET_DYN)
    return *base != 0;
}

// a C name as Kontur's: k_main — main, k__area — area, geom__area — geom.area
static void k_trace_name(const char *c, char *out, size_t size) {
    if (!strncmp(c, "nk_", 3) && c[3] != '_')
        c += 3;
    if (!strcmp(c, "k_main"))
        c = "main";
    else if (!strncmp(c, "k__", 3))
        c += 3;
    size_t o = 0;
    for (size_t i = 0; c[i] && o + 1 < size; i++) {
        if (c[i] == '_' && c[i + 1] == '_' && i > 0) {
            out[o++] = '.';
            i++;
        } else {
            out[o++] = c[i];
        }
    }
    out[o] = 0;
}

static K_UNUSED void k_trace(void) {
    k_Frames f = {{0}, 0};
    k_frames(&f);
    char exe[512];
    ssize_t n = readlink("/proc/self/exe", exe, sizeof exe - 1);
    if (n <= 0)
        return;
    exe[n] = 0;
    // addr2line -f -e <file> <offsets>, for the frames in the program itself
    char hex[48][24];
    char *argv[48 + 5];
    int argc = 0, at[48];
    argv[argc++] = (char *)"addr2line";
    argv[argc++] = (char *)"-f";
    argv[argc++] = (char *)"-e";
    argv[argc++] = exe;
    int m = 0, pie;
    uintptr_t base, end;
    if (!k_exe_range(exe, &base, &end, &pie))
        return;
    for (int i = 0; i < f.n; i++) {
        if (f.pc[i] < base || f.pc[i] >= end)
            continue; // (a library's: the C library's, not ours)
        snprintf(hex[m], sizeof hex[m], "0x%lx", (unsigned long)(pie ? f.pc[i] - base : f.pc[i]));
        argv[argc++] = hex[m];
        at[m++] = i;
    }
    argv[argc] = 0;
    if (m == 0)
        return;
    int fd[2];
    if (pipe(fd) != 0)
        return;
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, fd[1], 1);
    posix_spawn_file_actions_addclose(&fa, fd[0]);
    posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", 1 /* O_WRONLY */, 0);
    pid_t pid;
    int ok = posix_spawnp(&pid, "addr2line", &fa, 0, argv, environ) == 0;
    posix_spawn_file_actions_destroy(&fa);
    close(fd[1]);
    static char out[16384];
    size_t got = 0;
    ssize_t r;
    while (ok && got + 1 < sizeof out && (r = read(fd[0], out + got, sizeof out - 1 - got)) > 0)
        got += (size_t)r;
    close(fd[0]);
    if (ok)
        waitpid(pid, 0, 0);
    if (!ok || got == 0)
        return;
    out[got] = 0;
    // pairs of lines: the function, then file:line — only the .k's are told, a recursion once (×n)
    char *p = out, last[600] = "";
    int same = 0, shown = 0;
    for (int k = 0; k < m && *p; k++) {
        char *fn = p, *nl = strchr(p, '\n');
        if (!nl)
            break;
        *nl = 0;
        char *place = nl + 1;
        nl = strchr(place, '\n');
        if (!nl)
            break;
        *nl = 0;
        p = nl + 1;
        char *disc = strstr(place, " (discriminator");
        if (disc)
            *disc = 0;
        size_t pl = strlen(place);
        if (pl < 3 || strcmp(place + pl - 2, ".k") == 0 || !strstr(place, ".k:"))
            continue;
        const char *file = strrchr(place, '/');
        file = file ? file + 1 : place;
        char name[256], line[600];
        k_trace_name(fn, name, sizeof name);
        snprintf(line, sizeof line, "  %s — %s", name, file);
        if (!strcmp(line, last)) {
            same++;
            continue;
        }
        if (same)
            fprintf(stderr, "  … и ещё так же: %d\n", same);
        same = 0;
        if (shown == 0)
            fputs("стек (последний вызов — сверху):\n", stderr);
        if (shown++ >= 16)
            break;
        fprintf(stderr, "%s\n", line);
        snprintf(last, sizeof last, "%s", line);
    }
    if (same)
        fprintf(stderr, "  … и ещё так же: %d\n", same);
    (void)at;
}
#elif defined(K_TRACE) && defined(__ANDROID__) && (defined(__GNUC__) || defined(__clang__))
#include <unwind.h>
#include <dlfcn.h>

typedef struct {
    uintptr_t pc[48];
    int n;
} k_AndroidFrames;

static _Unwind_Reason_Code k_android_unwind(struct _Unwind_Context *context, void *user) {
    k_AndroidFrames *frames = (k_AndroidFrames *)user;
    uintptr_t pc = (uintptr_t)_Unwind_GetIP(context);
    if (pc && frames->n < 48)
        frames->pc[frames->n++] = pc - 1;
    return frames->n == 48 ? _URC_END_OF_STACK : _URC_NO_REASON;
}

static K_UNUSED void k_trace(void) {
    k_AndroidFrames frames = {{0}, 0};
    _Unwind_Backtrace(k_android_unwind, &frames);
    if (frames.n)
        fputs("стек (модуль + смещение; символизация через NDK addr2line):\n", stderr);
    for (int i = 0; i < frames.n; i++) {
        Dl_info info;
        if (dladdr((void *)frames.pc[i], &info) && info.dli_fbase) {
            const char *name = info.dli_fname ? info.dli_fname : "?";
            const char *slash = strrchr(name, '/');
            if (slash)
                name = slash + 1;
            fprintf(stderr, "  %s +0x%lx (%s)\n", name,
                    (unsigned long)(frames.pc[i] - (uintptr_t)info.dli_fbase), info.dli_sname ? info.dli_sname : "?");
        } else
            fprintf(stderr, "  0x%lx\n", (unsigned long)frames.pc[i]);
    }
}
#else
static K_UNUSED void k_trace(void) {
}
#endif

// --- panics -------------------------------------------------------------------
// A panic is fatal to the process, including tasks. No stack unwinding: defer,
// @drop and lock cleanup are not run. Recoverable failures are ordinary err values.
#if defined(__has_feature)
#if __has_feature(address_sanitizer) || __has_feature(thread_sanitizer)
#define K_SANITIZE 1
#endif
#endif
static void (*k_on_panic_fn)(const char *text);

#ifdef KONTUR_LOG_CAPTURE
extern void kconsole_capture_begin(int level, const char *bytes, size_t length);
extern void kconsole_capture_end(void);
#endif

static K_NORETURN K_UNUSED void k_die_at(const char *text, size_t prefix) {
    fflush(stdout);
#ifdef KONTUR_LOG_CAPTURE
    char message[2304];
    snprintf(message, sizeof message, "panic: %s\n", text);
    kconsole_capture_begin(3, message, strlen(message));
#endif
#ifdef K_TEST_PANICS
    // Delimit only the message for the test runner. Neither a source
    // location, user output nor a stack frame is part of the expectation.
    if (prefix > strlen(text)) prefix = strlen(text);
    fprintf(stderr, "panic: %.*s\036%s\037\n", (int)prefix, text, text + prefix);
#else
    (void)prefix;
    fprintf(stderr, "panic: %s\n", text);
#endif
    k_trace();
#ifdef KONTUR_LOG_CAPTURE
    fflush(stderr);
    kconsole_capture_end();
#endif
    // Claim the hook once across threads; never hold the guard while calling it.
#if defined(_WIN32)
    static LONG once;
    bool first = InterlockedExchange(&once, 1) == 0;
#elif defined(K_THREADS)
    static pthread_mutex_t guard = PTHREAD_MUTEX_INITIALIZER;
    static bool once;
    pthread_mutex_lock(&guard);
    bool first = !once;
    once = true;
    pthread_mutex_unlock(&guard);
#else
    static bool once;
    bool first = !once;
    once = true;
#endif
    if (k_on_panic_fn && first)
        k_on_panic_fn(text);
    fflush(stdout);
    fflush(stderr);
    if (getenv("KONTUR_DEBUG"))
        abort(); // (kontur debug: the debugger stops here, where it happened)
    _Exit(2);
}

static K_NORETURN K_UNUSED void k_die(const char *text) {
    k_die_at(text, 0);
}

static K_NORETURN K_UNUSED void k_panic(const char *where, const char *msg) {
    char t[512];
    snprintf(t, sizeof t, "%s: %s", where, msg);
    k_die_at(t, strlen(where) + 2);
}

// panic("...") with the program's own text (not 0-ended).
static K_NORETURN K_UNUSED void k_panic_str(const char *where, const u8 *msg, int64_t len) {
    char t[512];
    snprintf(t, sizeof t, "%s: %.*s", where, (int)len, (const char *)msg);
    k_die_at(t, strlen(where) + 2);
}

#ifdef K_KONTUR_PROFILE
static void k_measure_heap(size_t bytes, bool resize);
#endif

/* A C object must fit the signed range used by pointer differences/indexes. */
static K_UNUSED void *k_alloc(size_t n) {
    if (n > ((size_t)-1 >> 1))
        k_panic("memory", "allocation size does not fit");
    void *p = malloc(n ? n : 1);
    if (!p)
        k_panic("memory", "out of memory");
#ifdef K_KONTUR_PROFILE
    k_measure_heap(n ? n : 1, false);
#endif
    return p;
}

static K_UNUSED void *k_realloc(void *old, size_t n) {
    if (n > ((size_t)-1 >> 1))
        k_panic("memory", "allocation size does not fit");
    void *p = realloc(old, n ? n : 1);
    if (!p)
        k_panic("memory", "out of memory");
#ifdef K_KONTUR_PROFILE
    k_measure_heap(n ? n : 1, true);
#endif
    return p;
}

// (a box's drop: what's left to let go, more room — the first 16 on the stack, then the heap)
static K_UNUSED void **k_ptrs_grow(void **todo, void **one, k_int n, k_int *cap) {
    void **m = (void **)k_alloc(sizeof(void *) * (size_t)*cap * 2);
    memcpy(m, todo, sizeof(void *) * (size_t)n);
    if (todo != one)
        free(todo);
    *cap *= 2;
    return m;
}

// --- small blocks -----------------------------------------------------------
// A string's or a list's room let go is kept by its thread, by size (16..256 bytes), and the next
// one of that size is taken from there: malloc's own blocks still (free() takes them too) — only
// not given back and asked for again each time; on a phone that costs more than the work on a
// short string. (Under the sanitizers: straight to malloc — they'd not see a use after free.)
#if !defined(__SANITIZE_ADDRESS__) && !defined(__SANITIZE_THREAD__) && !defined(K_SANITIZE) && !defined(K_NO_SMALL)
#define K_SMALL 1
#endif
#define K_SMALL_STEP 16
#define K_SMALL_SIZES 16
#define K_SMALL_KEEP 64
// Keep capacity for an input frame, decoded values and nested output. An
// independent byte limit bounds retention even for concurrent large messages.
// Entries are per OS thread, never per task or socket.
#define K_BUFFER_MIN 4096
#define K_BUFFER_MAX (128 * 1024)
#define K_BUFFER_SLOTS 8
#define K_BUFFER_BUDGET (512 * 1024)
typedef struct {
    void *ptr;
    size_t room;
} k_SpareBuffer;
typedef struct {
    void *small[K_SMALL_SIZES];
    int nsmall[K_SMALL_SIZES];
    k_SpareBuffer buffer[K_BUFFER_SLOTS];
    int nbuffer;
    size_t cached;
} k_Small;
static void *k_small_get(size_t n);
static void k_small_put(void *p, size_t room);

// (the room a block of n gets: a whole step, for it to go back to its shelf)
static inline K_UNUSED size_t k_small_room(size_t n) {
    // Messages differing by a short length or tag can share a buffer.
    // Only round bounded string allocations, never external pointer sizes.
    if (n <= K_SMALL_STEP * K_SMALL_SIZES || (n >= K_BUFFER_MIN && n <= K_BUFFER_MAX))
        return (n + K_SMALL_STEP - 1) & ~(size_t)(K_SMALL_STEP - 1);
    return n;
}

// --- strings ----------------------------------------------------------------

// A view: someone else's bytes (a literal, a String's, temp memory).
typedef struct {
    const u8 *ptr;
    k_int len;
} k_str;

// Owned bytes. cap 0 with len > 0: a literal's, not ours to free (taken
// over by the first push).
typedef struct {
    u8 *ptr;
    k_int len;
    k_int cap;
} k_String;

#define K_STR(s) ((k_str){(const u8 *)(s), (k_int)(sizeof(s) - 1)})
#define K_STR_INIT(s) {(const u8 *)(s), (k_int)(sizeof(s) - 1)} // (in a static table: TinyCC takes no (k_str){...} there)

static inline K_UNUSED k_str k_String_view(k_String s) {
    return (k_str){s.ptr, s.len};
}

static inline K_UNUSED k_String k_String_lit(k_str s) {
    return (k_String){(u8 *)s.ptr, s.len, 0};
}

static K_UNUSED void k_String_drop(k_String *s) {
    if (s->cap)
        k_small_put(s->ptr, (size_t)s->cap);
    *s = (k_String){0};
}

static K_UNUSED k_String k_String_from(k_str s) {
    k_String r = {0};
    if (s.len <= 0) {
        if (s.len < 0)
            k_panic("string.clone", "отрицательная длина строки");
        return r;
    }
    if ((uint64_t)s.len > (uint64_t)SIZE_MAX)
        k_panic("string.clone", "строка слишком велика");
    size_t room = k_small_room((size_t)s.len);
    r.ptr = (u8 *)k_small_get(room);
    memcpy(r.ptr, s.ptr, (size_t)s.len);
    r.len = s.len;
    r.cap = (k_int)room;
    return r;
}

static inline K_UNUSED k_String k_String_clone(k_String s) {
    return k_String_from(k_String_view(s));
}

static K_UNUSED k_String k_String_take(k_String *s) {
    k_String r = *s;
    *s = (k_String){0};
    return r;
}

// Reuse owned text buffers in a hot loop; literal storage is never modified.
static K_UNUSED void k_String_clear(k_String *s) {
    s->len = 0;
}

/* Allocation and literal promotion stay out of the append/reserve fast paths. */
static K_NOINLINE K_UNUSED void k_String_reserve_grow(k_String *s, k_int n) {
    if (s->len < 0 || (uint64_t)s->len > (uint64_t)SIZE_MAX)
        k_panic("string.reserve", "строка слишком велика");
    k_int need = n > s->len ? n : s->len;
    if (s->cap > 0) {
        k_int grown = s->cap;
        while (grown < need) {
            if (grown > INT64_MAX / 2 || (uint64_t)grown > (uint64_t)SIZE_MAX / 2) {
                grown = need;
                break;
            }
            grown *= 2;
        }
        need = grown;
    }
    size_t room = k_small_room((size_t)need);
    if (room > (size_t)INT64_MAX)
        k_panic("string.reserve", "строка слишком велика");
    if (s->cap) {
        s->ptr = (u8 *)k_realloc(s->ptr, room);
        s->cap = (k_int)room;
        return;
    }
    u8 *p = (u8 *)k_small_get(room);
    if (s->len)
        memcpy(p, s->ptr, (size_t)s->len);
    s->ptr = p;
    s->cap = (k_int)room;
}

static inline K_UNUSED void k_String_reserve(k_String *s, k_int n) {
    if (n < 0 || (uint64_t)n > (uint64_t)SIZE_MAX)
        k_panic("string.reserve", "неверная ёмкость строки");
    if (n > s->cap) {
        k_int previous_len = s->len;
        k_String_reserve_grow(s, n);
        /* Expose the checked grow contract across the outlined allocation. */
        if (s->cap < n || s->len != previous_len)
            k_panic("string.reserve", "неверная ёмкость после расширения строки");
    }
}

static K_NOINLINE K_UNUSED void k_String_push_grow(k_String *s, k_int need) {
    k_int cap = s->cap > 0 ? s->cap : 16;
    while (cap < need) {
        if (cap > INT64_MAX / 2 || (uint64_t)cap > (uint64_t)SIZE_MAX / 2) {
            cap = need;
            break;
        }
        cap *= 2;
    }
    if ((uint64_t)cap > (uint64_t)SIZE_MAX)
        k_panic("string.push", "строка слишком велика");
    u8 *p;
    if (s->cap == 0) {
        p = (u8 *)k_small_get((size_t)cap);
        if (s->len)
            memcpy(p, s->ptr, (size_t)s->len);
    } else {
        p = (u8 *)k_realloc(s->ptr, (size_t)cap);
    }
    s->ptr = p;
    s->cap = cap;
}

/* Materialize a fixed-width byte value early enough for Clang to keep a
 * repeated literal in registers. memcpy retains unaligned, exact-size access. */
static inline K_UNUSED void k_String_copy16(u8 *to, const u8 *from) {
#if defined(__clang__) && !defined(__TINYC__) && !defined(__XCC)
    typedef u8 k_Copy16 __attribute__((vector_size(16)));
    k_Copy16 piece;
    memcpy(&piece, from, 16);
    memcpy(to, &piece, 16);
#else
    memcpy(to, from, 16);
#endif
}

/* Give C backends fixed-width transfers when an inlined append has a known
 * short extent. Dynamic copies stay with libc's tuned memcpy implementation.
 * Each piece and the remainder stay strictly within the source and target. */
static inline K_UNUSED void k_String_copy_bytes(u8 *to, const u8 *from, size_t n) {
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__) && !defined(__XCC)
    if (__builtin_constant_p(n) && n <= 256) {
        /* Spell out bounded pieces: a large caller can otherwise keep an
         * inner copy loop even when the extent is constant after inlining. */
        if (n >= 16)
            k_String_copy16(to + 0, from + 0);
        if (n >= 32)
            k_String_copy16(to + 16, from + 16);
        if (n >= 48)
            k_String_copy16(to + 32, from + 32);
        if (n >= 64)
            k_String_copy16(to + 48, from + 48);
        if (n >= 80)
            k_String_copy16(to + 64, from + 64);
        if (n >= 96)
            k_String_copy16(to + 80, from + 80);
        if (n >= 112)
            k_String_copy16(to + 96, from + 96);
        if (n >= 128)
            k_String_copy16(to + 112, from + 112);
        if (n >= 144)
            k_String_copy16(to + 128, from + 128);
        if (n >= 160)
            k_String_copy16(to + 144, from + 144);
        if (n >= 176)
            k_String_copy16(to + 160, from + 160);
        if (n >= 192)
            k_String_copy16(to + 176, from + 176);
        if (n >= 208)
            k_String_copy16(to + 192, from + 192);
        if (n >= 224)
            k_String_copy16(to + 208, from + 208);
        if (n >= 240)
            k_String_copy16(to + 224, from + 224);
        if (n >= 256)
            k_String_copy16(to + 240, from + 240);
        size_t copied = n & ~(size_t)15;
        if (n != copied)
            memcpy(to + copied, from + copied, n - copied);
        return;
    }
#endif
    memcpy(to, from, n);
}

static inline K_UNUSED void k_String_push(k_String *s, k_str x) {
    if (x.len <= 0) {
        if (x.len < 0)
            k_panic("string.push", "отрицательная длина строки");
        return;
    }
    k_int len = s->len;
    if ((uint64_t)len > (uint64_t)INT64_MAX - (uint64_t)x.len)
        k_panic("string.push", "строка слишком велика");
    k_int need = len + x.len;
    if ((uint64_t)need > (uint64_t)SIZE_MAX)
        k_panic("string.push", "строка слишком велика");
    if (need > s->cap)
        k_String_push_grow(s, need);
    k_String_copy_bytes(s->ptr + len, x.ptr, (size_t)x.len);
    s->len = need;
}

// A letter's UTF-8 (1-4 bytes); how many.
static K_UNUSED int k_utf8(u8 *b, int64_t r) {
    if (r < 0 || r > 0x10FFFF || (r >= 0xD800 && r <= 0xDFFF))
        r = 0xFFFD; // (not a letter: �)
    if (r < 0x80) {
        b[0] = (u8)r;
        return 1;
    }
    if (r < 0x800) {
        b[0] = (u8)(0xC0 | (r >> 6));
        b[1] = (u8)(0x80 | (r & 0x3F));
        return 2;
    }
    if (r < 0x10000) {
        b[0] = (u8)(0xE0 | (r >> 12));
        b[1] = (u8)(0x80 | ((r >> 6) & 0x3F));
        b[2] = (u8)(0x80 | (r & 0x3F));
        return 3;
    }
    b[0] = (u8)(0xF0 | (r >> 18));
    b[1] = (u8)(0x80 | ((r >> 12) & 0x3F));
    b[2] = (u8)(0x80 | ((r >> 6) & 0x3F));
    b[3] = (u8)(0x80 | (r & 0x3F));
    return 4;
}

// s.push('п'): the letter, as UTF-8.
static K_UNUSED void k_String_push_rune(k_String *s, int64_t r, const char *where) {
    (void)where;
    u8 b[4];
    int n = k_utf8(b, r);
    k_String_push(s, (k_str){b, n});
}

// s.push(b) with a u8: that byte as it is.
static K_UNUSED void k_String_push_byte(k_String *s, u8 b) {
    k_String_push(s, (k_str){&b, 1});
}

/* Reserve once for a binary integer and its optional one-byte prefix.
 * Keep writes within the requested width, including short float payloads. */
static inline K_UNUSED void k_String_push_field(k_String *s, u64 value, k_int width, bool little, k_int prefix) {
    k_int len = s->len;
    if (width < 1 || width > 8)
        k_panic("string.push", "неверная длина двоичного поля");
    k_int size = width + (prefix >= 0);
    if ((uint64_t)len > (uint64_t)INT64_MAX - (uint64_t)size || (uint64_t)(len + size) > (uint64_t)SIZE_MAX)
        k_panic("string.push", "строка слишком велика");
    if (len + size > s->cap)
        k_String_push_grow(s, len + size);
    u8 *dst = s->ptr + len;
    if (prefix >= 0)
        *dst++ = (u8)prefix;
#if (defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__) || defined(_WIN32)
    if (little && width == 8)
        memcpy(dst, &value, 8);
    else if (little && width == 4)
        memcpy(dst, &value, 4);
    else if (little && width == 2)
        memcpy(dst, &value, 2);
    else
#endif
    if (width == 1)
        dst[0] = (u8)value;
    else
        for (int i = 0; i < width; i++)
            dst[i] = (u8)(value >> (8 * (little ? i : width - 1 - i)));
    s->len = len + size;
}

// Compact floats with a non-zero low byte always occupy a full IEEE
// payload. On little-endian targets copy consecutive full fields with one
// capacity check per bounded group. A short field goes to the scalar codec.
static inline K_UNUSED k_int k_binary_push_full(k_String *s, const u8 *in, k_int n, int width) {
    k_int done = 0;
    while (done < n && *in) {
        k_int group = n - done < 64 ? n - done : 64;
        k_int size = group * (width + 1);
        if (s->len > INT64_MAX - size)
            k_panic("binary.encode", "list too large");
        k_String_reserve(s, s->len + size);
        u8 *dst = s->ptr + s->len;
        for (k_int i = 0; i < group; i++) {
            if (!*in)
                return done;
            *dst++ = (u8)(128 + width);
            memcpy(dst, in, (size_t)width);
            dst += width;
            in += width;
            s->len += width + 1;
            done++;
        }
    }
    return done;
}

static inline K_UNUSED k_int k_binary_read_full(k_str data, k_int *at, u8 *out, k_int n, int width) {
    k_int room = (data.len - *at) / (width + 1);
    if (n > room)
        n = room;
    const u8 *src = data.ptr + *at;
    k_int i = 0;
    while (i < n && src[0] == 128 + width && src[1]) {
        memcpy(out, src + 1, (size_t)width);
        src += width + 1;
        out += width;
        i++;
    }
    *at += i * (width + 1);
    return i;
}

static inline K_UNUSED void k_String_push_uint(k_String *s, u64 value, k_int width, bool little) {
    k_String_push_field(s, value, width, little, -1);
}

#if defined(K_STD_STRINGS) && !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && defined(__aarch64__) && defined(__ARM_NEON) && defined(__AARCH64EL__)
#include <arm_neon.h>
#define K_FIND_NEON 1
#define K_FIND_BITS16 4
#define K_FIND_BITS8 8
/* Narrow each pair of comparison bytes to two nibbles. On little-endian
 * ARM64 the first matching byte is the lowest nonzero nibble. */
static inline K_UNUSED u64 k_matches16(const u8 *p, u8 b) {
    uint8x16_t eq = vceqq_u8(vld1q_u8(p), vdupq_n_u8(b));
    return vget_lane_u64(vreinterpret_u64_u8(vshrn_n_u16(vreinterpretq_u16_u8(eq), 4)), 0);
}

static inline K_UNUSED u64 k_matches8(const u8 *p, u8 b) {
    return vget_lane_u64(vreinterpret_u64_u8(vceq_u8(vld1_u8(p), vdup_n_u8(b))), 0);
}
#elif defined(K_STD_STRINGS) && !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && defined(__SSE2__) && (defined(__GNUC__) || defined(__clang__))
#include <emmintrin.h>
#define K_FIND_BITS16 1
#define K_FIND_BITS8 1
static inline K_UNUSED u64 k_matches16(const u8 *p, u8 b) {
    __m128i v;
    memcpy(&v, p, 16);
    return (unsigned)_mm_movemask_epi8(_mm_cmpeq_epi8(v, _mm_set1_epi8((char)b)));
}

static inline K_UNUSED u64 k_matches8(const u8 *p, u8 b) {
    __m128i v = _mm_setzero_si128();
    memcpy(&v, p, 8);
    /* The zero-filled upper lanes must never match a NUL separator. */
    return (unsigned)_mm_movemask_epi8(_mm_cmpeq_epi8(v, _mm_set1_epi8((char)b))) & 255u;
}
#endif

static inline K_UNUSED const u8 *k_find_byte(const u8 *p, u8 b, size_t n) {
#ifdef __XCC
    /* xcc's memchr compares a signed char with the int argument. */
    for (size_t i = 0; i < n; i++)
        if (p[i] == b)
            return p + i;
    return NULL;
#else
#ifdef K_FIND_BITS16
    /* Search a short prefix inline. Leave long runs to libc. */
    if (n >= 16) {
        size_t offset = n >= 32 ? 16 : n - 16;
#ifdef K_FIND_NEON
        u64 lo = k_matches16(p, b), hi = k_matches16(p + offset, b);
        if (lo | hi)
            return p + (lo ? 0 : offset) + __builtin_ctzll(lo ? lo : hi) / K_FIND_BITS16;
#else
        u64 m = k_matches16(p, b);
        if (m) return p + __builtin_ctzll(m);
        m = k_matches16(p + offset, b);
        if (m) return p + offset + __builtin_ctzll(m);
#endif
        if (n <= 32) return NULL;
        p += 32;
        n -= 32;
    } else if (n >= 8) {
        u64 m = k_matches8(p, b);
        if (m) return p + __builtin_ctzll(m) / K_FIND_BITS8;
        /* Overlap the first block to stay inside the borrowed slice. */
        m = k_matches8(p + n - 8, b);
        return m ? p + n - 8 + __builtin_ctzll(m) / K_FIND_BITS8 : NULL;
    }
#endif
    return (const u8 *)memchr(p, b, n);
#endif
}

// (std:strings' iterators) where byte b is in s from from on (-1: not there); where sub is
static K_UNUSED k_int k_str_find_byte(k_str s, k_int from, k_int b) {
    if (from < 0 || from >= s.len)
        return -1;
    const u8 *p = k_find_byte(s.ptr + from, (u8)b, (size_t)(s.len - from));
    return p ? (k_int)(p - s.ptr) : -1;
}

static K_UNUSED k_int k_str_find(k_str s, k_int from, k_str sub) {
    if (sub.len == 0)
        return from;
    if (sub.len == 1)
        return k_str_find_byte(s, from < 0 ? 0 : from, sub.ptr[0]);
    k_int last = s.len - sub.len;
    for (k_int i = from < 0 ? 0 : from; i <= last; i++) {
        const u8 *p = k_find_byte(s.ptr + i, sub.ptr[0], (size_t)(last - i + 1));
        if (!p)
            return -1;
        i = (k_int)(p - s.ptr);
        if (memcmp(p, sub.ptr, (size_t)sub.len) == 0)
            return i;
    }
    return -1;
}

// Reverse search in bytes. A block contains possible *starts* of sub,
// so even the last candidate has room for the entire comparison.
static K_UNUSED k_int k_str_rfind(k_str s, k_str sub) {
    if (!sub.len)
        return s.len;
    if (sub.len > s.len)
        return -1;
    k_int n = s.len - sub.len + 1;
    u8 first = sub.ptr[0];
#ifdef K_FIND_BITS16
    while (n >= 16) {
        n -= 16;
        u64 mask = k_matches16(s.ptr + n, first);
        /* The last candidate's last byte is still inside s. */
        if (mask && sub.len > 1)
            mask &= k_matches16(s.ptr + n + (sub.len - 1), sub.ptr[sub.len - 1]);
        while (mask) {
            int at = (63 - __builtin_clzll(mask)) / K_FIND_BITS16;
            if (sub.len <= 2 || !memcmp(s.ptr + n + at, sub.ptr, (size_t)sub.len))
                return n + at;
            mask &= ((u64)1 << (K_FIND_BITS16 * at)) - 1;
        }
    }
#elif defined(__GNUC__) && !defined(__TINYC__) && !defined(__XCC) && defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    // Per-byte zero detection without carries between lanes. memcpy also
    // handles unaligned, borrowed slices with no padding on either end.
    const u64 lo = 0x7f7f7f7f7f7f7f7fULL;
    while (n >= 8) {
        n -= 8;
        u64 x;
        memcpy(&x, s.ptr + n, sizeof x);
        x ^= 0x0101010101010101ULL * first;
        u64 mask = ~(((x & lo) + lo) | x | lo);
        while (mask) {
            int at = 7 - __builtin_clzll(mask) / 8;
            if (sub.len == 1 || !memcmp(s.ptr + n + at, sub.ptr, (size_t)sub.len))
                return n + at;
            mask &= ((u64)1 << (8 * at)) - 1;
        }
    }
#endif
    while (n > 0) {
        n--;
        if (s.ptr[n] == first && (sub.len == 1 || !memcmp(s.ptr + n, sub.ptr, (size_t)sub.len)))
            return n;
    }
    return -1;
}

// (a build with checks) s[a..b] — and not inside a letter of UTF-8: a cut there gives half a letter
static K_UNUSED k_str k_str_slice_letters(k_str s, k_int a, k_int b, bool to_end, const char *where);

static K_UNUSED k_int k_slice_bound_u(u64 bound, const char *where) {
    if (bound > INT64_MAX)
        k_panic(where, "граница среза вне диапазона int");
    return (k_int)bound;
}

static K_UNUSED k_int k_slice_end(k_int bound, const char *where) {
    if (bound == INT64_MAX)
        k_panic(where, "включительная граница среза слишком велика");
    return bound + 1;
}

// s[a..b]: bytes a up to b (to_end: up to the end), checked.
static K_UNUSED k_str k_str_slice(k_str s, k_int a, k_int b, bool to_end, const char *where) {
    if (to_end)
        b = s.len;
    if (a < 0 || b < a || b > s.len) {
        char m[128];
        snprintf(m, sizeof m, "часть [%lld..%lld] вне строки (len %lld)", (long long)a, (long long)b, (long long)s.len);
        k_panic(where, m);
    }
    return (k_str){s.ptr + a, b - a};
}

// (whether byte i of s is inside a letter of UTF-8 — after its first byte; bytes that aren't
// UTF-8 there: not)
static bool k_utf8_inside(k_str s, k_int i) {
    if (i <= 0 || i >= s.len || (s.ptr[i] & 0xC0) != 0x80)
        return false;
    for (k_int j = i - 1; j >= 0 && i - j <= 3; j--) {
        u8 c = s.ptr[j];
        if ((c & 0xC0) == 0x80)
            continue;
        int n = c >= 0xC2 && c <= 0xDF ? 2 : c >= 0xE0 && c <= 0xEF ? 3
                                         : c >= 0xF0 && c <= 0xF4   ? 4
                                                                    : 0;
        if (!n || j + n > s.len)
            return false;
        for (k_int k = j + 1; k < j + n; k++)
            if ((s.ptr[k] & 0xC0) != 0x80)
                return false;
        return i < j + n;
    }
    return false;
}

static K_UNUSED k_str k_str_slice_letters(k_str s, k_int a, k_int b, bool to_end, const char *where) {
    k_str r = k_str_slice(s, a, b, to_end, where);
    if (to_end)
        b = s.len;
    k_int at = k_utf8_inside(s, a) ? a : k_utf8_inside(s, b) ? b
                                                             : -1;
    if (at >= 0) {
        char m[200];
        snprintf(m, sizeof m, "часть [%lld..%lld] режет букву посередине (байт %lld — внутри буквы UTF-8): по буквам — for i, c in s; байты как есть — в unsafe { }", (long long)a, (long long)b, (long long)at);
        k_panic(where, m);
    }
    return r;
}

// xs[a..b]: inside the list (its len)
static K_UNUSED void k_part_check(k_int a, k_int b, k_int len, const char *where) {
    if (a < 0 || b < a || b > len) {
        char m[128];
        snprintf(m, sizeof m, "часть [%lld..%lld] вне списка (len %lld)", (long long)a, (long long)b, (long long)len);
        k_panic(where, m);
    }
}

// Parallel iteration counts must fit k_int, even when the endpoints do not.
static K_UNUSED k_int k_range_count_u(u64 lo, u64 hi, bool inclusive, const char *where) {
    if (hi < lo)
        return 0;
    u64 distance = hi - lo;
    if (distance > (u64)INT64_MAX - (inclusive ? 1 : 0))
        k_panic(where, "parallel for: диапазон слишком велик");
    return (k_int)distance + (inclusive ? 1 : 0);
}

static K_UNUSED k_int k_range_count_s(i64 lo, i64 hi, bool inclusive, const char *where) {
    if (hi < lo)
        return 0;
    u64 distance = (u64)hi - (u64)lo;
    if (distance > (u64)INT64_MAX - (inclusive ? 1 : 0))
        k_panic(where, "parallel for: диапазон слишком велик");
    return (k_int)distance + (inclusive ? 1 : 0);
}

static inline K_UNUSED k_int k_par_bound(k_int count, int part, int parts) {
    return (count / parts) * part + ((count % parts) * part) / parts;
}

// f(x) with f a fun value: f, or a panic when nothing was put in it.
typedef void (*k_fn)(void);

static K_UNUSED k_fn k_fn_ok(k_fn f, const char *where) {
    if (!f)
        k_panic(where, "в процедуре-значении ничего нет: ей не дали процедуру (f = имя или fun(...) { })");
    return f;
}

// for c in s: the letter at s[*i] (its code), *i past it; a byte that isn't UTF-8 — itself, one byte.
static K_UNUSED k_rune k_str_next_rune(k_str s, k_int *i) {
    const u8 *p = s.ptr + *i;
    k_int left = s.len - *i;
    u8 b = p[0];
    (*i)++;
    if (b < 0xC2 || b > 0xF4 || left < 2 || (p[1] & 0xC0) != 0x80)
        return b;
    if (b < 0xE0) {
        (*i)++;
        return ((b & 31) << 6) | (p[1] & 63);
    }
    /* Reject overlong encodings, surrogates and values above U+10FFFF.
     * On failure only the leading byte has been consumed. */
    if (left < 3 || (p[2] & 0xC0) != 0x80 || (b == 0xE0 && p[1] < 0xA0) ||
        (b == 0xED && p[1] >= 0xA0) || (b == 0xF0 && p[1] < 0x90) ||
        (b == 0xF4 && p[1] >= 0x90))
        return b;
    k_rune tail = ((p[1] & 63) << 6) | (p[2] & 63);
    if (b < 0xF0) {
        *i += 2;
        return ((b & 15) << 12) | tail;
    }
    if (left < 4 || (p[3] & 0xC0) != 0x80)
        return b;
    *i += 3;
    return ((b & 7) << 18) | (tail << 6) | (p[3] & 63);
}

// A key's hash (map): mixed numbers and bounded byte hashes for strings.
static inline K_UNUSED u64 k_hash_u64(u64 x) {
    x ^= x >> 33;
    x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33;
    x *= 0xc4ceb9fe1a85ec53ULL;
    x ^= x >> 33;
    return x;
}

// Slots are a power of two. On keys below n, each xor-shift and the odd
// multiplier permute the slot bits. Mask before the last shift so bits
// outside that range cannot fold back in. Mix wider keys in full.
static inline K_UNUSED u64 k_map_int_hash(u64 key, k_int n) {
    if (key >= (u64)n)
        return k_hash_u64(key);
    key ^= key >> 13;
    key *= 0x9e3779b97f4a7c15ULL;
    key &= (u64)n - 1;
    return key ^ (key >> 11);
}

// (a fraction's: by its bits, 0 and -0 the same; a struct's: its fields' mixed)
static inline K_UNUSED u64 k_hash_f64(double x) {
    if (x == 0)
        x = 0;
    u64 b;
    memcpy(&b, &x, sizeof b);
    return k_hash_u64(b);
}

static inline K_UNUSED u64 k_hash_mix(u64 h, u64 v) {
    return k_hash_u64(h ^ (v + 0x9e3779b97f4a7c15ULL + (h << 6) + (h >> 2)));
}

// Word-size keys use XXH64 with seed zero; shorter keys keep the inexpensive
// existing FNV-1a path. Byte assembly is alignment-safe and endian-independent,
// and never reads beyond the available 8/4/1-byte tail.
static inline K_UNUSED u64 k_hash_read64(const u8 *p) {
    return (u64)p[0] | ((u64)p[1] << 8) | ((u64)p[2] << 16) | ((u64)p[3] << 24) |
           ((u64)p[4] << 32) | ((u64)p[5] << 40) | ((u64)p[6] << 48) | ((u64)p[7] << 56);
}

static inline K_UNUSED u64 k_hash_read32(const u8 *p) {
    return (u64)p[0] | ((u64)p[1] << 8) | ((u64)p[2] << 16) | ((u64)p[3] << 24);
}

static inline K_UNUSED u64 k_hash_rotate(u64 value, unsigned amount) {
    return (value << amount) | (value >> (64 - amount));
}

static inline K_UNUSED u64 k_hash_round(u64 acc, u64 value) {
    return k_hash_rotate(acc + value * 14029467366897019727ULL, 31) * 11400714785074694791ULL;
}

static inline K_UNUSED u64 k_hash_merge(u64 acc, u64 value) {
    return (acc ^ k_hash_round(0, value)) * 11400714785074694791ULL + 9650029242287828579ULL;
}

#ifdef KONTUR_LLVM_SHARED_TEXT_HASH
extern u64 nk_map_text_hash(const k_str *key);
static inline K_UNUSED u64 k_hash_str(k_str s) {
    return nk_map_text_hash(&s);
}
#else
static inline K_UNUSED u64 k_hash_str(k_str s) {
    if (s.len < 8) {
        u64 h = 1469598103934665603ULL;
        for (k_int i = 0; i < s.len; i++) {
            h ^= s.ptr[i];
            h *= 1099511628211ULL;
        }
        return k_hash_u64(h);
    }
    const u8 *p = s.ptr;
    k_int left = s.len;
    u64 h;
    if (left >= 32) {
        u64 v1 = 11400714785074694791ULL + 14029467366897019727ULL;
        u64 v2 = 14029467366897019727ULL;
        u64 v3 = 0;
        u64 v4 = 0ULL - 11400714785074694791ULL;
        do {
            v1 = k_hash_round(v1, k_hash_read64(p));
            v2 = k_hash_round(v2, k_hash_read64(p + 8));
            v3 = k_hash_round(v3, k_hash_read64(p + 16));
            v4 = k_hash_round(v4, k_hash_read64(p + 24));
            p += 32;
            left -= 32;
        } while (left >= 32);
        h = k_hash_rotate(v1, 1) + k_hash_rotate(v2, 7) + k_hash_rotate(v3, 12) + k_hash_rotate(v4, 18);
        h = k_hash_merge(h, v1);
        h = k_hash_merge(h, v2);
        h = k_hash_merge(h, v3);
        h = k_hash_merge(h, v4);
    } else {
        h = 2870177450012600261ULL;
    }
    h += (u64)s.len;
    while (left >= 8) {
        h ^= k_hash_round(0, k_hash_read64(p));
        h = k_hash_rotate(h, 27) * 11400714785074694791ULL + 9650029242287828579ULL;
        p += 8;
        left -= 8;
    }
    if (left >= 4) {
        h ^= k_hash_read32(p) * 11400714785074694791ULL;
        h = k_hash_rotate(h, 23) * 14029467366897019727ULL + 1609587929392839161ULL;
        p += 4;
        left -= 4;
    }
    while (left > 0) {
        h ^= (u64)*p * 2870177450012600261ULL;
        h = k_hash_rotate(h, 11) * 11400714785074694791ULL;
        p++;
        left--;
    }
    h ^= h >> 33;
    h *= 14029467366897019727ULL;
    h ^= h >> 29;
    h *= 1609587929392839161ULL;
    return h ^ (h >> 32);
}
#endif

static inline K_UNUSED bool k_str_eq(k_str a, k_str b) {
    return a.len == b.len && (a.len == 0 || memcmp(a.ptr, b.ptr, (size_t)a.len) == 0);
}

// a < b: by bytes (UTF-8's order is the letters' codes': "Анна" < "Борис" < "Яна"); the shorter first
static K_UNUSED int k_str_cmp(k_str a, k_str b) {
    k_int n = a.len < b.len ? a.len : b.len;
    int r = n ? memcmp(a.ptr, b.ptr, (size_t)n) : 0;
    if (r != 0)
        return r;
    return a.len < b.len ? -1 : a.len > b.len ? 1
                                              : 0;
}

static K_NORETURN K_UNUSED void k_index_panic(const char *where, k_int i, k_int len);

static K_UNUSED u8 k_str_at(k_str s, k_int i, const char *where) {
    if (i < 0 || i >= s.len)
        k_index_panic(where, i, s.len);
    return s.ptr[i];
}

// --- the frame's temp memory --------------------------------------------------

// Bump allocation from blocks; temp.reset() lets it all go at once.
typedef struct k_TempBlock {
    struct k_TempBlock *next;
    size_t size, used;
    size_t retained;
    u8 data[];
} k_TempBlock;

// (each thread its own, let go at its end. With threads, only through k_tls(): a task may go
// on on another thread after it waited, and a C compiler may keep the address of a thread's
// own variable across a call — it'd be the old thread's then. k_tls() is never inlined and
// may read anything, so it's asked each time. TinyCC has no __thread: a pthread key there.)
#if defined(K_THREADS)
#define K_TLS_KEY 1
#ifdef K_TASKS
// (the tasks' blocks kept by each thread: by size, K_POOL_STEP apart — larger ones from malloc)
#define K_POOL_STEP 16
#define K_POOL_SIZES 128
#define K_POOL_MAX (K_POOL_STEP * K_POOL_SIZES)
#endif

typedef struct {
    struct k_TempBlock *temp_head;
    struct k_RWGuard *guards;
#ifdef K_TASKS
    void *wk, *cur; // (the task thread's, the task running on it)
#endif
    int par; // (in a parallel for's part)
#ifdef K_TASKS
    int locks; // (lock blocks it is in: waiting meanwhile is told)
    void *pool[K_POOL_SIZES]; // (the tasks' blocks kept by this thread, by size: k_pool_get)
    int npool[K_POOL_SIZES];
#endif
    k_Small blocks;
} k_Tls;
#if defined(__TINYC__)
static pthread_key_t k_tls_key;
static pthread_once_t k_tls_once = PTHREAD_ONCE_INIT;

static void k_tls_make(void) {
    pthread_key_create(&k_tls_key, free);
}

static k_Tls *k_tls(void) {
    pthread_once(&k_tls_once, k_tls_make);
    k_Tls *t = (k_Tls *)pthread_getspecific(k_tls_key);
    if (!t) {
        t = (k_Tls *)calloc(1, sizeof *t);
        if (!t)
            abort();
        pthread_setspecific(k_tls_key, t);
    }
    return t;
}
#else
#if defined(_MSC_VER)
static __declspec(thread) k_Tls k_tls_;

static __declspec(noinline) k_Tls *k_tls(void) {
    return &k_tls_;
}
#else
static __thread k_Tls k_tls_;

static __attribute__((noinline)) k_Tls *k_tls(void) {
    k_Tls *t = &k_tls_;
    __asm__ __volatile__("" : "+r"(t) : : "memory");
    return t;
}
#endif
#endif
#define k_temp_head (k_tls()->temp_head)
#elif defined(_MSC_VER)
#define K_TLS __declspec(thread)
#elif defined(__TINYC__) || defined(__XCC)
#define K_TLS
#else
#define K_TLS __thread
#endif
#ifndef K_TLS_KEY
static K_TLS k_TempBlock *k_temp_head;
static K_TLS K_UNUSED k_Small k_small_;
#endif

static inline K_UNUSED k_Small *k_small_local(void) {
#ifdef K_TLS_KEY
    return &k_tls()->blocks;
#else
    return &k_small_;
#endif
}

#ifdef K_SMALL
static inline void *k_take_buffer(k_Small *t, int i) {
    if (i < 0 || i >= t->nbuffer || t->nbuffer > K_BUFFER_SLOTS)
        k_panic("memory", "invalid cached buffer index");
    k_SpareBuffer b = t->buffer[i];
    t->cached -= b.room;
    if (i < --t->nbuffer)
        memmove(t->buffer + i, t->buffer + i + 1, (size_t)(t->nbuffer - i) * sizeof b);
    t->buffer[t->nbuffer] = (k_SpareBuffer){0};
    return b.ptr;
}

// Keep the exact-capacity search out of the tiny, indexed allocation path.
// Inlining both into the same function penalizes each short field of a record.
static K_NOINLINE void *k_buffer_get(size_t n) {
    if (n >= K_BUFFER_MIN && n <= K_BUFFER_MAX) {
        k_Small *t = k_small_local();
        for (int i = t->nbuffer - 1; i >= 0; i--)
            if (t->buffer[i].room == n)
                return k_take_buffer(t, i);
    }
    return k_alloc(n);
}

static K_NOINLINE void k_buffer_put(void *p, size_t room) {
    if (p && room >= K_BUFFER_MIN && room <= K_BUFFER_MAX) {
        k_Small *t = k_small_local();
        while (t->nbuffer && (t->nbuffer == K_BUFFER_SLOTS || room > K_BUFFER_BUDGET - t->cached))
            free(k_take_buffer(t, 0));
        t->buffer[t->nbuffer++] = (k_SpareBuffer){p, room};
        t->cached += room;
        return;
    }
    free(p);
}
#endif

static void *k_small_get(size_t n) {
#ifdef K_SMALL
    if (n && n <= K_SMALL_STEP * K_SMALL_SIZES) {
        int c = (int)((n + K_SMALL_STEP - 1) / K_SMALL_STEP) - 1;
        k_Small *t = k_small_local();
        void *b = t->small[c];
        if (b) {
            t->small[c] = *(void **)b;
            t->nsmall[c]--;
            return b;
        }
        return k_alloc((size_t)(c + 1) * K_SMALL_STEP);
    }
    return k_buffer_get(n);
#else
    return k_alloc(n);
#endif
}

static void k_small_put(void *p, size_t room) {
#ifdef K_SMALL
    if (p && room >= K_SMALL_STEP && room <= K_SMALL_STEP * K_SMALL_SIZES) {
        int c = (int)(room / K_SMALL_STEP) - 1; // (a block at least this big: its shelf is the step below or its own)
        k_Small *t = k_small_local();
        if (t->nsmall[c] < K_SMALL_KEEP) {
            *(void **)p = t->small[c];
            t->small[c] = p;
            t->nsmall[c]++;
            return;
        }
    }
    k_buffer_put(p, room);
#else
    free(p);
#endif
}

// OS thread exit or module shutdown only. Finishing a task leaves its
// worker alive, with other tasks still using the same allocator.
static K_UNUSED void k_small_release(void) {
#ifdef K_SMALL
    k_Small *t = k_small_local();
    for (int i = 0; i < K_SMALL_SIZES; i++) {
        while (t->small[i]) {
            void *p = t->small[i];
            t->small[i] = *(void **)p;
            free(p);
        }
    }
    for (int i = 0; i < t->nbuffer; i++)
        free(t->buffer[i].ptr);
    *t = (k_Small){0};
#endif
}

static K_UNUSED void *k_temp_alloc(size_t n) {
    k_TempBlock **hp = &k_temp_head; // (the thread's, asked once: nothing here waits)
    if (n > SIZE_MAX - 15)
        k_panic("temp", "строка слишком велика");
    n = (n + 15) & ~(size_t)15;
    if (!*hp || n > (*hp)->size - (*hp)->used) {
        size_t size = n > 65536 ? n : 65536;
        if (size > SIZE_MAX - sizeof(k_TempBlock))
            k_panic("temp", "строка слишком велика");
        k_TempBlock *b = (k_TempBlock *)k_alloc(sizeof(k_TempBlock) + size);
        b->next = *hp;
        b->size = size;
        b->used = 0;
        b->retained = 0;
        *hp = b;
    }
    void *p = (*hp)->data + (*hp)->used;
    (*hp)->used += n;
    return p;
}

// temp.used(): the bytes taken from temp since its last reset
static K_UNUSED k_int k_temp_used(void) {
    k_int n = 0;
    for (k_TempBlock *b = k_temp_head; b; b = b->next)
        n += (k_int)b->used;
    return n;
}

static K_UNUSED void k_temp_release(void) {
    k_TempBlock **hp = &k_temp_head;
    while (*hp) {
        k_TempBlock *next = (*hp)->next;
        free(*hp);
        *hp = next;
    }
}

// An explicit frame budget: one oldest block survives reset/automatic rollback.
static K_UNUSED void k_temp_reserve(k_int bytes) {
    if (bytes < 0 || (u64)bytes > SIZE_MAX - sizeof(k_TempBlock))
        k_panic("temp.reserve", "неверный размер запаса");
    k_TempBlock **tail = &k_temp_head;
    while (*tail) {
        if ((*tail)->retained && bytes > 0 && (*tail)->size >= (size_t)bytes)
            return;
        (*tail)->retained = 0;
        tail = &(*tail)->next;
    }
    if (!bytes)
        return;
    size_t size = (size_t)bytes < 65536 ? 65536 : (size_t)bytes;
    k_TempBlock *block = k_alloc(sizeof(k_TempBlock) + size);
    block->next = NULL;
    block->size = size;
    block->used = 0;
    block->retained = 1;
    *tail = block;
}

static K_UNUSED void k_temp_reset(void) {
    k_TempBlock *head = k_temp_head, *keep = NULL;
    while (head) {
        k_TempBlock *next = head->next;
        if (head->retained) {
            head->used = 0;
            keep = head;
        } else
            free(head);
        head = next;
    }
    if (keep)
        keep->next = NULL;
    k_temp_head = keep;
}

// A loop's round: what it took from temp, let go at its end (the compiler saw none of it kept
// after the round). Its block not there any more: temp.reset() in the round — all it has now is
// the round's.
typedef struct {
    k_TempBlock *head;
    size_t used;
} k_TempMark;

static K_UNUSED k_TempMark k_temp_mark(void) {
    k_TempBlock *h = k_temp_head;
    k_TempMark m = {h, h ? h->used : 0};
    return m;
}

static K_NOINLINE K_UNUSED void k_temp_back_blocks(k_TempMark m, k_TempBlock **hp) {
    if (!m.head) {
        // An empty scope may reuse one ordinary block. Keep it in this owner's
        // chain, unreserved: explicit reset still frees it, and task/thread
        // transfers and release already handle the whole chain.
        k_TempBlock *head = *hp, *keep = NULL;
        while (head) {
            k_TempBlock *next = head->next;
            if (head->retained || (!keep && head->size == 65536)) {
                if (keep)
                    free(keep);
                keep = head;
            } else {
                free(head);
            }
            head = next;
        }
        if (keep) {
            keep->used = 0;
            keep->next = NULL;
        }
        *hp = keep;
        return;
    }
    bool there = false;
    for (k_TempBlock *b = *hp; b && !there; b = b->next)
        there = b == m.head;
    if (!there) {
        k_temp_reset();
        return;
    }
    while (*hp && (!there || *hp != m.head)) {
        k_TempBlock *next = (*hp)->next;
        free(*hp);
        *hp = next;
    }
    if (*hp)
        (*hp)->used = m.used;
}

/* Keep the mark even for direct formatting. Other calls in the same
 * iteration can have accumulated temporary strings in the current block. */
static inline K_UNUSED void k_temp_back(k_TempMark m) {
    k_TempBlock **hp = &k_temp_head;
    if (*hp == m.head) {
        if (m.head) m.head->used = m.used;
        return;
    }
    k_temp_back_blocks(m, hp);
}

// A parked task keeps live temp bytes and explicit budgets, but no idle cache.
static K_UNUSED k_TempBlock *k_temp_trim_empty(void) {
    k_TempBlock *head = k_temp_head;
    if (!head)
        return NULL;
    for (k_TempBlock *b = head; b; b = b->next)
        if (b->used)
            return head;
    k_temp_reset();
    return k_temp_head;
}

// temp.cstr(s): s and a 0 after it, in temp memory (for C).
static K_UNUSED u8 *k_temp_cstr(k_str s) {
    u8 *p = (u8 *)k_temp_alloc((size_t)s.len + 1);
    if (s.len)
        memcpy(p, s.ptr, (size_t)s.len);
    p[s.len] = 0;
    return p;
}

// string(p) of a C string: its bytes up to the 0 (unsafe: p must be one).
static K_UNUSED k_str k_str_from_c(const u8 *p) {
    return p ? (k_str){p, (k_int)strlen((const char *)p)} : (k_str){0};
}

// dst.copy_from(src): as many as fit, one memmove (they may overlap: parts of one list)
static K_UNUSED bool k_mem_apart(const void *a, size_t an, const void *b, size_t bn) {
    uintptr_t x = (uintptr_t)a, y = (uintptr_t)b;
    return !an || !bn || (x < y ? y - x >= an : x - y >= bn);
}

static K_UNUSED k_int k_mem_copy(void *dst, k_int dn, const void *src, k_int sn, size_t size) {
    k_int n = dn < sn ? dn : sn;
    if (n > 0)
        memmove(dst, src, (size_t)n * size);
    return n;
}

static K_UNUSED k_str k_str_from_arr(const u8 *p, k_int n) {
    const u8 *z = (const u8 *)memchr(p, 0, (size_t)n);
    return (k_str){p, z ? (k_int)(z - p) : n};
}

// --- building text (print, temp.format) ---------------------------------------

typedef struct k_ArenaS k_ArenaS;
typedef k_ArenaS *k_Arena;
static K_UNUSED k_ArenaS *k_arena_get(k_Arena *a);
static K_UNUSED void *k_arena_alloc(k_ArenaS *a, size_t n);
static K_UNUSED k_str k_arena_str(k_ArenaS *a, k_str s);

// (a short one — "w{i}", a key: in inl, no malloc; longer — malloc's. Never copied by value:
// ptr may be its own inl)
typedef struct {
    char *ptr;
    size_t len, cap;
    char inl[32];
    bool temporary;
    bool borrowed;
    k_ArenaS *arena;
} k_Text;

/* Until commit the destination's visible prefix is unchanged. If a piece
 * won't fit, detach before growing so views of that prefix stay valid. */
static inline K_UNUSED k_Text k_text_tail(k_String *s) {
    k_Text t = {0};
    if (s->cap - s->len >= (k_int)sizeof t.inl) {
        t.ptr = (char *)s->ptr + s->len;
        t.cap = (size_t)(s->cap - s->len);
        t.borrowed = true;
    }
    return t;
}

/* Keep arena and heap growth off the inlined path for short fields. */
static K_NOINLINE K_UNUSED void k_text_grow(k_Text *t, size_t n) {
    if (n > SIZE_MAX - t->len)
        k_panic("format", "строка слишком велика");
    size_t cap = t->cap ? t->cap : 128;
    while (cap < t->len + n) {
        if (cap > SIZE_MAX / 2) {
            cap = t->len + n;
            break;
        }
        cap *= 2;
    }
    if (t->arena) {
        char *q = (char *)k_arena_alloc(t->arena, cap);
        if (t->len)
            memcpy(q, t->ptr, t->len);
        t->ptr = q;
    } else if (t->temporary) {
        char *q = (char *)k_temp_alloc(cap);
        if (t->len)
            memcpy(q, t->ptr, t->len);
        t->ptr = q;
    } else if (t->ptr == t->inl || t->borrowed) {
        if (!t->borrowed && t->len > sizeof t->inl)
            k_panic("format", "неверная длина строки");
        char *q = (char *)k_alloc(cap);
        memcpy(q, t->ptr, t->len);
        t->ptr = q;
        t->borrowed = false;
    } else {
        t->ptr = (char *)k_realloc(t->ptr, cap);
    }
    t->cap = cap;
}

static inline K_UNUSED void k_text_put(k_Text *t, const void *p, size_t n) {
    if (!n) return;
    if (n > t->cap - t->len) {
        if (!t->cap && n <= sizeof t->inl) {
            t->ptr = t->inl;
            t->cap = sizeof t->inl;
        } else {
            k_text_grow(t, n);
        }
    }
    memcpy(t->ptr + t->len, p, n);
    t->len += n;
}

static K_UNUSED void k_text_free(k_Text *t) {
    if (t->ptr && !t->borrowed && !t->temporary && !t->arena && t->ptr != t->inl)
        free(t->ptr);
}

// (its bytes given away — to a k_String: malloc's, then)
static K_UNUSED char *k_text_take(k_Text *t) {
    if (t->ptr == t->inl || t->temporary || t->arena || t->borrowed) {
        char *q = (char *)k_alloc(t->len);
        if (t->len)
            memcpy(q, t->ptr, t->len);
        t->ptr = q;
        t->cap = t->len;
        t->temporary = false;
        t->borrowed = false;
        t->arena = NULL;
    }
    return t->ptr;
}

static inline K_UNUSED void k_text_str(k_Text *t, k_str s) {
    k_text_put(t, s.ptr, (size_t)s.len);
}

// (digits of v: into b's end — what's written starts at the result; two at a time, no printf)
static K_UNUSED char *k_u64_digits(char *end, u64 v) {
    static const char two[] = "00010203040506070809101112131415161718192021222324252627282930313233343536373839"
                              "40414243444546474849505152535455565758596061626364656667686970717273747576777879"
                              "8081828384858687888990919293949596979899";
    char *p = end;
    while (v >= 100) {
        unsigned d = (unsigned)(v % 100) * 2;
        v /= 100;
        *--p = two[d + 1];
        *--p = two[d];
    }
    if (v >= 10) {
        *--p = two[v * 2 + 1];
        *--p = two[v * 2];
    } else {
        *--p = (char)('0' + v);
    }
    return p;
}

static K_UNUSED void k_text_int(k_Text *t, i64 v) {
    char b[24], *e = b + sizeof b;
    char *p = k_u64_digits(e, v < 0 ? (u64)0 - (u64)v : (u64)v);
    if (v < 0)
        *--p = '-';
    k_text_put(t, p, (size_t)(e - p));
}

static K_UNUSED void k_text_uint(k_Text *t, u64 v) {
    /* For short decimal values, write backwards from the exact end in
     * the available destination. No intermediate buffer or copy. */
    if (v < 100000000 && t->cap - t->len >= 8) {
        unsigned x = (unsigned)v;
        unsigned len = x < 10000 ? (x < 100 ? 1 + (x >= 10) : 3 + (x >= 1000))
                                 : (x < 1000000 ? 5 + (x >= 100000) : 7 + (x >= 10000000));
        t->len += len;
        k_u64_digits(t->ptr + t->len, x);
        return;
    }
    char b[24], *e = b + sizeof b;
    char *p = k_u64_digits(e, v);
    k_text_put(t, p, (size_t)(e - p));
}

// (15 digits, more only where they're needed to read back the same: 0.1 — 0.1, but 0.1 + 0.2 —
// 0.30000000000000004, not a 0.3 that isn't it)
// (numbers as text, fast and exact: %.*g by integer arithmetic for the usual range, decimal text
// read back by the exact fast path — 10^e and the digits both exact in f64; else libc as before)
#if defined(__SIZEOF_INT128__) && !defined(__TINYC__) && (!defined(FLT_EVAL_METHOD) || FLT_EVAL_METHOD == 0)
#define K_FAST_FLOAT 1
typedef unsigned __int128 k_u128_;
static const u64 k_pow5_[28] = {1ull, 5ull, 25ull, 125ull, 625ull, 3125ull, 15625ull, 78125ull, 390625ull, 1953125ull, 9765625ull, 48828125ull, 244140625ull, 1220703125ull, 6103515625ull, 30517578125ull, 152587890625ull, 762939453125ull, 3814697265625ull, 19073486328125ull, 95367431640625ull, 476837158203125ull, 2384185791015625ull, 11920928955078125ull, 59604644775390625ull, 298023223876953125ull, 1490116119384765625ull, 7450580596923828125ull};
static const u64 k_pow10_[19] = {1ull, 10ull, 100ull, 1000ull, 10000ull, 100000ull, 1000000ull, 10000000ull, 100000000ull, 1000000000ull, 10000000000ull, 100000000000ull, 1000000000000ull, 10000000000000ull, 100000000000000ull, 1000000000000000ull, 10000000000000000ull, 100000000000000000ull, 1000000000000000000ull};
static const f64 k_pow10d_[23] = {1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};
#define K_U128_ROOM (((k_u128_)1) << 126)

static inline bool k_u128_mul5(k_u128_ *a, int n) {
    while (n > 0) {
        int c = n > 27 ? 27 : n;
        u64 m = k_pow5_[c];
        if (*a > (K_U128_ROOM - 1) / m)
            return false;
        *a *= m;
        n -= c;
    }
    return true;
}

static inline bool k_u128_shl(k_u128_ *a, int n) {
    if (n >= 126 || (n > 0 && *a >= (K_U128_ROOM >> n)))
        return false;
    *a <<= n;
    return true;
}

// printf's %.*g of a finite v (prec 1..17), or -1: outside the range done here
static int k_g_fast(char *b, f64 v, int prec) {
    if (prec < 1 || prec > 17 || v != v || v - v != v - v)
        return -1;
    char *o = b;
    u64 bits;
    memcpy(&bits, &v, sizeof bits);
    if (bits >> 63)
        *o++ = '-';
    u64 m = bits & (((u64)1 << 52) - 1);
    int be = (int)((bits >> 52) & 0x7ff);
    if (!be && !m) {
        *o++ = '0';
        *o = 0;
        return (int)(o - b);
    }
    int k = be ? be - 1075 : -1074;
    if (be)
        m |= (u64)1 << 52;
    while (!(m & 1)) {
        m >>= 1;
        k++;
    }
    int len = 64 - __builtin_clzll(m), e2 = k + len; /* (v in [2^(e2-1), 2^e2)) */
    int x = ((e2 - 1) * 78913) >> 18; /* (≈ floor(log10 v); off by one at most — fixed below) */
    for (int tries = 0; tries < 4; tries++) {
        int s = prec - 1 - x, t2 = k + s;
        k_u128_ num = m, den = 1;
        if (!(s >= 0 ? k_u128_mul5(&num, s) : k_u128_mul5(&den, -s)))
            return -1;
        if (!(t2 >= 0 ? k_u128_shl(&num, t2) : k_u128_shl(&den, -t2)))
            return -1;
        k_u128_ q = num / den, r = num % den;
        u64 lo = k_pow10_[prec - 1], hi = k_pow10_[prec];
        if (q >= hi) {
            x++;
            continue;
        }
        if (q < lo) {
            x--;
            continue;
        }
        if (r * 2 > den || (r * 2 == den && (q & 1)))
            q++;
        if (q == hi) {
            q = lo;
            x++;
        }
        char d[20];
        u64 qq = (u64)q;
        for (int i = prec - 1; i >= 0; i--) {
            d[i] = (char)('0' + qq % 10);
            qq /= 10;
        }
        int nd = prec;
        while (nd > 1 && d[nd - 1] == '0')
            nd--;
        if (x < -4 || x >= prec) {
            *o++ = d[0];
            if (nd > 1) {
                *o++ = '.';
                memcpy(o, d + 1, (size_t)(nd - 1));
                o += nd - 1;
            }
            *o++ = 'e';
            int ex = x;
            *o++ = ex < 0 ? '-' : '+';
            if (ex < 0)
                ex = -ex;
            char eb[8];
            int en = 0;
            do {
                eb[en++] = (char)('0' + ex % 10);
                ex /= 10;
            } while (ex);
            if (en < 2)
                *o++ = '0';
            while (en)
                *o++ = eb[--en];
        } else if (x >= 0) {
            for (int i = 0; i <= x; i++)
                *o++ = i < nd ? d[i] : '0';
            if (nd > x + 1) {
                *o++ = '.';
                memcpy(o, d + x + 1, (size_t)(nd - x - 1));
                o += nd - x - 1;
            }
        } else {
            *o++ = '0';
            *o++ = '.';
            for (int i = 0; i < -x - 1; i++)
                *o++ = '0';
            memcpy(o, d, (size_t)nd);
            o += nd;
        }
        *o = 0;
        return (int)(o - b);
    }
    return -1;
}

// m has 16..19 digits, m > 2^53 and 0 <= places <= 18. Casting
// m before division can round twice. Scale the exact rational so the
// quotient has 53 bits, then round once, with ties to even. Both operands
// fit comfortably in 128 bits (numerator < denominator * 2^53).
static inline f64 k_dec_ratio(u64 m, int places) {
    u64 scale = k_pow10_[places];
    int exponent = __builtin_clzll(scale) - __builtin_clzll(m);
    k_u128_ a = m, b = scale;
    if (exponent >= 0 ? a < (b << exponent) : (a << -exponent) < b)
        exponent--;
    if (exponent <= 52)
        a <<= 52 - exponent;
    else
        b <<= exponent - 52;
    u64 q = (u64)(a / b);
    k_u128_ twice = (a - (k_u128_)q * b) * 2;
    q += twice > b || (twice == b && (q & 1));
    // The implicit bit also carries into the exponent when rounding up.
    u64 bits = ((u64)(exponent + 1022) << 52) + q;
    f64 result;
    memcpy(&result, &bits, sizeof result);
    return result;
}

// decimal text (as printf writes it) to f64 when exact the short way; false: ask strtod
static bool k_dec_fast(const char *s, size_t n, f64 *out) {
    size_t i = 0;
    bool neg = false, any = false;
    if (i < n && (s[i] == '-' || s[i] == '+'))
        neg = s[i++] == '-';
    u64 m = 0;
    int digits = 0, exp10 = 0;
    while (i < n && s[i] >= '0' && s[i] <= '9') {
        any = true;
        if (m || s[i] != '0') {
            if (++digits > 19)
                return false;
            m = m * 10 + (u64)(s[i] - '0');
        }
        i++;
    }
    if (i < n && s[i] == '.') {
        i++;
        while (i < n && s[i] >= '0' && s[i] <= '9') {
            any = true;
            if (m || s[i] != '0') {
                if (++digits > 19)
                    return false;
                m = m * 10 + (u64)(s[i] - '0');
            }
            exp10--;
            i++;
        }
    }
    if (!any)
        return false;
    if (i < n && (s[i] == 'e' || s[i] == 'E')) {
        i++;
        bool eneg = false, ed = false;
        if (i < n && (s[i] == '+' || s[i] == '-'))
            eneg = s[i++] == '-';
        int e = 0;
        while (i < n && s[i] >= '0' && s[i] <= '9') {
            ed = true;
            if (e < 100000)
                e = e * 10 + (s[i] - '0');
            i++;
        }
        if (!ed)
            return false;
        exp10 += eneg ? -e : e;
    }
    if (i != n)
        return false;
    if (m == 0) {
        *out = neg ? -0.0 : 0.0;
        return true;
    }
    f64 d;
    if (m > ((u64)1 << 53)) {
        if (exp10 < -18 || exp10 > 0)
            return false;
        d = k_dec_ratio(m, -exp10);
    } else {
        if (exp10 < -22 || exp10 > 22)
            return false;
        d = exp10 < 0 ? (f64)m / k_pow10d_[-exp10] : (f64)m * k_pow10d_[exp10];
    }
    *out = neg ? -d : d;
    return true;
}
#endif

static K_UNUSED int k_fmt_g(char *b, size_t size, int prec, f64 v) {
#ifdef K_FAST_FLOAT
    if (size >= 32) {
        int n = k_g_fast(b, v, prec);
        if (n >= 0)
            return n;
    }
#endif
    return snprintf(b, size, "%.*g", prec, v);
}

static K_UNUSED f64 k_strtod_text(const char *b) {
#ifdef K_FAST_FLOAT
    f64 v;
    if (k_dec_fast(b, strlen(b), &v))
        return v;
#endif
    return strtod(b, NULL);
}

static K_UNUSED void k_text_float(k_Text *t, f64 v) {
    char b[64];
    int n = k_fmt_g(b, sizeof b, 15, v);
    for (int prec = 16; prec <= 17 && v == v && v - v == v - v && k_strtod_text(b) != v; prec++)
        n = k_fmt_g(b, sizeof b, prec, v);
    // (a whole number keeps a ".0": it's a float)
    bool dot = false;
    for (int i = 0; i < n; i++)
        if (b[i] == '.' || b[i] == 'e' || b[i] == 'n' || b[i] == 'i')
            dot = true;
    k_text_put(t, b, (size_t)n);
    if (!dot)
        k_text_put(t, ".0", 2);
}

// an f32: the fewest digits that read back the same (0.8, not 0.800000011920929)
static K_UNUSED int k_f32_digits(char *b, size_t size, f32 v) {
    // (no fewer digits than the whole part has: 10, not 1e+01)
    int n = 0, start = 1;
    for (f64 a = v < 0 ? -(f64)v : (f64)v; a >= 10 && start < 9; a /= 10)
        start++;
    for (int prec = start; prec <= 9; prec++) {
        n = k_fmt_g(b, size, prec, (double)v);
        if ((f32)k_strtod_text(b) == v)
            break;
    }
    return n;
}

static K_UNUSED void k_text_float32(k_Text *t, f32 v) {
    char b[64];
    int n = v != v || v - v != v - v ? snprintf(b, sizeof b, "%g", (double)v) : k_f32_digits(b, sizeof b, v);
    bool dot = false;
    for (int i = 0; i < n; i++)
        if (b[i] == '.' || b[i] == 'e' || b[i] == 'n' || b[i] == 'i')
            dot = true;
    k_text_put(t, b, (size_t)n);
    if (!dot)
        k_text_put(t, ".0", 2);
}

#if defined(__XCC) && defined(__wasm)
// XCC's printf converts the integral part of %f to a machine integer.
// Expand the exact binary value instead, then round once, ties to even.
static K_UNUSED int k_web_fixed(char *out, f64 v, int prec) {
    if (prec < 0 || prec > 99)
        return -1;
    u64 bits;
    memcpy(&bits, &v, sizeof bits);
    int e = (int)((bits >> 52) & 2047);
    u64 m = bits & 0xfffffffffffffULL;
    int n = 0;
    if (bits >> 63)
        out[n++] = '-';
    if (e == 2047) {
        memcpy(out + n, m ? "nan" : "inf", 3);
        return n + 3;
    }
    if (e)
        m |= 1ULL << 52;
    int shift = (e ? e : 1) - 1075;
    // For negative exponents m / 2^k = (m * 5^k) / 10^k. A subnormal
    // needs at most 1074 fractional places plus a leading zero and carry.
    u8 digit[1076] = {0};
    int used = 0;
    int scale = shift < 0 ? -shift : 0;
    while (m) {
        digit[used++] = (u8)(m % 10);
        m /= 10;
    }
    int left = shift < 0 ? -shift : shift;
    while (used && left) {
        // Batch powers while keeping 9 * factor + carry within u32.
        u32 factor = 1;
        do {
            factor *= shift < 0 ? 5 : 2;
            left--;
        } while (left && factor < 10000000);
        u32 carry = 0;
        for (int i = 0; i < used; i++) {
            u32 x = digit[i] * factor + carry;
            digit[i] = (u8)(x % 10);
            carry = x / 10;
        }
        while (carry) {
            digit[used++] = (u8)(carry % 10);
            carry /= 10;
        }
    }
    int cut = scale - prec;
    if (cut > 0 && digit[cut - 1] >= 5) {
        bool up = digit[cut - 1] > 5 || (digit[cut] & 1);
        for (int i = cut - 2; !up && i >= 0; i--)
            up = digit[i] != 0;
        if (up) {
            int i = cut;
            while (digit[i] == 9)
                digit[i++] = 0;
            digit[i]++;
            if (i >= used)
                used = i + 1;
        }
    }
    for (int i = used > scale ? used - 1 : scale; i >= cut; i--) {
        if (i == scale - 1)
            out[n++] = '.';
        out[n++] = (char)('0' + (i < 0 ? 0 : digit[i]));
    }
    return n;
}
#endif

// {x:.2}: a fraction with so many digits after the point
static K_UNUSED void k_text_float_prec(k_Text *t, f64 v, int prec) {
    // sign + 309 integer digits + decimal point + up to 99 digits + NUL
    char b[1 + 309 + 1 + 99 + 1];
#if defined(__XCC) && defined(__wasm)
    int n = k_web_fixed(b, v, prec);
#else
    int n = snprintf(b, sizeof b, "%.*f", prec, v);
#endif
    if (n < 0 || (size_t)n >= sizeof b)
        k_die("float formatting failed");
    k_text_put(t, b, (size_t)n);
}

// {n:x}, {n:X}, {n:b}, {n:o}: an integer in base 16, 2 or 8 (a negative one: -, then its size)
static K_UNUSED void k_text_int_base(k_Text *t, u64 mag, bool neg, int base, bool upper) {
    char b[72];
    int n = 0;
    const char *digits = upper ? "0123456789ABCDEF" : "0123456789abcdef";
    do {
        b[sizeof b - 1 - n++] = digits[mag % (u64)base];
        mag /= (u64)base;
    } while (mag);
    if (neg)
        b[sizeof b - 1 - n++] = '-';
    k_text_put(t, b + sizeof b - n, (size_t)n);
}

// {x:8}, {x:-8}, {n:04}: what was put since `from`, to `width` letters — spaces before it
// (after it: -), or zeros after its sign (0)
static K_UNUSED void k_text_pad(k_Text *t, size_t from, int width, bool left, bool zero) {
    int letters = 0;
    for (size_t i = from; i < t->len; i++)
        if (((u8)t->ptr[i] & 0xC0) != 0x80)
            letters++;
    if (letters >= width)
        return;
    size_t pad = (size_t)(width - letters);
    size_t at = left ? t->len : from;
    if (zero && !left && from < t->len && (t->ptr[from] == '-' || t->ptr[from] == '+'))
        at = from + 1;
    char fill = zero && !left ? '0' : ' ';
    size_t old = t->len;
    for (size_t i = 0; i < pad; i++)
        k_text_put(t, &fill, 1);
    memmove(t->ptr + at + pad, t->ptr + at, old - at);
    memset(t->ptr + at, fill, pad);
}

static K_UNUSED void k_text_rune(k_Text *t, int64_t r) {
    u8 b[4];
    k_text_put(t, b, (size_t)k_utf8(b, r));
}

static inline K_UNUSED void k_text_bool(k_Text *t, bool v) {
    k_text_put(t, v ? "true" : "false", v ? 4 : 5);
}

static K_UNUSED void k_text_print(k_Text *t) {
#ifdef KONTUR_LOG_CAPTURE
    kconsole_capture_begin(1, (const char *)t->ptr, t->len);
#endif
    if (t->len)
        fwrite(t->ptr, 1, t->len, stdout);
#ifdef KONTUR_LOG_CAPTURE
    fflush(stdout);
    kconsole_capture_end();
#endif
    k_text_free(t);
    *t = (k_Text){0};
}

// debug(...): the line to stderr, in one write (threads' lines don't mix).
static K_UNUSED void k_text_debug(k_Text *t) {
    k_text_put(t, "\n", 1);
#ifdef KONTUR_LOG_CAPTURE
    kconsole_capture_begin(0, (const char *)t->ptr, t->len);
#endif
    fwrite(t->ptr, 1, t->len, stderr);
    fflush(stderr);
#ifdef KONTUR_LOG_CAPTURE
    kconsole_capture_end();
#endif
    k_text_free(t);
    *t = (k_Text){0};
}

// (debug's string: in quotes, what can't be seen — as \n \t \x01)
static K_UNUSED void k_debug_str(k_Text *t, k_str s) {
    k_text_put(t, "\"", 1);
    for (k_int i = 0; i < s.len; i++) {
        u8 c = s.ptr[i];
        char b[8];
        if (c == '"' || c == '\\') {
            b[0] = '\\';
            b[1] = (char)c;
            k_text_put(t, b, 2);
        } else if (c == '\n') {
            k_text_put(t, "\\n", 2);
        } else if (c == '\t') {
            k_text_put(t, "\\t", 2);
        } else if (c < 32 || c == 127) {
            int n = snprintf(b, sizeof b, "\\x%02x", c);
            k_text_put(t, b, (size_t)n);
        } else {
            k_text_put(t, &c, 1);
        }
    }
    k_text_put(t, "\"", 1);
}

static K_UNUSED k_String k_text_owned(k_Text *t) {
    k_String result = k_String_from((k_str){(const u8 *)t->ptr, (k_int)t->len});
    k_text_free(t);
    *t = (k_Text){0};
    return result;
}

// The text put at the end of s (s.push("…{x}…")): no temp memory taken.
static K_UNUSED void k_text_into(k_String *s, k_Text *t) {
    if (t->borrowed)
        s->len += (k_int)t->len;
    else
        k_String_push(s, (k_str){(const u8 *)t->ptr, (k_int)t->len});
    k_text_free(t);
    *t = (k_Text){0};
}

// The text in temp memory: a string till temp.reset().
static K_UNUSED k_str k_text_temp(k_Text *t) {
    if (t->len && !t->ptr)
        k_panic("format", "nonempty text has no storage");
    if (t->temporary && t->ptr && t->ptr != t->inl) {
        k_str s = {(const u8 *)t->ptr, (k_int)t->len};
        *t = (k_Text){0};
        return s;
    }
    u8 *p = (u8 *)k_temp_alloc(t->len);
    if (t->len)
        memcpy(p, t->ptr, t->len);
    k_str s = {p, (k_int)t->len};
    k_text_free(t);
    *t = (k_Text){0};
    return s;
}

static K_UNUSED k_str k_text_arena(k_ArenaS *a, k_Text *t) {
    if (t->arena == a && t->ptr && t->ptr != t->inl) {
        k_str result = {(const u8 *)t->ptr, (k_int)t->len};
        *t = (k_Text){0};
        return result;
    }
    k_str result = k_arena_str(a, (k_str){(const u8 *)t->ptr, (k_int)t->len});
    k_text_free(t);
    *t = (k_Text){0};
    return result;
}

// --- errors ------------------------------------------------------------------------

// error: its message (owned), or none (nil: set false). What fun f() ! returns.
typedef struct {
    k_String msg;
    bool set;
} k_Error;

static K_UNUSED void k_Error_drop(k_Error *e) {
    k_String_drop(&e->msg);
    e->set = false;
}

/* The native runtime keeps its private status ABI. Kontur wrappers receive
 * an explicit success flag and an owned failure message instead of a nullable
 * language-level error value. A failure with an empty message is still false. */
static K_UNUSED bool k_result_status(k_Error e, k_String *failure) {
    bool success = !e.set;
    if (!success) {
        k_String_drop(failure);
        *failure = e.msg;
        e.msg = (k_String){0};
    }
    k_Error_drop(&e);
    return success;
}

static K_UNUSED k_Error k_Error_take(k_Error *e) {
    k_Error r = *e;
    *e = (k_Error){0};
    return r;
}

static K_UNUSED k_Error k_Error_clone(k_Error e) {
    k_Error r = e;
    r.msg = k_String_clone(e.msg);
    return r;
}

static K_UNUSED void k_text_error(k_Text *t, k_Error e) {
    if (e.set)
        k_text_str(t, k_String_view(e.msg));
    else
        k_text_put(t, "nil", 3);
}

// f() or return "reading {path}" adds context to an error.
static K_UNUSED k_Error k_error_wrap(k_Error e, k_str what) {
    k_String m = {0};
    k_String_push(&m, what);
    k_String_push(&m, K_STR(": "));
    k_String_push(&m, k_String_view(e.msg));
    k_String_drop(&e.msg);
    e.msg = m;
    return e;
}

// A typed error passed up as a message (its enum's name, its text()).
static K_UNUSED k_Error k_error_from_str(k_str s) {
    k_Error e = {0};
    e.set = true;
    e.msg = k_String_from(s);
    return e;
}

// error("..."): the text made, as its message.
static K_UNUSED k_Error k_error_text(k_Text *t) {
    k_Error e = {0};
    e.set = true;
    if (t->len) {
        e.msg.ptr = (u8 *)k_text_take(t);
        e.msg.len = (k_int)t->len;
        e.msg.cap = (k_int)t->cap;
    } else {
        k_text_free(t);
    }
    *t = (k_Text){0};
    return e;
}

// --- pools: a handle (which place, which time it was filled: odd gen — filled) ------

typedef struct {
    u32 index;
    u32 gen;
} k_Handle;

// A pool's salt: where its places' generations start (its own, in the high 16 bits; the low
// ones count) — so a handle of another pool, its index and gen, finds nothing in this one.
static u32 k_pool_salts;

static K_UNUSED u32 k_pool_salt(void) {
#if defined(K_THREADS) && !defined(__TINYC__)
    u32 n = __atomic_add_fetch(&k_pool_salts, 1, __ATOMIC_RELAXED);
#else
    u32 n = ++k_pool_salts; /* (TinyCC: two pools at once may share one — only less told apart) */
#endif
    u32 hi = (n * 0x9E3779B1u) >> 16;
    return (hi ? hi : 1) << 16;
}

static inline K_UNUSED bool k_handle_eq(k_Handle a, k_Handle b) {
    return a.index == b.index && a.gen == b.gen;
}

static K_UNUSED void k_text_handle(k_Text *t, k_Handle h) {
    if (!h.gen) {
        k_text_put(t, "handle(-)", 9);
        return;
    }
    char b[48];
    int n = snprintf(b, sizeof b, "handle(%u:%u)", (unsigned)h.index, (unsigned)((h.gen & 0xFFFF) / 2 + 1));
    k_text_put(t, b, (size_t)n);
}

// --- set[E]: bits of a u64 ---------------------------------------------------------

static inline K_UNUSED int k_popcount64(u64 x) {
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__) && (defined(__POPCNT__) || defined(__aarch64__))
    return __builtin_popcountll(x);
#else
    /* Parallel counts in pairs, nibbles and bytes; works without POPCNT. */
    x -= (x >> 1) & 0x5555555555555555ULL;
    x = (x & 0x3333333333333333ULL) + ((x >> 2) & 0x3333333333333333ULL);
    x = (x + (x >> 4)) & 0x0f0f0f0f0f0f0f0fULL;
    return (int)((x * 0x0101010101010101ULL) >> 56);
#endif
}

// {Jump, Fire}
static K_UNUSED void k_text_set(k_Text *t, u64 bits, const k_str *names, int n) {
    k_text_put(t, "{", 1);
    bool first = true;
    for (int i = 0; i < n; i++) {
        if (!((bits >> i) & 1))
            continue;
        if (!first)
            k_text_put(t, ", ", 2);
        first = false;
        k_text_put(t, names[i].ptr, (size_t)names[i].len);
    }
    k_text_put(t, "}", 1);
}

// --- vectors: vec2 vec3 vec4 (f32); small functions — the C compiler inlines them and
// puts the axes in SIMD registers where it pays (SSE, NEON, wasm SIMD) ---------------

typedef struct k_vec2 {
    f32 x, y;
} k_vec2;

typedef struct k_vec3 {
    f32 x, y, z;
} k_vec3;

typedef struct k_vec4 {
    f32 x, y, z, w;
} k_vec4;

static inline K_UNUSED k_vec2 k_vec2_add(k_vec2 a, k_vec2 b) {
    return (k_vec2){a.x + b.x, a.y + b.y};
}

static inline K_UNUSED k_vec2 k_vec2_sub(k_vec2 a, k_vec2 b) {
    return (k_vec2){a.x - b.x, a.y - b.y};
}

static inline K_UNUSED k_vec2 k_vec2_mul(k_vec2 a, k_vec2 b) {
    return (k_vec2){a.x * b.x, a.y * b.y};
}

static inline K_UNUSED k_vec2 k_vec2_div(k_vec2 a, k_vec2 b) {
    return (k_vec2){a.x / b.x, a.y / b.y};
}

static inline K_UNUSED k_vec2 k_vec2_scale(k_vec2 a, f32 s) {
    return (k_vec2){a.x * s, a.y * s};
}

static inline K_UNUSED k_vec2 k_vec2_divs(k_vec2 a, f32 s) {
    return (k_vec2){a.x / s, a.y / s};
}

static inline K_UNUSED k_vec2 k_vec2_neg(k_vec2 a) {
    return (k_vec2){-a.x, -a.y};
}

static inline K_UNUSED k_vec3 k_vec3_add(k_vec3 a, k_vec3 b) {
    return (k_vec3){a.x + b.x, a.y + b.y, a.z + b.z};
}

static inline K_UNUSED k_vec3 k_vec3_sub(k_vec3 a, k_vec3 b) {
    return (k_vec3){a.x - b.x, a.y - b.y, a.z - b.z};
}

static inline K_UNUSED k_vec3 k_vec3_mul(k_vec3 a, k_vec3 b) {
    return (k_vec3){a.x * b.x, a.y * b.y, a.z * b.z};
}

static inline K_UNUSED k_vec3 k_vec3_div(k_vec3 a, k_vec3 b) {
    return (k_vec3){a.x / b.x, a.y / b.y, a.z / b.z};
}

static inline K_UNUSED k_vec3 k_vec3_scale(k_vec3 a, f32 s) {
    return (k_vec3){a.x * s, a.y * s, a.z * s};
}

static inline K_UNUSED k_vec3 k_vec3_divs(k_vec3 a, f32 s) {
    return (k_vec3){a.x / s, a.y / s, a.z / s};
}

static inline K_UNUSED k_vec3 k_vec3_neg(k_vec3 a) {
    return (k_vec3){-a.x, -a.y, -a.z};
}

static inline K_UNUSED k_vec4 k_vec4_add(k_vec4 a, k_vec4 b) {
    return (k_vec4){a.x + b.x, a.y + b.y, a.z + b.z, a.w + b.w};
}

static inline K_UNUSED k_vec4 k_vec4_sub(k_vec4 a, k_vec4 b) {
    return (k_vec4){a.x - b.x, a.y - b.y, a.z - b.z, a.w - b.w};
}

static inline K_UNUSED k_vec4 k_vec4_mul(k_vec4 a, k_vec4 b) {
    return (k_vec4){a.x * b.x, a.y * b.y, a.z * b.z, a.w * b.w};
}

static inline K_UNUSED k_vec4 k_vec4_div(k_vec4 a, k_vec4 b) {
    return (k_vec4){a.x / b.x, a.y / b.y, a.z / b.z, a.w / b.w};
}

static inline K_UNUSED k_vec4 k_vec4_scale(k_vec4 a, f32 s) {
    return (k_vec4){a.x * s, a.y * s, a.z * s, a.w * s};
}

static inline K_UNUSED k_vec4 k_vec4_divs(k_vec4 a, f32 s) {
    return (k_vec4){a.x / s, a.y / s, a.z / s, a.w / s};
}

static inline K_UNUSED k_vec4 k_vec4_neg(k_vec4 a) {
    return (k_vec4){-a.x, -a.y, -a.z, -a.w};
}

static inline K_UNUSED bool k_vec2_eq(k_vec2 a, k_vec2 b) {
    return a.x == b.x && a.y == b.y;
}

static inline K_UNUSED bool k_vec3_eq(k_vec3 a, k_vec3 b) {
    return a.x == b.x && a.y == b.y && a.z == b.z;
}

static inline K_UNUSED bool k_vec4_eq(k_vec4 a, k_vec4 b) {
    return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;
}

// ivec2 ivec3 ivec4: i32 axes (a grid's cell, a texture's size, a pixel); / by 0 — a panic, as for numbers
typedef struct k_ivec2 {
    i32 x, y;
} k_ivec2;

typedef struct k_ivec3 {
    i32 x, y, z;
} k_ivec3;

typedef struct k_ivec4 {
    i32 x, y, z, w;
} k_ivec4;

static inline K_UNUSED i32 k_ivec_d(i32 a, i32 b) {
    if (b == 0)
        k_panic("ivec", "деление на ноль");
    if (b == -1)
        return (i32)(0u - (u32)a);
    return a / b;
}

#define K_IVEC(N, T, ...)                                       \
    static inline K_UNUSED T T##_add(T a, T b) {                \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = (i32)((u32)(&a.x)[i] + (u32)(&b.x)[i]); \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_sub(T a, T b) {                \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = (i32)((u32)(&a.x)[i] - (u32)(&b.x)[i]); \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_mul(T a, T b) {                \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = (i32)((u32)(&a.x)[i] * (u32)(&b.x)[i]); \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_div(T a, T b) {                \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = k_ivec_d((&a.x)[i], (&b.x)[i]);         \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_scale(T a, i32 s) {            \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = (i32)((u32)(&a.x)[i] * (u32)s);         \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_divs(T a, i32 s) {             \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = k_ivec_d((&a.x)[i], s);                 \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED T T##_neg(T a) {                     \
        T r;                                                    \
        for (int i = 0; i < N; i++)                             \
            (&r.x)[i] = (i32)(0u - (u32)(&a.x)[i]);             \
        return r;                                               \
    }                                                           \
    static inline K_UNUSED bool T##_eq(T a, T b) {              \
        for (int i = 0; i < N; i++)                             \
            if ((&a.x)[i] != (&b.x)[i])                         \
                return false;                                   \
        return true;                                            \
    }
K_IVEC(2, k_ivec2)
K_IVEC(3, k_ivec3)
K_IVEC(4, k_ivec4)

// f16: a half float — kept (vertices, textures for the GPU), counted as f32: f16(x), f32(h)
typedef u16 k_f16;

static inline K_UNUSED k_f16 k_f16_from(f32 f) {
    union {
        f32 f;
        u32 u;
    } v = {f};

    u32 x = v.u, sign = (x >> 16) & 0x8000u, m = x & 0x7fffffu;
    int e = (int)((x >> 23) & 0xff) - 127 + 15;
    if (((x >> 23) & 0xff) == 0xff)
        return (k_f16)(sign | 0x7c00u | (m ? 0x200u : 0)); /* (inf, NaN) */
    if (e >= 31)
        return (k_f16)(sign | 0x7c00u); /* (too big: inf) */
    if (e <= 0) { /* (small: subnormal or 0) */
        if (e < -10)
            return (k_f16)sign;
        m |= 0x800000u;
        u32 shift = (u32)(14 - e), half = m >> shift, rest = m & ((1u << shift) - 1), mid = 1u << (shift - 1);
        if (rest > mid || (rest == mid && (half & 1)))
            half++;
        return (k_f16)(sign | half);
    }
    u32 h = sign | ((u32)e << 10) | (m >> 13), rest = m & 0x1fffu;
    if (rest > 0x1000u || (rest == 0x1000u && (h & 1)))
        h++; /* (to nearest, ties to even) */
    return (k_f16)h;
}

static inline K_UNUSED f32 k_f16_to(k_f16 h) {
    u32 sign = (u32)(h & 0x8000u) << 16, e = (h >> 10) & 0x1fu, m = h & 0x3ffu, x;
    if (e == 0) {
        if (m == 0)
            x = sign;
        else {
            int k = -1;
            do {
                k++;
                m <<= 1;
            } while (!(m & 0x400u));
            x = sign | ((u32)(127 - 15 - k) << 23) | ((m & 0x3ffu) << 13);
        }
    } else if (e == 31)
        x = sign | 0x7f800000u | (m << 13);
    else
        x = sign | ((e - 15 + 127) << 23) | (m << 13);

    union {
        u32 u;
        f32 f;
    } v = {x};

    return v.f;
}

static K_UNUSED void k_text_vec_axes(k_Text *t, const f32 *v, int n) {
    k_text_put(t, "(", 1);
    for (int i = 0; i < n; i++) {
        if (i > 0)
            k_text_put(t, ", ", 2);
        char b[40];
        int m = v[i] != v[i] || v[i] - v[i] != v[i] - v[i] ? snprintf(b, sizeof b, "%g", (double)v[i]) : k_f32_digits(b, sizeof b, v[i]);
        k_text_put(t, b, (size_t)m);
    }
    k_text_put(t, ")", 1);
}

static inline K_UNUSED void k_text_vec2(k_Text *t, k_vec2 v) {
    f32 a[2] = {v.x, v.y};
    k_text_vec_axes(t, a, 2);
}

static inline K_UNUSED void k_text_vec3(k_Text *t, k_vec3 v) {
    f32 a[3] = {v.x, v.y, v.z};
    k_text_vec_axes(t, a, 3);
}

static inline K_UNUSED void k_text_vec4(k_Text *t, k_vec4 v) {
    f32 a[4] = {v.x, v.y, v.z, v.w};
    k_text_vec_axes(t, a, 4);
}

// --- lists: what every List[T] shares ----------------------------------------

// Room for at least `need` elements of `size` bytes (doubling).
// (gives the new memory back: l->data = k_list_grow(l->data, ...); a T * written as void * would break C's aliasing rules)
// A list's new room: twice the old, at least need — no more than size_t counts (a 32-bit size_t,
// wasm32: c * size wrapping round to a small block would be written past its end).
static K_UNUSED k_int k_list_room(k_int cap, size_t size, k_int need) {
    const u64 limit = (SIZE_MAX >> 1) / (size ? size : 1);
    if ((u64)need > limit || (u64)cap > limit)
        k_panic("memory", "out of memory: a list this long doesn't fit");
    u64 c = cap ? (u64)cap : 8;
    while (c < (u64)need && c <= limit / 2)
        c *= 2;
    /* The request can fit even when the next power of two cannot. */
    return (k_int)(c >= (u64)need && c <= limit ? c : (u64)need);
}

static K_UNUSED void *k_list_grow(void *data, k_int *cap, size_t size, k_int need) {
    k_int c = k_list_room(*cap, size, need);
    *cap = c;
    return data ? k_realloc(data, (size_t)c * size) : k_small_get((size_t)c * size);
}

// --- arenas: level: arena ----------------------------------------------------

// Memory given out from blocks one after another and let go all at once: at the arena's end
// or at level.reset(). A list in it (xs: list[T] in level) grows there; the list's own `in`
// says where its elements lie (0: the heap), so dropping it lets go only what they hold.
// The arena is a pointer, made the first time it's used: what holds it may move, the lists in
// it point at the same place still.
#if !defined(_WIN32) && !defined(__wasm__) && !defined(__wasm) && !defined(__XCC) && (defined(__unix__) || defined(__APPLE__))
#include <sys/mman.h>
#include <unistd.h>
#define K_ARENA_MMAP 1
#endif
typedef struct k_ArenaBlock {
    struct k_ArenaBlock *next;
    size_t size, used;
    size_t mapped, committed, page;
} k_ArenaBlock;

struct k_ArenaS {
    k_ArenaBlock *head;
    k_ArenaBlock *current;
    size_t used; // (given out, in all the blocks)
    size_t reserved, peak, growths;
    void *last; // what was given last (it may grow where it lies)
};

#define K_ARENA_DATA(b) ((u8 *)((b) + 1))

static K_UNUSED k_ArenaS *k_arena_get(k_Arena *a) {
    if (!*a) {
        *a = (k_ArenaS *)k_alloc(sizeof(k_ArenaS));
        memset(*a, 0, sizeof(k_ArenaS));
    }
    return *a;
}

static K_UNUSED k_ArenaBlock *k_arena_add_block(k_ArenaS *s, size_t size) {
    if (size > SIZE_MAX - sizeof(k_ArenaBlock) || size > (size_t)INT64_MAX - s->reserved)
        k_panic("arena", "значение слишком велико");
    k_ArenaBlock *b = (k_ArenaBlock *)k_alloc(sizeof(k_ArenaBlock) + size);
    b->next = s->head;
    b->size = size;
    b->used = b->mapped = b->committed = b->page = 0;
    s->head = b;
    s->reserved += size;
    s->growths++;
    return b;
}

// A virtual block owns its reserved address range for the lifetime of the arena.
static K_UNUSED bool k_arena_reserve_virtual(k_Arena *a, k_int bytes, const char *where) {
    if (bytes < 0) k_panic(where, "reserve_virtual: negative byte count");
    if (!bytes) return true;
    if (*a && (*a)->current && (*a)->current->mapped && (u64)bytes <= (*a)->current->size) return true;
#if defined(_WIN32) || defined(K_ARENA_MMAP)
    size_t page;
#ifdef _WIN32
    SYSTEM_INFO info;
    GetSystemInfo(&info);
    page = info.dwPageSize;
#else
    long page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) return false;
    page = (size_t)page_size;
#endif
    if ((u64)bytes > SIZE_MAX - sizeof(k_ArenaBlock) - 15 - page ||
        (u64)bytes + 15 > (u64)INT64_MAX - (*a ? (*a)->reserved : 0)) return false;
    size_t size = (size_t)bytes + 15;
    size_t mapped = (sizeof(k_ArenaBlock) + size + page - 1) / page * page;
#ifdef _WIN32
    k_ArenaBlock *b = (k_ArenaBlock *)VirtualAlloc(NULL, mapped, MEM_RESERVE, PAGE_NOACCESS);
    if (!b) return false;
    if (!VirtualAlloc(b, page, MEM_COMMIT, PAGE_READWRITE)) { VirtualFree(b, 0, MEM_RELEASE); return false; }
#else
    k_ArenaBlock *b = (k_ArenaBlock *)mmap(NULL, mapped, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (b == MAP_FAILED) return false;
#endif
    k_ArenaS *s = k_arena_get(a);
    b->next = s->head;
    b->size = size;
    b->mapped = mapped;
    b->committed = page;
    b->page = page;
    b->used = 0;
    s->head = s->current = b;
    s->last = NULL;
    s->reserved += size;
    s->growths++;
    return true;
#else
    (void)a;
    return false;
#endif
}

// Only an empty 64-bit arena may opt in. Reserve the rounded list capacity
// without changing its visible length/capacity or committing unused pages.
static K_UNUSED void k_arena_fill_hint(k_Arena a, k_int count, size_t size) {
    const size_t max = 64u * 1024 * 1024;
    if (sizeof(void *) < 8 || !a || a->head || !size || (u64)count > max / size ||
        (size_t)count * size < 1024u * 1024) return;
    size_t bytes = (size_t)k_list_room(0, size, count) * size;
    if (bytes <= max) (void)k_arena_reserve_virtual(&a, (k_int)bytes, "list fill");
}

static K_UNUSED void k_arena_touch(k_ArenaBlock *b, size_t used) {
#ifdef _WIN32
    if (b->mapped && sizeof(*b) + used > b->committed) {
        size_t end = (sizeof(*b) + used + b->page - 1) / b->page * b->page;
        if (!VirtualAlloc((u8 *)b + b->committed, end - b->committed, MEM_COMMIT, PAGE_READWRITE))
            k_panic("arena", "could not commit virtual memory");
        b->committed = end;
    }
#else
    (void)b;
    (void)used;
#endif
}

static K_UNUSED void k_arena_trim(k_Arena a) {
    for (k_ArenaBlock *b = a ? a->head : NULL; b; b = b->next) {
        if (!b->mapped) continue;
        size_t keep = (sizeof(*b) + b->used + b->page - 1) / b->page * b->page;
#ifdef _WIN32
        if (keep < b->committed && VirtualFree((u8 *)b + keep, b->committed - keep, MEM_DECOMMIT))
            b->committed = keep;
#elif defined(K_ARENA_MMAP) && defined(MADV_DONTNEED)
        if (keep < b->mapped) (void)madvise((u8 *)b + keep, b->mapped - keep, MADV_DONTNEED);
#else
        (void)keep;
#endif
    }
}

static K_UNUSED void k_arena_reserve(k_Arena *a, k_int bytes, const char *where) {
    if (bytes < 0 || (uint64_t)bytes > SIZE_MAX - sizeof(k_ArenaBlock) - 16)
        k_panic(where, "reserve: неверный размер арены");
    if (!bytes || (*a && (uint64_t)bytes <= (*a)->reserved))
        return;
    k_ArenaS *s = k_arena_get(a);
    size_t size = (size_t)bytes - s->reserved;
    if (size < 64 * 1024)
        size = 64 * 1024;
    s->current = k_arena_add_block(s, size);
    s->last = NULL;
}

// n bytes (on 16), reusing reset blocks; grow by another block when none has room.
static K_UNUSED void *k_arena_alloc(k_ArenaS *s, size_t n) {
    if (n > SIZE_MAX - sizeof(k_ArenaBlock) - 16)
        k_panic("arena", "значение слишком велико");
    k_ArenaBlock *b = s->current ? s->current : s->head;
    uintptr_t at = 0;
    while (b) {
        at = ((uintptr_t)(K_ARENA_DATA(b) + b->used) + 15) & ~(uintptr_t)15;
        uintptr_t end = (uintptr_t)(K_ARENA_DATA(b) + b->size);
        if (at <= end && n <= (size_t)(end - at))
            break;
        b = b->next;
    }
    if (!b) {
        size_t size = s->head ? s->head->size * 2 : (size_t)64 * 1024;
        if (size > (size_t)64 << 20)
            size = (size_t)64 << 20;
        if (size < n + 16)
            size = n + 16;
        b = k_arena_add_block(s, size);
        at = ((uintptr_t)K_ARENA_DATA(b) + 15) & ~(uintptr_t)15;
    }
    s->current = b;
    b->used = (size_t)(at + n - (uintptr_t)K_ARENA_DATA(b));
    k_arena_touch(b, b->used);
    s->used += n;
    if (s->used > s->peak)
        s->peak = s->used;
    s->last = (void *)at;
    return (void *)at;
}

static K_UNUSED k_str k_arena_str(k_ArenaS *a, k_str s) {
    if (!s.len)
        return (k_str){0};
    if (s.len < 0 || !s.ptr)
        k_panic("arena", "invalid string view");
    u8 *data = (u8 *)k_arena_alloc(a, (size_t)s.len);
    memcpy(data, s.ptr, (size_t)s.len);
    return (k_str){data, s.len};
}

// A list's room in the arena: at least `need` (doubling), its `len` elements there. The
// arena's last thing grows where it lies when its block has room: no copy.
static K_UNUSED void *k_list_grow_in(void *data, k_int len, k_int *cap, size_t size, k_int need, k_ArenaS *in) {
    if (len < 0 || len > *cap || (len && !data))
        k_panic("list", "invalid list storage");
    k_int c = k_list_room(*cap, size, need);
    k_ArenaBlock *b = in->current;
    if (data && data == in->last && b && (size_t)c * size <= (uintptr_t)K_ARENA_DATA(b) + b->size - (uintptr_t)data) {
        size_t more = (size_t)(c - *cap) * size;
        b->used += more;
        k_arena_touch(b, b->used);
        in->used += more;
        if (in->used > in->peak)
            in->peak = in->used;
        *cap = c;
        return data;
    }
    void *p = k_arena_alloc(in, (size_t)c * size);
    if (len)
        memcpy(p, data, (size_t)len * size);
    *cap = c;
    return p;
}

#define K_LIST_STACK ((k_ArenaS *)(uintptr_t)1)
static K_UNUSED void *k_list_grow_storage(void *data, k_int len, k_int *cap, size_t size, k_int need, k_ArenaS **in) {
    if (!*in) return k_list_grow(data, cap, size, need);
    if (*in != K_LIST_STACK) return k_list_grow_in(data, len, cap, size, need, *in);
    void *heap = k_list_grow(NULL, cap, size, need);
    if (len) memcpy(heap, data, (size_t)len * size);
    *in = NULL;
    return heap;
}

// Eight control bytes per group, independent of entry layout and host endianness.
#define K_MAP_EMPTY 0x80
#define K_MAP_DELETED 0xfe
#define K_MAP_HIGH 0x8080808080808080ULL
typedef struct { u8 tags[8]; int32_t entries[8]; } k_MapGroup;
static K_UNUSED k_MapGroup *k_map_bucket(int32_t *slots, k_int index) { return (k_MapGroup *)slots + index / 8; }
static K_UNUSED void k_map_clear_groups(int32_t *slots, k_int n) {
    memset(slots, K_MAP_EMPTY, (size_t)(n / 8) * sizeof(k_MapGroup));
}
static K_UNUSED k_int k_map_group(u64 hash, k_int n) { return (k_int)(hash & (u64)(n - 1)) & ~(k_int)7; }
static K_UNUSED u64 k_map_load(const u8 *p) {
    u64 v;
#if (defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__) || defined(_WIN32)
    memcpy(&v, p, sizeof v);
#else
    v = 0;
    for (unsigned i = 0; i < 8; i++) v |= (u64)p[i] << (i * 8);
#endif
    return v;
}
static K_UNUSED u64 k_map_matches(u64 group, u8 tag) {
    const u64 low = 0x7f7f7f7f7f7f7f7fULL;
    u64 d = group ^ (0x0101010101010101ULL * tag);
    return ~(((d & low) + low) | d | low);
}
static K_UNUSED int k_map_lane(u64 hits) {
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__) && !defined(__XCC)
    return __builtin_ctzll(hits) / 8;
#else
    int at = 0;
    while (!(hits & 0x80)) { hits >>= 8; at++; }
    return at;
#endif
}
static K_UNUSED k_int k_map_linear_slot(const int32_t *slots, k_int n, u64 h, int32_t entry) {
    for (k_int i = (k_int)(h & (u64)(n - 1));; i = (i + 1) & (n - 1))
        if (slots[i] == entry) return i;
}
static K_UNUSED void k_map_linear_place(int32_t *slots, k_int n, k_int *deleted, u64 h, int32_t entry) {
    for (k_int i = (k_int)(h & (u64)(n - 1));; i = (i + 1) & (n - 1))
        if (slots[i] < 0) {
            if (slots[i] == -2) (*deleted)--;
            slots[i] = entry;
            return;
        }
}
static K_UNUSED int32_t *k_map_slots(k_int n, k_ArenaS *in, bool grouped) {
    if ((u64)n > SIZE_MAX / (sizeof(int32_t) + 1)) k_panic("memory", "map: slot storage does not fit");
    size_t bytes = (size_t)n * (sizeof(int32_t) + (grouped ? 1 : 0));
    int32_t *slots = (int32_t *)(in ? k_arena_alloc(in, bytes) : k_alloc(bytes));
    if (grouped) k_map_clear_groups(slots, n);
    else memset(slots, 0xff, bytes);
    return slots;
}
static K_UNUSED void *k_map_grow(void *data, k_int len, k_int *cap, size_t stride, k_int n, k_ArenaS *in) {
    return in ? k_list_grow_in(data, len, cap, stride, n, in) : k_list_grow(data, cap, stride, n);
}
static K_UNUSED void k_map_insert_slot(int32_t *slots, k_int n, k_int *deleted, u64 hash, int32_t entry) {
    for (k_int g = k_map_group(hash, n);; g = (g + 8) & (n - 1)) {
        k_MapGroup *bucket = k_map_bucket(slots, g);
        u64 free_lanes = k_map_load(bucket->tags) & K_MAP_HIGH;
        if (free_lanes) {
            int at = k_map_lane(free_lanes);
            if (bucket->tags[at] == K_MAP_DELETED) (*deleted)--;
            bucket->tags[at] = (u8)(hash >> 57);
            bucket->entries[at] = entry;
            return;
        }
    }
}
static K_UNUSED k_int k_map_entry_slot(int32_t *slots, k_int n, u64 hash, int32_t entry) {
    for (k_int g = k_map_group(hash, n);; g = (g + 8) & (n - 1)) {
        k_MapGroup *bucket = k_map_bucket(slots, g);
        u64 hits = k_map_matches(k_map_load(bucket->tags), (u8)(hash >> 57));
        while (hits) {
            int at = k_map_lane(hits);
            if (bucket->entries[at] == entry) return g + at;
            hits &= hits - 1;
        }
    }
}

// level.reset(): release values and retain every block for the next frame.
static K_UNUSED void k_arena_reset(k_Arena a) {
    if (!a)
        return;
    for (k_ArenaBlock *b = a->head; b; b = b->next)
        b->used = 0;
    a->current = a->head;
    a->used = 0;
    a->last = 0;
}

static K_UNUSED void k_Arena_drop(k_Arena *a) {
    if (!*a)
        return;
    k_ArenaBlock *b = (*a)->head;
    while (b) {
        k_ArenaBlock *next = b->next;
#ifdef _WIN32
        if (b->mapped) VirtualFree(b, 0, MEM_RELEASE); else
#elif defined(K_ARENA_MMAP)
        if (b->mapped) munmap(b, b->mapped); else
#endif
        free(b);
        b = next;
    }
    free(*a);
    *a = 0;
}

// (a copy of what holds one: an arena of its own, empty — what's in it is copied to the heap)
static K_UNUSED k_Arena k_Arena_clone(k_Arena a) {
    (void)a;
    return 0;
}

static K_UNUSED k_Arena k_Arena_take(k_Arena *a) {
    k_Arena r = *a;
    *a = 0;
    return r;
}

static K_UNUSED k_int k_arena_used(k_Arena a) {
    return a ? (k_int)a->used : 0;
}

static K_UNUSED k_int k_arena_metric(k_Arena a, int metric) {
    return !a ? 0 : (k_int)(metric == 0 ? a->reserved : metric == 1 ? a->peak
                                                                    : a->growths);
}

static K_NORETURN K_UNUSED void k_index_panic(const char *where, k_int i, k_int len) {
    char b[160];
    snprintf(b, sizeof b, "индекс %lld за пределами (длина %lld)", (long long)i, (long long)len);
    k_panic(where, b);
}

// Keep the original sign in the diagnostic, including for UINT64_MAX.
static K_NORETURN K_UNUSED void k_enum_panic(const char *where, int64_t v, int64_t n, const char *type, bool is_unsigned) {
    char number[24], b[200];
    if (is_unsigned)
        snprintf(number, sizeof number, "%llu", (unsigned long long)v);
    else
        snprintf(number, sizeof number, "%lld", (long long)v);
    if (n < 0)
        snprintf(b, sizeof b, "в %s нет значения с числом %s", type, number);
    else
        snprintf(b, sizeof b, "в %s нет значения %s: их %lld, от 0 до %lld", type, number, (long long)n, (long long)(n - 1));
    k_panic(where, b);
}

static inline K_UNUSED int64_t k_check_enum(int64_t v, int64_t n, const char *type, bool is_unsigned, const char *where) {
    if ((uint64_t)v >= (uint64_t)n)
        k_enum_panic(where, v, n, type, is_unsigned);
    return v;
}

// An array's index, checked.
static inline K_UNUSED int64_t k_check_index(int64_t i, int64_t n, const char *where) {
#if defined(__GNUC__) && !defined(__clang__) && !defined(__TINYC__) && !defined(__XCC)
    // Help GCC lay out the loop. An unlikely index still has to panic at its original location.
    if (__builtin_expect((uint64_t)i >= (uint64_t)n, 0))
#else
    if ((uint64_t)i >= (uint64_t)n)
#endif
        k_index_panic(where, i, n);
    return i;
}

// --- matrices mat3 mat4 (f32, by columns: m.x is the first column — as GL, bgfx, glm, Odin's
// matrix) and quat (x y z — the axis' part, w — the angle's) -----------------------------------

typedef struct k_mat2 {
    k_vec2 x, y;
} k_mat2;

typedef struct k_mat3 {
    k_vec3 x, y, z;
} k_mat3;

typedef struct k_mat4 {
    k_vec4 x, y, z, w;
} k_mat4;

typedef struct k_quat {
    f32 x, y, z, w;
} k_quat;

// (m * v: the columns, each times its axis of v; m * n: m times each column of n)
static inline K_UNUSED k_vec2 k_mat2_mulv(k_mat2 m, k_vec2 v) {
    return k_vec2_add(k_vec2_scale(m.x, v.x), k_vec2_scale(m.y, v.y));
}

static inline K_UNUSED k_mat2 k_mat2_mul(k_mat2 a, k_mat2 b) {
    return (k_mat2){k_mat2_mulv(a, b.x), k_mat2_mulv(a, b.y)};
}

static inline K_UNUSED k_mat2 k_mat2_add(k_mat2 a, k_mat2 b) {
    return (k_mat2){k_vec2_add(a.x, b.x), k_vec2_add(a.y, b.y)};
}

static inline K_UNUSED k_mat2 k_mat2_sub(k_mat2 a, k_mat2 b) {
    return (k_mat2){k_vec2_sub(a.x, b.x), k_vec2_sub(a.y, b.y)};
}

static inline K_UNUSED k_mat2 k_mat2_scale(k_mat2 a, f32 s) {
    return (k_mat2){k_vec2_scale(a.x, s), k_vec2_scale(a.y, s)};
}

static inline K_UNUSED k_mat2 k_mat2_divs(k_mat2 a, f32 s) {
    return (k_mat2){k_vec2_divs(a.x, s), k_vec2_divs(a.y, s)};
}

static inline K_UNUSED k_mat2 k_mat2_neg(k_mat2 a) {
    return (k_mat2){k_vec2_neg(a.x), k_vec2_neg(a.y)};
}

static inline K_UNUSED bool k_mat2_eq(k_mat2 a, k_mat2 b) {
    return k_vec2_eq(a.x, b.x) && k_vec2_eq(a.y, b.y);
}

static inline K_UNUSED k_vec3 k_mat3_mulv(k_mat3 m, k_vec3 v) {
    return k_vec3_add(k_vec3_add(k_vec3_scale(m.x, v.x), k_vec3_scale(m.y, v.y)), k_vec3_scale(m.z, v.z));
}

static inline K_UNUSED k_mat3 k_mat3_mul(k_mat3 a, k_mat3 b) {
    return (k_mat3){k_mat3_mulv(a, b.x), k_mat3_mulv(a, b.y), k_mat3_mulv(a, b.z)};
}

static inline K_UNUSED k_mat3 k_mat3_add(k_mat3 a, k_mat3 b) {
    return (k_mat3){k_vec3_add(a.x, b.x), k_vec3_add(a.y, b.y), k_vec3_add(a.z, b.z)};
}

static inline K_UNUSED k_mat3 k_mat3_sub(k_mat3 a, k_mat3 b) {
    return (k_mat3){k_vec3_sub(a.x, b.x), k_vec3_sub(a.y, b.y), k_vec3_sub(a.z, b.z)};
}

static inline K_UNUSED k_mat3 k_mat3_scale(k_mat3 a, f32 s) {
    return (k_mat3){k_vec3_scale(a.x, s), k_vec3_scale(a.y, s), k_vec3_scale(a.z, s)};
}

static inline K_UNUSED k_mat3 k_mat3_divs(k_mat3 a, f32 s) {
    return (k_mat3){k_vec3_divs(a.x, s), k_vec3_divs(a.y, s), k_vec3_divs(a.z, s)};
}

static inline K_UNUSED k_mat3 k_mat3_neg(k_mat3 a) {
    return (k_mat3){k_vec3_neg(a.x), k_vec3_neg(a.y), k_vec3_neg(a.z)};
}

static inline K_UNUSED bool k_mat3_eq(k_mat3 a, k_mat3 b) {
    return k_vec3_eq(a.x, b.x) && k_vec3_eq(a.y, b.y) && k_vec3_eq(a.z, b.z);
}

static inline K_UNUSED k_vec4 k_mat4_mulv(k_mat4 m, k_vec4 v) {
#if defined(__clang__) && (defined(__x86_64__) || defined(__aarch64__))
    /* Keep the four components of one result in a vector register. */
#pragma clang fp contract(off)
    typedef f32 k_Mat4Lanes __attribute__((vector_size(16)));
    k_Mat4Lanes x, y, z, w;
    memcpy(&x, &m.x, sizeof x);
    memcpy(&y, &m.y, sizeof y);
    memcpy(&z, &m.z, sizeof z);
    memcpy(&w, &m.w, sizeof w);
    k_Mat4Lanes lanes = (x * v.x + y * v.y) + (z * v.z + w * v.w);
    k_vec4 result;
    memcpy(&result, &lanes, sizeof result);
    return result;
#else
    return k_vec4_add(k_vec4_add(k_vec4_scale(m.x, v.x), k_vec4_scale(m.y, v.y)), k_vec4_add(k_vec4_scale(m.z, v.z), k_vec4_scale(m.w, v.w)));
#endif
}

/* Process only whole register tiles. The caller runs the ordinary loop
 * on any remainder. Never replace repeated products with a matrix power:
 * intermediate f32 rounding, including the pairwise sums, is observable. */
static inline K_UNUSED k_int k_mat4_tile(k_vec4 *p, k_int n, k_mat4 m, k_int first, k_int end) {
#if defined(__clang__)
#pragma clang fp contract(off)
#endif
    k_int i = 0;
    if ((u64)end - (u64)first < 4) return 0;
#if defined(__clang__) && defined(__aarch64__)
    /* A compile-time matrix can share coefficients between rows. Transpose
     * four independent vectors once, then keep each component column in a
     * register. A dynamic matrix retains the packed-column kernel below;
     * broadcasting sixteen unknown coefficients can exhaust NEON registers. */
    if (__builtin_constant_p(m.x.x) && __builtin_constant_p(m.x.y) &&
        __builtin_constant_p(m.x.z) && __builtin_constant_p(m.x.w) &&
        __builtin_constant_p(m.y.x) && __builtin_constant_p(m.y.y) &&
        __builtin_constant_p(m.y.z) && __builtin_constant_p(m.y.w) &&
        __builtin_constant_p(m.z.x) && __builtin_constant_p(m.z.y) &&
        __builtin_constant_p(m.z.z) && __builtin_constant_p(m.z.w) &&
        __builtin_constant_p(m.w.x) && __builtin_constant_p(m.w.y) &&
        __builtin_constant_p(m.w.z) && __builtin_constant_p(m.w.w)) {
        typedef f32 Lanes __attribute__((vector_size(16)));
        for (; n - i >= 4; i += 4) {
            k_vec4 v[4];
            memcpy(v, p + i, sizeof v);
            Lanes x = {v[0].x, v[1].x, v[2].x, v[3].x};
            Lanes y = {v[0].y, v[1].y, v[2].y, v[3].y};
            Lanes z = {v[0].z, v[1].z, v[2].z, v[3].z};
            Lanes w = {v[0].w, v[1].w, v[2].w, v[3].w};
            for (k_int r = first; r < end; r++) {
                Lanes a = x, b = y, c = z, d = w;
                x = (m.x.x * a + m.y.x * b) + (m.z.x * c + m.w.x * d);
                y = (m.x.y * a + m.y.y * b) + (m.z.y * c + m.w.y * d);
                z = (m.x.z * a + m.y.z * b) + (m.z.z * c + m.w.z * d);
                w = (m.x.w * a + m.y.w * b) + (m.z.w * c + m.w.w * d);
            }
#pragma clang loop unroll(full)
            for (int j = 0; j < 4; j++) v[j] = (k_vec4){x[j], y[j], z[j], w[j]};
            memcpy(p + i, v, sizeof v);
        }
        return i;
    }
    /* NEON can multiply every column by one lane of the input vector.
     * Interleave four independent transforms to cover their latency. */
    for (; n - i >= 4; i += 4) {
        k_vec4 v[4];
        memcpy(v, p + i, sizeof v);
        for (k_int r = first; r < end; r++) {
#pragma clang loop unroll(full)
            for (int j = 0; j < 4; j++) v[j] = k_mat4_mulv(m, v[j]);
        }
        memcpy(p + i, v, sizeof v);
    }
#elif defined(__clang__) && defined(__AVX__)
    /* Transpose once per tile so all eight lanes do useful work. */
    typedef f32 Lanes __attribute__((vector_size(32)));
    for (; n - i >= 8; i += 8) {
        Lanes x = {0}, y = {0}, z = {0}, w = {0};
#pragma clang loop unroll(full)
        for (int j = 0; j < 8; j++) {
            k_vec4 v = p[i + j];
            x[j] = v.x; y[j] = v.y; z[j] = v.z; w[j] = v.w;
        }
        for (k_int r = first; r < end; r++) {
            Lanes a = x, b = y, c = z, d = w;
            x = (m.x.x * a + m.y.x * b) + (m.z.x * c + m.w.x * d);
            y = (m.x.y * a + m.y.y * b) + (m.z.y * c + m.w.y * d);
            z = (m.x.z * a + m.y.z * b) + (m.z.z * c + m.w.z * d);
            w = (m.x.w * a + m.y.w * b) + (m.z.w * c + m.w.w * d);
        }
#pragma clang loop unroll(full)
        for (int j = 0; j < 8; j++) p[i + j] = (k_vec4){x[j], y[j], z[j], w[j]};
    }
#else
    (void)p; (void)n; (void)m;
#endif
    return i;
}

static inline K_UNUSED k_mat4 k_mat4_mul(k_mat4 a, k_mat4 b) {
    return (k_mat4){k_mat4_mulv(a, b.x), k_mat4_mulv(a, b.y), k_mat4_mulv(a, b.z), k_mat4_mulv(a, b.w)};
}

static inline K_UNUSED k_mat4 k_mat4_add(k_mat4 a, k_mat4 b) {
    return (k_mat4){k_vec4_add(a.x, b.x), k_vec4_add(a.y, b.y), k_vec4_add(a.z, b.z), k_vec4_add(a.w, b.w)};
}

static inline K_UNUSED k_mat4 k_mat4_sub(k_mat4 a, k_mat4 b) {
    return (k_mat4){k_vec4_sub(a.x, b.x), k_vec4_sub(a.y, b.y), k_vec4_sub(a.z, b.z), k_vec4_sub(a.w, b.w)};
}

static inline K_UNUSED k_mat4 k_mat4_scale(k_mat4 a, f32 s) {
    return (k_mat4){k_vec4_scale(a.x, s), k_vec4_scale(a.y, s), k_vec4_scale(a.z, s), k_vec4_scale(a.w, s)};
}

static inline K_UNUSED k_mat4 k_mat4_divs(k_mat4 a, f32 s) {
    return (k_mat4){k_vec4_divs(a.x, s), k_vec4_divs(a.y, s), k_vec4_divs(a.z, s), k_vec4_divs(a.w, s)};
}

static inline K_UNUSED k_mat4 k_mat4_neg(k_mat4 a) {
    return (k_mat4){k_vec4_neg(a.x), k_vec4_neg(a.y), k_vec4_neg(a.z), k_vec4_neg(a.w)};
}

static inline K_UNUSED bool k_mat4_eq(k_mat4 a, k_mat4 b) {
    return k_vec4_eq(a.x, b.x) && k_vec4_eq(a.y, b.y) && k_vec4_eq(a.z, b.z) && k_vec4_eq(a.w, b.w);
}

// (q * r: r's turn, then q's; q * v: v turned)
static inline K_UNUSED k_quat k_quat_mul(k_quat a, k_quat b) {
    return (k_quat){a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
                    a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}

static inline K_UNUSED k_vec3 k_quat_mulv(k_quat q, k_vec3 v) {
    // (v + w·t + u × t, t = 2 (u × v), u — q's axis part)
    k_vec3 t = {2 * (q.y * v.z - q.z * v.y), 2 * (q.z * v.x - q.x * v.z), 2 * (q.x * v.y - q.y * v.x)};
    return (k_vec3){v.x + q.w * t.x + (q.y * t.z - q.z * t.y), v.y + q.w * t.y + (q.z * t.x - q.x * t.z), v.z + q.w * t.z + (q.x * t.y - q.y * t.x)};
}

static inline K_UNUSED k_quat k_quat_add(k_quat a, k_quat b) {
    return (k_quat){a.x + b.x, a.y + b.y, a.z + b.z, a.w + b.w};
}

static inline K_UNUSED k_quat k_quat_sub(k_quat a, k_quat b) {
    return (k_quat){a.x - b.x, a.y - b.y, a.z - b.z, a.w - b.w};
}

static inline K_UNUSED k_quat k_quat_scale(k_quat a, f32 s) {
    return (k_quat){a.x * s, a.y * s, a.z * s, a.w * s};
}

static inline K_UNUSED k_quat k_quat_divs(k_quat a, f32 s) {
    return (k_quat){a.x / s, a.y / s, a.z / s, a.w / s};
}

static inline K_UNUSED k_quat k_quat_neg(k_quat a) {
    return (k_quat){-a.x, -a.y, -a.z, -a.w};
}

static inline K_UNUSED bool k_quat_eq(k_quat a, k_quat b) {
    return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;
}

// m[i] — its column, v[i] — its axis (checked: i < n). The place (m[1].y = 2, v[0] += 1) or the
// value (of one that isn't a place: f()[0]).
#define K_AXES2(T, E)                                                    \
    static inline K_UNUSED E *T##_at(T *p, k_int i, const char *where) { \
        return k_check_index(i, 2, where) == 0 ? &p->x : &p->y;          \
    }                                                                    \
    static inline K_UNUSED E T##_get(T v, k_int i, const char *where) {  \
        return *T##_at(&v, i, where);                                    \
    }
#define K_AXES3(T, E)                                                    \
    static inline K_UNUSED E *T##_at(T *p, k_int i, const char *where) { \
        switch (k_check_index(i, 3, where)) {                            \
        case 0:                                                          \
            return &p->x;                                                \
        case 1:                                                          \
            return &p->y;                                                \
        default:                                                         \
            return &p->z;                                                \
        }                                                                \
    }                                                                    \
    static inline K_UNUSED E T##_get(T v, k_int i, const char *where) {  \
        return *T##_at(&v, i, where);                                    \
    }
#define K_AXES4(T, E)                                                    \
    static inline K_UNUSED E *T##_at(T *p, k_int i, const char *where) { \
        switch (k_check_index(i, 4, where)) {                            \
        case 0:                                                          \
            return &p->x;                                                \
        case 1:                                                          \
            return &p->y;                                                \
        case 2:                                                          \
            return &p->z;                                                \
        default:                                                         \
            return &p->w;                                                \
        }                                                                \
    }                                                                    \
    static inline K_UNUSED E T##_get(T v, k_int i, const char *where) {  \
        return *T##_at(&v, i, where);                                    \
    }
K_AXES2(k_vec2, f32)
K_AXES3(k_vec3, f32)
K_AXES4(k_vec4, f32)
K_AXES2(k_mat2, k_vec2)
K_AXES2(k_ivec2, i32)
K_AXES3(k_ivec3, i32)
K_AXES4(k_ivec4, i32)
K_AXES3(k_mat3, k_vec3)
K_AXES4(k_mat4, k_vec4)

// (printed as written: its columns — mat3{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}})
static K_UNUSED void k_text_ivec_axes(k_Text *t, const i32 *v, int n) {
    k_text_put(t, "(", 1);
    for (int i = 0; i < n; i++) {
        if (i > 0)
            k_text_put(t, ", ", 2);
        char b[16];
        int m = snprintf(b, sizeof b, "%d", (int)v[i]);
        k_text_put(t, b, (size_t)m);
    }
    k_text_put(t, ")", 1);
}

static inline K_UNUSED void k_text_ivec2(k_Text *t, k_ivec2 v) {
    k_text_ivec_axes(t, &v.x, 2);
}

static inline K_UNUSED void k_text_ivec3(k_Text *t, k_ivec3 v) {
    k_text_ivec_axes(t, &v.x, 3);
}

static inline K_UNUSED void k_text_ivec4(k_Text *t, k_ivec4 v) {
    k_text_ivec_axes(t, &v.x, 4);
}

static K_UNUSED void k_text_mat2(k_Text *t, k_mat2 m) {
    k_text_put(t, "(", 1);
    k_text_vec2(t, m.x);
    k_text_put(t, ", ", 2);
    k_text_vec2(t, m.y);
    k_text_put(t, ")", 1);
}

static K_UNUSED void k_text_mat3(k_Text *t, k_mat3 m) {
    k_text_put(t, "(", 1);
    k_text_vec3(t, m.x);
    k_text_put(t, ", ", 2);
    k_text_vec3(t, m.y);
    k_text_put(t, ", ", 2);
    k_text_vec3(t, m.z);
    k_text_put(t, ")", 1);
}

static K_UNUSED void k_text_mat4(k_Text *t, k_mat4 m) {
    k_text_put(t, "(", 1);
    k_text_vec4(t, m.x);
    k_text_put(t, ", ", 2);
    k_text_vec4(t, m.y);
    k_text_put(t, ", ", 2);
    k_text_vec4(t, m.z);
    k_text_put(t, ", ", 2);
    k_text_vec4(t, m.w);
    k_text_put(t, ")", 1);
}

static inline K_UNUSED void k_text_quat(k_Text *t, k_quat q) {
    f32 a[4] = {q.x, q.y, q.z, q.w};
    k_text_vec_axes(t, a, 4);
}

// --- integer division ------------------------------------------------------------

// What C leaves undefined, made defined: / 0 and % 0 panic, MIN / -1 wraps
// (and MIN % -1 is 0). (Shifts the compiler writes itself: the count masked
// to the width, the left one through unsigned.)
static inline K_UNUSED int64_t k_sdiv(int64_t a, int64_t b, const char *where) {
    if (b == 0)
        k_panic(where, "деление на ноль");
    if (b == -1)
        return (int64_t)(0 - (uint64_t)a);
    return a / b;
}

static inline K_UNUSED int64_t k_sdiv_checked(int64_t a, int64_t b, int bits, const char *where) {
    int64_t min = -(int64_t)((((uint64_t)1) << (bits - 1)) - 1) - 1;
    if (a == min && b == -1)
        k_panic(where, "переполнение при делении MIN / -1");
    return k_sdiv(a, b, where);
}

static inline K_UNUSED int64_t k_shift_count(int64_t n, int bits, const char *where) {
    if (n < 0 || n >= bits)
        k_panic(where, "сдвиг: число разрядов вне диапазона");
    return n;
}

static inline K_UNUSED int64_t k_smod(int64_t a, int64_t b, const char *where) {
    if (b == 0)
        k_panic(where, "деление на ноль (остаток)");
    if (b == -1)
        return 0;
    return a % b;
}

static inline K_UNUSED uint64_t k_udiv(uint64_t a, uint64_t b, const char *where) {
    if (b == 0)
        k_panic(where, "деление на ноль");
    return a / b;
}

static inline K_UNUSED uint64_t k_umod(uint64_t a, uint64_t b, const char *where) {
    if (b == 0)
        k_panic(where, "деление на ноль (остаток)");
    return a % b;
}

/* GCC/Clang can lift the reciprocal out of a loop without moving a panic
 * ahead of a zero-trip loop or of side effects. Let them handle constants.
 * Write 2^64 = m*d + r with 1 <= r <= d. For d <= 2^32 we have
 * 0 < (x+1)*r/2^64 <= 1, so the high half of (x+1)*m is floor(x/d).
 * For d > 2^32 both quotients are zero. No rounding or d == 1 exception. */
static inline K_UNUSED u64 k_loop_div32(u32 x, u64 d, bool rem, const char *where) {
#if defined(__SIZEOF_INT128__) && __SIZEOF_POINTER__ == 8 && !defined(__TINYC__) && (defined(__GNUC__) || defined(__clang__))
    if (d && !__builtin_constant_p(d)) {
        u64 m = UINT64_MAX / d;
        u64 q = (u64)(((unsigned __int128)((u64)x + 1) * m) >> 64);
        return rem ? x - q * d : q;
    }
#endif
    return rem ? k_umod(x, d, where) : k_udiv(x, d, where);
}

// --- overflow (kontur run, test, --debug, --asan: signed + - * checked) ------------------
// A signed integer past its range: a panic with what was computed. (Unsigned ones wrap: their
// arithmetic is modulo 2^N — hashes, random numbers.) Release builds: wrapping, unchecked.

static K_NORETURN K_UNUSED void k_overflow_panic(const char *where, const char *op, int64_t a, int64_t b, int bits) {
    char m[160];
    if (op[0] == 'n')
        snprintf(m, sizeof m, "переполнение: -(%lld) не помещается в i%d", (long long)a, bits);
    else
        snprintf(m, sizeof m, "переполнение: %lld %s %lld не помещается в i%d", (long long)a, op, (long long)b, bits);
    k_panic(where, m);
}

// (narrower than 64 bits: in 64, then the range)
#define K_CHECKED_NARROW(T, BITS, LO, HI)                         \
    static inline K_UNUSED T k_add_##T(T a, T b, const char *w) { \
        int64_t r = (int64_t)a + b;                               \
        if (r < LO || r > HI)                                     \
            k_overflow_panic(w, "+", a, b, BITS);                 \
        return (T)r;                                              \
    }                                                             \
    static inline K_UNUSED T k_sub_##T(T a, T b, const char *w) { \
        int64_t r = (int64_t)a - b;                               \
        if (r < LO || r > HI)                                     \
            k_overflow_panic(w, "-", a, b, BITS);                 \
        return (T)r;                                              \
    }                                                             \
    static inline K_UNUSED T k_mul_##T(T a, T b, const char *w) { \
        int64_t r = (int64_t)a * b;                               \
        if (r < LO || r > HI)                                     \
            k_overflow_panic(w, "*", a, b, BITS);                 \
        return (T)r;                                              \
    }                                                             \
    static inline K_UNUSED T k_neg_##T(T a, const char *w) {      \
        if (a == LO)                                              \
            k_overflow_panic(w, "neg", a, 0, BITS);               \
        return (T) - a;                                           \
    }
K_CHECKED_NARROW(i8, 8, INT8_MIN, INT8_MAX)
K_CHECKED_NARROW(i16, 16, INT16_MIN, INT16_MAX)
K_CHECKED_NARROW(i32, 32, INT32_MIN, INT32_MAX)

static inline K_UNUSED i64 k_add_i64(i64 a, i64 b, const char *w) {
    if ((b > 0 && a > INT64_MAX - b) || (b < 0 && a < INT64_MIN - b))
        k_overflow_panic(w, "+", a, b, 64);
    return a + b;
}

static inline K_UNUSED i64 k_sub_i64(i64 a, i64 b, const char *w) {
    if ((b < 0 && a > INT64_MAX + b) || (b > 0 && a < INT64_MIN + b))
        k_overflow_panic(w, "-", a, b, 64);
    return a - b;
}

static inline K_UNUSED i64 k_mul_i64(i64 a, i64 b, const char *w) {
    bool bad;
    if (a > 0)
        bad = b > 0 ? a > INT64_MAX / b : b < INT64_MIN / a;
    else
        bad = b > 0 ? a < INT64_MIN / b : (a != 0 && b < INT64_MAX / a);
    if (bad)
        k_overflow_panic(w, "*", a, b, 64);
    return a * b;
}

static inline K_UNUSED i64 k_neg_i64(i64 a, const char *w) {
    if (a == INT64_MIN)
        k_overflow_panic(w, "neg", a, 0, 64);
    return -a;
}

// u8(x) and the like in a build with checks: x must fit (x as u8 — by the circle, on purpose)
static K_NORETURN K_UNUSED void k_fit_panic(uint64_t x, bool unsigned_value, const char *to, const char *where) {
    char m[160];
    if (unsigned_value)
        snprintf(m, sizeof m, "%llu не помещается в %s (по кругу, нарочно, — x as %s)", (unsigned long long)x, to, to);
    else
        snprintf(m, sizeof m, "%lld не помещается в %s (по кругу, нарочно, — x as %s)", (long long)(int64_t)x, to, to);
    k_panic(where, m);
}

static K_UNUSED int64_t k_fit_s(int64_t x, int64_t lo, int64_t hi, const char *to, const char *where) {
    if (x < lo || x > hi)
        k_fit_panic((uint64_t)x, false, to, where);
    return x;
}

static K_UNUSED uint64_t k_fit_u(uint64_t x, uint64_t hi, const char *to, const char *where) {
    if (x > hi)
        k_fit_panic(x, true, to, where);
    return x;
}

// A fraction into an integer: as close as it fits (past the range: its end; NaN: 0) — C's own
// conversion there is undefined.
static inline K_UNUSED int64_t k_f2i(double x, int64_t lo, int64_t hi) {
    if (x != x)
        return 0;
    if (x <= (double)lo)
        return lo;
    if (x >= (double)hi)
        return hi;
    return (int64_t)x;
}

static inline K_UNUSED uint64_t k_f2u(double x, uint64_t hi) {
    if (x != x || x <= 0)
        return 0;
    if (x >= (double)hi)
        return hi;
    return (uint64_t)x;
}

// --- a crash (a stack overflow: endless recursion): said so, the output kept ---------------
// (not under the sanitizers: they say it themselves, better)
#if defined(__SANITIZE_ADDRESS__) || defined(__SANITIZE_THREAD__)
#define K_NO_CRASH_HANDLER 1
#endif
#if defined(__has_feature)
#if __has_feature(address_sanitizer) || __has_feature(thread_sanitizer)
#define K_NO_CRASH_HANDLER 1
#endif
#endif
#if !defined(_WIN32) && !defined(__EMSCRIPTEN__) && !defined(__wasm) && !defined(K_NO_CRASH_HANDLER)
#include <signal.h>
#include <unistd.h>

static void k_crash(int sig) {
    (void)sig;
    fflush(stdout);
    static const char m[] = "panic: переполнение стека (бесконечная рекурсия?) или обращение к чужой памяти\n";
    ssize_t r = write(2, m, sizeof m - 1);
    (void)r;
    k_trace();
    _exit(134);
}
#ifdef K_THREADS
// (a thread's ends: its handler's stack off and let go — 64 KB a thread no more kept forever)
static pthread_key_t k_crash_key;
static pthread_once_t k_crash_once = PTHREAD_ONCE_INIT;

static void k_crash_free(void *sp) {
    stack_t off;
    memset(&off, 0, sizeof off);
    off.ss_flags = SS_DISABLE;
    sigaltstack(&off, 0);
    free(sp);
}

static void k_crash_key_make(void) {
    pthread_key_create(&k_crash_key, k_crash_free);
}
#endif
// (each thread: a stack of its own for the handler, the overflowing one being full)
static K_UNUSED void k_crash_stack(void) {
    stack_t ss;
    ss.ss_size = 65536;
    ss.ss_sp = malloc(ss.ss_size);
    ss.ss_flags = 0;
    if (!ss.ss_sp)
        return;
    sigaltstack(&ss, 0);
#ifdef K_THREADS
    pthread_once(&k_crash_once, k_crash_key_make);
    pthread_setspecific(k_crash_key, ss.ss_sp);
#endif
}

static K_UNUSED void k_crash_init(void) {
    k_crash_stack();
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = k_crash;
    sa.sa_flags = SA_ONSTACK;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGSEGV, &sa, 0);
    sigaction(SIGBUS, &sa, 0);
}
#elif defined(_WIN32)
static K_UNUSED void k_crash_stack(void) {
}

// (Windows: the console shows the UTF-8 written to it, and \n goes out as it is — not as \r\n —
// the same bytes as everywhere else)
static K_UNUSED void k_crash_init(void) {
    SetConsoleOutputCP(CP_UTF8);
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
}
#else
static K_UNUSED void k_crash_stack(void) {
}

static K_UNUSED void k_crash_init(void) {
}
#endif

// --- threads ------------------------------------------------------------------------

#ifdef K_THREADS
#if defined(__linux__)
#include <sys/syscall.h>
#endif
// thread.cpus(): how many the machine runs at once.
#if defined(_WIN32)
#include <windows.h>
#endif
static K_UNUSED k_int k_cpus(void) {
    static k_int n_; // (asked once: the system reads a file for it; two at once — the same answer)
#ifdef __TINYC__
    k_int n = n_;
#else
    k_int n = __atomic_load_n(&n_, __ATOMIC_RELAXED);
#endif
    if (!n) {
#if defined(_WIN32)
        SYSTEM_INFO si;
        GetSystemInfo(&si);
        long c = (long)si.dwNumberOfProcessors;
#else
        long c = sysconf(_SC_NPROCESSORS_ONLN);
#endif
#if defined(__linux__)
        // (those this program may run on — taskset, a container's cpuset: fewer, maybe)
        unsigned long mask[16] = {0};
        long got = syscall(SYS_sched_getaffinity, 0, sizeof mask, mask);
        if (got > 0) {
            long k = 0;
            for (long i = 0; i < got / (long)sizeof mask[0]; i++)
                for (unsigned long b = mask[i]; b; b &= b - 1)
                    k++;
            if (k > 0 && k < c)
                c = k;
        }
#endif
        n = c > 0 ? (k_int)c : 1;
#ifdef __TINYC__
        n_ = n;
#else
        __atomic_store_n(&n_, n, __ATOMIC_RELAXED);
#endif
    }
    return n;
}

// (a thread whose short sleeps are short: the system may put off waking it — timer slack: 50 µs
// usually, on a phone up to milliseconds; k_nap's 3 µs became that — a task thread "looking for
// work" asleep that long, and no one woken meanwhile: one core did all, slowly. Set to Linux's
// usual 50 µs, not less: naps really 3 µs long — a spinning core, taken from the others)
#if defined(__linux__)
#include <sys/prctl.h>
#endif
static K_UNUSED void k_thread_precise(void) {
#if defined(__linux__) && defined(PR_SET_TIMERSLACK)
    prctl(PR_SET_TIMERSLACK, 50000UL, 0UL, 0UL, 0UL);
#endif
}

// (its own threads named: a profiler, top -H, Kontur Lab show which did what — k-task, k-net ...)
#if defined(__linux__) && !defined(__TINYC__) && !defined(_GNU_SOURCE)
int pthread_setname_np(pthread_t thread, const char *name); // (glibc's — without _GNU_SOURCE, unsaid)
#endif
static K_UNUSED void k_thread_name(const char *name) {
#if defined(__linux__) && !defined(__TINYC__)
    pthread_setname_np(pthread_self(), name);
#elif defined(__APPLE__)
    pthread_setname_np(name);
#else
    (void)name;
#endif
}

typedef pthread_t k_thread_id;

static K_UNUSED void k_thread_start(k_thread_id *th, void *(*fn)(void *), void *arg) {
    if (pthread_create(th, 0, fn, arg) != 0)
        k_panic("thread", "поток не запустился");
}

static K_UNUSED void k_thread_join(k_thread_id th) {
    pthread_join(th, 0);
}

#define K_PAR_IN (k_tls()->par)
#ifdef __TINYC__
static pthread_mutex_t k_atom_mu = PTHREAD_MUTEX_INITIALIZER;
#endif

#ifdef K_TASKS
// Tasks (task f(x)): a few threads (one a core) run them. A task that waits on a channel is put
// aside, and its thread runs another; whoever sends puts it back — next on its own thread (Go's
// run-next). An idle thread takes from a busy one's queue, so a task may go on on another thread
// after it waited; its temp memory is its own and goes with it (what C keeps a thread doesn't:
// k_tls()). Their stacks: a few, shared (k_Stack) — a waiting task keeps only what it used.

#if defined(__SANITIZE_ADDRESS__)
#define K_ASAN_FIBER 1
#elif defined(__has_feature)
#if __has_feature(address_sanitizer)
#define K_ASAN_FIBER 1
#endif
#endif
#if defined(__SANITIZE_THREAD__)
#define K_TSAN_FIBER 1
#elif defined(__has_feature)
#if __has_feature(thread_sanitizer)
#define K_TSAN_FIBER 1
#endif
#endif
#ifdef K_ASAN_FIBER
// (the sanitizer told when the stack changes: else it takes the task's for a broken one)
void __sanitizer_start_switch_fiber(void **fake_stack_save, const void *bottom, size_t size);
void __sanitizer_finish_switch_fiber(void *fake_stack_save, const void **bottom_old, size_t *size_old);
#endif
#ifdef K_TSAN_FIBER
void *__tsan_get_current_fiber(void);
void *__tsan_create_fiber(unsigned flags);
void __tsan_destroy_fiber(void *fiber);
void __tsan_switch_to_fiber(void *fiber, unsigned flags);
#endif

#if defined(_WIN32)
// (Windows: its fibers)
#include <windows.h>

typedef struct {
    void *fiber;
} k_Ctx;
#elif (defined(__x86_64__) || defined(__aarch64__)) && !defined(K_UCONTEXT) && !defined(__TINYC__)
#define K_CTX_ASM 1
#include <sys/mman.h>

typedef struct {
    void *sp;
} k_Ctx;
#else
#include <sys/mman.h>
#include <ucontext.h>

typedef struct {
    ucontext_t uc;
} k_Ctx;
#endif

// The tasks' blocks — a task, its frame, its stack's copy, a wait of it — by size (64, 128 ...
// 2048 bytes; bigger: malloc's). Each thread keeps some of each size, so taking and letting go
// is a list's push and pop: a task started by main ends on a task thread, and malloc's own would
// take a lock of main's there every time. Too many kept: half to the common lists, in one batch.
// None anywhere: a slab of them from malloc, cut up here (one malloc for many — Android's keeps
// each size in a region of its own, a million tasks overflow it, and then each block takes pages
// of its own: four times the memory). They're kept, not given back.
// (With AddressSanitizer: malloc's — it sees a block used after it was let go.)
#define K_POOL_KEEP 64
#define K_POOL_SLAB (64 * 1024)

typedef struct k_PoolFree {
    struct k_PoolFree *next, *batch;
} k_PoolFree;

static struct {
    pthread_mutex_t mu;
    k_PoolFree *batches[K_POOL_SIZES];
} k_pool = {PTHREAD_MUTEX_INITIALIZER, {0}};

// (what a block for n really holds)
static size_t k_pool_size(size_t n) {
    return n <= K_POOL_MAX ? (n + K_POOL_STEP - 1) / K_POOL_STEP * K_POOL_STEP : n;
}

#ifndef K_ASAN_FIBER
// (none of size class c kept anywhere) a slab cut into batches of K_POOL_KEEP / 2: the first for
// the one asking, the rest to the common lists
static k_PoolFree *k_pool_carve(int c) {
    size_t size = (size_t)(c + 1) * K_POOL_STEP;
    int per = K_POOL_KEEP / 2, n = (int)(K_POOL_SLAB / size) / per * per;
    if (n < per)
        n = per;
    u8 *slab = (u8 *)k_alloc(size * (size_t)n);
    k_PoolFree *first = 0, *last = 0;
    for (int i = n - per; i >= 0; i -= per) {
        k_PoolFree *head = 0;
        for (int j = per - 1; j >= 0; j--) {
            k_PoolFree *f = (k_PoolFree *)(slab + size * (size_t)(i + j));
            f->next = head;
            head = f;
        }
        head->batch = first;
        first = head;
        if (!last)
            last = head;
    }
    if (first != last) {
        pthread_mutex_lock(&k_pool.mu);
        last->batch = k_pool.batches[c];
        k_pool.batches[c] = first->batch;
        pthread_mutex_unlock(&k_pool.mu);
    }
    return first;
}
#endif

static void *k_pool_get(size_t n) {
#ifndef K_ASAN_FIBER
    if (n && n <= K_POOL_MAX) {
        int c = (int)((n + K_POOL_STEP - 1) / K_POOL_STEP) - 1;
        k_Tls *tl = k_tls();
        k_PoolFree *b = (k_PoolFree *)tl->pool[c];
        if (!b) {
            pthread_mutex_lock(&k_pool.mu);
            b = k_pool.batches[c];
            if (b)
                k_pool.batches[c] = b->batch;
            pthread_mutex_unlock(&k_pool.mu);
            if (!b)
                b = k_pool_carve(c);
            // (how many: a batch is K_POOL_KEEP / 2, unless a thread's leftovers — k_pool_flush)
            int got = 0;
            for (k_PoolFree *f = b; f; f = f->next)
                got++;
            tl->npool[c] = got;
        }
        tl->pool[c] = b->next;
        tl->npool[c]--;
        return b;
    }
#endif
    return k_alloc(n);
}

static void k_pool_put(void *p, size_t n) {
#ifndef K_ASAN_FIBER
    if (p && n && n <= K_POOL_MAX) {
        int c = (int)((n + K_POOL_STEP - 1) / K_POOL_STEP) - 1;
        k_Tls *tl = k_tls();
        k_PoolFree *b = (k_PoolFree *)p;
        b->next = (k_PoolFree *)tl->pool[c];
        tl->pool[c] = b;
        if (++tl->npool[c] >= K_POOL_KEEP) {
            k_PoolFree *last = b;
            for (int i = 1; i < K_POOL_KEEP / 2; i++)
                last = last->next;
            tl->pool[c] = last->next;
            last->next = 0;
            tl->npool[c] -= K_POOL_KEEP / 2;
            pthread_mutex_lock(&k_pool.mu);
            b->batch = k_pool.batches[c];
            k_pool.batches[c] = b;
            pthread_mutex_unlock(&k_pool.mu);
        }
        return;
    }
#endif
    (void)n;
    free(p);
}

// (a thread at its end) what it kept, to the common lists
static K_UNUSED void k_pool_flush(void) {
#ifndef K_ASAN_FIBER
    k_Tls *tl = k_tls();
    for (int c = 0; c < K_POOL_SIZES; c++) {
        // (parts of slabs: not malloc's to free — one batch, of however many)
        k_PoolFree *b = (k_PoolFree *)tl->pool[c];
        if (b) {
            pthread_mutex_lock(&k_pool.mu);
            b->batch = k_pool.batches[c];
            k_pool.batches[c] = b;
            pthread_mutex_unlock(&k_pool.mu);
        }
        tl->pool[c] = 0;
        tl->npool[c] = 0;
    }
#endif
}

#if defined(K_STD_NET) && defined(__linux__) && !defined(__TINYC__) && !defined(_WIN32)
#define K_TASK_NETPOLL 1
enum { K_NET_TASK_BATCH = 64 };
static int k_net_runtime_active;
typedef enum { K_ACCEPT_NONE, K_ACCEPT_PLAIN, K_ACCEPT_DEFERRED } k_AcceptHint;
static void k_net_guard_handoff(k_AcceptHint accepted);
#endif

// A task: one block with its frame right after it (k_frame_new) — a million waiting are a million
// of these and of what they keep of their stacks, so it's kept small. A task made into steps
// has no stack. Its header must be a complete object even when the frame is just one byte.
// Only tasks with stacks allocate the larger k_StackTask, with k_Task as its first member.
typedef struct k_Task {
    union {
        void (*run)(void *); // what it runs (on a stack of its own)
        int (*step)(void *); // or (stepped): its steps (no stack — k_task_run_step): 1 — ended, 0 — put aside
    };
    struct k_Task *next;
    int state; // K_RUNNING, K_PARKING (going away), K_PARKED, K_WOKEN (woken before it was put aside) — atomic
    u8 blocks; // allocation in K_POOL_STEP units, 0 for an unpooled frame
    bool done, stepped;
    bool yielded; // (gave way — k_give: to the end of the common queue, not put aside)
    k_TempBlock *temp; // its temp memory, while it's put aside
} k_Task;

typedef struct {
    k_Task task;
    struct k_Worker *worker; // where it runs now (it may go on another thread after it waited)
    k_Ctx ctx;
    struct k_Group *group; // group(timeout: s) { task f() }: its group (what task.stopping() looks at)
    bool started;
    u8 firm; // (waits its group's stopping doesn't end: for the group's own tasks, a task's result)
#if !defined(_WIN32)
    struct k_Stack *st; // the stack it runs on: the one it began on, always
    struct k_Task *st_next; // (in that stack's queue: woken, it waits for the stack)
    u8 *sp; // (put aside: from sp to the stack's top is its)
    u8 *saved; // (that, copied aside when another task needed the stack: saved_n
    unsigned saved_n, saved_cap; // bytes, then — with AddressSanitizer — what it knew of them)
#endif
    u8 *park; // (what a select of it needs while it waits: kept for the next one)
    unsigned park_cap;
#ifdef K_ASAN_FIBER
    void *asan_fake;
#endif
#ifdef K_TSAN_FIBER
    void *tsan;
#endif
} k_StackTask;

static inline k_StackTask *k_stacked(k_Task *t) {
    return (k_StackTask *)t;
}

#define K_TASK_HEAD ((sizeof(k_StackTask) + 15) & ~(size_t)15)
#define K_STEP_HEAD ((sizeof(k_Task) + 7) & ~(size_t)7)

// A task's frame (its arguments, its result's place), zeroed: in its task's block, after it —
// k_task_run starts that task. (Let go with the task: k_frame_free, at the frame's end, is nothing.)
#if K_POOL_SIZES > 255
#error Task allocation class does not fit into a byte
#endif
#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__) && !defined(_WIN32)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT k_int kr_task_queue_pop(k_int,k_int);
K_RUNTIME_EXPORT void kr_task_queue_push(k_int,k_int,k_int);
K_RUNTIME_EXPORT void kr_task_put_list(k_int,k_int);
K_RUNTIME_EXPORT void kr_task_rq_put(k_int,k_int);
K_RUNTIME_EXPORT k_int kr_task_rq_get(k_int);
K_RUNTIME_EXPORT k_int kr_task_rq_steal(k_int,k_int);
K_RUNTIME_EXPORT bool kr_task_rq_any(k_int);
K_RUNTIME_EXPORT void kr_task_ready(k_int,k_int,bool);
K_RUNTIME_EXPORT bool kr_task_any(k_int,bool);
K_RUNTIME_EXPORT k_int kr_task_find(k_int,k_int,k_int);
K_RUNTIME_EXPORT void kr_task_back(k_int,k_int);
K_RUNTIME_EXPORT void kr_task_unidle(k_int);
K_RUNTIME_EXPORT void kr_task_wake_workers(bool);
K_RUNTIME_EXPORT bool kr_task_unpark(k_int);
K_RUNTIME_EXPORT void kr_task_wake(k_int);
K_RUNTIME_EXPORT void kr_task_park(void);
K_RUNTIME_EXPORT bool kr_task_park_step(void);
K_RUNTIME_EXPORT bool kr_task_one(void);
K_RUNTIME_EXPORT bool kr_task_one_here(void);
K_RUNTIME_EXPORT bool kr_task_one_first(void);
K_RUNTIME_EXPORT void kr_task_one_init(void);
K_RUNTIME_EXPORT void kr_task_check_end(void);
K_RUNTIME_EXPORT k_int kr_task_helper(void);
K_RUNTIME_EXPORT void kr_task_run_on(k_int,k_int);
K_RUNTIME_EXPORT void kr_task_worker(k_int);
K_RUNTIME_EXPORT void kr_task_watch(void);
K_RUNTIME_EXPORT void kr_task_give(void);
K_RUNTIME_EXPORT bool kr_task_give_step(void);
K_RUNTIME_EXPORT void kr_task_one_turn(void);
K_RUNTIME_EXPORT bool kr_task_stalled(k_int,bool);
K_RUNTIME_EXPORT void kr_task_wait_all(void);

K_RUNTIME_EXPORT void kr_task_net_guard(k_int);
K_RUNTIME_EXPORT void kr_task_add_worker(void);
K_RUNTIME_EXPORT void kr_task_grow(k_int);
K_RUNTIME_EXPORT void kr_task_start(k_int);

K_RUNTIME_EXPORT k_int kr_stack_for(k_int);
K_RUNTIME_EXPORT bool kr_stack_take(k_int);
K_RUNTIME_EXPORT k_int kr_stack_leave(k_int);

K_RUNTIME_EXPORT bool kr_timer_times_before(k_int,k_int,k_int,k_int);
K_RUNTIME_EXPORT void kr_timer_put(k_int,k_int);
K_RUNTIME_EXPORT void kr_timer_fix(k_int);
K_RUNTIME_EXPORT void kr_timer_take(k_int);
K_RUNTIME_EXPORT void kr_timer_resume(k_int,k_int,bool);
K_RUNTIME_EXPORT void kr_timer_loop(void);
K_RUNTIME_EXPORT void kr_timer_schedule(k_int,f64,k_int);
K_RUNTIME_EXPORT bool kr_timer_sleep_step(k_int,f64,k_int);
K_RUNTIME_EXPORT k_int kr_timer_add(f64,k_int,bool,k_int);
K_RUNTIME_EXPORT k_int kr_timer_after(f64,k_int);
K_RUNTIME_EXPORT k_int kr_timer_deadline(f64,k_int);
K_RUNTIME_EXPORT void kr_timer_cancel(k_int);
K_RUNTIME_EXPORT bool kr_timer_task_sleep(k_int);

K_RUNTIME_EXPORT k_int kr_life_frame(k_int,k_int);
K_RUNTIME_EXPORT void kr_life_run(k_int,k_int,bool);
K_RUNTIME_EXPORT void kr_life_free(k_int);
K_RUNTIME_EXPORT void kr_life_main(k_int);
K_RUNTIME_EXPORT bool kr_life_enter(k_int,k_int,k_int *);
K_RUNTIME_EXPORT void kr_l_frame_error(void);
K_RUNTIME_EXPORT void kr_task_place_worker(k_int);

static void *k_task_frame(size_t head, size_t n) {
#ifdef K_RUNTIME_KONTUR
    if(n>INT64_MAX)kr_l_frame_error();return (void *)(intptr_t)kr_life_frame((k_int)head,(k_int)n);
#else

    if (n > SIZE_MAX - head)
        k_panic("task", "слишком большой кадр задачи");
    size_t size = head + n;
    u8 *b = (u8 *)k_pool_get(size);
    memset(b, 0, size);
    if (size <= K_POOL_MAX)
        ((k_Task *)b)->blocks = (u8)((size + K_POOL_STEP - 1) / K_POOL_STEP);
    return b + head;

#endif
}

static K_UNUSED void *k_frame_new(size_t n) {
    return k_task_frame(K_TASK_HEAD, n);
}

static K_UNUSED void *k_frame_new_step(size_t n) {
    return k_task_frame(K_STEP_HEAD, n);
}

static K_UNUSED void k_frame_free(void *f, size_t n) {
    (void)f;
    (void)n;
}

// (K_LINE: what other threads look at all the time, on a cache line of its own — a write
// next to it would take it from them each time)
#define K_LINE(n) char n[64]

#define K_RUNQ 256

#ifdef K_TASK_NETPOLL
// Only the polling thread uses this record, while delivering one epoll batch.
typedef struct {
    bool local, queued;
    k_Task *next;
} k_NetDispatch;
#endif

typedef struct k_Worker {
    // Its own queue (Go's runq): a ring only its thread puts in, at rq_tail; taken from at rq_head
    // — by it, one at a time, or by another thread with nothing to do: half of it at once (a
    // compare-and-set of rq_head each, no lock). Full: half of it to the new tasks' queue.
    unsigned rq_head; // (atomic)
    K_LINE(pad0);
    unsigned rq_tail; // (atomic: written by its thread only)
    unsigned last_wake; // helper only, last backlog wakeup
    K_LINE(pad1);
    k_Task *next; // run next, before the queue: woken by the task running here (or by main)
    unsigned next_seq; // (+1 at every change of next: another thread takes it only if it stays)
    unsigned runs; // (+1 as a task begins here, +1 as it's off: odd — one runs; k_watch looks)
    K_LINE(pad2);
    k_Task *rq[K_RUNQ]; // (atomic, each)
    pthread_mutex_t mu; // (idle, cv)
    pthread_cond_t cv; // (asleep on it, when there's nothing to do anywhere)
#ifdef K_TASK_NETPOLL
    bool net_driving, net_handoff;
    k_AcceptHint net_accepted; // hints local to one turn on this worker
    bool net_closed;
    int creator_cpu; // one-based, zero if no initial placement hint
    k_NetDispatch *net_dispatch;
#endif
    bool idle; // asleep on cv
    bool helper; // not a task thread: main (or a thread f(x)'s) running tasks while it waits
    pthread_mutex_t wmu; // (a helper's thread, waiting on a channel, sleeps on wcv)
    pthread_cond_t wcv;
    k_Ctx ctx; // its own stack's
    const void *asan_bottom;
    size_t asan_size;
    void *tsan;
    struct k_Worker *link; // (all of them: the task threads, then the helpers)
    unsigned seen; // (k_watch's: runs, 10 ms before)
    int give; // told to give way (atomic: k_watch sets it, the thread takes it back)
    bool nested; // (running others on top of a task with no stack: k_give)
} k_Worker;

static struct {
    pthread_mutex_t mu; // the new tasks' queue, the threads' list, the end
    pthread_cond_t done;
    k_Task *tail;
    int nworkers;
    struct k_Stack *stacks[1024]; // the tasks' stacks (k_Stack), all there are (only added to)
    int nstacks; // (atomic)
    unsigned turn; // (the next stack a new task tries)
    K_LINE(pad0);
    k_Task *head; // new tasks: any task thread takes them
    k_Worker *workers;
    K_LINE(pad1);
    int live; // tasks not ended                       (atomic)
    int parked; // of them: put aside, waiting on a channel (atomic)
    int ending; // main waits for them all (on done) (atomic)
    K_LINE(pad2);
    int threads; // thread f(x)'s, running (atomic)
    int blocked; // threads (main too) asleep on a channel (atomic)
    int spinning; // task threads looking for work before they sleep (atomic)
    int nidle; // task threads asleep (idle) — one look at this, not at each of them (atomic)
    K_LINE(pad3);
} k_tk = {PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER};

#ifdef K_TLS_KEY
#define K_WK (*(k_Worker **)&k_tls()->wk)
#define K_CUR (*(k_Task **)&k_tls()->cur)
#else
static K_TLS k_Worker *k_wk_;
static K_TLS k_Task *k_cur_;
#define K_WK k_wk_
#define K_CUR k_cur_
#endif

enum {
    K_RUNNING,
    K_PARKING,
    K_PARKED,
    K_WOKEN
};

#define K_TASK_STACK (1024 * 1024) // (only touched pages are memory: a task takes what it uses)
#define K_STACKS_MAX 64 // (more: fewer tasks share one — fewer copies, fewer waits)

#if defined(K_CTX_ASM)
#if defined(__APPLE__)
#define K_SYM(x) "_" #x
#define K_HIDE(x) ".private_extern _" #x "\n"
#else
#define K_SYM(x) #x
#define K_HIDE(x) ".hidden " #x "\n"
#endif
void k_ctx_switch_(void **from_sp, void *to_sp);
void k_ctx_start_(void);
#if defined(__x86_64__)
// (callee-saved: rbp rbx r12-r15, and the SSE / x87 control words; then the other stack)
__asm__(".text\n.globl " K_SYM(k_ctx_switch_) "\n" K_HIDE(k_ctx_switch_) ".globl " K_SYM(k_ctx_start_) "\n" K_HIDE(k_ctx_start_)
            K_SYM(k_ctx_switch_) ":\n"
                                 "\tpushq %rbp\n\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r14\n\tpushq %r15\n"
                                 "\tsubq $8, %rsp\n\tstmxcsr (%rsp)\n\tfnstcw 4(%rsp)\n"
                                 "\tmovq %rsp, (%rdi)\n\tmovq %rsi, %rsp\n"
                                 "\tldmxcsr (%rsp)\n\tfldcw 4(%rsp)\n\taddq $8, %rsp\n"
                                 "\tpopq %r15\n\tpopq %r14\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tret\n" K_SYM(k_ctx_start_) ":\n\tmovq %r12, %rdi\n\tcallq *%r13\n\tud2\n");
#else
// (callee-saved: x19-x29, the link register, d8-d15)
__asm__(".text\n.globl " K_SYM(k_ctx_switch_) "\n" K_HIDE(k_ctx_switch_) ".globl " K_SYM(k_ctx_start_) "\n" K_HIDE(k_ctx_start_) ".p2align 2\n" K_SYM(k_ctx_switch_) ":\n"
                                                                                                                                                                     "\tsub sp, sp, #176\n"
                                                                                                                                                                     "\tstp d8, d9, [sp, #0]\n\tstp d10, d11, [sp, #16]\n\tstp d12, d13, [sp, #32]\n\tstp d14, d15, [sp, #48]\n"
                                                                                                                                                                     "\tstp x19, x20, [sp, #64]\n\tstp x21, x22, [sp, #80]\n\tstp x23, x24, [sp, #96]\n\tstp x25, x26, [sp, #112]\n"
                                                                                                                                                                     "\tstp x27, x28, [sp, #128]\n\tstp x29, x30, [sp, #144]\n"
                                                                                                                                                                     "\tmov x2, sp\n\tstr x2, [x0]\n\tmov sp, x1\n"
                                                                                                                                                                     "\tldp d8, d9, [sp, #0]\n\tldp d10, d11, [sp, #16]\n\tldp d12, d13, [sp, #32]\n\tldp d14, d15, [sp, #48]\n"
                                                                                                                                                                     "\tldp x19, x20, [sp, #64]\n\tldp x21, x22, [sp, #80]\n\tldp x23, x24, [sp, #96]\n\tldp x25, x26, [sp, #112]\n"
                                                                                                                                                                     "\tldp x27, x28, [sp, #128]\n\tldp x29, x30, [sp, #144]\n"
                                                                                                                                                                     "\tadd sp, sp, #176\n\tret\n"
                                                                                                                                                                     ".p2align 2\n" K_SYM(k_ctx_start_) ":\n\tmov x0, x19\n\tblr x20\n\tbrk #0\n");
#endif

// (a new task's first switch "returns" into k_ctx_start_, which calls fn(arg) on its stack)
static void k_ctx_make(k_Ctx *c, u8 *lo, size_t size, void (*fn)(void *), void *arg) {
    uintptr_t top = ((uintptr_t)(lo + size)) & ~(uintptr_t)15;
#if defined(__x86_64__)
    uintptr_t *sp = (uintptr_t *)(top - 64);
    memset(sp, 0, 64);
    ((u32 *)sp)[0] = 0x1F80; // MXCSR: as at a program's start
    ((u16 *)sp)[2] = 0x037F; // x87 control word
    sp[3] = (uintptr_t)fn; // r13
    sp[4] = (uintptr_t)arg; // r12
    sp[7] = (uintptr_t)k_ctx_start_;
#else
    uintptr_t *sp = (uintptr_t *)(top - 176);
    memset(sp, 0, 176);
    sp[8] = (uintptr_t)arg; // x19
    sp[9] = (uintptr_t)fn; // x20
    sp[19] = (uintptr_t)k_ctx_start_; // x30
#endif
    c->sp = sp;
}

static void k_ctx_swap(k_Ctx *from, k_Ctx *to) {
    k_ctx_switch_(&from->sp, to->sp);
}
#elif defined(_WIN32)
static void k_ctx_make(k_Ctx *c, u8 *lo, size_t size, void (*fn)(void *), void *arg) {
    (void)lo;
    c->fiber = CreateFiber(size, (LPFIBER_START_ROUTINE)fn, arg);
    if (!c->fiber)
        k_panic("task", "задача не запустилась (CreateFiber)");
}

static void k_ctx_swap(k_Ctx *from, k_Ctx *to) {
    (void)from;
    SwitchToFiber(to->fiber);
}
#else
// (elsewhere: C's own makecontext; the task found by the thread's current one)
static void k_task_main(void *arg);

static void k_ctx_tramp(void) {
    k_task_main(K_CUR);
}

static void k_ctx_make(k_Ctx *c, u8 *lo, size_t size, void (*fn)(void *), void *arg) {
    (void)fn;
    (void)arg;
    getcontext(&c->uc);
    c->uc.uc_stack.ss_sp = lo;
    c->uc.uc_stack.ss_size = size;
    c->uc.uc_link = 0;
    makecontext(&c->uc, k_ctx_tramp, 0);
}

static void k_ctx_swap(k_Ctx *from, k_Ctx *to) {
    swapcontext(&from->uc, &to->uc);
}
#endif

#if !defined(_WIN32)
// The tasks' stacks. A task runs on the one it began on, always: what's on a stack points into it
// (a variable's address, a frame's), so it can't be moved. While it waits, another task may run
// there — then what it used (from its sp to the top: a few hundred bytes, mostly) is copied aside,
// and back when it goes on. So a waiting task costs what it used, not a stack; and the copy is
// made only when another one needs the stack (left: whose bytes are on it still). A task woken
// while its stack is taken waits in the stack's queue: the one that leaves the stack hands it on.
typedef struct k_Stack {
    pthread_mutex_t mu;
    u8 *lo, *top; // (lo: above the guard page — an overflow is told, not someone else's memory overwritten)
    k_Task *on; // running on it (or given to it: the next from its queue)
    k_Task *left; // put aside, its bytes on it still
    k_Task *head, *tail; // woken, waiting for it
} k_Stack;

// (k_tk.mu held) a new one, for t
static k_Stack *k_stack_new(k_Task *t) {
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
#ifdef MAP_NORESERVE
    int flags = MAP_PRIVATE | MAP_ANON | MAP_NORESERVE;
#else
    int flags = MAP_PRIVATE | MAP_ANON;
#endif
    u8 *p = (u8 *)mmap(0, K_TASK_STACK + page, PROT_READ | PROT_WRITE, flags, -1, 0);
    k_Stack *s = (k_Stack *)calloc(1, sizeof *s);
    if (p == (u8 *)MAP_FAILED || !s)
        k_panic("task", "нет памяти для стека задачи");
    mprotect(p, page, PROT_NONE);
    pthread_mutex_init(&s->mu, 0);
    s->lo = p + page;
    s->top = p + page + K_TASK_STACK;
    s->on = t;
    k_tk.stacks[k_tk.nstacks] = s;
    return s;
}

// (copies of a stack's bytes: with AddressSanitizer not looked at by it — what's poisoned there,
// a frame's red zones, is copied as it is, and what it knew of them too)
#ifdef K_ASAN_FIBER
void __asan_get_shadow_mapping(size_t *shadow_scale, size_t *shadow_offset);

__attribute__((no_sanitize_address, noinline)) static void k_stack_copy(u8 *to, const u8 *from, size_t n) {
    for (size_t i = 0; i < n; i++)
        ((volatile u8 *)to)[i] = from[i];
}

__attribute__((no_sanitize_address, noinline)) static void k_stack_fill(u8 *to, size_t n) {
    for (size_t i = 0; i < n; i++)
        ((volatile u8 *)to)[i] = 0;
}

// (the sanitizer's bytes for [lo, top): one for each 8)
static u8 *k_shadow(const u8 *lo, const u8 *top, size_t *n) {
    size_t scale, off;
    __asan_get_shadow_mapping(&scale, &off);
    uintptr_t a = (uintptr_t)lo >> scale, b = ((uintptr_t)top + ((size_t)1 << scale) - 1) >> scale;
    *n = (size_t)(b - a);
    return (u8 *)(a + off);
}
#else
#define k_stack_copy(to, from, n) memcpy(to, from, n)
#endif

// (a task put aside) its bytes off its stack: another needs it
static void k_stack_save(k_Task *task) {
    k_StackTask *t = k_stacked(task);
    k_Stack *s = t->st;
    size_t n = (size_t)(s->top - t->sp), sh = 0;
#ifdef K_ASAN_FIBER
    u8 *shadow = k_shadow(t->sp, s->top, &sh);
#endif
    if (t->saved_cap < n + sh) {
        k_pool_put(t->saved, t->saved_cap);
        t->saved_cap = (unsigned)k_pool_size(n + sh);
        t->saved = (u8 *)k_pool_get(t->saved_cap);
    }
    k_stack_copy(t->saved, t->sp, n);
#ifdef K_ASAN_FIBER
    k_stack_copy(t->saved + n, shadow, sh);
    k_stack_fill(shadow, sh); // (the next one's stack: nothing poisoned on it)
#endif
    t->saved_n = (unsigned)n;
}

// (the task about to go on) its bytes back where they were
static void k_stack_load(k_Task *task) {
    k_StackTask *t = k_stacked(task);
    k_stack_copy(t->sp, t->saved, t->saved_n);
#ifdef K_ASAN_FIBER
    size_t sh;
    u8 *shadow = k_shadow(t->sp, t->st->top, &sh);
    k_stack_copy(shadow, t->saved + t->saved_n, sh);
#endif
    t->saved_n = 0;
}

static k_Stack *k_stack_for(k_Task *t);
static bool k_stack_take(k_Task *t);
static k_Task *k_stack_leave(k_Task *t);
#endif

// (in the task) back to its thread's own stack: put aside, or ended
static void k_task_leave(k_Task *t) {
    k_StackTask *full = k_stacked(t);
    k_Worker *w = full->worker;
#if !defined(_WIN32) && !defined(K_CTX_ASM)
    // (how deep it is: this frame's, and the swap's below it — with room for them)
    u8 *fp = (u8 *)__builtin_frame_address(0);
    full->sp = fp - 1024 < full->st->lo ? full->st->lo : fp - 1024;
#endif
#ifdef K_ASAN_FIBER
    __sanitizer_start_switch_fiber(t->done ? 0 : &full->asan_fake, w->asan_bottom, w->asan_size);
#endif
#ifdef K_TSAN_FIBER
    __tsan_switch_to_fiber(w->tsan, 0);
#endif
    k_ctx_swap(&full->ctx, &w->ctx);
#ifdef K_ASAN_FIBER
    __sanitizer_finish_switch_fiber(full->asan_fake, &w->asan_bottom, &w->asan_size);
#endif
}

static void k_task_main(void *arg) {
#ifdef K_RUNTIME_KONTUR
    k_Task *t=(k_Task *)arg;
#ifdef K_ASAN_FIBER
    k_Worker *w=k_stacked(t)->worker;
    __sanitizer_finish_switch_fiber(0,&w->asan_bottom,&w->asan_size);
#endif
    kr_life_main((k_int)(intptr_t)t);
#else

    k_Task *t = (k_Task *)arg;
#ifdef K_ASAN_FIBER
    k_Worker *w = k_stacked(t)->worker;
    __sanitizer_finish_switch_fiber(0, &w->asan_bottom, &w->asan_size);
#endif
    t->run((u8 *)t + K_TASK_HEAD);
    k_temp_release();
    t->done = true;
    k_task_leave(t);

#endif
}

// (on its thread) the task runs till it ends or is put aside. False: its stack is another's now
// — it waits for it, in the stack's queue. *after: the one the stack goes to next, to be run.
static bool k_task_enter(k_Worker *w, k_Task *t, k_Task **after) {
#ifdef K_RUNTIME_KONTUR
    k_int next=0;bool entered=kr_life_enter((k_int)(intptr_t)w,(k_int)(intptr_t)t,&next);*after=(k_Task *)(intptr_t)next;return entered;
#else

    if (t->stepped) {
        // (no stack of its own: its next steps, here, on the thread's — its variables are in its frame)
        k_TempBlock *mine = k_temp_head;
        k_temp_head = t->temp;
        t->temp = 0;
        K_CUR = t;
        t->done = t->step((u8 *)t + K_STEP_HEAD) != 0;
        if (t->done)
            k_temp_release();
        k_TempBlock *temp = k_temp_trim_empty();
        K_CUR = 0;
        t->temp = temp;
        k_temp_head = mine;
        *after = 0;
        return true;
    }
    k_StackTask *full = k_stacked(t);
#if !defined(_WIN32)
    if (full->started && !k_stack_take(t))
        return false;
#endif
    full->worker = w;
    if (!full->started) {
        full->started = true;
#if defined(_WIN32)
        k_ctx_make(&full->ctx, 0, 256 * 1024, k_task_main, t);
#else
        full->st = k_stack_for(t);
        k_ctx_make(&full->ctx, full->st->lo, K_TASK_STACK, k_task_main, t);
#endif
#ifdef K_TSAN_FIBER
        full->tsan = __tsan_create_fiber(0);
#endif
    }
    k_TempBlock *mine = k_temp_head;
    k_temp_head = t->temp;
    t->temp = 0;
    K_CUR = t;
#ifdef K_ASAN_FIBER
    void *fake = 0;
    __sanitizer_start_switch_fiber(&fake, full->st->lo, K_TASK_STACK);
#endif
#ifdef K_TSAN_FIBER
    __tsan_switch_to_fiber(full->tsan, 0);
#endif
    k_ctx_swap(&w->ctx, &full->ctx);
#ifdef K_ASAN_FIBER
    __sanitizer_finish_switch_fiber(fake, 0, 0);
#endif
    k_TempBlock *temp = k_temp_trim_empty();
    K_CUR = 0;
    t->temp = temp;
    k_temp_head = mine;
#if !defined(_WIN32)
#ifdef K_CTX_ASM
    full->sp = (u8 *)full->ctx.sp;
#endif
    *after = k_stack_leave(t);
#else
    *after = 0;
#endif
    return true;

#endif
}

// (atomics: TinyCC has none — there a plain read or write, the locks deciding)
#ifdef __TINYC__
// (TinyCC: a write, and a compare-and-set, under one common lock — it's a full fence too)
#define K_SET_HEAD(h, v) (*(h) = (v))
#define K_LOAD(x) (*(volatile __typeof__(x) *)&(x))
#define K_STORE(x, v)                     \
    do {                                  \
        pthread_mutex_lock(&k_atom_mu);   \
        (x) = (v);                        \
        pthread_mutex_unlock(&k_atom_mu); \
    } while (0)
#define K_ADD(x, d)                       \
    do {                                  \
        pthread_mutex_lock(&k_atom_mu);   \
        (x) += (d);                       \
        pthread_mutex_unlock(&k_atom_mu); \
    } while (0)
#define K_FENCE()                         \
    do {                                  \
        pthread_mutex_lock(&k_atom_mu);   \
        pthread_mutex_unlock(&k_atom_mu); \
    } while (0)
#define K_STORE_REL(x, v) K_STORE(x, v)
#define K_STORE_RELAXED(x, v) (*(volatile __typeof__(x) *)&(x) = (v))
#define K_LOAD_RELAXED(x) (*(volatile __typeof__(x) *)&(x))

static bool k_cas(int *p, int old, int v) {
    pthread_mutex_lock(&k_atom_mu);
    bool ok = *p == old;
    if (ok)
        *p = v;
    pthread_mutex_unlock(&k_atom_mu);
    return ok;
}

static k_Task *k_xchg_task(k_Task **p, k_Task *v) {
    pthread_mutex_lock(&k_atom_mu);
    k_Task *o = *p;
    *p = v;
    pthread_mutex_unlock(&k_atom_mu);
    return o;
}

static bool k_cas_task(k_Task **p, k_Task *old, k_Task *v) {
    pthread_mutex_lock(&k_atom_mu);
    bool ok = *p == old;
    if (ok)
        *p = v;
    pthread_mutex_unlock(&k_atom_mu);
    return ok;
}
#else
#define K_SET_HEAD(h, v) __atomic_store_n((h), (v), __ATOMIC_RELEASE)
#define K_LOAD(x) __atomic_load_n(&(x), __ATOMIC_SEQ_CST)
#define K_STORE(x, v) __atomic_store_n(&(x), (v), __ATOMIC_SEQ_CST)
#define K_ADD(x, d) __atomic_add_fetch(&(x), (d), __ATOMIC_SEQ_CST)
#define K_FENCE() __atomic_thread_fence(__ATOMIC_SEQ_CST)
#define K_STORE_REL(x, v) __atomic_store_n(&(x), (v), __ATOMIC_RELEASE) // (x86: a plain write)
#define K_STORE_RELAXED(x, v) __atomic_store_n(&(x), (v), __ATOMIC_RELAXED)
#define K_LOAD_RELAXED(x) __atomic_load_n(&(x), __ATOMIC_RELAXED)

static bool k_cas(int *p, int old, int v) {
    return __atomic_compare_exchange_n(p, &old, v, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}

static k_Task *k_xchg_task(k_Task **p, k_Task *v) {
    return __atomic_exchange_n(p, v, __ATOMIC_ACQ_REL);
}

static bool k_cas_task(k_Task **p, k_Task *old, k_Task *v) {
    return __atomic_compare_exchange_n(p, &old, v, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
#endif
#endif /* K_TASKS */

static void k_pause(void) {
#if defined(__x86_64__) || defined(__i386__)
    __asm__ __volatile__("pause");
#elif defined(__aarch64__)
    __asm__ __volatile__("yield");
#endif
}

// (a lock held a moment only — a queue's, a channel's: a while looking before sleeping on it;
// the sleep and its waking cost more than such a wait)
static void k_lock(pthread_mutex_t *m) {
    for (int i = 0; i < 8 && k_cpus() > 1; i++) {
        if (pthread_mutex_trylock(m) == 0)
            return;
        for (int k = 0; k < 30; k++)
            k_pause();
    }
    pthread_mutex_lock(m);
}

// Ring and wait-queue operations are also used by the pthread backend.
K_RUNTIME_EXPORT bool kr_chan_ring_push(k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_ring_pop(k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_ring_ready(k_int);
K_RUNTIME_EXPORT void kr_chan_q_push(k_int,k_int);
K_RUNTIME_EXPORT void kr_chan_q_del(k_int,k_int);
K_RUNTIME_EXPORT k_int kr_chan_q_take(k_int,k_int);
K_RUNTIME_EXPORT void kr_chan_notify(k_int,bool);
K_RUNTIME_EXPORT bool kr_chan_hand(k_int,k_int);

// A channel's lock: held a moment only. Linux: a word of its own — looked at (a read, not a
// write: the one holding it isn't slowed) a while, then a sleep on it (futex). Elsewhere a
// pthread mutex (k_lock).
#if defined(__linux__) && !defined(__TINYC__)
#include <linux/futex.h>
#include <sys/syscall.h>

// (v: bit 0 — held; the rest — twice how many sleep on it. Let go in one write: after it, the
// lock — the channel even — may be another's already, so nothing of it is read again.)
typedef struct {
    int v;
} k_Mu;

static void k_mu_init(k_Mu *m) {
    m->v = 0;
}

static void k_mu_destroy(k_Mu *m) {
    (void)m;
}

static bool k_mu_try(k_Mu *m) {
    int c = __atomic_load_n(&m->v, __ATOMIC_RELAXED);
    return !(c & 1) && __atomic_compare_exchange_n(&m->v, &c, c | 1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
}

K_RUNTIME_EXPORT void kr_chan_mu_lock(k_int);
K_RUNTIME_EXPORT void kr_chan_mu_unlock(k_int);

#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT void kr_mutex_init(k_int);
K_RUNTIME_EXPORT void kr_mutex_ref(k_int);
K_RUNTIME_EXPORT bool kr_mutex_unref(k_int);
K_RUNTIME_EXPORT k_int kr_mutex_self(k_int);
K_RUNTIME_EXPORT bool kr_mutex_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_enter(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_leave(k_int);
K_RUNTIME_EXPORT void kr_mutex_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_init(k_int);
K_RUNTIME_EXPORT bool kr_mutex_rw_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_enter(k_int,k_int,bool,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_leave(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_lock(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_unlock(k_int);

static void k_mu_lock(k_Mu *m) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_mu_lock((k_int)(intptr_t)m);
#else

    int c = 0;
    if (__atomic_compare_exchange_n(&m->v, &c, 1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
        return;
    if (k_cpus() > 1) {
        // (a few looks, far apart: those that wait don't take the line from the one holding it)
        for (int i = 0; i < 4; i++) {
            for (int k = 0; k < 50; k++)
                k_pause();
            if (k_mu_try(m))
                return;
        }
    }
    __atomic_add_fetch(&m->v, 2, __ATOMIC_RELAXED);
    for (;;) {
        c = __atomic_load_n(&m->v, __ATOMIC_RELAXED);
        if (!(c & 1)) {
            if (__atomic_compare_exchange_n(&m->v, &c, (c | 1) - 2, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
                return;
            continue;
        }
        syscall(SYS_futex, &m->v, FUTEX_WAIT_PRIVATE, c, 0, 0, 0); // (asleep while it stays c)
    }

#endif
}

static void k_mu_unlock(k_Mu *m) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_mu_unlock((k_int)(intptr_t)m);
#else

    if (__atomic_fetch_sub(&m->v, 1, __ATOMIC_RELEASE) > 1)
        syscall(SYS_futex, &m->v, FUTEX_WAKE_PRIVATE, 1, 0, 0, 0);

#endif
}
#else
typedef pthread_mutex_t k_Mu;
static void k_lock(pthread_mutex_t *m);

static void k_mu_init(k_Mu *m) {
    pthread_mutex_init(m, 0);
}

static void k_mu_destroy(k_Mu *m) {
    pthread_mutex_destroy(m);
}

#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT void kr_mutex_init(k_int);
K_RUNTIME_EXPORT void kr_mutex_ref(k_int);
K_RUNTIME_EXPORT bool kr_mutex_unref(k_int);
K_RUNTIME_EXPORT k_int kr_mutex_self(k_int);
K_RUNTIME_EXPORT bool kr_mutex_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_enter(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_leave(k_int);
K_RUNTIME_EXPORT void kr_mutex_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_init(k_int);
K_RUNTIME_EXPORT bool kr_mutex_rw_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_enter(k_int,k_int,bool,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_leave(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_lock(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_unlock(k_int);

static void k_mu_lock(k_Mu *m) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_mu_lock((k_int)(intptr_t)m);
#else

    k_lock(m);

#endif
}

static void k_mu_unlock(k_Mu *m) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_mu_unlock((k_int)(intptr_t)m);
#else

    pthread_mutex_unlock(m);

#endif
}
#endif

#ifdef K_TASKS
static k_Task *k_task_pop(k_Task **head, k_Task **tail) {
#ifdef K_RUNTIME_KONTUR
    return (k_Task *)(intptr_t)kr_task_queue_pop((k_int)(intptr_t)head,(k_int)(intptr_t)tail);
#else

    k_Task *t = *head;
    if (t) {
        K_SET_HEAD(head, t->next);
        if (!*head)
            *tail = 0;
        t->next = 0;
    }
    return t;

#endif
}

static void k_task_push(k_Task **head, k_Task **tail, k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_queue_push((k_int)(intptr_t)head,(k_int)(intptr_t)tail,(k_int)(intptr_t)t);
#else

    t->next = 0;
    if (*tail)
        (*tail)->next = t;
    else
        K_SET_HEAD(head, t);
    *tail = t;

#endif
}

// (every task put aside, none to send: whoever waits for them all is told)
static void k_tk_check_end(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_check_end();
#else

    if (!K_LOAD(k_tk.ending) || K_LOAD(k_tk.live) != K_LOAD(k_tk.parked))
        return;
    pthread_mutex_lock(&k_tk.mu);
    pthread_cond_broadcast(&k_tk.done);
    pthread_mutex_unlock(&k_tk.mu);

#endif
}

// A sleeping task thread woken — when nobody's looking for work already (one looking is enough:
// it finds what's new itself). (want_one: woken even so — new tasks)
// (w->mu held) w no longer idle — counted off once, by whoever sees it idle
static void k_unidle(k_Worker *w) {
#ifdef K_RUNTIME_KONTUR
    kr_task_unidle((k_int)(intptr_t)w);
#else

    if (!w->idle)
        return;
    K_STORE_REL(w->idle, false);
    K_ADD(k_tk.nidle, -1);

#endif
}

static void k_task_wakep(bool want_one) {
#ifdef K_RUNTIME_KONTUR
    kr_task_wake_workers(want_one);
#else

    K_FENCE(); // (what was just put is seen by one going to sleep — or it is seen asleep here)
    if (!want_one && K_LOAD(k_tk.spinning) > 0)
        return;
    if (K_LOAD(k_tk.nidle) == 0)
        return;
    for (k_Worker *x = K_LOAD(k_tk.workers); x; x = x->link) {
        if (x->helper || !K_LOAD(x->idle))
            continue;
        k_lock(&x->mu);
        bool was = x->idle;
        if (was) {
            k_unidle(x);
            pthread_cond_signal(&x->cv);
        }
        pthread_mutex_unlock(&x->mu);
        if (was)
            return;
    }

#endif
}

static void k_task_wakep(bool want_one);

// The ring: its slots read and written atomically (a thread taking half of it reads slots its
// owner may be about to reuse — what it read counts only if its compare-and-set goes through).
#ifdef __TINYC__
#define K_RQ_LOAD(p) K_LOAD(*(p))
#define K_RQ_STORE(p, v) K_STORE(*(p), v)

static bool k_casu(unsigned *p, unsigned old, unsigned v) {
    pthread_mutex_lock(&k_atom_mu);
    bool ok = *p == old;
    if (ok)
        *p = v;
    pthread_mutex_unlock(&k_atom_mu);
    return ok;
}
#else
#define K_RQ_LOAD(p) __atomic_load_n(p, __ATOMIC_ACQUIRE)
#define K_RQ_STORE(p, v) __atomic_store_n(p, v, __ATOMIC_RELEASE)

static bool k_casu(unsigned *p, unsigned old, unsigned v) {
    return __atomic_compare_exchange_n(p, &old, v, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
}
#endif

// (the new tasks' queue) a list of n, at its end
static void k_tk_put_list(k_Task **ts, unsigned n) {
#ifdef K_RUNTIME_KONTUR
    kr_task_put_list((k_int)(intptr_t)ts,n);
#else

    for (unsigned i = 0; i + 1 < n; i++)
        ts[i]->next = ts[i + 1];
    ts[n - 1]->next = 0;
    pthread_mutex_lock(&k_tk.mu);
    if (k_tk.tail)
        k_tk.tail->next = ts[0];
    else
        K_SET_HEAD(&k_tk.head, ts[0]);
    k_tk.tail = ts[n - 1];
    pthread_mutex_unlock(&k_tk.mu);

#endif
}

// (by w's own thread) t at the end of w's ring; full — half of it, and t, to the new tasks' queue
static void k_rq_put(k_Worker *w, k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_rq_put((k_int)(intptr_t)w,(k_int)(intptr_t)t);
#else

    for (;;) {
        unsigned h = K_RQ_LOAD(&w->rq_head), tl = w->rq_tail;
        if (tl - h < K_RUNQ) {
            K_RQ_STORE(&w->rq[tl % K_RUNQ], t);
            K_RQ_STORE(&w->rq_tail, tl + 1);
            return;
        }
        k_Task *half[K_RUNQ / 2 + 1];
        unsigned n = (tl - h) / 2;
        for (unsigned i = 0; i < n; i++)
            half[i] = K_RQ_LOAD(&w->rq[(h + i) % K_RUNQ]);
        if (!k_casu(&w->rq_head, h, h + n))
            continue; // (taken from meanwhile: room now)
        half[n] = t;
        k_tk_put_list(half, n + 1);
        return;
    }

#endif
}

// (by w's own thread) the first in its ring, 0: empty
static k_Task *k_rq_get(k_Worker *w) {
#ifdef K_RUNTIME_KONTUR
    return (k_Task *)(intptr_t)kr_task_rq_get((k_int)(intptr_t)w);
#else

    for (;;) {
        unsigned h = K_RQ_LOAD(&w->rq_head), tl = w->rq_tail;
        if (h == tl)
            return 0;
        k_Task *t = K_RQ_LOAD(&w->rq[h % K_RUNQ]);
        if (k_casu(&w->rq_head, h, h + 1))
            return t;
    }

#endif
}

// (by w's thread) half of x's ring: one returned, the rest into w's own (a helper takes one only:
// it runs tasks only while it waits)
static k_Task *k_rq_steal(k_Worker *w, k_Worker *x) {
#ifdef K_RUNTIME_KONTUR
    return (k_Task *)(intptr_t)kr_task_rq_steal((k_int)(intptr_t)w,(k_int)(intptr_t)x);
#else

    for (;;) {
        unsigned h = K_RQ_LOAD(&x->rq_head), tl = K_RQ_LOAD(&x->rq_tail);
        unsigned n = tl - h;
        n = w->helper ? (n > 0) : n - n / 2;
        if (n == 0)
            return 0;
        if (n > K_RUNQ / 2 + 1)
            continue; // (read as rq_head moved: again)
        k_Task *got[K_RUNQ / 2 + 1];
        for (unsigned i = 0; i < n; i++)
            got[i] = K_RQ_LOAD(&x->rq[(h + i) % K_RUNQ]);
        if (!k_casu(&x->rq_head, h, h + n))
            continue;
        for (unsigned i = 1; i < n; i++)
            k_rq_put(w, got[i]);
        return got[0];
    }

#endif
}

static bool k_rq_any(k_Worker *w) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_rq_any((k_int)(intptr_t)w);
#else

    return K_RQ_LOAD(&w->rq_head) != K_RQ_LOAD(&w->rq_tail);

#endif
}

// t ready again, on w — w's own thread only (else: w none — on the new tasks' queue): its ring
// — or, ahead of it, next (the one in next before to the ring).
static bool k_one(void);
static bool k_one_here(void);
static bool k_one_first(void);

static void k_task_ready(k_Worker *w, k_Task *t, bool next) {
#ifdef K_RUNTIME_KONTUR
    kr_task_ready((k_int)(intptr_t)w,(k_int)(intptr_t)t,next);
#else

    if (w && k_one_here())
        next = k_one_first(); // (another thread's wake: as it is — the seed is main's)
    if (!w) {
        k_tk_put_list(&t, 1);
        k_task_wakep(false); // (one looking for work already: it takes it — no waking, no system call)
        return;
    }
    if (next) {
        // (next: this thread's own — it's running, not asleep; no lock: swapped in, and the one
        // there before to the ring)
        t = k_xchg_task(&w->next, t);
        K_STORE_REL(w->next_seq, w->next_seq + 1);
        if (!t)
            return;
    }
    k_rq_put(w, t);

#endif
}

// (a look without a lock) anything for w to run: its own, the new ones', another's queue —
// and nexts: another's next too
static bool k_task_any(k_Worker *w, bool nexts) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_any((k_int)(intptr_t)w,nexts);
#else

    if (K_LOAD(w->next) || k_rq_any(w) || K_LOAD(k_tk.head))
        return true;
    for (k_Worker *x = K_LOAD(k_tk.workers); x; x = x->link)
        if (x != w && (k_rq_any(x) || (nexts && K_LOAD(x->next))))
            return true;
    return false;

#endif
}

// Something for w to run: its next, its queue, the new tasks (a few at once), another thread's
// queue; another's next only when it has stayed there a while (*seen: what was there, when) —
// that thread is busy with something long: it would run it itself soon otherwise.
typedef struct {
    k_Worker *who;
    unsigned seq;
    int at;
} k_Seen;

#define K_NEXT_STAYS 200 // (looks: about as long as a few switches)
#define K_SPIN_FAST 64 // (turns spinning)
#define K_SPIN_ALL (K_SPIN_FAST + 16 * 32) // (then 32 naps — about 2 ms in all)

// (a few microseconds asleep: the core free for the others meanwhile)
static void k_nap(void) {
#if defined(_WIN32)
    SwitchToThread();
#else
    struct timespec ts = {0, 3000};
    nanosleep(&ts, 0);
#endif
}

static k_Task *k_task_find(k_Worker *w, k_Seen *seen, int spin) {
#ifdef K_RUNTIME_KONTUR
    return (k_Task *)(intptr_t)kr_task_find((k_int)(intptr_t)w,(k_int)(intptr_t)seen,spin);
#else

    k_Task *t = 0;
    if (K_LOAD(w->next) && (t = k_xchg_task(&w->next, 0)))
        return t;
    if ((t = k_rq_get(w)))
        return t;
    if (K_LOAD(k_tk.head)) {
        // (new tasks: up to 32 taken at once — fewer turns of the common lock)
        k_Task *more[32];
        int n = 0;
        pthread_mutex_lock(&k_tk.mu);
        t = k_task_pop(&k_tk.head, &k_tk.tail);
        while (t && n < 32 && k_tk.head && !w->helper)
            more[n++] = k_task_pop(&k_tk.head, &k_tk.tail);
        pthread_mutex_unlock(&k_tk.mu);
        for (int i = 0; i < n; i++)
            k_rq_put(w, more[i]);
        if (t)
            return t;
    }
    for (k_Worker *x = K_LOAD(k_tk.workers); x; x = x->link) {
        if (x == w)
            continue;
        if (k_rq_any(x) && (t = k_rq_steal(w, x)))
            return t;
        if (K_LOAD(x->next) && k_one()) {
            // (one queue: woken by another thread — the net's, the timers' — main takes it at once)
            k_Task *n = K_LOAD(x->next);
            if (n && k_cas_task(&x->next, n, 0))
                return n;
            continue;
        }
        if (K_LOAD(x->next)) {
            unsigned seq = K_LOAD(x->next_seq);
            if (seen->who != x || seen->seq != seq) {
                seen->who = x;
                seen->seq = seq;
                seen->at = spin;
            } else if (spin - seen->at > K_NEXT_STAYS) {
                k_Task *n = K_LOAD(x->next);
                if (n && K_LOAD(x->next_seq) == seq && k_cas_task(&x->next, n, 0))
                    return n;
            }
        }
    }
    return 0;

#endif
}

#if !defined(_WIN32)
// A new task's stack: a new one, while there are fewer than K_STACKS_MAX; then the next of them in
// turn that nobody runs on — the bytes of the task put aside there (if any) copied off it.
static k_Stack *k_stack_for(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return (k_Stack *)(intptr_t)kr_stack_for((k_int)(intptr_t)t);
#else

    for (int tried = 0;; tried++) {
        int n = K_LOAD(k_tk.nstacks);
        if (n < K_STACKS_MAX || (tried > n && n < 1024)) {
            pthread_mutex_lock(&k_tk.mu);
            k_Stack *s = k_tk.nstacks < 1024 ? k_stack_new(t) : 0;
            if (s)
                K_STORE(k_tk.nstacks, k_tk.nstacks + 1);
            pthread_mutex_unlock(&k_tk.mu);
            if (s)
                return s;
            n = K_LOAD(k_tk.nstacks);
        }
#ifdef __TINYC__
        pthread_mutex_lock(&k_atom_mu);
        unsigned i = k_tk.turn++;
        pthread_mutex_unlock(&k_atom_mu);
#else
        unsigned i = __atomic_fetch_add(&k_tk.turn, 1, __ATOMIC_RELAXED);
#endif
        k_Stack *s = k_tk.stacks[i % (unsigned)n];
        pthread_mutex_lock(&s->mu);
        if (!s->on) {
            s->on = t;
            k_Task *old = s->left;
            s->left = 0;
            pthread_mutex_unlock(&s->mu);
            if (old)
                k_stack_save(old);
            return s;
        }
        pthread_mutex_unlock(&s->mu); // (running: the next one)
    }

#endif
}

// (a task begun, going on) its stack: false — taken, the task waits in its queue
static bool k_stack_take(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return kr_stack_take((k_int)(intptr_t)t);
#else

    k_StackTask *full = k_stacked(t);
    k_Stack *s = full->st;
    pthread_mutex_lock(&s->mu);
    if (s->on && s->on != t) {
        full->st_next = 0;
        if (s->tail)
            k_stacked(s->tail)->st_next = t;
        else
            s->head = t;
        s->tail = t;
        pthread_mutex_unlock(&s->mu);
        return false;
    }
    s->on = t;
    k_Task *old = s->left;
    s->left = 0;
    pthread_mutex_unlock(&s->mu);
    if (old && old != t)
        k_stack_save(old);
    if (old != t && full->saved_n)
        k_stack_load(t);
    return true;

#endif
}

// (the task off its stack: put aside, or ended) the stack to the next waiting for it — returned:
// it's to be run
static k_Task *k_stack_leave(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return (k_Task *)(intptr_t)kr_stack_leave((k_int)(intptr_t)t);
#else

    k_StackTask *full = k_stacked(t);
    k_Stack *s = full->st;
    pthread_mutex_lock(&s->mu);
    s->left = t->done ? 0 : t;
    k_Task *next = s->head;
    if (next) {
        s->head = k_stacked(next)->st_next;
        if (!s->head)
            s->tail = 0;
    }
    s->on = next;
    pthread_mutex_unlock(&s->mu);
    return next;

#endif
}
#endif

// t, on w, till it ends or is put aside; then let go — or put aside (back in w's queue at once
// if woken meanwhile).
static void k_task_free(k_Task *t);

// (t to go on: on w's ring — a helper's thread to the new tasks' queue: its own isn't looked at
// while it doesn't wait)
static void k_task_back(k_Worker *w, k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_back((k_int)(intptr_t)w,(k_int)(intptr_t)t);
#else

    if (w->helper) {
        k_task_ready(0, t, false);
    } else {
        k_task_ready(w, t, false);
    }

#endif
}

static void k_task_run_on(k_Worker *w, k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_run_on((k_int)(intptr_t)w,(k_int)(intptr_t)t);
#else

#ifdef K_TASK_NETPOLL
    w->net_accepted = K_ACCEPT_NONE;
    w->net_closed = false;
#endif
    k_Task *after = 0;
    K_STORE_RELAXED(w->runs, w->runs + 1);
    bool in = k_task_enter(w, t, &after);
    K_STORE_RELAXED(w->runs, w->runs + 1);
    if (!in)
        return; // (it waits for its stack)
    if (after)
        k_task_back(w, after);
    if (t->done) {
        k_task_free(t);
        K_ADD(k_tk.live, -1);
        k_tk_check_end();
        return;
    }
    if (t->yielded) { // (gave way: to the end of the common queue — the others first)
        t->yielded = false;
        k_task_ready(0, t, false);
        return;
    }
    if (k_cas(&t->state, K_PARKING, K_PARKED)) {
        // (counted after: whoever wakes it counts it off first — so the count is never more
        // than are put aside, and "all of them wait" is never said too soon)
        K_ADD(k_tk.parked, 1);
        k_tk_check_end();
        return;
    }
    K_STORE_REL(t->state, K_RUNNING); // (woken while it was going: back at once)
    k_task_back(w, t);

#endif
}

#ifdef K_TASK_NETPOLL
static int k_current_cpu(void) {
#ifdef SYS_getcpu
    unsigned cpu;
    if (syscall(SYS_getcpu, &cpu, NULL, NULL) == 0)
        return (int)cpu + 1;
#endif
    return 0;
}

// Linux can start a new worker on the same CPU as its busy creator and keep
// both there for short I/O bursts. Start it elsewhere within its inherited
// mask when possible, then immediately return placement to the scheduler.
static void k_task_place_worker(int creator) {
#ifdef K_RUNTIME_KONTUR
    kr_task_place_worker(creator);
#else

    if (!creator || k_current_cpu() != creator)
        return;
    unsigned long allowed[16], other[16];
    long bytes = syscall(SYS_sched_getaffinity, 0, sizeof allowed, allowed);
    unsigned cpu = (unsigned)(creator - 1);
    size_t width = sizeof *allowed * 8;
    if (bytes <= 0 || cpu >= (size_t)bytes * 8)
        return;
    memcpy(other, allowed, (size_t)bytes);
    other[cpu / width] &= ~(1ul << (cpu % width));
    for (size_t i = 0; i < (size_t)bytes / sizeof *other; i++) {
        if (other[i]) {
            if (syscall(SYS_sched_setaffinity, 0, bytes, other) == 0)
                syscall(SYS_sched_setaffinity, 0, bytes, allowed);
            return;
        }
    }

#endif
}
#endif

static void *k_task_worker(void *arg) {
#ifdef K_RUNTIME_KONTUR
    kr_task_worker((k_int)(intptr_t)arg); return 0;
#else

    k_Worker *w = (k_Worker *)arg;
#ifdef K_TASK_NETPOLL
    k_task_place_worker(w->creator_cpu);
#endif
    k_thread_name("k-task");
    k_thread_precise();
    k_crash_stack();
    K_WK = w;
#if defined(_WIN32)
    w->ctx.fiber = ConvertThreadToFiber(0);
#endif
#ifdef K_TSAN_FIBER
    w->tsan = __tsan_get_current_fiber();
#endif
    for (;;) {
        k_Seen seen = {0, 0, 0};
        k_Task *t = k_task_find(w, &seen, 0);
        if (!t) {
            // (a while looking before sleeping: a task put back soon needs no waking — waking
            // a sleeping thread costs the system more than the hand-over itself. One looks at a
            // time: more only take the cores from those that work.)
            // (another's next: looked at now and then — it's that thread's own, in a moment; taken
            // only if it stays. Seen still there at the end: looked at till it's taken, or gone.)
            bool looks = K_LOAD(k_tk.spinning) == 0 && k_cas(&k_tk.spinning, 0, 1);
            // (a look every 16 turns only, at another's next every 64: what a busy thread writes at
            // every switch, read all the time from here, would make each of its writes wait for
            // this core. A few turns spinning, then short sleeps between looks (as Go's: a core
            // that spins takes from the busy one — in a VM two of them are often one core); then
            // asleep — another's next that stays is looked at again from there, every millisecond.)
            for (int spin = 1; looks && !t && spin < K_SPIN_ALL; spin++) {
                if ((spin & 15) == 0) {
                    bool stays = (spin & 63) == 0 && seen.who && K_LOAD(seen.who->next_seq) == seen.seq && K_LOAD(seen.who->next);
                    if (k_task_any(w, false) || (spin & 63) == 0 || (stays && spin - seen.at > K_NEXT_STAYS))
                        t = k_task_find(w, &seen, spin);
                }
                if (t)
                    break;
                if (spin < K_SPIN_FAST) {
                    k_pause();
                } else {
#ifdef K_TASK_NETPOLL
                    // A closed TCP stream cannot produce another read. After
                    // the short spin, leave the next wake to the listener or
                    // another ready task. The idle recheck below still runs.
                    if (w->net_closed)
                        break;
#endif
                    k_nap();
                    spin += 15; // (a nap counts as 16 turns: a look after each)
                }
            }
            if (looks)
                K_ADD(k_tk.spinning, -1);
            if (t && k_task_any(w, false))
                k_task_wakep(false); // (more to do: another one looks)
            if (!t) {
                // asleep — unless something came meanwhile (idle first, then a look: whoever
                // puts a task looks at idle after it; one of the two sees the other)
                k_lock(&w->mu);
                K_STORE(w->idle, true);
                K_ADD(k_tk.nidle, 1); // (then the look: one who puts a task and looks at nidle sees it)
                if (k_task_any(w, false)) {
                    k_unidle(w);
                    pthread_mutex_unlock(&w->mu);
                    continue;
                }
                if (k_task_any(w, true)) {
                    // (in another's next: its thread runs it in a moment — or, busy, it's taken
                    // from it after a while: woken to look again)
                    struct timespec at;
                    clock_gettime(CLOCK_REALTIME, &at);
                    at.tv_nsec += 1000000;
                    if (at.tv_nsec >= 1000000000) {
                        at.tv_sec++;
                        at.tv_nsec -= 1000000000;
                    }
                    pthread_cond_timedwait(&w->cv, &w->mu, &at);
                    k_unidle(w);
                }
                while (w->idle)
                    pthread_cond_wait(&w->cv, &w->mu);
                pthread_mutex_unlock(&w->mu);
                continue;
            }
        }
        k_task_run_on(w, t);
    }
    return 0;

#endif
}

// KONTUR_SEED=n (kontur test --seed n): one queue — every task on main, run while it waits (and
// at its end), one at a time, no task threads and no watch; which goes first, of the woken and
// the new ones, the seed says. The same seed — the same order each run: a test that fails on
// some order fails again, to be looked at.
static int k_one_ = -1;
static u64 k_one_rng;

static bool k_one(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_one();
#else

    if (k_one_ < 0) {
        const char *v = getenv("KONTUR_SEED");
        k_one_rng = v && *v ? (u64)strtoull(v, 0, 10) * 0x9E3779B97F4A7C15ull + 1 : 0;
        k_one_ = v && *v;
    }
    return k_one_;

#endif
}

// (read before main: once, by one thread — the tasks' threads only look)
static pthread_t k_one_main; // (main: the one thread the tasks run on then)
static int k_give_n; // (atomic)
#if defined(__GNUC__) || defined(__TINYC__)
__attribute__((constructor))
#endif
static void
k_one_init(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_one_init();
#else

    (void)k_one();
    k_one_main = pthread_self();
    if (k_one_ > 0)
        k_give_n = 1; // (the loops look: k_give — a turn, as the seed says)

#endif
}

// (one queue, and on main: the seed's coins are thrown here only — one thread, one order)
static bool k_one_here(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_one_here();
#else

    return k_one() && pthread_equal(pthread_self(), k_one_main);

#endif
}

// (the seed's next coin: ahead of the others, or after them)
static bool k_one_first(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_one_first();
#else

    k_one_rng ^= k_one_rng << 13;
    k_one_rng ^= k_one_rng >> 7;
    k_one_rng ^= k_one_rng << 17;
    return (k_one_rng >> 32) & 1;

#endif
}

// (k_tk.mu held)
static void *k_watch(void *unused);

static void k_task_add_worker(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_add_worker();
#else

    if (k_tk.nworkers == 0 && !getenv("KONTUR_NOGIVE")) {
        pthread_t th;
        pthread_attr_t a;
        pthread_attr_init(&a);
        pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
        pthread_create(&th, &a, k_watch, 0); // (none: tasks don't give way, nothing worse)
        pthread_attr_destroy(&a);
    }
    k_Worker *w = (k_Worker *)calloc(1, sizeof *w);
    if (!w)
        k_panic("task", "нет памяти");
#ifdef K_TASK_NETPOLL
    if (K_LOAD_RELAXED(k_net_runtime_active) && k_cpus() > 1)
        w->creator_cpu = k_current_cpu();
#endif
    pthread_mutex_init(&w->mu, 0);
    pthread_cond_init(&w->cv, 0);
    w->link = k_tk.workers;
    K_SET_HEAD(&k_tk.workers, w);
    K_STORE(k_tk.nworkers, k_tk.nworkers + 1);
    pthread_t th;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&th, &a, k_task_worker, w) != 0)
        k_panic("task", "поток для задач не запустился");
    pthread_attr_destroy(&a);

#endif
}

// (a thread that isn't a task's — main, a thread f(x)'s — waiting on a channel) its helper: what
// it runs the ready tasks on meanwhile (made once for the thread; in the list, not a task thread)
static k_Worker *k_helper(void) {
#ifdef K_RUNTIME_KONTUR
    return (k_Worker *)(intptr_t)kr_task_helper();
#else

    k_Worker *w = (k_Worker *)K_WK;
    if (w)
        return w;
    w = (k_Worker *)calloc(1, sizeof *w);
    if (!w)
        k_panic("task", "нет памяти");
    pthread_mutex_init(&w->mu, 0);
    pthread_cond_init(&w->cv, 0);
    w->helper = true;
    pthread_mutex_init(&w->wmu, 0);
    pthread_cond_init(&w->wcv, 0);
#if defined(_WIN32)
    w->ctx.fiber = IsThreadAFiber() ? GetCurrentFiber() : ConvertThreadToFiber(0);
#endif
#ifdef K_TSAN_FIBER
    w->tsan = __tsan_get_current_fiber();
#endif
    pthread_mutex_lock(&k_tk.mu);
    w->link = k_tk.workers;
    K_SET_HEAD(&k_tk.workers, w);
    pthread_mutex_unlock(&k_tk.mu);
    K_WK = w;
    return w;

#endif
}

static void k_task_free(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_life_free((k_int)(intptr_t)t);
#else

    if (!t->stepped) {
        k_StackTask *full = k_stacked(t);
        // (a stack of its own: what it had of it — its frame is where these would be otherwise)
#if defined(_WIN32)
        if (full->started)
            DeleteFiber(full->ctx.fiber);
#else
        k_pool_put(full->saved, full->saved_cap);
#endif
        k_pool_put(full->park, full->park_cap);
#ifdef K_TSAN_FIBER
        __tsan_destroy_fiber(full->tsan);
#endif
    }
    k_pool_put(t, (size_t)t->blocks * K_POOL_STEP);

#endif
}

static void k_task_start(k_Task *t);

// A task the compiler made into steps (its variables in its frame — no stack of its own)
static K_UNUSED void k_task_run_step(int (*step)(void *), void *frame) {
#ifdef K_RUNTIME_KONTUR
    kr_life_run((k_int)(intptr_t)step,(k_int)(intptr_t)frame,true);
#else

    k_Task *t = (k_Task *)((u8 *)frame - K_STEP_HEAD); // (k_frame_new_step's)
    t->step = step;
    t->stepped = true;
    k_task_start(t);

#endif
}

static K_UNUSED void k_task_run(void (*run)(void *), void *frame) {
#ifdef K_RUNTIME_KONTUR
    kr_life_run((k_int)(intptr_t)run,(k_int)(intptr_t)frame,false);
#else

    k_Task *t = (k_Task *)((u8 *)frame - K_TASK_HEAD); // (k_frame_new's)
    t->run = run;
    k_task_start(t);

#endif
}

// (made: to be run)
// (a task started, none of the task threads idle) one more of them, up to one a core — started
// by a task: main may not be there to help at all (waiting for ever, or busy with a game's loop);
// by main: up to one fewer, it runs them too while it waits
static void k_task_grow(int most) {
#ifdef K_RUNTIME_KONTUR
    kr_task_grow(most);
#else

    if (K_LOAD(k_tk.nworkers) >= most || k_one())
        return;
    pthread_mutex_lock(&k_tk.mu);
    bool add = true;
    for (k_Worker *x = k_tk.workers; x; x = x->link)
        if (!x->helper && K_LOAD(x->idle))
            add = false;
    if (add && k_tk.nworkers < most)
        k_task_add_worker();
    pthread_mutex_unlock(&k_tk.mu);

#endif
}

static void k_task_start(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_start((k_int)(intptr_t)t);
#else

    K_ADD(k_tk.live, 1);
    k_Worker *here = K_CUR ? (k_Worker *)K_WK : 0;
    if (here && !here->helper) {
        // (started by a task: on its thread's ring — an idle one takes from there)
        k_task_ready(here, t, false);
#ifdef K_TASK_NETPOLL
        // An accept loop can enqueue a burst before it waits. Keep small
        // batches local once the worker pool has grown. Tasks are stealable
        // immediately. The guard also covers an acceptor that keeps computing.
        if (here->net_accepted != K_ACCEPT_NONE) {
            k_AcceptHint accepted = here->net_accepted;
            here->net_accepted = K_ACCEPT_NONE;
            unsigned pending = here->rq_tail - K_RQ_LOAD(&here->rq_head);
            if (pending < K_NET_TASK_BATCH && !K_LOAD(k_tk.head) && K_LOAD(k_tk.nworkers) >= (int)k_cpus()) {
                k_net_guard_handoff(accepted);
                return;
            }
        }
#endif
        k_task_grow((int)k_cpus());
        k_task_wakep(false);
        return;
    }
    // (by main, a thread f(x)'s: on its helper's ring — the task threads take from it; one more
    // of them while none is idle, up to one a core with main: it runs them too, while it waits)
    k_Worker *hw = k_helper();
    // (its ring full — it makes them faster than they're run: one of them run here first, so
    // they don't pile up — a million waiting to start are a million blocks. Not in a lock: the
    // task might want it; not in a task's part.)
    if (K_RQ_LOAD(&hw->rq_tail) - K_RQ_LOAD(&hw->rq_head) >= K_RUNQ && !K_CUR && !k_tls()->locks && !K_PAR_IN) {
        k_Task *x = k_rq_get(hw);
        if (x)
            k_task_run_on(hw, x);
    }
    if (k_one_here() && k_one_first())
        k_task_ready(hw, t, true);
    else
        k_rq_put(hw, t);
    k_task_grow(k_cpus() > 1 ? (int)k_cpus() - 1 : 1);
    // A sustained backlog can grow while the one worker looking for
    // work is napping. Nudge an idle worker at most once per ringful.
    bool burst = hw->rq_tail - K_RQ_LOAD(&hw->rq_head) == 8 &&
                 hw->rq_tail - hw->last_wake >= K_RUNQ && K_LOAD(k_tk.nidle);
    if (burst)
        hw->last_wake = hw->rq_tail;
    k_task_wakep(burst);

#endif
}

// Woken: back to be run — next on this thread when a task (or main) woke it, else on its own.
// Not put aside yet (still going, or not even that): it just doesn't go. (One wakes it — the
// one that took its wait; a wait's one wake.)
static bool k_task_unpark(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_unpark((k_int)(intptr_t)t);
#else

    for (;;) {
        int s = K_LOAD(t->state);
        if (s == K_PARKED) {
            K_ADD(k_tk.parked, -1); // (first — see k_task_run_on)
            K_STORE_REL(t->state, K_RUNNING);
            return true;
        }
        if (s == K_WOKEN || k_cas(&t->state, s, K_WOKEN))
            return false;
    }

#endif
}

static void k_task_wake(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    kr_task_wake((k_int)(intptr_t)t);
#else

    if (!k_task_unpark(t))
        return;
    k_Worker *here = (k_Worker *)K_WK;
    if (!here)
        here = k_helper(); // (main, a thread f(x)'s: its own ring — no common lock for each)
        // (a helper's ring: taken from by the task threads — its next only it runs)
#ifdef K_TASK_NETPOLL
    k_NetDispatch *batch = here->net_dispatch;
    if (batch) {
        // The background poller has no local successor. Its entire
        // batch is stealable, with a single wake after publication.
        if (batch->local && !batch->next)
            batch->next = t;
        else {
            k_rq_put(here, t);
            batch->queued = true;
        }
        return;
    }
#endif
    k_task_ready(here, t, !here->helper);
    k_task_wakep(false); // (here may stay busy: someone looking can take it after a while)

#endif
}

// (in a task) put aside till woken — unless woken already
static void k_task_park(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_park();
#else

    k_Task *t = (k_Task *)K_CUR;
    if (!k_cas(&t->state, K_RUNNING, K_PARKING)) {
        K_STORE_REL(t->state, K_RUNNING);
        return;
    }
    k_task_leave(t);

#endif
}

// Giving way: a task holds its thread till it waits or ends — one that counts for long would keep
// the others in its thread's queue waiting. So every loop looks (K_GIVE: one read of k_give_n —
// how many threads are told to give way, mostly none); k_watch, every 10 ms, tells a thread on the
// same task as 10 ms before. A task with a stack of its own is put at the end of the common
// queue then; one with no stack can't be put aside in the middle of a step — the others run on
// top of it a while (up to 10 ms), then it goes on. Not in a lock (who waits for the lock would
// wait on it); main and a thread f(x)'s give way only in the tasks they run while they wait.
static K_UNUSED void k_give(void);
#define K_GIVE()                                                \
    do {                                                        \
        if (__builtin_expect(K_LOAD_RELAXED(k_give_n) != 0, 0)) \
            k_give();                                           \
    } while (0)

static i64 k_mono_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (i64)t.tv_sec * 1000000000 + (i64)t.tv_nsec;
}

#if defined(__GNUC__) && !defined(__TINYC__)
__attribute__((noinline, cold))
#endif
static void
k_one_turn(void);

static K_UNUSED void k_give(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_give();
#else

    if (k_one_ > 0) { // (one queue: no watch — every 1024 turns of a loop are a turn as a channel's)
        k_one_turn();
        return;
    }
    k_Worker *w = (k_Worker *)K_WK;
    if (!w || !k_cas(&w->give, 1, 0))
        return; // (another thread's turn)
    K_ADD(k_give_n, -1);
    k_Task *t = (k_Task *)K_CUR;
    if (!t || w->nested || k_tls()->locks || K_PAR_IN)
        return; // (parallel for: its part on this thread)
    if (!t->stepped) {
        t->yielded = true;
        k_task_leave(t); // (back here when its turn comes again — maybe on another thread)
        return;
    }
    w->nested = true;
    i64 until = k_mono_ns() + 10 * 1000 * 1000;
    k_Seen seen = {0, 0, 0};
    while (k_mono_ns() < until) {
        k_Task *o = k_task_find(w, &seen, 0);
        if (!o)
            break;
        k_task_run_on(w, o);
    }
    w->nested = false;
    K_CUR = t;

#endif
}

// (a task with no stack, at a loop's turn in its own body) told to give way: true — it does, by
// returning from its step (to the end of the common queue: k_task_run_on)
static K_UNUSED bool k_give_step(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_give_step();
#else

    if (k_one_ > 0) { // (one queue: every 1024 turns — back to the queue, if the seed says so)
        static unsigned turns;
        k_Task *t = (k_Task *)K_CUR;
        if ((++turns & 1023) != 0 || !t || k_tls()->locks || K_PAR_IN || !pthread_equal(pthread_self(), k_one_main))
            return false;
        k_Worker *w = (k_Worker *)K_WK;
        if (!w || w->nested || !k_task_any(w, true) || !k_one_first())
            return false;
        t->yielded = true;
        return true;
    }
    k_Worker *w = (k_Worker *)K_WK;
    if (!w || !k_cas(&w->give, 1, 0))
        return false;
    K_ADD(k_give_n, -1);
    k_Task *t = (k_Task *)K_CUR;
    if (!t || k_tls()->locks || K_PAR_IN)
        return false;
    t->yielded = true;
    return true;

#endif
}

// (one queue, KONTUR_SEED) a channel's send, recv, select — a turn: the others ready may go
// first, as the seed says. Else main, looking at a closed channel in a loop, would never let
// them (there are no other threads to run them). A task with a stack — to the end of the queue;
// one with no stack — the others run on top of it, as k_give does.
static K_UNUSED void k_one_turn(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_one_turn();
#else

    if (!k_one() || k_tls()->locks || K_PAR_IN || !pthread_equal(pthread_self(), k_one_main))
        return;
    k_Task *t = (k_Task *)K_CUR;
    k_Worker *w = t ? (k_Worker *)K_WK : k_helper();
    if (!w || w->nested || !k_task_any(w, true) || !k_one_first())
        return;
    if (t && !t->stepped) {
        t->yielded = true;
        k_task_leave(t);
        return;
    }
    k_Seen seen = {0, 0, 0};
    w->nested = t != 0;
    do {
        k_Task *o = k_task_find(w, &seen, 64);
        if (!o)
            break;
        k_task_run_on(w, o);
    } while (k_one_first());
    w->nested = false;
    if (t)
        K_CUR = t;

#endif
}

// (a thread of its own, from the first task thread on: looks every 10 ms; nothing running for a
// while — every 100 ms)
static void *k_watch(void *unused) {
#ifdef K_RUNTIME_KONTUR
    (void)unused; kr_task_watch(); return 0;
#else

    (void)unused;
    k_thread_name("k-watch");
    int quiet = 0;
    for (;;) {
        struct timespec at = {0, quiet > 10 ? 100 * 1000 * 1000 : 10 * 1000 * 1000};
        nanosleep(&at, 0);
        bool busy = false;
        for (k_Worker *x = K_LOAD(k_tk.workers); x; x = x->link) {
            unsigned r = K_LOAD_RELAXED(x->runs); // (main too, running tasks while it waits)
            if (r & 1) {
                busy = true;
                if (r == x->seen && k_cas(&x->give, 0, 1))
                    K_ADD(k_give_n, 1);
            }
            x->seen = r;
        }
        quiet = busy ? 0 : quiet + 1;
    }
    return 0;

#endif
}

// A timer (or an OS thread) can wake a task between the parked and
// threads loads. It decrements parked before dropping its thread count.
// Recheck both task counts after seeing no possible waker, so we cannot
// combine a parked task before that handoff with a finished timer after it.
static bool k_tasks_stalled(int allowed_threads, bool ending) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_stalled(allowed_threads,ending);
#else

    int live = K_LOAD(k_tk.live);
    if ((ending && !live) || live != K_LOAD(k_tk.parked))
        return false;
    if (K_LOAD(k_tk.threads) > allowed_threads)
        return false;
    return live == K_LOAD(k_tk.parked) && live == K_LOAD(k_tk.live);

#endif
}

// The program's end: every task done. All put aside on channels, and no thread to send:
// they'd wait for ever — said so.
static K_UNUSED void k_task_wait_all(void) {
#ifdef K_RUNTIME_KONTUR
    kr_task_wait_all();
#else

    if (k_one()) {
        // (one queue: main runs what's left itself)
        k_Worker *hw = k_helper();
        k_Seen seen = {0, 0, 0};
        while (K_LOAD(k_tk.live) > 0) {
            k_Task *rt = k_task_find(hw, &seen, 64);
            if (rt) {
                k_task_run_on(hw, rt);
                continue;
            }
            if (k_tasks_stalled(0, true))
                k_panic("task", "задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)");
            k_pause();
        }
    }
    pthread_mutex_lock(&k_tk.mu);
    K_STORE(k_tk.ending, 1); // (from now on, whoever stops tells — it looks at ending after its count)
    while (K_LOAD(k_tk.live) > 0) {
        if (k_tasks_stalled(0, true)) {
            pthread_mutex_unlock(&k_tk.mu);
            k_panic("task", "задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)");
        }
        pthread_cond_wait(&k_tk.done, &k_tk.mu);
    }
    pthread_mutex_unlock(&k_tk.mu);

#endif
}

static K_UNUSED void k_threads_begin(void) {
    K_ADD(k_tk.threads, 1);
}

static K_UNUSED void k_threads_end(void) {
    k_pool_flush();
    K_ADD(k_tk.threads, -1);
    k_tk_check_end();
}

// An active select case doubles as its queue entry. Only parked cases
// have links. Stackful waits keep a copy off the stack, steps use the
// existing case in the frame. A select registers one case per queue entry.
typedef struct k_Sel {
    struct k_Chan *ch;
    void *val;
    bool send, ok; // ok means a send or receive completed
    bool hand;     // direct transfer to or from a waiting case
    bool queued;
    int claim;     // positive: one-based index, 0: sole waiter, -1: direct task
    union {
        struct k_Waiter *w;
        k_Task *task; // a stackless task with no other cases needs no arbitration
    };
    struct k_Sel *next, *prev;
} k_Sel;

// Who waits in a select (a send, a recv): a task (put aside) or a thread. Whoever lets one of
// its cases go takes it first (woke: 0 → the case + 1, one compare-and-set: of all its
// channels, one only), does the case for it, and wakes it — one wake, no one else.
typedef struct k_Waiter {
    k_Task *task;
    int woke;
} k_Waiter;

// (a thread: it looks a while, then sleeps on its helper's wcv; sig — woken, done — the waker
// has let it go)
typedef struct {
    k_Waiter w;
    struct k_Worker *hw;
    int sleeping, sig, done;
} k_ThreadWaiter;

typedef struct {
    k_Sel *head, *tail;
    int n; // how many wait in it (atomic: looked at without the lock — after a value went in or out)
} k_WaitQ;

// A channel: room for cap values of size bytes, shared by whoever holds it (refs); what's sent
// is moved in, what's received moved out. The values: a ring of slots, each with its number
// (Vyukov's queue): a send takes the next place (tail), a receive the next value (head) — each
// a compare-and-set of its own counter, no lock; the sender's and the receiver's counters on
// lines of their own, so one sending and one receiving don't take a line from each other. The
// lock is only for waiting: whoever waits is in a queue (and counted); whoever puts a value in
// (takes one out) then looks at the count and wakes one to look again. (TinyCC: no atomics —
// the ring under the lock too.)
typedef struct k_Chan {
    // Finishing tasks drop their clones while other threads keep using the
    // ring. Keep that write traffic off its metadata and the wait-queue lock.
    int refs;
    K_LINE(ref_pad);
    size_t size, stride; // (a slot: its number, then the value)
    size_t cap; // how many values it holds
    size_t slots, mask; // (the ring: cap slots, at least 2 — the queue needs two; mask: slots - 1 for a power of two, else 0)
    int closed; // (atomic)
    k_Mu mu;
    k_WaitQ recvq, sendq; // (a sender waits only when it's full, a receiver only when it's empty)
    K_LINE(pad0);
    size_t tail; // the next place to send into (atomic)
    K_LINE(pad1);
    size_t head; // the next value to receive (atomic)
    K_LINE(pad2);
    unsigned char data[];
} k_Chan;

#ifdef __TINYC__
#define K_CH_LOCK(c) k_mu_lock(&(c)->mu)
#define K_CH_UNLOCK(c) k_mu_unlock(&(c)->mu)
#define K_RLOAD(x) (x)
#define K_RSTORE(x, v) ((x) = (v))

static bool k_casz(size_t *p, size_t old, size_t v) {
    if (*p != old)
        return false;
    *p = v;
    return true;
}
#else
#define K_CH_LOCK(c) ((void)0)
#define K_CH_UNLOCK(c) ((void)0)
#define K_RLOAD(x) __atomic_load_n(&(x), __ATOMIC_ACQUIRE)
#define K_RSTORE(x, v) __atomic_store_n(&(x), (v), __ATOMIC_RELEASE)

static bool k_casz(size_t *p, size_t old, size_t v) {
    return __atomic_compare_exchange_n(p, &old, v, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}
#endif

#define K_RSLOT(c, pos) ((c)->data + ((c)->mask ? (pos) & (c)->mask : (pos) % (c)->slots) * (c)->stride)
#define K_RSEQ(slot) (*(size_t *)(slot))

/* A frequent channel value is one int or handle. memcpy permits an
 * unaligned destination and preserves the aliasing rules for every type. */
static inline void k_chan_copy(void *dst, const void *src, size_t size) {
    if (size == 8)
        memcpy(dst, src, 8);
    else
        memcpy(dst, src, size);
}

// A value in, if there's room (the ring's own lock-free step).
static bool k_ring_push(k_Chan *c, const void *v) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_ring_push((k_int)(intptr_t)c,(k_int)(intptr_t)v);
#else

    size_t pos = K_RLOAD(c->tail);
    for (;;) {
        unsigned char *slot = K_RSLOT(c, pos);
        size_t seq = K_RLOAD(K_RSEQ(slot));
        intptr_t dif = (intptr_t)(seq - pos);
        if (dif == 0) {
            if (c->cap < c->slots && pos - K_RLOAD(c->head) >= c->cap)
                return false; // (room for one: full)
            if (k_casz(&c->tail, pos, pos + 1)) {
                k_chan_copy(slot + sizeof(size_t), v, c->size);
                K_RSTORE(K_RSEQ(slot), pos + 1);
                return true;
            }
            pos = K_RLOAD(c->tail);
        } else if (dif < 0) {
            return false; // (full)
        } else {
            pos = K_RLOAD(c->tail);
        }
    }

#endif
}

// The first value out, if there is one.
static bool k_ring_pop(k_Chan *c, void *out) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_ring_pop((k_int)(intptr_t)c,(k_int)(intptr_t)out);
#else

    size_t pos = K_RLOAD(c->head);
    for (;;) {
        unsigned char *slot = K_RSLOT(c, pos);
        size_t seq = K_RLOAD(K_RSEQ(slot));
        intptr_t dif = (intptr_t)(seq - (pos + 1));
        if (dif == 0) {
            if (k_casz(&c->head, pos, pos + 1)) {
                k_chan_copy(out, slot + sizeof(size_t), c->size);
                K_RSTORE(K_RSEQ(slot), pos + c->slots);
                return true;
            }
            pos = K_RLOAD(c->head);
        } else if (dif < 0) {
            return false; // (empty)
        } else {
            pos = K_RLOAD(c->head);
        }
    }

#endif
}

// (a value there now)
static bool k_ring_ready(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_ring_ready((k_int)(intptr_t)c);
#else

    size_t pos = K_RLOAD(c->head);
    return K_RLOAD(K_RSEQ(K_RSLOT(c, pos))) == pos + 1;

#endif
}

static void k_q_push(k_WaitQ *q, k_Sel *n) {
#ifdef K_RUNTIME_KONTUR
    kr_chan_q_push((k_int)(intptr_t)q,(k_int)(intptr_t)n);
#else

    n->next = 0;
    n->prev = q->tail;
    if (q->tail)
        q->tail->next = n;
    else
        q->head = n;
    q->tail = n;
    n->queued = true;
    // All queue writers hold c->mu. Publish a count for lock-free observers;
    // the enqueue/recheck fence still pairs with k_chan_notify.
    K_STORE_REL(q->n, K_LOAD_RELAXED(q->n) + 1);

#endif
}

static void k_q_del(k_WaitQ *q, k_Sel *n) {
#ifdef K_RUNTIME_KONTUR
    kr_chan_q_del((k_int)(intptr_t)q,(k_int)(intptr_t)n);
#else

    if (!n->queued)
        return;
    if (n->prev)
        n->prev->next = n->next;
    else
        q->head = n->next;
    if (n->next)
        n->next->prev = n->prev;
    else
        q->tail = n->prev;
    n->queued = false;
    K_STORE_REL(q->n, K_LOAD_RELAXED(q->n) - 1);

#endif
}

// (c->mu held) the first in q still waiting, taken (those another channel took meanwhile are
// only let out of the queue). 0: nobody.
static k_Sel *k_q_take(k_WaitQ *q, k_Waiter *registering) {
#ifdef K_RUNTIME_KONTUR
    return (k_Sel *)(intptr_t)kr_chan_q_take((k_int)(intptr_t)q,(k_int)(intptr_t)registering);
#else

    for (k_Sel *n; (n = q->head);) {
        // A select can contain both directions of the same chan(0).
        // During the recheck all its locks are held, so its entries are
        // the last ones here. It cannot rendezvous with itself.
        if (registering && n->claim > 0 && n->w == registering)
            return NULL;
        k_q_del(q, n);
        // A single case has no competing queue. Only this lock can claim it.
        if (n->claim < 0)
            return n;
        if (n->claim == 0) {
            K_STORE_REL(n->w->woke, 1);
            return n;
        }
        if (k_cas(&n->w->woke, 0, n->claim))
            return n;
    }
    return 0;

#endif
}

// Shared by channel queues and direct OS-thread socket waits.
static void k_thread_waiter_wake(k_ThreadWaiter *tw) {
    K_STORE(tw->sig, 1);
    if (K_LOAD(tw->sleeping)) { // (it looks at sig after sleeping is set: one of the two sees the other)
        pthread_mutex_lock(&tw->hw->wmu);
        pthread_cond_signal(&tw->hw->wcv);
        pthread_mutex_unlock(&tw->hw->wmu);
    }
    K_STORE_REL(tw->done, 1);
}

// Only channel queues own k_Sel records. Do not touch the case after waking.
static void k_case_wake(k_Sel *s) {
    if (s->claim < 0)
        k_task_wake(s->task);
    else if (s->w->task)
        k_task_wake(s->w->task);
    else
        k_thread_waiter_wake((k_ThreadWaiter *)s->w);
}

// After a value went in (recvs) or came out: one waiting for that is woken to look again.
// (The count is looked at after the value moved, the waiter looks at the ring after it's
// counted: one of the two sees the other — no wake is lost.) A value came out and one waits to
// send: its value into the room there now — it wakes with its send done (Go's), not to try
// again among the others.
static void k_chan_notify(k_Chan *c, bool recvs) {
#ifdef K_RUNTIME_KONTUR
    kr_chan_notify((k_int)(intptr_t)c,recvs);
#else

    K_FENCE();
    k_WaitQ *q = recvs ? &c->recvq : &c->sendq;
    if (!__builtin_expect(K_LOAD(q->n), 0))
        return;
    k_mu_lock(&c->mu);
    k_Sel *n = k_q_take(q, NULL);
    bool put = n && !recvs && !K_LOAD(c->closed) && k_ring_push(c, n->val);
    if (put)
        n->ok = n->hand = true;
    // A queued sender refilled the slot under the same lock that guards
    // receiver registration and its ring recheck. Claim a waiting receiver
    // now. A later registration will already see the refill.
    k_Sel *receiver = put ? k_q_take(&c->recvq, NULL) : 0;
    k_mu_unlock(&c->mu);
    if (n)
        k_case_wake(n);
    if (receiver)
        k_case_wake(receiver);

#endif
}

// A send to one already waiting to receive: the value straight to it (none in the ring before
// it — so the order stays), no second look for it. False: nobody waits (or the ring has some).
static bool k_chan_hand(k_Chan *c, const void *v) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_hand((k_int)(intptr_t)c,(k_int)(intptr_t)v);
#else

    if (!__builtin_expect(K_LOAD(c->recvq.n), 0))
        return false;
    k_mu_lock(&c->mu);
    k_Sel *n = !k_ring_ready(c) ? k_q_take(&c->recvq, NULL) : 0;
    if (n) {
        k_chan_copy(n->val, v, c->size);
        n->ok = true;
    }
    k_mu_unlock(&c->mu);
    if (n)
        k_case_wake(n);
    return n != 0;

#endif
}

K_RUNTIME_EXPORT k_int kr_chan_new(u64,k_int,k_int);
K_RUNTIME_EXPORT k_int kr_chan_ref(k_int);
K_RUNTIME_EXPORT bool kr_chan_unref(k_int);
static K_UNUSED k_Chan *k_chan_new(size_t size, k_int cap, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (k_Chan *)(intptr_t)kr_chan_new((u64)size,cap,(k_int)(intptr_t)where);
#else

    if (cap < 0)
        k_panic(where, "у канала места меньше нуля: chan[T](0) — без места (отдаёт из рук в руки), chan[T](n) — на n значений");
    if (size > SIZE_MAX - sizeof(size_t) - 7)
        k_panic(where, "слишком большой элемент канала");
    size_t stride = (sizeof(size_t) + size + 7) & ~(size_t)7;
    u64 count = cap < 2 ? 2 : (u64)cap;
    if (count > (SIZE_MAX - sizeof(k_Chan)) / stride)
        k_panic(where, "слишком большая ёмкость канала");
    size_t slots = (size_t)count;
    k_Chan *c = (k_Chan *)k_alloc(sizeof(k_Chan) + stride * slots);
    memset(c, 0, sizeof(k_Chan));
    k_mu_init(&c->mu);
    c->size = size;
    c->stride = stride;
    c->cap = (size_t)cap;
    c->slots = slots;
    c->mask = (slots & (slots - 1)) == 0 ? slots - 1 : 0;
    for (size_t i = 0; i < slots; i++)
        K_RSEQ(c->data + i * stride) = i;
    c->refs = 1;
    return c;

#endif
}

// The case now, if it can go (the ring's step, no lock needed): 1 — it went (*note: whom to
// tell — 1 those that wait to receive, 2 to send), 0 — not now, -1 — a send into a closed
// channel.
K_RUNTIME_EXPORT k_int kr_chan_go(k_int,k_int,k_int,k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_closed(k_int);
K_RUNTIME_EXPORT void kr_chan_close(k_int);
static int k_chan_go(k_Chan *c, k_Sel *s, int *note, k_Sel **wake, k_Waiter *registering) {
#ifdef K_RUNTIME_KONTUR
    return (int)kr_chan_go((k_int)(intptr_t)c,(k_int)(intptr_t)s,(k_int)(intptr_t)note,(k_int)(intptr_t)wake,(k_int)(intptr_t)registering);
#else

    if (c->cap == 0 && !K_LOAD(c->closed)) {
        // chan(0): from hand to hand — one waiting on the other side takes it (or gives it)
        k_Sel *n = k_q_take(s->send ? &c->recvq : &c->sendq, registering);
        if (n) {
            if (s->send) {
                k_chan_copy(n->val, s->val, c->size);
                n->ok = true;
            } else {
                k_chan_copy(s->val, n->val, c->size);
                n->ok = n->hand = true;
            }
            s->ok = s->hand = true;
            *wake = n;
            *note = 3;
            return 1;
        }
        return 0;
    }
    if (s->send) {
        if (K_LOAD(c->closed))
            return -1;
        if (!k_ring_push(c, s->val))
            return 0;
        s->ok = true;
        *note = 1;
        return 1;
    }
    if (k_ring_pop(c, s->val)) {
        s->ok = true;
        *note = 2;
        return 1;
    }
    if (K_LOAD(c->closed)) {
        // (closed: what was sent before it still comes out first)
        if (k_ring_pop(c, s->val)) {
            s->ok = true;
            *note = 2;
        } else {
            s->ok = false;
        }
        return 1;
    }
    return 0;

#endif
}

// (a value in it now — or it's closed, nothing to come: h.ready())
K_RUNTIME_EXPORT k_int kr_select_first(k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_has(k_int);
K_RUNTIME_EXPORT bool kr_chan_try_recv(k_int,k_int,k_int);
K_RUNTIME_EXPORT bool kr_select_try(k_int,k_int);
K_RUNTIME_EXPORT k_int kr_select_blocking(k_int,k_int,bool,k_int,k_int);
K_RUNTIME_EXPORT k_int kr_select(k_int,k_int,bool,k_int,k_int);
K_RUNTIME_EXPORT k_int kr_select_one_step(k_int,k_int,bool,k_int);
K_RUNTIME_EXPORT k_int kr_select_step(k_int,k_int,k_int,bool,k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_send(k_int,k_int,k_int,k_int);
K_RUNTIME_EXPORT bool kr_chan_recv(k_int,k_int,k_int,k_int);
static K_UNUSED bool k_chan_has(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_has((k_int)(intptr_t)c);
#else

    k_one_turn(); // (a loop asking ready() — the one it waits for gets its turn)
    if (c->cap == 0)
        return K_LOAD(c->sendq.n) > 0 || K_LOAD(c->closed); // (chan(0): one waits to send)
    K_CH_LOCK(c);
    bool r = k_ring_ready(c) || K_LOAD(c->closed);
    K_CH_UNLOCK(c);
    return r;

#endif
}

// try_recv: a value if there is one now (false: none now, or closed).
static K_UNUSED bool k_chan_try_recv(k_Chan *c, void *out) {
#ifdef K_RUNTIME_KONTUR
    k_Sel selection = {c,out,false,false}; return kr_chan_try_recv((k_int)(intptr_t)c,(k_int)(intptr_t)out,(k_int)(intptr_t)&selection);
#else

    k_one_turn();
    if (c->cap == 0) { // (chan(0): from one waiting to send, if there is one)
        k_Sel s = {c, out, false, false};
        k_Sel *wake = NULL;
        int note = 0;
        k_mu_lock(&c->mu);
        int r = !K_LOAD(c->closed) ? k_chan_go(c, &s, &note, &wake, NULL) : 0;
        k_mu_unlock(&c->mu);
        if (note == 3)
            k_case_wake(wake);
        return r > 0 && s.ok;
    }
    K_CH_LOCK(c);
    bool got = k_ring_pop(c, out);
    K_CH_UNLOCK(c);
    if (got)
        k_chan_notify(c, false);
    return got;

#endif
}

// (its last holder: what's left in it, without waiting)
static K_UNUSED bool k_chan_take_left(k_Chan *c, void *out) {
    return k_ring_pop(c, out);
}

static K_UNUSED bool k_chan_closed(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_closed((k_int)(intptr_t)c);
#else

    return K_LOAD(c->closed) != 0;

#endif
}

// close: whoever waits on it looks again — a receiver gets what's left, then nothing; a sender
// its panic.
static K_UNUSED void k_chan_close(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    kr_chan_close((k_int)(intptr_t)c);
#else

    k_Sel *all = 0, *n;
    k_mu_lock(&c->mu);
    K_STORE(c->closed, 1);
    while ((n = k_q_take(&c->recvq, NULL)) || (n = k_q_take(&c->sendq, NULL))) {
        n->next = all; // (out of the queue: its link is free)
        all = n;
    }
    k_mu_unlock(&c->mu);
    while (all) {
        n = all;
        all = n->next; // (before the wake: after it, it may be gone)
        k_case_wake(n);
    }

#endif
}

// (a case now, if it can go: sent / got one / closed)
static bool k_sel_try(k_Sel *s, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return kr_select_try((k_int)(intptr_t)s,(k_int)(intptr_t)where);
#else

    k_Chan *c = s->ch;
    k_Sel *wake = NULL;
    int note = 0;
    if (s->send && !K_LOAD(c->closed) && k_chan_hand(c, s->val)) {
        s->ok = s->hand = true;
        return true;
    }
    int r;
    if (c->cap == 0) { // (chan(0): the queues of those waiting — under the lock itself)
        k_mu_lock(&c->mu);
        r = k_chan_go(c, s, &note, &wake, NULL);
        k_mu_unlock(&c->mu);
    } else {
        K_CH_LOCK(c);
        r = k_chan_go(c, s, &note, &wake, NULL);
        K_CH_UNLOCK(c);
    }
    if (r < 0)
        k_panic(where, "send в закрытый канал");
    if (note == 3)
        k_case_wake(wake);
    else if (note)
        k_chan_notify(c, note == 1);
    return r > 0;

#endif
}

// (not in a task: a thread — main, a thread f(x)'s) waits till w is woken. If nothing runs that
// could send (or take), it'd wait for nothing — said so. Meanwhile it runs the ready tasks itself.
K_RUNTIME_EXPORT void kr_wait_thread_run(k_int,k_int);
K_RUNTIME_EXPORT void kr_wait_thread(k_int,k_int);
K_RUNTIME_EXPORT void kr_wait_net_leave_driver(k_int,bool);

static void k_wait_thread_run(k_ThreadWaiter *w, const char *where) {
#ifdef K_RUNTIME_KONTUR
    kr_wait_thread_run((k_int)(intptr_t)w,(k_int)(intptr_t)where);
#else

    bool none = k_tasks_stalled(0, false);
    // (unless it was woken already: the one that sent may have stopped just after)
    if (none && !K_LOAD(w->sig))
        k_panic(where, "ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда");
    // (a while looking before sleeping, as the tasks' threads do — and meanwhile running the
    // ready tasks: the one that answers, right here, with no thread to wake)
    k_Worker *hw = w->hw;
    k_Seen seen = {0, 0, 0};
    if (k_one() && pthread_equal(pthread_self(), k_one_main)) {
        // (one queue: it runs them all — till one answers; none ready and none to come: stuck)
        while (!K_LOAD(w->sig)) {
            k_Task *rt = k_task_find(hw, &seen, 64);
            if (rt) {
                k_task_run_on(hw, rt);
                continue;
            }
            if (k_tasks_stalled(0, false) && !K_LOAD(w->sig))
                k_panic(where, "ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда");
            k_pause();
        }
        while (!K_LOAD(w->done))
            k_pause();
        return;
    }
    for (int spin = 0; spin < 4000 && !K_LOAD(w->sig); spin++) {
        k_Task *rt = k_task_any(hw, false) || (spin & 15) == 0 ? k_task_find(hw, &seen, spin) : 0;
        if (rt) {
            k_task_run_on(hw, rt);
            spin = 0;
            continue;
        }
        k_pause();
    }
    if (!K_LOAD(w->sig)) {
        K_ADD(k_tk.blocked, 1); // (asleep: a thread that waits — the watch below counts them)
        // (asleep: what's ready here goes to the others first)
        k_Task *mine[K_RUNQ + 1];
        unsigned nm = 0;
        k_Task *x = k_xchg_task(&hw->next, 0);
        if (x)
            mine[nm++] = x;
        while (nm < K_RUNQ + 1 && (x = k_rq_get(hw)))
            mine[nm++] = x;
        if (nm) {
            k_tk_put_list(mine, nm);
            k_task_wakep(true);
        }
        // (looked at again while waiting: the tasks may all have stopped since — then nobody is
        // left to send; twice in a row, so a wake on its way isn't taken for that)
        pthread_mutex_lock(&hw->wmu);
        K_STORE(w->sleeping, 1);
        int stuck = 0;
        while (!K_LOAD(w->sig)) {
            struct timespec at;
            clock_gettime(CLOCK_REALTIME, &at);
            at.tv_nsec += 100000000;
            if (at.tv_nsec >= 1000000000) {
                at.tv_sec++;
                at.tv_nsec -= 1000000000;
            }
            if (pthread_cond_timedwait(&hw->wcv, &hw->wmu, &at) == 0 || K_LOAD(w->sig))
                continue;
            bool none = k_tasks_stalled(K_LOAD(k_tk.blocked) - 1, false);
            stuck = none ? stuck + 1 : 0;
            if (stuck >= 2) {
                pthread_mutex_unlock(&hw->wmu);
                k_panic(where, "ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда");
            }
        }
        pthread_mutex_unlock(&hw->wmu);
        K_ADD(k_tk.blocked, -1);
    }
    while (!K_LOAD(w->done))
        k_pause(); // (the waker is done with w)

#endif
}

#ifdef K_TASK_NETPOLL
// While a helper drives a wait it will consume its local successor. Returning
// to arbitrary user code gives any remaining successor back to the scheduler.
static void k_net_leave_driver(k_Worker *w, bool previous) {
#ifdef K_RUNTIME_KONTUR
    kr_wait_net_leave_driver((k_int)(intptr_t)w,previous);
#else

    w->net_driving = previous;
    if (!previous && w->net_handoff) {
        w->net_handoff = false;
        k_Task *next = k_xchg_task(&w->next, NULL);
        if (next)
            k_task_ready(NULL, next, false);
    }

#endif
}
#endif

static void k_wait_thread(k_ThreadWaiter *w, const char *where) {
#ifdef K_RUNTIME_KONTUR
    kr_wait_thread((k_int)(intptr_t)w,(k_int)(intptr_t)where);
#else

#ifdef K_TASK_NETPOLL
    bool previous = w->hw->net_driving;
    w->hw->net_driving = true;
#endif
    k_wait_thread_run(w, where);
#ifdef K_TASK_NETPOLL
    k_net_leave_driver(w->hw, previous);
#endif

#endif
}

// Explicit selects have a counter at their source site. Only internal
// waits expanded with group cancellation cases use the shared fallback.
static unsigned k_select_first(unsigned *rotation, int n) {
#ifdef K_RUNTIME_KONTUR
    return (unsigned)kr_select_first((k_int)(intptr_t)rotation,n);
#else

    if (n <= 1)
        return 0;
    static unsigned internal_rotation;
    if (!rotation)
        rotation = &internal_rotation;
#ifdef __TINYC__
    pthread_mutex_lock(&k_atom_mu);
    unsigned ticket = (*rotation)++;
    pthread_mutex_unlock(&k_atom_mu);
#else
    unsigned ticket = __atomic_fetch_add(rotation, 1u, __ATOMIC_RELAXED);
#endif
    return ticket % (unsigned)n;

#endif
}

// Channel and socket registrations must outlive the transient task stack.
static u8 *k_task_park_space(k_StackTask *me, size_t bytes) {
    if (me->park_cap < bytes) {
        k_pool_put(me->park, me->park_cap);
        me->park_cap = (unsigned)k_pool_size(bytes);
        me->park = (u8 *)k_pool_get(me->park_cap);
    }
    return me->park;
}

// Select the first ready case in the rotation. If the select parks, retry
// from the same starting case when woken.
static int k_select_(k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (int)kr_select_blocking((k_int)(intptr_t)cs,n,has_default,(k_int)(intptr_t)rotation,(k_int)(intptr_t)where);
#else

    for (int i = 0; i < n; i++) {
        if (!cs[i].ch)
            k_panic(where, "канал не создан: chan[T](n)");
        cs[i].ok = false;
    }
    k_one_turn();
    unsigned start = k_select_first(rotation, n);
    // (what the channels look at while it waits — the waiter, its places in their queues, where a
    // value handed to it goes: off its stack, which may be another task's by then — k_Stack)
    u8 *park = 0;
    bool park_own = false; // (a thread's: let go at the end; a task keeps its own)
    k_Waiter *w = 0;
    k_Sel *sels = 0;
    k_Chan **locks = 0;
    int nl = 0;
    int woken_by = -1; // (the case whose channel woke it: told on if another case went instead)
    for (;;) {
        for (int k = 0; k < n; k++) {
            int i = (int)((start + (unsigned)k) % (unsigned)n);
            if (k_sel_try(&cs[i], where)) {
                // (woken for a value / a place it didn't take: whoever else waits for it is told)
                if (woken_by >= 0 && (woken_by != i || cs[i].hand))
                    k_chan_notify(cs[woken_by].ch, !cs[woken_by].send);
                if (park_own)
                    free(park);
                return i;
            }
        }
        if (has_default)
            return -1;
        if (k_tls()->locks)
            k_panic(where, "ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите");
        if (!park) {
            size_t at = (sizeof(k_ThreadWaiter) + 15) & ~(size_t)15; // (a task's too: a thread's is the larger)
            size_t at_sels = at;
            at += sizeof(k_Sel) * (size_t)n;
            size_t at_locks = at = (at + 15) & ~(size_t)15;
            at += sizeof(k_Chan *) * (size_t)n;
            size_t at_vals = at = (at + 15) & ~(size_t)15;
            for (int i = 0; i < n; i++)
                at += (cs[i].ch->size + 15) & ~(size_t)15;
            k_Task *cur = (k_Task *)K_CUR;
            if (!cur || cur->stepped) {
                park = (u8 *)k_alloc(at);
                park_own = true;
            } else {
                park = k_task_park_space(k_stacked(cur), at);
            }
            w = (k_Waiter *)park;
            sels = (k_Sel *)(park + at_sels);
            locks = (k_Chan **)(park + at_locks);
            // (a send's value too: whoever receives may put it in the ring while it waits)
            for (int i = 0; i < n; i++) {
                sels[i] = cs[i];
                sels[i].val = park + at_vals;
                if (cs[i].send)
                    memcpy(sels[i].val, cs[i].val, cs[i].ch->size);
                at_vals += (cs[i].ch->size + 15) & ~(size_t)15;
            }
            // (all its channels locked, in the order of their addresses — two selects never each
            // hold one the other wants; each once)
            for (int i = 0; i < n; i++) {
                k_Chan *c = cs[i].ch;
                int at = nl;
                while (at > 0 && locks[at - 1] > c)
                    at--;
                if (at > 0 && locks[at - 1] == c)
                    continue;
                memmove(locks + at + 1, locks + at, sizeof(k_Chan *) * (size_t)(nl - at));
                locks[at] = c;
                nl++;
            }
        }
        w->woke = 0;
        w->task = (k_Task *)K_CUR;
        if (!w->task) {
            k_ThreadWaiter *tw = (k_ThreadWaiter *)w;
            tw->hw = k_helper();
            tw->sleeping = tw->sig = tw->done = 0;
        }
        for (int i = 0; i < nl; i++)
            k_mu_lock(&locks[i]->mu);
        for (int i = 0; i < n; i++) {
            sels[i].ok = false;
            sels[i].w = w;
            sels[i].claim = n == 1 ? 0 : i + 1;
            k_q_push(cs[i].send ? &cs[i].ch->sendq : &cs[i].ch->recvq, &sels[i]);
        }
        K_FENCE(); // (counted — then a look at the rings: see k_chan_notify)
        k_Sel *wake = NULL;
        int got = -1, r = 0, note = 0;
        for (int k = 0; k < n && !r; k++) {
            got = (int)((start + (unsigned)k) % (unsigned)n);
            r = k_chan_go(cs[got].ch, &cs[got], &note, &wake, w);
        }
        if (r) {
            for (int i = 0; i < n; i++)
                k_q_del(cs[i].send ? &cs[i].ch->sendq : &cs[i].ch->recvq, &sels[i]);
        }
        for (int i = nl - 1; i >= 0; i--)
            k_mu_unlock(&locks[i]->mu);
        if (r) {
            if (r < 0)
                k_panic(where, "send в закрытый канал");
            if (note == 3)
                k_case_wake(wake);
            else if (note)
                k_chan_notify(cs[got].ch, note == 1);
            if (woken_by >= 0 && woken_by != got)
                k_chan_notify(cs[woken_by].ch, !cs[woken_by].send);
            if (park_own)
                free(park);
            return got;
        }
        if (w->task)
            k_task_park(); // (back here when woken)
        else
            k_wait_thread((k_ThreadWaiter *)w, where);
        woken_by = K_LOAD(w->woke) - 1;
        // (out of the other channels' queues — the one that woke it took it out of its own)
        for (int i = 0; i < n; i++) {
            if (i == woken_by)
                continue;
            k_Chan *c = cs[i].ch;
            k_mu_lock(&c->mu);
            k_q_del(cs[i].send ? &c->sendq : &c->recvq, &sels[i]);
            k_mu_unlock(&c->mu);
        }
        if (sels[woken_by].ok) { // (the value handed to it / its value taken in: done)
            if (!cs[woken_by].send)
                memcpy(cs[woken_by].val, sels[woken_by].val, cs[woken_by].ch->size);
            cs[woken_by].ok = cs[woken_by].hand = true;
            if (park_own)
                free(park);
            return woken_by;
        }
    }

#endif
}

// (a task of a group: its wait ends when the group stops too — -3, no case taken; -4: not such a wait)
static int k_select_stop(k_Sel *cs, int n, unsigned *rotation, const char *where);

static K_UNUSED int k_select(k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (int)kr_select((k_int)(intptr_t)cs,n,has_default,(k_int)(intptr_t)rotation,(k_int)(intptr_t)where);
#else

    if (!has_default) {
        int r = k_select_stop(cs, n, rotation, where);
        if (r != -4)
            return r;
    }
    return k_select_(cs, n, has_default, rotation, where);

#endif
}

typedef enum { K_TIMER_SEND, K_TIMER_CLOSE, K_TIMER_RESUME } k_TimerKind;

typedef struct k_Timer {
    struct timespec at;
    union {
        k_Chan *ch;
        k_Task *sleeper;
    };
    k_TimerKind kind;
    int pos; // (its place in the heap; -1: gone off, or taken out)
} k_Timer;

// --- tasks with no stack of their own (k_task_run_step) ---
// The compiler makes such a task's procedure into steps: its variables live in its frame, and
// where it waits (send, recv, select) it returns — put aside — and goes on from there when
// woken. Its wait: what the channels look at meanwhile (the waiter, its places in their queues)
// is in the frame too, as are the cases (k_Sel) and their values: nothing on a stack.
typedef struct {
    struct {
        short st; // where the compiler resumes the task
        u8 phase; // 0 on entry, 1 while queued, 2 after a multi-case wake
    } w;

    union {
        k_Timer timer; // a plain sleep uses the same space as one send or receive
        k_Sel sel;

        struct {
            k_Waiter waiter;
            k_Chan **locks; // unique channels in lock order, only for multiple cases
            short nl; // (its channels, each once, in the order of their addresses)
            short woken_by; // (the case whose channel woke it: told on if another case went instead)
            unsigned start; // the same first case on entry and after wakeup
        } many;
    };
} k_Wait;

// (in a task with no stack) put aside: true — back to the thread (it's run again when woken);
// false — woken already: go on
static bool k_task_park_step(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_task_park_step();
#else

    k_Task *t = (k_Task *)K_CUR;
    if (!k_cas(&t->state, K_RUNNING, K_PARKING)) {
        K_STORE_REL(t->state, K_RUNNING);
        return false;
    }
    return true;

#endif
}

// A single case needs no rotation, lock list or cleanup on other channels.
// Its only waker removed it from the queue before making the task runnable.
static int k_select_one_step(k_Wait *sw, k_Sel *s, bool has_default, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (int)kr_select_one_step((k_int)(intptr_t)sw,(k_int)(intptr_t)s,has_default,(k_int)(intptr_t)where);
#else

    k_Chan *c = s->ch;
    if (!sw->w.phase) {
        if (!c)
            k_panic(where, "канал не создан: chan[T](n)");
        s->ok = s->hand = false;
        k_one_turn();
    }
    if (sw->w.phase && s->ok) {
        s->hand = true;
        sw->w.phase = 0;
        return 0;
    }
    // A blocking rendezvous can look for a peer and join the wait queue
    // under one lock. Keep the ordinary probe for calls that cannot park.
    if (c->cap || has_default || k_tls()->locks) {
        if (k_sel_try(s, where)) {
            if (sw->w.phase && s->hand)
                k_chan_notify(c, !s->send);
            sw->w.phase = 0;
            return 0;
        }
        if (has_default)
            return -1;
        if (k_tls()->locks)
            k_panic(where, "ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите");
    }
    k_WaitQ *q = s->send ? &c->sendq : &c->recvq;
    k_Sel *wake = NULL;
    int note = 0;
    s->task = (k_Task *)K_CUR;
    s->claim = -1;
    k_mu_lock(&c->mu);
    if (c->cap) {
        k_q_push(q, s);
        K_FENCE(); // lock-free ring operations pair with k_chan_notify
    }
    int r = k_chan_go(c, s, &note, &wake, NULL);
    if (!r) {
        if (!c->cap)
            k_q_push(q, s);
        // Only this queue can wake the task, and it is still locked.
        // An early wake after unlock races with k_task_run_on's final CAS.
        sw->w.phase = 1;
        K_STORE_REL(s->task->state, K_PARKING);
        k_mu_unlock(&c->mu);
        return -2;
    }
    if (c->cap)
        k_q_del(q, s);
    k_mu_unlock(&c->mu);
    if (r < 0)
        k_panic(where, "send в закрытый канал");
    if (note == 3)
        k_case_wake(wake);
    else if (note)
        k_chan_notify(c, note == 1);
    sw->w.phase = 0;
    return 0;

#endif
}

static void k_wait_done(k_Wait *sw, int n) {
    if (sw->many.locks)
        k_pool_put(sw->many.locks, sizeof(k_Chan *) * (size_t)n);
    sw->many.locks = 0;
    sw->w.phase = 0;
}

// k_select for a task with no stack: the case that went (-1: none, and there's a default), or -2
// — put aside: called again, with the same sw and cases, once it's woken. (One case: its place
// is sw->sel; more: sw->many.)
static K_UNUSED int k_select_step(k_Wait *sw, k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (int)kr_select_step((k_int)(intptr_t)sw,(k_int)(intptr_t)cs,n,has_default,(k_int)(intptr_t)rotation,(k_int)(intptr_t)where);
#else

    if (n == 0)
        return -1;
    if (n == 1)
        return k_select_one_step(sw, cs, has_default, where);
    if (sw->w.phase == 0) {
        for (int i = 0; i < n; i++) {
            if (!cs[i].ch)
                k_panic(where, "канал не создан: chan[T](n)");
            cs[i].ok = cs[i].hand = false;
        }
        k_one_turn();
        sw->many.locks = 0;
        sw->many.woken_by = -1;
        sw->many.start = k_select_first(rotation, n);
    }
    int start = (int)sw->many.start;
    for (;;) {
        k_Chan **locks = sw->many.locks;
        if (sw->w.phase == 1) {
            // (woken: out of the other channels' queues — the one that woke it took it out of its own)
            int woken_by = K_LOAD(sw->many.waiter.woke) - 1;
            for (int i = 0; i < n; i++) {
                if (i == woken_by)
                    continue;
                k_Chan *c = cs[i].ch;
                k_mu_lock(&c->mu);
                k_q_del(cs[i].send ? &c->sendq : &c->recvq, &cs[i]);
                k_mu_unlock(&c->mu);
            }
            sw->w.phase = 2; // (not queued, the locks still its)
            if (cs[woken_by].ok) { // (the value handed to it / its value taken in: done)
                cs[woken_by].hand = true;
                k_wait_done(sw, n);
                return woken_by;
            }
            sw->many.woken_by = (short)woken_by;
        }
        int wb = sw->many.woken_by;
        for (int k = 0, i = start; k < n; k++, i = i + 1 == n ? 0 : i + 1) {
            if (k_sel_try(&cs[i], where)) {
                if (wb >= 0 && (wb != i || cs[i].hand))
                    k_chan_notify(cs[wb].ch, !cs[wb].send);
                k_wait_done(sw, n);
                return i;
            }
        }
        if (has_default) {
            k_wait_done(sw, n);
            return -1;
        }
        if (k_tls()->locks)
            k_panic(where, "ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите");
        if (!locks) {
            locks = sw->many.locks = (k_Chan **)k_pool_get(sizeof(k_Chan *) * (size_t)n);
            int nl = 0;
            for (int i = 0; i < n; i++) {
                k_Chan *c = cs[i].ch;
                int at = nl;
                while (at > 0 && locks[at - 1] > c)
                    at--;
                if (at > 0 && locks[at - 1] == c)
                    continue;
                memmove(locks + at + 1, locks + at, sizeof(k_Chan *) * (size_t)(nl - at));
                locks[at] = c;
                nl++;
            }
            sw->many.nl = (short)nl;
        }
        int nl = sw->many.nl;
        k_Waiter *w = &sw->many.waiter;
        w->woke = 0;
        w->task = (k_Task *)K_CUR;
        for (int i = 0; i < nl; i++)
            k_mu_lock(&locks[i]->mu);
        for (int i = 0; i < n; i++) {
            cs[i].ok = false;
            cs[i].w = w;
            cs[i].claim = i + 1;
            k_q_push(cs[i].send ? &cs[i].ch->sendq : &cs[i].ch->recvq, &cs[i]);
        }
        K_FENCE(); // (counted — then a look at the rings: see k_chan_notify)
        k_Sel *wake = NULL;
        int got = -1, r = 0, note = 0;
        for (int k = 0, i = start; k < n && !r; k++, i = i + 1 == n ? 0 : i + 1) {
            got = i;
            r = k_chan_go(cs[got].ch, &cs[got], &note, &wake, w);
        }
        if (r) {
            for (int i = 0; i < n; i++)
                k_q_del(cs[i].send ? &cs[i].ch->sendq : &cs[i].ch->recvq, &cs[i]);
        }
        for (int i = nl - 1; i >= 0; i--)
            k_mu_unlock(&locks[i]->mu);
        if (r) {
            if (r < 0)
                k_panic(where, "send в закрытый канал");
            if (note == 3)
                k_case_wake(wake);
            else if (note)
                k_chan_notify(cs[got].ch, note == 1);
            if (wb >= 0 && wb != got)
                k_chan_notify(cs[wb].ch, !cs[wb].send);
            k_wait_done(sw, n);
            return got;
        }
        sw->w.phase = 1;
        if (k_task_park_step())
            return -2; // (back here when woken)
    }

#endif
}

static K_UNUSED bool k_chan_send(k_Chan *c, const void *v, const char *where) {
#ifdef K_RUNTIME_KONTUR
    k_Sel selection = {c,(void *)v,true,false}; return kr_chan_send((k_int)(intptr_t)c,(k_int)(intptr_t)v,(k_int)(intptr_t)where,(k_int)(intptr_t)&selection);
#else

    if (!c)
        k_panic(where, "канал не создан: chan[T](n)");
    k_one_turn();
    if (!K_LOAD(c->closed) && k_chan_hand(c, v))
        return true;
    K_CH_LOCK(c);
    bool went = !K_LOAD(c->closed) && k_ring_push(c, v);
    K_CH_UNLOCK(c);
    if (went) {
        k_chan_notify(c, true);
        return true;
    }
    k_Sel s = {c, (void *)v, true, false};
    k_select(&s, 1, false, NULL, where);
    return s.ok;

#endif
}

// The next value into out (false: closed and empty).
static K_UNUSED bool k_chan_recv(k_Chan *c, void *out, const char *where) {
#ifdef K_RUNTIME_KONTUR
    k_Sel selection = {c,out,false,false}; return kr_chan_recv((k_int)(intptr_t)c,(k_int)(intptr_t)out,(k_int)(intptr_t)where,(k_int)(intptr_t)&selection);
#else

    if (!c)
        k_panic(where, "канал не создан: chan[T](n)");
    k_one_turn();
    K_CH_LOCK(c);
    bool got = k_ring_pop(c, out);
    K_CH_UNLOCK(c);
    if (got) {
        k_chan_notify(c, false);
        return true;
    }
    k_Sel s = {c, out, false, false};
    k_select(&s, 1, false, NULL, where);
    return s.ok;

#endif
}

// (one add, no lock: a task given a channel's clone and ending — the lock would be the
// channel's own, taken from whoever sends and receives on it)
static K_UNUSED k_Chan *k_chan_ref(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return (k_Chan *)(intptr_t)kr_chan_ref((k_int)(intptr_t)c);
#else

    if (!c)
        return c;
#ifdef __TINYC__
    k_mu_lock(&c->mu);
    c->refs++;
    k_mu_unlock(&c->mu);
#else
    __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
#endif
    return c;

#endif
}

// One holder fewer: true for the last (it's to be let go).
static K_UNUSED bool k_chan_unref(k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return kr_chan_unref((k_int)(intptr_t)c);
#else

#ifdef __TINYC__
    k_mu_lock(&c->mu);
    int r = --c->refs;
    k_mu_unlock(&c->mu);
    return r == 0;
#else
    return __atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL) == 0;
#endif

#endif
}

static K_UNUSED void k_chan_free(k_Chan *c) {
    k_mu_destroy(&c->mu);
    free(c);
}
#endif /* K_TASKS */

// mutex[T]: the value and its lock, shared (refs: who holds it; the last lets it go). Held a
// moment only — no waiting inside: a task waiting would go on, maybe, on another thread, its
// lock still held (k_select tells it). Lock in lock of the same one is told too.
typedef struct {
    k_Mu mu;
    int refs;
    void *owner; // (who holds it now: the task, or the thread)
} k_Lock;

#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT void kr_mutex_init(k_int);
K_RUNTIME_EXPORT void kr_mutex_ref(k_int);
K_RUNTIME_EXPORT bool kr_mutex_unref(k_int);
K_RUNTIME_EXPORT k_int kr_mutex_self(k_int);
K_RUNTIME_EXPORT bool kr_mutex_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_enter(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_leave(k_int);
K_RUNTIME_EXPORT void kr_mutex_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_init(k_int);
K_RUNTIME_EXPORT bool kr_mutex_rw_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_enter(k_int,k_int,bool,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_leave(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_lock(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_unlock(k_int);

static K_UNUSED void k_lock_init(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_init((k_int)(intptr_t)l);
#else

    k_mu_init(&l->mu);
    l->refs = 1;
    l->owner = 0;

#endif
}

static K_UNUSED void k_lock_ref(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_ref((k_int)(intptr_t)l);
#else

#ifdef __TINYC__
    pthread_mutex_lock(&k_atom_mu);
    l->refs++;
    pthread_mutex_unlock(&k_atom_mu);
#else
    __atomic_add_fetch(&l->refs, 1, __ATOMIC_SEQ_CST);
#endif

#endif
}

// One holder fewer: true for the last.
static K_UNUSED bool k_lock_unref(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_unref((k_int)(intptr_t)l);
#else

#ifdef __TINYC__
    pthread_mutex_lock(&k_atom_mu);
    int r = --l->refs;
    pthread_mutex_unlock(&k_atom_mu);
    return r == 0;
#else
    return __atomic_sub_fetch(&l->refs, 1, __ATOMIC_ACQ_REL) == 0;
#endif

#endif
}

static K_UNUSED void *k_lock_self(void) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return (void *)(intptr_t)kr_mutex_self(0);
#else

    k_Tls *tls = k_tls();
    void *me = tls;
#ifdef K_TASKS
    if (tls->cur)
        me = tls->cur;
#endif
    return me;

#endif
}

static K_UNUSED bool k_lock_held(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_held((k_int)(intptr_t)l);
#else

#ifdef __TINYC__
    void *now = *(void *volatile *)&l->owner;
#else
    void *now = __atomic_load_n(&l->owner, __ATOMIC_RELAXED);
#endif
    return now == k_lock_self();

#endif
}

static K_UNUSED void k_lock_enter(k_Lock *l, const char *where) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_enter((k_int)(intptr_t)l,(k_int)(intptr_t)where);
#else

    void *me = k_lock_self();
    if (k_lock_held(l))
        k_panic(where, "lock внутри lock того же mutex: он ждал бы сам себя");
    k_mu_lock(&l->mu);
#ifdef __TINYC__
    l->owner = me;
#else
    __atomic_store_n(&l->owner, me, __ATOMIC_RELAXED);
#endif
#ifdef K_TASKS
    k_tls()->locks++;
#endif

#endif
}

static K_UNUSED void k_lock_leave(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_leave((k_int)(intptr_t)l);
#else

#ifdef __TINYC__
    l->owner = 0;
#else
    __atomic_store_n(&l->owner, (void *)0, __ATOMIC_RELAXED);
#endif
#ifdef K_TASKS
    k_tls()->locks--;
#endif
    k_mu_unlock(&l->mu);

#endif
}

static K_UNUSED void k_lock_free(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_free((k_int)(intptr_t)l);
#else

    k_mu_destroy(&l->mu);

#endif
}

// A read claim is lexical. As with an exclusive mutex, tasks cannot suspend
// while holding it. Stack records let aliases detect recursive acquisitions
// without a shared reader registry or an allocation on the read path.
typedef pthread_rwlock_t k_RW;
typedef struct k_RWGuard {
    k_RW *rw;
    struct k_RWGuard *outer;
} k_RWGuard;

static K_UNUSED void k_rw_init(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_init((k_int)(intptr_t)rw);
#else

    pthread_rwlockattr_t attr;
    if (pthread_rwlockattr_init(&attr))
        k_panic("mutex", "не удалось создать параметры блокировки");
#if defined(__GLIBC__) && defined(__USE_UNIX98) && !defined(__TINYC__)
    pthread_rwlockattr_setkind_np(&attr, PTHREAD_RWLOCK_PREFER_WRITER_NONRECURSIVE_NP);
#endif
    int rc = pthread_rwlock_init(rw, &attr);
    pthread_rwlockattr_destroy(&attr);
    if (rc)
        k_panic("mutex", "не удалось создать блокировку");

#endif
}

static K_UNUSED bool k_rw_held(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_rw_held((k_int)(intptr_t)rw);
#else

    for (k_RWGuard *g = k_tls()->guards; g; g = g->outer)
        if (g->rw == rw)
            return true;
    return false;

#endif
}

static K_UNUSED void k_rw_enter(k_RW *rw, k_RWGuard *guard, bool read, const char *where) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_enter((k_int)(intptr_t)rw,(k_int)(intptr_t)guard,read,(k_int)(intptr_t)where);
#else

    if (k_rw_held(rw))
        k_panic(where, "lock внутри lock того же mutex: он ждал бы сам себя");
    if (read ? pthread_rwlock_rdlock(rw) : pthread_rwlock_wrlock(rw))
        k_panic(where, "не удалось захватить блокировку");
    k_Tls *tls = k_tls();
    guard->rw = rw;
    guard->outer = tls->guards;
    tls->guards = guard;
#ifdef K_TASKS
    tls->locks++;
#endif

#endif
}

static K_UNUSED void k_rw_leave(k_RW *rw, k_RWGuard *guard) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_leave((k_int)(intptr_t)rw,(k_int)(intptr_t)guard);
#else

    k_Tls *tls = k_tls();
    tls->guards = guard->outer;
#ifdef K_TASKS
    tls->locks--;
#endif
    pthread_rwlock_unlock(rw);

#endif
}

static K_UNUSED void k_rw_free(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_free((k_int)(intptr_t)rw);
#else

    pthread_rwlock_destroy(rw);

#endif
}

#ifdef K_TASKS
// Timers share a min-heap. task.after delivers a value, deadlines close
// a channel, and a plain stackless sleep resumes its task directly.
static struct {
    pthread_mutex_t mu;
    pthread_cond_t cv;
    k_Timer **heap;
    int n, cap;
    bool started, timed_wait;
    struct timespec wake_at;
} k_timers = {PTHREAD_MUTEX_INITIALIZER};

static pthread_once_t k_timer_init_once = PTHREAD_ONCE_INIT;
static int k_timer_clock = CLOCK_REALTIME;

static void k_timer_init(void) {
    pthread_condattr_t attr;
    if (pthread_condattr_init(&attr) != 0)
        k_panic("timer", "не создать настройки таймера");
#if defined(__linux__) && defined(CLOCK_MONOTONIC)
    // Relative sleep durations must not move when the system clock is set.
    if (pthread_condattr_setclock(&attr, CLOCK_MONOTONIC) == 0)
        k_timer_clock = CLOCK_MONOTONIC;
#endif
    if (pthread_cond_init(&k_timers.cv, &attr) != 0)
        k_panic("timer", "не создать таймер");
    pthread_condattr_destroy(&attr);
}

static bool k_ts_before(struct timespec a, struct timespec b) {
#ifdef K_RUNTIME_KONTUR
    return kr_timer_times_before(a.tv_sec,a.tv_nsec,b.tv_sec,b.tv_nsec);
#else

    return a.tv_sec < b.tv_sec || (a.tv_sec == b.tv_sec && a.tv_nsec < b.tv_nsec);

#endif
}

// (k_timers.mu held) the heap's order, from place i: up, then down
static void k_timer_put(int i, k_Timer *t) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_put(i,(k_int)(intptr_t)t);
#else

    k_timers.heap[i] = t;
    t->pos = i;

#endif
}

static void k_timer_fix(int i) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_fix(i);
#else

    k_Timer **h = k_timers.heap, *t = h[i];
    while (i > 0 && k_ts_before(t->at, h[(i - 1) / 2]->at)) {
        k_timer_put(i, h[(i - 1) / 2]);
        i = (i - 1) / 2;
    }
    for (;;) {
        int c = 2 * i + 1;
        if (c >= k_timers.n)
            break;
        if (c + 1 < k_timers.n && k_ts_before(h[c + 1]->at, h[c]->at))
            c++;
        if (!k_ts_before(h[c]->at, t->at))
            break;
        k_timer_put(i, h[c]);
        i = c;
    }
    k_timer_put(i, t);

#endif
}

// (k_timers.mu held) out of the heap
static void k_timer_take(k_Timer *t) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_take((k_int)(intptr_t)t);
#else

    int i = t->pos;
    t->pos = -1;
    k_Timer *last = k_timers.heap[--k_timers.n];
    if (last != t) {
        k_timer_put(i, last);
        k_timer_fix(i);
    }

#endif
}

// Wake a bounded batch of sleepers from the timer thread. After publication
// a task can finish or reuse its timer immediately, so keep no frame pointers.
static void k_timer_resume(k_Task **tasks, int count, bool first) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_resume((k_int)(intptr_t)tasks,count,first);
#else

    k_Worker *here = k_helper();
    bool queued = false;
    for (int i = 0; i < count; i++) {
        if (k_task_unpark(tasks[i])) {
            k_rq_put(here, tasks[i]);
            queued = true;
        }
    }
    if (queued)
        k_task_wakep(first);
    // Same liveness accounting as k_threads_end, without flushing the
    // still-running timer thread's allocation cache on every tick.
    K_ADD(k_tk.threads, -count);
    k_tk_check_end();

#endif
}

static void *k_timer_loop(void *unused) {
#ifdef K_RUNTIME_KONTUR
    (void)unused;kr_timer_loop();return 0;
#else

    (void)unused;
    k_thread_name("k-timer");
    k_thread_precise();
#if defined(__linux__) && defined(PR_SET_TIMERSLACK)
    bool precise = false;
#endif
    bool first = true;
    pthread_mutex_lock(&k_timers.mu);
    for (;;) {
        while (!k_timers.n) {
            pthread_cond_wait(&k_timers.cv, &k_timers.mu);
            first = true;
        }
        struct timespec now;
        clock_gettime(k_timer_clock, &now);
        k_Timer *t = k_timers.heap[0];
        if (k_ts_before(now, t->at)) {
#if defined(__linux__) && defined(PR_SET_TIMERSLACK)
            // Keep the OS coalescing window for dense timer traffic. For
            // sparse deadlines the default slack can dominate a short sleep.
            // Hysteresis avoids a syscall for each insertion/removal.
            if (precise ? k_timers.n > 256 : k_timers.n <= 64) {
                precise = !precise;
                prctl(PR_SET_TIMERSLACK, precise ? 1000UL : 50000UL, 0UL, 0UL, 0UL);
            }
#endif
            k_timers.wake_at = t->at;
            k_timers.timed_wait = true;
            pthread_cond_timedwait(&k_timers.cv, &k_timers.mu, &k_timers.wake_at);
            k_timers.timed_wait = false;
            first = true;
            continue;
        }
        if (t->kind == K_TIMER_RESUME) {
            k_Task *ready[32];
            int n = 0;
            do {
                ready[n++] = t->sleeper;
                k_timer_take(t);
                if (n == 32 || !k_timers.n)
                    break;
                t = k_timers.heap[0];
            } while (t->kind == K_TIMER_RESUME && !k_ts_before(now, t->at));
            bool prompt = first && k_timers.n <= 256;
            pthread_mutex_unlock(&k_timers.mu);
            k_timer_resume(ready, n, prompt);
            first = false;
        } else {
            k_timer_take(t);
            // Cancellation may free a group deadline as soon as we unlock.
            k_TimerKind kind = t->kind;
            k_Chan *ch = t->ch;
            pthread_mutex_unlock(&k_timers.mu);
            if (kind == K_TIMER_CLOSE)
                k_chan_close(ch);
            else {
                bool yes = true;
                k_Sel s = {ch, &yes, true, false};
                if (!K_LOAD(ch->closed))
                    k_sel_try(&s, "after");
                free(t);
            }
            if (k_chan_unref(ch))
                k_chan_free(ch);
            k_threads_end();
        }
        pthread_mutex_lock(&k_timers.mu);
    }
    return 0;

#endif
}

static void k_timer_schedule(k_Timer *t, f64 secs, const char *where) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_schedule((k_int)(intptr_t)t,secs,(k_int)(intptr_t)where);
#else

    pthread_once(&k_timer_init_once, k_timer_init);
    clock_gettime(k_timer_clock, &t->at);
    if (!(secs < 9223372036.0))
        k_panic(where, "недопустимое время ожидания");
    if (secs < 0)
        secs = 0;
    i64 ns = (i64)(secs * 1e9);
    t->at.tv_sec += (time_t)(ns / 1000000000);
    t->at.tv_nsec += (long)(ns % 1000000000);
    if (t->at.tv_nsec >= 1000000000) {
        t->at.tv_sec++;
        t->at.tv_nsec -= 1000000000;
    }
    k_threads_begin();
    pthread_mutex_lock(&k_timers.mu);
    if (k_timers.n == k_timers.cap) {
        k_timers.cap = k_timers.cap ? k_timers.cap * 2 : 64;
        k_timers.heap = (k_Timer **)k_realloc(k_timers.heap, sizeof(k_Timer *) * (size_t)k_timers.cap);
    }
    k_timer_put(k_timers.n++, t);
    k_timer_fix(t->pos);
    if (!k_timers.started) {
        k_timers.started = true;
        pthread_t th;
        pthread_attr_t a;
        pthread_attr_init(&a);
        pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
        if (pthread_create(&th, &a, k_timer_loop, 0) != 0)
            k_panic(where, "не запустить поток таймеров");
        pthread_attr_destroy(&a);
    }
    // A cancelled deadline can leave the timer thread asleep until an
    // earlier instant. Replacing it with a later one needs no wakeup.
    if (t->pos == 0 && (!k_timers.timed_wait || k_ts_before(t->at, k_timers.wake_at)))
        pthread_cond_signal(&k_timers.cv);
    pthread_mutex_unlock(&k_timers.mu);

#endif
}

static K_UNUSED bool k_sleep_step(k_Wait *sw, f64 secs, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return kr_timer_sleep_step((k_int)(intptr_t)sw,secs,(k_int)(intptr_t)where);
#else

    k_one_turn();
    if (k_tls()->locks)
        k_panic(where, "ждать таймер внутри lock нельзя — выйдите из lock, потом ждите");
    sw->timer.kind = K_TIMER_RESUME;
    sw->timer.sleeper = (k_Task *)K_CUR;
    k_timer_schedule(&sw->timer, secs, where);
    return k_task_park_step();

#endif
}

static k_Timer *k_timer_add(f64 secs, k_Chan *c, bool close_, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (k_Timer *)(intptr_t)kr_timer_add(secs,(k_int)(intptr_t)c,close_,(k_int)(intptr_t)where);
#else

    k_Timer *t = (k_Timer *)k_alloc(sizeof(k_Timer));
    t->kind = close_ ? K_TIMER_CLOSE : K_TIMER_SEND;
    t->ch = k_chan_ref(c);
    k_timer_schedule(t, secs, where);
    return close_ ? t : NULL;

#endif
}

static K_UNUSED k_Chan *k_after(f64 secs, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return (k_Chan *)(intptr_t)kr_timer_after(secs,(k_int)(intptr_t)where);
#else

    k_Chan *c = k_chan_new(1, 1, where);
    k_timer_add(secs, c, false, where);
    return c;

#endif
}

// (a group's time) c closed in secs; k_deadline_cancel — the group's end: out, if it's not gone
// off yet, and let go
static K_UNUSED void *k_deadline(f64 secs, k_Chan *c) {
#ifdef K_RUNTIME_KONTUR
    return (void *)(intptr_t)kr_timer_deadline(secs,(k_int)(intptr_t)c);
#else

    return k_timer_add(secs, c, true, "group");

#endif
}

static K_UNUSED void k_deadline_cancel(void *h) {
#ifdef K_RUNTIME_KONTUR
    kr_timer_cancel((k_int)(intptr_t)h);
#else

    k_Timer *t = (k_Timer *)h;
    pthread_mutex_lock(&k_timers.mu);
    bool pending = t->pos >= 0;
    if (pending)
        k_timer_take(t);
    pthread_mutex_unlock(&k_timers.mu);
    if (pending) {
        if (k_chan_unref(t->ch))
            k_chan_free(t->ch);
        k_threads_end();
    }
    free(t);

#endif
}

#endif /* K_TASKS */

#ifdef K_PARALLEL
// parallel for: the rounds in K_PAR_PARTS parts (always so many — a sum's parts add up the
// same on any machine), taken one by one by the cores: the caller and the pool's threads (one
// fewer than the cores, started the first time). A part's temp memory is let go after it.
#define K_PAR_PARTS 64
typedef void (*k_ParFn)(void *ctx, int part, k_int from, k_int to);

static struct {
    pthread_mutex_t mu;
    pthread_cond_t work, done;
    int threads;
    unsigned job; // which job (a new one: the threads look)
    k_ParFn fn;
    void *ctx;
    k_int count;
    int next, left; // the next part to take; parts not done yet
    bool busy; // (one job at a time: another caller waits)
} k_par = {PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER, PTHREAD_COND_INITIALIZER, 0, 0, 0, 0, 0, 0, 0, false};

// (k_par.mu held) take parts and do them till none are left
static void k_par_work(bool pool) {
    while (k_par.next < K_PAR_PARTS) {
        int part = k_par.next++;
        k_int from = k_par_bound(k_par.count, part, K_PAR_PARTS), to = k_par_bound(k_par.count, part + 1, K_PAR_PARTS);
        k_ParFn fn = k_par.fn;
        void *ctx = k_par.ctx;
        pthread_mutex_unlock(&k_par.mu);
        K_PAR_IN++;
        if (from < to)
            fn(ctx, part, from, to);
        K_PAR_IN--;
        if (pool)
            k_temp_reset();
        pthread_mutex_lock(&k_par.mu);
        if (--k_par.left == 0)
            pthread_cond_broadcast(&k_par.done);
    }
}

static void *k_par_loop(void *unused) {
    (void)unused;
    unsigned seen = 0;
    pthread_mutex_lock(&k_par.mu);
    for (;;) {
        while (k_par.job == seen)
            pthread_cond_wait(&k_par.work, &k_par.mu);
        seen = k_par.job;
        k_par_work(true);
    }
    return 0;
}

static K_UNUSED void k_par_for(k_ParFn fn, void *ctx, k_int count) {
    if (count <= 0)
        return;
    if (K_PAR_IN) { // (a parallel for in a part of one: the cores are busy — here, in order)
        for (int part = 0; part < K_PAR_PARTS; part++) {
            k_int from = k_par_bound(count, part, K_PAR_PARTS), to = k_par_bound(count, part + 1, K_PAR_PARTS);
            if (from < to)
                fn(ctx, part, from, to);
        }
        return;
    }
    pthread_mutex_lock(&k_par.mu);
    while (k_par.busy)
        pthread_cond_wait(&k_par.done, &k_par.mu);
    if (k_par.threads == 0) {
        int n = (int)k_cpus() - 1;
        for (int i = 0; i < n; i++) {
            pthread_t th;
            pthread_attr_t a;
            pthread_attr_init(&a);
            pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
            if (pthread_create(&th, &a, k_par_loop, 0) == 0)
                k_par.threads++;
            pthread_attr_destroy(&a);
        }
        if (k_par.threads == 0)
            k_par.threads = -1; // (none: the caller does it all)
    }
    k_par.busy = true;
    k_par.fn = fn;
    k_par.ctx = ctx;
    k_par.count = count;
    k_par.next = 0;
    k_par.left = K_PAR_PARTS;
    k_par.job++;
    pthread_cond_broadcast(&k_par.work);
    k_par_work(false);
    while (k_par.left > 0)
        pthread_cond_wait(&k_par.done, &k_par.mu);
    k_par.busy = false;
    pthread_cond_broadcast(&k_par.done);
    pthread_mutex_unlock(&k_par.mu);
}
#endif /* K_PARALLEL */
#endif /* K_THREADS */

#ifdef K_SINGLE
#ifdef K_TASKS
// One thread (the web): tasks too have stacks of their own (emscripten's fibers, by
// Asyncify), and run while main waits — on a channel, or at its end: whoever waits, the
// ready tasks run, each till it waits or ends. The same as with threads, but one at a time.
// xcc (Kontur Web) has no fibers: a task runs on the one stack, and while it waits it
// runs the ready ones, as main does — what waits for what can't go back up then (told).
#if defined(__XCC)
#define K_NOFIBER 1
#include <time.h>
typedef int emscripten_fiber_t;

static double emscripten_get_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1e6;
}

static void emscripten_sleep(unsigned ms) {
    double until = emscripten_get_now() + ms;
    while (emscripten_get_now() < until) {
    }
}
#else
#include <emscripten/fiber.h>
#endif
#endif /* K_TASKS */

static K_UNUSED k_int k_cpus(void) {
    return 1;
}

typedef int k_thread_id;

// thread f(x): the procedure there and then (its result kept for wait()).
static K_UNUSED void k_thread_start(k_thread_id *th, void *(*fn)(void *), void *arg) {
    *th = 0;
    fn(arg);
}

static K_UNUSED void k_thread_join(k_thread_id th) {
    (void)th;
}

#ifdef K_TASKS
static K_UNUSED void k_threads_begin(void) {
}

static K_UNUSED void k_threads_end(void) {
}

#define K_TASK_CSTACK (64 * 1024)
#define K_TASK_ASTACK (16 * 1024)

typedef struct k_Task {
    void (*run)(void *);
    int (*step)(void *); // (a task made into steps: here they all go at once — its waits wait in place)
    void *frame;
    struct k_Task *next;
    emscripten_fiber_t fib;
    void *cstack, *astack;
    k_TempBlock *temp;
    bool done, started, parked;
    u8 firm;
    struct k_Group *group;
} k_Task;

static struct {
    k_Task *head, *tail; // ready
    k_Task *cur; // running (0: main)
    int live, parked;
    emscripten_fiber_t main_fib;
    bool main_ready;
    char main_astack[K_TASK_ASTACK];
} k_tk;

static void k_task_push(k_Task *t) {
    t->next = 0;
    if (k_tk.tail)
        k_tk.tail->next = t;
    else
        k_tk.head = t;
    k_tk.tail = t;
}

// A task's frame (its arguments, its result's place): zeroed
static K_UNUSED void *k_frame_new(size_t n) {
    void *f = calloc(1, n);
    if (!f)
        k_panic("task", "нет памяти");
    return f;
}

static K_UNUSED void k_frame_free(void *f, size_t n) {
    (void)n;
    free(f);
}

#define k_frame_new_step k_frame_new

static K_UNUSED void k_task_run(void (*run)(void *), void *frame) {
    k_Task *t = (k_Task *)calloc(1, sizeof *t);
    if (!t)
        k_panic("task", "нет памяти");
    t->run = run;
    t->frame = frame;
    k_task_push(t);
    k_tk.live++;
}

static K_UNUSED void k_task_run_step(int (*step)(void *), void *frame) {
    k_task_run(0, frame);
    k_tk.tail->step = step;
}

// (its steps — with one thread a wait waits in place: the first call goes to the end)
static void k_task_call(k_Task *t) {
    if (t->step)
        t->step(t->frame);
    else
        t->run(t->frame);
}

#ifndef K_NOFIBER
static void k_task_main(void *arg) {
    k_Task *t = (k_Task *)arg;
    k_task_call(t);
    k_temp_release();
    t->done = true;
    emscripten_fiber_swap(&t->fib, &k_tk.main_fib);
}
#endif

static K_UNUSED bool k_timers_fire(bool wait);

// (main) the next ready task, till it waits or ends; false: none ready
static bool k_task_run_one(void) {
    k_timers_fire(false);
    k_Task *t = k_tk.head;
    if (!t)
        return false;
    k_tk.head = t->next;
    if (!k_tk.head)
        k_tk.tail = 0;
#ifdef K_NOFIBER
    {
        k_Task *up = k_tk.cur;
        k_TempBlock *mine = k_temp_head;
        k_temp_head = 0;
        k_tk.cur = t;
        k_task_call(t);
        k_temp_release();
        k_tk.cur = up;
        k_temp_head = mine;
        free(t);
        k_tk.live--;
        return true;
    }
#else
    if (!k_tk.main_ready) {
        emscripten_fiber_init_from_current_context(&k_tk.main_fib, k_tk.main_astack, sizeof k_tk.main_astack);
        k_tk.main_ready = true;
    }
    if (!t->started) {
        t->started = true;
        t->cstack = k_alloc(K_TASK_CSTACK);
        t->astack = k_alloc(K_TASK_ASTACK);
        emscripten_fiber_init(&t->fib, k_task_main, t, t->cstack, K_TASK_CSTACK, t->astack, K_TASK_ASTACK);
    }
    k_TempBlock *mine = k_temp_head;
    k_temp_head = t->temp;
    t->temp = 0;
    k_tk.cur = t;
    emscripten_fiber_swap(&k_tk.main_fib, &t->fib);
    k_TempBlock *temp = k_temp_trim_empty();
    k_tk.cur = 0;
    t->temp = temp;
    k_temp_head = mine;
    if (t->done) {
        free(t->cstack);
        free(t->astack);
        free(t);
        k_tk.live--;
    }
    return true;
#endif
}

// (a task) aside till woken
#ifndef K_NOFIBER
static void k_task_park(void) {
    k_Task *t = k_tk.cur;
    t->parked = true;
    k_tk.parked++;
    emscripten_fiber_swap(&t->fib, &k_tk.main_fib);
}
#endif

static void k_task_wake(k_Task *t) {
    if (!t->parked)
        return;
    t->parked = false;
    k_tk.parked--;
    k_task_push(t);
}

static K_UNUSED void k_task_wait_all(void) {
    while (k_task_run_one() || (k_tk.live > 0 && k_timers_fire(true))) {
    }
    if (k_tk.live > 0)
        k_panic("task", "задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)");
}

// Who waits on a channel: a task (put aside), or main (it runs the ready ones meanwhile).
typedef struct {
    bool woke;
    k_Task *task;
} k_Waiter;

typedef struct k_WaitNode {
    k_Waiter *w;
    struct k_WaitNode *next;
    bool recv; // (waits to receive)
} k_WaitNode;

typedef struct {
    size_t size;
    k_int cap, len, at;
    k_int slots; // (cap; chan(0): one — the value handed over lies there till it's taken)
    k_int recvs; // (chan(0): how many wait to receive — only then a send goes)
    int refs;
    bool closed;
    k_WaitNode *waiters;
    unsigned char *data;
} k_Chan;

// (chan(0): one began to wait to receive — those waiting to send look again)
static void k_chan_notify_senders(k_Chan *c) {
    for (k_WaitNode *n = c->waiters; n; n = n->next) {
        if (n->recv || n->w->woke)
            continue;
        n->w->woke = true;
        if (n->w->task)
            k_task_wake(n->w->task);
    }
}

static void k_chan_notify(k_Chan *c) {
    for (k_WaitNode *n = c->waiters; n; n = n->next) {
        if (n->w->woke)
            continue;
        n->w->woke = true;
        if (n->w->task)
            k_task_wake(n->w->task);
    }
}

static K_UNUSED k_Chan *k_chan_new(size_t size, k_int cap, const char *where) {
    if (cap < 0)
        k_panic(where, "у канала места меньше нуля: chan[T](0) — без места (отдаёт из рук в руки), chan[T](n) — на n значений");
    if (size && (u64)cap > SIZE_MAX / size)
        k_panic(where, "слишком большая ёмкость канала");
    k_Chan *c = (k_Chan *)calloc(1, sizeof(k_Chan));
    if (!c)
        k_panic(where, "нет памяти");
    c->size = size;
    c->cap = cap;
    c->slots = cap ? cap : 1;
    c->refs = 1;
    c->data = (unsigned char *)k_alloc(size * (size_t)c->slots);
    return c;
}

static K_UNUSED bool k_chan_take_left(k_Chan *c, void *out) {
    if (c->len == 0)
        return false;
    memcpy(out, c->data + (size_t)c->at * c->size, c->size);
    c->at = (c->at + 1) % c->slots;
    c->len--;
    return true;
}

static K_UNUSED bool k_chan_has(k_Chan *c) {
    /* A host event loop polls futures without a blocking wait. Give the
	   single-thread scheduler one nonblocking turn, as the native path does. */
    if (!k_tk.cur)
        (void)k_task_run_one();
    return c->len > 0 || c->closed;
}

static K_UNUSED bool k_chan_try_recv(k_Chan *c, void *out) {
    bool got = k_chan_take_left(c, out);
    if (got)
        k_chan_notify(c);
    return got;
}

static K_UNUSED void k_chan_close(k_Chan *c) {
    c->closed = true;
    k_chan_notify(c);
}

static K_UNUSED bool k_chan_closed(k_Chan *c) {
    return c->closed;
}

typedef struct {
    k_Chan *ch;
    void *val;
    bool send, ok;
} k_Sel;

static bool k_sel_try(k_Sel *s, const char *where) {
    k_Chan *c = s->ch;
    if (s->send) {
        if (c->closed)
            k_panic(where, "send в закрытый канал");
        if (c->cap == 0 ? c->len > 0 || c->recvs == 0 : c->len == c->cap)
            return false; // (chan(0): only to one who waits)
        memcpy(c->data + (size_t)((c->at + c->len) % c->slots) * c->size, s->val, c->size);
        c->len++;
        k_chan_notify(c);
        return true;
    }
    if (k_chan_take_left(c, s->val)) {
        s->ok = true;
        k_chan_notify(c);
        return true;
    }
    if (c->closed) {
        s->ok = false;
        return true;
    }
    return false;
}

// (a task) others' turn: back to the queue's end
static void k_task_yield(void) {
#ifndef K_NOFIBER
    k_Task *t = k_tk.cur;
    k_task_push(t);
    emscripten_fiber_swap(&t->fib, &k_tk.main_fib);
#endif
}
#endif /* K_TASKS */

// mutex[T] (one thread: a task is never in the middle of another's lock — it can't wait there)
typedef struct {
    int refs;
    void *owner;
} k_Lock;

#ifdef K_TASKS
static int k_locks; // (lock blocks it is in: waiting meanwhile is told)
#endif

#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT void kr_mutex_init(k_int);
K_RUNTIME_EXPORT void kr_mutex_ref(k_int);
K_RUNTIME_EXPORT bool kr_mutex_unref(k_int);
K_RUNTIME_EXPORT k_int kr_mutex_self(k_int);
K_RUNTIME_EXPORT bool kr_mutex_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_enter(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_leave(k_int);
K_RUNTIME_EXPORT void kr_mutex_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_init(k_int);
K_RUNTIME_EXPORT bool kr_mutex_rw_held(k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_enter(k_int,k_int,bool,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_leave(k_int,k_int);
K_RUNTIME_EXPORT void kr_mutex_rw_free(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_lock(k_int);
K_RUNTIME_EXPORT void kr_mutex_mu_unlock(k_int);

static K_UNUSED void k_lock_init(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_init((k_int)(intptr_t)l);
#else

    l->refs = 1;
    l->owner = 0;

#endif
}

static K_UNUSED void k_lock_ref(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_ref((k_int)(intptr_t)l);
#else

    l->refs++;

#endif
}

static K_UNUSED bool k_lock_unref(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_unref((k_int)(intptr_t)l);
#else

    return --l->refs == 0;

#endif
}

static K_UNUSED void *k_lock_self(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return (void *)(intptr_t)kr_mutex_self((k_int)(intptr_t)l);
#else

    void *me = l;
#ifdef K_TASKS
    if (k_tk.cur)
        me = k_tk.cur;
#endif
    return me;

#endif
}

static K_UNUSED bool k_lock_held(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_held((k_int)(intptr_t)l);
#else

    return l->owner == k_lock_self(l);

#endif
}

static K_UNUSED void k_lock_enter(k_Lock *l, const char *where) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_enter((k_int)(intptr_t)l,(k_int)(intptr_t)where);
#else

    void *me = k_lock_self(l);
    if (k_lock_held(l))
        k_panic(where, "lock внутри lock того же mutex: он ждал бы сам себя");
    l->owner = me;
#ifdef K_TASKS
    k_locks++;
#endif

#endif
}

static K_UNUSED void k_lock_leave(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_leave((k_int)(intptr_t)l);
#else

    l->owner = 0;
#ifdef K_TASKS
    k_locks--;
#endif

#endif
}

static K_UNUSED void k_lock_free(k_Lock *l) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_free((k_int)(intptr_t)l);
#else

    (void)l;

#endif
}

typedef k_Lock k_RW;
typedef struct { bool unused; } k_RWGuard;
static K_UNUSED void k_rw_init(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_init((k_int)(intptr_t)rw);
#else
 k_lock_init(rw);
#endif
}
static K_UNUSED bool k_rw_held(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    return kr_mutex_rw_held((k_int)(intptr_t)rw);
#else
 return k_lock_held(rw);
#endif
}
static K_UNUSED void k_rw_enter(k_RW *rw, k_RWGuard *guard, bool read, const char *where) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_enter((k_int)(intptr_t)rw,(k_int)(intptr_t)guard,read,(k_int)(intptr_t)where);
#else

    (void)guard;
    (void)read;
    k_lock_enter(rw, where);

#endif
}
static K_UNUSED void k_rw_leave(k_RW *rw, k_RWGuard *guard) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_leave((k_int)(intptr_t)rw,(k_int)(intptr_t)guard);
#else

    (void)guard;
    k_lock_leave(rw);

#endif
}
static K_UNUSED void k_rw_free(k_RW *rw) {
#ifdef K_RUNTIME_MUTEX_KONTUR
    kr_mutex_rw_free((k_int)(intptr_t)rw);
#else
 k_lock_free(rw);
#endif
}

#ifdef K_TASKS
// select: the first case that can go (from a different one each time); none: wait — a task
// put aside, main runs the ready tasks meanwhile (none ready: it would wait for ever). First
// a ready task its turn: else a case always ready (a closed channel) would keep the rest from
// ever running — with one thread nothing else runs them.
static int k_select_(k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
    static unsigned internal_rotation;
    for (int i = 0; i < n; i++) {
        if (!cs[i].ch)
            k_panic(where, "канал не создан: chan[T](n)");
        cs[i].ok = false;
    }
#ifndef K_NOFIBER
    if (!k_tk.cur)
        k_task_run_one();
    else if (k_tk.head)
        k_task_yield();
#endif
    if (!rotation)
        rotation = &internal_rotation;
    unsigned start = n > 1 ? (*rotation)++ % (unsigned)n : 0;
    for (;;) {
        for (int k = 0; k < n; k++) {
            int i = (int)((start + (unsigned)k) % (unsigned)n);
            if (k_sel_try(&cs[i], where))
                return i;
        }
        if (has_default)
            return -1;
        if (k_locks)
            k_panic(where, "ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым — выйдите из lock, потом ждите");
        k_Waiter w = {false, k_tk.cur};
        k_WaitNode one, *nodes = n == 1 ? &one : (k_WaitNode *)k_alloc(sizeof(k_WaitNode) * (size_t)n);
        for (int i = 0; i < n; i++) {
            nodes[i].w = &w;
            nodes[i].recv = !cs[i].send;
            nodes[i].next = cs[i].ch->waiters;
            cs[i].ch->waiters = &nodes[i];
            if (!cs[i].send && cs[i].ch->cap == 0) {
                cs[i].ch->recvs++;
                k_chan_notify_senders(cs[i].ch);
            }
        }
#ifdef K_NOFIBER
        if (w.task) {
            w.task = 0; /* (it waits as main does: running the ready ones) */
            while (!w.woke) {
                if (!k_task_run_one() && !k_timers_fire(true))
                    k_panic(where, "Kontur Web использует один стек. Задача ждёт канал, а готовых задач и таймеров нет. Проверьте порядок обмена или запустите программу через kontur run");
            }
        } else
#else
        if (w.task) {
            k_task_park();
        } else
#endif
        {
            while (!w.woke) {
                if (!k_task_run_one() && !k_timers_fire(true))
                    k_panic(where, "ждать некого: ни одна задача не может послать (или забрать), а канал пуст (или полон) — так будет всегда");
            }
        }
        for (int i = 0; i < n; i++) {
            if (!cs[i].send && cs[i].ch->cap == 0)
                cs[i].ch->recvs--;
            for (k_WaitNode **p = &cs[i].ch->waiters; *p; p = &(*p)->next) {
                if (*p == &nodes[i]) {
                    *p = nodes[i].next;
                    break;
                }
            }
        }
        if (nodes != &one)
            free(nodes);
    }
}

static int k_select_stop(k_Sel *cs, int n, unsigned *rotation, const char *where);

static K_UNUSED int k_select(k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
    if (!has_default) {
        int r = k_select_stop(cs, n, rotation, where);
        if (r != -4)
            return r;
    }
    return k_select_(cs, n, has_default, rotation, where);
}

// (a task made into steps: with one thread its wait waits in place — never -2)
typedef struct {
    struct {
        short st;
    } w;

    k_Sel sel;
} k_Wait;

static K_UNUSED int k_select_step(k_Wait *sw, k_Sel *cs, int n, bool has_default, unsigned *rotation, const char *where) {
    (void)sw;
    return k_select(cs, n, has_default, rotation, where);
}

static K_UNUSED bool k_chan_send(k_Chan *c, const void *v, const char *where) {
    k_Sel s = {c, (void *)v, true, false};
    k_select(&s, 1, false, NULL, where);
    return s.ok;
}

static K_UNUSED bool k_chan_recv(k_Chan *c, void *out, const char *where) {
    k_Sel s = {c, out, false, false};
    k_select(&s, 1, false, NULL, where);
    return s.ok;
}

static K_UNUSED k_Chan *k_chan_ref(k_Chan *c) {
    if (c)
        c->refs++;
    return c;
}

static K_UNUSED bool k_chan_unref(k_Chan *c) {
    return --c->refs == 0;
}

static K_UNUSED void k_chan_free(k_Chan *c) {
    free(c->data);
    free(c);
}

// task.after(secs): a channel that gets true then. One thread: the timers are looked at when
// tasks change turns; nobody ready to run — sleep (Asyncify) till the first is due.
typedef struct k_Timer {
    double at; // (ms, emscripten_get_now's)
    k_Chan *ch;
    bool close_; // (a group's time: then its channel is closed — k_deadline)
    struct k_Timer *next;
} k_Timer;

static k_Timer *k_timers;

static void k_timer_add(f64 secs, k_Chan *c, bool close_) {
    k_chan_ref(c);
    k_Timer *t = (k_Timer *)k_alloc(sizeof(k_Timer));
    t->at = emscripten_get_now() + (secs > 0 ? secs * 1000.0 : 0);
    t->ch = c;
    t->close_ = close_;
    k_Timer **p = &k_timers;
    while (*p && (*p)->at <= t->at)
        p = &(*p)->next;
    t->next = *p;
    *p = t;
}

static K_UNUSED k_Chan *k_after(f64 secs, const char *where) {
    k_Chan *c = k_chan_new(1, 1, where);
    k_timer_add(secs, c, false);
    return c;
}

// Single-threaded builds wait in place, like k_select_step above.
static K_UNUSED bool k_sleep_step(k_Wait *sw, f64 secs, const char *where) {
    (void)sw;
    k_Chan *c = k_after(secs, where);
    bool v;
    k_chan_recv(c, &v, where);
    if (k_chan_unref(c))
        k_chan_free(c);
    return false;
}

static K_UNUSED void *k_deadline(f64 secs, k_Chan *c) {
    k_timer_add(secs, c, true);
    return c;
}

static K_UNUSED void k_deadline_cancel(void *h) {
    k_Chan *c = (k_Chan *)h;
    for (k_Timer **p = &k_timers; *p; p = &(*p)->next) {
        if ((*p)->ch == c && (*p)->close_) {
            k_Timer *t = *p;
            *p = t->next;
            if (k_chan_unref(c))
                k_chan_free(c);
            free(t);
            return;
        }
    }
}

// the due ones sent; wait: none due — sleep till the first (false: there are none)
static bool k_timers_fire(bool wait) {
    if (!k_timers)
        return false;
    if (wait && k_timers->at > emscripten_get_now())
        emscripten_sleep((unsigned)(k_timers->at - emscripten_get_now()) + 1);
    double now = emscripten_get_now();
    while (k_timers && k_timers->at <= now) {
        k_Timer *t = k_timers;
        k_timers = t->next;
        bool yes = true;
        k_Sel s = {t->ch, &yes, true, false};
        if (t->close_)
            k_chan_close(t->ch);
        else if (!t->ch->closed)
            k_sel_try(&s, "after");
        if (k_chan_unref(t->ch))
            k_chan_free(t->ch);
        free(t);
    }
    return true;
}
#endif /* K_TASKS */

#ifdef K_PARALLEL
// parallel for, one thread: the parts one after another (the same parts: the same sums)
#define K_PAR_PARTS 64
typedef void (*k_ParFn)(void *ctx, int part, k_int from, k_int to);

static K_UNUSED void k_par_for(k_ParFn fn, void *ctx, k_int count) {
    if (count <= 0)
        return;
    for (int part = 0; part < K_PAR_PARTS; part++) {
        k_int from = k_par_bound(count, part, K_PAR_PARTS), to = k_par_bound(count, part + 1, K_PAR_PARTS);
        if (from < to)
            fn(ctx, part, from, to);
    }
}
#endif /* K_PARALLEL */
#endif /* K_SINGLE */

#ifdef K_HOT_RUNTIME
static void *k_hot_context(void) {
#if defined(K_TASKS) && defined(K_THREADS)
    return (void *)K_CUR;
#elif defined(K_TASKS) && defined(K_SINGLE)
    return (void *)k_tk.cur;
#else
    return NULL;
#endif
}
#endif
// --- std:os (what lang/std/os.k calls; there only when it's imported) ------------------

#ifdef K_STD_OS
#include <errno.h>
#include <sys/stat.h>
#if defined(__XCC) && !defined(ENOTEMPTY)
#define ENOTEMPTY 39
#endif
#if defined(__XCC) && !defined(ENOSYS)
#define ENOSYS 38
#endif
#if defined(_WIN32)
#include <direct.h>
#include <windows.h>
#elif defined(__XCC)
#include <fcntl.h>
#include <unistd.h>
#else
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/wait.h>
#include <unistd.h>
#endif
static int k_os_argc_;
static char **k_os_argv_;

static K_UNUSED void k_os_args_init(int argc, char **argv) {
    k_os_argc_ = argc;
    k_os_argv_ = argv;
}

static K_UNUSED k_int k_os_argc(void) {
    return k_os_argc_;
}

static K_UNUSED k_String k_os_arg(k_int i) {
    return k_String_from(i >= 0 && i < k_os_argc_ ? k_str_from_c((const u8 *)k_os_argv_[i]) : (k_str){0});
}

// (a path for C: with the 0 at the end; freed by the caller)
static char *k_os_cpath(k_str s) {
    char *p = (char *)k_alloc((size_t)s.len + 1);
    if (s.len)
        memcpy(p, s.ptr, (size_t)s.len);
    p[s.len] = 0;
    return p;
}

static k_Error k_os_error(const char *what, k_str path, int err) {
    const char *why = strerror(err);
    switch (err) {
    case ENOENT:
        why = "нет такого файла или папки";
        break;
    case EACCES:
    case EPERM:
        why = "нет доступа";
        break;
    case EISDIR:
        why = "это папка";
        break;
    case ENOTDIR:
        why = "в пути не папка";
        break;
    case ENOSPC:
        why = "нет места на диске";
        break;
    case ENOTEMPTY:
    case EEXIST:
        why = "папка не пуста";
        break;
    case EROFS:
        why = "только для чтения";
        break;
#if defined(__EMSCRIPTEN__) || defined(__XCC)
    case ENOSYS:
        why = "в браузере этого нет";
        break;
#endif
    }
    char b[1024];
    snprintf(b, sizeof b, "%s «%.*s»: %s", what, (int)(path.len > 900 ? 900 : path.len), (const char *)path.ptr, why);
    return k_error_from_str((k_str){(const u8 *)b, (k_int)strlen(b)});
}

// 0: nothing there, 1: a file, 2: a folder
static K_UNUSED k_int k_os_kind(k_str path) {
    char *p = k_os_cpath(path);
    struct stat st;
    int r = stat(p, &st);
    free(p);
    if (r != 0)
        return 0;
    return (st.st_mode & S_IFMT) == S_IFDIR ? 2 : 1;
}

static K_UNUSED bool k_os_env(k_str name, k_String *out) {
    char *p = k_os_cpath(name);
    const char *v = getenv(p);
    free(p);
    if (!v)
        return false;
    k_String_drop(out);
    *out = k_String_from(k_str_from_c((const u8 *)v));
    return true;
}

static K_UNUSED void k_os_exit(k_int code) {
    fflush(stdout);
    exit((int)code);
}

// os.stopping(): Ctrl+C, kill — a request, from its first call on (before it: as C does — at once).
// The handler only sets a flag (all a signal's handler may do); a second request: out at once.
#if defined(__XCC)
static K_UNUSED bool k_os_stopping(void) {
    return false;
} // (Kontur Web: no signals there)
#else
#include <signal.h>
static volatile sig_atomic_t k_os_stop_asked;
static volatile sig_atomic_t k_os_stop_set;

static void k_os_on_stop(int sig) {
    if (k_os_stop_asked)
        _Exit(128 + sig);
    k_os_stop_asked = 1;
    signal(sig, k_os_on_stop); // (some systems reset it after one)
}

static K_UNUSED bool k_os_stopping(void) {
    if (!k_os_stop_set) {
        k_os_stop_set = 1;
        signal(SIGINT, k_os_on_stop);
#ifdef SIGTERM
        signal(SIGTERM, k_os_on_stop);
#endif
    }
    return k_os_stop_asked != 0;
}
#endif

static K_UNUSED k_Error k_os_make_dir(k_str path) {
    char *p = k_os_cpath(path);
#if defined(_WIN32)
    int r = _mkdir(p);
#else
    int r = mkdir(p, 0755);
#endif
    int err = errno;
    free(p);
    if (r != 0 && err == EEXIST)
        return k_os_kind(path) == 2 ? (k_Error){0} : k_os_error("не создаётся папка", path, ENOTDIR);
    if (r != 0)
        return k_os_error("не создаётся папка", path, err);
    return (k_Error){0};
}

static int k_os_cmp_names(const void *a, const void *b) {
    return strcmp(*(char *const *)a, *(char *const *)b);
}

// os.list_dir: the names in a folder (not . and ..), in order, each ended by a 0 byte
#if defined(__XCC)
static K_UNUSED k_Error k_os_list_dir(k_str path, k_String *out) {
    (void)out;
    return k_os_error("не читается папка", path, ENOSYS);
}
#else
static K_UNUSED k_Error k_os_list_dir(k_str path, k_String *out) {
    char **names = NULL;
    size_t n = 0, cap = 0;
    char *p = k_os_cpath(path);
#if defined(_WIN32)
    char *pat = (char *)k_alloc(strlen(p) + 3);
    sprintf(pat, "%s\\*", p);
    WIN32_FIND_DATAA fd;
    HANDLE h = FindFirstFileA(pat, &fd);
    free(pat);
    free(p);
    if (h == INVALID_HANDLE_VALUE)
        return k_os_error("не читается папка", path, k_os_kind(path) == 0 ? ENOENT : ENOTDIR);
    do {
        const char *name = fd.cFileName;
#else
    DIR *d = opendir(p);
    int err = errno;
    free(p);
    if (!d)
        return k_os_error("не читается папка", path, err);
    for (struct dirent *e; (e = readdir(d));) {
        const char *name = e->d_name;
#endif
        if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0)
            continue;
        if (n == cap) {
            cap = cap ? cap * 2 : 16;
            names = (char **)k_realloc(names, cap * sizeof *names);
        }
        size_t len = strlen(name);
        names[n] = (char *)k_alloc(len + 1);
        memcpy(names[n++], name, len + 1);
#if defined(_WIN32)
    } while (FindNextFileA(h, &fd));
    FindClose(h);
#else
    }
    closedir(d);
#endif
    if (n > 1)
        qsort(names, n, sizeof *names, k_os_cmp_names);
    k_String s = {0};
    for (size_t i = 0; i < n; i++) {
        k_String_push(&s, (k_str){(const u8 *)names[i], (k_int)strlen(names[i]) + 1});
        free(names[i]);
    }
    free(names);
    k_String_drop(out);
    *out = s;
    return (k_Error){0};
}
#endif

// os.run: the program and its arguments (each ended by a 0 byte); waited for — its output, its
// errors' output, its exit code. An error only when it didn't start.
#if defined(__EMSCRIPTEN__) || defined(__XCC)
static K_UNUSED k_Error k_os_run(k_str args, k_String *out, k_String *errout, k_int *code) {
    (void)out, (void)errout, (void)code;
    return k_os_error("не запускается", k_str_from_c((const u8 *)args.ptr), ENOSYS);
    // ENOSYS tells the caller that the browser cannot start child processes.
}
#elif defined(_WIN32)
// (one argument as Windows reads it back: in quotes, its \ before a " doubled)
static void k_os_quote(k_String *cl, const char *a) {
    if (cl->len)
        k_String_push_byte(cl, ' ');
    if (*a && !strpbrk(a, " \t\"")) {
        k_String_push(cl, k_str_from_c((const u8 *)a));
        return;
    }
    k_String_push_byte(cl, '"');
    for (const char *q = a;; q++) {
        int slashes = 0;
        while (*q == '\\')
            q++, slashes++;
        if (!*q) {
            for (int i = 0; i < slashes * 2; i++)
                k_String_push_byte(cl, '\\');
            break;
        }
        for (int i = 0; i < (*q == '"' ? slashes * 2 + 1 : slashes); i++)
            k_String_push_byte(cl, '\\');
        k_String_push_byte(cl, (u8)*q);
    }
    k_String_push_byte(cl, '"');
}

static bool k_os_drain(HANDLE h, k_String *to) {
    DWORD avail = 0, got = 0;
    if (!PeekNamedPipe(h, NULL, 0, NULL, &avail, NULL))
        return false;
    while (avail > 0) {
        u8 b[4096];
        if (!ReadFile(h, b, avail < sizeof b ? avail : (DWORD)sizeof b, &got, NULL) || got == 0)
            return false;
        k_String_push(to, (k_str){b, (k_int)got});
        avail -= got;
    }
    return true;
}

static K_UNUSED k_Error k_os_run(k_str args, k_String *out, k_String *errout, k_int *code) {
    k_String cl = {0};
    for (k_int i = 0; i < args.len; i += (k_int)strlen((const char *)args.ptr + i) + 1)
        k_os_quote(&cl, (const char *)args.ptr + i);
    k_String_push_byte(&cl, 0);
    SECURITY_ATTRIBUTES sa = {sizeof sa, NULL, TRUE};
    HANDLE or_, ow, er, ew;
    CreatePipe(&or_, &ow, &sa, 0);
    CreatePipe(&er, &ew, &sa, 0);
    SetHandleInformation(or_, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(er, HANDLE_FLAG_INHERIT, 0);
    STARTUPINFOA si;
    memset(&si, 0, sizeof si);
    si.cb = sizeof si;
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = ow;
    si.hStdError = ew;
    PROCESS_INFORMATION pi;
    BOOL ok = CreateProcessA(NULL, (char *)cl.ptr, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi);
    k_String_drop(&cl);
    CloseHandle(ow);
    CloseHandle(ew);
    if (!ok) {
        CloseHandle(or_);
        CloseHandle(er);
        return k_os_error("не запускается", k_str_from_c(args.ptr), ENOENT);
    }
    k_String o = {0}, e = {0};
    for (;;) {
        bool a = k_os_drain(or_, &o), b = k_os_drain(er, &e);
        if (WaitForSingleObject(pi.hProcess, 0) == WAIT_OBJECT_0) {
            k_os_drain(or_, &o);
            k_os_drain(er, &e);
            break;
        }
        if (!a && !b) {
            WaitForSingleObject(pi.hProcess, INFINITE);
            break;
        }
        Sleep(1);
    }
    DWORD ec = 0;
    GetExitCodeProcess(pi.hProcess, &ec);
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);
    CloseHandle(or_);
    CloseHandle(er);
    k_String_drop(out);
    k_String_drop(errout);
    *out = o;
    *errout = e;
    *code = (k_int)ec;
    return (k_Error){0};
}
#else
static K_UNUSED k_Error k_os_run(k_str args, k_String *out, k_String *errout, k_int *code) {
    char **argv = NULL;
    size_t n = 0;
    for (k_int i = 0; i < args.len; i += (k_int)strlen((const char *)args.ptr + i) + 1) {
        argv = (char **)k_realloc(argv, (n + 2) * sizeof *argv);
        argv[n++] = (char *)args.ptr + i;
    }
    argv[n] = NULL;
    int po[2], pe[2], pc[2];
    if (pipe(po) != 0 || pipe(pe) != 0 || pipe(pc) != 0) {
        free(argv);
        return k_os_error("не запускается", k_str_from_c(args.ptr), errno);
    }
    fcntl(pc[1], F_SETFD, FD_CLOEXEC);
    pid_t pid = fork();
    if (pid == 0) {
        // (in the child: its output into the pipes; didn't start — errno back through pc)
        dup2(po[1], 1);
        dup2(pe[1], 2);
        close(po[0]), close(pe[0]), close(po[1]), close(pe[1]), close(pc[0]);
        execvp(argv[0], argv);
        int err = errno;
        if (write(pc[1], &err, sizeof err) < 0) {
        }
        _exit(127);
    }
    int fork_err = errno;
    free(argv);
    close(po[1]), close(pe[1]), close(pc[1]);
    if (pid < 0) {
        close(po[0]), close(pe[0]), close(pc[0]);
        return k_os_error("не запускается", k_str_from_c(args.ptr), fork_err);
    }
    int exec_err = 0;
    ssize_t got = read(pc[0], &exec_err, sizeof exec_err);
    close(pc[0]);
    k_String o = {0}, e = {0};
    struct pollfd fds[2] = {{po[0], POLLIN, 0}, {pe[0], POLLIN, 0}};
    for (int open_ = 2; open_ > 0;) {
        if (poll(fds, 2, -1) < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        for (int k = 0; k < 2; k++) {
            if (fds[k].fd < 0 || !(fds[k].revents & (POLLIN | POLLHUP | POLLERR)))
                continue;
            u8 b[65536];
            ssize_t r = read(fds[k].fd, b, sizeof b);
            if (r > 0) {
                k_String_push(k ? &e : &o, (k_str){b, (k_int)r});
            } else if (r == 0 || errno != EINTR) {
                close(fds[k].fd);
                fds[k].fd = -1;
                open_--;
            }
        }
    }
    int st = 0;
    while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {
    }
    if (got == (ssize_t)sizeof exec_err) {
        k_String_drop(&o);
        k_String_drop(&e);
        return k_os_error("не запускается", k_str_from_c(args.ptr), exec_err);
    }
    k_String_drop(out);
    k_String_drop(errout);
    *out = o;
    *errout = e;
    *code = WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
    return (k_Error){0};
}
#endif
#endif

// --- std:time (what lang/std/time.k calls) ------------------------------------------------

#ifdef K_STD_TIME
#include <errno.h>
#include <time.h>
#ifdef K_TASKS
static bool k_task_sleep(i64 ns);
#else
#define k_task_sleep(ns) false
#endif

#if defined(_WIN32)
#include <windows.h>

static K_UNUSED i64 k_time_ns(void) {
    LARGE_INTEGER f, c;
    QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&c);
    return (i64)((double)c.QuadPart * 1e9 / (double)f.QuadPart);
}

static K_UNUSED void k_time_sleep_ns(i64 ns) {
    if (ns > 0 && !k_task_sleep(ns))
        Sleep((DWORD)(ns / 1000000));
}
#elif defined(__XCC)
// (xcc, Kontur Web: the one clock it has; to wait — to look at it)
static K_UNUSED i64 k_time_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    return (i64)t.tv_sec * 1000000000 + (i64)t.tv_nsec;
}

static K_UNUSED void k_time_sleep_ns(i64 ns) {
    if (ns <= 0 || k_task_sleep(ns))
        return;
    i64 until = k_time_ns() + ns;
    while (k_time_ns() < until) {
    }
}
#else
// (monotonic: from some moment, never back — for measuring, not the date)
static K_UNUSED i64 k_time_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (i64)t.tv_sec * 1000000000 + (i64)t.tv_nsec;
}

static K_UNUSED void k_time_sleep_ns(i64 ns) {
    if (ns <= 0 || k_task_sleep(ns))
        return;
    struct timespec t = {(time_t)(ns / 1000000000), (long)(ns % 1000000000)};
    while (nanosleep(&t, &t) != 0 && errno == EINTR) {
    }
}
#endif
static K_UNUSED i64 k_time_unix(void) {
    return (i64)time(NULL);
}

#ifdef K_TASKS
// (in a task: put aside till then — its thread runs the others; true: slept so)
static bool k_task_sleep(i64 ns) {
#ifdef K_RUNTIME_KONTUR
    return kr_timer_task_sleep(ns);
#else

#ifdef K_THREADS
    if (!K_CUR)
        return false;
#else
    if (!k_tk.cur)
        return false;
#endif
    k_Chan *c = k_after((f64)ns / 1e9, "time.sleep");
    bool v;
    k_chan_recv(c, &v, "time.sleep");
    if (k_chan_unref(c))
        k_chan_free(c);
    return true;

#endif
}
#endif
#endif

#ifdef K_TASKS
// group(timeout: s) { task f() }: what its tasks see in task.stopping() — the time is up, or
// a task of it ended with an error; or the group around it stops. They end themselves then
// (nothing is stopped by force); the group waits for them all, as it always does. What they
// wait for meanwhile — a channel, time.sleep, a socket — they stop waiting for: done is closed
// then, and each wait of theirs waits on it too (k_select_stop).
typedef struct k_Group {
    int refs; // the group's own and its tasks' (atomic)
    int stop; // (atomic)
    double deadline; // (k_group_now's seconds; 0: none)
    struct k_Group *up; // the group of the task that opened this one
    k_Chan *done; // closed when it stops (its time: by the timers — k_deadline)
    void *timer; // (its time's: k_deadline_cancel at its end)
} k_Group;

#ifndef K_RUNTIME_EXPORT
#if defined(__GNUC__)
#define K_RUNTIME_EXPORT __attribute__((visibility("hidden")))
#else
#define K_RUNTIME_EXPORT
#endif
#endif
K_RUNTIME_EXPORT k_int kr_group_owner(k_int);
K_RUNTIME_EXPORT k_int kr_group_task(k_int);
K_RUNTIME_EXPORT k_int kr_group_ref(k_int);
K_RUNTIME_EXPORT void kr_group_unref(k_int);
K_RUNTIME_EXPORT k_int kr_group_new(f64);
K_RUNTIME_EXPORT void kr_group_stop(k_int);
K_RUNTIME_EXPORT void kr_group_enter(k_int);
K_RUNTIME_EXPORT void kr_group_leave(void);
K_RUNTIME_EXPORT bool kr_group_stopping(void);
K_RUNTIME_EXPORT k_int kr_group_select_stop(k_int,k_int,k_int,k_int,k_int,k_int);
K_RUNTIME_EXPORT bool kr_group_receive_firm(k_int,k_int,k_int);

static double k_group_now(void) {
#if defined(K_SINGLE)
    return emscripten_get_now() / 1000.0;
#else
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
#endif
}

static k_Task *k_task_now(void) {
#if defined(K_THREADS)
    return K_CUR;
#else
    return k_tk.cur;
#endif
}

// (one thread: no atomics needed; TinyCC: under the common lock)
static int k_group_add(int *x, int d) {
#if defined(K_THREADS) && defined(__TINYC__)
    pthread_mutex_lock(&k_atom_mu);
    int v = *x += d;
    pthread_mutex_unlock(&k_atom_mu);
    return v;
#elif defined(K_THREADS)
    return __atomic_add_fetch(x, d, __ATOMIC_ACQ_REL);
#else
    return *x += d;
#endif
}

// (a task's group — a task made into steps never has one: no such field)
#if defined(K_THREADS)
static k_StackTask *k_group_owner(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return (k_StackTask *)(intptr_t)kr_group_owner((k_int)(intptr_t)t);
#else

    return t && !t->stepped ? k_stacked(t) : 0;

#endif
}
#else
typedef k_Task k_StackTask;
static k_StackTask *k_group_owner(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return (k_StackTask *)(intptr_t)kr_group_owner((k_int)(intptr_t)t);
#else

    return t;

#endif
}
#endif

static k_Group *k_task_group(k_Task *t) {
#ifdef K_RUNTIME_KONTUR
    return (k_Group *)(intptr_t)kr_group_task((k_int)(intptr_t)t);
#else

    k_StackTask *owner = k_group_owner(t);
    return owner ? owner->group : 0;

#endif
}

static K_UNUSED k_Group *k_group_ref(k_Group *g) {
#ifdef K_RUNTIME_KONTUR
    return (k_Group *)(intptr_t)kr_group_ref((k_int)(intptr_t)g);
#else

    if (g)
        k_group_add(&g->refs, 1);
    return g;

#endif
}

static K_UNUSED void k_group_unref(k_Group *g) {
#ifdef K_RUNTIME_KONTUR
    kr_group_unref((k_int)(intptr_t)g);
#else

    while (g && k_group_add(&g->refs, -1) == 0) {
        k_Group *up = g->up;
        if (g->timer)
            k_deadline_cancel(g->timer);
        if (k_chan_unref(g->done))
            k_chan_free(g->done);
        free(g);
        g = up;
    }

#endif
}

// (timeout: <= 0 — none; the group of the task we're in: the one around it)
static K_UNUSED k_Group *k_group_new(f64 timeout) {
#ifdef K_RUNTIME_KONTUR
    return (k_Group *)(intptr_t)kr_group_new(timeout);
#else

    k_Group *g = (k_Group *)calloc(1, sizeof *g);
    if (!g)
        k_die("нет памяти");
    g->refs = 1;
    g->done = k_chan_new(1, 1, "group");
    if (timeout > 0) {
        g->deadline = k_group_now() + timeout;
        g->timer = k_deadline(timeout, g->done);
    }
    k_Task *t = k_task_now();
    g->up = k_group_ref(k_task_group(t));
    return g;

#endif
}

static K_UNUSED void k_group_stop(k_Group *g) {
#ifdef K_RUNTIME_KONTUR
    kr_group_stop((k_int)(intptr_t)g);
#else

#if defined(K_THREADS)
    if (k_cas(&g->stop, 0, 1))
        k_chan_close(g->done);
#else
    if (!g->stop) {
        g->stop = 1;
        k_chan_close(g->done);
    }
#endif

#endif
}

// (a task of the group: it runs in it — from its start to its end)
static K_UNUSED void k_group_enter(k_Group *g) {
#ifdef K_RUNTIME_KONTUR
    kr_group_enter((k_int)(intptr_t)g);
#else

    k_StackTask *t = k_group_owner(k_task_now());
    if (t)
        t->group = g;

#endif
}

static K_UNUSED void k_group_leave(void) {
#ifdef K_RUNTIME_KONTUR
    kr_group_leave();
#else

    k_StackTask *t = k_group_owner(k_task_now());
    if (t)
        t->group = 0;

#endif
}

static K_UNUSED bool k_task_stopping(void) {
#ifdef K_RUNTIME_KONTUR
    return kr_group_stopping();
#else

    k_StackTask *t = k_group_owner(k_task_now());
    for (k_Group *g = t ? t->group : 0; g; g = g->up) {
#if defined(K_THREADS)
        if (K_LOAD(g->stop) || K_LOAD(g->done->closed))
            return true;
#else
        if (g->stop || g->done->closed)
            return true;
#endif
        if (g->deadline > 0 && k_group_now() >= g->deadline) {
            k_group_stop(g);
            return true;
        }
    }
    return false;

#endif
}

// (k_select of a task of a group, with no default) its groups' done as cases too: one of them
// closed — the wait ends, -3 (a recv: none; a send: not sent). -4: not a task of a group, or a
// wait that doesn't end so (k_chan_recv_firm).
static int k_select_stop(k_Sel *cs, int n, unsigned *rotation, const char *where) {
#ifdef K_RUNTIME_KONTUR
    k_Sel buf[9]; u8 junk[8];
    return (int)kr_group_select_stop((k_int)(intptr_t)cs,n,(k_int)(intptr_t)rotation,(k_int)(intptr_t)where,(k_int)(intptr_t)buf,(k_int)(intptr_t)junk);
#else

    k_StackTask *t = k_group_owner(k_task_now());
    if (!t || !t->group || t->firm)
        return -4;
    k_Chan *dones[8];
    int d = 0;
    for (k_Group *g = t->group; g && d < 8; g = g->up)
        dones[d++] = g->done;
    k_Sel buf[9];
    k_Sel *all = n + d <= 9 ? buf : (k_Sel *)k_alloc(sizeof(k_Sel) * (size_t)(n + d));
    memcpy(all, cs, sizeof(k_Sel) * (size_t)n);
    u8 junk[8];
    for (int j = 0; j < d; j++) {
        memset(&all[n + j], 0, sizeof(k_Sel));
        all[n + j].ch = dones[j];
        all[n + j].val = junk;
    }
    int r = k_select_(all, n + d, false, rotation, where);
    for (int i = 0; i < n; i++) {
        cs[i].ok = all[i].ok;
#if defined(K_THREADS)
        cs[i].hand = all[i].hand;
#endif
    }
    if (all != buf)
        free(all);
    return r >= n ? -3 : r;

#endif
}

// (the group's own tasks' ends, a task's result: waited for even when the group stops)
static K_UNUSED bool k_chan_recv_firm(k_Chan *c, void *out, const char *where) {
#ifdef K_RUNTIME_KONTUR
    return kr_group_receive_firm((k_int)(intptr_t)c,(k_int)(intptr_t)out,(k_int)(intptr_t)where);
#else

    k_StackTask *t = k_group_owner(k_task_now());
    if (!t || !t->group)
        t = 0; // (not a group's: nothing ends its waits)
    if (t)
        t->firm++;
    bool got = k_chan_recv(c, out, where);
    if (t)
        t->firm--;
    return got;

#endif
}
#endif

// --- std:math (lang/std/math.k: the f64 ones here, as c_sqrt; the f32 ones — C's sqrtf) ---------

#ifdef K_STD_MATH
#include <math.h>

/* Scalar standard roots may use pure compiler intrinsics for vectorization.
 * Mark only those intrinsic names pure: ordinary foreign sqrt/sqrtf keep their
 * libm declarations and domain-error handling in the same translation unit. */
#if defined(__GNUC__) && !defined(__TINYC__) && !defined(__XCC)
extern float __builtin_sqrtf(float) __attribute__((const));
extern double __builtin_sqrt(double) __attribute__((const));

static inline K_UNUSED f64 c_sqrt(f64 x) {
    return __builtin_sqrt(x);
}

static inline K_UNUSED f32 c_sqrtf(f32 x) {
    return __builtin_sqrtf(x);
}
#else
static inline K_UNUSED f64 c_sqrt(f64 x) {
    return sqrt(x);
}

static inline K_UNUSED f32 c_sqrtf(f32 x) {
    return sqrtf(x);
}
#endif

static inline K_UNUSED f64 c_exp(f64 x) {
    return exp(x);
}

static inline K_UNUSED f64 c_log(f64 x) {
    return log(x);
}

static inline K_UNUSED f64 c_log2(f64 x) {
    return log2(x);
}

static inline K_UNUSED f64 c_log10(f64 x) {
    return log10(x);
}

static inline K_UNUSED f64 c_sin(f64 x) {
    return sin(x);
}

static inline K_UNUSED f64 c_cos(f64 x) {
    return cos(x);
}

static inline K_UNUSED f64 c_tan(f64 x) {
    return tan(x);
}

static inline K_UNUSED f64 c_asin(f64 x) {
    return asin(x);
}

static inline K_UNUSED f64 c_acos(f64 x) {
    return acos(x);
}

static inline K_UNUSED f64 c_atan(f64 x) {
    return atan(x);
}

static inline K_UNUSED f64 c_floor(f64 x) {
    return floor(x);
}

static inline K_UNUSED f64 c_ceil(f64 x) {
    return ceil(x);
}

static inline K_UNUSED f64 c_round(f64 x) {
    return round(x);
}

static inline K_UNUSED f64 c_trunc(f64 x) {
    return trunc(x);
}

static inline K_UNUSED f64 c_pow(f64 x, f64 y) {
    return pow(x, y);
}

static inline K_UNUSED f64 c_hypot(f64 x, f64 y) {
    return hypot(x, y);
}

static inline K_UNUSED f64 c_cbrt(f64 x) {
    return cbrt(x);
}

// (a number's bits, and back: memcpy — C's way, the compiler makes it one move)
static inline K_UNUSED u32 c_f32_bits(f32 x) {
    u32 u;
    memcpy(&u, &x, 4);
    return u;
}

static inline K_UNUSED u64 c_f64_bits(f64 x) {
    u64 u;
    memcpy(&u, &x, 8);
    return u;
}

static inline K_UNUSED f32 c_f32_from_bits(u32 u) {
    f32 x;
    memcpy(&x, &u, 4);
    return x;
}

static inline K_UNUSED f64 c_f64_from_bits(u64 u) {
    f64 x;
    memcpy(&x, &u, 8);
    return x;
}

static inline K_UNUSED f64 c_exp2(f64 x) {
    return exp2(x);
}

static inline K_UNUSED f64 c_sinh(f64 x) {
    return sinh(x);
}

static inline K_UNUSED f64 c_cosh(f64 x) {
    return cosh(x);
}

static inline K_UNUSED f64 c_tanh(f64 x) {
    return tanh(x);
}

static inline K_UNUSED f64 c_atan2(f64 x, f64 y) {
    return atan2(x, y);
}

static inline K_UNUSED f64 c_fmod(f64 x, f64 y) {
    return fmod(x, y);
}
#endif

#ifdef K_STD_SORT
/* Bounded counting sort for large lists of densely spaced int keys.
 * The range check uses unsigned differences even across INT64_MIN/MAX.
 * Never modify the input until the full range and scratch space are known. */
static K_UNUSED bool k_sort_dense_int(k_int *data, k_int n) {
    if (n < 4096 || n > UINT32_MAX) return false;
    u64 budget = n < 262144 ? (u64)n / 4 : 65536;
    k_int lo = data[0], hi = lo;
    for (k_int i = 1; i < n; i++) {
        k_int v = data[i];
        if (v < lo) lo = v;
        if (v > hi) hi = v;
        if ((u64)hi - (u64)lo >= budget) return false;
    }
    if (lo == hi) return true;
    size_t bins = (size_t)((u64)hi - (u64)lo) + 1;
    u32 *counts = (u32 *)calloc(bins, sizeof(u32));
    if (!counts) return false;
    for (k_int i = 0; i < n; i++)
        counts[(size_t)(data[i] - lo)]++;
    k_int at = 0;
    for (size_t i = 0; i < bins; i++) {
        k_int value = lo + (k_int)i;
        for (u32 left = counts[i]; left; left--) data[at++] = value;
    }
    free(counts);
    return true;
}
#endif

/* Share the instruction/OS capability check between string scanning and
 * independent CPU maps. No compiler runtime dispatcher is required. */
#if (defined(K_STD_STRINGS) || defined(K_LANE_MAPS)) && !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && (defined(__GNUC__) || defined(__clang__)) && (defined(__x86_64__) || defined(__i386__)) && !defined(__COSMOPOLITAN__)
#include <cpuid.h>
#define K_X86_VECTORS 1
static K_UNUSED int k_cpu_vector_bytes(void) {
    static int cached;
    int bytes = __atomic_load_n(&cached, __ATOMIC_RELAXED);
    if (bytes) return bytes;
    unsigned a, b, c, d;
    bytes = 16;
    if (__get_cpuid(1, &a, &b, &c, &d) && (c & bit_OSXSAVE) && (c & bit_AVX)) {
        unsigned low, high;
        __asm__("xgetbv" : "=a"(low), "=d"(high) : "c"(0));
        if ((low & 6) == 6 && __get_cpuid_count(7, 0, &a, &b, &c, &d) && (b & bit_AVX2)) {
            bytes = 32;
            /* XMM, YMM, opmask, ZMM_Hi256 and Hi16_ZMM must all be saved. */
            if ((low & 0xe6) == 0xe6 && (b & (1u << 16))) bytes = 64;
        }
    }
    __atomic_store_n(&cached, bytes, __ATOMIC_RELAXED);
    return bytes;
}
#endif

// --- std:strings (lang/std/strings.k) ------------------------------------------------------

#ifdef K_STD_STRINGS
/* Each group fits in a single 32-bit word, with the first digit low on
 * either endian. XOR maps ASCII decimal to 0..9. Reject high bits and
 * values that set one on adding 118 before combining pairs of digits. */
static inline K_UNUSED k_int k_strings_digits(k_str s) {
    if (s.len < 1 || s.len > 18) return -1;
    const u8 *p = s.ptr;
    k_int n = s.len, v = 0;
    while (n >= 4) {
        u32 x = (u32)p[0] | (u32)p[1] << 8 | (u32)p[2] << 16 | (u32)p[3] << 24;
        x ^= 0x30303030u;
        if ((x | (x + 0x76767676u)) & 0x80808080u) return -1;
        u32 pairs = (x * 10 + (x >> 8)) & 0x00ff00ffu;
        v = v * 10000 + (pairs & 255) * 100 + (pairs >> 16);
        p += 4;
        n -= 4;
    }
    for (; n; n--, p++) {
        unsigned d = (unsigned)*p - '0';
        if (d > 9) return -1;
        v = v * 10 + d;
    }
    return v;
}

/* Skip a run of ASCII without reading past the borrowed slice. */
#if defined(K_X86_VECTORS)
#include <immintrin.h>
#define K_ASCII_AVX2 1
__attribute__((target("avx2"))) static k_int k_ascii_avx2(const u8 *p, k_int n) {
    k_int i = 0;
    while (n - i >= 32) {
        unsigned bits = (unsigned)_mm256_movemask_epi8(_mm256_loadu_si256((const __m256i *)(p + i)));
        if (bits) return i + __builtin_ctz(bits);
        i += 32;
    }
    return i;
}
#elif !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && defined(__aarch64__) && defined(__ARM_NEON)
#include <arm_neon.h>
#define K_ASCII_NEON 1
#endif
static K_UNUSED k_int k_strings_ascii_end(k_str text, k_int at) {
    if (at < 0 || at >= text.len) return at;
    const u8 *p = text.ptr + at;
    k_int n = text.len - at, i = 0;
#if defined(K_ASCII_AVX2)
    if (n >= 32 && k_cpu_vector_bytes() >= 32) {
        i = k_ascii_avx2(p, n);
        if (i < n && (p[i] & 0x80)) return at + i;
    }
#elif defined(K_ASCII_NEON)
    while (n - i >= 16 && vmaxvq_u8(vld1q_u8(p + i)) < 128) i += 16;
#endif
    while (n - i >= 8) {
        u64 word;
        memcpy(&word, p + i, 8);
        if (word & 0x8080808080808080ULL) break;
        i += 8;
    }
    while (i < n && p[i] < 128) i++;
    return at + i;
}

// One-to-one ASCII, Latin and Cyrillic pairs that keep the UTF-8 byte width.
static inline K_UNUSED unsigned k_case_pair(unsigned r, bool upper) {
    if (r < 128)
        return r - (upper ? 'a' : 'A') < 26 ? r ^ 32u : r;
    if ((r >= 0xc0 && r <= 0xfe && (r & ~32u) != 0xd7 && r != 0xdf) ||
        (r >= 0x410 && r <= 0x44f)) {
        unsigned base = r >= 0x410 ? 0x410 : 0xc0;
        return base + ((r - base) & 31) + (upper ? 0 : 32);
    }
    if ((r >= 0x400 && r <= 0x40f) || (r >= 0x450 && r <= 0x45f))
        return (upper ? 0x400 : 0x450) + (r & 15);
    if (r == 0xff || r == 0x178) return upper ? 0x178 : 0xff;
    if (r == 0x4c0 || r == 0x4cf) return upper ? 0x4c0 : 0x4cf;
    if ((r >= 0x100 && r <= 0x12f) || (r >= 0x132 && r <= 0x137) ||
        (r >= 0x14a && r <= 0x177) || (r >= 0x460 && r <= 0x481) ||
        (r >= 0x48a && r <= 0x4bf) || (r >= 0x4d0 && r <= 0x52f))
        return (r & ~1u) + !upper;
    if ((r >= 0x139 && r <= 0x148) || (r >= 0x179 && r <= 0x17e) ||
        (r >= 0x4c1 && r <= 0x4ce))
        return ((r - 1) & ~1u) + 1 + !upper;
    return r;
}

// Unmatched and truncated byte sequences pass through unchanged.
static inline K_UNUSED k_String k_strings_case(k_str s, bool upper) {
    k_String out = {0};
    k_String_reserve(&out, s.len);
    const u8 first = upper ? 'a' : 'A';
    for (k_int i = 0; i < s.len; i++) {
        u8 b = s.ptr[i];
        if (b < 128) {
            out.ptr[i] = (unsigned)(b - first) < 26 ? b ^ 32 : b;
        } else if (b >= 0xc3 && b <= 0xd4 && i + 1 < s.len && (s.ptr[i + 1] & 0xc0) == 0x80) {
            unsigned r = k_case_pair(((b & 31u) << 6) | (s.ptr[i + 1] & 63u), upper);
            out.ptr[i] = (u8)(0xc0 | (r >> 6));
            out.ptr[++i] = (u8)(0x80 | (r & 63));
        } else {
            out.ptr[i] = b;
        }
    }
    out.len = s.len;
    return out;
}

static k_rune k_ru_weight(k_rune r) {
    if (r >= 0x410 && r <= 0x42f)
        r += 0x20;
    if (r == 0x401)
        r = 0x451;
    if (r < 128 || (r >= 0xc0 && r <= 0x17e))
        r = (k_rune)k_case_pair((unsigned)r, false);
    if (r == 0x451)
        return 0x435 * 2 + 1;
    return r * 2;
}

static K_UNUSED k_int k_strings_compare_ru(k_str a, k_str b) {
    k_int i = 0, j = 0;
    while (i < a.len && j < b.len) {
        k_rune x = k_ru_weight(k_str_next_rune(a, &i)), y = k_ru_weight(k_str_next_rune(b, &j));
        if (x != y)
            return x < y ? -1 : 1;
    }
    return i < a.len ? 1 : j < b.len ? -1
                                     : 0;
}

// (strtod: the program's locale is C's — the point is "." whatever the system's)
static K_UNUSED int k_strings_parse_float(k_str s, f64 *out) {
    if (s.len <= 0 || (uint64_t)s.len >= (size_t)-1)
        return false;
    /* (only a decimal: [+-]digits[.digits][e[+-]digits] — not strtod's 0x10, nan, inf) */
    const u8 *b = s.ptr;
    k_int i = 0, digits = 0;
    if (b[i] == '+' || b[i] == '-')
        i++;
    while (i < s.len && b[i] >= '0' && b[i] <= '9')
        i++, digits++;
    if (i < s.len && b[i] == '.') {
        i++;
        while (i < s.len && b[i] >= '0' && b[i] <= '9')
            i++, digits++;
    }
    if (!digits)
        return false;
    if (i < s.len && (b[i] == 'e' || b[i] == 'E')) {
        i++;
        if (i < s.len && (b[i] == '+' || b[i] == '-'))
            i++;
        if (i == s.len || !(b[i] >= '0' && b[i] <= '9'))
            return false;
        while (i < s.len && b[i] >= '0' && b[i] <= '9')
            i++;
    }
    if (i != s.len)
        return false;
    /* strtod needs a terminator, but s may be a slice. Keep short inputs on the stack. */
    char local[256];
    size_t n = (size_t)s.len;
    char *text = n < sizeof local ? local : (char *)k_alloc(n + 1);
    memcpy(text, b, n);
    text[n] = 0;
    f64 v = strtod(text, NULL);
    if (text != local)
        free(text);
    if (v - v != v - v)
        return 2; /* (1e309: past f64 — not ∞ said to be it) */
    *out = v;
    return true;
}
#endif

// --- std:rand (lang/std/rand.k) -----------------------------------------------------------

#ifdef K_STD_RAND
#include <time.h>

// (the shared one's seed: the time, the clock, where things are — each run its own)
static K_UNUSED u64 k_rand_entropy(void) {
    u64 x = (u64)time(NULL) * 6364136223846793005u;
    x ^= (u64)clock() << 17;
    x ^= (u64)(uintptr_t)&x;
    x ^= (u64)(uintptr_t)malloc;
    return x;
}
#endif

// --- std:json (json.encode / json.decode: the compiler writes each type's own; these are
// what they share) ----------------------------------------------------------------------------

#ifdef K_JSON
#include <math.h>
typedef struct {
    const u8 *s, *p, *end;
    int depth;
    char err[256];
} k_Json;

static K_UNUSED void k_json_fail(k_Json *j, const char *what) {
    if (j->err[0])
        return;
    int line = 1, col = 1;
    for (const u8 *q = j->s; q < j->p && q < j->end; q++) {
        if (*q == '\n') {
            line++;
            col = 1;
        } else if ((*q & 0xC0) != 0x80) {
            col++;
        }
    }
    snprintf(j->err, sizeof j->err, "json: строка %d, столбец %d: %s", line, col, what);
}

// "expected <want>, and here <what's there>"
static K_UNUSED void k_json_fail_want(k_Json *j, const char *want) {
    const char *here = "текст кончился";
    if (j->p < j->end) {
        u8 c = *j->p;
        here = c == '"' ? "строка" : c == '{'                           ? "объект {…}"
                                 : c == '['                             ? "список […]"
                                 : c == 't' || c == 'f'                 ? "true/false"
                                 : c == 'n'                             ? "null"
                                 : (c == '-' || (c >= '0' && c <= '9')) ? "число"
                                                                        : "непонятное";
    }
    char b[128];
    snprintf(b, sizeof b, "ожидалось %s, а здесь %s", want, here);
    k_json_fail(j, b);
}

static K_UNUSED void k_json_ws(k_Json *j) {
    while (j->p < j->end && (*j->p == ' ' || *j->p == '\t' || *j->p == '\n' || *j->p == '\r'))
        j->p++;
}

// the next is c (taken); else false (nothing taken)
static K_UNUSED bool k_json_is(k_Json *j, char c) {
    k_json_ws(j);
    if (j->p < j->end && *j->p == (u8)c) {
        j->p++;
        return true;
    }
    return false;
}

static K_UNUSED bool k_json_expect(k_Json *j, char c) {
    if (k_json_is(j, c))
        return true;
    char b[64];
    if (j->p >= j->end)
        snprintf(b, sizeof b, "ожидалось «%c», а текст кончился", c);
    else
        snprintf(b, sizeof b, "ожидалось «%c», а здесь «%c»", c, (char)*j->p);
    k_json_fail(j, b);
    return false;
}

static K_UNUSED bool k_json_word(k_Json *j, const char *w) {
    k_json_ws(j);
    size_t n = strlen(w);
    if ((size_t)(j->end - j->p) >= n && memcmp(j->p, w, n) == 0) {
        j->p += n;
        return true;
    }
    return false;
}

static K_UNUSED bool k_json_null(k_Json *j) {
    return k_json_word(j, "null");
}

static K_UNUSED int k_json_hex4(k_Json *j) {
    if (j->end - j->p < 4)
        return -1;
    int v = 0;
    for (int i = 0; i < 4; i++) {
        u8 c = j->p[i];
        v <<= 4;
        if (c >= '0' && c <= '9')
            v |= c - '0';
        else if (c >= 'a' && c <= 'f')
            v |= c - 'a' + 10;
        else if (c >= 'A' && c <= 'F')
            v |= c - 'A' + 10;
        else
            return -1;
    }
    j->p += 4;
    return v;
}

// Find the next escape, quote or control byte. Only read full words inside
// the supplied span. A candidate word is checked bytewise, in input order.
static inline const u8 *k_json_plain_end(const u8 *p, const u8 *end, bool validate) {
    const u64 ones = 0x0101010101010101ULL;
    while (end - p >= 8) {
        u64 x;
        memcpy(&x, p, sizeof x);
        u64 quote = x ^ (ones * '"'), slash = x ^ (ones * '\\');
        u64 candidates = ((quote - ones) & ~quote) | ((slash - ones) & ~slash) |
                         ((x - 32 * ones) & ~x);
        if (validate)
            candidates |= x;
        if (candidates & (ones * 128))
            break;
        p += 8;
    }
    while (p < end && *p >= 0x20 && *p != '"' && *p != '\\') {
        if (validate && *p >= 128) {
            // Invalid UTF-8 consumes only its first byte. Stop at that byte
            // so the diagnostic points to the start of the broken sequence.
            k_int width = 0;
            k_str tail = {p, end - p};
            k_str_next_rune(tail, &width);
            if (width == 1)
                break;
            p += width;
        } else {
            p++;
        }
    }
    return p;
}

// A plain key is borrowed only until the field lookup. Escaped keys and
// all returned string values have their own storage.
static K_UNUSED bool k_json_read_string(k_Json *j, k_String *out, bool borrow) {
    k_json_ws(j);
    if (j->p >= j->end || *j->p != '"') {
        k_json_fail_want(j, "строка в кавычках");
        return false;
    }
    j->p++;
    k_String s = {0};
    for (;;) {
        const u8 *start = j->p;
        j->p = k_json_plain_end(start, j->end, true);
        if (j->p < j->end && *j->p >= 128) {
            k_String_drop(&s);
            k_json_fail(j, "invalid UTF-8");
            return false;
        }
        k_str run = {start, j->p - start};
        if (j->p < j->end && *j->p == '"' && !s.len) {
            s = borrow ? k_String_lit(run) : k_String_from(run);
            j->p++;
            break;
        }
        if (run.len)
            k_String_push(&s, run);
        if (j->p >= j->end) {
            k_String_drop(&s);
            k_json_fail(j, "строка не закрыта кавычкой");
            return false;
        }
        u8 c = *j->p++;
        if (c == '"')
            break;
        if (c < 0x20) {
            k_String_drop(&s);
            j->p--;
            k_json_fail(j, "в строке — перевод строки или управляющий символ (нужно \\n)");
            return false;
        }
        if (j->p >= j->end)
            continue;
        u8 e = *j->p++;
        switch (e) {
        case '"':
        case '\\':
        case '/':
            k_String_push_byte(&s, e);
            break;
        case 'b':
            k_String_push_byte(&s, '\b');
            break;
        case 'f':
            k_String_push_byte(&s, '\f');
            break;
        case 'n':
            k_String_push_byte(&s, '\n');
            break;
        case 'r':
            k_String_push_byte(&s, '\r');
            break;
        case 't':
            k_String_push_byte(&s, '\t');
            break;
        case 'u': {
            int u = k_json_hex4(j);
            if (u >= 0xD800 && u <= 0xDBFF && j->end - j->p >= 6 && j->p[0] == '\\' && j->p[1] == 'u') {
                j->p += 2;
                int lo = k_json_hex4(j);
                if (lo >= 0xDC00 && lo <= 0xDFFF)
                    u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00);
                else
                    u = -1;
            }
            if (u >= 0xD800 && u <= 0xDFFF) { /* (half of a pair, alone: no letter) */
                k_String_drop(&s);
                k_json_fail(j, "\\u: половина суррогатной пары без второй — не буква");
                return false;
            }
            if (u < 0) {
                k_String_drop(&s);
                k_json_fail(j, "\\u — четыре шестнадцатеричные цифры");
                return false;
            }
            k_String_push_rune(&s, u, "json");
            break;
        }
        default:
            k_String_drop(&s);
            j->p--;
            k_json_fail(j, "в строке такого \\ нет");
            return false;
        }
    }
    k_String_drop(out);
    *out = s;
    return true;
}

static K_UNUSED bool k_json_string(k_Json *j, k_String *out) {
    return k_json_read_string(j, out, false);
}

static K_UNUSED bool k_json_key(k_Json *j, k_String *out) {
    return k_json_read_string(j, out, true);
}

// a number's text (where it is, how long), or false
static K_UNUSED bool k_json_number_text(k_Json *j, const u8 **at, size_t *n, bool *frac) {
    k_json_ws(j);
    const u8 *a = j->p;
    const u8 *p = a;
    *frac = false;
    if (p < j->end && *p == '-')
        p++;
    if (p == j->end || *p < '0' || *p > '9')
        goto invalid;
    if (*p == '0') {
        p++;
        if (p < j->end && *p >= '0' && *p <= '9')
            goto invalid;
    } else {
        do {
            p++;
        } while (p < j->end && *p >= '0' && *p <= '9');
    }
    if (p < j->end && *p == '.') {
        *frac = true;
        p++;
        if (p == j->end || *p < '0' || *p > '9')
            goto invalid;
        do {
            p++;
        } while (p < j->end && *p >= '0' && *p <= '9');
    }
    if (p < j->end && (*p == 'e' || *p == 'E')) {
        *frac = true;
        p++;
        if (p < j->end && (*p == '+' || *p == '-'))
            p++;
        if (p == j->end || *p < '0' || *p > '9')
            goto invalid;
        do {
            p++;
        } while (p < j->end && *p >= '0' && *p <= '9');
    }
    j->p = p;
    *at = a;
    *n = (size_t)(p - a);
    return true;
invalid:
    j->p = a;
    k_json_fail_want(j, "число");
    return false;
}

// Consume the integer digits once. The first 19 decimal digits always fit
// in a u64. Use the full lexer for fractional input and malformed numbers,
// retaining the exact same error and cursor as for the other JSON readers.
static inline bool k_json_magnitude(k_Json *j, bool neg, u64 *out) {
    const u8 *p = j->p + neg;
    const u8 *end = j->end;
    if (p == end || (unsigned)(*p - '0') > 9)
        goto unusual;
    const u8 *digits = p;
    u64 v = *p++ - '0';
    if (v) {
        while (p < end && (unsigned)(*p - '0') <= 9) {
            unsigned d = *p - '0';
            if (p - digits >= 19 && (v > UINT64_MAX / 10 || (v == UINT64_MAX / 10 && d > UINT64_MAX % 10)))
                goto unusual;
            v = 10 * v + d;
            p++;
        }
    } else if (p < end && (unsigned)(*p - '0') <= 9)
        goto unusual;
    if (p < end && (*p == '.' || *p == 'e' || *p == 'E'))
        goto unusual;
    j->p = p;
    *out = v;
    return true;
unusual: {
    const u8 *a;
    size_t n;
    bool frac;
    if (!k_json_number_text(j, &a, &n, &frac))
        return false;
    j->p = a;
    k_json_fail(j, frac ? "ожидалось целое число, а здесь дробное" : "число слишком большое");
    return false;
}
}

static K_UNUSED bool k_json_i64(k_Json *j, i64 *out, i64 lo, i64 hi) {
    k_json_ws(j);
    if (j->p >= j->end || !(*j->p == '-' || (*j->p >= '0' && *j->p <= '9'))) {
        k_json_fail_want(j, "целое число");
        return false;
    }
    const u8 *a = j->p;
    bool neg = *a == '-';
    u64 v;
    if (!k_json_magnitude(j, neg, &v))
        return false;
    i64 x = 0;
    bool fits;
    if (neg) {
        fits = v <= (u64)INT64_MAX + 1;
        if (fits)
            x = v == (u64)INT64_MAX + 1 ? INT64_MIN : -(i64)v;
        fits = fits && x >= lo;
    } else {
        fits = v <= (u64)hi;
        x = (i64)v;
    }
    if (!fits) {
        j->p = a;
        k_json_fail(j, "число не помещается в свой тип");
        return false;
    }
    *out = x;
    return true;
}

static K_UNUSED bool k_json_u64(k_Json *j, u64 *out, u64 hi) {
    k_json_ws(j);
    if (j->p < j->end && *j->p == '-') {
        k_json_fail(j, "здесь число без знака, а оно меньше нуля");
        return false;
    }
    if (j->p >= j->end || !(*j->p >= '0' && *j->p <= '9')) {
        k_json_fail_want(j, "целое число");
        return false;
    }
    const u8 *a = j->p;
    u64 v;
    if (!k_json_magnitude(j, false, &v))
        return false;
    if (v > hi) {
        j->p = a;
        k_json_fail(j, "число не помещается в свой тип");
        return false;
    }
    *out = v;
    return true;
}

#ifdef K_FAST_FLOAT
// A decimal with at most 19 digits fits in u64. Parse it in one pass,
// using a single division for an exact mantissa or an integer ratio for
// the rest. The full lexer handles longer values, exponents and errors.
static inline bool k_json_decimal(k_Json *j, f64 *out) {
    const u8 *p = j->p, *end = j->end;
    if (p == end)
        return false;
    bool neg = *p == '-';
    p += neg;
    if (p == end || (unsigned)(*p - '0') > 9)
        return false;
    const u8 *first = p;
    u64 m = *p++ - '0';
    if (m) {
        while (p < end && (unsigned)(*p - '0') <= 9) {
            if (p - first == 19)
                return false;
            m = m * 10 + (*p++ - '0');
        }
    } else if (p < end && (unsigned)(*p - '0') <= 9)
        return false;
    int places = 0;
    if (p < end && *p == '.') {
        const u8 *frac = ++p;
        if (p == end || (unsigned)(*p - '0') > 9)
            return false;
        do {
            if (p - first >= 20)
                return false;
            m = m * 10 + (*p++ - '0');
        } while (p < end && (unsigned)(*p - '0') <= 9);
        places = (int)(p - frac);
    }
    if (p < end && (*p == 'e' || *p == 'E'))
        return false;
    j->p = p;
    f64 d;
    if (m > ((u64)1 << 53))
        d = k_dec_ratio(m, places);
    else
        d = places ? (f64)m / k_pow10d_[places] : (f64)m;
    *out = neg ? -d : d;
    return true;
}
#endif

static K_UNUSED bool k_json_f64(k_Json *j, f64 *out) {
    if (k_json_null(j)) {
        *out = 0.0 / 0.0; // (what encode writes for NaN, ∞)
        return true;
    }
#ifdef K_FAST_FLOAT
    if (k_json_decimal(j, out))
        return true;
#endif
    const u8 *a;
    size_t n;
    bool frac;
    if (!k_json_number_text(j, &a, &n, &frac))
        return false;
    char b[128];
    if (n >= sizeof b) {
        j->p = a;
        k_json_fail(j, "слишком длинное число");
        return false;
    }
#ifdef K_FAST_FLOAT
    if (k_dec_fast((const char *)a, n, out))
        return true;
#endif
    memcpy(b, a, n);
    b[n] = 0;
    char *end;
    *out = strtod(b, &end);
    if (end == b + n && *out - *out != *out - *out) { /* (1e999: past f64 — not ∞ said to be it) */
        j->p = a;
        k_json_fail(j, "число больше, чем помещается в f64");
        return false;
    }
    if (end != b + n) {
        j->p = a;
        k_json_fail(j, "это не число");
        return false;
    }
    return true;
}

static K_UNUSED bool k_json_bool(k_Json *j, bool *out) {
    if (k_json_word(j, "true"))
        *out = true;
    else if (k_json_word(j, "false"))
        *out = false;
    else {
        k_json_fail_want(j, "true или false");
        return false;
    }
    return true;
}

// a value not wanted (a field the type hasn't): passed over
static K_UNUSED bool k_json_skip(k_Json *j) {
    k_json_ws(j);
    if (j->p >= j->end) {
        k_json_fail(j, "ожидалось значение, а текст кончился");
        return false;
    }
    if (++j->depth > 512) {
        k_json_fail(j, "слишком глубокая вложенность");
        return false;
    }
    bool ok = true;
    u8 c = *j->p;
    if (c == '"') {
        k_String skipped = {0};
        ok = k_json_key(j, &skipped);
        k_String_drop(&skipped);
    } else if (c == '{' || c == '[') {
        char close = c == '{' ? '}' : ']';
        j->p++;
        if (!k_json_is(j, close)) {
            for (;;) {
                if (c == '{') {
                    k_String key = {0};
                    ok = k_json_key(j, &key) && k_json_expect(j, ':');
                    k_String_drop(&key);
                    if (!ok)
                        break;
                }
                if (!(ok = k_json_skip(j)))
                    break;
                if (k_json_is(j, ','))
                    continue;
                ok = k_json_expect(j, close);
                break;
            }
        }
    } else if ((c == 't' && k_json_word(j, "true")) || (c == 'f' && k_json_word(j, "false")) || (c == 'n' && k_json_word(j, "null"))) {
    } else {
        const u8 *a;
        size_t n;
        bool frac;
        ok = k_json_number_text(j, &a, &n, &frac);
    }
    j->depth--;
    return ok;
}

static K_UNUSED bool k_json_read_raw(k_Json *j, k_String *out) {
    k_json_ws(j);
    const u8 *start = j->p;
    if (!k_json_skip(j))
        return false;
    k_String value = k_String_from((k_str){start, (k_int)(j->p - start)});
    k_String_drop(out);
    *out = value;
    return true;
}

static K_UNUSED void k_json_put_raw(k_Text *out, k_str text) {
    if (!text.len) {
        k_text_put(out, "null", 4);
        return;
    }
    k_Json j = {0};
    j.s = j.p = text.ptr;
    j.end = text.ptr + text.len;
    bool ok = k_json_skip(&j);
    k_json_ws(&j);
    if (!ok || j.p != j.end)
        k_panic("json.Raw", "неверный JSON-фрагмент; сначала проверьте его через json.decode");
    k_text_str(out, text);
}

static K_UNUSED k_Error k_json_done(k_Json *j, bool ok) {
    if (ok) {
        k_json_ws(j);
        if (j->p < j->end)
            k_json_fail(j, "после значения — лишнее");
    } else if (!j->err[0]) {
        k_json_fail(j, "не разобрать");
    }
    if (!j->err[0])
        return (k_Error){0};
    return k_error_from_str((k_str){(const u8 *)j->err, (k_int)strlen(j->err)});
}

// --- writing ---

static K_UNUSED void k_json_put_str(k_Text *t, k_str s) {
    k_text_put(t, "\"", 1);
    k_int from = 0;
    while (from < s.len) {
        const u8 *end = s.ptr + s.len;
        const u8 *next = k_json_plain_end(s.ptr + from, end, false);
        k_text_put(t, s.ptr + from, (size_t)(next - (s.ptr + from)));
        if (next == end)
            break;
        from = next - s.ptr + 1;
        u8 c = *next;
        const char *e;
        char u[8];
        if (c == '"')
            e = "\\\"";
        else if (c == '\\')
            e = "\\\\";
        else if (c == '\n')
            e = "\\n";
        else if (c == '\r')
            e = "\\r";
        else if (c == '\t')
            e = "\\t";
        else {
            snprintf(u, sizeof u, "\\u%04x", c);
            e = u;
        }
        k_text_put(t, e, strlen(e));
    }
    k_text_put(t, "\"", 1);
}

// Exact fixed notation for up to four places. Signed zero and exponents use %g.
static inline bool k_json_short_decimal(k_Text *t, f64 v, bool single) {
    f64 mag = v < 0 ? -v : v;
    if (mag < 0.0001 || mag >= (single ? 1e6 : 1e15))
        return false;
    // Avoid round trips through u64 (FCVTZU Dd,Dn on Android 11's ARM64 bridge).
    if (mag == trunc(mag)) {
        k_text_int(t, (i64)v);
        return true;
    }
    if (mag >= 1e11)
        return false;
    f64 rounded = trunc(mag * 10000 + 0.5);
    f64 back = rounded / 10000;
    if (single ? (f32)back != (f32)mag : back != mag)
        return false;
    u64 scaled = (u64)rounded;
    int places = 4;
    while (places && scaled % 10 == 0) {
        scaled /= 10;
        places--;
    }
    if (!places || (single && scaled >= 1000000))
        return false;
    char buf[24], *end = buf + sizeof buf;
    char *p = k_u64_digits(end, scaled);
    while (end - p <= places)
        *--p = '0';
    char *point = end - places;
    memmove(p - 1, p, (size_t)(point - p));
    point[-1] = '.';
    p--;
    if (v < 0)
        *--p = '-';
    k_text_put(t, p, (size_t)(end - p));
    return true;
}

// the shortest that reads back the same (0.1, not 0.10000000000000001); NaN, ∞ — null
static K_UNUSED void k_json_put_f64(k_Text *t, f64 v, bool f32_) {
    if (v != v || v - v != v - v) {
        k_text_put(t, "null", 4);
        return;
    }
    if (k_json_short_decimal(t, v, f32_))
        return;
    char b[40];
    int n = 0;
    for (int prec = f32_ ? 6 : 15; prec <= 17; prec++) {
        n = k_fmt_g(b, sizeof b, prec, v);
        if (prec == (f32_ ? 9 : 17))
            break;
        f64 back = k_strtod_text(b);
        if (f32_ ? (f32)back == (f32)v : back == v)
            break;
    }
    k_text_put(t, b, (size_t)n);
}

// pretty: a new line and the level's indent (ind < 0: on one line)
static K_UNUSED void k_json_nl(k_Text *t, int ind) {
    if (ind < 0)
        return;
    k_text_put(t, "\n", 1);
    for (int i = 0; i < ind; i++)
        k_text_put(t, "  ", 2);
}

static K_UNUSED k_String k_json_text_string(k_Text *t) {
    k_String s = {0};
    if (t->len) {
        s.ptr = (u8 *)k_text_take(t);
        s.len = (k_int)t->len;
        s.cap = (k_int)t->cap;
    } else {
        k_text_free(t);
    }
    *t = (k_Text){0};
    return s;
}
#endif

// --- std:net (lang/std/net.k): sockets in the background — a thread watches them all
// (epoll, kqueue) and wakes whoever waits; what's read and sent is by whoever asks, on its own
// thread. The program asks what came (nothing waits), or waits for it (a task: put aside) ---

#if defined(K_STD_NET) && defined(K_THREADS) && !defined(_WIN32)
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#if defined(__linux__)
#include <sys/sendfile.h>
#include <sys/epoll.h>
#define K_NET_EPOLL 1
#ifdef K_TASK_NETPOLL
#include <sys/timerfd.h>
#endif
// (an epoll_event as the system has it: on x86-64 packed — 12 bytes, its data at 4 — elsewhere
// 16, at 8; put and read by bytes, so whatever the C compiler makes of the struct)
#if defined(__x86_64__)
#define K_EP_SIZE 12
#define K_EP_DATA 4
#else
#define K_EP_SIZE 16
#define K_EP_DATA 8
#endif
typedef u8 k_NetEvent[K_EP_SIZE];
#else
#include <sys/event.h>
typedef struct kevent k_NetEvent;
#endif
#include <time.h>
#include <unistd.h>

enum {
    K_NET_CONNECTING,
    K_NET_OPEN,
    K_NET_CLOSED,
    K_NET_FAILED
}; // (std/net.k's State: the same order)

enum {
    K_NET_TCP,
    K_NET_LISTEN,
    K_NET_UDP
};

typedef struct {
    k_String from, data;
} k_NetPacket;

typedef struct {
    k_Chan *ready; // its refcount also owns this record
    bool sent;
} k_NetDrain;

// A socket: its own lock — two sockets, two tasks at once. Its place in the table is never
// moved nor let go (a closed one's is the next new one's, with gen + 1), so an id's socket is
// found without a lock: its own lock, then gen — still the one asked for?
typedef struct {
    pthread_mutex_t mu;
    u32 gen;
    int at; // (its place)
    bool used, closing, tls;
    bool peer_closed; // (the other side closed: what came is still to be read)
    bool ssl_want_write;
    bool flush_final; // a direct send used MSG_MORE before close
    int kind, state, fd;
    void *ssl; // (OpenSSL's SSL *)
    k_String out; // queued writes
    k_String ahead; // unread bytes from a previous exact read
    k_int ahead_at;
    k_int out_at; // (of out: gone already)
    k_int in_limit, out_limit;
    bool read_pending; // bounded recv left bytes for the next poll
    bool receiving_message, waiter_is_task, waiter_in_group;
    u16 frame_read_size; // read-ahead for a batch, bounded by in_limit
    bool event_pending; // coalesced notification until a channel waiter needs storage
#ifdef __linux__
    bool inherit_nodelay; // a successful TCP_NODELAY on the listening socket
    bool deferred_accept;
#endif
#ifdef K_TASK_NETPOLL
    bool watch_pending; // accepted socket still using synchronous nonblocking I/O
    bool scheduler_read, watch_write, recent_bulk_read, read_exhausted;
    bool scheduler_waiter, external_waiter;
#endif
    k_NetPacket *packets; // a udp's
    int npackets, cap_packets;
    char *err; // (Failed: why)
    void *waiter; // k_Task * or k_ThreadWaiter *
    k_NetDrain *drain; // shared by writers waiting for this batch
    k_Chan *event; // something changed: a byte in it (if there's room) — what wait() waits on
} k_NetSock;

#define K_NET_CHUNK 1024
#define K_NET_CHUNKS 4096 // (4 million sockets at most)

static struct {
    pthread_mutex_t mu; // (new places and free ones — only that)
    k_NetSock *chunks[K_NET_CHUNKS];
    int n; // places made (read without mu: after its chunk is there)
    int *free_; // closed ones' places
    int nfree, cap_free;
    int poller; // epoll's / kqueue's
    bool started;
    int waiters; // direct waits served by the background poller
} k_net = {PTHREAD_MUTEX_INITIALIZER, {0}, 0, 0, 0, 0, -1, false, 0};

// --- TLS: platform/bundled provider, desktop OpenSSL fallback ---

#ifndef KONTUR_TLS_PROVIDER_H
#define KONTUR_TLS_PROVIDER_H

/* Private transport ABI used by std:net. Socket ownership stays in std:net.
 * error() uses the SSL-compatible WANT_READ=2, WANT_WRITE=3, EOF=5/6 codes.
 * A handshake succeeds only after chain AND peer-name verification. */
typedef struct ktls_provider {
    uint32_t abi, size;
    const char *name;
    void *(*create)(int fd, const char *hostname);
    int (*handshake)(void *connection);
    int (*read)(void *connection, void *buffer, int length);
    int (*write)(void *connection, const void *buffer, int length);
    int (*error)(const void *connection, int result);
    int (*shutdown)(void *connection);
    void (*destroy)(void *connection);
    const char *(*message)(const void *connection);
} ktls_provider;

typedef const ktls_provider *(*ktls_describe)(void);
#endif

#if defined(__APPLE__)
extern const ktls_provider *kontur_tls_platform_provider(void) __attribute__((weak_import));
#endif

static struct {
    bool ok;
    const ktls_provider *provider;
    void *library;
    char load_error[256];
    void *ctx;
    const void *(*client_method)(void);
    void *(*ctx_new)(const void *);
    int (*ctx_default_paths)(void *);
    void (*ctx_set_verify)(void *, int, void *);
    void *(*ssl_new)(void *);
    int (*set_fd)(void *, int);
    long (*ctrl)(void *, int, long, void *);
    int (*set1_host)(void *, const char *);
    int (*connect)(void *);
    int (*read)(void *, void *, int);
    int (*write)(void *, const void *, int);
    int (*get_error)(const void *, int);
    int (*shutdown)(void *);
    void (*free)(void *);
    long (*verify_result)(const void *);
    const char *(*verify_string)(long);
    unsigned long (*err_get)(void);
    void (*err_string)(unsigned long, char *, size_t);
} k_ssl;

static pthread_once_t k_ssl_once = PTHREAD_ONCE_INIT;

static bool k_ssl_provider(const ktls_provider *api) {
    if (!api || api->abi != 1 || api->size < sizeof(ktls_provider) || !api->create || !api->handshake ||
        !api->read || !api->write || !api->error || !api->shutdown || !api->destroy || !api->message) {
        snprintf(k_ssl.load_error, sizeof k_ssl.load_error, "TLS: incompatible transport provider");
        return false;
    }
    k_ssl.provider = api;
    k_ssl.connect = api->handshake;
    k_ssl.read = api->read;
    k_ssl.write = api->write;
    k_ssl.get_error = api->error;
    k_ssl.shutdown = api->shutdown;
    k_ssl.free = api->destroy;
    k_ssl.ok = true;
    return true;
}

static void k_ssl_initialize_impl(void) {
#if defined(__APPLE__)
    if (kontur_tls_platform_provider) {
        (void)k_ssl_provider(kontur_tls_platform_provider());
        return;
    }
#endif
    const char *provider = getenv("KONTUR_TLS_LIBRARY");
#ifdef __ANDROID__
    if (!provider || !*provider)
        provider = "libkontur_tls.so";
#endif
    if (provider && *provider) {
        k_ssl.library = dlopen(provider, RTLD_NOW | RTLD_LOCAL);
        if (!k_ssl.library) {
            snprintf(k_ssl.load_error, sizeof k_ssl.load_error, "TLS: bundled transport could not load: %s", dlerror());
            return;
        }
        ktls_describe describe = (ktls_describe)dlsym(k_ssl.library, "kontur_tls_provider");
        if (!describe || !k_ssl_provider(describe())) {
            if (!k_ssl.load_error[0])
                snprintf(k_ssl.load_error, sizeof k_ssl.load_error, "TLS: bundled transport has no provider entry");
            dlclose(k_ssl.library);
            k_ssl.library = NULL;
        }
        return; // explicit or mobile provider fails closed; never trust a private OS libssl
    }
    static const char *ssl_names[] = {"libssl.so.3", "libssl.so", "libssl.so.1.1", "libssl.3.dylib", "libssl.dylib"};
    static const char *crypto_names[] = {"libcrypto.so.3", "libcrypto.so", "libcrypto.so.1.1", "libcrypto.3.dylib", "libcrypto.dylib"};
    void *ssl = 0, *cr = 0;
    for (int i = 0; i < 5 && !ssl; i++)
        ssl = dlopen(ssl_names[i], RTLD_NOW);
    for (int i = 0; i < 5 && !cr; i++)
        cr = dlopen(crypto_names[i], RTLD_NOW);
    if (!ssl || !cr)
        return;
#define K_SSL_FN(lib, f, name) *(void **)&k_ssl.f = dlsym(lib, name)
    K_SSL_FN(ssl, client_method, "TLS_client_method");
    K_SSL_FN(ssl, ctx_new, "SSL_CTX_new");
    K_SSL_FN(ssl, ctx_default_paths, "SSL_CTX_set_default_verify_paths");
    K_SSL_FN(ssl, ctx_set_verify, "SSL_CTX_set_verify");
    K_SSL_FN(ssl, ssl_new, "SSL_new");
    K_SSL_FN(ssl, set_fd, "SSL_set_fd");
    K_SSL_FN(ssl, ctrl, "SSL_ctrl");
    K_SSL_FN(ssl, set1_host, "SSL_set1_host");
    K_SSL_FN(ssl, connect, "SSL_connect");
    K_SSL_FN(ssl, read, "SSL_read");
    K_SSL_FN(ssl, write, "SSL_write");
    K_SSL_FN(ssl, get_error, "SSL_get_error");
    K_SSL_FN(ssl, shutdown, "SSL_shutdown");
    K_SSL_FN(ssl, free, "SSL_free");
    K_SSL_FN(ssl, verify_result, "SSL_get_verify_result");
    K_SSL_FN(cr, verify_string, "X509_verify_cert_error_string");
    K_SSL_FN(cr, err_get, "ERR_get_error");
    K_SSL_FN(cr, err_string, "ERR_error_string_n");
#undef K_SSL_FN
    if (!k_ssl.client_method || !k_ssl.ctx_new || !k_ssl.ctx_default_paths || !k_ssl.ctx_set_verify || !k_ssl.ssl_new || !k_ssl.set_fd || !k_ssl.ctrl || !k_ssl.set1_host || !k_ssl.connect || !k_ssl.read || !k_ssl.write || !k_ssl.get_error || !k_ssl.shutdown || !k_ssl.free || !k_ssl.err_get || !k_ssl.err_string)
        return;
    k_ssl.ctx = k_ssl.ctx_new(k_ssl.client_method());
    if (!k_ssl.ctx)
        return;
    k_ssl.ctx_default_paths(k_ssl.ctx); // (SSL_CERT_FILE, SSL_CERT_DIR — or the system's)
    k_ssl.ctx_set_verify(k_ssl.ctx, 1 /* SSL_VERIFY_PEER */, 0);
    k_ssl.ok = true;
    return;
}

static void k_ssl_initialize(void) {
    k_ssl_initialize_impl();
    /* glibc allocates a per-thread dlerror record. Consume and release it even
	 * when a connector fails before its normal thread-local cleanup runs. */
    (void)dlerror();
    (void)dlerror();
}

static bool k_ssl_load(void) {
    pthread_once(&k_ssl_once, k_ssl_initialize);
    return k_ssl.ok;
}

static void k_ssl_why(char *err, size_t n, const char *what, const void *connection) {
    if (k_ssl.provider) {
        const char *reason = k_ssl.provider->message(connection);
        snprintf(err, n, "%s%s%s", what, reason && *reason ? ": " : "", reason ? reason : "");
        return;
    }
    unsigned long e = k_ssl.err_get();
    char b[200] = "";
    if (e)
        k_ssl.err_string(e, b, sizeof b);
    snprintf(err, n, "%s%s%s", what, *b ? ": " : "", b);
}

// (blocking, in the connector's thread) TLS over fd, the certificate checked for host
static void *k_ssl_connect(int fd, const char *host, char *err, size_t errn, bool *interrupted) {
    if (!k_ssl_load()) {
        snprintf(err, errn, "%s", k_ssl.load_error[0] ? k_ssl.load_error : "TLS: no system or bundled transport is available");
        return 0;
    }
    void *ssl = k_ssl.provider ? k_ssl.provider->create(fd, host) : k_ssl.ssl_new(k_ssl.ctx);
    if (!ssl) {
        k_ssl_why(err, errn, "TLS не начался", NULL);
        return 0;
    }
    if (!k_ssl.provider) {
        if (!k_ssl.set_fd(ssl, fd) || !k_ssl.set1_host(ssl, host)) {
            k_ssl_why(err, errn, "TLS: peer verification setup failed", ssl);
            k_ssl.free(ssl);
            return NULL;
        }
        k_ssl.ctrl(ssl, 55 /* SSL_CTRL_SET_TLSEXT_HOSTNAME */, 0, (void *)host);
    }
    struct timespec started;
    clock_gettime(CLOCK_MONOTONIC, &started);
    for (;;) {
        int r = k_ssl.connect(ssl);
        if (r == 1)
            return ssl;
        int e = k_ssl.get_error(ssl, r);
        if (e == 2 || e == 3) { // (want read / write: the socket isn't blocking)
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            int64_t elapsed = (now.tv_sec - started.tv_sec) * INT64_C(1000) + (now.tv_nsec - started.tv_nsec) / 1000000;
            struct pollfd p = {fd, (short)(e == 2 ? POLLIN : POLLOUT), 0};
            if (elapsed >= 15000 || poll(&p, 1, (int)(15000 - elapsed)) <= 0) {
                snprintf(err, errn, "TLS: сервер не ответил за 15 с");
                break;
            }
            continue;
        }
        long v = k_ssl.verify_result ? k_ssl.verify_result(ssl) : 0;
        *interrupted = v == 0 && (e == 5 || e == 6); // transport EOF / peer close before sending application data
        if (v != 0 && k_ssl.verify_string)
            snprintf(err, errn, "TLS: сертификат сервера не подтвердился: %s", k_ssl.verify_string(v));
        else
            k_ssl_why(err, errn, "TLS не установился", ssl);
        break;
    }
    k_ssl.free(ssl);
    return 0;
}

// --- the table ---

// (the system's reason, said in Russian where it's a usual one)
static const char *k_net_why(int e) {
    switch (e) {
    case ECONNREFUSED:
        return "соединение отклонено (там никто не принимает)";
    case ETIMEDOUT:
        return "не ответил вовремя";
    case ENETUNREACH:
        return "сеть недоступна";
    case EHOSTUNREACH:
        return "до адреса не дойти";
    case ECONNRESET:
        return "соединение сброшено другой стороной";
    case EPIPE:
        return "соединение закрыто другой стороной";
    case EADDRINUSE:
        return "адрес уже занят (другой программой?)";
    case EADDRNOTAVAIL:
        return "такого адреса у этой машины нет";
    case EACCES:
    case EPERM:
        return "нет прав (порт меньше 1024?)";
    default:
        return strerror(e);
    }
}

static const char *k_net_gai_why(int g) {
    switch (g) {
    case EAI_NONAME:
        return "такого имени нет";
    case EAI_AGAIN:
        return "сервер имён не ответил (нет сети?)";
    case EAI_SERVICE:
        return "такого порта нет";
    default:
        return gai_strerror(g);
    }
}

static k_NetSock *k_net_at(int i) {
    return &k_net.chunks[i / K_NET_CHUNK][i % K_NET_CHUNK];
}

// the socket of id, its lock held — or NULL (closed, or never was)
static k_NetSock *k_net_lock(i64 id) {
    int i = (int)(id & 0xFFFFFFFF) - 1;
    if (i < 0 || i >= K_LOAD(k_net.n))
        return 0;
    k_NetSock *s = k_net_at(i);
    pthread_mutex_lock(&s->mu);
    if (!s->used || s->gen != (u32)(id >> 32)) {
        pthread_mutex_unlock(&s->mu);
        return 0;
    }
    return s;
}

#ifdef K_TASK_NETPOLL
// Armed once for an unresolved read. When a caller can dispatch a ready peer,
// it can service the next edge locally. The timer returns polling to the
// network thread if that peer goes on to compute or leaves networking.
static struct {
    int poller, timer;
    int armed, waiters, external;
    pthread_mutex_t timer_mu;
    i64 deadline;
    int accepted;
} k_net_tasks = {-1, -1, 0, 0, 0, PTHREAD_MUTEX_INITIALIZER, 0, 0};

static pthread_once_t k_net_read_once = PTHREAD_ONCE_INIT;

static void k_net_arm_background(void) {
    if (K_LOAD(k_net_tasks.armed) || !k_cas(&k_net_tasks.armed, 0, 1))
        return;
    struct epoll_event event = {.events = EPOLLIN | EPOLLONESHOT};
    if (epoll_ctl(k_net.poller, EPOLL_CTL_MOD, k_net_tasks.poller, &event) < 0)
        k_panic("net", "could not arm TCP readiness");
}

static void k_net_guard_handoff(k_AcceptHint accepted) {
#ifdef K_RUNTIME_KONTUR
    kr_task_net_guard(accepted);
#else

    // A deferred accept often has a complete request waiting already.
    // Recheck its batch sooner if no reader returns to the poller.
    const i64 grace_ns = accepted == K_ACCEPT_DEFERRED ? 500000 : 1000000;
    // A continuous stream of ready readers must not keep postponing the
    // wakeup of workers that can take a queued connection handler.
    if (accepted)
        K_STORE(k_net_tasks.accepted, 1);
    i64 deadline = K_LOAD(k_net_tasks.deadline);
    if (deadline && K_LOAD(k_net_tasks.accepted))
        return;
    i64 now = k_mono_ns();
    if (deadline - now > grace_ns / 2)
        return;
    pthread_mutex_lock(&k_net_tasks.timer_mu);
    deadline = K_LOAD(k_net_tasks.deadline);
    if (!deadline || (!K_LOAD(k_net_tasks.accepted) && deadline - now <= grace_ns / 2)) {
        struct itimerspec alarm = {.it_value = {0, grace_ns}};
        if (timerfd_settime(k_net_tasks.timer, 0, &alarm, NULL) < 0)
            k_panic("net", "could not guard a TCP handoff");
        K_STORE_REL(k_net_tasks.deadline, now + grace_ns);
    }
    pthread_mutex_unlock(&k_net_tasks.timer_mu);

#endif
}

static void k_net_task_start(void) {
    k_net_tasks.poller = epoll_create1(EPOLL_CLOEXEC);
    k_net_tasks.timer = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
    // Socket IDs have a nonzero low word. Reserve two IDs for these descriptors.
    struct epoll_event reads = {.events = EPOLLONESHOT};
    struct epoll_event timer = {.events = EPOLLIN, .data.u64 = 1ULL << 32};
    if (k_net_tasks.poller < 0 || k_net_tasks.timer < 0 ||
        epoll_ctl(k_net.poller, EPOLL_CTL_ADD, k_net_tasks.poller, &reads) < 0 ||
        epoll_ctl(k_net.poller, EPOLL_CTL_ADD, k_net_tasks.timer, &timer) < 0)
        k_panic("net", "could not initialize TCP readiness");
}

static void k_net_background_events(k_NetSock *s, int operation) {
    u32 interests = s->kind == K_NET_LISTEN ? EPOLLIN : EPOLLIN | EPOLLOUT;
    struct epoll_event event = {
        .events = EPOLLET | EPOLLRDHUP | (s->scheduler_read ? 0u : interests) |
                  (s->watch_write ? (u32)EPOLLOUT : 0u),
        .data.u64 = ((u64)s->gen << 32) | (u32)(s->at + 1)};
    if (epoll_ctl(k_net.poller, operation, s->fd, &event) < 0)
        k_panic("net", "could not update TCP readiness");
}

static void k_net_watch_write(k_NetSock *s) {
    bool queued = s->out_at < s->out.len;
    if (s->fd >= 0 && s->scheduler_read && s->watch_write != queued) {
        s->watch_write = queued;
        k_net_background_events(s, EPOLL_CTL_MOD);
    }
}

// Explicit timed waits and simultaneous readers use the channel path.
static void k_net_background_read(k_NetSock *s) {
    if (!s->scheduler_read || s->fd < 0)
        return;
    s->scheduler_read = false;
    // A listener has no background write watch. Subscribe before removing
    // the old watch so a connection arriving during the transfer is visible.
    k_net_background_events(s, s->kind == K_NET_LISTEN ? EPOLL_CTL_ADD : EPOLL_CTL_MOD);
    epoll_ctl(k_net_tasks.poller, EPOLL_CTL_DEL, s->fd, NULL);
}
#endif

// (watched from now on — edges only: something came, room to send again, closed)
static void k_net_watch(k_NetSock *s, i64 id) {
    int fd = s->fd, kind = s->kind;
#ifdef K_TASK_NETPOLL
    if ((kind == K_NET_TCP || kind == K_NET_LISTEN) && !s->ssl && !k_one()) {
        pthread_once(&k_net_read_once, k_net_task_start);
        struct epoll_event read = {.events = EPOLLIN | EPOLLRDHUP | EPOLLET, .data.u64 = (u64)id};
        if (epoll_ctl(k_net_tasks.poller, EPOLL_CTL_ADD, fd, &read) < 0)
            k_panic("net", "could not watch TCP reads");
        s->scheduler_read = true;
        // Collect new connections alongside ready readers. While accept drains
        // a burst, the network thread needn't wake for each new connection.
        if (kind == K_NET_TCP)
            k_net_background_events(s, EPOLL_CTL_ADD);
        return;
    }
#endif
#ifdef K_NET_EPOLL
    u8 e[16] = {0};
    u32 ev = EPOLLIN | EPOLLRDHUP | EPOLLET | (kind == K_NET_TCP ? EPOLLOUT : 0);
    u64 data = (u64)id;
    memcpy(e, &ev, 4);
    memcpy(e + K_EP_DATA, &data, 8);
    epoll_ctl(k_net.poller, EPOLL_CTL_ADD, fd, (struct epoll_event *)(void *)e);
#else
    struct kevent e[2];
    int n = 0;
    EV_SET(&e[n], fd, EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, (void *)(intptr_t)id);
    n++;
    if (kind == K_NET_TCP) {
        EV_SET(&e[n], fd, EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, (void *)(intptr_t)id);
        n++;
    }
    kevent(k_net.poller, e, n, 0, 0, 0);
#endif
}

// A short exchange can finish entirely in recv/send. Hold the socket lock
// while subscribing before a wait, state observation or asynchronous write.
// EPOLL_CTL_ADD reports data and hangups already present at registration.
static void k_net_ensure_watch(k_NetSock *s, i64 id) {
#ifdef K_TASK_NETPOLL
    if (s->watch_pending && s->fd >= 0) {
        s->watch_pending = false;
        k_net_watch(s, id);
    }
#else
    (void)s;
    (void)id;
#endif
}

// The socket lock protects registration and removal of the direct waiter.
static void k_net_detach_waiter(k_NetSock *s) {
    s->waiter = 0;
    s->waiter_in_group = false;
#ifdef K_TASK_NETPOLL
    if (s->scheduler_waiter) {
        s->scheduler_waiter = false;
        K_ADD(k_net_tasks.waiters, -1);
    } else
#endif
        K_ADD(k_net.waiters, -1);
#ifdef K_TASK_NETPOLL
    if (s->external_waiter) {
        s->external_waiter = false;
        K_ADD(k_net_tasks.external, -1);
    }
#endif
}

static bool k_net_wake_waiter(k_NetSock *s) {
    void *waiter = s->waiter;
    if (!waiter)
        return false;
    // One wake, even when the group stops concurrently with readiness or close.
    // Leave a notification for the next reader if cancellation won this race.
    bool ready = !s->waiter_in_group || k_cas(&((k_Waiter *)k_stacked((k_Task *)waiter)->park)->woke, 0, -1);
    k_net_detach_waiter(s);
    if (!ready)
        return false;
    if (s->waiter_is_task)
        k_task_wake(waiter);
    else
        k_thread_waiter_wake((k_ThreadWaiter *)waiter);
    return true;
}

// (its lock held) whoever waits on it, look again
static void k_net_notify(k_NetSock *s) {
    // A graceful close can still be draining writes after closing its wait channel.
    if (s->closing)
        return;
    if (k_net_wake_waiter(s))
        return;
    if (!s->event) {
        s->event_pending = true;
        return;
    }
    u8 b = 1;
    k_Sel sel = {s->event, &b, true, false};
    // A public select can yield to another task on this same thread while the
    // socket mutex is held. Only attempt the nonblocking channel notification.
    (void)k_sel_try(&sel, "net"); // (full: a look is due anyway)
}

static void k_net_close_fd(k_NetSock *s, bool polite) {
    if (s->fd < 0)
        return;
    if (s->ssl) {
        if (polite)
            k_ssl.shutdown(s->ssl);
        k_ssl.free(s->ssl);
        s->ssl = 0;
    }
    close(s->fd); // (and so not watched any more)
    s->fd = -1;
}

static void k_net_release_drain(k_NetDrain *drain) {
    if (k_chan_unref(drain->ready)) {
        k_chan_free(drain->ready);
        free(drain);
    }
}

static void k_net_signal_drain(k_NetSock *s, bool sent) {
    k_NetDrain *drain = s->drain;
    if (drain) {
        s->drain = NULL;
        K_STORE_REL(drain->sent, sent);
        k_chan_close(drain->ready);
        k_net_release_drain(drain);
    }
}

static void k_net_fail(k_NetSock *s, const char *why) {
    s->state = K_NET_FAILED;
    k_net_signal_drain(s, false);
    free(s->err);
    size_t n = strlen(why);
    s->err = (char *)k_alloc(n + 1);
    memcpy(s->err, why, n + 1);
    k_net_close_fd(s, false);
    k_net_notify(s);
}

static void *k_net_loop(void *unused);
static void k_net_drain(void);

// (k_net.mu held: the first socket) the thread that watches them, started
static void k_net_start(void) {
    k_net.started = true;
#ifdef K_TASK_NETPOLL
    K_STORE_RELAXED(k_net_runtime_active, 1);
#endif
    signal(SIGPIPE, SIG_IGN); // (a closed peer: an error, not the program's end)
#ifdef K_NET_EPOLL
    k_net.poller = epoll_create1(EPOLL_CLOEXEC);
#else
    k_net.poller = kqueue();
#endif
    if (k_net.poller < 0)
        k_panic("net", "не создать epoll/kqueue");
    pthread_t th;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&th, &a, k_net_loop, 0) != 0)
        k_panic("net", "поток сети не запустился");
    pthread_attr_destroy(&a);
    k_threads_begin(); // (it may wake whoever waits: who waits on a socket waits for something)
    atexit(k_net_drain);
}

// a new socket — its lock held, *id its id
static k_NetSock *k_net_new(int kind, i64 *id) {
    pthread_mutex_lock(&k_net.mu);
    if (!k_net.started)
        k_net_start();
    int i;
    if (k_net.nfree) {
        i = k_net.free_[--k_net.nfree];
    } else {
        i = k_net.n;
        if (i == K_NET_CHUNKS * K_NET_CHUNK)
            k_panic("net", "сокетов больше 4 миллионов");
        if (!k_net.chunks[i / K_NET_CHUNK]) {
            k_NetSock *c = (k_NetSock *)calloc(K_NET_CHUNK, sizeof(k_NetSock));
            if (!c)
                k_panic("memory", "out of memory");
            for (int j = 0; j < K_NET_CHUNK; j++) {
                pthread_mutex_init(&c[j].mu, 0);
                c[j].at = i / K_NET_CHUNK * K_NET_CHUNK + j;
                c[j].fd = -1;
            }
            k_net.chunks[i / K_NET_CHUNK] = c;
        }
        K_STORE(k_net.n, i + 1); // (after the chunk: whoever sees n sees it)
    }
    pthread_mutex_unlock(&k_net.mu);
    k_NetSock *s = k_net_at(i);
    pthread_mutex_lock(&s->mu);
    s->gen++;
    s->used = true;
    s->kind = kind;
    s->in_limit = s->out_limit = 64 * 1024 * 1024;
    s->read_pending = false;
    s->receiving_message = false;
    s->flush_final = false;
    s->event_pending = false;
#ifdef __linux__
    s->deferred_accept = false;
#endif
#ifdef K_TASK_NETPOLL
    s->watch_pending = false;
    s->scheduler_read = s->watch_write = s->recent_bulk_read = s->read_exhausted = false;
    s->scheduler_waiter = s->external_waiter = false;
#endif
    *id = ((i64)s->gen << 32) | (i64)(i + 1);
    return s;
}

enum { K_NET_POLL_BYTES = 256 * 1024 };

// (its lock held) let go: its place is the next new one's
static void k_net_free(k_NetSock *s) {
#ifdef K_TASK_NETPOLL
    if (K_CUR && K_WK && s->kind == K_NET_TCP)
        ((k_Worker *)K_WK)->net_closed = true;
#endif
    if (s->fd >= 0 && !s->ssl && s->kind == K_NET_TCP) {
        // Unread data at close (even data arriving after the drain) can
        // trigger RST and discard a corked reply. Flush it with FIN first.
        if (s->flush_final) {
            while (shutdown(s->fd, SHUT_WR) < 0 && errno == EINTR) {}
        }
        // (what came and wasn't read: taken — closed with it, the system would reset the
        // connection, and what's still on its way to the other side would be lost)
        u8 buf[4096];
        int flags = 0;
#if defined(__linux__) && defined(MSG_TRUNC)
        flags = MSG_TRUNC; // Linux TCP can discard without copying to userspace.
#endif
        // Bound the work even if the peer keeps sending during close.
        for (int turns = 0; turns < K_NET_POLL_BYTES / (int)sizeof buf; turns++) {
            if (recv(s->fd, buf, sizeof buf, flags) <= 0)
                break;
        }
    }
    k_net_close_fd(s, true);
    k_net_signal_drain(s, false);
    k_String_drop(&s->ahead);
    s->ahead_at = 0;
    k_String_drop(&s->out);
    for (int i = 0; i < s->npackets; i++) {
        k_String_drop(&s->packets[i].from);
        k_String_drop(&s->packets[i].data);
    }
    free(s->packets);
    free(s->err);
    // (whoever waits on it: woken, it's closed now)
    k_net_wake_waiter(s);
    if (s->event) {
        k_chan_close(s->event);
        if (k_chan_unref(s->event))
            k_chan_free(s->event);
    }
    s->used = s->closing = s->tls = s->peer_closed = s->ssl_want_write = false;
    s->kind = s->state = 0;
    s->out = (k_String){0};
    s->out_at = 0;
    s->packets = 0;
    s->npackets = s->cap_packets = 0;
    s->err = 0;
    s->event = 0;
    pthread_mutex_lock(&k_net.mu);
    if (k_net.nfree == k_net.cap_free) {
        k_net.cap_free = k_net.cap_free ? k_net.cap_free * 2 : 64;
        k_net.free_ = (int *)k_realloc(k_net.free_, sizeof(int) * (size_t)k_net.cap_free);
    }
    k_net.free_[k_net.nfree++] = s->at;
    pthread_mutex_unlock(&k_net.mu);
}

// (its lock held) closed by the program and all sent: let go
static bool k_net_done(k_NetSock *s) {
    if (!s->closing || s->state == K_NET_CONNECTING || (s->fd >= 0 && s->out_at < s->out.len))
        return false;
    k_net_free(s);
    return true;
}

// "host:port", "[::1]:port", ":port" (every address of the machine)
static bool k_net_split(k_str a, char *host, size_t hn, char *port, size_t pn) {
    k_int colon = -1;
    for (k_int i = a.len - 1; i >= 0; i--) {
        if (a.ptr[i] == ':') {
            colon = i;
            break;
        }
    }
    if (colon < 0 || colon + 1 >= a.len || a.len - colon - 1 >= (k_int)pn)
        return false;
    k_int h0 = 0, h1 = colon;
    if (h1 > 0 && a.ptr[0] == '[' && a.ptr[h1 - 1] == ']') {
        h0 = 1;
        h1--;
    }
    if (h1 - h0 >= (k_int)hn)
        return false;
    memcpy(host, a.ptr + h0, (size_t)(h1 - h0));
    host[h1 - h0] = 0;
    memcpy(port, a.ptr + colon + 1, (size_t)(a.len - colon - 1));
    port[a.len - colon - 1] = 0;
    return true;
}

static void k_net_nonblock(int fd) {
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
}

static void k_net_push_bytes(k_String *b, const u8 *p, size_t n) {
    k_String_push(b, (k_str){p, (k_int)n});
}

static k_int k_net_take_ahead(k_String *ahead, k_int *at, k_String *out, k_int count) {
    k_int n = ahead->len - *at;
    if (n > count)
        n = count;
    if (n > 0) {
        k_net_push_bytes(out, ahead->ptr + *at, (size_t)n);
        *at += n;
        if (*at == ahead->len)
            *at = ahead->len = 0;
    }
    return n;
}

#ifdef K_TASK_NETPOLL
// A short recv on a nonblocking TCP stream exhausted the currently readable
// bytes. One extra byte distinguishes that case from a full caller buffer.
static int k_net_exact_recv(k_NetSock *s, k_String *bytes, k_int want, k_int extra, bool header) {
    if (header) {
        // Read into the reusable lookahead buffer. Only the header itself
        // moves to the caller. The common loop accounts for those bytes.
        k_String_reserve(&s->ahead, want + extra);
        int n = (int)recv(s->fd, s->ahead.ptr, (size_t)(want + extra), 0);
        if (n <= 0)
            return n;
        s->read_exhausted = n < want + extra;
        int used = n > want ? (int)want : n;
        memcpy(bytes->ptr + bytes->len, s->ahead.ptr, (size_t)used);
        if (n > used) {
            s->ahead.len = n;
            s->ahead_at = used;
        }
        return used;
    }
    if (extra <= 256 && bytes->len <= INT64_MAX - want - extra) {
        k_String_reserve(bytes, bytes->len + want + extra);
        u8 *dst = bytes->ptr + bytes->len;
        int n = (int)recv(s->fd, dst, (size_t)(want + extra), 0);
        if (n > 0)
            s->read_exhausted = n < want + extra;
        if (n > want) {
            k_net_push_bytes(&s->ahead, dst + want, (size_t)(n - want));
            return (int)want;
        }
        return n;
    }
    k_String_reserve(&s->ahead, extra);
    struct iovec parts[] = {{bytes->ptr + bytes->len, (size_t)want}, {s->ahead.ptr, (size_t)extra}};
    struct msghdr message = {.msg_iov = parts, .msg_iovlen = 2};
    int n = (int)recvmsg(s->fd, &message, 0);
    // A busy sender on another CPU can fill the next block before a worker
    // parks. Give queued tasks priority and spend at most one probe window
    // on this gap. Idle and newly opened connections go through net.wait.
    k_Worker *w = (k_Worker *)K_WK;
    if (n < 0 && s->recent_bulk_read && K_CUR && w && !w->helper) {
        s->recent_bulk_read = false;
        for (int probe = 0; probe < 256 && (errno == EAGAIN || errno == EWOULDBLOCK); probe++) {
            if ((probe & 7) == 0 && k_task_any(w, true))
                break;
            k_pause();
            n = (int)recvmsg(s->fd, &message, 0);
            if (n >= 0)
                break;
        }
    }
    if (n > want) {
        s->ahead.len = n - want;
        return (int)want;
    }
    return n;
}
#endif

typedef enum { K_NET_POLL, K_NET_EXACT, K_NET_FRAME_HEADER, K_NET_FRAME_BODY } k_NetRead;

// A TCP socket's lock is held. Read directly into the owned destination.
static k_int k_net_read(k_NetSock *s, k_int max_bytes, k_String *bytes, k_NetRead mode) {
    bool exact = mode != K_NET_POLL;
    k_int budget = K_NET_POLL_BYTES;
    if (max_bytes > 0) {
        if (max_bytes < budget)
            budget = max_bytes;
        if (s->in_limit > 0 && s->in_limit < budget)
            budget = s->in_limit;
    }
    k_int start = bytes->len;
    s->read_pending = false;
#ifdef K_TASK_NETPOLL
    bool wait_first = exact && s->scheduler_read && s->read_exhausted && !s->peer_closed && !s->ahead.len;
    // A frame may drain the prefetched bytes in several reads. A new
    // readable event, or another recv attempt, invalidates this hint.
    if (!exact || !s->ahead.len)
        s->read_exhausted = false;
    if (wait_first)
        return 0;
#endif
    if (s->ahead.len) {
        if (s->in_limit == 0 || (max_bytes == 0 && s->ahead.len - s->ahead_at > s->in_limit)) {
            k_net_fail(s, "network receive buffer limit exceeded");
            return 0;
        }
        // This body length has passed the frame limit. Reserve at most one
        // poll's worth plus one probe byte, not the whole announced frame.
        if (mode == K_NET_FRAME_BODY && budget > s->ahead.len - s->ahead_at && bytes->len < INT64_MAX - budget)
            k_String_reserve(bytes, bytes->len + budget + 1);
        budget -= k_net_take_ahead(&s->ahead, &s->ahead_at, bytes, budget);
    }
    while (s->fd >= 0 && budget > 0) {
        k_int available = s->in_limit - (bytes->len - start);
        // An extra byte detects an overflow of the unbounded poll's limit.
        k_int want = budget < available + 1 ? budget : available + 1;
        k_int room = bytes->cap - bytes->len;
        // After consuming read-ahead, a spare byte in an allocation need
        // not turn into a separate one-byte syscall for an exact read.
        if (room > 0 && want > room && (!exact || bytes->len == start))
            want = room;
        else if (room <= 0 && bytes->len == start && want > 256)
            want = 256; // a first poll on an idle socket takes at most a small block
        else if (!s->ssl && !max_bytes && s->in_limit >= K_NET_POLL_BYTES &&
                 room == 0 && bytes->len - start <= 256 && want > 4096 - 256)
            want = 4096 - 256; // a full first probe need not reserve the entire 256 KiB poll budget
        if (bytes->len > INT64_MAX - want)
            k_panic("net.recv_into", "строка слишком велика");
        k_String_reserve(bytes, bytes->len + want);
        u8 *out = bytes->ptr + bytes->len;
        int n;
        if (s->ssl) {
            n = k_ssl.read(s->ssl, out, (int)want);
            if (n <= 0) {
                int e = k_ssl.get_error(s->ssl, n);
                s->ssl_want_write = e == 3;
                if (e == 2 || e == 3)
                    break;
                if (e == 6 /* closed cleanly */ || e == 5) {
                    s->state = K_NET_CLOSED;
                    break;
                }
                char why[200];
                k_ssl_why(why, sizeof why, "TLS: ошибка", s->ssl);
                k_net_fail(s, why);
                break;
            }
        } else {
#ifdef K_TASK_NETPOLL
            s->read_exhausted = false;
            k_int extra = 0;
            if (exact && s->scheduler_read && available > want) {
                // A frame header is immediately followed by a bounded body.
                // Preserve any bytes past it for the next read, including
                // subsequent frames that arrived in the same TCP segment.
                if (mode == K_NET_FRAME_HEADER && want < s->frame_read_size)
                    extra = (available < s->frame_read_size ? available : s->frame_read_size) - want;
                else if ((mode == K_NET_FRAME_BODY || max_bytes <= 1024) && bytes->len < INT64_MAX - want)
                    extra = 1;
                else if (want >= 4096 && k_cpus() > 1)
                    extra = available - want < 128 * 1024 ? available - want : 128 * 1024;
            }
            if (extra)
                n = k_net_exact_recv(s, bytes, want, extra, mode == K_NET_FRAME_HEADER);
            else
#endif
                n = (int)recv(s->fd, out, (size_t)want, 0);
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK)
                    break;
                char why[200];
                snprintf(why, sizeof why, "соединение оборвалось: %s", k_net_why(errno));
                k_net_fail(s, why);
                break;
            }
            if (n == 0) {
                s->state = K_NET_CLOSED;
                break;
            }
        }
        if (n > available) {
            k_net_fail(s, "network receive buffer limit exceeded");
            break;
        }
        bytes->len += n;
        budget -= n;
        if (s->ahead.len && budget > 0)
            budget -= k_net_take_ahead(&s->ahead, &s->ahead_at, bytes, budget);
        // (less than asked: all there was — the rest, when it comes, is an edge of its own)
        if (!s->ssl && n < want)
            break;
    }
    s->read_pending = budget == 0;
#ifdef K_TASK_NETPOLL
    if (bytes->len > start)
        s->recent_bulk_read = bytes->len - start >= 4096;
#endif
    if (s->state == K_NET_CLOSED) {
        k_net_close_fd(s, false);
        k_net_signal_drain(s, false);
        k_net_notify(s);
    }
    return bytes->len - start;
}

static int k_net_send_flags(bool final_write) {
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags |= MSG_NOSIGNAL;
#endif
#if defined(__linux__) && defined(MSG_MORE)
    // A proven immediate close flushes the last segment with FIN.
    if (final_write) flags |= MSG_MORE;
#else
    (void)final_write;
#endif
    return flags;
}

static ssize_t k_net_send_fd(int fd, const u8 *data, size_t len, bool final_write) {
    return send(fd, data, len, k_net_send_flags(final_write));
}

// (a TCP socket's lock held) what's to go, while it goes
static void k_net_flush(k_NetSock *s) {
    while (s->fd >= 0 && s->out_at < s->out.len) {
        const u8 *p = s->out.ptr + s->out_at;
        int left = (int)(s->out.len - s->out_at > 1 << 20 ? 1 << 20 : s->out.len - s->out_at);
        int n;
        if (s->ssl) {
            n = k_ssl.write(s->ssl, p, left);
            if (n <= 0) {
                int e = k_ssl.get_error(s->ssl, n);
                if (e == 2 || e == 3)
                    break;
                char why[200];
                k_ssl_why(why, sizeof why, "TLS: ошибка при отправке", s->ssl);
                k_net_fail(s, why);
                return;
            }
        } else {
            n = (int)k_net_send_fd(s->fd, p, (size_t)left, false);
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK)
                    break;
                char why[200];
                snprintf(why, sizeof why, "соединение оборвалось: %s", k_net_why(errno));
                k_net_fail(s, why);
                return;
            }
        }
        s->out_at += n;
    }
    if (s->out_at > 0 && s->out_at == s->out.len) {
        s->out.len = 0;
        s->out_at = 0;
        k_net_signal_drain(s, true);
    }
}

// (the thread, the socket's lock held) what the system said of it
static void k_net_event(k_NetSock *s, bool in, bool out, bool hup, bool err) {
    if (s->kind == K_NET_LISTEN) {
        if (in)
            k_net_notify(s);
        return;
    }
    if (s->kind == K_NET_UDP) {
        if (!in)
            return;
        u8 buf[16384];
        for (;;) {
            struct sockaddr_storage from;
            socklen_t fl = sizeof from;
            ssize_t n = recvfrom(s->fd, buf, sizeof buf, 0, (struct sockaddr *)&from, &fl);
            if (n < 0)
                break;
            char h[INET6_ADDRSTRLEN] = "?";
            int port = 0;
            if (from.ss_family == AF_INET) {
                struct sockaddr_in *a = (struct sockaddr_in *)&from;
                inet_ntop(AF_INET, &a->sin_addr, h, sizeof h);
                port = ntohs(a->sin_port);
            } else if (from.ss_family == AF_INET6) {
                struct sockaddr_in6 *a = (struct sockaddr_in6 *)&from;
                inet_ntop(AF_INET6, &a->sin6_addr, h, sizeof h);
                port = ntohs(a->sin6_port);
            }
            char who[INET6_ADDRSTRLEN + 16];
            snprintf(who, sizeof who, from.ss_family == AF_INET6 ? "[%s]:%d" : "%s:%d", h, port);
            if (s->npackets == s->cap_packets) {
                s->cap_packets = s->cap_packets ? s->cap_packets * 2 : 16;
                s->packets = (k_NetPacket *)k_realloc(s->packets, sizeof(k_NetPacket) * (size_t)s->cap_packets);
            }
            k_NetPacket *pk = &s->packets[s->npackets++];
            pk->from = k_String_from(k_str_from_c((const u8 *)who));
            pk->data = (k_String){0};
            k_net_push_bytes(&pk->data, buf, (size_t)n);
        }
        k_net_notify(s);
        return;
    }
    if (s->fd < 0)
        return;
    if (err) {
        int e = 0;
        socklen_t el = sizeof e;
        if (getsockopt(s->fd, SOL_SOCKET, SO_ERROR, &e, &el) == 0 && e != 0) {
            char why[200];
            snprintf(why, sizeof why, "соединение оборвалось: %s", k_net_why(e));
            k_net_fail(s, why);
            k_net_done(s);
            return;
        }
    }
    if (hup)
        s->peer_closed = true;
#ifdef K_TASK_NETPOLL
    if (in || hup)
        s->read_exhausted = false;
#endif
    bool wake = in || hup;
    if ((in || out) && s->out_at < s->out.len)
        k_net_flush(s); // (TLS may want to read to send)
    if (out && s->ssl_want_write) {
        s->ssl_want_write = false;
        wake = true;
    }
    if (k_net_done(s))
        return;
    if (wake)
        k_net_notify(s);
}

#ifdef K_TASK_NETPOLL
static void k_net_standby_event(u64 id);
#endif

// (the thread, or a task thread with nothing to do) what epoll/kqueue gave: n of them in evs
static void k_net_handle(void *evs, int n) {
    for (int k = 0; k < n; k++) {
#ifdef K_NET_EPOLL
        u32 e;
        u64 data;
        memcpy(&e, (u8 *)evs + k * K_EP_SIZE, 4);
        memcpy(&data, (u8 *)evs + k * K_EP_SIZE + K_EP_DATA, 8);
#ifdef K_TASK_NETPOLL
        if (!(u32)data) {
            k_net_standby_event(data);
            continue;
        }
#endif
        i64 id = (i64)data;
        bool in = e & (EPOLLIN | EPOLLRDHUP | EPOLLHUP | EPOLLERR), out = e & (EPOLLOUT | EPOLLHUP | EPOLLERR);
        bool hup = e & (EPOLLRDHUP | EPOLLHUP), err = e & EPOLLERR;
#else
        struct kevent *ev = (struct kevent *)evs + k;
        i64 id = (i64)(intptr_t)ev->udata;
        bool in = ev->filter == EVFILT_READ, out = ev->filter == EVFILT_WRITE;
        bool hup = in && (ev->flags & EV_EOF), err = (ev->flags & EV_ERROR) != 0;
#endif
        k_NetSock *s = k_net_lock(id);
        if (!s)
            continue; // (closed meanwhile)
        k_net_event(s, in, out, hup, err);
#ifdef K_TASK_NETPOLL
        k_net_watch_write(s);
#endif
        pthread_mutex_unlock(&s->mu);
    }
}

#ifdef K_TASK_NETPOLL
static bool k_net_task_events(bool foreground) {
    struct epoll_event events[K_NET_TASK_BATCH];
    int count = epoll_wait(k_net_tasks.poller, events, (int)(sizeof events / sizeof events[0]), 0);
    if (count <= 0)
        return false;
    bool dispatched = false;
    k_Worker *w = (k_Worker *)K_WK;
    // A regular thread can run one ready task while waiting. A task worker
    // gets one local successor. Further ready tasks follow the normal queues.
    k_NetDispatch batch = {0};
    batch.local = foreground && w && (!w->helper || w->net_driving || (!K_CUR && !w->nested && !k_tls()->locks && !K_PAR_IN));
    bool collect = batch.local || (!foreground && count > 1);
    if (collect) {
        if (!w)
            w = k_helper();
        w->net_dispatch = &batch;
    }
    for (int i = 0; i < count; i++) {
        k_NetSock *s = k_net_lock((i64)events[i].data.u64);
        if (!s)
            continue;
        if (s->scheduler_read) {
            dispatched = true; // a waiting reader or its buffered readiness notification
            u32 flags = events[i].events;
            k_net_event(s, true, false, (flags & (EPOLLRDHUP | EPOLLHUP)) != 0, (flags & EPOLLERR) != 0);
            k_net_watch_write(s);
        }
        pthread_mutex_unlock(&s->mu);
    }
    if (collect)
        w->net_dispatch = NULL;
    if (!foreground) {
        if (batch.queued)
            k_task_wakep(false);
        return dispatched;
    }
    if (dispatched)
        k_net_guard_handoff(K_ACCEPT_NONE);
    if (batch.next) {
        if (w->helper && !K_CUR && !w->nested && !k_tls()->locks && !K_PAR_IN) {
            if (k_rq_any(w))
                k_task_wakep(false);
            k_task_run_on(w, batch.next);
        } else {
            if (w->helper)
                w->net_handoff = true;
            k_task_ready(w, batch.next, true);
            // A worker is about to park the current reader and drain its
            // ring. Share a backlog of half a poll batch, or any overflow.
            // A helper can leave the scheduler, so always share its queue.
            unsigned queued = w->rq_tail - K_RQ_LOAD(&w->rq_head);
            if ((w->helper && queued) || queued >= K_NET_TASK_BATCH / 2 || K_LOAD(k_tk.head))
                k_task_wakep(false);
        }
    }
    return dispatched;
}

static void k_net_standby_event(u64 id) {
    if (!id) {
        k_net_task_events(false);
        K_STORE(k_net_tasks.armed, 0);
        if (K_LOAD(k_net_tasks.external) ||
            (K_LOAD(k_net_tasks.waiters) && !K_LOAD(k_net_tasks.deadline)))
            k_net_arm_background();
    } else {
        uint64_t expired;
        pthread_mutex_lock(&k_net_tasks.timer_mu);
        ssize_t n;
        do {
            n = read(k_net_tasks.timer, &expired, sizeof expired);
        } while (n < 0 && errno == EINTR);
        if (n == sizeof expired) {
            K_STORE(k_net_tasks.deadline, 0);
            K_STORE(k_net_tasks.accepted, 0);
        }
        pthread_mutex_unlock(&k_net_tasks.timer_mu);
        if (n == sizeof expired) {
            if (K_LOAD(k_net_tasks.waiters))
                k_net_arm_background();
            // A short batch can turn into a long handler. If the worker
            // stopped polling, let an idle peer take any pending readers.
            if (K_LOAD(k_tk.nidle)) {
                for (k_Worker *x = K_LOAD(k_tk.workers); x; x = x->link) {
                    if (!x->helper && k_rq_any(x)) {
                        k_task_wakep(false);
                        break;
                    }
                }
            }
        }
    }
}

static void k_net_dispatch_or_wait(i64 id, void *waiter, bool recent_bulk_read) {
    // Drain local work from a previous poll before asking the kernel for
    // another batch. Only defer while the existing handoff timer covers us.
    k_Worker *w = (k_Worker *)K_WK;
    if (w && !w->helper && k_rq_any(w) && K_LOAD(k_net_tasks.deadline) > k_mono_ns())
        return;
    if (k_net_task_events(true))
        return;
    // The background poll may already have queued a peer. Let this worker
    // run it before asking the network thread to wait for another edge.
    if (w && k_task_any(w, true)) {
        k_net_guard_handoff(K_ACCEPT_NONE);
        return;
    }
    // During a bulk transfer the next bytes often arrive while the reader
    // is parking. Probe briefly on an idle worker, yielding to queued work.
    if (recent_bulk_read && K_CUR && k_cpus() > 1) {
        for (int i = 0; i < 64; i++) {
            if (k_net_task_events(true))
                return;
            if ((i & 7) == 7 && k_task_any(w, true)) {
                k_net_guard_handoff(K_ACCEPT_NONE);
                return;
            }
            k_pause();
        }
    }
    // The socket can have been closed, reused, or woken during the poll.
    k_NetSock *s = k_net_lock(id);
    if (s && s->waiter == waiter && s->scheduler_waiter) {
        // Every unresolved wait arms the next edge. Only an OS thread
        // needs persistent background rearming during a guarded handoff.
        // A parked task (including an idle accept loop) can be resumed by
        // any polling worker without making k-net race it on every batch.
        if (!s->waiter_is_task) {
            s->external_waiter = true;
            K_ADD(k_net_tasks.external, 1);
        }
        k_net_arm_background();
    }
    if (s)
        pthread_mutex_unlock(&s->mu);
}
#endif

static void k_net_poll(k_NetEvent *events, int capacity, bool wait) {
#ifdef K_NET_EPOLL
    int n = epoll_wait(k_net.poller, (struct epoll_event *)(void *)events, capacity, wait ? -1 : 0);
#else
    struct timespec now = {0};
    int n = kevent(k_net.poller, 0, 0, events, capacity, wait ? 0 : &now);
#endif
    k_net_handle(events, n);
}

static void *k_net_loop(void *unused) {
    (void)unused;
    k_thread_name("k-net");
    static k_NetEvent events[256]; // only the network thread uses this batch
    for (;;)
        k_net_poll(events, 256, true);
    return 0;
}

// (the program's end) what's still to go: sent first — up to 2 s
static void k_net_drain(void) {
    for (int k = 0; k < 200; k++) {
        bool left = false;
        int n = K_LOAD(k_net.n);
        for (int i = 0; i < n && !left; i++) {
            k_NetSock *s = k_net_at(i);
            pthread_mutex_lock(&s->mu);
            if (s->used && s->fd >= 0 && s->out_at < s->out.len)
                left = true;
            pthread_mutex_unlock(&s->mu);
        }
        if (!left)
            return;
        struct timespec t = {0, 10 * 1000 * 1000};
        nanosleep(&t, 0);
    }
}

typedef struct {
    i64 id;
    bool tls;
    char host[256], port[16];
} k_NetDial;

// (a thread of its own: finding the address, connecting, TLS — what may take a while)
static void *k_net_connector(void *arg) {
    k_NetDial *d = (k_NetDial *)arg;
    const char *host = d->host, *port = d->port;
    char err[256] = "";
    struct addrinfo hints, *res = 0;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    int fd = -1;
    void *ssl = NULL;
    int g = getaddrinfo(host, port, &hints, &res);
    if (g != 0) {
        snprintf(err, sizeof err, "адрес «%s» не найден: %s", host, k_net_gai_why(g));
    } else {
        bool reconnected = false;
        for (struct addrinfo *ai = res; ai && fd < 0;) {
            struct addrinfo *address = ai;
            ai = ai->ai_next;
            fd = socket(address->ai_family, address->ai_socktype, address->ai_protocol);
            if (fd < 0)
                continue;
            k_net_nonblock(fd);
            int r = connect(fd, address->ai_addr, address->ai_addrlen);
            if (r != 0 && errno == EINPROGRESS) {
                struct pollfd p = {fd, POLLOUT, 0};
                int e = 0;
                socklen_t el = sizeof e;
                if (poll(&p, 1, 10000) <= 0) {
                    snprintf(err, sizeof err, "%s:%s не ответил за 10 с", host, port);
                    r = -1;
                } else if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &el) != 0 || e != 0) {
                    snprintf(err, sizeof err, "не подключиться к %s:%s: %s", host, port, k_net_why(e ? e : errno));
                    r = -1;
                } else {
                    r = 0;
                }
            } else if (r != 0) {
                snprintf(err, sizeof err, "не подключиться к %s:%s: %s", host, port, k_net_why(errno));
            }
            if (r != 0) {
                close(fd);
                fd = -1;
                continue;
            }
            int one = 1;
            setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
            if (d->tls) {
                bool interrupted = false;
                ssl = k_ssl_connect(fd, host, err, sizeof err, &interrupted);
                if (!ssl) {
                    close(fd);
                    fd = -1;
                    if (interrupted && !reconnected) {
                        reconnected = true;
                        ai = address;
                    }
                }
            }
        }
        freeaddrinfo(res);
    }
    k_NetSock *s = k_net_lock(d->id);
    if (!s || s->closing) { // (closed meanwhile)
        if (ssl)
            k_ssl.free(ssl);
        if (fd >= 0)
            close(fd);
        if (s)
            k_net_free(s);
    } else if (fd < 0) {
        k_net_fail(s, err);
    } else {
        s->fd = fd;
        s->ssl = ssl;
        s->state = K_NET_OPEN;
        k_net_watch(s, d->id);
        k_net_flush(s); // (what was sent while connecting)
#ifdef K_TASK_NETPOLL
        k_net_watch_write(s);
#endif
        k_net_notify(s);
    }
    if (s)
        pthread_mutex_unlock(&s->mu);
    free(d);
    k_small_release();
    return 0;
}

// --- what std/net.k calls ---

static K_UNUSED i64 k_net_dial(k_str addr, bool tls) {
    i64 id;
    k_NetSock *s = k_net_new(K_NET_TCP, &id);
    s->state = K_NET_CONNECTING;
    s->tls = tls;
    k_NetDial *d = (k_NetDial *)k_alloc(sizeof *d);
    d->id = id;
    d->tls = tls;
    if (!k_net_split(addr, d->host, sizeof d->host, d->port, sizeof d->port)) {
        char why[200];
        snprintf(why, sizeof why, "адрес — «хост:порт», а здесь «%.*s»", (int)(addr.len > 100 ? 100 : addr.len), (const char *)addr.ptr);
        k_net_fail(s, why);
        pthread_mutex_unlock(&s->mu);
        free(d);
        return id;
    }
    pthread_mutex_unlock(&s->mu);
    pthread_t th;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&th, &a, k_net_connector, d) != 0) {
        free(d);
        if ((s = k_net_lock(id))) {
            k_net_fail(s, "поток подключения не запустился");
            pthread_mutex_unlock(&s->mu);
        }
    }
    pthread_attr_destroy(&a);
    return id;
}

// (listen, udp) a socket bound to addr — now (failing: Failed, with why)
static i64 k_net_bind(k_str addr, int kind, bool defer_accept) {
#if !defined(__linux__) || !defined(TCP_DEFER_ACCEPT)
    (void)defer_accept;
#endif
    i64 id;
    k_NetSock *s = k_net_new(kind, &id);
    char host[256], port[16], why[256] = "";
    if (!k_net_split(addr, host, sizeof host, port, sizeof port)) {
        snprintf(why, sizeof why, "адрес — «хост:порт» или «:порт», а здесь «%.*s»", (int)(addr.len > 100 ? 100 : addr.len), (const char *)addr.ptr);
    } else {
        struct addrinfo hints, *res = 0;
        memset(&hints, 0, sizeof hints);
        hints.ai_family = *host ? AF_UNSPEC : AF_INET6;
        hints.ai_socktype = kind == K_NET_UDP ? SOCK_DGRAM : SOCK_STREAM;
        hints.ai_flags = AI_PASSIVE;
        int g = getaddrinfo(*host ? host : 0, port, &hints, &res);
        if (g != 0 && !*host) { // (no IPv6: IPv4)
            hints.ai_family = AF_INET;
            g = getaddrinfo(0, port, &hints, &res);
        }
        if (g != 0) {
            snprintf(why, sizeof why, "адрес «%s:%s» не найден: %s", host, port, k_net_gai_why(g));
        } else {
            int fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
            if (fd < 0 && !*host && res->ai_family == AF_INET6) { // (IPv6 not in the system: IPv4)
                struct addrinfo *v4 = 0;
                hints.ai_family = AF_INET;
                if (getaddrinfo(0, port, &hints, &v4) == 0) {
                    freeaddrinfo(res);
                    res = v4;
                    fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
                }
            }
            int one = 1, zero = 0;
            if (fd >= 0) {
                setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
                if (kind == K_NET_UDP)
                    setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, sizeof one); // Allow broadcasts too.
#ifdef __linux__
                if (kind == K_NET_LISTEN) {
#ifdef TCP_DEFER_ACCEPT
                    // A hint for client-first protocols. Unsupported sockets
                    // continue to deliver connections immediately.
                    if (defer_accept)
                        s->deferred_accept = setsockopt(fd, IPPROTO_TCP, TCP_DEFER_ACCEPT, &one, sizeof one) == 0;
#endif
                    s->inherit_nodelay = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one) == 0;
                }
#endif
                if (res->ai_family == AF_INET6)
                    setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero); // (v4 too)
            }
            // (the queue of not yet accepted: as long as the system allows — a crowd at once isn't turned away)
            if (fd < 0 || bind(fd, res->ai_addr, res->ai_addrlen) != 0 || (kind == K_NET_LISTEN && listen(fd, 4096) != 0)) {
                snprintf(why, sizeof why, "%s «%.*s» не занять: %s", kind == K_NET_UDP ? "порт" : "адрес", (int)(addr.len > 100 ? 100 : addr.len), (const char *)addr.ptr, k_net_why(errno));
                if (fd >= 0)
                    close(fd);
            } else {
                k_net_nonblock(fd);
                s->fd = fd;
                s->state = K_NET_OPEN;
                k_net_watch(s, id);
            }
            freeaddrinfo(res);
        }
    }
    if (*why)
        k_net_fail(s, why);
    pthread_mutex_unlock(&s->mu);
    return id;
}

static K_UNUSED i64 k_net_listen(k_str addr, bool defer_accept) {
    return k_net_bind(addr, K_NET_LISTEN, defer_accept);
}

static K_UNUSED i64 k_net_udp(k_str addr) {
    return k_net_bind(addr, K_NET_UDP, false);
}

static K_UNUSED k_int k_net_state(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return K_NET_CLOSED;
    k_net_ensure_watch(s, id);
    /* HUP is readiness, not consumed EOF: bounded recv can leave authenticated
	 * TLS/plaintext bytes unread. Only recv observing EOF closes the read side. */
    k_int st = s->closing ? K_NET_CLOSED : s->state;
    pthread_mutex_unlock(&s->mu);
    return st;
}

static K_UNUSED k_Error k_net_error(i64 id) {
    k_Error e = {0};
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return e;
    k_net_ensure_watch(s, id);
    if (s->state == K_NET_FAILED && s->err)
        e = k_error_from_str(k_str_from_c((const u8 *)s->err));
    pthread_mutex_unlock(&s->mu);
    return e;
}

// the port it's bound to (listen(":0") — the system's choice)
static K_UNUSED k_int k_net_port(i64 id) {
    k_int port = 0;
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return 0;
    if (s->fd >= 0) {
        struct sockaddr_storage a;
        socklen_t al = sizeof a;
        if (getsockname(s->fd, (struct sockaddr *)&a, &al) == 0) {
            if (a.ss_family == AF_INET)
                port = ntohs(((struct sockaddr_in *)&a)->sin_port);
            else if (a.ss_family == AF_INET6)
                port = ntohs(((struct sockaddr_in6 *)&a)->sin6_port);
        }
    }
    pthread_mutex_unlock(&s->mu);
    return port;
}

// (sent here, on the asker's thread, as much as goes now; the rest — when there's room)
static bool k_net_enqueue(i64 id, k_str head, k_str data, k_NetDrain **drain, bool *retry, bool final_write) {
    if (data.len < 0 || head.len < 0 || data.len > INT64_MAX - head.len)
        return false;
    k_int total = head.len + data.len;
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return false;
    bool ok = !s->closing && (s->state == K_NET_OPEN || s->state == K_NET_CONNECTING) && s->kind == K_NET_TCP;
    if (drain && ok && total <= s->out_limit && total > s->out_limit - (s->out.len - s->out_at)) {
        *retry = true;
    } else if (ok && total > s->out_limit - (s->out.len - s->out_at)) {
        pthread_mutex_unlock(&s->mu);
        return false;
    }
    if (ok && (!retry || !*retry)) {
        k_int at = 0;
        bool empty = s->out_at == s->out.len;
        if (s->fd >= 0 && !s->ssl && empty) { // (nothing before it: straight out)
            while (at < total) {
                ssize_t n;
                if (at < head.len) {
                    struct iovec parts[] = {{(void *)(head.ptr + at), (size_t)(head.len - at)},
                                            {(void *)data.ptr, (size_t)data.len}};
                    struct msghdr message = {.msg_iov = parts, .msg_iovlen = 2};
                    n = sendmsg(s->fd, &message, k_net_send_flags(final_write));
                } else {
                    n = k_net_send_fd(s->fd, data.ptr + (at - head.len), (size_t)(total - at), final_write);
                }
                if (n > 0) {
#if defined(__linux__) && defined(MSG_MORE)
                    s->flush_final = final_write;
#endif
                    at += (k_int)n;
                    continue;
                }
                if (n == 0) {
                    k_net_fail(s, "TCP write returned zero");
                    break;
                }
                if (errno == EINTR)
                    continue;
                if (errno != EAGAIN && errno != EWOULDBLOCK) {
                    char why[200];
                    snprintf(why, sizeof why, "соединение оборвалось: %s", k_net_why(errno));
                    k_net_fail(s, why);
                }
                break;
            }
        }
        if (at < total && s->state != K_NET_FAILED) {
            k_int queued = total - at;
            if (s->out_at > 0 && (queued > s->out.cap - s->out.len || queued > s->out_limit - s->out.len)) {
                s->out.len -= s->out_at;
                memmove(s->out.ptr, s->out.ptr + s->out_at, (size_t)s->out.len);
                s->out_at = 0;
            }
            // No borrowed storage survives the socket lock. On a short
            // write (even inside the prefix) enqueue just the unsent suffix.
            if (at < head.len) {
                k_String_reserve(&s->out, s->out.len + queued);
                k_String_push(&s->out, (k_str){head.ptr + at, head.len - at});
                at = head.len;
            }
            if (at < total)
                k_String_push(&s->out, (k_str){data.ptr + (at - head.len), total - at});
#ifdef K_TASK_NETPOLL
            k_net_ensure_watch(s, id);
            k_net_watch_write(s);
#endif
            // A plain socket just tried send. A nonempty queue is drained by
            // readiness notifications. Start a new TLS write here once.
            if (empty && s->ssl)
                k_net_flush(s);
        }
    }
    if (drain) {
        ok = ok && s->state < K_NET_CLOSED;
        if (ok && s->out.len > s->out_at) {
            if (!s->drain) {
                s->drain = (k_NetDrain *)k_alloc(sizeof *s->drain);
                s->drain->ready = k_chan_new(1, 0, "net.write_all");
                s->drain->sent = false;
            }
            k_chan_ref(s->drain->ready);
            *drain = s->drain;
        }
    }
    pthread_mutex_unlock(&s->mu);
    return ok;
}

static K_UNUSED bool k_net_send(i64 id, k_str data) {
    return k_net_enqueue(id, (k_str){0}, data, NULL, NULL, false);
}

// The encoder left room for the frame header and optional operation byte.
// Check the size before changing either the packet or the caller's batch.
static bool k_net_pack_frame(k_String head, k_str tail, k_int tag, k_int version, k_int limit) {
    k_int n = head.len - 5;
    if (n < 0 || tail.len < 0 || n > limit || tail.len > limit - n)
        return false;
    n += tail.len;
    if (!n)
        return false;
    head.ptr[0] = (u8)version;
    for (int i = 0; i < 4; i++)
        head.ptr[i + 1] = (u8)(n >> (8 * i));
    if (tag >= 0)
        head.ptr[5] = (u8)tag;
    return true;
}

static K_UNUSED bool k_net_append_frame(k_String *batch, k_String head, k_int tag, k_int version, k_int limit) {
    if (batch->len > limit - 6 || !k_net_pack_frame(head, (k_str){0}, tag, version, limit - batch->len - 5))
        return false;
    k_String_push(batch, k_String_view(head));
    return true;
}

// Merge small writes in place. A large final byte field goes through sendmsg.
static K_UNUSED bool k_net_enqueue_frame(i64 id, k_String head, k_str tail, k_int tag, k_int version, k_int limit) {
    if (!k_net_pack_frame(head, tail, tag, version, limit))
        return false;
    if (!tail.len)
        return k_net_send(id, k_String_view(head));
    if (head.len - 5 + tail.len <= 251 && tail.len <= head.cap - head.len) {
        memcpy(head.ptr + head.len, tail.ptr, (size_t)tail.len);
        head.len += tail.len;
        return k_net_send(id, k_String_view(head));
    }
    return k_net_enqueue(id, k_String_view(head), tail, NULL, NULL, false);
}

// Little-endian prefix supplied by std:net. Small messages fit in one
// stack buffer. Larger ones go through sendmsg without a second packet.
static K_UNUSED bool k_net_send_prefixed(i64 id, u64 prefix, k_int size, k_str data) {
    if (size < 1 || size > 8 || data.len < 0)
        return false;
    u8 bytes[256];
    for (k_int i = 0; i < size; i++)
        bytes[i] = (u8)(prefix >> (8 * i));
    if (data.len <= (k_int)sizeof bytes - size) {
        if (data.len)
            memcpy(bytes + size, data.ptr, (size_t)data.len);
        return k_net_send(id, (k_str){bytes, size + data.len});
    }
    return k_net_enqueue(id, (k_str){bytes, size}, data, NULL, NULL, false);
}

static K_UNUSED bool k_net_send_hint(i64 id, k_str data, bool final_write) {
    return k_net_enqueue(id, (k_str){0}, data, NULL, NULL, final_write);
}

#ifdef K_TASK_NETPOLL
// A blocked reader shares this CPU with a synchronous writer. Give one ready
// task a turn before the next write can fill the kernel send buffer.
static void k_net_help_reader(void) {
    k_Worker *w = (k_Worker *)K_WK;
    if (!w || K_CUR || !w->helper || K_LOAD(k_net_tasks.waiters) == 0 ||
        k_cpus() != 1 || k_tls()->locks || K_PAR_IN || w->nested)
        return;
    k_Seen seen = {0};
    k_Task *next = k_task_find(w, &seen, 0);
    if (next)
        k_task_run_on(w, next);
    else
        k_net_task_events(true);
}
#endif

static K_UNUSED bool k_net_write_all(i64 id, k_str data, k_String *failure) {
    for (;;) {
        k_NetDrain *drain = NULL;
        bool retry = false;
        if (!k_net_enqueue(id, (k_str){0}, data, &drain, &retry, false))
            break;
        if (!drain) {
#ifdef K_TASK_NETPOLL
            k_net_help_reader();
#endif
            return true;
        }
        u8 ignored;
        k_chan_recv(drain->ready, &ignored, "net.write_all");
        bool finished = k_chan_closed(drain->ready);
        bool sent = K_LOAD(drain->sent);
        k_net_release_drain(drain);
        if (!finished) {
            *failure = k_String_lit(K_STR("net.write_all: cancelled"));
            return false;
        }
        if (!sent)
            break;
        if (!retry)
            return true;
    }
    k_NetSock *s = k_net_lock(id);
    const char *why = s && s->err ? s->err : "net.write_all: connection closed or send limit exceeded";
    *failure = k_String_from(k_str_from_c((const u8 *)why));
    if (s)
        pthread_mutex_unlock(&s->mu);
    return false;
}

static bool k_net_can_read(k_NetSock *s) {
    return s->kind == K_NET_TCP && !s->closing && !s->receiving_message;
}

// All bytes available in a regular poll (out empty: nothing now).
static K_UNUSED void k_net_recv(i64 id, k_String *out) {
    k_String_drop(out);
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    if (k_net_can_read(s))
        k_net_read(s, 0, out, K_NET_POLL);
    pthread_mutex_unlock(&s->mu);
    // Recycle the empty probe in this thread's small-block pool. Thousands
    // of idle sockets no longer each retain a private receive allocation.
    if (!out->len)
        k_String_drop(out);
}

// buf.push(net.recv(c)): reuse the caller's storage on repeated polls. Keep
// the original poll boundaries for TLS, read-ahead and smaller receive limits,
// where the amount returned on error can depend on the size of each read.
static K_UNUSED void k_net_recv_append(i64 id, k_String *out) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    k_String tmp = {0};
    if (k_net_can_read(s)) {
        bool direct = out->cap && !s->ssl && !s->ahead.len && s->in_limit >= K_NET_POLL_BYTES;
        k_net_read(s, 0, direct ? out : &tmp, K_NET_POLL);
    }
    pthread_mutex_unlock(&s->mu);
    // A small first poll fits in one block. Transfer it to an empty
    // destination even for a short request. Do not retain an idle probe.
    if (!out->len && !out->cap && tmp.len && (tmp.cap <= 256 || tmp.len > tmp.cap / 2))
        *out = k_String_take(&tmp);
    else
        k_String_push(out, k_String_view(tmp));
    k_String_drop(&tmp);
}

static K_UNUSED k_int k_net_recv_into(i64 id, k_int max_bytes, k_String *out) {
    if (max_bytes < 0)
        return 0;
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return 0;
    k_int received = k_net_can_read(s) ? k_net_read(s, max_bytes, out, K_NET_POLL) : 0;
    pthread_mutex_unlock(&s->mu);
    return received;
}

static K_UNUSED bool k_net_begin_receive(i64 id, k_int window) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return false;
    bool ok = s->kind == K_NET_TCP && !s->closing && !s->receiving_message && s->state < K_NET_CLOSED;
    if (ok) {
        s->receiving_message = true;
        s->frame_read_size = window <= 8 ? 256 : window >= 64 ? 2048 : (u16)(window * 32);
    }
    pthread_mutex_unlock(&s->mu);
    return ok;
}

static K_UNUSED void k_net_end_receive(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (s) {
        s->receiving_message = false;
        pthread_mutex_unlock(&s->mu);
    }
}

// Only consume complete valid frames already held by the active reader.
// Decode or split this private block after unlocking. A partial or invalid
// frame stays in the socket, as do any frames beyond the requested window.
static K_UNUSED bool k_net_take_ready_frames(i64 id, u8 version, k_int limit, k_int count, k_String *out) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return false;
    k_int take = 0;
    k_int bytes = s->ahead.len - s->ahead_at;
    if (s->receiving_message && !s->closing && s->in_limit > 0) {
        while (count-- > 0 && bytes - take >= 5) {
            const u8 *p = s->ahead.ptr + s->ahead_at + take;
            uint32_t size = (uint32_t)p[1] | (uint32_t)p[2] << 8 | (uint32_t)p[3] << 16 | (uint32_t)p[4] << 24;
            if (*p != version || !size || size > limit || size > bytes - take - 5)
                break;
            take += 5 + (k_int)size;
        }
        if (take) {
            k_net_take_ahead(&s->ahead, &s->ahead_at, out, take);
            s->read_pending = true;
        }
    }
    pthread_mutex_unlock(&s->mu);
    return take > 0;
}

#if defined(__linux__) && defined(SOCK_NONBLOCK) && !defined(_GNU_SOURCE)
int accept4(int fd, struct sockaddr *addr, socklen_t *len, int flags); // (glibc's — without _GNU_SOURCE, unsaid)
#endif
static K_UNUSED i64 k_net_accept(i64 id) {
    k_NetSock *l = k_net_lock(id);
    if (!l)
        return 0;
    int fd = -1;
    bool nodelay = false;
    if (l->kind == K_NET_LISTEN && l->fd >= 0 && !l->closing) {
#ifdef __linux__
        nodelay = l->inherit_nodelay;
#endif
#if defined(__linux__) && defined(SOCK_NONBLOCK)
        do
            fd = accept4(l->fd, 0, 0, SOCK_NONBLOCK | SOCK_CLOEXEC); // (one call, not three)
        while (fd < 0 && errno == EINTR);
#else
        do
            fd = accept(l->fd, 0, 0);
        while (fd < 0 && errno == EINTR);
        if (fd >= 0)
            k_net_nonblock(fd);
#endif
    }
#ifdef K_TASK_NETPOLL
    if (K_CUR && K_WK) {
        k_AcceptHint hint = l->deferred_accept ? K_ACCEPT_DEFERRED : K_ACCEPT_PLAIN;
        ((k_Worker *)K_WK)->net_accepted = fd >= 0 && l->scheduler_read ? hint : K_ACCEPT_NONE;
    }
#endif
    pthread_mutex_unlock(&l->mu);
    if (fd < 0)
        return 0;
    if (!nodelay) {
        int one = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    }
    i64 nid;
    k_NetSock *s = k_net_new(K_NET_TCP, &nid);
    s->fd = fd;
    s->state = K_NET_OPEN;
#ifdef K_TASK_NETPOLL
    s->watch_pending = true;
#else
    k_net_watch(s, nid);
#endif
    pthread_mutex_unlock(&s->mu);
    return nid;
}

static K_UNUSED bool k_net_send_to(i64 id, k_str addr, k_str data) {
    char host[256], port[16];
    if (!k_net_split(addr, host, sizeof host, port, sizeof port))
        return false;
    struct addrinfo hints, *res = 0;
    memset(&hints, 0, sizeof hints);
    hints.ai_socktype = SOCK_DGRAM;
    if (getaddrinfo(host, port, &hints, &res) != 0)
        return false;
    bool ok = false;
    k_NetSock *s = k_net_lock(id);
    if (s && s->fd >= 0 && s->kind == K_NET_UDP) {
        struct sockaddr_storage to;
        socklen_t tl = (socklen_t)res->ai_addrlen;
        memcpy(&to, res->ai_addr, res->ai_addrlen);
        struct sockaddr_storage mine;
        socklen_t ml = sizeof mine;
        // (an IPv6 socket, an IPv4 address: as ::ffff:a.b.c.d)
        if (getsockname(s->fd, (struct sockaddr *)&mine, &ml) == 0 && mine.ss_family == AF_INET6 && to.ss_family == AF_INET) {
            struct sockaddr_in v4 = *(struct sockaddr_in *)&to;
            struct sockaddr_in6 v6;
            memset(&v6, 0, sizeof v6);
            v6.sin6_family = AF_INET6;
            v6.sin6_port = v4.sin_port;
            v6.sin6_addr.s6_addr[10] = 0xff;
            v6.sin6_addr.s6_addr[11] = 0xff;
            memcpy(&v6.sin6_addr.s6_addr[12], &v4.sin_addr, 4);
            memcpy(&to, &v6, sizeof v6);
            tl = sizeof v6;
        }
        ok = sendto(s->fd, data.ptr, (size_t)data.len, 0, (struct sockaddr *)&to, tl) == (ssize_t)data.len;
    }
    if (s)
        pthread_mutex_unlock(&s->mu);
    freeaddrinfo(res);
    return ok;
}

static K_UNUSED bool k_net_recv_from(i64 id, k_String *from, k_String *data) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return false;
    bool got = s->npackets > 0;
    if (got) {
        k_String_drop(from);
        k_String_drop(data);
        *from = s->packets[0].from;
        *data = s->packets[0].data;
        memmove(s->packets, s->packets + 1, sizeof(k_NetPacket) * (size_t)--s->npackets);
    }
    pthread_mutex_unlock(&s->mu);
    return got;
}

// Borrow the socket's event channel while holding the socket lock. The
// reference outlives a concurrent close and cannot observe a reused slot.
static k_Chan *k_net_wait_channel(k_NetSock *s) {
#ifdef K_TASK_NETPOLL
    k_net_background_read(s);
#endif
    if (s->closing) {
        pthread_mutex_unlock(&s->mu);
        return NULL;
    }
    if (!s->event) {
        s->event = k_chan_new(1, 1, "net");
        if (s->event_pending) {
            u8 b = 1;
            (void)k_ring_push(s->event, &b);
            s->event_pending = false;
        }
    }
    k_Chan *ev = k_chan_ref(s->event);
    pthread_mutex_unlock(&s->mu);
    return ev;
}

// Like net.wait, this is a hint to retry. A deadline belongs only to this
// wait. Cancel it on early I/O instead of retaining timers until expiry.
static K_UNUSED void k_net_wait_for(i64 id, f64 seconds) {
    if (!(seconds > 0))
        return;
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    if (s->ahead.len || s->read_pending || s->peer_closed || s->state >= K_NET_CLOSED) {
        pthread_mutex_unlock(&s->mu);
        return;
    }
    k_net_ensure_watch(s, id);
    k_Chan *ev = k_net_wait_channel(s);
    if (!ev)
        return;
    u8 event_byte = 0, timer_byte = 0;
    k_Sel cases[2] = {{ev, &event_byte, false, false}, {NULL, &timer_byte, false, false}};
    if (!k_sel_try(&cases[0], "net.wait_for")) {
        k_Chan *done = k_chan_new(1, 1, "net.wait_for");
        cases[1].ch = done;
        void *timer = k_deadline(seconds > 86400.0 ? 86400.0 : seconds, done);
        k_select(cases, 2, false, NULL, "net.wait_for");
        k_deadline_cancel(timer);
        if (k_chan_unref(done))
            k_chan_free(done);
    }
    if (k_chan_unref(ev))
        k_chan_free(ev);
}

// Group cancellation is another contender for a direct socket wake, just as
// in select. Only close ever signals a group's done channel. Its mutex makes
// registration atomic with that close. Hold at most one channel lock at once.
static int k_net_watch_groups(k_Task *task) {
    k_StackTask *owner = k_group_owner(task);
    if (!owner || !owner->group || owner->firm)
        return 0;
    int count = 0;
    for (k_Group *g = owner->group; g; g = g->up)
        count++;
    k_Waiter *w = (k_Waiter *)k_task_park_space(owner, sizeof *w + sizeof(k_Sel) * (size_t)count);
    *w = (k_Waiter){.task = task};
    k_Sel *entries = (k_Sel *)(w + 1);
    int n = 0;
    for (k_Group *g = owner->group; g; g = g->up) {
        k_Chan *c = g->done;
        k_mu_lock(&c->mu);
        if (K_LOAD(c->closed)) {
            k_mu_unlock(&c->mu);
            if (k_cas(&w->woke, 0, 1))
                k_task_wake(task);
            break;
        }
        k_Sel *sel = &entries[n++];
        *sel = (k_Sel){.ch = c, .w = w, .claim = 1};
        k_q_push(&c->recvq, sel);
        k_mu_unlock(&c->mu);
    }
    // Return a nonzero token even if the first group was already closed.
    return n + 1;
}

static void k_net_unwatch_groups(k_Task *task, i64 id, int token) {
    k_Waiter *w = (k_Waiter *)k_stacked(task)->park;
    if (K_LOAD(w->woke) != -1) {
        k_NetSock *s = k_net_lock(id);
        if (s) {
            if (s->waiter == task)
                k_net_detach_waiter(s);
            pthread_mutex_unlock(&s->mu);
        }
    }
    k_Sel *entries = (k_Sel *)(w + 1);
    for (int i = 0; i < token - 1; i++) {
        k_Chan *c = entries[i].ch;
        k_mu_lock(&c->mu);
        k_q_del(&c->recvq, &entries[i]);
        k_mu_unlock(&c->mu);
    }
}

// till something changes (came in, connected, closed — or it's gone); a task: put aside meanwhile
static K_UNUSED void k_net_wait(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    if (s->ahead.len || s->read_pending || s->peer_closed || s->state >= K_NET_CLOSED) {
        pthread_mutex_unlock(&s->mu);
        return;
    }
    k_net_ensure_watch(s, id);
    k_Task *task = (k_Task *)K_CUR;
    bool direct = s->kind == K_NET_TCP;
#ifdef K_TASK_NETPOLL
    direct = direct || s->scheduler_read;
#endif
    if (direct && !s->closing && (!task || !task->stepped) &&
        !k_tls()->locks && !s->waiter) {
        bool ready = s->event_pending;
        s->event_pending = false;
        if (s->event) {
            u8 b;
            K_CH_LOCK(s->event);
            ready = k_ring_pop(s->event, &b);
            K_CH_UNLOCK(s->event);
        }
        if (ready) {
            pthread_mutex_unlock(&s->mu);
            return;
        }
        // A parked task's stack can be reused. Its task record stays live.
        k_ThreadWaiter waiter = {0};
        if (!task)
            waiter.hw = k_helper();
        int group_token = k_net_watch_groups(task);
        s->waiter_in_group = group_token != 0;
        s->waiter_is_task = task != 0;
        s->waiter = task ? (void *)task : &waiter;
#ifdef K_TASK_NETPOLL
        bool scheduled = s->scheduler_read;
        bool recent_bulk_read = s->recent_bulk_read;
        s->recent_bulk_read = false;
        bool previous = !task && waiter.hw->net_driving;
        if (!task && scheduled)
            waiter.hw->net_driving = true;
        if (scheduled) {
            s->scheduler_waiter = true;
            K_ADD(k_net_tasks.waiters, 1);
        } else
#endif
            K_ADD(k_net.waiters, 1);
        pthread_mutex_unlock(&s->mu);
        // Wake ready peers before parking when other sockets are waiting too.
        // A lone waiter leaves polling to the network thread.
#ifdef K_TASK_NETPOLL
        if (scheduled)
            k_net_dispatch_or_wait(id, task ? (void *)task : &waiter, recent_bulk_read);
        else
#endif
            if (K_LOAD(k_net.waiters) > 1) {
            k_NetEvent events[16];
            k_net_poll(events, 16, false);
        }
        if (task) {
            k_task_park(); // k_task_wake also covers an event before the park
            if (group_token)
                k_net_unwatch_groups(task, id, group_token);
        } else
            k_wait_thread(&waiter, "net.wait");
#ifdef K_TASK_NETPOLL
        if (!task && scheduled)
            k_net_leave_driver(waiter.hw, previous);
#endif
        return;
    }
    k_Chan *ev = k_net_wait_channel(s);
    if (!ev)
        return;
    u8 b;
    k_chan_recv(ev, &b, "net.wait");
    if (k_chan_unref(ev))
        k_chan_free(ev);
}

static K_UNUSED bool k_net_read_exact(i64 id, k_int count, k_String *out, k_String *failure, bool frame, bool header) {
    if (count < 0 || count > INT64_MAX - out->len) {
        *failure = k_String_lit(K_STR("net.read_exact: invalid byte count"));
        return false;
    }
    k_int end = out->len + count;
    // net.receive holds its claim across both the length prefix and the body.
    bool claimed = frame;
    for (;;) {
        k_NetSock *s = k_net_lock(id);
        if (!s) {
            *failure = frame ? k_String_lit(K_STR("net.receive: connection ended before a complete message")) : k_String_lit(K_STR("net.read_exact: connection closed"));
            return false;
        }
        if (s->kind != K_NET_TCP || s->closing || s->receiving_message != claimed) {
            *failure = frame ? k_String_lit(K_STR("net.receive: connection ended before a complete message")) : k_String_lit(K_STR("net.read_exact: connection closed or already being read"));
            pthread_mutex_unlock(&s->mu);
            return false;
        }
        k_net_ensure_watch(s, id);
        k_NetRead mode = !frame ? K_NET_EXACT : header ? K_NET_FRAME_HEADER : K_NET_FRAME_BODY;
        k_int received = out->len < end && s->state != K_NET_CONNECTING ? k_net_read(s, end - out->len, out, mode) : 0;
        bool complete = out->len == end;
        bool stopped = !complete && k_task_stopping();
        if (complete || stopped || s->state >= K_NET_CLOSED) {
            if (!complete) {
                const char *why = s->err;
                if (stopped)
                    why = frame ? "net.receive: cancelled" : "net.read_exact: cancelled";
                else if (!why)
                    why = frame ? "net.receive: connection ended before a complete message" : "net.read_exact: connection ended before all bytes arrived";
                *failure = k_String_from(k_str_from_c((const u8 *)why));
            }
            s->receiving_message = frame;
            pthread_mutex_unlock(&s->mu);
            return complete;
        }
        s->receiving_message = claimed = true;
        pthread_mutex_unlock(&s->mu);
        if (!received)
            k_net_wait(id);
    }
}

// A frame header or operation tag fits in a register. Header reads keep
// lookahead in the socket and never reserve more than count in the target.
// Distinguish an untouched stream from a truncated prefix on cancellation.
static K_UNUSED k_int k_net_read_prefix(i64 id, k_int count, k_String *failure) {
    if (count < 1 || count > 7)
        k_panic("net.receive", "invalid prefix length");
    u8 local[8];
    k_String bytes = {local, 0, sizeof local};
    if (!k_net_read_exact(id, count, &bytes, failure, true, true))
        return bytes.len ? -2 : -1;
    u64 value = 0;
    for (k_int i = 0; i < count; i++)
        value |= (u64)local[i] << (8 * i);
    return (k_int)value;
}

static K_UNUSED bool k_net_set_limits(i64 id, k_int incoming, k_int outgoing) {
    if (incoming < 0 || outgoing < 0 || incoming > 536870912 || outgoing > 536870912)
        return false;
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return false;
    s->in_limit = incoming;
    s->out_limit = outgoing;
    bool ok = s->out.len - s->out_at <= outgoing;
    if (!ok)
        k_net_fail(s, "network buffer exceeds configured limit");
    pthread_mutex_unlock(&s->mu);
    return ok;
}

static K_UNUSED k_int k_net_buffered(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return 0;
    k_int count = s->out.len - s->out_at;
    pthread_mutex_unlock(&s->mu);
    return count;
}

static K_UNUSED void k_net_abort(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    k_net_free(s);
    pthread_mutex_unlock(&s->mu);
}

static K_UNUSED void k_net_close(i64 id) {
    k_NetSock *s = k_net_lock(id);
    if (!s)
        return;
    if (!s->closing) {
        s->closing = true; // (what's to go goes first; then let go — by the thread, if not now)
        k_net_wake_waiter(s);
        if (s->event)
            k_chan_close(s->event);
        k_net_done(s);
    }
    pthread_mutex_unlock(&s->mu);
}

static void k_net_stream_error(k_String *failure, const char *op, int code) {
    char message[256];
    snprintf(message, sizeof message, "%s: %s", op, k_net_why(code));
    *failure = k_String_from(k_str_from_c((const u8 *)message));
}

// Move a connected TCP descriptor out of the poller. Zero is the closed handle.
static K_UNUSED i64 k_net_stream_take(i64 id, k_String *pending, k_String *failure) {
    k_NetSock *s = k_net_lock(id);
    if (!s) {
        *failure = k_String_lit(K_STR("net.stream: connection is closed"));
        return 0;
    }
    int fd = s->fd;
    if (s->kind != K_NET_TCP || s->state != K_NET_OPEN || s->closing || fd < 0 ||
        s->ssl || s->receiving_message || s->out_at != s->out.len) {
        *failure = k_String_lit(K_STR("net.stream: expected an open plain TCP connection with no pending write or framed read"));
        pthread_mutex_unlock(&s->mu);
        return 0;
    }
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags < 0 || fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) < 0) {
        k_net_stream_error(failure, "net.stream", errno);
        pthread_mutex_unlock(&s->mu);
        return 0;
    }
#ifdef K_NET_EPOLL
#ifdef K_TASK_NETPOLL
    if (s->scheduler_read)
        epoll_ctl(k_net_tasks.poller, EPOLL_CTL_DEL, fd, NULL);
    if (!s->watch_pending)
#endif
        epoll_ctl(k_net.poller, EPOLL_CTL_DEL, fd, 0);
#else
    struct kevent events[2];
    EV_SET(&events[0], fd, EVFILT_READ, EV_DELETE, 0, 0, 0);
    EV_SET(&events[1], fd, EVFILT_WRITE, EV_DELETE, 0, 0, 0);
    kevent(k_net.poller, events, 2, 0, 0, 0);
#endif
    if (s->ahead.len > s->ahead_at) {
        *pending = k_String_take(&s->ahead);
        pending->len -= s->ahead_at;
        if (s->ahead_at)
            memmove(pending->ptr, pending->ptr + s->ahead_at, (size_t)pending->len);
    }
    s->fd = -1;
    k_net_free(s);
    pthread_mutex_unlock(&s->mu);
    return (i64)fd + 1;
}

static K_UNUSED void k_net_stream_close(i64 handle) {
    close((int)(handle - 1));
}

#ifdef K_TASK_NETPOLL
// Periodic scheduling points let producers and consumers make progress on
// a sustained stream without adding a yield to short request/reply traffic.
static void k_net_stream_turn(k_int bytes, bool reading) {
    if (bytes < 4096 || (k_cpus() > 1) != reading)
        return;
    static __thread size_t burst_bytes;
    burst_bytes += (size_t)bytes;
    size_t quantum = reading ? 64 * 1024 : 256 * 1024;
    if (burst_bytes >= quantum) {
        burst_bytes = 0;
        sched_yield();
    }
}
#endif

static K_UNUSED bool k_net_stream_send(i64 handle, k_str data, k_String *failure) {
    int fd = (int)(handle - 1);
#ifdef K_TASK_NETPOLL
    k_net_stream_turn(data.len, false);
#endif
    while (data.len > 0) {
        size_t count = (size_t)(data.len > INT_MAX ? INT_MAX : data.len);
        ssize_t n = k_net_send_fd(fd, data.ptr, count, false);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0) {
            k_net_stream_error(failure, "net.send", n < 0 ? errno : EIO);
            return false;
        }
        data.ptr += n;
        data.len -= n;
    }
    return true;
}

/* Transfer exactly the size obtained from this open descriptor. A file that
 * shrinks or a peer that closes produces an error after any bytes already sent. */
static K_UNUSED bool k_net_stream_send_file(i64 handle, k_str path, k_String *failure) {
    if (!path.len || memchr(path.ptr, 0, (size_t)path.len)) {
        k_net_stream_error(failure, "net.send_file", EINVAL);
        return false;
    }
    int file;
    char *name = (char *)k_alloc((size_t)path.len + 1);
    memcpy(name, path.ptr, (size_t)path.len);
    name[path.len] = 0;
    do { file = open(name, O_RDONLY | O_NONBLOCK | O_CLOEXEC); } while (file < 0 && errno == EINTR);
    int open_error = errno;
    free(name);
    if (file < 0) {
        k_net_stream_error(failure, "net.send_file", open_error);
        return false;
    }
    struct stat st;
    int err = 0;
    if (fstat(file, &st) < 0) err = errno;
    else if (!S_ISREG(st.st_mode) || st.st_size < 0) err = EINVAL;
    off_t left = err ? 0 : st.st_size;
#if defined(__linux__)
    int socket = (int)(handle - 1);
    while (left > 0) {
        size_t count = left > 0x7ffff000 ? 0x7ffff000 : (size_t)left;
        ssize_t sent = sendfile(socket, file, NULL, count);
        if (sent < 0 && errno == EINTR) continue;
        if (sent < 0 && (errno == EINVAL || errno == ENOSYS || errno == EOPNOTSUPP)) break;
        if (sent <= 0) { err = sent < 0 ? errno : EIO; break; }
        left -= sent;
    }
#endif
    if (!err && left) {
        u8 *buffer = (u8 *)k_alloc(64 * 1024);
        while (left > 0) {
            size_t count = left > 64 * 1024 ? 64 * 1024 : (size_t)left;
            ssize_t got = read(file, buffer, count);
            if (got < 0 && errno == EINTR) continue;
            if (got <= 0) { err = got < 0 ? errno : EIO; break; }
            if (!k_net_stream_send(handle, (k_str){buffer, (k_int)got}, failure)) {
                free(buffer);
                close(file);
                return false;
            }
            left -= got;
        }
        free(buffer);
    }
    close(file);
    if (err) k_net_stream_error(failure, "net.send_file", err);
    return err == 0;
}

static K_UNUSED bool k_net_stream_read(i64 handle, k_int count, k_String *out, k_String *pending, k_int *at, k_String *failure) {
    if (count < 0 || count > INT64_MAX - out->len) {
        *failure = k_String_lit(K_STR("net.read_exact: invalid byte count"));
        return false;
    }
    int fd = (int)(handle - 1);
#ifdef K_TASK_NETPOLL
    k_net_stream_turn(count, true);
#endif
    k_String_reserve(out, out->len + count);
    if (pending->len)
        count -= k_net_take_ahead(pending, at, out, count);
    while (count > 0) {
        size_t size = (size_t)(count > INT_MAX ? INT_MAX : count);
        ssize_t n = recv(fd, out->ptr + out->len, size, 0);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0) {
            if (n == 0)
                *failure = k_String_lit(K_STR("net.read_exact: connection ended before all bytes arrived"));
            else
                k_net_stream_error(failure, "net.read_exact", errno);
            return false;
        }
        out->len += n;
        count -= n;
    }
    return true;
}
#endif

// --- std:crypto (lang/std/crypto.k): hashes, HMAC, PBKDF2, base64, the system's randomness ---

#ifdef K_STD_CRYPTO
#if defined(_WIN32)
#include <windows.h>
#include <bcrypt.h>
#else
#include <fcntl.h>
#include <unistd.h>
#endif

static u32 k_rol32(u32 x, int n) {
    return (x << n) | (x >> (32 - n));
}

static u32 k_ror32(u32 x, int n) {
    return (x >> n) | (x << (32 - n));
}

// SHA-1 (the WebSocket handshake's; not for anything secret)
static void k_sha1(const u8 *p, size_t n, u8 out[20]) {
    u32 h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    u64 bits = (u64)n * 8;
    size_t total = ((n + 8) / 64 + 1) * 64;
    for (size_t off = 0; off < total; off += 64) {
        u8 blk[64];
        for (int i = 0; i < 64; i++) {
            size_t k = off + (size_t)i;
            blk[i] = k < n ? p[k] : k == n ? 0x80
                                           : 0;
        }
        if (off + 64 == total)
            for (int i = 0; i < 8; i++)
                blk[56 + i] = (u8)(bits >> (56 - 8 * i));
        u32 w[80];
        for (int i = 0; i < 16; i++)
            w[i] = (u32)blk[4 * i] << 24 | (u32)blk[4 * i + 1] << 16 | (u32)blk[4 * i + 2] << 8 | blk[4 * i + 3];
        for (int i = 16; i < 80; i++)
            w[i] = k_rol32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        u32 a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
        for (int i = 0; i < 80; i++) {
            u32 f, k;
            if (i < 20)
                f = (b & c) | (~b & d), k = 0x5A827999;
            else if (i < 40)
                f = b ^ c ^ d, k = 0x6ED9EBA1;
            else if (i < 60)
                f = (b & c) | (b & d) | (c & d), k = 0x8F1BBCDC;
            else
                f = b ^ c ^ d, k = 0xCA62C1D6;
            u32 t = k_rol32(a, 5) + f + e + k + w[i];
            e = d;
            d = c;
            c = k_rol32(b, 30);
            b = a;
            a = t;
        }
        h[0] += a, h[1] += b, h[2] += c, h[3] += d, h[4] += e;
    }
    for (int i = 0; i < 5; i++)
        for (int j = 0; j < 4; j++)
            out[4 * i + j] = (u8)(h[i] >> (24 - 8 * j));
}

static const u32 k_sha256_k[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

// the 64 rounds of one 64-byte block, portable C
static K_UNUSED void k_sha256_block_c(u32 h[8], const u8 *blk) {
    u32 w[64];
    for (int i = 0; i < 16; i++)
        w[i] = (u32)blk[4 * i] << 24 | (u32)blk[4 * i + 1] << 16 | (u32)blk[4 * i + 2] << 8 | blk[4 * i + 3];
    for (int i = 16; i < 64; i++) {
        u32 s0 = k_ror32(w[i - 15], 7) ^ k_ror32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        u32 s1 = k_ror32(w[i - 2], 17) ^ k_ror32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    u32 a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
        u32 t1 = hh + (k_ror32(e, 6) ^ k_ror32(e, 11) ^ k_ror32(e, 25)) + ((e & f) ^ (~e & g)) + k_sha256_k[i] + w[i];
        u32 t2 = (k_ror32(a, 2) ^ k_ror32(a, 13) ^ k_ror32(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
    }
    h[0] += a, h[1] += b, h[2] += c, h[3] += d, h[4] += e, h[5] += f, h[6] += g, h[7] += hh;
}

// (SHA-256 blocks: the processor's own instructions where it has them — SHA-NI on x86, the
// ARMv8 SHA2 extension on arm64 — asked once at run time; else the portable rounds)
#if defined(__GNUC__) && !defined(__TINYC__) && (defined(__x86_64__) || defined(__i386__)) && (defined(__clang__) || __GNUC__ >= 5)
#define K_SHA_X86 1
#include <immintrin.h>
#include <cpuid.h>

__attribute__((target("sha,sse4.1,ssse3"))) static K_UNUSED void k_sha256_blocks_ni(u32 h[8], const u8 *p, size_t blocks) {
    const __m128i mask = _mm_set_epi64x(0x0c0d0e0f08090a0bULL, 0x0405060700010203ULL);
    __m128i tmp = _mm_loadu_si128((const __m128i *)&h[0]);
    __m128i s1 = _mm_loadu_si128((const __m128i *)&h[4]);
    tmp = _mm_shuffle_epi32(tmp, 0xB1);
    s1 = _mm_shuffle_epi32(s1, 0x1B);
    __m128i s0 = _mm_alignr_epi8(tmp, s1, 8);
    s1 = _mm_blend_epi16(s1, tmp, 0xF0);
    while (blocks--) {
        __m128i abef = s0, cdgh = s1, w[16];
        for (int g = 0; g < 16; g++) {
            if (g < 4)
                w[g] = _mm_shuffle_epi8(_mm_loadu_si128((const __m128i *)(p + 16 * g)), mask);
            else
                w[g] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(w[g - 4], w[g - 3]), _mm_alignr_epi8(w[g - 1], w[g - 2], 4)), w[g - 1]);
            __m128i m = _mm_add_epi32(w[g], _mm_loadu_si128((const __m128i *)&k_sha256_k[4 * g]));
            s1 = _mm_sha256rnds2_epu32(s1, s0, m);
            s0 = _mm_sha256rnds2_epu32(s0, s1, _mm_shuffle_epi32(m, 0x0E));
        }
        s0 = _mm_add_epi32(s0, abef);
        s1 = _mm_add_epi32(s1, cdgh);
        p += 64;
    }
    tmp = _mm_shuffle_epi32(s0, 0x1B);
    s1 = _mm_shuffle_epi32(s1, 0xB1);
    s0 = _mm_blend_epi16(tmp, s1, 0xF0);
    s1 = _mm_alignr_epi8(s1, tmp, 8);
    _mm_storeu_si128((__m128i *)&h[0], s0);
    _mm_storeu_si128((__m128i *)&h[4], s1);
}

static K_UNUSED bool k_sha256_hw(void) {
    static int known; /* (0: not asked, 1: no, 2: yes — the same answer from any thread) */
    int k = __atomic_load_n(&known, __ATOMIC_RELAXED);
    if (!k) {
        unsigned a, b, c, d;
        bool ok = __get_cpuid(1, &a, &b, &c, &d) && (c & (1u << 19)) && (c & (1u << 9));
        ok = ok && __get_cpuid_count(7, 0, &a, &b, &c, &d) && (b & (1u << 29));
        k = ok ? 2 : 1;
        __atomic_store_n(&known, k, __ATOMIC_RELAXED);
    }
    return k == 2;
}
#elif defined(__GNUC__) && !defined(__TINYC__) && defined(__aarch64__) && (defined(__linux__) || defined(__ANDROID__) || defined(__APPLE__))
#define K_SHA_ARM 1
#include <arm_neon.h>
#if defined(__linux__) || defined(__ANDROID__)
#include <sys/auxv.h>
#endif
/* Older Clang headers (including NDK r25) hide these wrappers unless the
 * whole translation unit enables SHA2. Use the same builtins in the targeted
 * function, so the baseline program still runs on CPUs without SHA2. */
#if defined(__clang__) && defined(__LITTLE_ENDIAN__) && !defined(__ARM_FEATURE_SHA2)
#if __has_builtin(__builtin_neon_vsha256su0q_v)
#define K_SHA_ARM_CLANG_COMPAT 1
#define vsha256su0q_u32(a, b) ((uint32x4_t)__builtin_neon_vsha256su0q_v((int8x16_t)(a), (int8x16_t)(b), 50))
#define vsha256su1q_u32(a, b, c) ((uint32x4_t)__builtin_neon_vsha256su1q_v((int8x16_t)(a), (int8x16_t)(b), (int8x16_t)(c), 50))
#define vsha256hq_u32(a, b, c) ((uint32x4_t)__builtin_neon_vsha256hq_v((int8x16_t)(a), (int8x16_t)(b), (int8x16_t)(c), 50))
#define vsha256h2q_u32(a, b, c) ((uint32x4_t)__builtin_neon_vsha256h2q_v((int8x16_t)(a), (int8x16_t)(b), (int8x16_t)(c), 50))
#endif
#endif
#if defined(__clang__)
__attribute__((target("sha2")))
#else
__attribute__((target("+crypto")))
#endif
static K_UNUSED void
k_sha256_blocks_arm(u32 h[8], const u8 *p, size_t blocks) {
    uint32x4_t s0 = vld1q_u32(&h[0]), s1 = vld1q_u32(&h[4]);
    while (blocks--) {
        uint32x4_t abcd = s0, efgh = s1, w[16];
        for (int g = 0; g < 16; g++) {
            if (g < 4)
                w[g] = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(p + 16 * g)));
            else
                w[g] = vsha256su1q_u32(vsha256su0q_u32(w[g - 4], w[g - 3]), w[g - 2], w[g - 1]);
            uint32x4_t m = vaddq_u32(w[g], vld1q_u32(&k_sha256_k[4 * g]));
            uint32x4_t old = s0;
            s0 = vsha256hq_u32(s0, s1, m);
            s1 = vsha256h2q_u32(s1, old, m);
        }
        s0 = vaddq_u32(s0, abcd);
        s1 = vaddq_u32(s1, efgh);
        p += 64;
    }
    vst1q_u32(&h[0], s0);
    vst1q_u32(&h[4], s1);
}
#ifdef K_SHA_ARM_CLANG_COMPAT
#undef vsha256su0q_u32
#undef vsha256su1q_u32
#undef vsha256hq_u32
#undef vsha256h2q_u32
#undef K_SHA_ARM_CLANG_COMPAT
#endif

static K_UNUSED bool k_sha256_hw(void) {
#if defined(__APPLE__)
    return true;
#else
    static int known;
    int k = __atomic_load_n(&known, __ATOMIC_RELAXED);
    if (!k) {
        k = (getauxval(AT_HWCAP) & (1ul << 6)) ? 2 : 1; /* (HWCAP_SHA2) */
        __atomic_store_n(&known, k, __ATOMIC_RELAXED);
    }
    return k == 2;
#endif
}
#endif

// whole blocks in a row: the processor's instructions when it has them
static K_UNUSED void k_sha256_blocks(u32 h[8], const u8 *p, size_t blocks) {
#if defined(K_SHA_X86)
    if (k_sha256_hw()) {
        k_sha256_blocks_ni(h, p, blocks);
        return;
    }
#elif defined(K_SHA_ARM)
    if (k_sha256_hw()) {
        k_sha256_blocks_arm(h, p, blocks);
        return;
    }
#endif
    for (size_t i = 0; i < blocks; i++)
        k_sha256_block_c(h, p + 64 * i);
}

// SHA-256, of two parts one after the other (HMAC's inner and outer)
static void k_sha256_2(const u8 *p1, size_t n1, const u8 *p2, size_t n2, u8 out[32]) {
    u32 h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    size_t n = n1 + n2;
    u64 bits = (u64)n * 8;
    size_t total = ((n + 8) / 64 + 1) * 64;
    size_t whole = n1 / 64; /* (the first part's whole blocks: straight from it) */
    if (whole)
        k_sha256_blocks(h, p1, whole);
    for (size_t off = whole * 64; off < total; off += 64) {
        u8 blk[64];
        for (int i = 0; i < 64; i++) {
            size_t k = off + (size_t)i;
            blk[i] = k < n1 ? p1[k] : k < n ? p2[k - n1]
                                  : k == n  ? 0x80
                                            : 0;
        }
        if (off + 64 == total)
            for (int i = 0; i < 8; i++)
                blk[56 + i] = (u8)(bits >> (56 - 8 * i));
        k_sha256_blocks(h, blk, 1);
    }
    for (int i = 0; i < 8; i++)
        for (int j = 0; j < 4; j++)
            out[4 * i + j] = (u8)(h[i] >> (24 - 8 * j));
}

static void k_hmac_sha256_raw(const u8 *key, size_t kn, const u8 *msg, size_t mn, u8 out[32]) {
    u8 k[64] = {0}, ipad[64], opad[64], inner[32];
    if (kn > 64)
        k_sha256_2(key, kn, 0, 0, k);
    else if (kn)
        memcpy(k, key, kn);
    for (int i = 0; i < 64; i++) {
        ipad[i] = k[i] ^ 0x36;
        opad[i] = k[i] ^ 0x5c;
    }
    k_sha256_2(ipad, 64, msg, mn, inner);
    k_sha256_2(opad, 64, inner, 32, out);
}

// MD5 (legacy checksums; not for anything secret)
static void k_md5(const u8 *p, size_t n, u8 out[16]) {
    static const u32 K[64] = {
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501, 0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
        0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821, 0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a, 0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
        0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70, 0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1, 0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
        0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391};
    static const int R[64] = {7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
                              4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21};
    u32 h[4] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476};
    u64 bits = (u64)n * 8;
    size_t total = ((n + 8) / 64 + 1) * 64;
    for (size_t off = 0; off < total; off += 64) {
        u8 blk[64];
        for (int i = 0; i < 64; i++) {
            size_t k = off + (size_t)i;
            blk[i] = k < n ? p[k] : k == n ? 0x80
                                           : 0;
        }
        if (off + 64 == total)
            for (int i = 0; i < 8; i++)
                blk[56 + i] = (u8)(bits >> (8 * i));
        u32 m[16];
        for (int i = 0; i < 16; i++)
            m[i] = (u32)blk[4 * i] | (u32)blk[4 * i + 1] << 8 | (u32)blk[4 * i + 2] << 16 | (u32)blk[4 * i + 3] << 24;
        u32 a = h[0], b = h[1], c = h[2], d = h[3];
        for (int i = 0; i < 64; i++) {
            u32 f;
            int g;
            if (i < 16)
                f = (b & c) | (~b & d), g = i;
            else if (i < 32)
                f = (d & b) | (~d & c), g = (5 * i + 1) % 16;
            else if (i < 48)
                f = b ^ c ^ d, g = (3 * i + 5) % 16;
            else
                f = c ^ (b | ~d), g = (7 * i) % 16;
            u32 t = d;
            d = c;
            c = b;
            b = b + k_rol32(a + f + K[i] + m[g], R[i]);
            a = t;
        }
        h[0] += a, h[1] += b, h[2] += c, h[3] += d;
    }
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 4; j++)
            out[4 * i + j] = (u8)(h[i] >> (8 * j));
}

static k_String k_bytes_string(const u8 *p, size_t n) {
    return k_String_from((k_str){p, (k_int)n});
}

static K_UNUSED k_String k_crypto_sha1(k_str s) {
    u8 o[20];
    k_sha1(s.ptr, (size_t)s.len, o);
    return k_bytes_string(o, 20);
}

static K_UNUSED k_String k_crypto_sha256(k_str s) {
    u8 o[32];
    k_sha256_2(s.ptr, (size_t)s.len, 0, 0, o);
    return k_bytes_string(o, 32);
}

static K_UNUSED k_String k_crypto_md5(k_str s) {
    u8 o[16];
    k_md5(s.ptr, (size_t)s.len, o);
    return k_bytes_string(o, 16);
}

static K_UNUSED k_String k_crypto_hmac_sha256(k_str key, k_str msg) {
    u8 o[32];
    k_hmac_sha256_raw(key.ptr, (size_t)key.len, msg.ptr, (size_t)msg.len, o);
    return k_bytes_string(o, 32);
}

/* Public lengths, fixed work for equal-length authentication tags. */
static K_UNUSED bool k_crypto_equal(k_str a, k_str b) {
    if (a.len != b.len)
        return false;
    volatile u8 difference = 0;
    for (k_int i = 0; i < a.len; i++)
        difference |= a.ptr[i] ^ b.ptr[i];
    return difference == 0;
}

// PBKDF2 with HMAC-SHA-256 (password derivation)
static K_UNUSED k_String k_crypto_pbkdf2_sha256(k_str pass, k_str salt, k_int iters, k_int len) {
    k_String out = {0};
    if (len <= 0 || len > 1 << 20 || iters < 1)
        return out;
    u8 *buf = (u8 *)k_alloc((size_t)salt.len + 4);
    if (salt.len)
        memcpy(buf, salt.ptr, (size_t)salt.len);
    for (u32 blk = 1; out.len < len; blk++) {
        buf[salt.len] = (u8)(blk >> 24);
        buf[salt.len + 1] = (u8)(blk >> 16);
        buf[salt.len + 2] = (u8)(blk >> 8);
        buf[salt.len + 3] = (u8)blk;
        u8 u[32], t[32];
        k_hmac_sha256_raw(pass.ptr, (size_t)pass.len, buf, (size_t)salt.len + 4, u);
        memcpy(t, u, 32);
        for (k_int i = 1; i < iters; i++) {
            k_hmac_sha256_raw(pass.ptr, (size_t)pass.len, u, 32, u);
            for (int j = 0; j < 32; j++)
                t[j] ^= u[j];
        }
        k_int take = len - out.len < 32 ? len - out.len : 32;
        k_String_push(&out, (k_str){t, take});
    }
    free(buf);
    return out;
}

static K_UNUSED k_String k_crypto_hex(k_str s) {
    static const char d[] = "0123456789abcdef";
    k_String out = {0};
    for (k_int i = 0; i < s.len; i++) {
        u8 b[2] = {(u8)d[s.ptr[i] >> 4], (u8)d[s.ptr[i] & 15]};
        k_String_push(&out, (k_str){b, 2});
    }
    return out;
}

static K_UNUSED k_String k_crypto_base64(k_str s) {
    static const char t[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    k_String out = {0};
    if (s.len <= 0)
        return out;
    k_String_reserve(&out, (s.len + 2) / 3 * 4); /* (written in place: one allocation) */
    u8 *o = out.ptr;
    k_int i = 0;
    for (; i + 3 <= s.len; i += 3) {
        u32 v = (u32)s.ptr[i] << 16 | (u32)s.ptr[i + 1] << 8 | s.ptr[i + 2];
        o[0] = (u8)t[v >> 18];
        o[1] = (u8)t[(v >> 12) & 63];
        o[2] = (u8)t[(v >> 6) & 63];
        o[3] = (u8)t[v & 63];
        o += 4;
    }
    if (i < s.len) {
        u32 v = (u32)s.ptr[i] << 16 | (i + 1 < s.len ? (u32)s.ptr[i + 1] << 8 : 0);
        o[0] = (u8)t[v >> 18];
        o[1] = (u8)t[(v >> 12) & 63];
        o[2] = i + 1 < s.len ? (u8)t[(v >> 6) & 63] : (u8)'=';
        o[3] = '=';
        o += 4;
    }
    out.len = (k_int)(o - out.ptr);
    return out;
}

// (false: not base64)
static K_UNUSED bool k_crypto_unbase64(k_str s, k_String *out) {
    k_String r = {0};
    if (s.len > 0)
        k_String_reserve(&r, s.len / 4 * 3 + 3); /* (bytes written in place below) */
    u32 v = 0;
    int nb = 0, pad = 0;
    for (k_int i = 0; i < s.len; i++) {
        u8 c = s.ptr[i];
        int x;
        if (c >= 'A' && c <= 'Z')
            x = c - 'A';
        else if (c >= 'a' && c <= 'z')
            x = c - 'a' + 26;
        else if (c >= '0' && c <= '9')
            x = c - '0' + 52;
        else if (c == '+' || c == '-')
            x = 62;
        else if (c == '/' || c == '_')
            x = 63;
        else if (c == '=') {
            pad++;
            continue;
        } else if (c == '\n' || c == '\r' || c == ' ') {
            continue;
        } else {
            k_String_drop(&r);
            return false;
        }
        if (pad) {
            k_String_drop(&r);
            return false;
        }
        v = v << 6 | (u32)x;
        if (++nb == 4) {
            r.ptr[r.len] = (u8)(v >> 16);
            r.ptr[r.len + 1] = (u8)(v >> 8);
            r.ptr[r.len + 2] = (u8)v;
            r.len += 3;
            nb = 0;
            v = 0;
        }
    }
    if (nb == 1) {
        k_String_drop(&r);
        return false;
    }
    if (nb == 2) {
        u8 b = (u8)(v >> 4);
        k_String_push(&r, (k_str){&b, 1});
    } else if (nb == 3) {
        u8 b[2] = {(u8)(v >> 10), (u8)(v >> 2)};
        k_String_push(&r, (k_str){b, 2});
    }
    k_String_drop(out);
    *out = r;
    return true;
}

// n bytes from the system's randomness (keys, salts, a WebSocket's mask)
static K_UNUSED k_String k_crypto_random(k_int n) {
    k_String out = {0};
    if (n <= 0)
        return out;
    u8 *b = (u8 *)k_alloc((size_t)n);
    bool ok = false;
#if defined(_WIN32)
    ok = BCryptGenRandom(0, b, (ULONG)n, 0x00000002 /* BCRYPT_USE_SYSTEM_PREFERRED_RNG */) == 0;
#else
    int fd = open("/dev/urandom", O_RDONLY);
    if (fd >= 0) {
        k_int got = 0;
        while (got < n) {
            ssize_t r = read(fd, b + got, (size_t)(n - got));
            if (r <= 0)
                break;
            got += r;
        }
        ok = got == n;
        close(fd);
    }
#endif
    if (!ok)
        k_panic("crypto.random", "система не дала случайных байт");
    out = k_bytes_string(b, (size_t)n);
    free(b);
    return out;
}
#endif





/* Explicit C ABI adapters for the standard library's tagged results. */
#ifdef K_STD_OS
static K_UNUSED bool k_os_make_dir_result(k_str path, k_String *failure) {
    return k_result_status(k_os_make_dir(path), failure);
}

static K_UNUSED bool k_os_list_dir_result(k_str path, k_String *out, k_String *failure) {
    return k_result_status(k_os_list_dir(path, out), failure);
}

static K_UNUSED bool k_os_run_result(k_str args, k_String *out, k_String *errout, k_int *code, k_String *failure) {
    return k_result_status(k_os_run(args, out, errout, code), failure);
}
#endif

#if defined(K_STD_NET) && defined(K_THREADS) && !defined(_WIN32)
static K_UNUSED bool k_net_error_result(i64 id, k_String *failure) {
    return k_result_status(k_net_error(id), failure);
}
#endif



#ifdef K_RUNTIME_KONTUR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
/* Typed storage and OS primitives for runtime_task. Insert after native task
 * type/atomic/platform definitions. No scheduler algorithms are called here. */
#ifdef K_TASKS
static k_int kr_s_handle(const void *p) { return (k_int)(intptr_t)p; }
#define KR_S_PTR(T,v) ((T *)(intptr_t)(v))
static unsigned kr_s_give_turns;

static K_UNUSED k_int kr_s_worker_read(k_int worker, k_int field) {
    k_Worker *w=KR_S_PTR(k_Worker,worker);
    switch(field) {
    case 0:return K_RQ_LOAD(&w->rq_head);
    case 1:return w->rq_tail;
    case 2:return kr_s_handle(K_LOAD(w->next));
    case 3:return w->next_seq;
    case 4:return w->helper;
    case 5:return kr_s_handle(w->link);
    case 6:return K_LOAD(w->idle);
    case 7:
#ifdef K_TASK_NETPOLL
        return kr_s_handle(w->net_dispatch);
#else
        return 0;
#endif
    case 8:return w->idle;
    case 9:return K_LOAD(w->next_seq);
    case 10:return K_RQ_LOAD(&w->rq_tail);
    case 11:return K_LOAD_RELAXED(w->runs);
    case 13:
#ifdef K_TASK_NETPOLL
        return w->net_closed;
#else
        return 0;
#endif
    case 15:return w->nested;
    case 16:return w->seen;
    }
    k_panic("runtime_task","invalid worker field");return 0;
}
static K_UNUSED void kr_s_worker_write(k_int worker,k_int field,k_int value) {
    k_Worker *w=KR_S_PTR(k_Worker,worker);
    switch(field) {
    case 0:K_STORE_REL(w->idle,value!=0);return;
    case 1:K_STORE_REL(w->next_seq,(unsigned)value);return;
    case 2:K_RQ_STORE(&w->rq_tail,(unsigned)value);return;
    case 3:w->helper=value!=0;return;
    case 4:w->link=KR_S_PTR(k_Worker,value);return;
    case 5:K_STORE_RELAXED(w->runs,(unsigned)value);return;
    case 6:w->nested=value!=0;return;
    case 7:K_STORE(w->idle,value!=0);return;
    case 8:w->seen=(unsigned)value;return;
    }
    k_panic("runtime_task","invalid worker write");
}
static K_UNUSED k_int kr_s_global_read(k_int field) {
    switch(field) {
    case 0:return K_LOAD(k_tk.spinning);
    case 1:return K_LOAD(k_tk.nidle);
    case 2:return kr_s_handle(K_LOAD(k_tk.workers));
    case 3:return kr_s_handle(K_LOAD(k_tk.head));
    case 4:return K_LOAD(k_tk.parked);
    case 5:return K_LOAD(k_tk.live);
    case 6:return K_LOAD(k_tk.ending);
    case 7:return k_one_;
    case 8:return kr_s_handle(k_tk.workers);
    case 9:return K_LOAD(k_tk.threads);
    case 10:return k_tls()->locks;
    case 11:return K_PAR_IN;
    case 13:return kr_s_give_turns;
    }
    k_panic("runtime_task","invalid global field");return 0;
}
static K_UNUSED void kr_s_global_write(k_int field,k_int value) {
    switch(field) {
    case 7:k_one_=(int)value;return;
    case 8:k_give_n=(int)value;return;
    case 9:K_SET_HEAD(&k_tk.workers,KR_S_PTR(k_Worker,value));return;
    case 10:kr_s_give_turns=(unsigned)value;return;
    case 11:K_STORE(k_tk.ending,(int)value);return;
    }
    k_panic("runtime_task","invalid global write");
}
static K_UNUSED void kr_s_global_add(k_int field,k_int delta) {
    switch(field) {
    case 0:K_ADD(k_tk.nidle,(int)delta);return;
    case 1:K_ADD(k_tk.parked,(int)delta);return;
    case 2:K_ADD(k_tk.spinning,(int)delta);return;
    case 3:K_ADD(k_give_n,(int)delta);return;
    case 4:K_ADD(k_tk.live,(int)delta);return;
    }
    k_panic("runtime_task","invalid global add");
}
static K_UNUSED k_int kr_s_task_read(k_int task,k_int field) {
    k_Task *t=KR_S_PTR(k_Task,task);
    switch(field) {case 0:return kr_s_handle(t->next);case 1:return K_LOAD(t->state);case 2:return t->done;case 3:return t->stepped;case 4:return t->yielded;}
    k_panic("runtime_task","invalid task field");return 0;
}
static K_UNUSED void kr_s_task_write(k_int task,k_int field,k_int value) {
    k_Task *t=KR_S_PTR(k_Task,task);
    switch(field) {case 0:t->next=KR_S_PTR(k_Task,value);return;case 1:K_STORE_REL(t->state,(int)value);return;case 2:t->yielded=value!=0;return;}
    k_panic("runtime_task","invalid task write");
}
static K_UNUSED bool kr_s_task_cas(k_int task,k_int before,k_int after) {return k_cas(&KR_S_PTR(k_Task,task)->state,(int)before,(int)after);}
static K_UNUSED k_int kr_s_next_exchange(k_int worker,k_int task) {return kr_s_handle(k_xchg_task(&KR_S_PTR(k_Worker,worker)->next,KR_S_PTR(k_Task,task)));}
static K_UNUSED bool kr_s_next_cas(k_int worker,k_int before,k_int after) {return k_cas_task(&KR_S_PTR(k_Worker,worker)->next,KR_S_PTR(k_Task,before),KR_S_PTR(k_Task,after));}
static K_UNUSED k_int kr_s_ring_load(k_int worker,k_int index) {
    if((u64)index>=K_RUNQ)k_panic("runtime_task","invalid ring index");
    return kr_s_handle(K_RQ_LOAD(&KR_S_PTR(k_Worker,worker)->rq[index]));
}
static K_UNUSED void kr_s_ring_store(k_int worker,k_int index,k_int task) {
    if((u64)index>=K_RUNQ)k_panic("runtime_task","invalid ring index");
    K_RQ_STORE(&KR_S_PTR(k_Worker,worker)->rq[index],KR_S_PTR(k_Task,task));
}
static K_UNUSED bool kr_s_ring_cas_head(k_int worker,k_int before,k_int after) {return k_casu(&KR_S_PTR(k_Worker,worker)->rq_head,(unsigned)before,(unsigned)after);}
static K_UNUSED k_int kr_s_queue_read(k_int slot) {return kr_s_handle(*KR_S_PTR(k_Task *,slot));}
static K_UNUSED void kr_s_queue_store(k_int slot,k_int task) {*KR_S_PTR(k_Task *,slot)=KR_S_PTR(k_Task,task);}
static K_UNUSED void kr_s_queue_head_store(k_int slot,k_int task) {K_SET_HEAD(KR_S_PTR(k_Task *,slot),KR_S_PTR(k_Task,task));}
static K_UNUSED k_int kr_s_global_queue_slot(bool head) {return kr_s_handle(head?&k_tk.head:&k_tk.tail);}
static K_UNUSED k_int kr_s_native_task_array_at(k_int array,k_int index,k_int count) {
    if(index<0 || index>=count)k_panic("runtime_task","invalid native task array index");
    return kr_s_handle(KR_S_PTR(k_Task *,array)[index]);
}
static K_UNUSED void kr_s_global_lock(void) {pthread_mutex_lock(&k_tk.mu);}
static K_UNUSED void kr_s_global_unlock(void) {pthread_mutex_unlock(&k_tk.mu);}
static K_UNUSED void kr_s_done_broadcast(void) {pthread_cond_broadcast(&k_tk.done);}
static K_UNUSED bool kr_s_worker_trylock(k_int worker) {return pthread_mutex_trylock(&KR_S_PTR(k_Worker,worker)->mu)==0;}
static K_UNUSED void kr_s_worker_lock(k_int worker) {pthread_mutex_lock(&KR_S_PTR(k_Worker,worker)->mu);}
static K_UNUSED void kr_s_worker_unlock(k_int worker) {pthread_mutex_unlock(&KR_S_PTR(k_Worker,worker)->mu);}
static K_UNUSED void kr_s_worker_signal(k_int worker) {pthread_cond_signal(&KR_S_PTR(k_Worker,worker)->cv);}
static K_UNUSED k_int kr_s_cpus(void) {return k_cpus();}
static K_UNUSED void kr_s_pause(void) {k_pause();}
static K_UNUSED void kr_s_fence(void) {K_FENCE();}
static K_UNUSED k_int kr_s_current_worker(void) {return kr_s_handle((k_Worker *)K_WK);}
static K_UNUSED k_int kr_s_current_task(void) {return kr_s_handle((k_Task *)K_CUR);}
static K_UNUSED void kr_s_current_worker_set(k_int worker) {K_WK=KR_S_PTR(k_Worker,worker);}
static K_UNUSED void kr_s_leave(k_int task) {k_task_leave(KR_S_PTR(k_Task,task));}
static K_UNUSED k_int kr_s_worker_allocate_helper(void) {
    k_Worker *w=(k_Worker *)calloc(1,sizeof *w);
    if(!w)k_panic("task","нет памяти");
    pthread_mutex_init(&w->mu,0);pthread_cond_init(&w->cv,0);
    pthread_mutex_init(&w->wmu,0);pthread_cond_init(&w->wcv,0);
#if defined(_WIN32)
    w->ctx.fiber=IsThreadAFiber()?GetCurrentFiber():ConvertThreadToFiber(0);
#endif
#ifdef K_TSAN_FIBER
    w->tsan=__tsan_get_current_fiber();
#endif
    return kr_s_handle(w);
}
static K_UNUSED k_int kr_s_batch_read(k_int batch,k_int field) {
#ifdef K_TASK_NETPOLL
    k_NetDispatch *b=KR_S_PTR(k_NetDispatch,batch);
    switch(field) {case 0:return b->local;case 1:return kr_s_handle(b->next);}
#else
    (void)batch;(void)field;
#endif
    k_panic("runtime_task","invalid network batch field");return 0;
}
static K_UNUSED void kr_s_batch_write(k_int batch,k_int field,k_int value) {
#ifdef K_TASK_NETPOLL
    k_NetDispatch *b=KR_S_PTR(k_NetDispatch,batch);
    switch(field) {case 0:b->next=KR_S_PTR(k_Task,value);return;case 1:b->queued=value!=0;return;}
#else
    (void)batch;(void)field;(void)value;
#endif
    k_panic("runtime_task","invalid network batch write");
}
static K_UNUSED k_int kr_s_seen_read(k_int seen,k_int field) {
    k_Seen *s=KR_S_PTR(k_Seen,seen);
    switch(field) {case 0:return kr_s_handle(s->who);case 1:return s->seq;case 2:return s->at;}
    k_panic("runtime_task","invalid steal observation field");return 0;
}
static K_UNUSED void kr_s_seen_write(k_int seen,k_int worker,k_int sequence,k_int spin) {
    k_Seen *s=KR_S_PTR(k_Seen,seen);s->who=KR_S_PTR(k_Worker,worker);s->seq=(unsigned)sequence;s->at=(int)spin;
}
static K_UNUSED bool kr_s_seed_present(void) {const char *v=getenv("KONTUR_SEED");return v&&*v;}
static K_UNUSED u64 kr_s_seed_value(void) {return (u64)strtoull(getenv("KONTUR_SEED"),0,10);}
static K_UNUSED u64 kr_s_seed_read(void) {return k_one_rng;}
static K_UNUSED void kr_s_seed_write(u64 value) {k_one_rng=value;}
static K_UNUSED void kr_s_save_main_thread(void) {k_one_main=pthread_self();}
static K_UNUSED bool kr_s_is_main_thread(void) {return pthread_equal(pthread_self(),k_one_main);}
static K_UNUSED bool kr_s_execute_into(k_int worker,k_int job,k_int *after) {
 k_Task *next=0;bool entered=k_task_enter(KR_S_PTR(k_Worker,worker),KR_S_PTR(k_Task,job),&next);
 *after=kr_s_handle(next);return entered;
}
static K_UNUSED void kr_s_job_free(k_int task) {k_task_free(KR_S_PTR(k_Task,task));}
static K_UNUSED void kr_s_current_task_set(k_int task) {K_CUR=KR_S_PTR(k_Task,task);}
static K_UNUSED bool kr_s_worker_give_cas(k_int worker,k_int before,k_int after) {return k_cas(&KR_S_PTR(k_Worker,worker)->give,(int)before,(int)after);}
static K_UNUSED bool kr_s_global_cas(k_int field,k_int before,k_int after) {
    if(field==0)return k_cas(&k_tk.spinning,(int)before,(int)after);
    k_panic("runtime_task","invalid global compare exchange");return false;
}
static K_UNUSED k_int kr_s_mono_ns(void) {return k_mono_ns();}
static K_UNUSED void kr_s_nap(void) {k_nap();}
static K_UNUSED void kr_s_sleep_ns(k_int ns) {struct timespec ts={(time_t)(ns/1000000000),(long)(ns%1000000000)};nanosleep(&ts,0);}
static K_UNUSED void kr_s_worker_wait(k_int worker,k_int ns) {
    k_Worker *w=KR_S_PTR(k_Worker,worker);
    if(ns<0){pthread_cond_wait(&w->cv,&w->mu);return;}
    struct timespec at;clock_gettime(CLOCK_REALTIME,&at);
    at.tv_sec+=(time_t)(ns/1000000000);at.tv_nsec+=(long)(ns%1000000000);
    if(at.tv_nsec>=1000000000){at.tv_sec++;at.tv_nsec-=1000000000;}
    pthread_cond_timedwait(&w->cv,&w->mu,&at);
}
static K_UNUSED void kr_s_done_wait(void) {pthread_cond_wait(&k_tk.done,&k_tk.mu);}
static K_UNUSED void kr_s_deadlock(void) {k_panic("task","задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)");}
static K_UNUSED void kr_s_worker_os_init(k_int worker) {
    k_Worker *w=KR_S_PTR(k_Worker,worker);
#ifdef K_TASK_NETPOLL
    k_task_place_worker(w->creator_cpu);
#endif
    k_thread_name("k-task");k_thread_precise();k_crash_stack();
#if defined(_WIN32)
    w->ctx.fiber=ConvertThreadToFiber(0);
#endif
#ifdef K_TSAN_FIBER
    w->tsan=__tsan_get_current_fiber();
#endif
}
static K_UNUSED void kr_s_watch_os_init(void) {k_thread_name("k-watch");}
static K_UNUSED void kr_s_turn_reset(k_int worker) {
#ifdef K_TASK_NETPOLL
    k_Worker *w=KR_S_PTR(k_Worker,worker);w->net_accepted=K_ACCEPT_NONE;w->net_closed=false;
#else
    (void)worker;
#endif
}
#undef KR_S_PTR
#endif /* K_TASKS */

/* Spawn metadata and single OS thread/timer operations. Requires v2 adapter. */
#ifdef K_TASKS
#define KR_N_PTR(T,v) ((T *)(intptr_t)(v))
static K_UNUSED k_int kr_n_spawn_read(k_int field,k_int worker) {
    k_Worker *w=KR_N_PTR(k_Worker,worker);
    switch(field) {
    case 0:return k_tk.nworkers;
    case 1:return K_LOAD(k_tk.nworkers);
    case 2:return getenv("KONTUR_NOGIVE")!=NULL;
    case 3:
#ifdef K_TASK_NETPOLL
        return K_LOAD_RELAXED(k_net_runtime_active);
#else
        return 0;
#endif
    case 4:return w->last_wake;
    case 5:
#ifdef K_TASK_NETPOLL
        return w->net_accepted;
#else
        return 0;
#endif
    case 8:
#ifdef K_TASK_NETPOLL
        return k_current_cpu();
#else
        return 0;
#endif
    }
    k_panic("runtime_task","invalid spawn field");return 0;
}
static K_UNUSED void kr_n_spawn_write(k_int field,k_int worker,k_int value) {
    k_Worker *w=KR_N_PTR(k_Worker,worker);
    switch(field) {
    case 0:K_STORE(k_tk.nworkers,(int)value);return;
    case 1:w->last_wake=(unsigned)value;return;
    case 2:
#ifdef K_TASK_NETPOLL
        w->net_accepted=(k_AcceptHint)value;
#endif
        return;
    case 3:
#ifdef K_TASK_NETPOLL
        w->creator_cpu=(int)value;
#endif
        return;
    }
    k_panic("runtime_task","invalid spawn write");
}
static K_UNUSED k_int kr_n_allocate_worker(void) {
    k_Worker *w=calloc(1,sizeof *w);if(!w)k_panic("task","нет памяти");
    pthread_mutex_init(&w->mu,0);pthread_cond_init(&w->cv,0);return (k_int)(intptr_t)w;
}
static K_UNUSED void kr_n_launch_watch(void) {
    pthread_t th;pthread_attr_t attr;pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr,PTHREAD_CREATE_DETACHED);
    pthread_create(&th,&attr,k_watch,0);pthread_attr_destroy(&attr);
}
static K_UNUSED bool kr_n_launch_worker(k_int worker) {
    pthread_t th;pthread_attr_t attr;pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr,PTHREAD_CREATE_DETACHED);
    int result=pthread_create(&th,&attr,k_task_worker,KR_N_PTR(k_Worker,worker));
    pthread_attr_destroy(&attr);return result==0;
}
static K_UNUSED void kr_n_spawn_failure(void) {k_panic("task","поток для задач не запустился");}
static K_UNUSED k_int kr_n_net_read(k_int field) {
#ifdef K_TASK_NETPOLL
    switch(field) {case 0:return K_LOAD(k_net_tasks.deadline);case 1:return K_LOAD(k_net_tasks.accepted);}
#else
    (void)field;
#endif
    return 0;
}
static K_UNUSED void kr_n_net_write(k_int field,k_int value) {
#ifdef K_TASK_NETPOLL
    switch(field) {case 0:K_STORE(k_net_tasks.accepted,(int)value);return;case 1:K_STORE_REL(k_net_tasks.deadline,value);return;}
#else
    (void)field;(void)value;
#endif
}
static K_UNUSED void kr_n_net_lock(void) {
#ifdef K_TASK_NETPOLL
    pthread_mutex_lock(&k_net_tasks.timer_mu);
#endif
}
static K_UNUSED void kr_n_net_unlock(void) {
#ifdef K_TASK_NETPOLL
    pthread_mutex_unlock(&k_net_tasks.timer_mu);
#endif
}
static K_UNUSED bool kr_n_net_timer_arm(k_int ns) {
#ifdef K_TASK_NETPOLL
    struct itimerspec alarm={.it_value={(time_t)(ns/1000000000),(long)(ns%1000000000)}};
    return timerfd_settime(k_net_tasks.timer,0,&alarm,NULL)==0;
#else
    (void)ns;return true;
#endif
}
static K_UNUSED void kr_n_net_timer_failure(void) {k_panic("net","could not guard a TCP handoff");}
#undef KR_N_PTR
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

/* Shared-stack storage and machine memory operations; no selection policy. */
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
#ifdef K_TASKS
static K_UNUSED k_int kr_x_read(k_int collection,k_int object,k_int field) {
#if !defined(_WIN32)
    if(collection==0) {switch(field){case 0:return K_LOAD(k_tk.nstacks);case 1:return k_tk.nstacks;}}
    if(collection==1) {
        k_Stack *s=(k_Stack *)(intptr_t)object;
        switch(field) {case 0:return (k_int)(intptr_t)s->on;case 1:return (k_int)(intptr_t)s->left;case 2:return (k_int)(intptr_t)s->head;case 3:return (k_int)(intptr_t)s->tail;}
    }
    if(collection==2) {
        k_StackTask *t=k_stacked((k_Task *)(intptr_t)object);
        switch(field) {case 0:return (k_int)(intptr_t)t->st;case 1:return (k_int)(intptr_t)t->st_next;case 2:return t->saved_n;}
    }
#else
    (void)collection;(void)object;(void)field;
#endif
    k_panic("runtime_task","invalid shared stack read");return 0;
}
static K_UNUSED void kr_x_write(k_int collection,k_int object,k_int field,k_int value) {
#if !defined(_WIN32)
    if(collection==0 && field==0) {K_STORE(k_tk.nstacks,(int)value);return;}
    if(collection==1) {
        k_Stack *s=(k_Stack *)(intptr_t)object;k_Task *t=(k_Task *)(intptr_t)value;
        switch(field) {case 0:s->on=t;return;case 1:s->left=t;return;case 2:s->head=t;return;case 3:s->tail=t;return;}
    }
    if(collection==2 && field==1) {k_stacked((k_Task *)(intptr_t)object)->st_next=(k_Task *)(intptr_t)value;return;}
#else
    (void)collection;(void)object;(void)field;(void)value;
#endif
    k_panic("runtime_task","invalid shared stack write");
}
static K_UNUSED k_int kr_x_stack_at(k_int index) {
#if !defined(_WIN32)
    if((u64)index>=1024)k_panic("runtime_task","invalid shared stack index");
    return (k_int)(intptr_t)k_tk.stacks[index];
#else
    (void)index;return 0;
#endif
}
static K_UNUSED void kr_x_publish_stack(k_int index,k_int stack) {
#if !defined(_WIN32)
    if((u64)index>=1024)k_panic("runtime_task","invalid shared stack index");
    k_tk.stacks[index]=(k_Stack *)(intptr_t)stack;
#else
    (void)index;(void)stack;
#endif
}
static K_UNUSED k_int kr_x_allocate_stack(void) {
#if !defined(_WIN32)
    size_t page=(size_t)sysconf(_SC_PAGESIZE);
#ifdef MAP_NORESERVE
    int flags=MAP_PRIVATE|MAP_ANON|MAP_NORESERVE;
#else
    int flags=MAP_PRIVATE|MAP_ANON;
#endif
    u8 *p=(u8 *)mmap(0,K_TASK_STACK+page,PROT_READ|PROT_WRITE,flags,-1,0);
    k_Stack *s=(k_Stack *)calloc(1,sizeof *s);
    if(p==(u8 *)MAP_FAILED || !s)k_panic("task","нет памяти для стека задачи");
    mprotect(p,page,PROT_NONE);pthread_mutex_init(&s->mu,0);s->lo=p+page;s->top=p+page+K_TASK_STACK;
    return (k_int)(intptr_t)s;
#else
    k_panic("runtime_task","shared stacks unavailable");return 0;
#endif
}
static K_UNUSED k_int kr_x_next_turn(void) {
#ifdef __TINYC__
    pthread_mutex_lock(&k_atom_mu);unsigned i=k_tk.turn++;pthread_mutex_unlock(&k_atom_mu);return i;
#else
    return __atomic_fetch_add(&k_tk.turn,1,__ATOMIC_RELAXED);
#endif
}
static K_UNUSED void kr_x_lock(k_int stack) {
#if !defined(_WIN32)
    pthread_mutex_lock(&((k_Stack *)(intptr_t)stack)->mu);
#else
    (void)stack;
#endif
}
static K_UNUSED void kr_x_unlock(k_int stack) {
#if !defined(_WIN32)
    pthread_mutex_unlock(&((k_Stack *)(intptr_t)stack)->mu);
#else
    (void)stack;
#endif
}
static K_UNUSED void kr_x_save(k_int job) {
#if !defined(_WIN32)
    k_stack_save((k_Task *)(intptr_t)job);
#else
    (void)job;
#endif
}
static K_UNUSED void kr_x_load(k_int job) {
#if !defined(_WIN32)
    k_stack_load((k_Task *)(intptr_t)job);
#else
    (void)job;
#endif
}
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

/* Native timer storage, atomics, allocation and OS operations only. */
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
#ifdef K_TASKS
static K_UNUSED k_int kr_y_read(k_int collection,k_int object,k_int field) {
    if(collection==0) {switch(field) {case 0:return k_timers.n;case 1:return k_timers.cap;case 2:return k_timers.started;case 3:return k_timers.timed_wait;case 4:return k_timers.wake_at.tv_sec;case 5:return k_timers.wake_at.tv_nsec;}}
    if(collection==1) {k_Timer *t=(k_Timer *)(intptr_t)object;switch(field) {case 0:return t->at.tv_sec;case 1:return t->at.tv_nsec;case 2:return t->pos;case 3:return t->kind;case 4:return (k_int)(intptr_t)t->ch;case 5:return (k_int)(intptr_t)t->sleeper;}}
    k_panic("runtime_task","invalid timer storage read");return 0;
}
static K_UNUSED void kr_y_write(k_int collection,k_int object,k_int field,k_int value) {
    if(collection==0) {switch(field) {case 0:k_timers.n=(int)value;return;case 2:k_timers.started=value!=0;return;case 3:k_timers.timed_wait=value!=0;return;case 4:k_timers.wake_at.tv_sec=(time_t)value;return;case 5:k_timers.wake_at.tv_nsec=(long)value;return;}}
    if(collection==1) {k_Timer *t=(k_Timer *)(intptr_t)object;switch(field) {case 0:t->at.tv_sec=(time_t)value;return;case 1:t->at.tv_nsec=(long)value;return;case 2:t->pos=(int)value;return;case 3:t->kind=(k_TimerKind)value;return;case 4:t->ch=(k_Chan *)(intptr_t)value;return;case 5:t->sleeper=(k_Task *)(intptr_t)value;return;}}
    k_panic("runtime_task","invalid timer storage write");
}
static K_UNUSED k_int kr_y_heap_get(k_int index) {if((u64)index>=(u64)k_timers.cap)k_panic("runtime_task","invalid timer index");return (k_int)(intptr_t)k_timers.heap[index];}
static K_UNUSED void kr_y_heap_set(k_int index,k_int timer) {if((u64)index>=(u64)k_timers.cap)k_panic("runtime_task","invalid timer index");k_timers.heap[index]=(k_Timer *)(intptr_t)timer;}
static K_UNUSED bool kr_y_resize_heap(k_int capacity) {
    if(capacity<=0 || (u64)capacity>2147483647U || (u64)capacity>SIZE_MAX/sizeof(k_Timer *))return false;
    k_timers.heap=(k_Timer **)k_realloc(k_timers.heap,(size_t)capacity*sizeof(k_Timer *));k_timers.cap=(int)capacity;return true;
}
static K_UNUSED void kr_y_clock_init(void) {pthread_once(&k_timer_init_once,k_timer_init);}
static K_UNUSED void kr_y_now(k_int *seconds,k_int *nanoseconds) {struct timespec at;clock_gettime(k_timer_clock,&at);*seconds=at.tv_sec;*nanoseconds=at.tv_nsec;}
static K_UNUSED void kr_y_lock(void) {pthread_mutex_lock(&k_timers.mu);}
static K_UNUSED void kr_y_unlock(void) {pthread_mutex_unlock(&k_timers.mu);}
static K_UNUSED void kr_y_wait(bool timed) {if(timed)pthread_cond_timedwait(&k_timers.cv,&k_timers.mu,&k_timers.wake_at);else pthread_cond_wait(&k_timers.cv,&k_timers.mu);}
static K_UNUSED void kr_y_signal(void) {pthread_cond_signal(&k_timers.cv);}
static K_UNUSED bool kr_y_launch(void) {pthread_t th;pthread_attr_t attr;pthread_attr_init(&attr);pthread_attr_setdetachstate(&attr,PTHREAD_CREATE_DETACHED);int result=pthread_create(&th,&attr,k_timer_loop,0);pthread_attr_destroy(&attr);return result==0;}
static K_UNUSED void kr_y_os_init(void) {k_thread_name("k-timer");k_thread_precise();}
static K_UNUSED bool kr_y_slack_supported(void) {
#if defined(__linux__) && defined(PR_SET_TIMERSLACK)
    return true;
#else
    return false;
#endif
}
static K_UNUSED void kr_y_set_slack(k_int ns) {
#if defined(__linux__) && defined(PR_SET_TIMERSLACK)
    prctl(PR_SET_TIMERSLACK,(unsigned long)ns,0UL,0UL,0UL);
#else
    (void)ns;
#endif
}
static K_UNUSED void kr_y_threads_add(k_int count) {K_ADD(k_tk.threads,(int)count);}
static K_UNUSED void kr_y_pool_flush(void) {k_pool_flush();}
static K_UNUSED k_int kr_y_new_timer(void) {return (k_int)(intptr_t)k_alloc(sizeof(k_Timer));}
static K_UNUSED void kr_y_free_timer(k_int timer) {free((void *)(intptr_t)timer);}
static K_UNUSED k_int kr_y_wait_timer(k_int wait) {return (k_int)(intptr_t)&((k_Wait *)(intptr_t)wait)->timer;}
static K_UNUSED k_int kr_y_literal(k_int kind) {switch(kind) {case 0:return (k_int)(intptr_t)"group";case 1:return (k_int)(intptr_t)"after";case 2:return (k_int)(intptr_t)"time.sleep";}k_panic("runtime_task","invalid timer literal");return 0;}
static K_UNUSED void kr_y_error(k_int where,k_int code) {
    const char *text;
    switch(code) {case 0:text="недопустимое время ожидания";break;case 1:text="не запустить поток таймеров";break;case 2:text="ждать таймер внутри lock нельзя — выйдите из lock, потом ждите";break;case 3:text="слишком много таймеров";break;default:text="invalid timer error";}
    k_panic((const char *)(intptr_t)where,text);
}
static K_UNUSED k_int kr_y_channel_new(k_int where) {return (k_int)(intptr_t)k_chan_new(1,1,(const char *)(intptr_t)where);}
static K_UNUSED k_int kr_y_channel_ref(k_int channel) {return (k_int)(intptr_t)k_chan_ref((k_Chan *)(intptr_t)channel);}
static K_UNUSED bool kr_y_channel_unref(k_int channel) {return k_chan_unref((k_Chan *)(intptr_t)channel);}
static K_UNUSED void kr_y_channel_free(k_int channel) {k_chan_free((k_Chan *)(intptr_t)channel);}
static K_UNUSED void kr_y_channel_close(k_int channel) {k_chan_close((k_Chan *)(intptr_t)channel);}
static K_UNUSED void kr_y_channel_recv_bool(k_int channel,k_int where) {bool value;k_chan_recv((k_Chan *)(intptr_t)channel,&value,(const char *)(intptr_t)where);}
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

/* Task/frame storage and machine context/allocator boundaries only. */
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
#ifdef K_TASKS
static K_UNUSED k_int kr_l_read(k_int job,k_int field) {
    k_Task *t=(k_Task *)(intptr_t)job;k_StackTask *f=k_stacked(t);
    switch(field) {case 0:return (k_int)(intptr_t)t->temp;case 1:return f->started;case 2:return (k_int)(intptr_t)f->worker;case 6:return (k_int)(intptr_t)f->park;case 7:return f->park_cap;case 8:return t->blocks;case 9:return t->done;
#if !defined(_WIN32)
    case 3:return (k_int)(intptr_t)f->st;case 4:return (k_int)(intptr_t)f->saved;case 5:return f->saved_cap;
#endif
    }k_panic("runtime_task","invalid task lifecycle read");return 0;
}
static K_UNUSED void kr_l_write(k_int job,k_int field,k_int value) {
    k_Task *t=(k_Task *)(intptr_t)job;k_StackTask *f=k_stacked(t);
    switch(field) {case 0:t->temp=(k_TempBlock *)(intptr_t)value;return;case 1:f->started=value!=0;return;case 2:f->worker=(k_Worker *)(intptr_t)value;return;case 8:t->blocks=(u8)value;return;case 9:t->done=value!=0;return;
#if !defined(_WIN32)
    case 3:f->st=(k_Stack *)(intptr_t)value;return;
#endif
    }k_panic("runtime_task","invalid task lifecycle write");
}
static K_UNUSED k_int kr_l_temp_get(void) {return (k_int)(intptr_t)k_temp_head;}
static K_UNUSED void kr_l_temp_set(k_int value) {k_temp_head=(k_TempBlock *)(intptr_t)value;}
static K_UNUSED k_int kr_l_temp_trim(void) {return (k_int)(intptr_t)k_temp_trim_empty();}
static K_UNUSED void kr_l_temp_release(void) {k_temp_release();}
static K_UNUSED k_int kr_l_call_step(k_int job) {k_Task *t=(k_Task *)(intptr_t)job;return t->step((u8 *)t+K_STEP_HEAD);}
static K_UNUSED void kr_l_call_run(k_int job) {k_Task *t=(k_Task *)(intptr_t)job;t->run((u8 *)t+K_TASK_HEAD);}
static K_UNUSED void kr_l_context_make(k_int job) {
    k_Task *t=(k_Task *)(intptr_t)job;k_StackTask *f=k_stacked(t);
#if defined(_WIN32)
    k_ctx_make(&f->ctx,0,256*1024,k_task_main,t);
#else
    k_ctx_make(&f->ctx,f->st->lo,K_TASK_STACK,k_task_main,t);
#endif
#ifdef K_TSAN_FIBER
    f->tsan=__tsan_create_fiber(0);
#endif
}
static K_UNUSED void kr_l_context_enter(k_int worker,k_int job) {
    k_Worker *w=(k_Worker *)(intptr_t)worker;k_StackTask *f=k_stacked((k_Task *)(intptr_t)job);
#ifdef K_ASAN_FIBER
    void *fake=0;__sanitizer_start_switch_fiber(&fake,f->st->lo,K_TASK_STACK);
#endif
#ifdef K_TSAN_FIBER
    __tsan_switch_to_fiber(f->tsan,0);
#endif
    k_ctx_swap(&w->ctx,&f->ctx);
#ifdef K_ASAN_FIBER
    __sanitizer_finish_switch_fiber(fake,0,0);
#endif
}
static K_UNUSED void kr_l_stack_pointer(k_int job) {
#if !defined(_WIN32) && defined(K_CTX_ASM)
    k_StackTask *f=k_stacked((k_Task *)(intptr_t)job);f->sp=(u8 *)f->ctx.sp;
#else
    (void)job;
#endif
}
static K_UNUSED bool kr_l_is_windows(void) {
#if defined(_WIN32)
    return true;
#else
    return false;
#endif
}
static K_UNUSED void kr_l_pool_put(k_int memory,k_int size) {k_pool_put((void *)(intptr_t)memory,(size_t)size);}
static K_UNUSED void kr_l_destroy_fiber(k_int job) {
#ifdef K_TSAN_FIBER
    __tsan_destroy_fiber(k_stacked((k_Task *)(intptr_t)job)->tsan);
#else
    (void)job;
#endif
}
static K_UNUSED void kr_l_delete_windows_fiber(k_int job) {
#if defined(_WIN32)
    DeleteFiber(k_stacked((k_Task *)(intptr_t)job)->ctx.fiber);
#else
    (void)job;
#endif
}
static K_UNUSED k_int kr_l_allocate_frame(k_int size) {void *p=k_pool_get((size_t)size);memset(p,0,(size_t)size);return (k_int)(intptr_t)p;}
static K_UNUSED void kr_l_frame_error(void) {k_panic("task","слишком большой кадр задачи");}
static K_UNUSED k_int kr_l_frame_head(bool stepped) {return stepped?K_STEP_HEAD:K_TASK_HEAD;}
static K_UNUSED k_int kr_l_frame_job(k_int frame,bool stepped) {return (k_int)(intptr_t)((u8 *)(intptr_t)frame-(stepped?K_STEP_HEAD:K_TASK_HEAD));}
static K_UNUSED void kr_l_set_callback(k_int job,k_int callback,bool stepped) {k_Task *t=(k_Task *)(intptr_t)job;if(stepped){t->step=(int (*)(void *))(intptr_t)callback;t->stepped=true;}else t->run=(void (*)(void *))(intptr_t)callback;}
static K_UNUSED k_int kr_l_pool_step(void) {return K_POOL_STEP;}
static K_UNUSED k_int kr_l_pool_max(void) {return K_POOL_MAX;}
static K_UNUSED k_int kr_l_size_max(void) {return SIZE_MAX>INT64_MAX?INT64_MAX:(k_int)SIZE_MAX;}
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

/* Native CPU-mask marshaling and syscalls only; source chooses the mask. */
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
#ifdef K_TASKS
static K_UNUSED k_int kr_p_affinity_read(u64 *mask) {
#ifdef K_TASK_NETPOLL
    unsigned long native[16];long bytes=syscall(SYS_sched_getaffinity,0,sizeof native,native);
    if(bytes>0)for(size_t i=0;i<(size_t)bytes/sizeof *native;i++)mask[i]=native[i];return bytes;
#else
    (void)mask;return 0;
#endif
}
static K_UNUSED bool kr_p_affinity_set(u64 *mask,k_int bytes) {
#ifdef K_TASK_NETPOLL
    unsigned long native[16];if(bytes<=0 || (u64)bytes>sizeof native)return false;
    for(size_t i=0;i<(size_t)bytes/sizeof *native;i++)native[i]=(unsigned long)mask[i];
    return syscall(SYS_sched_setaffinity,0,(size_t)bytes,native)==0;
#else
    (void)mask;(void)bytes;return false;
#endif
}
static K_UNUSED k_int kr_p_word_bytes(void) {return sizeof(unsigned long);}
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif


#ifdef K_RUNTIME_KONTUR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
/* Native channel storage, atomics, copies and operating-system primitives.
 * All queue policy and retry loops live in the accompanying Kontur source. */
#ifdef K_TASKS
#include <limits.h>
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
#define KR_C_PTR(T, v) ((T *)(intptr_t)(v))
static k_int kr_c_handle(const void *p) { return (k_int)(intptr_t)p; }
static K_UNUSED k_int kr_c_timer_value(void) { static const bool yes=true; return kr_c_handle(&yes); }
static K_UNUSED u64 kr_c_channel_header_size(void) { return sizeof(k_Chan); }
static K_UNUSED u64 kr_c_sequence_size(void) { return sizeof(size_t); }
static K_UNUSED k_int kr_c_channel_allocate(u64 bytes) {
    k_Chan *c=(k_Chan *)k_alloc((size_t)bytes);
    memset(c,0,sizeof(*c));
    return kr_c_handle(c);
}
static K_UNUSED void kr_c_channel_initialize(k_int channel,u64 size,u64 stride,u64 capacity,u64 slots,u64 mask) {
    k_Chan *c=KR_C_PTR(k_Chan,channel);
    k_mu_init(&c->mu);c->size=(size_t)size;c->stride=(size_t)stride;
    c->cap=(size_t)capacity;c->slots=(size_t)slots;c->mask=(size_t)mask;c->refs=1;
}
static K_UNUSED void kr_c_sequence_initialize(k_int slot,u64 sequence) { K_RSEQ(KR_C_PTR(unsigned char,slot))=(size_t)sequence; }
static K_UNUSED k_int kr_c_ref_add(k_int channel,k_int delta) {
    k_Chan *c=KR_C_PTR(k_Chan,channel);
#ifdef __TINYC__
    k_mu_lock(&c->mu);int result=(c->refs+=(int)delta);k_mu_unlock(&c->mu);return result;
#else
    return __atomic_add_fetch(&c->refs,(int)delta,delta>0 ? __ATOMIC_RELAXED : __ATOMIC_ACQ_REL);
#endif
}
static K_UNUSED u64 kr_c_word_mask(void) { return (u64)SIZE_MAX; }
static K_UNUSED k_int kr_c_word_bits(void) { return sizeof(size_t) * CHAR_BIT; }
static K_UNUSED u64 kr_c_cursor(k_int channel, bool send) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    return send ? K_RLOAD(c->tail) : K_RLOAD(c->head);
}
static K_UNUSED bool kr_c_cas_cursor(k_int channel, bool send, u64 before, u64 after) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    return k_casz(send ? &c->tail : &c->head, (size_t)before, (size_t)after);
}
static K_UNUSED u64 kr_c_slots(k_int channel) { return KR_C_PTR(k_Chan, channel)->slots; }
static K_UNUSED u64 kr_c_capacity(k_int channel) { return KR_C_PTR(k_Chan, channel)->cap; }
static K_UNUSED u64 kr_c_mask(k_int channel) { return KR_C_PTR(k_Chan, channel)->mask; }
static K_UNUSED k_int kr_c_slot(k_int channel, u64 index) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    return kr_c_handle(c->data + (size_t)index * c->stride);
}
static K_UNUSED u64 kr_c_sequence(k_int slot) { return K_RLOAD(K_RSEQ(KR_C_PTR(unsigned char, slot))); }
static K_UNUSED void kr_c_publish(k_int slot, u64 sequence) {
    K_RSTORE(K_RSEQ(KR_C_PTR(unsigned char, slot)), (size_t)sequence);
}
static K_UNUSED void kr_c_copy_slot(k_int channel, k_int slot, k_int value, bool send) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    unsigned char *data = KR_C_PTR(unsigned char, slot) + sizeof(size_t);
    void *v = KR_C_PTR(void, value);
    k_chan_copy(send ? data : v, send ? v : data, c->size);
}
static K_UNUSED k_int kr_c_q_read(k_int queue, k_int field) {
    k_WaitQ *q = KR_C_PTR(k_WaitQ, queue);
    switch (field) {
    case 0: return kr_c_handle(q->head);
    case 1: return kr_c_handle(q->tail);
    case 2: return K_LOAD(q->n);
    case 3: return K_LOAD_RELAXED(q->n);
    }
    k_panic("runtime_task", "invalid channel queue field"); return 0;
}
static K_UNUSED void kr_c_q_write(k_int queue, k_int field, k_int value) {
    k_WaitQ *q = KR_C_PTR(k_WaitQ, queue);
    switch (field) {
    case 0: q->head = KR_C_PTR(k_Sel, value); return;
    case 1: q->tail = KR_C_PTR(k_Sel, value); return;
    case 2: K_STORE_REL(q->n, (int)value); return;
    }
    k_panic("runtime_task", "invalid channel queue write");
}
static K_UNUSED k_int kr_c_case_read(k_int node, k_int field) {
    k_Sel *s = KR_C_PTR(k_Sel, node);
    switch (field) {
    case 0: return kr_c_handle(s->next);
    case 1: return kr_c_handle(s->prev);
    case 2: return s->queued;
    case 3: return s->claim;
    case 4: return kr_c_handle(s->w);
    case 5: return kr_c_handle(s->task);
    case 6: return kr_c_handle(s->val);
    case 7: return s->ok;
    case 8: return s->hand;
    case 9: return s->send;
    case 10: return kr_c_handle(s->ch);
    }
    k_panic("runtime_task", "invalid channel case field"); return 0;
}
static K_UNUSED void kr_c_case_write(k_int node, k_int field, k_int value) {
    k_Sel *s = KR_C_PTR(k_Sel, node);
    switch (field) {
    case 0: s->next = KR_C_PTR(k_Sel, value); return;
    case 1: s->prev = KR_C_PTR(k_Sel, value); return;
    case 2: s->queued = value != 0; return;
    case 3: s->claim = (int)value; return;
    case 4: s->w = KR_C_PTR(k_Waiter, value); return;
    case 5: s->task = KR_C_PTR(k_Task, value); return;
    case 7: s->ok = value != 0; return;
    case 8: s->hand = value != 0; return;
    }
    k_panic("runtime_task", "invalid channel case write");
}
static K_UNUSED bool kr_c_claim(k_int waiter, k_int claim, bool competing) {
    k_Waiter *w = KR_C_PTR(k_Waiter, waiter);
    if (competing) return k_cas(&w->woke, 0, (int)claim);
    K_STORE_REL(w->woke, (int)claim); return true;
}
static K_UNUSED k_int kr_c_channel_read(k_int channel, k_int field) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    switch (field) {
    case 0: return kr_c_handle(&c->recvq);
    case 1: return kr_c_handle(&c->sendq);
    case 2: return K_LOAD(c->closed);
    }
    k_panic("runtime_task", "invalid channel field"); return 0;
}
static K_UNUSED k_int kr_c_channel_mutex(k_int channel) { return kr_c_handle(&KR_C_PTR(k_Chan, channel)->mu); }
static K_UNUSED void kr_c_channel_write(k_int channel, k_int field, k_int value) {
    k_Chan *c = KR_C_PTR(k_Chan, channel);
    if (field == 2) { K_STORE(c->closed, (int)value); return; }
    k_panic("runtime_task", "invalid channel write");
}
static K_UNUSED void kr_c_note_write(k_int target, k_int value) { *KR_C_PTR(int, target) = (int)value; }
static K_UNUSED void kr_c_wake_write(k_int target, k_int node) { *KR_C_PTR(k_Sel *, target) = KR_C_PTR(k_Sel, node); }
static K_UNUSED bool kr_c_futex_supported(void) {
#if defined(__linux__) && !defined(__TINYC__)
    return true;
#else
    return false;
#endif
}
static K_UNUSED k_int kr_c_mu_load(k_int mutex) {
#if defined(__linux__) && !defined(__TINYC__)
    return __atomic_load_n(&KR_C_PTR(k_Mu, mutex)->v, __ATOMIC_RELAXED);
#else
    (void)mutex; return 0;
#endif
}
static K_UNUSED bool kr_c_mu_cas(k_int mutex, k_int before, k_int after) {
#if defined(__linux__) && !defined(__TINYC__)
    int old = (int)before;
    return __atomic_compare_exchange_n(&KR_C_PTR(k_Mu, mutex)->v, &old,
        (int)after, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
#else
    (void)mutex; (void)before; (void)after; return false;
#endif
}
static K_UNUSED k_int kr_c_mu_add(k_int mutex, k_int delta, bool release) {
#if defined(__linux__) && !defined(__TINYC__)
    return __atomic_fetch_add(&KR_C_PTR(k_Mu, mutex)->v, (int)delta,
        release ? __ATOMIC_RELEASE : __ATOMIC_RELAXED);
#else
    (void)mutex; (void)delta; (void)release; return 0;
#endif
}
static K_UNUSED void kr_c_futex(k_int mutex, k_int expected, bool wake) {
#if defined(__linux__) && !defined(__TINYC__)
    syscall(SYS_futex, &KR_C_PTR(k_Mu, mutex)->v,
        wake ? FUTEX_WAKE_PRIVATE : FUTEX_WAIT_PRIVATE, (int)expected, 0, 0, 0);
#else
    (void)mutex; (void)expected; (void)wake;
#endif
}
static K_UNUSED bool kr_c_pthread_mutex(k_int mutex, k_int operation) {
#if !defined(__linux__) || defined(__TINYC__)
    pthread_mutex_t *m = KR_C_PTR(pthread_mutex_t, mutex);
    switch (operation) {
    case 0: return pthread_mutex_trylock(m) == 0;
    case 1: return pthread_mutex_lock(m) == 0;
    case 2: return pthread_mutex_unlock(m) == 0;
    }
#else
    (void)mutex; (void)operation;
#endif
    k_panic("runtime_task", "invalid pthread mutex operation"); return false;
}
static K_UNUSED void kr_c_fence(void) { K_FENCE(); }
static K_UNUSED void kr_c_copy_value(k_int channel, k_int target, k_int source) {
    k_chan_copy(KR_C_PTR(void, target), KR_C_PTR(void, source), KR_C_PTR(k_Chan, channel)->size);
}
static K_UNUSED k_int kr_c_thread_read(k_int waiter, k_int field) {
    k_ThreadWaiter *w = KR_C_PTR(k_ThreadWaiter, waiter);
    if (field == 0) return K_LOAD(w->sleeping);
    k_panic("runtime_task", "invalid thread waiter field"); return 0;
}
static K_UNUSED void kr_c_thread_write(k_int waiter, k_int field, k_int value) {
    k_ThreadWaiter *w = KR_C_PTR(k_ThreadWaiter, waiter);
    switch (field) {
    case 0: K_STORE(w->sig, (int)value); return;
    case 1: K_STORE_REL(w->done, (int)value); return;
    }
    k_panic("runtime_task", "invalid thread waiter write");
}
static K_UNUSED void kr_c_thread_event(k_int waiter, k_int operation) {
    k_Worker *w = KR_C_PTR(k_ThreadWaiter, waiter)->hw;
    switch (operation) {
    case 0: pthread_mutex_lock(&w->wmu); return;
    case 1: pthread_cond_signal(&w->wcv); return;
    case 2: pthread_mutex_unlock(&w->wmu); return;
    }
    k_panic("runtime_task", "invalid thread waiter event");
}
static K_UNUSED k_int kr_c_waiter_task(k_int waiter) { return kr_c_handle(KR_C_PTR(k_Waiter, waiter)->task); }
#undef KR_C_PTR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif /* K_TASKS */
/* Raw select-frame storage, atomics and allocation primitives. */
#ifdef K_TASKS
#define KR_Z(T, x) ((T *)(intptr_t)(x))
static k_int kr_z_handle(const void *p) { return (k_int)(intptr_t)p; }
static K_UNUSED k_int kr_z_case(k_int cases, k_int index) { return kr_z_handle(KR_Z(k_Sel,cases) + index); }
static K_UNUSED k_int kr_z_lock_get(k_int locks, k_int index) { return kr_z_handle(KR_Z(k_Chan *,locks)[index]); }
static K_UNUSED void kr_z_lock_set(k_int locks, k_int index, k_int channel) { KR_Z(k_Chan *,locks)[index] = KR_Z(k_Chan,channel); }
static K_UNUSED k_int kr_z_wait_read(k_int wait, k_int field) {
    k_Wait *w=KR_Z(k_Wait,wait);
    switch(field) {
    case 0:return w->w.phase; case 1:return kr_z_handle(w->many.locks);
    case 2:return w->many.nl; case 3:return w->many.woken_by; case 4:return w->many.start;
    }
    k_die("runtime select: invalid wait field"); return 0;
}
static K_UNUSED void kr_z_wait_write(k_int wait, k_int field, k_int value) {
    k_Wait *w=KR_Z(k_Wait,wait);
    switch(field) {
    case 0:w->w.phase=(u8)value;return; case 1:w->many.locks=KR_Z(k_Chan *,value);return;
    case 2:w->many.nl=(short)value;return; case 3:w->many.woken_by=(short)value;return;
    case 4:w->many.start=(unsigned)value;return;
    }
    k_die("runtime select: invalid wait write");
}
static K_UNUSED k_int kr_z_many_waiter(k_int wait) { return kr_z_handle(&KR_Z(k_Wait,wait)->many.waiter); }
static K_UNUSED k_int kr_z_waiter_read(k_int waiter) { return K_LOAD(KR_Z(k_Waiter,waiter)->woke); }
static K_UNUSED void kr_z_waiter_reset(k_int waiter,k_int task) { k_Waiter *w=KR_Z(k_Waiter,waiter);w->woke=0;w->task=KR_Z(k_Task,task); }
static K_UNUSED void kr_z_thread_reset(k_int waiter,k_int helper) { k_ThreadWaiter *w=KR_Z(k_ThreadWaiter,waiter);w->hw=KR_Z(k_Worker,helper);w->sleeping=w->sig=w->done=0; }
static K_UNUSED k_int kr_z_current(void) { return kr_z_handle(K_CUR); }
static K_UNUSED bool kr_z_stepped(k_int task) { return KR_Z(k_Task,task)->stepped; }
static K_UNUSED bool kr_z_locks_held(void) { return k_tls()->locks!=0; }
static K_UNUSED void kr_z_parking(k_int task) { K_STORE_REL(KR_Z(k_Task,task)->state,K_PARKING); }
static K_UNUSED void kr_z_thread_wait(k_int waiter,k_int where) { k_wait_thread(KR_Z(k_ThreadWaiter,waiter),KR_Z(char,where)); }
static K_UNUSED u32 kr_z_rotation(k_int rotation) {
    static unsigned fallback;
    unsigned *counter=rotation ? KR_Z(unsigned,rotation) : &fallback;
#ifdef __TINYC__
    pthread_mutex_lock(&k_atom_mu); unsigned ticket=(*counter)++; pthread_mutex_unlock(&k_atom_mu);return ticket;
#else
    return __atomic_fetch_add(counter,1u,__ATOMIC_RELAXED);
#endif
}
static K_UNUSED k_int kr_z_size(k_int kind) {
    switch(kind) { case 0:return sizeof(k_ThreadWaiter);case 1:return sizeof(k_Sel);case 2:return sizeof(k_Chan *); }
    k_die("runtime select: invalid storage kind");return 0;
}
static K_UNUSED k_int kr_z_channel_size(k_int channel) { return KR_Z(k_Chan,channel)->size; }
static K_UNUSED k_int kr_z_allocate(k_int bytes) { return kr_z_handle(k_alloc((size_t)bytes)); }
static K_UNUSED void kr_z_free(k_int storage) { free(KR_Z(void,storage)); }
static K_UNUSED k_int kr_z_pool_get(k_int bytes) { return kr_z_handle(k_pool_get((size_t)bytes)); }
static K_UNUSED void kr_z_pool_put(k_int storage,k_int bytes) { k_pool_put(KR_Z(void,storage),(size_t)bytes); }
static K_UNUSED k_int kr_z_park_space(k_int task,k_int bytes) { return kr_z_handle(k_task_park_space(k_stacked(KR_Z(k_Task,task)),(size_t)bytes)); }
static K_UNUSED void kr_z_case_copy(k_int target,k_int source,k_int value) { *KR_Z(k_Sel,target)=*KR_Z(k_Sel,source);KR_Z(k_Sel,target)->val=KR_Z(void,value); }
static K_UNUSED void kr_z_ch_lock(k_int channel,bool lock) { k_Chan *c=KR_Z(k_Chan,channel);if(lock){K_CH_LOCK(c);}else{K_CH_UNLOCK(c);} }
static K_UNUSED void kr_z_fail(k_int where,k_int reason) {
    static const char *messages[]={"канал не создан: chan[T](n)","send в закрытый канал","ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите","у канала места меньше нуля: chan[T](0) — без места (отдаёт из рук в руки), chan[T](n) — на n значений","слишком большой элемент канала","слишком большая ёмкость канала"};
    if(reason<0 || reason>5)k_die("runtime select: invalid panic reason");
    k_panic(where ? KR_Z(char,where) : "chan",messages[reason]);
}
static K_UNUSED k_int kr_z_select_stop(k_int cases,k_int count,k_int rotation,k_int where) { return k_select_stop(KR_Z(k_Sel,cases),(int)count,KR_Z(unsigned,rotation),KR_Z(char,where)); }
#undef KR_Z
#endif

#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif


#ifdef K_RUNTIME_KONTUR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
#ifdef K_TASKS
#if defined(__GNUC__)
#pragma GCC visibility push(hidden)
#endif
#define KR_G_PTR(T,h) ((T *)(intptr_t)(h))
#define KR_G_HANDLE(p) ((k_int)(intptr_t)(p))
static K_UNUSED k_int kr_g_current(void) { return KR_G_HANDLE(k_task_now()); }
static K_UNUSED bool kr_g_threaded(void) {
#ifdef K_THREADS
    return true;
#else
    return false;
#endif
}
static K_UNUSED bool kr_g_stepped(k_int job) {
#ifdef K_THREADS
    return KR_G_PTR(k_Task,job)->stepped;
#else
    (void)job; return false;
#endif
}
static K_UNUSED k_int kr_g_stacked(k_int job) {
#ifdef K_THREADS
    return KR_G_HANDLE(k_stacked(KR_G_PTR(k_Task,job)));
#else
    return job;
#endif
}
static K_UNUSED k_int kr_g_task_read(k_int owner,k_int field) {
    k_StackTask *t=KR_G_PTR(k_StackTask,owner);
    switch(field) { case 0:return KR_G_HANDLE(t->group); case 1:return t->firm; }
    k_die("invalid group task metadata"); return 0;
}
static K_UNUSED void kr_g_task_write(k_int owner,k_int field,k_int value) {
    k_StackTask *t=KR_G_PTR(k_StackTask,owner);
    switch(field) { case 0:t->group=KR_G_PTR(k_Group,value);return; case 1:t->firm=(int)value;return; }
    k_die("invalid group task metadata write");
}
static K_UNUSED k_int kr_g_read(k_int group,k_int field) {
    k_Group *g=KR_G_PTR(k_Group,group);
    switch(field) {
    case 0:return KR_G_HANDLE(g->up);
    case 1:return KR_G_HANDLE(g->done);
    case 2:return KR_G_HANDLE(g->timer);
    case 3:return g->refs;
    case 4:
#ifdef K_THREADS
        return K_LOAD(g->stop);
#else
        return g->stop;
#endif
    }
    k_die("invalid group metadata"); return 0;
}
static K_UNUSED void kr_g_write(k_int group,k_int field,k_int value) {
    k_Group *g=KR_G_PTR(k_Group,group);
    switch(field) {
    case 0:g->up=KR_G_PTR(k_Group,value);return;
    case 1:g->done=KR_G_PTR(k_Chan,value);return;
    case 2:g->timer=(void *)(intptr_t)value;return;
    case 3:g->refs=(int)value;return;
    }
    k_die("invalid group metadata write");
}
static K_UNUSED k_int kr_g_ref_add(k_int group,k_int delta) { return k_group_add(&KR_G_PTR(k_Group,group)->refs,(int)delta); }
static K_UNUSED bool kr_g_stop_claim(k_int group) {
    k_Group *g=KR_G_PTR(k_Group,group);
#ifdef K_THREADS
    return k_cas(&g->stop,0,1);
#else
    int before=g->stop; g->stop=1; return before==0;
#endif
}
static K_UNUSED f64 kr_g_deadline(k_int group) { return KR_G_PTR(k_Group,group)->deadline; }
static K_UNUSED void kr_g_deadline_write(k_int group,f64 value) { KR_G_PTR(k_Group,group)->deadline=value; }
static K_UNUSED f64 kr_g_now(void) { return k_group_now(); }
static K_UNUSED k_int kr_g_alloc(void) { return KR_G_HANDLE(calloc(1,sizeof(k_Group))); }
static K_UNUSED void kr_g_free(k_int group) { free(KR_G_PTR(k_Group,group)); }
static K_UNUSED void kr_g_fail_memory(void) { k_die("нет памяти"); }
static K_UNUSED void kr_g_fail_select(void) { k_die("invalid group select case count"); }
static K_UNUSED k_int kr_g_channel_new(void) { return KR_G_HANDLE(k_chan_new(1,1,"group")); }
static K_UNUSED bool kr_g_channel_closed(k_int channel) {
    k_Chan *c=KR_G_PTR(k_Chan,channel);
#ifdef K_THREADS
    return K_LOAD(c->closed);
#else
    return c->closed;
#endif
}
static K_UNUSED void kr_g_channel_close(k_int channel) { k_chan_close(KR_G_PTR(k_Chan,channel)); }
static K_UNUSED bool kr_g_channel_unref(k_int channel) { return k_chan_unref(KR_G_PTR(k_Chan,channel)); }
static K_UNUSED void kr_g_channel_free(k_int channel) { k_chan_free(KR_G_PTR(k_Chan,channel)); }
static K_UNUSED k_int kr_g_timer(f64 seconds,k_int channel) { return KR_G_HANDLE(k_deadline(seconds,KR_G_PTR(k_Chan,channel))); }
static K_UNUSED void kr_g_timer_cancel(k_int timer) { k_deadline_cancel((void *)(intptr_t)timer); }
static K_UNUSED k_int kr_g_select_alloc(k_int count) { return KR_G_HANDLE(k_alloc(sizeof(k_Sel)*(size_t)count)); }
static K_UNUSED void kr_g_select_free(k_int cases) { free(KR_G_PTR(k_Sel,cases)); }
static K_UNUSED void kr_g_select_copy(k_int destination,k_int source,k_int count) { memcpy(KR_G_PTR(k_Sel,destination),KR_G_PTR(k_Sel,source),sizeof(k_Sel)*(size_t)count); }
static K_UNUSED void kr_g_select_case(k_int cases,k_int index,k_int channel,k_int junk) { k_Sel *s=&KR_G_PTR(k_Sel,cases)[index]; memset(s,0,sizeof(*s)); s->ch=KR_G_PTR(k_Chan,channel); s->val=(void *)(intptr_t)junk; }
static K_UNUSED void kr_g_select_result(k_int destination,k_int source,k_int index) {
    k_Sel *to=&KR_G_PTR(k_Sel,destination)[index],*from=&KR_G_PTR(k_Sel,source)[index]; to->ok=from->ok;
#ifdef K_THREADS
    to->hand=from->hand;
#endif
}
static K_UNUSED k_int kr_g_select_wait(k_int cases,k_int count,k_int rotation,k_int location) { return k_select_(KR_G_PTR(k_Sel,cases),(int)count,false,KR_G_PTR(unsigned,rotation),(const char *)(intptr_t)location); }
static K_UNUSED bool kr_g_channel_receive(k_int channel,k_int output,k_int location) { return k_chan_recv(KR_G_PTR(k_Chan,channel),(void *)(intptr_t)output,(const char *)(intptr_t)location); }
#undef KR_G_HANDLE
#undef KR_G_PTR
#if defined(__GNUC__)
#pragma GCC visibility pop
#endif
#endif

#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif


#ifdef K_RUNTIME_KONTUR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
/* Raw native storage and OS operations for thread-side scheduler waits. */
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility push(hidden)
#endif
#if defined(K_THREADS) && defined(K_TASKS)
static K_UNUSED k_int kr_w_read(k_int waiter,k_int field) {
    k_ThreadWaiter *w=(k_ThreadWaiter *)(intptr_t)waiter;
    switch(field) {
    case 0:return K_LOAD(w->sig);
    case 1:return K_LOAD(w->done);
    case 2:return (k_int)(intptr_t)w->hw;
    }
    k_panic("runtime_wait","invalid waiter read");return 0;
}
static K_UNUSED void kr_w_write(k_int waiter,k_int field,k_int value) {
    k_ThreadWaiter *w=(k_ThreadWaiter *)(intptr_t)waiter;
    if(field==0) {K_STORE(w->sleeping,(int)value);return;}
    k_panic("runtime_wait","invalid waiter write");
}
static K_UNUSED bool kr_w_worker_read(k_int worker,k_int field) {
#ifdef K_TASK_NETPOLL
    k_Worker *w=(k_Worker *)(intptr_t)worker;
    switch(field) {case 0:return w->net_driving;case 1:return w->net_handoff;}
    k_panic("runtime_wait","invalid worker read");
#else
    (void)worker;(void)field;
#endif
    return false;
}
static K_UNUSED void kr_w_worker_write(k_int worker,k_int field,bool value) {
#ifdef K_TASK_NETPOLL
    k_Worker *w=(k_Worker *)(intptr_t)worker;
    switch(field) {case 0:w->net_driving=value;return;case 1:w->net_handoff=value;return;}
    k_panic("runtime_wait","invalid worker write");
#else
    (void)worker;(void)field;(void)value;
#endif
}
static K_UNUSED k_int kr_w_blocked(void) {return K_LOAD(k_tk.blocked);}
static K_UNUSED void kr_w_blocked_add(k_int delta) {K_ADD(k_tk.blocked,(int)delta);}
static K_UNUSED void kr_w_lock(k_int worker) {pthread_mutex_lock(&((k_Worker *)(intptr_t)worker)->wmu);}
static K_UNUSED void kr_w_unlock(k_int worker) {pthread_mutex_unlock(&((k_Worker *)(intptr_t)worker)->wmu);}
static K_UNUSED bool kr_w_timed_wait(k_int worker,k_int nanoseconds) {
    if(nanoseconds<0 || nanoseconds>=1000000000)
        k_panic("runtime_wait","invalid condition timeout");
    k_Worker *w=(k_Worker *)(intptr_t)worker;
    struct timespec at;
    clock_gettime(CLOCK_REALTIME,&at);
    at.tv_nsec+=(long)nanoseconds;
    if(at.tv_nsec>=1000000000) {at.tv_sec++;at.tv_nsec-=1000000000;}
    return pthread_cond_timedwait(&w->wcv,&w->wmu,&at)==0;
}
static K_UNUSED void kr_w_panic(k_int where,bool initial) {
    k_panic((const char *)(intptr_t)where,initial
        ? "ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда"
        : "ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда");
}
#endif
#if defined(__GNUC__) && !defined(_WIN32)
#pragma GCC visibility pop
#endif

#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif


#ifdef K_RUNTIME_MUTEX_KONTUR
#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility push(hidden)
#endif
#if defined(__GNUC__)
#pragma GCC visibility push(hidden)
#endif
#define KR_M_PTR(T,h) ((T *)(intptr_t)(h))
#define KR_M_HANDLE(p) ((k_int)(intptr_t)(p))
static K_UNUSED bool kr_m_mu_futex_supported(void) {
#if defined(K_THREADS) && defined(__linux__) && !defined(__TINYC__)
    return true;
#else
    return false;
#endif
}
static K_UNUSED k_int kr_m_mu_load(k_int mutex) {
#if defined(K_THREADS) && defined(__linux__) && !defined(__TINYC__)
    return __atomic_load_n(&KR_M_PTR(k_Mu,mutex)->v,__ATOMIC_RELAXED);
#else
    (void)mutex; return 0;
#endif
}
static K_UNUSED bool kr_m_mu_cas(k_int mutex,k_int before,k_int after) {
#if defined(K_THREADS) && defined(__linux__) && !defined(__TINYC__)
    int old=(int)before;
    return __atomic_compare_exchange_n(&KR_M_PTR(k_Mu,mutex)->v,&old,(int)after,false,__ATOMIC_ACQUIRE,__ATOMIC_RELAXED);
#else
    (void)mutex; (void)before; (void)after; return false;
#endif
}
static K_UNUSED k_int kr_m_mu_add(k_int mutex,k_int delta,bool release) {
#if defined(K_THREADS) && defined(__linux__) && !defined(__TINYC__)
    return __atomic_fetch_add(&KR_M_PTR(k_Mu,mutex)->v,(int)delta,release?__ATOMIC_RELEASE:__ATOMIC_RELAXED);
#else
    (void)mutex; (void)delta; (void)release; return 0;
#endif
}
static K_UNUSED void kr_m_mu_futex(k_int mutex,k_int expected,bool wake) {
#if defined(K_THREADS) && defined(__linux__) && !defined(__TINYC__)
    syscall(SYS_futex,&KR_M_PTR(k_Mu,mutex)->v,wake?FUTEX_WAKE_PRIVATE:FUTEX_WAIT_PRIVATE,(int)expected,0,0,0);
#else
    (void)mutex; (void)expected; (void)wake;
#endif
}
static K_UNUSED bool kr_m_mu_pthread(k_int mutex,k_int operation) {
#if defined(K_THREADS) && (!defined(__linux__) || defined(__TINYC__))
    pthread_mutex_t *m=KR_M_PTR(pthread_mutex_t,mutex);
    switch(operation) {case 0:return pthread_mutex_trylock(m)==0; case 1:return pthread_mutex_lock(m)==0;case 2:return pthread_mutex_unlock(m)==0;}
#else
    (void)mutex; (void)operation;
#endif
    return false;
}
static K_UNUSED k_int kr_m_mu_cpus(void) {
#ifdef K_THREADS
    return k_cpus();
#else
    return 1;
#endif
}
static K_UNUSED void kr_m_mu_pause(void) {
#ifdef K_THREADS
    k_pause();
#endif
}
static K_UNUSED bool kr_m_threaded(void) {
#ifdef K_THREADS
    return true;
#else
    return false;
#endif
}
static K_UNUSED k_int kr_m_current(void) {
#ifdef K_TASKS
#ifdef K_THREADS
    return KR_M_HANDLE(k_tls()->cur);
#else
    return KR_M_HANDLE(k_tk.cur);
#endif
#else
    return 0;
#endif
}
static K_UNUSED k_int kr_m_tls(void) {
#ifdef K_THREADS
    return KR_M_HANDLE(k_tls());
#else
    return 0;
#endif
}
static K_UNUSED void kr_m_init(k_int lock) {
#ifdef K_THREADS
    k_mu_init(&KR_M_PTR(k_Lock,lock)->mu);
#else
    (void)lock;
#endif
}
static K_UNUSED void kr_m_initial(k_int lock,k_int references,k_int owner) { k_Lock *l=KR_M_PTR(k_Lock,lock); l->refs=(int)references; l->owner=(void *)(intptr_t)owner; }
static K_UNUSED k_int kr_m_refs_add(k_int lock,k_int delta,bool release) {
    k_Lock *l=KR_M_PTR(k_Lock,lock);
#if defined(K_THREADS) && defined(__TINYC__)
    (void)release;
    pthread_mutex_lock(&k_atom_mu); int refs=l->refs+=(int)delta; pthread_mutex_unlock(&k_atom_mu); return refs;
#elif defined(K_THREADS)
    return __atomic_add_fetch(&l->refs,(int)delta,release?__ATOMIC_ACQ_REL:__ATOMIC_SEQ_CST);
#else
    (void)release; return l->refs+=(int)delta;
#endif
}
static K_UNUSED k_int kr_m_owner(k_int lock) {
    k_Lock *l=KR_M_PTR(k_Lock,lock);
#if defined(K_THREADS) && defined(__TINYC__)
    return KR_M_HANDLE(*(void *volatile *)&l->owner);
#elif defined(K_THREADS)
    return KR_M_HANDLE(__atomic_load_n(&l->owner,__ATOMIC_RELAXED));
#else
    return KR_M_HANDLE(l->owner);
#endif
}
static K_UNUSED void kr_m_owner_write(k_int lock,k_int value) {
    k_Lock *l=KR_M_PTR(k_Lock,lock);
#if defined(K_THREADS) && !defined(__TINYC__)
    __atomic_store_n(&l->owner,(void *)(intptr_t)value,__ATOMIC_RELAXED);
#else
    l->owner=(void *)(intptr_t)value;
#endif
}
static K_UNUSED void kr_m_acquire(k_int lock) {
#ifdef K_THREADS
    k_mu_lock(&KR_M_PTR(k_Lock,lock)->mu);
#else
    (void)lock;
#endif
}
static K_UNUSED void kr_m_release(k_int lock) {
#ifdef K_THREADS
    k_mu_unlock(&KR_M_PTR(k_Lock,lock)->mu);
#else
    (void)lock;
#endif
}
static K_UNUSED void kr_m_destroy(k_int lock) {
#ifdef K_THREADS
    k_mu_destroy(&KR_M_PTR(k_Lock,lock)->mu);
#else
    (void)lock;
#endif
}
static K_UNUSED void kr_m_locks_add(k_int delta) {
#ifdef K_TASKS
#ifdef K_THREADS
    k_tls()->locks+=(int)delta;
#else
    k_locks+=(int)delta;
#endif
#else
    (void)delta;
#endif
}
static K_UNUSED void kr_m_recursive(k_int location) { k_panic((const char *)(intptr_t)location,"lock внутри lock того же mutex: он ждал бы сам себя"); }
static K_UNUSED k_int kr_m_rw_init(k_int lock) {
#ifdef K_THREADS
    pthread_rwlockattr_t attr;
    if(pthread_rwlockattr_init(&attr)) return 1;
#if defined(__GLIBC__) && defined(__USE_UNIX98) && !defined(__TINYC__)
    pthread_rwlockattr_setkind_np(&attr,PTHREAD_RWLOCK_PREFER_WRITER_NONRECURSIVE_NP);
#endif
    int rc=pthread_rwlock_init(KR_M_PTR(k_RW,lock),&attr);
    pthread_rwlockattr_destroy(&attr);
    return rc?2:0;
#else
    (void)lock; return 0;
#endif
}
static K_UNUSED void kr_m_rw_fail(k_int operation,k_int location) { k_panic(location?(const char *)(intptr_t)location:"mutex",operation==1?"не удалось создать параметры блокировки":operation==2?"не удалось создать блокировку":"не удалось захватить блокировку"); }
static K_UNUSED bool kr_m_rw_acquire(k_int lock,bool read) {
#ifdef K_THREADS
    return (read?pthread_rwlock_rdlock(KR_M_PTR(k_RW,lock)):pthread_rwlock_wrlock(KR_M_PTR(k_RW,lock)))==0;
#else
    (void)lock; (void)read; return true;
#endif
}
static K_UNUSED void kr_m_rw_release(k_int lock) {
#ifdef K_THREADS
    pthread_rwlock_unlock(KR_M_PTR(k_RW,lock));
#else
    (void)lock;
#endif
}
static K_UNUSED void kr_m_rw_destroy(k_int lock) {
#ifdef K_THREADS
    pthread_rwlock_destroy(KR_M_PTR(k_RW,lock));
#else
    (void)lock;
#endif
}
static K_UNUSED k_int kr_m_guard_head(void) {
#ifdef K_THREADS
    return KR_M_HANDLE(k_tls()->guards);
#else
    return 0;
#endif
}
static K_UNUSED void kr_m_guard_head_write(k_int guard) {
#ifdef K_THREADS
    k_tls()->guards=KR_M_PTR(k_RWGuard,guard);
#else
    (void)guard;
#endif
}
static K_UNUSED k_int kr_m_guard_read(k_int guard,k_int field) {
#ifdef K_THREADS
    k_RWGuard *g=KR_M_PTR(k_RWGuard,guard); return field==0?KR_M_HANDLE(g->rw):KR_M_HANDLE(g->outer);
#else
    (void)guard; (void)field; return 0;
#endif
}
static K_UNUSED void kr_m_guard_write(k_int guard,k_int field,k_int value) {
#ifdef K_THREADS
    k_RWGuard *g=KR_M_PTR(k_RWGuard,guard); if(field==0) g->rw=KR_M_PTR(k_RW,value); else g->outer=KR_M_PTR(k_RWGuard,value);
#else
    (void)guard; (void)field; (void)value;
#endif
}
#undef KR_M_HANDLE
#undef KR_M_PTR
#if defined(__GNUC__)
#pragma GCC visibility pop
#endif

#if defined(__GNUC__) && !defined(_WIN32) && !defined(__TINYC__)
#pragma GCC visibility pop
#endif
#endif

#endif






