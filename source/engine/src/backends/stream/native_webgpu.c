#include "native_webgpu.h"
#include "../../internal/gfx/webgpu.h"
#include "../../internal/gfx/native.h"
#include <stddef.h>

static struct {
    kg_handle device;
    void *window;
    int width, height;
} ks_gpu;

int ks_open(void *window, void *display, int gles, int vsync, int width, int height) {
    (void)display;
    (void)gles;
    (void)vsync;
    if (ks_gpu.device || !window || width <= 0 || height <= 0)
        return 0;
    ks_gpu.window = window;
    ks_gpu.width = width;
    ks_gpu.height = height;
    return 1;
}

int ks_attach(uint64_t device) {
    ks_gpu.device = device;
    return kg_webgpu_configure(device, ks_gpu.window, ks_gpu.width, ks_gpu.height);
}

void ks_close(void) {
    kg_webgpu_detach(ks_gpu.device);
    ks_gpu.device = 0;
    ks_gpu.window = NULL;
}

void ks_detach(void) {
    kg_webgpu_detach(ks_gpu.device);
    ks_gpu.window = NULL;
}

int ks_set_window(void *window) {
    ks_gpu.window = window;
    return window != NULL;
}

int ks_resize(int width, int height) {
    if (!ks_gpu.window || width <= 0 || height <= 0)
        return 0;
    if (!kg_webgpu_configure(ks_gpu.device, ks_gpu.window, width, height))
        return 0;
    ks_gpu.width = width;
    ks_gpu.height = height;
    return 1;
}

int ks_present(void) {
    return 1;
} /* The browser presents the submitted canvas texture. */

void ks_capture(void) {
    kg_webgpu_capture(ks_gpu.device);
}

int ks_pixel(int x, int y, uint8_t *rgba) {
    return kg_webgpu_pixel(ks_gpu.device, x, y, rgba);
}

int ks_capture_write(const char *path) {
    return kg_webgpu_capture_write(ks_gpu.device, path);
}

const char *ks_error(void) {
    return kg_error(ks_gpu.device);
}
