/* Shared command encoder + one statically selected executor. This file is compiled once.
 * Allocation is restricted to open/resource creation; recording and submission never allocate. */
#include "native.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <limits.h>
#if !KG_NOOP
#define GL_GLEXT_PROTOTYPES 1
#if KG_GLES
#include <GLES3/gl3.h>
#else
#include <GL/glcorearb.h>
#ifdef _WIN32
#include "windows_gl.h"
#endif
#ifndef GL_APIENTRY
#define GL_APIENTRY APIENTRY
#endif
#endif
#endif
#if !KG_NOOP && defined(KG_ENABLE_EGL_STORAGE) && defined(__linux__) && !defined(__EMSCRIPTEN__)
#define KG_EGL_STORAGE 1
#include "egl_storage.h"
#else
#define KG_EGL_STORAGE 0
#endif
#define KG_MAX_DEVICES 4
#define KG_MAX_FRAMES 3
#define KG_KINDS 6
#define KG_BUFF 1
#define KG_TEX 2
#define KG_SAMP 3
#define KG_PIPE 4
#define KG_TARGET 5
#define KG_BAD_OFFSET UINT32_MAX
#ifndef KG_EXTERNAL_STAGING
#define KG_EXTERNAL_STAGING 0
#endif
#if !KG_NOOP
static GLenum kg_storage_target(unsigned stream) {
#ifdef __EMSCRIPTEN__
    /* WebGL permanently classifies index buffers at their first binding. */
    if (stream == KG_INDEX)
        return GL_ELEMENT_ARRAY_BUFFER;
#else
    (void)stream;
#endif
    return GL_COPY_WRITE_BUFFER;
}
#endif

/* Explicitly opt in only on executors with separate storage per flight
 * slot. GL, WebGPU and D3D11 already snapshot and order each write. */
#ifndef KG_DYNAMIC_SLOTS
#define KG_DYNAMIC_SLOTS 0
#endif
#if KG_DYNAMIC_SLOTS
#define KG_DIRTY_RANGES 128

typedef struct kg_dirty_range { uint32_t begin, end; } kg_dirty_range;
typedef struct kg_dynamic {
    unsigned char *data;
    kg_dirty_range ranges[KG_MAX_FRAMES][KG_DIRTY_RANGES];
    unsigned count[KG_MAX_FRAMES];
    unsigned index;
    struct kg_dynamic *next[KG_MAX_FRAMES], **link[KG_MAX_FRAMES];
} kg_dynamic;

/* Each dirty buffer occurs at most once on each slot's list. Removing a
 * resource unlinks it even if that slot has not yet been reacquired. */
static void kg_dirty_remove(kg_dynamic *b, unsigned slot) {
    kg_dynamic **link = b->link[slot];
    if (!link) return;
    kg_dynamic *next = b->next[slot];
    *link = next;
    if (next) next->link[slot] = link;
    b->link[slot] = NULL;
    b->next[slot] = NULL;
    b->count[slot] = 0;
}
#endif

typedef struct kg_resource {
    /* refs retains native attachments; live_refs only blocks logical deletion
     * while an application-visible target still owns the texture. */
    uint32_t generation, live, retired, refs, next_retired, live_refs;
    uint64_t used;
    uint32_t id, vao[KG_MAX_FRAMES], kind, bytes, width, height, format;
    uint32_t upload_next; /* Nonzero only while an RGBA8 upload is incomplete. */
#if KG_EGL_STORAGE
    kg_storage_job *storage;
#endif
#if KG_DYNAMIC_SLOTS
    kg_dynamic *dynamic;
#else
    unsigned dynamic;
#endif
    kg_handle color, depth;
    kg_pipeline_desc pipeline;
    uint32_t uniform_min[4];
} kg_resource;

typedef struct kg_command {
    uint32_t kind;
#if KG_VK_CACHE
    uint32_t indirect;
#endif
    kg_pass pass;
    kg_draw draw;
} kg_command;

typedef struct kg_frame {
    /* One fixed arena per flight slot. Never repurpose it before its fence signals. */
    unsigned char *memory;
    size_t reserved, active;
    unsigned char *staging[4];
    uint32_t capacity[4], used[4], buffers[4];
    kg_command *commands;
    uint32_t *order, *scratch;
    uint32_t count;
    uint64_t serial;
#if !KG_NOOP
    GLsync fence;
    GLuint timer[2];
#if KG_GLES
    GLuint uniform_blocks[4];
#endif
    int timer_pending;
    uint64_t timer_serial;
#endif
} kg_frame;

typedef struct kg_device {
    uint32_t generation, owner, recording, in_pass, failed, lost, retired;
    kg_config config;
    kg_resource *resources[KG_KINDS];
#if KG_DYNAMIC_SLOTS
    kg_dynamic *dirty[KG_MAX_FRAMES];
#endif
    kg_frame frames[KG_MAX_FRAMES];
    uint32_t slot, program_binary;
    uint64_t submitted, completed, pending_upload_bytes;
    kg_stats stats;
    kg_caps caps;
    int profiling, profiler_on;
    unsigned timing_users;
#if !KG_NOOP
    void(GL_APIENTRY *tex_storage)(GLenum, GLsizei, GLenum, GLsizei, GLsizei);
#if KG_EGL_STORAGE
    kg_storage_queue *storage;
    int storage_tried;
#endif
    void(GL_APIENTRY *timer_counter)(GLuint, GLenum);
    void(GL_APIENTRY *timer_result)(GLuint, GLenum, GLuint64 *);
#if KG_GLES
    uint32_t uniform_block_bytes;
#endif
#endif
    char error[1024];
    kg_handle current_target;
} kg_device;

#include "program_cache.h"
static kg_proc_loader kg_loader;

void kg_set_gl_loader(kg_proc_loader loader) {
    kg_loader = loader;
}

static kg_device *kg_devices[KG_MAX_DEVICES];
#ifndef KG_GENERATION_SEED
#define KG_GENERATION_SEED 0
#endif
static uint32_t kg_generation = KG_GENERATION_SEED;
static const char *kg_last_error = "invalid or stale device handle";
static char kg_last_error_text[1024];

static kg_device *kg_device_get(kg_handle h) {
    uint32_t slot = (uint32_t)h;
    if (!slot || slot > KG_MAX_DEVICES)
        return NULL;
    kg_device *d = kg_devices[slot - 1];
    return d && d->generation == (uint32_t)(h >> 32) ? d : NULL;
}

static uint32_t kg_next_generation(void) {
    if (++kg_generation == 0)
        ++kg_generation;
    return kg_generation;
}

static int kg_fail(kg_device *d, const char *s) {
    if (d) {
        snprintf(d->error, sizeof d->error, "%s", s);
        if (d->recording)
            d->failed = 1;
    } else {
        snprintf(kg_last_error_text, sizeof kg_last_error_text, "%s", s);
        kg_last_error = kg_last_error_text;
    }
    return 0;
}
#if !KG_NOOP
static int kg_gl_result(kg_device *d, const char *operation) {
    GLenum error = glGetError();
    if (error == GL_NO_ERROR)
        return 1;
    snprintf(d->error, sizeof d->error, "%s (GL 0x%x)", operation, error);
    return 0;
}
#if KG_GLES
static int kg_gl_has_extension(const char *extensions, const char *name) {
    size_t length = strlen(name);
    if (!extensions)
        return 0;
    for (const char *p = extensions; (p = strstr(p, name)) != NULL; p += length)
        if ((p == extensions || p[-1] == ' ') && (p[length] == ' ' || !p[length]))
            return 1;
    return 0;
}

static int kg_prepare_uniform_bindings(kg_device *d) {
    /* Android 10's ES 3.0 emulator translator queries an ES 3.1 limit inside
     * glBindBufferRange, leaving INVALID_ENUM even for a valid uniform range.
     * Probe after stream allocation has passed its own error check. */
    glBindBufferRange(GL_UNIFORM_BUFFER, 0, d->frames[0].buffers[KG_UNIFORM], 0, 1);
    GLenum error = glGetError();
    glBindBufferBase(GL_UNIFORM_BUFFER, 0, 0);
    if (error == GL_NO_ERROR)
        return kg_gl_result(d, "GPU uniform range probe failed");
    if (error != GL_INVALID_ENUM) {
        snprintf(d->error, sizeof d->error, "GPU uniform range probe failed (GL 0x%x)", error);
        return 0;
    }
    GLint limit = 0;
    glGetIntegerv(GL_MAX_UNIFORM_BLOCK_SIZE, &limit);
    if (limit <= 0)
        return kg_fail(d, "GPU has no usable uniform block size");
    d->uniform_block_bytes = d->config.uniform_bytes < (uint32_t)limit ? d->config.uniform_bytes : (uint32_t)limit;
    for (unsigned i = 0; i < d->config.frames; i++) {
        kg_frame *f = &d->frames[i];
        glDeleteBuffers(1, &f->buffers[KG_UNIFORM]);
        f->buffers[KG_UNIFORM] = 0;
        glGenBuffers(4, f->uniform_blocks);
        for (unsigned slot = 0; slot < 4; slot++) {
            glBindBuffer(GL_UNIFORM_BUFFER, f->uniform_blocks[slot]);
            glBufferData(GL_UNIFORM_BUFFER, d->uniform_block_bytes, NULL, GL_STREAM_DRAW);
        }
    }
    return kg_gl_result(d, "GPU uniform block allocation failed");
}
#endif
#endif
static kg_handle kg_resource_handle(kg_device *d, unsigned kind, unsigned i) {
    return ((uint64_t)d->resources[kind][i].generation << 32) | (d->owner << 24) | (kind << 16) | (i + 1);
}

static kg_resource *kg_resource_get(kg_device *d, kg_handle h, unsigned kind, int retired) {
    unsigned i = (uint32_t)h & 65535;
    if (!d || !i || i > d->config.resources || ((h >> 24) & 255) != d->owner || ((h >> 16) & 255) != kind)
        return NULL;
    kg_resource *r = &d->resources[kind][i - 1];
    if (r->generation != (uint32_t)(h >> 32) || (!r->live && !(retired && r->retired)))
        return NULL;
    return r;
}

