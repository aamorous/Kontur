#include "native.h"
#include <string.h>
/* GOST glyphs contain overlapping contours. Rasterizer 2's accumulated-area
 * coverage can cancel at those intersections (notably the upper-right join of
 * Cyrillic M), leaving a hole in the SDF. The winding rasterizer fills their
 * union before the distance transform. Baking is offline; draw cost is unchanged. */
#define STBTT_RASTERIZER_VERSION 1
#include <stdlib.h>
#define STBTT_malloc(sz, ctx) ((void)(ctx), calloc(1, (sz)))
#define STBTT_free(p, ctx) ((void)(ctx), free(p))
#define STB_TRUETYPE_IMPLEMENTATION
#include "../../../vendor/stb/stb_truetype.h"
#ifndef KONTUR_BUILDER_AMALGAMATION
#define STBI_ONLY_PNG
#define STBI_MAX_DIMENSIONS 4096
#define STB_IMAGE_STATIC
#include "../../graphics/image/stb_alloc.h"
#define STB_IMAGE_IMPLEMENTATION
#include "../../../vendor/stb/stb_image.h"
#endif

// Expose the stb_truetype rasterizer through its C ABI.
void *kfont_open(const void *data, int size) {
    if (size < 16)
        return NULL;
    int offset = stbtt_GetFontOffsetForIndex(data, 0);
    if (offset < 0 || offset >= size)
        return NULL;
    stbtt_fontinfo *font = calloc(1, sizeof(*font));
    if (!font)
        return NULL;
    if (!stbtt_InitFont(font, data, offset)) {
        free(font);
        return NULL;
    }
    return font;
}

void kfont_close(void *font) {
    free(font);
}

bool kfont_has(void *font, int code) {
    return stbtt_FindGlyphIndex(font, code) != 0;
}

float kfont_ascent(void *font, float height) {
    int ascent;
    stbtt_GetFontVMetrics(font, &ascent, NULL, NULL);
    return ascent * stbtt_ScaleForPixelHeight(font, height);
}

float kfont_descent(void *font, float height) {
    int descent; stbtt_GetFontVMetrics(font, NULL, &descent, NULL);
    return -descent * stbtt_ScaleForPixelHeight(font, height);
}
float kfont_underline_position(void *font, float height) {
    stbtt_fontinfo *info = font;
    int table = stbtt__find_table(info->data, info->fontstart, "post");
    return (table ? -ttSHORT(info->data + table + 8) : 75) * stbtt_ScaleForPixelHeight(font, height);
}
float kfont_underline_thickness(void *font, float height) {
    stbtt_fontinfo *info = font;
    int table = stbtt__find_table(info->data, info->fontstart, "post");
    return (table ? ttSHORT(info->data + table + 10) : 50) * stbtt_ScaleForPixelHeight(font, height);
}

float kfont_line_height(void *font, float height) {
    int a, d, g;
    stbtt_GetFontVMetrics(font, &a, &d, &g);
    return (a - d + g) * stbtt_ScaleForPixelHeight(font, height);
}

float kfont_box_scale(void *font, float height) {
    return stbtt_ScaleForPixelHeight(font, height);
}

float kfont_em_scale(void *font) {
    return stbtt_ScaleForMappingEmToPixels(font, 1.0f) /
           stbtt_ScaleForPixelHeight(font, 1.0f);
}

float kfont_kern(void *font, int a, int b, float height) {
    return stbtt_GetCodepointKernAdvance(font, a, b) * stbtt_ScaleForPixelHeight(font, height);
}

void kfont_copy_field(uint8_t *output, const uint8_t *input, int output_stride,
                      int input_stride, int width, int height) {
    for (int row = 0; row < height; row++)
        memcpy(output + row * output_stride, input + row * input_stride, (size_t)width);
}

void kfont_shift_field(uint8_t *pixels, int count, int offset) {
    for (int i = 0; i < count; i++) {
        int value = pixels[i] + offset;
        pixels[i] = (uint8_t)(value < 0 ? 0 : value > 255 ? 255 : value);
    }
}

/* Original font.odin distance field: rasterize the union of overlapping strokes
 * at 8x, then measure distance to ink/blank. Outline SDFs punch holes into GOST
 * intersections and trust incorrect italic glyph boxes. All work is load-time. */
