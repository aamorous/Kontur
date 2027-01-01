/* GL 2.1 / GLES 2 / WebGL 1 executor. No UBO, VAO, sampler objects or GL3 calls.
 * Streams are orphaned on upload, so GL retains storage referenced by old draws.
 * Optional native ARB_sync bounds flight slots; ES2 uses GL's implicit lifetime.
 * Flattened float UBOs are uniform vec4 arrays. Instancing has a CPU draw fallback. */
#if KL_ES
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#else
#define GL_GLEXT_PROTOTYPES 1
#include <GL/gl.h>
#include <GL/glext.h>
#ifndef GL_APIENTRY
#define GL_APIENTRY APIENTRY
#endif
#define glGenFramebuffers glGenFramebuffersEXT
#define glBindFramebuffer glBindFramebufferEXT
#define glDeleteFramebuffers glDeleteFramebuffersEXT
#define glFramebufferTexture2D glFramebufferTexture2DEXT
#define glFramebufferRenderbuffer glFramebufferRenderbufferEXT
#define glCheckFramebufferStatus glCheckFramebufferStatusEXT
#define glGenRenderbuffers glGenRenderbuffersEXT
#define glBindRenderbuffer glBindRenderbufferEXT
#define glRenderbufferStorage glRenderbufferStorageEXT
#define glDeleteRenderbuffers glDeleteRenderbuffersEXT
#define glGenerateMipmap glGenerateMipmapEXT
#endif
#include <math.h>
#define KG_PORTABLE_GENERATION_SEED 0x20000000u
#define KG_PORTABLE_SURFACE 1
#include "portable_cpu.h"
#if defined(_WIN32) && !KL_ES
#define KG_WINDOWS_GL_LEGACY 1
#include "windows_gl.h"
#endif
#ifdef KG_GL2_DISPATCH
#include "dispatch_gl2.h"
#endif
typedef struct kp_resource {
    GLuint buffer, texture, depth, program;
    unsigned char *instances;
    GLint uniforms[4];
    GLenum uniform_types[4];
    unsigned counts[4];
    GLint instance_uniforms[16];
    unsigned char attribute_slots[16], instance_rows[16], instance_columns[16];
    unsigned char instance_sources[16][4];
    unsigned linear, repeat, mipmaps, width, height, complete_mips;
} kp_resource;

typedef struct kp_frame {
    GLuint streams[4];
    void *fence;
    int pending;
} kp_frame;

typedef struct kp_device {
    kg_device *cpu;
    unsigned owner, frame_count, uniform_limit;
    kp_resource *resources[KG_KINDS];
    kp_frame frames[KG_MAX_FRAMES];
    void *window;
    uint32_t width, height;
    GLuint framebuffer;
    unsigned index32, npot, half, srgb, attributes;
#if defined(_WIN32) && !KL_ES
    int windows_gl_loaded;
#endif
    void *(GL_APIENTRY *fence)(GLenum, GLbitfield);
    GLenum(GL_APIENTRY *wait)(void *, GLbitfield, uint64_t);
    void(GL_APIENTRY *delete_sync)(void *);
} kp_device;

#include "portable_state.h"

static int kl_error(kp_device *v, const char *message) {
    GLenum e = glGetError();
    if (e == GL_NO_ERROR)
        return 1;
    char text[256];
    snprintf(text, sizeof text, "%s (GL2 0x%x)", message, e);
    return kg_fail(v->cpu, text);
}

static int kl_ext(const char *name) {
    const char *all = (const char *)glGetString(GL_EXTENSIONS), *p = all;
    if (!p)
        return 0;
    size_t n = strlen(name);
    while ((p = strstr(p, name))) {
        if ((p == all || p[-1] == ' ') && (!p[n] || p[n] == ' '))
            return 1;
        p += n;
    }
    return 0;
}

static int kp_initialize(kp_device *v) {
#if defined(_WIN32) && !KL_ES
    const char *load_error = kg_windows_gl_load(kg_loader);
    if (load_error)
        return kg_fail(v->cpu, load_error);
    v->windows_gl_loaded = 1;
#endif
    if (!glGetString(GL_VERSION))
        return kg_fail(v->cpu, "GL2/GLES2 context must be current");
#if !KL_ES
    if (!kl_ext("GL_EXT_framebuffer_object"))
        return kg_fail(v->cpu, "GL2 requires EXT_framebuffer_object");
#endif
    GLint size = 0, uniforms = 0, fragment = 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &size);
    glGetIntegerv(GL_MAX_VERTEX_UNIFORM_VECTORS, &uniforms);
#if !KL_ES
    /* Desktop GL2 exposes component counts rather than ES vector counts. */
    while (glGetError() != GL_NO_ERROR) {
    }
    glGetIntegerv(GL_MAX_VERTEX_UNIFORM_COMPONENTS, &uniforms);
    uniforms /= 4;
    glGetIntegerv(GL_MAX_FRAGMENT_UNIFORM_COMPONENTS, &fragment);
    fragment /= 4;
#else
    glGetIntegerv(GL_MAX_FRAGMENT_UNIFORM_VECTORS, &fragment);