static int kg_poll(kg_device *d);

static void kg_memory_add(kg_device *d, kg_frame *f, size_t bytes) {
    f->active += bytes;
    d->stats.arena_used += bytes;
    if (d->stats.arena_used > d->stats.arena_peak)
        d->stats.arena_peak = d->stats.arena_used;
}

static kg_handle kg_new_resource(kg_device *d, unsigned kind, kg_resource **out) {
    if (d->recording) {
        kg_fail(d, "create resources before begin_frame");
        return 0;
    }
    if (!kg_poll(d))
        return 0;
    for (unsigned i = 0; i < d->config.resources; i++) {
        kg_resource *r = &d->resources[kind][i];
        if (!r->live && !r->retired) {
            memset(r, 0, sizeof *r);
            r->generation = kg_next_generation();
            r->live = 1;
            *out = r;
            return kg_resource_handle(d, kind, i);
        }
    }
    kg_fail(d, "resource pool exhausted");
    return 0;
}

static void kg_release_live_attachments(kg_device *d, kg_resource *r) {
    kg_resource *c = kg_resource_get(d, r->color, KG_TEX, 1), *z = kg_resource_get(d, r->depth, KG_TEX, 1);
    if (c && c->live_refs)
        --c->live_refs;
    if (z && z->live_refs)
        --z->live_refs;
}

static void kg_delete_resource(kg_device *d, unsigned kind, kg_resource *r) {
#if KG_EGL_STORAGE
    if (r->storage)
        kg_storage_take(d->storage, &r->storage, &r->id, 1);
#endif
    if (kind == KG_TARGET) {
        /* Creation failure and device shutdown can delete a still-live target. */
        if (r->live)
            kg_release_live_attachments(d, r);
        kg_resource *c = kg_resource_get(d, r->color, KG_TEX, 1), *z = kg_resource_get(d, r->depth, KG_TEX, 1);
        if (c && c->refs)
            --c->refs;
        if (z && z->refs)
            --z->refs;
    }
#if !KG_NOOP
    if (kind == KG_BUFF)
        glDeleteBuffers(1, &r->id);
    else if (kind == KG_TEX)
        glDeleteTextures(1, &r->id);
    else if (kind == KG_SAMP)
        glDeleteSamplers(1, &r->id);
    else if (kind == KG_PIPE) {
        glDeleteProgram(r->id);
        glDeleteVertexArrays(d->config.frames, r->vao);
    } else if (kind == KG_TARGET)
        glDeleteFramebuffers(1, &r->id);
#endif
#ifdef KG_EXTERNAL_DESTROY
    KG_EXTERNAL_DESTROY(d, kind, r);
#endif
#if KG_DYNAMIC_SLOTS
    if (r->dynamic) {
        for (unsigned s = 0; s < d->config.frames; s++)
            kg_dirty_remove(r->dynamic, s);
        free(r->dynamic->data);
        free(r->dynamic);
        r->dynamic = NULL;
    }
#endif
    r->live = r->retired = 0;
}

static void kg_collect(kg_device *d) {
    int released_target;
    do {
        released_target = 0;
        uint32_t *link = &d->retired;
        while (*link) {
            uint32_t kind = *link >> 16, index = (*link & 65535) - 1;
            kg_resource *r = &d->resources[kind][index];
            if (!r->refs && r->used <= d->completed) {
                *link = r->next_retired;
                kg_delete_resource(d, kind, r);
                if (kind == KG_TARGET)
                    released_target = 1;
            } else
                link = &r->next_retired;
        }
        /* Textures may precede their retired targets. Drain attachments unlocked
         * in this pass in the same poll; targets only depend on textures, so
         * this takes at most two scans, without restarting after every target. */
    } while (released_target && d->retired);
}

static int kg_poll(kg_device *d) {
#if !KG_NOOP
#if KG_GLES
    int checked_disjoint = 0;
#endif
    for (unsigned i = 0; i < d->config.frames; i++) {
        kg_frame *f = &d->frames[i];
        if (f->fence) {
            GLenum ready = glClientWaitSync(f->fence, 0, 0); /* never stall CPU */
            if (ready == GL_WAIT_FAILED) {
                d->lost = 1;
                return kg_fail(d, "GPU fence failed; recreate device");
            }
            if (ready == GL_ALREADY_SIGNALED || ready == GL_CONDITION_SATISFIED) {
                glDeleteSync(f->fence);
                f->fence = NULL;
                if (f->serial > d->completed)
                    d->completed = f->serial;
            }
        }
        /* Timer availability is independent of fence lifetime. */
        if (f->timer_pending) {
            GLuint ready_query = 0;
            glGetQueryObjectuiv(f->timer[1], GL_QUERY_RESULT_AVAILABLE, &ready_query);
#if KG_GLES
            /* GL_GPU_DISJOINT_EXT is context-wide and may clear on read.
             * Discard every outstanding interval after a clock reset. */
            if (ready_query && !checked_disjoint) {
                GLint disjoint = 0;
                glGetIntegerv(0x8FBB, &disjoint);
                checked_disjoint = 1;
                if (disjoint) {
                    d->stats.gpu_ns = -1;
                    d->stats.gpu_frame = 0;
                    for (unsigned j = 0; j < d->config.frames; j++)
                        d->frames[j].timer_pending = 0;
                }
            }
#endif
            if (ready_query && f->timer_pending) {
                GLuint64 a = 0, b = 0;
                d->timer_result(f->timer[0], GL_QUERY_RESULT, &a);
                d->timer_result(f->timer[1], GL_QUERY_RESULT, &b);
                if (f->timer_serial > d->stats.gpu_frame && b >= a && b - a <= INT64_MAX) {
                    d->stats.gpu_ns = (int64_t)(b - a);
                    d->stats.gpu_frame = f->timer_serial;
                }
                f->timer_pending = 0;
            }
        }
    }
#else
#ifdef KG_EXTERNAL_POLL
    if (!KG_EXTERNAL_POLL(d))
        return 0;
#else
    d->completed = d->submitted;
#endif
#endif
    kg_collect(d);
    return 1;
}

kg_handle kg_open(kg_config c) {
    if (c.frames < 2 || c.frames > 3 || !c.resources || c.resources > 65535 || !c.commands || c.commands > 1000000 || !c.vertex_bytes || !c.index_bytes || !c.uniform_bytes || !c.instance_bytes || c.vertex_bytes > INT_MAX || c.index_bytes > INT_MAX || c.uniform_bytes > INT_MAX || c.instance_bytes > INT_MAX) {
        kg_last_error = "invalid device capacities (frames: 2..3, resources: 1..65535)";
        return 0;
    }
    unsigned slot = 0;
    while (slot < KG_MAX_DEVICES && kg_devices[slot])
        ++slot;
    if (slot == KG_MAX_DEVICES) {
        kg_last_error = "device pool exhausted";
        return 0;
    }
#if !KG_NOOP
#if defined(_WIN32) && !KG_GLES
    const char *load_error = kg_windows_gl_load(kg_loader);
    if (load_error) {
        kg_last_error = load_error;
        return 0;
    }
#endif
    if (!glGetString(GL_VERSION)) {
        kg_last_error = "make a GL 3.3 / GLES 3.0 context current before gfx.open";
        return 0;
    }
#endif
    kg_device *d = calloc(1, sizeof *d);
    if (!d)
        return 0;
    d->owner = slot + 1;
    d->generation = kg_next_generation();
    d->config = c;
    d->stats.gpu_ns = -1;
    d->stats.uniform_alignment = 16;
    kg_handle handle = ((uint64_t)d->generation << 32) | (slot + 1);
    kg_devices[slot] = d;
#if KG_NOOP
    d->caps.compressed_formats = 15;
    d->caps.max_texture_size = 16384;
#else
    d->caps.render_target_y_up = 1;
    d->caps.timestamp_queries = !KG_GLES;
    GLint tex_limit = 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &tex_limit);
    d->caps.max_texture_size = tex_limit > 0 ? (uint32_t)tex_limit : 0;
    GLint cap_major = 0, cap_minor = 0;
    glGetIntegerv(GL_MAJOR_VERSION, &cap_major);
    glGetIntegerv(GL_MINOR_VERSION, &cap_minor);
    if (KG_GLES || cap_major > 4 || (cap_major == 4 && cap_minor >= 3))
        d->caps.compressed_formats |= 2;
    if (!KG_GLES && (cap_major > 4 || (cap_major == 4 && cap_minor >= 2)))
        d->caps.compressed_formats |= 8;
#if KG_GLES
    d->tex_storage = glTexStorage2D;
    /* GLES retains the space-separated list. Older Android translators can
     * advertise a valid GL_NUM_EXTENSIONS while glGetStringi fails after index
     * zero. One string query also avoids a driver call for every extension. */
    const char *cap_extensions = (const char *)glGetString(GL_EXTENSIONS);
    if (kg_gl_has_extension(cap_extensions, "GL_KHR_texture_compression_astc_ldr") || kg_gl_has_extension(cap_extensions, "GL_KHR_texture_compression_astc_hdr"))
        d->caps.compressed_formats |= 1;
    if (kg_gl_has_extension(cap_extensions, "GL_EXT_texture_compression_s3tc") || kg_gl_has_extension(cap_extensions, "GL_EXT_texture_compression_dxt5"))
        d->caps.compressed_formats |= 4;
    if (kg_gl_has_extension(cap_extensions, "GL_ARB_texture_compression_bptc"))
        d->caps.compressed_formats |= 8;
