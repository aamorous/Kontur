#include "native.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <limits.h>
static void *kba_resize(void *data, size_t previous, size_t size) {
    if (previous == size && data)
        return data;
    return realloc(data, size);
}
#define STBI_MALLOC malloc
#define STBI_FREE free
#define STBI_REALLOC_SIZED kba_resize
#define STB_IMAGE_STATIC
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 16384
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_ONLY_BMP
#define STBI_ONLY_TGA
#define STB_IMAGE_IMPLEMENTATION
#include "../../../vendor/stb/stb_image.h"
#undef STBI_MALLOC
#undef STBI_FREE
#undef STBI_REALLOC_SIZED
#define STB_IMAGE_WRITE_STATIC
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "../../../vendor/stb/stb_image_write.h"

static char kba_why[256];

static int kba_fail(const char *why) {
    snprintf(kba_why, sizeof kba_why, "%s", why ? why : "atlas image error");
    return 0;
}

const char *kba_message(void) {
    return kba_why;
}

void kba_bytes_free(void *p) {
    free(p);
}

unsigned char *kba_decode(const void *bytes, int64_t length, int64_t limit, int32_t *width, int32_t *height) {
    if (width)
        *width = 0;
    if (height)
        *height = 0;
    int w = 0, h = 0, c = 0;
    if (!bytes || length < 1 || length > INT_MAX || limit < 4 || !stbi_info_from_memory(bytes, (int)length, &w, &h, &c) || w < 1 || h < 1) {
        kba_fail("invalid or incomplete image");
        return NULL;
    }
    if ((uint64_t)w * (uint64_t)h * 4 > (uint64_t)limit) {
        kba_fail("decoded image exceeds memory limit");
        return NULL;
    }
    unsigned char *pixels = stbi_load_from_memory(bytes, (int)length, &w, &h, &c, 4);
    if (!pixels) {
        kba_fail(stbi_failure_reason());
        return NULL;
    }
    if (w < 1 || h < 1 || (uint64_t)w * (uint64_t)h * 4 > (uint64_t)limit) {
        stbi_image_free(pixels);
        kba_fail("decoded image exceeds memory limit");
        return NULL;
    }
    if (width)
        *width = w;
    if (height)
        *height = h;
    return pixels;
}

unsigned char *kba_png(const unsigned char *pixels, int32_t width, int32_t height, int64_t *length) {
    if (length)
        *length = 0;
    if (!pixels || !length || width < 1 || height < 1 || width > 4096 || height > 4096) {
        kba_fail("invalid atlas page");
        return NULL;
    }
    int bytes = 0;
    stbi_write_png_compression_level = 9;
    unsigned char *png = stbi_write_png_to_mem(pixels, width * 4, width, height, 4, &bytes);
    if (!png) {
        kba_fail("PNG encoding failed");
        return NULL;
    }
    *length = bytes;
    return png;
}
