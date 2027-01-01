#ifndef KENGINE_ASSETS_H
#define KENGINE_ASSETS_H
#include <stdint.h>
unsigned char *ka_asset_read(const char *path, uint64_t limit, uint64_t *length);
void ka_asset_free(void *data);
int ka_asset_write(const char *directory, const char *name, const void *data, uint64_t length);
#endif