#else
    int immutable = cap_major > 4 || (cap_major == 4 && cap_minor >= 2);
    GLint cap_count = 0;
    glGetIntegerv(GL_NUM_EXTENSIONS, &cap_count);
    for (GLint i = 0; i < cap_count; i++) {
        const char *ext = (const char *)glGetStringi(GL_EXTENSIONS, i);
        if (!ext)
            continue;
        if (!strcmp(ext, "GL_KHR_texture_compression_astc_ldr") || !strcmp(ext, "GL_KHR_texture_compression_astc_hdr"))
            d->caps.compressed_formats |= 1;
        if (!strcmp(ext, "GL_ARB_ES3_compatibility"))
            d->caps.compressed_formats |= 2;
        if (!strcmp(ext, "GL_ARB_texture_storage"))
            immutable = 1;
        if (!strcmp(ext, "GL_EXT_texture_compression_s3tc") || !strcmp(ext, "GL_EXT_texture_compression_dxt5"))
            d->caps.compressed_formats |= 4;
        if (!strcmp(ext, "GL_ARB_texture_compression_bptc"))
            d->caps.compressed_formats |= 8;
    }
    if (immutable && kg_loader)
        d->tex_storage = (void(GL_APIENTRY *)(GLenum, GLsizei, GLenum, GLsizei, GLsizei))kg_loader("glTexStorage2D");
#endif
#if KG_GLES
    if (kg_loader) {
        int supported = kg_gl_has_extension(cap_extensions, "GL_EXT_disjoint_timer_query");
        if (supported) {
            d->timer_counter = (void(GL_APIENTRY *)(GLuint, GLenum))kg_loader("glQueryCounterEXT");
            d->timer_result = (void(GL_APIENTRY *)(GLuint, GLenum, GLuint64 *))kg_loader("glGetQueryObjectui64vEXT");
            void(GL_APIENTRY * query_iv)(GLenum, GLenum, GLint *) = (void(GL_APIENTRY *)(GLenum, GLenum, GLint *))kg_loader("glGetQueryivEXT");
            GLint bits = 0;
            if (query_iv)
                query_iv(0x8E28, 0x8864, &bits);
            d->caps.timestamp_queries = d->timer_counter && d->timer_result && bits > 0;
        }
    }
#else
    d->timer_counter = glQueryCounter;
    d->timer_result = glGetQueryObjectui64v;
    GLint timer_bits = 0;
    glGetQueryiv(GL_TIMESTAMP, GL_QUERY_COUNTER_BITS, &timer_bits);
    d->caps.timestamp_queries = timer_bits > 0;
#endif
    GLint alignment = 0;
    glGetIntegerv(GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT, &alignment);
    if (alignment > 0)
        d->stats.uniform_alignment = (uint32_t)alignment;
    glDisable(GL_CULL_FACE);
    glDisable(GL_STENCIL_TEST);
    glDisable(GL_RASTERIZER_DISCARD);
    glDisable(GL_SAMPLE_ALPHA_TO_COVERAGE);
    glDisable(GL_SAMPLE_COVERAGE);
#ifndef __EMSCRIPTEN__
    int binary_cap = KG_GLES;
#if !KG_GLES
    GLint major = 0, minor = 0, extensions = 0;
    glGetIntegerv(GL_MAJOR_VERSION, &major);
    glGetIntegerv(GL_MINOR_VERSION, &minor);
    glGetIntegerv(GL_NUM_EXTENSIONS, &extensions);
    binary_cap = major > 4 || (major == 4 && minor >= 1);
    for (GLint i = 0; !binary_cap && i < extensions; i++)
        if (!strcmp((const char *)glGetStringi(GL_EXTENSIONS, i), "GL_ARB_get_program_binary"))
            binary_cap = 1;
#endif
#if defined(_WIN32) && !KG_GLES
    binary_cap = binary_cap && glProgramBinary && glGetProgramBinary && glProgramParameteri;
#endif
    if (binary_cap) {
        GLint formats = 0;
        glGetIntegerv(GL_NUM_PROGRAM_BINARY_FORMATS, &formats);
        d->program_binary = formats > 0;
        d->caps.program_binary = d->program_binary;
    }
#endif
#endif
    for (unsigned k = KG_BUFF; k < KG_KINDS; k++) {
        d->resources[k] = calloc(c.resources, sizeof(kg_resource));
        if (!d->resources[k])
            goto oom;
    }
    for (unsigned i = 0; i < c.frames; i++) {
        kg_frame *f = &d->frames[i];
        f->capacity[0] = c.vertex_bytes;
        f->capacity[1] = c.index_bytes;
        f->capacity[2] = c.uniform_bytes;
        f->capacity[3] = c.instance_bytes;
        /* Align every slice, and calculate in u64 before narrowing on wasm32. */
        uint64_t offsets[7], total = 0;
        uint64_t sizes[7] = {(uint64_t)c.commands * sizeof(kg_command), (uint64_t)c.commands * sizeof(uint32_t), (uint64_t)c.commands * sizeof(uint32_t), c.vertex_bytes, c.index_bytes, c.uniform_bytes, c.instance_bytes};
#if KG_EXTERNAL_STAGING
        /* Native executors attach persistently mapped GPU streams before open
         * returns. Their payload is not a second allocation in the CPU arena. */
        for (unsigned part = 3; part < 7; part++)
            sizes[part] = 0;
#endif
        for (unsigned part = 0; part < 7; part++) {
            total = (total + 15) & ~(uint64_t)15;
            offsets[part] = total;
            total += sizes[part];
        }
        if (total > SIZE_MAX)
            goto oom;
        f->reserved = (size_t)total;
        f->memory = calloc(1, f->reserved);
        if (!f->memory)
            goto oom;
        f->commands = (kg_command *)(f->memory + offsets[0]);
        f->order = (uint32_t *)(f->memory + offsets[1]);
        f->scratch = (uint32_t *)(f->memory + offsets[2]);
        for (unsigned k = 0; k < 4; k++) {
#if KG_EXTERNAL_STAGING
            f->staging[k] = NULL;
#else
            f->staging[k] = f->memory + offsets[k + 3];
#endif
        }
        d->stats.arena_reserved += f->reserved;
        ++d->stats.arena_growths;
#if !KG_NOOP
        glGenBuffers(4, f->buffers);
        if (d->caps.timestamp_queries)
            glGenQueries(2, f->timer);
#endif
        for (unsigned k = 0; k < 4; k++) {
#if !KG_NOOP
            /* Storage allocation only here. GL_ELEMENT_ARRAY_BUFFER is VAO state: allocate via COPY_WRITE. */
            GLenum target = kg_storage_target(k);
            glBindBuffer(target, f->buffers[k]);
            glBufferData(target, f->capacity[k], NULL, GL_STREAM_DRAW);
#endif
        }
    }
#if !KG_NOOP
    if (!kg_gl_result(d, "GPU stream allocation failed")) {
        kg_close(handle);
        kg_last_error = "GPU stream allocation failed";
        return 0;
    }
#if KG_GLES
    if (!kg_prepare_uniform_bindings(d)) {
        kg_fail(NULL, d->error);
        kg_close(handle);
        return 0;
    }
#endif
#endif
    return handle;
oom:
    kg_close(handle);
    kg_last_error = "out of memory opening gfx";
    return 0;
}

void kg_close(kg_handle handle) {
    kg_device *d = kg_device_get(handle);
    if (!d)
        return;
#if !KG_NOOP
    /* Shutdown may wait; no frame submission does. */
    glFinish();
#endif
    for (int k = KG_TARGET; k >= KG_BUFF; k--)
        if (d->resources[k])
            for (unsigned i = 0; i < d->config.resources; i++) {
                kg_resource *r = &d->resources[k][i];
                if (r->live || r->retired)
                    kg_delete_resource(d, k, r);
            }
#if KG_EGL_STORAGE
    kg_storage_close(d->storage);
#endif
    for (unsigned i = 0; i < d->config.frames; i++) {
        kg_frame *f = &d->frames[i];
#if !KG_NOOP
        if (f->fence)
            glDeleteSync(f->fence);
        glDeleteBuffers(4, f->buffers);
#if KG_GLES
        if (d->uniform_block_bytes)
            glDeleteBuffers(4, f->uniform_blocks);
#endif
        if (d->caps.timestamp_queries)
            glDeleteQueries(2, f->timer);
#endif
        free(f->memory);
    }
    for (int k = KG_BUFF; k < KG_KINDS; k++)
        free(d->resources[k]);
    kg_devices[d->owner - 1] = NULL;
    free(d);
}

const char *kg_error(kg_handle h) {
    kg_device *d = kg_device_get(h);
    return d ? d->error : kg_last_error;
}

kg_caps kg_get_caps(kg_handle h) {
    kg_device *d = kg_device_get(h);
    kg_caps empty = {0};
    return d ? d->caps : empty;
}

kg_stats kg_get_stats(kg_handle h) {
    kg_device *d = kg_device_get(h);
    kg_stats s = {0};
    s.gpu_ns = -1;
    if (!d)
        return s;
    s = d->stats;
    s.completed_frame = d->completed;
    s.frame_slots = d->config.frames;
#if !KG_NOOP
    for (unsigned i = 0; i < d->config.frames; i++)
        s.in_flight += d->frames[i].fence != NULL;
#endif
    return s;
}

int kg_set_profiling(kg_handle h, int enabled) {
    kg_device *d = kg_device_get(h);
    if (!d || d->recording)
        return 0;
    /* Timer ownership is shared by the profiler and any number of views.
     * Preserve pending timestamps when just one of those users goes away. */
    if (enabled == KG_TIMING_ACQUIRE) {
        if (!d->caps.timestamp_queries || d->timing_users == UINT_MAX)
            return 0;
        ++d->timing_users;
    } else if (enabled == KG_TIMING_RELEASE) {
        if (!d->timing_users)
            return 0;
        --d->timing_users;
    } else {
        d->profiler_on = !!enabled;
    }
    int active = d->profiler_on || d->timing_users != 0;
    if (d->profiling == active)
        return 1;
    d->profiling = active;
    d->stats.gpu_ns = -1;
    d->stats.gpu_frame = 0;
#if !KG_NOOP
    for (unsigned i = 0; i < d->config.frames; ++i)
        d->frames[i].timer_pending = 0;
#endif
    return 1;
}

static kg_handle kg_make_buffer(kg_handle h, uint32_t kind, const void *data, uint32_t bytes, int dynamic) {
    kg_device *d = kg_device_get(h);
    if (!d || kind > KG_INSTANCE || !bytes || bytes > INT_MAX) {
        kg_fail(d, "invalid buffer kind/size");
        return 0;
    }
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_BUFF, &r);
    if (!result)
        return 0;
    r->kind = kind;
    r->bytes = bytes;
