#ifndef KONTUR_BUILDER_ATLAS_NATIVE_H
#define KONTUR_BUILDER_ATLAS_NATIVE_H
#include <stdint.h>
unsigned char *kba_decode(const void *bytes, int64_t length, int64_t limit, int32_t *width, int32_t *height);
unsigned char *kba_png(const unsigned char *pixels, int32_t width, int32_t height, int64_t *length);
void kba_bytes_free(void *bytes);
const char *kba_message(void);
#endif