static void kfont_edt_1d(const double *f, double *d, int n, int step, int *v, double *z) {
    int k = 0;
    v[0] = 0;
    z[0] = -1e30;
    z[1] = 1e30;
    for (int q = 1; q < n; q++) {
        double s;
        for (;;) {
            int p = v[k];
            s = ((f[q] + (double)q * q) - (f[p] + (double)p * p)) / (2.0 * (q - p));
            if (k == 0 || s > z[k])
                break;
            k--;
        }
        k++;
        v[k] = q;
        z[k] = s;
        z[k + 1] = 1e30;
    }
    k = 0;
    for (int q = step / 2; q < n; q += step) {
        while (z[k + 1] < q)
            k++;
        double dq = q - v[k];
        d[q / step] = dq * dq + f[v[k]];
    }
}

/* In a binary column the closest marked pixel is either above or below.
 * Keep just those distances at the rows actually sampled by the atlas.
 * Dimensions are bounded by 4096 * 8, so UINT16_MAX means no such pixel.
 * This also avoids converting full float rows with packed loads at the end
 * of a mapping, which can fault in the Android x86_64 software emulator. */
static void kfont_edt_columns(const uint8_t *fine, uint16_t *dist, int w, int h,
                              int step, bool ink) {
    for (int x = 0; x < w; x++) {
        int last = -1;
        for (int y = 0; y < h; y++) {
            if ((fine[y * w + x] >= 128) == ink)
                last = y;
            if (y % step == step / 2)
                dist[(y / step) * w + x] = last < 0 ? UINT16_MAX : (uint16_t)(y - last);
        }
        last = h;
        for (int y = h - 1; y >= 0; y--) {
            if ((fine[y * w + x] >= 128) == ink)
                last = y;
            if (y % step == step / 2 && last < h) {
                uint16_t *at = dist + (y / step) * w + x;
                if (last - y < *at)
                    *at = (uint16_t)(last - y);
            }
        }
    }
}

static int kfont_floor_div(int a, int b) {
    return a >= 0 ? a / b : -((-a + b - 1) / b);
}

static uint8_t *kfont_field(stbtt_fontinfo *info, int code, float scale, kfont_glyph *g) {
    enum {
        K = 8,
        PADDING = 8
    };

    stbtt_vertex *verts = NULL;
    int nv = stbtt_GetCodepointShape(info, code, &verts);
    if (nv <= 0) {
        stbtt_FreeShape(info, verts);
        return NULL;
    }
    float lo[2] = {1e9f, 1e9f}, hi[2] = {-1e9f, -1e9f};
    for (int i = 0; i < nv; i++) {
        stbtt_vertex a = verts[i];
        float pts[3][2] = {{a.x, a.y}, {a.cx, a.cy}, {a.cx1, a.cy1}};
        int n = a.type == STBTT_vcurve ? 2 : a.type == STBTT_vcubic ? 3
                                                                    : 1;
        for (int j = 0; j < n; j++)
            for (int axis = 0; axis < 2; axis++) {
                if (pts[j][axis] < lo[axis])
                    lo[axis] = pts[j][axis];
                if (pts[j][axis] > hi[axis])
                    hi[axis] = pts[j][axis];
            }
    }
    uint8_t *out = NULL, *fine = NULL;
    uint16_t *dist = NULL;
    double *f = NULL, *d = NULL, *z = NULL;
    int *v = NULL;
    if (hi[0] <= lo[0] || hi[1] <= lo[1])
        goto done;
    float s = scale * K;
    int x0 = (int)floorf(lo[0] * s), y0 = (int)floorf(-hi[1] * s);
    int x1 = (int)ceilf(hi[0] * s), y1 = (int)ceilf(-lo[1] * s);
    int fx0 = kfont_floor_div(x0, K) - PADDING, fy0 = kfont_floor_div(y0, K) - PADDING;
    int fw = -kfont_floor_div(-x1, K) + PADDING - fx0, fh = -kfont_floor_div(-y1, K) + PADDING - fy0;
    if (fw <= 0 || fh <= 0 || fw > 4096 || fh > 4096)
        goto done;
    int w = fw * K, h = fh * K;
    size_t count = (size_t)w * h;
    fine = calloc(count, 1);
    dist = calloc((size_t)w * fh, sizeof(*dist));
    f = malloc((size_t)w * sizeof(*f));
    d = calloc((size_t)fw, sizeof(*d));
    v = malloc((size_t)w * sizeof(*v));
    z = malloc((size_t)(w + 1) * sizeof(*z));
    if (!fine || !dist || !f || !d || !v || !z)
        goto done;
    stbtt__bitmap bitmap = {w, h, w, fine};
    stbtt_Rasterize(&bitmap, .35f, verts, nv, s, s, 0, 0, fx0 * K, fy0 * K, 1, NULL);
    out = malloc((size_t)fw * fh);
    if (!out)
        goto done;
    for (int ink = 0; ink <= 1; ink++) {
        kfont_edt_columns(fine, dist, w, h, K, ink != 0);
        for (int y = 0; y < fh; y++) {
            for (int x = 0; x < w; x++) {
                double dy = dist[y * w + x];
                f[x] = dy * dy;
            }
            kfont_edt_1d(f, d, w, K, v, z);
            for (int x = 0; x < fw; x++) {
                size_t at = (size_t)(y * K + K / 2) * w + x * K + K / 2;
                if ((fine[at] >= 128) == ink)
                    continue;
                float distance = (sqrtf((float)d[x]) - .5f) / K;
                float value = 128 + (ink ? -distance : distance) * (128.0f / PADDING);
                out[y * fw + x] = (uint8_t)(value < 0 ? 0 : value > 255 ? 255 : value);
            }
        }
    }
    g->width = fw;
    g->height = fh;
    g->x = fx0;
    g->y = fy0;
done:
    stbtt_FreeShape(info, verts);
    free(fine);
    free(dist);
    free(f);
    free(d);
    free(v);
    free(z);
    return out;
}