#if KG_NOOP
    (void)data;
    (void)dynamic;
#else
    GLenum target = kg_storage_target(kind);
    glGenBuffers(1, &r->id);
    glBindBuffer(target, r->id);
    glBufferData(target, bytes, data, dynamic ? GL_DYNAMIC_DRAW : GL_STATIC_DRAW);
    if (!kg_gl_result(d, "GPU buffer allocation failed")) {
        kg_delete_resource(d, KG_BUFF, r);
        return 0;
    }
#endif
    return result;
}

kg_handle kg_buffer(kg_handle h, uint32_t kind, const void *data, uint32_t bytes) {
    return kg_make_buffer(h, kind, data, bytes, 0);
}

kg_handle kg_dynamic_buffer(kg_handle h, const void *data, uint32_t bytes) {
    kg_device *d = kg_device_get(h);
    if (!d || !bytes || (bytes & 3)) {
        kg_fail(d, "dynamic vertex buffer size must be a positive multiple of four");
        return 0;
    }
    kg_handle handle = kg_make_buffer(h, KG_VERTEX, data, bytes, 1);
    if (!handle)
        return 0;
    kg_resource *r = kg_resource_get(d, handle, KG_BUFF, 0);
#if KG_DYNAMIC_SLOTS
    r->dynamic = calloc(1, sizeof *r->dynamic);
    if (r->dynamic)
        r->dynamic->data = malloc(bytes);
    if (!r->dynamic || !r->dynamic->data) {
        kg_delete_resource(d, KG_BUFF, r);
        kg_fail(d, "allocate dynamic vertex shadow");
        return 0;
    }
    r->dynamic->index = (unsigned)(r - d->resources[KG_BUFF]);
    if (data)
        memcpy(r->dynamic->data, data, bytes);
    else
        memset(r->dynamic->data, 0, bytes);
#else
    r->dynamic = 1;
#endif
    return handle;
}

#if KG_DYNAMIC_SLOTS
/* Merge overlapping edits without allocating. Only overflow widens to a single
 * bounded interval; each flight slot independently catches up after its fence. */
static void kg_dirty_add(kg_device *d, kg_dynamic *dynamic, unsigned slot, uint32_t begin, uint32_t end) {
    if (!dynamic->link[slot]) {
        dynamic->next[slot] = d->dirty[slot];
        if (d->dirty[slot]) d->dirty[slot]->link[slot] = &dynamic->next[slot];
        dynamic->link[slot] = &d->dirty[slot];
        d->dirty[slot] = dynamic;
    }
    kg_dirty_range *ranges = dynamic->ranges[slot];
    unsigned *count = &dynamic->count[slot];
    for (unsigned n = 0; n < *count;) {
        if (end >= ranges[n].begin && begin <= ranges[n].end) {
            if (begin > ranges[n].begin) begin = ranges[n].begin;
            if (end < ranges[n].end) end = ranges[n].end;
            ranges[n] = ranges[--*count];
            n = 0;
        } else
            n++;
    }
    if (*count == KG_DIRTY_RANGES) {
        for (unsigned n = 0; n < *count; n++) {
            if (begin > ranges[n].begin) begin = ranges[n].begin;
            if (end < ranges[n].end) end = ranges[n].end;
        }
        *count = 0;
    }
    ranges[(*count)++] = (kg_dirty_range){begin, end};
}
#endif

int kg_write_buffer(kg_handle h, kg_handle handle, uint32_t offset, const void *data, uint32_t bytes) {
    kg_device *d = kg_device_get(h);
    kg_resource *r = d ? kg_resource_get(d, handle, KG_BUFF, 0) : NULL;
    if (!d || d->recording || d->lost || !r || !r->dynamic ||
        ((offset | bytes) & 3) || offset > r->bytes || bytes > r->bytes - offset || (bytes && !data))
        return kg_fail(d, "invalid dynamic vertex write; write aligned ranges between frames");
    if (!bytes)
        return 1;
#if !KG_NOOP
    GLenum target = kg_storage_target(KG_VERTEX);
    glBindBuffer(target, r->id);
    /* GL serializes with submitted draws and owns any retired storage. */
    glBufferSubData(target, offset, bytes, data);
    if (!kg_gl_result(d, "dynamic vertex write failed"))
        return 0;
#endif
#if KG_DYNAMIC_SLOTS
    memcpy(r->dynamic->data + offset, data, bytes);
    for (unsigned slot = 0; slot < d->config.frames; slot++)
        kg_dirty_add(d, r->dynamic, slot, offset, offset + bytes);
#endif
    d->pending_upload_bytes += bytes;
    return 1;
}

kg_handle kg_texture(kg_handle h, uint32_t w, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t mipmaps) {
    kg_device *d = kg_device_get(h);
#ifdef KG_DEPTH16_TARGETS_ONLY
    if (format == KG_DEPTH24) {
        kg_fail(d, "24-bit depth attachments unavailable on this backend");
        return 0;
    }
#endif
    int depth = kg_is_depth_format(format);
    uint32_t bpp = format == KG_R8 ? 1 : format == KG_DEPTH16 ? 2 : 4;
    if (!d || !w || !height || w > d->caps.max_texture_size || height > d->caps.max_texture_size || (depth && mipmaps) || (format == KG_DEPTH24 && pixels) || (format > KG_DEPTH16 && format != KG_DEPTH24) || (uint64_t)w * height * bpp > UINT32_MAX || (pixels && bytes != (uint64_t)w * height * bpp) || (!pixels && bytes)) {
        kg_fail(d, "invalid texture dimensions/byte length");
        return 0;
    }
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_TEX, &r);
    if (!result)
        return 0;
    r->width = w;
    r->height = height;
    r->format = format;
    r->kind = mipmaps != 0;
#if !KG_NOOP
    GLint limit;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &limit);
    if (w > (uint32_t)limit || height > (uint32_t)limit) {
        r->live = 0;
        kg_fail(d, "texture exceeds device limit");
        return 0;
    }
    GLenum internal = format == KG_R8 ? GL_R8 : format == KG_SRGBA8 ? GL_SRGB8_ALPHA8 :
                      format == KG_DEPTH16 ? GL_DEPTH_COMPONENT16 : format == KG_DEPTH24 ? GL_DEPTH_COMPONENT24 : GL_RGBA8;
    GLenum external = depth ? GL_DEPTH_COMPONENT : format == KG_R8 ? GL_RED : GL_RGBA;
    GLenum type = format == KG_DEPTH24 ? GL_UNSIGNED_INT : format == KG_DEPTH16 ? GL_UNSIGNED_SHORT : GL_UNSIGNED_BYTE;
    glGenTextures(1, &r->id);
    glBindTexture(GL_TEXTURE_2D, r->id);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, internal, w, height, 0, external, type, pixels);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    if (mipmaps)
        glGenerateMipmap(GL_TEXTURE_2D);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    if (!kg_gl_result(d, "GPU texture allocation failed")) {
        kg_delete_resource(d, KG_TEX, r);
        return 0;
    }
#endif
    return result;
}

#include "texture_upload.h"

#if !KG_NOOP && defined(__linux__) && !defined(__EMSCRIPTEN__)
#include "storage.h"
kg_handle kg_gl_prepare_storage(kg_handle h, kg_handle previous, uint32_t width, uint32_t height, uint32_t mipmaps, int *ready) {
    *ready = 1;
#if KG_EGL_STORAGE
    kg_device *d = kg_device_get(h);
    if (!d || d->recording || !width || !height || width > d->caps.max_texture_size || height > d->caps.max_texture_size) {
        *ready = -1;
        kg_fail(d, "invalid texture storage reservation");
        return 0;
    }
    if (previous) {
        kg_resource *r = kg_resource_get(d, previous, KG_TEX, 0);
        if (!r || r->upload_next != UINT32_MAX || r->width != width || r->height != height || r->kind != !!mipmaps) {
            *ready = -1;
            kg_fail(d, "stale or incompatible texture storage reservation");
            return 0;
        }
        *ready = kg_storage_take(d->storage, &r->storage, &r->id, 0);
        return previous;
    }
    if (!d->tex_storage || (uint64_t)width * height < 1024 * 1024)
        return 0;
    if (!d->storage_tried) {
        d->storage_tried = 1;
        d->storage = kg_storage_open();
    }
    if (!d->storage)
        return 0;
    kg_resource *r;
    kg_handle handle = kg_new_resource(d, KG_TEX, &r);
    if (!handle) {
        *ready = -1;
        return 0;
    }
    unsigned levels = 1;
    for (unsigned size = width > height ? width : height; mipmaps && size > 1; size /= 2)
        ++levels;
    r->storage = kg_storage_start(d->storage, width, height, levels);
    if (!r->storage) {
        kg_delete_resource(d, KG_TEX, r);
        return 0;
    }
    r->width = width;
    r->height = height;
    r->kind = !!mipmaps;
    r->format = KG_RGBA8;
    r->upload_next = UINT32_MAX;
    *ready = 0;
    return handle;
#else
    (void)h; (void)previous; (void)width; (void)height; (void)mipmaps;
    return 0;
#endif
}
#endif

