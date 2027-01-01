#define _POSIX_C_SOURCE 200809L
#include "native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef __APPLE__
#include <TargetConditionals.h>
#endif
#if (defined(__linux__) && !defined(__ANDROID__)) || (defined(__APPLE__) && !TARGET_OS_IPHONE)
#include <dlfcn.h>
#include <unistd.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <time.h>
#include <pthread.h>
typedef uint64_t (*kh_number)(void);
typedef void (*kh_tick)(unsigned char *, float);
typedef void (*kh_shutdown)(void);

typedef struct kh_slot {
    uint32_t generation;
    int active;
    void *image;
    unsigned char *state;
    uint64_t bytes, layout;
    kh_tick tick;
    kh_shutdown shutdown;
    kh_shutdown frame_end;
    struct stat seen;
    double next_poll;
} kh_slot;

static kh_slot kh_slots[64];
static char kh_message[1024];

static int kh_fail(const char *message) {
    snprintf(kh_message, sizeof kh_message, "%s", message);
    return 0;
}

static int kh_same(struct stat a, struct stat b) {
#ifdef __APPLE__
    int nanoseconds = a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec;
#else
    int nanoseconds = a.st_mtim.tv_nsec == b.st_mtim.tv_nsec;
#endif
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size && a.st_mtime == b.st_mtime && nanoseconds;
}

static kh_slot *kh_find(uint64_t h) {
    unsigned i = (unsigned)(h & 0xffffffffu);
    if (!i || i > 64 || !kh_slots[i - 1].image || kh_slots[i - 1].generation != (uint32_t)(h >> 32)) {
        kh_fail("hotreload: invalid or closed handle");
        return NULL;
    }
    return &kh_slots[i - 1];
}

/* Always load a private copy: dlopen of a previously opened pathname returns
 * the old image. The builder publishes only complete files through rename. */
static void *kh_candidate(const char *path, struct stat *loaded) {
    size_t n = strlen(path);
    if (n > 4000) {
        kh_fail("hotreload: path too long");
        return NULL;
    }
    char name[4096];
    snprintf(name, sizeof name, "%s.load-XXXXXX", path);
    int in = open(path, O_RDONLY), out = -1;
    if (in < 0) {
        kh_fail("hotreload: cannot open module");
        return NULL;
    }
    struct stat before, after;
    int ok = fstat(in, &before) == 0;
    if (ok)
        out = mkstemp(name);
    if (out < 0)
        ok = 0;
    char buffer[65536];
    ssize_t got;
    while (ok && (got = read(in, buffer, sizeof buffer)) > 0) {
        ssize_t offset = 0;
        while (offset < got) {
            ssize_t written = write(out, buffer + offset, (size_t)(got - offset));
            if (written <= 0) {
                ok = 0;
                break;
            }
            offset += written;
        }
    }
    if (ok && (got < 0 || fstat(in, &after) || !kh_same(before, after) ||
               stat(path, &after) || !kh_same(before, after)))
        ok = 0;
    close(in);
    if (out >= 0 && close(out))
        ok = 0;
    if (!ok) {
        if (out >= 0)
            unlink(name);
        kh_fail("hotreload: module changed while copying or I/O failed");
        return NULL;
    }
    *loaded = before;
    void *image = dlopen(name, RTLD_NOW | RTLD_LOCAL);
    if (!image)
        kh_fail(dlerror());
    unlink(name);
    return image;
}

static int kh_prepare(kh_slot *next, const char *path, uint64_t bytes, uint64_t layout) {
    memset(next, 0, sizeof *next);
    next->image = kh_candidate(path, &next->seen);
    if (!next->image)
        return 0;
    kh_number abi = (kh_number)dlsym(next->image, "hot_abi");
    kh_number size = (kh_number)dlsym(next->image, "hot_size");
    kh_number schema = (kh_number)dlsym(next->image, "hot_layout");
    next->tick = (kh_tick)dlsym(next->image, "hot_step");
    next->shutdown = (kh_shutdown)dlsym(next->image, "kontur_module_shutdown");
    next->frame_end = (kh_shutdown)dlsym(next->image, "kontur_module_frame_end");
    int ok = abi && size && schema && next->tick && next->shutdown && next->frame_end;
    if (ok)
        ok = abi() == 1 && size() == bytes && schema() == layout;
    if (!ok) {
        if (next->shutdown)
            next->shutdown();
        dlclose(next->image);
        next->image = NULL;
        return kh_fail("hotreload: missing exports or incompatible ABI/state size/layout; restart required");
    }
    next->bytes = bytes;
    next->layout = layout;
    return 1;
}

