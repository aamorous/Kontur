#ifndef KENGINE_FONT_NATIVE_H
#define KENGINE_FONT_NATIVE_H
#include <stdbool.h>
#include <stdint.h>

typedef struct kfont_glyph {
    int width, height, x, y;
    int ink_x0, ink_y0, ink_x1, ink_y1;
    float advance;
} kfont_glyph;
typedef struct kfont_vertex {
    float x, y, cx, cy, cx1, cy1;
    int kind;
} kfont_vertex;

void *kfont_open(const void *data, int size);
void kfont_close(void *font);
bool kfont_has(void *font, int code);
float kfont_ascent(void *font, float height);
float kfont_descent(void *font, float height);
float kfont_underline_position(void *font, float height);
float kfont_underline_thickness(void *font, float height);
float kfont_line_height(void *font, float height);
float kfont_em_scale(void *font);
float kfont_box_scale(void *font, float height);
float kfont_kern(void *font, int a, int b, float height);
void kfont_copy_field(uint8_t *output, const uint8_t *input, int output_stride,
                      int input_stride, int width, int height);
void kfont_shift_field(uint8_t *pixels, int count, int offset);
uint8_t *kfont_glyph_bitmap(void *font, int code, float height, kfont_glyph *glyph);
uint8_t *kfont_glyph_sdf(void *font, int code, float height, kfont_glyph *glyph);
void kfont_glyph_metrics(void *font, int code, float height, kfont_glyph *glyph);
kfont_vertex *kfont_outline(void *font, int code, float height, int *count);
void *kfont_vector_open(const void *data, int size);
kfont_vertex *kfont_vector_glyph(void *font, int code, int *count, float *advance);
uint8_t *kfont_rgba_decode(const void *png, int bytes, int *width, int *height);
uint8_t *kfont_atlas_decode(const void *png, int bytes, int *width, int *height);
void kfont_release(uint8_t *pixels);
#endif