#ifndef KG_EXTERNAL_DESTROY
kg_handle kg_texture_chunk(kg_handle h, kg_handle previous, uint32_t w, uint32_t height, uint32_t mipmaps, uint32_t offset,
                           const void *pixels, uint32_t bytes) {
    kg_device *d = kg_device_get(h);
    kg_upload_plan plan;
    kg_handle result = kg_plan_upload(d, previous, w, height, mipmaps, offset, pixels, bytes, &plan);
    if (!result)
        return 0;
#if !KG_NOOP
    kg_resource *r = plan.texture;
    int allocated = r->id != 0;
    if (!allocated)
        glGenTextures(1, &r->id);
    glBindTexture(GL_TEXTURE_2D, r->id);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    if (!offset) {
        if (!allocated && d->tex_storage)
            d->tex_storage(GL_TEXTURE_2D, plan.levels, GL_RGBA8, w, height);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, mipmaps ? GL_NEAREST_MIPMAP_NEAREST : GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    }
    for (unsigned i = 0; i < plan.count; ++i) {
        const kg_upload_rect *a = &plan.rects[i];
        const uint8_t *source = (const uint8_t *)pixels + a->offset;
        if (!d->tex_storage && !a->x && !a->y) {
            int full = a->width == a->level_width && a->height == a->level_height;
            glTexImage2D(GL_TEXTURE_2D, a->level, GL_RGBA8, a->level_width, a->level_height, 0, GL_RGBA, GL_UNSIGNED_BYTE,
                         full ? source : NULL);
            if (full)
                continue;
        }
        glTexSubImage2D(GL_TEXTURE_2D, a->level, a->x, a->y, a->width, a->height, GL_RGBA, GL_UNSIGNED_BYTE, source);
    }
    if (!kg_gl_result(d, "GPU texture upload failed")) {
        if (!previous)
            kg_delete_resource(d, KG_TEX, r);
        return 0;
    }
#endif
    kg_commit_upload(d, &plan, bytes);
    return result;
}
#endif

kg_handle kg_compressed_texture(kg_handle h, uint32_t w, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t levels) {
    kg_device *d = kg_device_get(h);
    if (!d || !pixels || !w || !height || w > d->caps.max_texture_size || height > d->caps.max_texture_size || !levels || levels > 32 || bytes > INT_MAX || format < KG_ASTC4 || format > KG_BC7) {
        kg_fail(d, "invalid compressed texture descriptor");
        return 0;
    }
    unsigned cap = format <= KG_ASTC8 ? 1 : format == KG_ETC2_RGBA ? 2
                                        : format == KG_BC3         ? 4
                                                                   : 8;
    if (!(d->caps.compressed_formats & cap)) {
        kg_fail(d, "compressed texture format unsupported; choose ETC2/BC fallback");
        return 0;
    }
    uint32_t block = format == KG_ASTC6 ? 6 : format == KG_ASTC8 ? 8
                                                                 : 4,
             cw = w, ch = height;
    uint64_t total = 0;
    for (unsigned level = 0; level < levels; level++) {
        total += ((uint64_t)cw + block - 1) / block * (((uint64_t)ch + block - 1) / block) * 16;
        if (cw == 1 && ch == 1 && level + 1 < levels) {
            kg_fail(d, "too many mip levels");
            return 0;
        }
        cw = cw > 1 ? cw / 2 : 1;
        ch = ch > 1 ? ch / 2 : 1;
    }
    if (total != bytes) {
        kg_fail(d, "compressed texture byte length does not match mip blocks");
        return 0;
    }
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_TEX, &r);
    if (!result)
        return 0;
    r->width = w;
    r->height = height;
    r->format = format;
    r->kind = levels > 1;
#if !KG_NOOP
    GLenum internal = format == KG_ASTC4 ? 0x93B0 : format == KG_ASTC6   ? 0x93B4
                                                : format == KG_ASTC8     ? 0x93B7
                                                : format == KG_ETC2_RGBA ? 0x9278
                                                : format == KG_BC3       ? 0x83F3
                                                                         : 0x8E8C;
    glGenTextures(1, &r->id);
    glBindTexture(GL_TEXTURE_2D, r->id);
    size_t offset = 0;
    cw = w;
    ch = height;
    for (unsigned level = 0; level < levels; level++) {
        uint32_t size = (uint32_t)(((uint64_t)cw + block - 1) / block * (((uint64_t)ch + block - 1) / block) * 16);
        glCompressedTexImage2D(GL_TEXTURE_2D, level, internal, cw, ch, 0, size, (const unsigned char *)pixels + offset);
        offset += size;
        cw = cw > 1 ? cw / 2 : 1;
        ch = ch > 1 ? ch / 2 : 1;
    }
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, levels - 1);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, levels > 1 ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    if (glGetError() != GL_NO_ERROR) {
        kg_delete_resource(d, KG_TEX, r);
        kg_fail(d, "compressed texture upload failed");
        return 0;
    }
#endif
    return result;
}

kg_handle kg_sampler(kg_handle h, uint32_t linear, uint32_t repeat, uint32_t mipmaps) {
    kg_device *d = kg_device_get(h);
    if (!d)
        return 0;
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_SAMP, &r);
    if (!result)
        return 0;
    r->kind = mipmaps != 0;
#if KG_NOOP
    (void)linear;
    (void)repeat;
#else
    glGenSamplers(1, &r->id);
    glSamplerParameteri(r->id, GL_TEXTURE_MIN_FILTER, mipmaps ? (linear ? GL_LINEAR_MIPMAP_LINEAR : GL_NEAREST_MIPMAP_NEAREST) : (linear ? GL_LINEAR : GL_NEAREST));
    glSamplerParameteri(r->id, GL_TEXTURE_MAG_FILTER, linear ? GL_LINEAR : GL_NEAREST);
    glSamplerParameteri(r->id, GL_TEXTURE_WRAP_S, repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
    glSamplerParameteri(r->id, GL_TEXTURE_WRAP_T, repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
    if (!kg_gl_result(d, "GPU sampler creation failed")) {
        kg_delete_resource(d, KG_SAMP, r);
        return 0;
    }
#endif
    return result;
}
#if !KG_NOOP
static GLuint kg_compile(kg_device *d, GLenum stage, const char *src, uint32_t length) {
    if (!src || !length || length > INT_MAX) {
        kg_fail(d, "empty/oversized shader source");
        return 0;
    }
    GLuint s = glCreateShader(stage);
    GLint n = (GLint)length;
    glShaderSource(s, 1, &src, &n);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        glGetShaderInfoLog(s, sizeof d->error, NULL, d->error);
        glDeleteShader(s);
        return 0;
    }
    return s;
}
#endif
kg_handle kg_pipeline(kg_handle h, const kg_pipeline_desc *desc) {
    kg_device *d = kg_device_get(h);
    if (!d || !desc || !desc->stride || desc->stride > INT_MAX || desc->instance_stride > INT_MAX || desc->attr_count > 16 || desc->block_count > 4 || desc->binding_count > 8 || desc->blend > KG_LIGHT || desc->cull > KG_CULL_FRONT) {
        kg_fail(d, "invalid pipeline descriptor");
        return 0;
    }
    for (unsigned i = 0; i < desc->attr_count; i++) {
        const kg_attr *a = &desc->attrs[i];
        uint32_t size = a->format == KG_UNORM8 ? 1 : a->format == KG_HALF ? 2
                                                                          : 4;
        uint32_t stride = a->instance ? desc->instance_stride : desc->stride;
        if (a->location >= 16 || a->components < 1 || a->components > 4 || a->format > KG_UINT32 || a->offset % size || stride % size || a->offset > stride || a->components * size > stride - a->offset) {
            kg_fail(d, "vertex attribute outside stride");
            return 0;
        }
        for (unsigned j = 0; j < i; j++)
            if (a->location == desc->attrs[j].location) {
                kg_fail(d, "duplicate vertex location");
                return 0;
            }
    }
    for (unsigned i = 0; i < desc->block_count; i++) {
        if (!desc->blocks[i].name || desc->blocks[i].slot >= 4) {
            kg_fail(d, "invalid uniform block binding");
            return 0;
        }
        for (unsigned j = 0; j < i; j++)
            if (desc->blocks[i].slot == desc->blocks[j].slot) {
                kg_fail(d, "duplicate uniform block slot");
                return 0;
            }
    }
    for (unsigned i = 0; i < desc->binding_count; i++)
        if (!desc->bindings[i].name || desc->bindings[i].texture_slot >= 8 || desc->bindings[i].sampler_slot >= 8) {
            kg_fail(d, "invalid texture/sampler binding");
            return 0;
        }
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_PIPE, &r);
    if (!result)
        return 0;
    r->pipeline = *desc;
#if !KG_NOOP
#if !defined(__EMSCRIPTEN__)
    r->id = kg_program_load(d, desc);
#endif
    if (!r->id) {
        GLuint vs = kg_compile(d, GL_VERTEX_SHADER, desc->vertex, desc->vertex_len);
        if (!vs) {
            r->live = 0;
            return 0;
        }
        GLuint fs = kg_compile(d, GL_FRAGMENT_SHADER, desc->fragment, desc->fragment_len);
        if (!fs) {
            glDeleteShader(vs);
            r->live = 0;
            return 0;
        }
        r->id = glCreateProgram();
#ifndef __EMSCRIPTEN__
        if (d->program_binary)
            glProgramParameteri(r->id, GL_PROGRAM_BINARY_RETRIEVABLE_HINT, GL_TRUE);
#endif
        glAttachShader(r->id, vs);
        glAttachShader(r->id, fs);
        glLinkProgram(r->id);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint ok = 0;
        glGetProgramiv(r->id, GL_LINK_STATUS, &ok);
        if (!ok) {
            glGetProgramInfoLog(r->id, sizeof d->error, NULL, d->error);
            glDeleteProgram(r->id);
            r->live = 0;
            return 0;
        }
#ifndef __EMSCRIPTEN__
        kg_program_store(d, desc, r->id);
#endif
    }
    glUseProgram(r->id);
    for (unsigned i = 0; i < desc->block_count; i++) {
        GLuint block = glGetUniformBlockIndex(r->id, desc->blocks[i].name);
        if (block == GL_INVALID_INDEX) {
            kg_fail(d, "uniform block missing from linked program");
            kg_delete_resource(d, KG_PIPE, r);
            return 0;
        }
        GLint block_size = 0;
        glGetActiveUniformBlockiv(r->id, block, GL_UNIFORM_BLOCK_DATA_SIZE, &block_size);
        r->uniform_min[desc->blocks[i].slot] = (uint32_t)block_size;
        glUniformBlockBinding(r->id, block, desc->blocks[i].slot);
    }
    for (unsigned i = 0; i < desc->binding_count; i++) {
        GLint loc = glGetUniformLocation(r->id, desc->bindings[i].name);
        if (loc < 0) {
            kg_fail(d, "combined texture/sampler uniform missing from linked program");
            kg_delete_resource(d, KG_PIPE, r);
            return 0;
        }
        glUniform1i(loc, i);
    }
    glGenVertexArrays(d->config.frames, r->vao);
    /* Enabled locations and divisors are immutable pipeline/VAO state. Only
     * buffer pointers and offsets change while recording draws. */
    for (unsigned slot = 0; slot < d->config.frames; slot++) {
        glBindVertexArray(r->vao[slot]);
        for (unsigned i = 0; i < desc->attr_count; i++) {
            glEnableVertexAttribArray(desc->attrs[i].location);
            glVertexAttribDivisor(desc->attrs[i].location, desc->attrs[i].instance ? 1 : 0);
        }
    }
    glBindVertexArray(0);
    if (!kg_gl_result(d, "GPU pipeline creation failed")) {
        kg_delete_resource(d, KG_PIPE, r);
        return 0;
    }
