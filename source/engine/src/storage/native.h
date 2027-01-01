#ifndef KENGINE_STORAGE_H
#define KENGINE_STORAGE_H
#include <stdint.h>
void *ks_store_open(const char *name, uint64_t value_limit, uint64_t total_limit, int entry_limit);
void *ks_store_open_options(const char *name, uint64_t value_limit, uint64_t total_limit, int entry_limit, int guard_web_writes);
int ks_store_ready(void *store);
int ks_store_read(void *store, const char *key, unsigned char **bytes, uint64_t *length);
int ks_store_write(void *store, const char *key, const void *bytes, uint64_t length);
int ks_store_remove(void *store, const char *key);
int ks_store_flush(void *store);
void ks_store_close(void *store);
void ks_store_free(void *bytes);
#endif
