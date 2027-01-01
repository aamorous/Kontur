#ifndef KC_CONSOLE_H
#define KC_CONSOLE_H
#include <stdint.h>
#include <stddef.h>

typedef struct kconsole_line {
    uint64_t sequence;
    int32_t level;
    char text[2048];
} kconsole_line;

int kconsole_start(void);
int kconsole_watching(void);
void kconsole_stop(void);
void kconsole_clear(void);
uint64_t kconsole_revision(void);
uint64_t kconsole_build_error(void);
int kconsole_snapshot(kconsole_line *lines, int capacity);
void kconsole_write(int level, const char *bytes, uint64_t length);
void kconsole_poll(void);
/* The runtime observer never redirects or replaces stdout/stderr. */
void kconsole_capture_begin(int level, const char *bytes, size_t length);
void kconsole_capture_end(void);
int kconsole_forwarding(void);
#endif
