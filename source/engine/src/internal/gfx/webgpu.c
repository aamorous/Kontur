/* Browser WebGPU executor. Preparation is asynchronous: poll kg_webgpu_prepare
 * from the browser event loop before kg_open. No Asyncify or blocking Atomics. */
#ifndef __EMSCRIPTEN__
#error "WebGPU executor currently targets Emscripten/browser"
#endif
#include <emscripten.h>
#define KG_PORTABLE_SURFACE 1
#define KG_PORTABLE_GENERATION_SEED 0x60000000u
#include "portable_cpu.h"

typedef struct kp_resource {
    int object;
} kp_resource;

typedef struct kp_frame {
    int pending;
} kp_frame;

typedef struct kp_device {
    kg_device *cpu;
    kp_resource *resources[KG_KINDS];
    kp_frame frames[KG_MAX_FRAMES];
    unsigned owner, frame_count, uniform_limit;
    void *window;
    uint32_t width, height;
} kp_device;

#include "portable_state.h"
#include "webgpu_js.h"

static int kp_js_result(kp_device *v, int result) {
    if (result)
        return result;
    char error[1024];
    kp_js_error(error, sizeof error);
    return kg_fail(v->cpu, error);
}

int kg_webgpu_prepare(void) {
    int status = kp_js_prepare();
    if (status < 0) {
        static char error[1024];
        kp_js_error(error, sizeof error);
        kg_last_error = error;
    }
    return status;
}

static int kp_initialize(kp_device *v) {
    kg_device *d = v->cpu;
    uint32_t capacities[] = {d->config.vertex_bytes, d->config.index_bytes, d->config.uniform_bytes, d->config.instance_bytes};
    if (!kp_js_result(v, kp_js_open(d->owner, d->config.frames, capacities, d->config.commands)))
        return 0;
    d->stats.uniform_alignment = kp_js_limit(d->owner, 0);
    d->caps.max_texture_size = kp_js_limit(d->owner, 1);
    d->caps.compressed_formats = kp_js_limit(d->owner, 2);
    v->uniform_limit = kp_js_limit(d->owner, 3);
    return 1;
}

static int kp_poll(kg_device *d) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v)
        return 1;
    if (kp_js_poll(d->owner, 0) < 0) {
        d->lost = 1;
        return kp_js_result(v, 0);
    }
    for (unsigned n = 0; n < d->config.frames; n++)
        if (v->frames[n].pending) {
            int status = kp_js_poll(d->owner, n);
            if (status < 0) {
                d->lost = 1;
                return kp_js_result(v, 0);
            }
            if (status) {
                v->frames[n].pending = 0;
                if (d->frames[n].serial > d->completed)
                    d->completed = d->frames[n].serial;
            }
        }
    return 1;
}

/* WebGPU objects keep internal command references. destroy() invalidates future
 * use and the browser retires submitted uses without a synchronous CPU wait. */
static void kp_wait_idle(kp_device *v) {
    (void)v;
}

static void kp_shutdown(kp_device *v) {
    kp_js_close(v->owner);
}

static void kp_delete(kg_device *d, unsigned kind, kg_resource *r) {
    kp_device *v = kp_devices[d->owner - 1];
    if (!v || !v->resources[kind])
        return;
    kp_resource *p = kp_res(v, r, kind);
    if (p->object)
        kp_js_destroy(d->owner, p->object);
    p->object = 0;
}

static int kp_make_buffer(kp_device *v, kp_resource *r, unsigned kind, const void *data, unsigned bytes) {
    r->object = kp_js_buffer(v->cpu->owner, kind, data, bytes);
    return kp_js_result(v, r->object);
}

static int kp_make_dynamic_buffer(kp_device *v, kp_resource *r, const void *data, unsigned bytes) {
    return kp_make_buffer(v, r, KG_VERTEX, data, bytes);
}

static int kp_write_buffer(kp_device *v, kp_resource *r, unsigned offset, const void *data, unsigned bytes) {
    return kp_js_result(v, kp_js_write_buffer(v->owner, r->object, offset, data, bytes));
}