void kfont_glyph_metrics(void *font, int code, float height, kfont_glyph *glyph) {
    glyph->width = 0;
    glyph->height = 0;
    glyph->x = 0;
    glyph->y = 0;
    stbtt_GetCodepointBox(font, code, &glyph->ink_x0, &glyph->ink_y0,
                          &glyph->ink_x1, &glyph->ink_y1);
    int advance;
    stbtt_GetCodepointHMetrics(font, code, &advance, NULL);
    float scale = stbtt_ScaleForPixelHeight(font, height);
    glyph->advance = advance * scale;
}

uint8_t *kfont_glyph_bitmap(void *font, int code, float height, kfont_glyph *glyph) {
    kfont_glyph_metrics(font, code, height, glyph);
    float scale = stbtt_ScaleForPixelHeight(font, height);
    return stbtt_GetCodepointBitmap(font, scale, scale, code, &glyph->width,
                                    &glyph->height, &glyph->x, &glyph->y);
}

uint8_t *kfont_glyph_sdf(void *font, int code, float height, kfont_glyph *glyph) {
    kfont_glyph_metrics(font, code, height, glyph);
    return kfont_field(font, code, stbtt_ScaleForPixelHeight(font, height), glyph);
}

/* Keep exact line/quadratic/cubic commands once at font load. No TTF copy,
 * native font pointer or foreign allocation is retained by a drawing call. */
kfont_vertex *kfont_outline(void *font, int code, float height, int *count) {
    *count = 0;
    stbtt_vertex *source = NULL;
    int n = stbtt_GetCodepointShape(font, code, &source);
    if (n <= 0) {
        stbtt_FreeShape(font, source);
        return NULL;
    }
    kfont_vertex *out = malloc((size_t)n * sizeof(*out));
    if (!out) {
        stbtt_FreeShape(font, source);
        *count = -1;
        return NULL;
    }
    float scale = stbtt_ScaleForPixelHeight(font, height);
    for (int i = 0; i < n; ++i) {
        stbtt_vertex v = source[i];
        out[i] = (kfont_vertex){v.x * scale, -v.y * scale, v.cx * scale,
                               -v.cy * scale, v.cx1 * scale, -v.cy1 * scale, v.type};
    }
    stbtt_FreeShape(font, source);
    *count = n;
    return out;
}

/* Untrusted sfnt files use checked table ranges and checked glyph streams.
 * The bundled-font loader uses the full stb API; this path needs only glyf. */
typedef struct {
    const uint8_t *p;
    size_t n;
} kfont_slice;

typedef struct {
    stbtt_fontinfo stb;
    kfont_slice loca, glyf, cmap4, cmap12, metrics;
    unsigned units, metric_count;
} kfont_vector_face;

static unsigned kfont_be16(const uint8_t *p) {
    return (unsigned)p[0] * 256 + p[1];
}