#endif
    /* Only fixed POD data is used after link; caller-owned shader/name strings may now die. */
    r->pipeline.vertex = r->pipeline.fragment = NULL;
    for (unsigned i = 0; i < 4; i++)
        r->pipeline.blocks[i].name = NULL;
    for (unsigned i = 0; i < 8; i++)
        r->pipeline.bindings[i].name = NULL;
    return result;
}

kg_handle kg_target(kg_handle h, kg_handle color, kg_handle depth) {
    kg_device *d = kg_device_get(h);
    if (!d)
        return 0;
    kg_resource *c = kg_resource_get(d, color, KG_TEX, 0), *z = kg_resource_get(d, depth, KG_TEX, 0);
    if (!c || c->upload_next || c->format >= KG_DEPTH16 || (depth && (!z || !kg_is_depth_format(z->format) || z->width != c->width || z->height != c->height))) {
        kg_fail(d, "invalid render target attachments");
        return 0;
    }
    kg_resource *r;
    kg_handle result = kg_new_resource(d, KG_TARGET, &r);
    if (!result)
        return 0;
    r->color = color;
    r->depth = depth;
    r->width = c->width;
    r->height = c->height;
    ++c->refs;
    ++c->live_refs;
    if (z) {
        ++z->refs;
        ++z->live_refs;
    }
#if !KG_NOOP
    glGenFramebuffers(1, &r->id);
    glBindFramebuffer(GL_FRAMEBUFFER, r->id);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, c->id, 0);
    if (z)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, z->id, 0);
    if (!kg_gl_result(d, "GPU framebuffer creation failed") || glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        kg_fail(d, "incomplete framebuffer");
        kg_delete_resource(d, KG_TARGET, r);
        return 0;
    }
#endif
    return result;
}

int kg_destroy(kg_handle h, kg_handle resource) {
    kg_device *d = kg_device_get(h);
    unsigned kind = (unsigned)((resource >> 16) & 255);
    if (!d || kind < KG_BUFF || kind >= KG_KINDS)
        return kg_fail(d, "invalid resource handle");
    if (d->recording)
        return kg_fail(d, "destroy resources outside a frame");
    kg_resource *r = kg_resource_get(d, resource, kind, 0);
    if (!r || r->live_refs)
        return kg_fail(d, "stale/foreign handle or attachment still in use by target");
    if (kind == KG_TARGET)
        kg_release_live_attachments(d, r);
    r->live = 0;
    r->retired = 1;
    r->next_retired = d->retired;
    d->retired = (uint32_t)resource & 0x00ffffff;
    kg_collect(d);
    return 1;
}

/* Executors call this only after validating state, polling completion and
 * checking/acquiring their native slot. Do not poll again after acquisition. */
static int kg_record_frame(kg_device *d) {
    kg_frame *f = &d->frames[d->slot];
    for (unsigned i = 0; i < 4; i++)
        f->used[i] = 0;
    f->count = 0;
    d->stats.arena_used -= f->active;
    f->active = 0;
    d->recording = 1;
    d->in_pass = d->failed = 0;
    d->error[0] = 0;
    d->stats.draw_calls = d->stats.state_changes = d->stats.triangles = 0;
    d->stats.upload_bytes = d->pending_upload_bytes;
    d->pending_upload_bytes = 0;
    return 1;
}

int kg_begin_frame(kg_handle h) {
    kg_device *d = kg_device_get(h);
    if (!d)
        return -1;
    if (d->lost) {
        kg_fail(d, "GPU device lost; recreate device");
        return -1;
    }
    if (d->recording) {
        kg_fail(d, "frame already recording");
        return -1;
    }
    if (!kg_poll(d))
        return -1;
#if !KG_NOOP
    kg_frame *f = &d->frames[d->slot];
    if (f->fence) {
        ++d->stats.busy_frames;
        return 0;
    }
#endif
    return kg_record_frame(d);
}

uint32_t kg_upload(kg_handle h, uint32_t kind, const void *bytes, uint32_t count) {
    kg_device *d = kg_device_get(h);
    if (!d || !d->recording || kind > KG_INSTANCE || (count && !bytes)) {
        kg_fail(d, "upload requires a frame and valid stream/data");
        return KG_BAD_OFFSET;
    }
    kg_frame *f = &d->frames[d->slot];
#if KG_EXTERNAL_STAGING
    if (!f->staging[kind]) {
        kg_fail(d, "native stream memory is unavailable");
        return KG_BAD_OFFSET;
    }
#endif
    uint64_t align = kind == KG_UNIFORM ? d->stats.uniform_alignment : 4;
    uint64_t offset = ((uint64_t)f->used[kind] + align - 1) / align * align;
    if (offset > f->capacity[kind] || count > f->capacity[kind] - offset) {
        kg_fail(d, "frame stream exhausted; reserve a larger ring before rendering");
        return KG_BAD_OFFSET;
    }
    if (offset > f->used[kind])
        memset(f->staging[kind] + f->used[kind], 0, (size_t)(offset - f->used[kind]));
    if (count)
        memcpy(f->staging[kind] + offset, bytes, count);
#if !KG_EXTERNAL_STAGING
    kg_memory_add(d, f, (size_t)offset + count - f->used[kind]);
#endif
    f->used[kind] = (uint32_t)offset + count;
    return (uint32_t)offset;
}

static kg_command *kg_push_command(kg_device *d, unsigned kind) {
    kg_frame *f = &d->frames[d->slot];
    if (f->count >= d->config.commands) {
        kg_fail(d, "frame command capacity exceeded");
        return NULL;
    }
    kg_command *cmd = &f->commands[f->count++];
    memset(cmd, 0, sizeof *cmd);
    cmd->kind = kind;
    kg_memory_add(d, f, sizeof(kg_command) + 2 * sizeof(uint32_t));
    return cmd;
}

int kg_begin_pass(kg_handle h, const kg_pass *p) {
    kg_device *d = kg_device_get(h);
    if (!d || !p || !d->recording || d->in_pass || !p->width || !p->height || p->width > INT_MAX || p->height > INT_MAX || p->color_load > KG_DONT_CARE || p->depth_load > KG_DONT_CARE || p->color_store > KG_DISCARD || p->depth_store > KG_DISCARD)
        return kg_fail(d, "invalid/nested pass");
    if (p->target) {
        kg_resource *r = kg_resource_get(d, p->target, KG_TARGET, 0);
        if (!r || p->width > r->width || p->height > r->height)
            return kg_fail(d, "invalid target or pass dimensions");
        r->used = d->submitted + 1;
        kg_resource_get(d, r->color, KG_TEX, 0)->used = d->submitted + 1;
        if (r->depth)
            kg_resource_get(d, r->depth, KG_TEX, 0)->used = d->submitted + 1;
    }
    kg_command *cmd = kg_push_command(d, 1);
    if (!cmd)
        return 0;
    cmd->pass = *p;
    d->in_pass = 1;
    d->current_target = p->target;
    return 1;
}

static int kg_stream_range(kg_device *d, kg_handle buffer, unsigned kind, uint32_t offset, uint64_t bytes) {
    uint64_t size;
    if (buffer) {
        kg_resource *r = kg_resource_get(d, buffer, KG_BUFF, 0);
        if (!r || r->kind != kind)
            return kg_fail(d, "wrong buffer kind or stale handle");
        size = r->bytes;
        r->used = d->submitted + 1;
    } else
        size = d->frames[d->slot].used[kind];
    if (offset > size || bytes > size - offset)
        return kg_fail(d, "draw outside uploaded buffer range");
    return 1;
}