uint64_t kh_open(const char *path, uint64_t bytes, uint64_t layout) {
    if (!bytes || bytes > 16 * 1024 * 1024) {
        kh_fail("hotreload: state size must be 1..16 MiB");
        return 0;
    }
    unsigned i;
    for (i = 0; i < 64 && kh_slots[i].image; i++) {
    }
    if (i == 64) {
        kh_fail("hotreload: module pool is full");
        return 0;
    }
    kh_slot next;
    if (!kh_prepare(&next, path, bytes, layout))
        return 0;
    next.state = (unsigned char *)calloc(1, (size_t)bytes);
    if (!next.state) {
        next.shutdown();
        dlclose(next.image);
        kh_fail("hotreload: out of memory");
        return 0;
    }
    next.generation = kh_slots[i].generation + 1;
    if (!next.generation)
        next.generation = 1;
    kh_slots[i] = next;
    return ((uint64_t)next.generation << 32) | (i + 1);
}

int kh_reload(uint64_t h, const char *path) {
    kh_slot *slot = kh_find(h), next;
    if (!slot)
        return 0;
    if (slot->active)
        return kh_fail("hotreload: cannot reload during a callback");
    if (!kh_prepare(&next, path, slot->bytes, slot->layout))
        return 0;
    next.state = slot->state;
    next.generation = slot->generation;
    slot->shutdown();
    dlclose(slot->image);
    *slot = next;
    return 1;
}

int kh_step(uint64_t h, float dt) {
    kh_slot *slot = kh_find(h);
    if (!slot)
        return 0;
    if (slot->active)
        return kh_fail("hotreload: recursive callback");
    slot->active = 1;
    slot->tick(slot->state, dt);
    slot->frame_end();
    slot->active = 0;
    return 1;
}

int kh_poll(uint64_t h, const char *path) {
    kh_slot *slot = kh_find(h);
    if (!slot)
        return -1;
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    double now = ts.tv_sec + ts.tv_nsec * 1e-9;
    if (now < slot->next_poll)
        return 0;
    slot->next_poll = now + 0.1;
    struct stat seen;
    if (stat(path, &seen) || kh_same(seen, slot->seen))
        return 0;
    /* Remember rejected versions too: no retry/log flood at the frame rate. */
    slot->seen = seen;
    return kh_reload(h, path) ? 1 : -1;
}

unsigned char *kh_data(uint64_t h) {
    kh_slot *s = kh_find(h);
    return s ? s->state : NULL;
}

int kh_close(uint64_t h) {
    kh_slot *slot = kh_find(h);
    if (!slot)
        return 0;
    if (slot->active)
        return kh_fail("hotreload: cannot close during a callback");
    slot->shutdown();
    dlclose(slot->image);
    free(slot->state);
    uint32_t generation = slot->generation;
    memset(slot, 0, sizeof *slot);
    slot->generation = generation;
    return 1;
}

const char *kh_error(void) {
    return kh_message;
}

/* Automatic modules share the host's globals, allocation/runtime helpers and
 * stable, typed procedure entry points generated by the compiler. Only bodies
 * are loaded. An in-flight call retains its image; retirement never unmaps code
 * still executing on an audio/worker thread. Literals live in the host too. */
typedef struct kh_auto_image {
    void *handle;
    const kh_auto_exports *exports;
    size_t calls;
    struct kh_auto_image *next;
} kh_auto_image;

typedef struct kh_auto_thread {
    kh_auto_image **calls;
    size_t count, room;
    void *key;
    struct kh_auto_thread *next;
} kh_auto_thread;