#endif
    v->uniform_limit = (unsigned)(uniforms < fragment ? uniforms : fragment) * 16;
    GLint attributes = 0;
    glGetIntegerv(GL_MAX_VERTEX_ATTRIBS, &attributes);
    v->attributes = (unsigned)attributes;
    v->cpu->stats.uniform_alignment = 16;
    v->cpu->caps.max_texture_size = (unsigned)size;
    v->cpu->caps.render_target_y_up = 1;
    v->index32 = !KL_ES || kl_ext("GL_OES_element_index_uint");
    v->npot = !KL_ES || kl_ext("GL_OES_texture_npot");
    v->half = KL_ES ? kl_ext("GL_OES_vertex_half_float") : kl_ext("GL_ARB_half_float_vertex");
    v->srgb = KL_ES ? kl_ext("GL_EXT_sRGB") : kl_ext("GL_EXT_texture_sRGB");
    if (kl_ext("GL_EXT_texture_compression_s3tc"))
        v->cpu->caps.compressed_formats |= 4;
    if (kl_ext("GL_ARB_texture_compression_bptc"))
        v->cpu->caps.compressed_formats |= 8;
    if (kl_ext("GL_KHR_texture_compression_astc_ldr"))
        v->cpu->caps.compressed_formats |= 1;
    if (kl_ext("GL_OES_compressed_ETC2_RGBA8_texture"))
        v->cpu->caps.compressed_formats |= 2;
    v->window = (void *)1;
    v->width = v->height = (unsigned)size;
#if !defined(__EMSCRIPTEN__)
    if (kg_loader && kl_ext("GL_ARB_sync")) {
        v->fence = (void *(GL_APIENTRY *)(GLenum, GLbitfield))kg_loader("glFenceSync");
        v->wait = (GLenum(GL_APIENTRY *)(void *, GLbitfield, uint64_t))kg_loader("glClientWaitSync");
        v->delete_sync = (void(GL_APIENTRY *)(void *))kg_loader("glDeleteSync");
        if (!v->fence || !v->wait || !v->delete_sync)
            v->fence = NULL;
    }
#endif
    glGenFramebuffers(1, &v->framebuffer);
    for (unsigned n = 0; n < v->frame_count; n++)
        glGenBuffers(4, v->frames[n].streams);
    return kl_error(v, "initialize legacy buffers");
}

static int kp_poll(kg_device *d) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v)
        return 1;
    for (unsigned n = 0; n < v->frame_count; n++) {
        kp_frame *f = &v->frames[n];
        if (!f->pending)
            continue;
        if (f->fence) {
            GLenum result = v->wait(f->fence, 0, 0);
            if (result == 0x911B)
                continue; /* GL_TIMEOUT_EXPIRED */
            if (result == 0x911D) {
                d->lost = 1;
                return kg_fail(d, "GL2 fence failed");
            }
            v->delete_sync(f->fence);
            f->fence = NULL;
        }
        f->pending = 0;
        if (d->frames[n].serial > d->completed)
            d->completed = d->frames[n].serial;
    }
    return 1;
}

static void kp_wait_idle(kp_device *v) {
    if (v->window)
        glFinish();
    for (unsigned n = 0; n < v->frame_count; n++)
        if (v->frames[n].fence) {
            v->delete_sync(v->frames[n].fence);
            v->frames[n].fence = NULL;
        }
}

static void kp_shutdown(kp_device *v) {
#if defined(_WIN32) && !KL_ES
    if (!v->windows_gl_loaded)
        return;
#endif
    for (unsigned n = 0; n < v->frame_count; n++)
        glDeleteBuffers(4, v->frames[n].streams);
    glDeleteFramebuffers(1, &v->framebuffer);
}

static void kp_delete(kg_device *d, unsigned kind, kg_resource *cpu) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->resources[kind])
        return;
    kp_resource *r = kp_res(v, cpu, kind);
    glDeleteBuffers(1, &r->buffer);
    glDeleteTextures(1, &r->texture);
    glDeleteRenderbuffers(1, &r->depth);
    if (r->program)
        glDeleteProgram(r->program);
    free(r->instances);
    memset(r, 0, sizeof *r);
}

static int kp_make_buffer(kp_device *v, kp_resource *r, unsigned kind, const void *data, unsigned bytes) {
    if (kind == KG_INSTANCE) {
        r->instances = calloc(1, bytes);
        if (!r->instances)
            return kg_fail(v->cpu, "allocate instance fallback");
        if (data)
            memcpy(r->instances, data, bytes);
    } else {
        glGenBuffers(1, &r->buffer);
        GLenum target = kind == KG_INDEX ? GL_ELEMENT_ARRAY_BUFFER : GL_ARRAY_BUFFER;
        glBindBuffer(target, r->buffer);
        glBufferData(target, bytes, data, GL_STATIC_DRAW);
    }
    return kl_error(v, "create GL2 buffer");
}

static int kp_make_dynamic_buffer(kp_device *v, kp_resource *r, const void *data, unsigned bytes) {
    glGenBuffers(1, &r->buffer);
    glBindBuffer(GL_ARRAY_BUFFER, r->buffer);
    glBufferData(GL_ARRAY_BUFFER, bytes, data, GL_DYNAMIC_DRAW);
    return kl_error(v, "create dynamic GL2 vertex buffer");
}

static int kp_write_buffer(kp_device *v, kp_resource *r, unsigned offset, const void *data, unsigned bytes) {
    glBindBuffer(GL_ARRAY_BUFFER, r->buffer);
    glBufferSubData(GL_ARRAY_BUFFER, offset, bytes, data);
    return kl_error(v, "write GL2 vertex buffer");
}

static unsigned kl_pot(unsigned n) {
    unsigned p = 1;
    while (p < n)
        p *= 2;
    return p;
}

