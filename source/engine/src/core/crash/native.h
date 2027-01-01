#ifndef KENGINE_CRASH_H
#define KENGINE_CRASH_H
int kc_open(const char *directory);
void kc_close(void);
void kc_note(const char *text, int length);
const char *kc_report(void);
int kc_clear(void);
void kc_record(const char *message);
#endif