typedef struct kh_literal {
    struct kh_literal *next;
    uint64_t hash;
    size_t size;
    unsigned char bytes[];
} kh_literal;

static pthread_mutex_t kh_auto_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t kh_auto_thread_once = PTHREAD_ONCE_INIT;
static pthread_key_t kh_auto_thread_key;
/* Fibres can yield and resume on a different OS thread. Their live call frames
 * belong to the logical task, not pthread TLS. A small pool avoids repeated
 * allocation when tasks finish and later tasks reuse their frame addresses. */
static kh_auto_thread *kh_auto_tasks[256], *kh_auto_task_pool;
static size_t kh_auto_task_pool_count;
static const kh_auto_exports *kh_auto_host;
static kh_auto_image *kh_auto_current, *kh_auto_retired;
static kh_literal *kh_auto_literals[1024];
static struct stat kh_auto_seen;
static int kh_auto_has_seen;
static double kh_auto_next_poll;
static uint64_t kh_auto_serial;

/* Before the first edit, and for every unchanged procedure afterwards,
 * execution stays in permanent host code. No module can be retired under
 * such a frame. Avoid two locks, a TLS lookup and a scan of retired images
 * in every math/vector helper. Never read an unloadable table on this path.
 * A racing publication, a patched procedure or an unsupported compiler
 * uses the ordinary locked image stack below. */
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__TINYC__) && UINTPTR_MAX > UINT32_MAX
#define KH_DIRECT_HOST 1
static uint64_t kh_auto_stamp, kh_auto_in_module[1024];
static const kh_auto_exports *kh_auto_direct_host;
static void kh_auto_publish(const kh_auto_exports *host, const kh_auto_exports *module) {
    /* The publishing thread owns kh_auto_lock. Sequential consistency keeps
     * the mask and host pointer between the two stamp updates for readers. */
    __atomic_add_fetch(&kh_auto_stamp, 1, __ATOMIC_SEQ_CST);
    if (host) {
        for (uint32_t base = 0; base < host->count; base += 64) {
            uint64_t bits = 0;
            if (module)
                for (uint32_t i = base; i < base + 64 && i < host->count; i++)
                    if (module->functions[i])
                        bits |= UINT64_C(1) << (i - base);
            __atomic_store_n(&kh_auto_in_module[base / 64], bits, __ATOMIC_SEQ_CST);
        }
    }
    __atomic_store_n(&kh_auto_direct_host, host, __ATOMIC_SEQ_CST);
    __atomic_add_fetch(&kh_auto_stamp, 1, __ATOMIC_SEQ_CST);
}
#else
#define kh_auto_publish(host, module) ((void)0)
#endif

static void kh_auto_dispose(kh_auto_image *image) {
    if (image) {
        dlclose(image->handle);
        free(image);
    }
}

/* Called under the mutex; disposal runs outside it (dlclose can run C code). */
static kh_auto_image *kh_auto_collect(void) {
    kh_auto_image **at = &kh_auto_retired, *ready = NULL;
    while (*at) {
        kh_auto_image *image = *at;
        if (!image->calls) {
            *at = image->next;
            image->next = ready;
            ready = image;
        } else
            at = &image->next;
    }
    return ready;
}

static void kh_auto_dispose_list(kh_auto_image *image) {
    while (image) {
        kh_auto_image *next = image->next;
        kh_auto_dispose(image);
        image = next;
    }
}

static void kh_auto_thread_drop(void *raw) {
    kh_auto_thread *thread = (kh_auto_thread *)raw;
    if (!thread)
        return;
    pthread_mutex_lock(&kh_auto_lock);
    while (thread->count) {
        kh_auto_image *image = thread->calls[--thread->count];
        if (image)
            image->calls--;
    }
    kh_auto_image *ready = kh_auto_collect();
    pthread_mutex_unlock(&kh_auto_lock);
    kh_auto_dispose_list(ready);
    free(thread->calls);
    free(thread);
}

static void kh_auto_thread_init(void) {
    if (pthread_key_create(&kh_auto_thread_key, kh_auto_thread_drop))
        abort();
}