static int kp_make_texture(kp_device *v, kp_resource *r, unsigned w, unsigned h, unsigned format, const void *data, unsigned bytes, unsigned levels) {
    r->object = kp_js_texture(v->cpu->owner, w, h, format, data, bytes, levels);
    return kp_js_result(v, r->object);
}

static int kp_write_chunk(kp_device *v, kp_resource *r, const kg_upload_plan *plan, const uint8_t *pixels) {
    for (unsigned i = 0; i < plan->count; ++i) {
        const kg_upload_rect *a = &plan->rects[i];
        if (!kp_js_result(v, kp_js_write_texture(v->cpu->owner, r->object, a->level, a->x, a->y,
                                                a->width, a->height, pixels + a->offset)))
            return 0;
    }
    return 1;
}

static int kp_make_sampler(kp_device *v, kp_resource *r, unsigned linear, unsigned repeat, unsigned mipmaps) {
    r->object = kp_js_sampler(v->cpu->owner, linear, repeat, mipmaps);
    return kp_js_result(v, r->object);
}

static int kp_make_pipeline(kp_device *v, kp_resource *r, const kg_pipeline_desc *p) {
    uint32_t blocks[4] = {0}, bindings[16] = {0};
    for (unsigned n = 0; n < p->block_count; n++)
        blocks[n] = p->blocks[n].slot;
    for (unsigned n = 0; n < p->binding_count; n++) {
        bindings[n * 2] = p->bindings[n].texture_slot;
        bindings[n * 2 + 1] = p->bindings[n].sampler_slot;
    }
    r->object = kp_js_pipeline(v->cpu->owner, p->vertex, p->vertex_len, p->fragment, p->fragment_len, p->stride, p->instance_stride,
                               p->attrs, p->attr_count, blocks, p->block_count, bindings, p->binding_count, p->blend, p->depth_test, p->depth_write, p->cull);
    return kp_js_result(v, r->object);
}

static int kp_execute(kp_device *v, kg_frame *cpu) {
    unsigned owner = v->cpu->owner;
    if (!kp_js_result(v, kp_js_begin(owner, v->cpu->slot)))
        return 0;
    for (unsigned k = 0; k < 4; k++)
        if (cpu->used[k])
            kp_js_upload(owner, k, cpu->staging[k], cpu->used[k]);
    kg_pass pass = {0};
    for (unsigned n = 0; n < cpu->count; n++) {
        kg_command *c = &cpu->commands[cpu->order[n]];
        if (c->kind == 1) {
            pass = c->pass;
            kg_resource *target = kg_resource_get(v->cpu, pass.target, KG_TARGET, 1);
            int color = target ? kp_handle_resource(v, target->color, KG_TEX)->object : 0;
            int depth = target && target->depth ? kp_handle_resource(v, target->depth, KG_TEX)->object : 0;
            if (!kp_js_result(v, kp_js_pass(owner, color, depth, pass.width, pass.height, pass.color_load, pass.color_store, pass.depth_load, pass.depth_store, pass.color, pass.depth)))
                return 0;
        } else if (c->kind == 3)
            kp_js_end_pass(owner);
        else {
            kg_draw *draw = &c->draw;
            uint32_t scissor[4];
            if (!kp_scissor(draw, &pass, scissor))
                continue;
            uint32_t textures[8] = {0}, samplers[8] = {0};
            for (unsigned b = 0; b < 8; b++) {
                if (draw->textures[b]) {
                    kp_resource *r = kp_handle_resource(v, draw->textures[b], KG_TEX);
                    if (r)
                        textures[b] = r->object;
                }
                if (draw->samplers[b]) {
                    kp_resource *r = kp_handle_resource(v, draw->samplers[b], KG_SAMP);
                    if (r)
                        samplers[b] = r->object;
                }
            }
            if (!kp_js_result(v, kp_js_draw(owner, n, kp_handle_resource(v, draw->pipeline, KG_PIPE)->object,
                                            draw->vertices ? kp_handle_resource(v, draw->vertices, KG_BUFF)->object : 0,
                                            draw->indices ? kp_handle_resource(v, draw->indices, KG_BUFF)->object : 0,
                                            draw->instances ? kp_handle_resource(v, draw->instances, KG_BUFF)->object : 0,
                                            draw->vertex_offset, draw->index_offset, draw->instance_offset, draw->count, draw->instance_count ? draw->instance_count : 1, draw->index_size,
                                            draw->uniform_offsets, draw->uniform_sizes, textures, samplers, scissor)))
                return 0;
            ++v->cpu->stats.state_changes;
        }
    }
    return kp_js_result(v, kp_js_submit(owner));
}