static unsigned kfont_be32(const uint8_t *p) {
    return kfont_be16(p) * 65536u + kfont_be16(p + 2);
}

static int kfont_i16(const uint8_t *p) {
    unsigned n = kfont_be16(p);
    return n >= 32768 ? (int)n - 65536 : (int)n;
}

static kfont_slice kfont_table(kfont_slice font, const char *tag) {
    unsigned count = kfont_be16(font.p + 4);
    for (unsigned i = 0; i < count; ++i) {
        const uint8_t *p = font.p + 12 + i * 16;
        if (memcmp(p, tag, 4) != 0)
            continue;
        unsigned offset = kfont_be32(p + 8), length = kfont_be32(p + 12);
        if (offset <= font.n && length <= font.n - offset)
            return (kfont_slice){font.p + offset, length};
        break;
    }
    return (kfont_slice){0};
}

void *kfont_vector_open(const void *data, int size) {
    if (!data || size < 12 || size > 16 * 1024 * 1024)
        return NULL;
    kfont_slice font = {data, (size_t) size};
    unsigned version = kfont_be32(font.p);
    if ((version != 0x00010000u && version != 0x74727565u) ||
        kfont_be16(font.p + 4) > (font.n - 12) / 16)
        return NULL;
    kfont_slice head = kfont_table(font, "head"), hhea = kfont_table(font, "hhea");
    kfont_slice maxp = kfont_table(font, "maxp"), cmap = kfont_table(font, "cmap");
    kfont_vector_face v = {0};
    v.loca = kfont_table(font, "loca");
    v.glyf = kfont_table(font, "glyf");
    v.metrics = kfont_table(font, "hmtx");
    if (head.n < 54 || hhea.n < 36 || maxp.n < 6 || cmap.n < 4 || !v.glyf.n || !v.loca.p)
        return NULL;
    v.units = kfont_be16(head.p + 18);
    v.metric_count = kfont_be16(hhea.p + 34);
    unsigned glyphs = kfont_be16(maxp.p + 4), loc_format = kfont_be16(head.p + 50);
    if (v.units < 16 || v.units > 16384 || !v.metric_count || v.metric_count > glyphs ||
        v.metrics.n < v.metric_count * 4u || loc_format > 1 ||
        v.loca.n < (glyphs + 1u) * (loc_format ? 4u : 2u))
        return NULL;
    unsigned count = kfont_be16(cmap.p + 2);
    if (count > (cmap.n - 4) / 8)
        return NULL;
    for (unsigned i = 0; i < count; ++i) {
        const uint8_t *row = cmap.p + 4 + i * 8;
        unsigned platform = kfont_be16(row), encoding = kfont_be16(row + 2);
        unsigned offset = kfont_be32(row + 4);
        if ((platform != 0 && (platform != 3 || (encoding != 1 && encoding != 10))) ||
            offset > cmap.n - 4)
            continue;
        const uint8_t *p = cmap.p + offset;
        unsigned kind = kfont_be16(p);
        if (kind == 4 && cmap.n - offset >= 16) {
            unsigned n = kfont_be16(p + 2), segments = kfont_be16(p + 6) / 2;
            if (segments && n <= cmap.n - offset && n >= 16 + segments * 8)
                v.cmap4 = (kfont_slice){p, n};
        }
        if (kind == 12 && cmap.n - offset >= 16) {
            unsigned n = kfont_be32(p + 4);
            if (n >= 16 && n <= cmap.n - offset && kfont_be32(p + 12) <= (n - 16) / 12)
                v.cmap12 = (kfont_slice){p, n};
        }
    }
    if (!v.cmap4.n && !v.cmap12.n)
        return NULL;
    v.stb.data = (uint8_t *)data;
    v.stb.glyf = (int)(v.glyf.p - font.p);
    v.stb.loca = (int)(v.loca.p - font.p);
    v.stb.numGlyphs = (int)glyphs;
    v.stb.indexToLocFormat = (int)loc_format;
    kfont_vector_face *out = malloc(sizeof(*out));
    if (out)
        *out = v;
    return out;
}

