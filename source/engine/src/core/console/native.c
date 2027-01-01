#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
static SRWLOCK kconsole_mutex = SRWLOCK_INIT;
#define KC_LOCK() AcquireSRWLockExclusive(&kconsole_mutex)
#define KC_UNLOCK() ReleaseSRWLockExclusive(&kconsole_mutex)
#define KC_TLS __declspec(thread)
#elif defined(__EMSCRIPTEN__)
#define KC_LOCK() ((void)0)
#define KC_UNLOCK() ((void)0)
#define KC_TLS
#include <emscripten/emscripten.h>
#else
#include <pthread.h>
#include <sys/stat.h>
static pthread_mutex_t kconsole_mutex = PTHREAD_MUTEX_INITIALIZER;
#define KC_LOCK() pthread_mutex_lock(&kconsole_mutex)
#define KC_UNLOCK() pthread_mutex_unlock(&kconsole_mutex)
#define KC_TLS __thread
#endif
static kconsole_line kconsole_lines[128];
static uint64_t kconsole_serial, kconsole_version, kconsole_failure, kconsole_epoch;
static KC_TLS uint64_t kconsole_partial_epoch;
static int kconsole_count, kconsole_head, kconsole_users;
static char kconsole_watch[4096];
static KC_TLS int kconsole_depth;

/* Separate partial lines per producer and channel. No temporary arena or heap
 * allocation occurs when appending a log line. */
typedef struct {
    char text[2048];
    size_t length;
    uint64_t sequence;
    int truncated;
} kconsole_partial;

static KC_TLS kconsole_partial kconsole_partial_lines[5];

static void kconsole_clean(char *out, const char *in, size_t length, int truncated) {
    size_t i = 0, n = 0;
    while (i < length && n < 2047) {
        unsigned char b = (unsigned char)in[i];
        size_t count = b < 128 ? 1 : b >= 194 && b <= 223 ? 2
                                 : b >= 224 && b <= 239   ? 3
                                 : b >= 240 && b <= 244   ? 4
                                                          : 0;
        int valid = count && i + count <= length;
        for (size_t j = 1; valid && j < count; j++)
            if (((unsigned char)in[i + j] & 192) != 128)
                valid = 0;
        if (valid && count == 3 && ((b == 224 && (unsigned char)in[i + 1] < 160) || (b == 237 && (unsigned char)in[i + 1] >= 160)))
            valid = 0;
        if (valid && count == 4 && ((b == 240 && (unsigned char)in[i + 1] < 144) || (b == 244 && (unsigned char)in[i + 1] >= 144)))
            valid = 0;
        if (!valid || !b) {
            out[n++] = '?';
            i++;
            continue;
        }
        if (n + count > 2047)
            break;
        memcpy(out + n, in + i, count);
        n += count;
        i += count;
    }
    if (truncated) {
        if (n > 2044) {
            n = 2044;
            while (n && ((unsigned char)out[n] & 192) == 128)
                n--;
        }
        memcpy(out + n, "...", 3);
        n += 3;
    }
    out[n] = 0;
}

static void kconsole_publish(kconsole_partial *partial, int level) {
    kconsole_line *line = NULL;
    if (partial->sequence)
        for (int i = 0; i < kconsole_count; i++) {
            kconsole_line *candidate = &kconsole_lines[(kconsole_head + i) % 128];
            if (candidate->sequence == partial->sequence) {
                line = candidate;
                break;
            }
        }
    if (!line) {
        int index = (kconsole_head + kconsole_count) % 128;
        if (kconsole_count == 128) {
            index = kconsole_head;
            kconsole_head = (kconsole_head + 1) % 128;
        } else
            kconsole_count++;
        line = &kconsole_lines[index];
        line->sequence = ++kconsole_serial;
        partial->sequence = line->sequence;
    }
    line->level = level;
    kconsole_clean(line->text, partial->text, partial->length, partial->truncated);
    kconsole_version++;
    if (level == 4 && strstr(line->text, "[build:error]"))
        kconsole_failure = kconsole_version;
}

static void kconsole_append(int level, const char *bytes, size_t length) {
    if (kconsole_partial_epoch != kconsole_epoch) {
        memset(kconsole_partial_lines, 0, sizeof kconsole_partial_lines);
        kconsole_partial_epoch = kconsole_epoch;
    }
    if (level < 0 || level > 4)
        level = 1;
    kconsole_partial *partial = &kconsole_partial_lines[level];
    for (size_t i = 0; i < length; i++) {
        unsigned char b = (unsigned char)bytes[i];
        if (b == '\n') {
            kconsole_publish(partial, level);
            partial->length = 0;
            partial->sequence = 0;
            partial->truncated = 0;
        } else if (b != '\r') {
            if (partial->length < 2047)
                partial->text[partial->length++] = (char)b;
            else
                partial->truncated = 1;
        }
    }
    if (partial->length)
        kconsole_publish(partial, level);
}
#ifdef __EMSCRIPTEN__
EMSCRIPTEN_KEEPALIVE int kconsole_forwarding(void) {
    return kconsole_depth;
}

EMSCRIPTEN_KEEPALIVE void kconsole_browser_line(int level, const char *text, int size) {
    KC_LOCK();
    if (kconsole_users)
        kconsole_append(level, text, (size_t)size);
    KC_UNLOCK();
}