int kg_draw_command(kg_handle h, const kg_draw *draw) {
    kg_device *d = kg_device_get(h);
    if (!d || !draw || !d->recording || !d->in_pass || !draw->count || draw->count > INT_MAX || draw->instance_count > INT_MAX || (draw->index_size && draw->index_size != 2 && draw->index_size != 4))
        return kg_fail(d, "draw requires a pass, valid count/index size");
    kg_resource *p = kg_resource_get(d, draw->pipeline, KG_PIPE, 0);
    if (!p)
        return kg_fail(d, "invalid pipeline handle");
    for (unsigned i = 0; i < p->pipeline.attr_count; i++) {
        kg_attr *a = &p->pipeline.attrs[i];
        unsigned alignment = a->format == KG_UNORM8 ? 1 : a->format == KG_HALF ? 2
                                                                               : 4;
        uint32_t offset = a->instance ? draw->instance_offset : draw->vertex_offset;
        if (offset % alignment)
            return kg_fail(d, "unaligned vertex/instance stream offset");
    }
    if (draw->reorderable && p->pipeline.blend != KG_OPAQUE)
        return kg_fail(d, "non-opaque draws cannot be reordered");
    /* Indexed draws must provide a vertex range too. Byte ranges are validated
     * below; index values are currently trusted for streamed and static data.
     * TODO: cache bounds at upload to validate values without per-draw mapped reads. */
    uint64_t vertices = draw->index_size ? (uint64_t)draw->vertex_count * p->pipeline.stride : (uint64_t)draw->count * p->pipeline.stride;
    if (!kg_stream_range(d, draw->vertices, KG_VERTEX, draw->vertex_offset, vertices))
        return 0;
    if (draw->index_size && (!draw->vertex_count || draw->index_offset % draw->index_size))
        return kg_fail(d, "indexed draw requires vertex_count and aligned indices");
    if (draw->index_size && !kg_stream_range(d, draw->indices, KG_INDEX, draw->index_offset, (uint64_t)draw->count * draw->index_size))
        return 0;
    if (p->pipeline.instance_stride && !kg_stream_range(d, draw->instances, KG_INSTANCE, draw->instance_offset, (uint64_t)(draw->instance_count ? draw->instance_count : 1) * p->pipeline.instance_stride))
        return 0;
    for (unsigned i = 0; i < p->pipeline.block_count; i++) {
        unsigned slot = p->pipeline.blocks[i].slot;
        if (!draw->uniform_sizes[slot] || draw->uniform_sizes[slot] < p->uniform_min[slot] || draw->uniform_offsets[slot] % d->stats.uniform_alignment || !kg_stream_range(d, 0, KG_UNIFORM, draw->uniform_offsets[slot], draw->uniform_sizes[slot]))
            return kg_fail(d, "invalid/alignment of uniform range");
    }
    kg_resource *target = d->current_target ? kg_resource_get(d, d->current_target, KG_TARGET, 0) : NULL;
    for (unsigned i = 0; i < p->pipeline.binding_count; i++) {
        const kg_binding *b = &p->pipeline.bindings[i];
        kg_handle texture = draw->textures[b->texture_slot], sampler = draw->samplers[b->sampler_slot];
        kg_resource *t = kg_resource_get(d, texture, KG_TEX, 0), *s = kg_resource_get(d, sampler, KG_SAMP, 0);
        if (!t || t->upload_next || !s || (s->kind && !t->kind) || (target && (texture == target->color || texture == target->depth)))
            return kg_fail(d, "missing/stale texture/sampler or framebuffer feedback");
        t->used = s->used = d->submitted + 1;
    }
    if (draw->scissor[2] < -1 || draw->scissor[3] < -1)
        return kg_fail(d, "invalid scissor");
    kg_command *cmd = kg_push_command(d, 2);
    if (!cmd)
        return 0;
    cmd->draw = *draw;
    /* Every backend consumes independent GL-style triangle lists. Count
     * only accepted draws, including instances and additional passes. */
    d->stats.triangles += (uint64_t)(draw->count / 3) * (draw->instance_count ? draw->instance_count : 1);
    /* Reused draw structs may contain stale handles in inactive streams. Do not
     * let executors resolve those handles or fragment their state caches. */
    if (!draw->index_size) {
        cmd->draw.indices = 0;
        cmd->draw.index_offset = 0;
    }
    if (!p->pipeline.instance_stride) {
        cmd->draw.instances = 0;
        cmd->draw.instance_offset = 0;
    }
    p->used = d->submitted + 1;
    return 1;
}

int kg_end_pass(kg_handle h) {
    kg_device *d = kg_device_get(h);
    if (!d || !d->recording || !d->in_pass)
        return kg_fail(d, "no active pass");
    kg_command *cmd = kg_push_command(d, 3);
    if (!cmd)
        return 0;
    d->in_pass = 0;
    return 1;
}

static void kg_sort(kg_frame *f) {
    for (unsigned i = 0; i < f->count; i++)
        f->order[i] = i;
    for (unsigned first = 0; first < f->count;) {
        if (f->commands[first].kind != 2 || !f->commands[first].draw.reorderable) {
            ++first;
            continue;
        }
        unsigned end = first + 1;
        uint64_t key = f->commands[first].draw.sort_key, previous = key, varying = 0;
        int ordered = 1;
        while (end < f->count && f->commands[end].kind == 2 && f->commands[end].draw.reorderable) {
            uint64_t next = f->commands[end].draw.sort_key;
            varying |= next ^ key;
            if (next < previous)
                ordered = 0;
            previous = next;
            ++end;
            /* Fully varying, unsorted keys cannot gain any further fast path. */
            if (!ordered && varying == UINT64_MAX) {
                while (end < f->count && f->commands[end].kind == 2 && f->commands[end].draw.reorderable)
                    ++end;
                break;
            }
        }
        if (ordered) {
            first = end;
            continue;
        }
        uint32_t *src = f->order + first, *dst = f->scratch + first;
        for (unsigned shift = 0; shift < 64; shift += 8) {
            if (!((varying >> shift) & 255))
                continue;
            unsigned counts[256] = {0}, offsets[256];
            for (unsigned i = 0; i < end - first; i++)
                ++counts[(f->commands[src[i]].draw.sort_key >> shift) & 255];
            offsets[0] = 0;
            for (unsigned i = 1; i < 256; i++)
                offsets[i] = offsets[i - 1] + counts[i - 1];
            for (unsigned i = 0; i < end - first; i++)
                dst[offsets[(f->commands[src[i]].draw.sort_key >> shift) & 255]++] = src[i];
            uint32_t *tmp = src;
            src = dst;
            dst = tmp;
        }
        /* Skipping constant bytes can leave an odd number of scatter passes. */
        if (src != f->order + first)
            memcpy(f->order + first, src, (end - first) * sizeof *src);
        first = end;
    }
}
#if !KG_NOOP
static void kg_invalidate(kg_device *d, const kg_pass *p, int before) {
    /* Invalidation is core in GLES3; GL 3.3 has no such entry point. Clear still avoids load. */
#if KG_GLES
    GLenum attachments[2];
    GLsizei n = 0;
    if ((before ? p->color_load == KG_DONT_CARE : p->color_store == KG_DISCARD))
        attachments[n++] = p->target ? GL_COLOR_ATTACHMENT0 : GL_COLOR;
    if ((before ? p->depth_load == KG_DONT_CARE : p->depth_store == KG_DISCARD))
        attachments[n++] = p->target ? GL_DEPTH_ATTACHMENT : GL_DEPTH;
    if (n) {
        glInvalidateFramebuffer(GL_FRAMEBUFFER, n, attachments);
        ++d->stats.state_changes;
    }
#else
    (void)d;
    (void)p;
    (void)before;
#endif
}

typedef struct kg_gl_cache {
    kg_handle pipeline;
    GLuint textures[8], samplers[8];
    uint32_t uniform_offsets[4], uniform_sizes[4];
    uint32_t blend, depth_test, depth_write, cull;
    int32_t scissor[4];
    int valid, scissor_valid;
} kg_gl_cache;

typedef struct kg_gl_vao_cache {
    kg_handle pipeline, vertices, instances, indices;
    uint32_t vertex_offset, instance_offset;
} kg_gl_vao_cache;