static unsigned kfont_gid(const kfont_vector_face *v, unsigned code) {
    if (v->cmap12.n) {
        const uint8_t *p = v->cmap12.p;
        unsigned lo = 0, hi = kfont_be32(p + 12);
        while (lo < hi) {
            unsigned mid = lo + (hi - lo) / 2;
            const uint8_t *row = p + 16 + mid * 12;
            unsigned first = kfont_be32(row), last = kfont_be32(row + 4);
            if (code < first)
                hi = mid;
            else if (code > last)
                lo = mid + 1;
            else {
                unsigned start = kfont_be32(row + 8);
                return start < (unsigned)v->stb.numGlyphs ? start + code - first : 0;
            }
        }
    }
    if (!v->cmap4.n || code > 65535)
        return 0;
    const uint8_t *p = v->cmap4.p;
    unsigned n = kfont_be16(p + 6) / 2, lo = 0, hi = n;
    while (lo < hi) {
        unsigned mid = lo + (hi - lo) / 2;
        if (kfont_be16(p + 14 + 2 * mid) < code)
            lo = mid + 1;
        else
            hi = mid;
    }
    if (lo == n)
        return 0;
    unsigned first = kfont_be16(p + 16 + 2 * n + 2 * lo);
    unsigned delta = kfont_be16(p + 16 + 4 * n + 2 * lo);
    unsigned at = 16 + 6 * n + 2 * lo, offset = kfont_be16(p + at);
    if (code < first)
        return 0;
    if (!offset)
        return (code + delta) & 65535u;
    at += offset + 2 * (code - first);
    if (at > v->cmap4.n - 2)
        return 0;
    unsigned gid = kfont_be16(p + at);
    return gid ? (gid + delta) & 65535u : 0;
}

enum { KFONT_VECTOR_LIMIT = 2048 };

static bool kfont_simple_glyph(kfont_slice g, int contours) {
    if (contours > 256 || g.n < 12 + (size_t)contours * 2)
        return false;
    unsigned points = 0;
    for (int i = 0; i < contours; ++i) {
        unsigned end = kfont_be16(g.p + 10 + 2 * i) + 1;
        /* stb looks at the following point for an initial off-curve vertex. */
        if (end < points + 2 || end > 1024 || end + 2u * (unsigned)contours > KFONT_VECTOR_LIMIT)
            return false;
        points = end;
    }
    size_t at = 12 + (size_t)contours * 2;
    at += kfont_be16(g.p + at - 2);
    size_t coordinate_bytes = 0;
    while (points) {
        if (at >= g.n)
            return false;
        unsigned flag = g.p[at++], repeat = 1;
        if (flag & 8) {
            if (at >= g.n)
                return false;
            repeat += g.p[at++];
        }
        if (repeat > points)
            return false;
        points -= repeat;
        unsigned x = (flag & 2) ? 1 : (flag & 16) ? 0 : 2;
        unsigned y = (flag & 4) ? 1 : (flag & 32) ? 0 : 2;
        coordinate_bytes += repeat * (x + y);
    }
    return coordinate_bytes <= g.n - at;
}