static int kp_make_texture(kp_device *v, kp_resource *r, unsigned w, unsigned h, unsigned format, const void *data,
                           unsigned bytes, unsigned levels) {
    (void)bytes;
    if (format == KG_DEPTH16) {
        if (data || levels != 1)
            return kg_fail(v->cpu, "legacy depth is an attachment, without upload or mipmaps");
        glGenRenderbuffers(1, &r->depth);
        glBindRenderbuffer(GL_RENDERBUFFER, r->depth);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT16, w, h);
        return kl_error(v, "create legacy depth");
    }
    if (format == KG_SRGBA8 && !v->srgb)
        return kg_fail(v->cpu, "legacy sRGB extension unavailable");
    glGenTextures(1, &r->texture);
    glBindTexture(GL_TEXTURE_2D, r->texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    unsigned char *resized = NULL;
    const unsigned char *src = data;
    /* ES2/WebGL1 clamp-only NPOT images are legal and must keep exact texels.
     * Only explicit mipmap preparation resamples to POT, once at loading.
     * Such prepared images can also use repeat; plain NPOT repeat is rejected
     * at binding rather than allocating or changing texels during draw. */
    if (KL_ES && !v->npot && data && levels == 0 && format <= KG_R8 && (kl_pot(w) != w || kl_pot(h) != h)) {
        unsigned nw = kl_pot(w), nh = kl_pot(h), channels = format == KG_R8 ? 1 : 4;
        resized = malloc((size_t)nw * nh * channels);
        if (!resized)
            return kg_fail(v->cpu, "resample legacy NPOT image");
        for (unsigned y = 0; y < nh; y++)
            for (unsigned x = 0; x < nw; x++) {
                float sx = ((float)x + .5f) * w / nw - .5f, sy = ((float)y + .5f) * h / nh - .5f;
                if (sx < 0)
                    sx = 0;
                if (sy < 0)
                    sy = 0;
                unsigned x0 = (unsigned)sx, y0 = (unsigned)sy, x1 = x0 + 1 < w ? x0 + 1 : x0,
                         y1 = y0 + 1 < h ? y0 + 1 : y0;
                float a = sx - x0, b = sy - y0;
                for (unsigned c = 0; c < channels; c++)
                    resized[((size_t)y * nw + x) * channels + c] =
                        (unsigned char)(((1 - a) * src[((size_t)y0 * w + x0) * channels + c] +
                                         a * src[((size_t)y0 * w + x1) * channels + c]) *
                                            (1 - b) +
                                        ((1 - a) * src[((size_t)y1 * w + x0) * channels + c] +
                                         a * src[((size_t)y1 * w + x1) * channels + c]) *
                                            b +
                                        .5f);
            }
        src = resized;
        w = nw;
        h = nh;
    }
    r->width = w;
    r->height = h;
    unsigned complete_levels = 1;
    for (unsigned size = w > h ? w : h; size > 1; size /= 2)
        ++complete_levels;
    r->complete_mips = !levels || levels == complete_levels;
    GLint unpack;
    glGetIntegerv(GL_UNPACK_ALIGNMENT, &unpack);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    unsigned block = format == KG_ASTC6 ? 6 : format == KG_ASTC8 ? 8
                                                                 : 4;
    GLenum compressed[] = {0x93B0, 0x93B4, 0x93B7, 0x9278, 0x83F3, 0x8E8C};
    GLenum pixel = format == KG_R8 ? GL_LUMINANCE : format == KG_SRGBA8 ? 0x8C42
                                                                        : GL_RGBA;
    for (unsigned n = 0; n < (levels ? levels : 1); n++) {
        size_t length = format >= KG_ASTC4 ? (size_t)((w + block - 1) / block) * ((h + block - 1) / block) * 16
                                           : (size_t)w * h * (format == KG_R8 ? 1 : 4);
        if (format >= KG_ASTC4)
            glCompressedTexImage2D(GL_TEXTURE_2D, n, compressed[format - KG_ASTC4], w, h, 0, (GLsizei)length, src);
        else
            glTexImage2D(GL_TEXTURE_2D, n, pixel, w, h, 0, !KL_ES && format == KG_SRGBA8 ? GL_RGBA : pixel,
                         GL_UNSIGNED_BYTE, src);
        if (src)
            src += length;
        w = w > 1 ? w / 2 : 1;
        h = h > 1 ? h / 2 : 1;
    }
    if (!levels)
        glGenerateMipmap(GL_TEXTURE_2D);
#if !KL_ES
    /* Unlike ES2, desktop GL can make a deliberately partial chain complete. */
    if (levels)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, levels - 1);
#endif
    glPixelStorei(GL_UNPACK_ALIGNMENT, unpack);
    free(resized);
    return kl_error(v, "create legacy texture");
}

static int kp_write_chunk(kp_device *v, kp_resource *r, const kg_upload_plan *plan, const uint8_t *pixels) {
    if (KL_ES && !v->npot && plan->levels > 1 && (kl_pot(r->width) != r->width || kl_pot(r->height) != r->height))
        return kg_fail(v->cpu, "streamed mipmaps require power-of-two dimensions on this device");
    glBindTexture(GL_TEXTURE_2D, r->texture);
    GLint unpack;
    glGetIntegerv(GL_UNPACK_ALIGNMENT, &unpack);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    for (unsigned i = 0; i < plan->count; ++i) {
        const kg_upload_rect *a = &plan->rects[i];
        glTexSubImage2D(GL_TEXTURE_2D, a->level, a->x, a->y, a->width, a->height, GL_RGBA, GL_UNSIGNED_BYTE, pixels + a->offset);
    }
    glPixelStorei(GL_UNPACK_ALIGNMENT, unpack);
    return kl_error(v, "stream legacy texture");
}

static int kp_make_sampler(kp_device *v, kp_resource *r, unsigned linear, unsigned repeat, unsigned mips) {
    (void)v;
    r->linear = linear;
    r->repeat = repeat;
    r->mipmaps = mips;
    return 1;
}

