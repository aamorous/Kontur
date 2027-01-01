#ifndef KENGINE_SQLITE_READ_H
#define KENGINE_SQLITE_READ_H
#include <stdint.h>

// A single synchronous cursor. Call on the same thread from open to close.
void *ks_reader_open(const char *file);
int ks_reader_select(void *reader, const char *query);
int ks_reader_next(void *reader);
int ks_reader_integer(void *reader, int column, int64_t *value);
const unsigned char *ks_reader_text(void *reader, int column, int *length);
void ks_reader_close(void *reader);
#endif
