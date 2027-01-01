#ifndef KENGINE_GFX_DEVICE_H
#define KENGINE_GFX_DEVICE_H
#include <stddef.h>
#include <stdint.h>
/* All handles contain pool index, kind, device and generation. Zero is invalid. */
typedef uint64_t kg_handle;

enum {
    KG_VERTEX,
    KG_INDEX,
    KG_UNIFORM,
    KG_INSTANCE
};

enum {
    KG_FLOAT,
    KG_HALF,
    KG_UNORM8,
    KG_UINT32
};

enum {
    KG_RGBA8,
    KG_R8,
    KG_SRGBA8,
    KG_DEPTH16,
    KG_ASTC4,
    KG_ASTC6,
    KG_ASTC8,
    KG_ETC2_RGBA,
    KG_BC3,
    KG_BC7,
    KG_DEPTH24
};

static inline int kg_is_depth_format(uint32_t format) {
    return format == KG_DEPTH16 || format == KG_DEPTH24;
}

enum {
    KG_LOAD,
    KG_CLEAR,
    KG_DONT_CARE
};

enum {
    KG_STORE,
    KG_DISCARD
};

enum {
    KG_OPAQUE,
    KG_ALPHA,
    KG_ADD,
    KG_MULTIPLY,
    KG_LIGHT
};

/* CCW in clip space is front-facing; viewport conventions stay in executors. */
enum {
    KG_CULL_NONE,
    KG_CULL_BACK,
    KG_CULL_FRONT
};

typedef struct kg_config {
    uint32_t frames, resources, commands;
    uint32_t vertex_bytes, index_bytes, uniform_bytes, instance_bytes;
} kg_config;

typedef struct kg_attr {
    uint32_t location, components, format, offset, instance;
} kg_attr;

/* Uniform block slots are unique within a pipeline. */
typedef struct kg_block {
    const char *name;
    uint32_t slot;
} kg_block;

typedef struct kg_binding {
    const char *name;
    uint32_t texture_slot, sampler_slot;
} kg_binding;

typedef struct kg_pipeline_desc {
    const char *vertex, *fragment;
    uint32_t vertex_len, fragment_len, stride, instance_stride;
    kg_attr attrs[16];
    uint32_t attr_count;
    kg_block blocks[4];
    uint32_t block_count;
    kg_binding bindings[8];
    uint32_t binding_count;
    uint32_t blend, depth_test, depth_write, cull;
} kg_pipeline_desc;

typedef struct kg_pass {
    kg_handle target;
    uint32_t width, height, color_load, color_store, depth_load, depth_store;
    float color[4], depth;
} kg_pass;

typedef struct kg_draw {
    /* indices/index_offset are ignored when index_size=0; instances/instance_offset
     * are ignored when the pipeline has no instance stride. The recorder clears
     * inactive stream handles before execution; instance_count still applies. */
    kg_handle pipeline, vertices, indices, instances;
    kg_handle textures[8], samplers[8];
    uint32_t vertex_offset, index_offset, instance_offset;
    uint32_t count, vertex_count, instance_count, index_size;
    uint32_t uniform_offsets[4], uniform_sizes[4];
    int32_t scissor[4]; /* width/height < 0: disabled; coordinates are bottom-left */
    uint64_t sort_key;
    uint32_t reorderable; /* Only draws explicitly declared order-independent may be sorted. */
    uint32_t independent_ids; /* Shader does not observe vertex, instance, base or draw IDs. */
} kg_draw;

typedef struct kg_stats {
    uint64_t frame, draw_calls, state_changes, upload_bytes, gpu_frame;
    int64_t gpu_ns; /* -1 until a supported asynchronous timer result is available */
    uint32_t busy_frames, uniform_alignment, pipeline_cache_hits;
    /* CPU-owned frame arenas only. Native mapped GPU upload payload is separate. */
    uint64_t arena_used, arena_reserved, arena_peak, arena_growths, completed_frame;
    uint32_t in_flight, frame_slots;
    uint64_t triangles; /* All passes in this command list, before GPU clipping. */
} kg_stats;

typedef struct kg_caps {
    uint32_t render_target_y_up, timestamp_queries, compressed_formats, max_texture_size, program_binary;
} kg_caps;

typedef void (*kg_proc)(void);
typedef kg_proc (*kg_proc_loader)(const char *name);
/* Optional context loader, read only during open (GLES timer-query extensions). */
void kg_set_gl_loader(kg_proc_loader loader);
kg_handle kg_open(kg_config config);
kg_caps kg_get_caps(kg_handle device);
void kg_close(kg_handle device);
const char *kg_error(kg_handle device);
kg_stats kg_get_stats(kg_handle device);
/* Off discards old timer samples; no timestamp commands while disabled. */
/* 0/1 toggle the profiler, ±2 acquire/release a separate timestamp consumer. */
#define KG_TIMING_ACQUIRE 2
#define KG_TIMING_RELEASE (-2)
int kg_set_profiling(kg_handle device, int enabled);
/* Internal Vulkan bridge, linked only when that backend is present. */
int kg_vk_meshlets(kg_handle device, kg_handle indices, uint32_t stride, uint32_t step,
                   const void *bounds, uint32_t count, const void *code, uint32_t size);
int kg_vk_draw_meshlets(kg_handle device, const kg_draw *draw, const void *clip, uint32_t bytes);
kg_handle kg_buffer(kg_handle device, uint32_t kind, const void *data, uint32_t bytes);
/* Dynamic vertex buffers keep their handle and size. Writes copy the source
 * before returning and are accepted only between frames. Offset/size are bytes,
 * must be 4-byte aligned, and must remain inside the original allocation. */
kg_handle kg_dynamic_buffer(kg_handle device, const void *data, uint32_t bytes);
int kg_write_buffer(kg_handle device, kg_handle buffer, uint32_t offset, const void *data, uint32_t bytes);
kg_handle kg_texture(kg_handle device, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t mipmaps);
kg_handle kg_texture_chunk(kg_handle device, kg_handle previous, uint32_t width, uint32_t height, uint32_t mipmaps, uint32_t offset, const void *pixels, uint32_t bytes);
kg_handle kg_compressed_texture(kg_handle device, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t levels);
kg_handle kg_sampler(kg_handle device, uint32_t linear, uint32_t repeat, uint32_t mipmaps);
kg_handle kg_pipeline(kg_handle device, const kg_pipeline_desc *desc);
kg_handle kg_target(kg_handle device, kg_handle color, kg_handle depth);
/* Invalidates the handle immediately; native deletion waits for GPU completion.
 * Destroy targets before their attachments, including targets still in flight.
 * An attachment shared by any live target cannot be destroyed yet. */
int kg_destroy(kg_handle device, kg_handle resource);
/* begin_frame: 1 ready, 0 busy (never waits for GPU), -1 invalid operation. */
int kg_begin_frame(kg_handle device);
/* Returns byte offset, or UINT32_MAX on capacity/validation failure. */
uint32_t kg_upload(kg_handle device, uint32_t kind, const void *bytes, uint32_t count);
int kg_begin_pass(kg_handle device, const kg_pass *pass);
int kg_draw_command(kg_handle device, const kg_draw *draw);
int kg_end_pass(kg_handle device);
int kg_submit(kg_handle device);
void kg_cancel_frame(kg_handle device);
#endif