static bool kfont_vector_append(const kfont_vector_face *v, unsigned gid, kfont_vertex *out,
                                int *count, unsigned *budget, unsigned depth) {
    if (depth >= 12 || !*budget || gid >= (unsigned)v->stb.numGlyphs)
        return false;
    --*budget;
    const bool wide = v->stb.indexToLocFormat != 0;
    const uint8_t *loc = v->loca.p + gid * (wide ? 4 : 2);
    unsigned first = wide ? kfont_be32(loc) : kfont_be16(loc) * 2;
    unsigned last = wide ? kfont_be32(loc + 4) : kfont_be16(loc + 2) * 2;
    if (first > last || last > v->glyf.n)
        return false;
    if (first == last)
        return true;
    kfont_slice g = {v->glyf.p + first, last - first};
    if (g.n < 10)
        return false;
    int contours = kfont_i16(g.p);
    if (!contours)
        return true;
    if (contours > 0) {
        if (!kfont_simple_glyph(g, contours))
            return false;
        stbtt_vertex *points = NULL;
        int n = stbtt_GetGlyphShape(&v->stb, (int)gid, &points);
        if (n <= 0 || n > KFONT_VECTOR_LIMIT - *count) {
            stbtt_FreeShape(&v->stb, points);
            return false;
        }
        for (int i = 0; i < n; ++i) {
            stbtt_vertex p = points[i];
            out[(*count)++] = (kfont_vertex){p.x, p.y, p.cx, p.cy, 0, 0, p.type};
        }
        stbtt_FreeShape(&v->stb, points);
        return true;
    }

    size_t at = 10;
    unsigned flag;
    do {
        if (g.n - at < 4)
            return false;
        flag = kfont_be16(g.p + at);
        unsigned child = kfont_be16(g.p + at + 2);
        at += 4;
        size_t args = flag & 1 ? 4 : 2;
        size_t transform = flag & 8 ? 2 : flag & 64 ? 4 : flag & 128 ? 8 : 0;
        if (!(flag & 2) || g.n - at < args + transform)
            return false;
        float x = (float)(args == 4 ? kfont_i16(g.p + at) : (int8_t)g.p[at]);
        float y = (float)(args == 4 ? kfont_i16(g.p + at + 2) : (int8_t)g.p[at + 1]);
        at += args;
        float a = 1, b = 0, c = 0, d = 1;
        if (transform) {
            a = kfont_i16(g.p + at) / 16384.0f;
            d = transform == 2 ? a : kfont_i16(g.p + at + transform - 2) / 16384.0f;
            if (transform == 8) {
                b = kfont_i16(g.p + at + 2) / 16384.0f;
                c = kfont_i16(g.p + at + 4) / 16384.0f;
            }
            if (flag & 0x0800) {
                float old_x = x;
                x = a * x + c * y;
                y = b * old_x + d * y;
            }
        }
        at += transform;
        int start = *count;
        if (!kfont_vector_append(v, child, out, count, budget, depth + 1))
            return false;
        for (int i = start; i < *count; ++i) {
            kfont_vertex *p = &out[i];
            float old_x = p->x, old_cx = p->cx;
            p->x = a * p->x + c * p->y + x;
            p->y = b * old_x + d * p->y + y;
            p->cx = a * p->cx + c * p->cy + x;
            p->cy = b * old_cx + d * p->cy + y;
        }
    } while (flag & 32);
    return true;
}

kfont_vertex *kfont_vector_glyph(void *font, int code, int *count, float *advance) {
    const kfont_vector_face *v = font;
    unsigned gid = kfont_gid(v, (unsigned)code);
    *count = -1;
    if (!gid || gid >= (unsigned)v->stb.numGlyphs)
        return NULL;
    kfont_vertex *out = malloc(KFONT_VECTOR_LIMIT * sizeof(*out));
    if (!out)
        return NULL;
    unsigned budget = 64;
    int n = 0;
    if (!kfont_vector_append(v, gid, out, &n, &budget, 0)) {
        free(out);
        return NULL;
    }
    const float em = 1.0f / v->units;
    for (int i = 0; i < n; ++i) {
        kfont_vertex *p = &out[i];
        p->x *= em;
        p->y *= -em;
        p->cx *= em;
        p->cy *= -em;
        if (fabsf(p->x) > 32 || fabsf(p->y) > 32 || fabsf(p->cx) > 32 || fabsf(p->cy) > 32) {
            free(out);
            return NULL;
        }
    }
    unsigned metric = gid < v->metric_count ? gid : v->metric_count - 1;
    *advance = kfont_be16(v->metrics.p + 4 * metric) * em;
    *count = n;
    return out;
}

uint8_t *kfont_rgba_decode(const void *png, int bytes, int *width, int *height) {
    int channels, w = 0, h = 0;
    if (!png || bytes <= 0 || !stbi_info_from_memory(png, bytes, &w, &h, &channels) || w <= 0 || h <= 0 || w > 4096 || h > 4096)
        return NULL;
    uint8_t *rgba = stbi_load_from_memory(png, bytes, &w, &h, &channels, 4);
    if (!rgba)
        return NULL;
    *width = w;
    *height = h;
    return rgba;
}

uint8_t *kfont_atlas_decode(const void *png, int bytes, int *width, int *height) {
    int w = 0, h = 0;
    uint8_t *rgba = kfont_rgba_decode(png, bytes, &w, &h);
    if (!rgba)
        return NULL;
    size_t count = (size_t)w * h;
    uint8_t *alpha = malloc(count);
    if (alpha)
        for (size_t i = 0; i < count; i++)
            alpha[i] = rgba[i * 4 + 3];
    stbi_image_free(rgba);
    if (!alpha)
        return NULL;
    *width = w;
    *height = h;
    return alpha;
}

void kfont_release(uint8_t *pixels) {
    stbtt_FreeSDF(pixels, NULL);
}
