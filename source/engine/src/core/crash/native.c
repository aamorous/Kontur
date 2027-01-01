#include "native.h"
#include <stdio.h>
#include <string.h>
#include <stdatomic.h>
#if !defined(_WIN32) && !defined(__EMSCRIPTEN__)
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#define KC_SIGNALS 1
#if ATOMIC_CHAR_LOCK_FREE != 2 || ATOMIC_INT_LOCK_FREE != 2
#error Crash handler requires lock-free byte and integer atomics
#endif
static const int kc_signals[] = {SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE};
static struct sigaction kc_previous[6];
static atomic_int kc_running;
#endif
static char kc_path[4096], kc_text[16385];
static atomic_uchar kc_notes[16][128];
static atomic_uint kc_lengths[16], kc_sequences[16], kc_head;
static int kc_opened;

static void kc_load(void) {
    kc_text[0] = 0;
    FILE *f = fopen(kc_path, "rb");
    if (!f)
        return;
    size_t n = fread(kc_text, 1, sizeof(kc_text) - 1, f);
    fclose(f);
    if (n == sizeof(kc_text) - 1) {
        while (n > 0 && ((unsigned char)kc_text[n - 1] & 0xc0) == 0x80)
            n--;
        if (n > 0 && (unsigned char)kc_text[n - 1] >= 0xc0)
            n--;
    }
    for (size_t i = 0; i < n;) {
        unsigned c = (unsigned char)kc_text[i], len = c < 128 ? 1 : c >= 194 && c <= 223 ? 2
                                                                : c >= 224 && c <= 239   ? 3
                                                                : c >= 240 && c <= 244   ? 4
                                                                                         : 0;
        int valid = len && i + len <= n;
        for (unsigned j = 1; valid && j < len; j++)
            if (((unsigned char)kc_text[i + j] & 0xc0) != 0x80)
                valid = 0;
        if (valid && len >= 3) {
            unsigned d = (unsigned char)kc_text[i + 1];
            if ((c == 224 && d < 160) || (c == 237 && d >= 160) || (c == 240 && d < 144) || (c == 244 && d >= 144))
                valid = 0;
        }
        if (!valid || c == 0) {
            kc_text[i] = '?';
            i++;
        } else
            i += len;
    }
    kc_text[n] = 0;
}
#ifdef KC_SIGNALS
static void kc_write(int fd, const char *s, size_t n) {
    while (n) {
        ssize_t k = write(fd, s, n);
        if (k <= 0)
            return;
        s += k;
        n -= (size_t)k;
    }
}

