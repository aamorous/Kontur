/* One executor per attempt. Fallback advances only after devices close. */
#include "dispatch_api.h"
#include "selection.h"
#include <string.h>
#ifndef KG_DISPATCH_WINDOWS
#define KG_DISPATCH_WINDOWS 0
#endif
#ifndef KG_DISPATCH_VULKAN
#define KG_DISPATCH_VULKAN (!KG_DISPATCH_WINDOWS)
#endif
#ifndef KG_DISPATCH_GLES
#if defined(__ANDROID__)
#define KG_DISPATCH_GLES 1
#else
#define KG_DISPATCH_GLES 0
#endif
#endif
#define KG_CHAIN_CAPACITY 8
#if KG_DISPATCH_WINDOWS
#define KG_DEFAULT_CHAIN 6, 4, 1, 7
#elif KG_DISPATCH_VULKAN
#define KG_DEFAULT_CHAIN 2, 1, 7
#else
#define KG_DEFAULT_CHAIN 1, 7
#endif
static const int default_chain[] = {KG_DEFAULT_CHAIN};
static int backend_chain[KG_CHAIN_CAPACITY] = {KG_DEFAULT_CHAIN};
static unsigned chain_count = sizeof default_chain / sizeof default_chain[0], chain_cursor;
static unsigned devices;

int kg_current_backend(void) {
    return backend_chain[chain_cursor];
}

int kg_backend(void) {
    int id = kg_current_backend();
    return id == 7 ? 1 : id;
}

int kg_legacy_gl(void) {
    return kg_current_backend() == 7;
}

static int kg_chain_id(const char *text, size_t length) {
#define KG_NAME(name, id, enabled)                                 \
    if (length == sizeof(name) - 1 && !memcmp(text, name, length)) \
    return (enabled) ? (id) : 0
    KG_NAME("gl", 1, !KG_DISPATCH_GLES);
    KG_NAME("gl2", 7, !KG_DISPATCH_GLES);
    KG_NAME("gles", 1, KG_DISPATCH_GLES);
    KG_NAME("gles2", 7, KG_DISPATCH_GLES);
#if defined(__EMSCRIPTEN__)
    KG_NAME("webgl2", 1, KG_DISPATCH_GLES);
    KG_NAME("webgl1", 7, KG_DISPATCH_GLES);
#endif
    KG_NAME("vulkan", 2, KG_DISPATCH_VULKAN);
    KG_NAME("d3d11", 4, KG_DISPATCH_WINDOWS);
    KG_NAME("d3d12", 6, KG_DISPATCH_WINDOWS);
#undef KG_NAME
    return 0;
}

int kg_set_backend_chain(const char *csv) {
    if (devices || !csv || !*csv)
        return 0;
    int next[KG_CHAIN_CAPACITY];
    unsigned count = 0;
    const char *start = csv;
    for (const char *end = csv;; end++) {
        if (*end && *end != ',')
            continue;
        int id = kg_chain_id(start, (size_t)(end - start));
        if (!id || count == KG_CHAIN_CAPACITY)
            return 0;
        for (unsigned n = 0; n < count; n++)
            if (next[n] == id)
                return 0;
        next[count++] = id;
        if (!*end)
            break;
        start = end + 1;
    }
    memcpy(backend_chain, next, count * sizeof *next);
    chain_count = count;
    chain_cursor = 0;
    return 1;
}

int kg_can_next_backend(void) {
    return chain_cursor + 1 < chain_count;
}

int kg_next_backend(void) {
    if (devices || !kg_can_next_backend())
        return 0;
    chain_cursor++;
    return 1;
}

int kg_select_renderer(int choice) {
    if (devices)
        return 0;
    if (!choice) {
        memcpy(backend_chain, default_chain, sizeof default_chain);
        chain_count = sizeof default_chain / sizeof default_chain[0];
        chain_cursor = 0;
        return 1;
    }
    if (choice == 1) {
        backend_chain[0] = 1;
        backend_chain[1] = 7;
        chain_count = 2;
        chain_cursor = 0;
        return 1;
    }
    if ((choice == 2 && KG_DISPATCH_VULKAN) || ((choice == 4 || choice == 6) && KG_DISPATCH_WINDOWS) || choice == 7) {
        backend_chain[0] = choice;
        chain_count = 1;
        chain_cursor = 0;
        return 1;
    }
    return 0;
}

int kg_can_legacy_gl(void) {
    for (unsigned n = chain_cursor + 1; n < chain_count; n++)
        if (backend_chain[n] == 7)
            return 1;
    return 0;
}

int kg_use_legacy_gl(void) {
    if (devices)
        return 0;
    if (kg_legacy_gl())
        return 1;
    for (unsigned n = chain_cursor + 1; n < chain_count; n++)
        if (backend_chain[n] == 7) {
            chain_cursor = n;
            return 1;
        }
    return 0;
}

/* Kept for old adapters. Device creation never invokes context callbacks. */
void kg_gl_fallback(int (*prepare)(void)) {
    (void)prepare;
}

void kg_set_gl_loader(kg_proc_loader loader) {
    kg_gl_set_gl_loader(loader);
    kg_gl2_set_gl_loader(loader);
}

#define KG_GL_CALL(name, args) (kg_legacy_gl() ? kg_gl2_##name args : kg_gl_##name args)
#if KG_DISPATCH_WINDOWS
#define KG_CALL(name, args) (kg_current_backend() == 6 ? kg_d3d12_##name args : kg_current_backend() == 4 ? kg_d3d11_##name args \
                                                                                                          : KG_GL_CALL(name, args))