static kh_auto_thread *kh_auto_thread_get(int create) {
    pthread_once(&kh_auto_thread_once, kh_auto_thread_init);
    kh_auto_thread *thread = (kh_auto_thread *)pthread_getspecific(kh_auto_thread_key);
    if (!thread && create) {
        thread = (kh_auto_thread *)calloc(1, sizeof *thread);
        if (!thread || pthread_setspecific(kh_auto_thread_key, thread))
            abort();
    }
    return thread;
}

static kh_auto_thread *kh_auto_context(void *key, int create) {
    if (!key)
        return kh_auto_thread_get(create);
    size_t bucket = ((uintptr_t)key >> 4) % 256;
    pthread_mutex_lock(&kh_auto_lock);
    kh_auto_thread *thread = kh_auto_tasks[bucket];
    while (thread && thread->key != key)
        thread = thread->next;
    if (!thread && create) {
        thread = kh_auto_task_pool;
        if (thread) {
            kh_auto_task_pool = thread->next;
            kh_auto_task_pool_count--;
        } else
            thread = (kh_auto_thread *)calloc(1, sizeof *thread);
        if (!thread)
            abort();
        thread->key = key;
        thread->next = kh_auto_tasks[bucket];
        kh_auto_tasks[bucket] = thread;
    }
    pthread_mutex_unlock(&kh_auto_lock);
    return thread;
}

void kh_auto_register(const kh_auto_exports *host) {
    if (!host || host->abi != 2 || !host->schema || !host->functions || !host->count || host->count > 65536)
        abort();
    pthread_mutex_lock(&kh_auto_lock);
    if (kh_auto_host && kh_auto_host != host)
        abort();
    kh_auto_host = host;
    kh_auto_publish(host, kh_auto_current ? kh_auto_current->exports : NULL);
    pthread_mutex_unlock(&kh_auto_lock);
}

void kh_auto_enter(uint32_t index, void *context, kh_auto_call *call) {
#ifdef KH_DIRECT_HOST
    uint64_t stamp = __atomic_load_n(&kh_auto_stamp, __ATOMIC_SEQ_CST);
    const kh_auto_exports *host = __atomic_load_n(&kh_auto_direct_host, __ATOMIC_SEQ_CST);
    if (!(stamp & 1) && host && index < host->count &&
        !(__atomic_load_n(&kh_auto_in_module[index / 64], __ATOMIC_SEQ_CST) & (UINT64_C(1) << (index % 64))) &&
        stamp == __atomic_load_n(&kh_auto_stamp, __ATOMIC_SEQ_CST)) {
        *call = (kh_auto_call){host->functions[index], context, 0};
        return;
    }
#endif
    kh_auto_thread *thread = kh_auto_context(context, 1);
    if (thread->count == thread->room) {
        size_t room = thread->room ? thread->room * 2 : 128;
        if (room > SIZE_MAX / sizeof *thread->calls)
            abort();
        void *calls = realloc(thread->calls, room * sizeof *thread->calls);
        if (!calls)
            abort();
        thread->calls = (kh_auto_image **)calls;
        thread->room = room;
    }
    pthread_mutex_lock(&kh_auto_lock);
    if (!kh_auto_host || index >= kh_auto_host->count)
        abort();
    kh_auto_image *image = kh_auto_current;
    if (image)
        image->calls++;
    kh_auto_fn fn = (image ? image->exports : kh_auto_host)->functions[index];
    if (!fn)
        fn = kh_auto_host->functions[index];
    thread->calls[thread->count++] = image;
    pthread_mutex_unlock(&kh_auto_lock);
    *call = (kh_auto_call){fn, context, (uint64_t)thread->count};
}