static void kc_fault(int sig) {
    if (atomic_exchange_explicit(&kc_running, 0, memory_order_relaxed)) {
        int fd = open(kc_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
        if (fd >= 0) {
            const char *name = "signal";
            switch (sig) {
            case SIGSEGV:
                name = "SIGSEGV";
                break;
            case SIGBUS:
                name = "SIGBUS";
                break;
            case SIGILL:
                name = "SIGILL";
                break;
            case SIGTRAP:
                name = "SIGTRAP";
                break;
            case SIGABRT:
                name = "SIGABRT";
                break;
            case SIGFPE:
                name = "SIGFPE";
                break;
            }
            kc_write(fd, "Сбой: ", sizeof("Сбой: ") - 1);
            kc_write(fd, name, strlen(name));
            kc_write(fd, "\n\nПоследние действия:\n", sizeof("\n\nПоследние действия:\n") - 1);
            unsigned head = atomic_load_explicit(&kc_head, memory_order_acquire), count = head < 16 ? head : 16;
            for (unsigned i = 0; i < count; i++) {
                unsigned slot = (head - count + i) % 16, seq = atomic_load_explicit(&kc_sequences[slot], memory_order_acquire);
                if (seq & 1)
                    continue;
                unsigned n = atomic_load_explicit(&kc_lengths[slot], memory_order_acquire);
                char line[128];
                if (n > 128)
                    n = 128;
                for (unsigned j = 0; j < n; j++)
                    line[j] = (char)atomic_load_explicit(&kc_notes[slot][j], memory_order_relaxed);
                if (atomic_load_explicit(&kc_sequences[slot], memory_order_acquire) != seq)
                    continue;
                kc_write(fd, "  ", 2);
                kc_write(fd, line, n);
                kc_write(fd, "\n", 1);
            }
            close(fd);
        }
    }
    for (unsigned i = 0; i < 6; i++)
        if (kc_signals[i] == sig) {
            sigaction(sig, &kc_previous[i], NULL);
            break;
        }
    raise(sig);
}
#endif
int kc_open(const char *directory) {
    if (kc_opened || !directory || !directory[0])
        return 0;
    int n = snprintf(kc_path, sizeof kc_path, "%s/crash.txt", directory);
    if (n < 0 || (size_t)n >= sizeof kc_path)
        return 0;
    kc_load();
    FILE *probe = fopen(kc_path, "ab");
    if (!probe)
        return 0;
    fclose(probe);
    atomic_store(&kc_head, 0);
    for (int i = 0; i < 16; i++)
        atomic_store(&kc_lengths[i], 0);
#ifdef KC_SIGNALS
    struct sigaction action;
    memset(&action, 0, sizeof action);
    action.sa_handler = kc_fault;
    sigemptyset(&action.sa_mask);
    for (unsigned i = 0; i < 6; i++) {
        if (sigaction(kc_signals[i], &action, &kc_previous[i]) != 0) {
            for (unsigned j = 0; j < i; j++)
                sigaction(kc_signals[j], &kc_previous[j], NULL);
            return 0;
        }
    }
    kc_running = 1;
#endif
    kc_opened = 1;
    kc_note("запуск", (int)strlen("запуск"));
    return 1;
}

void kc_close(void) {
    if (!kc_opened)
        return;
#ifdef KC_SIGNALS
    kc_running = 0;
    for (unsigned i = 0; i < 6; i++) {
        struct sigaction current;
        if (sigaction(kc_signals[i], NULL, &current) == 0 && current.sa_handler == kc_fault)
            sigaction(kc_signals[i], &kc_previous[i], NULL);
    }
#endif
    kc_opened = 0;
}

void kc_note(const char *s, int length) {
    if (!kc_opened || !s || length <= 0)
        return;
    unsigned n = length > 128 ? 128 : (unsigned)length;
    while (n < (unsigned)length && n > 0 && ((unsigned char)s[n] & 0xc0) == 0x80)
        n--;
    unsigned head = atomic_load(&kc_head), slot = head % 16;
    atomic_fetch_add_explicit(&kc_sequences[slot], 1, memory_order_acq_rel);
    atomic_store_explicit(&kc_lengths[slot], 0, memory_order_release);
    for (unsigned i = 0; i < n; i++)
        atomic_store_explicit(&kc_notes[slot][i], s[i] ? (unsigned char)s[i] : (unsigned char)32, memory_order_relaxed);
    atomic_store_explicit(&kc_lengths[slot], n, memory_order_release);
    atomic_fetch_add_explicit(&kc_sequences[slot], 1, memory_order_release);
    atomic_store_explicit(&kc_head, head + 1, memory_order_release);
}

const char *kc_report(void) {
    return kc_text;
}

int kc_clear(void) {
    if (!kc_opened)
        return 0;
    FILE *f = fopen(kc_path, "rb");
    if (!f) {
        kc_text[0] = 0;
        return 1;
    }
    fclose(f);
    if (remove(kc_path) != 0)
        return 0;
    kc_text[0] = 0;
    return 1;
}

void kc_record(const char *message) {
    if (!kc_opened || !message)
        return;
    FILE *f = fopen(kc_path, "wb");
    if (!f)
        return;
    fputs("Сбой: ", f);
    fwrite(message, 1, strlen(message) < 8192 ? strlen(message) : 8192, f);
    fputs("\n\nПоследние действия:\n", f);
    unsigned head = atomic_load(&kc_head), count = head < 16 ? head : 16;
    for (unsigned i = 0; i < count; i++) {
        unsigned slot = (head - count + i) % 16, n = atomic_load(&kc_lengths[slot]);
        fputs("  ", f);
        for (unsigned j = 0; j < n && j < 128; j++)
            fputc(atomic_load(&kc_notes[slot][j]), f);
        fputc('\n', f);
    }
    fclose(f);
    kc_load();
}