#elif KG_DISPATCH_VULKAN
#define KG_CALL(name, args) (kg_current_backend() == 2 ? kg_vk_##name args : KG_GL_CALL(name, args))
#else
#define KG_CALL(name, args) KG_GL_CALL(name, args)
#endif
kg_handle kg_open(kg_config config) {
    kg_handle result = KG_CALL(open, (config));
    if (result)
        devices++;
    return result;
}

void kg_close(kg_handle device) {
    if (!device)
        return;
    kg_stats s = KG_CALL(get_stats, (device));
    if (!s.frame_slots)
        return;
    KG_CALL(close, (device));
    if (devices)
        devices--;
}

kg_caps kg_get_caps(kg_handle device) {
    return KG_CALL(get_caps, (device));
}

const char *kg_error(kg_handle device) {
    return KG_CALL(error, (device));
}

kg_stats kg_get_stats(kg_handle device) {
    return KG_CALL(get_stats, (device));
}

int kg_set_profiling(kg_handle device, int enabled) {
    return KG_CALL(set_profiling, (device, enabled));
}

kg_handle kg_buffer(kg_handle device, uint32_t kind, const void *data, uint32_t bytes) {
    return KG_CALL(buffer, (device, kind, data, bytes));
}

kg_handle kg_dynamic_buffer(kg_handle device, const void *data, uint32_t bytes) {
    return KG_CALL(dynamic_buffer, (device, data, bytes));
}

int kg_write_buffer(kg_handle device, kg_handle buffer, uint32_t offset, const void *data, uint32_t bytes) {
    return KG_CALL(write_buffer, (device, buffer, offset, data, bytes));
}

kg_handle kg_texture(kg_handle device, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t mipmaps) {
    return KG_CALL(texture, (device, width, height, format, pixels, bytes, mipmaps));
}
kg_handle kg_texture_chunk(kg_handle device, kg_handle previous, uint32_t width, uint32_t height, uint32_t mipmaps, uint32_t offset, const void *pixels, uint32_t bytes) {
    return KG_CALL(texture_chunk, (device, previous, width, height, mipmaps, offset, pixels, bytes));
}

kg_handle kg_compressed_texture(kg_handle device, uint32_t width, uint32_t height, uint32_t format, const void *pixels, uint32_t bytes, uint32_t levels) {
    return KG_CALL(compressed_texture, (device, width, height, format, pixels, bytes, levels));
}

kg_handle kg_sampler(kg_handle device, uint32_t linear, uint32_t repeat, uint32_t mipmaps) {
    return KG_CALL(sampler, (device, linear, repeat, mipmaps));
}

kg_handle kg_pipeline(kg_handle device, const kg_pipeline_desc *desc) {
    return KG_CALL(pipeline, (device, desc));
}

kg_handle kg_target(kg_handle device, kg_handle color, kg_handle depth) {
    return KG_CALL(target, (device, color, depth));
}

int kg_destroy(kg_handle device, kg_handle resource) {
    return KG_CALL(destroy, (device, resource));
}

int kg_begin_frame(kg_handle device) {
    return KG_CALL(begin_frame, (device));
}

uint32_t kg_upload(kg_handle device, uint32_t kind, const void *bytes, uint32_t count) {
    return KG_CALL(upload, (device, kind, bytes, count));
}

int kg_begin_pass(kg_handle device, const kg_pass *pass) {
    return KG_CALL(begin_pass, (device, pass));
}

int kg_draw_command(kg_handle device, const kg_draw *draw) {
    return KG_CALL(draw_command, (device, draw));
}

int kg_end_pass(kg_handle device) {
    return KG_CALL(end_pass, (device));
}

int kg_submit(kg_handle device) {
    return KG_CALL(submit, (device));
}

void kg_cancel_frame(kg_handle device) {
    KG_CALL(cancel_frame, (device));
}
#if KG_DISPATCH_WINDOWS
#include "native_surface.h"

int kg_native_configure(uint64_t device, void *window, uint32_t width, uint32_t height, int vsync) {
    if (kg_current_backend() == 6)
        return kg_d3d12_native_configure(device, window, width, height, vsync);
    if (kg_current_backend() == 4)
        return kg_d3d11_native_configure(device, window, width, height, vsync);
    return 0;
}

void kg_native_detach(uint64_t device) {
    if (kg_current_backend() == 6)
        kg_d3d12_native_detach(device);
    else if (kg_current_backend() == 4)
        kg_d3d11_native_detach(device);
}

void kg_native_capture(uint64_t device) {
    if (kg_current_backend() == 6)
        kg_d3d12_native_capture(device);
    else if (kg_current_backend() == 4)
        kg_d3d11_native_capture(device);
}

int kg_native_pixel(uint64_t device, int x, int y, uint8_t *rgba) {
    if (kg_current_backend() == 6)
        return kg_d3d12_native_pixel(device, x, y, rgba);
    if (kg_current_backend() == 4)
        return kg_d3d11_native_pixel(device, x, y, rgba);
    return 0;
}

int kg_native_capture_write(uint64_t device, const char *path) {
    if (kg_current_backend() == 6)
        return kg_d3d12_native_capture_write(device, path);
    if (kg_current_backend() == 4)
        return kg_d3d11_native_capture_write(device, path);
    return 0;
}
#endif