void kh_auto_unwind(void *context, uint64_t depth) {
    kh_auto_thread *thread = kh_auto_context(context, 0);
    if (!thread) {
        if (depth)
            abort();
        return;
    }
    if (depth > thread->count)
        abort();
    pthread_mutex_lock(&kh_auto_lock);
    while (thread->count > depth) {
        kh_auto_image *image = thread->calls[--thread->count];
        if (image)
            image->calls--;
    }
    kh_auto_image *ready = kh_auto_collect();
    kh_auto_thread *discard = NULL;
    if (context && !thread->count) {
        size_t bucket = ((uintptr_t)context >> 4) % 256;
        kh_auto_thread **at = &kh_auto_tasks[bucket];
        while (*at && *at != thread)
            at = &(*at)->next;
        if (!*at)
            abort();
        *at = thread->next;
        thread->key = NULL;
        if (kh_auto_task_pool_count < 64 && thread->room <= 1024) {
            thread->next = kh_auto_task_pool;
            kh_auto_task_pool = thread;
            kh_auto_task_pool_count++;
        } else
            discard = thread;
    }
    pthread_mutex_unlock(&kh_auto_lock);
    kh_auto_dispose_list(ready);
    if (discard) {
        free(discard->calls);
        free(discard);
    }
}

uint64_t kh_auto_mark(void *context) {
    kh_auto_thread *thread = kh_auto_context(context, 0);
    return thread ? (uint64_t)thread->count : 0;
}

void kh_auto_leave(const kh_auto_call *call) {
    if (!call->depth)
        return;
    if (kh_auto_mark(call->context) != call->depth)
        abort();
    kh_auto_unwind(call->context, call->depth - 1);
}

const unsigned char *kh_auto_literal(const unsigned char *bytes, size_t size) {
    uint64_t hash = UINT64_C(14695981039346656037);
    for (size_t i = 0; i < size; i++)
        hash = (hash ^ bytes[i]) * UINT64_C(1099511628211);
    size_t bucket = (size_t)(hash % 1024);
    pthread_mutex_lock(&kh_auto_lock);
    for (kh_literal *literal = kh_auto_literals[bucket]; literal; literal = literal->next) {
        if (literal->hash == hash && literal->size == size && !memcmp(literal->bytes, bytes, size)) {
            pthread_mutex_unlock(&kh_auto_lock);
            return literal->bytes;
        }
    }
    if (size > SIZE_MAX - sizeof(kh_literal) - 1)
        abort();
    kh_literal *literal = (kh_literal *)malloc(sizeof *literal + size + 1);
    if (!literal)
        abort();
    literal->hash = hash;
    literal->size = size;
    memcpy(literal->bytes, bytes, size);
    literal->bytes[size] = 0;
    literal->next = kh_auto_literals[bucket];
    kh_auto_literals[bucket] = literal;
    pthread_mutex_unlock(&kh_auto_lock);
    return literal->bytes;
}

int kh_auto_poll(void) {
    if (!kh_auto_host)
        return 0;
    const char *path = getenv("KONTUR_HOT_MODULE");
    if (!path || !*path)
        return 0;
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    double now = ts.tv_sec + ts.tv_nsec * 1e-9;
    if (now < kh_auto_next_poll)
        return 0;
    kh_auto_next_poll = now + .1;
    struct stat seen;
    if (stat(path, &seen) || (kh_auto_has_seen && kh_same(seen, kh_auto_seen)))
        return 0;
    kh_auto_seen = seen;
    kh_auto_has_seen = 1;
    void *handle = kh_candidate(path, &seen);
    if (!handle)
        return -1;
    const kh_auto_exports *(*describe)(void) = (const kh_auto_exports *(*)(void))dlsym(handle, "kontur_hot_module");
    const kh_auto_exports *exports = describe ? describe() : NULL;
    if (!exports || exports->abi != kh_auto_host->abi || exports->count != kh_auto_host->count ||
        !exports->schema || strcmp(exports->schema, kh_auto_host->schema) || !exports->functions) {
        dlclose(handle);
        kh_fail("hotreload: incompatible state/runtime/native code; restart required");
        return -1;
    }
    if (exports->baseline && (!kh_auto_host->baseline || strcmp(exports->baseline, kh_auto_host->baseline))) {
        dlclose(handle);
        kh_fail("hotreload: patch built against another host; restart required");
        return -1;
    }
    for (uint32_t i = 0; i < exports->count; i++)
        if (!exports->functions[i] && !exports->baseline) {
            dlclose(handle);
            kh_fail("hotreload: invalid procedure table");
            return -1;
        }
    kh_auto_image *next = (kh_auto_image *)calloc(1, sizeof *next);
    if (!next) {
        dlclose(handle);
        kh_fail("hotreload: out of memory");
        return -1;
    }
    next->handle = handle;
    next->exports = exports;
    pthread_mutex_lock(&kh_auto_lock);
    if (kh_auto_current) {
        kh_auto_current->next = kh_auto_retired;
        kh_auto_retired = kh_auto_current;
    }
    kh_auto_current = next;
    kh_auto_serial++;
    kh_auto_publish(kh_auto_host, exports);
    kh_auto_image *ready = kh_auto_collect();
    pthread_mutex_unlock(&kh_auto_lock);
    kh_auto_dispose_list(ready);
    return 1;
}