/* WebGPU requires four-byte base offsets even for byte/half attributes.
 * Reject before recording; asynchronous GPU validation would otherwise poison
 * the shared browser device and every renderer using it. */
static int kp_validate_draw(kp_device *v, const kg_draw *draw) {
    kg_resource *p = kg_resource_get(v->cpu, draw->pipeline, KG_PIPE, 0);
    if (draw->vertex_offset % 4 || (p && p->pipeline.instance_stride && draw->instance_offset % 4))
        return kg_fail(v->cpu, "WebGPU vertex/instance offsets require four-byte alignment");
    return 1;
}

#define KP_VALIDATE_DRAW kp_validate_draw
#include "portable_api.h"

int kg_webgpu_configure(uint64_t h, void *window, uint32_t width, uint32_t height) {
    kp_device *v = kp_get(h);
    if (!v)
        return 0;
    if (v->cpu->recording || !window || !width || !height || width > v->cpu->caps.max_texture_size || height > v->cpu->caps.max_texture_size)
        return kg_fail(v->cpu, "configure canvas outside a frame with valid dimensions");
    if (!kp_js_result(v, kp_js_configure(v->owner, window, width, height))) {
        v->window = NULL;
        v->width = v->height = 0;
        return 0;
    }
    v->window = window;
    v->width = width;
    v->height = height;
    return 1;
}

void kg_webgpu_detach(uint64_t h) {
    kp_device *v = kp_get(h);
    if (!v)
        return;
    if (v->cpu->recording) {
        kg_fail(v->cpu, "detach canvas outside a frame");
        return;
    }
    kp_js_detach(v->owner);
    v->window = NULL;
    v->width = v->height = 0;
}

void kg_webgpu_capture(uint64_t h) {
    kp_device *v = kp_get(h);
    if (!v)
        return;
    if (v->cpu->recording || !v->window) {
        kg_fail(v->cpu, "capture requires an attached canvas outside recording");
        return;
    }
    kp_js_result(v, kp_js_capture(v->owner));
}

int kg_webgpu_pixel(uint64_t h, int x, int y, uint8_t *rgba) {
    kp_device *v = kp_get(h);
    return v && rgba ? kp_js_pixel(v->owner, x, y, rgba) : 0;
}

int kg_webgpu_capture_write(uint64_t h, const char *path) {
    kp_device *v = kp_get(h);
    if (!v || !path)
        return 0;
    uint32_t size[2];
    if (!kp_js_capture_size(v->owner, size))
        return 0;
    uint64_t bytes = (uint64_t)size[0] * size[1] * 4 + (uint64_t)size[0] * 3;
    if (bytes > SIZE_MAX)
        return 0;
    uint8_t *pixels = malloc((size_t)bytes);
    if (!pixels)
        return 0;
    if (!kp_js_capture_copy(v->owner, pixels)) {
        free(pixels);
        return 0;
    }
    uint8_t *row = pixels + (size_t)size[0] * size[1] * 4;
    FILE *file = fopen(path, "wb");
    if (!file) {
        free(pixels);
        return 0;
    }
    int ok = fprintf(file, "P6\n%u %u\n255\n", size[0], size[1]) > 0;
    for (uint32_t y = 0; y < size[1] && ok; y++) {
        for (uint32_t x = 0; x < size[0]; x++)
            memcpy(row + x * 3, pixels + ((size_t)y * size[0] + x) * 4, 3);
        ok = fwrite(row, 3, size[0], file) == size[0];
    }
    free(pixels);
    return fclose(file) == 0 && ok;
}