EM_JS(void,kconsole_browser_start,(void),{
    if(Module.__konturConsole)return;
    const saved={},wrappers={};
    for(const name of ['log','info','warn','error','debug']){
        saved[name]=console[name];
        const level=name==='error'?3:name==='warn'?2:name==='debug'?0:1;
        wrappers[name]=function(...args){
            if(!Module._kconsole_forwarding()){
                let text=args.map(x=>{try{return typeof x==='string'?x:JSON.stringify(x)??String(x);}catch(_){return String(x);}}).join(' ')+'\n';
                const count=lengthBytesUTF8(text),p=_malloc(count+1);
                if(p){stringToUTF8(text,p,count+1);Module._kconsole_browser_line(level,p,count);_free(p);}
            }
            return saved[name].apply(console,args);
        };
        console[name]=wrappers[name];
    }
    Module.__konturConsole={saved,wrappers};
});
EM_JS(void,kconsole_browser_stop,(void),{
    const s=Module.__konturConsole;if(!s)return;
    for(const name of Object.keys(s.saved))if(console[name]===s.wrappers[name])console[name]=s.saved[name];
    delete Module.__konturConsole;
});
#else
int kconsole_forwarding(void) {
    return kconsole_depth;
}
#endif
int kconsole_watching(void) {
    return kconsole_watch[0] != 0;
}

int kconsole_start(void) {
    KC_LOCK();
    int first = kconsole_users++ == 0;
    if (first) {
        const char *path = getenv("KONTUR_DEV_BUILD_LOG");
        snprintf(kconsole_watch, sizeof kconsole_watch, "%s", path ? path : "");
    }
    KC_UNLOCK();
#ifdef __EMSCRIPTEN__
    if (first)
        kconsole_browser_start();
#else
    (void)first;
#endif
    return 1;
}

void kconsole_stop(void) {
    KC_LOCK();
    if (kconsole_users)
        kconsole_users--;
    int last = kconsole_users == 0;
    KC_UNLOCK();
#ifdef __EMSCRIPTEN__
    if (last)
        kconsole_browser_stop();
#else
    (void)last;
#endif
}

void kconsole_clear(void) {
    KC_LOCK();
    kconsole_count = kconsole_head = 0;
    kconsole_version++;
    kconsole_epoch++;
    memset(kconsole_partial_lines, 0, sizeof kconsole_partial_lines);
    KC_UNLOCK();
}

uint64_t kconsole_revision(void) {
    KC_LOCK();
    uint64_t value = kconsole_version;
    KC_UNLOCK();
    return value;
}

uint64_t kconsole_build_error(void) {
    KC_LOCK();
    uint64_t value = kconsole_failure;
    KC_UNLOCK();
    return value;
}

int kconsole_snapshot(kconsole_line *lines, int capacity) {
    if (!lines || capacity < 1)
        return 0;
    if (capacity > 128)
        capacity = 128;
    KC_LOCK();
    int count = kconsole_count < capacity ? kconsole_count : capacity;
    int from = kconsole_count - count;
    for (int i = 0; i < count; i++)
        lines[i] = kconsole_lines[(kconsole_head + from + i) % 128];
    KC_UNLOCK();
    return count;
}

void kconsole_capture_begin(int level, const char *bytes, size_t length) {
    kconsole_depth++;
    KC_LOCK();
    if (kconsole_users && bytes && length)
        kconsole_append(level, bytes, length);
    KC_UNLOCK();
}

void kconsole_capture_end(void) {
    if (kconsole_depth)
        kconsole_depth--;
}

void kconsole_write(int level, const char *bytes, uint64_t length) {
    if (!bytes || length > SIZE_MAX)
        return;
    kconsole_capture_begin(level, bytes, (size_t)length);
    fwrite(bytes, 1, (size_t)length, stderr);
    fputc('\n', stderr);
    KC_LOCK();
    if (kconsole_users)
        kconsole_append(level, "\n", 1);
    KC_UNLOCK();
    fflush(stderr);
    kconsole_capture_end();
}

/* The watcher writes its compiler stream to this bounded-read channel. It is a
 * different process, so observing game stdout could never capture these errors. */
void kconsole_poll(void) {
#if !defined(_WIN32) && !defined(__EMSCRIPTEN__)
    static dev_t device;
    static ino_t inode;
    static off_t offset;
    const char *path = kconsole_watch;
    if (!*path)
        return;
    struct stat info;
    if (stat(path, &info))
        return;
    int reset = info.st_dev != device || info.st_ino != inode || info.st_size < offset;
    if (reset) {
        device = info.st_dev;
        inode = info.st_ino;
        offset = 0;
    }
    if (info.st_size == offset)
        return;
    FILE *file = fopen(path, "rb");
    if (!file)
        return;
    int discard_head = 0;
    if (info.st_size - offset > 65536) {
        offset = info.st_size - 65536;
        reset = 1;
        if (!fseeko(file, offset - 1, SEEK_SET))
            discard_head = fgetc(file) != '\n';
    }
    if (reset) {
        KC_LOCK();
        memset(&kconsole_partial_lines[4], 0, sizeof kconsole_partial_lines[4]);
        KC_UNLOCK();
    }
    if (fseeko(file, offset, SEEK_SET)) {
        fclose(file);
        return;
    }
    char bytes[4096];
    size_t budget = 65536;
    while (budget) {
        size_t requested = budget < sizeof bytes ? budget : sizeof bytes;
        size_t n = fread(bytes, 1, requested, file);
        if (!n)
            break;
        size_t first = 0;
        if (discard_head) {
            while (first < n && bytes[first] != '\n')
                first++;
            if (first < n) {
                first++;
                discard_head = 0;
            }
        }
        KC_LOCK();
        if (kconsole_users && first < n)
            kconsole_append(4, bytes + first, n - first);
        KC_UNLOCK();
        offset += (off_t)n;
        budget -= n;
        /* A short read can contain a valid prefix followed by EOF or an
         * error. Resume from the consumed bytes on the next poll. */
        if (n < requested || feof(file) || ferror(file))
            break;
    }
    fclose(file);
#endif
}