uint64_t kh_auto_generation(void) {
    pthread_mutex_lock(&kh_auto_lock);
    uint64_t value = kh_auto_serial;
    pthread_mutex_unlock(&kh_auto_lock);
    return value;
}

void kh_auto_shutdown(void) {
    kh_auto_thread *thread = kh_auto_thread_get(0);
    pthread_setspecific(kh_auto_thread_key, NULL);
    kh_auto_thread_drop(thread);
    pthread_mutex_lock(&kh_auto_lock);
    kh_auto_publish(NULL, NULL);
    if (kh_auto_current) {
        kh_auto_current->next = kh_auto_retired;
        kh_auto_retired = kh_auto_current;
        kh_auto_current = NULL;
    }
    kh_auto_image *ready = kh_auto_collect();
    /* A foreign thread still executing must retain its image/literals until it
     * returns. Normal system cleanup joins audio/workers before this point. */
    if (!kh_auto_retired) {
        for (size_t i = 0; i < 1024; i++) {
            kh_literal *literal = kh_auto_literals[i];
            while (literal) {
                kh_literal *next = literal->next;
                free(literal);
                literal = next;
            }
            kh_auto_literals[i] = NULL;
        }
        kh_auto_host = NULL;
        while (kh_auto_task_pool) {
            kh_auto_thread *next = kh_auto_task_pool->next;
            free(kh_auto_task_pool->calls);
            free(kh_auto_task_pool);
            kh_auto_task_pool = next;
        }
        kh_auto_task_pool_count = 0;
    }
    pthread_mutex_unlock(&kh_auto_lock);
    kh_auto_dispose_list(ready);
}
#else
uint64_t kh_open(const char *p, uint64_t n, uint64_t l) {
    (void)p;
    (void)n;
    (void)l;
    return 0;
}

int kh_reload(uint64_t h, const char *p) {
    (void)h;
    (void)p;
    return 0;
}

int kh_poll(uint64_t h, const char *p) {
    (void)h;
    (void)p;
    return -1;
}

int kh_step(uint64_t h, float dt) {
    (void)h;
    (void)dt;
    return 0;
}

unsigned char *kh_data(uint64_t h) {
    (void)h;
    return NULL;
}

int kh_close(uint64_t h) {
    (void)h;
    return 0;
}

const char *kh_error(void) {
    return "hotreload: native desktop POSIX development builds only";
}

void kh_auto_register(const kh_auto_exports *h) {
    (void)h;
}

void kh_auto_enter(uint32_t i, void *k, kh_auto_call *c) {
    (void)i;
    (void)k;
    *c = (kh_auto_call){0};
}

void kh_auto_leave(const kh_auto_call *c) {
    (void)c;
}

int kh_auto_poll(void) {
    return -1;
}

void kh_auto_shutdown(void) {
}

const unsigned char *kh_auto_literal(const unsigned char *p, size_t n) {
    (void)n;
    return p;
}

uint64_t kh_auto_generation(void) {
    return 0;
}

uint64_t kh_auto_mark(void *k) {
    (void)k;
    return 0;
}

void kh_auto_unwind(void *k, uint64_t n) {
    (void)k;
    (void)n;
}
#endif

/* Development diagnostics must be visible through a redirected watcher pipe. */
void kh_auto_log(const char *message) {
    fprintf(stderr, "%s\n", message ? message : "hotreload: unknown error");
    fflush(stderr);
}
