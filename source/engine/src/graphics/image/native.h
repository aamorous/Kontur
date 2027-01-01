#ifndef KENGINE_IMAGE_NATIVE_H
#define KENGINE_IMAGE_NATIVE_H
#include <stdint.h>
uint8_t *kimg_decode(const void *data, int32_t bytes, uint64_t limit, int32_t max_edge, int32_t *width, int32_t *height, uint64_t *length, int32_t *status);
void kimg_release(void *pixels);
const char *kimg_message(int32_t status);
#endif