static GLuint kl_shader(kp_device *v, GLenum stage, const char *source, unsigned bytes) {
    if (!source || !bytes || bytes > INT_MAX) {
        kg_fail(v->cpu, "empty or oversized legacy shader");
        return 0;
    }
    const char instance_id[] = "gl_InstanceID";
    if (stage == GL_VERTEX_SHADER)
        for (unsigned n = 0; n + sizeof instance_id - 1 <= bytes; n++)
            if (!memcmp(source + n, instance_id, sizeof instance_id - 1)) {
                kg_fail(v->cpu, "legacy instancing requires explicit instance attributes, not gl_InstanceID");
                return 0;
            }
    GLuint shader = glCreateShader(stage);
    GLint count = (GLint)bytes, ok = 0;
    glShaderSource(shader, 1, &source, &count);
    glCompileShader(shader);
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char text[1024];
        glGetShaderInfoLog(shader, sizeof text, NULL, text);
        kg_fail(v->cpu, text);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

/* SPIRV-Cross emits canonical kg_attr_N declarations. CPU instancing already
 * issues one draw per instance; uniforms preserve those inputs without using
 * the eight vertex slots guaranteed by ES2. Only pipeline creation allocates. */
static int kl_identifier(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
}

/* A WebGL1 vertex pointer accepts unsigned shorts, but not half floats. Read
 * the same 16-bit storage as exact integer-valued floats and decode in GLSL.
 * This preserves packed mesh buffers and the public layout, without copies or
 * allocations during drawing. Native half attributes keep their hardware path. */
static char *kl_half_source(kp_device *v, const kg_pipeline_desc *p, char *source) {
    if (v->half)
        return source;
    unsigned half[16] = {0}, any = 0;
    for (unsigned a = 0; a < p->attr_count; a++)
        if (!p->attrs[a].instance && p->attrs[a].format == KG_HALF)
            any = half[p->attrs[a].location] = p->attrs[a].components;
    if (!any)
        return source;
    static const char helpers[] =
        "float kg_half_decode(float x,int n){float e=mod(floor(x/1024.0),32.0);float m=mod(x,1024.0);"
        "return (1.0-2.0*step(32768.0,x))*(e==0.0?m*exp2(-24.0):(m+1024.0)*exp2(e-25.0));}"
        "vec2 kg_half_decode(vec2 x,int n){return vec2(kg_half_decode(x.x,1),kg_half_decode(x.y,1));}"
        "vec3 kg_half_decode(vec3 x,int n){return vec3(kg_half_decode(x.x,1),kg_half_decode(x.y,1),kg_half_decode(x.z,1));}"
        "vec4 kg_half_decode(vec4 x,int n){return vec4(kg_half_decode(x.x,1),kg_half_decode(x.y,1),kg_half_decode(x.z,1),n==4?kg_half_decode(x.w,1):x.w);}";
    size_t length = strlen(source);
    if (length > (INT_MAX - sizeof helpers) / 4) {
        free(source);
        kg_fail(v->cpu, "oversized legacy half shader");
        return NULL;
    }
    size_t capacity = length * 4 + sizeof helpers;
    char *out = malloc(capacity);
    if (!out) {
        free(source);
        kg_fail(v->cpu, "allocate legacy half shader");
        return NULL;
    }
    size_t used = 0;
    unsigned declaration = 0, matrix = 0, inserted = 0;
    for (size_t i = 0; i < length;) {
        size_t start = i;
        unsigned token = 0;
        if (source[i] == '/' && i + 1 < length && source[i + 1] == '/') {
            while (i < length && source[i] != '\n')
                i++;
        } else if (source[i] == '/' && i + 1 < length && source[i + 1] == '*') {
            i += 2;
            while (i + 1 < length && !(source[i] == '*' && source[i + 1] == '/'))
                i++;
            i = i + 1 < length ? i + 2 : length;
        } else if (source[i] == '"') {
            i++;
            while (i < length && source[i] != '"') {
                if (source[i] == '\\' && i + 1 < length)
                    i++;
                i++;
            }
            if (i < length)
                i++;
        } else if (kl_identifier((unsigned char)source[i])) {
            token = 1;
            i++;
            while (i < length && kl_identifier((unsigned char)source[i]))
                i++;
        } else {
            if (source[i] == ';')
                declaration = matrix = 0;
            i++;
        }
        size_t size = i - start;
        if (token && size == 9 && !memcmp(source + start, "attribute", 9)) {
            declaration = 1;
            if (!inserted) {
                memcpy(out + used, helpers, sizeof helpers - 1);
                used += sizeof helpers - 1;
                inserted = 1;
            }
        }
        if (token && declaration && size >= 4 && !memcmp(source + start, "mat", 3))
            matrix = 1;
        unsigned decode = 0;
        if (token && size > 8 && !memcmp(source + start, "kg_attr_", 8)) {
            unsigned location = 0;
            size_t digit = start + 8;
            for (; digit < i && source[digit] >= '0' && source[digit] <= '9' && location < 16; digit++)
                location = location * 10 + (unsigned)(source[digit] - '0');
            if (digit == i && location < 16 && half[location]) {
                if (declaration && matrix) {
                    free(out);
                    free(source);
                    kg_fail(v->cpu, "legacy half matrix vertex inputs need a native half extension");
                    return NULL;
                }
                decode = declaration ? 0 : half[location];
            }
        }
        if (decode) {
            memcpy(out + used, "kg_half_decode(", 15);
            used += 15;
        }
        memcpy(out + used, source + start, size);
        used += size;
        if (decode) {
            out[used++] = ',';
            out[used++] = (char)('0' + decode);
            out[used++] = ')';
        }
    }
    out[used] = 0;
    free(source);
    return out;
}

static char *kl_instance_source(kp_device *v, const kg_pipeline_desc *p) {
    if (!p->vertex || !p->vertex_len || p->vertex_len > INT_MAX) {
        kg_fail(v->cpu, "empty or oversized legacy shader");
        return NULL;
    }
    char *source = malloc((size_t)p->vertex_len + 1);
    if (!source) {
        kg_fail(v->cpu, "allocate legacy shader inputs");
        return NULL;
    }
    memcpy(source, p->vertex, p->vertex_len);
    source[p->vertex_len] = 0;
    unsigned declaration = UINT32_MAX, instance = 0, vertex = 0;
    for (unsigned i = 0; i < p->vertex_len;) {
        if (source[i] == '/' && i + 1 < p->vertex_len && source[i + 1] == '/') {
            while (i < p->vertex_len && source[i] != '\n')
                i++;
        } else if (source[i] == '/' && i + 1 < p->vertex_len && source[i + 1] == '*') {
            i += 2;
            while (i + 1 < p->vertex_len && !(source[i] == '*' && source[i + 1] == '/'))
                i++;
            i = i + 1 < p->vertex_len ? i + 2 : p->vertex_len;
        } else if (source[i] == '"') {
            i++;
            while (i < p->vertex_len && source[i] != '"') {
                if (source[i] == '\\' && i + 1 < p->vertex_len)
                    i++;
                i++;
            }
            if (i < p->vertex_len)
                i++;
        } else if (kl_identifier((unsigned char)source[i])) {
            unsigned start = i++;
            while (i < p->vertex_len && kl_identifier((unsigned char)source[i]))
                i++;
            unsigned length = i - start;
            if (length == 9 && !memcmp(source + start, "attribute", 9)) {
                declaration = start;
                instance = vertex = 0;
            } else if (declaration != UINT32_MAX && length > 8 &&
                       !memcmp(source + start, "kg_attr_", 8)) {
                unsigned location = 0, digit = start + 8;
                for (; digit < i && source[digit] >= '0' && source[digit] <= '9' && location < 16; digit++)
                    location = location * 10 + (unsigned)(source[digit] - '0');
                if (digit == i && location < 16)
                    for (unsigned a = 0; a < p->attr_count; a++)
                        if (p->attrs[a].location == location) {
                            if (p->attrs[a].instance)
                                instance = 1;
                            else
                                vertex = 1;
                        }
            }
        } else {
            if (source[i] == ';' && declaration != UINT32_MAX) {
                if (instance && vertex) {
                    free(source);
                    kg_fail(v->cpu, "legacy vertex/instance inputs need separate declarations");
                    return NULL;
                }
                if (instance)
                    memcpy(source + declaration, "uniform  ", 9);
                declaration = UINT32_MAX;
            }
            i++;
        }
    }
    return kl_half_source(v, p, source);
}

static int kp_make_pipeline(kp_device *v, kp_resource *r, const kg_pipeline_desc *p) {
    unsigned slots = 0;
    for (unsigned location = 0; location < 16; location++) {
        r->instance_uniforms[location] = -1;
        for (unsigned n = 0; n < p->attr_count; n++)
            if (p->attrs[n].location == location && !p->attrs[n].instance)
                r->attribute_slots[n] = (unsigned char)slots++;
    }
    if (slots > v->attributes)
        return kg_fail(v->cpu, "too many per-vertex inputs for legacy GPU");
    for (unsigned n = 0; n < p->attr_count; n++)
        if (p->attrs[n].format == KG_UINT32)
            return kg_fail(v->cpu, "legacy vertex format/location unavailable");
    char *source = kl_instance_source(v, p);
    if (!source)
        return 0;
    GLuint vs = kl_shader(v, GL_VERTEX_SHADER, source, (unsigned)strlen(source)),
           fs = kl_shader(v, GL_FRAGMENT_SHADER, p->fragment, p->fragment_len);
    free(source);
    if (!vs || !fs) {
        if (vs)
            glDeleteShader(vs);
        if (fs)
            glDeleteShader(fs);
        return 0;
    }
    r->program = glCreateProgram();
    glAttachShader(r->program, vs);
    glAttachShader(r->program, fs);
    for (unsigned n = 0; n < p->attr_count; n++) {
        if (p->attrs[n].instance)
            continue;
        char name[32];
        unsigned location = p->attrs[n].location;
        snprintf(name, sizeof name, "kg_attr_%u", location);
        glBindAttribLocation(r->program, r->attribute_slots[n], name);
    }
    glLinkProgram(r->program);
    glDeleteShader(vs);
    glDeleteShader(fs);
    GLint ok = 0;
    glGetProgramiv(r->program, GL_LINK_STATUS, &ok);
    if (!ok) {
        char text[1024];
        glGetProgramInfoLog(r->program, sizeof text, NULL, text);
        return kg_fail(v->cpu, text);
    }
    kg_resource *cpu = &v->cpu->resources[KG_PIPE][r - v->resources[KG_PIPE]];
    for (unsigned b = 0; b < 4; b++)
        r->uniforms[b] = -1;
    GLint active = 0;
    glGetProgramiv(r->program, GL_ACTIVE_UNIFORMS, &active);
    for (unsigned n = 0; n < p->attr_count; n++) {
        if (!p->attrs[n].instance)
            continue;
        char name[32];
        snprintf(name, sizeof name, "kg_attr_%u", p->attrs[n].location);
        GLint loc = glGetUniformLocation(r->program, name);
        if (loc < 0)
            continue; /* optimized out, or another column of a matrix */
        for (GLint a = 0; a < active; a++) {
            char reflected[256];
            GLint size;
            GLenum type;
            glGetActiveUniform(r->program, a, sizeof reflected, NULL, &size, &type, reflected);
            if (glGetUniformLocation(r->program, reflected) != loc)
                continue;
            unsigned rows = type == GL_FLOAT ? 1 : type == GL_FLOAT_VEC2 || type == GL_FLOAT_MAT2 ? 2
                                               : type == GL_FLOAT_VEC3 || type == GL_FLOAT_MAT3   ? 3
                                               : type == GL_FLOAT_VEC4 || type == GL_FLOAT_MAT4   ? 4
                                                                                                  : 0;
            unsigned columns = type == GL_FLOAT_MAT2 ? 2 : type == GL_FLOAT_MAT3 ? 3
                                                       : type == GL_FLOAT_MAT4   ? 4
                                                                                 : 1;
            if (!rows || size != 1)
                return kg_fail(v->cpu, "legacy instance inputs require float scalars, vectors or square matrices");
            r->instance_sources[n][0] = (unsigned char)n;
            for (unsigned c = 1; c < columns; c++) {
                unsigned found = 0;
                for (unsigned b = 0; b < p->attr_count; b++)
                    if (p->attrs[b].instance && p->attrs[b].location == p->attrs[n].location + c) {
                        r->instance_sources[n][c] = (unsigned char)b;
                        found = 1;
                    }
                if (!found)
                    return kg_fail(v->cpu, "legacy instance matrix column missing");
            }
            r->instance_uniforms[n] = loc;
            r->instance_rows[n] = (unsigned char)rows;
            r->instance_columns[n] = (unsigned char)columns;
        }
    }
    for (unsigned n = 0; n < p->block_count; n++) {
        unsigned slot = p->blocks[n].slot;
        GLint loc = glGetUniformLocation(r->program, p->blocks[n].name);
        if (loc < 0)
            return kg_fail(v->cpu, "flattened uniform block missing");
        for (GLint a = 0; a < active; a++) {
            char name[256];
            GLint size;
            GLenum type;
            glGetActiveUniform(r->program, a, sizeof name, NULL, &size, &type, name);
            if (glGetUniformLocation(r->program, name) == loc) {
                if (type != GL_FLOAT_VEC4 && type != GL_INT_VEC4)
                    return kg_fail(v->cpu, "legacy flattened blocks require float/int vec4 arrays");
                r->uniform_types[slot] = type;
                r->counts[slot] = (unsigned)size;
            }
        }
        if (!r->counts[slot])
            return kg_fail(v->cpu, "legacy uniform reflection unavailable");
        r->uniforms[slot] = loc;
        cpu->uniform_min[slot] = r->counts[slot] * 16;
    }
    glUseProgram(r->program);
    for (unsigned n = 0; n < p->binding_count; n++) {
        GLint loc = glGetUniformLocation(r->program, p->bindings[n].name);
        if (loc < 0)
            return kg_fail(v->cpu, "legacy sampler uniform missing");
        glUniform1i(loc, n);
    }
    return kl_error(v, "create legacy pipeline");
}

static int kl_target(kp_device *v, kg_handle c, kg_handle z) {
    (void)z;
    kg_resource *r = kg_resource_get(v->cpu, c, KG_TEX, 0);
    return !r || r->format != KG_RGBA8 ? kg_fail(v->cpu, "legacy color attachments require RGBA8") : 1;
}

static int kl_draw(kp_device *v, const kg_draw *draw) {
    if (draw->index_size == 4 && !v->index32)
        return kg_fail(v->cpu, "32-bit indices require OES_element_index_uint");
    kg_resource *p = kg_resource_get(v->cpu, draw->pipeline, KG_PIPE, 0);
    if (!p)
        return 1;
    for (unsigned a = 0; a < p->pipeline.binding_count; a++) {
        kg_binding *b = &p->pipeline.bindings[a];
        kg_resource *t = kg_resource_get(v->cpu, draw->textures[b->texture_slot], KG_TEX, 0);
        if (t && t->format == KG_DEPTH16)
            return kg_fail(v->cpu, "legacy depth attachments cannot be sampled");
        if (KL_ES && t) {
            kp_resource *texture = kp_res(v, t, KG_TEX);
            kp_resource *sampler = kp_handle_resource(v, draw->samplers[b->sampler_slot], KG_SAMP);
            if (sampler && sampler->mipmaps && !texture->complete_mips)
                return kg_fail(v->cpu, "GLES2 mipmapped sampling requires a complete mip chain through 1x1");
        }
        for (unsigned n = 0; n < a; n++) {
            kg_binding *prev = &p->pipeline.bindings[n];
            if (draw->textures[prev->texture_slot] == draw->textures[b->texture_slot]) {
                kp_resource *a = kp_handle_resource(v, draw->samplers[prev->sampler_slot], KG_SAMP);
                kp_resource *s = kp_handle_resource(v, draw->samplers[b->sampler_slot], KG_SAMP);
                if (a && s && (a->linear != s->linear || a->repeat != s->repeat || a->mipmaps != s->mipmaps))
                    return kg_fail(v->cpu, "legacy texture cannot use conflicting samplers in one draw");
            }
        }
    }
    return 1;
}

static float kl_half(uint16_t h) {
    unsigned e = (h >> 10) & 31, m = h & 1023;
    float x = e == 0 ? ldexpf((float)m, -24) : e == 31 ? (m ? NAN : INFINITY)
                                                       : ldexpf((float)(m + 1024), (int)e - 25);
    return h & 32768 ? -x : x;
}

static int kp_execute(kp_device *v, kg_frame *cpu) {
    kp_frame *f = &v->frames[v->cpu->slot];
    for (unsigned k = 0; k < 4; k++)
        if (k != KG_UNIFORM && k != KG_INSTANCE && cpu->used[k]) {
            GLenum t = k == KG_INDEX ? GL_ELEMENT_ARRAY_BUFFER : GL_ARRAY_BUFFER;
            glBindBuffer(t, f->streams[k]);
            glBufferData(t, cpu->capacity[k], NULL, GL_STREAM_DRAW);
            glBufferSubData(t, 0, cpu->used[k], cpu->staging[k]);
        }
    glDisable(GL_CULL_FACE);
    glEnable(GL_SCISSOR_TEST);
    kg_pass pass = {0};
    kg_handle bound = 0;
    GLuint textures[8] = {0};
    uint32_t uniforms[4] = {UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
    unsigned enabled[16] = {0};
    for (unsigned n = 0; n < cpu->count; n++) {
        kg_command *c = &cpu->commands[cpu->order[n]];
        if (c->kind == 1) {
            pass = c->pass;
            kg_resource *t = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
            glBindFramebuffer(GL_FRAMEBUFFER, t ? v->framebuffer : 0);
            if (t) {
                kp_resource *color = kp_handle_resource(v, t->color, KG_TEX),
                            *z = t->depth ? kp_handle_resource(v, t->depth, KG_TEX) : NULL;
                glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, color->texture, 0);
                glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, z ? z->depth : 0);
                if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
                    return kg_fail(v->cpu, "legacy framebuffer incomplete");
            }
            glViewport(0, 0, pass.width, pass.height);
            glScissor(0, 0, pass.width, pass.height);
            glDepthMask(GL_TRUE);
            GLbitfield bits = 0;
            if (pass.color_load == KG_CLEAR) {
                glClearColor(pass.color[0], pass.color[1], pass.color[2], pass.color[3]);
                bits |= GL_COLOR_BUFFER_BIT;
            }
            if (pass.depth_load == KG_CLEAR) {
#if KL_ES
                glClearDepthf(pass.depth);
#else
                glClearDepth(pass.depth);
#endif
                bits |= GL_DEPTH_BUFFER_BIT;
            }
            if (bits)
                glClear(bits);
            bound = 0;
        } else if (c->kind == 2) {
            kg_draw *d = &c->draw;
            uint32_t box[4];
            if (!kp_scissor(d, &pass, box))
                continue;
            glScissor(box[0], pass.height - box[1] - box[3], box[2], box[3]);
            kg_resource *p = kg_resource_get(v->cpu, d->pipeline, KG_PIPE, 1);
            kp_resource *r = kp_res(v, p, KG_PIPE);
            kg_pipeline_desc *desc = &p->pipeline;
            if (bound != d->pipeline) {
                glUseProgram(r->program);
                if (desc->blend == KG_OPAQUE)
                    glDisable(GL_BLEND);
                else {
                    glEnable(GL_BLEND);
                    glBlendEquation(GL_FUNC_ADD);
                    glBlendFuncSeparate((desc->blend == KG_MULTIPLY || desc->blend == KG_LIGHT) ? GL_DST_COLOR : GL_SRC_ALPHA,
                                        (desc->blend == KG_ADD || desc->blend == KG_LIGHT) ? GL_ONE
                                        : desc->blend == KG_MULTIPLY                       ? GL_ZERO
                                                                                           : GL_ONE_MINUS_SRC_ALPHA,
                                        (desc->blend >= KG_ADD ? GL_ZERO : GL_ONE), desc->blend >= KG_ADD ? GL_ONE : GL_ONE_MINUS_SRC_ALPHA);
                }
                if (desc->cull == KG_CULL_NONE)
                    glDisable(GL_CULL_FACE);
                else {
                    glEnable(GL_CULL_FACE);
                    glFrontFace(GL_CCW);
                    glCullFace(desc->cull == KG_CULL_BACK ? GL_BACK : GL_FRONT);
                }
                if (desc->depth_test)
                    glEnable(GL_DEPTH_TEST);
                else
                    glDisable(GL_DEPTH_TEST);
                glDepthFunc(GL_LEQUAL);
                glDepthMask(desc->depth_write);
                bound = d->pipeline;
                for (unsigned s = 0; s < 4; s++)
                    uniforms[s] = UINT32_MAX;
                ++v->cpu->stats.state_changes;
            }
            for (unsigned b = 0; b < desc->block_count; b++) {
                unsigned s = desc->blocks[b].slot;
                if (uniforms[s] == d->uniform_offsets[s])
                    continue;
                if (r->uniform_types[s] == GL_INT_VEC4)
                    glUniform4iv(r->uniforms[s], r->counts[s],
                                 (const GLint *)(cpu->staging[KG_UNIFORM] + d->uniform_offsets[s]));
                else
                    glUniform4fv(r->uniforms[s], r->counts[s],
                                 (const GLfloat *)(cpu->staging[KG_UNIFORM] + d->uniform_offsets[s]));
                uniforms[s] = d->uniform_offsets[s];
            }
            for (unsigned b = 0; b < desc->binding_count; b++) {
                kg_binding *binding = &desc->bindings[b];
                kp_resource *tex = kp_handle_resource(v, d->textures[binding->texture_slot], KG_TEX),
                            *sam = kp_handle_resource(v, d->samplers[binding->sampler_slot], KG_SAMP);
                if (KL_ES && !v->npot && (kl_pot(tex->width) != tex->width || kl_pot(tex->height) != tex->height) &&
                    (sam->repeat || sam->mipmaps))
                    return kg_fail(v->cpu, "legacy NPOT texture requires clamp/no mipmaps; prepare mipmaps at loading for repeat");
                glActiveTexture(GL_TEXTURE0 + b);
                if (textures[b] != tex->texture) {
                    glBindTexture(GL_TEXTURE_2D, tex->texture);
                    textures[b] = tex->texture;
                }
                if (tex->linear != sam->linear || tex->repeat != sam->repeat || tex->mipmaps != sam->mipmaps) {
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER,
                                    sam->mipmaps ? (sam->linear ? GL_LINEAR_MIPMAP_LINEAR : GL_NEAREST_MIPMAP_NEAREST)
                                                 : (sam->linear ? GL_LINEAR : GL_NEAREST));
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, sam->linear ? GL_LINEAR : GL_NEAREST);
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, sam->repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, sam->repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
                    tex->linear = sam->linear;
                    tex->repeat = sam->repeat;
                    tex->mipmaps = sam->mipmaps;
                }
            }
            unsigned needed[16] = {0};
            for (unsigned a = 0; a < desc->attr_count; a++)
                if (!desc->attrs[a].instance)
                    needed[r->attribute_slots[a]] = 1;
            for (unsigned a = 0; a < 16; a++)
                if (enabled[a] != needed[a]) {
                    if (needed[a])
                        glEnableVertexAttribArray(a);
                    else
                        glDisableVertexAttribArray(a);
                    enabled[a] = needed[a];
                }
            for (unsigned a = 0; a < desc->attr_count; a++) {
                kg_attr *attr = &desc->attrs[a];
                if (attr->instance)
                    continue;
                glBindBuffer(GL_ARRAY_BUFFER,
                             d->vertices ? kp_handle_resource(v, d->vertices, KG_BUFF)->buffer : f->streams[KG_VERTEX]);
                glVertexAttribPointer(r->attribute_slots[a], attr->components,
                                      attr->format == KG_FLOAT  ? GL_FLOAT
                                      : attr->format == KG_HALF ? (v->half ? (KL_ES ? 0x8D61 : 0x140B) : GL_UNSIGNED_SHORT)
                                                                : GL_UNSIGNED_BYTE,
                                      attr->format == KG_UNORM8, desc->stride,
                                      (void *)(uintptr_t)(d->vertex_offset + attr->offset));
            }
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,
                         d->indices ? kp_handle_resource(v, d->indices, KG_BUFF)->buffer : f->streams[KG_INDEX]);
            for (unsigned instance = 0; instance < (d->instance_count ? d->instance_count : 1); instance++) {
                const unsigned char *data =
                    d->instances ? kp_handle_resource(v, d->instances, KG_BUFF)->instances : cpu->staging[KG_INSTANCE];
                for (unsigned a = 0; a < desc->attr_count; a++) {
                    kg_attr *attr = &desc->attrs[a];
                    if (!attr->instance || r->instance_uniforms[a] < 0)
                        continue;
                    unsigned rows = r->instance_rows[a], columns = r->instance_columns[a];
                    GLfloat packed[16];
                    for (unsigned c = 0; c < columns; c++) {
                        kg_attr *column = &desc->attrs[r->instance_sources[a][c]];
                        const unsigned char *src =
                            data + d->instance_offset + (size_t)instance * desc->instance_stride + column->offset;
                        GLfloat value[4] = {0, 0, 0, 1};
                        for (unsigned i = 0; i < column->components; i++) {
                            if (column->format == KG_FLOAT)
                                memcpy(&value[i], src + i * 4, 4);
                            else if (column->format == KG_HALF) {
                                uint16_t h;
                                memcpy(&h, src + i * 2, 2);
                                value[i] = kl_half(h);
                            } else
                                value[i] = src[i] / 255.f;
                        }
                        memcpy(packed + c * rows, value, rows * sizeof(GLfloat));
                    }
                    GLint loc = r->instance_uniforms[a];
                    if (columns == 2)
                        glUniformMatrix2fv(loc, 1, GL_FALSE, packed);
                    else if (columns == 3)
                        glUniformMatrix3fv(loc, 1, GL_FALSE, packed);
                    else if (columns == 4)
                        glUniformMatrix4fv(loc, 1, GL_FALSE, packed);
                    else if (rows == 1)
                        glUniform1fv(loc, 1, packed);
                    else if (rows == 2)
                        glUniform2fv(loc, 1, packed);
                    else if (rows == 3)
                        glUniform3fv(loc, 1, packed);
                    else
                        glUniform4fv(loc, 1, packed);
                }
                if (d->index_size)
                    glDrawElements(GL_TRIANGLES, d->count, d->index_size == 2 ? GL_UNSIGNED_SHORT : GL_UNSIGNED_INT,
                                   (void *)(uintptr_t)d->index_offset);
                else
                    glDrawArrays(GL_TRIANGLES, 0, d->count);
            }
            ++v->cpu->stats.state_changes;
        }
    }
    for (unsigned a = 0; a < 16; a++)
        if (enabled[a])
            glDisableVertexAttribArray(a);
    if (v->fence) {
        f->fence = v->fence(0x9117, 0);
        if (!f->fence)
            return kg_fail(v->cpu, "create legacy fence");
    }
    glFlush();
    return kl_error(v, "submit legacy frame");
}

#define KP_VALIDATE_TARGET kl_target
#define KP_VALIDATE_DRAW kl_draw
#include "portable_api.h"
