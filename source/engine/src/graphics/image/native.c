#include "native.h"
#define STB_IMAGE_STATIC
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 16384
#include "stb_alloc.h"
#define STB_IMAGE_IMPLEMENTATION
#include "../../../vendor/stb/stb_image.h"

uint8_t *kimg_decode(const void *data, int32_t bytes, uint64_t limit, int32_t max_edge, int32_t *width, int32_t *height, uint64_t *length, int32_t *status) {
    if (!width || !height || !length || !status)
        return NULL;
    *width = *height = 0;
    *length = 0;
    *status = 1;
    int w = 0, h = 0, channels = 0;
    if (!data || bytes <= 0 || !stbi_info_from_memory(data, bytes, &w, &h, &channels) || w <= 0 || h <= 0)
        return NULL;
    uint64_t n = (uint64_t)w * (uint64_t)h * 4;
    *status = 2;
    if (!limit || n > limit || w > STBI_MAX_DIMENSIONS || h > STBI_MAX_DIMENSIONS)
        return NULL;
    *status = 3;
    uint8_t *pixels = stbi_load_from_memory(data, bytes, &w, &h, &channels, 4);
    if (!pixels)
        return NULL;
    int edge = w > h ? w : h;
    if (max_edge > 0 && max_edge < edge) {
        int scaled_w = w * max_edge / edge;
        int scaled_h = h * max_edge / edge;
        if (!scaled_w)
            scaled_w = 1;
        if (!scaled_h)
            scaled_h = 1;
        n = (uint64_t)scaled_w * scaled_h * 4;
        uint8_t *scaled = malloc((size_t)n);
        if (!scaled) {
            stbi_image_free(pixels);
            *status = 4;
            return NULL;
        }
        for (int y = 0; y < scaled_h; ++y) {
            int y0 = y * h / scaled_h, y1 = (y + 1) * h / scaled_h;
            for (int x = 0; x < scaled_w; ++x) {
                int x0 = x * w / scaled_w, x1 = (x + 1) * w / scaled_w;
                uint64_t count = (uint64_t)(y1 - y0) * (x1 - x0), sum[4] = {0, 0, 0, 0};
                for (int row = y0; row < y1; ++row) {
                    for (int column = x0; column < x1; ++column) {
                        const uint8_t *from = pixels + ((size_t)row * w + column) * 4;
                        for (int channel = 0; channel < 3; ++channel)
                            sum[channel] += (unsigned)from[channel] * from[3];
                        sum[3] += from[3];
                    }
                }
                uint8_t *to = scaled + ((size_t)y * scaled_w + x) * 4;
                for (int channel = 0; channel < 3; ++channel)
                    to[channel] = sum[3] ? (uint8_t)((sum[channel] + sum[3] / 2) / sum[3]) : 0;
                to[3] = (uint8_t)((sum[3] + count / 2) / count);
            }
        }
        stbi_image_free(pixels);
        pixels = scaled;
        w = scaled_w;
        h = scaled_h;
    }
    *width = w;
    *height = h;
    *length = n;
    *status = 0;
    return pixels;
}

void kimg_release(void *pixels) {
    stbi_image_free(pixels);
}

const char *kimg_message(int32_t status) {
    if (status == 1)
        return "invalid or incomplete image header";
    if (status == 2)
        return "decoded image exceeds byte or dimension limit";
    if (status == 4)
        return "insufficient memory to resize image";
    const char *reason = stbi_failure_reason();
    return reason ? reason : "image decode failed";
}