static void kg_execute(kg_device *d, kg_frame *f) {
    kg_gl_cache cache;
    memset(&cache, 255, sizeof cache);
    cache.valid = cache.scissor_valid = 0;
    /* VAOs retain stream pointers and element buffers across program/pass
     * switches. Keep a small submission-local lookup: collisions only force
     * rebinding, and the next submit starts fresh even if external GL ran. */
    kg_gl_vao_cache vaos[16] = {0};
    kg_pass pass;
    memset(&pass, 0, sizeof pass);
    GLuint array_buffer = 0;
    int timed = d->profiling && d->caps.timestamp_queries && !f->timer_pending;
    if (timed)
        d->timer_counter(f->timer[0], 0x8E28);
    for (unsigned k = 0; k < 4; k++)
        if (f->used[k]) {
#if KG_GLES
            if (k == KG_UNIFORM && d->uniform_block_bytes) {
                for (unsigned slot = 0; slot < 4; slot++)
                    glBindBufferBase(GL_UNIFORM_BUFFER, slot, f->uniform_blocks[slot]);
                d->stats.state_changes += 4;
                continue;
            }
#endif
            GLenum target = kg_storage_target(k);
            glBindBuffer(target, f->buffers[k]);
            glBufferSubData(target, 0, f->used[k], f->staging[k]);
            d->stats.upload_bytes += f->used[k];
            ++d->stats.state_changes;
        }
    for (unsigned n = 0; n < f->count; n++) {
        kg_command *cmd = &f->commands[f->order[n]];
        if (cmd->kind == 1) {
            pass = cmd->pass;
            kg_resource *t = pass.target ? kg_resource_get(d, pass.target, KG_TARGET, 1) : NULL;
            glBindFramebuffer(GL_FRAMEBUFFER, t ? t->id : 0);
#if !KG_GLES
            kg_resource *color_target = t ? kg_resource_get(d, t->color, KG_TEX, 1) : NULL;
            if (color_target && color_target->format == KG_SRGBA8)
                glEnable(GL_FRAMEBUFFER_SRGB);
            else
                glDisable(GL_FRAMEBUFFER_SRGB);
            ++d->stats.state_changes;
#endif
            glViewport(0, 0, pass.width, pass.height);
            glDisable(GL_SCISSOR_TEST);
            glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
            glDepthMask(GL_TRUE);
            d->stats.state_changes += 5;
            kg_invalidate(d, &pass, 1);
            GLbitfield mask = 0;
            if (pass.color_load == KG_CLEAR) {
                glClearColor(pass.color[0], pass.color[1], pass.color[2], pass.color[3]);
                mask |= GL_COLOR_BUFFER_BIT;
            }
            if (pass.depth_load == KG_CLEAR) {
#if KG_GLES
                glClearDepthf(pass.depth);
#else
                glClearDepth(pass.depth);
#endif
                mask |= GL_DEPTH_BUFFER_BIT;
            }
            if (mask)
                glClear(mask);
            cache.valid = cache.scissor_valid = 0;
        } else if (cmd->kind == 3)
            kg_invalidate(d, &pass, 0);
        else {
            kg_draw *draw = &cmd->draw;
            kg_resource *p = kg_resource_get(d, draw->pipeline, KG_PIPE, 1);
            kg_pipeline_desc *desc = &p->pipeline;
            if (!cache.valid || cache.pipeline != draw->pipeline) {
                glUseProgram(p->id);
                glBindVertexArray(p->vao[d->slot]);
                d->stats.state_changes += 2;
            }
            if (!cache.valid || cache.blend != desc->blend) {
                if (desc->blend == KG_OPAQUE)
                    glDisable(GL_BLEND);
                else {
                    glEnable(GL_BLEND);
                    glBlendEquationSeparate(GL_FUNC_ADD, GL_FUNC_ADD);
                    GLenum src = (desc->blend == KG_MULTIPLY || desc->blend == KG_LIGHT) ? GL_DST_COLOR : GL_SRC_ALPHA;
                    GLenum dst = (desc->blend == KG_ADD || desc->blend == KG_LIGHT) ? GL_ONE : desc->blend == KG_MULTIPLY ? GL_ZERO
                                                                                                                          : GL_ONE_MINUS_SRC_ALPHA;
                    glBlendFuncSeparate(src, dst, (desc->blend >= KG_ADD ? GL_ZERO : GL_ONE), desc->blend >= KG_ADD ? GL_ONE : GL_ONE_MINUS_SRC_ALPHA);
                    d->stats.state_changes += 2;
                }
                ++d->stats.state_changes;
            }
            if (!cache.valid || cache.cull != desc->cull) {
                if (desc->cull == KG_CULL_NONE)
                    glDisable(GL_CULL_FACE);
                else {
                    glEnable(GL_CULL_FACE);
                    glFrontFace(GL_CCW);
                    glCullFace(desc->cull == KG_CULL_BACK ? GL_BACK : GL_FRONT);
                }
                ++d->stats.state_changes;
            }
            if (!cache.valid || cache.depth_test != desc->depth_test) {
                if (desc->depth_test)
                    glEnable(GL_DEPTH_TEST);
                else
                    glDisable(GL_DEPTH_TEST);
                ++d->stats.state_changes;
            }
            if (!cache.valid) {
                glDepthFunc(GL_LEQUAL);
                ++d->stats.state_changes;
            }
            if (!cache.valid || cache.depth_write != desc->depth_write) {
                glDepthMask(desc->depth_write ? GL_TRUE : GL_FALSE);
                ++d->stats.state_changes;
            }
            kg_gl_vao_cache *vao = &vaos[(uint32_t)draw->pipeline & 15];
            int new_vao = vao->pipeline != draw->pipeline;
            int vertex_changed = new_vao || vao->vertices != draw->vertices || vao->vertex_offset != draw->vertex_offset;
            int instance_changed = new_vao || vao->instances != draw->instances || vao->instance_offset != draw->instance_offset;
            if (new_vao)
                vao->indices = UINT64_MAX;
            if (vertex_changed || instance_changed) {
                for (unsigned i = 0; i < desc->attr_count; i++) {
                    kg_attr *a = &desc->attrs[i];
                    kg_handle handle = a->instance ? draw->instances : draw->vertices;
                    if (!(a->instance ? instance_changed : vertex_changed))
                        continue;
                    kg_resource *b = handle ? kg_resource_get(d, handle, KG_BUFF, 1) : NULL;
                    GLuint buffer = b ? b->id : f->buffers[a->instance ? KG_INSTANCE : KG_VERTEX];
                    if (array_buffer != buffer) {
                        glBindBuffer(GL_ARRAY_BUFFER, buffer);
                        array_buffer = buffer;
                        ++d->stats.state_changes;
                    }
                    uintptr_t offset = (uintptr_t)(a->instance ? draw->instance_offset : draw->vertex_offset) + a->offset;
                    uint32_t stride = a->instance ? desc->instance_stride : desc->stride;
                    GLenum type = a->format == KG_HALF ? GL_HALF_FLOAT : a->format == KG_UNORM8 ? GL_UNSIGNED_BYTE
                                                                     : a->format == KG_UINT32   ? GL_UNSIGNED_INT
                                                                                                : GL_FLOAT;
                    if (a->format == KG_UINT32)
                        glVertexAttribIPointer(a->location, a->components, type, stride, (const void *)offset);
                    else
                        glVertexAttribPointer(a->location, a->components, type, a->format == KG_UNORM8 ? GL_TRUE : GL_FALSE, stride, (const void *)offset);
                    ++d->stats.state_changes;
                }
            }
            vao->pipeline = draw->pipeline;
            vao->vertices = draw->vertices;
            vao->instances = draw->instances;
            vao->vertex_offset = draw->vertex_offset;
            vao->instance_offset = draw->instance_offset;
            if (draw->index_size && vao->indices != draw->indices) {
                kg_resource *b = draw->indices ? kg_resource_get(d, draw->indices, KG_BUFF, 1) : NULL;
                glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, b ? b->id : f->buffers[KG_INDEX]);
                ++d->stats.state_changes;
                vao->indices = draw->indices;
            }
            for (unsigned i = 0; i < desc->block_count; i++) {
                unsigned slot = desc->blocks[i].slot;
                if (!cache.valid || cache.uniform_offsets[slot] != draw->uniform_offsets[slot] || cache.uniform_sizes[slot] != draw->uniform_sizes[slot]) {
#if KG_GLES
                    if (d->uniform_block_bytes) {
                        /* No shader can address more than MAX_UNIFORM_BLOCK_SIZE. */
                        uint32_t bytes = draw->uniform_sizes[slot];
                        if (bytes > d->uniform_block_bytes)
                            bytes = d->uniform_block_bytes;
                        glBindBuffer(GL_UNIFORM_BUFFER, f->uniform_blocks[slot]);
                        glBufferSubData(GL_UNIFORM_BUFFER, 0, bytes, f->staging[KG_UNIFORM] + draw->uniform_offsets[slot]);
                        d->stats.upload_bytes += bytes;
                        ++d->stats.state_changes;
                    } else
#endif
                        glBindBufferRange(GL_UNIFORM_BUFFER, slot, f->buffers[KG_UNIFORM], draw->uniform_offsets[slot], draw->uniform_sizes[slot]);
                    cache.uniform_offsets[slot] = draw->uniform_offsets[slot];
                    cache.uniform_sizes[slot] = draw->uniform_sizes[slot];
                    ++d->stats.state_changes;
                }
            }
            for (unsigned i = 0; i < desc->binding_count; i++) {
                kg_binding *b = &desc->bindings[i];
                GLuint texture = kg_resource_get(d, draw->textures[b->texture_slot], KG_TEX, 1)->id;
                GLuint sampler = kg_resource_get(d, draw->samplers[b->sampler_slot], KG_SAMP, 1)->id;
                if (!cache.valid || cache.textures[i] != texture) {
                    glActiveTexture(GL_TEXTURE0 + i);
                    glBindTexture(GL_TEXTURE_2D, texture);
                    cache.textures[i] = texture;
                    d->stats.state_changes += 2;
                }
                if (!cache.valid || cache.samplers[i] != sampler) {
                    glBindSampler(i, sampler);
                    cache.samplers[i] = sampler;
                    ++d->stats.state_changes;
                }
            }
            if (!cache.scissor_valid || memcmp(cache.scissor, draw->scissor, sizeof cache.scissor)) {
                if (draw->scissor[2] >= 0 && draw->scissor[3] >= 0) {
                    glEnable(GL_SCISSOR_TEST);
                    glScissor(draw->scissor[0], draw->scissor[1], draw->scissor[2], draw->scissor[3]);
                    d->stats.state_changes += 2;
                } else {
                    glDisable(GL_SCISSOR_TEST);
                    ++d->stats.state_changes;
                }
                memcpy(cache.scissor, draw->scissor, sizeof cache.scissor);
                cache.scissor_valid = 1;
            }
            GLsizei instances = draw->instance_count ? draw->instance_count : 1;
            if (draw->index_size)
                glDrawElementsInstanced(GL_TRIANGLES, draw->count, draw->index_size == 2 ? GL_UNSIGNED_SHORT : GL_UNSIGNED_INT, (const void *)(uintptr_t)draw->index_offset, instances);
            else
                glDrawArraysInstanced(GL_TRIANGLES, 0, draw->count, instances);
            ++d->stats.draw_calls;
            cache.valid = 1;
            cache.pipeline = draw->pipeline;
            cache.cull = desc->cull;
            cache.blend = desc->blend;
            cache.depth_test = desc->depth_test;
            cache.depth_write = desc->depth_write;
        }
    }
    if (timed) {
        d->timer_counter(f->timer[1], 0x8E28);
        f->timer_pending = 1;
        f->timer_serial = d->submitted + 1;
    }
}
#endif
void kg_cancel_frame(kg_handle h) {
    kg_device *d = kg_device_get(h);
    if (!d || !d->recording)
        return;
    for (unsigned k = KG_BUFF; k < KG_KINDS; k++)
        for (unsigned i = 0; i < d->config.resources; i++)
            if (d->resources[k][i].used > d->submitted)
                d->resources[k][i].used = d->submitted;
    kg_frame *f = &d->frames[d->slot];
    d->stats.arena_used -= f->active;
    f->active = 0;
    d->recording = d->in_pass = 0;
}

int kg_submit(kg_handle h) {
    kg_device *d = kg_device_get(h);
    if (!d || !d->recording)
        return kg_fail(d, "no frame to submit");
    if (d->in_pass)
        kg_fail(d, "pass must end before submit");
    if (d->failed) {
        /* A rejected frame never reaches GPU; undo references to its unsubmitted serial. */
        kg_cancel_frame(h);
        return 0;
    }
    kg_frame *f = &d->frames[d->slot];
    kg_sort(f);
#if !KG_NOOP
    kg_execute(d, f);
    if (!kg_gl_result(d, "GPU frame failed")) {
        d->recording = 0;
        d->lost = 1;
        return 0;
    }
    f->fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
    glFlush();
    if (!f->fence) {
        d->recording = 0;
        d->lost = 1;
        return kg_fail(d, "could not create GPU fence");
    }
#else
    for (unsigned i = 0; i < f->count; i++)
        if (f->commands[i].kind == 2)
            ++d->stats.draw_calls;
    for (unsigned i = 0; i < 4; i++)
        d->stats.upload_bytes += f->used[i];
#endif
    f->serial = ++d->submitted;
    d->stats.frame = d->submitted;
    d->slot = (d->slot + 1) % d->config.frames;
    d->recording = 0;
    return 1;
}
